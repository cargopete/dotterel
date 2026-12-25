extends SceneTree
## What the solo fixes do for one player, they do for the second. Synthetic pads: 0 is P1's, 1 is P2's.
##   godot --headless --fixed-fps 60 -s res://tests/coop_solo_fixes.gd

## A script error ends only its coroutine, so count the sections that got to the end.
const SECTIONS := 4
const DIR := "user://coop-solo-test"
const SAVE := DIR + "/camp.ron"
const OPEN := Vector3(0, 0.05, 6)
const APART := Vector3(6, 0.05, 6)

var _failures := 0
var _finished := 0
var _frame := 0
var _main: Node3D
var _sim: SimWorld


func _initialize() -> void:
	_run.call_deferred()


## A script error must not leave the run hanging.
func _process(_delta: float) -> bool:
	_frame += 1
	if _frame > 9000:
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


func _button(device: int, index: JoyButton, down: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = index
	ev.pressed = down
	Input.parse_input_event(ev)
	await process_frame
	await process_frame


func _tap(device: int, index: JoyButton) -> void:
	await _button(device, index, true)
	await _button(device, index, false)


func _stick(device: int, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = device
	ev.axis = JOY_AXIS_LEFT_X
	ev.axis_value = value
	Input.parse_input_event(ev)
	await process_frame


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _clear() -> void:
	if DirAccess.dir_exists_absolute(DIR):
		for f in DirAccess.get_files_at(DIR):
			DirAccess.remove_absolute(DIR + "/" + f)


func _start() -> void:
	if _main != null:
		_main.free()
	_main = load("res://main.tscn").instantiate()
	_main.save_path = SAVE
	root.add_child(_main)
	await _frames(60)
	_sim = _main.sim
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)
	_main.player.global_position = OPEN
	await _frames(30)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_clear()
	await _start()
	await _tap(1, JOY_BUTTON_START)
	await _frames(40)
	await _check_prompt_and_e()
	await _check_fire()
	await _check_set_down()
	await _check_fallen()
	_clear()
	DirAccess.remove_absolute(DIR)
	_check(_finished == SECTIONS, "all %d sections ran: %d" % [SECTIONS, _finished])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _place(p1_at: Vector3, p2_at: Vector3) -> void:
	_main.player.global_position = p1_at
	_main.coop.second.global_position = p2_at
	await _frames(20)


func _check_prompt_and_e() -> void:
	var p2: Player = _main.coop.second
	# A berry lying away from everything, out of P1's reach.
	var item := -1
	for i in _main.pickups.size():
		if _main.pickups[i].get_meta("item") == "berries":
			item = i
			break
	var node: Node3D = _main.pickups[item]
	node.global_position = APART + Vector3(0.6, 0.1, 0)
	await _place(OPEN, APART)
	var line: String = _main.coop.hud._prompt.text
	_check(_main.coop.hud._prompt.visible and line.ends_with("pick up berries"), "P2's half says what E would do: %s" % line)
	_check(not _main.prompt().contains("berries"), "and P1's does not: %s" % _main.prompt())
	var before: Array = _sim.stacks_for(p2.actor_id, false)
	await _tap(1, JOY_BUTTON_Y)
	await _frames(5)
	_check(not node.visible and _sim.stacks_for(p2.actor_id, false) != before, "Triangle does that, into P2's pockets")
	_finished += 1


func _check_fire() -> void:
	var p2: Player = _main.coop.second
	_sim.build_fire_for(p2.actor_id)
	if _sim.fires().is_empty():
		_check(false, "P2 has wood for a fire")
		return
	var fire: Vector3 = _sim.fires()[-1]
	await _place(fire + Vector3(1.2, 0.05, 0), fire + Vector3(-1.2, 0.05, 0))
	_check(_main.prompt().ends_with("cook at the fire"), "P1 is offered the fire: %s" % _main.prompt())
	_check(_main.prompt(p2).ends_with("cook at the fire"), "and so is P2: %s" % _main.prompt(p2))
	_finished += 1


func _check_set_down() -> void:
	var p2: Player = _main.coop.second
	await _place(OPEN, APART)
	var bags: PackedInt64Array = PackedInt64Array(_sim.bag_ids())
	var row: Dictionary = _sim.stacks_for(p2.actor_id, false)[0]
	p2.global_position = APART + Vector3.UP * 4.0
	await physics_frame
	await physics_frame
	_check(not p2.is_on_floor(), "P2 is in the air")
	_main.coop.inventory_panel.refresh()
	_main.coop.inventory_panel._throw(false, row["name"])
	var made: Array = Array(_sim.bag_ids()).filter(func(id): return not bags.has(id))
	_check(made.size() == 1 and _sim.bag_position(made[0]).y < 0.5, "what they throw from there lies on the ground")
	await _frames(60)
	_finished += 1


func _check_fallen() -> void:
	var p2: Player = _main.coop.second
	await _place(OPEN, APART)
	p2.receive_hit(10000.0, 0.0)
	await _frames(20)
	var kit: Array = _sim.stacks_for(p2.actor_id, false)
	await _tap(1, JOY_BUTTON_DPAD_LEFT)
	_check(not _sim.is_alive(p2.actor_id) and _sim.stacks_for(p2.actor_id, false) == kit, "a fallen P2 eats nothing")
	_check(_main.prompt(p2) == "", "and is offered nothing")
	_check(_sim.is_alive(_main.player.actor_id) and _main.player.controls_enabled, "while P1 carries on")
	# Nobody comes to get them up, and the time runs out.
	_sim.bleed(60.0)
	await _frames(100)
	var fire: Vector3 = _sim.fires()[0]
	var from: float = _flat(p2.global_position, fire)
	_check(_sim.is_alive(p2.actor_id) and from > 0.7 and from < 2.6 and p2.is_on_floor(), "then wakes on open ground beside the fire: %.2f" % from)
	_finished += 1
