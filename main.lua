local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local camera = Workspace.CurrentCamera
local playerGui = localPlayer:WaitForChild("PlayerGui")

local GUI_NAME = "XoxoHubGui"
local CONFIG_FILE = "xoxo_hub_config.json"
local HIGHLIGHT_NAME = "HumanoidESP"
local BILLBOARD_NAME = "HumanoidESPInfo"

local oldGui = playerGui:FindFirstChild(GUI_NAME)
if oldGui then
	oldGui:Destroy()
end

-- =========================
-- الإعدادات والحالات
-- =========================
local cfg = {
	-- ESP
	espEnabled = true,
	boxesEnabled = true,
	namesEnabled = true,
	distanceEnabled = true,
	healthEnabled = true,
	espNormalEnabled = true,
	espUniformEnabled = true,
	maxDistance = 1200,
	textSize = 13,
	-- AIM
	fovEnabled = true,
	wallCheckEnabled = true,
	fovRadius = 150,
	aimStrength = 0.05,
	noSpreadEnabled = false,
	noRecoilEnabled = false,
	-- CAR
	carGodmodeEnabled = false,
	-- MOVE
	noclipEnabled = false,
	carNoclipEnabled = false,
	groundFollowEnabled = false,
	platformEnabled = false,
	platformFollowsMe = true,
	surfaceMode = false,
	clickTpEnabled = false,
	downDepth = 20,
}

local function saveConfig()
	local ok, encoded = pcall(function()
		return HttpService:JSONEncode(cfg)
	end)
	if not ok then return end
	if writefile then pcall(writefile, CONFIG_FILE, encoded) end
	localPlayer:SetAttribute("XoxoHubConfig", encoded)
end

local function loadConfig()
	local raw: string? = nil
	if isfile and readfile and isfile(CONFIG_FILE) then
		local ok, content = pcall(readfile, CONFIG_FILE)
		if ok and type(content) == "string" then raw = content end
	end
	if not raw then
		local attr = localPlayer:GetAttribute("XoxoHubConfig")
		if type(attr) == "string" then raw = attr end
	end
	if not raw then return end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if ok and type(decoded) == "table" then
		for k, v in pairs(decoded) do
			if cfg[k] ~= nil and type(v) == type(cfg[k]) then
				cfg[k] = v
			end
		end
	end
end

loadConfig()

local connections: { RBXScriptConnection } = {}
local trackedTargets: { [Model]: { humanoid: Humanoid, part: BasePart } } = {}
local savedPlayerCollide: { [BasePart]: boolean } = {}
local savedCarCollide: { [BasePart]: boolean } = {}
local platformPart: Part? = nil
local platformY: number? = nil
local platformAngle = 0

-- =========================
-- دوال مساعدة
-- =========================
local function isExcludedModel(model: Instance): boolean
	if model == localPlayer.Character or (model.Name == localPlayer.Name and model.Parent == Workspace) then
		return true
	end
	if (model.Name == "NX3ML" or model.Name == "lmtuyung") and model.Parent == Workspace then
		return true
	end
	local rrNpcs = Workspace:FindFirstChild("RRNpcs")
	if rrNpcs and model:IsDescendantOf(rrNpcs) then
		return true
	end
	return false
end

local function getCurrentCar(): Model?
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.SeatPart then
		local car = humanoid.SeatPart:FindFirstAncestorOfClass("Model")
		if car and car ~= character then
			return car
		end
	end
	return nil
end

local function restoreTableCollide(tbl: { [BasePart]: boolean })
	for part, wasCollidable in pairs(tbl) do
		if part and part.Parent then
			part.CanCollide = wasCollidable
		end
	end
	table.clear(tbl)
end

local function destroyPlatform()
	if platformPart then
		platformPart:Destroy()
		platformPart = nil
	end
	platformY = nil
end

local function ensurePlatform(refPos: Vector3)
	if not platformPart or not platformPart.Parent then
		local p = Instance.new("Part")
		p.Name = "XoxoHubPlatform"
		p.Anchored = true
		p.CanCollide = true
		p.Size = Vector3.new(20, 1, 20)
		p.Transparency = 0.55
		p.Color = Color3.fromRGB(0, 170, 255)
		p.Material = Enum.Material.SmoothPlastic
		p.Parent = Workspace
		platformPart = p
		platformY = refPos.Y - 4
	end
