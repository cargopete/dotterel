class_name PadFocus
extends RefCounted
## One player's place among a panel's buttons, moved with their pad alone. Godot keeps a single
## focus for each viewport and its `ui_*` actions answer every pad, so two open panels would fight
## over it. The buttons side by side in one `HBoxContainer` make a row; anywhere else each control
## has a line to itself. A slider is a line too, and left and right change it.

const PUSH := 0.6
const REST := 0.3

var root: Control
var input: PlayerInput
var scroll: ScrollContainer
## The control the ring is on, null if the panel has none. Cross presses it if it is a button.
var current: Control

var _row := 0
var _column := 0
var _ringed: Control
## Axes pushed and not yet let go.
var _held := {}


func _init(p_root: Control, p_scroll: ScrollContainer) -> void:
	root = p_root
	scroll = p_scroll


## Back to the first button, as on opening.
func reset() -> void:
	_row = 0
	_column = 0
	_held.clear()
	restore()


## Finds the same place again after the buttons have been rebuilt.
func restore() -> void:
	var rows := _rows()
	if rows.is_empty():
		current = null
		return
	_row = clampi(_row, 0, rows.size() - 1)
	current = rows[_row][clampi(_column, 0, rows[_row].size() - 1)]
	_ring()


## Takes the D-pad, left stick and Cross of this player's pad; true if `event` was one of them.
func handle(event: InputEvent) -> bool:
	if not input.accepts(event):
		return false
	if event is InputEventJoypadMotion:
		if not event.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
			return false
		if absf(event.axis_value) < REST:
			_held.erase(event.axis)
		elif absf(event.axis_value) > PUSH and not _held.has(event.axis):
			_held[event.axis] = true
			var way := int(signf(event.axis_value))
			_move(way if event.axis == JOY_AXIS_LEFT_Y else 0, way if event.axis == JOY_AXIS_LEFT_X else 0)
		return true
	if not event is InputEventJoypadButton or not event.pressed:
		return false
	match event.button_index:
		JOY_BUTTON_DPAD_UP:
			_move(-1, 0)
		JOY_BUTTON_DPAD_DOWN:
			_move(1, 0)
		JOY_BUTTON_DPAD_LEFT:
			_move(0, -1)
		JOY_BUTTON_DPAD_RIGHT:
			_move(0, 1)
		JOY_BUTTON_A:
			# With Options held it is the key help's chord.
			if Input.is_joy_button_pressed(input.device, JOY_BUTTON_START):
				return false
			# On a slider it is left to the panel.
			if current is Slider:
				return false
			if is_instance_valid(current):
				(current as Button).pressed.emit()
		_:
			return false
	return true


## The right stick scrolls, and the ring shows only to someone holding a pad.
func tick(delta: float) -> void:
	scroll.scroll_vertical += int(input.look().y * 900.0 * delta)
	_ring()


func _move(down: int, right: int) -> void:
	var rows := _rows()
	if rows.is_empty():
		return
	_row = clampi(_row + down, 0, rows.size() - 1)
	if right != 0 and rows[_row][0] is Slider:
		(rows[_row][0] as Slider).value += right
		_ring()
		return
	_column = clampi(_column, 0, rows[_row].size() - 1)
	_column = clampi(_column + right, 0, rows[_row].size() - 1)
	current = rows[_row][_column]
	_ring()
	if scroll.is_ancestor_of(current):
		scroll.ensure_control_visible.call_deferred(current)


## Sliders, and buttons that can be pressed, grouped into lines, top to bottom.
func _rows() -> Array:
	var rows := []
	var parent: Node = null
	for control: Control in root.find_children("*", "Control", true, false):
		if not (control is Button or control is Slider) or control is ScrollBar or not control.visible:
			continue
		if control is Button and control.disabled:
			continue
		if control is Slider or control.get_parent() != parent or not parent is HBoxContainer:
			parent = null if control is Slider else control.get_parent()
			rows.append([])
		rows[-1].append(control)
	return rows


func _ring() -> void:
	var want: Control = current if is_instance_valid(current) and Glyphs.uses_pad(input) else null
	if is_instance_valid(_ringed) and _ringed == want:
		return
	if is_instance_valid(_ringed):
		for style: String in _styles(_ringed):
			_ringed.remove_theme_stylebox_override(style)
	_ringed = want
	if not want:
		return
	var ring := StyleBoxFlat.new()
	ring.bg_color = Color(0.36, 0.27, 0.12)
	ring.border_color = Color(1.0, 0.8, 0.35)
	ring.set_border_width_all(2)
	ring.set_corner_radius_all(4)
	ring.set_content_margin_all(4)
	for style: String in _styles(want):
		want.add_theme_stylebox_override(style, ring)


## A slider is ringed round its track.
func _styles(control: Control) -> Array:
	return ["slider"] if control is Slider else ["normal", "hover"]
