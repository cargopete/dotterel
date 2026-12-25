extends SceneTree
## Drop-in and drop-out of the second player, with synthetic pads: 0 is P1's, 1 is P2's.
##   godot --headless --fixed-fps 60 -s res://tests/coop_join.gd

## A script error ends only its coroutine, so count the sections that got to the end.
const SECTIONS := 12
const DIR := "user://coop-join-test"
const SAVE := DIR + "/camp.ron"
const OPEN := Vector3(0, 0.05, 6)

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
	await _check_join()
	await _check_actions()
	await _check_bandit()
	await _check_villager()
	await _check_leave()
	await _check_disconnect()
	await _check_defeat()
	await _check_load()
	await _check_first_join_with_cross()
	await _check_making_room()
	await _check_defeat_beside_bandits()
	await _check_bags_and_packs()
	_clear()
	DirAccess.remove_absolute(DIR)
	_check(_finished == SECTIONS, "all %d sections ran: %d" % [SECTIONS, _finished])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _check_join() -> void:
	_check(_main.players == [_main.player] and _sim.players().size() == 1 and not _main.split_screen.is_split(), "one player to start")
	await _tap(1, JOY_BUTTON_X)
	_check(_main.hud._message.text == "Press Options to join" and _main.coop.second == null, "another button asks for Options: %s" % _main.hud._message.text)
	var p1_at: Vector3 = _main.player.global_position
	await _tap(1, JOY_BUTTON_START)
	await _frames(40)
	var p2: Player = _main.coop.second
	_check(p2 != null and _main.players.size() == 2 and _sim.players().size() == 2, "Options joins")
	_check(_main.split_screen.is_split() and _main.split_screen.view(1).visible, "and splits the screen")
	_check(p2.input.device == 1 and _main.player.input.device == 0, "on their own pad: %d" % p2.input.device)
	_check(not _main.pause_menu.visible and not paused, "the press that joins does not pause")
	_check(absf(_flat(p2.global_position, p1_at) - 1.5) < 0.2 and p2.is_on_floor(), "1.5 m beside P1 on the ground: %.2f" % _flat(p2.global_position, p1_at))
	_check(_flat(_main.player.global_position, p1_at) < 0.05, "without moving P1")
	var kit: Array = _sim.stacks_for(p2.actor_id, false)
	_check(not kit.is_empty() and kit.map(func(s): return s["name"]) == _sim.stacks(false).map(func(s): return s["name"]), "with a starting kit")
	_check(p2.look_model.ends_with("Rogue_Hooded.glb") and _main.player.look_model.ends_with("Knight.glb"), "P2 is the rogue, P1 the knight")
	_check(p2._anim.body_meshes[0].material_override.albedo_color == Coop.TINT, "tinted")
	_check(p2.get_node("Chevron").visible and _main.player.get_node("Chevron").visible, "both wear a chevron")
	# No ground beside P1 to stand on: P2 goes on P1's own spot.
	_main.player.global_position = OPEN + Vector3.UP * 30.0
	_check(_main.coop.spawn_spot() == _main.player.global_position, "with nowhere beside, on P1's spot")
	_main.player.global_position = OPEN
	await _frames(30)
	_finished += 1


func _check_actions() -> void:
	var p2: Player = _main.coop.second
	var from := p2.global_position
	var p1_from: Vector3 = _main.player.global_position
	await _stick(1, 1.0)
	await _frames(30)
	await _stick(1, 0.0)
	_check(_flat(p2.global_position, from) > 0.5 and _flat(_main.player.global_position, p1_from) < 0.05, "P2's stick moves P2 alone")
	p2.global_position = OPEN + Vector3(4, 0, 0)
	await _frames(20)
	await _button(1, JOY_BUTTON_RIGHT_SHOULDER, true)
	await _tap(1, JOY_BUTTON_X)
	await _button(1, JOY_BUTTON_RIGHT_SHOULDER, false)
	_check(_sim.fires().size() == 1 and _flat(_sim.fires()[0], p2.global_position) < 0.3, "P2 builds a fire where they stand")
	await _check_fire_fallback()
	await _check_heard()
	await _frames(20)
	await _tap(1, JOY_BUTTON_DPAD_UP)
	_check(_main.coop.inventory_panel.visible and not _main.inventory_panel.visible, "P2's D-pad up opens their own inventory, not P1's")
	await _tap(1, JOY_BUTTON_B)
	var food: String = _sim.best_food_for(p2.actor_id)
	var p1_stacks: Array = _sim.stacks(false) + _sim.stacks(true)
	await _tap(1, JOY_BUTTON_DPAD_LEFT)
	_check(food != "" and _main.coop.message_text().contains(food) and _sim.stacks(false) + _sim.stacks(true) == p1_stacks, "P2 eats their own food: %s" % _main.coop.message_text())
	_main.save_game()
	_check(_sim.position(p2.actor_id).is_equal_approx(p2.global_position), "a save keeps where P2 stands")
	_finished += 1


