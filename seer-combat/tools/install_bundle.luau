-- Installs build/SeerLab.bundle.txt into the open place (Edit mode, run through the Studio MCP execute_luau).
-- Opens a file picker (StudioService:PromptImportFile); the install runs in the background and reports in
-- _G.SeerInstall. Creates each script where Rojo would (default.project.json), decodes the animation pack with
-- the vault skill's ServerStorage.AnimPackLoader and copies the Seer clips to ReplicatedStorage.SeerAnims
-- (client temp ids for Studio playtests). Re-running replaces the same instances.
local StudioService = game:GetService("StudioService")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

_G.SeerInstall = { state = "waiting for file" }

local function resolve(path: string, className: string): Instance
	local parts = string.split(path, "/")
	local node: Instance = game:GetService(parts[1])
	for i = 2, #parts - 1 do
		local child = node:FindFirstChild(parts[i])
		if not child then
			child = Instance.new("Folder")
			child.Name = parts[i]
			child.Parent = node
		end
		node = child :: Instance
	end
	local name = parts[#parts]
	local old = node:FindFirstChild(name)
	if old and old.ClassName ~= className then
		old:Destroy()
		old = nil
	end
	local inst = old or Instance.new(className)
	inst.Name = name
	if not old then
		inst.Parent = node
	end
	return inst
end

task.spawn(function()
	local ok, err = pcall(function()
		local file = StudioService:PromptImportFile({ "txt" })
		if not file then
			_G.SeerInstall = { state = "cancelled" }
			return
		end
		_G.SeerInstall = { state = "installing" }
		local text = "\n" .. file:GetBinaryContents()
		local rec = ChangeHistoryService:TryBeginRecording("Install SeerLab")
		local made, anims = {}, nil
		for i, block in string.split(text, "\n@@@ ") do
			if i > 1 then
				local nl = string.find(block, "\n", 1, true) :: number
				local header = string.sub(block, 1, nl - 1)
				local src = string.sub(block, nl + 1)
				local className, path = string.match(header, "^(%S+) (.+)$")
				if className == "AnimPack" then
					anims = src
				elseif className and path then
					local inst = resolve(path, className) :: any
					inst.Source = src
					table.insert(made, path)
				end
			end
		end
		local animReport = {}
		if anims then
			local loader = require(ServerStorage:WaitForChild("AnimPackLoader")) :: any
			animReport = loader(anims)
			local dest = ReplicatedStorage:FindFirstChild("SeerAnims") or Instance.new("Folder")
			dest.Name = "SeerAnims"
			dest.Parent = ReplicatedStorage
			dest:ClearAllChildren()
			for _, line in animReport do
				local name = string.match(line, "^(.-):")
				local kfs = ServerStorage.Animations:FindFirstChild(name)
				if kfs then
					kfs:Clone().Parent = dest
				end
			end
		end
		if rec then
			ChangeHistoryService:FinishRecording(rec, Enum.FinishRecordingOperation.Commit)
		end
		_G.SeerInstall = { state = "done", scripts = made, anims = animReport }
	end)
	if not ok then
		_G.SeerInstall = { state = "error", err = tostring(err) }
	end
end)

return "file picker opened: choose build/SeerLab.bundle.txt"
