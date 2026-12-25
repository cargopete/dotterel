extends SceneTree
## Co-op: at no health beside a standing partner a player goes down, the partner holds Triangle to
## get them up, and time running out or both falling is the usual defeat. Also a save and load,
## F9 and lost controllers while someone is down, and a solo fall. Synthetic pads: 0 is P1's, 1 is
## P2's.
##   godot --headless --fixed-fps 60 -s res://tests/coop_downed.gd

const OPEN := Vector3(0, 0.05, 6)
const BESIDE := Vector3(1.4, 0.05, 6)
const APART := Vector3(9, 0.05, 6)

var _failures := 0
var _frame := 0
var _done := false
var _main: Node3D
var _p1: Player
var _p2: Player


func _initialize() -> void:
	_run.call_deferred()


## A script error must not leave the run hanging.
func _process(_delta: float) -> bool:
	_frame += 1
	if _frame > 20000 and not _done:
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


func _f9() -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = KEY_F9
		ev.physical_keycode = KEY_F9
		ev.pressed = down
		Input.parse_input_event(ev)
		await process_frame
		await process_frame


func _pad(device: int, plugged: bool) -> void:
	Input.joy_connection_changed.emit(device, plugged)
	await _frames(5)


## The pad goes, which stops the world, and the other player plays on from the pause menu.
func _pad_out(device: int) -> void:
	await _pad(device, false)
	_check(paused, "P%d's pad going stops the world" % (device + 1))
	await _tap(1 - device, JOY_BUTTON_B)
	await _frames(5)
	_check(not paused, "and P%d resumes without them" % (2 - device))


func _place(a: Vector3, b: Vector3) -> void:
	_p1.global_position = a
	_p2.global_position = b
	await _frames(20)


func _kill(who: Player) -> void:
	_main.sim.apply_hit(who.actor_id, 10000.0, 0.0)
	await _frames(10)


func _health(who: Player) -> float:
	var v: PackedFloat32Array = _main.sim.vitals(who.actor_id)
	return v[0] / v[2]


func _downed(who: Player) -> bool:
	return _main.sim.is_downed(who.actor_id)


func _up(who: Player) -> bool:
	return _main.sim.is_alive(who.actor_id) and not _downed(who)


## `by` holds Triangle for `frames`, then lets go.
func _hold(device: int, frames: int) -> void:
	await _button(device, JOY_BUTTON_Y, true)
	await _frames(frames)
	await _button(device, JOY_BUTTON_Y, false)
	await _frames(5)


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	DirAccess.make_dir_recursive_absolute("user://coop-downed")
	_main.save_path = "user://coop-downed/camp.ron"
	root.add_child(_main)
	await _frames(60)
	var roamer: Bandit = _main.bandits[0]
	roamer.process_mode = Node.PROCESS_MODE_DISABLED
	roamer.global_position = Vector3(-30, 0.05, -30)
	await _pad(0, true)
	await _pad(1, true)
	_p1 = _main.player
	_p1.global_position = OPEN
	await _frames(30)
	await _tap(1, JOY_BUTTON_START)
	await _frames(40)
	_p2 = _main.coop.second
	await _place(OPEN, BESIDE)
	# So that P1's half names the pad's buttons, not the keys.
	await _tap(0, JOY_BUTTON_LEFT_SHOULDER)

	await _revive_p2()
	await _revive_p1()
	await _timeout_and_both()
	await _bandit(roamer)
	await _save_and_load()
	await _lost_pads()
	await _solo()

	_done = true
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _revive_p2() -> void:
	var pouch: Variant = _main.sim.stacks_for(_p2.actor_id, false)
	await _kill(_p2)
	await _frames(120)
	_check(_downed(_p2) and not _main.sim.is_alive(_p2.actor_id), "P2 goes down beside P1, and is not defeated")
	_check(_main.sim.stacks_for(_p2.actor_id, false) == pouch, "keeping their pouch")
	var left: float = _main.sim.bleed_left(_p2.actor_id)
	_check(left < 43.0 and left > 41.0, "the time runs: %.1f s" % left)
	_check(_main.hud.down_text().contains("Elia is down") and _main.hud.down_text().contains("Triangle"), "P1's half: %s" % _main.hud.down_text().c_escape())
	_check(_main.coop.hud.down_text().contains("You are down   4"), "P2's half: %s" % _main.coop.hud.down_text().c_escape())
	_check(_main.prompt(_p1).contains("revive Elia"), "P1 is offered the revive: " + _main.prompt(_p1))
	await _tap(1, JOY_BUTTON_DPAD_UP)
	await _frames(5)
	_check(not _main.coop.inventory_panel.visible, "the downed open nothing")
	var from := _p2.global_position
	_p2.start_jump()
	await _frames(20)
	_check(_p2.global_position.distance_to(from) < 0.2, "and go nowhere")

	await _place(APART, BESIDE)
	await _hold(0, 200)
	_check(_downed(_p2), "from across the square, holding does nothing")
	await _place(OPEN, BESIDE)
	await _hold(0, 90)
	_check(_downed(_p2) and _main.sim.revive_progress(_p2.actor_id) == 0.0, "letting go starts again")
	await _button(0, JOY_BUTTON_Y, true)
	await _frames(90)
	_check(_main.coop.hud.down_text().contains("Getting up"), "P2 sees it happening: %s" % _main.coop.hud.down_text().c_escape())
	_check(_downed(_p2), "not yet at a second and a half")
	await _frames(100)
	await _button(0, JOY_BUTTON_Y, false)
	_check(_up(_p2), "three seconds of Triangle gets P2 up")
	_check(absf(_health(_p2) - 0.3) < 0.02, "at thirty percent: %.2f" % _health(_p2))
	_check(_main.sim.stacks_for(_p2.actor_id, false) == pouch and _p2.controls_enabled, "with their things and their controls")
	_check(_main.hud.down_text() == "" and _main.coop.hud.down_text() == "", "and the timers are gone")
	_p2.start_jump()
	await _frames(10)
	_check(_p2.global_position.y > 0.3, "and can move again")
	await _frames(90)


