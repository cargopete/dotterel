extends SceneTree
## What a first run on a Mac needs: a scaled window, letter keys beside the F keys, a quit key,
## camera speed in screen points and a rest menu that one Esc closes.
##   godot --headless --fixed-fps 60 -s res://tests/desktop.gd
## Headless has no real window, hiDPI screen or mouse capture, so the window settings are only read
## and mouse motion is handed to the camera directly.

## Never the player's own save: XDG_DATA_HOME does not move user:// on macOS.
const SAVE := "user://desktop.ron"

var _failures := 0
var _main: Node3D
var _player: Player
var _quits := 0
## A script error ends the section it is in but not the run, so each one reports that it finished.
var _finished := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _tap(code: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		# Built-in actions such as ui_cancel match the keycode, the game's own the physical one.
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await process_frame
		await process_frame
	await _frames(2)


func _run() -> void:
	# A script error stops this coroutine but not the tree.
	create_timer(100.0).timeout.connect(func():
		printerr("FAIL  desktop test did not finish")
		quit(1))
	_main = load("res://main.tscn").instantiate()
	_main.save_path = SAVE
	root.add_child(_main)
	await _frames(30)
	_player = _main.player
	_main.dummy.position.y = -50.0
	for b: Bandit in _main.bandits:
		b.process_mode = Node.PROCESS_MODE_DISABLED

	_window()
	_bindings()
	await _save_and_load()
	await _rest_menu()
	_camera()
	_hud_text()
	await _quit()
	_check(_finished == 7, "every section ran to its end (%d of 7)" % _finished)

	DirAccess.remove_absolute(SAVE)
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _window() -> void:
	var mode = ProjectSettings.get_setting("display/window/stretch/mode")
	var aspect = ProjectSettings.get_setting("display/window/stretch/aspect")
	_check(mode == "canvas_items" and aspect == "expand", "the HUD scales with the window (%s, %s)" % [mode, aspect])
	var mac = ProjectSettings.get_setting("display/window/size/mode.macos", 0)
	_check(mac == Window.MODE_MAXIMIZED, "the window starts maximised on macOS (%s)" % mac)
	_finished += 1


## No physical key does two things, so a new binding cannot quietly take over an old one.
func _bindings() -> void:
	var taken := {}
	var clashes: Array[String] = []
	for action: StringName in InputMap.get_actions():
		if action.begins_with("ui_"):
			continue
		for ev: InputEvent in InputMap.action_get_events(action):
			if ev is InputEventKey:
				var code: int = ev.physical_keycode
				if taken.has(code):
					clashes.append("%s: %s and %s" % [OS.get_keycode_string(code), taken[code], action])
				taken[code] = action
	_check(clashes.is_empty(), "no key is bound twice %s" % [clashes])
	_finished += 1


func _save_and_load() -> void:
	var here := Vector3(0, 0.1, 6)
	var away := Vector3(4, 0.1, 6)
	for keys: Array in [[KEY_P, KEY_L], [KEY_F5, KEY_F9]]:
		var names := [OS.get_keycode_string(keys[0]), OS.get_keycode_string(keys[1])]
		DirAccess.remove_absolute(SAVE)
		_player.global_position = here
		await _frames(10)
		await _tap(keys[0])
		_check(FileAccess.file_exists(SAVE), "%s saves" % names[0])
		_player.global_position = away
		await _frames(10)
		await _tap(keys[1])
		# L sits next to K, the guard key, so it asks before it throws progress away.
		if keys[1] == KEY_L:
			_check(_player.global_position.distance_to(away) < 0.5, "one press of L does not load")
			await _tap(keys[1])
		_check(_player.global_position.distance_to(here) < 0.5, "%s loads" % names[1])
	var help: bool = _main.hud._help.visible
	await _tap(KEY_H)
	_check(_main.hud._help.visible != help, "H toggles the help")
	await _tap(KEY_H)
	_finished += 1


func _rest_menu() -> void:
	_player.global_position = Vector3(0, 0.1, 6)
	await _frames(10)
	await _tap(KEY_R)
	var menu: RestMenu = _main.rest_menu
	_check(menu.visible, "R opens the rest menu")
	# A menu with typed hour fields must not spend the first Esc on leaving one.
	var spins := menu.find_children("*", "SpinBox", true, false)
	if not spins.is_empty():
		var line: LineEdit = (spins[0] as SpinBox).get_line_edit()
		line.grab_focus()
		line.edit()
		await process_frame
		_check(line.is_editing(), "an hour field is being edited")
	await _tap(KEY_ESCAPE)
	_check(not menu.visible, "one Esc closes the rest menu")
	_check(_player.controls_enabled and root.gui_get_focus_owner() == null, "and hands the controls back")
	await _tap(KEY_SPACE)
	await _frames(5)
	_check(not _player.is_on_floor(), "so Space jumps")
	menu.close()
	await _frames(60)
	_finished += 1


func _camera() -> void:
	var motion := InputEventMouseMotion.new()
	# The window stretch rescales `relative`; `screen_relative` is what the mouse did.
	motion.relative = Vector2(500, 0)
	motion.screen_relative = Vector2(100, 0)
	for scale: float in [1.0, 2.0]:
		_player.mouse_units_per_point = scale
		var from: float = _player._yaw.rotation.y
		_player._look(motion)
		var turned := from - _player._yaw.rotation.y
		var want := 100.0 / scale * Player.MOUSE_SENSITIVITY
		_check(is_equal_approx(turned, want), "at %.0fx the camera turns by screen points (%.3f, expected %.3f)" % [scale, turned, want])
	_finished += 1


## White text over pale walls needs a dark rim to be read.
func _hud_text() -> void:
	var labels: Array = _main.hud.find_children("*", "Label", true, false)
	var bare := labels.filter(func(l: Label): return l.get_theme_constant("outline_size") < 4 or l.get_theme_color("font_outline_color").get_luminance() > 0.1)
	_check(labels.size() >= 8 and bare.is_empty(), "all %d HUD labels have a dark outline" % labels.size())
	_finished += 1


func _quit() -> void:
	_main.quit_game = func(): _quits += 1
	await _tap(KEY_X)
	_check(_quits == 0, "one press of X does not quit")
	await _tap(KEY_X)
	_check(_quits == 1, "a second press quits")
	await _tap(KEY_R)
	await _tap(KEY_X)
	await _tap(KEY_X)
	_check(_quits == 2, "X quits from the rest menu too")
	_finished += 1
