--!strict
-- Seer class kit: display names, input bindings and the shared timing constants.
-- Every player-facing name of the class lives in Display, so renaming the power path (see the IP note in
-- docs/tech/seer-sequence9-spec.md) is a one-file change. Code uses the stable ids (DangerSense, ...).

local SeerKit = {}

SeerKit.ClassId = "Seer"

SeerKit.Display = {
	ClassName = "Seer",
	Tier = "Sequence 9",
	M1 = { "Palm Strike", "Counter-Pivot", "Cane Sweep" },
	MistStep = "Mist Step",
	DangerSense = "Danger Sense",
	DivinationProbe = "Divination Probe",
	SpiritVisionBurst = "Spirit Vision Burst",
	Spirit = "Spirituality",
	DivinedTag = "Weakness read: +15% damage taken",
}

-- Bindings for ContextActionService. Touch buttons are created by CAS for the actions marked touch = true.
export type Binding = { keys: { Enum.KeyCode | Enum.UserInputType }, touch: boolean }
SeerKit.Bindings = {
	M1 = { keys = { Enum.UserInputType.MouseButton1, Enum.KeyCode.ButtonR2 }, touch = true } :: Binding,
	Dash = { keys = { Enum.KeyCode.Q, Enum.KeyCode.ButtonB }, touch = true } :: Binding,
	Sprint = { keys = { Enum.KeyCode.LeftShift, Enum.KeyCode.ButtonL3 }, touch = true } :: Binding,
	WalkToggle = { keys = { Enum.KeyCode.LeftControl }, touch = false } :: Binding,
	DangerSense = { keys = { Enum.KeyCode.Z, Enum.KeyCode.ButtonY }, touch = true } :: Binding,
	DivinationProbe = { keys = { Enum.KeyCode.X, Enum.KeyCode.ButtonX }, touch = true } :: Binding,
	SpiritVisionBurst = { keys = { Enum.KeyCode.C, Enum.KeyCode.ButtonL1 }, touch = true } :: Binding,
}

-- Palette (vault "Studio combat VFX style": white core, one element body, deep ink at ~10% value;
-- enemy danger is always red-orange).
SeerKit.Palette = {
	Core = Color3.fromHex("#FFFFFF"),
	Body = Color3.fromHex("#4FB8FF"),
	BodyLight = Color3.fromHex("#9AD8FF"),
	Ink = Color3.fromHex("#0A1A3A"),
	Mist = Color3.fromHex("#B8C8DC"),
	Danger = Color3.fromHex("#FF4A2E"),
	Neutral = Color3.fromHex("#4FB8FF"),
	Hidden = Color3.fromHex("#FFC24A"),
}

return SeerKit
