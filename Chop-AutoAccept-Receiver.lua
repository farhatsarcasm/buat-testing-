local ReplicatedStorage = game:GetService("ReplicatedStorage")
local EggGame = ReplicatedStorage:WaitForChild("EggGame", 10)
local Remotes = EggGame and EggGame:WaitForChild("Remotes", 10)
local Trade = Remotes and Remotes:WaitForChild("Trade", 10)
if not Trade then return end
local busy = {}
local function findSender(v, d)
    d = d or 0
    if d > 4 then return nil end
    local t = typeof(v)
    if t == "number" and v > 1000 then return v end
    if t == "Instance" and v:IsA("Player") then return v.UserId end
    if t == "table" then
        for k, val in pairs(v) do
            local f = findSender(k, d+1) or findSender(val, d+1)
            if f then return f end
        end
    end
    return nil
end
Trade.OnClientEvent:Connect(function(...)
    local senderId = findSender({...})
    if not senderId or busy[senderId] then return end
    busy[senderId] = true
    task.spawn(function()
        pcall(function() Trade:FireServer("answer", senderId, true) end)
        task.wait(1)
        for i = 1, 6 do
            pcall(function() Trade:FireServer("ready", true, {chocolate=0, points=0}) end)
            task.wait(2)
        end
        busy[senderId] = nil
    end)
end)
print("[ChopAutoAccept] v1 jalan")
