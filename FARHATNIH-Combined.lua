--[[
    FARHATNIH Combined — Anime Pixel Legends
    ============================================================
    SATU script, dua kerjaan jalan bersamaan:
      1. Auto-accept trade (dari v12): terima trade farm,
         ready berulang, webhook embed + gambar unit Secret,
         Soul King ngetag.
      2. Auto-list auction: list gear Secret + unit Secret
         sesuai prioritas scythe > gun maw > jewel staff >
         sc_herox > sc_moonfang > sc_lioness > gear Secret
         lain. Spam list sekuensial rapat, jeda pas jendela
         trade terbuka.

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

-- Generation token: execute ulang mengganti versi lama.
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

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Trade = Remotes:WaitForChild("Trade")
local TradeEv = Remotes:WaitForChild("TradeEv")
local Auction = Remotes:WaitForChild("Auction")
local DataRemote = Remotes:WaitForChild("Data")
local Resync = Remotes:FindFirstChild("Resync")
-- Toggle GUI kecil: hijau = ON, merah = OFF.
if getgenv().AutoTradeEnabled == nil then
    getgenv().AutoTradeEnabled = true
end
if getgenv().AutoAuctionEnabled == nil then
    getgenv().AutoAuctionEnabled = true
end
local function tradeEnabled()
    return getgenv().AutoTradeEnabled ~= false
end
local function auctionEnabled()
    return getgenv().AutoAuctionEnabled ~= false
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
    handle.Text = "FARHATNIH (geser)"
    handle.Active = true
    handle.Parent = frame
    local UserInputService = game:GetService("UserInputService")
    local RunService = game:GetService("RunService")
    local dragging, dragInput, dragStart, frameStart =
        false, nil, nil, nil
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragInput = input
            dragStart = input.Position
            frameStart = frame.Position
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
            dragInput = nil
        end
    end)
    -- Poll posisi jari tiap frame: event TouchMoved/InputChanged
    -- di executor HP sering nggak nyampe atau InputObject-nya
    -- beda identitas, jadi jangan bergantung ke event gerakan.
    RunService.RenderStepped:Connect(function()
        if dragging and dragInput and dragStart and frameStart then
            if dragInput.UserInputState
                == Enum.UserInputState.End then
                dragging = false
                dragInput = nil
                return
            end
            local delta = dragInput.Position - dragStart
            frame.Position = UDim2.new(
                frameStart.X.Scale,
                frameStart.X.Offset + delta.X,
                frameStart.Y.Scale,
                frameStart.Y.Offset + delta.Y)
        end
    end)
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
        btn.MouseButton1Click:Connect(function()
            setState(not getState())
            refresh()
        end)
        refresh()
    end
    makeButton("Auto Trade", 23, tradeEnabled, function(v)
        getgenv().AutoTradeEnabled = v
    end)
    makeButton("Auto Auction", 57, auctionEnabled, function(v)
        getgenv().AutoAuctionEnabled = v
    end)
end)
print("[Combined] GUI toggle: "
    .. (guiOk and "muncul" or ("gagal: " .. tostring(guiErr))))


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
            local n = v.name or v.Name or v.displayName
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
    for _, cat in ipairs({"gear", "chars", "pets", "eggs"}) do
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
local STATS_FILE = "FARHATNIH_AutoList_Stats.json"
local listStats = {
    successes = 0, processed = 0, throttle = 0,
    startedAt = os.time(),
    lastSuccessItem = "", lastSuccessAt = 0,
}
pcall(function()
    if isfile and readfile and isfile(STATS_FILE) then
        local decoded = HttpService:JSONDecode(readfile(STATS_FILE))
        if type(decoded) == "table" then
            for k, v in pairs(decoded) do
                if listStats[k] ~= nil then listStats[k] = v end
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
local function addListStats(processed, throttle)
    listStats.processed = listStats.processed + (processed or 0)
    listStats.throttle = listStats.throttle + (throttle or 0)
    saveListStats()
end
local function recordListSuccess(item, detail)
    listStats.successes = listStats.successes + 1
    listStats.lastSuccessItem = item.name .. " (" .. item.id .. ")"
    listStats.lastSuccessAt = os.time()
    saveListStats()
    print("[AutoList] statistik: total berhasil "
        .. listStats.successes .. ", total terproses "
        .. listStats.processed .. ", total throttle "
        .. listStats.throttle .. ".")
    task.spawn(function()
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
                    footer = {text = "Anime Pixel Legends • Auto-List"},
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
    local now = tick()
    if now - lastReadyPress < READY_REPRESS_GAP then
        return false
    end
    lastReadyPress = now
    log(timeNow() .. " ready -> true")
    local ok, err = pcall(function()
        Trade:InvokeServer("ready", true)
    end)
    if not ok then
        warn("[AutoAccept] Invoke 'ready' gagal:", err)
        return false
    end
    readyPressedAt = now
    return true
end

local function acceptOne(fromId, fromName)
    tradeOpen = false
    tradeOpened = false
    youReady = false
    themReady = false
    readyPressedAt = 0
    log("trade request dari", fromName, "UserId", fromId, "- accept...")
    task.wait(ACCEPT_DELAY)
    log(timeNow() .. " yes -> " .. tostring(fromId))
    local ok, err = pcall(function()
        Trade:InvokeServer("yes", fromId)
    end)
    if not ok then
        warn("[AutoAccept] Invoke 'yes' gagal:", err)
        return
    end
    task.wait(READY_DELAY)
    pressReady()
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
    local completed = tradeOpened and (not tradeOpen or (themReady and readyPressedAt > 0))
    if completed then
        log("trade selesai dari", fromName)
        sendWebhook(fromName, fromId)
    else
        log("trade dari", fromName, "GAGAL selesai (timeout, masih kebuka) — webhook tidak dikirim")
    end
    task.wait(1)
end

task.spawn(function()
    while stillCurrent() do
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
getgenv().CombinedTradeConn = TradeEv.OnClientEvent:Connect(function(action, data)
    if not stillCurrent() then return end
    pcall(function()
        log(timeNow() .. " TradeEv " .. tostring(action) .. " " .. serialize(data))
    end)
    if action == "open" then
        tradeOpen = true
        tradeOpened = true
        youReady = false
        themReady = false
    elseif action == "closed" or action == "done"
        or action == "failed" or action == "declined" then
        tradeOpen = false
        youReady = false
        themReady = false
    elseif action == "update" and type(data) == "table" then
        if type(data.them) == "table" then
            latestThem = data.them
        end
        if data.youReady ~= nil then youReady = data.youReady end
        if data.themReady ~= nil then themReady = data.themReady end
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
    if action ~= "request" then
        return
    end
    if type(data) ~= "table" then
        return
    end
    local fromId = data.fromId
    local fromName = data.from or "?"
    if type(fromId) ~= "number" then
        return
    end
    local now = tick()
    if lastFrom[fromId] and now - lastFrom[fromId] < DEDUP_WINDOW then
        return
    end
    lastFrom[fromId] = now
    table.insert(queue, {fromId = fromId, fromName = fromName})
end)

log("jalan. nunggu trade request masuk via TradeEv...")
if not webhookUrl() then
    warn("[AutoAccept] getgenv().TradeWebhookURL belum di-set, "
        .. "notif Discord nggak akan dikirim.")
end

-- ============================================================
-- BAGIAN 2: AUTO-LIST AUCTION
-- ============================================================

-- ===== CONFIG =====
local SECRET_RARITY = 7
local GEAR_PRICE = 1
local UNIT_PRICE = 110
local HOURS = 0.25
local WAIT_AFTER_SUCCESS = 16 * 60
local THROTTLE_PAUSE = 0
local RESCAN_WAIT = 5
local INVOKE_TIMEOUT = 10
local RELIST_GUARD = 20 * 60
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
if getgenv().CombinedDataConn then
    pcall(function() getgenv().CombinedDataConn:Disconnect() end)
end
getgenv().CombinedDataConn = DataRemote.OnClientEvent:Connect(function(data)
    if type(data) == "table" and type(data.gear) == "table" then
        latestData = data
    end
end)

-- Tunggu jendela trade tutup, maks 120 detik.
local function waitForTradeClosed()
    if not tradeOpen then return end
    print("[AutoList] trade terbuka, jeda spam list...")
    local waited = 0
    while tradeOpen and waited < 120 and stillCurrent() do
        task.wait(0.5)
        waited = waited + 0.5
    end
    if tradeOpen then
        print("[AutoList] trade masih terbuka >120 detik, lanjut spam.")
        tradeOpen = false
    else
        print("[AutoList] trade selesai, lanjut spam list.")
    end
end

local listedAt = {}

local function refreshData()
    if Resync and Resync:IsA("RemoteFunction") then
        pcall(function() return Resync:InvokeServer() end)
    end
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

local function isListableSecretGear(data, gearId, gearData)
    if type(gearData) ~= "table" then return false end
    if tonumber(gearData.r) ~= SECRET_RARITY then return false end
    if Meta and Meta.Wearer then
        local ok, wearer = pcall(Meta.Wearer, data, gearId)
        if ok and wearer ~= nil then return false end
    end
    if data.smithPending and data.smithPending.id == gearId then
        return false
    end
    if Meta and Meta.GearTradeable then
        local ok, canTrade = pcall(Meta.GearTradeable, gearData)
        if ok and not canTrade then return false end
    end
    local lastListed = listedAt[gearId]
    if lastListed and os.time() - lastListed < RELIST_GUARD then
        return false
    end
    return true
end

local function unitOwned(data, key)
    if not Pets or not Pets.Eggs then return 0 end
    local ok, owned = pcall(Pets.Eggs, data, key)
    if ok and type(owned) == "number" then
        return owned
    end
    return 0
end

-- Bangun antrian terurut prioritas. quiet=true tanpa log.
local function scanQueue(quiet)
    if not quiet then
        refreshData()
        task.wait(1)
    end
    local data = waitForData(10)
    if not data then
        if not quiet then
            print("[AutoList] data belum diterima.")
        end
        return {}
    end
    local queue = {}
    local allGear = {}
    for gearId, gearData in pairs(data.gear) do
        if type(gearData) == "table" then
            allGear[#allGear + 1] = tostring(gearId) .. "="
                .. tostring(gearData.t) .. " r=" .. tostring(gearData.r)
            if isListableSecretGear(data, gearId, gearData) then
                queue[#queue + 1] = {
                    kind = "gear",
                    id = gearId,
                    t = gearData.t,
                    name = gearName(gearData),
                    rank = gearRank(gearData),
                    price = GEAR_PRICE,
                }
            end
        end
    end
    local unitLog = {}
    for _, unit in ipairs(UNIT_PRIORITY) do
        local owned = unitOwned(data, unit.key)
        unitLog[#unitLog + 1] = unit.key .. " x" .. owned
        if owned > 0 then
            queue[#queue + 1] = {
                kind = "stack",
                id = unit.key,
                name = unit.name,
                rank = unit.rank,
                price = UNIT_PRICE,
            }
        end
    end
    table.sort(queue, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return tostring(a.id) < tostring(b.id)
    end)
    if not quiet then
        table.sort(allGear)
        print("[AutoList] semua gear (" .. #allGear .. "): "
            .. table.concat(allGear, " | "))
        print("[AutoList] unit Secret dimiliki: "
            .. table.concat(unitLog, ", "))
        local names = {}
        for _, item in ipairs(queue) do
            names[#names + 1] = item.rank .. "." .. item.id
                .. "(" .. item.name .. ")"
        end
        print("[AutoList] antrian prioritas (" .. #queue .. "): "
            .. table.concat(names, ", "))
    end
    return queue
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

local function getMine()
    local ok, mine = pcall(function()
        return Auction:InvokeServer("mine")
    end)
    if ok and type(mine) == "table" then
        return mine
    end
    return nil
end

local function hasActiveListing(mine)
    if not mine then return false end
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
    while stillCurrent() do
        local mine = getMine()
        print("[AutoList] mine: " .. dumpSmall(mine))
        if not hasActiveListing(mine) then
            return
        end
        if waited >= 20 * 60 then
            print("[AutoList] listing aktif >20 menit, lanjut spam aja.")
            return
        end
        print("[AutoList] masih ada listing aktif, nunggu 60 detik...")
        waitWhileCurrent(60)
        waited = waited + 60
    end
end

local function invokeList(item)
    -- Panggil langsung tanpa spawn/polling: polling per frame
    -- nambah latensi tiap percobaan. Server selalu balas
    -- (full/throttle/berhasil) di semua log sejauh ini.
    return pcall(function()
        return Auction:InvokeServer("list",
            { id = item.id, k = item.kind, n = 1 },
            { p = item.price, h = HOURS })
    end)
end

local function itemStillOwned(item)
    if not latestData then return true end
    if item.kind == "gear" then
        return latestData.gear[item.id] ~= nil
    else
        return unitOwned(latestData, item.id) > 0
    end
end

-- Mode pipeline adaptif (default NYALA, mulai 150ms):
-- tembak percobaan tiap interval tanpa nunggu balasan,
-- supaya percobaan berikutnya nyampe server pas lock
-- percobaan sebelumnya lepas. Interval menyesuaikan
-- sendiri tiap 30 detik dari rasio throttle; kalau
-- terproses jeblok 2 window berturut-turut, fallback
-- ke mode sekuensial. Matikan via
-- getgenv().AutoListPipelineMs = 0, atau set angka
-- untuk interval awal tertentu.
local function pipelineSpam(item, intervalMs, rotateItems)
    local state = {
        fired = 0, processed = 0, throttle = 0,
        unknown = 0, success = false,
        rttTotal = 0, rttCount = 0, inFlight = 0,
        gone = false, preempted = false, checking = false,
    }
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
        while stillCurrent() and not auctionEnabled() do
            task.wait(0.5)
        end
        local pauseStart = os.clock()
        waitForTradeClosed()
        pausedInWindow = pausedInWindow
            + (os.clock() - pauseStart)
        if not stillCurrent() then return false end
        if state.unknown >= 30 then
            print("[AutoList] pipeline berhenti: 30 error "
                .. "tak dikenal.")
            return false
        end

        if state.gone then return false end
        if state.preempted then return "preempted" end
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
            refreshData()
            task.wait(1)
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

        if state.inFlight >= 4 then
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
            if state.success then return end
            if ok and type(result) == "table"
                and result.ok == true then
                state.success = true
                listedAt[snapshot.id] = os.time()
                print("[AutoList] BERHASIL list " .. snapshot.id
                    .. " (" .. snapshot.name .. ") mode pipeline, "
                    .. state.processed .. " terproses, "
                    .. math.floor(os.clock() - startedAt)
                    .. " detik.")
                recordListSuccess(snapshot, state.processed
                    .. " terproses mode pipeline, "
                    .. math.floor(os.clock() - startedAt)
                    .. " detik.")
                return
            end
            local msg = ""
            if ok and type(result) == "table" and result.msg then
                msg = string.lower(tostring(result.msg))
            end
            if string.find(msg, "full", 1, true) then
                state.processed = state.processed + 1
                state.unknown = 0
                state.rttTotal = state.rttTotal
                    + (os.clock() - fireAt) * 1000
                state.rttCount = state.rttCount + 1
            elseif result == "timeout"
                or string.find(msg, "wait", 1, true)
                or string.find(msg, "one thing", 1, true)
            or string.find(msg, "piece", 1, true) then
                state.throttle = state.throttle + 1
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
                intervalMs = math.min(300, intervalMs + 30)
            elseif rate >= bestRate then
                bestRate, bestInterval = rate, intervalMs
            else
                direction = -direction
                intervalMs = bestInterval
            end
            if throttleRatio <= 0.8 then
                intervalMs = math.clamp(
                    intervalMs + direction * 15, 50, 300)
            end
            -- Terproses jeblok terus? Balik sekuensial.
            if rate < 3 and state.fired > 50 then
                lowWindows = lowWindows + 1
                if lowWindows >= 2 then
                    print("[AutoList] pipeline lebih lambat "
                        .. "dari sekuensial, fallback ke "
                        .. "sekuensial.")
                    return "fallback"
                end
            else
                lowWindows = 0
            end
            addListStats(state.processed, state.throttle)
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
            state.fired, state.processed, state.throttle = 0, 0, 0
            state.rttTotal, state.rttCount = 0, 0
        end
        task.wait(intervalMs / 1000)
    end

    return state.success
end

-- Return true (ke-list), false (abort/hilang), "preempted"
-- (ada item prioritas lebih tinggi masuk).
local function spamList(item)
    print("[AutoList] mulai spam list " .. item.id
        .. " (" .. item.name .. ") p=" .. item.price
        .. " h=" .. HOURS)
    waitForNoActiveListing()
    if not stillCurrent() then return false end

    local pipelineMs = tonumber(getgenv().AutoListPipelineMs)
    if pipelineMs == nil then pipelineMs = 120 end
    if pipelineMs >= 30 then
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
        print("[AutoList] lanjut spam sekuensial " .. item.id)
    end

    local state = { checking = false, gone = false,
        preempted = false }
    local attempts = 0
    local reportedAttempts = 0
    local unknownErrors = 0
    local throttleSince = nil
    local startedAt = os.clock()
    local lastProgressLog = os.clock()
    local lastInventoryCheck = os.clock()

    while stillCurrent() do
        while stillCurrent() and not auctionEnabled() do
            task.wait(0.5)
        end
        waitForTradeClosed()
        if not stillCurrent() then return false end
        attempts = attempts + 1
        local ok, result = invokeList(item)
        if ok and type(result) == "table" and result.ok == true then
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
            unknownErrors = 0
            throttleSince = nil
        elseif result == "timeout"
            or string.find(msg, "wait", 1, true)
            or string.find(msg, "one thing", 1, true)
            or string.find(msg, "piece", 1, true) then
            unknownErrors = 0
            if not throttleSince then
                throttleSince = os.clock()
            end
            if os.clock() - throttleSince > 60 then
                print("[AutoList] throttle terus >60 detik, "
                    .. "cek listing aktif + jeda 5 detik.")
                waitForNoActiveListing()
                waitWhileCurrent(5)
                throttleSince = nil
            else
                task.wait(THROTTLE_PAUSE)
            end
        else
            unknownErrors = unknownErrors + 1
            if unknownErrors >= 30 then
                print("[AutoList] BERHENTI spam " .. item.id
                    .. ": error tak dikenal 30x, terakhir: "
                    .. tostring(ok and result and result.msg or result))
                return false
            end
            task.wait(THROTTLE_PAUSE)
        end

        if os.clock() - lastProgressLog >= 15 then
            local windowSecs = os.clock() - lastProgressLog
            lastProgressLog = os.clock()
            print("[AutoList] spam click " .. item.id .. ": "
                .. attempts .. " percobaan ("
                .. string.format("%.1f",
                    (attempts - reportedAttempts)
                    / math.max(1, windowSecs))
                .. "/detik), "
                .. math.floor(os.clock() - startedAt) .. " detik.")
            addListStats(attempts - reportedAttempts, 0)
            reportedAttempts = attempts
        end

        if os.clock() - lastInventoryCheck >= 60
            and not state.checking then
            lastInventoryCheck = os.clock()
            state.checking = true
            task.spawn(function()
            refreshData()
            task.wait(1)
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
        if state.gone then return false end
        if state.preempted then return "preempted" end
    end
    return false
end

local function waitAfterSuccess()
    local waited = 0
    local emptyChecks = 0
    while stillCurrent() and waited < WAIT_AFTER_SUCCESS do
        waitWhileCurrent(30)
        waited = waited + 30
        if waited >= 180 then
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

print("[AutoList] jalan. Prioritas: scythe > gun maw > jewel staff"
    .. " > sc_herox > sc_moonfang > sc_lioness > gear Secret lain.")

task.spawn(function()
    while stillCurrent() do
        while stillCurrent() and not auctionEnabled() do
            task.wait(0.5)
        end
        local queue = scanQueue(false)
        if not stillCurrent() then break end
        if #queue == 0 then
            print("[AutoList] nggak ada item buat di-list. scan ulang "
                .. RESCAN_WAIT .. " detik lagi.")
            waitWhileCurrent(RESCAN_WAIT)
        else
            local completedAll = true
            for i, item in ipairs(queue) do
                if not stillCurrent() then
                    completedAll = false
                    break
                end
                local result = spamList(item)
                if not stillCurrent() then
                    completedAll = false
                    break
                end
                if result == "preempted" then
                    completedAll = false
                    break  -- langsung scan ulang, tanpa nunggu
                end
                if result ~= true then
                    print("[AutoList] list " .. item.id
                        .. " gagal/abort, scan ulang "
                        .. RESCAN_WAIT .. " detik lagi.")
                    completedAll = false
                    waitWhileCurrent(RESCAN_WAIT)
                    break
                end
                if i < #queue then
                    print("[AutoList] nunggu listing selesai "
                        .. "sebelum item berikutnya...")
                    waitAfterSuccess()
                end
            end
            if completedAll and stillCurrent() then
                print("[AutoList] antrian selesai. nunggu "
                    .. "listing selesai, terus scan ulang.")
                waitAfterSuccess()
            end
        end
    end
    print("[AutoList] versi lama berhenti (diganti execute baru).")
end)
