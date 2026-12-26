class_name Glyphs
extends RefCounted
## What to call each control, by what the player touched last.

const KEYS := {
	"move": "WASD", "look": "mouse", "jump": "Space", "dodge": "Q or Alt", "attack": "LMB or F",
	"guard": "RMB or K", "sprint": "Shift", "interact": "E", "inventory": "I or Tab",
	"journal": "J", "map": "N", "eat": "1", "drink": "2", "build_fire": "C", "drop_pack": "G",
	"rest": "R", "save": "F5", "load": "F9", "toggle_help": "F1", "mute": "M",
}
const PAD := {
	"move": "Left stick", "look": "Right stick", "jump": "Cross", "dodge": "Circle",
	"attack": "Square", "guard": "L1", "sprint": "L3 or R2", "interact": "Triangle",
	"inventory": "Touchpad or D-pad up", "journal": "D-pad down", "map": "Create",
	"eat": "D-pad left", "drink": "D-pad right", "build_fire": "R1+Square",
	"drop_pack": "R1+Triangle", "rest": "R1+Circle", "save": "Options+Square",
	"load": "Options+Triangle", "toggle_help": "Options+Cross", "mute": "Options+Circle",
}
const BUTTONS := {
	JOY_BUTTON_A: "Cross", JOY_BUTTON_B: "Circle", JOY_BUTTON_X: "Square",
	JOY_BUTTON_Y: "Triangle", JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1",
	JOY_BUTTON_START: "Options", JOY_BUTTON_BACK: "Create",
}


static func uses_pad(input: PlayerInput) -> bool:
	return input.last_used == PlayerInput.JOYPAD


static func label(action: String, input: PlayerInput) -> String:
	return (PAD if uses_pad(input) else KEYS)[action]


static func button(index: JoyButton) -> String:
	return BUTTONS[index]


## The key help for a pad; the keyboard's is `Hud.HELP`.
static func pad_help(guest := false) -> String:
	# A guest saves and loads from the Options menu, so their half offers no chord for it.
	if guest:
		return "\n".join([
			"%(move)s move   %(look)s look   %(sprint)s sprint   %(jump)s jump   %(dodge)s dodge",
			"%(attack)s swing   %(guard)s guard",
			"%(interact)s talk, pick up, loot, cook, sleep at a bed or bedroll",
			"%(inventory)s inventory   %(journal)s journal   %(map)s map   %(drop_pack)s pack down or up",
			"%(eat)s eat   %(drink)s drink   %(build_fire)s fire   %(rest)s rest",
			"Options menu   %(toggle_help)s hide this",
		]).format(PAD, "%(_)s")
	return "\n".join([
		"%(move)s move   %(look)s look   %(sprint)s sprint   %(jump)s jump   %(dodge)s dodge",
		"%(attack)s swing   %(guard)s guard; raise it when he lights up to parry",
		"%(interact)s talk, pick up, loot, cook, sleep at a bed or bedroll",
		"%(inventory)s inventory   %(journal)s journal   %(map)s map   %(drop_pack)s pack down or up",
		"%(eat)s eat   %(drink)s drink   %(build_fire)s fire   %(rest)s rest",
		"%(save)s save   %(load)s load   %(mute)s mute   %(toggle_help)s hide this",
	]).format(PAD, "%(_)s")
