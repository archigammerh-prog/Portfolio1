--!strict
--[[
	MovementVFX (client): idle / walk / jog / sprint effects for every character near the camera.
	State = horizontal speed vs VFX.Movement.<State>.MaxSpeed. Values blend smoothly between states.
	Each character gets ONE persistent rig (no per-step instances); afterimage ghosts are pooled.
	Nothing is networked: every client computes it from the characters' own movement.
]]
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local VFX = script.Parent
local T = require(VFX:WaitForChild("Textures"))
local VFXService = require(VFX:WaitForChild("VFXService"))
local ns, cs, nr = VFXService.ns, VFXService.cs, VFXService.nr
local C = T.Colors

local STATES = {}
for _, n in { "Idle", "Walk", "Jog", "Sprint" } do
	table.insert(STATES, require(VFX:WaitForChild("Movement"):WaitForChild(n) :: ModuleScript))
end

local MovementVFX = {}
local rigs: { [Model]: any } = {}
local CULL = 150          -- studs from the camera
local GHOST_CULL = 60

local function emitter(props: { [string]: any }): ParticleEmitter
	local pe = Instance.new("ParticleEmitter")
	pe.Enabled = true
	pe.Rate = 0
	pe.LightEmission = 1
	pe.LightInfluence = 0
	for k, v in props do (pe :: any)[k] = v end
	return pe
end

local function trailOn(part: BasePart, span: number): Trail
	local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
	a0.Name, a1.Name = "MoveTrail0", "MoveTrail1"
	a0.Position, a1.Position = Vector3.new(0, span, 0), Vector3.new(0, -span, 0)
	a0.Parent, a1.Parent = part, part
	local t = Instance.new("Trail")
	t.Name = "MoveTrail"
	t.Attachment0, t.Attachment1 = a0, a1
	t.LightEmission = 1
	t.LightInfluence = 0
	t.FaceCamera = false
	t.MinLength = 0.05
	t.Brightness = 2
	t.Color = cs({ { 0, C.white }, { 0.35, C.cyan }, { 1, C.deep } })
	t.Enabled = false
	t.Parent = a0
	return t
end

