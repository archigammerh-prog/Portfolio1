--!strict
--[[
VFXController: generic, data-driven, frame-accurate VFX player. Client only. Shared by every effect;
each effect only ships its timeline (data). Improve this file in the skill, not per effect.

	local fx = VFXController.new(effectFolder, timeline, { poolSize = 3 })
	local handle = fx:Play(originCFrame, { tracks = { attackTrack } })   -- tracks freeze during hit-stop
	handle.Stop()     -- optional early stop; pieces go back to the pool
	fx:Destroy()      -- unbinds the render step, restores the camera, frees the pool

Vault rules built in: pooled pieces (no clone/Destroy per cast); one clock on the render step (no task.wait),
frozen during hit-stop together with particles (TimeScale) and animation tracks; flashes counted in rendered
frames, at most 3 per second across all effects, skipped with reduced motion; shake starts when the freeze
ends; hit-stop budget 140 ms per rolling 0.6 s; Emit counts scaled by detail (touch 0.6).

Template CFrames inside the effect folder are offsets from the origin passed to Play.

Timeline module (frames at timeline.fps, default 60):
{
	fps = 60,
	events = {
		{ f = 0,  kind = "emit",    path = "Particles/Charge" },   -- every emitter under path: Emit(EmitCount) after EmitDelay s
		{ f = 0,  kind = "enable",  path = "Particles/Aura", on = true },        -- emitters, beams, trails, lights
		{ f = 10, kind = "mesh",    path = "Meshes/SlashArc", dur = 8,
		  offset = CFrame.new(0, 1, -2), offsetTo = CFrame.new(0, 1, -4),       -- from the origin
		  scale = { 0.6, 1.2 }, transparency = { 0, 1 }, ease = "Quint", dir = "Out",
		  spin = Vector3.new(0, 720, 0) },                                       -- deg/s on local axes
		{ f = 12, kind = "tween",   path = "Particles/Core/Flash", dur = 10,
		  props = { Brightness = { 8, 0 } }, ease = "Quad", dir = "Out" },      -- number/Vector3/Color3/UDim2/CFrame
		{ f = 12, kind = "scroll",  path = "Meshes/SlashArc/Energy", dur = 20, speed = Vector2.new(-6, 0) }, -- Texture studs/s; Beam: TextureSpeed = speed.X
		{ f = 12, kind = "sound",   path = "Sounds/Boom", timePosition = 0 },
		{ f = 8,  kind = "sweep",   path = "Particles/Arc/Slash", dur = 3 },       -- reveal a beam crescent Seg01..N
		{ f = 11, kind = "fade",    path = "Particles/Arc", dur = 10, from = 0, to = 1 }, -- beams keep their gradient
		{ f = 12, kind = "text",    path = "Particles/Num/Damage/Label", var = "damage" }, -- Play(o, { vars = { damage = 136.5 } })
		{ f = 12, kind = "hitstop", ms = 66 },
		{ f = 12, kind = "flash",   path = "Screen/ImpactFlash", frames = 2 },  -- rendered frames
		{ f = 12, kind = "fov",     add = 12, attack = 3, release = 12 },        -- frames
		{ f = 12, kind = "shake",   trauma = 0.5, freq = 18, decay = 2.2, amp = 1.5 }, -- amp in degrees
	},
}
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")

export type Event = { [string]: any }
export type Timeline = { fps: number?, events: { Event } }
export type Options = { poolSize: number?, detail: number? }
export type PlayOptions = { tracks: { AnimationTrack }?, vars: { [string]: any }? }
export type Handle = { Stop: () -> () }

type Anim = { start: number, dur: number, update: (alpha: number, elapsed: number, dt: number) -> () }
type Slot = {
	root: Folder,
	baseCF: { [BasePart]: CFrame },
	emitters: { ParticleEmitter },
	busy: boolean,
}
type Run = {
	slot: Slot,
	origin: CFrame,
	t: number,
	nextIdx: number,
	endTime: number,
	freezeLeft: number,
	anims: { Anim },
	pendingEmits: { { at: number, emitter: ParticleEmitter, count: number } },
	pendingShakes: { Event },
	touched: { [Instance]: { [string]: any } },
	tracks: { AnimationTrack },
	trackSpeeds: { [AnimationTrack]: number },
	flashes: { { inst: Instance, home: Instance, left: number } },
	vars: { [string]: any },
	stopped: boolean,
}

-- Module-wide comfort and budget state (shared by every effect on this client)
local FLASH_WINDOW, MAX_FLASHES = 1.0, 3
local STOP_WINDOW, STOP_BUDGET = 0.6, 0.140
local recentFlashes: { number } = {}
local recentStops: { { at: number, len: number } } = {}

local function reducedMotion(): boolean
	local ok, v = pcall(function()
		return (GuiService :: any).ReducedMotionEnabled
	end)
	return ok and v == true
end

local function allowFlash(now: number): boolean
	for i = #recentFlashes, 1, -1 do
		if now - recentFlashes[i] > FLASH_WINDOW then
			table.remove(recentFlashes, i)
		end
	end
	if #recentFlashes >= MAX_FLASHES then
		return false
	end
	table.insert(recentFlashes, now)
	return true
end

local function grantStop(now: number, want: number): number
	local used = 0
	for i = #recentStops, 1, -1 do
		if now - recentStops[i].at > STOP_WINDOW then
			table.remove(recentStops, i)
		else
			used += recentStops[i].len
		end
	end
	local grant = math.clamp(want, 0, STOP_BUDGET - used)
	if grant > 0 then
		table.insert(recentStops, { at = now, len = grant })
	end
	return grant
end

local function runtimeFolder(): Instance
	local f = Workspace:FindFirstChild("VFXRuntime")
	if not f then
		f = Instance.new("Folder")
		f.Name = "VFXRuntime"
		f.Parent = Workspace
	end
	return f :: Instance
end

local function resolve(root: Instance, path: string): Instance?
	local node: Instance? = root
	for seg in string.gmatch(path, "[^/]+") do
		if node == nil then
			return nil
		end
		node = node:FindFirstChild(seg)
	end
	return node
end

local function lerp(a: any, b: any, t: number): any
	local ty = typeof(a)
	if ty == "number" then
		return a + (b - a) * t
	elseif ty == "Vector3" or ty == "Vector2" or ty == "Color3" or ty == "UDim2" or ty == "CFrame" then
		return a:Lerp(b, t)
	end
	return if t < 1 then a else b
end

local function ease(alpha: number, ev: Event): number
	local style = (Enum.EasingStyle :: any)[ev.ease or "Quad"]
	local dir = (Enum.EasingDirection :: any)[ev.dir or "Out"]
	return TweenService:GetValue(alpha, style, dir)
end

local VFXController = {}
VFXController.__index = VFXController

export type Controller = typeof(setmetatable(
	{} :: {
		folder: Instance,
		timeline: Timeline,
		fps: number,
		events: { Event },
		detail: number,
		slots: { Slot },
		runs: { Run },
		bindName: string,
		fovPunches: { { add: number, atk: number, rel: number, age: number } },
		baseFov: number?,
		trauma: number,
		shakeFreq: number,
		shakeDecay: number,
		shakeAmp: number,
		clock: number,
		lifeTail: number,
		timeScale: number,
	},
	VFXController
))

local function makeSlot(folder: Instance): Slot
	local root = Instance.new("Folder")
	root.Name = folder.Name .. "_Slot"
	for _, sub in { "Meshes", "Particles", "Screen" } do
		local src = folder:FindFirstChild(sub)
		if src then
			src:Clone().Parent = root
		end
	end
	-- Sounds live in an invisible anchored part so they play in 3D at the origin
	local anchor = Instance.new("Part")
	anchor.Name = "Sounds"
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Transparency = 1
	anchor.Anchored, anchor.CanCollide, anchor.CanTouch, anchor.CanQuery, anchor.CastShadow = true, false, false, false, false
	local sounds = folder:FindFirstChild("Sounds")
	if sounds then
		for _, s in sounds:GetChildren() do
			s:Clone().Parent = anchor
		end
	end
	anchor.Parent = root

	local slot: Slot = { root = root, baseCF = {}, emitters = {}, busy = false }
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			slot.baseCF[d] = d.CFrame
		elseif d:IsA("ParticleEmitter") then
			table.insert(slot.emitters, d)
		end
	end
	return slot
end

function VFXController.new(folder: Instance, timeline: Timeline, opts: Options?): Controller
	local o = opts or {}
	local events = table.clone(timeline.events)
	table.sort(events, function(a, b)
		return a.f < b.f
	end)
	local touchOnly = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	local self = setmetatable({
		folder = folder,
		timeline = timeline,
		fps = timeline.fps or 60,
		events = events,
		detail = o.detail or (if touchOnly then 0.6 else 1),
		slots = {},
		runs = {},
		bindName = "VFX_" .. folder.Name .. "_" .. HttpService:GenerateGUID(false),
		fovPunches = {},
		baseFov = nil,
		trauma = 0,
		shakeFreq = 18,
		shakeDecay = 2.2,
		shakeAmp = 1.5,
		clock = 0,
		lifeTail = 0,
		timeScale = 1,
	}, VFXController)

	for _ = 1, o.poolSize or 3 do
		table.insert(self.slots, makeSlot(folder))
	end

	-- how long particles can outlive the last event
	local tail = 0
	for _, e in self.slots[1].emitters do
		tail = math.max(tail, e.Lifetime.Max + ((e:GetAttribute("EmitDelay") :: number?) or 0))
	end
	self.lifeTail = tail

	RunService:BindToRenderStep(self.bindName, Enum.RenderPriority.Camera.Value + 1, function(dt)
		self:_step(dt)
	end)
	return self
end

-- Remember a property's original value the first time a run changes it, so release can restore it.
local function touch(run: Run, inst: Instance, prop: string)
	local saved = run.touched[inst]
	if not saved then
		saved = {}
		run.touched[inst] = saved
	end
	if saved[prop] == nil then
		saved[prop] = (inst :: any)[prop]
	end
end

local function set(run: Run, inst: Instance, prop: string, value: any)
	touch(run, inst, prop)
	;(inst :: any)[prop] = value
end

function VFXController._release(self: Controller, run: Run)
	if run.stopped then
		return
	end
	run.stopped = true
	for _, e in run.slot.emitters do
		e.Enabled = false
		e.TimeScale = self.timeScale
		e:Clear()
	end
	for track, speed in run.trackSpeeds do
		track:AdjustSpeed(speed)
	end
	for _, fl in run.flashes do
		(fl.inst :: any).Enabled = false
		fl.inst.Parent = fl.home
	end
	for inst, props in run.touched do
		for prop, value in props do
			(inst :: any)[prop] = value
		end
	end
	for _, d in run.slot.root:GetDescendants() do
		if d:IsA("Sound") then
			d:Stop()
		elseif d:IsA("Trail") then
			d.Enabled = false
			d:Clear()
		end
	end
	run.slot.root.Parent = nil
	run.slot.busy = false
	local idx = table.find(self.runs, run)
	if idx then
		table.remove(self.runs, idx)
	end
end

function VFXController._fire(self: Controller, run: Run, ev: Event)
	local kind = ev.kind
	local fps = self.fps
	local target: any = if ev.path then resolve(run.slot.root, ev.path) else nil
	if ev.path and not target then
		warn(`VFXController: path not found: {ev.path}`)
		return
	end

	if kind == "emit" then
		local list = if target:IsA("ParticleEmitter") then { target } else target:GetDescendants()
		for _, e in list do
			if e:IsA("ParticleEmitter") then
				local count = (e:GetAttribute("EmitCount") :: number?) or 0
				local n = math.max(1, math.floor(count * self.detail + 0.5))
				local delay = (e:GetAttribute("EmitDelay") :: number?) or 0
				table.insert(run.pendingEmits, { at = run.t + delay, emitter = e, count = n })
			end
		end
	elseif kind == "enable" then
		local list = { target, table.unpack(target:GetDescendants()) }
		for _, d in list do
			if d:IsA("ParticleEmitter") or d:IsA("Beam") or d:IsA("Light") or d:IsA("Trail") or d:IsA("BillboardGui") then
				if d:IsA("Trail") and ev.on then
					d:Clear()
				end
				set(run, d, "Enabled", ev.on ~= false)
			end
		end
	elseif kind == "mesh" then
		local part = target :: BasePart
		-- No offset given: start where Play placed the part (keeps GroundSnap and any earlier move).
		local startCF = if ev.offset then run.origin * ev.offset else part.CFrame
		local endCF = if ev.offsetTo then run.origin * ev.offsetTo else startCF
		touch(run, part, "CFrame")
		touch(run, part, "Size")
		touch(run, part, "Transparency")
		local baseSize = run.touched[part].Size :: Vector3
		local s = ev.scale or { 1, 1 }
		local tr = ev.transparency or { part.Transparency, part.Transparency }
		local spin: Vector3 = ev.spin or Vector3.zero
		table.insert(run.anims, {
			start = run.t,
			dur = (ev.dur or 1) / fps,
			update = function(alpha, elapsed)
				local a = ease(alpha, ev)
				local rot = CFrame.Angles(
					math.rad(spin.X) * elapsed,
					math.rad(spin.Y) * elapsed,
					math.rad(spin.Z) * elapsed
				)
				part.CFrame = startCF:Lerp(endCF, a) * rot
				local k = lerp(s[1], s[2], a)
				part.Size = if typeof(k) == "Vector3" then baseSize * k else baseSize * (k :: number)
				part.Transparency = lerp(tr[1], tr[2], a)
			end,
		})
	elseif kind == "tween" then
		for prop, pair in ev.props do
			set(run, target, prop, pair[1])
		end
		table.insert(run.anims, {
			start = run.t,
			dur = (ev.dur or 1) / fps,
			update = function(alpha)
				local a = ease(alpha, ev)
				for prop, pair in ev.props do
					(target :: any)[prop] = lerp(pair[1], pair[2], a)
				end
			end,
		})
	elseif kind == "sweep" then
		-- reveal Seg01..SegN of a beam crescent over dur frames (ev.reverse = from the head end)
		local segs = {}
		for _, d in target:GetChildren() do
			if d:IsA("Beam") then
				table.insert(segs, d)
				set(run, d, "Enabled", false)
			end
		end
		table.sort(segs, function(a, b)
			return if ev.reverse then a.Name > b.Name else a.Name < b.Name
		end)
		table.insert(run.anims, {
			start = run.t,
			dur = math.max(ev.dur or 2, 0.001) / fps,
			update = function(alpha)
				local n = math.ceil(ease(alpha, ev) * #segs)
				for i, b in segs do
					b.Enabled = i <= math.max(n, 1)
				end
			end,
		})
	elseif kind == "fade" then
		-- fade everything under path: beams/trails keep their own gradient (combined), parts/decals/text lerp
		local from, to = (ev.from or 0) :: number, (ev.to or 1) :: number
		local items = { target, table.unpack(target:GetDescendants()) }
		local seqs: { { inst: Instance, base: NumberSequence } } = {}
		local nums: { { inst: Instance, prop: string, base: number } } = {}
		for _, d in items do
			if d:IsA("Beam") or d:IsA("Trail") then
				touch(run, d, "Transparency")
				table.insert(seqs, { inst = d, base = run.touched[d].Transparency })
			elseif d:IsA("TextLabel") then
				touch(run, d, "TextTransparency")
				table.insert(nums, { inst = d, prop = "TextTransparency", base = 0 })
			elseif d:IsA("UIStroke") then
				touch(run, d, "Transparency")
				table.insert(nums, { inst = d, prop = "Transparency", base = 0 })
			elseif d:IsA("BasePart") and d.Transparency < 1 then
				touch(run, d, "Transparency")
				table.insert(nums, { inst = d, prop = "Transparency", base = run.touched[d].Transparency })
			end
		end
		table.insert(run.anims, {
			start = run.t,
			dur = (ev.dur or 1) / fps,
			update = function(alpha)
				local f = from + (to - from) * ease(alpha, ev)
				for _, s in seqs do
					local kps = {}
					for _, kp in s.base.Keypoints do
						table.insert(kps, NumberSequenceKeypoint.new(kp.Time, 1 - (1 - kp.Value) * (1 - f), kp.Envelope))
					end
					(s.inst :: any).Transparency = NumberSequence.new(kps)
				end
				for _, n in nums do
					(n.inst :: any)[n.prop] = 1 - (1 - n.base) * (1 - f)
				end
			end,
		})
	elseif kind == "text" then
		-- set a TextLabel (path) from ev.text or a Play() variable: Play(origin, { vars = { damage = "136.5" } })
		local value = ev.text or (run.vars[ev.var or ""] :: any)
		if value ~= nil then
			set(run, target, "Text", tostring(value))
		end
	elseif kind == "scroll" then
		local speed: Vector2 = ev.speed or Vector2.zero
		if target:IsA("Beam") then
			set(run, target, "TextureSpeed", speed.X)
		elseif target:IsA("Texture") then
			touch(run, target, "OffsetStudsU")
			touch(run, target, "OffsetStudsV")
			table.insert(run.anims, {
				start = run.t,
				dur = (ev.dur or 1) / fps,
				update = function(_alpha, _elapsed, dt)
					target.OffsetStudsU += speed.X * dt
					target.OffsetStudsV += speed.Y * dt
				end,
			})
		end
	elseif kind == "sound" then
		local sound = target :: Sound
		if ev.timePosition then
			sound.TimePosition = ev.timePosition
		end
		sound:Play() -- never frozen by hit-stop (vault audio rule)
	elseif kind == "hitstop" then
		local grant = grantStop(os.clock(), (ev.ms or 66) / 1000)
		if grant > 0 then
			run.freezeLeft = math.max(run.freezeLeft, grant)
			for _, e in run.slot.emitters do
				e.TimeScale = 0
			end
			for _, track in run.tracks do
				if run.trackSpeeds[track] == nil then
					run.trackSpeeds[track] = track.Speed
				end
				track:AdjustSpeed(0)
			end
		end
	elseif kind == "flash" then
		if reducedMotion() or not allowFlash(os.clock()) then
			return
		end
		local home = target.Parent :: Instance
		if target:IsA("LayerCollector") then
			local player = Players.LocalPlayer
			target.Parent = player and player:FindFirstChildOfClass("PlayerGui")
		else
			target.Parent = Workspace.CurrentCamera
		end
		;(target :: any).Enabled = true
		table.insert(run.flashes, { inst = target, home = home, left = ev.frames or 2 })
	elseif kind == "fov" then
		if reducedMotion() then
			return
		end
		local cam = Workspace.CurrentCamera
		if #self.fovPunches == 0 and cam then
			self.baseFov = cam.FieldOfView
		end
		table.insert(self.fovPunches, {
			add = ev.add or 10,
			atk = (ev.attack or 3) / fps,
			rel = (ev.release or 12) / fps,
			age = 0,
		})
	elseif kind == "shake" then
		if reducedMotion() then
			return
		end
		if run.freezeLeft > 0 then
			table.insert(run.pendingShakes, ev) -- shake starts when the freeze ends
		else
			self:_shake(ev)
		end
	else
		warn(`VFXController: unknown event kind {kind}`)
	end
end

function VFXController._shake(self: Controller, ev: Event)
	self.trauma = math.min(1, self.trauma + (ev.trauma or 0.4))
	self.shakeFreq = ev.freq or self.shakeFreq
	self.shakeDecay = ev.decay or self.shakeDecay
	self.shakeAmp = ev.amp or self.shakeAmp
end

function VFXController._step(self: Controller, dt: number)
	self.clock += dt

	for i = #self.runs, 1, -1 do
		local run = self.runs[i]
		if run.stopped then
			continue
		end
		local edt = dt
		if run.freezeLeft > 0 then
			run.freezeLeft -= dt
			edt = 0
			if run.freezeLeft <= 0 then
				run.freezeLeft = 0
				for _, e in run.slot.emitters do
					e.TimeScale = self.timeScale
				end
				for track, speed in run.trackSpeeds do
					track:AdjustSpeed(speed)
				end
				table.clear(run.trackSpeeds)
				for _, ev in run.pendingShakes do
					self:_shake(ev)
				end
				table.clear(run.pendingShakes)
			end
		end
		edt *= self.timeScale
		run.t += edt

		-- timeline events (a hit-stop fired here freezes the clock, later events on the same frame still fire)
		while run.nextIdx <= #self.events and self.events[run.nextIdx].f / self.fps <= run.t do
			self:_fire(run, self.events[run.nextIdx])
			run.nextIdx += 1
		end

		for j = #run.pendingEmits, 1, -1 do
			local p = run.pendingEmits[j]
			if p.at <= run.t then
				p.emitter:Emit(p.count)
				table.remove(run.pendingEmits, j)
			end
		end

		for j = #run.anims, 1, -1 do
			local a = run.anims[j]
			local elapsed = run.t - a.start
			local alpha = if a.dur > 0 then math.clamp(elapsed / a.dur, 0, 1) else 1
			a.update(alpha, elapsed, edt)
			if alpha >= 1 then
				table.remove(run.anims, j)
			end
		end

		-- flashes count rendered frames, not seconds
		for j = #run.flashes, 1, -1 do
			local fl = run.flashes[j]
			if dt > 0 then
				fl.left -= 1
			end
			if fl.left < 0 then
				(fl.inst :: any).Enabled = false
				fl.inst.Parent = fl.home
				table.remove(run.flashes, j)
			end
		end

		if run.nextIdx > #self.events and run.t >= run.endTime and run.freezeLeft == 0 and #run.flashes == 0 then
			self:_release(run)
		end
	end

	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end

	if #self.fovPunches > 0 then
		local add = 0
		for j = #self.fovPunches, 1, -1 do
			local p = self.fovPunches[j]
			p.age += dt
			if p.age < p.atk then
				add += p.add * TweenService:GetValue(p.age / p.atk, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			elseif p.age < p.atk + p.rel then
				local k = (p.age - p.atk) / p.rel
				add += p.add * (1 - TweenService:GetValue(k, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut))
			else
				table.remove(self.fovPunches, j)
			end
		end
		cam.FieldOfView = (self.baseFov or 70) + add
		if #self.fovPunches == 0 and self.baseFov then
			cam.FieldOfView = self.baseFov
			self.baseFov = nil
		end
	end

	if self.trauma > 0 then
		local s = self.trauma * self.trauma
		local t = self.clock * self.shakeFreq
		local amp = math.rad(self.shakeAmp) * s
		cam.CFrame = cam.CFrame
			* CFrame.Angles(amp * math.noise(t, 0.1), amp * math.noise(t, 7.3), amp * 0.5 * math.noise(t, 13.7))
		self.trauma = math.max(0, self.trauma - self.shakeDecay * dt)
	end
end

function VFXController.Play(self: Controller, origin: CFrame, opts: PlayOptions?): Handle
	local slot: Slot? = nil
	for _, s in self.slots do
		if not s.busy then
			slot = s
			break
		end
	end
	if not slot then -- pool full: recycle the oldest run
		local oldest = self.runs[1]
		self:_release(oldest)
		slot = oldest.slot
	end
	local s = slot :: Slot
	s.busy = true

	local lastFrame = 0
	for _, ev in self.events do
		lastFrame = math.max(lastFrame, ev.f + (ev.dur or 0))
	end

	local run: Run = {
		slot = s,
		origin = origin,
		t = 0,
		nextIdx = 1,
		endTime = lastFrame / self.fps + self.lifeTail + 0.05,
		freezeLeft = 0,
		anims = {},
		pendingEmits = {},
		pendingShakes = {},
		touched = {},
		tracks = if opts and opts.tracks then opts.tracks else {},
		trackSpeeds = {},
		flashes = {},
		vars = if opts and opts.vars then opts.vars else {},
		stopped = false,
	}
	-- Parts with a GroundSnap attribute (studs above the floor) are dropped onto whatever is below them,
	-- so ground decals/smears sit on the real floor whatever the rig height or terrain.
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { runtimeFolder(), s.root }
	local player = Players.LocalPlayer
	if player and player.Character then
		table.insert(ignore, player.Character)
	end
	params.FilterDescendantsInstances = ignore
	for part, base in s.baseCF do
		local cf = origin * base
		local snap = part:GetAttribute("GroundSnap")
		if type(snap) == "number" then
			local hit = Workspace:Raycast(cf.Position + Vector3.new(0, 4, 0), Vector3.new(0, -40, 0), params)
			if hit then
				cf += Vector3.new(0, hit.Position.Y + snap - cf.Position.Y, 0)
			end
		end
		set(run, part, "CFrame", cf)
	end
	s.root.Parent = runtimeFolder()
	table.insert(self.runs, run)
	self:_step(0) -- fire frame-0 events now, not a frame late

	return {
		Stop = function()
			self:_release(run)
		end,
	}
end

-- Slow motion for checking against reference frames: 0.05 = 20x slower (effect clock and particles).
-- Capture with screen_capture while slowed, then set back to 1. Not for gameplay.
function VFXController.SetTimeScale(self: Controller, scale: number)
	self.timeScale = scale
	for _, s in self.slots do
		for _, e in s.emitters do
			e.TimeScale = scale
		end
	end
end

-- Current frame of the newest run (for captions while checking), or nil.
function VFXController.CurrentFrame(self: Controller): number?
	local run = self.runs[#self.runs]
	return if run then math.floor(run.t * self.fps + 0.5) else nil
end

function VFXController.Destroy(self: Controller)
	RunService:UnbindFromRenderStep(self.bindName)
	for i = #self.runs, 1, -1 do
		self:_release(self.runs[i])
	end
	local cam = Workspace.CurrentCamera
	if cam and self.baseFov then
		cam.FieldOfView = self.baseFov
	end
	for _, s in self.slots do
		s.root:Destroy()
	end
	table.clear(self.slots)
end

return VFXController
