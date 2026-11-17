-- Builds StarterPlayer.StarterCharacter: an R6 Seer (navy coat, dark legs, spirit-blue coat trim, cane in the
-- right hand) so the kit always runs on R6 whatever the game's avatar setting. Run in Edit mode (Studio MCP
-- execute_luau). The cane placement matches blender/seer_anims.py (Right Arm space: hand (0,-0.7,-0.1) ->
-- tip (0,-2.7,-0.5)). The rig's own Animate script is removed: StarterCharacterScripts.Animate replaces it.
local Players = game:GetService("Players")
local StarterPlayer = game:GetService("StarterPlayer")
local old = StarterPlayer:FindFirstChild("StarterCharacter")
if old then
	old:Destroy()
end

local desc = Instance.new("HumanoidDescription")
desc.HeadColor = Color3.fromHex("#E2C4A6")
desc.TorsoColor = Color3.fromHex("#1B2236")
desc.LeftArmColor = Color3.fromHex("#1F2840")
desc.RightArmColor = Color3.fromHex("#1F2840")
desc.LeftLegColor = Color3.fromHex("#121318")
desc.RightLegColor = Color3.fromHex("#121318")
local rig = Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R6)
rig.Name = "StarterCharacter"
for _, d in rig:GetDescendants() do
	if d:IsA("BaseScript") then
		d:Destroy()
	end
end

local function vis(p: BasePart)
	p.CanCollide, p.CanTouch, p.CanQuery, p.Massless = false, false, false, true
	p.Anchored = false
end
local function weld(part0: BasePart, part1: BasePart)
	local w = Instance.new("Weld")
	w.Name = part1.Name .. "Weld"
	w.Part0, w.Part1 = part0, part1
	w.C0 = part0.CFrame:ToObjectSpace(part1.CFrame)
	w.Parent = part1
end

local arm = rig:WaitForChild("Right Arm") :: BasePart -- the R6 rig always has it
local cane = Instance.new("Part")
cane.Name = "Cane"
cane.Shape = Enum.PartType.Cylinder
cane.Size = Vector3.new(2.05, 0.16, 0.16) -- cylinder axis is X
cane.Color = Color3.fromHex("#2A1C14")
cane.Material = Enum.Material.Wood
vis(cane)
cane.CFrame = arm.CFrame * CFrame.new(0, -1.7, -0.3) * CFrame.Angles(math.rad(11.3), 0, 0) * CFrame.Angles(0, 0, math.rad(90))
cane.Parent = rig
weld(arm, cane)

local head = Instance.new("Part")
head.Name = "CaneHead"
head.Shape = Enum.PartType.Ball
head.Size = Vector3.new(0.34, 0.34, 0.34)
head.Color = Color3.fromHex("#C9D4E3")
head.Material = Enum.Material.Metal
vis(head)
head.CFrame = arm.CFrame * CFrame.new(0, -0.72, -0.1)
head.Parent = rig
weld(arm, head)

local torso = rig:WaitForChild("Torso") :: BasePart
local trim = Instance.new("Part")
trim.Name = "CoatTrim"
trim.Size = Vector3.new(2.02, 0.12, 1.02)
trim.Color = Color3.fromHex("#4FB8FF")
trim.Material = Enum.Material.Neon
vis(trim)
trim.CFrame = torso.CFrame * CFrame.new(0, -0.55, 0)
trim.Parent = rig
weld(torso, trim)

rig.Parent = StarterPlayer
return "StarterCharacter built"
