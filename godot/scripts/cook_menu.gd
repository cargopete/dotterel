class_name CookMenu
extends CanvasLayer
## Campfire recipes, opened with `E` beside a lit fire. The world keeps running while it is open.

signal cooked(item: String)
signal closed

var sim: SimWorld
## Who is cooking.
var player: Player
var input := PlayerInput.new()
var screen: SplitScreen
var focus: PadFocus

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
	HalfRoot.on(self, screen, input.slot).add_child(panel)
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
	_mine(cancel)
	box.add_child(cancel)
	# Two recipes need no scrolling; the ring still wants somewhere to scroll.
	var scroll := ScrollContainer.new()
	add_child(scroll)
	scroll.hide()
	focus = PadFocus.new(box, scroll)
	focus.input = input
	hide()


func open() -> void:
	_note.text = ""
	show()
	refresh()
	focus.reset()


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
	var recipes: Array = sim.recipes_for(player.actor_id)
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
		_mine(button)
		row.add_child(button)
	# The ready ones sort first, so the ring starts where the pad's Cross cooks.
	focus.restore()


## The mouse is P1's: it presses nothing of P2's.
func _mine(control: Control) -> void:
	if input.slot != 0:
		control.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _cook(item: String) -> void:
	var refused := sim.cook_for(player.actor_id, item)
	_note.text = refused
	if refused == "":
		cooked.emit(item)
	refresh()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if focus.handle(event):
		get_viewport().set_input_as_handled()
	elif input.is_cancel(event) or input.event_pressed(event, "interact"):
		get_viewport().set_input_as_handled()
		close()


func _process(delta: float) -> void:
	if visible:
		focus.tick(delta)
