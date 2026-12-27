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

local TARGET_MUT = { glitch=true, divine=true, nebula=true, astral=true }
local function fruitScore(fruit)
    local name = string.lower(fruit.Name)
    local mut = fruit:GetAttribute("Mutation")
    mut = mut and string.lower(tostring(mut)) or ""
    for m in pairs(TARGET_MUT) do
        if mut:find(m) or name:find(m) then return 1 end
    end
    if name:find("papaya") then return 2 end
    return nil
end
local function findFruit()
    local gf = workspace:FindFirstChild("GroundFruits")
    if not gf then return nil, nil end
    local r = root()
    local best, bestPrompt, bestScore, bestDist = nil, nil, 99, 1e9
    for _, fruit in ipairs(gf:GetChildren()) do
        local score = fruitScore(fruit)
        if score then
            local prompt = fruit:FindFirstChildWhichIsA("ProximityPrompt", true)
            local part = fruit:IsA("BasePart") and fruit or fruit:FindFirstChildWhichIsA("BasePart", true)
            if prompt and part and r then
                local d = (part.Position - r.Position).Magnitude
                if score < bestScore or (score == bestScore and d < bestDist) then
                    best, bestPrompt, bestScore, bestDist = fruit, prompt, score, d
                end
            end
        end
    end
    return best, bestPrompt
end

local Pathfinding = game:GetService("PathfindingService")
local function walkOnce(pos)
    local r, hum = root()
    if not r or not hum then return false end
    local path = Pathfinding:CreatePath({AgentRadius=2, AgentHeight=5, AgentCanJump=true, WaypointSpacing=4})
    local ok = pcall(function() path:ComputeAsync(r.Position, pos) end)
    if not ok or path.Status ~= Enum.PathStatus.Success then
        log("path gagal: " .. tostring(path.Status))
        return false
    end
    local wps = path:GetWaypoints()
    log("path ok " .. #wps .. " waypoint")
    for i, wp in ipairs(wps) do
        if wp.Action == Enum.PathWaypointAction.Jump then hum.Jump = true end
        hum:MoveTo(wp.Position)
        local t0 = tick()
        while (r.Position - wp.Position).Magnitude > 4 and tick() - t0 < 3 do task.wait(0.1) end
        if (r.Position - wp.Position).Magnitude > 6 then
            log("stuck waypoint " .. i .. "/" .. #wps)
            return false
        end
    end
    return true
end
local function walkTo(pos, timeout)
    for attempt = 1, 3 do
        if walkOnce(pos) then return true end
        local r, hum = root()
        if hum then hum.Jump = true end
        task.wait(0.3)
    end
    log("walk nyerah")
    return false
end
local function bankTarget()
    local plots = workspace:FindFirstChild("Plots")
    local plotId = player:GetAttribute("PlotId")
    if plots and plotId then
        local plot = plots:FindFirstChild("Plot" .. tostring(plotId))
        local base = plot and plot:FindFirstChild("Base")
        if base then
            local part = base:IsA("BasePart") and base or base:FindFirstChildWhichIsA("BasePart", true)
            if part then return part.Position end
        end
    end
    local r = root()
    return r and Vector3.new(r.Position.X, r.Position.Y, 200)
end

local function holdingFruit()
    local char = player.Character
    if not char then return false end
    for _, item in ipairs(char:GetChildren()) do
        if item:IsA("Tool") and string.lower(item.Name):find("papaya") then return true end
    end
    return false
end

while true do
    if holdingFruit() then
        log("masih bawa fruit, jalan balik area farm")
        local r = root()
        if r then walkTo(bankTarget(), 60) end
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum then hum:UnequipTools() end
        task.wait(2)
        continue
    end
    log("travel instan ke area farm")
    pcall(function() Travel:FireServer("Trees") end)
    task.wait(2)
    log("jalan ke last zone")
    local t = tree()
    log(t and "tree ketemu, chop" or "tree TIDAK ketemu")
    if t then
        local tp = t:IsA("BasePart") and t or t:FindFirstChildWhichIsA("BasePart", true)
        if tp then walkTo(tp.Position, 60) end
        local bad = {chopped=true, grown=true, broken=true, cut=true, fallen=true}
        local t0 = tick()
        while tick() - t0 < 25 do
            local state = t:GetAttribute("State")
            if state and bad[string.lower(tostring(state))] then break end
            pcall(function() TreeChop:FireServer(t) end)
            task.wait(0.4)
        end
    end
    task.wait(1)
    local fruit, prompt = findFruit()
    if fruit and prompt then
        log("take 1 " .. fruit.Name)
        local part = fruit:IsA("BasePart") and fruit or fruit:FindFirstChildWhichIsA("BasePart", true)
        if part and walkTo(part.Position, 20) then
            pcall(function() prompt.HoldDuration = 0 prompt.MaxActivationDistance = math.max(prompt.MaxActivationDistance, 30) end)
            task.wait(0.15)
            for i = 1, 3 do
                if fireproximityprompt then pcall(fireproximityprompt, prompt) end
                task.wait(0.2)
                if player.Character and player.Character:FindFirstChildWhichIsA("Tool") then break end
            end
            task.wait(1)
        end
        local r = root()
        if r then
            log("bawa fruit jalan balik area farm")
            walkTo(bankTarget(), 60)
            task.wait(1)
            local char = player.Character
            if char then
                local hum = char:FindFirstChildOfClass("Humanoid")
                if hum then hum:UnequipTools() end
            end
        end
    else
        log("fruit kosong")
    end
    task.wait(2)
end
