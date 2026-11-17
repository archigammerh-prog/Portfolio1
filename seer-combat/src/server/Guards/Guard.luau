--!strict
-- Remote guard (Roblox 3D Vault "Guard order for every remote"):
--   1 rate limit (first, before any lookup) -> 2 shape -> 3 bounds -> 4 ownership/state -> 5 lock/act.
-- Token buckets are keyed only by fixed action names, sized at ~2x the fastest honest use with bursts for
-- mobile lag flushes. Rejections are counted per player and reason; never warn-log each one, never kick.

local Players = game:GetService("Players")

local Guard = {}

type Bucket = { tokens: number, last: number }
type Limit = { cap: number, rate: number } -- rate = tokens per second

local LIMITS: { [string]: Limit } = {
	M1 = { cap = 4, rate = 4.5 }, -- fastest honest chain ~2.4/s
	Dash = { cap = 2, rate = 1 }, -- cooldown 2 s
	Skill = { cap = 3, rate = 2 },
	Unknown = { cap = 2, rate = 0.5 },
}

local buckets: { [Player]: { [string]: Bucket } } = {}
local rejections: { [Player]: { [string]: number } } = {}

function Guard.isAction(action: any): boolean
	return type(action) == "string" and LIMITS[action] ~= nil and action ~= "Unknown"
end

-- Step 1. `action` must already be one of the fixed names (use "Unknown" otherwise).
function Guard.rate(player: Player, action: string): boolean
	local limit = LIMITS[action] or LIMITS.Unknown
	local per = buckets[player]
	if not per then
		per = {}
		buckets[player] = per
	end
	local now = os.clock()
	local b = per[action]
	if not b then
		b = { tokens = limit.cap, last = now }
		per[action] = b
	end
	b.tokens = math.min(limit.cap, b.tokens + (now - b.last) * limit.rate)
	b.last = now
	if b.tokens < 1 then
		return false
	end
	b.tokens -= 1
	return true
end

function Guard.reject(player: Player, reason: string)
	local per = rejections[player]
	if not per then
		per = {}
		rejections[player] = per
	end
	per[reason] = (per[reason] or 0) + 1
end

function Guard.rejectionsOf(player: Player): { [string]: number }
	return rejections[player] or {}
end

-- Step 2/3 helpers -------------------------------------------------------------------------------------
function Guard.finite(x: any): boolean
	return type(x) == "number" and x == x and math.abs(x) ~= math.huge
end

function Guard.integerIn(x: any, lo: number, hi: number): boolean
	return Guard.finite(x) and x % 1 == 0 and x >= lo and x <= hi
end

-- A direction from the client: finite, horizontal-ish, normalised here (never trusted as-is).
function Guard.direction(v: any): Vector3?
	if typeof(v) ~= "Vector3" then
		return nil
	end
	if not (Guard.finite(v.X) and Guard.finite(v.Y) and Guard.finite(v.Z)) then
		return nil
	end
	local flat = Vector3.new(v.X, 0, v.Z)
	if flat.Magnitude < 1e-3 or flat.Magnitude > 2 then
		return nil
	end
	return flat.Unit
end

-- A target the client points at: a live Humanoid model in the Workspace, not the caller's own character.
function Guard.targetModel(player: Player, v: any): Model?
	if typeof(v) ~= "Instance" or not v:IsA("Model") then
		return nil
	end
	if v == player.Character or not v:IsDescendantOf(workspace) then
		return nil
	end
	local hum = v:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return nil
	end
	return v
end

Players.PlayerRemoving:Connect(function(player)
	buckets[player] = nil
	rejections[player] = nil
end)

return Guard
