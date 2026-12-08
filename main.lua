local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local camera = Workspace.CurrentCamera

local HIGHLIGHT_NAME = "HumanoidESP"

local CONFIG_FILE = "xoxo_esp_config.json"

-- الإعدادات الافتراضية
local espEnabled = true
local espNormalEnabled = true
local espUniformEnabled = true
local fovEnabled = true
local wallCheckEnabled = true
local fovRadius = 150 -- نصف قطر دائرة الـ FOV بالبكسل
local aimStrength = 0.05 -- قوة تحريك الكاميرا (من 0.005 إلى 1.0)

local function saveConfig()
	local data = {
		espEnabled = espEnabled,
		espNormalEnabled = espNormalEnabled,
		espUniformEnabled = espUniformEnabled,
		fovEnabled = fovEnabled,
		wallCheckEnabled = wallCheckEnabled,
		fovRadius = fovRadius,
		aimStrength = aimStrength,
	}
	local ok, encoded = pcall(function()
		return HttpService:JSONEncode(data)
	end)
	if not ok then
		return
	end
	if writefile then
		pcall(writefile, CONFIG_FILE, encoded)
	end
	localPlayer:SetAttribute("XoxoESPConfig", encoded)
end

local function loadConfig()
	local raw: string? = nil
	if isfile and readfile and isfile(CONFIG_FILE) then
		local ok, content = pcall(readfile, CONFIG_FILE)
		if ok and type(content) == "string" then
			raw = content
		end
	end
	if not raw then
		local attr = localPlayer:GetAttribute("XoxoESPConfig")
		if type(attr) == "string" then
			raw = attr
		end
	end
	if not raw then
		return
	end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if not ok or type(decoded) ~= "table" then
		return
	end
	if type(decoded.espEnabled) == "boolean" then espEnabled = decoded.espEnabled end
	if type(decoded.espNormalEnabled) == "boolean" then espNormalEnabled = decoded.espNormalEnabled end
	if type(decoded.espUniformEnabled) == "boolean" then espUniformEnabled = decoded.espUniformEnabled end
	if type(decoded.fovEnabled) == "boolean" then fovEnabled = decoded.fovEnabled end
	if type(decoded.wallCheckEnabled) == "boolean" then wallCheckEnabled = decoded.wallCheckEnabled end
	if type(decoded.fovRadius) == "number" then fovRadius = math.clamp(decoded.fovRadius, 50, 400) end
	if type(decoded.aimStrength) == "number" then aimStrength = math.clamp(decoded.aimStrength, 0.005, 1) end
end

loadConfig()

-- =========================
-- وظائف الـ ESP
-- =========================
local function removeESP(model: Model)
	local existing = model:FindFirstChild(HIGHLIGHT_NAME)
	if existing then
		existing:Destroy()
	end
end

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

local trackedTargets: { [Model]: BasePart } = {}

local function trackModel(humanoid: Humanoid, model: Model)
	if isExcludedModel(model) or humanoid.Health <= 0 then
		return
	end
	local targetPart = model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart")
	if targetPart and targetPart:IsA("BasePart") then
		trackedTargets[model] = targetPart
	end
end

local function addESP(humanoid: Humanoid)
	local model = humanoid.Parent
	if not model or not model:IsA("Model") then
		return
	end

	if isExcludedModel(model) then
		return
	end

	trackModel(humanoid, model)

	if not espEnabled then
		removeESP(model)
		return
	end

	local hasUniform = model:FindFirstChild("RRUniform") ~= nil
	local targetColor: Color3? = nil

	if hasUniform and espUniformEnabled then
		targetColor = Color3.fromRGB(0, 120, 255) -- أزرق للـ RRUniform
	elseif not hasUniform and espNormalEnabled then
		targetColor = Color3.fromRGB(255, 0, 0) -- أحمر للبقية
	end

	if not targetColor then
		removeESP(model)
		return
	end

	local existing = model:FindFirstChild(HIGHLIGHT_NAME)
	if existing and existing:IsA("Highlight") then
		existing.FillColor = targetColor
		return
	end

	local highlight = Instance.new("Highlight")
	highlight.Name = HIGHLIGHT_NAME
	highlight.Adornee = model
	highlight.FillColor = targetColor
	highlight.OutlineColor = Color3.fromRGB(255, 255, 255)
	highlight.FillTransparency = 0.5
	highlight.OutlineTransparency = 0
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = model

	humanoid.Died:Once(function()
		trackedTargets[model] = nil
		if highlight and highlight.Parent then
			highlight:Destroy()
		end
	end)

	model.Destroying:Once(function()
		trackedTargets[model] = nil
	end)
end

local function refreshAllESP()
	for _, descendant in ipairs(Workspace:GetDescendants()) do
		if descendant:IsA("Humanoid") then
			local model = descendant.Parent
			if model and model:IsA("Model") then
				if espEnabled and descendant.Health > 0 then
					addESP(descendant)
				else
					removeESP(model)
				end
			end
		end
	end
end

refreshAllESP()

local connections: { RBXScriptConnection } = {}

table.insert(connections, Workspace.DescendantAdded:Connect(function(descendant)
	if descendant:IsA("Humanoid") then
		addESP(descendant)
	end
end))

-- =========================
-- إنشاء الواجهة ودائرة الـ FOV
-- =========================
local playerGui = localPlayer:WaitForChild("PlayerGui")

local oldGui = playerGui:FindFirstChild("ESPFovGui")
if oldGui then
	oldGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "ESPFovGui"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 999999
screenGui.Parent = playerGui

