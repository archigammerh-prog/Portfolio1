--!nocheck
-- Installs GreatSwordR6.bundle.txt (tools/make_r6_bundle.py): KeyframeSequences into ServerStorage.GreatSwordR6.Clips
-- and the "@@@SRC <Class> <Service/Path/Name>" script blocks where they belong.
-- Run in Edit mode (Studio MCP execute_luau or the command bar). A file picker opens: choose the bundle.
-- Progress: _G.GSR6 = { state, done, total, keys, scripts }.
local StudioService = game:GetService("StudioService")
local ServerStorage = game:GetService("ServerStorage")

_G.GSR6 = { state = "waiting for file", done = 0, total = 0, keys = 0, scripts = {} }

local JOINTS = { "Head", "Right Arm", "Left Arm", "Right Leg", "Left Leg", "Handle" }

local function nums(s)
	local t = string.split(s, ",")
	for i, v in t do
		t[i] = tonumber(v)
	end
	return t
end

local function cf(v)
	if #v >= 7 then
		return CFrame.new(v[1], v[2], v[3], v[4], v[5], v[6], v[7])
	end
	return CFrame.new(0, 0, 0, v[1], v[2], v[3], v[4])
end

local function folderPath(root, parts, upto)
	local parent = root
	for i = 1, upto do
		local f = parent:FindFirstChild(parts[i])
		if not f then
			f = Instance.new("Folder")
			f.Name = parts[i]
			f.Parent = parent
		end
		parent = f
	end
	return parent
end

local function buildClip(header, keyLines, rootLine)
	local h = string.split(header, "|")
	local kfs = Instance.new("KeyframeSequence")
	kfs.Loop = h[2] == "1"
	kfs.Priority = Enum.AnimationPriority[h[3]]
	kfs:SetAttribute("Length", tonumber(h[4]))
	kfs:SetAttribute("SourceFps", tonumber(h[5]))
	kfs:SetAttribute("Source", "Great Sword Animation Pack (UE mannequin) retargeted to R6 by ue_to_r6.py")
	for _, line in keyLines do
		local f = string.split(string.sub(line, 3), ";")
		local kf = Instance.new("Keyframe")
		kf.Time = tonumber(f[1])
		local root = Instance.new("Pose")
		root.Name = "HumanoidRootPart"
		root.Weight = 0
		root.Parent = kf
		local torso = Instance.new("Pose")
		torso.Name = "Torso"
		torso.CFrame = cf(nums(f[2]))
		torso.EasingStyle = Enum.PoseEasingStyle.Linear
		torso.Parent = root
		local rightArm
		for i, j in JOINTS do
			local p = Instance.new("Pose")
			p.Name = j
			p.CFrame = cf(nums(f[2 + i]))
			p.EasingStyle = Enum.PoseEasingStyle.Linear
			if j == "Handle" then
				p.Parent = rightArm
			else
				p.Parent = torso
			end
			if j == "Right Arm" then
				rightArm = p
			end
		end
		kf.Parent = kfs
	end
	if rootLine then
		local rm = Instance.new("StringValue")
		rm.Name = "RootMotion" -- "t,x,y,z,yawDeg;..." studs from the clip start, every 2nd frame
		rm.Value = string.sub(rootLine, 3)
		rm.Parent = kfs
		local pts = string.split(rm.Value, ";")
		local last = nums(pts[#pts])
		kfs:SetAttribute("RootTravel", Vector3.new(last[2], last[3], last[4]))
		kfs:SetAttribute("RootYaw", last[5])
	end
	return kfs, #keyLines
end

local function installScript(cls, path, body)
	local parts = string.split(path, "/")
	local service = game:GetService(parts[1])
	local parent = service
	for i = 2, #parts - 1 do
		local f = parent:FindFirstChild(parts[i])
		if not f then
			f = Instance.new("Folder")
			f.Name = parts[i]
			f.Parent = parent
		end
		parent = f
	end
	local name = parts[#parts]
	local inst = parent:FindFirstChild(name)
	if inst and inst.ClassName ~= cls then
		inst:Destroy()
		inst = nil
	end
	if not inst then
		inst = Instance.new(cls)
		inst.Name = name
	end
	inst.Source = body
	inst.Parent = parent
	table.insert(_G.GSR6.scripts, cls .. " " .. inst:GetFullName() .. " (" .. #body .. " chars)")
end

task.spawn(function()
	local ok, file = pcall(function()
		return StudioService:PromptImportFile({ "txt" })
	end)
	if not ok or not file then
		_G.GSR6.state = "cancelled: " .. tostring(file)
		return
	end
	_G.GSR6.state = "reading"
	local text = file:GetBinaryContents()
	local lines = string.split(text, "\n")
	local clips, scripts = {}, {}
	local cur
	for _, line in lines do
		if string.sub(line, 1, 7) == "@@@SRC " then
			local rest = string.split(string.sub(line, 8), " ")
			cur = { src = true, cls = rest[1], path = rest[2], body = {} }
			table.insert(scripts, cur)
		elseif string.sub(line, 1, 4) == "@@@ " then
			cur = { header = string.sub(line, 5), keys = {}, root = nil }
			table.insert(clips, cur)
		elseif cur and cur.src then
			table.insert(cur.body, line)
		elseif cur then
			local c = string.sub(line, 1, 2)
			if c == "k " then
				table.insert(cur.keys, line)
			elseif c == "r " then
				cur.root = line
			end
		end
	end
	_G.GSR6.total = #clips
	_G.GSR6.state = "building clips"

	local root = ServerStorage:FindFirstChild("GreatSwordR6")
	if not root then
		root = Instance.new("Folder")
		root.Name = "GreatSwordR6"
		root.Parent = ServerStorage
	end
	local clipsFolder = root:FindFirstChild("Clips") or Instance.new("Folder")
	clipsFolder.Name = "Clips"
	clipsFolder.Parent = root

	local rig = workspace:FindFirstChild("R6 Animation Rig")
	if rig and rig:FindFirstChild("GreatSword") and not root:FindFirstChild("GreatSword") then
		local s = rig.GreatSword:Clone()
		s:SetAttribute("Setup", "Motor6D 'Handle' in Right Arm: Part0 = Right Arm, Part1 = GreatSword.Handle, C0 = CFrame.new(0, -1, 0), C1 = identity. Blade along Handle +Y.")
		s.Parent = root
	end

	for i, clip in clips do
		local parts = string.split(string.split(clip.header, "|")[1], "/")
		local parent = folderPath(clipsFolder, parts, #parts - 1)
		local name = parts[#parts]
		local old = parent:FindFirstChild(name)
		if old then
			old:Destroy()
		end
		local kfs, nk = buildClip(clip.header, clip.keys, clip.root)
		kfs.Name = name
		kfs.Parent = parent
		_G.GSR6.done = i
		_G.GSR6.keys += nk
		task.wait()
	end
	_G.GSR6.state = "installing scripts"
	for _, s in scripts do
		while #s.body > 0 and s.body[#s.body] == "" do
			table.remove(s.body)
		end
		installScript(s.cls, s.path, table.concat(s.body, "\n") .. "\n")
	end
	_G.GSR6.state = "done"
end)

return "installer started: pick the bundle file in Studio's file dialog"
