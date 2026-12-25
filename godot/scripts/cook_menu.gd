class_name CookMenu
extends CanvasLayer
## Campfire recipes, opened with `E` beside a lit fire. The world keeps running while it is open.

signal cooked(item: String)
signal closed

var sim: SimWorld
var input := PlayerInput.new()

var _rows: VBoxContainer
var _note: Label


func _ready() -> void:
	layer = 10
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	# The default panel is see-through; match the inventory and journal.
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.08, 0.07, 0.06, 0.93)
	back.set_content_margin_all(16)
	back.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", back)
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var title := Label.new()
	title.text = "Cook"
	title.add_theme_font_size_override("font_size", 24)
	box.add_child(title)
	_rows = VBoxContainer.new()
	box.add_child(_rows)
	_note = Label.new()
	_note.custom_minimum_size.x = 520
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(_note)
	var cancel := Button.new()
	cancel.text = "Close"
	cancel.focus_mode = Control.FOCUS_NONE
	cancel.pressed.connect(close)
	box.add_child(cancel)
	hide()


func open() -> void:
	_note.text = ""
	show()
	refresh()


func close() -> void:
	if not visible:
		return
	hide()
	closed.emit()


## What can be made now comes first; the rest are greyed out with what they lack.
func refresh() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	var recipes: Array = sim.recipes()
	recipes.sort_custom(func(a, b): return a["ready"] and not b["ready"])
	for recipe: Dictionary in recipes:
		var item: String = recipe["name"]
		var row := HBoxContainer.new()
		_rows.add_child(row)
		var label := Label.new()
		label.text = "%s: %s, %d min" % [item.capitalize(), recipe["needs"], recipe["minutes"]]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var button := Button.new()
		button.text = "Cook"
		button.focus_mode = Control.FOCUS_NONE
		button.disabled = not recipe["ready"]
		button.pressed.connect(_cook.bind(item))
		# The ready ones sort first, so the pad's Cross cooks the top row.
		if recipe["ready"] and _rows.get_child_count() == 1 and Glyphs.uses_pad(input):
			button.text = "%s: Cook" % Glyphs.button(JOY_BUTTON_A)
		row.add_child(button)


func _cook(item: String) -> void:
	var refused := sim.cook(item)
	_note.text = refused
	if refused == "":
		cooked.emit(item)
	refresh()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if input.is_cancel(event) or input.event_pressed(event, "interact"):
		get_viewport().set_input_as_handled()
		close()
	elif input.accepts(event) and event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_A:
		get_viewport().set_input_as_handled()
		var ready: Array = sim.recipes().filter(func(r): return r["ready"])
		if not ready.is_empty():
			_cook(ready[0]["name"])