-- دائرة الـ FOV في المنتصف
local fovCircle = Instance.new("Frame")
fovCircle.Name = "FOVCircle"
fovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
fovCircle.Position = UDim2.fromScale(0.5, 0.5)
fovCircle.Size = UDim2.fromOffset(fovRadius * 2, fovRadius * 2)
fovCircle.BackgroundTransparency = 1
fovCircle.Visible = fovEnabled
fovCircle.Parent = screenGui

local fovCorner = Instance.new("UICorner")
fovCorner.CornerRadius = UDim.new(1, 0)
fovCorner.Parent = fovCircle

local fovStroke = Instance.new("UIStroke")
fovStroke.Color = Color3.fromRGB(255, 255, 255)
fovStroke.Thickness = 1.5
fovStroke.Transparency = 0.2
fovStroke.Parent = fovCircle

-- تنبيه اقتراب اللون الأزرق (RRUniform) أعلى الشاشة
local blueAlertLabel = Instance.new("TextLabel")
blueAlertLabel.Name = "BlueAlertLabel"
blueAlertLabel.AnchorPoint = Vector2.new(0.5, 0)
blueAlertLabel.Position = UDim2.new(0.5, 0, 0, 18)
blueAlertLabel.Size = UDim2.fromOffset(360, 36)
blueAlertLabel.BackgroundColor3 = Color3.fromRGB(15, 45, 110)
blueAlertLabel.BackgroundTransparency = 0.15
blueAlertLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
blueAlertLabel.Font = Enum.Font.GothamBold
blueAlertLabel.TextSize = 14
blueAlertLabel.Visible = false
blueAlertLabel.Parent = screenGui

local blueAlertCorner = Instance.new("UICorner")
blueAlertCorner.CornerRadius = UDim.new(0, 8)
blueAlertCorner.Parent = blueAlertLabel

local blueAlertStroke = Instance.new("UIStroke")
blueAlertStroke.Color = Color3.fromRGB(0, 150, 255)
blueAlertStroke.Thickness = 1.5
blueAlertStroke.Parent = blueAlertLabel

-- لوحة التحكم (الواجهة)
local panel = Instance.new("Frame")
panel.Name = "ControlPanel"
panel.Position = UDim2.fromOffset(20, 120)
panel.Size = UDim2.fromOffset(400, 386)
panel.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
panel.BorderSizePixel = 0
panel.Parent = screenGui

local panelCorner = Instance.new("UICorner")
panelCorner.CornerRadius = UDim.new(0, 8)
panelCorner.Parent = panel

local panelStroke = Instance.new("UIStroke")
panelStroke.Color = Color3.fromRGB(70, 70, 85)
panelStroke.Thickness = 1
panelStroke.Parent = panel

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -60, 0, 30)
title.Position = UDim2.fromOffset(10, 0)
title.BackgroundTransparency = 1
title.Text = "ESP & FOV [RightShift]"
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = Color3.fromRGB(255, 255, 255)
title.Font = Enum.Font.GothamBold
title.TextSize = 14
title.Parent = panel

-- تحريك الواجهة بالسحب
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

-- زر تقليص/توسيع الواجهة (Minimize)
local minimizeButton = Instance.new("TextButton")
minimizeButton.Position = UDim2.new(1, -54, 0, 4)
minimizeButton.Size = UDim2.fromOffset(22, 22)
minimizeButton.BackgroundColor3 = Color3.fromRGB(55, 55, 70)
minimizeButton.Text = "-"
minimizeButton.TextColor3 = Color3.fromRGB(255, 255, 255)
minimizeButton.Font = Enum.Font.GothamBold
minimizeButton.TextSize = 14
minimizeButton.Parent = panel

local minCorner = Instance.new("UICorner")
minCorner.CornerRadius = UDim.new(0, 4)
minCorner.Parent = minimizeButton

-- زر إغلاق السكربت بالكامل
local closeButton = Instance.new("TextButton")
closeButton.Position = UDim2.new(1, -28, 0, 4)
closeButton.Size = UDim2.fromOffset(22, 22)
closeButton.BackgroundColor3 = Color3.fromRGB(180, 50, 50)
closeButton.Text = "X"
closeButton.TextColor3 = Color3.fromRGB(255, 255, 255)
closeButton.Font = Enum.Font.GothamBold
closeButton.TextSize = 12
closeButton.Parent = panel

local closeCorner = Instance.new("UICorner")
closeCorner.CornerRadius = UDim.new(0, 4)
closeCorner.Parent = closeButton

-- زر تشغيل/إيقاف ESP
local espButton = Instance.new("TextButton")
espButton.Position = UDim2.fromOffset(12, 36)
espButton.Size = UDim2.fromOffset(376, 34)
espButton.Font = Enum.Font.GothamSemibold
espButton.TextSize = 13
espButton.TextColor3 = Color3.fromRGB(255, 255, 255)
espButton.Parent = panel

local espBtnCorner = Instance.new("UICorner")
espBtnCorner.CornerRadius = UDim.new(0, 6)
espBtnCorner.Parent = espButton

-- زر تشغيل/إيقاف FOV
local fovButton = Instance.new("TextButton")
fovButton.Position = UDim2.fromOffset(12, 78)
fovButton.Size = UDim2.fromOffset(376, 34)
fovButton.Font = Enum.Font.GothamSemibold
fovButton.TextSize = 13
fovButton.TextColor3 = Color3.fromRGB(255, 255, 255)
fovButton.Parent = panel

local fovBtnCorner = Instance.new("UICorner")
fovBtnCorner.CornerRadius = UDim.new(0, 6)
fovBtnCorner.Parent = fovButton

-- زر تشغيل/إيقاف فحص الجدران
local wallCheckButton = Instance.new("TextButton")
wallCheckButton.Position = UDim2.fromOffset(12, 120)
wallCheckButton.Size = UDim2.fromOffset(376, 34)
wallCheckButton.Font = Enum.Font.GothamSemibold
wallCheckButton.TextSize = 13
wallCheckButton.TextColor3 = Color3.fromRGB(255, 255, 255)
wallCheckButton.Parent = panel