end

-- =========================
-- نظام الـ ESP
-- =========================
local function removeESP(model: Model)
	local hl = model:FindFirstChild(HIGHLIGHT_NAME)
	if hl then hl:Destroy() end
	local bb = model:FindFirstChild(BILLBOARD_NAME)
	if bb then bb:Destroy() end
end

local function applyESP(humanoid: Humanoid, model: Model)
	if isExcludedModel(model) or humanoid.Health <= 0 then
		return
	end

	local targetPart = model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart")
	if not targetPart or not targetPart:IsA("BasePart") then
		return
	end

	trackedTargets[model] = { humanoid = humanoid, part = targetPart }

	if not cfg.espEnabled then
		removeESP(model)
		return
	end

	local hasUniform = model:FindFirstChild("RRUniform") ~= nil
	local targetColor: Color3? = nil
	if hasUniform and cfg.espUniformEnabled then
		targetColor = Color3.fromRGB(0, 130, 255)
	elseif not hasUniform and cfg.espNormalEnabled then
		targetColor = Color3.fromRGB(255, 50, 50)
	end

	if not targetColor then
		removeESP(model)
		return
	end

	-- Highlight
	if cfg.boxesEnabled then
		local hl = model:FindFirstChild(HIGHLIGHT_NAME) :: Highlight?
		if not hl then
			hl = Instance.new("Highlight")
			hl.Name = HIGHLIGHT_NAME
			hl.Adornee = model
			hl.OutlineColor = Color3.fromRGB(255, 255, 255)
			hl.FillTransparency = 0.5
			hl.OutlineTransparency = 0
			hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			hl.Parent = model
		end
		hl.FillColor = targetColor
	else
		local hl = model:FindFirstChild(HIGHLIGHT_NAME)
		if hl then hl:Destroy() end
	end

	-- BillboardGui (Name / Distance / Health)
	if cfg.namesEnabled or cfg.distanceEnabled or cfg.healthEnabled then
		local bb = model:FindFirstChild(BILLBOARD_NAME) :: BillboardGui?
		if not bb then
			bb = Instance.new("BillboardGui")
			bb.Name = BILLBOARD_NAME
			bb.Adornee = targetPart
			bb.Size = UDim2.fromOffset(200, 50)
			bb.StudsOffset = Vector3.new(0, 2.5, 0)
			bb.AlwaysOnTop = true
			bb.Parent = model

			local lbl = Instance.new("TextLabel")
			lbl.Name = "InfoLabel"
			lbl.Size = UDim2.fromScale(1, 1)
			lbl.BackgroundTransparency = 1
			lbl.Font = Enum.Font.GothamBold
			lbl.TextStrokeTransparency = 0.3
			lbl.TextYAlignment = Enum.TextYAlignment.Bottom
			lbl.Parent = bb
		end
		local lbl = bb:FindFirstChild("InfoLabel") :: TextLabel?
		if lbl then
			lbl.TextColor3 = targetColor
			lbl.TextSize = cfg.textSize
		end
	else
		local bb = model:FindFirstChild(BILLBOARD_NAME)
		if bb then bb:Destroy() end
	end

	humanoid.Died:Once(function()
		trackedTargets[model] = nil
		removeESP(model)
	end)

	model.Destroying:Once(function()
		trackedTargets[model] = nil
	end)
end

local function refreshAllESP()
	for _, desc in ipairs(Workspace:GetDescendants()) do
		if desc:IsA("Humanoid") then
			local model = desc.Parent
			if model and model:IsA("Model") then
				applyESP(desc, model)
			end
		end
	end
end

refreshAllESP()

table.insert(connections, Workspace.DescendantAdded:Connect(function(desc)
	if desc:IsA("Humanoid") then
		local model = desc.Parent
		if model and model:IsA("Model") then
			applyESP(desc, model)
		end
	end
end))

-- =========================
-- إنشاء الواجهة الرئيسية
-- =========================
local screenGui = Instance.new("ScreenGui")
screenGui.Name = GUI_NAME
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 999999
screenGui.Parent = playerGui

