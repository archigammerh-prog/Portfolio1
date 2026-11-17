--!strict
-- VFXBuilder specs for the Seer kit (vault skill vfx-video-rebuild, format in references/studio-build.md).
-- SeerFX builds them on the client at startup into ReplicatedStorage.VFX (client-local), so no Studio step is
-- needed. Palette: white core / spirit blue body / navy ink (Roblox 3D Vault "Studio combat VFX style").
-- Tiers: H1/H2 light (no stop, no light, <= 40 particles), H3 finisher (75 ms stop, 1 light),
-- Burst heavy (no stop: AOE CC; 1 light, flash 1 frame for the caster only).
-- Texture paths: vault "Built-in particle textures and wind streaks". Emitter rules: vault
-- "Particle emitter settings that matter" (burst + drag, ease-out sizes, late fades, unique child names).

local TEX = {
	Glow = "rbxasset://textures/particles/explosion01_implosion_main.dds",
	Star = "rbxasset://textures/particles/sparkles_main.dds",
	Square = "rbxasset://textures/particles/SquareParticle.png",
	Smoke = "rbxasset://textures/particles/smoke_main.dds",
	Ring = "rbxasset://textures/particles/explosion01_shockwave_main.dds",
}

local CORE = "#FFFFFF"
local BODY = "#4FB8FF"
local BODY_L = "#9AD8FF"
local INK = "#0A1A3A"

local function star(count: number, size: number): { [string]: any }
	return {
		name = "Star", EmitCount = count, Texture = TEX.Star,
		Color = { { 0, CORE }, { 0.4, BODY_L }, { 1, BODY } },
		Size = { { 0, size * 0.3 }, { 0.2, size }, { 1, 0 } },
		Transparency = { { 0, 0 }, { 0.6, 0.1 }, { 1, 1 } },
		Lifetime = { 0.14, 0.2 }, Speed = { 0, 0 }, Rotation = { 0, 45 },
		LightEmission = 1, ZOffset = 1.5,
	}
end

local function glow(count: number, size: number): { [string]: any }
	return {
		name = "Glow", EmitCount = count, Texture = TEX.Glow,
		Color = { { 0, CORE }, { 1, BODY } },
		Size = { { 0, size * 0.4 }, { 0.3, size }, { 1, size * 0.2 } },
		Transparency = { { 0, 0.15 }, { 0.5, 0.3 }, { 1, 1 } },
		Lifetime = { 0.18, 0.26 }, Speed = { 0, 0 },
		LightEmission = 1, ZOffset = 1.2,
	}
end

local function sparks(count: number, speed: number): { [string]: any }
	return {
		name = "Sparks", EmitCount = count, Texture = TEX.Square,
		Color = { { 0, CORE }, { 0.5, BODY_L }, { 1, BODY } },
		Size = { { 0, 0.35 }, { 1, 0.05 } },
		Transparency = { { 0, 0 }, { 0.7, 0 }, { 1, 1 } },
		Lifetime = { 0.15, 0.3 }, Speed = { speed * 0.6, speed }, Drag = 8,
		SpreadAngle = Vector2.new(55, 55), Orientation = "VelocityParallel", Squash = -2.8,
		EmissionDirection = "Back", LightEmission = 1, ZOffset = 1.4,
	}
end

local function crescentSet(radius: number, arc: number, width: number): { { [string]: any } }
	return {
		-- ink smear first (behind, 18 deg back, dark body colour, no emission)
		{ name = "Ink", radius = radius * 0.97, arc = arc, rotate = -18, width = width * 1.25, head = 0.55,
			color = INK, tail = 0.85, headT = 0.35, LightEmission = 0, ZOffset = -0.01 },
		{ name = "Body", radius = radius, arc = arc, width = width, head = 0.6,
			color = { { 0, BODY }, { 1, BODY_L } }, tail = 0.8, headT = 0.05, LightEmission = 1 },
		{ name = "Core", radius = radius * 1.01, arc = arc * 0.92, width = width * 0.3, head = 0.65,
			color = CORE, tail = 0.9, headT = 0, LightEmission = 1, ZOffset = 0.01 },
	}
end

local Specs = {}

