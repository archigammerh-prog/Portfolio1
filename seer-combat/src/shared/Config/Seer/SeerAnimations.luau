--!strict
-- Seer animation table: asset ids, priority, fades, weights and markers for every clip.
-- Clips are made in Blender (R6, 60 fps) and uploaded; paste the uploaded ids into `id`. Until then the id is
-- empty and the controllers skip the clip (gameplay still runs from SeerFrames timing).
-- Markers are frame numbers; tests/SeerFrames.spec.luau checks that the Hit/VFX/Activate markers here equal
-- SeerFrames, and (once the KeyframeSequences exist) that the clips carry the same markers.
-- Rules (Roblox 3D Vault "Blender to Roblox animation pipeline", "Punch animation posing - torso first"):
--   - every M1 starts on the previous swing's link pose and ends on the stance; fade 0.04 s into the next
--     swing, stop the old one in 0.06 s
--   - attack clips that play while moving have no leg keys (upperBodyOnly)
--   - markers sit on keyframes; Hit on the contact key

local Frames = require(script.Parent.SeerFrames)

export type Clip = {
	id: string,
	priority: Enum.AnimationPriority,
	looped: boolean,
	lengthF: number,
	fadeIn: number,
	fadeOut: number,
	weight: number,
	authoredSpeed: number?, -- studs/s the loop was keyed for; playback speed = speed / authoredSpeed
	upperBodyOnly: boolean?,
	markers: { [string]: number },
}

local P = Enum.AnimationPriority
local M1 = Frames.M1
local S = Frames.Skills

local Clips: { [string]: Clip } = {
	-- Movement layer -------------------------------------------------------------------------------------
	Idle = { id = "", priority = P.Idle, looped = true, lengthF = 144, fadeIn = 0.2, fadeOut = 0.2, weight = 1,
		markers = { AuraPulse = 0, AuraPulse2 = 72 } },
	Walk = { id = "", priority = P.Movement, looped = true, lengthF = 60, fadeIn = 0.15, fadeOut = 0.15, weight = 1,
		authoredSpeed = Frames.Move.WalkSpeed, markers = { StepL = 0, StepR = 30 } },
	Jog = { id = "", priority = P.Movement, looped = true, lengthF = 48, fadeIn = 0.15, fadeOut = 0.15, weight = 1,
		authoredSpeed = Frames.Move.JogSpeed, markers = { StepL = 0, StepR = 24 } },
	Sprint = { id = "", priority = P.Movement, looped = true, lengthF = 36, fadeIn = 0.12, fadeOut = 0.15, weight = 1,
		authoredSpeed = Frames.Move.SprintSpeed, markers = { StepL = 0, StepR = 18 } },
	Jump = { id = "", priority = P.Movement, looped = false, lengthF = 21, fadeIn = 0.08, fadeOut = 0.1, weight = 1,
		markers = { TrailOn = 4 } },
	Fall = { id = "", priority = P.Movement, looped = true, lengthF = 36, fadeIn = 0.15, fadeOut = 0.08, weight = 1,
		markers = {} },
	Land = { id = "", priority = P.Movement, looped = false, lengthF = 12, fadeIn = 0.05, fadeOut = 0.12, weight = 1,
		markers = { TrailOff = 0, Dust = 1 } },

	-- Combat layer ---------------------------------------------------------------------------------------
	MistStep = { id = "", priority = P.Action2, looped = false, lengthF = Frames.Dash.clipF, fadeIn = 0.03,
		fadeOut = 0.08, weight = 1, markers = { VFX = 0, DashStart = Frames.Dash.startF, DashEnd = Frames.Dash.endF } },

	Skill_DangerSense = { id = "", priority = P.Action, looped = false, lengthF = S.DangerSense.clipF, fadeIn = 0.08,
		fadeOut = 0.15, weight = 1, upperBodyOnly = true, markers = { Activate = S.DangerSense.activateF } },
	Skill_ProbeCast = { id = "", priority = P.Action, looped = false, lengthF = 18, fadeIn = 0.06, fadeOut = 0.1,
		weight = 1, upperBodyOnly = true, markers = { ChannelStart = S.DivinationProbe.castF } },
	Skill_ProbeChannel = { id = "", priority = P.Action, looped = true, lengthF = 40, fadeIn = 0.1, fadeOut = 0.1,
		weight = 1, upperBodyOnly = true, markers = { CardFlick = 20 } },
	Skill_ProbeRelease = { id = "", priority = P.Action, looped = false, lengthF = 20, fadeIn = 0.05, fadeOut = 0.15,
		weight = 1, upperBodyOnly = true, markers = { Release = 4 } },
	Skill_SpiritBurst = { id = "", priority = P.Action, looped = false, lengthF = S.SpiritVisionBurst.clipF,
		fadeIn = 0.06, fadeOut = 0.15, weight = 1, markers = { Charge = 6, Hit = S.SpiritVisionBurst.hitF } },

	-- Reactions (played on the victim's own client from server status)
	React_Flinch = { id = "", priority = P.Action3, looped = false, lengthF = 18, fadeIn = 0.03, fadeOut = 0.1,
		weight = 0.8, upperBodyOnly = true, markers = {} },
	React_Stagger = { id = "", priority = P.Action3, looped = false, lengthF = 36, fadeIn = 0.03, fadeOut = 0.12,
		weight = 1, markers = {} },
	React_Stun = { id = "", priority = P.Action4, looped = true, lengthF = 30, fadeIn = 0.05, fadeOut = 0.15,
		weight = 1, markers = {} },
}

for _, def in M1 do
	Clips[def.anim] = {
		id = "",
		priority = P.Action,
		looped = false,
		lengthF = def.clipF,
		fadeIn = 0.04,
		fadeOut = 0.06,
		weight = 1,
		upperBodyOnly = def.upperBodyOnly,
		markers = { VFX = def.vfxF, Hit = def.hitF },
	}
end
-- The cane sweep also marks where the ground ring lands (2 frames after contact).
Clips.M1_CaneSweep.markers.GroundRing = M1[3].hitF + 2

return Clips
