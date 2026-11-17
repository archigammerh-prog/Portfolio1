--!strict
-- Seer (Sequence 9) frame data. One source of truth for the server (hit timing, pacing, reach), the client
-- (buffer, animation, VFX) and the tests (data hit frame == animation Hit marker).
-- Frames are animation frames at 60 fps (the Blender clips are authored at 60 fps).
-- Base numbers come from the Roblox 3D Vault notes "Melee combat frame data" and "Server combat system rules"
-- (measured "fw" values where they exist); Seer-specific values are marked P (proposal, needs a playtest).

local FPS = 60
local function F(frames: number): number
	return frames / FPS
end

export type Reaction = "None" | "Flinch" | "Heavy" | "Stagger" | "Caught" | "Stun"
export type SwingDef = {
	step: number,
	id: string,
	anim: string,
	clipF: number, -- clip length in frames
	vfxF: number, -- "VFX" marker: the matching VFX timeline's frame 0
	hitF: number, -- "Hit" marker: the server queries the hit shape here
	activeEndF: number, -- last active frame (hitbox display, late grace window)
	cancelF: number, -- dash-cancel allowed from here (~70% of recovery)
	reach: number, -- studs from the attacker's root
	halfAngle: number, -- cone half-angle in degrees
	damageMult: number, -- x BASE_DAMAGE
	reaction: Reaction,
	hitstun: number, -- seconds
	slow: number?, -- target move multiplier for slowFor seconds
	slowFor: number?,
	knockback: number, -- studs/s, away from the attacker
	exposed: number, -- seconds of the Exposed mark on the target (0 = none)
	moveMult: number, -- attacker's own move multiplier while the clip plays
	upperBodyOnly: boolean, -- legs stripped so it blends with locomotion
}

local Frames = {}
Frames.FPS = FPS
Frames.F = F

Frames.BASE_DAMAGE = 8 -- P
Frames.COMBO_WINDOW = 0.9 -- fw: next press within this many seconds of the swing end continues the chain
Frames.INPUT_BUFFER = 0.15 -- fw
Frames.CHAIN_END_LAG = 0.6 -- P: extra gap after the finisher before H1 can start again
Frames.MAX_QUEUED_SWINGS = 2 -- server delays (never refuses) up to this many bunched presses

-- 3-hit chain. Hit times keep the vault chain's 0.20 / 0.217 / 0.30 s rhythm (fw), trimmed to 3 steps.
Frames.M1 = {
	{
		step = 1,
		id = "PalmStrike",
		anim = "M1_PalmStrike",
		clipF = 25, -- 0.417 s
		vfxF = 9,
		hitF = 12, -- 0.200 s  startup f0-11, active f12-14, recovery f15-24
		activeEndF = 14,
		cancelF = 22,
		reach = 8,
		halfAngle = 50, -- precise palm: narrower than the sword's 60
		damageMult = 1.0,
		reaction = "Flinch",
		hitstun = 0.35, -- P
		knockback = 0,
		exposed = 0,
		moveMult = 1.0,
		upperBodyOnly = true,
	} :: SwingDef,
	{
		step = 2,
		id = "CounterPivot",
		anim = "M1_CounterPivot",
		clipF = 27, -- 0.450 s
		vfxF = 10,
		hitF = 13, -- 0.217 s  startup f0-12, active f13-15, recovery f16-26
		activeEndF = 15,
		cancelF = 24,
		reach = 8.5,
		halfAngle = 70,
		damageMult = 1.0,
		reaction = "Flinch",
		hitstun = 0.35, -- P
		slow = 0.5, -- "disrupts posture": target moves at half speed (P)
		slowFor = 0.8,
		knockback = 0,
		exposed = 0,
		moveMult = 0.6, -- side-step pivot keys the legs
		upperBodyOnly = false,
	} :: SwingDef,
	{
		step = 3,
		id = "CaneSweep",
		anim = "M1_CaneSweep",
		clipF = 37, -- 0.617 s
		vfxF = 12,
		hitF = 18, -- 0.300 s  startup f0-17, active f18-21, recovery f22-36
		activeEndF = 21,
		cancelF = 33,
		reach = 10, -- the cane adds reach
		halfAngle = 90,
		damageMult = 1.6,
		reaction = "Stagger",
		hitstun = 0.6, -- fw (finisher step)
		knockback = 22, -- P (vault finisher uses 30; the Seer is not a bruiser)
		exposed = 2.5, -- P: opens the target for Divination Probe
		moveMult = 0.4,
		upperBodyOnly = false,
	} :: SwingDef,
}

