class_name RestMenu
extends CanvasLayer

signal rested(sleep: int, guard: int, repair: int)
signal roll_up_requested
signal closed

const DEFAULTS := {"sleep": 6, "guard": 2, "repair": 0}
const PLACES := {"ground": "Rest on the ground", "bedroll": "Rest on your bedroll", "bed": "Rest at the inn"}

var sim: SimWorld
var danger := 1.0
## Who opened it: the bed or bedroll in reach is theirs. The hours pass for everyone.
var player: Player
var input := PlayerInput.new()
var screen: SplitScreen
var focus: PadFocus

var _title: Label
var _sliders := {}
var _values := {}
var _summary: Label
var _rest_button: Button
var _roll_up_button: Button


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

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 24)
	box.add_child(_title)
	for key: String in DEFAULTS:
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = key.capitalize()
		label.custom_minimum_size.x = 100
		row.add_child(label)
		var slider := HSlider.new()
		slider.min_value = 0
		slider.max_value = 12
		slider.step = 1
		slider.value = DEFAULTS[key]
		slider.custom_minimum_size.x = 220
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.value_changed.connect(func(_v): _refresh())
		_mine(slider)
		row.add_child(slider)
		var value := Label.new()
		value.custom_minimum_size.x = 50
		row.add_child(value)
		_sliders[key] = slider
		_values[key] = value
		box.add_child(row)

	_summary = Label.new()
	_summary.custom_minimum_size.x = 380
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(_summary)

	var buttons := HBoxContainer.new()
	_rest_button = Button.new()
	_rest_button.text = "Rest"
	_rest_button.pressed.connect(_on_rest)
	buttons.add_child(_rest_button)
	_roll_up_button = Button.new()
	_roll_up_button.text = "Roll up bedroll"
	_roll_up_button.pressed.connect(_on_roll_up)
	buttons.add_child(_roll_up_button)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(close)
	buttons.add_child(cancel)
	box.add_child(buttons)
	for button: Button in [_rest_button, _roll_up_button, cancel]:
		_mine(button)
	var scroll := ScrollContainer.new()
	add_child(scroll)
	scroll.hide()
	focus = PadFocus.new(box, scroll)
	focus.input = input
	hide()


func open() -> void:
	show()
	_refresh()
	focus.reset()


func close() -> void:
	if not visible:
		return
	hide()
	closed.emit()


func _hours(key: String) -> int:
	return int(_sliders[key].value)


func _refresh() -> void:
	var total := _hours("sleep") + _hours("guard") + _hours("repair")
	var chance: float = sim.ambush_chance(_hours("sleep"), _hours("guard"), _hours("repair"), danger)
	var shelter := sim.shelter_for(player.actor_id)
	_title.text = PLACES[shelter]
	_roll_up_button.visible = shelter == "bedroll"
	for key: String in _values:
		_values[key].text = "%d h" % _hours(key)
	_summary.text = "%d of 12 hours, until %02d:%02d. Ambush chance %.0f%% for each hour asleep or at repairs." % [total, int(sim.hour_of_day() + total) % 24, int(fmod(sim.hour_of_day(), 1.0) * 60.0), chance * 100.0]
	var thermal := sim.sleep_thermal_for(player.actor_id)
	if thermal == "Cold" or thermal == "Freezing":
		_summary.text += " You are %s: sleep will do you less good. A fire or better cover helps." % thermal.to_lower()
	_rest_button.disabled = total == 0 or total > 12
	var pad := Glyphs.uses_pad(input)
	_rest_button.text = ("%s: " % Glyphs.button(JOY_BUTTON_A) if pad else "") + "Rest"
	_roll_up_button.text = ("%s: " % Glyphs.button(JOY_BUTTON_X) if pad else "") + "Roll up bedroll"


func _on_rest() -> void:
	hide()
	# The controls come back first: a shared rest takes them again while the other is asked.
	closed.emit()
	rested.emit(_hours("sleep"), _hours("guard"), _hours("repair"))


func _on_roll_up() -> void:
	roll_up_requested.emit()
	close()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if focus.handle(event):
		get_viewport().set_input_as_handled()
	elif input.is_cancel(event) or input.event_pressed(event, "interact"):
		get_viewport().set_input_as_handled()
		close()
	elif input.accepts(event) and event is InputEventJoypadButton and event.pressed:
		# Cross on a slider rests; on a button the ring has pressed it already.
		if event.button_index == JOY_BUTTON_A and not _rest_button.disabled and focus.current is Slider:
			get_viewport().set_input_as_handled()
			_on_rest()
		elif event.button_index == JOY_BUTTON_X and _roll_up_button.visible:
			get_viewport().set_input_as_handled()
			_on_roll_up()


func _process(delta: float) -> void:
	if visible:
		focus.tick(delta)


## P1's mouse and keys do nothing to P2's controls.
func _mine(control: Control) -> void:
	if input.slot != 0:
		control.mouse_filter = Control.MOUSE_FILTER_IGNORE
		control.focus_mode = Control.FOCUS_NONE
