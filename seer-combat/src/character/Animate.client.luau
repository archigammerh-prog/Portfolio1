--!strict
-- Replaces Roblox's default Animate script (same name in StarterCharacterScripts) with the Seer locomotion
-- layer. All logic lives in PlayerScripts.Client.Seer.Locomotion so the combat controllers share its state.

local Players = game:GetService("Players")

local client = Players.LocalPlayer:WaitForChild("PlayerScripts"):WaitForChild("Client")
local Locomotion = require(client:WaitForChild("Seer"):WaitForChild("Locomotion") :: ModuleScript)

local character = script.Parent :: Model
local stop = Locomotion.start(character)

character.AncestryChanged:Connect(function(_, parent)
	if parent == nil then
		stop()
	end
end)
