--!strict
-- Seer combat on the server: intent dispatch (guard first), M1 chain with bank pacing (delays bunched presses,
-- never refuses honest ones), hit timing from SeerFrames minus one-way latency, Mist Step validation and
-- interrupts. The server owns every hit, timer and status (vault "Server combat system rules").

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage").Shared
local Frames = require(Shared.Config.Seer.SeerFrames)
local SeerKit = require(Shared.Config.Seer.SeerKit)
local StateMachine = require(Shared.Combat.StateMachine)
local Status = require(Shared.Combat.Status)
local Remotes = require(Shared.Net.Remotes)

local Guard = require(script.Parent.Parent.Parent.Guards.Guard)
local Types = require(script.Parent.Types)
local StatusService = require(script.Parent.StatusService)
local HitService = require(script.Parent.HitService)
local DamageCore = require(script.Parent.DamageCore)
local SeerSkills = require(script.Parent.Parent.Seer.SeerSkills)

type Rec = Types.Rec

local F = Frames.F
local A = Status.Attr

local CombatService = {}

local records: { [Player]: Rec } = {}
local fxRemote: RemoteEvent

local function broadcast(kind: string, ...: any)
	fxRemote:FireAllClients(kind, ...)
end

local function broadcastExcept(except: Player, kind: string, ...: any)
	for _, p in Players:GetPlayers() do
		if p ~= except then
			fxRemote:FireClient(p, kind, ...)
		end
	end
end

local function sendTo(player: Player, kind: string, ...: any)
	fxRemote:FireClient(player, kind, ...)
end

local function aliveChar(player: Player): (Model?, BasePart?)
	local char = player.Character
	if not char then
		return nil, nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if hum and hum.Health > 0 and root and root:IsA("BasePart") then
		return char, root
	end
	return nil, nil
end

local function newRec(player: Player): Rec
	local now = Status.now()
	return {
		player = player,
		life = 0,
		machine = StateMachine.new(now),
		swingId = 0,
		step = 0,
		swingStart = 0,
		nextAllowed = 0,
		lastSwingEnd = 0,
		queued = 0,
		dashReadyAt = 0,
		dashEndsAt = 0,
		cooldowns = {},
		spirit = Frames.Spirit.max,
		lastCast = 0,
		castToken = 0,
		channel = nil,
	}
end

-- M1 -----------------------------------------------------------------------------------------------------

local function resolveSwing(rec: Rec, id: number, life: number, def: Frames.SwingDef)
	if rec.life ~= life or rec.swingId ~= id or rec.machine.state ~= "Attacking" then
		return -- interrupted, dash-cancelled or respawned
	end
	local char, root = aliveChar(rec.player)
	if not char or not root then
		return
	end
	if not Status.canAct(char) then
		return
	end
	local rewind = math.clamp(HitService.oneWay(rec.player) + 0.1, 0, Frames.Net.rewindCap)
	local targets = HitService.cone(char, root.CFrame, def.reach, def.halfAngle, rewind)
	for _, t in targets do
		DamageCore.hurt(char, t.model, {
			source = "M1_" .. def.step,
			amount = Frames.BASE_DAMAGE * def.damageMult,
			reaction = def.reaction,
			hitstun = def.hitstun,
			knockback = def.knockback,
			slow = def.slow,
			slowFor = def.slowFor,
			exposed = def.exposed,
		})
	end
end

