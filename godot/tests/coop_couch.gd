extends SceneTree
## The launch options for the couch: `--couch`, and the cheaper halves. Synthetic pads: 0 is
## P1's, 1 is P2's.
##   godot --headless --fixed-fps 60 -s res://tests/coop_couch.gd
## A headless display has no pointer, so what main would do with one is asked of it directly.

## A script error ends only its coroutine, so count the sections that got to the end.
const SECTIONS := 4
const DIR := "user://coop-couch-test"
const SAVE := DIR + "/camp.ron"

var _failures := 0
var _finished := 0
var _frame := 0
var _main: Node3D


func _initialize() -> void:
	_run.call_deferred()


## A script error must not leave the run hanging.
func _process(_delta: float) -> bool:
	_frame += 1
	if _frame > 6000:
		printerr("FAIL  timed out")
		quit(1)
	return false


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
	await process_frame
	await process_frame


func _tap(device: int, index: JoyButton) -> void:
	for down: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = device
		ev.button_index = index
		ev.pressed = down
		Input.parse_input_event(ev)
		await process_frame
		await process_frame


func _start(args: PackedStringArray) -> void:
	if _main != null:
		_main.free()
	_main = load("res://main.tscn").instantiate()
	_main.save_path = SAVE
	_main.launch_args = args
	root.add_child(_main)
	await process_frame
	await process_frame


func _pads() -> void:
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)
	await _frames(30)


func _join() -> void:
	await _tap(1, JOY_BUTTON_START)
	await _frames(40)


func _leave() -> void:
	_main.coop.leave()
	await _frames(40)


func _scale(i: int) -> float:
	return (_main.split_screen.view(i).get_child(0) as SubViewport).scaling_3d_scale


func _sun() -> Array:
	var sun: DirectionalLight3D = _main.day_night.sun
	return [sun.shadow_enabled, sun.directional_shadow_mode, sun.directional_shadow_max_distance]


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	await _check_without()
	await _check_couch()
	await _check_halves()
	await _check_bad_values()
	_main.free()
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + f)
	DirAccess.remove_absolute(DIR)
	_check(_finished == SECTIONS, "all %d sections ran: %d" % [SECTIONS, _finished])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _check_without() -> void:
	await _start([])
	var sun := _sun()
	_check(not _main.couch.on and _main.hud.join_text() == "", "without --couch nothing asks P2 to join")
	_check(not Glyphs.uses_pad(_main.player.input), "and the keys are named")
	_check(_main.next_mouse_mode(Input.MOUSE_MODE_VISIBLE) == Input.MOUSE_MODE_VISIBLE, "and a freed pointer stays")
	await _pads()
	await _join()
	_check(_main.coop.second != null and _scale(0) == 1.0 and _scale(1) == 1.0 and _sun() == sun, "split, both halves are drawn in full with the sun as it was")
	_finished += 1


func _check_couch() -> void:
	await _start(["--couch"])
	_check(Glyphs.uses_pad(_main.player.input), "--couch names pad buttons before anything is touched")
	var help: String = _main.hud._help.text
	_check("Left stick" in help and not "WASD" in help, "the key help is the pad's from the start")
	_check(_main.hud.join_text() == "Player 2: press Options to join", "and P2 is asked: %s" % _main.hud.join_text())
	_check(_main.pointer_unwanted(), "the pointer is not wanted, with one player")
	_check(_main.next_mouse_mode(Input.MOUSE_MODE_VISIBLE) == Input.MOUSE_MODE_HIDDEN, "a shown pointer is hidden")
	_check(_main.next_mouse_mode(Input.MOUSE_MODE_HIDDEN) == Input.MOUSE_MODE_CAPTURED, "and the camera has the mouse back in play")
	_check(_main.next_mouse_mode(Input.MOUSE_MODE_CAPTURED) == Input.MOUSE_MODE_CAPTURED, "a captured one is left")
	await _pads()
	await _join()
	_check(_main.coop.second != null and _main.hud.join_text() == "", "the question goes when P2 joins")
	await _leave()
	_check(_main.hud.join_text() == "Elia continues: press Options", "and comes back when they leave: %s" % _main.hud.join_text())
	_finished += 1


func _check_halves() -> void:
	await _start(["--half-scale=1,0.6", "--half-shadows=off"])
	var sun := _sun()
	_check(_scale(0) == 1.0 and sun[0], "alone, the screen is drawn in full, with shadows")
	await _pads()
	await _join()
	_check(_scale(0) == 1.0 and is_equal_approx(_scale(1), 0.6), "split, each half has its own scale: %.2f %.2f" % [_scale(0), _scale(1)])
	_check(not _main.day_night.sun.shadow_enabled, "--half-shadows=off turns the sun's shadows off")
	await _leave()
	_check(_scale(1) == 1.0 and _sun() == sun, "and both come back when the split closes")

	await _start(["--half-scale=0.75", "--half-shadows=low"])
	sun = _sun()
	_check(_scale(0) == 1.0, "one value leaves a lone player's screen alone too")
	await _pads()
	await _join()
	_check(is_equal_approx(_scale(0), 0.75) and is_equal_approx(_scale(1), 0.75), "one value is for both halves")
	var low := _sun()
	_check(low[0] and low[1] == DirectionalLight3D.SHADOW_ORTHOGONAL and low[2] < sun[2], "low is one nearer shadow split: %s" % [low])
	await _leave()
	_check(_scale(0) == 1.0 and _sun() == sun, "and it is undone")
	_finished += 1


## Each of these warns, which is not an error.
func _check_bad_values() -> void:
	await _start(["--half-scale=big", "--half-shadows=none"])
	_check(_main.couch.scales == [1.0, 1.0] and _main.couch.shadows == "", "nonsense is ignored")
	await _start(["--half-scale=0.1,3"])
	_check(_main.couch.scales == [0.5, 1.0], "a scale is held between a half and one: %s" % [_main.couch.scales])
	_finished += 1
