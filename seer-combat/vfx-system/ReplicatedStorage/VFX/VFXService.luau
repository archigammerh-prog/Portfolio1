--!strict
--[[
	VFXService (client only): builds, pools, plays and cleans up data-driven VFX.

	A spec (ModuleScript under VFX.Melee / VFX.Skills) is:
	  { Name, Duration, Layers = { Layer }, Events = { Event } }
	Layer   = { Name, Anchor, Offset: CFrame?, PerTarget: boolean?, Shell: number?, Emitters = { Emitter } }
	Emitter = texture: Seer = "<flipbook>" (A/B pair, or Loop = true) | Elec = "<key>" | KB = "<key>" | Glow = true
	          look:    Size, Transp, Color, LE, Bright, Z, Orient ("cam"|"par"|"perp"|"up"), Rot, RotSpeed, Squash
	          motion:  Dir, Speed, Spread, Drag, Accel, Locked
	          timing:  At (s), Life, Count | Rate + From/To (stream window) | Repeat = { Every, Until }
	Event   = { At, Do = "Highlight"|"Recoil"|"Light"|"Trail"|"Beam"|"Orbit", ... }  (see the handlers below)
	Anchors = Root, Head, RightHand, LeftHand, RightLeg, LeftLeg, RightArm, LeftArm (on the caster),
	          Ground (floor under the caster, static), World (caster position at cast, static),
	          Target / TargetGround (on each target when PerTarget = true, else on the first target).

	Pieces are pooled per spec (never cloned and destroyed per cast). Other players' casts play "lite"
	(events marked Lite = false, e.g. lights, are skipped; particle counts are halved past 120 studs).
]]
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local VFX = script.Parent
local T = require(VFX:WaitForChild("Textures"))

local VFXService = {}
VFXService.Detail = 1
local POOL_MAX = 4
local MAX_TARGETS = 6

-- runtime folder for world pieces
local runtime = Workspace:FindFirstChild("VFXRuntime") or Instance.new("Folder")
runtime.Name = "VFXRuntime"
runtime.Parent = Workspace

-------------------------------------------------------------------------------- sequences
local function ns(v: any): NumberSequence
	if typeof(v) == "number" then return NumberSequence.new(v) end
	local k = {}
	for i, p in v do
		local t = p[1]
		if i == 1 then t = 0 elseif i == #v then t = 1 end
		table.insert(k, NumberSequenceKeypoint.new(t, p[2], p[3] or 0))
	end
	return NumberSequence.new(k)
end
local function cs(v: any): ColorSequence
	if typeof(v) == "Color3" then return ColorSequence.new(v) end
	local k = {}
	for i, p in v do
		local t = p[1]
		if i == 1 then t = 0 elseif i == #v then t = 1 end
		table.insert(k, ColorSequenceKeypoint.new(t, p[2]))
	end
	return ColorSequence.new(k)
end
local function nr(v: any): NumberRange
	if typeof(v) == "number" then return NumberRange.new(v) end
	return NumberRange.new(v[1], v[2])
end
VFXService.ns, VFXService.cs, VFXService.nr = ns, cs, nr

local ORIENT = {
	cam = Enum.ParticleOrientation.FacingCamera, up = Enum.ParticleOrientation.FacingCameraWorldUp,
	par = Enum.ParticleOrientation.VelocityParallel, perp = Enum.ParticleOrientation.VelocityPerpendicular,
}
local GRID = { ["2x2"] = Enum.ParticleFlipbookLayout.Grid2x2, ["4x4"] = Enum.ParticleFlipbookLayout.Grid4x4, ["8x8"] = Enum.ParticleFlipbookLayout.Grid8x8 }

-------------------------------------------------------------------------------- emitters
local function makeEmitter(e: any, texture: string, grid: string?, life: any, at: number, name: string, mode: string?): ParticleEmitter
	local pe = Instance.new("ParticleEmitter")
	pe.Name = name
	pe.Texture = texture
	pe.Enabled = false
	pe.Rate = e.Rate or 0
	pe.Lifetime = nr(life or 0.5)
	pe.Size = ns(e.Size or 2)
	pe.Transparency = ns(e.Transp or 0)
	pe.Color = cs(e.Color or T.Colors.white)
	pe.LightEmission = e.LE or 1
	pe.LightInfluence = 0
	pe.Brightness = e.Bright or 1.4
	pe.Orientation = ORIENT[e.Orient or "cam"]
	pe.EmissionDirection = Enum.NormalId[e.Dir or "Top"]
	pe.Speed = nr(e.Speed or ((e.Orient == "perp") and 0.001 or 0))
	local sp = e.Spread or { 0, 0 }
	pe.SpreadAngle = Vector2.new(sp[1], sp[2])
	pe.Drag = e.Drag or 0
	pe.Acceleration = e.Accel or Vector3.zero
	pe.Rotation = nr(e.Rot or 0)
	pe.RotSpeed = nr(e.RotSpeed or 0)
	pe.Squash = ns(e.Squash or 0)
	pe.ZOffset = e.Z or 0
	pe.LockedToPart = e.Locked == true
	if grid then
		pe.FlipbookLayout = GRID[grid]
		if mode == "Loop" then
			pe.FlipbookMode = Enum.ParticleFlipbookMode.Loop
			pe.FlipbookFramerate = NumberRange.new(e.Fps or 15)
		else
			pe.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
		end
	end
	pe:SetAttribute("At", at)
	pe:SetAttribute("Count", e.Count or 1)
	if e.Marker then pe:SetAttribute("Marker", e.Marker) end
	if e.Rate then
		pe:SetAttribute("From", e.From or at)
		pe:SetAttribute("To", e.To or (at + 1))
	end
	if e.Repeat then
		pe:SetAttribute("Every", e.Repeat.Every)
		pe:SetAttribute("Until", e.Repeat.Until)
	end
	return pe
