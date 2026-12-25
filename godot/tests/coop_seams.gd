extends SceneTree
## Where downed and revive meets the rest of co-op: while one player is down, the other pauses,
## rests, has nobody to give to, and hands in a quest the fallen one carries. A rest question open
## as someone falls is dropped. Once with each of them down. Synthetic pads: 0 is P1's, 1 is P2's.
##   godot --headless --fixed-fps 60 -s res://tests/coop_seams.gd

## A script error ends only its coroutine, so count the rounds that got to the end.
const ROUNDS := 2
const DIR := "user://coop-seams-test"
const OPEN := Vector3(0, 0.05, 6)
const BESIDE := Vector3(1.4, 0.05, 6)
const HEARTH := "cold_hearth"
const TALLY := "reeves_tally"
const BOOK := "tally book"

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
	if _frame > 20000:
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


## The pad of a fallen player pushes, jumps and reaches for the backpack: nothing may answer.
func _lies_still(device: int) -> bool:
	var who := _who(device)
	var from := who.global_position
	for value: float in [-1.0, 0.0]:
		var ev := InputEventJoypadMotion.new()
		ev.device = device
		ev.axis = JOY_AXIS_LEFT_Y
		ev.axis_value = value
		Input.parse_input_event(ev)
		await _frames(20)
	await _tap(device, JOY_BUTTON_A)
	await _tap(device, JOY_BUTTON_DPAD_UP)
	await _frames(20)
	return who.global_position.distance_to(from) < 0.2 and not _pack(device).visible


func _who(device: int) -> Player:
	return _main.player if device == 0 else _main.coop.second


func _hud(device: int) -> Hud:
	return _main.hud if device == 0 else _main.coop.hud


func _pack(device: int) -> InventoryPanel:
	return _main.inventory_panel if device == 0 else _main.coop.inventory_panel


func _asks(device: int) -> RestAsk:
	return _main.rest_ask if device == 0 else _main.coop.rest_ask


func _place(who: Player, at: Vector3) -> void:
	who.global_position = at
	await _frames(20)


func _count(who: Player, item: String) -> int:
	var n := 0
	for from_pack: bool in [false, true]:
		for stack: Dictionary in _sim.stacks_for(who.actor_id, from_pack):
			if stack["name"] == item:
				n += stack["count"]
	return n


func _passed(since: float) -> float:
	return fposmod(_sim.hour_of_day() - since, 24.0)


## R1 and Circle, one hour on guard, Cross.
func _rest(device: int) -> void:
	await _button(device, JOY_BUTTON_RIGHT_SHOULDER, true)
	await _tap(device, JOY_BUTTON_B)
	await _button(device, JOY_BUTTON_RIGHT_SHOULDER, false)
	await _frames(3)
	var menu: RestMenu = _main.rest_menu if device == 0 else _main.coop.rest_menu
	_check(menu.visible, "P%d's pad opens the rest menu" % (device + 1))
	menu._sliders["sleep"].value = 0
	menu._sliders["guard"].value = 1
	await _tap(device, JOY_BUTTON_A)
	await _frames(3)


func _gives(device: int) -> int:
	return _pack(device)._rows.find_children("*", "Button", true, false).filter(func(b: Button): return b.text == "Give" and not b.is_queued_for_deletion()).size()


