--!strict
-- Great sword combat test, client: animations (temporary ids from ReplicatedStorage.GreatSwordAnims), input,
-- combo chaining, root motion, the only WalkSpeed writer, hit feedback and NPC reactions.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local AnimationClipProvider = game:GetService("AnimationClipProvider")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("GreatSwordShared")
local MoveData = require(Shared:WaitForChild("MoveData"))
local VFX = require(Shared:WaitForChild("GreatSwordVFX"))
if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
	VFX.Detail = 0.6
end
task.defer(VFX.Warm)
-- move table -> its key (the VFX are looked up by key), for every combat style
local moveKey: { [any]: string } = {}
for _, st in MoveData.Styles do
	for k, m in st.Moves do
		moveKey[m] = k
	end
end
-- the move/clip/cooldown tables of a model's combat style ("CombatStyle" attribute, set by the server)
local function styleData(m: Model?): any
	return MoveData.For(m and m:GetAttribute("CombatStyle"))
end
-- ... of the local player's character
local function MD(): any
	return styleData(player.Character)
end
local Anims = ReplicatedStorage:WaitForChild("GreatSwordAnims")
local Net = ReplicatedStorage:WaitForChild("GreatSwordNet")
local Intent = Net:WaitForChild("Intent") :: RemoteEvent
local Feedback = Net:WaitForChild("Feedback") :: RemoteEvent

local function now(): number
	return Workspace:GetServerTimeNow()
end

-- ------------------------------------------------------------------ clips -> tracks
local idCache: { [string]: string } = {}
local rootMotion: { [string]: { { number } } } = {}

local function clipId(name: string): string?
	if idCache[name] then
		return idCache[name]
	end
	local kfs = Anims:FindFirstChild(name)
	if not (kfs and kfs:IsA("KeyframeSequence")) then
		warn("[GreatSword] missing clip", name)
		return nil
	end
	local id = AnimationClipProvider:RegisterAnimationClip(kfs)
	idCache[name] = id
	local rm = kfs:FindFirstChild("RootMotion")
	if rm and rm:IsA("StringValue") then
		local pts = {}
		for _, s in string.split(rm.Value, ";") do
			local v = string.split(s, ",")
			table.insert(pts, { tonumber(v[1]) or 0, tonumber(v[2]) or 0, tonumber(v[3]) or 0, tonumber(v[4]) or 0 })
		end
		rootMotion[name] = pts
	end
	return id
end

local trackCache: { [Animator]: { [string]: AnimationTrack } } = setmetatable({}, { __mode = "k" }) :: any
local function track(animator: Animator, name: string, priority: Enum.AnimationPriority?, looped: boolean?): AnimationTrack?
	local per = trackCache[animator]
	if not per then
		per = {}
		trackCache[animator] = per
	end
	if per[name] then
		return per[name]
	end
	local id = clipId(name)
	if not id then
		return nil
	end
	local a = Instance.new("Animation")
	a.AnimationId = id
	local t = animator:LoadAnimation(a)
	if priority then
		t.Priority = priority
	end
	if looped ~= nil then
		t.Looped = looped
	end
	per[name] = t
	return t
end

-- root displacement (HRP space, studs) of a clip at time t, linear between samples
local function rootAt(name: string, t: number): Vector3
	local pts = rootMotion[name]
	if not pts or #pts == 0 then
		return Vector3.zero
	end
	if t <= pts[1][1] then
		return Vector3.new(pts[1][2], 0, pts[1][4])
	end
	for i = 2, #pts do
		local b = pts[i]
		if t <= b[1] then
			local a = pts[i - 1]
			local k = (t - a[1]) / math.max(1e-4, b[1] - a[1])
			return Vector3.new(a[2] + (b[2] - a[2]) * k, 0, a[4] + (b[4] - a[4]) * k)
		end
	end
	local last = pts[#pts]
	return Vector3.new(last[2], 0, last[4])
end

-- ------------------------------------------------------------------ UI
local gui = Instance.new("ScreenGui")
gui.Name = "GreatSwordHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = player:WaitForChild("PlayerGui")
-- full-screen impact frame (2 rendered frames on heavy hits)
local flashFrame = Instance.new("Frame")
flashFrame.Name = "ImpactFrame"
flashFrame.Size = UDim2.fromScale(1, 1)
flashFrame.BorderSizePixel = 0
flashFrame.ZIndex = 50
flashFrame.Visible = false
flashFrame.Parent = gui

local help = Instance.new("TextLabel")
help.Name = "Controls"
help.AnchorPoint = Vector2.new(0, 0) -- top-left: the cooldown bar owns the bottom of the screen
help.Position = UDim2.new(0, 16, 0, 60)
help.Size = UDim2.fromOffset(300, 196)
help.BackgroundColor3 = Color3.fromRGB(15, 16, 22)
help.BackgroundTransparency = 0.25
help.TextColor3 = Color3.fromRGB(230, 232, 240)
help.Font = Enum.Font.GothamMedium
help.TextSize = 14
help.TextXAlignment = Enum.TextXAlignment.Left
help.TextYAlignment = Enum.TextYAlignment.Top
local function helpText(style: any): string
	local twin = style == "TwinSword"
	return "  " .. (if twin then "TWIN SWORDS  (red ice + purple fire)" else "GREAT SWORD") .. "  (H hides this)\n"
		.. "  T   swap style (great sword / twin swords)\n"
		.. "  Left click   4-hit combo\n"
		.. "  Shift + click   run attack (while sprinting)\n"
		.. (if twin then "  E   leaping blade storm     R   rising cross-cut\n" else "  E   tornado spin     R   launcher\n")
		.. "  Q   dodge (move keys pick the direction)\n"
		.. "  C   roll     F (hold)   block\n"
		.. "  G   buff (+30% damage, 8 s)\n"
		.. "  Shift (hold)   sprint     Space   jump\n"
		.. "  The red Sparring Partner swings back:\n  block it with F or dodge through it."
end
help.Text = helpText(player.Character and player.Character:GetAttribute("CombatStyle"))
help.Parent = gui
local pad = Instance.new("UIPadding")
pad.PaddingTop = UDim.new(0, 8)
pad.Parent = help
Instance.new("UICorner").Parent = help

local combo = Instance.new("TextLabel")
combo.Name = "Combo"
combo.AnchorPoint = Vector2.new(1, 0.5)
combo.Position = UDim2.new(1, -40, 0.42, 0)
combo.Size = UDim2.fromOffset(220, 70)
combo.BackgroundTransparency = 1
combo.TextColor3 = Color3.fromRGB(255, 255, 255)
combo.TextStrokeTransparency = 0.4
combo.Font = Enum.Font.GothamBlack
combo.TextSize = 40
combo.TextXAlignment = Enum.TextXAlignment.Right
combo.Text = ""
combo.Parent = gui
local comboCount, comboAt = 0, 0

local function popNumber(at: Vector3, text: string, color: Color3)
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.Transparency = 1
	part.Size = Vector3.one * 0.2
	part.Position = at + Vector3.new(math.random() - 0.5, 2.5, math.random() - 0.5)
	part.Parent = Workspace
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(120, 50)
	bb.AlwaysOnTop = true
	bb.Parent = part
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBlack
	l.TextScaled = true
	l.TextColor3 = color
	l.TextStrokeTransparency = 0.3
	l.Text = text
	l.Parent = bb
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local k = os.clock() - t0
		part.Position += Vector3.new(0, 0.04, 0)
		l.TextTransparency = math.clamp((k - 0.4) / 0.4, 0, 1)
		l.TextStrokeTransparency = math.max(0.3, l.TextTransparency)
		if k > 0.8 then
			conn:Disconnect()
			part:Destroy()
		end
	end)
