local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer
local Remotes = RS:WaitForChild("EggGame"):WaitForChild("Remotes")
local Travel = Remotes:WaitForChild("Travel")
local TreeChop = Remotes:WaitForChild("TreeChop")

local gui = Instance.new("ScreenGui")
gui.ResetOnSpawn = false
local label = Instance.new("TextLabel")
label.Size = UDim2.new(0, 180, 0, 34)
label.Position = UDim2.new(0.5, -90, 0, 12)
label.BackgroundColor3 = Color3.fromRGB(20,20,20)
label.BackgroundTransparency = 0.25
label.TextColor3 = Color3.new(1,1,1)
label.Text = "Fruit farm aktif"
label.TextSize = 14
label.Font = Enum.Font.GothamBold
label.Parent = gui
local logBox = Instance.new("TextLabel")
logBox.Size = UDim2.new(0.96, 0, 0, 180)
logBox.Position = UDim2.new(0.02, 0, 0, 52)
logBox.BackgroundColor3 = Color3.fromRGB(10,10,10)
logBox.BackgroundTransparency = 0.2
logBox.TextColor3 = Color3.new(1,1,1)
logBox.TextSize = 13
logBox.Font = Enum.Font.Code
logBox.TextXAlignment = Enum.TextXAlignment.Left
logBox.TextYAlignment = Enum.TextYAlignment.Top
logBox.TextWrapped = true
logBox.Text = "[FruitFarm] start"
logBox.Parent = gui
gui.Parent = player:WaitForChild("PlayerGui")
local lines = {"[FruitFarm] start"}
local function log(msg)
    lines[#lines+1] = "[FruitFarm] " .. tostring(msg)
    if #lines > 12 then table.remove(lines, 1) end
    logBox.Text = table.concat(lines, "\n")
    print("[FruitFarm]", msg)
end

local function root()
    local char = player.Character or player.CharacterAdded:Wait()
    return char:WaitForChild("HumanoidRootPart", 10), char:WaitForChild("Humanoid", 10)
end

local function tree()
    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj.Name == "Gravity Papaya Tree" then return obj end
    end
    return nil
end

local tried = {}
local function findPrompt()
    local best, bestDist = nil, 1e9
    local r = root()
    if not r then return nil end
    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj:IsA("ProximityPrompt") and obj.Enabled and not tried[obj] then
            local path = string.lower(obj:GetFullName())
            local action = string.lower(obj.ActionText or "")
            local object = string.lower(obj.ObjectText or "")
            if not action:find("pick") then
                -- skip pot prompt
            else
            local part = obj:FindFirstAncestorWhichIsA("BasePart") or (obj.Parent and obj.Parent:FindFirstChildWhichIsA("BasePart", true))
            if part then
                local d = (part.Position - r.Position).Magnitude
                if d < bestDist then best, bestDist = obj, d end
            end
            end
        end
    end
    return best
end

while true do
    log("travel Trees")
    pcall(function() Travel:FireServer("Trees") end)
    task.wait(2)
    local t = tree()
    log(t and "tree ketemu, chop" or "tree TIDAK ketemu")
    if t then
        for i = 1, 20 do
            pcall(function() TreeChop:FireServer(t) end)
            task.wait(0.4)
        end
    end
    task.wait(1)
    for i = 1, 30 do
        local prompt = findPrompt()
        if not prompt then log("prompt habis") break end
        tried[prompt] = true
        log("take: " .. prompt.ActionText .. " " .. prompt.ObjectText)
        local part = prompt:FindFirstAncestorWhichIsA("BasePart") or (prompt.Parent and prompt.Parent:FindFirstChildWhichIsA("BasePart", true))
        local r, hum = root()
        if r and hum and part then
            hum:MoveTo(part.Position)
            local t0 = tick()
            while (r.Position - part.Position).Magnitude > 6 and tick() - t0 < 15 do
                task.wait(0.25)
            end
            task.wait(0.3)
            if fireproximityprompt then
                pcall(fireproximityprompt, prompt)
            else
                prompt:InputHoldBegin()
                task.wait(prompt.HoldDuration + 0.2)
                prompt:InputHoldEnd()
            end
        end
        task.wait(0.5)
    end
    log("balik start")
    pcall(function() Travel:FireServer("Trees") end)
    task.wait(3)
end