func _boot() -> void:
	if _main != null:
		_main.free()
	_main = load("res://main.tscn").instantiate()
	_main.save_path = DIR + "/camp.ron"
	root.add_child(_main)
	await _frames(40)
	_sim = _main.sim
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)
	_main.player.global_position = OPEN
	await _frames(20)
	await _tap(1, JOY_BUTTON_START)
	await _frames(40)
	await _place(_main.player, OPEN)
	await _place(_main.coop.second, BESIDE)


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	DirAccess.make_dir_recursive_absolute(DIR)
	for fallen: int in [1, 0]:
		await _round(fallen)
	_check(_finished == ROUNDS, "all %d rounds ran: %d" % [ROUNDS, _finished])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _round(fallen: int) -> void:
	var up := 1 - fallen
	var down_name := "P%d" % (fallen + 1)
	print("--- ", down_name, " down")
	await _boot()
	var them := _who(fallen)
	var me := _who(up)
	# The book found, and in the pocket of whoever is about to fall.
	_sim.start_quest(TALLY)
	_sim.report_event("talk", "innkeeper", 1)
	_sim.report_event("reach", "bandit_camp", 1)
	_sim.report_event("reach", "bandit_chest", 1)
	await _frames(5)
	if _count(me, BOOK) > 0:
		_sim.drop_item_for(me.actor_id, false, BOOK, 1)
		_sim.pick_up_for(them.actor_id, 9000, BOOK)
	_check(_sim.quest_stage(TALLY) == "found" and _count(them, BOOK) == 1 and _count(me, BOOK) == 0, "set up: %s holds the book" % down_name)

	# A question open as they fall.
	var hour: float = _sim.hour_of_day()
	await _rest(up)
	_check(_asks(fallen).visible and _asks(up).visible, "a rest is asked of " + down_name)
	_sim.apply_hit(them.actor_id, 10000.0, 0.0)
	await _frames(10)
	_check(_sim.is_downed(them.actor_id), down_name + " goes down with the question open")
	_check(not _asks(0).visible and not _asks(1).visible and _sim.hour_of_day() - hour < 0.2, "which is dropped with no rest")
	_check(me.controls_enabled and await _lies_still(fallen), "the other has the controls, the fallen lies still")

	# Pause, from either pad.
	for device: int in [up, fallen]:
		var left: float = _sim.bleed_left(them.actor_id)
		await _tap(device, JOY_BUTTON_START)
		await _frames(5)
		_check(paused, "P%d pauses with %s down" % [device + 1, down_name])
		var held: float = _sim.bleed_left(them.actor_id)
		await _frames(120)
		_check(_sim.bleed_left(them.actor_id) == held and left - held < 0.5, "and the time holds: %.2f" % held)
		_check(not _hud(0)._down.visible and not _hud(1)._down.visible, "with no down timer behind the menu")
		await _tap(device, JOY_BUTTON_B)
		await _frames(30)
		_check(not paused and _sim.bleed_left(them.actor_id) < held, "Circle resumes and the time runs")
		_check(_hud(up)._down.visible and _hud(up).down_text().contains("is down"), "and the timer is back: %s" % _hud(up).down_text().c_escape())
		_check(me.controls_enabled and await _lies_still(fallen), "the fallen still lies still")

	# Nobody to give to.
	var wood := _count(me, "firewood")
	await _tap(up, JOY_BUTTON_DPAD_UP)
	await _frames(3)
	_check(_pack(up).visible and _gives(up) == 0, "the backpack offers no Give to the fallen")
	await _tap(up, JOY_BUTTON_B)
	_check(_count(me, "firewood") == wood and wood > 0, "set up: wood to give later")

	# Shared rest: there is nobody to ask, so it starts at once and leaves them lying.
	var left: float = _sim.bleed_left(them.actor_id)
	hour = _sim.hour_of_day()
	await _rest(up)
	_check(not _asks(0).visible and not _asks(1).visible and _passed(hour) > 0.9 and _passed(hour) < 1.3, "rest asks nobody: %.2f h" % _passed(hour))
	_check(_sim.is_downed(them.actor_id) and not _sim.is_alive(them.actor_id), "%s is still down" % down_name)
	_check(left - _sim.bleed_left(them.actor_id) < 1.0, "with their time: %.1f then %.1f" % [left, _sim.bleed_left(them.actor_id)])
	_check(me.controls_enabled and await _lies_still(fallen), "and nothing has stood them up")

	# Hand in the book they carry.
	var reeve: Villager = null
	for v: Villager in _main.villagers:
		if v.dialogue.id == "reeve":
			reeve = v
	var coin: int = _sim.coin()
	await _place(me, reeve.global_position + Vector3(0.9, 0.05, 0))
	await _tap(up, JOY_BUTTON_Y)
	await _frames(5)
	var talk: DialoguePanel = _main.dialogue_panel if up == 0 else _main.coop.dialogue_panel
	_check(talk.visible, "P%d talks to the reeve" % (up + 1))
	var offered := false
	for b: Button in talk.replies():
		if b.text.contains("Here's your book"):
			offered = true
			b.pressed.emit()
			break
	await _frames(3)
	_check(offered, "and can offer the book the fallen carries")
	talk.close()
	await _frames(3)
	_check(_sim.quest_stage(TALLY) == "returned" and _count(them, BOOK) == 0 and _count(me, BOOK) == 0, "the quest is handed in")
	_check(_sim.coin() == coin + 15, "paid once: %d" % _sim.coin())

	# Get them up; give and rest are shared again.
	_check(_sim.is_downed(them.actor_id), "%s is still waiting: %.1f s" % [down_name, _sim.bleed_left(them.actor_id)])
	await _place(me, them.global_position + Vector3(-1.4 if fallen == 1 else 1.4, 0.05, 0))
	await _button(up, JOY_BUTTON_Y, true)
	await _frames(200)
	await _button(up, JOY_BUTTON_Y, false)
	await _frames(5)
	_check(_sim.is_alive(them.actor_id) and them.controls_enabled, "%s is got up" % down_name)
	await _frames(60)
	_check(not await _lies_still(fallen), "and their pad answers again")
	await _tap(fallen, JOY_BUTTON_B)
	await _place(them, me.global_position + Vector3(1.4, 0.0, 0))
	await _tap(up, JOY_BUTTON_DPAD_UP)
	await _frames(3)
	_check(_gives(up) > 0, "Give is back")
	await _tap(up, JOY_BUTTON_B)
	hour = _sim.hour_of_day()
	await _rest(up)
	_check(_asks(fallen).visible and _passed(hour) < 0.2, "and a rest is asked again")
	await _frames(40)
	await _tap(fallen, JOY_BUTTON_A)
	await _frames(10)
	_check(_passed(hour) > 0.9 and _passed(hour) < 1.3 and me.controls_enabled and them.controls_enabled, "agreed, it passes once")
	_finished += 1