local wallCheckCorner = Instance.new("UICorner")
wallCheckCorner.CornerRadius = UDim.new(0, 6)
wallCheckCorner.Parent = wallCheckButton

-- زر خيار ESP العادي (أحمر)
local normalEspButton = Instance.new("TextButton")
normalEspButton.Position = UDim2.fromOffset(12, 162)
normalEspButton.Size = UDim2.fromOffset(376, 34)
normalEspButton.Font = Enum.Font.GothamSemibold
normalEspButton.TextSize = 13
normalEspButton.TextColor3 = Color3.fromRGB(255, 255, 255)
normalEspButton.Parent = panel

local normalEspCorner = Instance.new("UICorner")
normalEspCorner.CornerRadius = UDim.new(0, 6)
normalEspCorner.Parent = normalEspButton

-- زر خيار RRUniform ESP (أزرق)
local uniformEspButton = Instance.new("TextButton")
uniformEspButton.Position = UDim2.fromOffset(12, 204)
uniformEspButton.Size = UDim2.fromOffset(376, 34)
uniformEspButton.Font = Enum.Font.GothamSemibold
uniformEspButton.TextSize = 13
uniformEspButton.TextColor3 = Color3.fromRGB(255, 255, 255)
uniformEspButton.Parent = panel

local uniformEspCorner = Instance.new("UICorner")
uniformEspCorner.CornerRadius = UDim.new(0, 6)
uniformEspCorner.Parent = uniformEspButton

-- نص قوة التحريك
local strengthLabel = Instance.new("TextLabel")
strengthLabel.Position = UDim2.fromOffset(12, 246)
strengthLabel.Size = UDim2.fromOffset(376, 20)
strengthLabel.BackgroundTransparency = 1
strengthLabel.TextXAlignment = Enum.TextXAlignment.Left
strengthLabel.Font = Enum.Font.Gotham
strengthLabel.TextSize = 12
strengthLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
strengthLabel.Parent = panel

-- شريط (بار) قوة التحريك
local sliderBg = Instance.new("Frame")
sliderBg.Position = UDim2.fromOffset(12, 272)
sliderBg.Size = UDim2.fromOffset(376, 26)
sliderBg.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
sliderBg.BorderSizePixel = 0
sliderBg.Parent = panel

local sliderBgCorner = Instance.new("UICorner")
sliderBgCorner.CornerRadius = UDim.new(1, 0)
sliderBgCorner.Parent = sliderBg

local sliderFill = Instance.new("Frame")
sliderFill.Size = UDim2.fromScale(aimStrength, 1)
sliderFill.BackgroundColor3 = Color3.fromRGB(0, 170, 255)
sliderFill.BorderSizePixel = 0
sliderFill.Parent = sliderBg

local sliderFillCorner = Instance.new("UICorner")
sliderFillCorner.CornerRadius = UDim.new(1, 0)
sliderFillCorner.Parent = sliderFill

-- نص حجم الـ FOV
local fovSizeLabel = Instance.new("TextLabel")
fovSizeLabel.Position = UDim2.fromOffset(12, 306)
fovSizeLabel.Size = UDim2.fromOffset(376, 20)
fovSizeLabel.BackgroundTransparency = 1
fovSizeLabel.TextXAlignment = Enum.TextXAlignment.Left
fovSizeLabel.Font = Enum.Font.Gotham
fovSizeLabel.TextSize = 12
fovSizeLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
fovSizeLabel.Parent = panel

-- شريط (بار) حجم الـ FOV
local fovSliderBg = Instance.new("Frame")
fovSliderBg.Position = UDim2.fromOffset(12, 332)
fovSliderBg.Size = UDim2.fromOffset(376, 26)
fovSliderBg.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
fovSliderBg.BorderSizePixel = 0
fovSliderBg.Parent = panel

local fovSliderBgCorner = Instance.new("UICorner")
fovSliderBgCorner.CornerRadius = UDim.new(1, 0)
fovSliderBgCorner.Parent = fovSliderBg

local fovSliderFill = Instance.new("Frame")
fovSliderFill.Size = UDim2.fromScale((fovRadius - 50) / 350, 1)
fovSliderFill.BackgroundColor3 = Color3.fromRGB(0, 200, 140)
fovSliderFill.BorderSizePixel = 0
fovSliderFill.Parent = fovSliderBg

local fovSliderFillCorner = Instance.new("UICorner")
fovSliderFillCorner.CornerRadius = UDim.new(1, 0)
fovSliderFillCorner.Parent = fovSliderFill