-- دائرة الـ FOV
local fovCircle = Instance.new("Frame")
fovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
fovCircle.Position = UDim2.fromScale(0.5, 0.5)
fovCircle.Size = UDim2.fromOffset(cfg.fovRadius * 2, cfg.fovRadius * 2)
fovCircle.BackgroundTransparency = 1
fovCircle.Visible = cfg.fovEnabled
fovCircle.Parent = screenGui

local fovCorner = Instance.new("UICorner")
fovCorner.CornerRadius = UDim.new(1, 0)
fovCorner.Parent = fovCircle

local fovStroke = Instance.new("UIStroke")
fovStroke.Color = Color3.fromRGB(255, 255, 255)
fovStroke.Thickness = 1.5
fovStroke.Transparency = 0.2
fovStroke.Parent = fovCircle

-- تنبيه اللون الأزرق أعلى الشاشة
local blueAlertLabel = Instance.new("TextLabel")
blueAlertLabel.AnchorPoint = Vector2.new(0.5, 0)
blueAlertLabel.Position = UDim2.new(0.5, 0, 0, 18)
blueAlertLabel.Size = UDim2.fromOffset(360, 34)
blueAlertLabel.BackgroundColor3 = Color3.fromRGB(15, 45, 110)
blueAlertLabel.BackgroundTransparency = 0.15
blueAlertLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
blueAlertLabel.Font = Enum.Font.GothamBold
blueAlertLabel.TextSize = 13
blueAlertLabel.Visible = false
blueAlertLabel.Parent = screenGui

local blueCorner = Instance.new("UICorner")
blueCorner.CornerRadius = UDim.new(0, 8)
blueCorner.Parent = blueAlertLabel

-- اللوحة الرئيسية
local panel = Instance.new("Frame")
panel.Position = UDim2.fromOffset(30, 90)
panel.Size = UDim2.fromOffset(440, 460)
panel.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
panel.BorderSizePixel = 0
panel.Parent = screenGui

local panelCorner = Instance.new("UICorner")
panelCorner.CornerRadius = UDim.new(0, 8)
panelCorner.Parent = panel

local panelStroke = Instance.new("UIStroke")
panelStroke.Color = Color3.fromRGB(60, 65, 75)
panelStroke.Thickness = 1
panelStroke.Parent = panel

-- شريط العنوان
local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -65, 0, 32)
title.Position = UDim2.fromOffset(12, 0)
title.BackgroundTransparency = 1
title.Text = "XOXO HUB [RightShift]"
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = Color3.fromRGB(100, 220, 160)
title.Font = Enum.Font.GothamBold
title.TextSize = 14
title.Parent = panel

local minimizeButton = Instance.new("TextButton")
minimizeButton.Position = UDim2.new(1, -56, 0, 5)
minimizeButton.Size = UDim2.fromOffset(22, 22)
minimizeButton.BackgroundColor3 = Color3.fromRGB(50, 50, 62)
minimizeButton.Text = "-"
minimizeButton.TextColor3 = Color3.fromRGB(255, 255, 255)
minimizeButton.Font = Enum.Font.GothamBold
minimizeButton.TextSize = 14
minimizeButton.Parent = panel
Instance.new("UICorner", minimizeButton).CornerRadius = UDim.new(0, 4)

local closeButton = Instance.new("TextButton")
closeButton.Position = UDim2.new(1, -28, 0, 5)
closeButton.Size = UDim2.fromOffset(22, 22)
closeButton.BackgroundColor3 = Color3.fromRGB(180, 50, 50)
closeButton.Text = "X"
closeButton.TextColor3 = Color3.fromRGB(255, 255, 255)
closeButton.Font = Enum.Font.GothamBold
closeButton.TextSize = 12
closeButton.Parent = panel
Instance.new("UICorner", closeCorner or closeButton).CornerRadius = UDim.new(0, 4)

-- شريط التابات (ESP | AIM | CAR | CONFIG | MOVE)
local tabBar = Instance.new("Frame")
tabBar.Position = UDim2.fromOffset(10, 34)
tabBar.Size = UDim2.new(1, -20, 0, 30)
tabBar.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
tabBar.BorderSizePixel = 0
tabBar.Parent = panel
Instance.new("UICorner", tabBar).CornerRadius = UDim.new(0, 6)

local tabLayout = Instance.new("UIListLayout")
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.Padding = UDim.new(0, 4)
tabLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
tabLayout.VerticalAlignment = Enum.VerticalAlignment.Center
tabLayout.Parent = tabBar

