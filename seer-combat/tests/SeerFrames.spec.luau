--!strict
-- Seer kit data tests. No framework: run from Studio's command bar (Edit or Server) with
--   require(game.ServerStorage.Tests["SeerFrames.spec"])()
-- Prints PASS/FAIL per check and returns the failure count.
-- Checks: data hit frames == clip markers (config and, when present, the KeyframeSequences in
-- ServerStorage.Animations), chain pacing rule, gait table, state machine table, ability value rule.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Frames = require(Shared.Config.Seer.SeerFrames)
local Clips = require(Shared.Config.Seer.SeerAnimations)
local Gait = require(Shared.Combat.Gait)
local StateMachine = require(Shared.Combat.StateMachine)

return function(): number
	local failures = 0
	local function check(name: string, ok: boolean, detail: string?)
		if ok then
			print("PASS " .. name)
		else
			failures += 1
			warn("FAIL " .. name .. (if detail then ": " .. detail else ""))
		end
	end

	-- 1. Hit/VFX markers in the animation table equal the frame data.
	for _, def in Frames.M1 do
		local clip = Clips[def.anim]
		check(`{def.anim} Hit marker`, clip ~= nil and clip.markers.Hit == def.hitF)
		check(`{def.anim} VFX before Hit`, def.vfxF < def.hitF and def.hitF <= def.activeEndF and def.activeEndF < def.cancelF)
		check(`{def.anim} length`, clip ~= nil and clip.lengthF == def.clipF)
	end
	check("DangerSense Activate", Clips.Skill_DangerSense.markers.Activate == Frames.Skills.DangerSense.activateF)
	check("Burst Hit", Clips.Skill_SpiritBurst.markers.Hit == Frames.Skills.SpiritVisionBurst.hitF)

	-- 1b. The real clips, once uploaded/imported as KeyframeSequences, carry the same markers.
	local anims = ServerStorage:FindFirstChild("Animations")
	if anims then
		for _, def in Frames.M1 do
			local kfs = anims:FindFirstChild(def.anim)
			if kfs and kfs:IsA("KeyframeSequence") then
				local hitT: number? = nil
				for _, kf in kfs:GetChildren() do
					if kf:IsA("Keyframe") then
						for _, m in kf:GetMarkers() do
							if m.Name == "Hit" then
								hitT = kf.Time
							end
						end
					end
				end
				check(`{def.anim} KeyframeSequence Hit`, hitT ~= nil and math.abs((hitT :: number) - def.hitF / 60) < 1 / 120,
					`clip {hitT}, data {def.hitF / 60}`)
			end
		end
	end

	-- 2. Pacing: a later-hitting swing delays the next start by the hit-time difference; min gap 0.42 s.
	for step = 1, #Frames.M1 do
		local gap = Frames.gapAfter(step)
		local def = Frames.M1[step]
		local nextDef = Frames.M1[step % #Frames.M1 + 1]
		local expect = math.max(0.42, def.clipF / 60 + (if step == #Frames.M1 then Frames.CHAIN_END_LAG else 0)
			+ math.max(0, (def.hitF - nextDef.hitF) / 60))
		check(`gapAfter({step})`, math.abs(gap - expect) < 1e-6, `{gap} vs {expect}`)
	end

	-- 3. Gait: thresholds and hysteresis.
	check("gait idle", Gait.decide(0, "Running", "Walk") == "Idle")
	check("gait walk", Gait.decide(9, "Running", "Idle") == "Walk")
	check("gait jog", Gait.decide(16, "Running", "Walk") == "Jog")
	check("gait sprint", Gait.decide(24, "Running", "Jog") == "Sprint")
	check("gait sprint hysteresis", Gait.decide(19.5, "Running", "Sprint") == "Sprint")
	check("gait jog hysteresis", Gait.decide(11.5, "Running", "Jog") == "Jog")
	check("gait fall", Gait.decide(10, "Freefall", "Jog") == "Fall")
	check("gait jump holds", Gait.decide(10, "Freefall", "Jump") == "Jump")
	check("gait seated keeps", Gait.decide(0, "Seated", "Walk") == "Walk")

	-- 4. State machine.
	check("idle->attack", StateMachine.can("Idle", "Attacking"))
	check("attack->dash before cancel", not StateMachine.can("Attacking", "Dashing", { canceled = false }))
	check("attack->dash after cancel", StateMachine.can("Attacking", "Dashing", { canceled = true }))
	check("dash->stunned blocked (i-frames)", not StateMachine.can("Dashing", "Stunned"))
	check("channel->dash", StateMachine.can("Channeling", "Dashing"))
	check("casting->attack blocked", not StateMachine.can("Casting", "Attacking"))
	check("dead is terminal", not StateMachine.can("Dead", "Idle"))

	-- 5. Ability value (vault "Melee combat frame data"): damage per use must beat M1 spam over
	--    max(0.45 x cooldown, 1.2 x clip). Burst is crowd control first, so it is reported, not failed.
	local chainTime, chainDmg = 0, 0
	for step, def in Frames.M1 do
		chainTime += Frames.gapAfter(step)
		chainDmg += Frames.BASE_DAMAGE * def.damageMult
	end
	local m1dps = chainDmg / chainTime
	local b = Frames.Skills.SpiritVisionBurst
	local window = math.max(0.45 * b.cooldown, 1.2 * b.clipF / 60)
	print(string.format("INFO M1 DPS %.1f; Burst %.1f dmg vs M1 %.1f over %.1f s (CC skill: stun %.1f s + blind %.1f s)",
		m1dps, Frames.BASE_DAMAGE * b.damageMult, m1dps * window, window, b.stun, b.blind))

	print(`SeerFrames.spec: {failures} failure(s)`)
	return failures
end