-- تحديث نصوص وألوان الأزرار
local function updateUI()
	if espEnabled then
		espButton.Text = "ESP [K]: ON"
		espButton.BackgroundColor3 = Color3.fromRGB(40, 160, 80)
	else
		espButton.Text = "ESP [K]: OFF"
		espButton.BackgroundColor3 = Color3.fromRGB(160, 50, 50)
	end

	if fovEnabled then
		fovButton.Text = "FOV Aim: ON"
		fovButton.BackgroundColor3 = Color3.fromRGB(40, 160, 80)
	else
		fovButton.Text = "FOV Aim: OFF"
		fovButton.BackgroundColor3 = Color3.fromRGB(160, 50, 50)
	end

	if wallCheckEnabled then
		wallCheckButton.Text = "Wall Check: ON"
		wallCheckButton.BackgroundColor3 = Color3.fromRGB(40, 160, 80)
	else
		wallCheckButton.Text = "Wall Check: OFF"
		wallCheckButton.BackgroundColor3 = Color3.fromRGB(160, 50, 50)
	end

	if espNormalEnabled then
		normalEspButton.Text = "Normal ESP (Red): ON"
		normalEspButton.BackgroundColor3 = Color3.fromRGB(180, 45, 45)
	else
		normalEspButton.Text = "Normal ESP (Red): OFF"
		normalEspButton.BackgroundColor3 = Color3.fromRGB(70, 70, 80)
	end

	if espUniformEnabled then
		uniformEspButton.Text = "RRUniform ESP (Blue): ON"
		uniformEspButton.BackgroundColor3 = Color3.fromRGB(0, 110, 220)
	else
		uniformEspButton.Text = "RRUniform ESP (Blue): OFF"
		uniformEspButton.BackgroundColor3 = Color3.fromRGB(70, 70, 80)
	end

	fovCircle.Visible = fovEnabled
	fovCircle.Size = UDim2.fromOffset(fovRadius * 2, fovRadius * 2)
	strengthLabel.Text = string.format("قوة التحريك: %.3f", aimStrength)
	sliderFill.Size = UDim2.fromScale(aimStrength, 1)
	fovSizeLabel.Text = string.format("حجم الـ FOV: %d", fovRadius)
	fovSliderFill.Size = UDim2.fromScale((fovRadius - 50) / 350, 1)
end

updateUI()

local function toggleESP()
	espEnabled = not espEnabled
	refreshAllESP()
	updateUI()
	saveConfig()
end

local function toggleFOV()
	fovEnabled = not fovEnabled
	updateUI()
	saveConfig()
end

local function toggleWallCheck()
	wallCheckEnabled = not wallCheckEnabled
	updateUI()
	saveConfig()
end

local function toggleNormalESP()
	espNormalEnabled = not espNormalEnabled
	refreshAllESP()
	updateUI()
	saveConfig()
end

local function toggleUniformESP()
	espUniformEnabled = not espUniformEnabled
	refreshAllESP()
	updateUI()
	saveConfig()
end

espButton.MouseButton1Click:Connect(toggleESP)
fovButton.MouseButton1Click:Connect(toggleFOV)
wallCheckButton.MouseButton1Click:Connect(toggleWallCheck)
normalEspButton.MouseButton1Click:Connect(toggleNormalESP)
uniformEspButton.MouseButton1Click:Connect(toggleUniformESP)

-- تحريك الواجهة بالسحب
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

-- زر تقليص/توسيع الواجهة (Minimize)
local isMinimized = false
minimizeButton.MouseButton1Click:Connect(function()
	isMinimized = not isMinimized
	espButton.Visible = not isMinimized
	fovButton.Visible = not isMinimized
	wallCheckButton.Visible = not isMinimized
	normalEspButton.Visible = not isMinimized
	uniformEspButton.Visible = not isMinimized
	strengthLabel.Visible = not isMinimized
	sliderBg.Visible = not isMinimized
	fovSizeLabel.Visible = not isMinimized
	fovSliderBg.Visible = not isMinimized
	panel.Size = isMinimized and UDim2.fromOffset(400, 30) or UDim2.fromOffset(400, 386)
	minimizeButton.Text = isMinimized and "+" or "-"
end)

-- زر إغلاق وإطفاء السكربت بالكامل
closeButton.MouseButton1Click:Connect(function()
	espEnabled = false
	fovEnabled = false
	refreshAllESP()
	for _, conn in ipairs(connections) do
		if conn.Connected then
			conn:Disconnect()
		end
	end
	table.clear(connections)
	screenGui:Destroy()
end)

-- زر حرف K لتشغيل/إيقاف الـ ESP و RightShift لإخفاء/إظهار الواجهة
table.insert(connections, UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.K then
		toggleESP()
	elseif input.KeyCode == Enum.KeyCode.RightShift or input.KeyCode == Enum.KeyCode.Insert then
		panel.Visible = not panel.Visible
	end
end))

-- التحكم بشريط قوة التحريك وشريط حجم الـ FOV
local draggingSlider = false
local draggingFovSlider = false

local function updateSliderFromInput(inputX: number)
	local relative = math.clamp((inputX - sliderBg.AbsolutePosition.X) / sliderBg.AbsoluteSize.X, 0.005, 1)
	aimStrength = relative
	updateUI()
end

local function updateFovSliderFromInput(inputX: number)
	local relative = math.clamp((inputX - fovSliderBg.AbsolutePosition.X) / fovSliderBg.AbsoluteSize.X, 0, 1)
	fovRadius = math.round(50 + relative * 350)
	updateUI()
end

sliderBg.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingSlider = true
		updateSliderFromInput(input.Position.X)
	end
end)

fovSliderBg.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingFovSlider = true
		updateFovSliderFromInput(input.Position.X)
	end
end)

table.insert(connections, UserInputService.InputChanged:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		if draggingSlider then
			updateSliderFromInput(input.Position.X)
		elseif draggingFovSlider then
			updateFovSliderFromInput(input.Position.X)
		end
	end
end))

table.insert(connections, UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		if draggingSlider or draggingFovSlider then
			saveConfig()
		end
		draggingSlider = false
		draggingFovSlider = false
	end
end))

-- =========================
-- تحريك الكاميرا على أقرب ESP داخل الـ FOV (مع فحص الجدران + كلك يمين)
-- =========================
local raycastParams = RaycastParams.new()
raycastParams.FilterType = Enum.RaycastFilterType.Exclude

local function hasLineOfSight(targetPart: BasePart, targetModel: Model): boolean
	local origin = camera.CFrame.Position
	local direction = targetPart.Position - origin

	local filterList = {}
	if localPlayer.Character then
		table.insert(filterList, localPlayer.Character)
	end
	raycastParams.FilterDescendantsInstances = filterList

	local result = Workspace:Raycast(origin, direction, raycastParams)
	if not result then
		return true
	end
	return result.Instance:IsDescendantOf(targetModel)
