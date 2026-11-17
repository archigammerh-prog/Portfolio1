--!strict
-- IDLE: subtle blue aura at the feet, a few tiny floating motes, a soft energy pulse every 3.5 s. Minimal intensity.
return {
	Name = "Idle",
	MaxSpeed = 0.6,          -- studs/s (horizontal) below which the character counts as idle
	AuraTransp = 0.62,       -- looping spirit-flame aura (0 = solid, 1 = hidden)
	AuraSize = 6.5,
	Motes = 3,               -- tiny floating particles per second around the body
	FeetMotes = 0,
	LegTrail = nil,          -- no trails while standing still
	ArmTrail = nil,
	Streaks = 0,
	Sparks = 0,
	PulseEvery = 3.5,        -- soft ring pulse
	Afterimage = nil,
}
