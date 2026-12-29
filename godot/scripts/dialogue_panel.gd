class_name DialoguePanel
extends CanvasLayer
## What a villager says and what can be said back. Click a reply or press its number; E or Esc
## walks away.

signal closed

## The pad's buttons for replies one to four.
const REPLY_BUTTONS := [JOY_BUTTON_A, JOY_BUTTON_X, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]

var sim: SimWorld
var input := PlayerInput.new()
var screen: SplitScreen
var focus: PadFocus
var speaker: Villager
## The actor of whoever is talking.
var actor := 0
## The dialogue node on show.
var node := ""
## The words of the replies on show, without their button marks.
var offered := PackedStringArray()

var _panel: PanelContainer
var _box: VBoxContainer
var _name: Label
var _line: Label
var _replies: VBoxContainer
var _was_half := false
var _fitted := false


func _ready() -> void:
	layer = 10
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel.offset_bottom = -40
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.08, 0.07, 0.06, 0.9)
	back.set_content_margin_all(18)
	back.set_corner_radius_all(8)
	_panel.add_theme_stylebox_override("panel", back)
	HalfRoot.on(self, screen, input.slot).add_child(_panel)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 10)
	_box.custom_minimum_size.x = 720
	_panel.add_child(_box)
	_name = Label.new()
	_name.add_theme_font_size_override("font_size", 18)
	_name.add_theme_color_override("font_color", Color(0.95, 0.75, 0.4))
	_box.add_child(_name)
	_line = Label.new()
	_line.add_theme_font_size_override("font_size", 22)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD
	_box.add_child(_line)
	_replies = VBoxContainer.new()
	_box.add_child(_replies)
	var scroll := ScrollContainer.new()
	add_child(scroll)
	scroll.hide()
	focus = PadFocus.new(_box, scroll)
	focus.input = input
	hide()


func open(villager: Villager) -> void:
	speaker = villager
	show()
	_say(speaker.dialogue.entry(sim))


func close() -> void:
	if not visible:
		return
	hide()
	speaker.stop_talking()
	speaker = null
	closed.emit()


func line_text() -> String:
	return _line.text


func replies() -> Array[Button]:
	var out: Array[Button] = []
	for b: Button in _replies.get_children():
		out.append(b)
	return out


func _say(next: String) -> void:
	node = next
	_name.text = speaker.dialogue.speaker
	_line.text = speaker.dialogue.line(node)
	for old in _replies.get_children():
		_replies.remove_child(old)
		old.queue_free()
	var choices := speaker.dialogue.choices(sim, node)
	offered = PackedStringArray()
	for choice: Dictionary in choices:
		offered.append(choice["text"])
	for i in choices.size():
		var b := Button.new()
		var mark := Glyphs.button(REPLY_BUTTONS[i]) if Glyphs.uses_pad(input) and i < REPLY_BUTTONS.size() else str(i + 1)
		b.text = "%s. %s" % [mark, choices[i]["text"]]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(_choose.bind(choices[i]))
		# The mouse is P1's: it answers nothing for P2.
		if input.slot != 0:
			b.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.focus_mode = Control.FOCUS_NONE
		_replies.add_child(b)
	_wrap()
	focus.reset()


## On a half the talk panel stops short of the bottom-right minimap, so the two never overlap.
func _fit() -> void:
	var half := screen != null and screen.view(1).visible
	if _fitted and half == _was_half:
		return
	_fitted = true
	_was_half = half
	if half:
		_box.custom_minimum_size.x = 440
		_panel.offset_left = -130
		_panel.offset_right = -130
	else:
		_box.custom_minimum_size.x = 720
		_panel.offset_left = 0
		_panel.offset_right = 0


## On a half a long reply wraps instead of widening the panel past it.
func _wrap() -> void:
	var half := screen != null and screen.view(1).visible
	for b: Button in _replies.get_children():
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if half else TextServer.AUTOWRAP_OFF


func _choose(choice: Dictionary) -> void:
	var next := speaker.dialogue.choose(sim, choice, actor)
	if next == "":
		close()
	else:
		_say(next)


func _process(delta: float) -> void:
	_fit()
	if visible:
		_wrap()
		focus.tick(delta)


func _input(event: InputEvent) -> void:
	if not visible or not input.accepts(event):
		return
	if focus.handle(event):
		get_viewport().set_input_as_handled()
		return
	if input.is_cancel(event) or input.event_pressed(event, "interact"):
		get_viewport().set_input_as_handled()
		close()
		return
	var i := -1
	if event is InputEventKey and event.pressed and not event.echo:
		i = event.physical_keycode - KEY_1
	elif event is InputEventJoypadButton and event.pressed:
		i = REPLY_BUTTONS.find(event.button_index)
	var buttons := replies()
	if i >= 0 and i < buttons.size():
		get_viewport().set_input_as_handled()
		buttons[i].pressed.emit()
