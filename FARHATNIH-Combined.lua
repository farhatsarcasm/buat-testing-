--[[
    AutoAuction v2 — Anime Pixel Legends
    Auto Auction DEFAULT OFF: cek preview antrian di log,
    baru nyalakan manual dari GUI. Pipeline default ON 120ms.
    ============================================================
    SATU script, dua kerjaan jalan bersamaan:
      1. Auto-accept trade (dari v12): terima trade farm,
         ready berulang, webhook embed + gambar unit Secret,
         Soul King ngetag.
      2. Auto-list auction: list gear Secret + unit Secret
         sesuai prioritas scythe > gun maw > jewel staff >
         sc_herox > sc_moonfang > sc_lioness > gear Secret
         lain. Spam pipeline adaptif (default), jeda pas
         jendela trade terbuka. Soul King + Divine tidak
         pernah di-list, tidak bisa di-override config.

    WEBHOOK BARU: URL webhook dibaca dari getgenv, TIDAK
    ditulis di file ini. Set dulu sebelum execute, contoh:
      getgenv().TradeWebhookURL = "https://discord.com/api/webhooks/..."
      getgenv().TradeSoulKingMention = "ID_DISCORD_LO"
    Webhook lama sudah dibuang dari script ini. Kalau
    getgenv webhook belum di-set, notif Discord nggak
    dikirim (log console tetap jalan).

    Relog/rejoin: taruh loadstring script ini di
    auto-execute Delta (satu loadstring saja). Execute
    ulang mengganti versi lama, nggak jalan dobel.
]]

local VERSION = "AutoAuction v2"
print("[" .. VERSION .. "] start")

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Cari remote: folder Remotes/Remote dulu (non-rekursif),
-- rekursif ReplicatedStorage TERAKHIR, validasi kelas,
-- deadline bersama 15 detik. Jangan WaitForChild tanpa
-- timeout: update game bisa bikin script hang sebelum GUI.
local function findRemote(names, className, deadline)
    local nameSet = {}
    for _, n in ipairs(names) do nameSet[n] = true end
    while tick() < deadline do
        -- Folder Remotes/Remote dulu, urutan nama sesuai daftar.
        for _, rootName in ipairs({"Remotes", "Remote"}) do
            local root = ReplicatedStorage:FindFirstChild(rootName)
            if root then
                for _, name in ipairs(names) do
                    local obj = root:FindFirstChild(name)
                    if obj and (not className or obj:IsA(className)) then
                        return obj
                    end
                end
            end
        end
        -- Rekursif: periksa SEMUA descendant. FindFirstChild
        -- rekursif cuma mengembalikan match pertama; kalau
        -- kelasnya salah, remote yang benar tidak pernah
        -- ketemu (penyebab Resync/Data gagal ditemukan).
        for _, obj in ipairs(ReplicatedStorage:GetDescendants()) do
            -- Observability.Data itu telemetri game, bukan
            -- data inventory (penyebab antrian kosong 16 Des).
            local parentName = obj.Parent and obj.Parent.Name or ""
            if nameSet[obj.Name] and parentName ~= "Observability"
                and (not className or obj:IsA(className)) then
                return obj
            end
        end
        task.wait(0.25)
    end
    return nil
end

local remoteDeadline = tick() + 15
local Trade = findRemote({"Trade", "TradeRemote", "Trading"},
    "RemoteFunction", remoteDeadline)
local TradeEv = findRemote(
    {"TradeEv", "TradeEvent", "TradeEvents", "TradingEv"},
    "RemoteEvent", remoteDeadline)
local Auction = findRemote({"Auction", "AuctionRemote"},
    "RemoteFunction", remoteDeadline)
local DataRemote = findRemote({"Data", "PlayerData"},
    "RemoteEvent", remoteDeadline)
-- Resync kelasnya bisa berubah antar update game
-- (Function/Event): terima dua-duanya, refreshData
-- yang menyesuaikan cara manggilnya.
local Resync = findRemote({"Resync", "ReSync"},
    nil, tick() + 5)

if not Trade or not TradeEv then
    -- Versi baru gagal start: JANGAN bunuh versi lama.
    warn("[" .. VERSION .. "] Remote trade tidak ketemu, "
        .. "versi lama (kalau ada) dibiarkan jalan. Trade="
        .. tostring(Trade) .. " TradeEv=" .. tostring(TradeEv))
    return
end
print("[" .. VERSION .. "] Remote trade ketemu: "
    .. Trade:GetFullName() .. " + " .. TradeEv:GetFullName())

local auctionAvailable = (Auction ~= nil)
if not auctionAvailable then
    warn("[" .. VERSION .. "] Remote Auction/Data tidak ketemu "
        .. "(Auction=" .. tostring(Auction) .. " Data="
        .. tostring(DataRemote) .. "). Auto Auction OFF, "
        .. "auto trade tetap jalan.")
end
if not Resync then
    warn("[" .. VERSION .. "] Remote Resync tidak ketemu, "
        .. "refresh inventory terbatas ke event Data.")
end

-- Generation token naik HANYA setelah remote dasar ketemu,
-- jadi re-execute yang gagal tidak membunuh versi lama.
getgenv().CombinedGen = (getgenv().CombinedGen or 0) + 1
local myGen = getgenv().CombinedGen
local function stillCurrent()
    return getgenv().CombinedGen == myGen
end
local function waitWhileCurrent(seconds)
    local waited = 0
    while waited < seconds and stillCurrent() do
        local step = math.min(5, seconds - waited)
        task.wait(step)
        waited = waited + step
    end
end

-- InvokeServer dengan timeout 10 detik (spawn + poll per
-- frame). Trade-off: polling nambah latensi maks ~1 frame
-- per attempt, tapi server yang tidak membalas tidak lagi
-- bikin thread hang selamanya. Return false,"timeout"
-- dikenali klasifikasi throttle yang sudah ada.
local INVOKE_TIMEOUT_SEC = 10
local function invokeWithTimeoutSec(remote, timeoutSec, ...)
    local args = {...}
    local done, ok, result = false, false, nil
    task.spawn(function()
        ok, result = pcall(function()
            return remote:InvokeServer(table.unpack(args))
        end)
        done = true
    end)
    local start = os.clock()
    while not done do
        if os.clock() - start >= timeoutSec then
            return false, "timeout"
        end
        task.wait()
    end
    return ok, result
end
local function invokeWithTimeout(remote, ...)
    return invokeWithTimeoutSec(remote, INVOKE_TIMEOUT_SEC, ...)
end

-- Toggle GUI kecil: hijau = ON, merah = OFF.
-- Auto Auction DEFAULT OFF tiap execute: buyer lihat
-- preview antrian di log dulu, baru nyalakan manual.
if getgenv().AutoTradeEnabled == nil then
    getgenv().AutoTradeEnabled = true
end
getgenv().AutoAuctionEnabled = true -- default ON (Shady 17 Des)
local guiReady = false
local function tradeEnabled()
    return getgenv().AutoTradeEnabled ~= false
end
local function auctionEnabled()
    -- GUI gagal dibuat = auction dipaksa OFF (tidak ada
    -- tombol emergency stop, spam tidak boleh jalan).
    return auctionAvailable and guiReady
        and getgenv().AutoAuctionEnabled == true
end
if getgenv().CombinedGuiConns then
    for _, conn in ipairs(getgenv().CombinedGuiConns) do
        pcall(function() conn:Disconnect() end)
    end
end
getgenv().CombinedGuiConns = {}
local function trackConn(conn)
    table.insert(getgenv().CombinedGuiConns, conn)
    return conn
