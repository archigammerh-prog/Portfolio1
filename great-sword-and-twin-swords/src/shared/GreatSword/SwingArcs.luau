--!strict
--[[
	Blade paths for the slash VFX, computed from the INSTALLED clips (ReplicatedStorage.GreatSwordAnims), so the
	slashes always match the animation that actually plays, whatever version is installed.

	SwingArcs[moveKey] -> arcs of the great sword (kept for old callers); SwingArcs.get(style, moveKey) -> arcs of that
	combat style. Each arc = { t = {number}, tip = {Vector3}, root = {Vector3}, side = "R" | "L" }: one per hit window
	of the style's MoveData move, per sword that leads it. Great sword: the right sword only. Twin swords: the move's
	`sides` say which sword leads each window ("R" purple fire, "L" red ice, "B" both: one arc per sword). Tip and
	root = the blade tip / blade root in HumanoidRootPart space, sampled at 60 Hz from 0.05 s before the window to its
	end. Windows where the tip moves less than 2.5 studs are dropped. Built lazily on first use and cached.
	(tools/swing_arcs.py does the same offline from the .r6.json files, for checking.)
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MoveData = require(script.Parent:WaitForChild("MoveData")) :: any

local SWORD_SCALE = 2.5 -- the claymore is scaled 2.5x about the grip (tools/setup_claymore.luau)
local BLADE = { -- per style: tip / blade root along the Handle's +Y (studs from the grip)
	GreatSword = { tip = 3.75 * SWORD_SCALE, root = 0.75 * SWORD_SCALE },
	TwinSword = { tip = 8.2, root = 1.2 }, -- dancer swords shown 2x: 9.2 studs pommel..tip, grip at 0.92
}
local HZ = 60
-- standard R6 joints (Part1 = Part0 * C0 * Transform * C1:Inverse())
local ROOT_C = CFrame.new(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0) -- RootJoint C0 = C1
local RS_C0 = CFrame.new(1, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0)
local RS_C1 = CFrame.new(-0.5, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0)
local LS_C0 = CFrame.new(-1, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0)
local LS_C1 = CFrame.new(0.5, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0)
local HANDLE_C0 = CFrame.new(0, -1, 0)

type Key = { time: number, torso: CFrame, arm: CFrame, handle: CFrame, armL: CFrame, handleL: CFrame }

local function keysOf(kfs: KeyframeSequence): { Key }
	local keys: { Key } = {}
	for _, kf in kfs:GetKeyframes() do
		if kf:IsA("Keyframe") then
			local function pose(name: string): CFrame
				local p = kf:FindFirstChild(name, true)
				return (p and p:IsA("Pose")) and p.CFrame or CFrame.identity
			end
			table.insert(keys, {
				time = kf.Time,
				torso = pose("Torso"),
				arm = pose("Right Arm"),
				handle = pose("Handle"),
				armL = pose("Left Arm"),
				handleL = pose("HandleL"),
			})
		end
	end
	table.sort(keys, function(a, b)
		return a.time < b.time
	end)
	return keys
end

-- blade tip and root (HRP space) of one sword at clip time t, linear between keyframes (clips are baked at 30-60 Hz)
local function bladeAt(keys: { Key }, t: number, left: boolean, tipLen: number, rootLen: number): (Vector3, Vector3)
	local a, b, f = keys[1], keys[1], 0
	if t >= keys[#keys].time then
		a, b = keys[#keys], keys[#keys]
	elseif t > keys[1].time then
		for i = 2, #keys do
			if keys[i].time >= t then
				a, b = keys[i - 1], keys[i]
				f = (t - a.time) / math.max(1e-6, b.time - a.time)
				break
			end
		end
	end
	local torso = ROOT_C * a.torso:Lerp(b.torso, f) * ROOT_C:Inverse()
	local handle
	if left then
		local arm = torso * LS_C0 * a.armL:Lerp(b.armL, f) * LS_C1:Inverse()
		handle = arm * HANDLE_C0 * a.handleL:Lerp(b.handleL, f)
	else
		local arm = torso * RS_C0 * a.arm:Lerp(b.arm, f) * RS_C1:Inverse()
		handle = arm * HANDLE_C0 * a.handle:Lerp(b.handle, f)
	end
	return handle * Vector3.new(0, tipLen, 0), handle * Vector3.new(0, rootLen, 0)
end

local function build(style: string, moveKey: string): { any }?
	local st = MoveData.For(style)
	local move = st.Moves[moveKey]
	local anims = ReplicatedStorage:FindFirstChild("GreatSwordAnims")
	local kfs = move and anims and anims:FindFirstChild(move.clip)
	if not (kfs and kfs:IsA("KeyframeSequence")) then
		return nil
	end
	local keys = keysOf(kfs)
	if #keys < 2 then
		return nil
	end
	local blade = BLADE[style] or BLADE.GreatSword
	local L = keys[#keys].time
	local arcs = {}
	for wi, w in move.hits do
		local side = (move.sides and move.sides[wi]) or "R"
		local swords = if side == "B" then { "R", "L" } else { side }
		for _, sw in swords do
			local t0, t1 = math.max(0, w[1] - 0.05), math.min(L, w[2])
			local n = math.max(2, math.floor((t1 - t0) * HZ + 0.5) + 1)
			local arc = { t = {}, tip = {}, root = {}, side = sw, window = wi }
			local length = 0
			for i = 1, n do
				local t = t0 + (t1 - t0) * (i - 1) / (n - 1)
				local tip, root = bladeAt(keys, t, sw == "L", blade.tip, blade.root)
				if i > 1 then
					length += (tip - arc.tip[i - 1]).Magnitude
				end
				arc.t[i], arc.tip[i], arc.root[i] = t, tip, root
			end
			if length >= 2.5 then
				table.insert(arcs, arc)
			end
		end
	end
	return arcs
end

local cache: { [string]: any } = {}
local function get(style: string?, moveKey: string): any
	local s = if style and MoveData.Styles[style] then style else "GreatSword"
	local id = s .. "/" .. moveKey
	local v = cache[id]
	if v == nil then
		v = build(s, moveKey)
		if v then
			cache[id] = v -- not cached while the clips are still missing
		end
	end
	return v
end

return setmetatable({ get = get }, {
	__index = function(_, moveKey: string)
		return get("GreatSword", moveKey)
	end,
}) :: any