## What P2 does sounds like what P1 does.
func _check_heard() -> void:
	var p2: Player = _main.coop.second
	var played: Array[String] = []
	var note := func(n: String): played.append(n)
	await _frames(40)
	# A roamer stopped mid stride would go on making footsteps of his own.
	for roamer: Bandit in _main.bandits:
		roamer.velocity = Vector3.ZERO
	_main.sound.played.connect(note)
	await _tap(1, JOY_BUTTON_X)
	await _frames(60)
	await _tap(1, JOY_BUTTON_B)
	await _frames(40)
	_check(played.has("swing") and played.has("dodge"), "P2's swing and dodge are heard: %s" % [played])
	played.clear()
	await _stick(1, 1.0)
	await _frames(60)
	await _stick(1, 0.0)
	_check(played.has("step"), "and P2's footsteps: %s" % [played])
	played.clear()
	p2.receive_hit(1.0, 0.0)
	_check(played.has("hurt"), "and P2 being hit: %s" % [played])
	_check(_main.sound.player == _main.player, "the wind still follows P1")
	_main.sound.played.disconnect(note)


## Walls all round `at`, close enough that nowhere 1.5 m from it can be reached.
func _box_in(at: Vector3, radius := 1.0) -> Array[StaticBody3D]:
	var walls: Array[StaticBody3D] = []
	for i in 8:
		var wall := StaticBody3D.new()
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.2, 3.0, 0.2)
		col.shape = box
		wall.add_child(col)
		var angle := TAU * i / 8.0
		wall.position = at + Vector3(sin(angle), 0, cos(angle)) * radius + Vector3.UP
		wall.rotation.y = angle
		_main.add_child(wall)
		walls.append(wall)
	await physics_frame
	await physics_frame
	return walls


## Boxed in on all sides, P2 is put by the campfire instead.
func _check_fire_fallback() -> void:
	var walls := await _box_in(_main.player.global_position)
	var spot: Vector3 = _main.coop.spawn_spot()
	var fire: Vector3 = _sim.fires()[-1]
	_check(absf(_flat(spot, fire) - 1.5) < 0.2, "boxed in, P2 is put 1.5 m from the fire: %.2f" % _flat(spot, fire))
	for wall in walls:
		wall.queue_free()


func _check_bandit() -> void:
	var p2: Player = _main.coop.second
	var b: Bandit = _main.bandits[0]
	_check(b.target == _main.player, "he starts on P1")
	_main.player.global_position = OPEN
	p2.global_position = OPEN + Vector3(12, 0, 0)
	b.global_position = OPEN + Vector3(10, 0, 0)
	b.process_mode = Node.PROCESS_MODE_INHERIT
	b._retarget_t = 0.0
	b._choose_target(0.0)
	_check(b.target == p2, "and goes for the nearer P2")
	b.global_position = OPEN + Vector3(2, 0, 0)
	b._choose_target(0.5)
	_check(b.target == p2, "not looking again before a second is up")
	b._choose_target(0.6)
	_check(b.target == _main.player, "then for P1")
	p2.safe = true
	b.global_position = p2.global_position
	b._choose_target(2.0)
	_check(b.target == _main.player, "never for one who is out of reach")
	p2.safe = false
	b.process_mode = Node.PROCESS_MODE_DISABLED
	b.reset_to_home()
	_finished += 1