end

local function getClosestTargetInFOV(): BasePart?
	local viewportSize = camera.ViewportSize
	local screenCenter = Vector2.new(viewportSize.X / 2, viewportSize.Y / 2)
	local closestPart: BasePart? = nil
	local closestDistance = fovRadius

	for model, targetPart in pairs(trackedTargets) do
		if not model.Parent or not targetPart.Parent then
			trackedTargets[model] = nil
		else
			local screenPos, onScreen = camera:WorldToViewportPoint(targetPart.Position)
			if onScreen and screenPos.Z > 0 then
				local dist = (Vector2.new(screenPos.X, screenPos.Y) - screenCenter).Magnitude
				if dist < closestDistance and (not wallCheckEnabled or hasLineOfSight(targetPart, model)) then
					closestDistance = dist
					closestPart = targetPart
				end
			end
		end
	end

	return closestPart
end

local BLUE_ALERT_DISTANCE = 120 -- المسافة التي يظهر عندها التنبيه (بالستد)

local function updateBlueProximityAlert()
	local myPos = camera.CFrame.Position
	if localPlayer.Character then
		local myRoot = localPlayer.Character:FindFirstChild("HumanoidRootPart")
		if myRoot and myRoot:IsA("BasePart") then
			myPos = myRoot.Position
		end
	end

	local closestBlueDist = math.huge
	for model, targetPart in pairs(trackedTargets) do
		if model.Parent and targetPart.Parent and model:FindFirstChild("RRUniform") then
			local dist = (targetPart.Position - myPos).Magnitude
			if dist < closestBlueDist then
				closestBlueDist = dist
			end
		end
	end

	if closestBlueDist <= BLUE_ALERT_DISTANCE then
		blueAlertLabel.Text = string.format("⚠️ تنبيه: لون أزرق قريب! يبعد %.0f studs", closestBlueDist)
		blueAlertLabel.Visible = true
	else
		blueAlertLabel.Visible = false
	end
end

table.insert(connections, RunService.RenderStepped:Connect(function()
	updateBlueProximityAlert()

	if not fovEnabled or not espEnabled then
		return
	end

	-- لا يتحرك إلا عند الضغط المستمر على كلك يمين
	if not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
		return
	end

	local targetPart = getClosestTargetInFOV()
	if targetPart then
		local targetCFrame = CFrame.lookAt(camera.CFrame.Position, targetPart.Position)
		camera.CFrame = camera.CFrame:Lerp(targetCFrame, aimStrength)
	end
end))


-- =========================
-- إنشاء الواجهة ودائرة الـ FOV
-- =========================
local playerGui = localPlayer:WaitForChild("PlayerGui")

local oldGui = playerGui:FindFirstChild("ESPFovGui")
if oldGui then
	oldGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "ESPFovGui"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 999999
screenGui.Parent = playerGui

-- دائرة الـ FOV في المنتصف
local fovCircle = Instance.new("Frame")
fovCircle.Name = "FOVCircle"
fovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
fovCircle.Position = UDim2.fromScale(0.5, 0.5)
fovCircle.Size = UDim2.fromOffset(fovRadius * 2, fovRadius * 2)
fovCircle.BackgroundTransparency = 1
fovCircle.Visible = fovEnabled
fovCircle.Parent = screenGui

local fovCorner = Instance.new("UICorner")
fovCorner.CornerRadius = UDim.new(1, 0)
fovCorner.Parent = fovCircle

local fovStroke = Instance.new("UIStroke")
fovStroke.Color = Color3.fromRGB(255, 255, 255)
fovStroke.Thickness = 1.5
fovStroke.Transparency = 0.2
fovStroke.Parent = fovCircle

-- تنبيه اقتراب اللون الأزرق (RRUniform) أعلى الشاشة
local blueAlertLabel = Instance.new("TextLabel")
blueAlertLabel.Name = "BlueAlertLabel"
blueAlertLabel.AnchorPoint = Vector2.new(0.5, 0)
blueAlertLabel.Position = UDim2.new(0.5, 0, 0, 18)
blueAlertLabel.Size = UDim2.fromOffset(360, 36)
blueAlertLabel.BackgroundColor3 = Color3.fromRGB(15, 45, 110)
blueAlertLabel.BackgroundTransparency = 0.15
blueAlertLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
blueAlertLabel.Font = Enum.Font.GothamBold
blueAlertLabel.TextSize = 14
blueAlertLabel.Visible = false
blueAlertLabel.Parent = screenGui

local blueAlertCorner = Instance.new("UICorner")
blueAlertCorner.CornerRadius = UDim.new(0, 8)
blueAlertCorner.Parent = blueAlertLabel

local blueAlertStroke = Instance.new("UIStroke")
blueAlertStroke.Color = Color3.fromRGB(0, 150, 255)
blueAlertStroke.Thickness = 1.5
blueAlertStroke.Parent = blueAlertLabel

-- لوحة التحكم (الواجهة)
local panel = Instance.new("Frame")
panel.Name = "ControlPanel"
panel.Position = UDim2.fromOffset(20, 120)
panel.Size = UDim2.fromOffset(400, 386)
panel.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
panel.BorderSizePixel = 0
panel.Parent = screenGui

local panelCorner = Instance.new("UICorner")
panelCorner.CornerRadius = UDim.new(0, 8)
panelCorner.Parent = panel

local panelStroke = Instance.new("UIStroke")
panelStroke.Color = Color3.fromRGB(70, 70, 85)
panelStroke.Thickness = 1
panelStroke.Parent = panel

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -60, 0, 30)
title.Position = UDim2.fromOffset(10, 0)
title.BackgroundTransparency = 1
title.Text = "ESP & FOV [RightShift]"
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = Color3.fromRGB(255, 255, 255)
title.Font = Enum.Font.GothamBold
title.TextSize = 14
title.Parent = panel

