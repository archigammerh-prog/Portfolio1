--!strict
-- SKILL 3 - Danger Sense (detection buff, 8 s). Phases:
--  1. 0.00-0.40  Blue and red runes appear around the head (rune ring re-pulses every 1.3 s), eyes ignite red.
--  2. 0.10-8.00  Four glowing glyph comets orbit the caster (blue/red alternating).
--  3. 0.00-8.00  A subtle blue aura surrounds the caster (looping spirit flame, fades in and out).
--  4. 0.20-8.00  Nearby enemies get a red Highlight (visible through walls).
--  5. every 1.5 s Red and blue particles pulse outward.
--  6. 7.40-8.60  Everything fades smoothly (aura keypoints, orbit radius shrinks, highlights fade).
local T = require(script.Parent.Parent:WaitForChild("Textures"))
local C = T.Colors
local LEN = 8

return {
	Name = "DangerSense",
	Duration = LEN + 0.8,
	Radius = 60,
	Layers = {
		{ Name = "Runes", Anchor = "Head", Offset = CFrame.new(0, 1.3, 0), Emitters = {
			{ Seer = "danger_rune_ring", Life = 1.4, Size = 7, Z = 2.4, At = 0, Repeat = { Every = 1.3, Until = LEN - 1.4 } },
		} },
		{ Name = "EyeL", Anchor = "Head", Offset = CFrame.new(-0.25, 0.1, -0.55), Emitters = {
			{ Seer = "danger_eye_glare", Life = 1.0, Size = 1.8, Z = 3, At = 0.12 },
		} },
		{ Name = "EyeR", Anchor = "Head", Offset = CFrame.new(0.25, 0.1, -0.55), Emitters = {
			{ Seer = "danger_eye_glare", Life = 1.0, Size = 1.8, Z = 3, At = 0.14 },
		} },
		{ Name = "Aura", Anchor = "Root", Offset = CFrame.new(0, -1.2, 0), Emitters = {
			{ Seer = "idle_aura", Loop = true, Life = LEN, Size = 8, Transp = { { 0, 1 }, { 0.06, 0.45 }, { 0.9, 0.45 }, { 1, 1 } }, Z = 2.5, At = 0 },
		} },
		{ Name = "Pulses", Anchor = "Root", Emitters = {
			{ KB = "spark", Color = C.red, Bright = 3, Speed = { 8, 18 }, Spread = { 180, 180 }, Drag = 6, Life = { 0.3, 0.6 },
				Size = { { 0, 0 }, { 0.2, 0.8 }, { 1, 0 } }, Count = 10, Z = 2.5, At = 0.4, Repeat = { Every = 1.5, Until = LEN - 0.5 } },
			{ KB = "twinkle", Color = C.cyan, Bright = 2.5, Speed = { 6, 14 }, Spread = { 180, 180 }, Drag = 5, Life = { 0.3, 0.6 },
				Size = { { 0, 0 }, { 0.3, 1 }, { 1, 0 } }, Count = 8, Z = 2.5, At = 1.15, Repeat = { Every = 1.5, Until = LEN - 0.5 } },
			{ Seer = "burst_rings", Life = 0.6, Size = 9, Transp = 0.35, Z = 2, At = 0.05 },
		} },
	},
	Events = {
		{ At = 0.1, Do = "Orbit", Count = 4, Radius = 3.2, Height = 1.2, Speed = 1.7, Time = LEN, Colors = { C.cyan, C.red } },
		{ At = 0.2, Do = "Highlight", On = "Targets", Fill = C.red, Outline = Color3.fromRGB(255, 140, 150), FillT = 0.65, In = 0.35, Hold = LEN - 0.9, Out = 0.6, Through = true },
		{ At = 0, Do = "Light", Anchor = "Head", Color = C.red, Brightness = 1, Range = 6, Time = 0.8, Lite = false },
	},
}