local tabNames = { "ESP", "AIM", "CAR", "CONFIG", "MOVE" }
local tabButtons: { [string]: TextButton } = {}
local tabPages: { [string]: ScrollingFrame } = {}
local currentTab = "ESP"

local function selectTab(name: string)
	currentTab = name
	for tName, btn in pairs(tabButtons) do
		local active = (tName == name)
		btn.BackgroundColor3 = active and Color3.fromRGB(35, 45, 40) or Color3.fromRGB(28, 28, 35)
		btn.TextColor3 = active and Color3.fromRGB(100, 230, 160) or Color3.fromRGB(180, 185, 195)
	end
	for tName, page in pairs(tabPages) do
		page.Visible = (tName == name)
	end
end

for _, tName in ipairs(tabNames) do
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(80, 24)
	btn.BackgroundColor3 = Color3.fromRGB(28, 28, 35)
	btn.Text = tName
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.Parent = tabBar
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 4)
	tabButtons[tName] = btn

	local page = Instance.new("ScrollingFrame")
	page.Position = UDim2.fromOffset(10, 70)
	page.Size = UDim2.new(1, -20, 1, -80)
	page.BackgroundTransparency = 1
	page.ScrollBarThickness = 5
	page.AutomaticCanvasSize = Enum.AutomaticSize.Y
	page.CanvasSize = UDim2.fromOffset(0, 0)
	page.Visible = false
	page.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = page

	tabPages[tName] = page
	btn.MouseButton1Click:Connect(function()
		selectTab(tName)
	end)
end

-- أدوات بناء العناصر داخل التابات
local function addSection(page: ScrollingFrame, text: string)
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -8, 0, 20)
	lbl.BackgroundTransparency = 1
	lbl.Text = text
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = Color3.fromRGB(90, 210, 150)
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 11
	lbl.Parent = page
end

local function addToggle(page: ScrollingFrame, text: string, key: string, onChanged: (() -> ())?)
	local row = Instance.new("TextButton")
	row.Size = UDim2.new(1, -8, 0, 32)
	row.BackgroundColor3 = Color3.fromRGB(28, 28, 35)
	row.Text = ""
	row.Parent = page
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 6)

	local lbl = Instance.new("TextLabel")
	lbl.Position = UDim2.fromOffset(10, 0)
	lbl.Size = UDim2.new(1, -60, 1, 0)
	lbl.BackgroundTransparency = 1
	lbl.Text = text
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = Color3.fromRGB(230, 230, 235)
	lbl.Font = Enum.Font.GothamSemibold
	lbl.TextSize = 12
	lbl.Parent = row

	local pill = Instance.new("Frame")
	pill.Position = UDim2.new(1, -46, 0.5, -9)
	pill.Size = UDim2.fromOffset(36, 18)
	pill.Parent = row
	Instance.new("UICorner", pill).CornerRadius = UDim.new(1, 0)

	local knob = Instance.new("Frame")
	knob.Size = UDim2.fromOffset(14, 14)
	knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	knob.Parent = pill
	Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

	local function refresh()
		local val = cfg[key] == true
		pill.BackgroundColor3 = val and Color3.fromRGB(60, 190, 120) or Color3.fromRGB(70, 70, 80)
		knob.Position = val and UDim2.fromOffset(20, 2) or UDim2.fromOffset(2, 2)
	end
	refresh()

	row.MouseButton1Click:Connect(function()
		cfg[key] = not cfg[key]
		refresh()
		saveConfig()
		if onChanged then onChanged() end
	end)

	return refresh
end