-- تحريك الواجهة بالسحب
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

-- زر تقليص/توسيع الواجهة (Minimize)
local minimizeButton = Instance.new("TextButton")
minimizeButton.Position = UDim2.new(1, -54, 0, 4)
minimizeButton.Size = UDim2.fromOffset(22, 22)
minimizeButton.BackgroundColor3 = Color3.fromRGB(55, 55, 70)
minimizeButton.Text = "-"
minimizeButton.TextColor3 = Color3.fromRGB(255, 255, 255)
minimizeButton.Font = Enum.Font.GothamBold
minimizeButton.TextSize = 14
minimizeButton.Parent = panel

local minCorner = Instance.new("UICorner")
minCorner.CornerRadius = UDim.new(0, 4)
minCorner.Parent = minimizeButton

-- زر إغلاق السكربت بالكامل
local closeButton = Instance.new("TextButton")
closeButton.Position = UDim2.new(1, -28, 0, 4)
closeButton.Size = UDim2.fromOffset(22, 22)
closeButton.BackgroundColor3 = Color3.fromRGB(180, 50, 50)
closeButton.Text = "X"
closeButton.TextColor3 = Color3.fromRGB(255, 255, 255)
closeButton.Font = Enum.Font.GothamBold
closeButton.TextSize = 12
closeButton.Parent = panel

local closeCorner = Instance.new("UICorner")
closeCorner.CornerRadius = UDim.new(0, 4)
closeCorner.Parent = closeButton

-- زر تشغيل/إيقاف ESP
local espButton = Instance.new("TextButton")
espButton.Position = UDim2.fromOffset(12, 36)
espButton.Size = UDim2.fromOffset(376, 34)
espButton.Font = Enum.Font.GothamSemibold
espButton.TextSize = 13
espButton.TextColor3 = Color3.fromRGB(255, 255, 255)
espButton.Parent = panel

local espBtnCorner = Instance.new("UICorner")
espBtnCorner.CornerRadius = UDim.new(0, 6)
espBtnCorner.Parent = espButton

-- زر تشغيل/إيقاف FOV
local fovButton = Instance.new("TextButton")
fovButton.Position = UDim2.fromOffset(12, 78)
fovButton.Size = UDim2.fromOffset(376, 34)
fovButton.Font = Enum.Font.GothamSemibold
fovButton.TextSize = 13
fovButton.TextColor3 = Color3.fromRGB(255, 255, 255)
fovButton.Parent = panel

local fovBtnCorner = Instance.new("UICorner")
fovBtnCorner.CornerRadius = UDim.new(0, 6)
fovBtnCorner.Parent = fovButton

-- زر تشغيل/إيقاف فحص الجدران
local wallCheckButton = Instance.new("TextButton")
wallCheckButton.Position = UDim2.fromOffset(12, 120)
wallCheckButton.Size = UDim2.fromOffset(376, 34)
wallCheckButton.Font = Enum.Font.GothamSemibold
wallCheckButton.TextSize = 13
wallCheckButton.TextColor3 = Color3.fromRGB(255, 255, 255)
wallCheckButton.Parent = panel

local wallCheckCorner = Instance.new("UICorner")
wallCheckCorner.CornerRadius = UDim.new(0, 6)
wallCheckCorner.Parent = wallCheckButton

-- زر خيار ESP العادي (أحمر)
local normalEspButton = Instance.new("TextButton")
normalEspButton.Position = UDim2.fromOffset(12, 162)
normalEspButton.Size = UDim2.fromOffset(376, 34)
normalEspButton.Font = Enum.Font.GothamSemibold
normalEspButton.TextSize = 13
normalEspButton.TextColor3 = Color3.fromRGB(255, 255, 255)
normalEspButton.Parent = panel

local normalEspCorner = Instance.new("UICorner")
normalEspCorner.CornerRadius = UDim.new(0, 6)
normalEspCorner.Parent = normalEspButton

-- زر خيار RRUniform ESP (أزرق)
local uniformEspButton = Instance.new("TextButton")
uniformEspButton.Position = UDim2.fromOffset(12, 204)
uniformEspButton.Size = UDim2.fromOffset(376, 34)
uniformEspButton.Font = Enum.Font.GothamSemibold
uniformEspButton.TextSize = 13
uniformEspButton.TextColor3 = Color3.fromRGB(255, 255, 255)
uniformEspButton.Parent = panel

local uniformEspCorner = Instance.new("UICorner")
uniformEspCorner.CornerRadius = UDim.new(0, 6)
uniformEspCorner.Parent = uniformEspButton

-- نص قوة التحريك
local strengthLabel = Instance.new("TextLabel")
strengthLabel.Position = UDim2.fromOffset(12, 246)
strengthLabel.Size = UDim2.fromOffset(376, 20)
strengthLabel.BackgroundTransparency = 1
strengthLabel.TextXAlignment = Enum.TextXAlignment.Left
strengthLabel.Font = Enum.Font.Gotham
strengthLabel.TextSize = 12
strengthLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
strengthLabel.Parent = panel

-- شريط (بار) قوة التحريك
local sliderBg = Instance.new("Frame")
sliderBg.Position = UDim2.fromOffset(12, 272)
sliderBg.Size = UDim2.fromOffset(376, 26)
sliderBg.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
sliderBg.BorderSizePixel = 0
sliderBg.Parent = panel

local sliderBgCorner = Instance.new("UICorner")
sliderBgCorner.CornerRadius = UDim.new(1, 0)
sliderBgCorner.Parent = sliderBg

