--!strict
--[[
	GreatSwordVFX v3 (client only): the jade great sword style, built from sharp drawn flipbooks. Pooled pieces.

	Sheets: 16 frames drawn at 1024 px (tools/gs_vfx16.py, GS_SS=4) and packed as FOUR 2x2 sheets of 512 px frames
	(tools/gs_pack2x2.py): Roblox caps a texture at 1024 px, so one 4x4 sheet could only hold 256 px frames. A sheet
	effect plays as 4 chained emitters (each a quarter of the life, started back to back, same rotation).
		Includes high-res jade redraws of the vault reference effects: Seer AOE ring, burst rings, palm impact, kick swoosh,
	cane crescent, burst sparks, sprint trail, ethereal trails, slash shader, spirit motes, glow orb; electric crack star,
	X slash, spark spray, twinkle, starburst, spark fan, lightning ring, orb shards. v4: hits layer the jade impact with
	the v1 orange impact star; smoke is realistic (no toon smoke); ground breaks are black scorch only (no rocks).

	Slashes: the drawn slash on flat panels laid on the body's overall swing arc (an ideal arc round the chest from where
	the swing starts to where it ends, read from SwingArcs / the installed clip, not the twisting blade path): the main
	panel, two faint copies tilted about the swing direction (edge-on swings still read) and a wind-strand layer behind
	it. Frames follow the playing track's TimePosition, so hit-stop freezes them too.
	Depth: embers, outward rings of real smoke, black ground scorch.

	API
	  VFX.Swing(model, moveKey, track)        slash panels (on the body's overall swing arc), ground pieces for one move clip
	  VFX.Impact(target, kind, blocked)       hit on a target (reads the HitFrom attribute for direction)
	  VFX.Evade(model, kind)                  dodge / roll: smoke, speed lines, afterimages
	  VFX.Run(model)                          one sprint stride: streaks, wisps, a smoke kick
	  VFX.Block(model) / VFX.BlockHit(model)  guard glint / parry clash
	  VFX.Buff(model, seconds)                cast burst + blade aura while the buff lasts
	Debug: workspace.GreatSwordVFX:SetAttribute("Paused", true) freezes slashes and holds every pooled piece.
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Arcs = require(script.Parent:WaitForChild("SwingArcs")) :: any

local VFX = {}
VFX.Detail = 1 -- scales every particle count (0.6 on touch devices)

local SWORD_SCALE = 2.5 -- keep in step with SwingArcs and tools/setup_claymore.luau

local function id(n: number): string
	return "rbxassetid://" .. n
end
local HD = { -- 16 frames as four 2x2 sheets of 512 px frames (tools/gs_vfx16.py GS_SS=4 + gs_pack2x2.py), jade
	aoe_ring = { id(120358724777467), id(129396526260105), id(95112741907816), id(108601861067771) },
	aura_loop = { id(93565938358394), id(104874430851075), id(84389466938259), id(88861828671080) },
	buff_sigil = { id(131380209584643), id(98930558743160), id(94629155187288), id(128157042794340) },
	burst_rings = { id(93848903169177), id(105863477324310), id(73402015900947), id(70987836878956) },
	crack_star = { id(78312062655256), id(113789262553357), id(139258431030691), id(104264954895858) },
	dash_lines = { id(79891435438405), id(121598161119484), id(131698379055955), id(139543172812786) },
	ground_crack = { id(126008176087302), id(115739579924250), id(118812337054957), id(85408689851324) },
	impact_ink = { id(128890602510449), id(136843728901229), id(73749150203471), id(86866497390193) },
	impact_ring = { id(121645328654052), id(132992273951492), id(123451596108226), id(95551697735398) },
	impact_star = { id(102981987521200), id(140489555040512), id(72290840027519), id(84314231331343) },
	slash_heavy_a = { id(73966220041292), id(128946053847105), id(98523842639238), id(135476543390992) },
	slash_heavy_m = { id(79715958936236), id(107208836777749), id(123681673397999), id(91095729713883) },
	slash_light_a = { id(115216563802057), id(125639097879629), id(114298732179041), id(135620534028006) },
	slash_light_m = { id(139474772857664), id(117327903475745), id(73503936621974), id(80902547924947) },
	slash_wind_a = { id(92213970141886), id(112880985037306), id(98430496058249), id(116811450984570) },
	slash_wind_m = { id(73383778885953), id(83896266993902), id(131353601816912), id(140105436963179) },
	spark_burst = { id(109399484867191), id(129237375411548), id(88458472539692), id(117114229982028) },
	uprush = { id(86764049182347), id(70727312299607), id(99814823292856), id(118553452701570) },
	whirl_ring = { id(117747906077885), id(72060639415049), id(103368491084295), id(95280511136652) },
	x_slash = { id(81280508612843), id(109672881374177), id(76129140177476), id(109343252431349) },
	-- v4: the v1 orange impact star (hits = jade + old), black ground scorch (no rocks), realistic smoke (PhotoCraft
	-- clouds + shade/light volumes), and the rest of the vault's electric and Seer sheets redrawn in jade
	burst_sparks = { id(121400594241544), id(96276625248459), id(94606144582389), id(120237489809886) },
	cane_crescent = { id(72835577580303), id(138876566924334), id(108328118919716), id(116866672784913) },
	ethereal_trails = { id(109058827136243), id(82675897433239), id(82398390699619), id(72613709575642) },
	glow_orb = { id(79977518409495), id(97399764731518), id(137964938109209), id(110904076638583) },
	ground_scorch = { id(77441268825943), id(136302371869414), id(79837245007302), id(105095757162637) },
	impact_star_old = { id(106144781554030), id(100530356477707), id(111189294448780), id(135182802951178) },
	kick_swoosh = { id(101560810312798), id(111113476729766), id(100517648023293), id(115296879352134) },
	lightning_ring = { id(70895255647583), id(87080895867915), id(99454518417640), id(96409992927957) },
	orb_shards = { id(79563668139321), id(101864653092636), id(106497415965924), id(88050927502333) },
	palm_impact = { id(138169128350243), id(103410500622858), id(78911125447278), id(72076646297100) },
	rsmoke_dir = { id(82936125236395), id(75820507833589), id(70410185654358), id(102359283609897) },
	rsmoke_radial = { id(135261443137437), id(107972901784843), id(137923029924020), id(122373875230288) },
	slash_shader = { id(102099442390014), id(133754838558452), id(117417091448926), id(129098826489943) },
	spark_fan = { id(76053998467680), id(109826297700730), id(92182577662365), id(87113642633555) },
	spark_spray = { id(104147984216224), id(87315861096977), id(124271356875371), id(82025901388743) },
	spirit_motes = { id(116855925823131), id(104897013947663), id(85810049640724), id(125448561660527) },
	sprint_trail = { id(86104649371745), id(123808275283087), id(77943225463078), id(90172800752888) },
	starburst = { id(133980492739531), id(131217727178783), id(80366988828136), id(128503557721888) },
	twinkle = { id(70674094182701), id(91668850695653), id(125459037961900), id(83568241409904) },
}
local TEX = { -- small single textures (KitsBlox pack)
	kb_spark = id(12229343844), kb_shard = id(81845553321945), kb_dot = id(77591378141559), kb_star = id(112189862477193),
}
local TS_HD = { -- twin swords: the jade HD sheets recoloured (tools/twin_recolor.py) + new fire pieces (tools/twin_vfx_gen.py)
	aoe_ring_fire = { id(103700129792539), id(79418492595708), id(105462967659710), id(138380270808388) },
	aoe_ring_ice = { id(123649617631861), id(73015859465494), id(93868825999672), id(140021131954934) },
	aura_loop_fire = { id(137098445281228), id(136569224794809), id(113492853725446), id(113763534737976) },
	buff_sigil_fire = { id(135238380189624), id(139914733923058), id(125975246297474), id(130886140370030) },
	buff_sigil_ice = { id(78630835364117), id(104460969821191), id(129369447673267), id(107946626787771) },
	burst_rings_fire = { id(76115217330991), id(137061601514791), id(99928736748574), id(114176928783946) },
	burst_rings_ice = { id(137508676420629), id(109354519053026), id(87740279025133), id(82026122668201) },
	burst_sparks_fire = { id(117966044417565), id(74193206039998), id(73170434511753), id(127866369687209) },
	burst_sparks_ice = { id(119331446429101), id(102208127516096), id(140621368859336), id(88672044131552) },
	crack_star_ice = { id(97745153893535), id(136686343324753), id(100267446493220), id(87888146502969) },
	fire_ring = { id(126586743337635), id(133534015277945), id(105960891478323), id(112546094736866) },
	fire_burst = { id(87735240118937), id(94449682355065), id(121095739590877), id(100753697567358) },
	ice_burst = { id(104076914349297), id(71099358469995), id(113278571727681), id(106746571275352) },
	fire_swirl = { id(138597863503533), id(81575037471791), id(80410602993167), id(93444034731883) },
	flame_pillar = { id(108006565879179), id(118455528372504), id(85508688250747), id(123693831368703) },
	impact_ring_fire = { id(92010796085735), id(122324909036165), id(115409965198818), id(134630736375445) },
	impact_ring_ice = { id(72536004276201), id(120458414311382), id(120261441456655), id(79472417007183) },
	impact_star_fire = { id(107425039959923), id(95777804200260), id(123781270595701), id(128354966371371) },
	impact_star_ice = { id(138432907404474), id(80339080259188), id(134233192218872), id(71283202008414) },
	orb_shards_ice = { id(95258438899073), id(114431606981729), id(129597507880814), id(89723326941384) },
	slash_heavy_a_fire = { id(139520457991868), id(102824566269067), id(87457167153156), id(108946682930988) },
	slash_heavy_a_ice = { id(110118441184081), id(88559909265197), id(106584353328724), id(71440306933896) },
	slash_heavy_m_fire = { id(92962399573903), id(117317750881311), id(74955280583281), id(129874879974755) },
	slash_heavy_m_ice = { id(97026620443506), id(96047091196069), id(87174361638972), id(88786192272587) },
	slash_light_a_fire = { id(79295202286874), id(101818751250759), id(85450602995073), id(88301541801576) },
	slash_light_a_ice = { id(137553703972682), id(98984804398218), id(89052531185832), id(111077096477701) },
	slash_light_m_fire = { id(124832922558618), id(123035401580405), id(84312741531650), id(111139875329819) },
	slash_light_m_ice = { id(107359514348904), id(90800752148929), id(136858791191123), id(138094749380025) },
	slash_wind_a_fire = { id(76627831763553), id(120553782549168), id(132071865527272), id(115804063181665) },
	slash_wind_a_ice = { id(97737567509175), id(81253082437935), id(80334423951706), id(132562247031113) },
	slash_wind_m_fire = { id(115482007370107), id(73963577379471), id(70876123910382), id(85750831218293) },
	slash_wind_m_ice = { id(112176550430973), id(88301653172826), id(91732510166115), id(117472360687600) },
	spark_burst_fire = { id(84630355606682), id(107697571099830), id(81206271376417), id(74129267024617) },
	spark_burst_ice = { id(132386146982318), id(72419381718725), id(103756830699569), id(107189221650922) },
	spark_spray_fire = { id(122995523866340), id(112051297566052), id(138748462921038), id(88221512714145) },
	spark_spray_ice = { id(126511084696338), id(83775899261040), id(73901001168609), id(98313128874690) },
	starburst_fire = { id(128762116873976), id(110746206164776), id(80836753495983), id(131268304858713) },
	starburst_ice = { id(102640014998044), id(98514566545106), id(119613135950011), id(104107275054999) },
	uprush_fire = { id(86810114320557), id(82484498212234), id(130853745026881), id(81793947099716) },
	x_slash_fire = { id(99734126812447), id(136835106390842), id(97289049385824), id(88357512501905) },
	x_slash_ice = { id(139574188333906), id(81760617618117), id(82819820210527), id(75939418776905) },
}
local GRID2 = Enum.ParticleFlipbookLayout.Grid2x2
local PERP = Enum.ParticleOrientation.VelocityPerpendicular
local PAR = Enum.ParticleOrientation.VelocityParallel
local UPRIGHT = Enum.ParticleOrientation.FacingCameraWorldUp
-- jade palette (matches the claymore's inlay): white edge, jade body, deep green ink; breaks in black
local C = {
	white = Color3.fromRGB(240, 255, 248), edge = Color3.fromRGB(196, 251, 226), jade = Color3.fromRGB(64, 236, 170),
	body = Color3.fromRGB(51, 196, 149), deep = Color3.fromRGB(19, 107, 77),
	smoke = Color3.fromRGB(200, 204, 202),
}
VFX.Colors = C
-- twin swords: purple fire (right sword) and red ice (left sword)
local TC = {
	fireCore = Color3.fromRGB(250, 235, 255), fire = Color3.fromRGB(176, 92, 255), fireDeep = Color3.fromRGB(96, 24, 220),
	iceCore = Color3.fromRGB(255, 236, 240), ice = Color3.fromRGB(255, 46, 72), iceDeep = Color3.fromRGB(150, 0, 24),
}
VFX.TwinColors = TC
local function isTwin(m: Model?): boolean
	return m ~= nil and m:GetAttribute("CombatStyle") == "TwinSword"
end

local runtime = Workspace:FindFirstChild("GreatSwordVFX") or Instance.new("Folder")
runtime.Name = "GreatSwordVFX"
runtime.Parent = Workspace

local function paused(): boolean
	return runtime:GetAttribute("Paused") == true
end

-------------------------------------------------------------------------------- helpers
local function ns(v: any): NumberSequence
	if typeof(v) == "number" then
		return NumberSequence.new(v)
	end
	local k = {}
	for i, p in v do
		table.insert(k, NumberSequenceKeypoint.new(i == 1 and 0 or (i == #v and 1 or p[1]), p[2], p[3] or 0))
	end
	return NumberSequence.new(k)
end
local function cs(v: any): ColorSequence
	if typeof(v) == "Color3" then
		return ColorSequence.new(v)
	end
	local k = {}
	for i, p in v do
		table.insert(k, ColorSequenceKeypoint.new(i == 1 and 0 or (i == #v and 1 or p[1]), p[2]))
	end
	return ColorSequence.new(k)
end
local function nr(v: any): NumberRange
	return typeof(v) == "number" and NumberRange.new(v) or NumberRange.new(v[1], v[2])
end

local function holderPart(name: string): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.one * 0.2
	p.Transparency = 1
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	return p
end

-- one ParticleEmitter from a small spec table (disabled; fired with :Emit)
local function emitter(parent: Instance, e: any, texture: string?, life: number?, delay: number?): ParticleEmitter
	local pe = Instance.new("ParticleEmitter")
	pe.Name = e.Name or "E"
	pe.Texture = texture or TEX[e.Tex] or e.Tex
	pe.Enabled = false
	pe.Rate = e.Rate or 0
	pe.Lifetime = nr(life or e.Life or 0.3)
	pe.Size = ns(e.Size or 1)
	pe.Transparency = ns(e.Transp or 0)
	pe.Color = cs(e.Color or C.white)
	pe.LightEmission = e.LE or 1
	pe.LightInfluence = e.LI or 0
	pe.Brightness = e.Bright or 2
	pe.Orientation = e.Orient or Enum.ParticleOrientation.FacingCamera
	pe.EmissionDirection = e.Dir or Enum.NormalId.Top
	pe.Speed = nr(e.Speed or 0)
	pe.SpreadAngle = e.Spread or Vector2.zero
	pe.Drag = e.Drag or 0
	pe.Acceleration = e.Accel or Vector3.zero
	pe.Rotation = nr(e.Rot or { 0, 360 })
	pe.RotSpeed = nr(e.RotSpeed or 0)
	pe.ZOffset = e.Z or 0
	if e.Sheet then
		pe.FlipbookLayout = GRID2
		if e.Loop then
			pe.FlipbookMode = Enum.ParticleFlipbookMode.Loop
			pe.FlipbookFramerate = NumberRange.new(e.Fps or 6)
		else
			pe.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
		end
	end
	if delay and delay > 0 then
		pe:SetAttribute("Delay", delay)
	end
	pe.Parent = parent
	return pe
end
local function emit(pe: ParticleEmitter, n: number)
	pe:Emit(math.max(1, math.floor(n * VFX.Detail + 0.5)))
end

local function rootOf(m: Model?): BasePart?
	if not m then
		return nil
	end
	local r = m:FindFirstChild("HumanoidRootPart")
	return (r and r:IsA("BasePart")) and r or nil
end
local function swordOf(m: Model): Model?
	local s = m:FindFirstChild("GreatSword") or m:FindFirstChild("TwinSwords")
	return (s and s:IsA("Model")) and s or nil
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
local function groundY(pos: Vector3, ignore: { Instance }): number
	rayParams.FilterDescendantsInstances = ignore
	local hit = Workspace:Raycast(pos + Vector3.new(0, 1, 0), Vector3.new(0, -14, 0), rayParams)
	return hit and hit.Position.Y or (pos.Y - 3)
end

local function flatLook(cf: CFrame): CFrame
	local l = cf.LookVector * Vector3.new(1, 0, 1)
	l = l.Magnitude > 1e-3 and l.Unit or Vector3.new(0, 0, -1)
	return CFrame.lookAt(cf.Position, cf.Position + l)
end

local function busyBudget(): boolean
	return #runtime:GetChildren() > 120 -- far too many live pieces: skip decoration
end

-- on-screen rotation for a camera-facing card whose drawing points LEFT (-X): turn it onto the world direction dir
local function screenRot(dir: Vector3): number?
	local cam = Workspace.CurrentCamera
	if not cam then
		return nil
	end
	local sv = cam.CFrame:VectorToObjectSpace(dir)
	if math.abs(sv.X) + math.abs(sv.Y) < 0.25 then
		return nil -- points straight at / away from the camera
	end
	return 180 - math.deg(math.atan2(sv.Y, sv.X))
end

-------------------------------------------------------------------------------- bursts (pooled emitter sets)
--[[ A burst = an Attachment with a fixed set of emitters, acquired, moved, emitted and released after its life.
	Sheet entries (Sheet = HD name) become 4 chained emitters: part i plays frames 4i-3..4i over a quarter of the
	life, started (i-1) quarters late, all with one rotation per emit so the 16 frames read as one card. ]]
type Burst = { holder: Part, att: Attachment, groups: { [string]: { ParticleEmitter } }, specs: { [string]: any }, busy: boolean }
local burstPools: { [string]: { Burst } } = {}
local BURSTS: { [string]: { any } } = {
	impact = { -- every clean hit
		{ Name = "Flash", Tex = "kb_star", Life = 0.07, Size = { { 0, 1.5 }, { 1, 4.5 } }, Transp = { { 0, 0.15 }, { 1, 1 } }, Bright = 3, Z = 3 },
		{ Name = "Star", Sheet = "impact_star", Life = 0.4, Size = 7.5, Bright = 1.2, Z = 2 },
		{ Name = "StarBig", Sheet = "impact_star", Life = 0.48, Size = 11, Bright = 1.4, Z = 2 },
		-- the v1 orange impact star layered with the jade one, IN FRONT of the black ink: a hot orange core on the break
		{ Name = "Old", Sheet = "impact_star_old", Life = 0.38, Size = 7.5, Bright = 2, Z = 2.9 },
		{ Name = "OldBig", Sheet = "impact_star_old", Life = 0.46, Size = 11, Bright = 2.2, Z = 2.9 },
		{ Name = "Spray", Sheet = "spark_spray", Life = 0.4, Size = 9, Bright = 1.3, Z = 1.8 },
		{ Name = "Palm", Sheet = "palm_impact", Life = 0.42, Size = 8, Bright = 1.1, Z = 1.7 },
		{ Name = "Burst", Sheet = "starburst", Life = 0.5, Size = 13, Bright = 1.3, Z = 1.75 },
		{ Name = "Bits", Sheet = "burst_sparks", Life = 0.55, Size = 12, Bright = 1.4, Z = 1.65 },
		{ Name = "Bloom", Sheet = "glow_orb", Life = 0.2, Size = { { 0, 4 }, { 1, 7 } }, Transp = { { 0, 0.5 }, { 1, 1 } }, Bright = 0.5, Z = 1 },
		{ Name = "Crack", Sheet = "crack_star", Life = 0.45, Size = 10, Bright = 1.3, Z = 1.9 },
		{ Name = "Ring", Sheet = "impact_ring", Life = 0.38, Size = 13, Bright = 1.4, Z = 1.5 },
		{ Name = "RingSmall", Sheet = "impact_ring", Life = 0.32, Size = 8, Bright = 1.2, Z = 1.5 },
		{ Name = "Shock", Sheet = "aoe_ring", Life = 0.5, Size = 20, Bright = 0.9, Z = 1.4 },
		-- black ink in FRONT of the glow: the hit breaks things (impact-frame look)
		{ Name = "Ink", Sheet = "impact_ink", Life = 0.42, Size = 6, LE = 0, Bright = 1, Z = 2.6 },
		{ Name = "InkBig", Sheet = "impact_ink", Life = 0.5, Size = 8.5, LE = 0, Bright = 1, Z = 2.6 },
		{ Name = "Sparks", Tex = "kb_spark", Orient = PAR, Life = { 0.18, 0.42 }, Speed = { 28, 60 },
			Dir = Enum.NormalId.Front, Spread = Vector2.new(55, 55), Drag = 9, Accel = Vector3.new(0, -30, 0), Size = { { 0, 0.5 }, { 1, 0 } },
			Color = { { 0, C.white }, { 0.35, C.edge }, { 1, C.jade } }, Transp = { { 0, 0 }, { 1, 1 } }, Bright = 4, Z = 2 },
		{ Name = "Embers", Tex = "kb_dot", Life = { 0.8, 1.5 }, Speed = { 3, 9 }, Spread = Vector2.new(180, 180), Drag = 3,
			Accel = Vector3.new(0, 4, 0), Size = { { 0, 0.22 }, { 0.2, 0.3 }, { 1, 0 } }, Color = { { 0, C.white }, { 1, C.jade } }, Bright = 3, Z = 1.6 },
	},
	blocked = {
		{ Name = "Flash", Tex = "kb_star", Life = 0.08, Size = { { 0, 2 }, { 1, 5 } }, Transp = { { 0, 0.1 }, { 1, 1 } }, Color = C.edge, Bright = 3.5, Z = 3 },
		{ Name = "Clash", Sheet = "spark_burst", Life = 0.4, Size = 8, Bright = 1.8, Z = 2 },
		{ Name = "X", Sheet = "x_slash", Life = 0.4, Size = 6, Bright = 1.4, Z = 1.9 },
		{ Name = "Fan", Sheet = "spark_fan", Life = 0.45, Size = 9, Bright = 1.5, Z = 1.8 },
		{ Name = "Twinkle", Sheet = "twinkle", Life = 0.4, Size = 5, Bright = 1.8, Z = 2.1 },
		{ Name = "Sparks", Tex = "kb_spark", Orient = PAR, Life = { 0.15, 0.35 }, Speed = { 24, 52 },
			Dir = Enum.NormalId.Front, Spread = Vector2.new(70, 70), Drag = 8, Accel = Vector3.new(0, -34, 0), Size = { { 0, 0.42 }, { 1, 0 } },
			Color = { { 0, C.white }, { 0.5, C.edge }, { 1, C.jade } }, Transp = { { 0, 0 }, { 1, 1 } }, Bright = 4, Z = 2 },
	},
	-- (ground marks and rings moved to decals: see the decals section)
	puff = { -- one puff of realistic smoke (alpha sheet: clouds texture with shade and light volumes), lit by the scene
		-- real smoke is far denser than toon smoke: smaller cards, a third see-through. Z 2.2-2.6 draws the card that
		-- far toward the camera: at 0.4 the lower half of the camera-facing card sank into the floor and was cut on a
		-- hard straight line (seen from a 3/4 view)
		{ Name = "Puff", Sheet = "rsmoke_radial", Life = 0.95, Size = 6, Transp = 0.35, LE = 0, LI = 0.55, Bright = 1.1, Color = C.smoke, Z = 2.2 },
		{ Name = "Dir", Sheet = "rsmoke_dir", Life = 0.9, Size = 7, Transp = 0.35, Rot = 0, LE = 0, LI = 0.55, Bright = 1.1, Color = C.smoke, Z = 2.2 },
		{ Name = "Big", Sheet = "rsmoke_radial", Life = 1.2, Size = 9.5, Transp = 0.4, LE = 0, LI = 0.55, Bright = 1.1, Color = C.smoke, Z = 2.6 },
	},
	debris = { -- embers kicked up from the floor (no rocks)
		{ Name = "Embers", Tex = "kb_dot", Life = { 1, 1.8 }, Speed = { 2, 7 }, Spread = Vector2.new(60, 60), Drag = 2,
			Accel = Vector3.new(0, 3, 0), Size = { { 0, 0.25 }, { 0.2, 0.32 }, { 1, 0 } }, Color = { { 0, C.white }, { 1, C.jade } }, Bright = 3 },
	},
	upcard = { -- bottom of the sheet = ground: place the burst about half its size above the floor
		{ Name = "Card", Sheet = "uprush", Orient = UPRIGHT, Life = 0.42, Size = 10, Rot = 0, Bright = 1.8, Z = 0.5 },
	},
	dash = { -- speed lines (camera-facing; rotated per emit so the line heads point along the dodge on screen)
		{ Name = "Lines", Sheet = "dash_lines", Life = 0.34, Size = 10, Bright = 1.6, Z = 1 },
	},
	cast = { -- buff cast: Seer burst rings, electric orb bursting into shards, spirit motes (all jade) + motes
		{ Name = "Rings", Sheet = "burst_rings", Life = 0.7, Size = 12, Rot = 0, Bright = 1.4, Z = 1 },
		{ Name = "Orb", Sheet = "orb_shards", Life = 0.6, Size = 9, Bright = 1.4, Z = 1.2 },
		{ Name = "Spirit", Sheet = "spirit_motes", Life = 1.1, Size = 9, Rot = 0, Bright = 1.2, Z = 0.8 },
		{ Name = "Motes", Tex = "kb_dot", Life = { 0.5, 0.9 }, Speed = { 8, 18 }, Spread = Vector2.new(25, 25), Drag = 2,
			Size = { { 0, 0.3 }, { 1, 0 } }, Color = C.edge, Bright = 3 },
	},
	glint = { -- blade glint: electric X + twinkle star (redrawn in jade)
		{ Name = "Glint", Sheet = "x_slash", Life = 0.4, Size = 3.8, Bright = 1.8, Z = 2 },
		{ Name = "Twinkle", Sheet = "twinkle", Life = 0.45, Size = 4.5, Bright = 2, Z = 2.1 },
	},
	run = { -- sprint: Seer sprint streaks + ethereal trails behind the runner (rotated onto the run on screen)
		{ Name = "Trail", Sheet = "sprint_trail", Life = 0.45, Size = 5.5, Bright = 0.8, Z = 0.5 },
		{ Name = "Wisp", Sheet = "ethereal_trails", Life = 0.55, Size = 5, Bright = 0.55, Z = 0.4 },
	},
	edge = { -- the blade tip at the end of a heavy swing: X slash + crack star
		{ Name = "X", Sheet = "x_slash", Life = 0.4, Size = 7, Bright = 1.4, Z = 1.5 },
		{ Name = "Star", Sheet = "crack_star", Life = 0.42, Size = 6, Bright = 1.3, Z = 1.6 },
		{ Name = "Swoosh", Sheet = "kick_swoosh", Life = 0.45, Size = 10, Bright = 1.2, Z = 1.3 },
		{ Name = "Crescent", Sheet = "cane_crescent", Life = 0.45, Size = 9, Bright = 1.2, Z = 1.35 },
		{ Name = "Shader", Sheet = "slash_shader", Life = 0.4, Size = 8, Bright = 1.3, Z = 1.4 },
	},
}
-- twin-sword bursts: the same layering as the jade ones, in the two elements (recoloured sheets + new fire pieces)
local function sparks(col: Color3, core: Color3, n: string?): any
	return { Name = n or "Sparks", Tex = "kb_spark", Orient = PAR, Life = { 0.18, 0.42 }, Speed = { 28, 60 },
		Dir = Enum.NormalId.Front, Spread = Vector2.new(55, 55), Drag = 9, Accel = Vector3.new(0, -30, 0), Size = { { 0, 0.5 }, { 1, 0 } },
		Color = { { 0, core }, { 0.35, col }, { 1, col } }, Transp = { { 0, 0 }, { 1, 1 } }, Bright = 4, Z = 2 }
end
local function flash(core: Color3): any
	return { Name = "Flash", Tex = "kb_star", Life = 0.07, Size = { { 0, 1.5 }, { 1, 5 } }, Transp = { { 0, 0.15 }, { 1, 1 } }, Color = core, Bright = 3, Z = 3 }
end
local function flat(name: string, sheet: string, life: number, size: number, bright: number): any
	-- a ring lying on the floor: perpendicular to a tiny upward velocity
	return { Name = name, Sheet = sheet, Orient = PERP, Dir = Enum.NormalId.Top, Speed = 0.01, Life = life, Size = size, Bright = bright, Z = 0.2 }
end
BURSTS.impact_fire = {
	flash(TC.fireCore),
	{ Name = "Star", Sheet = "impact_star_fire", Life = 0.4, Size = 7.5, Bright = 1.3, Z = 2 },
	{ Name = "StarBig", Sheet = "impact_star_fire", Life = 0.48, Size = 11, Bright = 1.5, Z = 2 },
	{ Name = "Swirl", Sheet = "fire_swirl", Life = 0.5, Size = 7, Bright = 1.5, Z = 2.3 },
	{ Name = "Spray", Sheet = "spark_spray_fire", Life = 0.4, Size = 9, Bright = 1.3, Z = 1.8 },
	{ Name = "Burst", Sheet = "starburst_fire", Life = 0.5, Size = 12, Bright = 1.3, Z = 1.75 },
	{ Name = "Bits", Sheet = "burst_sparks_fire", Life = 0.55, Size = 11, Bright = 1.4, Z = 1.65 },
	{ Name = "Ring", Sheet = "impact_ring_fire", Life = 0.38, Size = 12, Bright = 1.4, Z = 1.5 },
	{ Name = "Flame", Sheet = "flame_pillar", Orient = UPRIGHT, Life = 0.7, Size = 8, Rot = 0, Bright = 1.3, Z = 1.2 },
	{ Name = "Explode", Sheet = "fire_burst", Life = 0.55, Size = 10, Bright = 1.3, Z = 2.1 },
	{ Name = "FireRing", Sheet = "fire_ring", Life = 0.5, Size = 11, Bright = 1.3, Z = 1.9 },
	sparks(TC.fire, TC.fireCore),
	{ Name = "Embers", Tex = "kb_dot", Life = { 0.7, 1.3 }, Speed = { 3, 9 }, Spread = Vector2.new(180, 180), Drag = 3,
		Accel = Vector3.new(0, 8, 0), Size = { { 0, 0.24 }, { 0.2, 0.32 }, { 1, 0 } }, Color = { { 0, TC.fireCore }, { 1, TC.fire } }, Bright = 3, Z = 1.6 },
}
BURSTS.impact_ice = {
	flash(TC.iceCore),
	{ Name = "Star", Sheet = "impact_star_ice", Life = 0.4, Size = 7.5, Bright = 1.3, Z = 2 },
	{ Name = "StarBig", Sheet = "impact_star_ice", Life = 0.48, Size = 11, Bright = 1.5, Z = 2 },
	{ Name = "Crack", Sheet = "crack_star_ice", Life = 0.45, Size = 10, Bright = 1.3, Z = 1.9 },
	{ Name = "Shards", Sheet = "orb_shards_ice", Life = 0.55, Size = 9, Bright = 1.4, Z = 2.2 },
	{ Name = "Spray", Sheet = "spark_spray_ice", Life = 0.4, Size = 9, Bright = 1.3, Z = 1.8 },
	{ Name = "Bits", Sheet = "burst_sparks_ice", Life = 0.55, Size = 11, Bright = 1.4, Z = 1.65 },
	{ Name = "Ring", Sheet = "impact_ring_ice", Life = 0.38, Size = 12, Bright = 1.4, Z = 1.5 },
	-- black ink splattered in front of the red (the reference: a red cut over black splatter)
	{ Name = "Ink", Sheet = "impact_ink", Life = 0.45, Size = 7, LE = 0, Bright = 1, Z = 2.6 },
	{ Name = "InkBig", Sheet = "impact_ink", Life = 0.55, Size = 9.5, LE = 0, Bright = 1, Z = 2.6 },
	{ Name = "IceBurst", Sheet = "ice_burst", Orient = UPRIGHT, Life = 0.6, Size = 9, Rot = 0, Bright = 1.2, Z = 2.2 },
	sparks(TC.ice, TC.iceCore),
	{ Name = "Chips", Tex = "kb_shard", Life = { 0.5, 0.9 }, Speed = { 10, 22 }, Spread = Vector2.new(70, 70), Dir = Enum.NormalId.Front,
		Drag = 2, Accel = Vector3.new(0, -40, 0), Size = { { 0, 0.5 }, { 1, 0.2 } }, Color = TC.ice, Bright = 2.5, RotSpeed = { -400, 400 }, Z = 1.8 },
}
BURSTS.blocked_fire = { flash(TC.fireCore), { Name = "Clash", Sheet = "spark_burst_fire", Life = 0.4, Size = 8, Bright = 1.8, Z = 2 },
	{ Name = "X", Sheet = "x_slash_fire", Life = 0.4, Size = 6, Bright = 1.4, Z = 1.9 }, sparks(TC.fire, TC.fireCore) }
BURSTS.blocked_ice = { flash(TC.iceCore), { Name = "Clash", Sheet = "spark_burst_ice", Life = 0.4, Size = 8, Bright = 1.8, Z = 2 },
	{ Name = "X", Sheet = "x_slash_ice", Life = 0.4, Size = 6, Bright = 1.4, Z = 1.9 }, sparks(TC.ice, TC.iceCore) }
BURSTS.edge_fire = { { Name = "X", Sheet = "x_slash_fire", Life = 0.4, Size = 7, Bright = 1.4, Z = 1.5 },
	{ Name = "Star", Sheet = "starburst_fire", Life = 0.45, Size = 8, Bright = 1.3, Z = 1.6 } }
BURSTS.edge_ice = { { Name = "X", Sheet = "x_slash_ice", Life = 0.4, Size = 7, Bright = 1.4, Z = 1.5 },
	{ Name = "Star", Sheet = "crack_star_ice", Life = 0.42, Size = 7, Bright = 1.3, Z = 1.6 } }
BURSTS.pillar_fire = { -- a purple fire column on a magic circle (the reference): bottom of the sheet = the floor
	{ Name = "Flame", Sheet = "flame_pillar", Orient = UPRIGHT, Life = 0.9, Size = 16, Rot = 0, Bright = 1.05, Z = 0.6 },
	{ Name = "FlameSmall", Sheet = "flame_pillar", Orient = UPRIGHT, Life = 0.7, Size = 10, Rot = 0, Bright = 1.2, Z = 0.8 },
	{ Name = "Swirl", Sheet = "fire_swirl", Life = 0.6, Size = 9, Bright = 1.5, Z = 1 },
	{ Name = "Embers", Tex = "kb_dot", Life = { 0.8, 1.6 }, Speed = { 4, 12 }, Spread = Vector2.new(30, 30), Drag = 1.5,
		Accel = Vector3.new(0, 10, 0), Size = { { 0, 0.3 }, { 1, 0 } }, Color = { { 0, TC.fireCore }, { 1, TC.fire } }, Bright = 3 },
}
BURSTS.shock_fire = { flat("Shock", "aoe_ring_fire", 0.55, 18, 1.2), flat("Rings", "burst_rings_fire", 0.6, 11, 1.4),
	flat("FireRing", "fire_ring", 0.6, 16, 1.4),
	flat("Sigil", "buff_sigil_fire", 1.0, 14, 1.4) }
BURSTS.shock_ice = { flat("Shock", "aoe_ring_ice", 0.55, 18, 1.2), flat("Rings", "burst_rings_ice", 0.6, 11, 1.4),
	flat("Sigil", "buff_sigil_ice", 1.0, 14, 1.4), flat("Crack", "crack_star_ice", 0.6, 12, 1.2) }
BURSTS.cast_fire = { { Name = "Rings", Sheet = "burst_rings_fire", Life = 0.7, Size = 12, Rot = 0, Bright = 1.4, Z = 1 },
	{ Name = "Swirl", Sheet = "fire_swirl", Life = 0.8, Size = 12, Bright = 1.5, Z = 1.2 },
	{ Name = "Motes", Tex = "kb_dot", Life = { 0.5, 0.9 }, Speed = { 8, 18 }, Spread = Vector2.new(25, 25), Drag = 2, Size = { { 0, 0.3 }, { 1, 0 } }, Color = TC.fire, Bright = 3 } }
BURSTS.cast_ice = { { Name = "Rings", Sheet = "burst_rings_ice", Life = 0.7, Size = 12, Rot = 0, Bright = 1.4, Z = 1 },
	{ Name = "Shards", Sheet = "orb_shards_ice", Life = 0.7, Size = 10, Bright = 1.4, Z = 1.2 },
	{ Name = "Motes", Tex = "kb_shard", Life = { 0.5, 0.9 }, Speed = { 8, 18 }, Spread = Vector2.new(25, 25), Drag = 2, Size = { { 0, 0.4 }, { 1, 0 } }, Color = TC.ice, Bright = 3, RotSpeed = { -300, 300 } } }
BURSTS.ice_fan = { -- the anime ice burst standing up from the floor (bottom of the sheet = the floor)
	{ Name = "IceBurst", Sheet = "ice_burst", Orient = UPRIGHT, Life = 0.75, Size = 16, Rot = 0, Bright = 1.2, Z = 0.6 },
}
BURSTS.evade_twin = { -- dodge / roll in the twin theme: a purple flame lick and red ice chips where it starts
	{ Name = "Swirl", Sheet = "fire_swirl", Life = 0.4, Size = 6, Bright = 1.4, Z = 1 },
	{ Name = "Explode", Sheet = "fire_burst", Life = 0.4, Size = 6, Bright = 1.2, Z = 0.9 },
	{ Name = "Chips", Tex = "kb_shard", Life = { 0.4, 0.8 }, Speed = { 6, 14 }, Spread = Vector2.new(80, 80), Dir = Enum.NormalId.Top,
		Drag = 2, Accel = Vector3.new(0, -35, 0), Size = { { 0, 0.45 }, { 1, 0.15 } }, Color = TC.ice, Bright = 2.5, RotSpeed = { -400, 400 } },
	{ Name = "Embers", Tex = "kb_dot", Life = { 0.4, 0.8 }, Speed = { 3, 8 }, Spread = Vector2.new(90, 90), Dir = Enum.NormalId.Top,
		Accel = Vector3.new(0, 6, 0), Size = { { 0, 0.3 }, { 1, 0 } }, Color = { { 0, TC.fireCore }, { 1, TC.fire } }, Bright = 3 },
}
BURSTS.upcard_fire = { { Name = "Card", Sheet = "uprush_fire", Orient = UPRIGHT, Life = 0.42, Size = 10, Rot = 0, Bright = 1.8, Z = 0.5 } }
BURSTS.trail_twin = { -- sprint: purple embers and red ice chips shed behind the runner
	{ Name = "Fire", Tex = "kb_dot", Life = { 0.3, 0.6 }, Speed = { 1, 3 }, Spread = Vector2.new(60, 60), Accel = Vector3.new(0, 6, 0),
		Size = { { 0, 0.32 }, { 1, 0 } }, Color = { { 0, TC.fireCore }, { 1, TC.fire } }, Bright = 3 },
	{ Name = "Ice", Tex = "kb_shard", Life = { 0.3, 0.6 }, Speed = { 1, 3 }, Spread = Vector2.new(60, 60), Accel = Vector3.new(0, -12, 0),
		Size = { { 0, 0.35 }, { 1, 0 } }, Color = TC.ice, Bright = 2.5, RotSpeed = { -300, 300 } },
}

local function acquireBurst(kind: string): Burst
	local pool = burstPools[kind]
	if not pool then
		pool = {}
		burstPools[kind] = pool
	end
	for _, b in pool do
		if not b.busy then
			b.busy = true
			return b
		end
	end
	local holder = holderPart("Burst_" .. kind)
	local att = Instance.new("Attachment")
	att.Parent = holder
	local b: Burst = { holder = holder, att = att, groups = {}, specs = {}, busy = true }
	for _, e in BURSTS[kind] do
		local g = {}
		if e.Sheet then
			local q = e.Life / 4
			for i, tex in (HD[e.Sheet] or TS_HD[e.Sheet]) do
				table.insert(g, emitter(att, e, tex, q, (i - 1) * q))
			end
		else
			table.insert(g, emitter(att, e))
		end
		b.groups[e.Name] = g
		b.specs[e.Name] = e
	end
	if #pool < 16 then
		table.insert(pool, b)
	end
	return b
end
-- fire a burst at cf (Front = -Z of cf is the main direction); counts = { [name] = n }; rot = on-screen rotation
local function burst(kind: string, cf: CFrame, counts: { [string]: number }, life: number?, rot: number?)
	local b = acquireBurst(kind)
	b.holder.CFrame = cf
	b.holder.Parent = runtime
	for name, n in counts do
		local g = b.groups[name]
		if g and n > 0 then
			local e = b.specs[name]
			if e.Sheet then
				-- one rotation for the 4 chained parts (fixed by the spec, the caller, or random per emit)
				local r = rot or (typeof(e.Rot) == "number" and e.Rot) or math.random() * 360
				for _, pe in g do
					pe.Rotation = NumberRange.new(r)
				end
			elseif rot then
				g[1].Rotation = NumberRange.new(rot)
			end
			for _, pe in g do
				local delay = pe:GetAttribute("Delay") :: number?
				if delay then
					task.delay(delay, function()
						if b.busy then
							emit(pe, n)
						end
					end)
				else
					emit(pe, n)
				end
			end
		end
	end
	task.delay(life or 1, function()
		while paused() do -- debug freeze
			task.wait(0.1)
		end
		for _, g in b.groups do
			for _, pe in g do
				pe:Clear()
			end
		end
		b.holder.Parent = nil
		b.busy = false
	end)
end

-------------------------------------------------------------------------------- short-lived point light
local lightPart = holderPart("VFXLight")
local light = Instance.new("PointLight")
light.Shadows = false
light.Brightness = 0
light.Parent = lightPart
local lightToken = 0
local function flashLight(pos: Vector3, color: Color3, brightness: number, range: number, time: number)
	lightToken += 1
	local my = lightToken
	lightPart.Position = pos
	lightPart.Parent = runtime
	light.Color, light.Range, light.Brightness = color, range, brightness
	TweenService:Create(light, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0 }):Play()
	task.delay(time, function()
		if lightToken == my then
			lightPart.Parent = nil
		end
	end)
end

-------------------------------------------------------------------------------- slash panels
--[[ The drawn slash flipbook on flat panels laid in the real swing plane (SurfaceGuis can be aimed exactly; particles
	can't). Front face = the alpha sheet, back face = its per-frame mirror, so the crescent stays consistent with the
	swing from both sides. Sheet layout: head on the right, arc convex upward, swing left to right.
	16 frames = 4 images of 2x2 (512 px frames): the image swaps every 4 frames. ]]
local PANEL = {
	light = { front = HD.slash_light_a, back = HD.slash_light_m, width = 0.8, fps = 34, bright = 2.1 },
	heavy = { front = HD.slash_heavy_a, back = HD.slash_heavy_m, width = 0.64, fps = 30, bright = 2.5 },
	wind = { front = HD.slash_wind_a, back = HD.slash_wind_m, width = 0.8, fps = 28, bright = 1.8 },
}
for _, el in { "fire", "ice" } do -- twin swords: the same panels in each element
	PANEL["light_" .. el] = { front = TS_HD["slash_light_a_" .. el], back = TS_HD["slash_light_m_" .. el], width = 0.8, fps = 34, bright = 2.1 }
	PANEL["heavy_" .. el] = { front = TS_HD["slash_heavy_a_" .. el], back = TS_HD["slash_heavy_m_" .. el], width = 0.64, fps = 30, bright = 2.5 }
	PANEL["wind_" .. el] = { front = TS_HD["slash_wind_a_" .. el], back = TS_HD["slash_wind_m_" .. el], width = 0.8, fps = 28, bright = 1.8 }
end
-- layers per slash: { kind override, tilt about the swing direction, fade, scale, lag (s) }
local LAYERS = {
	{ false, 0, 0, 1.08, 0 }, -- main (a touch bigger than the blade path: reads heavier)
	{ false, math.rad(26), 0.55, 1, 0 }, -- tilted copies: edge-on swings still read
	{ false, math.rad(-26), 0.55, 1, 0 },
	{ "wind", 0, 0.15, 1.14, 0.03 }, -- wind strands behind, a touch bigger and later (depth)
}
type Panel = { part: Part, imgs: { ImageLabel }, busy: boolean }
local panelPool: { Panel } = {}
local function acquirePanel(): Panel
	for _, pn in panelPool do
		if not pn.busy then
			pn.busy = true
			return pn
		end
	end
	local part = holderPart("SlashPanel")
	local pn: Panel = { part = part, imgs = {}, busy = true }
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local sg = Instance.new("SurfaceGui")
		sg.Face = face
		sg.LightInfluence = 0
		sg.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		sg.CanvasSize = Vector2.new(512, 512)
		sg.Parent = part
		local clip = Instance.new("Frame")
		clip.Size = UDim2.fromScale(1, 1)
		clip.BackgroundTransparency = 1
		clip.ClipsDescendants = true
		clip.Parent = sg
		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.Size = UDim2.fromScale(2, 2)
		img.Parent = clip
		table.insert(pn.imgs, img)
	end
	if #panelPool < 20 then
		table.insert(panelPool, pn)
	end
	return pn
end

-- The slash follows the body's OVERALL swing, not the blade (the user: "the vfx of the swings dont follow the
-- sword but the overall movement"). The blade path twists with the wrists, so a slash laid on it wobbled, tilted
-- oddly and sat off the body. Instead: from the last 70% of the blade path take only where the swing starts, passes
-- and ends, as directions from the chest, and lay an IDEAL arc on a circle round the chest (radius = the blade's mean
-- reach) from the start direction to the end direction (at least 110 deg, so short swings still read as a sweep).
-- The panel is fitted to that arc: centre, normal (motion is CCW around it), and "up" = toward the middle of the
-- arc. Panel axes: Y = up, Z = normal, so its Front face looks along -normal, where the swing reads clockwise like
-- the sheet. arc.idealEnd = the arc's end point (HRP space) for the end-of-swing pieces. Cached on the arc table.
local CHEST = Vector3.new(0, 0.6, 0)
local function idealArc(arc: any): { Vector3 }?
	local tips = arc.tip
	local i0 = math.max(1, math.floor(#tips * 0.3))
	if #tips - i0 < 2 then
		return nil
	end
	local ps, pm, pe = tips[i0], tips[math.floor((i0 + #tips) / 2)], tips[#tips]
	-- the 2.5x blade's low swings drive the tip ~7 studs under the floor: keep each direction at most 30 deg below
	-- the horizon, so the arc is the body's sweep at waist height, not a plane dug into the ground
	local function flat(v: Vector3): Vector3
		local h = Vector3.new(v.X, 0, v.Z).Magnitude
		return Vector3.new(v.X, math.max(v.Y, -h * 0.577), v.Z)
	end
	local ds, dm, de = flat(ps - CHEST), flat(pm - CHEST), flat(pe - CHEST)
	if ds.Magnitude < 0.5 or dm.Magnitude < 0.5 or de.Magnitude < 0.5 then
		return nil
	end
	local nrm = ds.Unit:Cross(dm.Unit) + dm.Unit:Cross(de.Unit)
	if nrm.Magnitude < 1e-3 then
		return nil
	end
	nrm = nrm.Unit
	local x = ds - nrm * ds:Dot(nrm)
	if x.Magnitude < 1e-3 then
		return nil
	end
	x = x.Unit
	local y = nrm:Cross(x)
	local function ang(v: Vector3): number
		local a = math.atan2(v:Dot(y), v:Dot(x))
		return a < 0 and a + 2 * math.pi or a
	end
	local aM, aE = ang(dm), ang(de)
	if aE < aM then -- the end must lie past the middle going CCW
		aE += 2 * math.pi
	end
	local a0, a1 = 0, math.min(aE, math.rad(300))
	local sweep = a1 - a0
	if sweep < math.rad(110) then -- widen round the middle of the swing
		local mid = (a0 + a1) / 2
		a0, a1 = mid - math.rad(55), mid + math.rad(55)
	end
	local R = 0
	for i = i0, #tips do
		R += (tips[i] - CHEST).Magnitude
	end
	R = math.clamp(R / (#tips - i0 + 1), 6, 9) -- about the blade's reach round the body
	local pts = {}
	for k = 0, 12 do
		local a = a0 + (a1 - a0) * k / 12
		local q = CHEST + (x * math.cos(a) + y * math.sin(a)) * R
		table.insert(pts, Vector3.new(q.X, math.max(q.Y, -2.8), q.Z)) -- the floor is 3 studs under the root
	end
	arc.idealEnd = pts[#pts]
	return pts
end
local function panelFrame(arc: any): (CFrame?, number)
	if arc.panelCF ~= nil then
		return arc.panelCF or nil, arc.panelSpan
	end
	arc.panelCF, arc.panelSpan = false, 0
	local pts = idealArc(arc)
	if not pts or #pts < 3 then
		return nil, 0
	end
	local c = Vector3.zero
	for _, q in pts do
		c += q
	end
	c /= #pts
	local nrm = Vector3.zero
	for i = 1, #pts - 1 do
		nrm += (pts[i] - c):Cross(pts[i + 1] - c)
	end
	if nrm.Magnitude < 1e-3 then
		return nil, 0
	end
	nrm = nrm.Unit
	local mid = pts[math.floor(#pts / 2) + 1] - c
	local up = mid - nrm * mid:Dot(nrm)
	if up.Magnitude < 1e-3 then
		return nil, 0
	end
	up = up.Unit
	local span = 0
	for i = 1, #pts do
		for j = i + 1, #pts do
			span = math.max(span, (pts[i] - pts[j]).Magnitude)
		end
	end
	arc.panelCF, arc.panelSpan = CFrame.fromMatrix(c, up:Cross(nrm), up, nrm), span
	return arc.panelCF, span
end

local function playPanel(model: Model, arc: any, kind: string, clock: () -> number, tilt: number, fade: number, scale: number, lag: number)
	local root = rootOf(model)
	local spec = PANEL[kind]
	if not (root and spec) then
		return
	end
	local base, span = panelFrame(arc)
	if not base then
		return
	end
	-- tilt about the panel's X axis (the swing direction at the top of the arc)
	local localCF = (base :: CFrame) * CFrame.Angles(tilt, 0, 0)
	local pn = acquirePanel()
	local S = span / spec.width * 1.05 * scale
	pn.part.Size = Vector3.new(S, S, 0.05)
	for _, img in pn.imgs do
		img.ImageTransparency = 1
		local sg = (img.Parent :: Instance).Parent :: SurfaceGui
		sg.Brightness = spec.bright
	end
	-- the drawing's sweep (frames 0-2) is stretched over the blade's real swing (arc.t[1] -> arc.t[end]), so the
	-- crescent grows exactly as the blade passes; the hold and break-up (frames 3-15) play after it at spec.fps
	local tA, tEnd = arc.t[1] + lag, arc.t[#arc.t]
	local tB = tEnd + lag
	local SWEEP = 3
	pn.part.CFrame = root.CFrame * localCF
	pn.part.Parent = runtime
	local frozen = false
	local sheet = -1
	local wall0, lastFrame = os.clock(), os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local now = os.clock()
		if paused() then -- debug freeze
			wall0 += now - lastFrame
		end
		lastFrame = now
		local tc = clock()
		if not frozen then
			if tc > tEnd or not root.Parent then
				frozen = true -- the slash stays where it was made
			else
				pn.part.CFrame = root.CFrame * localCF
			end
		end
		local f
		if tc < tA then
			f = -1
		elseif tc < tB then
			f = math.floor(SWEEP * (tc - tA) / math.max(1e-3, tB - tA))
		else
			f = SWEEP + math.floor((tc - tB) * spec.fps)
		end
		if f >= 16 or now - wall0 > 6 then
			conn:Disconnect()
			pn.part.Parent = nil
			pn.busy = false
			return
		end
		if f < 0 then
			for _, img in pn.imgs do
				img.ImageTransparency = 1
			end
			return
		end
		local part, j = f // 4, f % 4
		if part ~= sheet then
			sheet = part
			pn.imgs[1].Image, pn.imgs[2].Image = spec.front[part + 1], spec.back[part + 1]
		end
		for _, img in pn.imgs do
			img.ImageTransparency = fade
			img.Position = UDim2.fromScale(-(j % 2), -(j // 2))
		end
	end)
end

-------------------------------------------------------------------------------- decals (sharp flat pieces)
--[[ Ground marks and rings drawn as a flat Beam quad with each of the 16 frames on its own 1024 px texture (assets/vfx/greatsword/ground1k, tools/gs_ground_frames.py). As particle cards with
	512 px frames, 22-stud ground effects looked soft/pixelated from above and the card, 0.05 studs over the floor,
	was partly cut off at low angles. A plate is placed exactly (raised 0.08 off the floor), can lie flat, stand up or
	tilt, spin, grow and rise, which is what the layered 3D compositions below are built from. ]]
local DECAL: { [string]: { any } } = { -- frame k+1 = texture of frame k (false = empty frame)
	aoe_ring = { id(124163393238819), id(111324581760657), id(79871968847933), id(96700150714631), id(97249000336287), id(73872772293942), id(112740793917221), id(123613218833994), id(81137074772261), id(135073758665712), id(134591972326334), id(71986225346371), id(134641794155550), id(120664894639684), id(87355114337783), id(75252337584412) },
	buff_sigil = { id(85544049020356), id(92214059614293), id(74634275943489), id(96922076964583), id(76374606854360), id(111324791652317), id(106701022986169), id(139104922962242), id(115408558294917), id(90945802386241), id(74174985350500), id(93418674158987), id(78158150722503), id(132190580630545), id(77411341680139), false },
	burst_rings = { id(73774056585271), id(95182786349789), id(75145814095587), id(100284541209591), id(115821542951503), id(108165579540067), id(97599825809843), id(89053975846250), id(122645531135308), id(93195567207218), id(131600722418224), id(97182542584268), id(85617794828260), id(107074225769110), id(85622428280355), id(128422682324675) },
	ground_scorch = { id(121426230090664), id(115064795858243), id(111143794997469), id(88143548025660), id(88867250409026), id(111893932879618), id(98471153542034), id(115749942255875), id(71840935310968), id(95679049201227), id(110736537287909), id(137300753949863), id(84941934381628), id(121776807358040), id(84506477753763), false },
	lightning_ring = { id(133084819592311), id(111544812044746), id(91921795208074), id(131618014583235), id(76191467187767), id(104660308073571), id(138870834695391), id(78005514735179), id(134976521548970), id(139472959654959), id(72911106444062), id(126799290119346), id(111503588113090), id(122757767016935), id(93627806030068), false },
	whirl_ring = { id(133937623332536), id(71285678365092), id(81989705412618), id(81164073851108), id(132439942649697), id(88785706316303), id(90556463731218), id(78946270713479), id(96526113464825), id(137268211543803), id(70648706438783), id(137557540590651), id(123955435149274), id(134949872857464), id(135765938418280), false },
}
-- textures a Beam can draw now: Warm preloads them THROUGH Beam instances (an ImageLabel preload does not warm Beam
-- textures, and a Beam whose texture has not arrived draws a solid white square); frames not ready yet are hidden
local decalReady: { [string]: boolean } = {}
type Decal = { part: Part, a0: Attachment, a1: Attachment, beams: { Beam | false }, busy: boolean }
local decalPools: { [string]: { Decal } } = {}
--[[ One pooled plate per effect name, carrying ONE Beam PER FRAME, each with its texture set once here. Playing a frame
	only switches which beam is enabled: changing a Beam's Texture at runtime made it draw a solid white square while the
	new texture was being swapped in (tested in Play: the same frames cycled through one beam flashed white, the same
	frames on separate static beams never did). A flat Beam quad: Axis = X (length), SecondaryAxis = Z (width), so a
	non-facing Beam lies in the plate's XZ plane (vault note "Beam crescents for slash VFX"). SurfaceGuis were tried
	before that: on a plate that moves while its image changes they stayed blank. ]]
local function acquireDecal(name: string): Decal
	local pool = decalPools[name]
	if not pool then
		pool = {}
		decalPools[name] = pool
	end
	for _, d in pool do
		if not d.busy then
			d.busy = true
			return d
		end
	end
	local part = holderPart("Decal")
	local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
	for _, at in { a0, a1 } do
		at.Axis = Vector3.xAxis
		at.SecondaryAxis = Vector3.zAxis
		at.Parent = part
	end
	local beams: { Beam | false } = {}
	for k, tex in DECAL[name] do
		if tex and k % 2 == 1 then -- the even frames 0, 2 .. 14 (see decal())
			local beam = Instance.new("Beam")
			beam.Attachment0, beam.Attachment1 = a0, a1
			beam.FaceCamera = false
			beam.Segments = 1
			beam.TextureMode = Enum.TextureMode.Stretch
			beam.TextureLength = 1
			beam.TextureSpeed = 0 -- the default 1 scrolls the texture along the quad: it wrapped and cut the art on a hard edge
			beam.LightInfluence = 0
			beam.LightEmission = name == "ground_scorch" and 0 or 1
			beam.Texture = tex
			beam.Enabled = false
			beam.Parent = part
			beams[k] = beam
		else
			beams[k] = false
		end
	end
	local d: Decal = { part = part, a0 = a0, a1 = a1, beams = beams, busy = true }
	if #pool < 8 then
		table.insert(pool, d)
	end
	return d
end
--[[ decal(name, cf, size, life, o): the plate's Y axis is the decal's normal (cf.UpVector up = lying flat).
	o.bright (1), o.spin (deg/s about the normal), o.grow ({from, to} size factors over the life), o.rise (studs
	along the normal over the life), o.fade (fraction of the life fading out at the end, 0.25), o.delay (s), o.alpha
	(0 = opaque .. 1 = invisible), o.color (Color3 tint). The black scorch draws with LightEmission 0, the rest glow.
	Frames play once over the life. ]]
local function decal(name: string, cf: CFrame, size: number, life: number, o: any?)
	local frames = DECAL[name]
	if not frames or busyBudget() then
		return
	end
	local opt = o or {}
	local function go()
		local d = acquireDecal(name)
		local part = d.part
		part.CFrame = cf
		local color = ColorSequence.new(opt.color or Color3.new(1, 1, 1))
		for _, beam in d.beams do
			if beam then
				beam.Brightness = opt.bright or 1
				beam.Color = color
				beam.Enabled = false
			end
		end
		part.Parent = runtime
		local t0, last = os.clock(), os.clock()
		local spin, grow, rise, fade = math.rad(opt.spin or 0), opt.grow, opt.rise or 0, opt.fade or 0.25
		local cur: Beam? = nil
		local conn
		conn = RunService.RenderStepped:Connect(function()
			local now = os.clock()
			if paused() then -- debug freeze
				t0 += now - last
			end
			last = now
			local u = (now - t0) / life
			if u >= 1 then
				conn:Disconnect()
				if cur then
					cur.Enabled = false
				end
				part.Parent = nil
				d.busy = false
				return
			end
			-- 8 of the 16 frames (0, 2 .. 14), each held twice as long: every frame in use is kept resident (Warm), and
			-- 8 per effect keeps that texture memory in check; the spin, growth and rise keep the motion smooth
			local k = math.clamp(math.floor(u * 8), 0, 7) * 2
			local want = d.beams[k + 1]
			local nb: Beam? = if want and decalReady[want.Texture] then want else nil
			if nb ~= cur then
				if cur then
					cur.Enabled = false
				end
				cur = nb
				if nb then
					nb.Enabled = true
				end
			end
			local sz = size * (grow and (grow[1] + (grow[2] - grow[1]) * (1 - (1 - u) ^ 2)) or 1)
			d.a0.Position = Vector3.new(-sz / 2, 0, 0)
			d.a1.Position = Vector3.new(sz / 2, 0, 0)
			if cur then
				cur.Width0, cur.Width1 = sz, sz
				local a = (opt.alpha or 0) + (1 - (opt.alpha or 0)) * math.clamp((u - (1 - fade)) / math.max(fade, 1e-3), 0, 1)
				cur.Transparency = NumberSequence.new(a)
			end
			part.CFrame = cf * CFrame.new(0, rise * (1 - (1 - u) ^ 2), 0) * CFrame.Angles(0, spin * (now - t0), 0)
		end)
	end
	if opt.delay and opt.delay > 0 then
		task.delay(opt.delay, go)
	else
		go()
	end
end
VFX.Decal = decal

-- plate CFrame whose normal (Y) points along n, centred at p
local function facing(p: Vector3, n: Vector3): CFrame
	local up = n.Unit
	local ref = math.abs(up.Y) > 0.9 and Vector3.xAxis or Vector3.yAxis
	local x = ref:Cross(up).Unit
	return CFrame.fromMatrix(p, x, up)
end

-------------------------------------------------------------------------------- ground pieces
-- a puff of smoke at p; dir = push direction (directional puff rotated onto it on screen), else a round puff
local function puff(p: Vector3, dir: Vector3?)
	local rot = if dir then screenRot(dir) else nil
	if rot then
		burst("puff", CFrame.new(p), { Dir = 1 }, 0.9, rot)
	else
		burst("puff", CFrame.new(p), { Puff = 1 }, 0.9)
	end
end
-- a ring of smoke puffs blown outward around c (depth: near, far and side puffs)
local function smokeRing(c: Vector3, radius: number, n: number)
	if busyBudget() then
		return
	end
	local a0 = math.random() * math.pi * 2
	for i = 1, n do
		local a = a0 + (i - 1) * math.pi * 2 / n
		local out = Vector3.new(math.cos(a), 0, math.sin(a))
		puff(c + out * radius + Vector3.new(0, 2.8, 0), out) -- card half-height above the floor: lower, the floor cut it
	end
end

-- a heavy blow on the floor: black scorch + AOE ring + lightning ring + big smoke ring + embers (no rocks)
local function groundSlam(gcf: CFrame, big: boolean)
	local floor = gcf * CFrame.new(0, 0.08, 0)
	decal("ground_scorch", floor, big and 22 or 12, big and 1.9 or 1.5, { fade = 0.35 })
	decal("aoe_ring", floor * CFrame.new(0, 0.05, 0), big and 20 or 13, 0.6, { bright = 1.6, spin = 50, grow = { 0.7, 1.15 } })
	-- 3D: a second ring lifting off the floor, and (big) an upright shock ring standing across the blow
	decal("burst_rings", floor * CFrame.new(0, 0.3, 0), big and 12 or 8, 0.55, { bright = 1.8, spin = -90, rise = big and 3.2 or 2, grow = { 0.6, 1.3 }, delay = 0.03 })
	if big then
		decal("lightning_ring", floor * CFrame.new(0, 0.12, 0), 17, 0.5, { bright = 1.6, spin = 30 })
		local look = gcf.LookVector
		decal("burst_rings", facing(gcf.Position + Vector3.new(0, 2.6, 0), look), 9, 0.45, { bright = 1.6, spin = 120, grow = { 0.5, 1.4 }, rise = 2.5 })
	end
	smokeRing(gcf.Position, big and 5.2 or 3.6, big and 6 or 4)
	if big then
		burst("puff", gcf * CFrame.new(0, 4.2, 0), { Big = 1 }, 1.4) -- a column of smoke in the middle
	end
	burst("debris", gcf * CFrame.new(0, 0.5, 0), { Embers = big and 18 or 10 }, 2)
	flashLight(gcf.Position + Vector3.new(0, 2, 0), C.jade, big and 2.2 or 1.4, 16, 0.35)
end
VFX.GroundSlam = groundSlam

-------------------------------------------------------------------------------- twin swords: red ice and purple fire
-- red ice: shards of the Blender crystal (ReplicatedStorage.TwinSwordFX: IceShard, IceChip) burst out of the floor,
-- tilted outward, hold, then sink and fade. Pooled MeshParts, sized from the template.
local iceKit = ReplicatedStorage:FindFirstChild("TwinSwordFX")
local icePool: { MeshPart } = {}
local function iceShard(big: boolean): MeshPart?
	for _, p in icePool do
		if not p.Parent and (p.Name == "IceShard") == big then
			return p
		end
	end
	local src = iceKit and iceKit:FindFirstChild(big and "IceShard" or "IceChip")
	if not (src and src:IsA("MeshPart")) then
		return nil
	end
	local p = src:Clone()
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	if #icePool < 48 then
		table.insert(icePool, p)
	end
	return p
end
local function iceSpikes(center: Vector3, look: Vector3, n: number, radius: number, height: number, ring: boolean?)
	if busyBudget() then
		return
	end
	local gy = groundY(center + Vector3.new(0, 2, 0), { runtime })
	local fwd = (look * Vector3.new(1, 0, 1)).Magnitude > 1e-3 and (look * Vector3.new(1, 0, 1)).Unit or Vector3.new(0, 0, -1)
	for i = 1, math.max(1, math.floor(n * VFX.Detail + 0.5)) do
		local big = i % 3 ~= 0
		local p = iceShard(big)
		if not p then
			return
		end
		local src = (iceKit :: Instance):FindFirstChild(p.Name) :: MeshPart
		local a = if ring then (i / n) * math.pi * 2 + math.random() * 0.4 else (math.random() - 0.5) * 1.6
		local dist = (ring and radius or radius * (0.35 + 0.65 * math.random()))
		local dir = if ring then Vector3.new(math.cos(a), 0, math.sin(a)) else (CFrame.fromAxisAngle(Vector3.yAxis, a) * fwd)
		local base = Vector3.new(center.X, gy, center.Z) + dir * dist
		local tilt = math.rad(18 + math.random() * 22)
		local axis = Vector3.yAxis:Cross(dir)
		local s = height * (0.55 + math.random() * 0.6) / src.Size.Y
		local full = src.Size * s
		local rot = CFrame.fromAxisAngle(axis.Magnitude > 1e-3 and axis.Unit or Vector3.xAxis, tilt) * CFrame.Angles(0, math.random() * 6.28, 0)
		local function place(k: number)
			local sz = Vector3.new(full.X * (0.4 + 0.6 * k), full.Y * k, full.Z * (0.4 + 0.6 * k))
			p.Size = Vector3.new(math.max(sz.X, 0.05), math.max(sz.Y, 0.05), math.max(sz.Z, 0.05))
			p.CFrame = CFrame.new(base) * rot * CFrame.new(0, sz.Y / 2 - 0.25 * full.Y * (1 - k), 0)
		end
		p.Transparency = src.Transparency
		place(0.05)
		p.Parent = runtime
		local delay = (i - 1) * 0.025
		local t0 = os.clock() + delay
		local life = 0.85
		local conn
		conn = RunService.RenderStepped:Connect(function()
			local t = os.clock() - t0
			if t < 0 then
				return
			end
			if t < 0.09 then
				place(0.05 + 0.95 * (t / 0.09) ^ 0.6) -- shoots up
			elseif t < life then
				local u = (t - 0.55) / (life - 0.55)
				if u > 0 then -- sinks and fades
					place(1 - 0.35 * u)
					p.Transparency = src.Transparency + (1 - src.Transparency) * u
				else
					place(1)
				end
			else
				conn:Disconnect()
				p.Parent = nil
			end
		end)
	end
	burst("debris", CFrame.new(center.X, gy + 0.4, center.Z), { Embers = 6 }, 1.5)
end
VFX.IceSpikes = iceSpikes

-- purple fire: a flame column on a fire circle + a flat shock ring and a purple light
local function firePillar(at: Vector3, big: boolean)
	local gy = groundY(at + Vector3.new(0, 2, 0), { runtime })
	local g = Vector3.new(at.X, gy, at.Z)
	burst("pillar_fire", CFrame.new(g + Vector3.new(0, (big and 16 or 10) * 0.45, 0)), { Flame = big and 1 or 0, FlameSmall = 1, Swirl = 1, Embers = big and 24 or 12 }, 1.6)
	burst("shock_fire", CFrame.new(g + Vector3.new(0, 0.12, 0)), { Shock = 1, Rings = 1, FireRing = 1, Sigil = big and 1 or 0 }, 1.4)
	burst("impact_fire", CFrame.new(g + Vector3.new(0, 2, 0)), { Explode = 1 }, 1)
	flashLight(g + Vector3.new(0, 3, 0), TC.fire, big and 2.6 or 1.8, 16, 0.4)
end
VFX.FirePillar = firePillar

-- the heavy end of a twin swing, per element: ice spikes erupt along the cut / a fire pillar rises where it lands
local function twinFinisher(el: string, gcf: CFrame, look: Vector3, big: boolean)
	if el == "ice" then
		iceSpikes(gcf.Position + look * 1.5, look, big and 9 or 5, big and 5 or 3.5, big and 5.5 or 3.5)
		iceSpikes(gcf.Position + look * 1.5, look, big and 7 or 4, 0.8, big and 7 or 4.5, true) -- a crystal flower at the centre
		burst("ice_fan", CFrame.new(gcf.Position + look * 1.5 + Vector3.new(0, (big and 16 or 11) * 0.45, 0)), { IceBurst = 1 }, 1)
		burst("shock_ice", gcf * CFrame.new(0, 0.12, 0), { Shock = 1, Rings = 1, Crack = 1, Sigil = big and 1 or 0 }, 1.4)
		decal("ground_scorch", gcf * CFrame.new(0, 0.03, 0), big and 16 or 10, 1.6, { fade = 0.35 }) -- black splatter under the red
		flashLight(gcf.Position + Vector3.new(0, 2, 0), TC.ice, big and 2.4 or 1.6, 14, 0.35)
		smokeRing(gcf.Position, big and 4 or 3, 2) -- a little frost smoke; fire gets none (it buried the purple pillar)
	else
		firePillar(gcf.Position, big)
	end
end

-------------------------------------------------------------------------------- moves
-- per move: the panel kind of each arc (false = no panel), and extra pieces at the end of the heavy arc
local MOVE_FX: { [string]: any } = {
	M1_1 = { "light" }, M1_2 = { "light" },
	M1_3 = { "light", "light", "light", "light" },
	M1_4 = { "heavy", ground = true, edge = true },
	RunAttack = { "light", "heavy", ground = true, edge = true },
	Launcher = { "light", "heavy", uprush = true },
	TornadoStart = { false }, TornadoLoop = { false, whirl = true },
	TornadoEnd = { "heavy", ground = true },
}

-- twin swords: per hit WINDOW (each window may hold an arc per sword; the arc's side picks the element)
local TWIN_FX: { [string]: any } = {
	M1_1 = { "light" }, M1_2 = { "light", "light" }, M1_3 = { "light" },
	M1_4 = { "heavy", ground = true, edge = true },
	RunAttack = { "heavy", ground = true, edge = true },
	Launcher = { "light", "heavy", uprush = true },
	TornadoStart = { "light", "light", "light", "light", "light", "heavy", ground = true, edge = true },
}

function VFX.Swing(model: Model, moveKey: string, track: AnimationTrack?)
	local twin = isTwin(model)
	local arcs = if twin then Arcs.get("TwinSword", moveKey) else Arcs[moveKey]
	local fx = if twin then TWIN_FX[moveKey] else MOVE_FX[moveKey]
	local root = rootOf(model)
	if not (arcs and fx and root) then
		return
	end
	local t0 = os.clock()
	local last = 0
	local function clock(): number
		if track and track.IsPlaying then
			last = track.TimePosition
			t0 = os.clock() - last
		elseif paused() then
			t0 = os.clock() - last
		else
			last = os.clock() - t0 -- track gone (cancelled): time runs on from where it was, so the slash finishes
		end
		return last
	end
	for i, arc in arcs do
		local kind = fx[if twin then (arc.window or i) else i]
		if kind == nil then
			kind = fx[1]
		end
		local el = if twin then (if arc.side == "L" then "ice" else "fire") else nil
		if kind then
			for _, L in LAYERS do
				local k = L[1] or kind
				playPanel(model, arc, if el then k .. "_" .. el else k, clock, L[2], L[3], L[4], L[5])
			end
		end
		local tB = arc.t[#arc.t]
		-- (no blade-tip sparks any more: the swing VFX follow the body's overall motion, not the sword, see idealArc)
		task.spawn(function() -- the heavy arc's end pieces, once the swing is through
			local w0 = os.clock()
			while clock() < tB and os.clock() - w0 < 2 do
				RunService.RenderStepped:Wait()
			end
			if not (kind == "heavy" and (fx.ground or fx.uprush or fx.edge)) then
				return
			end
			local r = rootOf(model)
			if not r then
				return
			end
			local look = flatLook(r.CFrame)
			panelFrame(arc) -- sets arc.idealEnd
			local tipW = r.CFrame:PointToWorldSpace(arc.idealEnd or arc.tip[#arc.tip])
			if fx.edge then
				if el then
					burst("edge_" .. el, CFrame.new(tipW), { X = 1, Star = 1 }, 0.7)
				else
					burst("edge", CFrame.new(tipW), { X = 1, Star = 1, Swoosh = 1, Crescent = 1, Shader = 1 }, 0.7)
				end
			end
			local front = look.Position + look.LookVector * 5
			local at = Vector3.new((tipW.X + front.X) / 2, 0, (tipW.Z + front.Z) / 2)
			local gy = groundY(Vector3.new(at.X, r.Position.Y, at.Z), { model, runtime })
			local gcf = CFrame.new(at.X, gy + 0.05, at.Z) * (look - look.Position)
			if el then
				if fx.uprush and el == "fire" then
					burst("upcard_fire", gcf * CFrame.new(0, 4.2, 0), { Card = 1 }, 0.8)
				end
				twinFinisher(el, gcf, look.LookVector, fx.ground == true)
				return
			end
			if fx.ground then
				groundSlam(gcf, true)
			end
			if fx.uprush then
				burst("upcard", gcf * CFrame.new(0, 4.2, 0), { Card = 1 }, 0.8)
				groundSlam(gcf, false)
			end
		end)
	end
	if fx.whirl then -- wind ring + smoke blown round at the feet each spin
		local r = rootOf(model)
		if r then
			local gy = groundY(r.Position, { model, runtime })
			local gcf = CFrame.new(r.Position.X, gy + 0.08, r.Position.Z)
			-- 3D vortex: the wind ring at the feet, a smaller tilted one at the waist and a third at the shoulders,
			-- spinning the other way, so the spin reads as a funnel from any side
			decal("whirl_ring", gcf, 15, 0.42, { bright = 1.7, spin = 540 })
			decal("whirl_ring", gcf * CFrame.new(0, 2.4, 0) * CFrame.Angles(math.rad(12), 0, 0), 11, 0.42, { bright = 1.5, spin = -620, alpha = 0.15 })
			decal("whirl_ring", gcf * CFrame.new(0, 4.6, 0) * CFrame.Angles(math.rad(-10), 0, 0), 8, 0.42, { bright = 1.3, spin = 700, alpha = 0.3 })
			smokeRing(gcf.Position, 3, 2) -- light: three spins of heavy smoke buried the vortex and the body
		end
	end
end

-------------------------------------------------------------------------------- hits
local function highlight(model: Model, fill: Color3, outline: Color3, fillT: number, hold: number, out: number)
	-- fwjelaa-ignore: findfirstchild-chain (nil-checked on the next line)
	local h = model:FindFirstChild("GSHitFlash") :: Highlight?
	if not h then
		local nh = Instance.new("Highlight")
		nh.Name = "GSHitFlash"
		nh.FillTransparency, nh.OutlineTransparency = 1, 1
		nh.DepthMode = Enum.HighlightDepthMode.Occluded
		nh.Parent = model
		h = nh
	end
	local hl = h :: Highlight
	hl.FillColor, hl.OutlineColor = fill, outline
	hl.FillTransparency, hl.OutlineTransparency = fillT, 0
	local token = ((hl:GetAttribute("Tok") :: number?) or 0) + 1
	hl:SetAttribute("Tok", token)
	task.delay(hold, function()
		if hl:GetAttribute("Tok") == token then
			TweenService:Create(hl, TweenInfo.new(out, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { FillTransparency = 1, OutlineTransparency = 1 }):Play()
		end
	end)
end

-- theme: "fire" / "ice" / "both" (a twin-sword hit; else the attacker's style from the target's HitStyle attribute)
function VFX.Impact(target: Model, kind: string?, blocked: boolean?, fromPos: Vector3?, theme: string?)
	local tr = rootOf(target)
	if not tr then
		return
	end
	if not theme and not blocked and target:GetAttribute("HitStyle") == "TwinSword" then
		theme = "both"
	end
	local from = fromPos or target:GetAttribute("HitFrom") -- fromPos: the attacker's predicted hit (no server round trip)
	local src: Vector3 = typeof(from) == "Vector3" and from or (tr.Position + tr.CFrame.LookVector * 4)
	local dir = (tr.Position - src) * Vector3.new(1, 0, 1)
	dir = dir.Magnitude > 1e-3 and dir.Unit or -tr.CFrame.LookVector
	local heavy = kind == "heavy"
	local pos = tr.Position - dir * 0.7 + Vector3.new(0, 0.6, 0)
	local cf = CFrame.lookAt(pos, pos + dir) -- Front (-Z) = away from the attacker
	if theme and not blocked then
		local heavy2 = kind == "heavy"
		for _, el in (if theme == "both" then { "fire", "ice" } else { theme }) do
			local counts = if el == "fire"
				then { Flash = 1, Star = heavy2 and 0 or 1, StarBig = heavy2 and 1 or 0, Swirl = 1, Spray = 1, Burst = heavy2 and 1 or 0,
					Bits = heavy2 and 1 or 0, Ring = 1, Flame = heavy2 and 1 or 0, Explode = 1, FireRing = heavy2 and 1 or 0,
					Sparks = heavy2 and 20 or 9, Embers = heavy2 and 12 or 5 }
				else { Flash = 1, Star = heavy2 and 0 or 1, StarBig = heavy2 and 1 or 0, Crack = 1, Shards = heavy2 and 1 or 0, Spray = 1,
					Bits = heavy2 and 1 or 0, Ring = heavy2 and 1 or 0, Ink = heavy2 and 0 or 1, InkBig = heavy2 and 1 or 0,
					IceBurst = 1, Sparks = heavy2 and 18 or 8, Chips = heavy2 and 10 or 5 }
			local off = if theme == "both" then (if el == "fire" then 0.35 else -0.35) else 0
			burst("impact_" .. el, cf * CFrame.new(off, 0, 0), counts, 1.6)
		end
		local hc = if theme == "ice" then TC.ice else TC.fire
		highlight(target, Color3.new(1, 1, 1), hc, heavy2 and 0.4 or 0.6, heavy2 and 0.07 or 0.04, heavy2 and 0.3 or 0.2)
		puff(tr.Position + dir * 1.6 + Vector3.new(0, -0.3, 0), dir)
		if heavy2 then
			local gy = groundY(tr.Position, { target, runtime })
			local gcf = CFrame.new(tr.Position.X, gy + 0.08, tr.Position.Z)
			if theme ~= "fire" then
				iceSpikes(tr.Position, dir, 4, 2.5, 3)
				decal("ground_scorch", gcf, 10, 1.4, { fade = 0.35 })
			end
			if theme ~= "ice" then
				burst("shock_fire", gcf * CFrame.new(0, 0.05, 0), { Shock = 1, Rings = 1 }, 1.2)
			end
			flashLight(pos, hc, 2.5, 12, 0.25)
		end
		return
	end
	if blocked then
		local sword = swordOf(target)
		local h = sword and sword:FindFirstChild("Handle")
		local bp = (h and h:IsA("BasePart")) and (h.CFrame * Vector3.new(0, 2.5, 0)) or pos
		if isTwin(target) then
			for _, el in { "fire", "ice" } do
				burst("blocked_" .. el, CFrame.lookAt(bp, bp - dir), { Flash = 1, Clash = 1, X = 1, Sparks = heavy and 12 or 8 }, 0.6)
			end
		else
			burst("blocked", CFrame.lookAt(bp, bp - dir), { Flash = 1, Clash = 1, X = 1, Twinkle = 1, Sparks = heavy and 18 or 12 }, 0.6)
		end
		local fr = screenRot(-dir)
		if fr then
			burst("blocked", CFrame.new(bp), { Fan = 1 }, 0.6, fr) -- sparks fanned back toward the attacker
		end
		highlight(target, C.edge, C.white, 0.75, 0.04, 0.18)
		return
	end
	burst("impact", cf, {
		Flash = 1, Star = heavy and 0 or 1, StarBig = heavy and 1 or 0, Old = heavy and 0 or 1, OldBig = heavy and 1 or 0,
		Crack = heavy and 1 or 0, Ring = heavy and 1 or 0, RingSmall = heavy and 0 or 1, Shock = heavy and 1 or 0,
		Spray = 1, Palm = heavy and 0 or 1, Burst = heavy and 1 or 0, Bits = heavy and 1 or 0, Bloom = 1,
		Ink = heavy and 0 or 1, InkBig = heavy and 1 or 0, Sparks = heavy and 24 or 10, Embers = heavy and 10 or 4,
	}, 1.6)
	highlight(target, C.white, C.jade, heavy and 0.4 or 0.6, heavy and 0.07 or 0.04, heavy and 0.3 or 0.2)
	-- smoke knocked out behind the target
	puff(tr.Position + dir * 1.6 + Vector3.new(0, -0.3, 0), dir)
	if heavy then -- the ground under the target breaks
		local gy = groundY(tr.Position, { target, runtime })
		local gcf = CFrame.new(tr.Position.X, gy + 0.08, tr.Position.Z)
		decal("ground_scorch", gcf, 12, 1.5, { fade = 0.35 })
		decal("aoe_ring", facing(pos, dir), 9, 0.4, { bright = 1.8, spin = 160, grow = { 0.5, 1.35 } }) -- shockwave plane facing the blow
		flashLight(pos, C.jade, 2.5, 12, 0.25)
	end
end

-------------------------------------------------------------------------------- dodge / roll afterimages
local GHOST_PARTS = {
	{ "Torso", Vector3.new(2, 2, 1) }, { "Head", Vector3.new(1.15, 1.15, 1.15) }, { "Right Arm", Vector3.new(1, 2, 1) },
	{ "Left Arm", Vector3.new(1, 2, 1) }, { "Right Leg", Vector3.new(1, 2, 1) }, { "Left Leg", Vector3.new(1, 2, 1) },
}
-- blades: copies of the sword's own visible meshes (BladeCore, JadeGlow ..), so the afterimage has the real
-- sword silhouette; it used to be one Neon block (the user: "now its just a rectangle")
type Ghost = { parts: { [string]: Part }, blades: { { name: string, part: BasePart } }?, busy: boolean }
local ghostPool: { Ghost } = {}
local function acquireGhost(): Ghost
	for _, g in ghostPool do
		if not g.busy then
			g.busy = true
			return g
		end
	end
	local g: Ghost = { parts = {}, blades = nil, busy = true }
	for _, d in GHOST_PARTS do
		local p = holderPart("Ghost")
		p.Size = d[2]
		p.Material = Enum.Material.Neon
		p.Color = C.body
		g.parts[d[1]] = p
	end
	if #ghostPool < 8 then
		table.insert(ghostPool, g)
	end
	return g
end
local function ghost(model: Model, t0: number, life: number, tint: Color3?)
	local g = acquireGhost()
	local all: { Part } = {}
	for name, p in g.parts do
		local src = model:FindFirstChild(name)
		if src and src:IsA("BasePart") then
			p.Color = tint or C.body
			p.CFrame = src.CFrame
			p.Parent = runtime
			table.insert(all, p)
		end
	end
	local sword = swordOf(model)
	if sword then
		if not g.blades then -- first use: copy the sword's visible meshes once (no welds, no surface textures)
			local list = {}
			for _, src in sword:GetChildren() do
				if src:IsA("BasePart") and src.Transparency < 1 then
					local cp = src:Clone()
					cp:ClearAllChildren()
					cp.Anchored, cp.CanCollide, cp.CanQuery, cp.CanTouch, cp.CastShadow = true, false, false, false, false
					cp.Material = Enum.Material.Neon
					-- twin swords: the right sword's ghost purple, the left red
					local elem = src:GetAttribute("Element")
					cp.Color = if elem == "purple" then TC.fire elseif elem == "red" then TC.ice else C.jade
					if cp:IsA("MeshPart") then
						cp.TextureID = ""
					end
					table.insert(list, { name = src.Name, part = cp })
				end
			end
			g.blades = list
		end
		for _, b in g.blades :: { { name: string, part: BasePart } } do
			local src = sword:FindFirstChild(b.name)
			if src and src:IsA("BasePart") then
				b.part.CFrame = src.CFrame
				b.part.Parent = runtime
				table.insert(all, b.part :: any)
			end
		end
	end
	local conn
	local lastFrame = os.clock()
	conn = RunService.RenderStepped:Connect(function()
		local now = os.clock()
		if paused() then -- debug freeze
			t0 += now - lastFrame
		end
		lastFrame = now
		local u = math.clamp((now - t0) / life, 0, 1)
		for _, p in all do
			p.Transparency = 0.4 + 0.6 * u ^ 0.8
		end
		if u >= 1 then
			conn:Disconnect()
			for _, p in all do
				p.Parent = nil
			end
			g.busy = false
		end
	end)
end

function VFX.Evade(model: Model, kind: string)
	local r = rootOf(model)
	if not r then
		return
	end
	local twin = isTwin(model)
	local n = if twin then (kind == "Roll" and 6 or 5) else (kind == "Roll" and 4 or 3)
	for i = 0, n - 1 do
		task.delay(0.02 + i * (if twin then 0.04 else 0.055), function()
			if model.Parent then
				-- twin swords: afterimages alternate purple fire / red ice
				ghost(model, os.clock(), if twin then 0.3 else 0.32, if twin then (if i % 2 == 0 then TC.fire else TC.ice) else nil)
			end
		end)
	end
	if twin then
		local gy = groundY(r.Position, { model, runtime })
		burst("evade_twin", CFrame.new(r.Position.X, gy + 1.2, r.Position.Z), { Swirl = 1, Explode = 1, Chips = 10, Embers = 12 }, 1)
		burst("shock_ice", CFrame.new(r.Position.X, gy + 0.12, r.Position.Z), { Crack = 1 }, 1)
		for k = 1, (kind == "Roll" and 5 or 4) do -- a trail of fire embers and ice chips along the dash
			task.delay(0.04 + k * 0.06, function()
				local rk = rootOf(model)
				if rk then
					burst("trail_twin", CFrame.new(rk.Position + Vector3.new(0, -0.8, 0)), { Fire = 6, Ice = 5 }, 0.8)
				end
			end)
		end
	end
	-- smoke kicked up behind and speed lines along the evade, once root motion has picked a direction
	task.delay(0.05, function()
		local r1 = rootOf(model)
		if not r1 then
			return
		end
		local v = r1.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
		local dir = v.Magnitude > 2 and v.Unit or -flatLook(r1.CFrame).LookVector
		local gy = groundY(r1.Position, { model, runtime })
		local feet = Vector3.new(r1.Position.X, gy + 2.4, r1.Position.Z) -- smoke card centre: lower, the floor cut it
		local rot = screenRot(dir)
		if rot and not twin then
			burst("dash", CFrame.new(r1.Position + Vector3.new(0, 0.4, 0)), { Lines = 1 }, 0.6, rot)
		end
		puff(feet - dir * 1.4, -dir) -- blown back, away from the motion
		local side = Vector3.yAxis:Cross(dir)
		puff(feet - dir * 0.6 + side * 1.2, -dir + side * 0.5)
	end)
	-- a second puff where the evade ends
	task.delay(kind == "Roll" and 0.55 or 0.32, function()
		local r2 = rootOf(model)
		if r2 and not busyBudget() then
			local gy2 = groundY(r2.Position, { model, runtime })
			puff(Vector3.new(r2.Position.X, gy2 + 2.6, r2.Position.Z), nil)
		end
	end)
end

-------------------------------------------------------------------------------- sprint
-- one stride of the sprint: streaks + wisps behind the runner, and a small smoke kick at the trailing foot
function VFX.Run(model: Model)
	local r = rootOf(model)
	if not r or busyBudget() then
		return
	end
	local v = r.AssemblyLinearVelocity * Vector3.new(1, 0, 1)
	if v.Magnitude < 4 then
		return
	end
	local dir = v.Unit
	-- the sheets' streaks run to the RIGHT with their heads on the right: rotate them onto the run on screen
	local rot = screenRot(dir)
	if isTwin(model) then
		burst("trail_twin", CFrame.new(r.Position - dir * 1.8 + Vector3.new(0, -0.6, 0)), { Fire = 4, Ice = 3 }, 0.8)
		rot = nil
	end
	if rot then
		local at = CFrame.new(r.Position - dir * 2.2 + Vector3.new(0, 0.2, 0))
		burst("run", at, { Trail = 1 }, 0.7, rot)
		burst("run", at, { Wisp = 1 }, 0.7, rot + 40) -- the wisp sheet's curves rise 40 deg to the right: lay them along the run
	end
	local gy = groundY(r.Position, { model, runtime })
	local back = screenRot(-dir)
	if back then
		burst("puff", CFrame.new(Vector3.new(r.Position.X, gy + 2.6, r.Position.Z) - dir * 1.6), { Dir = 1 }, 1, back)
	end
end

-------------------------------------------------------------------------------- block
local function bladePoint(model: Model, y: number): CFrame?
	local sword = swordOf(model)
	local h = sword and sword:FindFirstChild("Handle")
	if h and h:IsA("BasePart") then
		return h.CFrame * CFrame.new(0, y, 0)
	end
	return nil
end

function VFX.Block(model: Model)
	if isTwin(model) then
		local sword = swordOf(model)
		for _, hn in { "Handle", "HandleL" } do
			local h = sword and sword:FindFirstChild(hn)
			if h and h:IsA("BasePart") then
				burst(if hn == "Handle" then "edge_fire" else "edge_ice", CFrame.new((h.CFrame * CFrame.new(0, 5.2, 0)).Position), { X = 1 }, 0.6)
			end
		end
		return
	end
	local cf = bladePoint(model, 2.2 * SWORD_SCALE)
	if cf then
		burst("glint", CFrame.new(cf.Position), { Glint = 1, Twinkle = 1 }, 0.6)
	end
end

function VFX.BlockHit(model: Model)
	VFX.Impact(model, model:GetAttribute("HitKind") :: string?, true)
end

-------------------------------------------------------------------------------- buff
type Aura = { pes: { ParticleEmitter }, motes: ParticleEmitter, hl: Highlight }
local auras: { [Model]: Aura } = setmetatable({}, { __mode = "k" }) :: any
local function auraFor(model: Model): Aura?
	local sword = swordOf(model)
	local blade = sword and sword:FindFirstChild("BladeCore")
	if not (sword and blade and blade:IsA("BasePart")) then
		return nil
	end
	local a = auras[model]
	if a and a.pes[1].Parent == blade then
		return a
	end
	-- the drawn aura loop (flame wisps): four emitters, one per 2x2 part, each looping its 4 frames
	local pes = {}
	for i, tex in HD.aura_loop do
		pes[i] = emitter(blade, {
			Name = "BuffAura" .. i, Sheet = "aura_loop", Loop = true, Fps = 8, Orient = UPRIGHT, Life = { 0.7, 0.9 },
			Size = { { 0, 1.6 }, { 0.3, 2.6 }, { 1, 2.2 } }, Transp = { { 0, 1 }, { 0.2, 0.15 }, { 0.75, 0.3 }, { 1, 1 } },
			Rot = 0, Bright = 1.8, Speed = { 0.4, 1 }, Spread = Vector2.new(180, 180), Accel = Vector3.new(0, 2.5, 0), Rate = 2.5,
		}, tex)
	end
	local motes = emitter(blade, {
		Name = "BuffMotes", Tex = "kb_dot", Life = { 0.5, 0.9 }, Size = { { 0, 0.22 }, { 1, 0 } }, Color = C.edge, Bright = 3,
		Speed = { 1, 3 }, Spread = Vector2.new(180, 180), Accel = Vector3.new(0, 5, 0), Rate = 16,
	})
	local hl = Instance.new("Highlight")
	hl.Name = "BuffGlow"
	hl.FillColor, hl.OutlineColor = C.body, C.jade
	hl.FillTransparency, hl.OutlineTransparency = 1, 1
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.Adornee = sword
	hl.Parent = sword
	a = { pes = pes, motes = motes, hl = hl }
	auras[model] = a
	return a
end

-- twin swords: both elements at once: fire circle + pillar on one side, ice shards ringing the body, both casts, and an
-- aura on each blade (purple flame wisps on the right sword, red ice chips on the left)
local twinAuras: { [Model]: { ParticleEmitter } } = setmetatable({}, { __mode = "k" }) :: any
local function twinBuff(model: Model, r: BasePart, seconds: number)
	local gy = groundY(r.Position, { model, runtime })
	local gcf = CFrame.new(r.Position.X, gy + 0.1, r.Position.Z)
	burst("shock_fire", gcf, { Shock = 1, Rings = 1, Sigil = 1 }, 1.4)
	burst("shock_ice", gcf * CFrame.new(0, 0.04, 0) * CFrame.Angles(0, math.rad(45), 0), { Rings = 1, Sigil = 1 }, 1.4)
	burst("pillar_fire", gcf * CFrame.new(0, 7, 0), { Flame = 1, Swirl = 1, Embers = 30 }, 1.6)
	burst("cast_fire", CFrame.new(r.Position + r.CFrame.RightVector * 1.2 + Vector3.new(0, 1, 0)), { Rings = 1, Swirl = 1, Motes = 14 }, 1.4)
	burst("cast_ice", CFrame.new(r.Position - r.CFrame.RightVector * 1.2 + Vector3.new(0, 1, 0)), { Rings = 1, Shards = 1, Motes = 14 }, 1.4)
	iceSpikes(r.Position, r.CFrame.LookVector, 8, 4.2, 4, true)
	flashLight(r.Position, TC.fire, 2.2, 16, 0.5)
	local sword = swordOf(model)
	if not sword then
		return
	end
	local pes = twinAuras[model]
	if not pes or not pes[1].Parent or not pes[1].Parent:IsDescendantOf(sword) then
		pes = {}
		for _, bn in { "BladeR", "BladeL" } do
			local b = sword:FindFirstChild(bn)
			if b and b:IsA("BasePart") then
				if bn == "BladeR" then
					for i, tex in TS_HD.flame_pillar do
						local pe = emitter(b, { Name = "TwinAura" .. i, Sheet = "flame_pillar", Loop = true, Fps = 10, Orient = UPRIGHT,
							Life = { 0.5, 0.7 }, Size = { { 0, 1.2 }, { 0.4, 2.2 }, { 1, 1.6 } }, Transp = { { 0, 1 }, { 0.25, 0.2 }, { 1, 1 } },
							Rot = 0, Bright = 1.6, Speed = { 0.3, 0.8 }, Spread = Vector2.new(180, 180), Accel = Vector3.new(0, 3, 0), Rate = 3 }, tex)
						table.insert(pes, pe)
					end
				else
					table.insert(pes, emitter(b, { Name = "TwinFrost", Tex = "kb_shard", Life = { 0.4, 0.8 }, Size = { { 0, 0.3 }, { 1, 0 } },
						Color = TC.ice, Bright = 3, Speed = { 0.5, 2 }, Spread = Vector2.new(180, 180), Accel = Vector3.new(0, -4, 0),
						RotSpeed = { -300, 300 }, Rate = 22 }))
					table.insert(pes, emitter(b, { Name = "TwinFrostGlow", Tex = "kb_dot", Life = { 0.3, 0.6 }, Size = { { 0, 0.25 }, { 1, 0 } },
						Color = TC.iceCore, Bright = 3, Speed = { 0.2, 1 }, Spread = Vector2.new(180, 180), Rate = 14 }))
				end
			end
		end
		twinAuras[model] = pes
	end
	for _, pe in pes do
		pe.Enabled = true
	end
	local token = (model:GetAttribute("TwinAuraTok") :: number? or 0) + 1
	model:SetAttribute("TwinAuraTok", token)
	task.delay(seconds, function()
		if model:GetAttribute("TwinAuraTok") == token then
			for _, pe in pes do
				pe.Enabled = false
			end
		end
	end)
end

function VFX.Buff(model: Model, seconds: number)
	local r = rootOf(model)
	if not r then
		return
	end
	if isTwin(model) then
		twinBuff(model, r, seconds)
		return
	end
	local gy = groundY(r.Position, { model, runtime })
	local gcf = CFrame.new(r.Position.X, gy + 0.08, r.Position.Z)
	-- multiple circles, in 3D: the sigil on the floor, an AOE ring spreading out, then three rings that lift off the
	-- floor to the knees, the waist and above the head, alternately spinning, slightly tilted, staggered in time
	decal("buff_sigil", gcf, 16, 1.1, { bright = 1.8, spin = 25 })
	decal("aoe_ring", gcf * CFrame.new(0, 0.04, 0), 20, 0.7, { bright = 1.5, spin = -40, grow = { 0.6, 1.2 } })
	-- tilted about 30 deg, alternating, so from the side they read as rings (flat ones are edge-on at body height)
	decal("burst_rings", gcf * CFrame.new(0, 0.2, 0) * CFrame.Angles(math.rad(22), 0, 0), 9, 0.9, { bright = 1.8, spin = 90, rise = 1.4, delay = 0.05 })
	decal("lightning_ring", gcf * CFrame.new(0, 0.3, 0) * CFrame.Angles(math.rad(-18), 0, math.rad(26)), 7.5, 0.85, { bright = 1.7, spin = -130, rise = 3.2, delay = 0.14 })
	decal("burst_rings", gcf * CFrame.new(0, 0.4, 0) * CFrame.Angles(math.rad(30), 0, math.rad(-14)), 6, 0.8, { bright = 1.9, spin = 170, rise = 5.6, grow = { 0.8, 1.25 }, delay = 0.24 })
	burst("upcard", gcf * CFrame.new(0, 4.2, 0), { Card = 1 }, 0.8)
	burst("cast", CFrame.new(r.Position + Vector3.new(0, 0.5, 0)), { Rings = 1, Orb = 1, Spirit = 1, Motes = 14 }, 1.4)
	burst("debris", gcf * CFrame.new(0, 0.5, 0), { Embers = 20 }, 2)
	flashLight(r.Position, C.jade, 2, 14, 0.5)
	local cf = bladePoint(model, 2.2 * SWORD_SCALE)
	if cf then
		burst("glint", CFrame.new(cf.Position), { Glint = 1 }, 0.6)
	end
	local a = auraFor(model)
	if not a then
		return
	end
	local aura = a :: Aura
	local token = ((aura.hl:GetAttribute("Tok") :: number?) or 0) + 1
	aura.hl:SetAttribute("Tok", token)
	for _, pe in aura.pes do
		pe.Enabled = true
	end
	aura.motes.Enabled = true
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - t0
		if aura.hl:GetAttribute("Tok") ~= token then
			conn:Disconnect()
			return
		end
		local pulse = 0.5 + 0.5 * math.sin(t * 5)
		local fadeIn = math.clamp(t / 0.3, 0, 1)
		local fadeOut = math.clamp((seconds - t) / 0.6, 0, 1)
		local k = fadeIn * fadeOut
		aura.hl.FillTransparency = 1 - k * (0.12 + 0.1 * pulse)
		aura.hl.OutlineTransparency = 1 - k * (0.55 + 0.35 * pulse)
		if t >= seconds then
			conn:Disconnect()
			for _, pe in aura.pes do
				pe.Enabled = false
			end
			aura.motes.Enabled = false
			aura.hl.FillTransparency, aura.hl.OutlineTransparency = 1, 1
		end
	end)
end

-- build pools once and stream every texture in (a never-used texture shows nothing on its first emit)
function VFX.Warm()
	local list = {}
	for _, t in TEX do
		table.insert(list, t)
	end
	for _, parts in HD do
		for _, t in parts do
			table.insert(list, t)
		end
	end
	for _, parts in TS_HD do
		for _, t in parts do
			table.insert(list, t)
		end
	end
	--[[ Decal textures stay RESIDENT. A texture only becomes drawable a few seconds after a visible Beam starts using
		it, and is dropped again soon after nothing draws it: until then a Beam draws a solid white square, even after
		PreloadAsync reported Success (tested in Play: new 9-stud beams were white at 1 s and fine at 6 s; frames that were
		kept in use on the rig below drew at once, a frame left off it was white). So every decal frame in use (the even
		frames, see decal()) is drawn ALL the time on 0.01-stud, 99 % transparent beams 3 studs in front of the camera
		(invisible), and marked ready (decalReady) 3 s after its fetch succeeded; decal() hides frames not ready yet. ]]
	task.spawn(function()
		local rig = holderPart("DecalResident")
		local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
		a0.Position, a1.Position = Vector3.new(-0.005, 0, 0), Vector3.new(0.005, 0, 0)
		a0.Parent, a1.Parent = rig, rig
		local beams = {}
		for _, frames in DECAL do
			for k, t in frames do
				if t and k % 2 == 1 then
					local b = Instance.new("Beam")
					b.Attachment0, b.Attachment1 = a0, a1
					b.FaceCamera = true
					b.Segments = 1
					b.Width0, b.Width1 = 0.01, 0.01
					b.LightEmission, b.LightInfluence = 1, 0
					b.Transparency = NumberSequence.new(0.99)
					b.Texture = t
					b.Parent = rig
					table.insert(beams, b)
				end
			end
		end
		RunService.RenderStepped:Connect(function()
			rig.CFrame = workspace.CurrentCamera.CFrame * CFrame.new(0, 0, -3)
		end)
		rig.Parent = runtime
		-- some fresh uploads fail the first fetch ("No asset content representation found") and load on a later
		-- try: retry the failed ones a few times, or that frame would stay hidden for the whole session
		local todo = beams
		for attempt = 1, 6 do
			local failed = {}
			game:GetService("ContentProvider"):PreloadAsync(todo, function(contentId: string, status: Enum.AssetFetchStatus)
				if status == Enum.AssetFetchStatus.Success then
					task.delay(3, function()
						decalReady[contentId] = true
					end)
				end
			end)
			for _, b in todo do
				if not decalReady[b.Texture] then
					table.insert(failed, b)
				end
			end
			task.wait(3.5) -- ready flags land 3 s after success
			todo = {}
			for _, b in failed do
				if not decalReady[b.Texture] then
					table.insert(todo, b)
				end
			end
			if #todo == 0 then
				break
			end
			task.wait(attempt)
		end
	end)
	task.spawn(function()
		-- preload through ImageLabels: a bare "rbxassetid://" string fails for fresh image uploads (and spams the
		-- console with "No asset content representation"), while an instance reference loads them
		local holders = {}
		for _, t in list do
			local img = Instance.new("ImageLabel")
			img.Image = t
			table.insert(holders, img)
		end
		game:GetService("ContentProvider"):PreloadAsync(holders)
		for _, img in holders do
			img:Destroy()
		end
	end)
	for kind in BURSTS do
		local b = acquireBurst(kind)
		b.busy = false
	end
end

return VFX