local function addSlider(page: ScrollingFrame, text: string, key: string, minVal: number, maxVal: number, decimals: number, onChanged: (() -> ())?)
	local box = Instance.new("Frame")
	box.Size = UDim2.new(1, -8, 0, 44)
	box.BackgroundColor3 = Color3.fromRGB(28, 28, 35)
	box.Parent = page
	Instance.new("UICorner", box).CornerRadius = UDim.new(0, 6)

	local lbl = Instance.new("TextLabel")
	lbl.Position = UDim2.fromOffset(10, 4)
	lbl.Size = UDim2.new(1, -20, 0, 16)
	lbl.BackgroundTransparency = 1
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextColor3 = Color3.fromRGB(230, 230, 235)
	lbl.Font = Enum.Font.GothamSemibold
	lbl.TextSize = 11
	lbl.Parent = box

	local bg = Instance.new("Frame")
	bg.Position = UDim2.fromOffset(10, 24)
	bg.Size = UDim2.new(1, -20, 0, 12)
	bg.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
	bg.Parent = box
	Instance.new("UICorner", bg).CornerRadius = UDim.new(1, 0)

	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = Color3.fromRGB(60, 190, 120)
	fill.Parent = bg
	Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)

	local function refresh()
		local val = cfg[key]
		local rel = math.clamp((val - minVal) / (maxVal - minVal), 0, 1)
		fill.Size = UDim2.fromScale(rel, 1)
		lbl.Text = string.format("%s: %." .. tostring(decimals) .. "f", text, val)
	end
	refresh()

	local dragging = false
	local function updateFromX(x: number)
		local rel = math.clamp((x - bg.AbsolutePosition.X) / bg.AbsoluteSize.X, 0, 1)
		local val = minVal + rel * (maxVal - minVal)
		if decimals == 0 then val = math.round(val) end
		cfg[key] = val
		refresh()
		if onChanged then onChanged() end
	end

	bg.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			updateFromX(input.Position.X)
		end
	end)
	table.insert(connections, UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			updateFromX(input.Position.X)
		end
	end))
	table.insert(connections, UserInputService.InputEnded:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			dragging = false
			saveConfig()
		end
	end))
end

local function addButton(page: ScrollingFrame, text: string, color: Color3, onClick: () -> ())
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -8, 0, 32)
	btn.BackgroundColor3 = color
	btn.Text = text
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 12
	btn.Parent = page
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
	btn.MouseButton1Click:Connect(onClick)
	return btn
end

-- =========================
-- Tab 1: ESP
-- =========================
local espPage = tabPages["ESP"]
addSection(espPage, "MASTER")
local refreshEspToggle = addToggle(espPage, "esp enabled [K]", "espEnabled", refreshAllESP)
addToggle(espPage, "boxes (highlight)", "boxesEnabled", refreshAllESP)
addToggle(espPage, "names", "namesEnabled", refreshAllESP)
addToggle(espPage, "distance", "distanceEnabled", refreshAllESP)
addToggle(espPage, "health", "healthEnabled", refreshAllESP)
addToggle(espPage, "normal esp (red)", "espNormalEnabled", refreshAllESP)
addToggle(espPage, "rruniform esp (blue)", "espUniformEnabled", refreshAllESP)
addSection(espPage, "RANGE")
addSlider(espPage, "max distance", "maxDistance", 100, 2000, 0)
addSlider(espPage, "text size", "textSize", 8, 24, 0, refreshAllESP)
addButton(espPage, "تحديث الـ ESP الآن (Refresh)", Color3.fromRGB(0, 120, 215), refreshAllESP)

-- =========================
-- Tab 2: AIM
-- =========================
local aimPage = tabPages["AIM"]
addSection(aimPage, "AIMBOT & FOV")
addToggle(aimPage, "fov aim (Right Click)", "fovEnabled", function()
	fovCircle.Visible = cfg.fovEnabled
end)
addToggle(aimPage, "wall check", "wallCheckEnabled")
addSlider(aimPage, "aim strength", "aimStrength", 0.005, 1.0, 3)
addSlider(aimPage, "fov size", "fovRadius", 50, 400, 0, function()
	fovCircle.Size = UDim2.fromOffset(cfg.fovRadius * 2, cfg.fovRadius * 2)
end)
addSection(aimPage, "WEAPON")
addToggle(aimPage, "no spread", "noSpreadEnabled")
addToggle(aimPage, "no recoil", "noRecoilEnabled")

-- =========================
-- Tab 3: CAR
-- =========================
local carPage = tabPages["CAR"]
addSection(carPage, "VEHICLE")
addToggle(carPage, "car godmode", "carGodmodeEnabled")
addButton(carPage, "rotate car -15", Color3.fromRGB(60, 85, 120), function()
	local car = getCurrentCar()
	if car then
		car:PivotTo(car:GetPivot() * CFrame.Angles(0, math.rad(-15), 0))
	end
end)
addButton(carPage, "rotate car +15", Color3.fromRGB(60, 85, 120), function()
	local car = getCurrentCar()
	if car then
		car:PivotTo(car:GetPivot() * CFrame.Angles(0, math.rad(15), 0))
	end
end)

