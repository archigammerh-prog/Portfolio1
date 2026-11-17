--!strict
-- Seer (Sequence 9) skills on the server: Danger Sense, Divination Probe, Spirit Vision Burst.
-- Skills are data (SeerFrames.Skills) with one handler each; the client sends only the skill id and, for the
-- probe, the target. Guard order after CombatService's rate limit: shape -> registry -> owner -> state ->
-- cooldown/cost from server time -> act (vault "Reusable ability and projectile modules",
-- "Guard order for every remote"). Effects land at (marker - one-way latency).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage").Shared
local Frames = require(Shared.Config.Seer.SeerFrames)
local SeerKit = require(Shared.Config.Seer.SeerKit)
local Shapes = require(Shared.Combat.Shapes)
local Status = require(Shared.Combat.Status)

local Combat = script.Parent.Parent.Combat
local Guard = require(script.Parent.Parent.Parent.Guards.Guard)
local Types = require(Combat.Types)
local StatusService = require(Combat.StatusService)
local HitService = require(Combat.HitService)
local DamageCore = require(Combat.DamageCore)

type Rec = Types.Rec

local F = Frames.F
local A = Status.Attr
local SK = Frames.Skills

local HIDDEN_TAG = "SeerHidden" -- traps and hidden things Danger Sense reveals (tag them on the server)

local SeerSkills = {}

local records: { [Player]: Rec } = {}
local broadcast: (string, ...any) -> () = function() end
local sendTo: (Player, string, ...any) -> () = function() end
local senseUntil: { [Player]: number } = {}

local function aliveChar(player: Player): (Model?, BasePart?)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if char and hum and hum.Health > 0 and root and root:IsA("BasePart") then
		return char, root
	end
	return nil, nil
end

local function publish(rec: Rec)
	rec.player:SetAttribute("Spirit", math.floor(rec.spirit))
	for id, readyAt in rec.cooldowns do
		rec.player:SetAttribute("CD_" .. id, readyAt)
	end
end

local function commit(rec: Rec, id: string, cost: number, cooldown: number, now: number)
	rec.spirit -= cost
	rec.lastCast = now
	rec.cooldowns[id] = now + cooldown
	publish(rec)
end

local function endCast(rec: Rec, token: number, life: number, after: number)
	task.delay(after, function()
		if rec.life == life and rec.castToken == token and rec.machine.state == "Casting" then
			rec.machine:force("Idle", Status.now())
		end
	end)
end

-- Danger Sense ---------------------------------------------------------------------------------------------

