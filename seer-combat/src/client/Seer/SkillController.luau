--!strict
-- Client side of the three Seer skills: local checks (cooldown and Spirituality from server attributes, state),
-- clips, target picking for the probe, predicted Burst VFX, and intent-only remotes. Server decides outcomes.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage").Shared
local Frames = require(Shared.Config.Seer.SeerFrames)
local SeerKit = require(Shared.Config.Seer.SeerKit)
local Status = require(Shared.Combat.Status)
local Remotes = require(Shared.Net.Remotes)
local AnimPlayer = require(script.Parent.AnimPlayer)
local Locomotion = require(script.Parent.Locomotion)
local CombatController = require(script.Parent.CombatController)
local SeerFX = require(script.Parent.Parent.Effects.Seer.SeerFX)

local F = Frames.F
local SK = Frames.Skills
local localPlayer = Players.LocalPlayer
local machine = CombatController.machine

local SkillController = {}
local intent: RemoteEvent
local castToken = 0

-- Feedback hook for the HUD ("not ready", "no target", ...).
SkillController.onFeedback = function(_msg: string) end

local function ready(id: string, cost: number): boolean
	local readyAt = localPlayer:GetAttribute("CD_" .. id)
	if type(readyAt) == "number" and Status.now() < readyAt then
		SkillController.onFeedback(tostring((SeerKit.Display :: any)[id]) .. " is not ready")
		return false
	end
	local spirit = localPlayer:GetAttribute("Spirit")
	if type(spirit) == "number" and spirit < cost then
		SkillController.onFeedback("Not enough " .. SeerKit.Display.Spirit)
		return false
	end
	return true
end

local function canStart(): boolean
	local c = CombatController.context()
	return c ~= nil and c.humanoid.Health > 0 and Status.canAct(c.char) and machine.state == "Idle"
end

local function finishAfter(seconds: number, token: number)
	task.delay(seconds, function()
		if castToken == token and (machine.state == "Casting" or machine.state == "Channeling") then
			machine:force("Idle", os.clock())
			CombatController.stopAction()
		end
	end)
end

-- Probe target: what the pointer is over, else the nearest live Humanoid in a 35 deg cone of the camera
-- (gamepad and touch), preferring Exposed targets.
local function pickTarget(c: { char: Model, root: BasePart }): Model?
	local cam = Workspace.CurrentCamera
	if not cam then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { c.char }
	if UserInputService.MouseEnabled then
		local m = UserInputService:GetMouseLocation()
		local ray = cam:ViewportPointToRay(m.X, m.Y)
		local hit = Workspace:Raycast(ray.Origin, ray.Direction * 200, params)
		local model = hit and hit.Instance:FindFirstAncestorOfClass("Model")
		local hum = model and model:FindFirstChildOfClass("Humanoid")
		if model and hum and hum.Health > 0 then
			return model
		end
	end
	local best: Model? = nil
	local bestScore = math.huge
	local look = cam.CFrame.LookVector
	local cos = math.cos(math.rad(35))
	for _, inst in Workspace:GetPartBoundsInRadius(c.root.Position, SK.DivinationProbe.range) do
		local model = inst:FindFirstAncestorOfClass("Model")
		if model and model ~= c.char then
			local hum = model:FindFirstChildOfClass("Humanoid")
			local r = model:FindFirstChild("HumanoidRootPart")
			if hum and hum.Health > 0 and r and r:IsA("BasePart") then
				local to = r.Position - cam.CFrame.Position
				if to.Unit:Dot(look) >= cos then
					local score = (r.Position - c.root.Position).Magnitude
					if Status.active(model, Status.Attr.Exposed) then
						score -= 100
					end
					if score < bestScore then
						bestScore = score
						best = model
					end
				end
			end
		end
	end
	return best
end

function SkillController.cast(id: string)
	if not canStart() then
		return
	end
	local c = CombatController.context()
	if not c then
		return
	end
	local t = os.clock()
	if id == "DangerSense" then
		local cfg = SK.DangerSense
		if not ready(id, cfg.cost) then
			return
		end
		castToken += 1
		machine:force("Casting", t)
		AnimPlayer.play(c.tracks, cfg.anim)
		CombatController.setClip(cfg.anim)
		intent:FireServer("Skill", id)
		finishAfter(F(cfg.clipF), castToken)
	elseif id == "DivinationProbe" then
		local cfg = SK.DivinationProbe
		if not ready(id, cfg.cost) then
			return
		end
		local target = pickTarget(c)
		if not target then
			SkillController.onFeedback("No target")
			return
		end
		castToken += 1
		machine:force("Channeling", t)
		Locomotion.actionMult = cfg.moveMult
		local track = AnimPlayer.play(c.tracks, cfg.anim)
		CombatController.setClip(cfg.anim)
		AnimPlayer.onMarker(track, cfg.anim, "ChannelStart", function()
			if machine.state == "Channeling" then
				AnimPlayer.play(c.tracks, cfg.loopAnim)
				CombatController.setClip(cfg.loopAnim)
			end
		end)
		intent:FireServer("Skill", id, target)
		-- Safety net: the server's ProbeEnd normally ends the channel first.
		finishAfter(F(cfg.castF) + cfg.channel + 1, castToken)
	elseif id == "SpiritVisionBurst" then
		local cfg = SK.SpiritVisionBurst
		if not ready(id, cfg.cost) then
			return
		end
		castToken += 1
		machine:force("Casting", t)
		Locomotion.actionMult = 0.2
		local track = AnimPlayer.play(c.tracks, cfg.anim)
		CombatController.setClip(cfg.anim)
		intent:FireServer("Skill", id)
		SeerFX.burst(c.char, if track then { track } else nil)
		finishAfter(F(cfg.clipF), castToken)
	end
end

-- Server said the probe ended (for this client's own character).
function SkillController.onOwnProbeEnd()
	local c = CombatController.context()
	if not c then
		return
	end
	local cfg = SK.DivinationProbe
	AnimPlayer.stop(c.tracks, cfg.loopAnim)
	AnimPlayer.play(c.tracks, cfg.releaseAnim)
	CombatController.setClip(nil)
	if machine.state == "Channeling" then
		machine:force("Idle", os.clock())
	end
	Locomotion.actionMult = 1
end

function SkillController.Start()
	intent = Remotes.get(Remotes.Names.Intent)
	local ContextActionService = game:GetService("ContextActionService")
	for _, id in { "DangerSense", "DivinationProbe", "SpiritVisionBurst" } do
		local b = SeerKit.Bindings[id]
		ContextActionService:BindAction("Seer" .. id, function(_, state: Enum.UserInputState)
			if state == Enum.UserInputState.Begin then
				SkillController.cast(id)
			end
			return Enum.ContextActionResult.Pass
		end, b.touch, table.unpack(b.keys))
		if b.touch then
			ContextActionService:SetTitle("Seer" .. id, tostring((SeerKit.Display :: any)[id]))
		end
	end
end

return SkillController