-- =========================
-- Tab 4: CONFIG
-- =========================
local configPage = tabPages["CONFIG"]
addSection(configPage, "SERVER STATS")
local statsLabel = Instance.new("TextLabel")
statsLabel.Size = UDim2.new(1, -8, 0, 70)
statsLabel.BackgroundColor3 = Color3.fromRGB(28, 28, 35)
statsLabel.TextColor3 = Color3.fromRGB(220, 230, 240)
statsLabel.Font = Enum.Font.GothamBold
statsLabel.TextSize = 12
statsLabel.Text = "جاري الحساب..."
statsLabel.Parent = configPage
Instance.new("UICorner", statsLabel).CornerRadius = UDim.new(0, 6)

addSection(configPage, "SETTINGS")
addButton(configPage, "حفظ الإعدادات (Save Config)", Color3.fromRGB(40, 160, 80), saveConfig)

-- =========================
-- Tab 5: MOVE
-- =========================
local movePage = tabPages["MOVE"]
addSection(movePage, "COLLISION")
addToggle(movePage, "noclip", "noclipEnabled", function()
	if not cfg.noclipEnabled then restoreTableCollide(savedPlayerCollide) end
end)
addToggle(movePage, "noclip car too", "carNoclipEnabled", function()
	if not cfg.carNoclipEnabled then restoreTableCollide(savedCarCollide) end
end)
addToggle(movePage, "ground follow", "groundFollowEnabled")

addSection(movePage, "PLATFORM")
addToggle(movePage, "platform on", "platformEnabled", function()
	if not cfg.platformEnabled then destroyPlatform() end
end)
addToggle(movePage, "platform follows me", "platformFollowsMe")
addButton(movePage, "rotate platform -15", Color3.fromRGB(55, 70, 95), function()
	platformAngle -= 15
end)
addButton(movePage, "rotate platform +15", Color3.fromRGB(55, 70, 95), function()
	platformAngle += 15
end)

addSection(movePage, "ESCAPE")
addToggle(movePage, "surface (أقرب سطح فوقك)", "surfaceMode")
addButton(movePage, "tp up 40", Color3.fromRGB(0, 120, 215), function()
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local car = getCurrentCar()
	local currentPos = car and car:GetPivot().Position or (root and root:IsA("BasePart") and root.Position or nil)
	if not currentPos then return end

	local targetY = currentPos.Y + 40
	if cfg.surfaceMode then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local filter = {}
		if character then table.insert(filter, character) end
		if car then table.insert(filter, car) end
		if platformPart then table.insert(filter, platformPart) end
		params.FilterDescendantsInstances = filter

		local res = Workspace:Raycast(currentPos + Vector3.new(0, 2, 0), Vector3.new(0, 300, 0), params)
		if res then
			targetY = res.Position.Y + 5
		end
	end

	local deltaY = targetY - currentPos.Y
	if car then
		car:PivotTo(car:GetPivot() + Vector3.new(0, deltaY, 0))
	elseif root and root:IsA("BasePart") then
		root.CFrame = root.CFrame + Vector3.new(0, deltaY, 0)
	end
	if platformY then platformY += deltaY end
end)
addSlider(movePage, "عمق النزول تحت الأرض (Down Depth)", "downDepth", 5, 100, 0)
addButton(movePage, "نزل تحت الأرض (TP Down)", Color3.fromRGB(160, 70, 50), function()
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local car = getCurrentCar()
	local deltaY = -cfg.downDepth
	if car then
		car:PivotTo(car:GetPivot() + Vector3.new(0, deltaY, 0))
	elseif root and root:IsA("BasePart") then
		root.CFrame = root.CFrame + Vector3.new(0, deltaY, 0)
	end
	if platformY then platformY += deltaY end
end)
addToggle(movePage, "click tp (tap world)", "clickTpEnabled")

selectTab("ESP")

-- تحديث تلقائي للـ ESP كل دقيقة (60 ثانية)
task.spawn(function()
	while screenGui and screenGui.Parent do
		task.wait(60)
		if screenGui and screenGui.Parent and cfg.espEnabled then
			refreshAllESP()
		end
	end
end)

