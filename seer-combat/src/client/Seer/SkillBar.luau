--!strict
-- Minimal Seer HUD: Spirituality bar, three skill slots with key and cooldown, one feedback line.
-- Reads server attributes on the player (Spirit, CD_<id> as server ready times); updates 10x per second.
-- Scale-based layout anchored bottom-centre above the touch controls' area.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage").Shared
local Frames = require(Shared.Config.Seer.SeerFrames)
local SeerKit = require(Shared.Config.Seer.SeerKit)
local Status = require(Shared.Combat.Status)

local PAL = SeerKit.Palette
local localPlayer = Players.LocalPlayer

local SkillBar = {}

local IDS = { "DangerSense", "DivinationProbe", "SpiritVisionBurst" }
local KEYS = { DangerSense = "Z", DivinationProbe = "X", SpiritVisionBurst = "C" }

local feedback: TextLabel
local feedbackUntil = 0

function SkillBar.feedback(msg: string)
	feedback.Text = msg
	feedbackUntil = os.clock() + 1.2
end

local function label(parent: Instance, name: string, text: string, size: UDim2, pos: UDim2): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = pos
	l.Text = text
	l.TextScaled = true
	l.Font = Enum.Font.GothamMedium
	l.TextColor3 = PAL.BodyLight
	l.Parent = parent
	return l
end

function SkillBar.Start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "SeerHUD"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.Parent = localPlayer:WaitForChild("PlayerGui")

	local bar = Instance.new("Frame")
	bar.Name = "Bar"
	bar.AnchorPoint = Vector2.new(0.5, 1)
	bar.Position = UDim2.fromScale(0.5, 0.97)
	bar.Size = UDim2.fromScale(0.34, 0.11)
	bar.BackgroundTransparency = 1
	bar.Parent = gui
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = 4.2
	aspect.Parent = bar

	local spiritBack = Instance.new("Frame")
	spiritBack.Name = "Spirit"
	spiritBack.Size = UDim2.fromScale(1, 0.12)
	spiritBack.BackgroundColor3 = PAL.Ink
	spiritBack.BorderSizePixel = 0
	spiritBack.Parent = bar
	local spiritFill = Instance.new("Frame")
	spiritFill.Name = "Fill"
	spiritFill.Size = UDim2.fromScale(1, 1)
	spiritFill.BackgroundColor3 = PAL.Body
	spiritFill.BorderSizePixel = 0
	spiritFill.Parent = spiritBack

	local slots: { [string]: { cd: TextLabel, shade: Frame } } = {}
	for i, id in IDS do
		local slot = Instance.new("Frame")
		slot.Name = id
		slot.Size = UDim2.fromScale(0.31, 0.78)
		slot.Position = UDim2.fromScale((i - 1) * 0.345, 0.2)
		slot.BackgroundColor3 = PAL.Ink
		slot.BackgroundTransparency = 0.15
		slot.Parent = bar
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.12, 0)
		corner.Parent = slot
		local stroke = Instance.new("UIStroke")
		stroke.Color = PAL.Body
		stroke.Thickness = 1.5
		stroke.Parent = slot
		label(slot, "Name", (SeerKit.Display :: any)[id], UDim2.fromScale(0.92, 0.36), UDim2.fromScale(0.04, 0.08))
		local showKeys = UserInputService.KeyboardEnabled and not GuiService:IsTenFootInterface()
		label(slot, "Key", if showKeys then KEYS[id] else "", UDim2.fromScale(0.3, 0.4), UDim2.fromScale(0.04, 0.55))
		local shade = Instance.new("Frame")
		shade.Name = "Shade"
		shade.Size = UDim2.fromScale(1, 1)
		shade.BackgroundColor3 = Color3.new(0, 0, 0)
		shade.BackgroundTransparency = 0.45
		shade.Visible = false
		shade.Parent = slot
		local cd = label(slot, "Cooldown", "", UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.46, 0.48))
		cd.TextColor3 = PAL.Core
		slots[id] = { cd = cd, shade = shade }
	end

	feedback = label(gui, "Feedback", "", UDim2.fromScale(0.4, 0.035), UDim2.fromScale(0.3, 0.8))
	feedback.TextColor3 = PAL.Danger

	task.spawn(function()
		while gui.Parent do
			local now = Status.now()
			local spirit = localPlayer:GetAttribute("Spirit")
			if type(spirit) == "number" then
				spiritFill.Size = UDim2.fromScale(math.clamp(spirit / Frames.Spirit.max, 0, 1), 1)
			end
			for id, s in slots do
				local readyAt = localPlayer:GetAttribute("CD_" .. id)
				local left = if type(readyAt) == "number" then readyAt - now else 0
				s.shade.Visible = left > 0
				s.cd.Text = if left > 0 then string.format("%.1f", left) else ""
			end
			if os.clock() > feedbackUntil then
				feedback.Text = ""
			end
			task.wait(0.1)
		end
	end)
end

return SkillBar
