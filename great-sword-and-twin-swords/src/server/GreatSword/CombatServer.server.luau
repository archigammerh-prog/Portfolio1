--!strict
-- Great sword combat test: R6 spawn with the sword, server-authoritative hits, training and sparring dummies.
-- Clips: ServerStorage.GreatSwordR6.Clips (retargeted from the Great Sword Animation Pack by tools/ue_to_r6.py).
-- Timing: ReplicatedStorage.GreatSwordShared.MoveData (tools/move_timing.py). Animations play through temporary
-- ids (AnimationClipProvider) on each client, so this is a Studio test build until the clips are uploaded.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

Players.CharacterAutoLoads = false

local MoveData = require(ReplicatedStorage:WaitForChild("GreatSwordShared"):WaitForChild("MoveData"))
local Pack = ServerStorage:WaitForChild("GreatSwordR6")
local SwordTemplate = Pack:WaitForChild("GreatSword") :: Model
-- the twin-sword style (tools/ue_to_r6_twin.py, tools/twin_moveset.py): two dancer swords, its own clips
local TwinPack = ServerStorage:WaitForChild("TwinSwordR6")
local TwinTemplate = TwinPack:WaitForChild("TwinSwords") :: Model
-- the move/clip/cooldown tables of a character's combat style ("CombatStyle" attribute; none = great sword)
local function styleOf(char: Model): any
	return MoveData.For(char:GetAttribute("CombatStyle"))
end

-- ------------------------------------------------------------------ clips for the clients
local animFolder = ReplicatedStorage:FindFirstChild("GreatSwordAnims") or Instance.new("Folder")
animFolder.Name = "GreatSwordAnims"
animFolder.Parent = ReplicatedStorage
do
	local wanted: { [string]: boolean } = {}
	for _, st in MoveData.Styles do
		for _, m in st.Moves do
			wanted[m.clip] = true
		end
		for _, c in st.Clips do
			wanted[c.clip] = true
		end
	end
	for _, pack in { Pack, TwinPack } do
		for _, d in pack:WaitForChild("Clips"):GetDescendants() do
			if d:IsA("KeyframeSequence") and wanted[d.Name] and not animFolder:FindFirstChild(d.Name) then
				d:Clone().Parent = animFolder
			end
		end
	end
end

-- ------------------------------------------------------------------ remotes (created here, from one list)
local net = ReplicatedStorage:FindFirstChild("GreatSwordNet") or Instance.new("Folder")
net.Name = "GreatSwordNet"
net.Parent = ReplicatedStorage
local function remote(name: string): RemoteEvent
	-- fwjelaa-ignore: findfirstchild-chain (optional type, nil-checked right below)
	local r = net:FindFirstChild(name) :: RemoteEvent?
	if not r then
		local nr = Instance.new("RemoteEvent")
		nr.Name = name
		nr.Parent = net
		r = nr
	end
	return r :: RemoteEvent
end
local Intent = remote("Intent")
local Feedback = remote("Feedback")
local Honeypot = remote("AdminGiveDamage") -- never used by our client; anything here is suspicious

local function now(): number
	return Workspace:GetServerTimeNow()
end

