--!strict
--[[
	VFXRelay (server): lets a client tell everyone else "I cast <effect> on <targets>" so other players see it.
	VFX only - it never deals damage. Guard order (vault "Guard order for every remote"):
	rate limit -> shape -> bounds -> ownership -> act. Rejections are counted per reason, never logged one by one.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local VFX = ReplicatedStorage:WaitForChild("VFX")
local remotes = VFX:FindFirstChild("Remotes") or Instance.new("Folder")
remotes.Name = "Remotes"
remotes.Parent = VFX
local existing = remotes:FindFirstChild("Cast")
local cast: RemoteEvent = if existing and existing:IsA("RemoteEvent") then existing else Instance.new("RemoteEvent")
cast.Name = "Cast"
cast.Parent = remotes

local ALLOWED: { [string]: { range: number } } = {
	["Melee/M1_H1"] = { range = 14 }, ["Melee/M1_H2"] = { range = 14 }, ["Melee/M1_H3"] = { range = 18 },
	["Skills/SpiritVisionBurst"] = { range = 22 }, ["Skills/DivinationProbe"] = { range = 48 }, ["Skills/DangerSense"] = { range = 70 },
}
local MAX_TARGETS = 8
local RATE, BURST = 6, 8            -- tokens per second, bucket size (honest max is ~3/s)

local buckets: { [Player]: { tokens: number, t: number } } = {}
local rejected: { [string]: number } = {}
local function reject(reason: string) rejected[reason] = (rejected[reason] or 0) + 1 end

local function allow(p: Player): boolean
	local b = buckets[p]
	local now = os.clock()
	if not b then b = { tokens = BURST, t = now }; buckets[p] = b end
	b.tokens = math.min(BURST, b.tokens + (now - b.t) * RATE)
	b.t = now
	if b.tokens < 1 then return false end
	b.tokens -= 1
	return true
end

cast.OnServerEvent:Connect(function(player: Player, effect: any, targets: any, ...)
	-- 1. rate limit
	if not allow(player) then reject("rate") return end
	-- 2. shape
	if select("#", ...) > 0 or typeof(effect) ~= "string" or (targets ~= nil and typeof(targets) ~= "table") then reject("shape") return end
	-- 3. bounds
	if #effect > 64 then reject("bounds") return end
	local rule = ALLOWED[effect]
	if not rule then reject("effect") return end
	-- 4. ownership / state
	local char = player.Character
	if not char then reject("state") return end
	local rootInst = char:FindFirstChild("HumanoidRootPart")
	if not (rootInst and rootInst:IsA("BasePart")) then reject("state") return end
	local root = rootInst :: BasePart
	local clean: { Model } = {}
	if targets then
		local n = 0
		for _, m in targets do
			n += 1
			if n > MAX_TARGETS then break end
			if typeof(m) == "Instance" and m:IsA("Model") and m:IsDescendantOf(workspace) and m ~= char then
				local tr = (m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart) :: BasePart?
				if tr and (tr.Position - root.Position).Magnitude <= rule.range then table.insert(clean, m) end
			end
		end
	end
	-- 5. act: everyone else plays it (the caster already did, with no delay)
	for _, other in Players:GetPlayers() do
		if other ~= player then cast:FireClient(other, player, effect, clean) end
	end
end)

Players.PlayerRemoving:Connect(function(p) buckets[p] = nil end)
