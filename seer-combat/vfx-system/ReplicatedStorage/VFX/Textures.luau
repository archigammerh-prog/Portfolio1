--!strict
-- Every texture the Seer VFX system uses. All are uploaded, 1024x1024 Grid4x4 flipbooks unless noted.
--   Seer   = the 16 Seer flipbooks (2x render -> 256 px frames): A = frames 1-16, B = frames 17-32, Loop = 16-frame loop.
--   Elec   = your electric sheets, extracted (98 -> 256 px), navy background removed, recoloured to the Seer ramp.
--   Beam   = static strips for Beams (TextureMode Wrap).
--   KB     = particle textures from your KitsBlox packs (white, tinted by Color).
--   Glow   = Roblox built-in soft round glow.
local function id(n: number): string
	return "rbxassetid://" .. n
end

return {
	Seer = {
		burst_rings = { A = id(123635531738783), B = id(129688664141616) },
		burst_sparks = { A = id(82930320829701), B = id(121605877999435) },
		danger_eye_glare = { A = id(135056293869054), B = id(118683947296893) },
		danger_rune_ring = { A = id(113211575486670), B = id(106962328187066) },
		ethereal_trails = { A = id(86542236629562), B = id(75388921691142) },
		glow_map = { A = id(129657744570842), B = id(87296717042253), Loop = id(85939760718497) },
		h1_palm_impact = { A = id(122735080567923), B = id(111958532771030) },
		h2_kick_swoosh = { A = id(109517209930900), B = id(97387669683432) },
		h3_aoe_ring = { A = id(126886060852522), B = id(137726327649424) },
		h3_cane_crescent = { A = id(118283428910643), B = id(134878675158090) },
		idle_aura = { A = id(71478538614924), B = id(91188483735899), Loop = id(114740296954168) },
		probe_chain = { A = id(82891183536362), B = id(96342129622416) },
		probe_tarot_cards = { A = id(109982512895013), B = id(120388004890289) },
		slash_shader = { A = id(105318917877685), B = id(75990437926756) },
		spirit_particles = { A = id(105460296375907), B = id(75124933263127), Loop = id(94920744569429) },
		sprint_trail = { A = id(111612920965168), B = id(94564939474091) },
	},
	Elec = {
		orb = id(115841235265518), orb_hot = id(121093485902977), flower = id(139475297106542), pinwheel = id(112538267653986),
		crack_star = id(71520007191199), spark_spray = id(139400265551490), spark_spray_hot = id(111802861147402),
		x_slash = id(102806933317793), twinkle = id(114695426722281), strike = id(124962617402525), strike_thin = id(70480297994118),
		starburst = id(118562240197809), ring = id(111742611412477), ring_b = id(106089144298201), crescent = id(122385615553715),
		flame = id(121567446609999), chain = id(104605862248180), chain_b = id(103778392818333),
		sparks_dir = id(87180637672807), sparks_up = id(79208899972755),
	},
	Beam = { chain = id(70581899284071), lightning = id(110894466733039) },
	KB = {
		glowball = id(85747710871884), lens = id(103563110327535), streak = id(8985771515), star = id(112189862477193),
		twinkle = id(84438481173007), spark = id(12229343844), dust8 = id(128326216916563), shard = id(81845553321945),
		spikering = id(110265326121717), dot = id(77591378141559), fire2 = id(99044193651360), lens4 = id(128427660832868),
		crescent = id(118501776772738), wavesin = id(82388399646103),
	},
	Glow = "rbxasset://textures/particles/explosion01_implosion_main.dds",
	-- textures for the Blender VFX meshes (white-on-black masks; used with ForceField material)
	Mesh = {
		arc = id(125432738195610),    -- U along the arc, hot outer edge, streaks, tail fade
		ring = id(108905758422586),   -- tileable radial streaks, bright outer edge
		wall = id(129264981515755),   -- rising streaks for wave walls
		noise = id(78881190564981),   -- soft cloudy noise (orb shells, spirals, aura)
		rune = id(73009129889183),    -- LED-dot rune strip (rune rings)
		card = id(120576392561342),   -- tarot face
	},
	-- Roblox recentres imported MeshParts on their bounding box; this is the original origin (arc / ring centre)
	-- seen from the box centre, so sweeps, spins and scaling happen around the right point.
	MeshCenter = {
		VFX_Crescent_Body = Vector3.new(1.6527, 0.2779, 0), VFX_Crescent_Edge = Vector3.new(1.7123, 0.185, -0.0268),
		VFX_Crescent_Ink = Vector3.new(1.4679, 0.2066, 0.015), VFX_Ring = Vector3.new(0, 0.11, 0), VFX_Wall = Vector3.new(0, 0.9, 0),
		VFX_Spiral = Vector3.new(0.0743, 2, 0.0898), VFX_Orb = Vector3.zero, VFX_Star = Vector3.new(0.1615, -0.2934, 0.1342),
		VFX_ChainLink = Vector3.zero, VFX_Card = Vector3.zero,
	},
	Colors = {
		white = Color3.fromRGB(242, 254, 255), core = Color3.fromRGB(177, 253, 254), cyan = Color3.fromRGB(142, 241, 252),
		body = Color3.fromRGB(102, 190, 232), mid = Color3.fromRGB(68, 153, 205), deep = Color3.fromRGB(48, 116, 176),
		navy = Color3.fromRGB(22, 51, 77), ink = Color3.fromRGB(10, 26, 46),
		red = Color3.fromRGB(255, 80, 104), redcore = Color3.fromRGB(255, 214, 220),
	},
}
