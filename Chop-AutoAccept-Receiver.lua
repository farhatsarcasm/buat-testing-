local ReplicatedStorage = game:GetService("ReplicatedStorage")
local EggGame = ReplicatedStorage:WaitForChild("EggGame", 10)
local Remotes = EggGame and EggGame:WaitForChild("Remotes", 10)
local Trade = Remotes and Remotes:WaitForChild("Trade", 10)
if not Trade then return end
local busy = {}
local enabled = true
local myId = game.Players.LocalPlayer.UserId
local gen = (getgenv().ChopTradeGen or 0) + 1
getgenv().ChopTradeGen = gen
local function alive() return getgenv().ChopTradeGen == gen end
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
    if not enabled or not alive() then return end
    local senderId = findSender({...})
    if not senderId or senderId == myId or busy[senderId] then return end
    busy[senderId] = true
    task.spawn(function()
        task.wait(5)
        if enabled and alive() then
            pcall(function() Trade:FireServer("answer", senderId, true) end)
            task.wait(1)
            for i = 1, 6 do
                if not enabled or not alive() then break end
                pcall(function() Trade:FireServer("ready", true, {chocolate=0, points=0}) end)
                task.wait(2)
            end
        end
        busy[senderId] = nil
    end)
end)
pcall(function()
    local gui = Instance.new("ScreenGui")
    gui.ResetOnSpawn = false
    local label = Instance.new("TextButton")
    label.Size = UDim2.new(0,150,0,34)
    label.Position = UDim2.new(0.5,-75,0,12)
    label.BackgroundColor3 = Color3.fromRGB(20,20,20)
    label.BackgroundTransparency = 0.25
    label.TextColor3 = Color3.new(1,1,1)
    label.Text = "Trade: ON"
    label.TextSize = 14
    label.Font = Enum.Font.GothamBold
    label.Parent = gui
    label.MouseButton1Click:Connect(function()
        enabled = not enabled
        label.Text = enabled and "Trade: ON" or "Trade: OFF"
        label.BackgroundColor3 = enabled and Color3.fromRGB(20,120,40) or Color3.fromRGB(140,30,30)
    end)
    label.BackgroundColor3 = Color3.fromRGB(20,120,40)
    gui.Parent = game.Players.LocalPlayer:WaitForChild("PlayerGui")
end)
print("[ChopAutoAccept] v1 jalan")
