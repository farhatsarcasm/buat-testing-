--[[
    FARHATNIH Combined — Anime Pixel Legends
    ============================================================
    Auto-accept trade saja (auction manual):
      terima trade farm, ready berulang, webhook embed +
      gambar unit Secret, Soul King ngetag.

    Update game 2026-12-13: script tidak lagi bergantung
    ke remote Auction/Data/Resync, jadi perubahan atau
    penghapusan remote itu tidak bikin auto-trade macet
    sebelum GUI muncul. Nama remote dan field TradeEv
    dicari dengan beberapa alias yang aman.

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

-- Cari remote dengan timeout pendek + alias. Update game
-- bisa mindahin/mengganti nama folder remote; script jangan
-- menggantung selamanya di WaitForChild.
local function findRemote(names, className)
    local deadline = tick() + 15
    while tick() < deadline do
        local roots = {
            ReplicatedStorage:FindFirstChild("Remotes"),
            ReplicatedStorage:FindFirstChild("Remote"),
            ReplicatedStorage,
        }
        for _, root in ipairs(roots) do
            if root then
                for _, name in ipairs(names) do
                    local obj = root:FindFirstChild(name, root == ReplicatedStorage)
                    if obj and (not className or obj:IsA(className)) then
                        return obj
                    end
                end
            end
        end
        task.wait(0.25)
    end
    return nil
end

local Trade = findRemote({"Trade", "TradeRemote", "Trading"}, "RemoteFunction")
local TradeEv = findRemote({"TradeEv", "TradeEvent", "TradeEvents", "TradingEv"}, "RemoteEvent")
if not Trade or not TradeEv then
    warn("[Combined] Remote trade tidak ketemu setelah update game. "
        .. "Trade=" .. tostring(Trade) .. " TradeEv=" .. tostring(TradeEv))
    return
end
print("[Combined] Remote trade ketemu: " .. Trade:GetFullName()
    .. " + " .. TradeEv:GetFullName())
-- Toggle GUI kecil: hijau = ON, merah = OFF.
if getgenv().AutoTradeEnabled == nil then
    getgenv().AutoTradeEnabled = true
end
local function tradeEnabled()
    return getgenv().AutoTradeEnabled ~= false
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
    frame.Size = UDim2.new(0, 150, 0, 58)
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

-- state trade yang lagi jalan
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
    local act = string.lower(tostring(action or ""))
    pcall(function()
        log(timeNow() .. " TradeEv " .. tostring(action) .. " " .. serialize(data))
    end)
    if act == "open" or act == "opened" or act == "start" or act == "started" then
        tradeOpen = true
        tradeOpened = true
        youReady = false
        themReady = false
        if type(data) == "table" and type(data.them or data.partner or data.other) == "table" then
            latestThem = data.them or data.partner or data.other
        end
    elseif act == "closed" or act == "close" or act == "done"
        or act == "complete" or act == "completed"
        or act == "failed" or act == "declined"
        or act == "cancel" or act == "cancelled" or act == "canceled" then
        tradeOpen = false
        youReady = false
        themReady = false
    elseif (act == "update" or act == "changed" or act == "sync")
        and type(data) == "table" then
        local them = data.them or data.partner or data.other or data.theirOffer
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
    if act ~= "request" and act ~= "invite" and act ~= "incoming" then
        return
    end
    if type(data) ~= "table" then
        return
    end
    local fromId = data.fromId or data.from_id or data.userId
        or data.UserId or data.senderId
    local fromName = data.from or data.fromName
        or data.senderName or "?"
    if type(fromId) == "string" then
        fromId = tonumber(fromId)
    end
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
print("[Combined] auto-accept trade jalan. Auction manual.")