end

-- one emitter spec -> 1 or 2 ParticleEmitters (Seer flipbooks are A/B halves played back to back)
local function buildEmitters(e: any, parent: Instance, idx: number)
	local at = e.At or 0
	local name = e.Name or ("E" .. idx)
	if e.Seer then
		local t = T.Seer[e.Seer]
		assert(t, "unknown Seer flipbook " .. tostring(e.Seer))
		if e.Loop then
			makeEmitter(e, t.Loop, "4x4", e.Life or 4, at, name, "Loop").Parent = parent
		else
			local life = e.Life or 0.8
			makeEmitter(e, t.A, "4x4", life / 2, at, name .. "_A").Parent = parent
			if t.B then
				local b = makeEmitter(e, t.B, "4x4", life / 2, at + life / 2, name .. "_B")
				if e.Repeat then b:SetAttribute("RepeatOffset", life / 2) end
				b.Parent = parent
			end
		end
	elseif e.Elec then
		local tex = T.Elec[e.Elec]
		assert(tex, "unknown electric flipbook " .. tostring(e.Elec))
		makeEmitter(e, tex, "4x4", e.Life or 0.5, at, name).Parent = parent
	elseif e.KB then
		local tex = T.KB[e.KB]
		assert(tex, "unknown KitsBlox texture " .. tostring(e.KB))
		makeEmitter(e, tex, e.Grid, e.Life or 0.5, at, name).Parent = parent
	else
		makeEmitter(e, T.Glow, nil, e.Life or 0.3, at, name).Parent = parent
	end
end

-------------------------------------------------------------------------------- rigs and pools
type Layer = { def: any, insts: { Instance } }
type Rig = { spec: any, layers: { Layer }, world: BasePart, ground: BasePart, extras: { [string]: any }, busy: boolean }
local pools: { [any]: { Rig } } = {}

local function newWorldPart(name: string): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.Transparency = 1
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	return p
end

local meshFolder = VFX:WaitForChild("Meshes")
local MATERIAL = { ForceField = Enum.Material.ForceField, Neon = Enum.Material.Neon, Glass = Enum.Material.Glass, Smooth = Enum.Material.SmoothPlastic }
local function meshTemplate(name: string): MeshPart
	local t = meshFolder:FindFirstChild(name, true)
	assert(t and t:IsA("MeshPart"), "VFX mesh not found: " .. name)
	return t :: MeshPart
end

local function buildLayerInstance(def: any): Instance
	local inst: Instance
	if def.Mesh then
		local m = meshTemplate(def.Mesh):Clone()
		m.Name = def.Name
		m.Anchored = true; m.CanCollide = false; m.CanQuery = false; m.CanTouch = false; m.CastShadow = false; m.Massless = true
		m.Material = MATERIAL[def.Material or "ForceField"]
		m.TextureID = (def.Texture and T.Mesh[def.Texture]) or ""
		m.Color = def.Color or T.Colors.cyan
		m.Transparency = 1
		m:SetAttribute("BaseSize", m.Size)
		return m
	end
	if def.Shell then
		-- emitters on a sphere part: particles spawn on its surface and travel inward (gathering energy)
		local p = newWorldPart(def.Name .. "_Shell")
		p.Shape = Enum.PartType.Ball
		p.Size = Vector3.one * def.Shell * 2
		inst = p
	else
		local a = Instance.new("Attachment")
		a.Name = def.Name
		inst = a
	end
	for i, e in def.Emitters or {} do
		buildEmitters(e, inst, i)
	end
	if def.Shell then
		for _, pe in inst:GetChildren() do
			if pe:IsA("ParticleEmitter") then
				pe.Shape = Enum.ParticleEmitterShape.Sphere
				pe.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
				pe.ShapeInOut = Enum.ParticleEmitterShapeInOut.Inward
			end
		end
	end
	return inst
end

