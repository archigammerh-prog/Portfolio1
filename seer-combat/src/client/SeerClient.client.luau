--!strict
-- seer-lab client entry: starts the Seer modules and routes the one FX remote to them.
-- Events about the local player's own character that it already predicted (Swing, Dash, Cast) are ignored.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage").Shared
local Remotes = require(Shared.Net.Remotes)

local Seer = script.Parent.Seer
local SeerFX = require(script.Parent.Effects.Seer.SeerFX)
local CombatController = require(Seer.CombatController)
local SkillController = require(Seer.SkillController)
local SenseView = require(Seer.SenseView)
local SkillBar = require(Seer.SkillBar)

local localPlayer = Players.LocalPlayer

SeerFX.Start()
SenseView.Start()
SkillBar.Start()
CombatController.Start()
SkillController.Start()
SkillController.onFeedback = SkillBar.feedback

local function isModel(v: any): boolean
	return typeof(v) == "Instance" and v:IsA("Model")
end

local function own(model: any): boolean
	return model ~= nil and model == localPlayer.Character
end

local handlers: { [string]: (...any) -> () } = {
	Swing = function(attacker, step)
		if isModel(attacker) and not own(attacker) and type(step) == "number" then
			SeerFX.swing(attacker, step)
		end
	end,
	Hit = function(attacker, target)
		if isModel(target) then
			SeerFX.impact(if isModel(attacker) then attacker else nil, target)
		end
	end,
	Dodged = function(target)
		if isModel(target) then
			SeerFX.dodge(target)
		end
	end,
	Dash = function(model, dir)
		if isModel(model) and not own(model) and typeof(dir) == "Vector3" then
			SeerFX.dash(model, dir)
		end
	end,
	Cast = function(model, skill)
		if isModel(model) and not own(model) and skill == "SpiritVisionBurst" then
			SeerFX.burst(model)
		end
	end,
	DangerSense = function(model, untilT)
		if isModel(model) and type(untilT) == "number" then
			SeerFX.dangerSense(model, untilT)
		end
	end,
	ProbeStart = function(caster, target)
		if isModel(caster) and isModel(target) then
			SeerFX.probeStart(caster, target)
		end
	end,
	ProbeEnd = function(caster, success, target)
		if isModel(caster) then
			SeerFX.probeEnd(caster, success == true, if isModel(target) then target else nil)
			if own(caster) then
				SkillController.onOwnProbeEnd()
			end
		end
	end,
	Reveal = SenseView.onReveal,
	Warn = SenseView.onWarn,
	Divined = SenseView.onDivined,
	Blind = SenseView.onBlind,
	Knockback = CombatController.onKnockback,
	M1Sync = CombatController.onM1Sync,
	Interrupted = CombatController.onInterrupted,
}

Remotes.get(Remotes.Names.FX).OnClientEvent:Connect(function(kind: any, ...: any)
	local fn = if type(kind) == "string" then handlers[kind] else nil
	if fn then
		fn(...)
	end
end)
