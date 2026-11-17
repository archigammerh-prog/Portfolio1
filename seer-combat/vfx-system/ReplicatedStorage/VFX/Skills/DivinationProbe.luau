--!strict
-- SKILL 2 - Divination Probe (channel, 2.5 s). Phases:
--  1. 0.00-0.40  Tarot cards fan out at the hand; twinkling symbols blink around the caster.
--  2. 0.00-2.20  Energy motes stream around both hands.
--  3. 0.50-0.95  Two chains (chain beam + lightning beam) shoot from the hand to the target.
--  4. 0.95-1.95  Connection: chains hold and shimmer; a rune sigil + lightning ring lock onto the target.
--  5. 0.95-2.15  The target is highlighted (cyan, seen through walls while bound).
--  6. 1.95-2.50  Chains fade and dissolve into motes along their length; cards dissolve.
local T = require(script.Parent.Parent:WaitForChild("Textures"))
local C = T.Colors
local HAND = CFrame.new(1.3, 0.5, -1.3)
local LINK = 0.95

return {
	Name = "DivinationProbe",
	Duration = 3,
	Range = 40,
	Layers = {
		{ Name = "Cards", Anchor = "Root", Offset = HAND, Emitters = {
			{ Seer = "probe_tarot_cards", Life = 2.2, Size = 6, Z = 1.6, At = 0 },
			{ Glow = true, Life = 2.2, Size = { { 0, 0 }, { 0.1, 4 }, { 0.85, 4 }, { 1, 0 } }, Transp = 0.55, Color = C.deep, Z = 1.2, At = 0 },
		} },
		{ Name = "Symbols", Anchor = "Root", Offset = CFrame.new(0, 1.2, 0), Emitters = {
			{ Elec = "twinkle", Life = 0.5, Size = 3, Z = 1.5, At = 0.1, Speed = 0.01, Spread = { 180, 180 } },
			{ Elec = "twinkle", Life = 0.5, Size = 2.4, Z = 1.5, At = 0.35, Speed = 0.01, Spread = { 180, 180 } },
			{ KB = "twinkle", Speed = { 3, 7 }, Spread = { 180, 180 }, Drag = 3, Size = { { 0, 0 }, { 0.4, 0.9 }, { 1, 0 } }, Color = C.core, Bright = 2.5,
				Life = { 0.6, 1 }, Rate = 6, From = 0, To = 2.1, Z = 1.5 },
		} },
		{ Name = "HandR", Anchor = "Root", Offset = HAND, Emitters = {
			{ KB = "dot", Rate = 22, From = 0, To = 2.2, Life = { 0.5, 0.9 }, Size = { { 0, 0.5 }, { 1, 0 } }, Color = C.core, Speed = { 1, 3 }, Spread = { 180, 180 }, Drag = 2, Bright = 2.5, Z = 1.6 },
		} },
		{ Name = "HandL", Anchor = "Root", Offset = CFrame.new(-1.3, 0.2, -0.8), Emitters = {
			{ KB = "dot", Rate = 16, From = 0, To = 2.2, Life = { 0.5, 0.9 }, Size = { { 0, 0.45 }, { 1, 0 } }, Color = C.body, Speed = { 1, 3 }, Spread = { 180, 180 }, Drag = 2, Bright = 2.5, Z = 1.6 },
		} },
		{ Name = "TargetLock", Anchor = "Target", Offset = CFrame.new(0, 0.6, 0), Emitters = {
			{ Seer = "danger_rune_ring", Life = 1.3, Size = 6.5, Z = 2.4, At = LINK },
			{ Elec = "ring", Life = 0.55, Size = 6, Z = 2.2, At = LINK + 0.05 },
			{ Glow = true, Life = 0.5, Size = { { 0, 0 }, { 0.3, 6 }, { 1, 0 } }, Color = C.body, Z = 2, At = LINK },
			{ KB = "glowball", Life = 1, Size = 6, Transp = { { 0, 0.3 }, { 1, 1 } }, Color = C.ink, LE = 0, Z = -1, At = LINK },
			{ KB = "twinkle", Speed = { 4, 10 }, Spread = { 180, 180 }, Size = { { 0, 0 }, { 0.3, 1 }, { 1, 0 } }, Color = C.core, Life = { 0.4, 0.8 }, Count = 10, Z = 2.3, At = LINK + 1.0 },
		} },
	},
	Events = {
		{ At = 0.5, Do = "Beam", Preset = "Chain", From = "Root", FromOffset = HAND, ToOffset = CFrame.new(0, 0.6, 0), Grow = 0.45, Hold = 1.0, Fade = 0.45 },
		{ At = 0.55, Do = "Beam", Preset = "Lightning", From = "Root", FromOffset = HAND, ToOffset = CFrame.new(0, 0.6, 0), Grow = 0.4, Hold = 1.0, Fade = 0.45, Width = 0.9, Dissolve = false },
		{ At = LINK, Do = "Highlight", On = "Target", Fill = C.cyan, Outline = C.white, FillT = 0.55, In = 0.15, Hold = 1.0, Out = 0.4, Through = true },
		{ At = LINK, Do = "Light", Anchor = "Root", Offset = HAND, Color = C.cyan, Brightness = 1.2, Range = 7, Time = 0.8, Lite = false },
	},
}
