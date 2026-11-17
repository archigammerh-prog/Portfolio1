--!strict
-- Every remote of the Seer kit, created on the server from this one list (vault "Guard order for every
-- remote"). Clients wait for them. Payload rules:
--   Intent  (client -> server): ("M1", stepHint) | ("Dash", direction) | ("Skill", skillId, target?)
--   (Sprint and walk are client-owned movement; the server only bounds the dash distance.)
--   FX      (server -> clients): (kind, ...) visuals and private reveals; the server never renders VFX.
-- Intents carry intent and target only, never damage, origin or hit lists.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = {}

Remotes.Names = {
	Intent = "SeerIntent",
	FX = "SeerFX",
}
-- Honeypot: nothing legitimate fires it; the server logs and counts every call.
Remotes.Honeypot = "AdminGrantItem"

local FOLDER = "SeerNet"

function Remotes.create(): Folder
	assert(RunService:IsServer(), "Remotes.create is server only")
	-- fwjelaa-ignore: findfirstchild-chain (result is nil-checked on the next line; `::` is a type cast)
	local folder = ReplicatedStorage:FindFirstChild(FOLDER) :: Folder?
	if not folder then
		local f = Instance.new("Folder")
		f.Name = FOLDER
		f.Parent = ReplicatedStorage
		folder = f
	end
	local root = folder :: Folder
	for _, name in { Remotes.Names.Intent, Remotes.Names.FX, Remotes.Honeypot } do
		if not root:FindFirstChild(name) then
			local r = Instance.new("RemoteEvent")
			r.Name = name
			r.Parent = root
		end
	end
	return root
end

function Remotes.get(name: string): RemoteEvent
	local folder = ReplicatedStorage:WaitForChild(FOLDER)
	return folder:WaitForChild(name) :: RemoteEvent
end

return Remotes
