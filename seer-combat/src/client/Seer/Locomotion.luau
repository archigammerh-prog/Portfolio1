--!strict
-- Seer locomotion layer (replaces the default Animate script through src/character/Animate.client.luau):
-- gait clips (Idle/Walk/Jog/Sprint/Jump/Fall/Land) chosen by the pure Gait.decide, speed-matched playback,
-- and the ONE writer of Humanoid.WalkSpeed / JumpHeight on this client:
--   WalkSpeed = gait mode speed x action multiplier (current attack/cast) x Status.moveMult (server statuses)
-- (vault "Server combat system rules": modifiers recomputed by one owner, never written from many places).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage").Shared
local Frames = require(Shared.Config.Seer.SeerFrames)
local Clips = require(Shared.Config.Seer.SeerAnimations)
local Gait = require(Shared.Combat.Gait)
local Status = require(Shared.Combat.Status)
local AnimPlayer = require(script.Parent.AnimPlayer)

local M = Frames.Move

export type Mode = "Walk" | "Jog" | "Sprint"

local Locomotion = {
	sprintHeld = false,
	walkToggled = false,
	actionMult = 1, -- set by CombatController / SkillController while a clip plays
	gait = "Idle" :: Gait.Gait,
	airborne = false,
	listeners = {} :: { (Gait.Gait, Gait.Gait) -> () },
}

function Locomotion.onGait(fn: (Gait.Gait, Gait.Gait) -> ())
	table.insert(Locomotion.listeners, fn)
end

function Locomotion.mode(): Mode
	if Locomotion.sprintHeld and Locomotion.actionMult >= 1 then
		return "Sprint"
	elseif Locomotion.walkToggled then
		return "Walk"
	end
	return "Jog"
end

local MODE_SPEED: { [Mode]: number } = { Walk = M.WalkSpeed, Jog = M.JogSpeed, Sprint = M.SprintSpeed }
local LOOPED: { [string]: boolean } = { Idle = true, Walk = true, Jog = true, Sprint = true, Fall = true }

function Locomotion.start(character: Model): () -> ()
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local root = character:WaitForChild("HumanoidRootPart") :: BasePart
	local animator = humanoid:WaitForChild("Animator") :: Animator
	local tracks = AnimPlayer.load(animator)
	local connections: { RBXScriptConnection } = {}

	local hState = "Running"
	local current: string? = nil

	local function switch(to: Gait.Gait)
		local from = Locomotion.gait
		if to == from and current ~= nil then
			return
		end
		if current and LOOPED[current] then
			AnimPlayer.stop(tracks, current)
		end
		Locomotion.gait = to
		current = to
		AnimPlayer.play(tracks, to)
		for _, fn in Locomotion.listeners do
			task.spawn(fn, from, to)
		end
	end

	table.insert(connections, humanoid.StateChanged:Connect(function(_, new)
		hState = new.Name
		Locomotion.airborne = new == Enum.HumanoidStateType.Freefall or new == Enum.HumanoidStateType.Jumping
	end))

	-- The Jump clip hands over to Fall when it ends; Land hands back to the ground gait.
	local jumpTrack = tracks.Jump
	if jumpTrack then
		table.insert(connections, jumpTrack.Stopped:Connect(function()
			if hState == "Freefall" then
				switch("Fall")
			end
		end))
	end

	local lastSpeed, lastJump = -1, -1
	table.insert(connections, RunService.Heartbeat:Connect(function()
		if humanoid.Health <= 0 then
			return
		end
		local v = root.AssemblyLinearVelocity
		local speed = Vector3.new(v.X, 0, v.Z).Magnitude
		local state = hState
		if state == "Freefall" and not (jumpTrack and jumpTrack.IsPlaying) and Locomotion.gait == "Jump" then
			switch("Fall") -- jump clip finished (or not uploaded yet) while still airborne
		else
			local g = Gait.decide(speed, state, Locomotion.gait)
			if g == "Land" then
				AnimPlayer.play(tracks, "Land") -- one-shot over the ground loop
				hState = "Running"
				g = Gait.ground(speed, "Idle")
			end
			switch(g)
		end

		-- Speed-match the ground loops (no foot sliding): playback = speed / authored speed.
		local clip = Clips[Locomotion.gait]
		local t = tracks[Locomotion.gait]
		if t and clip and clip.authoredSpeed then
			t:AdjustSpeed(math.clamp(speed / clip.authoredSpeed, 0.7, 1.4))
		end

		-- Single WalkSpeed / JumpHeight writer.
		local now = Status.now()
		local mult = Locomotion.actionMult * Status.moveMult(character, now)
		local ws = MODE_SPEED[Locomotion.mode()] * mult
		if ws ~= lastSpeed then
			humanoid.WalkSpeed = ws
			lastSpeed = ws
		end
		local jump = if mult < 0.95 or not Status.canAct(character, now) then 0 else M.JumpHeight
		if jump ~= lastJump then
			humanoid.JumpHeight = jump
			lastJump = jump
		end
	end))

	switch("Idle")

	return function()
		for _, c in connections do
			c:Disconnect()
		end
		for _, track in tracks do
			track:Stop(0)
		end
	end
end

Players.LocalPlayer.CharacterRemoving:Connect(function()
	Locomotion.actionMult = 1
	Locomotion.gait = "Idle"
end)

return Locomotion