-- ------------------------------------------------------------------ sword + character setup
-- one grip Motor6D from a hand to a weapon part (C0 = the bottom of the fist, blade along the part's +Y); animation
-- poses address it by the part's name ("Handle" right, "HandleL" left)
local function grip(arm: BasePart, part: BasePart)
	local m = Instance.new("Motor6D")
	m.Name = part.Name
	m.Part0 = arm
	m.Part1 = part
	m.C0 = CFrame.new(0, -1, 0)
	m.C1 = CFrame.identity
	m.Parent = arm
end

local function attachSword(char: Model, style: string?)
	-- fwjelaa-ignore: findfirstchild-chain (optional type, nil-checked right below)
	local arm = char:FindFirstChild("Right Arm") :: BasePart?
	-- fwjelaa-ignore: findfirstchild-chain (optional type, nil-checked right below)
	local armL = char:FindFirstChild("Left Arm") :: BasePart?
	if not arm or not armL or char:FindFirstChild("GreatSword") or char:FindFirstChild("TwinSwords") then
		return
	end
	local twin = style == "TwinSword"
	local sword = (if twin then TwinTemplate else SwordTemplate):Clone()
	local handle = sword:FindFirstChild("Handle")
	assert(handle and handle:IsA("BasePart"), sword.Name .. " template needs a Handle part")
	for _, p in sword:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = false
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.Massless = true
		end
	end
	if twin then
		-- the template's parts sit at grip-relative CFrames: place each sword on its own hand (welds follow)
		local handleL = sword:FindFirstChild("HandleL")
		assert(handleL and handleL:IsA("BasePart"), "TwinSwords template needs a HandleL part")
		for _, p in sword:GetChildren() do
			if p:IsA("BasePart") and p ~= handle and p ~= handleL then
				local left = string.sub(p.Name, -1) == "L"
				p.CFrame = (if left then armL else arm).CFrame * CFrame.new(0, -1, 0) * p.CFrame
			end
		end
		handle.CFrame = arm.CFrame * CFrame.new(0, -1, 0)
		handleL.CFrame = armL.CFrame * CFrame.new(0, -1, 0)
		sword.Parent = char
		grip(arm, handle)
		grip(armL, handleL)
	else
		sword:PivotTo(arm.CFrame * CFrame.new(0, -1, 0))
		sword.Parent = char
		grip(arm, handle)
	end
	char:SetAttribute("CombatStyle", if twin then "TwinSword" else "GreatSword")
end

local function makeR6(desc: HumanoidDescription?, name: string, style: string?): Model
	local d = desc or Instance.new("HumanoidDescription")
	local model = Players:CreateHumanoidModelFromDescription(d, Enum.HumanoidRigType.R6)
	model.Name = name
	local animate = model:FindFirstChild("Animate")
	if animate then
		animate:Destroy() -- our client controller owns every animation
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	assert(hum, "R6 model without a Humanoid")
	if not hum:FindFirstChildOfClass("Animator") then
		Instance.new("Animator").Parent = hum
	end
	attachSword(model, style)
	return model
end

-- ------------------------------------------------------------------ per-actor combat state
type State = {
	move: string?,
	moveStart: number,
	swing: number,
	cooldowns: { [string]: number },
	tokens: number,
	tokenAt: number,
	dashFrom: Vector3?,
	dashCheckAt: number,
	dashLimit: number,
	rejects: { [string]: number },
	claimed: { [string]: { [Model]: boolean } },
}
local states: { [Model]: State } = {}
local function stateOf(char: Model): State
	local s = states[char]
	if not s then
		s = {
			move = nil,
			moveStart = 0,
			swing = 0,
			cooldowns = {},
			tokens = 12,
			tokenAt = os.clock(),
			dashFrom = nil,
			dashCheckAt = 0,
			dashLimit = 0,
			rejects = {},
			claimed = {},
		}
		states[char] = s
	end
	return s
end

local IFRAME = { Dodge = 0.4, Roll = 0.5 }

-- ------------------------------------------------------------------ damage (the only path)
local function alive(char: Model?): boolean
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.Health > 0
end

local function hitSide(root: BasePart, fromPos: Vector3): string
	local rel = root.CFrame:PointToObjectSpace(fromPos)
	if math.abs(rel.X) > math.abs(rel.Z) then
		return rel.X > 0 and "R" or "L"
	end
	return rel.Z < 0 and "F" or "B"
end

local function hurt(target: Model, amount: number, attacker: Model, kind: string)
	local hum = target:FindFirstChildOfClass("Humanoid")
	-- fwjelaa-ignore: findfirstchild-chain (optional type, nil-checked right below)
	local troot = target:FindFirstChild("HumanoidRootPart") :: BasePart?
	-- fwjelaa-ignore: findfirstchild-chain (optional type, nil-checked right below)
	local aroot = attacker:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or hum.Health <= 0 or not troot or not aroot then
		return
	end
	local t = now()
	if (target:GetAttribute("IFrameUntil") or 0) > t then
		Feedback:FireAllClients("Dodged", target, troot.Position)
		return
	end
	local blocked = false
	if target:GetAttribute("Blocking") then
		local toAttacker = (aroot.Position - troot.Position) * Vector3.new(1, 0, 1)
		if toAttacker.Magnitude > 0 and troot.CFrame.LookVector:Dot(toAttacker.Unit) > 0.2 then
			blocked = true
		end
	end
	local buff = (attacker:GetAttribute("BuffUntil") or 0) > t and 1.3 or 1
	local npc = attacker:GetAttribute("Dummy") and 0.6 or 1 -- the sparring partner hits softer: it is a test arena
	local dmg = amount * buff * npc * (blocked and 0.25 or 1)
	hum:TakeDamage(dmg)
	target:SetAttribute("LastHitAt", t)
	-- read by every client's VFX (set before the HitAt / BlockHitAt that triggers them)
	target:SetAttribute("HitKind", kind)
	target:SetAttribute("HitFrom", aroot.Position)
	target:SetAttribute("HitStyle", attacker:GetAttribute("CombatStyle")) -- twin-sword hits draw in red ice + purple fire
	if blocked then
		target:SetAttribute("BlockHitAt", t)
	else
		target:SetAttribute("HitDir", hitSide(troot, aroot.Position))
		target:SetAttribute("HitAt", t)
		target:SetAttribute("HitstunUntil", math.max(target:GetAttribute("HitstunUntil") or 0, t + (kind == "heavy" and 0.6 or 0.35)))
		if kind == "heavy" and not Players:GetPlayerFromCharacter(target) then
			local push = (troot.Position - aroot.Position) * Vector3.new(1, 0, 1)
			if push.Magnitude > 0 then
				troot.AssemblyLinearVelocity = push.Unit * 30 + Vector3.new(0, 12, 0)
			end
		end
	end
	if hum.Health <= 0 then
		target:SetAttribute("Downed", true)
	end
	local attackerPlayer = Players:GetPlayerFromCharacter(attacker)
	if attackerPlayer then
		Feedback:FireClient(attackerPlayer, "Hit", target, math.floor(dmg + 0.5), kind, blocked)
	end
end

-- ------------------------------------------------------------------ hit scheduler (one Heartbeat loop)
type Check = { at: number, attacker: Model, move: string, swing: number, reach: number, damage: number, kind: string, hitSet: { [Model]: boolean } }
local queue: { Check } = {}

local function scheduleMove(attacker: Model, moveName: string, startAt: number, sameSwing: boolean?)
	local m = styleOf(attacker).Moves[moveName]
	if not m or m.damage <= 0 then
		return
	end
	local s = stateOf(attacker)
	if not sameSwing then
		s.swing += 1 -- a new swing cancels the pending hits of the previous one
	end
	for _, w in m.hits do
		local hitSet = {} -- each hit window can hit each target once (the client draws one impact per window too)
		local t = w[1]
		while t <= w[2] + 1e-6 do
			table.insert(queue, { at = startAt + t, attacker = attacker, move = moveName, swing = s.swing, reach = m.reach, damage = m.damage, kind = m.kind, hitSet = hitSet })
			t += 1 / 30
		end
	end
end

local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude

local function runCheck(c: Check)
	local s = states[c.attacker]
	if not s or s.swing ~= c.swing or not alive(c.attacker) then
		return -- interrupted or a newer swing replaced it
	end
	-- fwjelaa-ignore: findfirstchild-chain (optional type, nil-checked right below)
	local root = c.attacker:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	overlap.FilterDescendantsInstances = { c.attacker }
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	look = look.Magnitude > 0 and look.Unit or Vector3.new(0, 0, -1)
	for _, part in Workspace:GetPartBoundsInRadius(root.Position, c.reach, overlap) do
		local model = part:FindFirstAncestorOfClass("Model")
		if model and not c.hitSet[model] and model:FindFirstChildOfClass("Humanoid") and alive(model) then
			-- fwjelaa-ignore: findfirstchild-chain (optional type, nil-checked right below)
			local troot = model:FindFirstChild("HumanoidRootPart") :: BasePart?
			if troot then
				local to = (troot.Position - root.Position) * Vector3.new(1, 0, 1)
				local spin = string.sub(c.move, 1, 7) == "Tornado" -- the spin sweeps all around the body
				local inCone = spin or to.Magnitude < 2.5 or look:Dot(to.Unit) > math.cos(math.rad(c.kind == "heavy" and 85 or 70))
				if inCone and to.Magnitude <= c.reach then
					c.hitSet[model] = true
					hurt(model, c.damage, c.attacker, c.kind)
				end
			end
		end
	end
end

RunService.Heartbeat:Connect(function()
	local t = now()
	local i = 1
	while i <= #queue do
		local c = queue[i]
		if c.at <= t then
			table.remove(queue, i)
			runCheck(c)
		else
			i += 1
		end
	end
	-- dash distance checks
	for char, s in states do
		if s.dashFrom and t >= s.dashCheckAt then
			-- fwjelaa-ignore: findfirstchild-chain (optional type, nil-checked right below)
			local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				local d = (root.Position - s.dashFrom) * Vector3.new(1, 0, 1)
				if d.Magnitude > s.dashLimit then
					local fixed = s.dashFrom + d.Unit * s.dashLimit
					root.CFrame = CFrame.new(Vector3.new(fixed.X, root.Position.Y, fixed.Z)) * root.CFrame.Rotation
				end
			end
			s.dashFrom = nil
		end
	end
end)

-- ------------------------------------------------------------------ intents (guard order)
local ACTIONS = { Attack = true, Tornado = true, Dodge = true, Roll = true, Block = true, Buff = true, HitClaim = true, Style = true }
local respawnInStyle: (player: Player, style: string) -> () -- set below, once spawnPlayer exists
local M1_NEXT = { M1_1 = "M1_2", M1_2 = "M1_3", M1_3 = "M1_4", M1_4 = "M1_1" }

local function reject(s: State, why: string)
	s.rejects[why] = (s.rejects[why] or 0) + 1
	if RunService:IsStudio() and Workspace:GetAttribute("GSTesting") then -- test diagnostics (Studio only)
		Workspace:SetAttribute("GSReject_" .. why, (Workspace:GetAttribute("GSReject_" .. why) or 0) + 1)
	end
end

local function finite(v: Vector3): boolean
	for _, x in { v.X, v.Y, v.Z } do
		if x ~= x or math.abs(x) == math.huge then
			return false
		end
	end
	return true
end

local function startMove(char: Model, s: State, moveName: string, delay: number)
	local t = now() + delay
	s.move = moveName
	s.moveStart = t
	s.claimed = {}
	if Players:GetPlayerFromCharacter(char) then
		s.swing += 1 -- players' hits come as validated claims (HitClaim): what they see is what lands
		return
	end
	scheduleMove(char, moveName, t)
end

-- ------------------------------------------------------------------ hit claims (players)
-- The client checks the blade every frame of each hit window on its own clip time and claims what it hit. The server
-- checks the claim: the move is the one playing, the time is inside that window (with slack for latency both ways),
-- each target is alive, within reach + slack and in front (cone + slack, all round for the tornado), and each target is
-- hit once per window. NPC attacks keep the server-side sweeps (scheduleMove).
local CLAIM_TIME_SLACK, CLAIM_REACH_SLACK, CLAIM_CONE_SLACK = 0.45, 5, 30
local function claimHits(char: Model, s: State, key: any, info: any)
	local moves = styleOf(char).Moves
	local m = typeof(key) == "string" and moves[key]
	if not m or m.damage <= 0 or typeof(info) ~= "table" then
		reject(s, "shape")
		return
	end
	local wi, part, targets, claimLook, claimPos = info[1], info[2], info[3], info[4], info[5]
	if typeof(wi) ~= "number" or not m.hits[wi] or typeof(targets) ~= "table" or #targets > 8 then
		reject(s, "shape")
		return
	end
	part = typeof(part) == "number" and math.clamp(math.floor(part), 0, 2) or 0
	local base
	if string.sub(key, 1, 7) == "Tornado" then
		if s.move ~= "Tornado" then
			reject(s, "state")
			return
		end
		local tStart, tLoop = moves.TornadoStart.length, moves.TornadoLoop.length
		if key == "TornadoStart" then
			base = s.moveStart -- a one-clip special (twin swords): its windows count from the move start
		else
			base = s.moveStart + (key == "TornadoEnd" and tStart + 3 * tLoop or tStart + part * tLoop)
		end
	else
		if s.move ~= key then
			reject(s, "state")
			return
		end
		base = s.moveStart
	end
	local el = now() - base
	local w = m.hits[wi]
	if el < w[1] - CLAIM_TIME_SLACK or el > w[2] + CLAIM_TIME_SLACK then
		reject(s, "timing")
		return
	end
	-- fwjelaa-ignore: findfirstchild-chain (optional type, nil-checked right below)
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local id = key .. "#" .. part .. ":" .. wi
	local set = s.claimed[id]
	if not set then
		set = {}
		s.claimed[id] = set
	end
	-- the facing: the client's own (sent with the claim), because a swing aims on its first frame and the claim can
	-- arrive before that turn has replicated; the server's view is the fallback
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	if typeof(claimLook) == "Vector3" and finite(claimLook) and (claimLook * Vector3.new(1, 0, 1)).Magnitude > 0.5 then
		look = claimLook * Vector3.new(1, 0, 1)
	end
	look = look.Magnitude > 0 and look.Unit or Vector3.new(0, 0, -1)
	-- the origin: the client's own position when it is close to the server's view (fast root motion such as the run
	-- attack, about 60 studs/s at its peak, runs ahead of the replicated position by more than the reach slack)
	local origin = root.Position
	if typeof(claimPos) == "Vector3" and finite(claimPos) and (claimPos - root.Position).Magnitude <= 10 then
		origin = claimPos
	end
	local spin = string.sub(key, 1, 7) == "Tornado"
	local cone = math.cos(math.rad(math.min(179, (m.kind == "heavy" and 85 or 70) + CLAIM_CONE_SLACK)))
	for _, target in targets do
		if typeof(target) == "Instance" and target:IsA("Model") and target ~= char and not set[target]
			and target:IsDescendantOf(Workspace) and alive(target) then
			-- fwjelaa-ignore: findfirstchild-chain (optional type, nil-checked right below)
			local troot = target:FindFirstChild("HumanoidRootPart") :: BasePart?
			if troot then
				local to = (troot.Position - origin) * Vector3.new(1, 0, 1)
				local inCone = spin or to.Magnitude < 3 or look:Dot(to.Unit) > cone
				if inCone and to.Magnitude <= m.reach + CLAIM_REACH_SLACK then
					set[target] = true
					hurt(target, m.damage, char, m.kind)
				else
					reject(s, "range")
				end
			end
		end
	end
end

Intent.OnServerEvent:Connect(function(player: Player, action: any, a1: any, ...)
	local char = player.Character
	if not char then
		return
	end
	local s = stateOf(char)
	-- 1. rate limit (token bucket: 12 burst, 8/s)
	local clock = os.clock()
	s.tokens = math.min(12, s.tokens + (clock - s.tokenAt) * 8)
	s.tokenAt = clock
	if s.tokens < 1 then
		reject(s, "rate")
		return
	end
	s.tokens -= 1
	-- 2. shape
	if typeof(action) ~= "string" or not ACTIONS[action] or select("#", ...) > 2 then
		reject(s, "shape")
		return
	end
	-- 3/4. bounds + state
	if not alive(char) then
		return
	end
	local t = now()
	local style = styleOf(char)
	if (char:GetAttribute("HitstunUntil") or 0) > t + 0.05 and action ~= "Block" then
		reject(s, "stunned")
		return
	end
	local function ready(key: string): boolean
		if RunService:IsStudio() and Workspace:GetAttribute("GSTestNoCooldown") then
			return true -- Studio-only switch for the automated ability tests
		end
		if (s.cooldowns[key] or 0) > t then
			reject(s, "cooldown")
			return false
		end
		s.cooldowns[key] = t + (style.Cooldowns[key] or 0)
		return true
	end
	-- 5. act
	if action == "Attack" then
		if typeof(a1) ~= "string" or not style.Moves[a1] or not (string.sub(a1, 1, 3) == "M1_" or a1 == "RunAttack" or a1 == "Launcher") then
			reject(s, "shape")
			return
		end
		if char:GetAttribute("Blocking") then
			reject(s, "blocking")
			return
		end
		local delay = 0
		if string.sub(a1, 1, 3) == "M1_" then
			local cur = s.move and style.Moves[s.move]
			local chained = cur and s.move and M1_NEXT[s.move] == a1 and t <= s.moveStart + cur.length + 0.6
			if a1 ~= "M1_1" and not chained then
				if RunService:IsStudio() and Workspace:GetAttribute("GSTesting") then
					Workspace:SetAttribute("GSComboWhy", ("%s after %s, %.2fs after its start (len %.2f)"):format(
						a1, tostring(s.move), t - s.moveStart, cur and cur.length or -1))
				end
				reject(s, "combo")
				return
			end
			if cur and s.move and string.sub(s.move, 1, 3) == "M1_" then
				local allowed = s.moveStart + cur.cancel - 0.12
				if t < allowed then
					if allowed - t > 0.25 then
						reject(s, "early")
						return
					end
					delay = allowed - t -- pace an honest early press instead of refusing it
				end
			end
		elseif not ready(a1) then
			return
		end
		startMove(char, s, a1, delay)
	elseif action == "Tornado" then
		if not ready("Tornado") then
			return
		end
		s.move = "Tornado"
		s.moveStart = t
		s.claimed = {} -- each spin part's hits come as claims (part index 0..2 for the loops)
		s.swing += 1
	elseif action == "Dodge" or action == "Roll" then
		if typeof(a1) ~= "string" or #a1 > 8 then
			reject(s, "shape")
			return
		end
		local clip = style.Clips[action .. "_" .. a1]
		if not clip then
			reject(s, "bounds")
			return
		end
		if not ready(action) then
			return
		end
		s.move = nil
		s.swing += 1 -- cancels pending hits of an interrupted swing
		char:SetAttribute("IFrameUntil", t + IFRAME[action])
		-- fwjelaa-ignore: findfirstchild-chain (optional type, nil-checked right below)
		local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			s.dashFrom = root.Position
			s.dashCheckAt = t + clip.length + 0.3
			s.dashLimit = clip.speed * clip.length * 1.35 + 4
		end
	elseif action == "Block" then
		if typeof(a1) ~= "boolean" then
			reject(s, "shape")
			return
		end
		if a1 then
			if (s.cooldowns.BlockRearm or 0) > t then
				reject(s, "cooldown")
				return
			end
			s.move = nil
			s.swing += 1
			char:SetAttribute("Blocking", true)
		else
			if char:GetAttribute("Blocking") then
				s.cooldowns.BlockRearm = t + 0.3
			end
			char:SetAttribute("Blocking", false)
		end
	elseif action == "HitClaim" then
		claimHits(char, s, a1, (...))
	elseif action == "Buff" then
		if not ready("Buff") then
			return
		end
		char:SetAttribute("BuffUntil", t + 8)
	elseif action == "Style" then
		-- swap the combat style: only a known style, not mid-move or while blocking, at most once per 1.5 s
		if typeof(a1) ~= "string" or not MoveData.Styles[a1] then
			reject(s, "shape")
			return
		end
		if a1 == char:GetAttribute("CombatStyle") or char:GetAttribute("Blocking") then
			return
		end
		if s.move and t < s.moveStart + 0.6 then
			reject(s, "state")
			return
		end
		if (s.cooldowns.StyleSwap or 0) > t then
			reject(s, "cooldown")
			return
		end
		s.cooldowns.StyleSwap = t + 1.5
		respawnInStyle(player, a1)
	end
end)

Honeypot.OnServerEvent:Connect(function(player: Player)
	warn("[GreatSword] honeypot remote fired by", player.Name)
end)

-- ------------------------------------------------------------------ player spawning (R6 + sword)
local function spawnCFrame(): CFrame
	local sp = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	if sp then
		return sp.CFrame + Vector3.new(0, 4, 0)
	end
	return CFrame.new(0, 5, 22)
end

local function spawnPlayer(player: Player, at: CFrame?)
	local desc: HumanoidDescription? = nil
	if player.UserId > 0 then
		local ok, res = pcall(function()
			return Players:GetHumanoidDescriptionFromUserId(player.UserId)
		end)
		if ok then
			desc = res
		end
	end
	local style = player:GetAttribute("CombatStyle")
	local char = makeR6(desc, player.Name, if typeof(style) == "string" then style else nil)
	char:PivotTo(at or spawnCFrame())
	char.Parent = Workspace
	player.Character = char
	local hum = char:FindFirstChildOfClass("Humanoid")
	assert(hum, "spawned character without a Humanoid")
	hum.Died:Connect(function()
		states[char] = nil
		task.wait(3)
		if player.Parent then
			char:Destroy()
			spawnPlayer(player)
		end
	end)
	char.Destroying:Connect(function()
		states[char] = nil
	end)
end

-- a style swap rebuilds the character in place (weapon, motors and every animation track come back clean)
respawnInStyle = function(player: Player, style: string)
	local old = player.Character
	-- fwjelaa-ignore: findfirstchild-chain (optional type, nil-checked right below)
	local root = old and old:FindFirstChild("HumanoidRootPart") :: BasePart?
	local at = if root then root.CFrame else nil
	local hum = old and old:FindFirstChildOfClass("Humanoid")
	local health = if hum then hum.Health else nil
	player:SetAttribute("CombatStyle", style)
	if old then
		states[old] = nil
		old:Destroy()
	end
	spawnPlayer(player, at)
	local nh = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if nh and health then
		nh.Health = math.min(nh.MaxHealth, health) -- swapping is not a free heal
	end
end

Players.PlayerAdded:Connect(function(p)
	spawnPlayer(p)
end)
for _, p in Players:GetPlayers() do
	if not p.Character then
		task.spawn(spawnPlayer, p)
	end
end
Players.PlayerRemoving:Connect(function(p)
	if p.Character then
		states[p.Character] = nil
	end
end)

-- ------------------------------------------------------------------ arena: training dummies + a sparring dummy
local arena = Workspace:FindFirstChild("GreatSwordArena") or Instance.new("Folder")
arena.Name = "GreatSwordArena"
arena.Parent = Workspace

local function makeDummy(name: string, cf: CFrame, maxHealth: number, color: Color3): Model
	local desc = Instance.new("HumanoidDescription")
	for _, k in { "HeadColor", "TorsoColor", "LeftArmColor", "RightArmColor", "LeftLegColor", "RightLegColor" } do
		(desc :: any)[k] = color
	end
	local d = makeR6(desc, name)
	local hum = d:FindFirstChildOfClass("Humanoid")
	assert(hum, "dummy without a Humanoid")
	hum.MaxHealth = maxHealth
	hum.Health = maxHealth
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOn
	hum.BreakJointsOnDeath = false
	hum.RequiresNeck = false
	d:SetAttribute("Dummy", true)
	d:SetAttribute("Home", cf)
	d:PivotTo(cf)
	d.Parent = arena
	local root = d:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		root:SetNetworkOwner(nil) -- server-owned NPC
	end
	return d
end

for _, c in arena:GetChildren() do
	c:Destroy()
end
local dummies = {
	makeDummy("Training Dummy A", CFrame.new(-7, 3, 6) * CFrame.Angles(0, math.rad(200), 0), 300, Color3.fromRGB(150, 120, 90)),
	makeDummy("Training Dummy B", CFrame.new(0, 3, 4) * CFrame.Angles(0, math.rad(180), 0), 300, Color3.fromRGB(150, 120, 90)),
	makeDummy("Training Dummy C", CFrame.new(7, 3, 6) * CFrame.Angles(0, math.rad(160), 0), 300, Color3.fromRGB(150, 120, 90)),
}
local sparring = makeDummy("Sparring Partner", CFrame.new(0, 3, -14), 400, Color3.fromRGB(110, 40, 40))
sparring:SetAttribute("Sparring", true)
table.insert(dummies, sparring)

-- dummies: get back up after 3 s, heal after 4 s without hits; the sparring partner swings at nearby players
local nextThink = 0
local sparStep = 0
RunService.Heartbeat:Connect(function(dt)
	local t = now()
	for _, d in dummies do
		local hum = d:FindFirstChildOfClass("Humanoid")
		if hum and d.Parent then
			if d:GetAttribute("Downed") and t - (d:GetAttribute("LastHitAt") or 0) > 3 then
				hum.Health = hum.MaxHealth
				d:SetAttribute("Downed", false)
			elseif hum.Health > 0 and t - (d:GetAttribute("LastHitAt") or 0) > 4 and hum.Health < hum.MaxHealth then
				hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * 0.25 * dt)
			end
		end
	end
	for _, p in Players:GetPlayers() do -- players heal slowly out of combat
		local hum = p.Character and p.Character:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 and t - ((p.Character :: Model):GetAttribute("LastHitAt") or 0) > 4 then
			hum.Health = math.min(hum.MaxHealth, hum.Health + 4 * dt)
		end
	end
	if t < nextThink then
		return
	end
	nextThink = t + 0.2 -- the sparring partner thinks at 5 Hz
	if sparring:GetAttribute("Downed") or not alive(sparring) then
		return
	end
	local root = sparring:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local target, best = nil, 13
	for _, p in Players:GetPlayers() do
		local pr = p.Character and p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if pr and alive(p.Character) then
			local dist = (pr.Position - root.Position).Magnitude
			if dist < best then
				target, best = pr, dist
			end
		end
	end
	local s = stateOf(sparring)
	if target then
		local flat = Vector3.new(target.Position.X, root.Position.Y, target.Position.Z)
		if (flat - root.Position).Magnitude > 0.1 then
			root.CFrame = CFrame.lookAt(root.Position, flat)
		end
		local busy = s.move and t < s.moveStart + 3.0 -- one swing every 3 s
		if not busy and (sparring:GetAttribute("HitstunUntil") or 0) < t then
			sparStep = sparStep % 2 + 1
			local mv = sparStep == 1 and "M1_1" or "M1_2"
			sparring:SetAttribute("AttackMove", mv)
			sparring:SetAttribute("AttackAt", t)
			startMove(sparring, s, mv, 0)
		end
	end
end)

print("[GreatSword] combat server ready:", #animFolder:GetChildren(), "clips shared")