local function startSwing(rec: Rec, hint: number)
	local char = aliveChar(rec.player)
	if not char then
		return
	end
	local now = Status.now()
	if not Status.canAct(char, now) then
		Guard.reject(rec.player, "m1:stunned")
		return
	end
	local st = rec.machine.state
	if st == "Dashing" and now >= rec.dashEndsAt then
		rec.machine:force("Idle", now)
		st = "Idle"
	end
	if st ~= "Idle" and st ~= "Attacking" then
		Guard.reject(rec.player, "m1:state")
		return
	end

	local continues = rec.step > 0 and rec.step < #Frames.M1 and (now - rec.lastSwingEnd) <= Frames.COMBO_WINDOW
	local step = if continues then rec.step + 1 else 1
	local def = Frames.M1[step]
	if hint ~= step then
		sendTo(rec.player, "M1Sync", step) -- client re-bases its chain on the server's step
	end

	rec.machine:force("Attacking", now)
	rec.swingId += 1
	local id = rec.swingId
	local life = rec.life
	rec.step = step
	rec.swingStart = now
	rec.nextAllowed = now + Frames.gapAfter(step)
	rec.lastSwingEnd = now + F(def.clipF)

	broadcastExcept(rec.player, "Swing", char, step)
	SeerSkills.notifyAttack(char, def.reach, def.halfAngle, F(def.hitF))

	local wait = math.max(0, F(def.hitF) - HitService.oneWay(rec.player))
	task.delay(wait, resolveSwing, rec, id, life, def)
	task.delay(F(def.clipF), function()
		if rec.life == life and rec.swingId == id and rec.machine.state == "Attacking" then
			rec.machine:force("Idle", Status.now())
		end
	end)
end

local function onM1(rec: Rec, hint: number)
	local char = aliveChar(rec.player)
	if not char then
		return
	end
	local now = Status.now()
	local st = rec.machine.state
	if st ~= "Idle" and st ~= "Attacking" and st ~= "Dashing" then
		Guard.reject(rec.player, "m1:state")
		return
	end
	local wait = rec.nextAllowed - now
	if st == "Dashing" then
		wait = math.max(wait, rec.dashEndsAt - now)
	end
	if wait <= 0 then
		startSwing(rec, hint)
		return
	end
	-- Bank pacing: a press that arrives early waits for its slot instead of being refused.
	if rec.queued >= Frames.MAX_QUEUED_SWINGS or wait > 1.5 then
		Guard.reject(rec.player, "m1:queue")
		return
	end
	rec.queued += 1
	local life = rec.life
	task.delay(wait, function()
		rec.queued = math.max(0, rec.queued - 1)
		if rec.life == life then
			startSwing(rec, hint)
		end
	end)
end

-- Mist Step ------------------------------------------------------------------------------------------------

local function onDash(rec: Rec, rawDir: any)
	local dir = Guard.direction(rawDir)
	if not dir then
		Guard.reject(rec.player, "dash:shape")
		return
	end
	local char, root = aliveChar(rec.player)
	if not char or not root then
		return
	end
	local now = Status.now()
	local D = Frames.Dash
	if now < rec.dashReadyAt - 0.1 then
		Guard.reject(rec.player, "dash:cooldown")
		return
	end
	if not Status.canAct(char, now) then
		Guard.reject(rec.player, "dash:stunned")
		return
	end
	local ctx: StateMachine.Context = {}
	if rec.machine.state == "Attacking" then
		local def = Frames.M1[rec.step]
		local cancelAt = rec.swingStart + F(def.cancelF) - HitService.oneWay(rec.player)
		ctx.canceled = now >= cancelAt
	end
	if rec.machine.state == "Channeling" then
		SeerSkills.cancelChannel(rec, "dash")
	end
	if not rec.machine:enter("Dashing", now, ctx) then
		Guard.reject(rec.player, "dash:state")
		return
	end

	rec.swingId += 1
	rec.dashReadyAt = now + D.cooldown
	rec.dashEndsAt = now + D.duration
	StatusService.extend(char, A.IFrame, now + D.iframes) -- from server receipt (fw)
	broadcastExcept(rec.player, "Dash", char, dir)

	local life = rec.life
	local startPos = root.Position
	task.delay(D.duration, function()
		if rec.life == life and rec.machine.state == "Dashing" then
			rec.machine:force("Idle", Status.now())
		end
	end)
	-- Distance check after the client has had time to replicate the dash; correct to the furthest legal point.
	local checkAfter = D.duration + 0.25 + HitService.oneWay(rec.player)
	task.delay(checkAfter, function()
		if rec.life ~= life or not root.Parent then
			return
		end
		local moved = root.Position - startPos
		local flat = Vector3.new(moved.X, 0, moved.Z).Magnitude
		local allowed = D.distance + Frames.Move.SprintSpeed * checkAfter + D.slack
		if flat > allowed then
			Guard.reject(rec.player, "dash:distance")
			local legal = startPos + dir * D.distance
			root.CFrame = CFrame.new(legal) * root.CFrame.Rotation
		end
	end)