func _revive_p1() -> void:
	await _place(OPEN, BESIDE)
	await _kill(_p1)
	await _frames(100)
	_check(_downed(_p1), "P1 goes down the same way")
	await _hold(1, 200)
	_check(_up(_p1) and _p1.controls_enabled and absf(_health(_p1) - 0.3) < 0.02, "and P2 gets them up")


func _timeout_and_both() -> void:
	await _place(OPEN, APART)
	await _kill(_p2)
	_main.sim.bleed(44.0)
	await _frames(20)
	_check(_downed(_p2), "still down with under a second left")
	var clock: String = _main.sim.clock_text()
	await _frames(60)
	_check(not _downed(_p2), "the time runs out")
	await _frames(100)
	_check(_up(_p2) and _main.sim.stacks_for(_p2.actor_id, false).is_empty(), "and it is the usual defeat")
	_check(_main.sim.clock_text().left(3) == clock.left(3), "with no six hours while P1 stands")

	await _place(OPEN, APART)
	await _kill(_p2)
	var before: String = _main.sim.clock_text()
	await _kill(_p1)
	_check(not _downed(_p1) and not _downed(_p2), "both down is nobody waiting")
	await _frames(120)
	_check(_up(_p1) and _up(_p2) and _p1.controls_enabled and _p2.controls_enabled, "both wake")
	_check(_main.sim.clock_text() != before, "six hours on: %s, was %s" % [_main.sim.clock_text(), before])


func _bandit(roamer: Bandit) -> void:
	await _place(APART + Vector3(30, 0, 0), OPEN)
	await _kill(_p2)
	_p1.global_position = Vector3(-30, 0.05, 30)
	roamer.global_position = OPEN + Vector3(0, 0, -1.5)
	roamer.process_mode = Node.PROCESS_MODE_INHERIT
	var attacked := false
	for i in 180:
		await physics_frame
		attacked = attacked or roamer.state in [Bandit.State.CHASE, Bandit.State.WINDUP, Bandit.State.STRIKE]
	_check(_downed(_p2) and not attacked, "a bandit beside a downed player leaves them be")
	# With P1's partner gone quiet, `targets` has only the downed one to name.
	await _pad_out(1)
	for i in 120:
		await physics_frame
		attacked = attacked or roamer.state in [Bandit.State.CHASE, Bandit.State.WINDUP, Bandit.State.STRIKE]
	_check(not attacked, "also with nobody else to name")
	await _pad(1, true)
	roamer.process_mode = Node.PROCESS_MODE_DISABLED
	roamer.global_position = Vector3(-30, 0.05, -30)
	await _place(OPEN, BESIDE)
	await _hold(0, 200)
	_check(_up(_p2), "P2 is got up after it")