func _check_villager() -> void:
	var p2: Player = _main.coop.second
	var v: Villager = _main.villagers[0]
	p2.global_position = v.global_position + Vector3(0, 0.05, 1.2)
	await _frames(10)
	await _tap(1, JOY_BUTTON_Y)
	var to := p2.global_position - v.global_position
	_check(_main.coop.dialogue_panel.visible and not _main.dialogue_panel.visible and absf(angle_difference(v.rotation.y, atan2(to.x, to.z))) < 0.1, "a villager turns to P2 when P2 talks")
	_check(not p2.controls_enabled and _main.player.controls_enabled, "which holds P2 and not P1")
	await _tap(0, JOY_BUTTON_B)
	_check(_main.coop.dialogue_panel.visible, "P1's pad does not close it")
	await _tap(1, JOY_BUTTON_B)
	_check(not _main.coop.dialogue_panel.visible and p2.controls_enabled, "P2's does")
	_finished += 1


func _check_leave() -> void:
	var p2: Player = _main.coop.second
	var actor := p2.actor_id
	p2.global_position = OPEN + Vector3(3, 0, 0)
	await _frames(20)
	var kit: Array = _sim.stacks_for(actor, false) + _sim.stacks_for(actor, true)
	await _tap(1, JOY_BUTTON_START)
	_check(_main.pause_menu.visible and paused, "Options opens the shared pause and the world stops")
	await _tap(1, JOY_BUTTON_B)
	_check(not _main.pause_menu.visible and not paused and p2.controls_enabled, "Circle goes back")
	await _leave_by_menu()
	await _frames(40)
	_check(_main.coop.second == null and _main.players == [_main.player] and _sim.players().size() == 1, "Leave co-op takes P2 out")
	_check(not is_instance_valid(p2) and not _main.split_screen.is_split() and not _main.split_screen.view(1).visible, "and the screen is whole again")
	_check(_sim.waiting_player() == actor, "their character is kept")
	await _tap(1, JOY_BUTTON_X)
	_check(_main.hud._message.text == "Elia continues: press Options", "and offered back: %s" % _main.hud._message.text)
	await _tap(1, JOY_BUTTON_A)
	await _frames(40)
	_check(_main.coop.second != null and _main.coop.second.actor_id == actor, "Cross brings the same one back")
	_check(_sim.stacks_for(actor, false) + _sim.stacks_for(actor, true) == kit, "with the same kit")
	_finished += 1


## P2 opens the shared menu and picks Leave co-op with their pad.
func _leave_by_menu() -> void:
	await _tap(1, JOY_BUTTON_START)
	var menu: PauseMenu = _main.pause_menu
	for i in 8:
		if menu.focus.current == menu.button("leave"):
			break
		await _tap(1, JOY_BUTTON_DPAD_DOWN)
	await _tap(1, JOY_BUTTON_A)


func _check_disconnect() -> void:
	var p2: Player = _main.coop.second
	_check(_main.coop.disconnect_timeout == 60.0, "a lost controller is waited for 60 s")
	_main.coop.disconnect_timeout = 2.0
	var at := p2.global_position
	Input.joy_connection_changed.emit(1, false)
	await _frames(20)
	_check(_main.coop.notice_text() == "Reconnect controller 2" and _main.hud._notice.text == "", "P2's half asks for it: %s" % _main.coop.notice_text())
	_check(_flat(p2.global_position, at) < 0.05 and p2.receive_hit(50.0, 50.0) == "" and not _main.coop.targets().has(p2), "P2 stands still and safe")
	Input.joy_connection_changed.emit(1, true)
	await _frames(5)
	_check(p2.controls_enabled and not p2.safe and _sim.players().size() == 2 and _main.coop.notice_text() == "", "the pad's return carries on")
	Input.joy_connection_changed.emit(1, false)
	await _frames(100)
	_check(_main.coop.second != null, "still there just before the time is up")
	await _frames(60)
	_check(_main.coop.second == null and _sim.players().size() == 1 and _sim.waiting_player() != 0, "and leaves cleanly after it")
	_main.coop.disconnect_timeout = 60.0
	Input.joy_connection_changed.emit(1, true)
	await _tap(1, JOY_BUTTON_START)
	await _frames(40)
	_check(_main.coop.second != null, "and can join again")
	await _check_loads_between()
	_finished += 1