end

UserInputService.InputBegan:Connect(function(io, gp)
	if not gp and io.KeyCode == Enum.KeyCode.H then
		help.Visible = not help.Visible
	end
end)

-- ------------------------------------------------------------------ the local character
type Action = { name: string, clip: string, track: AnimationTrack, start: number, facing: CFrame, move: any?, lock: boolean, queue: { string }? }

local char: Model? = nil
local hum: Humanoid? = nil
local root: BasePart? = nil
local animator: Animator? = nil
local loco: { [string]: AnimationTrack } = {}
local locoCur: string? = nil
local action: Action? = nil
local comboNext = "M1_1"
local comboUntil = 0
local buffered: string? = nil
local blocking = false
local sprintHeld = false
local airborne = false
local landedAt = 0
local hitstopUntil = 0
local rootMover: LinearVelocity? = nil

local LOCO = { "Idle", "Walk", "Run", "Sprint", "JumpLoop" }
-- root-motion scale per action: the M1s barely step, so the combo stays on the target and can be spammed
local TRAVEL: { [string]: number } = { M1_1 = 0.25, M1_2 = 0.25, M1_3 = 0.25, M1_4 = 0.45 }

-- ------------------------------------------------------------------ hit feel
-- Own hits are PREDICTED: the client runs the server's reach/cone test on the swing's own clip time and draws the
-- impact, hit-stop, shake and flash on that exact frame. The server's later HitAt for the same target is skipped.
local predictedAt: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local predictedCount = 0 -- for the Studio test hook
local shakeUntil, shakeMag, shakeLen = 0, 0, 0.12
local fovPunchAt, lastFlash = -1, -1

local function impactFrame()
	if os.clock() - lastFlash < 0.34 then
		return -- comfort: at most 3 flashes a second
	end
	lastFlash = os.clock()
	local n = 0
	local conn
	conn = RunService.RenderStepped:Connect(function()
		n += 1
		if n == 1 then
			flashFrame.BackgroundColor3 = Color3.fromRGB(235, 255, 246)
			flashFrame.BackgroundTransparency = 0.6
			flashFrame.Visible = true
		elseif n == 2 then
			flashFrame.BackgroundColor3 = Color3.fromRGB(4, 14, 10)
			flashFrame.BackgroundTransparency = 0.5
		else
			flashFrame.Visible = false
			conn:Disconnect()
		end
	end)
end

local function hitFeel(heavy: boolean)
	local stop = heavy and 0.08 or 0.04
	local a = action
	if a then
		local tr = a.track
		hitstopUntil = os.clock() + stop
		tr:AdjustSpeed(0)
		task.delay(stop, function()
			if action == a then
				tr:AdjustSpeed(1)
			end
		end)
	end
	shakeLen = heavy and 0.22 or 0.1
	shakeUntil, shakeMag = os.clock() + shakeLen, heavy and 0.5 or 0.16
	if heavy then
		fovPunchAt = os.clock()
		impactFrame()
	end
end

local function hitCandidates(): { Model }
	local out = {}
	local arenaF = Workspace:FindFirstChild("GreatSwordArena")
	if arenaF then
		for _, m in arenaF:GetChildren() do
			if m:IsA("Model") then
				table.insert(out, m)
			end
		end
	end
	for _, p in Players:GetPlayers() do
		if p ~= player and p.Character then
			table.insert(out, p.Character)
		end
	end
	return out
end

-- the server's test (CombatServer runCheck): reach, front cone (70 deg, 85 heavy), all round for the tornado
-- seen: the targets this hit window already hit (each window hits each target once); returns the new hits, which
-- are claimed to the server (it validates and deals the damage: what you see is what lands)
local function predictHits(move: any, key: string?, seen: { [Model]: boolean }, wi: number?): { Model }
	local hits: { Model } = {}
	if not root then
		return hits
	end
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	look = look.Magnitude > 0 and look.Unit or Vector3.new(0, 0, -1)
	local spin = key ~= nil and string.sub(key, 1, 7) == "Tornado"
	local heavy = move.kind == "heavy"
	for _, m in hitCandidates() do
		local tr = m:FindFirstChild("HumanoidRootPart")
		local h = m:FindFirstChildOfClass("Humanoid")
		if not seen[m] and tr and tr:IsA("BasePart") and h and h.Health > 0 and not m:GetAttribute("Downed") then
			local to = (tr.Position - root.Position) * Vector3.new(1, 0, 1)
			local inCone = spin or to.Magnitude < 2.5 or look:Dot(to.Unit) > math.cos(math.rad(heavy and 85 or 70))
			if inCone and to.Magnitude <= move.reach then
				seen[m] = true
				table.insert(hits, m)
				predictedCount += 1
				local toMe = (root.Position - tr.Position) * Vector3.new(1, 0, 1)
				local blocked = m:GetAttribute("Blocking") == true and toMe.Magnitude > 0 and tr.CFrame.LookVector:Dot(toMe.Unit) > 0.2
				predictedAt[m] = os.clock()
				-- twin swords: the impact in the element of the sword that leads this window (R fire, L ice, B both)
				local side = wi and move.sides and move.sides[wi]
				local theme = if side == "R" then "fire" elseif side == "L" then "ice" elseif side == "B" then "both" else nil
				VFX.Impact(m, move.kind, blocked, root.Position, theme)
			end
		end
	end
	return hits
