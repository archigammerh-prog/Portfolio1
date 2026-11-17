--!strict
-- The only writer of combat statuses. Absolute server-time end times as attributes (merged with max), so a
-- status can never get stuck after an error and needs no per-effect timer (vault "Server combat system rules").
-- Owns the reaction ladder, the continuous-hitstun cap and diminishing returns per CC category
-- (vault "Melee combat frame data").

local Frames = require(game:GetService("ReplicatedStorage").Shared.Config.Seer.SeerFrames)
local Status = require(game:GetService("ReplicatedStorage").Shared.Combat.Status)

local A = Status.Attr
local CC = Frames.CC

local StatusService = {}

-- Set by CombatService: called when a reaction of Stagger or higher must cancel the target's action.
StatusService.onInterrupt = nil :: ((model: Model) -> ())?

type DR = { count: number, resetAt: number }
local drTable: { [Model]: { [string]: DR } } = setmetatable({}, { __mode = "k" }) :: any

local function extend(model: Model, attr: string, untilT: number)
	if untilT > Status.untilOf(model, attr) then
		model:SetAttribute(attr, untilT)
	end
end
StatusService.extend = extend

function StatusService.clear(model: Model, attr: string)
	model:SetAttribute(attr, nil)
end

-- Diminishing returns multiplier for a CC category ("Stun", "Blind"); advances the counter.
function StatusService.diminish(model: Model, category: string, now: number): number
	local per = drTable[model]
	if not per then
		per = {}
		drTable[model] = per
	end
	local d = per[category]
	if not d or now >= d.resetAt then
		d = { count = 0, resetAt = now + CC.drReset }
		per[category] = d
	end
	d.count += 1
	d.resetAt = now + CC.drReset
	return CC.diminishing[math.min(d.count, #CC.diminishing)]
end

-- Apply a hit reaction. Returns the hitstun actually applied (0 when immune or outranked).
function StatusService.react(model: Model, reaction: Frames.Reaction, hitstun: number, now: number): number
	if reaction == "None" or hitstun <= 0 then
		return 0
	end
	if Status.active(model, A.CCImmune, now) then
		return 0
	end
	local rank = Status.Rank[reaction] or 0
	local rawRank = model:GetAttribute(A.Rank)
	local curRank = if Status.active(model, A.RankUntil, now) and type(rawRank) == "number" then rawRank else 0
	if rank < curRank then
		return 0 -- a lower reaction never interrupts a higher one
	end

	-- Continuous hitstun cap: 2.5 s on one target, then 0.5 s immunity.
	local inStun = Status.active(model, A.Hitstun, now)
	local chainStart = if inStun then Status.untilOf(model, A.ChainStart) else now
	if not inStun then
		model:SetAttribute(A.ChainStart, now)
	end
	local allowed = CC.hitstunCap - (now - chainStart)
	local applied = math.min(hitstun, math.max(0, allowed))
	if applied < hitstun then
		extend(model, A.CCImmune, now + applied + CC.immuneAfterCap)
	end
	if applied <= 0 then
		return 0
	end

	extend(model, A.Hitstun, now + applied)
	model:SetAttribute(A.Rank, rank)
	model:SetAttribute(A.RankUntil, now + applied)
	if rank >= Status.Rank.Stagger and StatusService.onInterrupt then
		(StatusService.onInterrupt :: (Model) -> ())(model)
	end
	return applied
end

-- Hard crowd control with diminishing returns. Returns the duration applied.
function StatusService.stun(model: Model, duration: number, now: number): number
	if Status.active(model, A.CCImmune, now) then
		return 0
	end
	local d = duration * StatusService.diminish(model, "Stun", now)
	if d <= 0 then
		return 0
	end
	extend(model, A.Stun, now + d)
	model:SetAttribute(A.Rank, Status.Rank.Stun)
	model:SetAttribute(A.RankUntil, now + d)
	if StatusService.onInterrupt then
		(StatusService.onInterrupt :: (Model) -> ())(model)
	end
	return d
end

function StatusService.blind(model: Model, duration: number, now: number): number
	local d = duration * StatusService.diminish(model, "Blind", now)
	if d > 0 then
		extend(model, A.Blind, now + d)
	end
	return d
end

function StatusService.slow(model: Model, mult: number, duration: number, now: number)
	-- Keep the strongest slow while two overlap.
	local cur = model:GetAttribute(A.SlowMult)
	if Status.active(model, A.Slow, now) and type(cur) == "number" and cur < mult then
		mult = cur
	end
	model:SetAttribute(A.SlowMult, mult)
	extend(model, A.Slow, now + duration)
end

return StatusService