local function scan(rec: Rec)
	local char, root = aliveChar(rec.player)
	if not char or not root then
		return
	end
	local cfg = SK.DangerSense
	local now = Status.now()
	local found = HitService.humanoidModels(root.Position, cfg.radius, { char })
	table.sort(found, function(a, b)
		return (a.root.Position - root.Position).Magnitude < (b.root.Position - root.Position).Magnitude
	end)
	local models: { Model } = {}
	local threats: { string } = {}
	local by, at = DamageCore.lastAttackerOf(char)
	for i = 1, math.min(#found, cfg.maxReveals) do
		local m = found[i].model
		local hostile = m:GetAttribute("TargetUserId") == rec.player.UserId or (by == m and now - at < 5)
		table.insert(models, m)
		table.insert(threats, if hostile then "Danger" else "Neutral")
	end
	-- Hidden things are sent as positions: they may not exist on the client at all.
	local hidden: { Vector3 } = {}
	for _, inst in CollectionService:GetTagged(HIDDEN_TAG) do
		local pos: Vector3? = if inst:IsA("BasePart") then inst.Position
			elseif inst:IsA("Model") then inst:GetPivot().Position
			else nil
		if pos and (pos - root.Position).Magnitude <= cfg.radius and #hidden < 12 then
			table.insert(hidden, pos)
		end
	end
	sendTo(rec.player, "Reveal", models, threats, hidden, senseUntil[rec.player] or now)
end

local function castDangerSense(rec: Rec, char: Model, now: number)
	local cfg = SK.DangerSense
	if not rec.machine:enter("Casting", now) then
		Guard.reject(rec.player, "skill:state")
		return
	end
	commit(rec, "DangerSense", cfg.cost, cfg.cooldown, now)
	rec.castToken += 1
	local token, life = rec.castToken, rec.life
	broadcast("Cast", char, "DangerSense")
	task.delay(math.max(0, F(cfg.activateF) - HitService.oneWay(rec.player)), function()
		if rec.life ~= life or rec.castToken ~= token then
			return -- interrupted before the Activate marker
		end
		local t = Status.now()
		StatusService.extend(char, A.DangerSense, t + cfg.duration)
		senseUntil[rec.player] = t + cfg.duration
		broadcast("DangerSense", char, t + cfg.duration)
		scan(rec)
	end)
	endCast(rec, token, life, F(cfg.clipF))
end

-- Called by combat systems (players and NPCs) when an attack's wind-up starts. Warns every Danger Sense user
-- standing inside the attack's shape (plus padding) before the hit lands.
function SeerSkills.notifyAttack(attacker: Model, reach: number, halfAngle: number, hitDelay: number)
	local aRoot = attacker:FindFirstChild("HumanoidRootPart")
	if not (aRoot and aRoot:IsA("BasePart")) then
		return
	end
	local now = Status.now()
	for player, untilT in senseUntil do
		if untilT > now and player.Character ~= attacker then
			local _, root = aliveChar(player)
			if root and Shapes.inCone(aRoot.CFrame, reach + SK.DangerSense.warnPadding, halfAngle + 20, root.Position) then
				sendTo(player, "Warn", attacker, now + hitDelay)
			end
		end
	end
end

-- Divination Probe -----------------------------------------------------------------------------------------

function SeerSkills.cancelChannel(rec: Rec, reason: string)
	local ch = rec.channel
	if not ch then
		return
	end
	rec.channel = nil
	local now = Status.now()
	rec.cooldowns.DivinationProbe = now + SK.DivinationProbe.interruptedCooldown
	publish(rec)
	local char = rec.player.Character
	if char then
		char:SetAttribute(A.Channel, nil)
		broadcast("ProbeEnd", char, false, ch.target, reason)
	end
end

local function probeValid(caster: Model, cRoot: BasePart, target: Model): boolean
	local tRoot = target:FindFirstChild("HumanoidRootPart")
	local hum = target:FindFirstChildOfClass("Humanoid")
	if not (tRoot and tRoot:IsA("BasePart") and hum and hum.Health > 0) then
		return false
	end
	local cfg = SK.DivinationProbe
	if (tRoot.Position - cRoot.Position).Magnitude > cfg.range + cfg.rangeGrace then
		return false
	end
	local head = caster:FindFirstChild("Head")
	local from = if head and head:IsA("BasePart") then head.Position else cRoot.Position
	return HitService.lineOfSight(from, tRoot.Position, { caster, target })
end

local function castProbe(rec: Rec, char: Model, root: BasePart, rawTarget: any, now: number)
	local cfg = SK.DivinationProbe
	local target = Guard.targetModel(rec.player, rawTarget)
	if not target then
		Guard.reject(rec.player, "probe:target")
		return
	end
	if not probeValid(char, root, target) then
		Guard.reject(rec.player, "probe:range")
		return
	end
	if not rec.machine:enter("Channeling", now) then
		Guard.reject(rec.player, "skill:state")
		return
	end
	commit(rec, "DivinationProbe", cfg.cost, cfg.cooldown, now)
	rec.castToken += 1
	local token, life = rec.castToken, rec.life
	local channel = if Status.active(target, A.Exposed, now) then cfg.channelExposed else cfg.channel
	local endsAt = now + F(cfg.castF) + channel - HitService.oneWay(rec.player)
	rec.channel = { token = token, target = target, endsAt = endsAt }
	char:SetAttribute(A.ChannelMult, cfg.moveMult)
	StatusService.extend(char, A.Channel, endsAt)
	broadcast("ProbeStart", char, target, endsAt)

	task.delay(math.max(0, endsAt - now), function()
		local ch = rec.channel
		if rec.life ~= life or not ch or ch.token ~= token then
			return -- interrupted, dashed out or respawned
		end
		rec.channel = nil
		char:SetAttribute(A.Channel, nil)
		if rec.machine.state == "Channeling" then
			rec.machine:force("Idle", Status.now())
		end
		local c2, r2 = aliveChar(rec.player)
		if not c2 or not r2 or not probeValid(c2, r2, target) then
			rec.cooldowns.DivinationProbe = Status.now() + cfg.interruptedCooldown
			publish(rec)
			broadcast("ProbeEnd", char, false, target, "lost")
			return
		end
		local t = Status.now()
		StatusService.extend(target, A.Divined, t + cfg.debuff)
		broadcast("ProbeEnd", char, true, target, "read")
		local hum = target:FindFirstChildOfClass("Humanoid")
		if hum then
			sendTo(rec.player, "Divined", target, hum.Health, hum.MaxHealth, t + cfg.debuff)
		end
	end)
end

-- Spirit Vision Burst --------------------------------------------------------------------------------------

local function castBurst(rec: Rec, char: Model, now: number)
	local cfg = SK.SpiritVisionBurst
	if not rec.machine:enter("Casting", now) then
		Guard.reject(rec.player, "skill:state")
		return
	end
	commit(rec, "SpiritVisionBurst", cfg.cost, cfg.cooldown, now)
	rec.castToken += 1
	local token, life = rec.castToken, rec.life
	broadcast("Cast", char, "SpiritVisionBurst")
	SeerSkills.notifyAttack(char, cfg.radius, 180, F(cfg.hitF))
	task.delay(math.max(0, F(cfg.hitF) - HitService.oneWay(rec.player)), function()
		if rec.life ~= life or rec.castToken ~= token then
			return
		end
		local c2, r2 = aliveChar(rec.player)
		if not c2 or not r2 or not Status.canAct(c2) then
			return
		end
		for _, t in HitService.radius(c2, r2.Position, cfg.radius) do
			local landed = DamageCore.hurt(c2, t.model, {
				source = "SpiritVisionBurst",
				amount = Frames.BASE_DAMAGE * cfg.damageMult,
				reaction = "None",
				hitstun = 0,
			})
			if landed then
				local t2 = Status.now()
				StatusService.stun(t.model, cfg.stun, t2)
				local blind = StatusService.blind(t.model, cfg.blind, t2)
				local victim = Players:GetPlayerFromCharacter(t.model)
				if victim and blind > 0 then
					sendTo(victim, "Blind", t2 + blind)
				end
			end
		end
	end)
	endCast(rec, token, life, F(cfg.clipF))
end

-- Entry ----------------------------------------------------------------------------------------------------

function SeerSkills.handle(rec: Rec, skillId: any, arg: any)
	if type(skillId) ~= "string" or (SK :: any)[skillId] == nil then -- shape + registry
		Guard.reject(rec.player, "skill:shape")
		return
	end
	if rec.player:GetAttribute("Class") ~= SeerKit.ClassId then -- ownership
		Guard.reject(rec.player, "skill:owner")
		return
	end
	local char, root = aliveChar(rec.player)
	if not char or not root then
		return
	end
	local now = Status.now()
	if not Status.canAct(char, now) then
		Guard.reject(rec.player, "skill:stunned")
		return
	end
	if now < (rec.cooldowns[skillId] or 0) - 0.1 then -- 0.1 s grace for jittered arrival
		Guard.reject(rec.player, "skill:cooldown")
		return
	end
	local cost = (SK :: any)[skillId].cost :: number
	if rec.spirit < cost then
		Guard.reject(rec.player, "skill:cost")
		return
	end
	if skillId == "DangerSense" then
		castDangerSense(rec, char, now)
	elseif skillId == "DivinationProbe" then
		castProbe(rec, char, root, arg, now)
	elseif skillId == "SpiritVisionBurst" then
		castBurst(rec, char, now)
	end
end

function SeerSkills.init(recs: { [Player]: Rec }, b: (string, ...any) -> (), s: (Player, string, ...any) -> ())
	records = recs
	broadcast = b
	sendTo = s

	-- One loop for regen and Danger Sense rescans (no per-effect timers).
	local regenAcc, scanAcc = 0, 0
	RunService.Heartbeat:Connect(function(dt)
		regenAcc += dt
		scanAcc += dt
		local now = Status.now()
		if regenAcc >= 0.2 then
			local step = regenAcc
			regenAcc = 0
			for _, rec in records do
				if rec.spirit < Frames.Spirit.max and now - rec.lastCast >= Frames.Spirit.regenDelay then
					local before = math.floor(rec.spirit)
					rec.spirit = math.min(Frames.Spirit.max, rec.spirit + Frames.Spirit.regen * step)
					if math.floor(rec.spirit) ~= before then
						rec.player:SetAttribute("Spirit", math.floor(rec.spirit))
					end
				end
			end
		end
		if scanAcc >= SK.DangerSense.refresh then
			scanAcc = 0
			for player, untilT in senseUntil do
				if untilT <= now or not records[player] then
					senseUntil[player] = nil
				else
					scan(records[player])
				end
			end
		end
	end)

	Players.PlayerAdded:Connect(function(player)
		player:SetAttribute("Spirit", Frames.Spirit.max)
	end)
	for _, p in Players:GetPlayers() do
		p:SetAttribute("Spirit", Frames.Spirit.max)
	end
	Players.PlayerRemoving:Connect(function(player)
		senseUntil[player] = nil
	end)
end

return SeerSkills
