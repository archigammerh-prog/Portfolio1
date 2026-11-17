--!strict
-- Seer VFX on the client. Builds the templates from SeerVFX.spec with the vault skill's VFXBuilder (client-local,
-- under ReplicatedStorage.VFX) and plays them through VFXController (pooled, render-clock, hit-stop/flash/shake
-- budgets built in). Attached effects (idle aura, air trail, Danger Sense rune ring, probe chains and cards) are
-- pooled per character here. The server never renders VFX.
-- Culling (vault "Studio combat VFX style"): own effects full; other players' effects within 160 studs at full
-- detail without screen effects, 160-220 studs at half detail, none beyond 220.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local SeerKit = require(Shared.Config.Seer.SeerKit)
local Status = require(Shared.Combat.Status)

local Tools = script.Parent.Parent.VFXTools
local VFXController = require(Tools.VFXController)
local build = require(Tools.VFXBuilder) :: (any) -> Instance
local Specs = require(script.Parent["SeerVFX.spec"])
local Timelines = require(script.Parent.SeerTimelines)

local PAL = SeerKit.Palette
local localPlayer = Players.LocalPlayer

local SeerFX = {}

type Set = { own: any, near: any, far: any }
local sets: { [string]: Set } = {}

local SCREEN_KINDS = { hitstop = true, flash = true, fov = true, shake = true }
local function lite(tl: any): any
	local events = {}
	for _, ev in tl.events do
		if not SCREEN_KINDS[ev.kind] then
			table.insert(events, ev)
		end
	end
	return { fps = tl.fps, events = events }
end

local function isOwn(model: Instance?): boolean
	return model ~= nil and model == localPlayer.Character
end

local function camDistance(pos: Vector3): number
	local cam = Workspace.CurrentCamera
	return if cam then (cam.CFrame.Position - pos).Magnitude else 0
end

-- Plays effect `name` at `cf`. `owner` decides the tier; `tracks` freeze with the effect's hit-stop.
function SeerFX.play(name: string, cf: CFrame, owner: Instance?, tracks: { AnimationTrack }?)
	local set = sets[name]
	if not set then
		return
	end
	if isOwn(owner) then
		set.own:Play(cf, { tracks = tracks })
		return
	end
	local d = camDistance(cf.Position)
	if d <= 160 then
		set.near:Play(cf)
	elseif d <= 220 then
		set.far:Play(cf)
	end
end

local function rootCF(model: Instance?): CFrame?
	local root = model and model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.CFrame else nil
end

-- M1 swing VFX for step 1-3 at the attacker's root.
local SWING_FX = { "SeerPalm", "SeerPivot", "SeerCane" }
function SeerFX.swing(model: Model, step: number, tracks: { AnimationTrack }?)
	local cf = rootCF(model)
	local name = SWING_FX[step]
	if cf and name then
		SeerFX.play(name, cf, model, tracks)
	end
end

function SeerFX.impact(attacker: Model?, target: Model?)
	local tcf = rootCF(target)
	if not tcf then
		return
	end
	local acf = rootCF(attacker)
	local face = if acf then CFrame.lookAt(tcf.Position, acf.Position) else tcf
	-- Impacts are seen by everyone at full detail when the local player is involved.
	local owner = if isOwn(attacker) or isOwn(target) then localPlayer.Character else attacker
	SeerFX.play("SeerImpact", face, owner)
end

function SeerFX.dash(model: Model, dir: Vector3)
	local cf = rootCF(model)
	if cf then
		SeerFX.play("SeerDash", CFrame.lookAt(cf.Position, cf.Position + dir), model)
	end
end

function SeerFX.dodge(target: Model)
	local cf = rootCF(target)
	if cf then
		SeerFX.play("SeerDodge", cf, target)
	end
end

function SeerFX.burst(model: Model, tracks: { AnimationTrack }?)
	local cf = rootCF(model)
	if cf then
		SeerFX.play("SeerBurst", cf, model, tracks)
	end
end

-- Attached effects ---------------------------------------------------------------------------------------------

