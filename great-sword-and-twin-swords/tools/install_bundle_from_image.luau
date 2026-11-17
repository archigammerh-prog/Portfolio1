--!nocheck
-- Installs a make_r6_bundle.py bundle that was packed into a lossless PNG and uploaded (no file picker needed).
-- Vault: "Sending large data into Studio through an image". PNG bytes = len u32 BE + crc32 u32 BE + bundle text.
-- Run in Edit mode with IMAGE_ID set. Same install rules as install_r6_bundle.luau.
local IMAGE_ID = 134117458877636
local AssetService = game:GetService("AssetService")
local ServerStorage = game:GetService("ServerStorage")

local img = AssetService:CreateEditableImageAsync(Content.fromUri("rbxassetid://" .. IMAGE_ID))
local size = img.Size
local px = img:ReadPixelsBuffer(Vector2.zero, size)
local n = size.X * size.Y
local raw = buffer.create(n * 3)
for i = 0, n - 1 do
	buffer.writeu8(raw, i * 3, buffer.readu8(px, i * 4))
	buffer.writeu8(raw, i * 3 + 1, buffer.readu8(px, i * 4 + 1))
	buffer.writeu8(raw, i * 3 + 2, buffer.readu8(px, i * 4 + 2))
end
img:Destroy()
local function be32(o)
	return buffer.readu8(raw, o) * 16777216 + buffer.readu8(raw, o + 1) * 65536 + buffer.readu8(raw, o + 2) * 256 + buffer.readu8(raw, o + 3)
end
local len, crc = be32(0), be32(4)
local crcT = {}
for i = 0, 255 do
	local c = i
	for _ = 1, 8 do
		c = if bit32.band(c, 1) == 1 then bit32.bxor(0xEDB88320, bit32.rshift(c, 1)) else bit32.rshift(c, 1)
	end
	crcT[i] = c
end
local c = 0xFFFFFFFF
for i = 8, 8 + len - 1 do
	c = bit32.bxor(crcT[bit32.band(bit32.bxor(c, buffer.readu8(raw, i)), 255)], bit32.rshift(c, 8))
end
c = bit32.bxor(c, 0xFFFFFFFF)
if c ~= crc then
	return string.format("CRC mismatch: got %08x want %08x (len %d)", c, crc, len)
end
local text = buffer.readstring(raw, 8, len)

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
		local rightArm, leftArm
		for i, j in JOINTS do
			local p = Instance.new("Pose")
			p.Name = j
			p.CFrame = cf(nums(f[2 + i]))
			p.EasingStyle = Enum.PoseEasingStyle.Linear
			p.Parent = if j == "Handle" then rightArm else torso
			if j == "Right Arm" then
				rightArm = p
			elseif j == "Left Arm" then
				leftArm = p
			end
		end
		if f[9] and f[9] ~= "" then -- twin-sword style: the left sword (Motor6D "HandleL" on the Left Arm)
			local p = Instance.new("Pose")
			p.Name = "HandleL"
			p.CFrame = cf(nums(f[9]))
			p.EasingStyle = Enum.PoseEasingStyle.Linear
			p.Parent = leftArm
		end
		kf.Parent = kfs
	end
	if rootLine then
		local rm = Instance.new("StringValue")
		rm.Name = "RootMotion"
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
	local parent = game:GetService(parts[1])
	for i = 2, #parts - 1 do
		local f = parent:FindFirstChild(parts[i])
		if not f then
			f = Instance.new("Folder")
			f.Name = parts[i]
			f.Parent = parent
		end
		parent = f
	end
	local inst = parent:FindFirstChild(parts[#parts])
	if inst and inst.ClassName ~= cls then
		inst:Destroy()
		inst = nil
	end
	if not inst then
		inst = Instance.new(cls)
		inst.Name = parts[#parts]
	end
	inst.Source = body
	inst.Parent = parent
	return #body
end

local clips, scripts, cur = {}, {}, nil
local ROOT_NAME = "GreatSwordR6"
for _, line in string.split(text, "\n") do
	if string.sub(line, 1, 8) == "@@@ROOT " then
		ROOT_NAME = string.sub(line, 9)
	elseif string.sub(line, 1, 7) == "@@@SRC " then
		local rest = string.split(string.sub(line, 8), " ")
		cur = { src = true, cls = rest[1], path = rest[2], body = {} }
		table.insert(scripts, cur)
	elseif string.sub(line, 1, 4) == "@@@ " then
		cur = { header = string.sub(line, 5), keys = {} }
		table.insert(clips, cur)
	elseif cur and cur.src then
		table.insert(cur.body, line)
	elseif cur then
		local k = string.sub(line, 1, 2)
		if k == "k " then
			table.insert(cur.keys, line)
		elseif k == "r " then
			cur.root = line
		end
	end
end
local rootF = ServerStorage:FindFirstChild(ROOT_NAME)
if not rootF then
	rootF = Instance.new("Folder")
	rootF.Name = ROOT_NAME
	rootF.Parent = ServerStorage
end
local clipsFolder = rootF:FindFirstChild("Clips")
if not clipsFolder then
	clipsFolder = Instance.new("Folder")
	clipsFolder.Name = "Clips"
	clipsFolder.Parent = rootF
end
local nKeys = 0
for _, clip in clips do
	local parts = string.split(string.split(clip.header, "|")[1], "/")
	local parent = folderPath(clipsFolder, parts, #parts - 1)
	local old = parent:FindFirstChild(parts[#parts])
	if old then
		old:Destroy()
	end
	local kfs, nk = buildClip(clip.header, clip.keys, clip.root)
	kfs.Name = parts[#parts]
	kfs.Parent = parent
	nKeys += nk
end
local out = {}
for _, s in scripts do
	while #s.body > 0 and s.body[#s.body] == "" do
		table.remove(s.body)
	end
	table.insert(out, s.path .. "=" .. installScript(s.cls, s.path, table.concat(s.body, "\n") .. "\n"))
end
return string.format("installed %d clips (%d keys), scripts: %s", #clips, nKeys, table.concat(out, ", "))