local function newRig(spec: any): Rig
	local rig: Rig = { spec = spec, layers = {}, world = newWorldPart("VFXWorld"), ground = newWorldPart("VFXGround"), extras = {}, busy = false }
	for _, def in spec.Layers or {} do
		local layer: Layer = { def = def, insts = {} }
		local copies = def.PerTarget and MAX_TARGETS or 1
		for _ = 1, copies do
			table.insert(layer.insts, buildLayerInstance(def))
		end
		table.insert(rig.layers, layer)
	end
	return rig
end

local function acquire(spec: any): Rig
	local pool = pools[spec]
	if not pool then pool = {}; pools[spec] = pool end
	for _, rig in pool do
		if not rig.busy then rig.busy = true; return rig end
	end
	local rig = newRig(spec)
	rig.busy = true
	if #pool < POOL_MAX then table.insert(pool, rig) end
	return rig
end

-------------------------------------------------------------------------------- anchors
local R6 = { RightHand = { "Right Arm", CFrame.new(0, -1, 0) }, LeftHand = { "Left Arm", CFrame.new(0, -1, 0) },
	RightArm = { "Right Arm", CFrame.identity }, LeftArm = { "Left Arm", CFrame.identity },
	RightLeg = { "Right Leg", CFrame.identity }, LeftLeg = { "Left Leg", CFrame.identity },
	RightFoot = { "Right Leg", CFrame.new(0, -1, 0) }, LeftFoot = { "Left Leg", CFrame.new(0, -1, 0) } }
local R15 = { RightHand = { "RightHand", CFrame.identity }, LeftHand = { "LeftHand", CFrame.identity },
	RightArm = { "RightLowerArm", CFrame.identity }, LeftArm = { "LeftLowerArm", CFrame.identity },
	RightLeg = { "RightLowerLeg", CFrame.identity }, LeftLeg = { "LeftLowerLeg", CFrame.identity },
	RightFoot = { "RightFoot", CFrame.identity }, LeftFoot = { "LeftFoot", CFrame.identity } }

function VFXService.RootOf(model: Model?): BasePart?
	if not model then return nil end
	local r = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart or model:FindFirstChild("Torso") or model:FindFirstChildWhichIsA("BasePart")
	return r :: BasePart?
end

local function limb(char: Model, name: string): (BasePart?, CFrame)
	if name == "Root" then return VFXService.RootOf(char), CFrame.identity end
	if name == "Cane" or name == "CaneTip" then
		-- fwjelaa-ignore: findfirstchild-chain (checked on the next line)
		local cane = char:FindFirstChild("Cane", true) :: BasePart?
		if cane then return cane, name == "CaneTip" and CFrame.new(0, -2.1, 0) or CFrame.identity end
		return limb(char, "RightHand")
	end
	-- fwjelaa-ignore: findfirstchild-chain (nil-able result returned; every caller checks it)
	if name == "Head" then return char:FindFirstChild("Head") :: BasePart?, CFrame.identity end
	local map = char:FindFirstChild("UpperTorso") and R15 or R6
	local m = map[name]
	if m then
		-- fwjelaa-ignore: findfirstchild-chain (checked on the next line)
		local p = char:FindFirstChild(m[1]) :: BasePart?
		if p then return p, m[2] end
	end
	return VFXService.RootOf(char), CFrame.identity
end
VFXService.Limb = limb

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
local function groundUnder(cf: CFrame, ignore: { Instance }): CFrame
	rayParams.FilterDescendantsInstances = ignore
	local hit = Workspace:Raycast(cf.Position + Vector3.new(0, 1, 0), Vector3.new(0, -12, 0), rayParams)
	local y = hit and hit.Position.Y or (cf.Position.Y - 3)
	local look = cf.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude < 1e-3 then look = Vector3.new(0, 0, -1) end
	return CFrame.lookAt(Vector3.new(cf.Position.X, y + 0.05, cf.Position.Z), Vector3.new(cf.Position.X, y + 0.05, cf.Position.Z) + look.Unit)
end
VFXService.GroundUnder = groundUnder

-------------------------------------------------------------------------------- event handlers
local Handlers: { [string]: (ev: any, ctx: any, rig: Rig) -> () } = {}

