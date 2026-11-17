--!strict
-- SKILL 1 - Spirit Vision Burst (AOE, 1.2 s cast). Phases:
--  1. 0.00-0.70  Gather: motes stream in from a 7-stud sphere, two converging waves, the hand-orb charges.
--  2. 0.35-0.90  A glowing ring forms beneath the caster (electric lightning ring, flat).
--  3. 0.80-1.70  Concentric rings expand outward (ground + vertical + second electric ring).
--  4. 0.80       Blue-white pulse erupts: hot orb, white flash, lens flare, point light.
--  5. 0.82-1.80  Sparks and shards spread in every direction; targets get a lightning strike, a Highlight and recoil.
--  6. 1.20-3.00  Rings fade; spirit particles and motes drift up and dissolve (recovery).
local T = require(script.Parent.Parent:WaitForChild("Textures"))
local C = T.Colors
local ERUPT = 0.8

return {
	Name = "SpiritVisionBurst",
	Duration = 3.1,
	Radius = 14,
	Layers = {
		-- 1. gather
		{ Name = "Gather", Anchor = "World", Shell = 7, Emitters = {
			{ Glow = true, Rate = 90, From = 0, To = 0.7, Life = 0.55, Speed = 11, Size = { { 0, 0.2 }, { 0.5, 0.7 }, { 1, 0.1 } }, Color = C.core, Bright = 2.2, Z = 1 },
			{ KB = "dot", Rate = 40, From = 0.1, To = 0.7, Life = 0.6, Speed = 9, Size = { { 0, 0.5 }, { 1, 0.1 } }, Color = C.body, Bright = 2, Z = 1 },
		} },
		{ Name = "Converge", Anchor = "World", Offset = CFrame.new(0, 0.5, 0), Emitters = {
			{ KB = "wavesin", Life = 0.55, Size = { { 0, 22 }, { 1, 0 } }, Transp = { { 0, 1 }, { 0.5, 0.8 }, { 1, 1 } }, Color = C.body, Rot = { 0, 360 }, Count = 2, Z = 1, At = 0 },
			{ KB = "wavesin", Life = 0.5, Size = { { 0, 18 }, { 1, 0 } }, Transp = { { 0, 1 }, { 0.5, 0.82 }, { 1, 1 } }, Color = C.cyan, Rot = { 0, 360 }, Count = 2, Z = 1, At = 0.3 },
			{ Elec = "orb", Life = 0.7, Size = { { 0, 2 }, { 1, 4.5 } }, Z = 2, At = 0.1 },
		} },
		-- 2. ring beneath
		{ Name = "BaseRing", Anchor = "Ground", Emitters = {
			{ Elec = "ring", Orient = "perp", Dir = "Top", Life = 0.6, Size = 10, Bright = 1.6, At = 0.35 },
			{ Glow = true, Orient = "perp", Dir = "Top", Life = 0.6, Size = { { 0, 0 }, { 0.5, 9 }, { 1, 6 } }, Transp = { { 0, 0.4 }, { 1, 1 } }, Color = C.deep, At = 0.35 },
		} },
		-- 3. concentric rings expand
		{ Name = "Rings", Anchor = "Ground", Emitters = {
			{ Seer = "burst_rings", Orient = "perp", Dir = "Top", Life = 0.95, Size = 24, At = ERUPT },
			{ Elec = "ring_b", Orient = "perp", Dir = "Top", Life = 0.6, Size = 20, At = ERUPT + 0.1 },
			{ KB = "spikering", Orient = "perp", Dir = "Top", Life = 0.4, Size = { { 0, 0 }, { 1, 26 } }, Transp = { { 0, 0.15 }, { 0.5, 0.5 }, { 1, 1 } }, Color = C.deep, LE = 0.7, Bright = 2, At = ERUPT },
			{ KB = "dust8", Grid = "8x8", Color = C.navy, LE = 0, Transp = { { 0, 0.7 }, { 1, 1 } }, Size = { { 0, 3 }, { 1, 8 } }, Dir = "Top",
				Speed = { 10, 20 }, Spread = { 85, 85 }, Drag = 5, Life = { 0.6, 1 }, Count = 10, At = ERUPT },
		} },
		{ Name = "Vertical", Anchor = "World", Offset = CFrame.new(0, 0.2, 0), Emitters = {
			{ Seer = "burst_rings", Life = 0.85, Size = 16, Z = 2, At = ERUPT + 0.06 },
			-- 4. eruption
			{ Elec = "orb_hot", Life = 0.55, Size = 9, Z = 2.3, At = ERUPT - 0.1 },
			{ Glow = true, Life = 0.32, Size = { { 0, 0 }, { 0.15, 16 }, { 1, 0 } }, Color = C.white, Bright = 2.5, Z = 2.5, At = ERUPT },
			{ KB = "lens", Life = 0.16, Size = { { 0, 6 }, { 0.2, 20 }, { 1, 0 } }, Color = C.core, Bright = 3, Z = 2.6, At = ERUPT },
			-- 5. spread
			{ Seer = "burst_sparks", Life = 0.9, Size = 15, Z = 2.2, At = ERUPT + 0.02 },
			{ Elec = "spark_spray_hot", Life = 0.5, Size = 12, Z = 2.1, At = ERUPT + 0.02 },
			{ KB = "shard", Orient = "par", Speed = { 70, 130 }, Spread = { 180, 180 }, Drag = 10, Size = { { 0, 0 }, { 0.1, 1.4 }, { 1, 1 } },
				Squash = { { 0, 0.5 }, { 1, 3 } }, Color = C.core, Life = { 0.25, 0.45 }, Count = 26, At = ERUPT },
			{ KB = "twinkle", Speed = { 10, 25 }, Spread = { 180, 180 }, Drag = 4, Size = { { 0, 0 }, { 0.3, 1.3 }, { 1, 0 } }, Color = C.core, Bright = 2.5,
				Life = { 0.5, 0.9 }, Count = 14, Z = 2, At = ERUPT + 0.05 },
			{ Elec = "twinkle", Life = 0.6, Size = 7, Z = 2.4, At = ERUPT + 0.25 },
		} },
		-- 6. recovery
		{ Name = "Linger", Anchor = "World", Offset = CFrame.new(0, 1.2, 0), Emitters = {
			{ Seer = "spirit_particles", Life = 1.6, Size = 12, Transp = { { 0, 0.3 }, { 0.75, 0.3 }, { 1, 1 } }, Z = 1.5, At = 1.25 },
			{ Glow = true, Speed = { 3, 8 }, Spread = { 60, 60 }, Accel = Vector3.new(0, 5, 0), Size = { { 0, 0 }, { 0.2, 0.6 }, { 1, 0 } },
				Color = C.body, Life = { 1, 1.6 }, Count = 22, Z = 2, At = 1.05 },
		} },
		{ Name = "TargetStrike", Anchor = "Target", PerTarget = true, Offset = CFrame.new(0, 1.5, 0), Emitters = {
			{ Elec = "strike", Life = 0.5, Size = 8, Z = 2.5, At = ERUPT + 0.12 },
			{ Elec = "crack_star", Life = 0.35, Size = 4.5, Z = 2.6, At = ERUPT + 0.14 },
		} },
	},
	Events = {
		{ At = ERUPT, Do = "Light", Anchor = "Root", Color = C.cyan, Brightness = 3, Range = 15, Time = 0.5, Lite = false },
		{ At = 0.05, Do = "Highlight", On = "Caster", Fill = C.body, Outline = C.core, FillT = 0.7, In = 0.4, Hold = 0.3, Out = 0.6 },
		{ At = ERUPT + 0.12, Do = "Highlight", On = "Targets", Fill = C.white, Outline = C.cyan, FillT = 0.2, In = 0.03, Hold = 0.1, Out = 0.4 },
		{ At = ERUPT + 0.12, Do = "Recoil", On = "Targets", Distance = 2.6 },
	},
}
