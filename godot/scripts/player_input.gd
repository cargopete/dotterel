class_name PlayerInput
extends RefCounted
## One player's controls. The keyboard source takes the keys and the mouse, and a pad as well once
## one is bound to it; a joypad source takes its own pad and nothing else.

const KEYBOARD := "keyboard_mouse"
const JOYPAD := "joypad"
const STICK_DEADZONE := 0.2
const TRIGGER_THRESHOLD := 0.5
## Held with another button to make a second action of it.
const MODIFIERS := [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_START]
## The DualSense layout. Godot's A, B, X, Y are Cross, Circle, Square, Triangle.
const BUTTONS := {
	"jump": [JOY_BUTTON_A],
	"dodge": [JOY_BUTTON_B],
	"attack": [JOY_BUTTON_X],
	"guard": [JOY_BUTTON_LEFT_SHOULDER],
	"sprint": [JOY_BUTTON_LEFT_STICK],
	"interact": [JOY_BUTTON_Y],
	"inventory": [JOY_BUTTON_TOUCHPAD, JOY_BUTTON_DPAD_UP],
	"journal": [JOY_BUTTON_DPAD_DOWN],
	## Create/Select on a DualSense, free because the touchpad opens the backpack.
	"map": [JOY_BUTTON_BACK],
	"eat": [JOY_BUTTON_DPAD_LEFT],
	"drink": [JOY_BUTTON_DPAD_RIGHT],
	## Options on its own; there is no keyboard action of this name.
	"system": [JOY_BUTTON_START],
}
## Action to [modifier, button].
const CHORDS := {
	"build_fire": [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_X],
	"drop_pack": [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_Y],
	"rest": [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_B],
	"save": [JOY_BUTTON_START, JOY_BUTTON_X],
	"load": [JOY_BUTTON_START, JOY_BUTTON_Y],
	"toggle_help": [JOY_BUTTON_START, JOY_BUTTON_A],
	"mute": [JOY_BUTTON_START, JOY_BUTTON_B],
}
## Action to [axis, direction].
const AXES := {
	"move_left": [JOY_AXIS_LEFT_X, -1.0],
	"move_right": [JOY_AXIS_LEFT_X, 1.0],
	"move_forward": [JOY_AXIS_LEFT_Y, -1.0],
	"move_back": [JOY_AXIS_LEFT_Y, 1.0],
	"sprint": [JOY_AXIS_TRIGGER_RIGHT, 1.0],
}

## Every pad the router knows of.
static var pads: Array[int] = []

var slot := 0
var kind := KEYBOARD
## Joypad id, -1 while none is bound. Ids change across reconnects.
var device := -1
var joy_guid := ""
## A bound pad went away and has not been replaced.
var lost := false
## Which of the two this player touched last, for the glyphs.
var last_used := KEYBOARD
## Right stick turn rate at full tilt, in radians per second.
var look_sensitivity := 2.8

## Action to the drawn frame it was pressed on.
var _pressed_on := {}
## L3 latches sprint until the left stick comes back to rest.
var _sprint_latched := false


func _init(p_slot := 0, p_kind := KEYBOARD) -> void:
	slot = p_slot
	kind = p_kind
	last_used = p_kind


func accepts(event: InputEvent) -> bool:
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		return device >= 0 and event.device == device
	return kind == KEYBOARD


func bind_pad(id: int, guid: String) -> void:
	device = id
	joy_guid = guid
	lost = false


func unbind_pad() -> void:
	device = -1
	lost = true
	_sprint_latched = false


## Called by the router with every event, ahead of anything that acts on it.
func note(event: InputEvent) -> void:
	if not accepts(event):
		return
	if event is InputEventJoypadButton:
		if not event.pressed:
			return
		last_used = JOYPAD
	elif event is InputEventJoypadMotion:
		if absf(event.axis_value) < 0.5:
			return
		last_used = JOYPAD
	elif (event is InputEventKey or event is InputEventMouseButton) and event.is_pressed():
		last_used = KEYBOARD
	else:
		return
	for action: String in BUTTONS.keys() + CHORDS.keys() + AXES.keys():
		if event_pressed(event, action):
			_pressed_on[action] = Engine.get_process_frames()


## L3 on a tilted stick latches sprint, and again lets go. The player calls this only while its
## controls are on, so a press in a menu arms nothing.
func toggle_sprint(event: InputEvent) -> void:
	if not event is InputEventJoypadButton or event.button_index != JOY_BUTTON_LEFT_STICK:
		return
	if event_pressed(event, "sprint") and _stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y) != Vector2.ZERO:
		_sprint_latched = not _sprint_latched