-- Highlight: { On = "Target"|"Targets"|"Caster", Fill, Outline, FillT, OutT, In, Hold, Out, Through }
local function highlight(model: Model, ev: any)
	-- fwjelaa-ignore: findfirstchild-chain (checked right below)
	local h = model:FindFirstChild("VFXHighlight") :: Highlight?
	if not h then
		local nh = Instance.new("Highlight")
		nh.Name = "VFXHighlight"
		nh.FillTransparency = 1
		nh.OutlineTransparency = 1
		nh.Parent = model
		h = nh
	end
	local hl = h :: Highlight
	hl.Adornee = model
	hl.FillColor = ev.Fill or T.Colors.cyan
	hl.OutlineColor = ev.Outline or T.Colors.white
	hl.DepthMode = ev.Through and Enum.HighlightDepthMode.AlwaysOnTop or Enum.HighlightDepthMode.Occluded
	local token = (hl:GetAttribute("Token") or 0) + 1
	hl:SetAttribute("Token", token)
	TweenService:Create(hl, TweenInfo.new(ev.In or 0.05), { FillTransparency = ev.FillT or 0.35, OutlineTransparency = ev.OutT or 0 }):Play()
	task.delay((ev.In or 0.05) + (ev.Hold or 0.08), function()
		if hl:GetAttribute("Token") ~= token then return end
		TweenService:Create(hl, TweenInfo.new(ev.Out or 0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { FillTransparency = 1, OutlineTransparency = 1 }):Play()
	end)
end
local function targetsFor(ev: any, ctx: any): { Model }
	if ev.On == "Caster" then return { ctx.Caster } end
	if ev.On == "Targets" then return ctx.Targets or {} end
	return ctx.Targets and ctx.Targets[1] and { ctx.Targets[1] } or {}
end
Handlers.Highlight = function(ev, ctx)
	for _, m in targetsFor(ev, ctx) do highlight(m, ev) end
end

-- Recoil: visual knockback for anchored targets (dummies). Real characters are moved by the server.
Handlers.Recoil = function(ev, ctx)
	local from = ctx.Root.Position
	for _, m in targetsFor(ev, ctx) do
		local root = VFXService.RootOf(m)
		if root and root.Anchored and not m:GetAttribute("Recoiling") then
			m:SetAttribute("Recoiling", true)
			local base = m:GetPivot()
			local dir = (root.Position - from) * Vector3.new(1, 0, 1)
			dir = dir.Magnitude > 1e-3 and dir.Unit or Vector3.new(0, 0, -1)
			local axis = dir:Cross(Vector3.yAxis)
			local v = Instance.new("NumberValue")
			v.Changed:Connect(function(x)
				m:PivotTo(CFrame.new(dir * (ev.Distance or 1.5) * x) * base * CFrame.fromAxisAngle(base:VectorToObjectSpace(axis), -0.25 * x))
			end)
			local out = TweenService:Create(v, TweenInfo.new(0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = 1 })
			out.Completed:Connect(function()
				local back = TweenService:Create(v, TweenInfo.new(0.32, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Value = 0 })
				back.Completed:Connect(function()
					m:PivotTo(base); v:Destroy(); m:SetAttribute("Recoiling", nil)
				end)
				back:Play()
			end)
			out:Play()
		end
	end
end

-- Light: { Anchor, Offset, Color, Brightness, Range, Time }   (skipped in lite mode)
Handlers.Light = function(ev, ctx, rig)
	local key = "Light_" .. (ev.Anchor or "Root")
	local att = rig.extras[key] :: Attachment?
	if not att then
		local a = Instance.new("Attachment"); a.Name = key
		local l = Instance.new("PointLight"); l.Shadows = false; l.Brightness = 0; l.Parent = a
		rig.extras[key] = a; att = a
	end
	local a = att :: Attachment
	local part, off = limb(ctx.Caster, ev.Anchor or "Root")
	if not part then return end
	a.Parent = part
	a.CFrame = off * (ev.Offset or CFrame.identity)
	local l = a:FindFirstChildOfClass("PointLight")
	if not l then return end
	l.Color = ev.Color or T.Colors.cyan
	l.Range = ev.Range or 10
	l.Brightness = ev.Brightness or 3
	TweenService:Create(l, TweenInfo.new(ev.Time or 0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0 }):Play()
end

-- Trail on a limb: { Anchor, Time, Color?, Life?, Width?, Transp?, Span? }
Handlers.Trail = function(ev, ctx, rig)
	local key = "Trail_" .. ev.Anchor
	local tr = rig.extras[key]
	if not tr then
		local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
		local t = Instance.new("Trail")
		t.Attachment0, t.Attachment1 = a0, a1
		t.LightEmission = 1; t.LightInfluence = 0; t.FaceCamera = false; t.MinLength = 0.05; t.Enabled = false
		t.Parent = a0
		tr = { a0 = a0, a1 = a1, trail = t }
		rig.extras[key] = tr
	end
	local part = limb(ctx.Caster, ev.Anchor)
	if not part then return end
	local span = ev.Span or 1
	tr.a0.Parent, tr.a1.Parent = part, part
	tr.a0.Position, tr.a1.Position = Vector3.new(0, span, 0), Vector3.new(0, -span, 0)
	local t = tr.trail :: Trail
	t.Color = cs(ev.Color or { { 0, T.Colors.white }, { 0.4, T.Colors.cyan }, { 1, T.Colors.deep } })
	t.Transparency = ns(ev.Transp or { { 0, 0 }, { 0.6, 0.4 }, { 1, 1 } })
	t.WidthScale = ns(ev.Width or { { 0, 1 }, { 1, 0.1 } })
	t.Lifetime = ev.Life or 0.25
	t.Brightness = ev.Bright or 2
	t:Clear()
	t.Enabled = true
	task.delay(ev.Time or 0.3, function() t.Enabled = false end)
end

-- Beam from the caster to the target: { From, FromOffset, ToOffset, Preset = "Chain"|"Lightning", Grow, Hold, Fade, Width, Dissolve }
local BEAMS = {
	-- soft = transparency used before the texture has streamed in (an untextured Beam draws a solid bar)
	Chain = { tex = T.Beam.chain, len = 9, speed = 0, width = 1.1, bright = 2.2, color = T.Colors.cyan, curve = 1.2, soft = 0.55 },
	Lightning = { tex = T.Beam.lightning, len = 7, speed = 3, width = 1.2, bright = 2.4, color = T.Colors.core, curve = -0.8, soft = 0.8 },
}
Handlers.Beam = function(ev, ctx, rig)
	local target = ctx.Targets and ctx.Targets[1]
	local troot = target and VFXService.RootOf(target)
	if not troot then return end
	local preset = BEAMS[ev.Preset or "Chain"]
	local key = "Beam_" .. (ev.Preset or "Chain")
	local b = rig.extras[key]
	if not b then
		local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
		local beam = Instance.new("Beam")
		beam.Attachment0, beam.Attachment1 = a0, a1
		beam.Texture = preset.tex; beam.TextureMode = Enum.TextureMode.Wrap; beam.TextureLength = preset.len
		beam.TextureSpeed = preset.speed; beam.LightEmission = 1; beam.LightInfluence = 0; beam.FaceCamera = true
		beam.Segments = 20; beam.Brightness = preset.bright; beam.Color = ColorSequence.new(preset.color)
		beam.Enabled = false; beam.Parent = a0
		local motes = Instance.new("Attachment"); motes.Name = "Dissolve"
		local pe = makeEmitter({ Size = { { 0, 0.6 }, { 1, 0 } }, Color = T.Colors.core, Speed = { 1, 4 }, Spread = { 180, 180 }, Drag = 2, Bright = 2.5 },
			T.KB.dot, nil, { 0.4, 0.9 }, 0, "Motes")
		pe.Parent = motes
		b = { a0 = a0, a1 = a1, beam = beam, motes = motes }
		rig.extras[key] = b
	end
	local fromPart, fromOff = limb(ctx.Caster, ev.From or "Root")
	if not fromPart then return end
	b.a0.Parent = fromPart
	b.a0.CFrame = fromOff * (ev.FromOffset or CFrame.identity)
	b.a1.Parent = rig.world
	rig.world.Parent = runtime
	local beam = b.beam :: Beam
	beam.Width0, beam.Width1 = (ev.Width or preset.width), (ev.Width or preset.width) * 0.7
	beam.CurveSize0, beam.CurveSize1 = preset.curve, -preset.curve * 0.5
	-- until the texture has loaded, a Beam renders as a solid bar: keep it faint, then go opaque once loaded
	local base = (beam:GetAttribute("Loaded") and 0) or preset.soft
	if not beam:GetAttribute("Loaded") then
		task.spawn(function()
			game:GetService("ContentProvider"):PreloadAsync({ beam }, function(_, st)
				if st == Enum.AssetFetchStatus.Success then beam:SetAttribute("Loaded", true) end
			end)
		end)
	end
	beam.Transparency = NumberSequence.new(base)
	beam.Enabled = true
	local grow, hold, fade = ev.Grow or 0.4, ev.Hold or 1, ev.Fade or 0.4
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - t0
		local toPos = (troot.CFrame * (ev.ToOffset or CFrame.identity)).Position
		local fromPos = b.a0.WorldPosition
		local p = math.clamp(t / grow, 0, 1)
		p = 1 - (1 - p) ^ 3
		rig.world.CFrame = CFrame.new(fromPos:Lerp(toPos, p))
		if beam:GetAttribute("Loaded") and base > 0 and t <= grow + hold then
			base = 0
			beam.Transparency = NumberSequence.new(0)
		end
		if t > grow + hold then
			local f = math.max(base, math.clamp((t - grow - hold) / fade, 0, 1))
			beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, f), NumberSequenceKeypoint.new(0.5, math.min(1, f * 1.3)), NumberSequenceKeypoint.new(1, f) })
			if f >= 1 then beam.Enabled = false; conn:Disconnect() end
		end
	end)
	if ev.Dissolve ~= false then
		task.delay(grow + hold, function()
			local pe = b.motes:FindFirstChild("Motes") :: ParticleEmitter?
			if not pe then return end
			b.motes.Parent = rig.world
			local from, to = b.a0.WorldPosition, troot.Position
			for i = 0, 9 do
				b.motes.WorldPosition = from:Lerp(to, i / 9)
				pe:Emit(math.max(1, math.floor(3 * VFXService.Detail)))
			end
		end)
	end
