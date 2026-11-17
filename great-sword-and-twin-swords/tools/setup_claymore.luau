--!nocheck
-- Builds ServerStorage.GreatSwordR6.GreatSword from the uploaded jade claymore (run in Edit mode, Studio MCP or command bar).
-- Source: the user's "claymore-primallal-jade-greatsword-free" FBX, cleaned in Blender (re-axised so the grip is at the
-- origin and the blade runs +Y, scaled so the tip sits 3.85 studs from the grip like the old sword, decimated to 14k tris,
-- jade inlay split into a glow shell) and uploaded as Model 77623100223780 (MeshParts "Claymore" and "ClaymoreGlow").
-- Roblox recentres imported meshes on their bounding box and turns them 180 deg about Y relative to our frame, so the
-- blade goes at CFrame.new(0, 1.4795, 0) * CFrame.Angles(0, pi, 0) from the grip. DoubleSided = true: part of the source
-- mesh renders only from one side otherwise.
local InsertService = game:GetService("InsertService")
local MODEL_ID = 77623100223780
local SCALE = 2.5 -- the sword is shown 2.5x (2x the first 1.25x, 2026-11-15); SwingArcs and GreatSwordVFX use the same SWORD_SCALE
local MAPS = { -- PBR maps (1024 px; normal map converted DirectX -> OpenGL)
	ColorMap = "rbxassetid://116047826164547", NormalMap = "rbxassetid://118052862430624",
	RoughnessMap = "rbxassetid://75432453680310", MetalnessMap = "rbxassetid://121806462016515",
}

local imp = InsertService:LoadAsset(MODEL_ID)
local main = imp:FindFirstChild("Claymore", true)
local glow = imp:FindFirstChild("ClaymoreGlow", true)
local relGlow = main.CFrame:ToObjectSpace(glow.CFrame)

local folder = game.ServerStorage:WaitForChild("GreatSwordR6")
local old = folder:FindFirstChild("GreatSword")
if old then
	old:Destroy()
end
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

local function mount(src, name, cf)
	local p = src:Clone()
	p.Name = name
	p.Anchored = false
	p.CanCollide, p.CanQuery, p.CanTouch, p.Massless = false, false, false, true
	p.DoubleSided = true
	for _, c in p:GetChildren() do
		c:Destroy()
	end
	p.CFrame = cf
	local w = Instance.new("WeldConstraint")
	w.Part0, w.Part1 = handle, p
	w.Parent = p
	p.Parent = model
	return p
end
local blade = mount(main, "BladeCore", CFrame.new(0, 1.4795 * SCALE, 0) * CFrame.Angles(0, math.pi, 0))
blade.Size *= SCALE
local sa = Instance.new("SurfaceAppearance")
for k, v in MAPS do
	sa[k] = v
end
sa.Parent = blade
local g = mount(glow, "JadeGlow", blade.CFrame * (relGlow - relGlow.Position + relGlow.Position * SCALE))
g.Size *= SCALE
g.Material = Enum.Material.Neon
g.Color = Color3.fromRGB(64, 236, 170)
g.Transparency = 0.35
g.CastShadow = false

for _, n in { { "TrailBase", 0.6 }, { "TrailTip", 3.75 } } do
	local a = Instance.new("Attachment")
	a.Name = n[1]
	a.Position = Vector3.new(0, n[2] * SCALE, 0)
	a.Parent = handle
end
model:SetAttribute("Setup", "Motor6D 'Handle' in Right Arm: Part0 = Right Arm, Part1 = GreatSword.Handle, C0 = CFrame.new(0, -1, 0), C1 = identity. Blade along Handle +Y.")
model:SetAttribute("SwordScale", SCALE)
model.Parent = folder
imp:Destroy()
return "GreatSword template rebuilt from the jade claymore"
