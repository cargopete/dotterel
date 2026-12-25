extends SceneTree
## Two players' controls, with synthetic pads on devices 0 and 1 beside the keyboard.
##   godot --headless --fixed-fps 60 -s res://tests/coop_input.gd

## A script error ends only its coroutine, so count the sections that got to the end.
const SECTIONS := 10
const SAVE := "user://coop_test.ron"

var _failures := 0
var _finished := 0
var _frame := 0
var _main: Node3D
var _player: Player
var _p1: PlayerInput
var _p2: PlayerInput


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


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	await process_frame
	await process_frame


func _button(device: int, index: JoyButton, down: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = index
	ev.pressed = down
	await _send(ev)


func _tap(device: int, index: JoyButton, held := -1) -> void:
	if held >= 0:
		await _button(device, held, true)
	await _button(device, index, true)
	await _button(device, index, false)
	if held >= 0:
		await _button(device, held, false)


func _axis(device: int, axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = device
	ev.axis = axis
	ev.axis_value = value
	await _send(ev)


func _key(code: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = down
	await _send(ev)


func _reset() -> void:
	_player.recover()
	_player.global_position = Vector3(0, 0.05, 6)
	await _frames(60)


## How far the player gets in half a second.
func _travel() -> float:
	var from := _player.global_position
	await _frames(30)
	return Vector2(_player.global_position.x - from.x, _player.global_position.z - from.z).length()


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	_main.save_path = SAVE
	DirAccess.remove_absolute(SAVE)
	root.add_child(_main)
	await _frames(60)
	_player = _main.player
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
	_p1 = _player.input
	_p2 = PlayerInput.new(1, PlayerInput.JOYPAD)
	_main.router.add_source(_p2)
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)

	_check_bindings()
	await _check_separation()
	await _check_actions()
	await _check_sprint_latch()
	await _check_camera()
	await _check_chords()
	await _check_panels()
	await _check_the_rest()
	await _check_reconnect()
	await _check_spare_dropout()

	DirAccess.remove_absolute(SAVE)
	_check(_finished == SECTIONS, "all %d sections ran: %d" % [SECTIONS, _finished])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


## The InputMap lists every button and axis in the table, and no keyboard binding was lost.
func _check_bindings() -> void:
	var missing: Array[String] = []
	var wanted := {}
	for action: String in PlayerInput.BUTTONS:
		if action != "system":
			wanted[action] = PlayerInput.BUTTONS[action].duplicate()
	for action: String in PlayerInput.CHORDS:
		wanted[action] = [PlayerInput.CHORDS[action][1]]
	for action: String in wanted:
		for index: int in wanted[action]:
			var ev := InputEventJoypadButton.new()
			ev.button_index = index
			if not InputMap.action_has_event(action, ev):
				missing.append("%s button %d" % [action, index])
	for action: String in PlayerInput.AXES:
		var ev := InputEventJoypadMotion.new()
		ev.axis = PlayerInput.AXES[action][0]
		ev.axis_value = PlayerInput.AXES[action][1]
		if not InputMap.action_has_event(action, ev):
			missing.append("%s axis" % action)
	for action: StringName in InputMap.get_actions():
		if action.begins_with("ui_"):
			continue
		var events := InputMap.action_get_events(action)
		if not events.any(func(e): return e is InputEventKey or e is InputEventMouseButton):
			missing.append("%s key" % action)
		# Keyboard only until pad chords are chosen for them.
		if action in [&"quit", &"camera_swap"]:
			continue
		if not events.any(func(e): return e is InputEventJoypadButton or e is InputEventJoypadMotion):
			missing.append("%s pad" % action)
	_check(missing.is_empty(), "every action has its keys and its pad bindings: %s" % [missing])
	_check(_p1.device == 0 and _p2.device == 1, "pads are shared out in connection order: %d %d" % [_p1.device, _p2.device])
	_finished += 1


func _check_separation() -> void:
	await _reset()
	await _axis(0, JOY_AXIS_LEFT_Y, -1.0)
	var walked := await _travel()
	_check(walked > 1.0, "device 0 moves P1: %.2f m" % walked)
	_check(_p2.vector("move_left", "move_right", "move_forward", "move_back") == Vector2.ZERO, "and not P2")
	await _axis(0, JOY_AXIS_LEFT_Y, 0.0)

	await _reset()
	await _axis(1, JOY_AXIS_LEFT_Y, -1.0)
	walked = await _travel()
	_check(walked < 0.05, "device 1 does not move P1: %.2f m" % walked)
	_check(_p2.vector("move_left", "move_right", "move_forward", "move_back").y < -0.9, "it moves P2")
	await _axis(1, JOY_AXIS_LEFT_Y, 0.0)

	await _axis(0, JOY_AXIS_LEFT_Y, -0.15)
	_check((await _travel()) < 0.05, "a stick resting inside the deadzone does nothing")
	await _axis(0, JOY_AXIS_LEFT_Y, 0.0)

	await _reset()
	await _key(KEY_W, true)
	walked = await _travel()
	_check(walked > 1.0, "the keyboard still moves P1: %.2f m" % walked)
	_check(_p2.vector("move_left", "move_right", "move_forward", "move_back") == Vector2.ZERO and not _p2.pressed("move_forward"), "and not P2")
	await _key(KEY_W, false)
	_check((await _travel()) < 0.3, "letting go of W stops")
	_finished += 1


func _check_actions() -> void:
	for entry: Array in [[JOY_BUTTON_X, "swinging"], [JOY_BUTTON_B, "dodging"]]:
		await _reset()
		await _button(1, entry[0], true)
		_check(not _player.call(entry[1]), "device 1 does not set P1 %s" % entry[1])
		await _button(1, entry[0], false)
		await _button(0, entry[0], true)
		await _frames(2)
		_check(_player.call(entry[1]), "device 0 sets P1 %s" % entry[1])
		await _button(0, entry[0], false)

	await _reset()
	await _button(1, JOY_BUTTON_A, true)
	await _frames(8)
	_check(_player.is_on_floor(), "device 1 Cross does not jump P1")
	await _button(1, JOY_BUTTON_A, false)
	await _button(0, JOY_BUTTON_A, true)
	await _frames(8)
	_check(not _player.is_on_floor(), "device 0 Cross jumps")
	await _button(0, JOY_BUTTON_A, false)

	await _reset()
	await _button(1, JOY_BUTTON_LEFT_SHOULDER, true)
	await _frames(5)
	_check(not _player.guarding() and _p2.pressed("guard"), "L1 on device 1 is P2's guard alone")
	await _button(1, JOY_BUTTON_LEFT_SHOULDER, false)
	await _button(0, JOY_BUTTON_LEFT_SHOULDER, true)
	await _frames(5)
	_check(_player.guarding(), "holding L1 guards")
	await _button(0, JOY_BUTTON_LEFT_SHOULDER, false)
	await _frames(5)
	_check(not _player.guarding(), "letting go of L1 lowers the guard")

	await _reset()
	await _axis(0, JOY_AXIS_LEFT_Y, -1.0)
	var walk := await _travel()
	await _axis(0, JOY_AXIS_TRIGGER_RIGHT, 1.0)
	var sprint := await _travel()
	await _axis(0, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_check(sprint > walk * 1.4, "holding R2 sprints: %.2f against %.2f m" % [sprint, walk])
	_finished += 1


## How far a plain push of P1's stick gets, from the start point.
func _push() -> float:
	_player.global_position = Vector3(0, 0.05, 6)
	await _axis(0, JOY_AXIS_LEFT_Y, -1.0)
	await _frames(5)
	var gone := await _travel()
	await _axis(0, JOY_AXIS_LEFT_Y, 0.0)
	await _frames(10)
	return gone


## Each sprint case starts unlatched, so one failure cannot hide the next.
func _unlatched() -> void:
	_p1._sprint_latched = false
	await _reset()


## Measured by how fast P1 goes: asking the source about sprint could change the answer.
func _check_sprint_latch() -> void:
	await _reset()
	var walk := await _push()

	await _axis(0, JOY_AXIS_LEFT_Y, -1.0)
	await _tap(0, JOY_BUTTON_LEFT_STICK)
	await _frames(5)
	var latched := await _travel()
	_check(latched > walk * 1.4, "L3 on a tilted stick sprints: %.2f against %.2f m" % [latched, walk])
	await _axis(0, JOY_AXIS_LEFT_Y, 0.0)
	await _frames(180)
	var after := await _push()
	_check(after < walk * 1.2, "after release and 3 s rest a push walks: %.2f m" % after)

	await _unlatched()
	await _axis(0, JOY_AXIS_LEFT_Y, -1.0)
	await _tap(0, JOY_BUTTON_LEFT_STICK)
	await _tap(0, JOY_BUTTON_LEFT_STICK)
	await _frames(5)
	var twice := await _travel()
	_check(twice < walk * 1.2, "a second L3 lets go of the sprint: %.2f m" % twice)
	await _axis(0, JOY_AXIS_LEFT_Y, 0.0)

	await _unlatched()
	await _tap(0, JOY_BUTTON_LEFT_STICK)
	await _frames(10)
	after = await _push()
	_check(after < walk * 1.2, "L3 at rest does not arm sprint: %.2f m" % after)

	await _unlatched()
	await _tap(0, JOY_BUTTON_TOUCHPAD)
	_check(_main.inventory_panel.visible, "the inventory is open")
	await _tap(0, JOY_BUTTON_LEFT_STICK)
	await _tap(0, JOY_BUTTON_B)
	await _frames(10)
	after = await _push()
	_check(after < walk * 1.2, "L3 in a menu does not arm sprint: %.2f m" % after)

	# The stick held over, so only the menu stands between L3 and the latch.
	await _unlatched()
	await _axis(0, JOY_AXIS_LEFT_Y, -1.0)
	await _tap(0, JOY_BUTTON_TOUCHPAD)
	await _tap(0, JOY_BUTTON_LEFT_STICK)
	await _tap(0, JOY_BUTTON_B)
	await _frames(5)
	var held := await _travel()
	_check(held > 1.0 and held < walk * 1.2, "nor with the stick held over: %.2f m" % held)
	await _axis(0, JOY_AXIS_LEFT_Y, 0.0)
	_finished += 1


func _check_camera() -> void:
	await _reset()
	var yaw: float = _player._yaw.rotation.y
	await _axis(1, JOY_AXIS_RIGHT_X, 1.0)
	await _frames(20)
	_check(is_equal_approx(_player._yaw.rotation.y, yaw), "device 1's right stick leaves P1's camera")
	await _axis(1, JOY_AXIS_RIGHT_X, 0.0)
	await _axis(0, JOY_AXIS_RIGHT_X, 1.0)
	await _frames(20)
	await _axis(0, JOY_AXIS_RIGHT_X, 0.0)
	_check(_player._yaw.rotation.y < yaw - 0.5, "the right stick turns the camera: %.2f" % (yaw - _player._yaw.rotation.y))
	var pitch: float = _player._pitch.rotation.x
	await _axis(0, JOY_AXIS_RIGHT_Y, -1.0)
	await _frames(10)
	await _axis(0, JOY_AXIS_RIGHT_Y, 0.0)
	_check(_player._pitch.rotation.x > pitch + 0.1, "and tips it up")
	_player._yaw.rotation.y = 0.0
	_player._pitch.rotation.x = -0.35
	_finished += 1


func _check_chords() -> void:
	await _reset()
	var help: String = _main.hud._help.text
	_check("Triangle" in help, "the help speaks DualSense after a pad is used")
	_check(Glyphs.label("interact", _p1) == "Triangle", "so do the prompts")
	await _button(0, JOY_BUTTON_RIGHT_SHOULDER, true)
	await _button(0, JOY_BUTTON_X, true)
	await _frames(2)
	_check(not _player.swinging() and _p1.pressed("build_fire") and not _p1.pressed("attack"), "R1+Square is the fire, not a swing")
	await _button(0, JOY_BUTTON_X, false)
	await _button(0, JOY_BUTTON_RIGHT_SHOULDER, false)

	var had: bool = _main.sim.dropped_pack().size() > 0
	await _tap(1, JOY_BUTTON_Y, JOY_BUTTON_RIGHT_SHOULDER)
	_check(not had and _main.sim.dropped_pack().is_empty(), "device 1 drops nothing of P1's")
	await _tap(0, JOY_BUTTON_Y, JOY_BUTTON_RIGHT_SHOULDER)
	_check(_main.sim.dropped_pack().size() > 0, "R1+Triangle drops the pack")
	await _tap(0, JOY_BUTTON_Y, JOY_BUTTON_RIGHT_SHOULDER)
	_check(_main.sim.dropped_pack().is_empty(), "and takes it up")

	await _tap(1, JOY_BUTTON_X, JOY_BUTTON_START)
	_check(not FileAccess.file_exists(SAVE), "device 1 does not save P1's game")
	await _tap(0, JOY_BUTTON_X, JOY_BUTTON_START)
	_check(FileAccess.file_exists(SAVE), "Options+Square saves")
	var at := _player.global_position
	_player.global_position += Vector3(3, 0, 0)
	await _tap(0, JOY_BUTTON_Y, JOY_BUTTON_START)
	_check(_player.global_position.distance_to(at) < 0.3, "Options+Triangle loads")
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED

	await _key(KEY_SHIFT, true)
	await _key(KEY_SHIFT, false)
	_check(_main.hud._help.text == Hud.HELP and Glyphs.label("interact", _p1) == "E", "a key brings the keyboard's names back")
	_finished += 1


func _check_panels() -> void:
	await _reset()
	for entry: Array in [[JOY_BUTTON_TOUCHPAD, _main.inventory_panel], [JOY_BUTTON_DPAD_UP, _main.inventory_panel], [JOY_BUTTON_DPAD_DOWN, _main.journal_panel]]:
		var panel: CanvasLayer = entry[1]
		await _tap(1, entry[0])
		_check(not panel.visible, "device 1 does not open P1's panel")
		await _tap(0, entry[0])
		_check(panel.visible, "device 0 opens it")
		await _tap(1, JOY_BUTTON_B)
		_check(panel.visible, "device 1 cannot close it")
		await _tap(0, JOY_BUTTON_B)
		_check(not panel.visible and _player.controls_enabled and not _player.dodging(), "Circle closes it, without a dodge")

	await _tap(0, JOY_BUTTON_B, JOY_BUTTON_RIGHT_SHOULDER)
	var rest: RestMenu = _main.rest_menu
	_check(rest.visible and rest._rest_button.text == "Cross: Rest", "R1+Circle opens rest")
	var hour: float = _main.sim.hour_of_day()
	await _tap(0, JOY_BUTTON_A)
	_check(not rest.visible and _main.sim.hour_of_day() != hour, "Cross rests")
	await _frames(5)
	_check(_player.is_on_floor(), "and does not jump as the menu closes")
	for bandit: Bandit in _main.bandits:
		if bandit.get_meta("ambush", false):
			# Out of the sim's sight too, or nobody will talk with it about.
			_main.sim.set_position(bandit.actor_id, Vector3(200, 0, 200))
			bandit.free()
	_main.bandits = _main.bandits.filter(func(b): return is_instance_valid(b))

	await _reset()
	var villager: Villager = _main.villagers[0]
	# The last key was Shift; touch the pad again so the replies are marked for it.
	await _tap(0, JOY_BUTTON_RIGHT_STICK)
	_main.talk_to(villager)
	var talk: DialoguePanel = _main.dialogue_panel
	_check(talk.visible and talk.replies()[0].text.begins_with("Cross. "), "replies are marked with pad buttons")
	var first: String = talk.node
	await _tap(1, JOY_BUTTON_A)
	_check(talk.node == first, "device 1 cannot answer for P1")
	await _tap(0, JOY_BUTTON_A)
	_check(first != "" and talk.visible and talk.node != first, "Cross gives the first reply")
	await _tap(0, JOY_BUTTON_B)
	_check(not talk.visible and _player.controls_enabled, "Circle walks away")
	_finished += 1


## Every other pad action: pick up, cook, drink, eat, help and mute.
func _check_the_rest() -> void:
	await _reset()
	var meat: Node3D
	for node: Node3D in _main.pickups:
		if node.get_meta("item") == "raw meat":
			meat = node
			break
	_player.global_position = meat.global_position
	await _frames(20)
	await _tap(1, JOY_BUTTON_Y)
	_check(meat.visible, "device 1 picks up nothing for P1")
	await _tap(0, JOY_BUTTON_Y)
	_check(not meat.visible, "Triangle picks up")

	await _reset()
	await _tap(0, JOY_BUTTON_X, JOY_BUTTON_RIGHT_SHOULDER)
	await _frames(10)
	_check(not _main.sim.fires().is_empty(), "R1+Square builds a fire")
	_main.open_cooking()
	var before: String = _main.sim.inventory_text()
	await _tap(0, JOY_BUTTON_A)
	_check(_main.sim.inventory_text() != before, "Cross cooks")
	await _tap(0, JOY_BUTTON_B)
	_check(not _main.cook_menu.visible, "Circle leaves the fire")

	for entry: Array in [[JOY_BUTTON_DPAD_RIGHT, "drinks"], [JOY_BUTTON_DPAD_LEFT, "eats"]]:
		before = _main.sim.inventory_text()
		await _tap(1, entry[0])
		_check(_main.sim.inventory_text() == before, "device 1 never %s for P1" % entry[1])
		await _tap(0, entry[0])
		_check(_main.sim.inventory_text() != before, "the D-pad %s" % entry[1])

	var shown: bool = _main.hud._help.visible
	await _tap(0, JOY_BUTTON_A, JOY_BUTTON_START)
	_check(_main.hud._help.visible != shown, "Options+Cross hides the help")
	_check(_player.is_on_floor() and _player.velocity.y <= 0.0, "without a jump")
	var muted := AudioServer.is_bus_mute(0)
	await _tap(0, JOY_BUTTON_B, JOY_BUTTON_START)
	_check(AudioServer.is_bus_mute(0) != muted, "Options+Circle mutes")
	_check(not _player.dodging(), "without a dodge")
	_finished += 1


func _check_reconnect() -> void:
	await _tap(1, JOY_BUTTON_X)
	await _tap(0, JOY_BUTTON_LEFT_STICK)
	Input.joy_connection_changed.emit(1, false)
	await _frames(2)
	_check(_p2.device == -1 and _main.hud._notice.text == "Reconnect controller 2", "losing P2's pad says so: %s" % _main.hud._notice.text)
	# The same pad comes back under another id.
	Input.joy_connection_changed.emit(5, true)
	await _frames(2)
	_check(_p2.device == 5 and _p1.device == 0 and _main.hud._notice.text == "", "it is bound again under its new id")
	await _axis(5, JOY_AXIS_LEFT_X, 1.0)
	_check(_p2.vector("move_left", "move_right", "move_forward", "move_back").x > 0.9, "and plays")
	await _axis(5, JOY_AXIS_LEFT_X, 0.0)
	_finished += 1


## One player with a second pad lying idle: a dropout waits for that player's pad.
func _check_spare_dropout() -> void:
	_main.router.sources.erase(_p2)
	# The router alone here; joining for real is in coop_join.gd.
	_main.router.join_requested.disconnect(_main.coop.join)
	await _reset()
	var spare := 5
	var joins: Array[int] = []
	_main.router.join_requested.connect(func(id): joins.append(id))
	await _tap(0, JOY_BUTTON_RIGHT_STICK)

	Input.joy_connection_changed.emit(0, false)
	await _frames(2)
	_check(_p1.device == -1 and _main.hud._notice.text == "Reconnect controller 1", "with a spare idle, losing P1's pad waits for it: %d %s" % [_p1.device, _main.hud._notice.text])
	await _axis(spare, JOY_AXIS_LEFT_X, 1.0)
	await _axis(spare, JOY_AXIS_LEFT_X, 0.0)
	_check(_p1.device == -1, "a drifting stick on the spare does not take over")
	Input.joy_connection_changed.emit(0, true)
	await _frames(2)
	_check(_p1.device == 0 and _main.hud._notice.text == "", "the returned pad is P1's again: %d" % _p1.device)

	# Back under a new id, behind the spare in the list.
	Input.joy_connection_changed.emit(0, false)
	Input.joy_connection_changed.emit(6, true)
	await _frames(2)
	_check(_p1.device == 6, "and under a new id, ahead of the older spare: %d" % _p1.device)

	Input.joy_connection_changed.emit(6, false)
	await _button(spare, JOY_BUTTON_A, true)
	await _frames(8)
	_check(_p1.device == spare and _main.hud._notice.text == "", "a press on the spare takes it: %d" % _p1.device)
	_check(_player.is_on_floor() and joins.is_empty(), "without a jump or a join")
	await _button(spare, JOY_BUTTON_A, false)

	Input.joy_connection_changed.emit(0, true)
	await _tap(0, JOY_BUTTON_START)
	_check(joins == [0] and _p1.device == spare, "with nobody waiting, Options on a spare still asks to join: %s" % [joins])

	# A player joining does not hand the idle spare to one who is waiting.
	Input.joy_connection_changed.emit(spare, false)
	var joiner := PlayerInput.new(1, PlayerInput.JOYPAD)
	_main.router.add_source(joiner)
	_check(_p1.device == -1 and joiner.device == 0, "a joiner gets the spare, not the waiting P1: %d %d" % [_p1.device, joiner.device])

	# Both waiting, both back.
	Input.joy_connection_changed.emit(0, false)
	Input.joy_connection_changed.emit(7, true)
	Input.joy_connection_changed.emit(8, true)
	await _frames(2)
	_check(_p1.device == -1 and joiner.device == -1, "two identical pads back are nobody's until claimed: %d %d" % [_p1.device, joiner.device])
	await _tap(7, JOY_BUTTON_RIGHT_SHOULDER)
	await _tap(8, JOY_BUTTON_LEFT_SHOULDER)
	_check(_p1.device == 8 and joiner.device == 7 and _main.hud._notice.text == "", "R1 is player 2 and L1 player 1: %d %d" % [_p1.device, joiner.device])
	_finished += 1
