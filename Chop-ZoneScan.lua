local Players = game:GetService("Players")
local player = Players.LocalPlayer
local gui = Instance.new("ScreenGui")
gui.ResetOnSpawn = false
local box = Instance.new("TextLabel")
box.Size = UDim2.new(0.6,0,0.5,0)
box.Position = UDim2.new(0.2,0,0.25,0)
box.BackgroundColor3 = Color3.fromRGB(10,10,10)
box.BackgroundTransparency = 0.15
box.TextColor3 = Color3.new(1,1,1)
box.TextSize = 20
box.Font = Enum.Font.Code
box.TextXAlignment = Enum.TextXAlignment.Center
box.TextYAlignment = Enum.TextYAlignment.Center
box.TextWrapped = true
box.Parent = gui
gui.Parent = player:WaitForChild("PlayerGui")
local lines = {}
local function log(msg)
    lines[#lines+1] = tostring(msg)
    if #lines > 18 then table.remove(lines,1) end
    box.Text = table.concat(lines,"\n")
    print(msg)
end
local char = player.Character or player.CharacterAdded:Wait()
local hrp = char:WaitForChild("HumanoidRootPart")
local pos = hrp.Position
log(string.format("[WHEREAMI] X=%.1f Y=%.1f Z=%.1f PlotId=%s", pos.X,pos.Y,pos.Z,tostring(player:GetAttribute("PlotId"))))
for _, obj in ipairs(workspace:GetDescendants()) do
    if (obj:IsA("Model") or obj:IsA("Folder")) and obj.Name:match("Zone") then
        local ok,pivot = pcall(function() return obj:GetPivot().Position end)
        if ok then log(string.format("[ZONE] %s pivot=(%.1f,%.1f,%.1f)", obj:GetFullName(), pivot.X,pivot.Y,pivot.Z)) end
    end
end
local plots = workspace:FindFirstChild("Plots")
if plots then
    for _, plot in ipairs(plots:GetChildren()) do
        log("[PLOT] "..plot.Name.." owner="..tostring(plot:GetAttribute("Owner") or plot:GetAttribute("OwnerId") or plot:GetAttribute("PlotId")))
        local base = plot:FindFirstChild("Base")
        if base then
            local ok,pivot = pcall(function() return base:GetPivot().Position end)
            if ok then log(string.format("  Base pivot=(%.1f,%.1f,%.1f)", pivot.X,pivot.Y,pivot.Z)) end
        end
    end
else
    log("[PLOT] no workspace.Plots")
end
for _, obj in ipairs(workspace:GetDescendants()) do
    for _, kw in ipairs({"Safe","Bank","Home","Spawn","Deposit"}) do
        if obj.Name:find(kw) and (obj:IsA("BasePart") or obj:IsA("Model")) then
            local ok,pivot = pcall(function() return obj:GetPivot().Position end)
            if ok then log(string.format("[CANDIDATE] %s pivot=(%.1f,%.1f,%.1f)", obj:GetFullName(), pivot.X,pivot.Y,pivot.Z)) end
            break
        end
    end
end
log("[DONE] screenshot log ini v3")