end
local guiOk, guiErr = pcall(function()
    local Players = game:GetService("Players")
    local parent = Players.LocalPlayer:WaitForChild("PlayerGui")
    local old = parent:FindFirstChild("FARHATNIHGui")
    if old then old:Destroy() end
    local gui = Instance.new("ScreenGui")
    gui.Name = "FARHATNIHGui"
    gui.ResetOnSpawn = false
    gui.DisplayOrder = 999
    gui.Parent = parent
    local frame = Instance.new("Frame")
    frame.Size = UDim2.new(0, 150, 0, 92)
    frame.Position = UDim2.new(0, 10, 0, 120)
    frame.BackgroundColor3 = Color3.fromRGB(25, 25, 25)
    frame.BackgroundTransparency = 0.25
    frame.BorderSizePixel = 0
    frame.Active = true
    frame.Parent = gui
    local handle = Instance.new("TextLabel")
    handle.Size = UDim2.new(1, 0, 0, 18)
    handle.BackgroundColor3 = Color3.fromRGB(45, 45, 45)
    handle.BorderSizePixel = 0
    handle.Font = Enum.Font.SourceSansBold
    handle.TextSize = 12
    handle.TextColor3 = Color3.fromRGB(255, 255, 255)
    handle.Text = VERSION .. " (geser)"
    handle.Active = true
    handle.Parent = frame
    local UserInputService = game:GetService("UserInputService")
    local RunService = game:GetService("RunService")
    local dragging, dragInput, dragStart, frameStart =
        false, nil, nil, nil
    trackConn(handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragInput = input
            dragStart = input.Position
            frameStart = frame.Position
        end
    end))
    trackConn(UserInputService.InputEnded:Connect(function(input)
        -- Hanya input yang sama yang mengakhiri drag;
        -- sentuhan kedua tidak memutus drag di tengah.
        if input == dragInput then
            dragging = false
            dragInput = nil
        end
    end))
    -- Poll posisi jari tiap frame: event TouchMoved/InputChanged
    -- di executor HP sering nggak nyampe atau InputObject-nya
    -- beda identitas, jadi jangan bergantung ke event gerakan.
    trackConn(RunService.RenderStepped:Connect(function()
        if dragging and dragInput and dragStart and frameStart then
            if dragInput.UserInputState
                == Enum.UserInputState.End then
                dragging = false
                dragInput = nil
                return
            end
            local delta = dragInput.Position - dragStart
            -- Clamp ke viewport: GUI tidak bisa hilang
            -- ter-drag keluar layar.
            local cam = workspace.CurrentCamera
            local vp = cam and cam.ViewportSize
                or Vector2.new(800, 600)
            local x = math.clamp(
                frameStart.X.Offset + delta.X,
                0, math.max(0, vp.X - 150))
            local y = math.clamp(
                frameStart.Y.Offset + delta.Y,
                0, math.max(0, vp.Y - 92))
            frame.Position = UDim2.new(0, x, 0, y)
        end
    end))
    local function makeButton(text, y, getState, setState)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(1, -10, 0, 30)
        btn.Position = UDim2.new(0, 5, 0, y)
        btn.Font = Enum.Font.SourceSansBold
        btn.TextSize = 14
        btn.TextColor3 = Color3.fromRGB(255, 255, 255)
        btn.BorderSizePixel = 0
        btn.Parent = frame
        local function refresh()
            local on = getState()
            btn.Text = text .. ": " .. (on and "ON" or "OFF")
            btn.BackgroundColor3 = on
                and Color3.fromRGB(35, 170, 60)
                or Color3.fromRGB(190, 40, 40)
        end
        trackConn(btn.MouseButton1Click:Connect(function()
            setState(not getState())
            refresh()
        end))
        refresh()
    end
    makeButton("Auto Trade", 23, tradeEnabled, function(v)
        getgenv().AutoTradeEnabled = v
    end)
    -- Tombol baca state mentah, bukan auctionEnabled():
    -- auctionEnabled() butuh guiReady yang baru true
    -- setelah GUI selesai, jadi tombol selalu merah OFF
    -- di awal walau default ON (bug 17 Des).
    makeButton("Auto Auction", 57, function()
        return auctionAvailable
            and getgenv().AutoAuctionEnabled == true
    end, function(v)
        getgenv().AutoAuctionEnabled = v
    end)
end)
guiReady = guiOk
if not guiOk then
    getgenv().AutoAuctionEnabled = false
    warn("[" .. VERSION .. "] GUI gagal dibuat, "
        .. "Auto Auction dipaksa OFF.")
end
print("[" .. VERSION .. "] GUI toggle: "
    .. (guiOk and "muncul" or ("gagal: " .. tostring(guiErr)))
    .. ". Auto Auction default ON, cek preview antrian "
    .. "di log lalu nyalakan manual.")


-- ============================================================
-- BAGIAN 1: AUTO-ACCEPT TRADE
-- ============================================================

local function webhookUrl()
    local g = getgenv and getgenv()
    if g and type(g.TradeWebhookURL) == "string"
        and #g.TradeWebhookURL > 0 then
        return g.TradeWebhookURL
    end
    return nil
end

local function auctionWebhookUrl()
    local g = getgenv and getgenv()
    if g and type(g.AuctionWebhookURL) == "string"
        and #g.AuctionWebhookURL > 0 then
        return g.AuctionWebhookURL
    end
    return webhookUrl()
end

local UNIT_IMAGES = {
    soulking = {url = "https://i.imgur.com/VcjH5mn.png", title = "Soul King", soul = true},
    scsoulking = {url = "https://i.imgur.com/VcjH5mn.png", title = "Soul King", soul = true},
    moonfang = {url = "https://i.imgur.com/9o18yTi.png", title = "Final Moon Fang"},
    finalmoonfang = {url = "https://i.imgur.com/9o18yTi.png", title = "Final Moon Fang"},
    scmoonfang = {url = "https://i.imgur.com/9o18yTi.png", title = "Final Moon Fang"},
    herox = {url = "https://i.imgur.com/uzIYxrC.png", title = "Number One Hero"},
    numberonehero = {url = "https://i.imgur.com/uzIYxrC.png", title = "Number One Hero"},
    scherox = {url = "https://i.imgur.com/uzIYxrC.png", title = "Number One Hero"},
    lioness = {url = "https://i.imgur.com/DKplfrC.png", title = "Crimson Lioness"},
    crimsonlioness = {url = "https://i.imgur.com/DKplfrC.png", title = "Crimson Lioness"},
    sclioness = {url = "https://i.imgur.com/DKplfrC.png", title = "Crimson Lioness"},
}
local function soulKingMention()
    local g = getgenv and getgenv()
    if not g then return nil end
    local id = g.TradeSoulKingMention or g.DragonTDSummonMention
    if type(id) == "number" then return tostring(id) end
    if type(id) == "string" and #id > 0 then return id end
    return nil
end
local function unitImageFor(name)
    if type(name) ~= "string" then return nil end
    local key = string.lower(name):gsub("[%s_%-]", "")
    return UNIT_IMAGES[key]
end

local READY_DELAY = 4
local ACCEPT_DELAY = 1
local DEDUP_WINDOW = 5
local READY_REPRESS_GAP = 1.5
local WATCHDOG_TIMEOUT = 30
local lastFrom = {}
local queue = {}
local latestThem = nil

-- state trade yang lagi jalan (dipakai juga AutoList buat jeda)
local tradeOpen = false
local tradeOpened = false
local tradeOutcome = nil -- "closed" | "failed" | nil
local youReady = false
local themReady = false
local lastReadyPress = 0
local readyPressedAt = 0

local function log(...)
    print("[AutoAccept]", ...)
end

local function serialize(v, depth)
    depth = depth or 0
    if depth > 4 then
        return "..."
    end
    local t = type(v)
    if t == "table" then
        local parts = {}
        for k, val in pairs(v) do
            table.insert(parts, tostring(k) .. "=" .. serialize(val, depth + 1))
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    elseif t == "string" then
        return '"' .. v .. '"'
    else
        return tostring(v)
    end
end

local function timeNow()
    return os.date("%H:%M:%S")
end

local function extractItemNames(them)
    local names = {}
    if type(them) ~= "table" then
        return names
    end
    local function addName(v)
        if type(v) == "string" then
            if v ~= "" then
                table.insert(names, v)
            end
        elseif type(v) == "table" then
            local n = v.name or v.Name or v.displayName or v.id or v.Id or v.key or v.type or v.t
            if type(n) == "string" and n ~= "" then
                table.insert(names, n)
            else
                for _, val in pairs(v) do
                    if type(val) == "string" and val ~= "" then
                        table.insert(names, val)
                        break
                    end
                end
            end
        elseif typeof(v) == "Instance" then
            table.insert(names, v.Name)
        elseif type(v) == "number" then
            table.insert(names, "ID:" .. tostring(v))
        end
    end
    for _, cat in ipairs({"gear", "chars", "characters", "units", "fighters", "heroes", "pets", "eggs", "items", "tokens", "materials"}) do
        local t = them[cat]
        if type(t) == "table" then
            for _, item in pairs(t) do
                pcall(function()
                    addName(item)
                end)
            end
        end
    end
    return names
end