local function emitter(props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.LightInfluence = 0
	for k, v in props do
		(e :: any)[k] = v
	end
	return e
end

type Attached = {
	aura: ParticleEmitter,
	airMist: ParticleEmitter,
	trail: Trail?,
	ring: { atts: { Attachment }, beams: { Beam }, untilT: number }?,
	eyes: { ParticleEmitter },
	chains: { beams: { Beam }, cards: { BasePart }, target: Model?, att1: Attachment? }?,
	wasAir: boolean,
}
local attached: { [Model]: Attached } = {}

local GLOW = "rbxasset://textures/particles/explosion01_implosion_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local function setupCharacter(char: Model)
	if attached[char] then
		return
	end
	local root = char:WaitForChild("HumanoidRootPart", 10)
	local torso = char:WaitForChild("Torso", 10)
	local head = char:WaitForChild("Head", 10)
	if not (root and root:IsA("BasePart") and torso and torso:IsA("BasePart") and head and head:IsA("BasePart")) then
		return
	end

	-- Idle aura at the feet (vault "Particles inside a part are hidden by it": feet, ZOffset 2.5).
	local feet = Instance.new("Attachment")
	feet.Name = "SeerAuraFeet"
	feet.Position = Vector3.new(0, -2.8, 0)
	feet.Parent = root
	local aura = emitter({
		Name = "SeerAura", Texture = GLOW, Rate = 6, Lifetime = NumberRange.new(1, 1.6),
		Speed = NumberRange.new(1.5, 3), SpreadAngle = Vector2.new(25, 25), EmissionDirection = Enum.NormalId.Top,
		Color = ColorSequence.new(PAL.BodyLight, PAL.Body),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(0.3, 0.6),
			NumberSequenceKeypoint.new(1, 0) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0.4),
			NumberSequenceKeypoint.new(1, 1) }),
		LightEmission = 1, Brightness = 4, ZOffset = 2.5,
	})
	aura.Parent = feet

	-- Air trail + mist while airborne (Trail:Clear() before every enable).
	local a0 = Instance.new("Attachment")
	a0.Name = "SeerTrailTop"
	a0.Position = Vector3.new(0, 0.8, 0.4)
	a0.Parent = torso
	local a1 = Instance.new("Attachment")
	a1.Name = "SeerTrailBottom"
	a1.Position = Vector3.new(0, -0.8, 0.4)
	a1.Parent = torso
	local trail = Instance.new("Trail")
	trail.Name = "SeerAirTrail"
	trail.Attachment0, trail.Attachment1 = a0, a1
	trail.Lifetime = 0.25
	trail.LightInfluence = 0
	trail.LightEmission = 0.6
	trail.Color = ColorSequence.new(PAL.Mist, PAL.Body)
	trail.Transparency = NumberSequence.new(0.55, 1)
	trail.Enabled = false
	trail.Parent = torso
	local airMist = emitter({
		Name = "SeerAirMist", Texture = SMOKE, Rate = 0, Lifetime = NumberRange.new(0.3, 0.5),
		Speed = NumberRange.new(0.5, 1.5), Color = ColorSequence.new(PAL.Mist),
		Size = NumberSequence.new(0.6, 1.4), Transparency = NumberSequence.new(0.6, 1), LightEmission = 0.3,
	})
	airMist.Parent = a1

	-- Eye glow for Danger Sense.
	local eyes = {}
	for _, x in { -0.22, 0.22 } do
		local at = Instance.new("Attachment")
		at.Name = "SeerEye"
		at.Position = Vector3.new(x, 0.15, -0.6)
		at.Parent = head
		local e = emitter({
			Name = "SeerEyeGlow", Texture = GLOW, Rate = 0, Lifetime = NumberRange.new(0.12, 0.16),
			Speed = NumberRange.new(0, 0), LockedToPart = true, Color = ColorSequence.new(PAL.Core, PAL.Body),
			Size = NumberSequence.new(0.45, 0.2), Transparency = NumberSequence.new(0.1, 1),
			LightEmission = 1, Brightness = 3, ZOffset = 1,
		})
		e.Parent = at
		table.insert(eyes, e)
	end

	attached[char] = { aura = aura, airMist = airMist, trail = trail, ring = nil, eyes = eyes, chains = nil, wasAir = false }
	char.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			attached[char] = nil
		end
	end)
end

