--!strict
-- VFXController timelines for the Seer kit (60 fps). Frame 0 = the clip's "VFX" marker (M1s) or the cast
-- start (skills), so timeline frame (hitF - vfxF) is the contact frame. Light tier: sweep 6-8 frames, erode
-- 20-24 (vault "Studio combat VFX style" tiers doubled from 30 to 60 fps). Only the finisher stops time.

local Frames = require(game:GetService("ReplicatedStorage").Shared.Config.Seer.SeerFrames)

local M1 = Frames.M1
local h1 = M1[1].hitF - M1[1].vfxF
local h2 = M1[2].hitF - M1[2].vfxF
local h3 = M1[3].hitF - M1[3].vfxF
local burstHit = Frames.Skills.SpiritVisionBurst.hitF

return {
	SeerPalm = { fps = 60, events = {
		{ f = h1, kind = "emit", path = "Particles/Palm" },
	} },

	SeerPivot = { fps = 60, events = {
		{ f = 0, kind = "sweep", path = "Particles/Arc/Ink", dur = 7 },
		{ f = 0, kind = "sweep", path = "Particles/Arc/Body", dur = 6 },
		{ f = 0, kind = "sweep", path = "Particles/Arc/Core", dur = 6 },
		{ f = h2, kind = "emit", path = "Particles/Tip" },
		{ f = h2 + 6, kind = "fade", path = "Particles/Arc", dur = 22 },
	} },

	SeerCane = { fps = 60, events = {
		{ f = 0, kind = "sweep", path = "Particles/Arc/Ink", dur = 8 },
		{ f = 0, kind = "sweep", path = "Particles/Arc/Body", dur = 7 },
		{ f = 0, kind = "sweep", path = "Particles/Arc/Core", dur = 7 },
		{ f = h3, kind = "emit", path = "Particles/Impact" },
		{ f = h3, kind = "hitstop", ms = 75 },
		{ f = h3, kind = "flash", path = "Screen/ImpactFlash", frames = 1 },
		{ f = h3, kind = "shake", trauma = 0.35, freq = 18, decay = 2.2, amp = 1.2 },
		{ f = h3 + 2, kind = "emit", path = "Particles/Ground" },
		{ f = h3 + 2, kind = "tween", path = "Particles/Ground/Flash", dur = 18, props = { Brightness = { 2.5, 0 } } },
		{ f = h3 + 6, kind = "fade", path = "Particles/Arc", dur = 24 },
	} },

	SeerImpact = { fps = 60, events = {
		{ f = 0, kind = "emit", path = "Particles/Hit" },
	} },

	SeerBurst = { fps = 60, events = {
		{ f = 0, kind = "emit", path = "Particles/Charge/Gather" },
		{ f = 6, kind = "tween", path = "Particles/Charge/Pulse", dur = burstHit - 6, props = { Brightness = { 0, 2 } } },
		{ f = burstHit, kind = "emit", path = "Particles/Charge/Glow" },
		{ f = burstHit, kind = "tween", path = "Particles/Charge/Pulse", dur = 12, props = { Brightness = { 3, 0 } } },
		{ f = burstHit, kind = "sweep", path = "Particles/RingA/Ring", dur = 3 },
		{ f = burstHit + 2, kind = "sweep", path = "Particles/RingB/Ring", dur = 4 },
		{ f = burstHit + 4, kind = "sweep", path = "Particles/RingC/Ring", dur = 5 },
		{ f = burstHit, kind = "emit", path = "Particles/Floor" },
		{ f = burstHit, kind = "flash", path = "Screen/BurstFlash", frames = 1 },
		{ f = burstHit, kind = "shake", trauma = 0.25, freq = 16, decay = 2.5, amp = 0.9 },
		{ f = burstHit + 9, kind = "fade", path = "Particles/RingA", dur = 14 },
		{ f = burstHit + 11, kind = "fade", path = "Particles/RingB", dur = 16 },
		{ f = burstHit + 13, kind = "fade", path = "Particles/RingC", dur = 20 },
	} },

	SeerDash = { fps = 60, events = {
		{ f = 0, kind = "emit", path = "Particles/Puff" },
	} },

	SeerDodge = { fps = 60, events = {
		{ f = 0, kind = "emit", path = "Particles/Wisp" },
	} },
}
