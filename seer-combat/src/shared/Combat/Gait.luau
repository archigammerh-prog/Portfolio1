--!strict
-- Locomotion gait choice. Pure (unit tested): speed + humanoid state + previous gait -> gait.
-- Hysteresis on downshifts so slopes and speed noise never flicker the clip.

local Frames = require(script.Parent.Parent.Config.Seer.SeerFrames)

export type Gait = "Idle" | "Walk" | "Jog" | "Sprint" | "Jump" | "Fall" | "Land"

local Gait = {}

local M = Frames.Move

function Gait.ground(speed: number, prev: Gait): Gait
	local h = M.Hysteresis
	local walkMax = if prev == "Jog" or prev == "Sprint" then M.WalkMax - h else M.WalkMax
	local jogMax = if prev == "Sprint" then M.JogMax - h else M.JogMax
	local idleBelow = if prev == "Idle" then M.IdleBelow + 0.2 else M.IdleBelow
	if speed < idleBelow then
		return "Idle"
	elseif speed <= walkMax then
		return "Walk"
	elseif speed <= jogMax then
		return "Jog"
	end
	return "Sprint"
end

-- humanoidState: Enum.HumanoidStateType name ("Running", "Jumping", "Freefall", "Landed", ...)
function Gait.decide(speed: number, humanoidState: string, prev: Gait): Gait
	if humanoidState == "Jumping" then
		return "Jump"
	elseif humanoidState == "Freefall" then
		return if prev == "Jump" then "Jump" else "Fall" -- the Jump clip hands over to Fall when it ends
	elseif humanoidState == "Landed" then
		return "Land"
	elseif humanoidState == "Seated" or humanoidState == "Dead" or humanoidState == "Physics" then
		return prev -- other systems own these; never drop to Idle (avoids a T-pose flash)
	end
	return Gait.ground(speed, prev)
end

return Gait
