--!strict
--[[
	VFXClient: movement VFX for every character, plus a test kit for the Seer combat VFX.
	  Left click  M1 chain (H1 palm -> H2 kick -> H3 cane sweep), combo window 0.9 s
	  Q  Spirit Vision Burst     E  Divination Probe     R  Danger Sense
	  Shift (hold) sprint        Ctrl (hold) walk         (default speed = jog)
	Your own casts play instantly; the server relays them so other players see a "lite" copy.
	In the real kit, trigger the same specs from animation markers: VFXService.BindMarkers(track, { Hit = fn }).
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")

local VFX = ReplicatedStorage:WaitForChild("VFX")
local VFXService = require(VFX:WaitForChild("VFXService") :: ModuleScript)
local MovementVFX = require(VFX:WaitForChild("MovementVFX") :: ModuleScript)
local castRemote = VFX:WaitForChild("Remotes"):WaitForChild("Cast") :: RemoteEvent
local player = Players.LocalPlayer

-------------------------------------------------------------------------- movement VFX for everyone
local function hook(p: Player)
	if p.Character then MovementVFX.Attach(p.Character) end
	p.CharacterAdded:Connect(function(c) MovementVFX.Attach(c) end)
end
for _, p in Players:GetPlayers() do hook(p) end
Players.PlayerAdded:Connect(hook)

-------------------------------------------------------------------------- specs (warm the pools once)
local SPECS = {}
for _, path in { "Melee/M1_H1", "Melee/M1_H2", "Melee/M1_H3", "Skills/SpiritVisionBurst", "Skills/DivinationProbe", "Skills/DangerSense" } do
	SPECS[path] = VFXService.Spec(path)
	VFXService.Warm(SPECS[path], 2)
end

-------------------------------------------------------------------------- targeting
local function candidates(): { Model }
	local out = {}
	for _, m in CollectionService:GetTagged("VFXTarget") do
		if m:IsA("Model") and m:IsDescendantOf(workspace) then table.insert(out, m) end
	end
	for _, p in Players:GetPlayers() do
		if p ~= player and p.Character then table.insert(out, p.Character) end
	end
	return out
end
local function inRange(root: BasePart, radius: number, cone: number?): { Model }
	local list = {}
	for _, m in candidates() do
		local r = VFXService.RootOf(m)
		if r then
			local d = r.Position - root.Position
			local flat = Vector3.new(d.X, 0, d.Z)
			local ok = flat.Magnitude <= radius
			if ok and cone and flat.Magnitude > 0.5 then
				ok = math.deg(math.acos(math.clamp(root.CFrame.LookVector:Dot(flat.Unit), -1, 1))) <= cone
			end
			if ok then table.insert(list, { m = m, d = flat.Magnitude }) end
		end
	end
	table.sort(list, function(a, b) return a.d < b.d end)
	local models = {}
	for _, e in list do table.insert(models, e.m) end
	return models
end

local function cast(path: string, targets: { Model })
	local char = player.Character
	if not char then return end
	VFXService.Play(SPECS[path], { Caster = char, Targets = targets })
	castRemote:FireServer(path, targets)
end

local function face(root: BasePart, target: Model?)
	local tr = target and VFXService.RootOf(target)
	if tr then
		local p = Vector3.new(tr.Position.X, root.Position.Y, tr.Position.Z)
		if (p - root.Position).Magnitude > 0.5 then root.CFrame = CFrame.lookAt(root.Position, p) end
	end
end

-------------------------------------------------------------------------- input
local comboStep, lastM1, nextM1 = 0, 0, 0
local GAP = { 0.42, 0.42, 0.55 }
local cooldown: { [string]: number } = {}
local CD = { Q = 4, E = 5, R = 9 }

local function m1()
	local char = player.Character
	local root = char and VFXService.RootOf(char)
	if not root then return end
	local now = os.clock()
	if now < nextM1 then return end
	comboStep = (now - lastM1 <= 0.9 and comboStep < 3) and comboStep + 1 or 1
	lastM1 = now
	nextM1 = now + GAP[comboStep]
	if comboStep < 3 then
		local t = inRange(root, 12, 75)
		face(root, t[1])
		cast("Melee/M1_H" .. comboStep, { t[1] })
	else
		local t = inRange(root, (SPECS["Melee/M1_H3"].Radius or 11) + 2, nil)
		face(root, t[1])
		cast("Melee/M1_H3", t)
	end
end

local function skill(key: string)
	local char = player.Character
	local root = char and VFXService.RootOf(char)
	if not root then return end
	local now = os.clock()
	if (cooldown[key] or 0) > now then return end
	cooldown[key] = now + CD[key]
	if key == "Q" then
		cast("Skills/SpiritVisionBurst", inRange(root, SPECS["Skills/SpiritVisionBurst"].Radius, nil))
	elseif key == "E" then
		local t = inRange(root, SPECS["Skills/DivinationProbe"].Range, 70)
		if #t == 0 then t = inRange(root, SPECS["Skills/DivinationProbe"].Range, nil) end
		face(root, t[1])
		cast("Skills/DivinationProbe", { t[1] })
	elseif key == "R" then
		cast("Skills/DangerSense", inRange(root, SPECS["Skills/DangerSense"].Radius, nil))
	end
end

local function setSpeed()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then hum.WalkSpeed = 26
	elseif UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then hum.WalkSpeed = 8
	else hum.WalkSpeed = 16 end
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then m1()
	elseif input.KeyCode == Enum.KeyCode.Q then skill("Q")
	elseif input.KeyCode == Enum.KeyCode.E then skill("E")
	elseif input.KeyCode == Enum.KeyCode.R then skill("R")
	elseif input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.LeftControl then setSpeed() end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.LeftControl then setSpeed() end
end)

-------------------------------------------------------------------------- other players' casts
castRemote.OnClientEvent:Connect(function(caster: Player, path: string, targets: { Model })
	local spec = SPECS[path]
	if spec and caster.Character then
		VFXService.Play(spec, { Caster = caster.Character, Targets = targets, Lite = true })
	end
end)

-------------------------------------------------------------------------- small key help + state readout
local gui = Instance.new("ScreenGui")
gui.Name = "VFXHelp"
gui.ResetOnSpawn = false
local label = Instance.new("TextLabel")
label.Size = UDim2.fromOffset(330, 92)
label.Position = UDim2.new(0, 12, 1, -104)
label.BackgroundColor3 = Color3.fromRGB(11, 15, 24)
label.BackgroundTransparency = 0.25
label.TextColor3 = Color3.fromRGB(177, 253, 254)
label.Font = Enum.Font.GothamMedium
label.TextSize = 14
label.TextXAlignment = Enum.TextXAlignment.Left
label.TextYAlignment = Enum.TextYAlignment.Top
local pad = Instance.new("UIPadding"); pad.PaddingLeft = UDim.new(0, 8); pad.PaddingTop = UDim.new(0, 6); pad.Parent = label
label.Parent = gui
gui.Parent = player:WaitForChild("PlayerGui")
task.spawn(function()
	while gui.Parent do
		local state = player.Character and MovementVFX.StateOf(player.Character) or "-"
		label.Text = "Click: M1 combo (palm, kick, cane)\nQ: Spirit Vision Burst   E: Divination Probe\nR: Danger Sense   Shift: sprint   Ctrl: walk\nMovement: " .. tostring(state)
		task.wait(0.2)
	end
end)
