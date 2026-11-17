--!strict
-- M1_H2 - Counter-Pivot Kick. Hit frame 0.217 s (SeerFrames: Counter-Pivot f13 @ 60 fps).
-- Anticipation 0.00-0.10: leg charges (glow + motes).  Activation 0.06-0.36: leg Trail, curved swoosh + electric crescent,
-- spinning crescent particles.  Impact 0.22: directional sparks, X-slash burst on the target, Highlight, recoil.
-- Recovery: crescents and sparks fade.
local T = require(script.Parent.Parent:WaitForChild("Textures"))
local C = T.Colors
local HIT = 0.217
local KICK = CFrame.new(0, -0.6, -1.5)   -- low arc in front of the hips (root space)

return {
	Name = "M1_H2",
	Duration = 1.1,
	Layers = {
		{ Name = "LegCharge", Anchor = "RightFoot", Emitters = {
			{ Glow = true, Life = 0.2, Size = { { 0, 0.5 }, { 0.5, 2.2 }, { 1, 0 } }, Color = C.body, Z = 1.5, At = 0 },
			{ KB = "dot", Rate = 50, From = 0, To = 0.3, Life = { 0.2, 0.35 }, Size = { { 0, 0.4 }, { 1, 0 } }, Color = C.core, Speed = { 1, 3 }, Spread = { 180, 180 }, Z = 1.5 },
		} },
		{ Name = "Slash", Anchor = "Root", Offset = KICK, Emitters = {
			{ Seer = "h2_kick_swoosh", Orient = "perp", Dir = "Front", Rot = 150, Life = 0.45, Size = 9.5, Z = 0.6, At = 0.1 },
			{ Elec = "crescent", Orient = "perp", Dir = "Front", Rot = 168, Life = 0.4, Size = 8.5, Z = 0.7, At = 0.12 },
			{ Seer = "slash_shader", Orient = "perp", Dir = "Front", Rot = 200, Life = 0.36, Size = 7, Z = 0.8, At = 0.14 },
			-- rotating crescent-shaped particles
			{ KB = "crescent", Orient = "perp", Dir = "Front", RotSpeed = { 850, 1100 }, Rot = { -180, 180 }, Size = { { 0, 2 }, { 1, 6.5 } },
				Transp = { { 0, 0 }, { 0.5, 0.3 }, { 1, 1 } }, Color = C.cyan, Bright = 2, Life = 0.3, Count = 3, Z = 0.9, At = 0.12 },
		} },
		{ Name = "Impact", Anchor = "Root", Offset = KICK * CFrame.new(0.4, 0.9, -1.4), Emitters = {
			{ Elec = "sparks_dir", Life = 0.5, Size = 6.5, Z = 1.4, At = HIT },
			{ Glow = true, Life = 0.14, Size = { { 0, 0 }, { 0.2, 5 }, { 1, 0 } }, Color = C.white, Bright = 2.5, Z = 1.6, At = HIT },
			{ KB = "streak", Orient = "par", Dir = "Front", Speed = { 30, 70 }, Spread = { 25, 25 }, Drag = 10, Size = { { 0, 0 }, { 0.1, 0.8 }, { 1, 0 } },
				Squash = -1.4, Color = C.core, Bright = 2, Life = { 0.2, 0.4 }, Count = 12, At = HIT },
		} },
		{ Name = "TargetHit", Anchor = "Target", Offset = CFrame.new(0, 0.3, 0), Emitters = {
			{ Elec = "x_slash", Life = 0.38, Size = 5.5, Z = 2.2, At = HIT + 0.02 },
			{ Elec = "spark_spray_hot", Life = 0.4, Size = 5, Z = 2.1, At = HIT + 0.02 },
		} },
	},
	Events = {
		{ At = 0.05, Do = "Trail", Anchor = "RightLeg", Time = 0.32, Life = 0.28, Span = 1, Bright = 2.5 },
		{ At = HIT, Do = "Light", Anchor = "Root", Offset = KICK, Color = C.cyan, Brightness = 1.3, Range = 7, Time = 0.16, Lite = false },
		{ At = HIT + 0.02, Do = "Highlight", On = "Target", Fill = C.white, Outline = C.cyan, FillT = 0.25, In = 0.03, Hold = 0.05, Out = 0.25 },
		{ At = HIT + 0.02, Do = "Recoil", On = "Target", Distance = 1.8 },
	},
}