## F9 with the controller out, and after leaving.
func _check_loads_between() -> void:
	var p2: Player = _main.coop.second
	var actor := p2.actor_id
	p2.global_position = OPEN + Vector3(3, 0, 0)
	await _frames(20)
	_main.save_game()
	Input.joy_connection_changed.emit(1, false)
	await _frames(10)
	_main.load_game()
	await _frames(10)
	_check(p2.safe and not p2.controls_enabled and _sim.players().size() == 1 and _sim.waiting_player() == actor, "F9 with the controller out leaves P2 still waited for")
	Input.joy_connection_changed.emit(1, true)
	await _frames(10)
	_check(p2.controls_enabled and not p2.safe and _sim.players().size() == 2, "and the pad's return carries on")
	await _leave_by_menu()
	await _frames(40)
	_main.load_game()
	await _frames(10)
	_check(_main.coop.second == null and _sim.players().size() == 1 and _sim.waiting_player() == actor, "F9 after leaving does not bring P2 back unasked")
	await _tap(1, JOY_BUTTON_START)
	await _frames(40)
	_check(_main.coop.second != null and _main.coop.second.actor_id == actor, "Options does")


## Long enough for a fallen player to watch themselves fall and wake, at 60 frames a second.
const FALL_FRAMES := 100


func _check_defeat() -> void:
	var p2: Player = _main.coop.second
	p2.global_position = OPEN + Vector3(3, 0, 0)
	await _frames(10)
	var hour := _sim.hour_of_day()
	p2.receive_hit(10000.0, 0.0)
	await _frames(30)
	_check(not _sim.is_alive(p2.actor_id), "P2 watches themselves fall first")
	# Down beside a standing P1; nobody comes, and the time runs out.
	_sim.bleed(60.0)
	await _frames(FALL_FRAMES)
	_check(_sim.is_alive(p2.actor_id) and _sim.hour_of_day() - hour < 0.5, "P2 comes to, with no hours lost while P1 stands")
	_check(_main.coop.message_text().begins_with("You come to. "), "and is told so: %s" % _main.coop.message_text())
	_main.player.receive_hit(10000.0, 0.0)
	await _frames(2)
	_sim.bleed(60.0)
	await _frames(FALL_FRAMES)
	_check(_sim.is_alive(_main.player.actor_id) and _main.hud._message.text.begins_with("You come to. "), "the same for P1: %s" % _main.hud._message.text)
	await _check_waking_onto_partner()
	_finished += 1


## Waking by the fire where the other one stands, neither is left on the other's head.
func _check_waking_onto_partner() -> void:
	var p1: Player = _main.player
	var p2: Player = _main.coop.second
	if _sim.fires().is_empty():
		_sim.build_fire_for(p1.actor_id)
	var fire: Vector3 = _sim.fires()[0]
	for pair: Array in [[p1, p2, 1.5], [p2, p1, -1.5]]:
		var fallen: Player = pair[0]
		var there: Player = pair[1]
		var wake := fire + Vector3(pair[2], 0.05, 0)
		fallen.global_position = OPEN + Vector3(8, 0, 0)
		await _frames(10)
		there.global_position = wake
		await _frames(10)
		_check(there.global_position.y < 0.3, "%s waits by the fire" % there.name)
		fallen.receive_hit(10000.0, 0.0)
		await _frames(2)
		_sim.bleed(60.0)
		await _frames(FALL_FRAMES + 30)
		_check(fallen.global_position.y < 0.3 and there.global_position.y < 0.3, "%s wakes where %s stands, both on the ground: %.2f %.2f" % [fallen.name, there.name, fallen.global_position.y, there.global_position.y])
		there.global_position = OPEN
		await _frames(10)
		_check(not p1.get_collision_exceptions().has(p2), "and solid to each other once apart")