end

-- Interrupts -------------------------------------------------------------------------------------------------

function CombatService.interrupt(model: Model)
	local player = Players:GetPlayerFromCharacter(model)
	if not player then
		model:SetAttribute("InterruptedAt", Status.now()) -- NPC brains read this
		return
	end
	local rec = records[player]
	if not rec then
		return
	end
	rec.swingId += 1 -- pending hits of the current swing are dropped
	rec.castToken += 1
	if rec.channel then
		SeerSkills.cancelChannel(rec, "interrupt")
	end
	local st = rec.machine.state
	if st == "Attacking" or st == "Casting" or st == "Channeling" then
		rec.machine:force("Idle", Status.now())
		rec.step = 0
	end
	sendTo(player, "Interrupted")
end

-- Lifecycle ----------------------------------------------------------------------------------------------

local function onCharacter(rec: Rec, char: Model)
	rec.life += 1
	rec.machine = StateMachine.new(Status.now())
	rec.step = 0
	rec.queued = 0
	rec.channel = nil
	local hum = char:WaitForChild("Humanoid", 10)
	if hum and hum:IsA("Humanoid") then
		local life = rec.life
		hum.Died:Connect(function()
			if rec.life == life then
				rec.swingId += 1
				rec.castToken += 1
				rec.channel = nil
				rec.machine:force("Dead", Status.now())
			end
		end)
	end
end

function CombatService.get(player: Player): Rec?
	return records[player]
end

function CombatService.Start()
	Remotes.create()
	fxRemote = Remotes.get(Remotes.Names.FX)
	DamageCore.broadcast = broadcast
	DamageCore.sendTo = sendTo
	StatusService.onInterrupt = CombatService.interrupt
	SeerSkills.init(records, broadcast, sendTo)

	local intent = Remotes.get(Remotes.Names.Intent)
	intent.OnServerEvent:Connect(function(player: Player, action: any, a1: any, a2: any, ...: any)
		local key = if type(action) == "string" and Guard.isAction(action) then action else "Unknown"
		if not Guard.rate(player, key) then -- 1. rate limit first
			Guard.reject(player, "rate:" .. key)
			return
		end
		if key == "Unknown" or select("#", ...) > 0 then -- 2. shape
			Guard.reject(player, "shape")
			return
		end
		local rec = records[player]
		if not rec then
			return
		end
		if key == "M1" then
			if not Guard.integerIn(a1, 1, #Frames.M1) then -- 3. bounds
				Guard.reject(player, "m1:bounds")
				return
			end
			onM1(rec, a1)
		elseif key == "Dash" then
			onDash(rec, a1)
		elseif key == "Skill" then
			SeerSkills.handle(rec, a1, a2)
		end
	end)

	local honeypot = Remotes.get(Remotes.Honeypot)
	honeypot.OnServerEvent:Connect(function(player: Player)
		Guard.reject(player, "honeypot")
	end)

	local function onPlayer(player: Player)
		player:SetAttribute("Class", SeerKit.ClassId) -- the lab gives every player the Seer kit
		local rec = newRec(player)
		records[player] = rec
		player.CharacterAdded:Connect(function(char)
			onCharacter(rec, char)
		end)
		if player.Character then
			onCharacter(rec, player.Character)
		end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
	Players.PlayerRemoving:Connect(function(player)
		local rec = records[player]
		if rec then
			rec.life += 1
		end
		records[player] = nil
	end)
end

return CombatService
