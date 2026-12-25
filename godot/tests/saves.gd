extends SceneTree
## A save this build cannot read, or did not write, must outlive the next save.

## Never the player's own save: XDG_DATA_HOME does not move user:// on macOS.
const DIR := "user://saves-test"
const SAVE := DIR + "/camp.ron"
## A save cut off part way, as a crash during a write in place leaves it.
const CUT := "V2((\n    clock: (\n"

var _main: Node
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)


func _tap(code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await process_frame
		await process_frame


func _write(text: String) -> void:
	FileAccess.open(SAVE, FileAccess.WRITE).store_string(text)


## Every file beside the test's save, by name.
func _saves() -> Dictionary:
	var found := {}
	for f in DirAccess.get_files_at(DIR):
		found[f] = FileAccess.get_file_as_string(DIR.path_join(f))
	return found


func _clear() -> void:
	for f: String in _saves():
		DirAccess.remove_absolute(DIR.path_join(f))


func _run() -> void:
	# A script error stops this coroutine but not the tree.
	create_timer(100.0).timeout.connect(func():
		printerr("FAIL  saves test did not finish")
		quit(1))
	DirAccess.make_dir_recursive_absolute(DIR)
	_clear()
	_main = load("res://main.tscn").instantiate()
	_main.save_path = SAVE
	root.add_child(_main)
	for i in 30:
		await physics_frame

	await _tap(KEY_F9)
	_check(_main.hud._message.text == "No save to load.", "with no file it says so (%s)" % _main.hud._message.text)

	_write(CUT)
	await _tap(KEY_F9)
	var said: String = _main.hud._message.text
	_check(said.contains("cannot be read"), "an unreadable save is not called missing (%s)" % said)
	_check(said.contains("camp.ron.bak"), "and the backup is named")
	await _tap(KEY_F5)
	await _tap(KEY_F5)
	await _tap(KEY_F5)
	_check(_saves().values().has(CUT), "the unreadable save outlives three saves")
	_check(_main.load_game(), "the new save loads")

	# A save from a build with a field this one does not know loads, and would lose it.
	_clear()
	_main.save_game()
	var other: String = FileAccess.get_file_as_string(SAVE).replace("V2((", "V2((\n    from_another_build: 7,")
	_write(other)
	_check(_main.load_game(), "a save with an unknown field loads")
	_main.save_game()
	_main.save_game()
	_main.save_game()
	_check(_saves().values().has(other), "a save from another build outlives three saves")

	_clear()
	_main.save_game()
	var first: String = FileAccess.get_file_as_string(SAVE)
	_main.player.global_position += Vector3(2, 0, 0)
	_main.save_game()
	var files := _saves()
	_check(files.get("camp.ron.bak", "") == first, "the previous save is kept as a backup")
	_check(files.size() == 2, "a build's own saves leave only the save and its backup %s" % [files.keys()])

	_clear()
	DirAccess.remove_absolute(DIR)
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