func _save_and_load() -> void:
	await _place(OPEN, BESIDE)
	await _kill(_p2)
	_main.sim.bleed(10.0)
	_check(_main.save_game(), "a save with P2 down")
	var left: float = _main.sim.bleed_left(_p2.actor_id)
	await _hold(0, 200)
	_check(_up(_p2), "got up after the save")
	await _f9()
	await _frames(30)
	_check(_downed(_p2) and absf(_main.sim.bleed_left(_p2.actor_id) - left) < 1.0, "F9 puts P2 back down with the time they had")
	await _place(OPEN, BESIDE)
	await _hold(0, 200)
	_check(_up(_p2) and _p2.controls_enabled, "and they can be got up")

	_check(_main.save_game(), "a save with both up")
	await _kill(_p1)
	_check(_downed(_p1), "P1 down")
	await _f9()
	await _frames(30)
	_check(_up(_p1) and _p1.controls_enabled and _main.hud.down_text() == "", "P1 loads with F9 while down, and stands")
	await _frames(120)
	_check(_up(_p1) and _up(_p2), "and no defeat follows")
	await _place(OPEN, BESIDE)
	await _kill(_p1)
	await _hold(1, 200)
	_check(_up(_p1), "a fall after that is as before")


func _lost_pads() -> void:
	await _place(OPEN, BESIDE)
	await _kill(_p2)
	await _pad_out(1)
	var left: float = _main.sim.bleed_left(_p2.actor_id)
	await _frames(120)
	await _hold(0, 200)
	_check(_downed(_p2) and _main.sim.bleed_left(_p2.actor_id) == left, "downed P2's pad out: the time holds")
	await _pad(1, true)
	await _frames(60)
	_check(_downed(_p2) and _main.sim.bleed_left(_p2.actor_id) < left, "and runs again when it is back")
	await _place(OPEN, BESIDE)
	await _hold(0, 200)
	_check(_up(_p2) and _p2.controls_enabled, "P2 is got up")

	await _place(OPEN, BESIDE)
	await _kill(_p1)
	await _pad_out(1)
	left = _main.sim.bleed_left(_p1.actor_id)
	await _frames(150)
	_check(_downed(_p1) and _main.sim.bleed_left(_p1.actor_id) == left, "partner's pad out while P1 is down: the time holds")
	_check(_main.hud.down_text().contains("Waiting for Elia's controller"), "and says why: %s" % _main.hud.down_text().c_escape())
	await _pad(1, true)
	await _place(OPEN, BESIDE)
	await _hold(1, 200)
	_check(_up(_p1), "back again, P2 gets P1 up")

	await _place(OPEN, BESIDE)
	await _kill(_p1)
	await _pad_out(0)
	left = _main.sim.bleed_left(_p1.actor_id)
	await _frames(60)
	_check(_downed(_p1) and _main.sim.bleed_left(_p1.actor_id) < left, "P1's own pad out: the time runs on")
	await _hold(1, 200)
	_check(_up(_p1), "and P2 can still get them up")
	await _pad(0, true)

	# A pad that drops in the middle of a revive leaves nobody reviving, on either side.
	await _place(OPEN, BESIDE)
	await _kill(_p1)
	await _button(1, JOY_BUTTON_Y, true)
	await _frames(90)
	await _pad_out(1)
	await _frames(30)
	_check(_main.hud.down_text().contains("Waiting for Elia's controller"), "reviver's pad out mid-hold: %s" % _main.hud.down_text().c_escape())
	await _pad(1, true)
	await _button(1, JOY_BUTTON_Y, false)
	await _place(OPEN, BESIDE)
	await _hold(1, 200)
	_check(_up(_p1), "P2 gets P1 up after it")

	await _place(OPEN, BESIDE)
	await _kill(_p2)
	_check(_main.save_game(), "a save with P2 down, for a load without their pad")
	await _button(0, JOY_BUTTON_Y, true)
	await _frames(90)
	await _pad_out(1)
	await _frames(30)
	await _button(0, JOY_BUTTON_Y, false)
	_check(_main.hud.down_text().contains("Waiting for Elia's controller"), "downed partner's pad out: %s" % _main.hud.down_text().c_escape())
	await _f9()
	await _frames(30)
	_check(_downed(_p2) and _p2._stun_t == INF, "F9 with their pad out leaves them lying")
	await _pad(1, true)
	await _place(OPEN, BESIDE)
	await _hold(0, 200)
	_check(_up(_p2) and _p2.controls_enabled, "and they can be got up once it is back")

	await _place(OPEN, BESIDE)
	_main.coop.disconnect_timeout = 1.0
	await _kill(_p1)
	await _pad(1, false)
	await _frames(180)
	_check(_main.coop.second == null, "a partner who never comes back leaves")
	await _frames(60)
	_check(_up(_p1) and _p1.controls_enabled, "and P1 wakes as if alone")


func _solo() -> void:
	_main.sim.apply_hit(_p1.actor_id, 10000.0, 0.0)
	await _frames(10)
	_check(not _downed(_p1) and not _main.sim.is_alive(_p1.actor_id) and _main.hud.down_text() == "", "alone, nobody goes down")
	await _frames(110)
	_check(_up(_p1), "and wakes as before")
