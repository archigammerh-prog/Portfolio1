--!strict
--[[
VFXBuilder: builds ReplicatedStorage.VFX.<Effect> (Meshes, Particles, Sounds, Screen, Modules) from a spec.
Run through execute_luau in the Edit data model, wrapped so the trailing `return` works:
	local build = (function()
		<this file's source>
	end)()
	build({ name = "VoidSlash", ... })   -- spec format in references/studio-build.md
Running it again with the same name replaces that effect's folder.

Template CFrames are offsets from the effect origin: the controller places every part at origin * template CFrame.
]]

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local COLOR_SEQ_CLASSES = { ParticleEmitter = true, Beam = true, Trail = true }
local NUMBER_SEQ = { Size = true, Transparency = true, Squash = true, WidthScale = true }
local NUMBER_RANGE = { Lifetime = true, Speed = true, Rotation = true, RotSpeed = true }
local SKIP = {
	name = true, class = true, emitters = true, beams = true, trails = true, lights = true, dsp = true,
	EmitCount = true, EmitDelay = true, attributes = true, offset = true, size = true, color = true,
	material = true, transparency = true, meshId = true, textures = true, a0 = true, a1 = true,
	crescents = true, billboards = true,
}

local function hex(v: any): Color3
	if typeof(v) == "Color3" then
		return v
	end
	return Color3.fromHex(v)
end

local function colorSeq(v: any): ColorSequence
	if typeof(v) == "ColorSequence" then
		return v
	elseif typeof(v) == "string" or typeof(v) == "Color3" then
		return ColorSequence.new(hex(v))
	end
	local kps = {}
	for _, kp in v do
		table.insert(kps, ColorSequenceKeypoint.new(kp[1], hex(kp[2])))
	end
	return ColorSequence.new(kps)
end

local function numSeq(v: any): NumberSequence
	if typeof(v) == "NumberSequence" then
		return v
	elseif typeof(v) == "number" then
		return NumberSequence.new(v)
	end
	local kps = {}
	for _, kp in v do
		table.insert(kps, NumberSequenceKeypoint.new(kp[1], kp[2], kp[3] or 0))
	end
	return NumberSequence.new(kps)
end

local function numRange(v: any): NumberRange
	if typeof(v) == "NumberRange" then
		return v
	elseif typeof(v) == "number" then
		return NumberRange.new(v)
	end
	return NumberRange.new(v[1], v[2])
end

local function convert(inst: Instance, key: string, v: any): any
	if key == "Color" then
		return if COLOR_SEQ_CLASSES[inst.ClassName] then colorSeq(v) else hex(v)
	elseif NUMBER_SEQ[key] and (inst:IsA("ParticleEmitter") or inst:IsA("Beam") or inst:IsA("Trail")) then
		return numSeq(v)
	elseif NUMBER_RANGE[key] and inst:IsA("ParticleEmitter") then
		return numRange(v)
	elseif key == "SpreadAngle" and type(v) == "table" then
		return Vector2.new(v[1], v[2])
	elseif key == "Acceleration" and type(v) == "table" then
		return Vector3.new(v[1], v[2], v[3])
	end
	return v -- enums can be given as their name string
end

local problems: { string } = {}

local function apply(inst: Instance, props: { [string]: any })
	for key, v in props do
		if not SKIP[key] then
			local ok, err = pcall(function()
				(inst :: any)[key] = convert(inst, key, v)
			end)
			if not ok then
				table.insert(problems, `{inst:GetFullName()}.{key}: {err}`)
			end
		end
	end
	if props.attributes then
		for k, v in props.attributes do
			inst:SetAttribute(k, v)
		end
	end
end

