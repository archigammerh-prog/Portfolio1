--!nocheck
-- Builds the great sword from Parts/WedgeParts (saves with the place; no mesh upload needed).
-- Frame: Handle origin = the right hand's grip point, blade along +Y, flat along X, thickness along Z.
-- Lengths match the retargeted clips: hilt to y -0.95, blade tip at y +3.85 (Unreal 2.2 m at 0.021 studs/cm).
-- Returns a function build(): Model with PrimaryPart "Handle" (all pieces welded to it, unanchored).
local function build()
	local model = Instance.new("Model")
	model.Name = "GreatSword"
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.2, 0.2, 0.2)
	handle.Transparency = 1
	handle.CanCollide, handle.CanQuery, handle.CanTouch, handle.Massless = false, false, false, true
	handle.CFrame = CFrame.new()
	handle.Parent = model
	model.PrimaryPart = handle

	local STEEL = Color3.fromRGB(96, 108, 130) -- steel-blue body (dark, so the edges read white)
	local EDGE = Color3.fromRGB(214, 222, 236) -- white edge
	local NAVY = Color3.fromRGB(34, 42, 66) -- navy ink (fuller)
	local DARK = Color3.fromRGB(52, 55, 64) -- blackened steel
	local BRASS = Color3.fromRGB(176, 140, 78)
	local LEATHER = Color3.fromRGB(58, 36, 28)
	local GEM = Color3.fromRGB(70, 150, 255)

	local function piece(cls, name, size, cf, color, material, extra)
		local p = Instance.new(cls)
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Material = material or Enum.Material.Metal
		p.CanCollide, p.CanQuery, p.CanTouch, p.Massless = false, false, false, true
		p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		if extra then
			extra(p)
		end
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1 = handle, p
		w.Parent = p
		p.Parent = model
		return p
	end
	local function m(pos, X, Y, Z)
		return CFrame.fromMatrix(pos, X, Y, Z)
	end

	-- blade: darker steel core + bright bevelled edges (WedgeParts) + fuller on both faces + pointed tip
	local y0, y1 = 0.72, 3.3 -- straight blade section
	local L = y1 - y0
	local yc = (y0 + y1) / 2
	local coreW, coreT, bevW = 0.36, 0.11, 0.08 -- half-width 0.26 (the clearance checks assume <= 0.26)
	local function steel(p, refl)
		p.Material = Enum.Material.SmoothPlastic -- Metal mirrors the sky and turns the blade glassy
		p.Reflectance = refl
	end
	piece("Part", "BladeCore", Vector3.new(coreW, L, coreT), CFrame.new(0, yc, 0), STEEL, nil, function(p) steel(p, 0.08) end)
	local h, d = coreT / 2, bevW
	for _, side in { 1, -1 } do
		local Px = side * coreW / 2
		for _, up in { 1, -1 } do
			local Yw = Vector3.new(0, 0, up)
			local Zw = Vector3.new(-side, 0, 0)
			local Xw = Yw:Cross(Zw)
			local C = Vector3.new(Px, yc, 0) + Yw * (h / 2) - Zw * (d / 2)
			piece("WedgePart", "Edge", Vector3.new(L, h, d), m(C, Xw, Yw, Zw), EDGE, nil, function(p) steel(p, 0.15) end)
		end
	end
	for _, face in { 1, -1 } do
		piece("Part", "Fuller", Vector3.new(0.09, 2.05, 0.012), CFrame.new(0, 0.85 + 2.05 / 2, face * (coreT / 2 + 0.004)), NAVY,
			Enum.Material.SmoothPlastic)
	end
	local tipH, half = 0.55, coreW / 2 + bevW
	for _, side in { 1, -1 } do
		local Yw = Vector3.new(0, 1, 0)
		local Zw = Vector3.new(-side, 0, 0)
		local Xw = Yw:Cross(Zw)
		local C = Vector3.new(0, y1, 0) + Yw * (tipH / 2) - Zw * (half / 2)
		piece("WedgePart", "Tip", Vector3.new(coreT, tipH, half), m(C, Xw, Yw, Zw), STEEL, nil, function(p) steel(p, 0.08) end)
	end
	-- ricasso: leather-wrapped, brass ring on top; zweihander parrying lugs just above it (silhouette breaker)
	piece("Part", "Ricasso", Vector3.new(0.34, 0.42, 0.14), CFrame.new(0, 0.51, 0), LEATHER, Enum.Material.Fabric)
	piece("Part", "RicassoRing", Vector3.new(0.4, 0.05, 0.17), CFrame.new(0, 0.735, 0), BRASS)
	for _, side in { 1, -1 } do
		piece("Part", "Lug", Vector3.new(0.22, 0.07, 0.09), CFrame.new(side * 0.31, 0.8, 0) * CFrame.Angles(0, 0, math.rad(side * -32)),
			EDGE, nil, function(p) steel(p, 0.15) end)
	end

	-- crossguard: dark centre block, long arms angled toward the blade, brass caps, glowing gem (focal point)
	piece("Part", "GuardCentre", Vector3.new(0.4, 0.22, 0.28), CFrame.new(0, 0.2, 0), DARK)
	for _, side in { 1, -1 } do
		local arm = CFrame.new(side * 0.42, 0.26, 0) * CFrame.Angles(0, 0, math.rad(side * 22))
		piece("Part", "GuardArm", Vector3.new(0.52, 0.13, 0.2), arm, DARK)
		piece("Part", "GuardCap", Vector3.new(0.15, 0.15, 0.15), arm * CFrame.new(side * 0.28, 0, 0), BRASS, Enum.Material.Metal,
			function(p)
				p.Shape = Enum.PartType.Ball
			end)
	end
	for _, face in { 1, -1 } do
		piece("Part", "Gem", Vector3.new(0.15, 0.15, 0.15), CFrame.new(0, 0.2, face * 0.135), GEM, Enum.Material.Neon, function(p)
			p.Shape = Enum.PartType.Ball
		end)
	end
	piece("Part", "GuardTrim", Vector3.new(0.44, 0.03, 0.3), CFrame.new(0, 0.09, 0), BRASS)

	-- grip: leather cylinder along Y with brass wrap rings
	local function cylY(name, length, radius, y, color, material)
		return piece("Part", name, Vector3.new(length, radius * 2, radius * 2), CFrame.new(0, y, 0) * CFrame.Angles(0, 0, math.rad(90)),
			color, material, function(p)
				p.Shape = Enum.PartType.Cylinder
			end)
	end
	cylY("Grip", 0.9, 0.085, -0.36, LEATHER, Enum.Material.Fabric)
	for i = 0, 4 do
		cylY("Wrap", 0.03, 0.093, -0.72 + i * 0.16, Color3.fromRGB(96, 70, 44), Enum.Material.Metal)
	end
	-- pommel: heavy blackened ball, brass collar, small gem
	cylY("PommelCollar", 0.06, 0.12, -0.82, BRASS, Enum.Material.Metal)
	piece("Part", "Pommel", Vector3.new(0.3, 0.3, 0.3), CFrame.new(0, -0.95, 0), DARK, Enum.Material.Metal, function(p)
		p.Shape = Enum.PartType.Ball
	end)
	piece("Part", "PommelGem", Vector3.new(0.09, 0.09, 0.09), CFrame.new(0, -1.08, 0), GEM, Enum.Material.Neon, function(p)
		p.Shape = Enum.PartType.Ball
	end)

	-- trail attachments for the slash VFX (base just above the guard, tip near the point)
	local a0 = Instance.new("Attachment")
	a0.Name = "TrailBase"
	a0.Position = Vector3.new(0, 0.6, 0)
	a0.Parent = handle
	local a1 = Instance.new("Attachment")
	a1.Name = "TrailTip"
	a1.Position = Vector3.new(0, 3.75, 0)
	a1.Parent = handle
	model:SetAttribute("Setup", "Motor6D 'Handle' in Right Arm: Part0 = Right Arm, Part1 = GreatSword.Handle, C0 = CFrame.new(0, -1, 0), C1 = identity. Blade along Handle +Y.")
	return model
end

return build