local webhookWarned = false
local function sendWebhook(fromName, fromId)
    task.spawn(function()
        if not stillCurrent() then return end
        local url = webhookUrl()
        if not url then
            if not webhookWarned then
                webhookWarned = true
                warn("[AutoAccept] getgenv().TradeWebhookURL belum di-set, "
                    .. "notif Discord nggak dikirim.")
            end
            latestThem = nil
            return
        end
        local ok, err = pcall(function()
            local names = extractItemNames(latestThem)
            local itemLine = #names > 0 and table.concat(names, ", ") or "(belum terdeteksi)"
            local itemField = #names > 0 and table.concat(names, "\n") or "(belum terdeteksi)"
            local ts = DateTime.now():ToIsoDate()
            local fromText = tostring(fromName) .. " (" .. tostring(fromId) .. ")"
            local hasSoulKing = false
            for _, n in ipairs(names) do
                local u = unitImageFor(n)
                if u and u.soul then hasSoulKing = true break end
            end
            local ping = ""
            if hasSoulKing then
                local mid = soulKingMention()
                if mid then ping = " <@" .. mid .. ">" end
            end
            local accountName = game:GetService("Players").LocalPlayer.Name
            local content = "Trade Diterima [" .. accountName .. "]" .. ping .. "\nDari: " .. fromText .. "\nItem: " .. itemLine .. "\nWaktu: " .. ts
            local embed = {
                title = "Trade Diterima ✅ [" .. accountName .. "]",
                color = 5763327,
                fields = {
                    {name = "Dari", value = fromText, inline = true},
                    {name = "Item", value = itemField, inline = true},
                    {name = "Waktu", value = ts, inline = false},
                },
                footer = {text = "Anime Pixel Legends • Auto-Accept"},
                timestamp = ts,
            }
            local embeds = {embed}
            local seenImg = {}
            for _, n in ipairs(names) do
                local u = unitImageFor(n)
                if u and not seenImg[u.url] then
                    seenImg[u.url] = true
                    table.insert(embeds, {
                        title = u.title,
                        color = 16766720,
                        image = {url = u.url},
                    })
                end
            end
            local body = HttpService:JSONEncode({content = content, embeds = embeds})
            local req = request or http_request or (syn and syn.request)
            if req then
                req({Url = url, Method = "POST", Headers = {["Content-Type"] = "application/json"}, Body = body})
            else
                HttpService:PostAsync(url, body, Enum.HttpContentType.ApplicationJson)
            end
        end)
        if not ok then
            warn("[AutoAccept] webhook gagal:", err)
        end
        latestThem = nil
    end)
end

-- Statistik AutoList persisten: disimpan ke file executor +
-- notif webhook tiap berhasil list, biar log kehapus pun
-- datanya nggak hilang.
local statsUserId = "unknown"
pcall(function()
    statsUserId = tostring(
        game:GetService("Players").LocalPlayer.UserId)
end)
local STATS_FILE = "AutoAuction_Stats_" .. statsUserId .. ".json"
local sessionSuccesses = 0
local pendingListingWait = false
local listStats = {
    successes = 0, processed = 0, throttle = 0,
    startedAt = os.time(),
    lastSuccessItem = "", lastSuccessAt = 0,
}
pcall(function()
    if isfile and readfile and isfile(STATS_FILE) then
        local decoded = HttpService:JSONDecode(readfile(STATS_FILE))
        if type(decoded) == "table" then
            -- Validasi tipe: file stats rusak/tipe salah
            -- tidak boleh membunuh script saat startup.
            for _, k in ipairs({"successes", "processed",
                "throttle", "startedAt", "lastSuccessAt"}) do
                if type(decoded[k]) == "number"
                    and decoded[k] >= 0 then
                    listStats[k] = decoded[k]
                end
            end
            if type(decoded.lastSuccessItem) == "string" then
                listStats.lastSuccessItem = decoded.lastSuccessItem
            end
        end
    end
end)
local function saveListStats()
    pcall(function()
        if writefile then
            writefile(STATS_FILE, HttpService:JSONEncode(listStats))
        end
    end)
end
-- processed = respons "full" + sukses (attempt yang
-- benar-benar diproses server); throttle = respons
-- wait/one thing/piece/timeout. Definisi sama untuk
-- mode sekuensial dan pipeline.
local function addListStats(processed, throttle)
    if not stillCurrent() then return end
    listStats.processed = listStats.processed
        + math.max(0, tonumber(processed) or 0)
    listStats.throttle = listStats.throttle
        + math.max(0, tonumber(throttle) or 0)
    saveListStats()
end
local function recordListSuccess(item, detail)
    if not stillCurrent() then return end
    sessionSuccesses = sessionSuccesses + 1
    pendingListingWait = true
    listStats.successes = listStats.successes + 1
    listStats.lastSuccessItem = item.name .. " (" .. item.id .. ")"
    listStats.lastSuccessAt = os.time()
    saveListStats()
    print("[AutoList] statistik: total berhasil "
        .. listStats.successes .. ", total terproses "
        .. listStats.processed .. ", total throttle "
        .. listStats.throttle .. ".")
    task.spawn(function()
        if not stillCurrent() then return end
        local url = auctionWebhookUrl()
        if not url then return end
        pcall(function()
            local accountName = game:GetService("Players")
                .LocalPlayer.Name
            local ts = DateTime.now():ToIsoDate()
            local content = "Auction Berhasil List [" .. accountName
                .. "]\nItem: " .. item.name .. " (" .. item.id
                .. ")\n" .. detail
                .. "\nTotal berhasil: " .. listStats.successes
                .. "\nWaktu: " .. ts
            local body = HttpService:JSONEncode({
                content = content,
                embeds = {{
                    title = "Auction Berhasil List 🏆 ["
                        .. accountName .. "]",
                    color = 16766720,
                    fields = {
                        {name = "Item",
                         value = item.name .. " (" .. item.id .. ")",
                         inline = true},
                        {name = "Total berhasil",
                         value = tostring(listStats.successes),
                         inline = true},
                        {name = "Detail", value = detail,
                         inline = false},
                        {name = "Waktu", value = ts, inline = false},
                    },
                    footer = {text = "Anime Pixel Legends • " .. VERSION},
                    timestamp = ts,
                }},
            })
            local req = request or http_request
                or (syn and syn.request)
            if req then
                req({Url = url, Method = "POST",
                    Headers = {["Content-Type"]
                        = "application/json"}, Body = body})
            else
                HttpService:PostAsync(url, body,
                    Enum.HttpContentType.ApplicationJson)
            end
        end)
    end)
end
print("[AutoList] statistik tersimpan: berhasil "
    .. listStats.successes .. ", terproses "
    .. listStats.processed .. ", throttle "
    .. listStats.throttle
    .. (listStats.lastSuccessAt > 0
        and (", terakhir berhasil " .. listStats.lastSuccessItem)
        or "") .. ".")

local function pressReady()
    if not tradeOpen then return false end
    local now = tick()
    if now - lastReadyPress < READY_REPRESS_GAP then
        return false
    end
    lastReadyPress = now
    log(timeNow() .. " ready -> true")
    local ok, result = invokeWithTimeout(Trade, "ready", true)
    if not ok or (type(result) == "table"
        and result.ok == false) then
        warn("[AutoAccept] Invoke 'ready' gagal/ditolak:",
            tostring(result and result.msg or result))
        return false
    end
    readyPressedAt = now
    return true
end

local function acceptOne(fromId, fromName)
    tradeOpen = false
    tradeOpened = false
    tradeOutcome = nil
    youReady = false
    themReady = false
    readyPressedAt = 0
    log("trade request dari", fromName, "UserId", fromId, "- accept...")
    task.wait(ACCEPT_DELAY)
    if not stillCurrent() then return end
    log(timeNow() .. " yes -> " .. tostring(fromId))
    local ok, result = invokeWithTimeout(Trade, "yes", fromId)
    if not ok or (type(result) == "table"
        and result.ok == false) then
        warn("[AutoAccept] Invoke 'yes' gagal/ditolak:",
            tostring(result and result.msg or result))
        return
    end
    -- Ready TIDAK dipencet sebelum jendela trade kebuka.
    local openWait = 0
    while not tradeOpen and tradeOutcome == nil
        and openWait < 10 and stillCurrent() do
        task.wait(0.25)
        openWait = openWait + 0.25
    end
    if not tradeOpen then
        log("trade dari", fromName,
            "jendela tidak kebuka dalam 10 detik, skip ready")
        return
    end
    task.wait(READY_DELAY)
    if tradeOpen then pressReady() end
    local waited = 0
    local bothReadySince = nil
    while waited < WATCHDOG_TIMEOUT and stillCurrent() do
        if not tradeOpen then
            break
        end
        if themReady and readyPressedAt > 0 then
            if not bothReadySince then
                bothReadySince = tick()
            end
            if tick() - bothReadySince >= 3 then
                break
            end
        else
            bothReadySince = nil
        end
        task.wait(2)
        waited = waited + 2
        if tradeOpen and themReady and not youReady then
            pressReady()
        end
    end
    local outcomeWait = 0
    while tradeOpened and tradeOutcome == nil
        and outcomeWait < 10 and stillCurrent() do
        task.wait(0.5)
        outcomeWait = outcomeWait + 0.5
    end
    -- Decline/cancel/failed TIDAK dihitung selesai dan
    -- tidak webhook. Selesai hanya kalau outcome closed.
    local completed = tradeOpened and tradeOutcome == "closed"
    if completed then
        log("trade selesai dari", fromName)
        sendWebhook(fromName, fromId)
    else
        log("trade dari", fromName, "tidak selesai (outcome="
            .. tostring(tradeOutcome)
            .. ") — webhook tidak dikirim")
    end
    task.wait(1)
end