end

-- Orbit: glowing glyph comets circling the caster. { Count, Radius, Height, Speed, Time, Colors = {Color3} }
Handlers.Orbit = function(ev, ctx, rig)
	local key = "Orbit"
	local o = rig.extras[key]
	if not o then
		o = {}
		for i = 1, 6 do
			local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
			local t = Instance.new("Trail")
			t.Attachment0, t.Attachment1 = a0, a1
			t.Lifetime = 0.45; t.LightEmission = 1; t.LightInfluence = 0; t.FaceCamera = true; t.MinLength = 0.02
			t.WidthScale = ns({ { 0, 1 }, { 1, 0 } }); t.Transparency = ns({ { 0, 0 }, { 1, 1 } }); t.Brightness = 2.5; t.Enabled = false
			t.Parent = a0
			local pe = makeEmitter({ Size = { { 0, 0 }, { 0.3, 1.1 }, { 1, 0 } }, Rate = 14, Bright = 2.5, Z = 1.5 }, T.Elec.twinkle, "4x4", 0.5, 0, "Glyph")
			pe.Parent = a0
			o[i] = { a0 = a0, a1 = a1, trail = t, pe = pe }
		end
		rig.extras[key] = o
	end
	local root = ctx.Root :: BasePart
	local n = math.min(ev.Count or 4, 6)
	local colors = ev.Colors or { T.Colors.cyan }
	for i = 1, n do
		local c = colors[(i - 1) % #colors + 1]
		o[i].a0.Parent, o[i].a1.Parent = root, root
		o[i].trail.Color = ColorSequence.new(c); o[i].pe.Color = ColorSequence.new(c)
		o[i].trail:Clear(); o[i].trail.Enabled = true; o[i].pe.Enabled = true
	end
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - t0
		local fade = math.clamp(((ev.Time or 6) - t) / 0.6, 0, 1)
		for i = 1, n do
			local a = t * (ev.Speed or 1.8) + (i - 1) * math.pi * 2 / n
			local h = (ev.Height or 1) + 0.5 * math.sin(a * 2 + i)
			local r = (ev.Radius or 3) * (0.6 + 0.4 * fade)
			local p = Vector3.new(math.cos(a) * r, h, math.sin(a) * r)
			o[i].a0.Position = p + Vector3.new(0, 0.12, 0)
			o[i].a1.Position = p - Vector3.new(0, 0.12, 0)
		end
		if t > (ev.Time or 6) then
			for i = 1, n do o[i].trail.Enabled = false; o[i].pe.Enabled = false end
			conn:Disconnect()
		end
	end)
