--!strict
-- M1_H3 - Spiritual Cane Sweep (finisher, AOE). Hit frame 0.30 s (SeerFrames: Cane Sweep f18 @ 60 fps).
-- Anticipation 0.00-0.25: energy gathers on the cane hand.  Activation 0.20-0.40: four layered crescents sweep.
-- Impact 0.30: ground AOE ring + electric ring + expanding wave + dust; every target in the radius flashes and recoils.
-- Recovery 0.45-2.0: spirit particles float up and fade.
local T = require(script.Parent.Parent:WaitForChild("Textures"))
local C = T.Colors
local HIT = 0.3
local SWEEP = CFrame.new(0, 0.6, -1.8)
local AOE = CFrame.new(0, 0, -3)

return {
	Name = "M1_H3",
	Duration = 2.2,
	Radius = 11,
	Layers = {
		{ Name = "Gather", Anchor = "RightHand", Emitters = {
			{ Glow = true, Rate = 30, From = 0, To = 0.26, Life = 0.18, Size = { { 0, 1.6 }, { 1, 0 } }, Color = C.body, Z = 1.5 },
			{ KB = "dot", Rate = 45, From = 0, To = 0.26, Life = { 0.2, 0.3 }, Size = { { 0, 0.5 }, { 1, 0 } }, Color = C.core, Speed = { 2, 5 }, Spread = { 180, 180 }, Z = 1.6 },
		} },
		{ Name = "Sweep", Anchor = "Root", Offset = SWEEP, Emitters = {
			{ Seer = "h3_cane_crescent", Orient = "perp", Dir = "Front", Rot = -15, Life = 0.55, Size = 13, Bright = 1.5, Z = 0.5, At = 0.2 },
			{ Elec = "crescent", Orient = "perp", Dir = "Front", Rot = -32, Life = 0.42, Size = 11, Z = 0.55, At = 0.22 },
			{ Seer = "slash_shader", Orient = "perp", Dir = "Front", Rot = 20, Life = 0.45, Size = 9, Z = 0.6, At = 0.24 },
			{ Seer = "h2_kick_swoosh", Orient = "perp", Dir = "Front", Rot = 190, Life = 0.45, Size = 10, Z = 0.45, At = 0.26 },
			{ KB = "spark", Dir = "Front", Speed = { 50, 100 }, Spread = { 110, 110 }, Drag = 15, Accel = Vector3.new(0, -15, 0), Life = { 0.3, 0.6 },
				Size = { { 0, 0 }, { 0.2, 1 }, { 1, 0 } }, Color = C.body, Bright = 3, Count = 14, RotSpeed = { -500, 500 }, At = 0.26 },
		} },
		{ Name = "AOE", Anchor = "Ground", Offset = AOE, Emitters = {
			{ Seer = "h3_aoe_ring", Orient = "perp", Dir = "Top", Life = 0.6, Size = 14, At = HIT },
			{ Elec = "ring", Orient = "perp", Dir = "Top", Life = 0.55, Size = 12, At = HIT + 0.02 },
			{ Seer = "burst_rings", Orient = "perp", Dir = "Top", Life = 0.8, Size = 19, At = HIT + 0.03 },   -- expanding wave
			{ KB = "spikering", Orient = "perp", Dir = "Top", Life = 0.35, Size = { { 0, 0 }, { 1, 20 } }, Transp = { { 0, 0.2 }, { 1, 1 } }, Color = C.mid, Bright = 2, At = HIT },
			{ Glow = true, Orient = "perp", Dir = "Top", Life = 0.25, Size = { { 0, 0 }, { 0.2, 10 }, { 1, 0 } }, Color = C.cyan, At = HIT },
			{ KB = "dust8", Grid = "8x8", Color = C.navy, LE = 0, Transp = { { 0, 0.65 }, { 1, 1 } }, Size = { { 0, 3 }, { 1, 7 } }, Dir = "Top",
				Speed = { 6, 14 }, Spread = { 80, 80 }, Drag = 4, Life = { 0.5, 0.8 }, Count = 6, At = HIT },
		} },
		{ Name = "Afterglow", Anchor = "Ground", Offset = AOE * CFrame.new(0, 2.2, 0), Emitters = {
			{ Seer = "spirit_particles", Life = 1.6, Size = 9, Transp = { { 0, 0.25 }, { 0.8, 0.25 }, { 1, 1 } }, Z = 0.5, At = 0.45 },
			{ KB = "dot", Speed = { 2, 5 }, Spread = { 70, 70 }, Accel = Vector3.new(0, 3, 0), Size = { { 0, 0 }, { 0.2, 0.55 }, { 1, 0 } },
				Color = C.body, Life = { 1, 1.6 }, Count = 16, At = 0.4 },
		} },
		{ Name = "TargetHit", Anchor = "Target", PerTarget = true, Offset = CFrame.new(0, 0.5, 0), Emitters = {
			{ Elec = "crack_star", Life = 0.38, Size = 5, Z = 2.2, At = HIT + 0.03 },
		} },
	},
	Events = {
		{ At = 0.18, Do = "Trail", Anchor = "RightArm", Time = 0.3, Life = 0.3, Span = 1, Bright = 2.5 },
		{ At = HIT, Do = "Light", Anchor = "Root", Offset = AOE, Color = C.cyan, Brightness = 2, Range = 11, Time = 0.3, Lite = false },
		{ At = HIT + 0.03, Do = "Highlight", On = "Targets", Fill = C.white, Outline = C.cyan, FillT = 0.25, In = 0.03, Hold = 0.06, Out = 0.3 },
		{ At = HIT + 0.03, Do = "Recoil", On = "Targets", Distance = 2.4 },
	},
}
