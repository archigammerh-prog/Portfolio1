--!strict
-- What the Seer perceives (local player only): Danger Sense highlights and hidden-thing markers, incoming-
-- attack warnings, the Divination read-out, and the blind screen when hit by a Spirit Vision Burst.
-- Highlights: one persistent Highlight per slot (pool of 24, under the shared client limit), outline-led with a
-- faint fill, see-through-walls on purpose (AlwaysOnTop) because that is the skill. Flashes animate the existing
-- Highlight instead of creating new ones.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage").Shared
local Frames = require(Shared.Config.Seer.SeerFrames)
local SeerKit = require(Shared.Config.Seer.SeerKit)
local Status = require(Shared.Combat.Status)

local PAL = SeerKit.Palette
local localPlayer = Players.LocalPlayer

local SenseView = {}

-- Highlights -----------------------------------------------------------------------------------------------

type Slot = { hl: Highlight, model: Model?, threat: string }
local slots: { Slot } = {}
local bySlotModel: { [Model]: Slot } = {}
local senseUntil = 0
local folder: Folder -- BillboardGuis (PlayerGui)
local hlFolder: Folder -- Highlights (client-only, under the camera so they render in the 3D world)

local function makeSlots()
	folder = Instance.new("Folder")
	folder.Name = "SeerSense"
	folder.Parent = localPlayer:WaitForChild("PlayerGui")
	hlFolder = Instance.new("Folder")
	hlFolder.Name = "SeerSenseHighlights"
	hlFolder.Parent = Workspace.CurrentCamera
	for i = 1, Frames.Skills.DangerSense.maxReveals do
		local hl = Instance.new("Highlight")
		hl.Name = "Reveal" .. i
		hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		hl.FillTransparency = 1
		hl.OutlineTransparency = 0
		hl.Enabled = false
		hl.Parent = hlFolder
		slots[i] = { hl = hl, model = nil, threat = "Neutral" }
	end
end

local function clearSlots()
	for _, s in slots do
		s.hl.Enabled = false
		s.hl.Adornee = nil
		s.model = nil
	end
	table.clear(bySlotModel)
end

-- Hidden-thing markers (positions only).
local markers: { BillboardGui } = {}
local markerAnchor: Part
local function markerAt(i: number): BillboardGui
	local m = markers[i]
	if m then
		return m
	end
	local att = Instance.new("Attachment")
	att.Name = "SeerHidden" .. i
	att.Parent = markerAnchor
	local gui = Instance.new("BillboardGui")
	gui.Name = "SeerHiddenMark" .. i
	gui.Size = UDim2.fromOffset(28, 28)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.Adornee = att
	gui.Enabled = false
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = "!"
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = PAL.Hidden
	label.TextStrokeTransparency = 0.3
	label.Parent = gui
	gui.Parent = folder
	markers[i] = gui
	return gui
end

function SenseView.onReveal(models: { Model? }, threats: { string }, hidden: { Vector3 }, untilT: number)
	if type(models) ~= "table" or type(threats) ~= "table" or type(hidden) ~= "table" then
		return
	end
	senseUntil = if type(untilT) == "number" then untilT else 0
	clearSlots()
	local n = 0
	for i, model in models do
		-- Streamed-out models arrive as nil; skip them.
		if typeof(model) == "Instance" and model:IsA("Model") and n < #slots then
			n += 1
			local s = slots[n]
			local threat = if threats[i] == "Danger" then "Danger" else "Neutral"
			s.model = model
			s.threat = threat
			s.hl.Adornee = model
			s.hl.OutlineColor = if threat == "Danger" then PAL.Danger else PAL.Neutral
			s.hl.FillColor = s.hl.OutlineColor
			s.hl.FillTransparency = if threat == "Danger" then 0.85 else 1
			s.hl.Enabled = true
			bySlotModel[model] = s
		end
	end
	for _, m in markers do
		m.Enabled = false
	end
	for i, pos in hidden do
		if typeof(pos) == "Vector3" and i <= 12 then
			local gui = markerAt(i)
			local att = gui.Adornee :: Attachment
			att.WorldPosition = pos + Vector3.new(0, 2, 0)
			gui.Enabled = true
		end
	end
end

-- Warning arrow at the screen edge, pointing at the attacker.
local arrowGui: ScreenGui
local arrow: TextLabel
local warnUntil = 0
local warnFrom: Model? = nil

function SenseView.onWarn(attacker: Model?, hitAt: number)
	if typeof(attacker) ~= "Instance" or type(hitAt) ~= "number" then
		return
	end
	warnFrom = attacker
	warnUntil = hitAt + 0.15
	local s = bySlotModel[attacker]
	if s then
		-- Flash the existing Highlight white, then back (never a new Highlight).
		s.hl.FillColor = PAL.Core
		s.hl.FillTransparency = 0.3
		TweenService:Create(s.hl, TweenInfo.new(0.25), { FillTransparency = 0.85 }):Play()
		task.delay(0.25, function()
			s.hl.FillColor = s.hl.OutlineColor
		end)
	end
end

-- Divination read-out above the target -----------------------------------------------------------------------

local readout: BillboardGui
local readoutText: TextLabel
local readoutUntil = 0
local readoutTarget: Model? = nil