local function build(char: Model)
	local root = VFXService.RootOf(char)
	if not root then return nil end
	local feet = Instance.new("Attachment"); feet.Name = "MoveFeet"; feet.Position = Vector3.new(0, -2.7, 0); feet.Parent = root
	local body = Instance.new("Attachment"); body.Name = "MoveBody"; body.Parent = root
	local rig: any = { char = char, root = root, feet = feet, body = body, state = STATES[1], rates = {}, ghosts = {}, gi = 1,
		nextAura = 0, nextPulse = 0, nextGhost = 0, hidden = false }

	rig.aura = emitter({ Name = "Aura", Texture = T.Seer.idle_aura.Loop, FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4,
		FlipbookMode = Enum.ParticleFlipbookMode.Loop, FlipbookFramerate = NumberRange.new(15), Lifetime = NumberRange.new(6),
		Size = ns(6.5), ZOffset = 2.5, Brightness = 1.3, Speed = nr(0), Enabled = false, LockedToPart = true })
	rig.aura.Parent = feet
	rig.feetMotes = emitter({ Name = "FeetMotes", Texture = T.KB.dot, Lifetime = nr({ 0.4, 0.8 }), Size = ns({ { 0, 0.45 }, { 1, 0 } }),
		Color = cs(C.core), Speed = nr({ 1, 3 }), SpreadAngle = Vector2.new(70, 70), Acceleration = Vector3.new(0, 2, 0), Brightness = 2.2, ZOffset = 1 })
	rig.feetMotes.Parent = feet
	rig.motes = emitter({ Name = "Motes", Texture = T.Glow, Lifetime = nr({ 1, 1.8 }), Size = ns({ { 0, 0 }, { 0.3, 0.35 }, { 1, 0 } }),
		Color = cs(C.body), Speed = nr({ 0.5, 1.5 }), SpreadAngle = Vector2.new(180, 180), Acceleration = Vector3.new(0, 1.2, 0), Brightness = 2, ZOffset = 1.5 })
	rig.motes.Parent = body
	rig.streaks = emitter({ Name = "Streaks", Texture = T.Seer.sprint_trail.A, FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4,
		FlipbookMode = Enum.ParticleFlipbookMode.OneShot, Lifetime = nr(0.35), Size = ns(6.5), Transparency = ns(0.25), Brightness = 1.6, ZOffset = 1 })
	rig.streaks.Parent = body
	rig.sparks = emitter({ Name = "Sparks", Texture = T.Elec.sparks_dir, FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4,
		FlipbookMode = Enum.ParticleFlipbookMode.OneShot, Lifetime = nr(0.45), Size = ns(4), Brightness = 1.6, ZOffset = 1.2 })
	rig.sparks.Parent = feet
	rig.pulseA = emitter({ Name = "PulseA", Texture = T.Seer.burst_rings.A, FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4,
		FlipbookMode = Enum.ParticleFlipbookMode.OneShot, Lifetime = nr(0.3), Size = ns(5), Transparency = ns(0.55), Enabled = false,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular, EmissionDirection = Enum.NormalId.Top, Speed = nr(0.001), ZOffset = 1 })
	rig.pulseA.Parent = feet
	rig.pulseB = rig.pulseA:Clone(); rig.pulseB.Name = "PulseB"; rig.pulseB.Texture = T.Seer.burst_rings.B; rig.pulseB.Parent = feet

	local legs, arms = {}, {}
	for _, n in { "RightLeg", "LeftLeg" } do
		local p = VFXService.Limb(char, n); if p then table.insert(legs, trailOn(p, 0.9)) end
	end
	for _, n in { "RightArm", "LeftArm" } do
		local p = VFXService.Limb(char, n); if p then table.insert(arms, trailOn(p, 0.8)) end
	end
	rig.legs, rig.arms = legs, arms
	for _, k in { "motes", "feetMotes", "streaks", "sparks" } do rig.rates[k] = 0 end
	rigs[char] = rig
	return rig
end

local function setTrails(list: { Trail }, cfg: any?)
	for _, t in list do
		if cfg then
			if not t.Enabled then t:Clear() end
			t.Enabled = true
			t.Lifetime = cfg.Life
			t.Transparency = ns({ { 0, cfg.Transp }, { 0.6, math.min(1, cfg.Transp + 0.35) }, { 1, 1 } })
			t.WidthScale = ns({ { 0, cfg.Width }, { 1, 0 } })
		else
			t.Enabled = false
		end
	end
end

-- afterimage ghosts: copies of the character's visible parts, pooled
local function ghostPool(rig: any): { Model }
	if #rig.ghosts > 0 then return rig.ghosts end
	for _ = 1, 6 do
		local g = Instance.new("Model"); g.Name = "Afterimage"
		for _, p in rig.char:GetDescendants() do
			if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" and p.Transparency < 1 then
				local ok, c = pcall(function() return p:Clone() end)
				if ok and c then
					for _, ch in c:GetChildren() do if not ch:IsA("DataModelMesh") then ch:Destroy() end end
					c.Anchored = true; c.CanCollide = false; c.CanQuery = false; c.CanTouch = false; c.CastShadow = false
					c.Material = Enum.Material.Neon; c.Color = C.body; c.Transparency = 1
					if c:IsA("MeshPart") then c.TextureID = "" end
					c:SetAttribute("Src", p:GetFullName())
					c.Parent = g
					local link = Instance.new("ObjectValue"); link.Name = "Src"; link.Value = p; link.Parent = c
				end
			end
		end
		table.insert(rig.ghosts, g)
	end
	return rig.ghosts