func _check_load() -> void:
	var p2: Player = _main.coop.second
	var actor := p2.actor_id
	_main.player.global_position = OPEN
	p2.global_position = OPEN + Vector3(3, 0, 0)
	await _frames(20)
	var at := p2.global_position
	var kit: Array = _sim.stacks_for(actor, false) + _sim.stacks_for(actor, true)
	_main.save_game()
	p2.global_position = OPEN + Vector3(-3, 0, 0)
	await _frames(10)
	_check(_main.load_game(), "F9 during co-op loads")
	await _frames(20)
	_check(_main.coop.second == p2 and _sim.players().size() == 2 and _flat(p2.global_position, at) < 0.1, "P2 is back where they were saved")
	_check(_sim.stacks_for(p2.actor_id, false) + _sim.stacks_for(p2.actor_id, true) == kit, "with their kit")

	# Saved dead: the defeat is not dodged by loading.
	_sim.apply_hit(p2.actor_id, 10000.0, 0.0)
	_main.save_game()
	await _start()
	_check(_main.load_game() and _main.coop.second == null and _sim.players().size() == 1, "a new game starts with one player")
	_check(_main.coop.loaded_text().contains("Elia continues"), "and says Elia continues: %s" % _main.coop.loaded_text())
	var waiting: int = _sim.waiting_player()
	_check(not _sim.is_alive(waiting), "who was saved dead")
	_main.player.global_position = OPEN
	await _frames(30)
	await _tap(1, JOY_BUTTON_START)
	await _frames(20)
	p2 = _main.coop.second
	_check(p2 != null and p2.actor_id == waiting and _sim.is_alive(waiting), "joins, and comes to")
	_check(_sim.stacks_for(waiting, false).is_empty() and _sim.dropped_pack_for(waiting).size() == 1, "robbed, the pack where they fell")
	await _check_load_boxed_in()
	await _check_waking_above_partner()
	_finished += 1


## F9 to a save from before P2, with nowhere beside P1: P2 lands on P1's spot and must not be
## left standing on P1's head.
func _check_load_boxed_in() -> void:
	await _start()
	_main.player.global_position = OPEN
	await _frames(20)
	_main.save_game()
	await _tap(1, JOY_BUTTON_START)
	await _frames(40)
	var p1: Player = _main.player
	var p2: Player = _main.coop.second
	# Room for P1 to take a step, or the load would move them out, and none for P2 beside them.
	var walls := await _box_in(OPEN, 1.45)
	_main.load_game()
	await _frames(40)
	_check(p2.global_position.y < 0.3 and _flat(p1.global_position, OPEN) < 0.1, "loaded boxed in, P2 shares P1's spot on the ground: %.2f" % p2.global_position.y)
	for wall in walls:
		wall.queue_free()
	await _frames(2)
	p2.global_position = OPEN + Vector3(3, 0, 0)
	await _frames(10)
	_check(not p1.get_collision_exceptions().has(p2), "and they are solid to each other again once apart")


## A campfire on a ledge: the wake point is well above the partner standing under it.
func _check_waking_above_partner() -> void:
	await _start()
	var p1: Player = _main.player
	await _tap(1, JOY_BUTTON_START)
	await _frames(40)
	var p2: Player = _main.coop.second
	var ledge := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.6, 0.6, 1.6)
	col.shape = box
	ledge.add_child(col)
	ledge.position = OPEN + Vector3(-4, 0.25, 0)
	_main.add_child(ledge)
	p1.global_position = OPEN + Vector3(-4, 0.65, 0)
	await _frames(20)
	_check(_sim.build_fire_for(p1.actor_id), "a fire on a ledge")
	var fire: Vector3 = _sim.fires()[0]
	p1.global_position = OPEN + Vector3(4, 0, 0)
	await _frames(10)
	p2.global_position = Vector3(fire.x + 1.5, 0.05, fire.z)
	await _frames(20)
	p1.receive_hit(10000.0, 0.0)
	await _frames(60)
	_check(p1.global_position.y < 0.3 and p2.global_position.y < 0.3, "P1 wakes over P2 and neither stands on the other: %.2f %.2f, fire at %.2f" % [p1.global_position.y, p2.global_position.y, fire.y])
	ledge.queue_free()


func _check_first_join_with_cross() -> void:
	await _start()
	await _button(1, JOY_BUTTON_A, true)
	await _frames(10)
	var p2: Player = _main.coop.second
	_check(p2 != null and p2.is_on_floor() and _main.player.is_on_floor() and not _main.pause_menu.visible, "Cross joins a first time, and the press neither jumps nor opens the menu")
	await _button(1, JOY_BUTTON_A, false)
	_finished += 1