-- =========================
-- الحلقات والتفاعلات
-- =========================
table.insert(connections, UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	if input.KeyCode == Enum.KeyCode.K then
		cfg.espEnabled = not cfg.espEnabled
		refreshEspToggle()
		refreshAllESP()
		saveConfig()
	elseif input.KeyCode == Enum.KeyCode.RightShift or input.KeyCode == Enum.KeyCode.Insert then
		panel.Visible = not panel.Visible
	elseif cfg.clickTpEnabled and input.UserInputType == Enum.UserInputType.MouseButton1 then
		local mouseLoc = UserInputService:GetMouseLocation()
		local ray = camera:ViewportPointToRay(mouseLoc.X, mouseLoc.Y)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		if localPlayer.Character then params.FilterDescendantsInstances = { localPlayer.Character } end
		local res = Workspace:Raycast(ray.Origin, ray.Direction * 1000, params)
		if res then
			local root = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				root.CFrame = CFrame.new(res.Position + Vector3.new(0, 3, 0))
			end
		end
	end
end))

local raycastParams = RaycastParams.new()
raycastParams.FilterType = Enum.RaycastFilterType.Exclude

local function hasLineOfSight(targetPart: BasePart, targetModel: Model): boolean
	local origin = camera.CFrame.Position
	local filter = {}
	if localPlayer.Character then table.insert(filter, localPlayer.Character) end
	raycastParams.FilterDescendantsInstances = filter
	local result = Workspace:Raycast(origin, targetPart.Position - origin, raycastParams)
	return not result or result.Instance:IsDescendantOf(targetModel)
end

table.insert(connections, RunService.RenderStepped:Connect(function()
	local myPos = camera.CFrame.Position
	if localPlayer.Character then
		local r = localPlayer.Character:FindFirstChild("HumanoidRootPart")
		if r and r:IsA("BasePart") then myPos = r.Position end
	end

	-- تحديث نصوص الـ ESP + إحصائيات السيرفر + تنبيه الأزرق
	local closestBlueDist = math.huge
	local blueCount = 0
	local cevCount = 0

	for model, data in pairs(trackedTargets) do
		if not model.Parent or not data.part.Parent then
			trackedTargets[model] = nil
		else
			local hasUniform = model:FindFirstChild("RRUniform") ~= nil
			if hasUniform then blueCount += 1 else cevCount += 1 end

			local dist = (data.part.Position - myPos).Magnitude
			if hasUniform and dist < closestBlueDist then
				closestBlueDist = dist
			end

			local bb = model:FindFirstChild(BILLBOARD_NAME)
			if bb then
				local lbl = bb:FindFirstChild("InfoLabel") :: TextLabel?
				if lbl then
					local withinDist = dist <= cfg.maxDistance
					lbl.Visible = withinDist
					if withinDist then
						local parts = {}
						if cfg.namesEnabled then table.insert(parts, model.Name) end
						if cfg.distanceEnabled then table.insert(parts, string.format("[%.0fm]", dist)) end
						if cfg.healthEnabled then table.insert(parts, string.format("HP: %.0f", data.humanoid.Health)) end
						lbl.Text = table.concat(parts, " | ")
					end
				end
			end
		end
	end

	statsLabel.Text = string.format(
		"اللاعبين بالسيرفر: %d\nBlue (RRUniform): %d | Cev (بدون): %d",
		#Players:GetPlayers(),
		blueCount,
		cevCount
	)

	if closestBlueDist <= 120 then
		blueAlertLabel.Text = string.format("⚠️ تنبيه: لون أزرق قريب! يبعد %.0f studs", closestBlueDist)
		blueAlertLabel.Visible = true
	else
		blueAlertLabel.Visible = false
	end

	-- No Spread / No Recoil
	if (cfg.noSpreadEnabled or cfg.noRecoilEnabled) and localPlayer.Character then
		local tool = localPlayer.Character:FindFirstChildOfClass("Tool")
		if tool then
			for _, desc in ipairs(tool:GetDescendants()) do
				if desc:IsA("NumberValue") or desc:IsA("IntValue") then
					local n = string.lower(desc.Name)
					if cfg.noSpreadEnabled and string.find(n, "spread") then desc.Value = 0 end
					if cfg.noRecoilEnabled and string.find(n, "recoil") then desc.Value = 0 end
				end
			end
		end
	end

	-- Aimbot (كلك يمين)
	if cfg.fovEnabled and cfg.espEnabled and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
		local viewportSize = camera.ViewportSize
		local center = Vector2.new(viewportSize.X / 2, viewportSize.Y / 2)
		local closestPart: BasePart? = nil
		local closestDist = cfg.fovRadius

		for model, data in pairs(trackedTargets) do
			if model.Parent and data.part.Parent and data.humanoid.Health > 0 then
				local screenPos, onScreen = camera:WorldToViewportPoint(data.part.Position)
				if onScreen and screenPos.Z > 0 then
					local d = (Vector2.new(screenPos.X, screenPos.Y) - center).Magnitude
					if d < closestDist and (not cfg.wallCheckEnabled or hasLineOfSight(data.part, model)) then
						closestDist = d
						closestPart = data.part
					end
				end
			end
		end

		if closestPart then
			local targetCF = CFrame.lookAt(camera.CFrame.Position, closestPart.Position)
			camera.CFrame = camera.CFrame:Lerp(targetCF, cfg.aimStrength)
		end
	end
end))

