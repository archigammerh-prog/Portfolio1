--!strict
-- The single damage path. Every hit goes through hurt(): i-frames, damage-taken modifiers, reaction,
-- knockback (through the owner), threat memory, and one HitConfirmed broadcast for client FX.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage").Shared
local Frames = require(Shared.Config.Seer.SeerFrames)
local Status = require(Shared.Combat.Status)
local StatusService = require(script.Parent.StatusService)

local A = Status.Attr

local DamageCore = {}

export type HitInfo = {
	source: string, -- "M1_1", "M1_2", "M1_3", "SpiritVisionBurst", ...
	amount: number,
	reaction: Frames.Reaction,
	hitstun: number,
	knockback: number?,
	slow: number?,
	slowFor: number?,
	exposed: number?,
}

-- Set by Main: (kind, ...) broadcast to clients, and a private send to one player.
DamageCore.broadcast = function(_kind: string, ...: any) end
DamageCore.sendTo = function(_player: Player, _kind: string, ...: any) end

-- Threat memory for Danger Sense: who last hit whom, in server time.
local lastAttacker: { [Model]: { by: Model, at: number } } = setmetatable({}, { __mode = "k" }) :: any
function DamageCore.lastAttackerOf(model: Model): (Model?, number)
	local rec = lastAttacker[model]
	if rec then
		return rec.by, rec.at
	end
	return nil, 0
end

local function knock(target: Model, root: BasePart, velocity: Vector3)
	local owner = Players:GetPlayerFromCharacter(target)
	if owner then
		DamageCore.sendTo(owner, "Knockback", velocity) -- the owning client moves its own assembly
	else
		local ok, netOwner = pcall(root.GetNetworkOwner, root)
		if ok and netOwner == nil then
			root.AssemblyLinearVelocity = velocity
		end
	end
end

-- Returns true when the hit landed (false when dodged, dead or invalid).
function DamageCore.hurt(attacker: Model, target: Model, info: HitInfo): boolean
	local hum = target:FindFirstChildOfClass("Humanoid")
	local root = target:FindFirstChild("HumanoidRootPart")
	if not hum or hum.Health <= 0 or not (root and root:IsA("BasePart")) then
		return false
	end
	local now = Status.now()
	if Status.active(target, A.IFrame, now) then
		DamageCore.broadcast("Dodged", target, attacker)
		return false
	end

	local amount = info.amount
	if Status.active(target, A.Divined, now) then
		amount *= Frames.Skills.DivinationProbe.damageTakenMult
	end
	if not (amount == amount and amount >= 0 and amount < 1e6) then
		return false
	end
	hum:TakeDamage(amount)
	lastAttacker[target] = { by = attacker, at = now }

	StatusService.react(target, info.reaction, info.hitstun, now)
	if info.slow and info.slowFor then
		StatusService.slow(target, info.slow, info.slowFor, now)
	end
	if info.exposed and info.exposed > 0 then
		StatusService.extend(target, A.Exposed, now + info.exposed)
	end
	if info.knockback and info.knockback > 0 then
		local aRoot = attacker:FindFirstChild("HumanoidRootPart")
		if aRoot and aRoot:IsA("BasePart") then
			local away = root.Position - aRoot.Position
			local flat = Vector3.new(away.X, 0, away.Z)
			if flat.Magnitude > 1e-3 then
				knock(target, root, flat.Unit * info.knockback + Vector3.new(0, 6, 0))
			end
		end
	end

	DamageCore.broadcast("Hit", attacker, target, info.source, math.floor(amount * 10 + 0.5) / 10)
	return true
end

return DamageCore