-- Danger Sense rune ring: 8 attachments on the head, curved beams (vault "Beam crescents for slash VFX").
local RING_SEGS = 8
local RING_R = 1.6
local function ringFor(char: Model, a: Attached): { atts: { Attachment }, beams: { Beam }, untilT: number }?
	if a.ring then
		return a.ring
	end
	local head = char:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return nil
	end
	local atts, beams = {}, {}
	local step = 2 * math.pi / RING_SEGS
	local k = 4 / 3 * math.tan(step / 4) * RING_R
	for i = 0, RING_SEGS - 1 do
		local at = Instance.new("Attachment")
		at.Name = "SeerRune" .. i
		at.Parent = head
		atts[i + 1] = at
	end
	for i = 1, RING_SEGS do
		local b = Instance.new("Beam")
		b.Name = "SeerRuneBeam"
		b.Attachment0 = atts[i]
		b.Attachment1 = atts[i % RING_SEGS + 1]
		b.CurveSize0, b.CurveSize1 = k, k
		b.Width0, b.Width1 = 0.22, 0.22
		b.Segments = 8
		b.LightInfluence = 0
		b.LightEmission = 1
		b.FaceCamera = false
		local c = if i % 2 == 0 then PAL.Danger else PAL.Body
		b.Color = ColorSequence.new(c, PAL.Core)
		b.Transparency = NumberSequence.new(0.1)
		b.Enabled = false
		b.Parent = head
		beams[i] = b
	end
	a.ring = { atts = atts, beams = beams, untilT = 0 }
	return a.ring
end

function SeerFX.dangerSense(char: Model, untilT: number)
	setupCharacter(char)
	local a = attached[char]
	if not a then
		return
	end
	local ring = ringFor(char, a)
	if not ring then
		return
	end
	ring.untilT = untilT
	for _, b in ring.beams do
		b.Enabled = true
	end
	for _, e in a.eyes do
		e.Rate = 20
	end
end

