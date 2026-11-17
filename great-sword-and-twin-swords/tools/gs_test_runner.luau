--!nocheck
-- Studio-only automated ability test for the great sword combat test (ReplicatedStorage.GSTestRunner, client side).
-- require(game.ReplicatedStorage.GSTestRunner).start(trials, onlyList?) ; progress and results in _G.GSTest.
-- Each trial: random spot around a random dummy (2.5..12 studs), random body facing, random camera yaw (or looking
-- at the dummy), optionally a held move direction, then the ability through PlayerScripts.GSTestHook (the same code as
-- the keys). Checks: the action ends in time, AutoRotate / WalkSpeed / root mover are restored, the body stays on the
-- floor and is not flung, no script errors, predicted hits == server hits, VFX instances do not leak.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local LogService = game:GetService("LogService")
local Workspace = game:GetService("Workspace")

local R = {}
local DIRS = { "F_0", "F_L_45", "L_90", "B_L_45", "B_180", "B_R_45", "R_90", "F_R_45" }
local EXPECT = { M1 = 6, RunAttack = 2.5, Launcher = 2.5, Tornado = 3.5, Dodge = 1.6, Roll = 2.2, Block = 2.0, Buff = 2.5, Jump = 3 }
R.ABILITIES = { "M1", "RunAttack", "Launcher", "Tornado", "Dodge", "Roll", "Block", "Buff", "Jump" }

local function wait(t)
	local t0 = os.clock()
	while os.clock() - t0 < t do
		RunService.Heartbeat:Wait()
	end
end

