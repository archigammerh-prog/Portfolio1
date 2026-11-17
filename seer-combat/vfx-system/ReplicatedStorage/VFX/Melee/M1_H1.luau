--!strict
-- M1_H1 - Quick Forward Palm Strike. Hit frame 0.20 s (SeerFrames: Palm Strike f12 @ 60 fps).
-- Anticipation 0.00-0.18: energy orb gathers at the palm.  Activation 0.20: palm star + starburst + flash.
-- Impact 0.20-0.45: shockwave ring, spark spray, streaks; on the target a crack star, Highlight flash and recoil.
-- Recovery 0.45-1.0: sparks and the ring fade out.
local T = require(script.Parent.Parent:WaitForChild("Textures"))
local C = T.Colors
local PALM = CFrame.new(0.9, 0.4, -1.9)    -- in front of the chest (root space); use the RightHand anchor once clips are in
local HIT = 0.2

return {
	Name = "M1_H1",
	Duration = 1.1,
	Layers = {
		{ Name = "Charge", Anchor = "Root", Offset = PALM, Emitters = {
			{ Elec = "orb", Life = 0.28, Size = { { 0, 1.2 }, { 1, 2.6 } }, Z = 1.5, At = 0 },
			{ Glow = true, Life = 0.22, Size = { { 0, 0 }, { 0.6, 3.2 }, { 1, 1.5 } }, Color = C.body, Z = 1.2, At = 0 },
			{ KB = "dot", Rate = 40, From = 0, To = 0.16, Life = { 0.15, 0.25 }, Size = { { 0, 0.5 }, { 1, 0 } }, Color = C.core,
				Speed = { -6, -3 }, Spread = { 180, 180 }, Z = 1.6 },
		} },
		{ Name = "Impact", Anchor = "Root", Offset = PALM * CFrame.new(0, 0, -0.9), Emitters = {
			{ Seer = "h1_palm_impact", Life = 0.5, Size = 7, Z = 1.6, At = HIT },
			{ Elec = "starburst", Life = 0.34, Size = 6.5, Z = 1.7, At = HIT },
			{ Glow = true, Life = 0.15, Size = { { 0, 0 }, { 0.2, 6.5 }, { 1, 0 } }, Color = C.white, Bright = 2.5, Z = 1.8, At = HIT },
			{ KB = "glowball", Life = 0.3, Size = { { 0, 2 }, { 0.3, 6 }, { 1, 5 } }, Transp = { { 0, 0.25 }, { 1, 1 } }, Color = C.ink, LE = 0, Z = -1, At = HIT },
			{ KB = "lens", Life = 0.12, Size = { { 0, 4 }, { 0.2, 11 }, { 1, 0 } }, Color = C.core, Bright = 3, Z = 2, At = HIT + 0.02 },
			-- expanding circular shockwave
			{ Seer = "burst_rings", Life = 0.5, Size = 7.5, Z = 1.4, At = HIT + 0.02 },
			{ KB = "spikering", Life = 0.25, Size = { { 0, 0 }, { 1, 10 } }, Transp = { { 0, 0.15 }, { 1, 1 } }, Color = C.mid, Z = 1.3, At = HIT },
			-- short powerful impact particles
			{ Elec = "spark_spray", Life = 0.45, Size = 6, Z = 1.5, At = HIT },
			{ KB = "streak", Orient = "par", Dir = "Front", Speed = { 40, 80 }, Spread = { 35, 35 }, Drag = 12, Accel = Vector3.new(0, -10, 0),
				Size = { { 0, 0 }, { 0.1, 0.9 }, { 1, 0 } }, Squash = -1.2, Color = C.core, Bright = 2, Life = { 0.2, 0.4 }, Count = 16, At = HIT },
			{ KB = "star", Dir = "Front", Speed = { 8, 26 }, Spread = { 80, 80 }, Drag = 6, Size = { { 0, 0 }, { 0.3, 1.5 }, { 1, 0 } },
				Color = C.body, Bright = 2, Life = { 0.3, 0.55 }, Count = 6, At = HIT },
		} },
		{ Name = "TargetHit", Anchor = "Target", Offset = CFrame.new(0, 0.6, 0), Emitters = {
			{ Elec = "crack_star", Life = 0.4, Size = 5.5, Z = 2.2, At = HIT + 0.02 },
			{ KB = "spark", Speed = { 18, 36 }, Spread = { 180, 180 }, Drag = 10, Size = { { 0, 0 }, { 0.2, 0.8 }, { 1, 0 } }, Color = C.core,
				Bright = 3, Life = { 0.2, 0.4 }, Count = 8, Z = 2, At = HIT + 0.02 },
		} },
	},
	Events = {
		{ At = HIT, Do = "Light", Anchor = "Root", Offset = PALM, Color = C.cyan, Brightness = 1.4, Range = 7, Time = 0.16, Lite = false },
		{ At = HIT + 0.02, Do = "Highlight", On = "Target", Fill = C.white, Outline = C.cyan, FillT = 0.25, In = 0.03, Hold = 0.05, Out = 0.25 },
		{ At = HIT + 0.02, Do = "Recoil", On = "Target", Distance = 1.4 },
	},
}
