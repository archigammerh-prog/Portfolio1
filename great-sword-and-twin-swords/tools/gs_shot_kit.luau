--!nonstrict
-- Studio-only VFX/animation audit helpers (client): require(game.ReplicatedStorage.GSShotKit)() once per Play.
-- Locks the camera (BindToRenderStep after the camera), freezes VFX + anims + particles at a frame, places the
-- player on open ground and drives GSTestHook. Used with the MCP screen_capture (no camera arguments).
-- Note: the twin swords' M1 cancel is ~0.65 s; press combos >= 0.7 s apart in tests (0.42 s suits the great sword).
return function()
	local RS = game:GetService("RunService")
	assert(RS:IsStudio() and RS:IsClient(), "Studio client only")
	local p = game.Players.LocalPlayer
	local c = p.Character or p.CharacterAdded:Wait()
	local root = c:WaitForChild("HumanoidRootPart")
	local hum = c:WaitForChild("Humanoid")
	local cam = workspace.CurrentCamera
	pcall(function() RS:UnbindFromRenderStep("GSCamLock") end)
	RS:BindToRenderStep("GSCamLock", Enum.RenderPriority.Camera.Value + 1, function()
		if _G.CamCF then cam.CameraType = Enum.CameraType.Scriptable; cam.CFrame = _G.CamCF end
	end)
	local rt = workspace:WaitForChild("GreatSwordVFX")
	local hook = p.PlayerScripts:WaitForChild("GSTestHook")
	_G.Home = _G.Home or Vector3.new(-40, 3, 25)
	_G.Freeze = function(on)
		rt:SetAttribute("Paused", on)
		for _, t in hum:GetPlayingAnimationTracks() do t:AdjustSpeed(on and 0 or 1) end
		for _, d in workspace:GetDescendants() do if d:IsA("ParticleEmitter") then d.TimeScale = on and 0 or 1 end end
	end
	_G.View = function(view, dist, off)
		local pos = root.Position + (off or Vector3.zero)
		dist = dist or 1
		if view == "top" then
			_G.CamCF = CFrame.lookAt(pos + Vector3.new(0, 38 * dist, 0.01), pos)
		elseif view == "side" then
			_G.CamCF = CFrame.lookAt(pos + Vector3.new(0, 6, 24 * dist), pos + Vector3.new(0, 2, 0))
		elseif view == "back" then -- behind a player facing -X
			_G.CamCF = CFrame.lookAt(pos + Vector3.new(16 * dist, 7, 0), pos + Vector3.new(-6, 2, 0))
		else
			_G.CamCF = CFrame.lookAt(pos + Vector3.new(16, 10, 16) * dist, pos + Vector3.new(0, 2, 0))
		end
	end
	_G.Reset = function()
		_G.Freeze(false)
		root.CFrame = CFrame.new(_G.Home) * CFrame.Angles(0, math.rad(90), 0) -- faces -X
		task.wait(1.2)
	end
	_G.Move = function(kind, view, after, dist, off, arg)
		_G.Reset()
		_G.View(view, dist, off)
		task.spawn(function() hook:Invoke(kind, arg) end)
		task.wait(after); _G.Freeze(true)
		return after
	end
	_G.Combo = function(n, view, after, dist, off) -- n attacks 0.42 s apart, freeze `after` s after the last
		_G.Reset()
		_G.View(view, dist, off)
		for i = 1, n - 1 do hook:Invoke("attack"); task.wait(0.42) end
		hook:Invoke("attack")
		task.wait(after); _G.Freeze(true)
	end
	_G.Loco = function(sprint, secs, view, dist) -- walk (or sprint) toward -X, freeze after secs
		_G.Reset()
		hook:Invoke("sprint", sprint == true)
		local conn = RS.RenderStepped:Connect(function() hum:Move(Vector3.new(-1, 0, 0), false) end)
		local follow = RS.RenderStepped:Connect(function()
			if view then _G.View(view, dist) end
		end)
		task.wait(secs)
		_G.Freeze(true)
		conn:Disconnect(); follow:Disconnect(); hum:Move(Vector3.zero); hook:Invoke("sprint", false)
	end
	_G.Hook = hook
	return "ok"
end