-- H1 Palm Strike: palm star at 3.2 studs in front, chest height.
Specs.SeerPalm = {
	name = "SeerPalm",
	particles = {
		{ name = "Palm", offset = CFrame.new(0, 0.4, -3.2),
			emitters = { star(1, 4.5), glow(2, 3.5), sparks(12, 34) } },
	},
}

-- H2 Counter-Pivot: flat crescent sweeping right to left at elbow height, 170 deg.
Specs.SeerPivot = {
	name = "SeerPivot",
	particles = {
		{ name = "Arc", offset = CFrame.new(0, 0.2, 0) * CFrame.Angles(0, 0, math.rad(-12)),
			crescents = crescentSet(6.5, 170, 1.3) },
		{ name = "Tip", offset = CFrame.new(-2.5, 0.2, -5.2), emitters = { sparks(10, 30) } },
	},
}

-- H3 Cane Sweep (finisher): near-vertical crescent, ground ring, 1 light.
Specs.SeerCane = {
	name = "SeerCane",
	particles = {
		{ name = "Arc", offset = CFrame.new(0, 0.6, -0.5) * CFrame.Angles(0, 0, math.rad(70)),
			crescents = crescentSet(8.5, 200, 1.8) },
		{ name = "Ground", offset = CFrame.new(0, -2.8, -5), attributes = { GroundSnap = 0.05 },
			emitters = {
				{ name = "Ring", EmitCount = 1, Texture = TEX.Ring, Color = { { 0, CORE }, { 0.3, BODY }, { 1, INK } },
					Size = { { 0, 1 }, { 0.35, 9 }, { 1, 12 } }, Transparency = { { 0, 0 }, { 0.5, 0.3 }, { 1, 1 } },
					Lifetime = { 0.45, 0.45 }, Speed = { 0.01, 0.01 }, Orientation = "VelocityPerpendicular",
					EmissionDirection = "Top", LightEmission = 1, ZOffset = 0.2 },
				{ name = "Dust", EmitCount = 8, Texture = TEX.Smoke, Color = INK,
					Size = { { 0, 1.5 }, { 0.4, 3.5 }, { 1, 4 } }, Transparency = { { 0, 0.6 }, { 1, 1 } },
					Lifetime = { 0.5, 0.8 }, Speed = { 10, 16 }, Drag = 6, SpreadAngle = Vector2.new(80, 10),
					EmissionDirection = "Top", LightEmission = 0, ZOffset = 0.1 },
			},
			lights = { { name = "Flash", Color = BODY, Brightness = 0, Range = 10 } },
		},
		{ name = "Impact", offset = CFrame.new(0, 0, -6), emitters = { star(1, 6), sparks(16, 40) } },
	},
	screen = { { name = "ImpactFlash", class = "ColorCorrectionEffect", Contrast = 0.5, Saturation = -1,
		TintColor = Color3.fromHex("#D8EEFF"), Enabled = false } },
}

-- Hit confirmed on a target (server "Hit"), small star at the target's chest.
Specs.SeerImpact = {
	name = "SeerImpact",
	particles = {
		{ name = "Hit", offset = CFrame.new(0, 0.5, 0), emitters = { star(1, 3.2), glow(1, 2.6), sparks(8, 26) } },
	},
}