end
local BASE_SPEED, SPRINT_SPEED = 13, 22

-- ------------------------------------------------------------------ attack aiming (turn to attack sideways easily)
-- Each swing faces: the WASD direction held, else the nearest target near the camera's view (soft lock), else
-- where the camera looks. During the windup the swing keeps steering toward WASD, so a late turn still lands.
local STEER_RATE = math.rad(900) -- deg/s of turn allowed while winding up
local function aimDir(move: any): Vector3?
	if not (root and hum) then
		return nil
	end
	local md = hum.MoveDirection * Vector3.new(1, 0, 1)
	if md.Magnitude > 0.1 then
		return md.Unit
	end
	local cam = Workspace.CurrentCamera
	local look = cam and cam.CFrame.LookVector * Vector3.new(1, 0, 1) or Vector3.zero
	if look.Magnitude < 0.01 then
		return nil
	end
	look = look.Unit
	local best: Vector3? = nil
	local bestD = ((move and move.reach) or 9) + 5
	for _, m in hitCandidates() do
		local tr = m:FindFirstChild("HumanoidRootPart")
		local h = m:FindFirstChildOfClass("Humanoid")
		if tr and tr:IsA("BasePart") and h and h.Health > 0 then
			local to = (tr.Position - root.Position) * Vector3.new(1, 0, 1)
			local d = to.Magnitude
			if d > 0.5 and d < bestD and look:Dot(to.Unit) > 0.45 then
				best, bestD = to.Unit, d
			end
		end
	end
	return best or look
end
local function faceDir(dir: Vector3)
	if root then
		root.CFrame = CFrame.lookAt(root.Position, root.Position + dir)
	end
end
local lastRun = 0

local function setLoco(name: string?, speed: number?)
	if name ~= locoCur then
		for n, t in loco do
			if n == name then
				t:Play(0.18)
			elseif t.IsPlaying then
				t:Stop(0.18)
			end
		end
		locoCur = name
	end
	if name and speed and loco[name] then
		loco[name]:AdjustSpeed(speed)
	end
end

local function stopAction(fade: number?)
	if action then
		action.track:Stop(fade or 0.12)
		action = nil
	end
	if hum then
		hum.AutoRotate = true
	end
end

local function playAction(name: string, clip: string, lock: boolean, move: any?, queue: { string }?): Action?
	if not (animator and root) then
		return nil
	end
	local t = track(animator, clip, Enum.AnimationPriority.Action, false)
	if not t then
		return nil
	end
	stopAction(0.08)
	setLoco(nil)
	-- a new action consumes any queued combo press: otherwise a press buffered during the previous swing could fire
	-- once more after a direct start (the 4th swing played twice; the server refused the copy as an out-of-order combo)
	buffered = nil
	t:Play(0.06)
	if char then
		if move and moveKey[move] then
			VFX.Swing(char, moveKey[move], t)
		elseif name == "Dodge" or name == "Roll" then
			VFX.Evade(char, name)
		end
	end
	if move and hum then -- attacks turn to their aim at once, then hold the facing (root motion follows it)
		local d = aimDir(move)
		if d then
			faceDir(d)
		end
		hum.AutoRotate = false
	end
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	look = look.Magnitude > 0.01 and look.Unit or Vector3.new(0, 0, -1)
	action = { name = name, clip = clip, track = t, start = os.clock(), facing = CFrame.lookAt(Vector3.zero, look), move = move, lock = lock, queue = queue }
	return action
end

-- 8-way pick of a dodge/roll clip from the move keys, relative to the character's facing
local DIRS = { "F_0", "F_L_45", "L_90", "B_L_45", "B_180", "B_R_45", "R_90", "F_R_45" }
local function dirKey(default: string): string
	if not (hum and root) or hum.MoveDirection.Magnitude < 0.1 then
		return default
	end
	local rel = root.CFrame:VectorToObjectSpace(hum.MoveDirection)
	local ang = math.deg(math.atan2(-rel.X, -rel.Z)) -- 0 = forward, +90 = left
	local i = (math.floor((ang + 22.5) / 45) % 8) + 1
	return DIRS[i]
end

local function canAct(): boolean
	if not (char and hum) or hum.Health <= 0 then
		return false
	end
	return (char:GetAttribute("HitstunUntil") or 0) <= now()
end

-- cooldowns mirrored from the server (MD().Cooldowns), with a small margin for the server's later start: a move the
-- server would refuse is never played (no swing or impact effects without damage)
local readyAt: { [string]: number } = {}
local function offCooldown(key: string): boolean
	if RunService:IsStudio() and Workspace:GetAttribute("GSTestNoCooldown") then
		return true -- Studio-only switch for the automated ability tests
	end
	return os.clock() >= (readyAt[key] or 0)
end
local function startCooldown(key: string)
	local cd = MD().Cooldowns[key]
	if cd then
		readyAt[key] = os.clock() + cd + 0.12
	end
end

local function doMove(moveName: string)
	local m = MD().Moves[moveName]
	if not m or not offCooldown(moveName) then
		return
	end
	if playAction(moveName, m.clip, true, m) then
		startCooldown(moveName)
		Intent:FireServer("Attack", moveName)
	end
end