end
local function dropGhost(rig: any, cfg: any)
	local pool = ghostPool(rig)
	local g = pool[rig.gi]; rig.gi = rig.gi % #pool + 1
	g.Parent = Workspace:FindFirstChild("VFXRuntime") or Workspace
	for _, c in g:GetChildren() do
		-- fwjelaa-ignore: findfirstchild-chain (nil-checked on the next line: link and link.Value)
		local link = c:FindFirstChild("Src") :: ObjectValue?
		local src = link and link.Value :: BasePart?
		if c:IsA("BasePart") and src then
			c.CFrame = src.CFrame
			c.Transparency = cfg.Transp
			TweenService:Create(c, TweenInfo.new(cfg.Life, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Transparency = 1 }):Play()
		end
	end
end

local function pickState(speed: number)
	for _, s in STATES do
		if speed < s.MaxSpeed then return s end
	end
	return STATES[#STATES]
end

local function step(rig: any, dt: number, now: number, camPos: Vector3)
	local root = rig.root :: BasePart
	local dist = (root.Position - camPos).Magnitude
	if dist > CULL then
		if not rig.hidden then
			rig.hidden = true
			for _, k in { "motes", "feetMotes", "streaks", "sparks" } do rig[k].Rate = 0 end
			setTrails(rig.legs, nil); setTrails(rig.arms, nil)
		end
		return
	end
	rig.hidden = false
	local v = root.AssemblyLinearVelocity
	local speed = Vector3.new(v.X, 0, v.Z).Magnitude
	local s = pickState(speed)
	rig.state = s
	-- smooth rate blending (no popping between states)
	local k = math.min(1, dt * 6)
	local targets = { motes = s.Motes, feetMotes = s.FeetMotes, streaks = s.Streaks, sparks = s.Sparks }
	for name, target in targets do
		rig.rates[name] += (target - rig.rates[name]) * k
		rig[name].Rate = rig.rates[name] < 0.2 and 0 or rig.rates[name]
	end
	setTrails(rig.legs, s.LegTrail)
	setTrails(rig.arms, s.ArmTrail)
	-- aura: one looping particle, re-emitted with a cross-fade; transparency follows the state
	local tr = s.AuraTransp
	rig.aura.Transparency = ns({ { 0, 1 }, { 0.1, tr }, { 0.9, tr }, { 1, 1 } })
	rig.aura.Size = ns(s.AuraSize)
	if now >= rig.nextAura then rig.aura:Emit(1); rig.nextAura = now + 5.2 end
	-- soft pulse
	if s.PulseEvery and now >= rig.nextPulse then
		rig.pulseA:Emit(1)
		task.delay(0.3, function() rig.pulseB:Emit(1) end)
		rig.nextPulse = now + s.PulseEvery
	elseif not s.PulseEvery then
		rig.nextPulse = now + 1
	end
	-- afterimages
	if s.Afterimage and dist < GHOST_CULL and now >= rig.nextGhost then
		dropGhost(rig, s.Afterimage)
		rig.nextGhost = now + s.Afterimage.Every
	end
end

function MovementVFX.Attach(char: Model)
	if rigs[char] then return end
	task.spawn(function()
		local root = char:WaitForChild("HumanoidRootPart", 10)
		if not root then return end
		task.wait(0.2) -- let the limbs load
		if char.Parent then build(char) end
	end)
	char.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			local rig = rigs[char]
			if rig then for _, g in rig.ghosts do g:Destroy() end end
			rigs[char] = nil
		end
	end)
end

function MovementVFX.StateOf(char: Model): string?
	local rig = rigs[char]
	return rig and rig.state.Name
end

local last = os.clock()
RunService.RenderStepped:Connect(function()
	local now = os.clock()
	local dt = now - last
	last = now
	local cam = Workspace.CurrentCamera
	if not cam then return end
	for char, rig in rigs do
		if char.Parent and rig.root.Parent then step(rig, dt, now, cam.CFrame.Position) end
	end
end)

return MovementVFX
