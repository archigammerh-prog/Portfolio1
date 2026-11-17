--!strict
-- Combat state machine shared by the server (authoritative) and the client (prediction).
-- Locomotion (Idle/Walk/Jog/Sprint/Jump/Fall/Land) is a separate layer driven by Gait.decide; this machine
-- only answers "what action may start now".
--
--   Idle ──► Attacking ──► Attacking (next chain step)
--    │  ▲        │ cancelF+ ──► Dashing
--    │  └────────┘
--    ├──► Dashing ──► Idle | Attacking (dash -> M1)
--    ├──► Casting ──► Idle
--    ├──► Channeling ──► Idle | Dashing (cancels the channel)
--    └──► Stunned ──► Idle            (any live state ──► Stunned on Stagger or higher)
--   Any ──► Dead (respawn creates a fresh machine)

export type State = "Idle" | "Attacking" | "Dashing" | "Casting" | "Channeling" | "Stunned" | "Dead"

local ALLOWED: { [State]: { [State]: boolean } } = {
	Idle = { Attacking = true, Dashing = true, Casting = true, Channeling = true, Stunned = true, Dead = true },
	Attacking = { Idle = true, Attacking = true, Dashing = true, Stunned = true, Dead = true },
	Dashing = { Idle = true, Attacking = true, Dead = true }, -- i-frames: no Stunned while dashing
	Casting = { Idle = true, Stunned = true, Dead = true },
	Channeling = { Idle = true, Dashing = true, Stunned = true, Dead = true },
	Stunned = { Idle = true, Dead = true },
	Dead = {},
}

local StateMachine = {}
StateMachine.__index = StateMachine

export type Context = { canceled: boolean? } -- canceled = attack is past its cancelF

export type Machine = typeof(setmetatable(
	{} :: { state: State, since: number, listeners: { (State, State) -> () } },
	StateMachine
))

-- Pure rule check (unit tested). Dash out of an attack only after the cancel frame.
function StateMachine.can(from: State, to: State, ctx: Context?): boolean
	if not ALLOWED[from][to] then
		return false
	end
	if from == "Attacking" and to == "Dashing" then
		return ctx ~= nil and ctx.canceled == true
	end
	return true
end

function StateMachine.new(now: number): Machine
	return setmetatable({ state = "Idle" :: State, since = now, listeners = {} }, StateMachine)
end

function StateMachine.enter(self: Machine, to: State, now: number, ctx: Context?): boolean
	if not StateMachine.can(self.state, to, ctx) then
		return false
	end
	local from = self.state
	self.state = to
	self.since = now
	for _, fn in self.listeners do
		fn(from, to)
	end
	return true
end

-- Unconditional set for server-forced outcomes (interrupts, death, end of a timed state).
function StateMachine.force(self: Machine, to: State, now: number)
	local from = self.state
	self.state = to
	self.since = now
	for _, fn in self.listeners do
		fn(from, to)
	end
end

function StateMachine.onChanged(self: Machine, fn: (State, State) -> ())
	table.insert(self.listeners, fn)
end

StateMachine.ALLOWED = ALLOWED

return StateMachine
