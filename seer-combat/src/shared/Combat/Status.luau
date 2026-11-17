--!strict
-- Status read helpers shared by server and client. Every timed status is an absolute end time in
-- Workspace:GetServerTimeNow() stored as an attribute on the character model, so it expires by itself,
-- needs no countdown remote and reads the same on every machine (vault "Server combat system rules").
-- Only the server writes these (Systems/Combat/StatusService).

local Workspace = game:GetService("Workspace")

local Status = {}

Status.Attr = {
	Hitstun = "HitstunUntil", -- no attacks or casts; move x0.5
	Stun = "StunUntil", -- rooted, no attacks or casts
	Blind = "BlindUntil", -- players: screen effect; NPCs: lose targets beyond 8 studs
	Slow = "SlowUntil",
	SlowMult = "SlowMult",
	IFrame = "IFrameUntil", -- dash invulnerability
	CCImmune = "CCImmuneUntil", -- after the hitstun cap
	Exposed = "ExposedUntil", -- Cane Sweep mark
	Divined = "DivinedUntil", -- Divination Probe debuff (+15% damage taken)
	DangerSense = "DangerSenseUntil",
	Channel = "ChannelUntil",
	ChannelMult = "ChannelMoveMult",
	Rank = "ReactRank", -- rank of the reaction currently playing
	RankUntil = "ReactRankUntil",
	ChainStart = "HitstunChainStart",
}

-- Reaction ladder: a lower reaction never interrupts a higher one.
Status.Rank = { None = 0, Flinch = 1, Heavy = 2, Stagger = 3, Caught = 4, Stun = 5, Death = 6 }

function Status.now(): number
	return Workspace:GetServerTimeNow()
end

function Status.untilOf(model: Instance, attr: string): number
	local v = model:GetAttribute(attr)
	return if type(v) == "number" then v else 0
end

function Status.active(model: Instance, attr: string, now: number?): boolean
	return Status.untilOf(model, attr) > (now or Status.now())
end

-- True when the model may start an attack or a cast.
function Status.canAct(model: Instance, now: number?): boolean
	local t = now or Status.now()
	return not (Status.active(model, Status.Attr.Hitstun, t) or Status.active(model, Status.Attr.Stun, t))
end

-- Movement multiplier from statuses (the client's WalkSpeed writer multiplies its gait speed by this).
function Status.moveMult(model: Instance, now: number?): number
	local t = now or Status.now()
	if Status.active(model, Status.Attr.Stun, t) then
		return 0
	end
	local m = 1
	if Status.active(model, Status.Attr.Hitstun, t) then
		m *= 0.5
	end
	if Status.active(model, Status.Attr.Slow, t) then
		local s = model:GetAttribute(Status.Attr.SlowMult)
		m *= if type(s) == "number" then math.clamp(s, 0, 1) else 1
	end
	if Status.active(model, Status.Attr.Channel, t) then
		local c = model:GetAttribute(Status.Attr.ChannelMult)
		m *= if type(c) == "number" then math.clamp(c, 0, 1) else 1
	end
	return m
end

return Status
