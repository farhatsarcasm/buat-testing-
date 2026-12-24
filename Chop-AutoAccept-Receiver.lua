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
    pcall(function() Trade:FireServer("answer", senderId, true) end)
    task.wait(2)
    for i = 1, 6 do
        print("[ChopAutoAccept] ready", i, WHITELIST[senderId])
        pcall(function()
            Trade:FireServer("ready", true, { chocolate = 0, points = 0 })
        end)
        task.wait(2)
    end
    busy[senderId] = nil
end

Trade.OnClientEvent:Connect(function(...)
    print("[ChopAutoAccept] event:", dump(...))
    local senderId = findSender({ ... })
    if senderId then
        task.spawn(acceptAndReady, senderId)
    end
end)

print("[ChopAutoAccept] jalan di", game.Players.LocalPlayer.Name,
    "- whitelist FARHATNIH, BRAINROT_LANN, farhatftnero")
