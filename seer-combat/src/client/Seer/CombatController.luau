--!strict
-- Client side of Seer melee and Mist Step: input buffer (0.15 s), predicted state machine, chain clips with
-- 0.04 s fade in / 0.06 s stop, swing VFX on the clip's VFX marker, intent-only remotes, dash mover,
-- knockback and reaction clips from server events. The server re-checks everything; this only predicts.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage").Shared
local Frames = require(Shared.Config.Seer.SeerFrames)
local SeerKit = require(Shared.Config.Seer.SeerKit)
local StateMachine = require(Shared.Combat.StateMachine)
local Status = require(Shared.Combat.Status)
local Remotes = require(Shared.Net.Remotes)
local AnimPlayer = require(script.Parent.AnimPlayer)
local Locomotion = require(script.Parent.Locomotion)
local SeerFX = require(script.Parent.Parent.Effects.Seer.SeerFX)

local F = Frames.F
local localPlayer = Players.LocalPlayer

local CombatController = {}

type CharCtx = {
	char: Model,
	humanoid: Humanoid,
	root: BasePart,
	tracks: AnimPlayer.Tracks,
	mover: LinearVelocity,
	life: number,
}

local ctx: CharCtx? = nil
local machine = StateMachine.new(os.clock())
CombatController.machine = machine

local step = 0
local swingStart = 0
local lastSwingEnd = -math.huge
local nextAllowed = 0
local buffered: number? = nil
local dashReadyAt = 0
local currentClip: string? = nil
local cancelMarker: (() -> ())? = nil
local intent: RemoteEvent

local function now(): number
	return os.clock()
end

-- Shared with SkillController: stops the current action clip and restores movement.
function CombatController.stopAction(fade: number?)
	if cancelMarker then
		cancelMarker()
		cancelMarker = nil
	end
	local c = ctx
	if c and currentClip then
		AnimPlayer.stop(c.tracks, currentClip, fade)
	end
	currentClip = nil
	Locomotion.actionMult = 1
end

-- Skills register their clip so interrupts and dashes stop it.
function CombatController.setClip(name: string?)
	currentClip = name
end

function CombatController.context(): CharCtx?
	return ctx
end

local function canAct(c: CharCtx): boolean
	return c.humanoid.Health > 0 and Status.canAct(c.char)
end

-- M1 ---------------------------------------------------------------------------------------------------------

local function startSwing(c: CharCtx)
	local t = now()
	local continues = step > 0 and step < #Frames.M1 and (t - lastSwingEnd) <= Frames.COMBO_WINDOW
	step = if continues then step + 1 else 1
	local def = Frames.M1[step]

	machine:force("Attacking", t)
	if cancelMarker then
		cancelMarker()
	end
	if currentClip then
		AnimPlayer.stop(c.tracks, currentClip, 0.06)
	end
	currentClip = def.anim
	local track = AnimPlayer.play(c.tracks, def.anim)
	Locomotion.actionMult = def.moveMult
	swingStart = t
	nextAllowed = t + Frames.gapAfter(step)
	lastSwingEnd = t + F(def.clipF)

	intent:FireServer("M1", step)

	local swingStep = step
	cancelMarker = AnimPlayer.onMarker(track, def.anim, "VFX", function()
		SeerFX.swing(c.char, swingStep, if track then { track } else nil)
	end)

	local life = c.life
	task.delay(F(def.clipF), function()
		if ctx and ctx.life == life and machine.state == "Attacking" and swingStart == t then
			machine:force("Idle", now())
			currentClip = nil
			Locomotion.actionMult = 1
		end
	end)
end

local function tryM1(): boolean
	local c = ctx
	if not c or not canAct(c) then
		return false
	end
	local st = machine.state
	if st ~= "Idle" and st ~= "Attacking" then
		return false
	end
	if now() < nextAllowed then
		return false
	end
	startSwing(c)
	return true
end

-- Mist Step ------------------------------------------------------------------------------------------------------

local function tryDash()
	local c = ctx
	if not c or not canAct(c) then
		return
	end
	local t = now()
	if t < dashReadyAt then
		return
	end
	local cctx: StateMachine.Context = {}
	if machine.state == "Attacking" then
		cctx.canceled = t >= swingStart + F(Frames.M1[step].cancelF)
	end
	if not StateMachine.can(machine.state, "Dashing", cctx) then
		return
	end
	local move = c.humanoid.MoveDirection
	local dir = Vector3.new(move.X, 0, move.Z)
	if dir.Magnitude < 0.1 then
		local back = -c.root.CFrame.LookVector -- no input: analytical back-step
		dir = Vector3.new(back.X, 0, back.Z)
	end
	dir = dir.Unit

	CombatController.stopAction(0.05)
	machine:force("Dashing", t)
	dashReadyAt = t + Frames.Dash.cooldown
	intent:FireServer("Dash", dir)

	AnimPlayer.play(c.tracks, "MistStep")
	SeerFX.dash(c.char, dir)
	local D = Frames.Dash
	c.mover.MaxAxesForce = Vector3.new(1, 0, 1) * c.root.AssemblyMass * 2000
	c.mover.VectorVelocity = dir * (D.distance / D.duration)
	c.mover.Enabled = true
	local life = c.life
	task.delay(D.duration, function()
		if ctx and ctx.life == life then
			ctx.mover.Enabled = false
			if machine.state == "Dashing" then
				machine:force("Idle", now())
			end
		end
	end)