-- Minimum time from one swing's start to the next swing's start (server bank pacing).
-- Vault rule: when a swing hits later than the next one, delay the next press by the hit-time difference.
function Frames.gapAfter(step: number): number
	local def = Frames.M1[step]
	local nextStep = if step >= #Frames.M1 then 1 else step + 1
	local nextDef = Frames.M1[nextStep]
	local gap = F(def.clipF)
	if step >= #Frames.M1 then
		gap += Frames.CHAIN_END_LAG
	end
	local hitDiff = F(def.hitF) - F(nextDef.hitF)
	if hitDiff > 0 then
		gap += hitDiff
	end
	return math.max(gap, 0.42) -- fw minimum gap between chain links
end

-- Movement (studs/s). Gait thresholds have hysteresis so the gait never flickers on slopes.
Frames.Move = {
	WalkSpeed = 9,
	JogSpeed = 16,
	SprintSpeed = 24,
	JumpHeight = 7.2,
	WalkMax = 12, -- above this: jog
	JogMax = 20, -- above this: sprint
	IdleBelow = 0.6,
	Hysteresis = 1.0,
}

-- Mist Step (evasion dash). fw: immunity 0.40 s from server receipt; P: distance 14, cooldown 2 s.
Frames.Dash = {
	anim = "MistStep",
	clipF = 22,
	startF = 2, -- "DashStart"
	endF = 13, -- "DashEnd"
	distance = 14,
	duration = F(11),
	iframes = 0.40,
	cooldown = 2.0,
	slack = 3, -- studs of server tolerance on top of walk drift
}

-- Skills. Ability timing (fw): the server applies the effect at (marker - one-way latency).
Frames.Skills = {
	DangerSense = {
		anim = "Skill_DangerSense",
		clipF = 48,
		activateF = 30, -- "Activate"
		duration = 8, -- P
		cooldown = 18, -- P
		cost = 20,
		radius = 60, -- reveal radius in studs
		refresh = 0.5, -- seconds between server scans
		maxReveals = 24, -- Highlight slots are shared by the whole client; keep headroom
		warnPadding = 6, -- studs added to an attacker's reach for the incoming-attack warning
	},
	DivinationProbe = {
		anim = "Skill_ProbeCast",
		loopAnim = "Skill_ProbeChannel",
		releaseAnim = "Skill_ProbeRelease",
		castF = 12, -- "ChannelStart"
		channel = 1.2, -- P
		channelExposed = 0.6, -- P: halved on an Exposed target (Cane Sweep synergy)
		range = 40,
		rangeGrace = 5,
		cooldown = 14, -- P
		interruptedCooldown = 7,
		cost = 25,
		debuff = 6, -- P: seconds of Divined
		damageTakenMult = 1.15, -- P
		moveMult = 0.3,
	},
	SpiritVisionBurst = {
		anim = "Skill_SpiritBurst",
		clipF = 60,
		hitF = 27, -- "Hit"
		radius = 12,
		damageMult = 1.2,
		stun = 0.6, -- micro-stun (root, no attacks)
		blind = 1.5, -- total overwhelm time incl. the stun (brief per the request)
		cooldown = 16, -- P
		cost = 35,
	},
}

-- Spirituality (the class resource): server-owned.
Frames.Spirit = { max = 100, regen = 4, regenDelay = 1.5 }

-- Crowd-control safety (fw "Melee combat frame data").
Frames.CC = {
	hitstunCap = 2.5, -- continuous hitstun on one target
	immuneAfterCap = 0.5,
	diminishing = { 1, 0.5, 0.25, 0 }, -- per CC category, reset after drReset s
	drReset = 15,
}

-- Network tolerances (vault "Guard order for every remote", "Melee combat frame data").
Frames.Net = {
	oneWayCap = 0.25, -- GetNetworkPing()/2 clamped to this
	rewindCap = 0.25, -- PvP rewind at most 250 ms
	lateGrace = 0.25,
	reachGrace = 1.5, -- studs on top of reach + target radius
	targetRadius = 1.5,
}

return Frames
