class_name InventoryPanel
extends CanvasLayer
## What the player carries, on `I` or `Tab`. The world keeps running while it is open. Rows are
## rebuilt only when it opens or something is used or thrown down.

signal opened
signal closed
signal used(item: String, result: String)
signal thrown(item: String)
signal pack_drop_requested
signal bedroll_requested
signal give_requested(from_pack: bool, item: String, count: int)

var sim: SimWorld
## Whose pockets and pack these are.
var player: Player
var input := PlayerInput.new()
var screen: SplitScreen
var focus: PadFocus
## Returns false while something else has the controls.
var can_open: Callable
## Returns the partner there is to give to, or null.
var partner: Callable
## Runs a throw with whatever it leaves put on the ground.
var set_down: Callable

var _weight: Label
var _bar: Bar
var _rows: VBoxContainer
var _pack_button: Button
## What came of the last Give: the HUD's message is half under this panel.
var _note: Label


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

	_label(box, "Inventory", 24)
	_weight = _label(box, "", 16)
	_bar = Bar.make(Vector2(520, 12), Color(0.62, 0.48, 0.25))
	box.add_child(_bar)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(520, 380)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if input.slot != 0:
		scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(scroll)
	_note = _label(box, "", 16)
	_note.custom_minimum_size.x = 520
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.hide()
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows)

	var buttons := HBoxContainer.new()
	box.add_child(buttons)
	_pack_button = _button(buttons, "Drop backpack", func(): pack_drop_requested.emit())
	_button(buttons, "Close", close)
	focus = PadFocus.new(box, scroll)
	focus.input = input
	hide()


func _input(event: InputEvent) -> void:
	# Ahead of the GUI, which would otherwise keep Tab for moving focus.
	if visible:
		# First, as D-pad up moves here and does not close.
		if focus.handle(event):
			get_viewport().set_input_as_handled()
		elif input.event_pressed(event, "inventory") or input.is_cancel(event):
			get_viewport().set_input_as_handled()
			close()
	elif input.event_pressed(event, "inventory") and can_open.call():
		get_viewport().set_input_as_handled()
		open()


func _process(delta: float) -> void:
	if visible:
		focus.tick(delta)


func note(text: String) -> void:
	_note.text = text
	_note.visible = text != ""


func open() -> void:
	show()
	note("")
	refresh()
	focus.reset()
	opened.emit()


func close() -> void:
	if not visible:
		return
	hide()
	closed.emit()


func refresh() -> void:
	var carry := sim.carry_for(player.actor_id)
	_weight.text = "%.1f / %.1f kg%s" % [carry[0], carry[1], "   Overloaded: you move slowly" if carry[0] > carry[1] + 0.001 else ""]
	_bar.set_values(minf(carry[0] / carry[1], 1.0))
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_section("Pockets", false)
	var lying := sim.dropped_pack_for(player.actor_id).size() > 0
	if lying:
		_label(_rows, "Backpack: on the ground", 18)
	else:
		_section("Backpack", true)
	_pack_button.disabled = lying
	focus.restore()


func _section(title: String, from_pack: bool) -> void:
	var held := sim.container_carry_for(player.actor_id, from_pack)
	_label(_rows, "%s   %.1f / %.1f kg" % [title, held[0], held[1]], 18)
	var stacks: Array = sim.stacks_for(player.actor_id, from_pack)
	if stacks.is_empty():
		_label(_rows, "empty", 14)
	var give := partner.is_valid() and partner.call() != null
	for stack: Dictionary in stacks:
		var item: String = stack["name"]
		var row := HBoxContainer.new()
		_rows.add_child(row)
		var state: String = stack["state"]
		var text := _label(row, "%s x%d   %.1f kg   %s%s" % [item.capitalize(), stack["count"], stack["weight"], stack["category"], "   (%s)" % state if state else ""], 16)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if stack["usable"]:
			_button(row, "Use", func(): _use(from_pack, item))
		elif item == "bedroll":
			_button(row, "Use", func(): bedroll_requested.emit())
		if give:
			var count: int = stack["count"]
			_button(row, "Give", func(): give_requested.emit(from_pack, item, count))
		_button(row, "Drop", func(): _throw(from_pack, item))


func _use(from_pack: bool, item: String) -> void:
	var result := sim.eat_from_for(player.actor_id, from_pack, item)
	if result != "":
		used.emit(item, result)
	refresh()


func _throw(from_pack: bool, item: String) -> void:
	if set_down.call(sim.drop_item_for.bind(player.actor_id, from_pack, item, 1)):
		thrown.emit(item)
	refresh()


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
