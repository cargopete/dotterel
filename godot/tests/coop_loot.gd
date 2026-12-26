extends SceneTree
## Loot with two on the couch (#55), with synthetic pads: 0 is P1's, 1 is P2's. P2's pickup and where
## it is told, a full pack, both pressing on one frame, and older saves with a bag on the ground.
##   godot --headless --fixed-fps 60 -s res://tests/coop_loot.gd

## A script error ends only its coroutine, so count the sections that got to the end.
const SECTIONS := 4
const DIR := "user://coop-loot-test"
const SAVE := DIR + "/camp.ron"
const BODY := Vector3(4, 0, 4)
const BY_BODY := Vector3(4, 0.05, 5.2)
const AWAY := Vector3(4, 0.05, 11)
const PRESS := JOY_BUTTON_Y
## A bag as a build from before loot tables wrote one: no coin field.
const OLD_BAG := "loot: {900: (position: (4.0, 0.05, 4.0), contents: (items: {Ration: 2}))},"

var _failures := 0
var _finished := 0
var _frame := 0
var _main: Node3D
var _sim: SimWorld
var _p1: Player
var _p2: Player
var _sounds: Array[String] = []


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


func _event(device: int, down: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = PRESS
	ev.pressed = down
	Input.parse_input_event(ev)


## Each of `devices` presses interact, all in the same frame.
func _press(devices: Array) -> void:
	for down: bool in [true, false]:
		for device: int in devices:
			_event(device, down)
		await process_frame
		await process_frame
	await _frames(3)


func _clear() -> void:
	if DirAccess.dir_exists_absolute(DIR):
		for f in DirAccess.get_files_at(DIR):
			DirAccess.remove_absolute(DIR + "/" + f)


func _start(join := true) -> void:
	if _main != null:
		_main.free()
	_main = load("res://main.tscn").instantiate()
	_main.save_path = SAVE
	root.add_child(_main)
	await _frames(60)
	_sim = _main.sim
	_p1 = _main.player
	_main.sound.played.connect(func(sound): _sounds.append(sound))
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)
	if join:
		await _join()


func _join() -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = 1
	ev.button_index = JOY_BUTTON_START
	for down: bool in [true, false]:
		ev.pressed = down
		Input.parse_input_event(ev.duplicate())
		await process_frame
		await process_frame
	await _frames(40)
	_p2 = _main.coop.second


func _stand(who: Player, at: Vector3) -> void:
	who.global_position = at
	who.velocity = Vector3.ZERO
	await _frames(10)


func _kill() -> int:
	var b: Bandit = _main.spawn_bandit(_main._on_ground(BODY), false)
	b.set_physics_process(false)
	await _frames(5)
	b.on_struck(_sim.apply_hit(b.actor_id, 999.0, 0.0))
	await _frames(5)
	return _sim.bag_ids()[-1]


func _count(who: Player, item: String) -> int:
	var n := 0
	for from_pack: bool in [false, true]:
		for row: Dictionary in _sim.stacks_for(who.actor_id, from_pack):
			if row["name"] == item:
				n += row["count"]
	return n


func _told(who: Player) -> String:
	return _main.hud.message_text() if who == _p1 else _main.coop.message_text()


func _hush() -> void:
	_main.hud.flash("")
	_main.coop.flash("")
	_sounds.clear()


func _fill(who: Player, from: int) -> void:
	var pickup := from
	while _sim.pick_up_for(who.actor_id, pickup, "herbs"):
		pickup += 1
	while _sim.pick_up_for(who.actor_id, pickup, "berries"):
		pickup += 1


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_clear()
	await _check_second_pad()
	await _check_full_pack()
	await _check_same_frame()
	await _check_old_saves()
	_clear()
	DirAccess.remove_absolute(DIR)
	_check(_finished == SECTIONS, "all %d sections ran: %d" % [SECTIONS, _finished])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _check_second_pad() -> void:
	await _start()
	await _stand(_p1, AWAY)
	await _stand(_p2, AWAY + Vector3(2, 0, 0))
	await _kill()
	await _stand(_p2, BY_BODY)
	_check(_main.prompt(_p2).ends_with("loot the bag") and not _main.prompt(_p2).begins_with("E "), "P2's half offers the bag on a pad button: %s" % _main.prompt(_p2))
	_check(not _main.prompt(_p1).contains("loot"), "P1's does not: '%s'" % _main.prompt(_p1))
	var p1_rations := _count(_p1, "ration")
	var rations := _count(_p2, "ration")
	var coin := _sim.coin()
	_hush()
	await _press([1])
	_check(_sim.bag_ids().is_empty() and _count(_p2, "ration") == rations + 2 and _count(_p1, "ration") == p1_rations, "P2's pad loots into P2's load")
	_check(_told(_p2).begins_with("Looted: ") and _told(_p2).contains("%d coin" % (_sim.coin() - coin)), "told in P2's half: %s" % _told(_p2))
	_check(_told(_p1) == "", "and not in P1's: '%s'" % _told(_p1))
	_check(_sounds.count("loot") == 1, "one loot sound: %s" % [_sounds])
	_finished += 1