function R.run(trials, only)
	local G = _G.GSTest
	local player = Players.LocalPlayer
	local char = player.Character or player.CharacterAdded:Wait()
	local hum = char:WaitForChild("Humanoid")
	local root = char:WaitForChild("HumanoidRootPart")
	local hook = player:WaitForChild("PlayerScripts"):WaitForChild("GSTestHook")
	local arena = Workspace:WaitForChild("GreatSwordArena")
	local vfx = Workspace:FindFirstChild("GreatSwordVFX")
	local cam = Workspace.CurrentCamera
	local rng = Random.new(20261116)

	local errors = {}
	local logConn = LogService.MessageOut:Connect(function(msg, typ)
		if (typ == Enum.MessageType.MessageError or typ == Enum.MessageType.MessageWarning)
			and not string.find(msg, "ContentId", 1, true) and not string.find(msg, "Assistant", 1, true) then
			table.insert(errors, msg)
		end
	end)
	local serverHits, blockHits = 0, 0
	local conns = {}
	local dummies = {}
	for _, m in arena:GetChildren() do
		if m:IsA("Model") and m:FindFirstChild("HumanoidRootPart") then
			table.insert(conns, m:GetAttributeChangedSignal("HitAt"):Connect(function() serverHits += 1 end))
			table.insert(conns, m:GetAttributeChangedSignal("BlockHitAt"):Connect(function() blockHits += 1 end))
			if not m:GetAttribute("Sparring") then
				table.insert(dummies, m)
			end
		end
	end
	local vfxStart = vfx and #vfx:GetDescendants() or 0
	local list = only or R.ABILITIES

	G.total = #list * trials
	for _, ab in list do
		local res = { trials = 0, ok = 0, issues = {}, maxDur = 0, hitsPred = 0, hitsServer = 0, mismatches = 0, maxSpeed = 0 }
		G.results[ab] = res
		for i = 1, trials do
			G.current = ab .. " #" .. i
			-- reset: stand still, idle
			hook:Invoke("sprint", false)
			hook:Invoke("block", false)
			wait(0.15)
			local d = dummies[rng:NextInteger(1, #dummies)]
			local dpos = d.HumanoidRootPart.Position
			local th = rng:NextNumber(0, math.pi * 2)
			local dist = rng:NextNumber(2.5, 12)
			local pos = Vector3.new(dpos.X + math.cos(th) * dist, 3, dpos.Z + math.sin(th) * dist)
			local yaw = rng:NextNumber(0, math.pi * 2)
			root.AssemblyLinearVelocity = Vector3.zero
			root.CFrame = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
			cam.CameraType = Enum.CameraType.Scriptable
			local camYaw = if rng:NextNumber() < 0.6 then nil else rng:NextNumber(0, math.pi * 2)
			local camLook = camYaw and Vector3.new(math.cos(camYaw), -0.35, math.sin(camYaw)) or (dpos - pos + Vector3.new(0, -2, 0))
			cam.CFrame = CFrame.lookAt(pos - camLook.Unit * 12 + Vector3.new(0, 4, 0), pos)
			wait(0.3)
			local s0 = hook:Invoke("state")
			local p0, h0 = s0.predicted, serverHits + blockHits
			local e0 = #errors
			local t0 = os.clock()
			local maxSpeed = 0
			local speedConn = RunService.Heartbeat:Connect(function()
				local v = root.AssemblyLinearVelocity.Magnitude
				if v > maxSpeed then maxSpeed = v end
			end)
			local started = true
			if ab == "M1" then
				for _ = 1, 4 do
					hook:Invoke("attack")
					wait(0.2)
				end
				-- keep pressing on the cancel points until the 4th swing plays
				local tEnd = os.clock() + 5
				while os.clock() < tEnd do
					local s = hook:Invoke("state")
					if s.action == "M1_4" then
						break
					end
					if not s.action then
						hook:Invoke("attack")
					end
					wait(0.1)
					hook:Invoke("attack")
				end
			elseif ab == "RunAttack" then
				hook:Invoke("sprint", true)
				local look = (root.CFrame.LookVector * Vector3.new(1, 0, 1)).Unit
				for _ = 1, 6 do
					root.AssemblyLinearVelocity = look * 22
					RunService.Heartbeat:Wait()
				end
				root.AssemblyLinearVelocity = look * 22 -- same frame as the press (the Humanoid brakes between frames)
				hook:Invoke("attack")
				hook:Invoke("sprint", false)
				local s = hook:Invoke("state")
				started = s.action == "RunAttack"
			elseif ab == "Launcher" then
				hook:Invoke("launcher")
			elseif ab == "Tornado" then
				hook:Invoke("tornado")
			elseif ab == "Dodge" or ab == "Roll" then
				hook:Invoke(string.lower(ab), DIRS[(i - 1) % 8 + 1])
			elseif ab == "Block" then
				hook:Invoke("block", true)
				wait(0.7)
				local s = hook:Invoke("state")
				started = s.blocking == true and char:GetAttribute("Blocking") == true
				hook:Invoke("block", false)
			elseif ab == "Buff" then
				hook:Invoke("buff")
			elseif ab == "Jump" then
				local tg = os.clock() + 1 -- the teleport can leave the body a hair above the floor: jump once it lands
				while hum.FloorMaterial == Enum.Material.Air and os.clock() < tg do
					RunService.Heartbeat:Wait()
				end
				-- ChangeState, not hum.Jump: the default control script resets Jump every frame, so a scripted Jump flag
				-- races it and is lost about 1 time in 3 (12/12 real Space presses jumped)
				hum:ChangeState(Enum.HumanoidStateType.Jumping)
				wait(0.2)
				started = hum:GetState() == Enum.HumanoidStateType.Jumping or hum:GetState() == Enum.HumanoidStateType.Freefall
			end
			-- wait for the end
			local limit = EXPECT[ab]
			local stuck = false
			while true do
				local s = hook:Invoke("state")
				local st = hum:GetState()
				local busy = s.action ~= nil or s.blocking or st == Enum.HumanoidStateType.Freefall or st == Enum.HumanoidStateType.Jumping
				if not busy then break end
				if os.clock() - t0 > limit then
					stuck = true
					break
				end
				RunService.Heartbeat:Wait()
			end
			local dur = os.clock() - t0
			wait(0.45) -- late server hits
			speedConn:Disconnect()
			hook:Invoke("sprint", false)
			local s1 = hook:Invoke("state")
			local pred = s1.predicted - p0
			local srv = serverHits + blockHits - h0
			local p = root.Position
			local issues = {}
			if not started then table.insert(issues, "did not start") end
			if stuck then table.insert(issues, ("stuck > %.1fs (action %s)"):format(limit, tostring(s1.action))) end
			if s1.autoRotate ~= true then table.insert(issues, "AutoRotate left off") end
			if s1.mover then table.insert(issues, "root mover left on") end
			if not s1.action and not s1.blocking and math.abs((s1.walkSpeed or 0) - 13) > 0.01 then
				table.insert(issues, "WalkSpeed " .. tostring(s1.walkSpeed))
			end
			if p.Y < 2 or p.Y > 9 or p.X ~= p.X then table.insert(issues, ("bad height %.2f"):format(p.Y)) end
			if maxSpeed > 90 then table.insert(issues, ("flung %.0f studs/s"):format(maxSpeed)) end
			if #errors > e0 then table.insert(issues, "error: " .. errors[#errors]) end
			if pred ~= srv and (ab == "M1" or ab == "RunAttack" or ab == "Launcher" or ab == "Tornado") then
				table.insert(issues, ("hits predicted %d vs server %d"):format(pred, srv))
				res.mismatches += 1
			end
			res.trials += 1
			res.hitsPred += pred
			res.hitsServer += srv
			res.maxDur = math.max(res.maxDur, dur)
			res.maxSpeed = math.max(res.maxSpeed, maxSpeed)
			if #issues == 0 then
				res.ok += 1
			else
				table.insert(res.issues, ("#%d d=%.1f th=%.0f yaw=%.0f cam=%s: %s"):format(i, dist, math.deg(th), math.deg(yaw),
					camYaw and tostring(math.floor(math.deg(camYaw))) or "dummy", table.concat(issues, "; ")))
			end
			G.done += 1
		end
	end
	logConn:Disconnect()
	for _, c in conns do c:Disconnect() end
	wait(2.5)
	G.vfxStart, G.vfxEnd = vfxStart, vfx and #vfx:GetDescendants() or 0
	G.errors = errors
	cam.CameraType = Enum.CameraType.Custom
end

function R.start(trials, only)
	_G.GSTest = { state = "running", done = 0, total = 0, results = {}, current = "" }
	task.spawn(function()
		local ok, err = pcall(R.run, trials or 50, only)
		_G.GSTest.state = ok and "done" or ("error: " .. tostring(err))
	end)
	return "started"
end

function R.report()
	local G = _G.GSTest
	if not G then return "no test" end
	local out = { ("%s %d/%d now %s"):format(G.state, G.done, G.total, G.current or "") }
	for _, ab in R.ABILITIES do
		local r = G.results[ab]
		if r then
			table.insert(out, ("%s: ok %d/%d, hits pred %d server %d, mismatches %d, max %.2fs, max speed %.0f"):format(
				ab, r.ok, r.trials, r.hitsPred, r.hitsServer, r.mismatches, r.maxDur, r.maxSpeed))
			for k = 1, math.min(6, #r.issues) do
				table.insert(out, "   " .. r.issues[k])
			end
			if #r.issues > 6 then table.insert(out, ("   ... %d more"):format(#r.issues - 6)) end
		end
	end
	if G.vfxEnd then table.insert(out, ("vfx descendants %d -> %d"):format(G.vfxStart, G.vfxEnd)) end
	if G.errors and #G.errors > 0 then table.insert(out, "errors: " .. table.concat(G.errors, " | "):sub(1, 600)) end
	return table.concat(out, "\n")
end

return R
