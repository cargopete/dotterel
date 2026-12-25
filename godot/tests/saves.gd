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


## P2's gear outlives a save, quitting and a load, and a solo save stays readable by older builds.
func _co_op() -> void:
	_clear()
	_main.save_game()
	_check(FileAccess.get_file_as_string(SAVE).begins_with("V2(("), "a solo save is still V2")

	var sim: SimWorld = _main.sim
	var p2: int = sim.add_player("Player 2")
	var at: Vector3 = _main.player.global_position + Vector3(3, 0, 0)
	sim.set_position(p2, at)
	_check(sim.pick_up_for(p2, 900, "berries") and sim.drop_item_for(p2, false, "ration", 1),
		"P2 gains berries and drops a ration")
	_check(sim.lay_bedroll_for(p2), "P2 lays a bedroll")
	var kit := [sim.stacks_for(p2, false), sim.stacks_for(p2, true), sim.bedroll_for(p2)]
	_main.save_game()
	_check(FileAccess.get_file_as_string(SAVE).begins_with("V3(("), "with P2 it is V3")

	await _start()
	sim = _main.sim
	_check(_main.load_game(), "a new game loads the co-op save")
	_check(sim.players() == PackedInt64Array([_main.player.actor_id]), "only P1 is in play")
	_main.save_game()
	_check(sim.add_player("Player 2") == p2, "P2 joins again as the same character")
	_check([sim.stacks_for(p2, false), sim.stacks_for(p2, true), sim.bedroll_for(p2)] == kit,
		"with their gear, after a solo save in between")
	_check(sim.position(p2).is_equal_approx(at), "where they were")
	_check(sim.is_taken(900), "and the pickup stays taken")


## A build from before #50 writes straight over camp.ron, so .bak can hold the only co-op game.
func _old_build_over_co_op() -> void:
	_clear()
	await _start()
	_main.save_game()
	var solo: String = FileAccess.get_file_as_string(SAVE)
	var p2: int = _main.sim.add_player("Player 2")
	_check(_main.sim.pick_up_for(p2, 900, "berries"), "P2 gains berries")
	var kit: Array = _main.sim.stacks_for(p2, false)
	await _tap(KEY_F5)
	await _tap(KEY_F5)
	var co_op: String = _saves().get("camp.ron.bak", "")
	_check(co_op.begins_with("V3(("), "two F5 presses leave a co-op backup")

	_write(solo)
	await _start()
	await _tap(KEY_F9)
	await _tap(KEY_F5)
	await _tap(KEY_F5)
	var files := _saves()
	_check(files.values().has(co_op), "the co-op backup outlives the solo saves %s" % [files.keys()])
	for i in 5:
		await _tap(KEY_F5)
	_check(_saves().keys() == files.keys(), "and more saves keep no more copies %s" % [_saves().keys()])

	# Back to the kept copy, as the README says to.
	var kept := ""
	for f: String in files:
		if f.begins_with("camp.ron.kept-") and files[f] == co_op:
			kept = files[f]
	_write(kept)
	await _start()
	await _tap(KEY_F9)
	_check(_main.sim.add_player("Player 2") == p2 and _main.sim.stacks_for(p2, false) == kit,
		"the kept game brings P2 back with their berries")


func _backup_without_a_save() -> void:
	_clear()
	await _start()
	await _tap(KEY_F5)
	await _tap(KEY_F5)
	var backup: String = _saves().get("camp.ron.bak", "")
	DirAccess.remove_absolute(SAVE)
	_main.player.global_position += Vector3(2, 0, 0)
	await _tap(KEY_F9)
	_check(_main.hud._message.text == "No save to load.", "without camp.ron there is nothing to load")
	await _tap(KEY_F5)
	_main.player.global_position += Vector3(2, 0, 0)
	await _tap(KEY_F5)
	var files := _saves()
	_check(backup != "" and files.values().has(backup),
		"a backup with no save beside it outlives two saves %s" % [files.keys()])
	for i in 5:
		_main.player.global_position += Vector3(1, 0, 0)
		await _tap(KEY_F5)
	_check(_saves().keys() == files.keys(), "and more saves keep no more copies %s" % [_saves().keys()])


func _start() -> void:
	if _main != null:
		_main.free()
	_main = load("res://main.tscn").instantiate()
	_main.save_path = SAVE
	root.add_child(_main)
	for i in 30:
		await physics_frame


func _run() -> void:
	# A script error stops this coroutine but not the tree.
	create_timer(100.0).timeout.connect(func():
		printerr("FAIL  saves test did not finish")
		quit(1))
	DirAccess.make_dir_recursive_absolute(DIR)
	_clear()
	await _start()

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

	await _co_op()
	await _old_build_over_co_op()
	await _backup_without_a_save()

	_clear()
	DirAccess.remove_absolute(DIR)
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