local function vfxPart(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
end

local function makeEmitter(spec: any, parent: Instance)
	local e = Instance.new("ParticleEmitter")
	e.Name = spec.name or "Emitter"
	e.Rate = 0
	e.Enabled = false
	e.LightInfluence = 0
	apply(e, spec)
	e:SetAttribute("EmitCount", spec.EmitCount or 0)
	e:SetAttribute("EmitDelay", spec.EmitDelay or 0)
	e.Parent = parent
end

local function makeAttachment(parent: Instance, name: string, cf: CFrame?): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.CFrame = cf or CFrame.new()
	a.Parent = parent
	return a
end

local function makePart(spec: any): BasePart
	local part: BasePart
	if spec.meshId then
		local ok, result = pcall(function()
			return (AssetService :: any):CreateMeshPartAsync(Content.fromUri(spec.meshId))
		end)
		if not ok then -- older API takes the id string
			ok, result = pcall(function()
				return (AssetService :: any):CreateMeshPartAsync(spec.meshId)
			end)
		end
		if ok then
			part = result
		else
			table.insert(problems, `{spec.name}: mesh {spec.meshId} failed ({result}); placeholder Part used`)
			part = Instance.new("Part")
			part:SetAttribute("MeshNeeded", spec.meshId)
		end
	else
		part = Instance.new((spec.class or "Part") :: any) :: BasePart
	end
	part.Name = spec.name
	vfxPart(part)
	part.Size = spec.size or Vector3.new(1, 1, 1)
	part.CFrame = spec.offset or CFrame.new()
	part.Color = if spec.color then hex(spec.color) else Color3.new(1, 1, 1)
	part.Material = (spec.material or "Neon") :: any
	part.Transparency = spec.transparency or 1
	apply(part, spec)
	for _, t in spec.textures or {} do
		local tex = Instance.new("Texture")
		tex.Name = t.name or "Texture"
		apply(tex, t)
		tex.Parent = part
	end
	return part
end

-- Crescent from curved Beams (vault "Beam crescents for slash VFX"): arc in the holder's local XZ plane,
-- forward = -Z, centred on forward. Beams are Seg01..SegN in a Folder named c.name so "sweep" can reveal them.
-- c = { name, radius = 6, arc = 160 (deg), rotate = 0 (deg around Y), width = 1.5, head = 0.6 (widest point 0-1),
--       color = hex or ColorSequence list, tail = 0.7, headT = 0 (transparency at tail / head),
--       LightEmission = 1, ZOffset = 0, Texture = nil, segments = auto }
local function makeCrescent(c: any, holder: BasePart)
	local r = c.radius or 6
	local arcDeg = c.arc or 160
	local segs = c.segments or math.max(2, math.ceil(arcDeg / 40))
	local arc = math.rad(arcDeg)
	local step = arc / segs
	local start = -arc / 2 + math.rad(c.rotate or 0)
	local k = 4 / 3 * math.tan(math.abs(step) / 4) * r
	local head = c.head or 0.6
	local width = c.width or 1.5
	local function w(t: number): number
		local s = if t <= head then (t / head) ^ 0.6 else math.sqrt(math.max(0, 1 - (t - head) / (1 - head)))
		return math.max(0.05, width * s)
	end
	local function tr(t: number): number
		return (c.tail or 0.7) + ((c.headT or 0) - (c.tail or 0.7)) * t
	end
	local folder = Instance.new("Folder")
	folder.Name = c.name
	local atts = {}
	for i = 0, segs do
		local a = start + step * i
		local at = Instance.new("Attachment")
		at.Name = `{c.name}_P{i}`
		at.Position = Vector3.new(r * math.sin(a), 0, -r * math.cos(a))
		at.Axis = Vector3.new(math.cos(a), 0, math.sin(a))
		-- A non-facing Beam's width runs along SecondaryAxis (tested 2026-11-13). Radial = flat ribbon in the
		-- arc plane; Vector3.yAxis would make a vertical wall that looks like a thin line from above.
		at.SecondaryAxis = if c.vertical then Vector3.yAxis else Vector3.new(math.sin(a), 0, -math.cos(a))
		at.Parent = holder
		atts[i] = at
	end
	for i = 1, segs do
		local t0, t1 = (i - 1) / segs, i / segs
		local beam = Instance.new("Beam")
		beam.Name = string.format("Seg%02d", i)
		beam.Attachment0, beam.Attachment1 = atts[i - 1], atts[i]
		beam.CurveSize0, beam.CurveSize1 = k, k
		beam.Width0, beam.Width1 = w(t0), w(t1)
		beam.Segments = 12
		beam.FaceCamera = false
		beam.LightInfluence = 0
		beam.LightEmission = c.LightEmission or 1
		beam.ZOffset = c.ZOffset or 0
		beam.Color = colorSeq(c.color or "#FFFFFF")
		beam.Transparency = NumberSequence.new(tr(t0), tr(t1))
		if c.Texture then
			beam.Texture = c.Texture
		end
		beam.Enabled = false
		beam.Parent = folder
	end
	folder.Parent = holder
end

-- Floating text (damage numbers): BillboardGui with one TextLabel "Label", off until an "enable" event.
local function makeBillboard(b: any, holder: BasePart)
	local gui = Instance.new("BillboardGui")
	gui.Name = b.name or "Billboard"
	gui.Size = b.guiSize or UDim2.fromScale(4, 2)
	gui.StudsOffset = b.StudsOffset or Vector3.new(0, 2, 0)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.Enabled = false
	gui.Adornee = holder
	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = b.text or "0"
	label.TextScaled = true
	label.Font = (b.font or "FredokaOne") :: any
	label.TextColor3 = hex(b.color or "#FD7688")
	label.Rotation = b.rotation or 0
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = b.stroke or 2
	stroke.Color = hex(b.strokeColor or "#3A0A16")
	stroke.Parent = label
	label.Parent = gui
	gui.Parent = holder
end

local function build(spec: any): Folder
	table.clear(problems)
	local vfx = ReplicatedStorage:FindFirstChild("VFX") or Instance.new("Folder")
	vfx.Name = "VFX"
	vfx.Parent = ReplicatedStorage
	local old = vfx:FindFirstChild(spec.name)
	if old then
		old:Destroy()
	end

	local root = Instance.new("Folder")
	root.Name = spec.name
	local folders: { [string]: Folder } = {}
	for _, n in { "Meshes", "Particles", "Sounds", "Screen", "Modules" } do
		local f = Instance.new("Folder")
		f.Name = n
		f.Parent = root
		folders[n] = f
	end

	for _, m in spec.meshes or {} do
		makePart(m).Parent = folders.Meshes
	end

	for _, h in spec.particles or {} do
		local holder = makePart({ name = h.name, size = h.size or Vector3.new(0.2, 0.2, 0.2), offset = h.offset,
			transparency = 1, material = "SmoothPlastic", attributes = h.attributes }) -- e.g. { GroundSnap = 0.05 }
		for _, e in h.emitters or {} do
			makeEmitter(e, holder)
		end
		for _, b in h.beams or {} do
			local beam = Instance.new("Beam")
			beam.Name = b.name or "Beam"
			beam.LightInfluence = 0
			beam.Enabled = false
			beam.Attachment0 = makeAttachment(holder, beam.Name .. "_A0", b.a0)
			beam.Attachment1 = makeAttachment(holder, beam.Name .. "_A1", b.a1)
			apply(beam, b)
			beam.Parent = holder
		end
		for _, t in h.trails or {} do
			local trail = Instance.new("Trail")
			trail.Name = t.name or "Trail"
			trail.LightInfluence = 0
			trail.Enabled = false
			trail.Attachment0 = makeAttachment(holder, trail.Name .. "_A0", t.a0)
			trail.Attachment1 = makeAttachment(holder, trail.Name .. "_A1", t.a1)
			apply(trail, t)
			trail.Parent = holder
		end
		for _, c in h.crescents or {} do
			makeCrescent(c, holder)
		end
		for _, b in h.billboards or {} do
			makeBillboard(b, holder)
		end
		for _, l in h.lights or {} do
			local light = Instance.new((l.class or "PointLight") :: any) :: Light
			light.Name = l.name or "Light"
			light.Shadows = false
			apply(light, l)
			light.Parent = holder
		end
		-- Timeline paths use FindFirstChild, so two children with one name silently hit the wrong one
		-- (an emitter and a light both called "Glow": the light tween drove the emitter's Brightness).
		local seen: { [string]: boolean } = {}
		for _, ch in holder:GetChildren() do
			if seen[ch.Name] and not ch:IsA("Attachment") then
				table.insert(problems, `{h.name}: two children named "{ch.Name}"; rename one`)
			end
			seen[ch.Name] = true
		end
		holder.Parent = folders.Particles
	end

	for _, s in spec.sounds or {} do
		local sound = Instance.new("Sound")
		sound.Name = s.name
		sound.RollOffMode = Enum.RollOffMode.InverseTapered
		apply(sound, s)
		for _, d in s.dsp or {} do
			local fx = Instance.new(d.class :: any)
			apply(fx, d)
			fx.Parent = sound
		end
		sound.Parent = folders.Sounds
	end

	for _, sc in spec.screen or {} do
		local inst = Instance.new((sc.class or "ColorCorrectionEffect") :: any)
		inst.Name = sc.name
		apply(inst, sc)
		;(inst :: any).Enabled = false
		inst.Parent = folders.Screen
	end

	root.Parent = vfx
	if #problems > 0 then
		warn("VFXBuilder problems:\n" .. table.concat(problems, "\n"))
	end
	print(`VFXBuilder: built ReplicatedStorage.VFX.{spec.name} ({#root:GetDescendants()} instances, {#problems} problems)`)
	return root
end

return build