-- Spirit Vision Burst: three standing rings revealed in turn (inner -> outer), ground shockwave, sparks.
Specs.SeerBurst = {
	name = "SeerBurst",
	particles = {
		{ name = "Charge", offset = CFrame.new(0, 0.5, 0), emitters = {
			{ name = "Gather", EmitCount = 14, Texture = TEX.Glow, Color = { { 0, BODY }, { 1, CORE } },
				Size = { { 0, 0.8 }, { 1, 0.1 } }, Transparency = { { 0, 1 }, { 0.3, 0.2 }, { 1, 0 } },
				Lifetime = { 0.35, 0.4 }, Speed = { -14, -10 }, SpreadAngle = Vector2.new(180, 180),
				LightEmission = 1, ZOffset = 1 },
			glow(2, 6),
		}, lights = { { name = "Pulse", Color = BODY, Brightness = 0, Range = 14 } } },
		{ name = "RingA", offset = CFrame.new(0, 0, 0), crescents = {
			{ name = "Ring", radius = 3, arc = 360, width = 0.7, head = 0.5, color = { { 0, CORE }, { 1, BODY } },
				tail = 0.2, headT = 0, LightEmission = 1, segments = 8 } } },
		{ name = "RingB", offset = CFrame.new(0, -1.2, 0) * CFrame.Angles(math.rad(12), 0, 0), crescents = {
			{ name = "Ring", radius = 7, arc = 360, width = 1.0, head = 0.5, color = BODY, tail = 0.3, headT = 0.05,
				LightEmission = 1, segments = 8 } } },
		{ name = "RingC", offset = CFrame.new(0, -2.6, 0), crescents = {
			{ name = "Ring", radius = 11.5, arc = 360, width = 1.4, head = 0.5, color = { { 0, BODY }, { 1, INK } },
				tail = 0.4, headT = 0.1, LightEmission = 1, segments = 10 } } },
		{ name = "Floor", offset = CFrame.new(0, -2.8, 0), attributes = { GroundSnap = 0.05 }, emitters = {
			{ name = "Shock", EmitCount = 1, Texture = TEX.Ring, Color = { { 0, CORE }, { 0.4, BODY }, { 1, INK } },
				Size = { { 0, 2 }, { 0.4, 20 }, { 1, 25 } }, Transparency = { { 0, 0.1 }, { 0.6, 0.4 }, { 1, 1 } },
				Lifetime = { 0.55, 0.55 }, Speed = { 0.01, 0.01 }, Orientation = "VelocityPerpendicular",
				EmissionDirection = "Top", LightEmission = 1, ZOffset = 0.2 },
			{ name = "Spray", EmitCount = 24, Texture = TEX.Square, Color = { { 0, CORE }, { 1, BODY } },
				Size = { { 0, 0.4 }, { 1, 0.05 } }, Transparency = { { 0, 0 }, { 0.7, 0 }, { 1, 1 } },
				Lifetime = { 0.25, 0.45 }, Speed = { 40, 60 }, Drag = 6, SpreadAngle = Vector2.new(180, 8),
				Orientation = "VelocityParallel", Squash = -2.6, EmissionDirection = "Top", LightEmission = 1 },
		} },
	},
	screen = { { name = "BurstFlash", class = "ColorCorrectionEffect", Brightness = 0.25, Saturation = -0.4,
		TintColor = Color3.fromHex("#CFE9FF"), Enabled = false } },
}

-- Mist Step: grey-blue mist puff at the start and backward streaks.
Specs.SeerDash = {
	name = "SeerDash",
	particles = {
		{ name = "Puff", offset = CFrame.new(0, -0.5, 0), emitters = {
			{ name = "Mist", EmitCount = 10, Texture = TEX.Smoke, Color = { { 0, "#D8E6F5" }, { 1, "#7F9AB8" } },
				Size = { { 0, 1.2 }, { 0.3, 3 }, { 1, 3.6 } }, Transparency = { { 0, 0.35 }, { 0.5, 0.6 }, { 1, 1 } },
				Lifetime = { 0.4, 0.7 }, Speed = { 4, 8 }, Drag = 5, SpreadAngle = Vector2.new(70, 30),
				LightEmission = 0.3, ZOffset = 0.5 },
			{ name = "Streaks", EmitCount = 10, Texture = TEX.Square, Color = { { 0, CORE }, { 1, BODY_L } },
				Size = { { 0, 0.3 }, { 0.5, 0.45 }, { 1, 0.1 } }, Transparency = { { 0, 0.1 }, { 1, 1 } },
				Lifetime = { 0.18, 0.3 }, Speed = { 28, 36 }, Drag = 3, SpreadAngle = Vector2.new(12, 12),
				Orientation = "VelocityParallel", Squash = -2.8, EmissionDirection = "Back", LightEmission = 1 },
		} },
	},
}

-- Dodge: a thin mist at the target that a hit passed through.
Specs.SeerDodge = {
	name = "SeerDodge",
	particles = {
		{ name = "Wisp", offset = CFrame.new(0, 0, 0), emitters = {
			{ name = "Mist", EmitCount = 6, Texture = TEX.Smoke, Color = "#C8D8EA",
				Size = { { 0, 1 }, { 1, 2.6 } }, Transparency = { { 0, 0.5 }, { 1, 1 } },
				Lifetime = { 0.3, 0.5 }, Speed = { 2, 4 }, SpreadAngle = Vector2.new(180, 180),
				LightEmission = 0.3, ZOffset = 0.5 },
		} },
	},
}

return Specs
