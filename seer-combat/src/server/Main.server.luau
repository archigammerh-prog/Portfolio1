--!strict
-- seer-lab server entry. One Start per system; systems own their own cleanup.
-- Studio setting (not scriptable): Workspace.PlayerCharacterDestroyBehavior = Enabled
-- (vault "Server combat system rules": characters are destroyed with their player).

local Systems = script.Parent.Systems
local CombatService = require(Systems.Combat.CombatService)
local TrainingDummies = require(Systems.Combat.TrainingDummies)

CombatService.Start()
TrainingDummies.Start() -- Studio only
