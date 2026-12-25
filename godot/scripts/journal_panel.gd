class_name JournalPanel
extends CanvasLayer
## The quests taken on, on `J`: active ones with their objectives, then finished ones. The world
## keeps running while it is open. Everything shown is read from the sim.

signal opened
signal closed

var sim: SimWorld
var input := PlayerInput.new()
var screen: SplitScreen
var focus: PadFocus
## Returns false while something else has the controls.
var can_open: Callable

var _scroll: ScrollContainer
var _rows: VBoxContainer
## What the rows were built from, to rebuild only when the sim moves on.
var _shown := ""


func _ready() -> void:
	layer = 9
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
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	_label(box, "Journal", 24)
	_scroll = ScrollContainer.new()
	_scroll.custom_minimum_size = Vector2(560, 380)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if input.slot != 0:
		_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_rows)
	_button(box, "Close", close)
	focus = PadFocus.new(box, _scroll)
	focus.input = input
	hide()


func _input(event: InputEvent) -> void:
	if visible:
		# First, as D-pad down moves here and does not close.
		if focus.handle(event):
			get_viewport().set_input_as_handled()
		elif input.event_pressed(event, "journal") or input.is_cancel(event):
			get_viewport().set_input_as_handled()
			close()
	elif input.event_pressed(event, "journal") and can_open.call():
		get_viewport().set_input_as_handled()
		open()


func _process(delta: float) -> void:
	if visible:
		refresh()
		focus.tick(delta)


func open() -> void:
	show()
	_shown = ""
	refresh()
	focus.reset()
	_scroll.scroll_vertical = 0
	opened.emit()


func close() -> void:
	if not visible:
		return
	hide()
	closed.emit()


## Every line of text on show, top to bottom.
func lines() -> PackedStringArray:
	var out := PackedStringArray()
	for label: Label in _rows.find_children("*", "Label", true, false):
		out.append(label.text)
	return out


## The "Track" button of a quest; null if it has none.
func track_button(quest: String) -> Button:
	return _rows.find_child("Track_" + quest, true, false) as Button


func refresh() -> void:
	var quests: Array = sim.quests()
	var objectives: Array = sim.active_objectives()
	var tracked := sim.tracked_quest()
	var now := var_to_str([quests, objectives, tracked])
	if now == _shown:
		return
	_shown = now
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	if quests.is_empty():
		_label(_rows, "Nothing yet.", 16)
	var heading := ""
	for quest: Dictionary in quests:
		var section := "Active" if quest["status"] == "active" else "Finished"
		if section != heading:
			heading = section
			_label(_rows, section, 18).add_theme_color_override("font_color", Color(0.95, 0.75, 0.4))
		_add_quest(quest, objectives, tracked)
	focus.restore()


func _add_quest(quest: Dictionary, objectives: Array, tracked: String) -> void:
	var id: String = quest["id"]
	var active: bool = quest["status"] == "active"
	var head := HBoxContainer.new()
	_rows.add_child(head)
	var suffix := "" if active else "   (%s)" % quest["status"]
	_label(head, quest["title"] + suffix, 20).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if active:
		var button := _button(head, "Tracked" if id == tracked else "Track", func(): sim.track_quest(id))
		button.name = "Track_" + id
		button.disabled = id == tracked
	_wrapped(quest["text"])
	if not active:
		return
	var any_shown := false
	for o: Dictionary in objectives:
		if o["quest"] != id:
			continue
		var count := "  %d/%d" % [o["have"], o["need"]] if o["need"] > 1 else ""
		var mark := "[x] " if o["have"] >= o["need"] else "[ ] "
		if o["fails"]:
			mark = "Mind: "
		elif o["any"]:
			mark = ("or " if any_shown else "") + mark
			any_shown = true
		_wrapped("    " + mark + o["text"] + count)


func _wrapped(text: String) -> void:
	var l := _label(_rows, text, 16)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 540


func _label(parent: Node, text: String, font_size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	parent.add_child(l)
	return l


func _button(parent: Node, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	# Keys stay with the game: Space or Tab must not press whatever was clicked last.
	b.focus_mode = Control.FOCUS_NONE
	# The mouse is P1's: it presses nothing of P2's.
	if input.slot != 0:
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.pressed.connect(action)
	parent.add_child(b)
	return b