func _check_making_room() -> void:
	var p2: Player = _main.coop.second
	var v: Villager = _main.villagers[0]
	v.spots = [Vector3(6, 9, 0), Vector3(6, 9, 0)]
	v.position = Vector3(0, _main.terrain.height_at(0, 9), 9)
	p2.global_position = Vector3(0.9, 0.05, 9)
	await _frames(40)
	_check(absf(v.position.x) < 0.05, "a villager makes room for P2: %.2f" % v.position.x)
	p2.global_position = OPEN + Vector3(3, 0, 0)
	await _frames(40)
	_check(v.position.x > 0.3, "and walks on once the way is clear: %.2f" % v.position.x)
	_finished += 1


func _check_defeat_beside_bandits() -> void:
	var p1: Player = _main.player
	var p2: Player = _main.coop.second
	var roamer: Bandit = _main.bandits[0]
	p1.global_position = OPEN
	p2.global_position = OPEN + Vector3(12, 0, 0)
	roamer.global_position = OPEN + Vector3(10, 0, 0)
	var ambusher: Bandit = _main.spawn_bandit(OPEN + Vector3(14, 0, 0), true)
	ambusher.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(5)
	roamer.target = p2
	roamer._retarget_t = 1.0
	_sim.apply_hit(p2.actor_id, 10000.0, 0.0)
	roamer._choose_target(0.0)
	_check(not _main.coop.targets().has(p2) and roamer.target == p1, "a downed P2 is left alone at once")
	# Back on their feet, the bandits sent home by nobody since P1 stood.
	await _frames(2)
	_sim.bleed(60.0)
	await _frames(FALL_FRAMES)
	# Held still while the fall plays out: only being sent home could move him now.
	roamer.process_mode = Node.PROCESS_MODE_DISABLED
	for fallen: Player in [p1, p2]:
		var at := roamer.global_position
		fallen.receive_hit(10000.0, 0.0)
		await _frames(2)
		_sim.bleed(60.0)
		await _frames(FALL_FRAMES)
		_check(is_instance_valid(ambusher) and _flat(at, roamer.global_position) < 0.1, "%s falls beside a partner who stands, and the bandits stay" % fallen.name)
	_sim.apply_hit(p1.actor_id, 10000.0, 0.0)
	_sim.apply_hit(p2.actor_id, 10000.0, 0.0)
	await _frames(FALL_FRAMES)
	_check(not is_instance_valid(ambusher) and _sim.is_alive(p1.actor_id) and _sim.is_alive(p2.actor_id), "both down, and the ambusher goes")
	_finished += 1


func _check_bags_and_packs() -> void:
	await _start()
	await _tap(1, JOY_BUTTON_START)
	await _frames(40)
	var p1: Player = _main.player
	var p2: Player = _main.coop.second
	p2.global_position = OPEN + Vector3(5, 0, 0)
	await _frames(20)
	var p1_stacks: Array = _sim.stacks(false) + _sim.stacks(true)
	_sim.drop_item_for(p2.actor_id, false, "ration", 2)
	await _frames(5)
	_check(_sim.bag_ids().size() == 1, "a bag lies by P2")
	await _tap(1, JOY_BUTTON_Y)
	await _frames(5)
	_check(_sim.bag_ids().is_empty() and _main.coop.message_text() == "You take 2 ration." and _sim.stacks(false) + _sim.stacks(true) == p1_stacks, "P2 loots it: %s" % _main.coop.message_text())
	await _button(1, JOY_BUTTON_RIGHT_SHOULDER, true)
	await _tap(1, JOY_BUTTON_Y)
	await _button(1, JOY_BUTTON_RIGHT_SHOULDER, false)
	await _frames(5)
	_check(_sim.dropped_pack_for(p2.actor_id).size() == 1 and _main.coop._pack.visible and _sim.dropped_pack().is_empty(), "P2 puts their pack down")
	await _tap(1, JOY_BUTTON_Y)
	await _frames(5)
	_check(_sim.dropped_pack_for(p2.actor_id).is_empty() and not _main.coop._pack.visible, "and takes it up")
	_main.drop_pack()
	p2.global_position = p1.global_position + Vector3(1.0, 0, 0)
	await _frames(10)
	await _tap(1, JOY_BUTTON_Y)
	_check(_sim.dropped_pack().size() == 1, "P1's pack is not P2's to take")
	_finished += 1