-- Divination Probe chains (caster's left hand -> target root) and three cards around the hand.
-- Built once per caster and reused (pooled): beams toggle Enabled, cards park outside the Workspace.
local function chainsFor(caster: Model, a: Attached)
	if a.chains then
		return a.chains
	end
	local arm = caster:FindFirstChild("Left Arm")
	if not (arm and arm:IsA("BasePart")) then
		return nil
	end
	local hand = Instance.new("Attachment")
	hand.Name = "SeerHand"
	hand.Position = Vector3.new(0, -1, -0.3)
	hand.Parent = arm
	local att1 = Instance.new("Attachment")
	att1.Name = "SeerChainEnd"
	local beams, cards = {}, {}
	for i = 1, 3 do
		local b = Instance.new("Beam")
		b.Name = "SeerChain"
		b.Attachment0 = hand
		b.Attachment1 = att1
		b.Width0, b.Width1 = 0.16, 0.1
		b.Segments = 24
		b.LightInfluence = 0
		b.LightEmission = 1
		b.FaceCamera = true
		b.Texture = "rbxasset://textures/glow.png"
		b.TextureSpeed = 2
		b.Color = ColorSequence.new(PAL.Core, PAL.Body)
		b.Transparency = NumberSequence.new(0.15, 0.4)
		b.Enabled = false
		b:SetAttribute("Seed", i * 3.7)
		b.Parent = arm
		beams[i] = b

		local card = Instance.new("Part")
		card.Name = "SeerCard"
		card.Size = Vector3.new(0.5, 0.8, 0.05)
		card.Anchored, card.CanCollide, card.CanTouch, card.CanQuery, card.CastShadow = true, false, false, false, false
		card.Material = Enum.Material.Neon
		card.Color = PAL.BodyLight
		card.Transparency = 0.15
		cards[i] = card -- parented to the camera only while channeling (client-only, never replicated)
	end
	a.chains = { beams = beams, cards = cards, target = nil, att1 = att1 }
	return a.chains
end

function SeerFX.probeStart(caster: Model, target: Model)
	setupCharacter(caster)
	local a = attached[caster]
	local tRoot = target:FindFirstChild("HumanoidRootPart")
	if not (a and tRoot and tRoot:IsA("BasePart")) then
		return
	end
	local ch = chainsFor(caster, a)
	if not ch or not ch.att1 then
		return
	end
	ch.target = target
	ch.att1.Parent = tRoot
	for _, b in ch.beams do
		b.Enabled = true
	end
	for _, c in ch.cards do
		c.Parent = Workspace.CurrentCamera
	end
end

function SeerFX.probeEnd(caster: Model, success: boolean, target: Model?)
	local a = attached[caster]
	local ch = a and a.chains
	if not ch or not ch.target then
		return
	end
	ch.target = nil
	for _, b in ch.beams do
		b.Enabled = false
	end
	for _, c in ch.cards do
		c.Parent = nil
	end
	if ch.att1 then
		ch.att1.Parent = nil
	end
	if success and target then
		SeerFX.impact(caster, target)
	end
end

-- Per-frame upkeep for attached effects (one loop for all characters).
local spin = 0
local function step(dt: number)
	spin += dt * 2.2
	local now = Status.now()
	local t = os.clock()
	for char, a in attached do
		local root = char:FindFirstChild("HumanoidRootPart")
		if not (root and root:IsA("BasePart")) then
			continue
		end
		local far = camDistance(root.Position) > 160
		a.aura.Enabled = not far

		local hum = char:FindFirstChildOfClass("Humanoid")
		local air = hum ~= nil and hum.FloorMaterial == Enum.Material.Air and not far
		if air ~= a.wasAir and a.trail then
			if air then
				a.trail:Clear()
			end
			a.trail.Enabled = air
			a.airMist.Rate = if air then 14 else 0
			a.wasAir = air
		end

		local ring = a.ring
		if ring then
			local on = ring.untilT > now
			if on then
				local stepA = 2 * math.pi / RING_SEGS
				for i, at in ring.atts do
					local ang = spin + (i - 1) * stepA
					local pos = Vector3.new(RING_R * math.sin(ang), 1.4, -RING_R * math.cos(ang))
					local tangent = Vector3.new(math.cos(ang), 0, math.sin(ang))
					local radial = Vector3.new(math.sin(ang), 0, -math.cos(ang))
					at.Position = pos
					at.Axis = tangent
					at.SecondaryAxis = radial
				end
			elseif ring.beams[1].Enabled then
				for _, b in ring.beams do
					b.Enabled = false
				end
				for _, e in a.eyes do
					e.Rate = 0
				end
			end
		end

		local ch = a.chains
		if ch and ch.target then
			-- Rope wobble: CurveSize0 = n, CurveSize1 = -n from noise (vault "Scripted VFX math").
			for _, b in ch.beams do
				local seed = (b:GetAttribute("Seed") :: number?) or 0
				local n = math.noise(t * 3, seed) * 3
				b.CurveSize0, b.CurveSize1 = n, -n
			end
			local arm = char:FindFirstChild("Left Arm")
			if arm and arm:IsA("BasePart") then
				local hand = arm.CFrame * CFrame.new(0, -1.2, -0.4)
				for i, card in ch.cards do
					local ang = t * 3 + i * (2 * math.pi / 3)
					card.CFrame = hand * CFrame.new(math.cos(ang) * 0.9, math.sin(ang) * 0.3 + 0.3, math.sin(ang) * 0.9)
						* CFrame.Angles(0, ang, 0.3)
				end
			end
		end
	end
end

function SeerFX.Start()
	local vfx = ReplicatedStorage:FindFirstChild("VFX")
	for name, spec in Specs do
		if not (vfx and vfx:FindFirstChild(name)) then
			build(spec)
		end
	end
	local root = ReplicatedStorage:WaitForChild("VFX")
	for name, tl in Timelines do
		local folder = root:WaitForChild(name)
		sets[name] = {
			own = VFXController.new(folder, tl, { poolSize = 3 }),
			near = VFXController.new(folder, lite(tl), { poolSize = 3 }),
			far = VFXController.new(folder, lite(tl), { poolSize = 2, detail = 0.5 }),
		}
	end

	local function watch(player: Player)
		local function onChar(char: Model)
			task.spawn(function()
				-- The server sets Class on join; it can arrive after the first character.
				if player:GetAttribute("Class") == nil then
					player:GetAttributeChangedSignal("Class"):Wait()
				end
				if player:GetAttribute("Class") == SeerKit.ClassId then
					setupCharacter(char)
				end
			end)
		end
		player.CharacterAdded:Connect(onChar)
		if player.Character then
			onChar(player.Character)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do
		watch(p)
	end
	RunService.RenderStepped:Connect(step)
end

return SeerFX