local TRADE_QUEUE_CAP = 20
local TRADE_QUEUE_EXPIRY = 30
task.spawn(function()
    while stillCurrent() do
        -- Buang request kedaluwarsa (>30 detik) dari depan.
        while #queue > 0
            and tick() - (queue[1].enqueuedAt or 0)
                > TRADE_QUEUE_EXPIRY do
            local stale = table.remove(queue, 1)
            log("trade request basi dibuang:", stale.fromName)
        end
        if #queue > 0 and tradeEnabled() then
            local item = table.remove(queue, 1)
            acceptOne(item.fromId, item.fromName)
        else
            task.wait(0.2)
        end
    end
end)

if getgenv().CombinedTradeConn then
    pcall(function() getgenv().CombinedTradeConn:Disconnect() end)
end
local whitelistWarned = false
getgenv().CombinedTradeConn = TradeEv.OnClientEvent:Connect(function(action, data)
    if not stillCurrent() then return end
    -- Log ringkas saja, tidak serialize penuh tiap update.
    if action ~= "update" and action ~= "changed"
        and action ~= "sync" then
        log(timeNow() .. " TradeEv " .. tostring(action))
    end
    if action == "open" or action == "opened"
        or action == "start" or action == "started" then
        tradeOpen = true
        tradeOpened = true
        tradeOutcome = nil
        youReady = false
        themReady = false
    elseif action == "closed" or action == "close"
        or action == "done" or action == "complete"
        or action == "completed" then
        tradeOpen = false
        tradeOutcome = "closed"
        youReady = false
        themReady = false
    elseif action == "failed" or action == "declined"
        or action == "cancel" or action == "cancelled"
        or action == "canceled" then
        tradeOpen = false
        tradeOutcome = "failed"
        youReady = false
        themReady = false
    elseif (action == "update" or action == "changed"
        or action == "sync") and type(data) == "table" then
        local them = data.them or data.partner or data.other
            or data.theirOffer
        if type(them) == "table" then
            latestThem = them
        end
        local yr = data.youReady
        if yr == nil then yr = data.selfReady end
        if yr == nil then yr = data.meReady end
        if yr ~= nil then youReady = yr end
        local tr = data.themReady
        if tr == nil then tr = data.partnerReady end
        if tr == nil then tr = data.otherReady end
        if tr ~= nil then themReady = tr end
        local changed = data.changed
        if tradeOpen and themReady and (not youReady or changed) then
            task.spawn(function()
                task.wait(0.5)
                if stillCurrent() then
                    pressReady()
                end
            end)
        end
    end
    if action ~= "request" and action ~= "invite"
        and action ~= "incoming" then
        return
    end
    if type(data) ~= "table" then
        return
    end
    local fromId = data.fromId or data.from_id or data.userId
        or data.UserId or data.senderId
    local fromName = data.from or data.fromName
        or data.senderName or "?"
    if type(fromId) ~= "number" then
        return
    end
    -- Whitelist opsional: table UserId->true. Kosong/nil =
    -- terima semua (perilaku lama) + warn sekali.
    local wl = getgenv().AutoTradeWhitelist
    if type(wl) == "table" and next(wl) ~= nil then
        if not wl[fromId] then
            log("trade dari", fromName,
                "ditolak: tidak di whitelist")
            return
        end
    elseif not whitelistWarned then
        whitelistWarned = true
        warn("[AutoAccept] AutoTradeWhitelist kosong, "
            .. "trade dari siapa pun diterima.")
    end
    local now = tick()
    if lastFrom[fromId] and now - lastFrom[fromId] < DEDUP_WINDOW then
        return
    end
    if #queue >= TRADE_QUEUE_CAP then
        log("queue trade penuh, request dibuang:", fromName)
        return
    end
    lastFrom[fromId] = now
    table.insert(queue, {fromId = fromId, fromName = fromName,
        enqueuedAt = now})
end)

log("jalan. nunggu trade request masuk via TradeEv...")
if not webhookUrl() then
    warn("[AutoAccept] getgenv().TradeWebhookURL belum di-set, "
        .. "notif Discord nggak akan dikirim.")
end

-- ============================================================
-- BAGIAN 2: AUTO-LIST AUCTION
-- ============================================================

-- ===== CONFIG (buyer via getgenv, divalidasi+clamp) =====
-- Contoh sebelum execute:
--   getgenv().AutoAuctionGearPrice = 1
--   getgenv().AutoAuctionUnitPrice = 110
--   getgenv().AutoAuctionHours = 0.25
--   getgenv().AutoAuctionKeepCount = 1  -- sisakan copy
--   getgenv().AutoAuctionBlacklist = {eq_tw_scythe=true}
--   getgenv().AutoAuctionMaxSuccess = 0 -- 0 = tanpa batas
--   getgenv().AutoAuctionMaxItemMinutes = 30
-- Soul King + Divine SELALU dikecualikan, config tidak
-- bisa meng-override pengecualian itu.
local function cfgNum(name, default, minV, maxV)
    local v = tonumber(getgenv()[name])
    if v == nil or v ~= v then return default end
    return math.clamp(v, minV, maxV)
end
local SECRET_RARITY = 7
local GEAR_PRICE = cfgNum("AutoAuctionGearPrice", 1, 1, 1000000)
local UNIT_PRICE = cfgNum("AutoAuctionUnitPrice", 110, 1, 1000000)
local HOURS = cfgNum("AutoAuctionHours", 0.25, 0.05, 72)
local KEEP_COUNT = math.floor(
    cfgNum("AutoAuctionKeepCount", 1, 0, 999))
local MAX_SUCCESS = math.floor(
    cfgNum("AutoAuctionMaxSuccess", 0, 0, 9999))
local MAX_ITEM_SECONDS = math.floor(
    cfgNum("AutoAuctionMaxItemMinutes", 30, 1, 240)) * 60
local WAIT_AFTER_SUCCESS = 16 * 60
local THROTTLE_PAUSE = 0
local RESCAN_WAIT = 1
local RELIST_GUARD = 20 * 60
local DATA_STALE_SECONDS = 120
local itemCooldownUntil = {}
local function isBlacklisted(id, t)
    local bl = getgenv().AutoAuctionBlacklist
    if type(bl) ~= "table" then return false end
    return bl[id] == true or (t ~= nil and bl[t] == true)
end
local function cooldownKey(item)
    return item.kind .. ":"
        .. tostring(item.kind == "gear" and item.t or item.id)
end
local function onCooldown(item)
    local untilT = itemCooldownUntil[cooldownKey(item)]
    return untilT ~= nil and os.time() < untilT
end
local UNIT_PRIORITY = {
    { key = "sc_herox",    rank = 4, name = "Number One Hero" },
    { key = "sc_moonfang", rank = 5, name = "Final Moon Fang" },
    { key = "sc_lioness",  rank = 6, name = "Crimson Lioness" },
}
-- ==================

local function requireShared(name)
    local shared = ReplicatedStorage:FindFirstChild("Shared")
    local mod = shared and shared:FindFirstChild(name)
    if mod and mod:IsA("ModuleScript") then
        local ok, result = pcall(require, mod)
        if ok and type(result) == "table" then
            return result
        end
    end
    return nil
end

local Meta = requireShared("Meta")
local Pets = requireShared("Pets")
print("[AutoList] Meta module: " .. (Meta and "ketemu" or "nggak ketemu")
    .. ", Pets module: " .. (Pets and "ketemu" or "nggak ketemu"))

local latestData = nil
local latestDataAt = 0
if getgenv().CombinedDataConn then
    pcall(function() getgenv().CombinedDataConn:Disconnect() end)
