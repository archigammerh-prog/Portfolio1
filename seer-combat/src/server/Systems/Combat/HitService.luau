--!strict
-- Server hit detection: one spatial query at the swing's hit time (never Touched), cone test against each
-- Humanoid model's root, one hit per model per swing, PvP lag compensation by rewinding player targets up to
-- 250 ms from a 20 Hz position history (vault "Melee combat frame data", "Server combat system rules").

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage").Shared
local Frames = require(Shared.Config.Seer.SeerFrames)
local Shapes = require(Shared.Combat.Shapes)
local Status = require(Shared.Combat.Status)

local HitService = {}

local SAMPLE_DT = 0.05
local SAMPLES = 12 -- 0.6 s of history, more than the 0.25 s rewind cap

type Ring = { pos: { Vector3 }, t: { number }, head: number }
local history: { [Model]: Ring } = setmetatable({}, { __mode = "k" }) :: any
local acc = 0

RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < SAMPLE_DT then
		return
	end
	acc = 0
	local now = Status.now()
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if char and root and root:IsA("BasePart") then
			local ring = history[char]
			if not ring then
				ring = { pos = {}, t = {}, head = 0 }
				history[char] = ring
			end
			ring.head = ring.head % SAMPLES + 1
			ring.pos[ring.head] = root.Position
			ring.t[ring.head] = now
		end
	end
end)

-- Position of a player character at server time `at` (nearest sample), or nil when there is no history.
local function positionAt(model: Model, at: number): Vector3?
	local ring = history[model]
	if not ring then
		return nil
	end
	local best: Vector3? = nil
	local bestErr = math.huge
	for i = 1, SAMPLES do
		local t = ring.t[i]
		if t then
			local err = math.abs(t - at)
			if err < bestErr then
				bestErr = err
				best = ring.pos[i]
			end
		end
	end
	return best
end

export type Target = { model: Model, humanoid: Humanoid, root: BasePart }

local function humanoidModels(center: Vector3, radius: number, exclude: { Instance }): { Target }
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	local found: { Target } = {}
	local seen: { [Model]: boolean } = {}
	for _, part in Workspace:GetPartBoundsInRadius(center, radius, params) do
		local model = part:FindFirstAncestorOfClass("Model")
		while model and not model:FindFirstChildOfClass("Humanoid") do
			model = model:FindFirstAncestorOfClass("Model")
		end
		if model and not seen[model] then
			seen[model] = true
			local hum = model:FindFirstChildOfClass("Humanoid")
			local root = model:FindFirstChild("HumanoidRootPart")
			if hum and hum.Health > 0 and root and root:IsA("BasePart") then
				table.insert(found, { model = model, humanoid = hum, root = root })
			end
		end
	end
	return found
end
HitService.humanoidModels = humanoidModels

-- Cone query for a melee swing. `rewind` = seconds to look back for player targets (clamped).
function HitService.cone(attacker: Model, origin: CFrame, reach: number, halfAngle: number, rewind: number): { Target }
	local net = Frames.Net
	local extra = net.targetRadius + net.reachGrace
	local candidates = humanoidModels(origin.Position, reach + extra + 2, { attacker })
	local hits: { Target } = {}
	local back = math.clamp(rewind, 0, net.rewindCap)
	local now = Status.now()
	for _, c in candidates do
		local ok = Shapes.inCone(origin, reach, halfAngle, c.root.Position, extra)
		if not ok and back > 0 and Players:GetPlayerFromCharacter(c.model) then
			local past = positionAt(c.model, now - back)
			ok = past ~= nil and Shapes.inCone(origin, reach, halfAngle, past, extra)
		end
		if ok then
			table.insert(hits, c)
		end
	end
	return hits
end

function HitService.radius(attacker: Model, center: Vector3, radius: number): { Target }
	local extra = Frames.Net.targetRadius
	local out: { Target } = {}
	for _, c in humanoidModels(center, radius + extra + 2, { attacker }) do
		if Shapes.inRadius(center, radius, c.root.Position, extra) then
			table.insert(out, c)
		end
	end
	return out
end

-- Line of sight between two points, ignoring characters (used by Divination Probe).
function HitService.lineOfSight(from: Vector3, to: Vector3, ignore: { Instance }): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	return Workspace:Raycast(from, to - from, params) == nil
end

-- One-way latency estimate for a player (round trip / 2, clamped).
function HitService.oneWay(player: Player): number
	return math.clamp(player:GetNetworkPing() / 2, 0, Frames.Net.oneWayCap)
end

return HitService
