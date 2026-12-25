extends SceneTree
## Two solo rules hold for the second player too: a blow that lands shuts their backpack and hands
## back their controls, and pickups close to them are named. Synthetic pads: 0 is P1's, 1 is P2's.
##   godot --headless --fixed-fps 60 -s res://tests/faults/test_p2_hit_and_names.gd

const OPEN := Vector3(0, 0.05, 6)
const APART := Vector3(9, 0.05, 6)

var _failures := 0
var _frame := 0
var _done := false
var _main: Node3D


func _initialize() -> void:
	_run.call_deferred()


## A script error must not leave the run hanging.
func _process(_delta: float) -> bool:
	_frame += 1
	if _frame > 3000 and not _done:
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


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	_main.save_path = "user://p2-hit-and-names/camp.ron"
	root.add_child(_main)
	await _frames(60)
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)
	_main.player.global_position = OPEN
	await _frames(30)
	await _tap(1, JOY_BUTTON_START)
	await _frames(40)
	var p2: Player = _main.coop.second
	p2.global_position = APART
	await _frames(20)

	await _tap(1, JOY_BUTTON_DPAD_UP)
	await _frames(5)
	_check(_main.coop.inventory_panel.visible and not p2.controls_enabled, "P2 has their backpack open")
	p2.receive_hit(1.0, 1.0)
	await _frames(5)
	_check(not _main.coop.inventory_panel.visible, "a blow that lands shuts it")
	_check(p2.controls_enabled, "and gives P2 the controls back")
	_main.coop.inventory_panel.close()
	await _frames(120)

	# The Options menu is the shared pause menu: it stops the world, so no blow arrives under it.
	await _tap(1, JOY_BUTTON_START)
	await _frames(5)
	_check(_main.pause_menu.visible and paused, "P2 has the menu open and the world stops")
	await _tap(1, JOY_BUTTON_B)
	await _frames(5)
	_check(not _main.pause_menu.visible and not paused and p2.controls_enabled, "Circle shuts it and P2 has the controls")

	# Cold and hunger kill without a blow, so no hit shuts anything first.
	await _tap(1, JOY_BUTTON_DPAD_UP)
	await _frames(5)
	_check(_main.coop.inventory_panel.visible, "P2 has their backpack open again")
	_main.sim.apply_hit(p2.actor_id, 10000.0, 0.0)
	await _frames(10)
	_check(not _main.sim.is_alive(p2.actor_id), "P2 dies without a blow")
	_check(not _main.coop.inventory_panel.visible, "and their backpack is shut, so nothing can be used or thrown from it")
	# Down beside a standing P1; nobody comes, and the time runs out.
	_main.sim.bleed(60.0)
	await _frames(150)
	_check(_main.sim.is_alive(p2.actor_id) and p2.controls_enabled, "they wake with the controls")
	p2.global_position = APART
	await _frames(20)

	var node: Node3D = _main.pickups[0]
	node.global_position = APART + Vector3(0.6, 0.1, 0)
	await _frames(5)
	var tag: Label3D = node.get_node("Tag")
	_check(_main.player.global_position.distance_to(node.global_position) > _main.TAG_RANGE, "P1 is too far to name it")
	_check(tag.visible, "what lies close to P2 is named")
	await _tap(0, JOY_BUTTON_DPAD_UP)
	await _frames(5)
	_check(_main.inventory_panel.visible and tag.visible, "also while P1 has their backpack open")
	await _tap(0, JOY_BUTTON_B)
	await _tap(1, JOY_BUTTON_DPAD_UP)
	await _frames(5)
	_check(not tag.visible, "and not while nobody near it is free to take it")
	await _tap(1, JOY_BUTTON_B)

	_done = true
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