table.insert(connections, RunService.Stepped:Connect(function()
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")

	if cfg.noclipEnabled and character then
		for _, part in ipairs(character:GetDescendants()) do
			if part:IsA("BasePart") and part.CanCollide then
				if savedPlayerCollide[part] == nil then savedPlayerCollide[part] = true end
				part.CanCollide = false
			end
		end
	end

	local car = getCurrentCar()
	if car then
		if cfg.carNoclipEnabled then
			for _, part in ipairs(car:GetDescendants()) do
				if part:IsA("BasePart") and part.CanCollide then
					if savedCarCollide[part] == nil then savedCarCollide[part] = true end
					part.CanCollide = false
				end
			end
		end
		if cfg.carGodmodeEnabled then
			for _, desc in ipairs(car:GetDescendants()) do
				if desc:IsA("Humanoid") then
					desc.Health = desc.MaxHealth
				elseif (desc:IsA("NumberValue") or desc:IsA("IntValue")) and (string.lower(desc.Name) == "health" or string.lower(desc.Name) == "hp") then
					desc.Value = math.max(desc.Value, 100)
				end
			end
		end
	end

	if cfg.platformEnabled and root and root:IsA("BasePart") then
		local refPos = car and car:GetPivot().Position or root.Position
		ensurePlatform(refPos)
		if cfg.groundFollowEnabled then platformY = refPos.Y - 4 end
		if platformPart and platformY and cfg.platformFollowsMe then
			platformPart.CFrame = CFrame.new(Vector3.new(refPos.X, platformY, refPos.Z)) * CFrame.Angles(math.rad(platformAngle), 0, 0)
		end
	end
end))

-- تحريك الواجهة
local draggingPanel = false
local dragStart: Vector3? = nil
local startPos: UDim2? = nil

title.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingPanel = true
		dragStart = input.Position
		startPos = panel.Position
	end
end)
table.insert(connections, UserInputService.InputChanged:Connect(function(input)
	if draggingPanel and dragStart and startPos and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		local delta = input.Position - dragStart
		panel.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
	end
end))
table.insert(connections, UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingPanel = false
	end
end))

-- تقليص الواجهة
local isMinimized = false
minimizeButton.MouseButton1Click:Connect(function()
	isMinimized = not isMinimized
	tabBar.Visible = not isMinimized
	for tName, page in pairs(tabPages) do
		page.Visible = (not isMinimized) and (tName == currentTab)
	end
	panel.Size = isMinimized and UDim2.fromOffset(440, 32) or UDim2.fromOffset(440, 460)
	minimizeButton.Text = isMinimized and "+" or "-"
end)

-- إغلاق وإطفاء السكربت بالكامل
closeButton.MouseButton1Click:Connect(function()
	cfg.espEnabled = false
	cfg.noclipEnabled = false
	cfg.carNoclipEnabled = false
	cfg.platformEnabled = false
	refreshAllESP()
	restoreTableCollide(savedPlayerCollide)
	restoreTableCollide(savedCarCollide)
	destroyPlatform()
	for _, conn in ipairs(connections) do
		if conn.Connected then conn:Disconnect() end
	end
	table.clear(connections)
	screenGui:Destroy()
end)