function SenseView.onDivined(target: Model?, health: number, maxHealth: number, untilT: number)
	if typeof(target) ~= "Instance" or not target:IsA("Model") then
		return
	end
	local head = target:FindFirstChild("Head") or target:FindFirstChild("HumanoidRootPart")
	if not head then
		return
	end
	readoutTarget = target
	readoutUntil = if type(untilT) == "number" then untilT else 0
	readout.Adornee = head :: any
	local pct = if type(health) == "number" and type(maxHealth) == "number" and maxHealth > 0
		then math.floor(health / maxHealth * 100)
		else 0
	readoutText.Text = string.format("%s\nHP %d%%", SeerKit.Display.DivinedTag, pct)
	readout.Enabled = true
end

-- Blind (local player hit by Spirit Vision Burst) -------------------------------------------------------------

local blindCC: ColorCorrectionEffect
local blindBlur: BlurEffect
local blindUntil = 0

function SenseView.onBlind(untilT: number)
	if type(untilT) ~= "number" then
		return
	end
	blindUntil = math.max(blindUntil, untilT)
	blindCC.Enabled = true
	blindBlur.Enabled = true
	TweenService:Create(blindCC, TweenInfo.new(0.1), { Saturation = -0.8, Brightness = -0.25, Contrast = 0.2 }):Play()
	TweenService:Create(blindBlur, TweenInfo.new(0.1), { Size = 14 }):Play()
end

-- Loop -------------------------------------------------------------------------------------------------------------

local function update()
	local now = Status.now()
	if senseUntil > 0 and now >= senseUntil then
		senseUntil = 0
		clearSlots()
		for _, m in markers do
			m.Enabled = false
		end
	end

	-- Edge arrow toward the attacker while a warning is live.
	local cam = Workspace.CurrentCamera
	local aRoot = warnFrom and warnFrom:FindFirstChild("HumanoidRootPart")
	if now < warnUntil and cam and aRoot and aRoot:IsA("BasePart") then
		local rel = cam.CFrame:PointToObjectSpace(aRoot.Position)
		local ang = math.atan2(rel.X, -rel.Z)
		local vp = cam.ViewportSize
		local r = math.min(vp.X, vp.Y) * 0.32
		arrow.Position = UDim2.fromOffset(vp.X / 2 + math.sin(ang) * r, vp.Y / 2 - math.cos(ang) * r)
		arrow.Rotation = math.deg(ang)
		arrow.Visible = true
	else
		arrow.Visible = false
	end

	if readout.Enabled and (now >= readoutUntil or not (readoutTarget and readoutTarget.Parent)) then
		readout.Enabled = false
		readoutTarget = nil
	end

	if blindCC.Enabled and now >= blindUntil - 0.4 then
		local left = blindUntil - now
		if left <= 0 then
			blindCC.Enabled = false
			blindBlur.Enabled = false
		else
			local k = left / 0.4
			blindCC.Saturation = -0.8 * k
			blindCC.Brightness = -0.25 * k
			blindBlur.Size = 14 * k
		end
	end
end

function SenseView.Start()
	makeSlots()

	markerAnchor = Instance.new("Part")
	markerAnchor.Name = "SeerMarkerAnchor"
	markerAnchor.Anchored, markerAnchor.CanCollide, markerAnchor.CanQuery, markerAnchor.CanTouch = true, false, false, false
	markerAnchor.Transparency = 1
	markerAnchor.Size = Vector3.one * 0.1
	markerAnchor.Parent = Workspace.CurrentCamera

	arrowGui = Instance.new("ScreenGui")
	arrowGui.Name = "SeerWarn"
	arrowGui.IgnoreGuiInset = true
	arrowGui.ResetOnSpawn = false
	arrowGui.Parent = localPlayer:WaitForChild("PlayerGui")
	arrow = Instance.new("TextLabel")
	arrow.Name = "Arrow"
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.Size = UDim2.fromOffset(44, 44)
	arrow.BackgroundTransparency = 1
	arrow.Text = "▲"
	arrow.TextScaled = true
	arrow.TextColor3 = PAL.Danger
	arrow.TextStrokeTransparency = 0.2
	arrow.Visible = false
	arrow.Parent = arrowGui

	readout = Instance.new("BillboardGui")
	readout.Name = "SeerReadout"
	readout.Size = UDim2.fromOffset(220, 54)
	readout.StudsOffset = Vector3.new(0, 2.6, 0)
	readout.AlwaysOnTop = true
	readout.LightInfluence = 0
	readout.Enabled = false
	readout.Parent = folder
	readoutText = Instance.new("TextLabel")
	readoutText.Size = UDim2.fromScale(1, 1)
	readoutText.BackgroundColor3 = PAL.Ink
	readoutText.BackgroundTransparency = 0.25
	readoutText.TextColor3 = PAL.BodyLight
	readoutText.Font = Enum.Font.GothamMedium
	readoutText.TextScaled = true
	readoutText.Parent = readout
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = readoutText

	blindCC = Instance.new("ColorCorrectionEffect")
	blindCC.Name = "SeerBlind"
	blindCC.TintColor = Color3.fromHex("#B8C8E8")
	blindCC.Enabled = false
	blindCC.Parent = Lighting
	blindBlur = Instance.new("BlurEffect")
	blindBlur.Name = "SeerBlindBlur"
	blindBlur.Size = 0
	blindBlur.Enabled = false
	blindBlur.Parent = Lighting

	RunService.RenderStepped:Connect(update)
	localPlayer.CharacterAdded:Connect(function()
		clearSlots()
		blindUntil = 0
	end)
end

return SenseView
