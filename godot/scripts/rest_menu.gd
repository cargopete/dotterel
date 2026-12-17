class_name RestMenu
extends CanvasLayer

signal rested(sleep: int, guard: int, repair: int)
signal closed

const DEFAULTS := {"sleep": 6, "guard": 2, "repair": 0}

var sim: SimWorld
var danger := 1.0

var _spins := {}
var _summary: Label
var _rest_button: Button


func _ready() -> void:
	layer = 10
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var title := Label.new()
	title.text = "Rest"
	title.add_theme_font_size_override("font_size", 24)
	box.add_child(title)
	for key: String in DEFAULTS:
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = key.capitalize()
		label.custom_minimum_size.x = 100
		row.add_child(label)
		var spin := SpinBox.new()
		spin.min_value = 0
		spin.max_value = 12
		spin.value = DEFAULTS[key]
		spin.value_changed.connect(func(_v): _refresh())
		row.add_child(spin)
		_spins[key] = spin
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
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(close)
	buttons.add_child(cancel)
	box.add_child(buttons)
	hide()


func open() -> void:
	show()
	_refresh()


func close() -> void:
	hide()
	closed.emit()


func _hours(key: String) -> int:
	return int(_spins[key].value)


func _refresh() -> void:
	var total := _hours("sleep") + _hours("guard") + _hours("repair")
	var chance: float = sim.ambush_chance(_hours("sleep"), _hours("guard"), _hours("repair"), danger)
	_summary.text = "%d of 12 hours. Ambush chance %.0f%% for each hour asleep or at repairs." % [total, chance * 100.0]
	_rest_button.disabled = total == 0 or total > 12


func _on_rest() -> void:
	hide()
	rested.emit(_hours("sleep"), _hours("guard"), _hours("repair"))
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