-- a dodge / roll whose travel is done (its clip's `cancel` time, else 0.4 / 0.55 s) can be cancelled by any action
local function evadeDone(): boolean
	local a = action
	if not (a and (a.name == "Dodge" or a.name == "Roll")) then
		return false
	end
	return os.clock() - a.start >= ((a :: any).cancelAt or (if a.name == "Dodge" then 0.4 else 0.55))
end

local function attack()
	if not canAct() or blocking then
		return
	end
	if evadeDone() then
		stopAction(0.05) -- straight out of the dash into the swing
	end
	if action and action.move and string.sub(action.name, 1, 3) == "M1_" then
		local el = os.clock() - action.start
		if el < action.move.cancel then
			buffered = comboNext -- chained when the current swing reaches its cancel point
			return
		end
	elseif action then
		return
	end
	if root and sprintHeld and (root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude > 15 and offCooldown("RunAttack") then
		doMove("RunAttack")
		return
	end
	if os.clock() > comboUntil then
		comboNext = "M1_1"
	end
	local mv = comboNext
	doMove(mv)
	local nxt = { M1_1 = "M1_2", M1_2 = "M1_3", M1_3 = "M1_4", M1_4 = "M1_1" }
	comboNext = nxt[mv]
	comboUntil = os.clock() + MD().Moves[mv].length + 0.5
end

local function tornado()
	if evadeDone() then
		stopAction(0.05)
	end
	if not canAct() or action or blocking then
		return
	end
	if not offCooldown("Tornado") then
		return
	end
	local mv = MD().Moves
	-- great sword: start + 3 spin loops + end; twin swords: the leaping special is one clip
	local q = if mv.TornadoStart.damage > 0 then nil else { mv.TornadoLoop.clip, mv.TornadoLoop.clip, mv.TornadoLoop.clip, mv.TornadoEnd.clip }
	if playAction("Tornado", mv.TornadoStart.clip, true, mv.TornadoStart, q) then
		startCooldown("Tornado")
		Intent:FireServer("Tornado")
	end
end

local function evade(kind: string, forceKey: string?)
	if not canAct() or (action and action.name == kind) then
		return
	end
	if action and action.move and os.clock() - action.start < (action.move.hits[1] and action.move.hits[1][2] or 0) then
		return -- no evade-cancel before the swing's hit window has passed
	end
	if not offCooldown(kind) then
		return
	end
	local key = forceKey or dirKey(kind == "Dodge" and "B_180" or "F_0")
	local c = MD().Clips[kind .. "_" .. key]
	local a = c and playAction(kind, c.clip, true, nil)
	if a then
		(a :: any).cancelAt = c.cancel
		startCooldown(kind)
		blocking = false
		Intent:FireServer(kind, key)
	end
end

local function setBlock(on: boolean)
	if not animator then
		return
	end
	if on then
		if not canAct() or action then
			return
		end
		blocking = true
		setLoco(nil)
		local s = track(animator, MD().Clips.BlockStart.clip, Enum.AnimationPriority.Action, false)
		local l = track(animator, MD().Clips.BlockLoop.clip, Enum.AnimationPriority.Action, true)
		if s and l then
			s:Play(0.08)
			if char then
				VFX.Block(char)
			end
			task.delay(math.max(0.05, MD().Clips.BlockStart.length - 0.1), function()
				if blocking then
					l:Play(0.12)
				end
			end)
		end
		Intent:FireServer("Block", true)
	elseif blocking then
		blocking = false
		local s = track(animator, MD().Clips.BlockStart.clip)
		local l = track(animator, MD().Clips.BlockLoop.clip)
		local e = track(animator, MD().Clips.BlockEnd.clip, Enum.AnimationPriority.Action, false)
		if s then
			s:Stop(0.1)
		end
		if l then
			l:Stop(0.15)
		end
		if e then
			e:Play(0.1)
			task.delay(0.45, function()
				e:Stop(0.25)
			end)
		end
		Intent:FireServer("Block", false)
	end
end

local function buff()
	if not canAct() or action or blocking then
		return
	end
	if not offCooldown("Buff") then
		return
	end
	if playAction("Buff", MD().Moves.Buff.clip, true, MD().Moves.Buff) then
		startCooldown("Buff")
		Intent:FireServer("Buff")
	end
end

-- swap between the combat styles: the server rebuilds the character in place with the other weapon and clips
local lastSwap = 0
local function swapStyle()
	if action or blocking or os.clock() - lastSwap < 1.6 then
		return
	end
	local cur = player.Character and player.Character:GetAttribute("CombatStyle") or "GreatSword"
	local order = MoveData.StyleOrder
	local nextStyle = order[1]
	for i, st in order do
		if st == cur then
			nextStyle = order[i % #order + 1]
		end
	end
	lastSwap = os.clock()
	Intent:FireServer("Style", nextStyle)
end

UserInputService.InputBegan:Connect(function(io, gp)
	if gp then
		return
	end
	if io.UserInputType == Enum.UserInputType.MouseButton1 then
		attack()
	elseif io.KeyCode == Enum.KeyCode.E then
		tornado()
	elseif io.KeyCode == Enum.KeyCode.R then
		if evadeDone() then
			stopAction(0.05)
		end
		if canAct() and not action and not blocking then
			doMove("Launcher")
		end
	elseif io.KeyCode == Enum.KeyCode.Q then
		evade("Dodge")
	elseif io.KeyCode == Enum.KeyCode.C then
		evade("Roll")
	elseif io.KeyCode == Enum.KeyCode.F then
		setBlock(true)
	elseif io.KeyCode == Enum.KeyCode.G then
		buff()
	elseif io.KeyCode == Enum.KeyCode.T then
		swapStyle()
	elseif io.KeyCode == Enum.KeyCode.LeftShift then
		sprintHeld = true
	end
end)
UserInputService.InputEnded:Connect(function(io)
	if io.KeyCode == Enum.KeyCode.F then
		setBlock(false)
	elseif io.KeyCode == Enum.KeyCode.LeftShift then
		sprintHeld = false
	end
end)

-- ------------------------------------------------------------------ per-frame: actions, root motion, locomotion, WalkSpeed
local lastWalk, lastJump = -1, -1
local vfxFolder = Workspace:WaitForChild("GreatSwordVFX", 10)
RunService.RenderStepped:Connect(function(dt)
	if not (char and hum and root and animator) or hum.Health <= 0 then
		return
	end
	-- debug freeze (workspace.GreatSwordVFX Paused attribute): hold the current action where it is
	if vfxFolder and vfxFolder:GetAttribute("Paused") then
		if action then
			action.start += dt
		end
		if rootMover then
			rootMover.VectorVelocity = Vector3.zero
		end
		return
	end
	local a = action
	if a then
		local el = os.clock() - a.start
		local len = a.track.Length > 0 and a.track.Length or 1
		-- predicted hits on the swing's own clip time: every frame of each hit window checks, like the server's 30 Hz
		-- checks over the window, so a target the root motion or a late turn brings into the blade is hit on that frame;
		-- each window hits each target once and gives the hit feel once
		if a.move and (a.move.damage or 0) > 0 then
			local tp = a.track.TimePosition
			local wins = (a :: any).windows
			if not wins then
				wins = {}
				(a :: any).windows = wins
			end
			for wi, w in a.move.hits do
				local st = wins[wi]
				if tp >= w[1] and (not st or (not st.closed and tp <= w[2] + 1 / 30)) then
					if not st then
						st = { seen = {}, felt = false, closed = false }
						wins[wi] = st
					end
					local key = moveKey[a.move]
					local hits = predictHits(a.move, key, st.seen, wi)
					if #hits > 0 then
						-- tornado loops: which of the 3 spins this is (the queue shrinks as they play)
						local part = (a.queue and key == "TornadoLoop") and math.clamp(3 - #a.queue, 0, 2) or 0
						Intent:FireServer("HitClaim", key, { wi, part, hits, root and root.CFrame.LookVector, root and root.Position })
						if not st.felt then
							st.felt = true
							hitFeel(a.move.kind == "heavy")
						end
					end
				elseif st and tp > w[2] + 1 / 30 then
					st.closed = true
				end
			end
		end
		-- windup steering: until the first hit window, turn toward the WASD direction held
		if a.move and a.move.hits[1] and a.track.TimePosition < a.move.hits[1][1] + 0.03 then
			local md = hum.MoveDirection * Vector3.new(1, 0, 1)
			if md.Magnitude > 0.1 then
				local cur = a.facing.LookVector
				local want = md.Unit
				local ang = math.acos(math.clamp(cur:Dot(want), -1, 1))
				if ang > 1e-3 then
					local k = math.min(1, STEER_RATE * dt / ang)
					local nd = (cur:Lerp(want, k) * Vector3.new(1, 0, 1))
					if nd.Magnitude < 1e-3 then -- straight behind: turn about the up axis instead
						nd = CFrame.Angles(0, math.min(ang, STEER_RATE * dt), 0):VectorToWorldSpace(cur)
					end
					a.facing = CFrame.lookAt(Vector3.zero, nd.Unit)
					faceDir(nd.Unit)
				end
			end
		end
		-- root motion from the clip (horizontal), in the facing captured at the start
		if a.lock and rootMover then
			-- the Humanoid brakes a WalkSpeed-0 body, so drive it with a horizontal-only LinearVelocity
			local v = Vector3.zero
			if os.clock() >= hitstopUntil then
				local d0 = rootAt(a.clip, math.max(0, el - dt))
				local d1 = rootAt(a.clip, el)
				v = a.facing:VectorToWorldSpace((d1 - d0) / math.max(dt, 1 / 240)) * (TRAVEL[a.name] or 1)
			end
			rootMover.VectorVelocity = Vector3.new(v.X, 0, v.Z)
			rootMover.Enabled = true
		end
		-- chained combo step at the cancel point
		if buffered and a.move and el >= a.move.cancel then
			local nextMove = buffered
			buffered = nil
			doMove(nextMove)
			local nxt = { M1_1 = "M1_2", M1_2 = "M1_3", M1_3 = "M1_4", M1_4 = "M1_1" }
			comboNext = nxt[nextMove]
			comboUntil = os.clock() + MD().Moves[nextMove].length + 0.5
		elseif a.queue and el >= len - 0.02 and #a.queue > 0 then
			local nxtClip = table.remove(a.queue, 1) :: string
			local q = a.queue
			local isEnd = #q == 0
			playAction(a.name, nxtClip, true, isEnd and MD().Moves.TornadoEnd or MD().Moves.TornadoLoop, q)
		elseif el >= len - 0.02 or (a.move and el >= a.move.cancel + 0.35 and hum.MoveDirection.Magnitude > 0.1 and not a.queue) then
			stopAction(0.2) -- finished, or the player moves away during the recovery
		end
	end
	if rootMover and not (action and action.lock) then
		rootMover.Enabled = false
	end
	-- locomotion
	if not action and not blocking then
		local st = hum:GetState()
		local inAir = st == Enum.HumanoidStateType.Freefall or st == Enum.HumanoidStateType.Jumping
		if inAir then
			airborne = true
			setLoco("JumpLoop", 1)
		else
			if airborne then
				airborne = false
				landedAt = os.clock()
				local e = track(animator, MD().Clips.JumpEnd.clip, Enum.AnimationPriority.Movement, false)
				if e then
					e:Play(0.05)
				end
			end
			local sp = (root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude
			if sp < 0.6 then
				setLoco("Idle", 1)
			elseif sp < 8 then
				setLoco("Walk", math.clamp(sp / MD().Clips.Walk.speed, 0.6, 1.8))
			elseif sp < 17 then
				setLoco("Run", math.clamp(sp / MD().Clips.Run.speed, 0.7, 1.7))
			else
				setLoco("Sprint", math.clamp(sp / MD().Clips.Sprint.speed, 0.8, 1.5))
				if os.clock() - lastRun > 0.24 and char then -- sprint streaks, wisps and a smoke kick each stride
					lastRun = os.clock()
					VFX.Run(char)
				end
			end
		end
	end
	-- the only WalkSpeed / JumpPower writer
	local t = now()
	local mult = 1
	if action and action.lock then
		mult = 0 -- root motion moves the body
	elseif blocking then
		mult = 0.45
	end
	if (char:GetAttribute("HitstunUntil") or 0) > t then
		mult = math.min(mult, 0.2)
	end
	local ws = (sprintHeld and SPRINT_SPEED or BASE_SPEED) * mult
	if ws ~= lastWalk then
		hum.WalkSpeed = ws
		lastWalk = ws
	end
	local jp = (mult < 0.95) and 0 or 50
	if jp ~= lastJump then
		hum.UseJumpPower = true
		hum.JumpPower = jp
		lastJump = jp
	end
	-- combo counter fades
	if comboCount > 0 and os.clock() - comboAt > 2 then
		comboCount = 0
		combo.Text = ""
	end
end)

-- ------------------------------------------------------------------ hit reactions (self, dummies, sparring partner)
local HIT = { F = "HitF", B = "HitB", L = "HitL", R = "HitR" }
local function npcAnimator(model: Model): Animator?
	local h = model:FindFirstChildOfClass("Humanoid")
	return h and h:FindFirstChildOfClass("Animator")
end

local function playOn(model: Model, clipKey: string, priority: Enum.AnimationPriority, fade: number?)
	local an = npcAnimator(model)
	local sd = styleData(model)
	local c = sd.Clips[clipKey] or sd.Moves[clipKey]
	if not (an and c) then
		return nil
	end
	local t = track(an, c.clip, priority, false)
	if t then
		t:Play(fade or 0.05)
	end
	return t
end

local watched: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local function watch(model: Model, isSelf: boolean)
	if watched[model] then
		return
	end
	watched[model] = true
	if not isSelf then -- NPC idle loop, played locally
		local an = npcAnimator(model)
		if an then
			local idle = track(an, styleData(model).Clips.Idle.clip, Enum.AnimationPriority.Idle, true)
			if idle then
				idle:Play(0.2)
			end
		end
	end
	model:GetAttributeChangedSignal("HitAt"):Connect(function()
		local key = HIT[model:GetAttribute("HitDir") or "F"] or "HitF"
		if isSelf then
			stopAction(0.05)
			buffered = nil
		end
		playOn(model, key, Enum.AnimationPriority.Action2, 0.04)
		local pa = predictedAt[model]
		if not (pa and os.clock() - pa < 0.5) then -- not already drawn by our own prediction
			VFX.Impact(model, model:GetAttribute("HitKind") :: string?, false)
		end
	end)
	model:GetAttributeChangedSignal("BlockHitAt"):Connect(function()
		playOn(model, "BlockHit", Enum.AnimationPriority.Action3, 0.04)
		local pa = predictedAt[model]
		if not (pa and os.clock() - pa < 0.5) then
			VFX.BlockHit(model)
		end
	end)
	model:GetAttributeChangedSignal("BuffUntil"):Connect(function()
		local untilT = model:GetAttribute("BuffUntil")
		if typeof(untilT) == "number" and untilT > now() then
			VFX.Buff(model, untilT - now())
		end
	end)
	model:GetAttributeChangedSignal("Downed"):Connect(function()
		if model:GetAttribute("Downed") then
			local s = playOn(model, "KnockStart", Enum.AnimationPriority.Action4, 0.05)
			local an = npcAnimator(model)
			if s and an then
				task.delay(math.max(0.1, MD().Clips.KnockStart.length - 0.1), function()
					if model:GetAttribute("Downed") then
						local l = track(an, MD().Clips.KnockLoop.clip, Enum.AnimationPriority.Action4, true)
						if l then
							l:Play(0.1)
						end
					end
				end)
			end
		else
			local an = npcAnimator(model)
			if an then
				for _, k in { "KnockStart", "KnockLoop" } do
					local t = track(an, styleData(model).Clips[k].clip)
					if t then
						t:Stop(0.2)
					end
				end
			end
			playOn(model, "KnockEnd", Enum.AnimationPriority.Action4, 0.1)
		end
	end)
	if model:GetAttribute("Sparring") then
		model:GetAttributeChangedSignal("AttackAt"):Connect(function()
			local mv = model:GetAttribute("AttackMove")
			local m = typeof(mv) == "string" and styleData(model).Moves[mv]
			if m then
				local t = playOn(model, mv :: string, Enum.AnimationPriority.Action, 0.06)
				if t then
					VFX.Swing(model, mv :: string, t)
				end
			end
		end)
	end
end

local arena = Workspace:WaitForChild("GreatSwordArena", 30)
if arena then
	for _, m in arena:GetChildren() do
		if m:IsA("Model") then
			task.spawn(watch, m, false)
		end
	end
	arena.ChildAdded:Connect(function(m)
		if m:IsA("Model") then
			task.wait(0.2)
			watch(m, false)
		end
	end)
end

-- ------------------------------------------------------------------ feedback from the server
Feedback.OnClientEvent:Connect(function(kind: any, target: any, amount: any, hitKind: any, blocked: any)
	if kind == "Hit" and typeof(target) == "Instance" and target:IsA("Model") then
		local troot = target:FindFirstChild("HumanoidRootPart")
		if troot and troot:IsA("BasePart") then
			popNumber(troot.Position, tostring(amount), blocked and Color3.fromRGB(150, 170, 200) or (hitKind == "heavy" and Color3.fromRGB(255, 190, 60) or Color3.fromRGB(255, 255, 255)))
		end
		comboCount += 1
		comboAt = os.clock()
		combo.Text = comboCount .. " HIT"
		combo.TextSize = 52
		task.delay(0.08, function()
			combo.TextSize = 40
		end)
		local pa = predictedAt[target]
		if not (pa and os.clock() - pa < 0.5) then -- a hit our prediction missed: give it the feel now
			hitFeel(hitKind == "heavy")
		end
	elseif kind == "Dodged" and typeof(amount) == "Vector3" then
		popNumber(amount, "DODGE", Color3.fromRGB(120, 220, 255))
	end
end)

local baseFov = Workspace.CurrentCamera and Workspace.CurrentCamera.FieldOfView or 70
local fovActive = false
RunService:BindToRenderStep("GreatSwordShake", Enum.RenderPriority.Camera.Value + 1, function()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	if os.clock() < shakeUntil then
		local m = shakeMag * (shakeUntil - os.clock()) / shakeLen
		cam.CFrame *= CFrame.new((math.random() - 0.5) * m, (math.random() - 0.5) * m, 0) * CFrame.Angles(0, 0, (math.random() - 0.5) * m * 0.03)
	end
	-- FOV punch on heavy hits: in fast, out slow
	local u = (os.clock() - fovPunchAt) / 0.3
	if u >= 0 and u < 1 then
		if not fovActive then
			baseFov = cam.FieldOfView
			fovActive = true
		end
		cam.FieldOfView = baseFov + 7 * math.sin(math.pi * math.min(1, u * 3) / 2) * (1 - u) ^ 2
	elseif fovActive then
		cam.FieldOfView = baseFov
		fovActive = false
	end
end)

-- ------------------------------------------------------------------ character lifecycle
local function onCharacter(c: Model)
	char = c
	help.Text = helpText(c:GetAttribute("CombatStyle"))
	hum = c:WaitForChild("Humanoid") :: Humanoid
	-- the camera must follow the NEW character: after a style swap (the server rebuilds the character) it stayed on
	-- the old, destroyed humanoid and no longer followed the player
	local cam = Workspace.CurrentCamera
	if cam then
		cam.CameraSubject = hum
		cam.CameraType = Enum.CameraType.Custom
	end
	root = c:WaitForChild("HumanoidRootPart") :: BasePart
	local h = hum :: Humanoid
	animator = h:FindFirstChildOfClass("Animator") or h:WaitForChild("Animator") :: Animator
	action, buffered, blocking, locoCur = nil, nil, false, nil
	lastWalk, lastJump = -1, -1
	local att = Instance.new("Attachment")
	att.Name = "RootMotionAttachment"
	att.Parent = root
	local lv = Instance.new("LinearVelocity")
	lv.Name = "RootMotion"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	lv.ForceLimitMode = Enum.ForceLimitMode.PerAxis
	lv.MaxAxesForce = Vector3.new(1e5, 0, 1e5) -- horizontal only: gravity and jumps stay physical
	lv.Enabled = false
	lv.Parent = root
	rootMover = lv
	loco = {}
	local an = animator :: Animator
	for _, k in LOCO do
		local t = track(an, MD().Clips[k].clip, k == "Idle" and Enum.AnimationPriority.Idle or Enum.AnimationPriority.Movement, true)
		if t then
			loco[k] = t
		end
	end
	-- register + load every move of this style now (same priority/loop as playAction): the first swing after a spawn
	-- or a style swap used to start late, and its hit claims landed outside the server's window (twin test: 3 refused)
	for _, m in MD().Moves do
		track(an, m.clip, Enum.AnimationPriority.Action, false)
	end
	watch(c, true)
end
player.CharacterAdded:Connect(onCharacter)
if player.Character then
	task.spawn(onCharacter, player.Character)
end

-- ------------------------------------------------------------------ cooldown HUD (live ability cooldowns)
-- A bar of ability slots at the bottom of the screen. Icons: the free "Monochrome White UI Icon Pack" (Creator Store
-- 80628714844448), white so they take the style's colour (great sword jade, twin swords purple fire / red ice).
-- Each slot reads the client's own cooldown mirror (readyAt / MD().Cooldowns, same numbers the server enforces).
local HUD_SLOTS = {
	{ key = "LMB", name = "Combo", icon = "rbxassetid://16181366859", cd = nil },
	{ key = "⇧+LMB", name = "Run atk", icon = "rbxassetid://3120468230", cd = "RunAttack" },
	{ key = "E", name = "Special", icon = "rbxassetid://15909461117", cd = "Tornado" },
	{ key = "R", name = "Launcher", icon = "rbxassetid://12338897538", cd = "Launcher" },
	{ key = "Q", name = "Dodge", icon = "rbxassetid://12334656615", cd = "Dodge" },
	{ key = "C", name = "Roll", icon = "rbxassetid://16181398272", cd = "Roll" },
	{ key = "F", name = "Block", icon = "rbxassetid://16181360172", cd = nil },
	{ key = "G", name = "Buff", icon = "rbxassetid://13060233774", cd = "Buff" },
	{ key = "T", name = "Swap", icon = "rbxassetid://11769203234", cd = nil },
}
local HUD_THEME = {
	GreatSword = { a = Color3.fromRGB(64, 236, 170), b = Color3.fromRGB(196, 251, 226), name = "GREAT SWORD" },
	TwinSword = { a = Color3.fromRGB(176, 92, 255), b = Color3.fromRGB(255, 46, 72), name = "TWIN SWORDS" },
}
local hudBar = Instance.new("Frame")
hudBar.Name = "CooldownBar"
hudBar.AnchorPoint = Vector2.new(0.5, 1)
hudBar.Position = UDim2.new(0.5, 0, 1, -14)
hudBar.Size = UDim2.fromOffset(#HUD_SLOTS * 70 + 8, 96)
hudBar.BackgroundTransparency = 1
hudBar.Parent = gui
local hudList = Instance.new("UIListLayout")
hudList.FillDirection = Enum.FillDirection.Horizontal
hudList.HorizontalAlignment = Enum.HorizontalAlignment.Center
hudList.VerticalAlignment = Enum.VerticalAlignment.Bottom
hudList.Padding = UDim.new(0, 6)
hudList.SortOrder = Enum.SortOrder.LayoutOrder -- the default sorts by Name (alphabetical slots)
hudList.Parent = hudBar
local hudScale = Instance.new("UIScale") -- phones: shrink the bar to fit the screen width
hudScale.Parent = hudBar
local styleLabel = Instance.new("TextLabel") -- outside the bar: a list layout would place it as a slot
styleLabel.AnchorPoint = Vector2.new(0.5, 1)
styleLabel.Position = UDim2.new(0.5, 0, 1, -112)
styleLabel.Size = UDim2.fromOffset(300, 18)
styleLabel.BackgroundTransparency = 1
styleLabel.Font = Enum.Font.GothamBlack
styleLabel.TextSize = 14
styleLabel.TextStrokeTransparency = 0.5
styleLabel.TextColor3 = Color3.new(1, 1, 1)
styleLabel.Parent = gui

type Slot = { def: any, frame: Frame, icon: ImageLabel, wipe: Frame, timer: TextLabel, stroke: UIStroke, grad: UIGradient,
	pips: { Frame }, wasCooling: boolean, flashAt: number }
local hudSlots: { Slot } = {}
for i, def in HUD_SLOTS do
	local f = Instance.new("Frame")
	f.Name = def.name
	f.LayoutOrder = i
	f.Size = UDim2.fromOffset(64, 64)
	f.BackgroundColor3 = Color3.fromRGB(14, 15, 22)
	f.BackgroundTransparency = 0.15
	f.ClipsDescendants = false
	f.Parent = hudBar
	Instance.new("UICorner").Parent = f
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Transparency = 0.35
	stroke.Parent = f
	local grad = Instance.new("UIGradient")
	grad.Rotation = 45
	grad.Parent = stroke
	local icon = Instance.new("ImageLabel")
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.48)
	icon.Size = UDim2.fromScale(0.62, 0.62)
	icon.BackgroundTransparency = 1
	icon.Image = def.icon
	icon.ScaleType = Enum.ScaleType.Fit
	icon.Parent = f
	local wipe = Instance.new("Frame") -- the cooldown: a dark curtain that drains downward as the ability comes back
	wipe.AnchorPoint = Vector2.new(0, 1)
	wipe.Position = UDim2.fromScale(0, 1)
	wipe.Size = UDim2.fromScale(1, 0)
	wipe.BackgroundColor3 = Color3.new(0, 0, 0)
	wipe.BackgroundTransparency = 0.35
	wipe.BorderSizePixel = 0
	wipe.ZIndex = 2
	wipe.Parent = f
	Instance.new("UICorner").Parent = wipe
	local timer = Instance.new("TextLabel")
	timer.Size = UDim2.fromScale(1, 1)
	timer.BackgroundTransparency = 1
	timer.Font = Enum.Font.GothamBlack
	timer.TextSize = 20
	timer.TextColor3 = Color3.new(1, 1, 1)
	timer.TextStrokeTransparency = 0.3
	timer.Text = ""
	timer.ZIndex = 3
	timer.Parent = f
	local key = Instance.new("TextLabel")
	key.AnchorPoint = Vector2.new(0, 0)
	key.Position = UDim2.fromOffset(-4, -6)
	key.Size = UDim2.fromOffset(#def.key > 1 and 38 or 18, 16)
	key.BackgroundColor3 = Color3.fromRGB(236, 238, 245)
	key.Font = Enum.Font.GothamBold
	key.TextSize = 11
	key.TextColor3 = Color3.fromRGB(14, 15, 22)
	key.Text = def.key
	key.ZIndex = 4
	key.Parent = f
	Instance.new("UICorner").Parent = key
	local name = Instance.new("TextLabel")
	name.AnchorPoint = Vector2.new(0.5, 0)
	name.Position = UDim2.new(0.5, 0, 1, 2)
	name.Size = UDim2.fromOffset(70, 14)
	name.BackgroundTransparency = 1
	name.Font = Enum.Font.GothamMedium
	name.TextSize = 11
	name.TextColor3 = Color3.fromRGB(220, 222, 232)
	name.TextStrokeTransparency = 0.6
	name.Text = def.name
	name.Parent = f
	local pips = {}
	if def.name == "Combo" then -- which hit of the 4-hit combo comes next
		for k = 1, 4 do
			local p = Instance.new("Frame")
			p.AnchorPoint = Vector2.new(0.5, 1)
			p.Position = UDim2.new(0.2 + 0.2 * (k - 1), 0, 1, -4)
			p.Size = UDim2.fromOffset(8, 4)
			p.BorderSizePixel = 0
			p.ZIndex = 4
			p.Parent = f
			pips[k] = p
		end
	end
	table.insert(hudSlots, { def = def, frame = f, icon = icon, wipe = wipe, timer = timer, stroke = stroke, grad = grad,
		pips = pips, wasCooling = false, flashAt = 0 })
end

local lastStyle: any = nil
RunService.RenderStepped:Connect(function()
	local vp = Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize.X or 1280
	hudScale.Scale = 1
	local k = math.clamp((vp - 24) / (#HUD_SLOTS * 70 + 8), 0.55, 1) -- phones: shrink the slots to fit the width
	if math.abs((hudBar:GetAttribute("K") or 0) - k) > 0.01 then
		hudBar:SetAttribute("K", k)
		hudBar.Size = UDim2.fromOffset(#HUD_SLOTS * 70 * k + 8, 96 * k)
		hudList.Padding = UDim.new(0, 6 * k)
	end
	local style = (char and char:GetAttribute("CombatStyle")) or "GreatSword"
	local th = HUD_THEME[style] or HUD_THEME.GreatSword
	if style ~= lastStyle then
		lastStyle = style
		styleLabel.Text = th.name
		help.Text = helpText(style)
		for i, s in hudSlots do
			-- twin swords: alternate the two elements along the bar; great sword: jade
			local c = if style == "TwinSword" then (if i % 2 == 1 then th.a else th.b) else th.a
			s.icon.ImageColor3 = c
			s.grad.Color = ColorSequence.new(th.a, th.b)
			s.frame:SetAttribute("Tint", c)
		end
	end
	local now = os.clock()
	local cds = MD().Cooldowns
	local noCd = RunService:IsStudio() and Workspace:GetAttribute("GSTestNoCooldown")
	for _, s in hudSlots do
		local d = s.def
		local left, total = 0, 1
		if d.cd and not noCd then
			left = math.max(0, (readyAt[d.cd] or 0) - now)
			total = (cds[d.cd] or 1) + 0.12
		elseif d.name == "Swap" then
			left = math.max(0, 1.6 - (now - lastSwap))
			total = 1.6
		end
		local cooling = left > 0.03
		s.wipe.Size = UDim2.fromScale(1, if cooling then math.clamp(left / total, 0, 1) else 0)
		s.timer.Text = if cooling then (if left >= 10 then string.format("%d", math.ceil(left)) else string.format("%.1f", left)) else ""
		s.icon.ImageTransparency = if cooling then 0.45 else 0
		if s.wasCooling and not cooling then
			s.flashAt = now -- just came back: flash the border
		end
		s.wasCooling = cooling
		local flash = math.clamp(1 - (now - s.flashAt) / 0.35, 0, 1)
		local active = (d.name == "Block" and blocking)
			or (d.name == "Buff" and char ~= nil and (char:GetAttribute("BuffUntil") or 0) > Workspace:GetServerTimeNow())
		s.stroke.Thickness = 2 + 2 * flash + (if active then 1.5 else 0)
		s.stroke.Transparency = if active or flash > 0 then 0 else (if cooling then 0.7 else 0.35)
		local k = hudBar:GetAttribute("K") or 1
		s.frame.Size = UDim2.fromOffset((64 + 6 * flash) * k, (64 + 6 * flash) * k)
		if d.name == "Buff" and active and not cooling then -- the buff's own time left, shown while it runs
			local rem = (char :: Model):GetAttribute("BuffUntil") - Workspace:GetServerTimeNow()
			s.timer.Text = string.format("%.0f", math.max(0, rem))
		end
		if #s.pips > 0 then
			local nextHit = tonumber(string.sub(comboNext, 4)) or 1
			if os.clock() > comboUntil then
				nextHit = 1
			end
			for k, p in s.pips do
				p.BackgroundColor3 = if k < nextHit then (s.frame:GetAttribute("Tint") :: Color3? or th.a) else Color3.fromRGB(70, 72, 84)
			end
		end
	end
end)

-- ------------------------------------------------------------------ Studio-only test hook (automated ability tests)
-- PlayerScripts.GSTestHook:Invoke(cmd, ...) drives the same functions as the keys. Never created in live servers.
if RunService:IsStudio() then
	local hook = Instance.new("BindableFunction")
	hook.Name = "GSTestHook"
	hook.OnInvoke = function(cmd: string, arg: any): any
		if cmd == "attack" then
			attack()
		elseif cmd == "launcher" then
			if canAct() and not action and not blocking then
				doMove("Launcher")
			end
		elseif cmd == "tornado" then
			tornado()
		elseif cmd == "dodge" then
			evade("Dodge", arg)
		elseif cmd == "roll" then
			evade("Roll", arg)
		elseif cmd == "block" then
			setBlock(arg == true)
		elseif cmd == "buff" then
			buff()
		elseif cmd == "sprint" then
			sprintHeld = arg == true
		elseif cmd == "style" then
			Intent:FireServer("Style", arg)
		end
		local a = action
		return {
			action = a and a.name or nil,
			t = a and a.track.TimePosition or nil,
			blocking = blocking,
			autoRotate = hum and hum.AutoRotate,
			walkSpeed = hum and hum.WalkSpeed,
			loco = locoCur,
			mover = rootMover and rootMover.Enabled,
			predicted = predictedCount,
			combo = comboNext,
		}
	end
	hook.Parent = player:WaitForChild("PlayerScripts")
end