## Called every physics frame: a stick at rest drops the latch, whether or not sprint is asked for.
func settle() -> void:
	if _stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y) == Vector2.ZERO:
		_sprint_latched = false


## Whether `event` is this player pressing `action`.
func event_pressed(event: InputEvent, action: String) -> bool:
	if not accepts(event):
		return false
	if not event is InputEventJoypadButton:
		return InputMap.has_action(action) and event.is_action_pressed(action)
	if not event.pressed:
		return false
	if CHORDS.has(action):
		var chord: Array = CHORDS[action]
		return event.button_index == chord[1] and Input.is_joy_button_pressed(device, chord[0])
	return event.button_index in BUTTONS.get(action, []) and not _taken_by_chord(event.button_index)


## Esc, or Circle or Options on the pad: leave a menu.
func is_cancel(event: InputEvent) -> bool:
	if not accepts(event):
		return false
	if event is InputEventJoypadButton:
		return event.pressed and event.button_index in [JOY_BUTTON_B, JOY_BUTTON_START]
	return event.is_action_pressed("ui_cancel")


func pressed(action: String) -> bool:
	if kind == KEYBOARD and _keyboard_pressed(action):
		return true
	if device < 0:
		return false
	if action == "sprint" and _sprint_latched:
		return true
	return _pad_strength(action) > (TRIGGER_THRESHOLD if AXES.has(action) else 0.0)


## True during the drawn frame the press arrived on.
func just_pressed(action: String) -> bool:
	return _pressed_on.get(action, -1) == Engine.get_process_frames()


func vector(neg_x: String, pos_x: String, neg_y: String, pos_y: String) -> Vector2:
	var out := Vector2.ZERO
	if kind == KEYBOARD:
		out.x = float(_keyboard_pressed(pos_x)) - float(_keyboard_pressed(neg_x))
		out.y = float(_keyboard_pressed(pos_y)) - float(_keyboard_pressed(neg_y))
		out = out.limit_length()
	if device >= 0:
		var stick := Vector2(_pad_strength(pos_x) - _pad_strength(neg_x), _pad_strength(pos_y) - _pad_strength(neg_y))
		out += _deadzoned(stick)
	return out.limit_length()


## The right stick, past its deadzone. The mouse is handled as events, not here.
func look() -> Vector2:
	return _stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)


func _stick(x: JoyAxis, y: JoyAxis) -> Vector2:
	if device < 0:
		return Vector2.ZERO
	return _deadzoned(Vector2(Input.get_joy_axis(device, x), Input.get_joy_axis(device, y)))


## Round deadzone, rescaled so movement starts from nothing at its edge.
func _deadzoned(v: Vector2) -> Vector2:
	var length := v.length()
	if length <= STICK_DEADZONE:
		return Vector2.ZERO
	return v / length * minf((length - STICK_DEADZONE) / (1.0 - STICK_DEADZONE), 1.0)


func _taken_by_chord(button: int) -> bool:
	for chord: Array in CHORDS.values():
		if chord[1] == button and Input.is_joy_button_pressed(device, chord[0]):
			return true
	return false


func _pad_strength(action: String) -> float:
	if CHORDS.has(action):
		var chord: Array = CHORDS[action]
		return float(Input.is_joy_button_pressed(device, chord[0]) and Input.is_joy_button_pressed(device, chord[1]))
	for button: int in BUTTONS.get(action, []):
		if Input.is_joy_button_pressed(device, button) and not _taken_by_chord(button):
			return 1.0
	if AXES.has(action):
		var axis: Array = AXES[action]
		return maxf(Input.get_joy_axis(device, axis[0]) * axis[1], 0.0)
	return 0.0


## The action queries count every device, so they cannot be trusted once pads are in the InputMap.
## Keys and mouse buttons are read directly; an action held with neither them nor any pad was
## pressed from script.
func _keyboard_pressed(action: String) -> bool:
	for event in InputMap.action_get_events(action):
		if event is InputEventKey and Input.is_physical_key_pressed(event.physical_keycode):
			return true
		if event is InputEventMouseButton and Input.is_mouse_button_pressed(event.button_index):
			return true
	return Input.is_action_pressed(action) and not _any_pad_holds(action)


func _any_pad_holds(action: String) -> bool:
	for event in InputMap.action_get_events(action):
		for id: int in pads + Input.get_connected_joypads():
			if event is InputEventJoypadButton and Input.is_joy_button_pressed(id, event.button_index):
				return true
			if event is InputEventJoypadMotion and Input.get_joy_axis(id, event.axis) * signf(event.axis_value) >= InputMap.action_get_deadzone(action):
				return true
	return false
