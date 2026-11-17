--!strict
-- Server-side per-player combat record, shared by CombatService and SeerSkills (types only).

local StateMachine = require(game:GetService("ReplicatedStorage").Shared.Combat.StateMachine)

export type Channel = { token: number, target: Model, endsAt: number }

export type Rec = {
	player: Player,
	life: number, -- bumped on respawn/leave: delayed tasks compare it and quit
	machine: StateMachine.Machine,
	-- M1
	swingId: number,
	step: number,
	swingStart: number,
	nextAllowed: number,
	lastSwingEnd: number,
	queued: number,
	-- Dash
	dashReadyAt: number,
	dashEndsAt: number,
	-- Skills
	cooldowns: { [string]: number }, -- skill id -> ready server time
	spirit: number,
	lastCast: number,
	castToken: number,
	channel: Channel?,
}

return {}