local sliderFill = Instance.new("Frame")
sliderFill.Size = UDim2.fromScale(aimStrength, 1)
sliderFill.BackgroundColor3 = Color3.fromRGB(0, 170, 255)
sliderFill.BorderSizePixel = 0
sliderFill.Parent = sliderBg

local sliderFillCorner = Instance.new("UICorner")
sliderFillCorner.CornerRadius = UDim.new(1, 0)
sliderFillCorner.Parent = sliderFill

-- نص حجم الـ FOV
local fovSizeLabel = Instance.new("TextLabel")
fovSizeLabel.Position = UDim2.fromOffset(12, 306)
fovSizeLabel.Size = UDim2.fromOffset(376, 20)
fovSizeLabel.BackgroundTransparency = 1
fovSizeLabel.TextXAlignment = Enum.TextXAlignment.Left
fovSizeLabel.Font = Enum.Font.Gotham
fovSizeLabel.TextSize = 12
fovSizeLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
fovSizeLabel.Parent = panel

-- شريط (بار) حجم الـ FOV
local fovSliderBg = Instance.new("Frame")
fovSliderBg.Position = UDim2.fromOffset(12, 332)
fovSliderBg.Size = UDim2.fromOffset(376, 26)
fovSliderBg.BackgroundColor3 = Color3.fromRGB(50, 50, 60)
fovSliderBg.BorderSizePixel = 0
fovSliderBg.Parent = panel

local fovSliderBgCorner = Instance.new("UICorner")
fovSliderBgCorner.CornerRadius = UDim.new(1, 0)
fovSliderBgCorner.Parent = fovSliderBg

local fovSliderFill = Instance.new("Frame")
fovSliderFill.Size = UDim2.fromScale((fovRadius - 50) / 350, 1)
fovSliderFill.BackgroundColor3 = Color3.fromRGB(0, 200, 140)
fovSliderFill.BorderSizePixel = 0
fovSliderFill.Parent = fovSliderBg

local fovSliderFillCorner = Instance.new("UICorner")
fovSliderFillCorner.CornerRadius = UDim.new(1, 0)
fovSliderFillCorner.Parent = fovSliderFill

-- تحديث نصوص وألوان الأزرار
local function updateUI()
	if espEnabled then
		espButton.Text = "ESP [K]: ON"
		espButton.BackgroundColor3 = Color3.fromRGB(40, 160, 80)
	else
		espButton.Text = "ESP [K]: OFF"
		espButton.BackgroundColor3 = Color3.fromRGB(160, 50, 50)
	end

	if fovEnabled then
		fovButton.Text = "FOV Aim: ON"
		fovButton.BackgroundColor3 = Color3.fromRGB(40, 160, 80)
	else
		fovButton.Text = "FOV Aim: OFF"
		fovButton.BackgroundColor3 = Color3.fromRGB(160, 50, 50)
	end

	if wallCheckEnabled then
		wallCheckButton.Text = "Wall Check: ON"
		wallCheckButton.BackgroundColor3 = Color3.fromRGB(40, 160, 80)
	else
		wallCheckButton.Text = "Wall Check: OFF"
		wallCheckButton.BackgroundColor3 = Color3.fromRGB(160, 50, 50)
	end

	if espNormalEnabled then
		normalEspButton.Text = "Normal ESP (Red): ON"
		normalEspButton.BackgroundColor3 = Color3.fromRGB(180, 45, 45)
	else
		normalEspButton.Text = "Normal ESP (Red): OFF"
		normalEspButton.BackgroundColor3 = Color3.fromRGB(70, 70, 80)
	end

	if espUniformEnabled then
		uniformEspButton.Text = "RRUniform ESP (Blue): ON"
		uniformEspButton.BackgroundColor3 = Color3.fromRGB(0, 110, 220)
	else
		uniformEspButton.Text = "RRUniform ESP (Blue): OFF"
		uniformEspButton.BackgroundColor3 = Color3.fromRGB(70, 70, 80)
	end

	fovCircle.Visible = fovEnabled
	fovCircle.Size = UDim2.fromOffset(fovRadius * 2, fovRadius * 2)
	strengthLabel.Text = string.format("قوة التحريك: %.3f", aimStrength)
	sliderFill.Size = UDim2.fromScale(aimStrength, 1)
	fovSizeLabel.Text = string.format("حجم الـ FOV: %d", fovRadius)
	fovSliderFill.Size = UDim2.fromScale((fovRadius - 50) / 350, 1)
end

updateUI()

local function toggleESP()
	espEnabled = not espEnabled
	refreshAllESP()
	updateUI()
	saveConfig()
end

local function toggleFOV()
	fovEnabled = not fovEnabled
	updateUI()
	saveConfig()
end

local function toggleWallCheck()
	wallCheckEnabled = not wallCheckEnabled
	updateUI()
	saveConfig()
end

local function toggleNormalESP()
	espNormalEnabled = not espNormalEnabled
	refreshAllESP()
	updateUI()
	saveConfig()
end

local function toggleUniformESP()
	espUniformEnabled = not espUniformEnabled
	refreshAllESP()
	updateUI()
	saveConfig()
end

espButton.MouseButton1Click:Connect(toggleESP)
fovButton.MouseButton1Click:Connect(toggleFOV)
wallCheckButton.MouseButton1Click:Connect(toggleWallCheck)
normalEspButton.MouseButton1Click:Connect(toggleNormalESP)
uniformEspButton.MouseButton1Click:Connect(toggleUniformESP)

-- تحريك الواجهة بالسحب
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