end

-------------------------------------------------------------------------------- timing: clip markers
--[[ Run fn `offset` seconds after `marker` is reached on ctx.Track (GetMarkerReachedSignal, so playback speed
	is respected). No track (other players' casts, no clip): fall back to spec.Markers[marker] from the clip data.
	No marker: `offset` seconds after the cast started (the clip's first frame = startup). ]]
local function at(ctx: any, rig: any, marker: string?, offset: number, fn: () -> ())
	local function run()
		if offset > 0 then
			task.delay(offset, function() if rig.busy and rig.token == ctx.token then fn() end end)
		elseif rig.busy and rig.token == ctx.token then
			fn()
		end
	end
	if not marker then run() return end
	local track = ctx.Track :: AnimationTrack?
	local fallback = (ctx.Spec.Markers and ctx.Spec.Markers[marker]) or 0
	if track then
		local fired = false
		local conn: RBXScriptConnection
		conn = track:GetMarkerReachedSignal(marker):Connect(function()
			if fired then return end
			fired = true
			conn:Disconnect()
			run()
		end)
		-- safety net: the clip was interrupted before the marker
		task.delay(fallback / math.max(0.05, track.Speed) + 0.35, function()
			if not fired then fired = true; conn:Disconnect() end
		end)
	else
		task.delay(fallback, run)
	end
end

-------------------------------------------------------------------------------- meshes
local function key(seq: any, u: number): any
	if typeof(seq) ~= "table" then return seq end
	if u <= seq[1][1] then return seq[1][2] end
	for i = 2, #seq do
		if u <= seq[i][1] then
			local a, b = seq[i - 1], seq[i]
			local f = (u - a[1]) / math.max(1e-4, b[1] - a[1])
			f = f * f * (3 - 2 * f)
			return a[2] + (b[2] - a[2]) * f
		end
	end
	return seq[#seq][2]
end

local function stepMeshes(rig: any)
	local now = os.clock()
	for i = #rig.meshActive, 1, -1 do
		local e = rig.meshActive[i]
		local d = e.def
		local t = now - e.t0
		local life = d.Life or 0.5
		local u = t / life
		local part = e.part :: MeshPart
		if u >= 1 or not rig.busy then
			part.Transparency = 1
			part.Parent = nil
			table.remove(rig.meshActive, i)
		else
			local s = key(d.Scale or 1, u)
			local sv: Vector3 = if typeof(s) == "Vector3" then s else Vector3.one * s
			part.Size = e.base * sv
			part.Transparency = key(d.Transp or { { 0, 0 }, { 1, 1 } }, u)
			local cf: CFrame = if e.fp then (e.fp :: BasePart).CFrame * e.fo else e.cf
			cf = cf * (d.Offset or CFrame.identity)
			if d.Move then cf = cf * CFrame.new(d.Move * (1 - (1 - math.min(1, u)) ^ 2)) end
			if d.Sweep then
				local sw = d.Sweep
				local p = math.clamp(t / (sw.Time or life), 0, 1)
				p = 1 - (1 - p) ^ (sw.Ease or 3)
				cf = cf * CFrame.fromAxisAngle(sw.Axis or Vector3.yAxis, math.rad(sw.From + (sw.To - sw.From) * p))
			end
			if d.Spin then cf = cf * CFrame.fromAxisAngle(d.Spin.Axis or Vector3.yAxis, math.rad((d.Spin.Speed or 180) * t)) end
			-- the mesh's real origin (arc / ring centre) sits off its bounding-box centre
			part.CFrame = cf * CFrame.new(e.center * sv)
		end
	end
	if #rig.meshActive == 0 and rig.meshConn then
		rig.meshConn:Disconnect()
		rig.meshConn = nil
	end
end

local function startMesh(rig: any, part: MeshPart, def: any, cf: CFrame, followPart: BasePart?, followOff: CFrame?)
	local entry = { part = part, def = def, t0 = os.clock(), cf = cf, fp = followPart, fo = followOff or CFrame.identity,
		base = part:GetAttribute("BaseSize") :: Vector3, center = T.MeshCenter[def.Mesh] or Vector3.zero }
	table.insert(rig.meshActive, entry)
	part.Parent = runtime
	if not rig.meshConn then
		rig.meshConn = RunService.RenderStepped:Connect(function() stepMeshes(rig) end)
	end
	stepMeshes(rig)
end

-------------------------------------------------------------------------------- play / release
local function scheduleEmitters(inst: Instance, detail: number, rig: any, ctx: any)
	for _, pe in inst:GetDescendants() do
		if pe:IsA("ParticleEmitter") then
			local at0 = (pe:GetAttribute("At") :: number?) or 0
			local marker = pe:GetAttribute("Marker") :: string?
			local from = pe:GetAttribute("From") :: number?
			if from then
				local to = (pe:GetAttribute("To") :: number?) or (from + 1)
				local baseRate = pe:GetAttribute("BaseRate") :: number? or pe.Rate
				pe:SetAttribute("BaseRate", baseRate)
				pe.Rate = (baseRate :: number) * detail
				at(ctx, rig, marker, from, function() pe.Enabled = true end)
				at(ctx, rig, marker, to, function() pe.Enabled = false end)
			else
				local count = math.max(1, math.floor(((pe:GetAttribute("Count") :: number?) or 1) * detail + 0.5))
				local every = pe:GetAttribute("Every") :: number?
				local untilT = ((pe:GetAttribute("Until") :: number?) or at0) + ((pe:GetAttribute("RepeatOffset") :: number?) or 0)
				local t = at0
				repeat
					at(ctx, rig, marker, t, function() pe:Emit(count) end)
					t += every or math.huge
				until not every or t > untilT
			end
		end
	end
end

local function release(rig: Rig)
	local r = rig :: any
	for _, e in r.meshActive or {} do e.part.Transparency = 1; e.part.Parent = nil end
	r.meshActive = {}
	if r.meshConn then r.meshConn:Disconnect(); r.meshConn = nil end
	for _, layer in rig.layers do
		for _, inst in layer.insts do
			for _, pe in inst:GetDescendants() do
				if pe:IsA("ParticleEmitter") then pe.Enabled = false; pe:Clear() end
			end
			inst.Parent = nil
		end
	end
	for _, x in rig.extras do
		if typeof(x) == "Instance" then x.Parent = nil
		elseif typeof(x) == "table" then
			for _, v in x do
				if typeof(v) == "Instance" then v.Parent = nil
				elseif typeof(v) == "table" then for _, w in v do if typeof(w) == "Instance" and w:IsA("Attachment") then w.Parent = nil end end end
			end
		end
	end
	rig.world.Parent = nil
	rig.ground.Parent = nil
	rig.busy = false
end

--[[ Play a spec.
	ctx = { Caster: Model, Targets: {Model}?, Lite: boolean?, TimeScale: number? }
	Returns a handle with :Stop(). ]]
function VFXService.Play(spec: any, ctx: any)
	local caster = ctx.Caster :: Model
	local root = VFXService.RootOf(caster)
	if not root then return nil end
	ctx.Root = root
	local cam = Workspace.CurrentCamera
	local dist = cam and (cam.CFrame.Position - root.Position).Magnitude or 0
	if dist > 260 then return nil end
	local detail = VFXService.Detail * ((ctx.Lite and dist > 120) and 0.5 or 1)

	local rig = acquire(spec)
	local flat = root.CFrame - root.CFrame.Position
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	flat = CFrame.lookAt(Vector3.zero, look.Magnitude > 1e-3 and look.Unit or Vector3.new(0, 0, -1))
	rig.world.CFrame = CFrame.new(root.Position) * flat
	rig.ground.CFrame = groundUnder(rig.world.CFrame, { caster, runtime })
	rig.world.Parent = runtime
	rig.ground.Parent = runtime

	local targets = ctx.Targets or {}
	for _, layer in rig.layers do
		local def = layer.def
		local mounts = {}
		if def.PerTarget then
			for i, m in targets do
				if i > MAX_TARGETS then break end
				local tr = VFXService.RootOf(m)
				if tr then
					local cf = def.Anchor == "TargetGround" and groundUnder(tr.CFrame, { m, runtime }) or tr.CFrame
					table.insert(mounts, { inst = layer.insts[i], world = cf, part = (def.Anchor == "TargetGround") and nil or tr })
				end
			end
		else
			local inst = layer.insts[1]
			local a = def.Anchor or "Root"
			if a == "World" then table.insert(mounts, { inst = inst, part = rig.world })
			elseif a == "Ground" then table.insert(mounts, { inst = inst, part = rig.ground })
			elseif a == "Target" or a == "TargetGround" then
				local tr = VFXService.RootOf(targets[1])
				if tr then table.insert(mounts, { inst = inst, world = a == "TargetGround" and groundUnder(tr.CFrame, { targets[1], runtime }) or tr.CFrame, part = a == "Target" and tr or nil }) end
			else
				local part, off = limb(caster, a)
				if part then table.insert(mounts, { inst = inst, part = part, off = off }) end
			end
		end
		for _, m in mounts do
			local inst = m.inst :: Instance
			local offset = def.Offset or CFrame.identity
			if inst:IsA("BasePart") then
				inst.CFrame = ((m.part and m.part.CFrame) or m.world) * (m.off or CFrame.identity) * offset
				inst.Parent = runtime
			elseif m.part then
				local att = inst :: Attachment
				att.CFrame = (m.off or CFrame.identity) * offset
				att.Parent = m.part
			else
				-- static world position (e.g. ground under a target): hang it on a free world part
				local holder = newWorldPart("VFXTargetGround")
				holder.CFrame = m.world * offset
				holder.Parent = runtime
				local att = inst :: Attachment
				att.CFrame = CFrame.identity
				att.Parent = holder
				task.delay(spec.Duration or 2, function() inst.Parent = nil; holder:Destroy() end)
			end
			scheduleEmitters(inst, detail, rig)
		end
	end

	for _, ev in spec.Events or {} do
		if not (ctx.Lite and ev.Lite == false) then
			local h = Handlers[ev.Do]
			if h then task.delay(ev.At or 0, function() if rig.busy then h(ev, ctx, rig) end end) end
		end
	end

	local handle = { rig = rig, stopped = false }
	function handle.Stop(self: any)
		if self.stopped then return end
		self.stopped = true
		release(rig)
	end
	task.delay(spec.Duration or 2, function() handle:Stop() end)
	return handle
end

--[[ Animation markers: fire effects on the exact frame of the clip.
	VFXService.BindMarkers(track, { Hit = function() VFXService.Play(spec, ctx) end }) ]]
function VFXService.BindMarkers(track: AnimationTrack, map: { [string]: () -> () }): { RBXScriptConnection }
	local conns = {}
	for marker, fn in map do
		table.insert(conns, track:GetMarkerReachedSignal(marker):Connect(fn))
	end
	return conns
end

-- Find a spec module by path, e.g. "Melee/M1_H1" or "Skills/SpiritVisionBurst".
local specCache: { [string]: any } = {}
function VFXService.Spec(path: string): any
	if specCache[path] then return specCache[path] end
	local node: Instance = VFX
	for part in string.gmatch(path, "[^/]+") do
		node = node:WaitForChild(part, 5) :: Instance
	end
	local spec = require(node :: ModuleScript)
	specCache[path] = spec
	return spec
end

-- Build every rig of a spec once up front (avoids a first-cast hitch).
function VFXService.Warm(spec: any, n: number?)
	local list = {}
	for _ = 1, (n or 1) do table.insert(list, acquire(spec)) end
	for _, rig in list do release(rig) end
end

return VFXService
