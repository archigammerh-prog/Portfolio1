--!strict
-- SPRINT: dynamic bright trails, strong motion streaks, particles following the character, short afterimages.
return {
	Name = "Sprint",
	MaxSpeed = math.huge,
	AuraTransp = 0.5,
	AuraSize = 7,
	Motes = 10,
	FeetMotes = 26,
	LegTrail = { Life = 0.3, Transp = 0.15, Width = 0.65 },
	ArmTrail = { Life = 0.24, Transp = 0.3, Width = 0.5 },
	Streaks = 7,             -- speed-streak flipbooks per second (Seer sprint_trail)
	Sparks = 3,              -- electric directional sparks per second
	PulseEvery = nil,
	Afterimage = { Every = 0.09, Life = 0.3, Transp = 0.55 },
}