-- زر تقليص/توسيع الواجهة (Minimize)
local isMinimized = false
minimizeButton.MouseButton1Click:Connect(function()
	isMinimized = not isMinimized
	espButton.Visible = not isMinimized
	fovButton.Visible = not isMinimized
	wallCheckButton.Visible = not isMinimized
	normalEspButton.Visible = not isMinimized
	uniformEspButton.Visible = not isMinimized
	strengthLabel.Visible = not isMinimized
	sliderBg.Visible = not isMinimized
	fovSizeLabel.Visible = not isMinimized
	fovSliderBg.Visible = not isMinimized
	panel.Size = isMinimized and UDim2.fromOffset(400, 30) or UDim2.fromOffset(400, 386)
	minimizeButton.Text = isMinimized and "+" or "-"
end)

-- زر إغلاق وإطفاء السكربت بالكامل
closeButton.MouseButton1Click:Connect(function()
	espEnabled = false
	fovEnabled = false
	refreshAllESP()
	for _, conn in ipairs(connections) do
		if conn.Connected then
			conn:Disconnect()
		end
	end
	table.clear(connections)
	screenGui:Destroy()
end)

-- زر حرف K لتشغيل/إيقاف الـ ESP و RightShift لإخفاء/إظهار الواجهة
table.insert(connections, UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.K then
		toggleESP()
	elseif input.KeyCode == Enum.KeyCode.RightShift or input.KeyCode == Enum.KeyCode.Insert then
		panel.Visible = not panel.Visible
	end
end))

-- التحكم بشريط قوة التحريك وشريط حجم الـ FOV
local draggingSlider = false
local draggingFovSlider = false

local function updateSliderFromInput(inputX: number)
	local relative = math.clamp((inputX - sliderBg.AbsolutePosition.X) / sliderBg.AbsoluteSize.X, 0.005, 1)
	aimStrength = relative
	updateUI()
end

local function updateFovSliderFromInput(inputX: number)
	local relative = math.clamp((inputX - fovSliderBg.AbsolutePosition.X) / fovSliderBg.AbsoluteSize.X, 0, 1)
	fovRadius = math.round(50 + relative * 350)
	updateUI()
end

sliderBg.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingSlider = true
		updateSliderFromInput(input.Position.X)
	end
end)

fovSliderBg.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingFovSlider = true
		updateFovSliderFromInput(input.Position.X)
	end
end)

table.insert(connections, UserInputService.InputChanged:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		if draggingSlider then
			updateSliderFromInput(input.Position.X)
		elseif draggingFovSlider then
			updateFovSliderFromInput(input.Position.X)
		end
	end
end))

table.insert(connections, UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		if draggingSlider or draggingFovSlider then
			saveConfig()
		end
		draggingSlider = false
		draggingFovSlider = false
	end
end))

-- =========================
-- تحريك الكاميرا على أقرب ESP داخل الـ FOV (مع فحص الجدران + كلك يمين)
-- =========================
local raycastParams = RaycastParams.new()
raycastParams.FilterType = Enum.RaycastFilterType.Exclude

local function hasLineOfSight(targetPart: BasePart, targetModel: Model): boolean
	local origin = camera.CFrame.Position
	local direction = targetPart.Position - origin

	local filterList = {}
	if localPlayer.Character then
		table.insert(filterList, localPlayer.Character)
	end
	raycastParams.FilterDescendantsInstances = filterList

	local result = Workspace:Raycast(origin, direction, raycastParams)
	if not result then
		return true
	end
	return result.Instance:IsDescendantOf(targetModel)
end

local function getClosestTargetInFOV(): BasePart?
	local viewportSize = camera.ViewportSize
	local screenCenter = Vector2.new(viewportSize.X / 2, viewportSize.Y / 2)
	local closestPart: BasePart? = nil
	local closestDistance = fovRadius

	for model, targetPart in pairs(trackedTargets) do
		if not model.Parent or not targetPart.Parent then
			trackedTargets[model] = nil
		else
			local screenPos, onScreen = camera:WorldToViewportPoint(targetPart.Position)
			if onScreen and screenPos.Z > 0 then
				local dist = (Vector2.new(screenPos.X, screenPos.Y) - screenCenter).Magnitude
				if dist < closestDistance and (not wallCheckEnabled or hasLineOfSight(targetPart, model)) then
					closestDistance = dist
					closestPart = targetPart
				end
			end
		end
	end

	return closestPart
end

local BLUE_ALERT_DISTANCE = 120 -- المسافة التي يظهر عندها التنبيه (بالستد)

local function updateBlueProximityAlert()
	local myPos = camera.CFrame.Position
	if localPlayer.Character then
		local myRoot = localPlayer.Character:FindFirstChild("HumanoidRootPart")
		if myRoot and myRoot:IsA("BasePart") then
			myPos = myRoot.Position
		end
	end

	local closestBlueDist = math.huge
	for model, targetPart in pairs(trackedTargets) do
		if model.Parent and targetPart.Parent and model:FindFirstChild("RRUniform") then
			local dist = (targetPart.Position - myPos).Magnitude
			if dist < closestBlueDist then
				closestBlueDist = dist
			end
		end
	end

	if closestBlueDist <= BLUE_ALERT_DISTANCE then
		blueAlertLabel.Text = string.format("⚠️ تنبيه: لون أزرق قريب! يبعد %.0f studs", closestBlueDist)
		blueAlertLabel.Visible = true
	else
		blueAlertLabel.Visible = false
	end
end

table.insert(connections, RunService.RenderStepped:Connect(function()
	updateBlueProximityAlert()

	if not fovEnabled or not espEnabled then
		return
	end

	-- لا يتحرك إلا عند الضغط المستمر على كلك يمين
	if not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
		return
	end

	local targetPart = getClosestTargetInFOV()
	if targetPart then
		local targetCFrame = CFrame.lookAt(camera.CFrame.Position, targetPart.Position)
		camera.CFrame = camera.CFrame:Lerp(targetCFrame, aimStrength)
	end
end))
