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
print("[Combined] auto-accept trade jalan. Auction manual.")
