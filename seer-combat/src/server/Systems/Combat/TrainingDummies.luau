--!strict
-- Studio-only R6 training dummies for testing the Seer kit (never runs in a live server).
-- One dummy is "hostile" (TargetUserId = first player) so Danger Sense shows red and blue together.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local TrainingDummies = {}

local SPOTS = {
	CFrame.new(0, 4, -18),
	CFrame.new(8, 4, -22),
	CFrame.new(-8, 4, -22),
}

local function spawnAt(cf: CFrame, index: number, folder: Folder)
	local desc = Instance.new("HumanoidDescription")
	local ok, model = pcall(Players.CreateHumanoidModelFromDescription, Players, desc, Enum.HumanoidRigType.R6)
	if not ok or not model then
		warn("TrainingDummies: could not build a dummy: " .. tostring(model))
		return
	end
	model.Name = "SeerDummy" .. index
	model:PivotTo(cf)
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.MaxHealth = 200
		hum.Health = 200
		hum.WalkSpeed = 0
		hum.Died:Connect(function()
			task.delay(3, function()
				model:Destroy()
				spawnAt(cf, index, folder)
			end)
		end)
	end
	if index == 1 then
		local first = Players:GetPlayers()[1]
		if first then
			model:SetAttribute("TargetUserId", first.UserId)
		end
	end
	model.Parent = folder
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		root:SetNetworkOwner(nil)
	end
end

function TrainingDummies.Start()
	if not RunService:IsStudio() then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "SeerDummies"
	folder.Parent = Workspace
	for i, cf in SPOTS do
		spawnAt(cf, i, folder)
	end
	-- In Play Solo the server starts before the player joins: mark dummy 1 hostile once someone arrives.
	Players.PlayerAdded:Connect(function(player)
		local d1 = folder:FindFirstChild("SeerDummy1")
		if d1 and d1:GetAttribute("TargetUserId") == nil then
			d1:SetAttribute("TargetUserId", player.UserId)
		end
	end)
end

return TrainingDummies