end

-- Server events ----------------------------------------------------------------------------------------------

function CombatController.onM1Sync(serverStep: number)
	if type(serverStep) == "number" then
		step = serverStep
	end
end

function CombatController.onInterrupted()
	CombatController.stopAction(0.05)
	step = 0
	buffered = nil
	if machine.state ~= "Dead" then
		machine:force("Idle", now())
	end
end

function CombatController.onKnockback(velocity: Vector3)
	local c = ctx
	if c and typeof(velocity) == "Vector3" and velocity.Magnitude < 200 then
		c.root.AssemblyLinearVelocity = velocity
	end
end

-- Reaction clips on the local character when the server's status says so (rank changes).
local lastRankUntil = 0
local function watchReactions(c: CharCtx)
	c.char:GetAttributeChangedSignal(Status.Attr.RankUntil):Connect(function()
		local untilT = Status.untilOf(c.char, Status.Attr.RankUntil)
		if untilT <= lastRankUntil then
			return
		end
		lastRankUntil = untilT
		local rank = c.char:GetAttribute(Status.Attr.Rank)
		local name = if rank == Status.Rank.Stun then "React_Stun"
			elseif type(rank) == "number" and rank >= Status.Rank.Stagger then "React_Stagger"
			else "React_Flinch"
		local track = AnimPlayer.play(c.tracks, name)
		if track and name == "React_Stun" then
			local life = c.life
			task.delay(math.max(0, untilT - Status.now()), function()
				if ctx and ctx.life == life then
					AnimPlayer.stop(ctx.tracks, name)
				end
			end)
		end
	end)
end

-- Setup ----------------------------------------------------------------------------------------------------------

local lifeCounter = 0
local function onCharacter(char: Model)
	lifeCounter += 1
	local humanoid = char:WaitForChild("Humanoid") :: Humanoid
	local root = char:WaitForChild("HumanoidRootPart") :: BasePart
	local animator = humanoid:WaitForChild("Animator") :: Animator

	local att = Instance.new("Attachment")
	att.Name = "SeerDashAtt"
	att.Parent = root
	local mover = Instance.new("LinearVelocity")
	mover.Name = "SeerDash"
	mover.Attachment0 = att
	mover.RelativeTo = Enum.ActuatorRelativeTo.World
	mover.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	mover.ForceLimitMode = Enum.ForceLimitMode.PerAxis -- no Y force: gravity still applies
	mover.ForceLimitsEnabled = true
	mover.Enabled = false
	mover.Parent = root

	local c: CharCtx = {
		char = char,
		humanoid = humanoid,
		root = root,
		tracks = AnimPlayer.load(animator),
		mover = mover,
		life = lifeCounter,
	}
	ctx = c
	machine:force("Idle", now())
	step = 0
	buffered = nil
	lastRankUntil = 0
	watchReactions(c)
	humanoid.Died:Connect(function()
		machine:force("Dead", now())
		CombatController.stopAction(0)
	end)
end

local function bind(name: string, fn: (Enum.UserInputState) -> ())
	local b = SeerKit.Bindings[name]
	ContextActionService:BindAction("Seer" .. name, function(_, state: Enum.UserInputState)
		fn(state)
		return Enum.ContextActionResult.Pass
	end, b.touch, table.unpack(b.keys))
	if b.touch then
		ContextActionService:SetTitle("Seer" .. name, name)
	end
end

function CombatController.Start()
	intent = Remotes.get(Remotes.Names.Intent)

	bind("M1", function(state)
		if state == Enum.UserInputState.Begin and not tryM1() then
			buffered = now() -- held for INPUT_BUFFER seconds
		end
	end)
	bind("Dash", function(state)
		if state == Enum.UserInputState.Begin then
			tryDash()
		end
	end)
	bind("Sprint", function(state)
		-- Hold to sprint (CAS touch buttons also send Begin on press and End on release).
		if state == Enum.UserInputState.Begin then
			Locomotion.sprintHeld = true
		elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			Locomotion.sprintHeld = false
		end
	end)
	bind("WalkToggle", function(state)
		if state == Enum.UserInputState.Begin then
			Locomotion.walkToggled = not Locomotion.walkToggled
		end
	end)

	RunService.Heartbeat:Connect(function()
		if buffered then
			if now() - buffered > Frames.INPUT_BUFFER then
				buffered = nil
			elseif tryM1() then
				buffered = nil
			end
		end
	end)

	localPlayer.CharacterAdded:Connect(onCharacter)
	if localPlayer.Character then
		task.spawn(onCharacter, localPlayer.Character)
	end
end

return CombatController
