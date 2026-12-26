-- Chop-FeedProbe: cari remote feed egg + GUI log lebar buat HP
-- Tombol: PROBE ulang, CLEAR log, _ minimize/disclose, X tutup

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LogService = game:GetService("LogService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui", 15)
if not playerGui then return end

local old = playerGui:FindFirstChild("ChopFeedProbeGui")
if old then old:Destroy() end

local gui = Instance.new("ScreenGui")
gui.Name = "ChopFeedProbeGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999
gui.Parent = playerGui

local frame = Instance.new("Frame")
frame.Name = "Panel"
frame.AnchorPoint = Vector2.new(0.5, 0)
frame.Position = UDim2.new(0.5, 0, 0, 8)
frame.Size = UDim2.new(0.96, 0, 0, 330)
frame.BackgroundColor3 = Color3.fromRGB(18, 18, 24)
frame.BackgroundTransparency = 0.05
frame.BorderSizePixel = 0
frame.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 12)
corner.Parent = frame

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -150, 0, 38)
title.Position = UDim2.new(0, 10, 0, 0)
title.BackgroundTransparency = 1
title.Text = "FEED PROBE LOG"
title.TextColor3 = Color3.fromRGB(255, 255, 255)
title.TextSize = 18
title.Font = Enum.Font.GothamBold
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = frame

local function makeButton(text, x, w, color)
	local b = Instance.new("TextButton")
	b.Text = text
	b.Position = UDim2.new(1, x, 0, 5)
	b.Size = UDim2.new(0, w, 0, 28)
	b.BackgroundColor3 = color
	b.TextColor3 = Color3.fromRGB(255, 255, 255)
	b.TextSize = 13
	b.Font = Enum.Font.GothamBold
	b.BorderSizePixel = 0
	b.AutoButtonColor = true
	b.Parent = frame
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 8)
	c.Parent = b
	return b
end

local probeBtn = makeButton("PROBE", -212, 62, Color3.fromRGB(35, 120, 70))
local clearBtn = makeButton("CLEAR", -144, 62, Color3.fromRGB(90, 90, 110))
local minBtn = makeButton("_", -76, 34, Color3.fromRGB(70, 70, 90))
local closeBtn = makeButton("X", -38, 34, Color3.fromRGB(160, 45, 45))

local scroll = Instance.new("ScrollingFrame")
scroll.Position = UDim2.new(0, 8, 0, 42)
scroll.Size = UDim2.new(1, -16, 1, -50)
scroll.BackgroundColor3 = Color3.fromRGB(10, 10, 14)
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 6
scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.Parent = frame

local logLabel = Instance.new("TextLabel")
logLabel.Size = UDim2.new(1, -8, 0, 0)
logLabel.Position = UDim2.new(0, 4, 0, 4)
logLabel.AutomaticSize = Enum.AutomaticSize.Y
logLabel.BackgroundTransparency = 1
logLabel.Text = ""
logLabel.TextColor3 = Color3.fromRGB(220, 255, 220)
logLabel.TextSize = 13
logLabel.Font = Enum.Font.Code
logLabel.TextXAlignment = Enum.TextXAlignment.Left
logLabel.TextYAlignment = Enum.TextYAlignment.Top
logLabel.TextWrapped = true
logLabel.Parent = scroll

local lines = {}
local function log(...)
	local parts = {}
	for i = 1, select("#", ...) do
		parts[i] = tostring(select(i, ...))
	end
	table.insert(lines, table.concat(parts, " "))
	if #lines > 300 then table.remove(lines, 1) end
	logLabel.Text = table.concat(lines, "\n")
	task.defer(function()
		scroll.CanvasPosition = Vector2.new(0, math.max(0, scroll.AbsoluteCanvasSize.Y - scroll.AbsoluteWindowSize.Y))
	end)
end

-- Drag panel dari title (HP + mouse)
local dragging, dragStart, startPos = false, nil, nil
title.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		dragging = true
		dragStart = input.Position
		startPos = frame.Position
	end
end)
UserInputService.InputChanged:Connect(function(input)
	if dragging and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseMovement) then
		local d = input.Position - dragStart
		frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		dragging = false
	end
end)

local minimized = false
minBtn.MouseButton1Click:Connect(function()
	minimized = not minimized
	scroll.Visible = not minimized
	frame.Size = minimized and UDim2.new(0.96, 0, 0, 42) or UDim2.new(0.96, 0, 0, 330)
	minBtn.Text = minimized and "+" or "_"
end)
closeBtn.MouseButton1Click:Connect(function() gui:Destroy() end)
clearBtn.MouseButton1Click:Connect(function() lines = {} logLabel.Text = "" end)

local function attrs(inst)
	local ok, t = pcall(function() return inst:GetAttributes() end)
	if not ok or type(t) ~= "table" then return "" end
	local keys = {}
	for k in pairs(t) do table.insert(keys, k) end
	table.sort(keys)
	local out = {}
	for _, k in ipairs(keys) do
		table.insert(out, k .. "=" .. tostring(t[k]))
	end
	return table.concat(out, ", ")
end

local function probe()
	log("=== REMOTES EggGame.Remotes ===")
	local eggGame = ReplicatedStorage:FindFirstChild("EggGame")
	local remotes = eggGame and eggGame:FindFirstChild("Remotes")
	if remotes then
		for _, v in ipairs(remotes:GetChildren()) do
			log(v.ClassName, v.Name)
		end
	else
		log("EggGame.Remotes TIDAK KETEMU")
	end

	log("=== TOOLS Backpack + Character ===")
	local containers = { player:FindFirstChild("Backpack"), player.Character }
	for _, c in ipairs(containers) do
		if c then
			for _, t in ipairs(c:GetChildren()) do
				if t:IsA("Tool") then
					log("[" .. c.Name .. "]", t.Name, "|", attrs(t))
				end
			end
		end
	end
	log("=== SELESAI, screenshot log ini ===")
end

probeBtn.MouseButton1Click:Connect(probe)

-- Tangkap print/warn game juga, biar log feed manual ikut masuk
local conn = LogService.MessageOut:Connect(function(msg, msgType)
	if msgType == Enum.MessageType.MessageWarning or msgType == Enum.MessageType.MessageError then
		log("[game]", msg)
	end
end)
gui.Destroying:Connect(function() if conn then conn:Disconnect() end end)

log("FeedProbe siap. Tekan PROBE, atau langsung feed 1 Papaya.")
probe()
