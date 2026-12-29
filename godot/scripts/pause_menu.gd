class_name PauseMenu
extends CanvasLayer
## The shared menu that stops the world. With two players, Options on either pad opens it. It also
## opens by itself when a player loses the controller they were using, and shuts when that is back.

var main: Node3D
var focus: PadFocus

var _dim: ColorRect
var _panel: PanelContainer
var _notice: Label
var _buttons := {}
## The slots that had lost their pad at the last look.
var _lost: Array[int] = []
var _for_loss := false
## Who is holding Options and has pressed nothing with it, null if nobody.
var _armed: PlayerInput
## The button waiting for a second press, "" if none.
var _asked := ""
var _mouse_before := Input.MOUSE_MODE_CAPTURED


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.45)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)
	_panel = PanelContainer.new()
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.08, 0.07, 0.06, 0.95)
	back.set_content_margin_all(20)
	back.set_corner_radius_all(8)
	_panel.add_theme_stylebox_override("panel", back)
	add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size.x = 420
	_panel.add_child(box)
	var title := Label.new()
	title.text = "Paused"
	title.add_theme_font_size_override("font_size", 30)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_notice = Label.new()
	_notice.add_theme_font_size_override("font_size", 24)
	_notice.add_theme_color_override("font_color", Color(0.95, 0.75, 0.4))
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_notice)
	for entry: Array in [["resume", close], ["save", _save], ["load", _load], ["split", _turn], ["leave", _leave], ["quit", _quit]]:
		var button := Button.new()
		button.add_theme_font_size_override("font_size", 22)
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(entry[1])
		box.add_child(button)
		_buttons[entry[0]] = button
	var scroll := ScrollContainer.new()
	add_child(scroll)
	scroll.hide()
	focus = PadFocus.new(box, scroll)
	focus.input = main.player.input
	hide()


func button(what: String) -> Button:
	return _buttons[what]


func open(for_loss := false) -> void:
	if visible:
		return
	_for_loss = for_loss
	_asked = ""
	_armed = null
	_mouse_before = Input.mouse_mode
	if not main.couch.on and not Glyphs.uses_pad(main.player.input):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	show()
	_refresh()
	focus.reset()


func close() -> void:
	if not visible:
		return
	hide()
	get_tree().paused = false
	Input.mouse_mode = _mouse_before


func _exit_tree() -> void:
	if visible:
		get_tree().paused = false


func _input(event: InputEvent) -> void:
	var source: PlayerInput = main.router.source_for(event)
	if not source:
		return
	if visible:
		focus.input = source
		if not focus.handle(event) and source.is_cancel(event):
			close()
		# The second press has to follow the first.
		if _asked != "" and focus.current != _buttons[_asked]:
			_asked = ""
			_refresh()
		# Nothing under the menu hears a thing.
		if not event is InputEventMouse:
			get_viewport().set_input_as_handled()
		return
	if not main.coop.second or not event is InputEventJoypadButton:
		return
	# Opened on letting go, so that Options with another button still makes its chord.
	if event.button_index != JOY_BUTTON_START:
		if event.pressed and _armed == source:
			_armed = null
	elif event.pressed:
		# With a panel up, Options shuts that instead.
		var who: Player = main.player if source == main.player.input else main.coop.second
		_armed = source if who.controls_enabled else null
	elif _armed == source:
		_armed = null
		focus.input = source
		open()


func _physics_process(delta: float) -> void:
	if get_tree().paused and visible:
		main.coop.wait_for_pad(delta)
	var lost: Array[int] = []
	for source: PlayerInput in main.router.sources:
		if source.lost and source.last_used == PlayerInput.JOYPAD:
			lost.append(source.slot)
	var fresh := lost.any(func(slot): return not slot in _lost)
	_lost = lost
	# Resumed without P1, whose pad is still out: nothing in the world touches them.
	main.player.safe = main.coop.second != null and 0 in lost
	if fresh:
		open(true)
	elif visible and _for_loss and lost.is_empty():
		main.coop.wait_for_pad(0.0)
		close()
	if visible:
		_refresh()
		focus.tick(delta)


func _refresh() -> void:
	var full := _dim.get_viewport_rect().size
	var factor: float = maxf(full.y / 900.0, 1.0) if main.split_screen.is_split() else 1.0
	_panel.scale = Vector2(factor, factor)
	_panel.reset_size()
	_panel.position = ((full - _panel.size * factor) * 0.5).round()
	_notice.text = main.router.notice()
	_notice.visible = _notice.text != ""
	var couch: bool = main.coop.second != null
	var texts := {
		"resume": "Resume",
		"save": "Save",
		"load": "Load",
		"split": "Split: %s" % ("top and bottom" if main.split_screen.stacked else "side by side"),
		"leave": "Leave co-op",
		"quit": "Quit",
	}
	if _asked != "":
		texts[_asked] = "Press again to %s. Unsaved progress is lost." % _asked
	for what: String in _buttons:
		_buttons[what].text = texts[what]
	_buttons["split"].visible = couch
	_buttons["leave"].visible = couch
	# The fallen may load, but not save.
	_buttons["save"].disabled = not main.sim.is_alive(main.player.actor_id)
	# Leaving on a timeout takes buttons away from under the ring.
	if focus.current and not focus.current.visible:
		focus.reset()


func _tell(text: String) -> void:
	main.hud.flash(text)
	main.coop.flash(text)


## True on the second press in a row.
func _confirmed(what: String) -> bool:
	if _asked == what:
		_asked = ""
		return true
	_asked = what
	_refresh()
	return false


func _save() -> void:
	_asked = ""
	_tell("Saved." if main.save_game() else "Save failed.")
	close()


func _load() -> void:
	if not _confirmed("load"):
		return
	# Nobody's panel outlives the game it was opened in.
	for panel: CanvasLayer in [main.inventory_panel, main.journal_panel, main.cook_menu, main.rest_menu, main.dialogue_panel, main.map_panel]:
		panel.close()
	close()
	if main.load_game():
		main.hud.flash(main.coop.loaded_text())
		main.coop.flash("Loaded.")
	elif FileAccess.file_exists(main.save_path):
		_tell("The save cannot be read. Saving keeps a copy of it and of any backup, camp.ron.bak.")
	else:
		_tell("No save to load.")


func _turn() -> void:
	_asked = ""
	main.split_screen.stacked = not main.split_screen.stacked
	_refresh()


func _leave() -> void:
	# P1 may still be without their pad, and then there is nobody to play on: wait for it again.
	var stranded := 0 in _lost
	close()
	# Opened on a half, so it does not carry over to the whole screen.
	main.map_panel.close()
	main.coop.leave()
	if stranded:
		open(true)


func _quit() -> void:
	if _confirmed("quit"):
		main.quit_game.call()
