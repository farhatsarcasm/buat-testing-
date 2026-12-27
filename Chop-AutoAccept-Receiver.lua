-- Chop a Tree and Grow an Egg - Auto Accept Receiver (capaytap4)
-- Remote terverifikasi dari capture Shady 2026-12-24:
--   Trade:FireServer("answer", <senderUserId>, true)  -- accept request
--   Trade:FireServer("ready", true, {chocolate=0, points=0}) -- confirm
-- Hanya accept dari whitelist UserId di bawah.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local EggGame = ReplicatedStorage:WaitForChild("EggGame", 10)
local Remotes = EggGame and EggGame:WaitForChild("Remotes", 10)
local Trade = Remotes and Remotes:WaitForChild("Trade", 10)
if not Trade then warn("[ChopAutoAccept] Remote Trade tidak ketemu") return end

local WHITELIST = {
    [2898053742] = "FARHATNIH",
    [8752164591] = "BRAINROT_LANN",
    [3351943858] = "farhatftnero",
}
local WHITELIST_NAMES = {
    farhatnih = 2898053742,
    brainrot_lann = 8752164591,
    farhatftnero = 3351943858,
}

local busy = {}
local ACCEPT_DELAY = 1.5
local READY_DELAY = 1.5
local opponentReady = {}

local function popup()
    local gui = Instance.new("ScreenGui")
    gui.Name = "ChopTradePopup"
    gui.ResetOnSpawn = false
    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(0, 150, 0, 34)
    label.Position = UDim2.new(0.5, -75, 0, 12)
    label.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
    label.BackgroundTransparency = 0.25
    label.TextColor3 = Color3.fromRGB(255, 255, 255)
    label.Text = "Trade aktif"
    label.TextSize = 14
    label.Font = Enum.Font.GothamBold
    label.Parent = gui
    gui.Parent = game.Players.LocalPlayer:WaitForChild("PlayerGui")
end
pcall(popup)

local function scanReady(value, depth)
    depth = depth or 0
    if depth > 5 then return false end
    if typeof(value) == "table" then
        for k, v in pairs(value) do
            local key = string.lower(tostring(k))
            if (key:find("ready") or key:find("accept")) and v == true then return true end
            if scanReady(v, depth + 1) then return true end
        end
    end
    return false
end

local function findSender(value, depth)
    depth = depth or 0
    if depth > 4 then return nil end
    local t = typeof(value)
    if t == "number" and WHITELIST[value] then return value end
    if t == "string" then
        local id = WHITELIST_NAMES[string.lower(value)]
        if id then return id end
    end
    if t == "Instance" and value:IsA("Player") and WHITELIST[value.UserId] then
        return value.UserId
    end
    if t == "table" then
        for k, v in pairs(value) do
            local found = findSender(k, depth + 1) or findSender(v, depth + 1)
            if found then return found end
        end
    end
    return nil
end

local function dump(...)
    local parts = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        parts[#parts + 1] = typeof(v) .. ":" .. tostring(v)
    end
    return table.concat(parts, ", ")
end

local function acceptAndReady(senderId)
    if busy[senderId] then return end
    busy[senderId] = true
    print("[ChopAutoAccept] accept dari", WHITELIST[senderId], senderId)
    task.wait(ACCEPT_DELAY)
    pcall(function() Trade:FireServer("answer", senderId, true) end)
    local waited = 0
    while not opponentReady[senderId] and waited < 60 do
        task.wait(0.25)
        waited = waited + 0.25
    end
    task.wait(READY_DELAY)
    for i = 1, 6 do
        print("[ChopAutoAccept] ready", i, WHITELIST[senderId])
        pcall(function()
            Trade:FireServer("ready", true, { chocolate = 0, points = 0 })
        end)
        task.wait(2)
    end
    busy[senderId] = nil
    opponentReady[senderId] = nil
end

Trade.OnClientEvent:Connect(function(...)
    print("[ChopAutoAccept] event:", dump(...))
    local senderId = findSender({ ... })
    if senderId and scanReady({ ... }) then
        opponentReady[senderId] = true
    end
    if senderId then
        task.spawn(acceptAndReady, senderId)
    end
end)

print("[ChopAutoAccept] jalan di", game.Players.LocalPlayer.Name,
    "- whitelist FARHATNIH, BRAINROT_LANN, farhatftnero")