end
local dataShapeLogged = false
local function acceptDataPayload(...)
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if type(v) == "table" then
            if type(v.gear) == "table" then
                latestData = v
                latestDataAt = os.time()
                return true
            end
            for _, key in ipairs({"data", "playerData", "profile", "inventory"}) do
                local inner = v[key]
                if type(inner) == "table" and type(inner.gear) == "table" then
                    latestData = inner
                    latestDataAt = os.time()
                    return true
                end
            end
        end
    end
    if not dataShapeLogged then
        dataShapeLogged = true
        local keys = {}
        local first = select(1, ...)
        if type(first) == "table" then
            for k in pairs(first) do keys[#keys + 1] = tostring(k) end
        end
        warn("[AutoList] event Data diterima tapi bentuknya tidak "
            .. "dikenali (tidak ada .gear). Keys: "
            .. (#keys > 0 and table.concat(keys, ",") or tostring(first)))
    end
    return false
end
if DataRemote then
    print("[AutoList] Data remote: " .. DataRemote:GetFullName()
        .. (Resync and (", Resync: " .. Resync:GetFullName()
            .. " (" .. Resync.ClassName .. ")") or ", Resync: tidak ada"))
    getgenv().CombinedDataConn = DataRemote.OnClientEvent:Connect(function(...)
        acceptDataPayload(...)
    end)
end
-- Update game 16 Des: remote Data lama hilang, inventory
-- dibaca lewat modul Client.PlayerData (Get/Changed).
-- Terbukti live: Get() berisi .gear, Changed function.
local PlayerData = nil
do
    local ok, mod = pcall(function()
        return require(ReplicatedStorage:WaitForChild("Client", 5)
            :WaitForChild("PlayerData", 5))
    end)
    if ok and type(mod) == "table" and type(mod.Get) == "function" then
        PlayerData = mod
        local okGet, data = pcall(function() return PlayerData.Get() end)
        if okGet then acceptDataPayload(data) end
        print("[AutoList] PlayerData modul ketemu, data awal "
            .. (latestData and "diterima." or "belum ada."))
        if type(PlayerData.Changed) == "function" then
            -- Changed(callback): memanggil tanpa callback
            -- mendaftarkan listener nil dan spam warning
            -- (terbukti live 16 Des 23:33).
            pcall(function()
                getgenv().CombinedPDConn = PlayerData.Changed(function()
                    local okNow, now = pcall(function()
                        return PlayerData.Get()
                    end)
                    if okNow then acceptDataPayload(now) end
                end)
            end)
        end
    else
        warn("[AutoList] modul Client.PlayerData tidak ketemu.")
    end
end
local function dataIsStale()
    return latestData ~= nil
        and (os.time() - latestDataAt) > DATA_STALE_SECONDS
end

-- Tunggu jendela trade tutup, maks 120 detik.
local tradePauseDoneForEpisode = false
local function waitForTradeClosed()
    if not tradeOpen then
        tradePauseDoneForEpisode = false
        return
    end
    -- Jeda maksimal SEKALI per episode trade (30 detik).
    -- Dulu: tiap attempt nunggu 120 detik lagi kalau event
    -- closed kelewat, auction kelihatan stop total.
    if tradePauseDoneForEpisode then return end
    tradePauseDoneForEpisode = true
    print("[AutoList] trade terbuka, jeda spam maks 30 detik...")
    local waited = 0
    while tradeOpen and waited < 30 and stillCurrent()
        and auctionEnabled() do
        task.wait(0.5)
        waited = waited + 0.5
    end
    print("[AutoList] lanjut spam list (trade "
        .. (tradeOpen and "masih terbuka" or "selesai") .. ").")
end

local listedAt = {}

local function refreshData()
    if PlayerData then
        local ok, data = pcall(function() return PlayerData.Get() end)
        if ok and acceptDataPayload(data) then
            return true
        end
    end
    if Resync and Resync:IsA("RemoteEvent") then
        -- Minta server push ulang event Data.
        local ok = pcall(function() Resync:FireServer() end)
        return ok
    end
    if Resync and Resync:IsA("RemoteFunction") then
        local ok, result = invokeWithTimeout(Resync)
        if ok and type(result) == "table" then
            acceptDataPayload(result)
        end
        return ok and result ~= "timeout"
    end
    return false
end

local function waitForData(timeout)
    local start = os.clock()
    while not latestData and os.clock() - start < timeout do
        task.wait(0.2)
    end
    return latestData
end

local function gearName(gearData)
    if Meta and Meta.GearName then
        local ok, name = pcall(Meta.GearName, gearData)
        if ok and name then return tostring(name) end
    end
    return tostring(gearData.t)
end

local function gearRank(gearData)
    local t = string.lower(tostring(gearData.t))
    if string.find(t, "scythe", 1, true) then return 1 end
    if string.find(t, "maw", 1, true) then return 2 end
    if string.find(t, "staff", 1, true) then return 3 end
    return 7
end

local metaWarned = false
local petsWarned = false
local function isListableSecretGear(data, gearId, gearData)
    if type(gearData) ~= "table" then return false end
    -- Divine (r>=8) dan rarity lain tidak pernah di-list.
    if tonumber(gearData.r) ~= SECRET_RARITY then return false end
    local tLower = string.lower(tostring(gearData.t))
    if string.find(tLower, "soulking", 1, true)
        or string.find(tLower, "soul_king", 1, true) then
        return false
    end
    if isBlacklisted(gearId, gearData.t) then return false end
    -- FAIL-CLOSED: Meta hilang/error = gear tidak listable.
    if not Meta or not Meta.Wearer or not Meta.GearTradeable then
        if not metaWarned then
            metaWarned = true
            warn("[AutoList] Module Meta tidak lengkap, gear "
                .. "TIDAK di-list (fail-closed).")
        end
        return false
    end
    local okW, wearer = pcall(Meta.Wearer, data, gearId)
    if not okW then
        if not metaWarned then
            metaWarned = true
            warn("[AutoList] Meta.Wearer error, gear TIDAK "
                .. "di-list (fail-closed).")
        end
        return false
    end
    if wearer ~= nil and wearer ~= false then return false end
    if type(data.smithPending) == "table"
        and tostring(data.smithPending.id) == tostring(gearId) then
        return false
    end
    local okT, canTrade = pcall(Meta.GearTradeable, gearData)
    if not okT or canTrade ~= true then
        if not okT and not metaWarned then
            metaWarned = true
            warn("[AutoList] Meta.GearTradeable error, gear "
                .. "TIDAK di-list (fail-closed).")
        end
        return false
    end
    local lastListed = listedAt[gearId]
    if lastListed and os.time() - lastListed < RELIST_GUARD then
        return false
    end
    return true
end

local function unitOwned(data, key)
    -- FAIL-CLOSED: Pets hilang = unit dilewati + warn sekali.
    if not Pets or not Pets.Eggs then
        if not petsWarned then
            petsWarned = true
            warn("[AutoList] Module Pets tidak ketemu, unit "
                .. "Secret dilewati (fail-closed).")
        end
        return 0
    end
    local ok, owned = pcall(Pets.Eggs, data, key)
    if ok and type(owned) == "number" and owned > 0 then
        return math.floor(owned)
    end
    return 0
end

local function gearCopies(data, t)
    local n = 0
    for _, g in pairs(data.gear) do
        if type(g) == "table" and g.t == t
            and tonumber(g.r) == SECRET_RARITY then
            n = n + 1
        end
    end
    return n
end

-- Bangun antrian terurut prioritas. quiet=true tanpa log.
-- Preview (quiet=false) cuma ringkasan, tidak print
-- semua gear tiap rescan.
local staleWarnedAt = 0
local function scanQueue(quiet)
    if not auctionAvailable then return {} end
    if MAX_SUCCESS > 0 and sessionSuccesses >= MAX_SUCCESS then
        if not quiet then
            print("[AutoList] batas sukses sesi tercapai ("
                .. sessionSuccesses .. "/" .. MAX_SUCCESS
                .. "), antrian kosong.")
        end
        return {}
    end
    if not quiet or dataIsStale() or not latestData then
        local beforeAt = latestDataAt
        refreshData()
        -- Resync RemoteEvent cuma minta server push Data;
        -- tunggu sampai event-nya benar-benar datang.
        local waitStart = os.clock()
        while latestDataAt == beforeAt
            and os.clock() - waitStart < 3 do
            task.wait(0.2)
        end
    end
    local data = waitForData(10)
    if not data then
        if not quiet then
            print("[AutoList] data belum diterima.")
        end
        return {}
    end
    if dataIsStale() then
        if os.time() - staleWarnedAt > 60 then
            staleWarnedAt = os.time()
            warn("[AutoList] data inventory basi >"
                .. DATA_STALE_SECONDS
                .. " detik dan Resync gagal, antrian "
                .. "dikosongkan biar tidak spam item basi.")
        end
        return {}
    end
    local queue = {}
    local gearTotal = 0
    local queuedPerType = {}
    for gearId, gearData in pairs(data.gear) do
        if type(gearData) == "table" then
            gearTotal = gearTotal + 1
            if isListableSecretGear(data, gearId, gearData) then
                local item = {
                    kind = "gear",
                    id = gearId,
                    t = gearData.t,
                    name = gearName(gearData),
                    rank = gearRank(gearData),
                    price = GEAR_PRICE,
                }
                -- Keep-count: sisakan KEEP_COUNT copy per
                -- type; antre maksimal copies-keep.
                local copies = gearCopies(data, gearData.t)
                local already = queuedPerType[gearData.t] or 0
                if not onCooldown(item)
                    and already < math.max(0, copies - KEEP_COUNT) then
                    queuedPerType[gearData.t] = already + 1
                    queue[#queue + 1] = item
                end
            end
        end
    end
    local unitLog = {}
    for _, unit in ipairs(UNIT_PRIORITY) do
        local owned = unitOwned(data, unit.key)
        unitLog[#unitLog + 1] = unit.key .. " x" .. owned
        local item = {
            kind = "stack",
            id = unit.key,
            name = unit.name,
            rank = unit.rank,
            price = UNIT_PRICE,
        }
        if owned > KEEP_COUNT
            and not isBlacklisted(unit.key, unit.key)
            and not onCooldown(item) then
            queue[#queue + 1] = item
        end
    end
    table.sort(queue, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return tostring(a.id) < tostring(b.id)
    end)
    if not quiet then
        local names = {}
        for _, item in ipairs(queue) do
            names[#names + 1] = item.rank .. "." .. item.id
                .. "(" .. item.name .. " p=" .. item.price .. ")"
        end
        print("[AutoList] preview antrian (" .. #queue
            .. " item, gear total " .. gearTotal
            .. ", keep=" .. KEEP_COUNT
            .. ", durasi=" .. HOURS .. " jam): "
            .. (#names > 0 and table.concat(names, ", ")
                or "(kosong)"))
        print("[AutoList] unit Secret dimiliki: "
            .. table.concat(unitLog, ", "))
    end
    return queue
end

-- Validasi ulang item tepat sebelum spam: owned, rarity,
-- worn/tradeable (via isListable), blacklist, keep-count,
-- cooldown, data tidak basi.
local function validateItem(item)
    if not auctionAvailable then return false end
    if MAX_SUCCESS > 0 and sessionSuccesses >= MAX_SUCCESS then
        return false
    end
    if onCooldown(item) then return false end
    if isBlacklisted(item.id, item.t) then return false end
    if not latestData or dataIsStale() then
        refreshData()
        task.wait(1)
        if not latestData or dataIsStale() then return false end
    end
    if item.kind == "gear" then
        local g = latestData.gear[item.id]
        if type(g) ~= "table" then return false end
        if not isListableSecretGear(latestData, item.id, g) then
            return false
        end
        if gearCopies(latestData, g.t) <= KEEP_COUNT then
            return false
        end
        item.t = g.t
        item.price = GEAR_PRICE
        return true
    else
        if unitOwned(latestData, item.id) <= KEEP_COUNT then
            return false
        end
        item.price = UNIT_PRICE
        return true
    end
end

local function dumpSmall(value, depth)
    depth = depth or 0
    if type(value) ~= "table" then return tostring(value) end
    if depth >= 3 then return "<table>" end
    local parts = {}
    local count = 0
    for k, v in pairs(value) do
        count = count + 1
        if count > 20 then
            parts[#parts + 1] = "..."
            break
        end
        parts[#parts + 1] = tostring(k) .. "=" .. dumpSmall(v, depth + 1)
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end

local lastMineAt = 0
local function getMine()
    if not Auction then return nil end
    -- Bukti live 15 Des: server cuma proses "mine" sekali
    -- per ~10 detik, sisanya {ok=true, skipped=true}.
    -- Jaga jarak minimal 11 detik antar panggilan.
    local since = os.clock() - lastMineAt
    if lastMineAt > 0 and since < 11 then
        waitWhileCurrent(11 - since)
    end
    lastMineAt = os.clock()
    local ok, mine = invokeWithTimeout(Auction, "mine")
    if ok and type(mine) == "table" then
        return mine
    end
    return nil
end

local function hasActiveListing(mine)
    if not mine then return false end
    if mine.ok == false then return false end
    -- skipped = rate limit, bukan bukti kosong. Anggap
    -- tidak tahu: caller harus cek lagi, bukan lanjut.
    if mine.skipped then return true end
    for k, v in pairs(mine) do
        if k ~= "ok" and type(v) == "table" and next(v) ~= nil then
            return true
        end
        if k ~= "ok" and type(v) == "number" and v > 0 then
            return true
        end
    end
    return false
end

local function waitForNoActiveListing()
    local waited = 0
    while stillCurrent() and auctionEnabled() do
        local mine = getMine()
        print("[AutoList] mine: " .. dumpSmall(mine))
        if not hasActiveListing(mine) then
            return
        end
        if waited >= 20 * 60 then
            print("[AutoList] listing aktif >20 menit, lanjut spam aja.")
            return
        end
        print("[AutoList] masih ada listing aktif, cek lagi 15 detik...")
        for _ = 1, 3 do
            if not stillCurrent() or not auctionEnabled() then
                return
            end
            waitWhileCurrent(5)
        end
        waited = waited + 15
    end
end

local function invokeList(item)
    -- Timeout 10 detik via spawn+poll per frame.
    -- Trade-off latensi maks ~1 frame per attempt demi
    -- tidak hang selamanya kalau server tidak membalas.
    return invokeWithTimeoutSec(Auction, 3, "list",
            { id = item.id, k = item.kind, n = 1 },
            { p = item.price, h = HOURS })
end

local function itemStillOwned(item)
    if not latestData then return false end
    if item.kind == "gear" then
        return latestData.gear[item.id] ~= nil
    else
        return unitOwned(latestData, item.id) > 0
    end
end

-- Mode pipeline adaptif (default ON 120ms, matikan
-- dengan getgenv().AutoListPipelineMs = 0):
-- tembak percobaan tiap interval tanpa nunggu balasan,
-- supaya percobaan berikutnya nyampe server pas lock
-- percobaan sebelumnya lepas. Interval menyesuaikan
-- sendiri tiap 30 detik dari rasio throttle; kalau
-- terproses jeblok 2 window berturut-turut, fallback
-- ke mode sekuensial. Bukti live pipeline rotasi lebih
-- lambat, jadi sekuensial yang default.
local function pipelineSpam(item, intervalMs, rotateItems)
    local state = {
        fired = 0, processed = 0, throttle = 0,
        totalProcessed = 0, unknown = 0, success = false,
        rttTotal = 0, rttCount = 0, inFlight = 0,
        gone = false, preempted = false, checking = false,
        recorded = {}, flushed = false,
    }
    local function flushStats()
        if state.flushed then return end
        state.flushed = true
        addListStats(state.processed, state.throttle)
        state.processed, state.throttle = 0, 0
    end
    local bestInterval, bestRate = intervalMs, 0
    local direction = -1  -- mulai coba interval lebih rapat
    local startedAt = os.clock()
    local lastProgressLog = os.clock()
    local lastInventoryCheck = os.clock()
    local lastRotateRefresh = os.clock()
    local pausedInWindow = 0
    local lowWindows = 0
    rotateItems = rotateItems or {item}
    local rotateIdx = 0
    print("[AutoList] mode pipeline adaptif mulai "
        .. intervalMs .. "ms untuk " .. item.id
        .. " (" .. item.name .. "), rotasi "
        .. #rotateItems .. " item")

    while stillCurrent() and not state.success do
        if not auctionEnabled() then
            -- OFF = berhenti total, bukan nunggu di dalam.
            -- Nyalakan lagi = scan + validasi ulang dari awal.
            flushStats()
            return false
        end
        local pauseStart = os.clock()
        waitForTradeClosed()
        pausedInWindow = pausedInWindow
            + (os.clock() - pauseStart)
        if not stillCurrent() then flushStats() return false end
        if os.clock() - startedAt >= MAX_ITEM_SECONDS then
            -- Mode terus-menerus: batas item cuma reset timer,
            -- TIDAK cooldown/stop.
            print("[AutoList] pipeline item " .. item.id
                .. " sudah " .. math.floor(MAX_ITEM_SECONDS / 60)
                .. " menit, lanjut terus tanpa cooldown.")
            startedAt = os.clock()
        end
        if state.unknown >= 30 then
            print("[AutoList] pipeline 30 error tak dikenal, "
                .. "reset counter + lanjut spam (tanpa cooldown).")
            state.unknown = 0
        end

        if state.gone then flushStats() return false end
        if state.preempted then
            flushStats() return "preempted"
        end
        if os.clock() - lastRotateRefresh >= 5 then
            lastRotateRefresh = os.clock()
            local freshQueue = scanQueue(true)
            if #freshQueue > 0 then
                local fresh = {}
                local seenFresh = {}
                for _, q in ipairs(freshQueue) do
                    local key = q.kind == "gear"
                        and tostring(q.t) or q.id
                    if not seenFresh[key] and #fresh < 4 then
                        seenFresh[key] = true
                        table.insert(fresh, q)
                    end
                end
                if #fresh > 0 then rotateItems = fresh end
            end
        end
        if os.clock() - lastInventoryCheck >= 60
            and not state.checking then
            lastInventoryCheck = os.clock()
            state.checking = true
            task.spawn(function()
            if not stillCurrent() or not auctionEnabled() then
                state.checking = false
                return
            end
            refreshData()
            task.wait(1)
            if dataIsStale() then
                warn("[AutoList] data basi, refresh gagal; "
                    .. "spam tetap lanjut, cek lagi semenit lagi.")
                state.checking = false
                return
            end
            if not itemStillOwned(item) then
                local confirmedGone = true
                for _ = 1, 3 do
                    task.wait(2)
                    refreshData()
                    task.wait(1)
                    if itemStillOwned(item) then
                        confirmedGone = false
                        break
                    end
                    if item.kind == "gear" and latestData then
                        for gid, gdata in pairs(latestData.gear) do
                            if type(gdata) == "table"
                                and gdata.t == item.t
                                and isListableSecretGear(
                                    latestData, gid, gdata) then
                                print("[AutoList] ID gear ganti: "
                                    .. item.id .. " -> " .. gid
                                    .. ", lanjut spam ID baru.")
                                item.id = gid
                                item.name = gearName(gdata)
                                confirmedGone = false
                                break
                            end
                        end
                        if not confirmedGone then break end
                    end
                end
                if confirmedGone then
                    print("[AutoList] item " .. item.id
                        .. " beneran hilang dari inventory, "
                        .. "berhenti spam.")
                    state.gone = true
                    state.checking = false
                    return
                end
            end
            local queueNow = scanQueue(true)
            if queueNow[1] and queueNow[1].rank < item.rank then
                print("[AutoList] item prioritas lebih tinggi "
                    .. "masuk (" .. queueNow[1].id .. "), "
                    .. "pindah ke dia.")
                state.preempted = true
            end
            state.checking = false
            end)
        end

        if state.inFlight >= 3 then
            task.wait(0.02)
        else
        state.fired = state.fired + 1
        state.inFlight = state.inFlight + 1
        -- Rotasi item: percobaan bergantian antar item
        -- teratas, jadi lock "piece hilang" per item nggak
        -- buang percobaan. Item mana pun yang menang slot
        -- langsung ke-list.
        rotateIdx = rotateIdx % #rotateItems + 1
        local fireItem = rotateItems[rotateIdx]
        local snapshot = {
            id = fireItem.id, kind = fireItem.kind,
            price = fireItem.price, name = fireItem.name,
        }
        task.spawn(function()
            local fireAt = os.clock()
            local ok, result = invokeList(snapshot)
            state.inFlight = state.inFlight - 1
            if ok and type(result) == "table"
                and result.ok == true then
                -- Invoke in-flight yang telat sukses (termasuk
                -- setelah toggle OFF) tetap dicatat SEKALI
                -- per item + flag tunggu listing.
                state.success = true
                state.totalProcessed = state.totalProcessed + 1
                state.processed = state.processed + 1
                listedAt[snapshot.id] = os.time()
                if not state.recorded[snapshot.id] then
                    state.recorded[snapshot.id] = true
                    print("[AutoList] BERHASIL list " .. snapshot.id
                        .. " (" .. snapshot.name .. ") mode pipeline, "
                        .. state.totalProcessed .. " terproses, "
                        .. math.floor(os.clock() - startedAt)
                        .. " detik.")
                    recordListSuccess(snapshot, state.totalProcessed
                        .. " terproses mode pipeline, "
                        .. math.floor(os.clock() - startedAt)
                        .. " detik.")
                end
                return
            end
            if state.success then return end
            local msg = ""
            if ok and type(result) == "table" and result.msg then
                msg = string.lower(tostring(result.msg))
            end
            if string.find(msg, "full", 1, true) then
                state.processed = state.processed + 1
                state.totalProcessed = state.totalProcessed + 1
                state.unknown = 0
                state.rttTotal = state.rttTotal
                    + (os.clock() - fireAt) * 1000
                state.rttCount = state.rttCount + 1
            elseif result == "timeout"
                or string.find(msg, "wait", 1, true)
                or string.find(msg, "one thing", 1, true)
                or string.find(msg, "piece", 1, true)
                or string.find(msg, "already", 1, true)
                or string.find(msg, "active", 1, true)
                or string.find(msg, "cooldown", 1, true)
                or string.find(msg, "try again", 1, true)
                or string.find(msg, "too many", 1, true)
                or string.find(msg, "busy", 1, true) then
                state.throttle = state.throttle + 1
                state.unknown = 0
            else
                state.unknown = state.unknown + 1
                if state.unknown <= 3 then
                    print("[AutoList] pipeline error tak dikenal: "
                        .. dumpSmall(result))
                end
            end
        end)
        end

        if os.clock() - lastProgressLog >= 15 then
            local activeSecs = math.max(1,
                os.clock() - lastProgressLog - pausedInWindow)
            local rate = state.processed / activeSecs
            local avgRtt = state.rttCount > 0
                and math.floor(state.rttTotal / state.rttCount)
                or 0
            print("[AutoList] pipeline " .. item.id .. ": "
                .. state.fired .. " ditembak, "
                .. state.processed .. " terproses ("
                .. string.format("%.1f", rate) .. "/detik), "
                .. state.throttle .. " throttle, interval "
                .. intervalMs .. "ms, RTT rata-rata "
                .. avgRtt .. "ms.")
            -- Hill-climbing: kejar rate terproses tertinggi,
            -- bukan throttle terendah. Throttle tinggi nggak
            -- masalah selama terprosesnya naik.
            local answeredNow = state.processed + state.throttle
            local throttleRatio = answeredNow > 0
                and state.throttle / answeredNow or 0
            if throttleRatio > 0.8 then
                direction = 1
                intervalMs = math.min(150, intervalMs + 15)
            elseif rate >= bestRate then
                bestRate, bestInterval = rate, intervalMs
            else
                direction = -direction
                intervalMs = bestInterval
            end
            if throttleRatio <= 0.8 then
                intervalMs = math.clamp(
                    intervalMs + direction * 15, 70, 150)
            end
            -- Terproses jeblok terus? Balik sekuensial.
            if rate < 3 and state.fired > 50
                and os.clock() - startedAt >= 300 then
                lowWindows = lowWindows + 1
                if lowWindows >= 2 then
                    print("[AutoList] pipeline lebih lambat "
                        .. "dari sekuensial, fallback ke "
                        .. "sekuensial.")
                    flushStats()
                    return "fallback"
                end
            else
                lowWindows = 0
            end
            addListStats(state.processed, state.throttle)
            state.processed, state.throttle = 0, 0
            local freshQueue = scanQueue(true)
            if #freshQueue > 0 then
                local fresh = {}
                local seenFresh = {}
                for _, q in ipairs(freshQueue) do
                    local key = q.kind == "gear"
                        and tostring(q.t) or q.id
                    if not seenFresh[key] and #fresh < 4 then
                        seenFresh[key] = true
                        table.insert(fresh, q)
                    end
                end
                if #fresh > 0 then rotateItems = fresh end
            end
            lastProgressLog = os.clock()
            pausedInWindow = 0
            state.fired = 0
            state.rttTotal, state.rttCount = 0, 0
        end
        task.wait(intervalMs / 1000)
    end

    flushStats()
    return state.success
end

-- Return true (ke-list), false (abort/hilang), "preempted"
-- (ada item prioritas lebih tinggi masuk).
local function spamList(item)
    -- Validasi ulang tepat sebelum spam.
    if not validateItem(item) then
        print("[AutoList] item " .. item.id
            .. " tidak lolos validasi ulang, skip.")
        return false
    end
    print("[AutoList] mulai spam list " .. item.id
        .. " (" .. item.name .. ") p=" .. item.price
        .. " h=" .. HOURS)
    waitForNoActiveListing()
    if not stillCurrent() or not auctionEnabled() then
        return false
    end
    if not validateItem(item) then return false end

    -- Pipeline default ON 120ms: satu-satunya mode yang
    -- terbukti tembus listing 2x (versi lama). Matikan
    -- eksplisit dengan getgenv().AutoListPipelineMs = 0.
    -- Fallback otomatis ke sekuensial kalau rate jatuh.
    local pipelineMs = tonumber(getgenv().AutoListPipelineMs)
    if pipelineMs == nil then pipelineMs = 100 end
    if pipelineMs >= 30 then
        pipelineMs = math.clamp(pipelineMs, 30, 1000)
        local queueNow = scanQueue(true)
        local rotateItems = {}
        local seenIds = {}
        for _, q in ipairs(queueNow) do
            local key = q.kind == "gear" and tostring(q.t) or q.id
            if not seenIds[key] and #rotateItems < 4 then
                seenIds[key] = true
                table.insert(rotateItems, q)
            end
        end
        if #rotateItems == 0 then rotateItems = {item} end
        local pipelineResult = pipelineSpam(
            item, pipelineMs, rotateItems)
        if pipelineResult ~= "fallback" then
            return pipelineResult
        end
        if not validateItem(item) then return false end
        print("[AutoList] lanjut spam sekuensial " .. item.id)
    end

    local state = { checking = false, gone = false,
        preempted = false }
    local attempts = 0
    local seqProcessed, seqThrottle = 0, 0
    local function flushSeq()
        addListStats(seqProcessed, seqThrottle)
        seqProcessed, seqThrottle = 0, 0
    end
    local unknownErrors = 0
    local throttleSince = nil
    local startedAt = os.clock()
    local lastProgressLog = os.clock()
    local lastInventoryCheck = os.clock()

    while stillCurrent() do
        if not auctionEnabled() then
            flushSeq()
            return false
        end
        waitForTradeClosed()
        if not stillCurrent() then flushSeq() return false end
        if os.clock() - startedAt >= 300 then
            -- 5 menit sekuensial: balik ke pipeline (rescan
            -- langsung, tanpa cooldown) biar dua mode gantian
            -- terus, tidak ada yang stop lama.
            print("[AutoList] sekuensial 5 menit, gantian "
                .. "balik pipeline tanpa cooldown.")
            flushSeq()
            return "preempted"
        end
        attempts = attempts + 1
        local ok, result = invokeList(item)
        if ok and type(result) == "table" and result.ok == true then
            seqProcessed = seqProcessed + 1
            flushSeq()
            listedAt[item.id] = os.time()
            print("[AutoList] BERHASIL list " .. item.id
                .. " (" .. item.name .. ") setelah "
                .. attempts .. " percobaan, "
                .. math.floor(os.clock() - startedAt) .. " detik.")
            recordListSuccess(item, attempts
                .. " percobaan sekuensial, "
                .. math.floor(os.clock() - startedAt) .. " detik.")
            return true
        end

        local msg = ""
        if ok and type(result) == "table" and result.msg then
            msg = string.lower(tostring(result.msg))
        end

        if string.find(msg, "full", 1, true) then
            seqProcessed = seqProcessed + 1
            unknownErrors = 0
            throttleSince = nil
        elseif result == "timeout"
            or string.find(msg, "wait", 1, true)
            or string.find(msg, "one thing", 1, true)
            or string.find(msg, "piece", 1, true)
            or string.find(msg, "already", 1, true)
            or string.find(msg, "active", 1, true)
            or string.find(msg, "cooldown", 1, true)
            or string.find(msg, "try again", 1, true)
            or string.find(msg, "too many", 1, true)
            or string.find(msg, "busy", 1, true) then
            seqThrottle = seqThrottle + 1
            unknownErrors = 0
            -- Throttle BUKAN alasan jeda: langsung attempt
            -- berikutnya, terus-menerus kayak autoclicker.
            task.wait(THROTTLE_PAUSE)
        else
            unknownErrors = unknownErrors + 1
            if unknownErrors == 1 or unknownErrors % 30 == 0 then
                print("[AutoList] error tak dikenal x"
                    .. unknownErrors .. " spam " .. item.id
                    .. ", tetap lanjut. Terakhir: "
                    .. tostring(ok and result and result.msg or result))
            end
            if unknownErrors >= 30 then unknownErrors = 0 end
            task.wait(THROTTLE_PAUSE)
        end

        if os.clock() - lastProgressLog >= 15 then
            local windowSecs = os.clock() - lastProgressLog
            lastProgressLog = os.clock()
            print("[AutoList] spam click " .. item.id .. ": "
                .. attempts .. " percobaan, "
                .. math.floor(os.clock() - startedAt) .. " detik.")
            flushSeq()
        end

        if os.clock() - lastInventoryCheck >= 60
            and not state.checking then
            lastInventoryCheck = os.clock()
            state.checking = true
            task.spawn(function()
            if not stillCurrent() or not auctionEnabled() then
                state.checking = false
                return
            end
            refreshData()
            task.wait(1)
            if dataIsStale() then
                warn("[AutoList] data basi, refresh gagal; "
                    .. "spam tetap lanjut, cek lagi semenit lagi.")
                state.checking = false
                return
            end
            if not itemStillOwned(item) then
                -- Item hilang sesaat pas percobaan list: keluar
                -- inventory, langsung balik lagi kalau auction
                -- full, kadang ID-nya ganti. Jangan langsung
                -- abort; konfirmasi ulang tiap 2 detik, dan
                -- kalau ID ganti, pindah spam ke ID baru.
                local confirmedGone = true
                for _ = 1, 3 do
                    task.wait(2)
                    refreshData()
                    task.wait(1)
                    if itemStillOwned(item) then
                        confirmedGone = false
                        break
                    end
                    if item.kind == "gear" and latestData then
                        for gid, gdata in pairs(latestData.gear) do
                            if type(gdata) == "table"
                                and gdata.t == item.t
                                and isListableSecretGear(
                                    latestData, gid, gdata) then
                                print("[AutoList] ID gear ganti: "
                                    .. item.id .. " -> " .. gid
                                    .. ", lanjut spam ID baru.")
                                item.id = gid
                                item.name = gearName(gdata)
                                confirmedGone = false
                                break
                            end
                        end
                        if not confirmedGone then break end
                    end
                end
                if confirmedGone then
                    print("[AutoList] item " .. item.id
                        .. " beneran hilang dari inventory, "
                        .. "berhenti spam.")
                    state.gone = true
                    state.checking = false
                    return
                end
            end
            local queueNow = scanQueue(true)
            for _, queued in ipairs(queueNow) do
                if queued.rank < item.rank then
                    print("[AutoList] item prioritas lebih tinggi masuk: "
                        .. queued.id .. " (" .. queued.name
                        .. "), pindah dari " .. item.id .. ".")
                    state.preempted = true
                    break
                end
            end
            state.checking = false
            end)
        end
        if state.gone then flushSeq() return false end
        if state.preempted then
            flushSeq() return "preempted"
        end
    end
    flushSeq()
    return false
end

local function waitAfterSuccess()
    pendingListingWait = false
    local waited = 0
    local emptyChecks = 0
    while stillCurrent() and auctionEnabled()
        and waited < WAIT_AFTER_SUCCESS do
        -- Per 5 detik biar toggle OFF cepat berhenti polling.
        for _ = 1, 3 do
            if not stillCurrent() or not auctionEnabled() then
                return
            end
            waitWhileCurrent(5)
        end
        waited = waited + 15
        if waited >= 60 then
            local mine = getMine()
            if mine and not hasActiveListing(mine) then
                emptyChecks = emptyChecks + 1
                if emptyChecks >= 2 then
                    print("[AutoList] listing sudah nggak aktif "
                        .. "setelah " .. waited
                        .. " detik, lanjut lebih awal.")
                    return
                end
            else
                emptyChecks = 0
            end
        end
    end
end

print("[" .. VERSION .. "] AutoList siap. Prioritas: scythe > gun maw > jewel staff"
    .. " > sc_herox > sc_moonfang > sc_lioness > gear Secret lain."
    .. " Auction default ON, pipeline default ON.")

-- Main loop: queue dibangun ULANG tiap item (tidak iterasi
-- queue basi sampai habis). Saat OFF, preview antrian
-- dicetak berkala biar buyer bisa cek sebelum nyalakan.
local function runAuctionLoop()
    local lastPreviewAt = 0
    while stillCurrent() do
        if not auctionAvailable then
            waitWhileCurrent(30)
        elseif not auctionEnabled() then
            if os.clock() - lastPreviewAt >= 30 then
                lastPreviewAt = os.clock()
                scanQueue(false)
                print("[AutoList] Auto Auction OFF. "
                    .. "Nyalakan dari GUI kalau preview "
                    .. "di atas sudah benar.")
            end
            task.wait(0.5)
        elseif pendingListingWait then
            print("[AutoList] ada listing sukses yang belum "
                .. "ditunggu, nunggu listing selesai...")
            waitAfterSuccess()
        else
            local queue = scanQueue(false)
            if not stillCurrent() then break end
            if #queue == 0 then
                print("[AutoList] nggak ada item buat di-list. "
                    .. "scan ulang " .. RESCAN_WAIT
                    .. " detik lagi.")
                waitWhileCurrent(RESCAN_WAIT)
            else
                local item = queue[1]
                local result = spamList(item)
                if not stillCurrent() then break end
                if result == true then
                    print("[AutoList] nunggu listing selesai "
                        .. "sebelum item berikutnya...")
                    waitAfterSuccess()
                elseif result == "preempted" then
                    -- langsung scan ulang, queue dibangun baru
                elseif result == "unknown"
                    or result == "cooldown" then
                    print("[AutoList] item " .. item.id
                        .. " error/batas, scan ulang langsung "
                        .. "tanpa cooldown.")
                    waitWhileCurrent(RESCAN_WAIT)
                else
                    print("[AutoList] list " .. item.id
                        .. " gagal/abort, scan ulang "
                        .. RESCAN_WAIT .. " detik lagi.")
                    waitWhileCurrent(RESCAN_WAIT)
                end
            end
        end
    end
end

-- Supervisor: satu runtime error tidak mematikan AutoList
-- permanen. Error tercatat, restart dengan backoff.
task.spawn(function()
    local backoff = 1
    while stillCurrent() do
        local ok, err = pcall(runAuctionLoop)
        if not stillCurrent() then break end
        if ok then break end
        warn("[" .. VERSION .. "] AutoList error: "
            .. tostring(err) .. ". Restart dalam "
            .. backoff .. " detik.")
        waitWhileCurrent(backoff)
        backoff = math.min(5, backoff * 2)
    end
    print("[AutoList] versi lama berhenti (diganti execute baru).")
end)
