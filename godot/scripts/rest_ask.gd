class_name RestAsk
extends CanvasLayer
## The question between the two of them before a shared rest, on the half of whoever it is for:
## the one asked says yes or no, and the one asking waits and may call it off.

signal agreed
signal closed

## A press already on its way, such as a jump, answers nothing.
const ARM_S := 0.5

var input := PlayerInput.new()
var screen: SplitScreen

var _text: Label
var _yes: Button
var _no: Button
var _asked := false
var _shown_s := 0.0


func _ready() -> void:
	layer = 11
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.08, 0.07, 0.06, 0.93)
	back.set_content_margin_all(16)
	back.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", back)
	HalfRoot.on(self, screen, input.slot).add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	_text = Label.new()
	_text.custom_minimum_size.x = 420
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD
	_text.add_theme_font_size_override("font_size", 22)
	box.add_child(_text)
	var buttons := HBoxContainer.new()
	box.add_child(buttons)
	_yes = _button(buttons, _agree)
	_no = _button(buttons, close)
	hide()


## `asked` is true for the one who has to answer.
func open(text: String, asked: bool) -> void:
	_asked = asked
	_shown_s = 0.0
	_text.text = text
	_label_buttons()
	show()


func close() -> void:
	if not visible:
		return
	hide()
	closed.emit()


func text() -> String:
	return _text.text if visible else ""


func _agree() -> void:
	if visible and _asked and _shown_s >= ARM_S:
		agreed.emit()


func _label_buttons() -> void:
	var pad := Glyphs.uses_pad(input)
	_yes.visible = _asked
	_yes.text = "%s: Rest" % (Glyphs.button(JOY_BUTTON_A) if pad else Glyphs.KEYS["jump"])
	_no.text = "%s: %s" % [Glyphs.button(JOY_BUTTON_B) if pad else "Esc", "Not now" if _asked else "Call it off"]


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if input.is_cancel(event):
		get_viewport().set_input_as_handled()
		close()
	# With Options held, Cross is the key help's chord.
	elif _asked and input.event_pressed(event, "jump") and not (event is InputEventJoypadButton and Input.is_joy_button_pressed(input.device, JOY_BUTTON_START)):
		get_viewport().set_input_as_handled()
		_agree()


func _process(delta: float) -> void:
	if visible:
		_shown_s += delta
		_label_buttons()


func _button(parent: Node, action: Callable) -> Button:
	var b := Button.new()
	# Keys stay with the game, and the mouse is P1's.
	b.focus_mode = Control.FOCUS_NONE
	if input.slot != 0:
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.pressed.connect(action)
	parent.add_child(b)
	return b