func _check_full_pack() -> void:
	await _stand(_p2, AWAY)
	var bag := await _kill()
	_fill(_p2, 3000)
	await _stand(_p2, BY_BODY)
	var rations := _count(_p2, "ration")
	var coin := _sim.coin()
	_hush()
	await _press([1])
	_check(_count(_p2, "ration") == rations and _sim.coin() > coin and _sim.bag_ids().has(bag), "a full P2 takes the coin and leaves the items")
	_check(_told(_p2).begins_with("Looted: ") and _told(_p2).ends_with("coin. No room for the rest."), "and is told: %s" % _told(_p2))
	_hush()
	await _press([1])
	_check(_sim.bag_ids().has(bag) and _told(_p2) == "No room for any of it." and _sounds.count("loot") == 0, "then nothing, with no sound: %s" % _told(_p2))
	await _stand(_p1, BY_BODY + Vector3(0.6, 0, 0))
	rations = _count(_p1, "ration")
	_hush()
	await _press([0])
	_check(_sim.bag_ids().is_empty() and _count(_p1, "ration") == rations + 2 and _told(_p1).begins_with("Looted: "), "P1 takes what was left: %s" % _told(_p1))
	_finished += 1


func _check_same_frame() -> void:
	# Both orders of the two events, since neither player may get a second copy.
	for order: Array in [[0, 1], [1, 0]]:
		await _start()
		await _stand(_p1, AWAY)
		await _stand(_p2, AWAY + Vector3(2, 0, 0))
		var bag := await _kill()
		await _stand(_p1, BY_BODY)
		await _stand(_p2, BY_BODY + Vector3(0.6, 0, 0))
		var before := _count(_p1, "ration") + _count(_p2, "ration")
		var coin := _sim.coin()
		var in_bag := _sim.bag_coin(bag)
		var frames: Array[int] = []
		var seen := func(sound): if sound == "loot": frames.append(Engine.get_process_frames())
		_main.sound.played.connect(seen)
		_hush()
		await _press(order)
		_check(_count(_p1, "ration") + _count(_p2, "ration") == before + 2 and _sim.coin() == coin + in_bag and _sim.bag_ids().is_empty(), "pads %s on one frame: the bag is taken once" % [order])
		_check(frames.size() == 1 and _sounds.count("loot") == 1 and [_told(_p1), _told(_p2)].filter(func(t: String): return t.begins_with("Looted: ")).size() == 1, "one of them is told: '%s' / '%s'" % [_told(_p1), _told(_p2)])

	# A bag each, on the same frame: both are served.
	await _stand(_p1, AWAY)
	await _stand(_p2, AWAY + Vector3(2, 0, 0))
	await _kill()
	_sim.set_position(_p2.actor_id, BY_BODY + Vector3(20, 0, 0))
	await _stand(_p2, BY_BODY + Vector3(20, 0, 0))
	_check(_sim.drop_item_for(_p2.actor_id, false, "water", 1), "a second bag, far off")
	await _stand(_p1, BY_BODY)
	_hush()
	await _press([0, 1])
	_check(_sim.bag_ids().is_empty() and _told(_p1).begins_with("Looted: ") and _told(_p2) == "Looted: 1 water.", "each gets their own: '%s' / '%s'" % [_told(_p1), _told(_p2)])
	_finished += 1


## A save as an older build left it: `name` from the fixtures, with a bag on the ground.
func _write_old(fixture: String) -> void:
	var from := ProjectSettings.globalize_path("res://").path_join("../rust/sim/fixtures/saves/" + fixture)
	var text := FileAccess.get_file_as_string(from).replace("loot: {},", OLD_BAG)
	_clear()
	var file := FileAccess.open(SAVE, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _check_old_saves() -> void:
	# V1 had nowhere to keep a bag: it loads, and a death after that leaves one that survives saving.
	for fixture: String in ["v1-0ca6270.ron", "main-f5fdd79.ron", "coop-v3.ron"]:
		var version := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../rust/sim/fixtures/saves/" + fixture)).left(2)
		await _start(false)
		_write_old(fixture)
		_check(_main.load_game(SAVE), "%s loads" % version)
		await _frames(10)
		var bag := 900
		if version == "V1":
			_check(_sim.bag_ids().is_empty(), "V1 holds no bag")
			bag = await _kill()
			_check(_main.save_game(SAVE) and _main.load_game(SAVE), "a bag saves and loads after it")
			await _frames(10)
		await _join()
		_check(_sim.bag_ids().has(bag) and _main._bag_nodes.has(bag) and _main._bag_nodes[bag] is LootPouch, "%s: the bag is drawn as a pouch" % version)
		var at := _sim.bag_position(bag)
		await _stand(_p1, at + Vector3(0, 0, 8))
		await _stand(_p2, at + Vector3(0, 0.05, 1.2))
		var rations := _count(_p2, "ration")
		_hush()
		await _press([1])
		_check(not _sim.bag_ids().has(bag) and _count(_p2, "ration") == rations + 2 and _told(_p2).contains("2 ration"), "%s: P2 loots it: %s" % [version, _told(_p2)])
	_finished += 1
