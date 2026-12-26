extends SceneTree
## Seams of give, shared rest, downed and revive, driven by two synthetic pads: 0 is P1's, 1 is
## P2's. A partner falls, leaves or loses their pad during each of them; both answer on the same
## frame; P2 leaves holding the tally book; a save made with someone down loads again.
##   godot --headless --fixed-fps 60 -s res://tests/coop_edges.gd

## A script error ends only its coroutine, so count the sections that got to the end.
const SECTIONS := 10
const DIR := "user://coop-edges-test"
const SAVE := DIR + "/camp.ron"
const OPEN := Vector3(0, 0.05, 6)
const BESIDE := Vector3(1.4, 0.05, 6)
const APART := Vector3(8, 0.05, 6)
const TALLY := "reeves_tally"
const BOOK := "tally book"

var _failures := 0
var _finished := 0
var _frame := 0
var _main: Node3D
var _sim: SimWorld
var _p1: Player
var _p2: Player


func _initialize() -> void:
	_run.call_deferred()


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


func _key(code: Key) -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = down
		Input.parse_input_event(ev)
		await process_frame
		await process_frame


func _pad(device: int, plugged: bool) -> void:
	Input.joy_connection_changed.emit(device, plugged)
	await _frames(5)


func _boot(join := true) -> void:
	if _main != null:
		_main.free()
	_main = load("res://main.tscn").instantiate()
	_main.save_path = SAVE
	root.add_child(_main)
	await _frames(40)
	_sim = _main.sim
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)
	_main.player.global_position = OPEN
	await _frames(10)
	_p1 = _main.player
	_p2 = null
	if join:
		await _tap(1, JOY_BUTTON_START)
		await _frames(40)
		_p2 = _main.coop.second
		_check(_p2 != null, "P2 joins")
		await _place(OPEN, BESIDE)


func _place(one: Vector3, two: Vector3) -> void:
	_p1.global_position = one
	if _p2:
		_p2.global_position = two
	await _frames(10)


func _count(who: Player, item: String) -> int:
	var n := 0
	for from_pack: bool in [false, true]:
		for stack: Dictionary in _sim.stacks_for(who.actor_id, from_pack):
			if stack["name"] == item:
				n += stack["count"]
	return n


func _both(item: String) -> int:
	return _count(_p1, item) + (_count(_p2, item) if _p2 else 0)


func _panel(slot: int) -> InventoryPanel:
	return [_main.inventory_panel, _main.coop.inventory_panel][slot]


func _who(slot: int) -> Player:
	return [_p1, _p2][slot]


func _asks(slot: int) -> RestAsk:
	return [_main.rest_ask, _main.coop.rest_ask][slot]


func _gives(panel: InventoryPanel) -> int:
	return panel._rows.find_children("*", "Button", true, false).filter(
		func(b: Button): return b.text == "Give" and not b.is_queued_for_deletion()).size()


## The Give button in the row of `item`, or null.
func _give_button(panel: InventoryPanel, item: String) -> Button:
	for row in panel._rows.get_children():
		var first: Variant = row.get_child(0) if row.get_child_count() > 0 else null
		if not first is Label or not (first as Label).text.begins_with(item.capitalize() + " x"):
			continue
		for child in row.get_children():
			if child is Button and child.text == "Give":
				return child
	return null


func _open_pack(slot: int) -> void:
	if not _panel(slot).visible:
		await _tap(slot, JOY_BUTTON_DPAD_UP)
	await _frames(3)


## Presses a Give button left over from before the partner went, without rebuilding the rows.
func _press_stale_give(slot: int, item: String) -> bool:
	var b := _give_button(_panel(slot), item)
	if b:
		b.pressed.emit()
	await _frames(5)
	return b != null


func _rest(slot: int, open := true) -> void:
	var who := _who(slot)
	if open:
		_main.open_rest(who)
		await _frames(3)
		var menu: RestMenu = [_main.rest_menu, _main.coop.rest_menu][slot]
		menu._sliders["sleep"].value = 0
		menu._sliders["guard"].value = 1
	await _tap(slot, JOY_BUTTON_A)
	await _frames(3)


func _passed(since: float) -> float:
	return fposmod(_sim.hour_of_day() - since, 24.0)


func _down(who: Player) -> void:
	_sim.apply_hit(who.actor_id, 10000.0, 0.0)
	await _frames(10)


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	DirAccess.make_dir_recursive_absolute(DIR)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	await _give_falls()
	await _give_leaves()
	await _give_pad()
	await _rest_pad()
	await _rest_same_frame()
	await _rest_leaves()
	await _talk_seams()
	await _save_load_seams()
	await _both_pads_drop_in_question()
	await _solo()
	_check(_finished == SECTIONS, "all %d sections ran: %d" % [SECTIONS, _finished])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _give_falls() -> void:
	# P2 goes down: P1's stale Give moves nothing and the rows catch up.
	await _boot()
	var had := [_count(_p1, "firewood"), _count(_p2, "firewood")]
	await _open_pack(0)
	_check(_gives(_panel(0)) > 0, "set up: P1's pack offers Give")
	var stale := _give_button(_panel(0), "firewood")
	_check(stale != null, "set up: P1's firewood has a Give")
	await _down(_p2)
	_check(_sim.is_downed(_p2.actor_id), "P2 falls with the pack open")
	if stale and is_instance_valid(stale):
		stale.pressed.emit()
	await _frames(5)
	_check(_count(_p1, "firewood") == had[0] and _count(_p2, "firewood") == had[1], "moves nothing to the fallen")
	_check(_gives(_panel(0)) == 0, "and the rows no longer offer Give")
	await _tap(0, JOY_BUTTON_B)
	# P2 holding Give as P1 falls.
	await _boot()
	had = [_count(_p1, "firewood"), _count(_p2, "firewood")]
	await _open_pack(1)
	_check(_gives(_panel(1)) > 0, "set up: P2's pack offers Give")
	stale = _give_button(_panel(1), "firewood")
	_check(stale != null, "set up: P2's firewood has a Give")
	await _down(_p1)
	_check(_sim.is_downed(_p1.actor_id), "P1 falls with P2's pack open")
	if stale and is_instance_valid(stale):
		stale.pressed.emit()
	await _frames(5)
	_check(_count(_p1, "firewood") == had[0] and _count(_p2, "firewood") == had[1], "moves nothing to the fallen")
	_check(_gives(_panel(1)) == 0, "and P2's rows lose Give")
	await _tap(1, JOY_BUTTON_B)
	_finished += 1


func _give_leaves() -> void:
	await _boot()
	var had := [_count(_p1, "firewood"), _count(_p2, "firewood")]
	await _open_pack(0)
	var b := _give_button(_panel(0), "firewood")
	await _tap(1, JOY_BUTTON_START)
	await _frames(5)
	_check(_main.pause_menu.visible, "P2 pauses while P1's pack is open")
	_main.pause_menu._leave()
	await _frames(30)
	_check(_main.coop.second == null, "P2 leaves from the pause menu")
	if b and is_instance_valid(b):
		b.pressed.emit()
	await _frames(5)
	_check(_count(_p1, "firewood") == had[0], "a stale Give after leaving moves nothing")
	_check(_gives(_panel(0)) == 0, "and the rows lose Give")
	_finished += 1


func _give_pad() -> void:
	await _boot()
	var had := [_count(_p1, "firewood"), _count(_p2, "firewood")]
	await _open_pack(0)
	var stale := _give_button(_panel(0), "firewood")
	await _pad(1, false)
	_check(paused and _main.pause_menu.visible, "P2's pad going pauses the world")
	await _tap(0, JOY_BUTTON_B)
	await _frames(5)
	_check(not paused, "P1 resumes")
	if stale and is_instance_valid(stale):
		stale.pressed.emit()
	await _frames(5)
	_check(_count(_p1, "firewood") == had[0], "pressing Give while P2's pad is out moves nothing")
	_check(_gives(_panel(0)) == 0, "and the rows lose Give")
	await _pad(1, true)
	await _frames(10)
	_check(_count(_p1, "firewood") == had[0] and _count(_p2, "firewood") == had[1], "with the pad back nothing was lost")
	await _tap(0, JOY_BUTTON_B)
	_finished += 1


func _rest_pad() -> void:
	# The asked partner loses their pad: the question drops with no rest.
	await _boot()
	await _place(OPEN, APART)
	var hour: float = _sim.hour_of_day()
	await _rest(0)
	_check(_asks(0).visible and _asks(1).visible, "set up: P1's rest asks P2")
	await _pad(1, false)
	_check(paused and not _asks(0).visible and not _asks(1).visible, "P2's pad going drops the question")
	await _tap(0, JOY_BUTTON_B)
	await _frames(5)
	_check(not paused and _p1.controls_enabled and _passed(hour) < 0.2, "P1 resumes with the controls and no time passed")
	await _pad(1, true)
	await _frames(20)
	_check(_p2 and _p2.controls_enabled, "P2 is back with the controls")
	await _rest(0)
	await _frames(40)
	await _tap(1, JOY_BUTTON_A)
	await _frames(10)
	_check(_passed(hour) > 0.9 and _passed(hour) < 1.3, "and a rest asked again passes once")
	# The asker loses their pad: the world stops; the question holds until they are back.
	await _boot()
	await _place(OPEN, APART)
	hour = _sim.hour_of_day()
	await _rest(0)
	await _frames(40)
	await _pad(0, false)
	_check(paused and _asks(0).visible and _asks(1).visible, "P1's pad going holds the question paused")
	var held: float = _passed(hour)
	await _frames(60)
	_check(_passed(hour) == held, "and no time passes while paused")
	await _pad(0, true)
	await _frames(20)
	_check(not paused and _asks(0).visible and _asks(1).visible, "P1's pad back resumes the question")
	await _tap(1, JOY_BUTTON_A)
	await _frames(10)
	_check(_passed(hour) > 0.9 and _passed(hour) < 1.5, "P2's Cross agrees after it: %.2f h" % _passed(hour))
	_check(_p1.controls_enabled and _p2.controls_enabled, "and both have their controls")
	_finished += 1


func _rest_same_frame() -> void:
	# P1 asks P2; after the arming time both press at once, in each order.
	var hour: float = 0.0
	for cross_first: bool in [true, false]:
		await _boot()
		await _place(OPEN, APART)
		hour = _sim.hour_of_day()
		await _rest(0)
		await _frames(40)
		var events: Array = []
		var order: Array = [[1, JOY_BUTTON_A], [0, JOY_BUTTON_B]] if cross_first else [[0, JOY_BUTTON_B], [1, JOY_BUTTON_A]]
		for entry: Array in order:
			var ev := InputEventJoypadButton.new()
			ev.device = entry[0]
			ev.button_index = entry[1]
			ev.pressed = true
			events.append(ev)
		for ev: InputEvent in events:
			Input.parse_input_event(ev)
		await _frames(3)
		await _button(1, JOY_BUTTON_A, false)
		await _button(0, JOY_BUTTON_B, false)
		await _frames(10)
		var passed := _passed(hour)
		var rested := passed > 0.9 and passed < 1.3
		_check((rested if cross_first else passed < 0.2), "both answer on one frame, %s first: %.2f h" % ["Cross" if cross_first else "Circle", passed])
		_check(not _asks(0).visible and not _asks(1).visible and _p1.controls_enabled and _p2.controls_enabled,
				"and neither is left stuck")
	# Both open rest and confirm on the same frame: one question, one rest at most.
	await _boot()
	await _place(OPEN, APART)
	hour = _sim.hour_of_day()
	_main.open_rest(_p1)
	_main.open_rest(_p2)
	await _frames(3)
	[_main.rest_menu, _main.coop.rest_menu][0]._sliders["sleep"].value = 0
	[_main.rest_menu, _main.coop.rest_menu][1]._sliders["sleep"].value = 0
	[_main.rest_menu, _main.coop.rest_menu][0]._sliders["guard"].value = 1
	[_main.rest_menu, _main.coop.rest_menu][1]._sliders["guard"].value = 1
	for device in [0, 1]:
		var ev := InputEventJoypadButton.new()
		ev.device = device
		ev.button_index = JOY_BUTTON_A
		ev.pressed = true
		Input.parse_input_event(ev)
	await _frames(3)
	await _button(0, JOY_BUTTON_A, false)
	await _button(1, JOY_BUTTON_A, false)
	await _frames(10)
	_check((_asks(0).visible and _asks(1).visible and _asks(0).text().begins_with("Waiting")) or
			(_asks(1).visible and _asks(0).visible and _asks(1).text().begins_with("Waiting")),
			"two answers at once open one question")
	_check(_passed(hour) < 0.2, "with no time passed")
	await _frames(40)
	if _asks(1).text().begins_with("Player 1 asks"):
		await _tap(1, JOY_BUTTON_A)
	else:
		await _tap(0, JOY_BUTTON_A)
	await _frames(10)
	_check(_passed(hour) > 0.9 and _passed(hour) < 1.3 and _p1.controls_enabled and _p2.controls_enabled,
		"and agreeing settles it once: %.2f h, %s / %s, %s %s" % [_passed(hour), _asks(0).text(), _asks(1).text(), _p1.controls_enabled, _p2.controls_enabled])
	_finished += 1


func _rest_leaves() -> void:
	# P2 asked P1 and leaves.
	await _boot()
	await _place(OPEN, APART)
	var hour: float = _sim.hour_of_day()
	await _rest(1)
	_check(_asks(0).visible and _asks(1).visible, "set up: P2 asks P1")
	_main.coop.leave()
	await _frames(30)
	_check(_main.coop.second == null and not _asks(0).visible and _p1.controls_enabled and _passed(hour) < 0.2,
			"the asker leaving drops the question and frees P1")
	_finished += 1


func _talk_seams() -> void:
	# P2 talks; P1 falls; P2 can still close the talk and the fallen lies still.
	await _boot()
	_main.talk_to(_main.villagers[0], _p2)
	await _frames(5)
	_check(_main.coop.dialogue_panel.visible, "set up: P2 talks")
	await _down(_p1)
	_check(_sim.is_downed(_p1.actor_id) and _main.coop.dialogue_panel.visible, "P1 falls mid-talk and P2's talk stays")
	await _tap(1, JOY_BUTTON_B)
	await _frames(5)
	_check(not _main.coop.dialogue_panel.visible and _p2.controls_enabled, "P2 closes it and has the controls")
	# P1 talks; P2 falls; P1 can close the talk.
	await _boot()
	_main.talk_to(_main.villagers[0], _p1)
	await _frames(5)
	await _down(_p2)
	_check(_sim.is_downed(_p2.actor_id) and _main.dialogue_panel.visible, "P2 falls mid-talk and P1's talk stays")
	await _tap(0, JOY_BUTTON_B)
	await _frames(5)
	_check(not _main.dialogue_panel.visible and _p1.controls_enabled, "P1 closes it and has the controls")
	# P1 talks; P2 leaves from the pause menu; P1 finishes the talk alone.
	await _boot()
	_main.talk_to(_main.villagers[0], _p1)
	await _frames(5)
	await _tap(1, JOY_BUTTON_START)
	await _frames(5)
	_check(_main.pause_menu.visible, "P2 pauses while P1 talks")
	_main.pause_menu._leave()
	await _frames(30)
	_check(_main.coop.second == null and _main.dialogue_panel.visible, "P2 leaves mid-talk")
	await _tap(0, JOY_BUTTON_B)
	await _frames(5)
	_check(not _main.dialogue_panel.visible and _p1.controls_enabled, "P1 closes the talk and plays on")
	# P2 talks; P2's pad goes; the talk ends and the pad returns to their controls.
	await _boot()
	_main.talk_to(_main.villagers[0], _p2)
	await _frames(5)
	await _pad(1, false)
	_check(paused and not _main.coop.dialogue_panel.visible, "P2's pad going ends their talk")
	await _tap(0, JOY_BUTTON_B)
	await _frames(5)
	await _pad(1, true)
	await _frames(20)
	_check(not paused and _p2 and _p2.controls_enabled and not _main.coop.dialogue_panel.visible, "and with it back P2 plays on")
	_finished += 1


func _save_load_seams() -> void:
	# Save with P2 down, then load it again through F9.
	await _boot()
	await _place(OPEN, BESIDE)
	await _down(_p2)
	_sim.bleed(10.0)
	await _key(KEY_F5)
	var left: float = _sim.bleed_left(_p2.actor_id)
	await _key(KEY_F9)
	await _frames(30)
	_check(_sim.is_downed(_p2.actor_id) and absf(_sim.bleed_left(_p2.actor_id) - left) < 1.0,
			"a save with P2 down loads them down with their time")
	# Save with P2's pad out, after a load they are still the one waiting.
	await _boot()
	await _place(OPEN, BESIDE)
	await _open_pack(1)
	var had := [_count(_p1, "firewood"), _count(_p2, "firewood")]
	await _pad(1, false)
	_check(paused and _main.pause_menu.visible, "P2's pad going pauses for the save")
	_main.pause_menu._save()
	await _frames(10)
	_check(not paused and _main.coop.second != null and _main.coop.second.input.lost, "saved and resumed with P2's pad still out")
	await _tap(0, JOY_BUTTON_B)
	await _frames(5)
	await _key(KEY_F9)
	await _frames(30)
	_check(_main.coop.second != null and _main.coop.second.input.lost, "F9 with their pad still out keeps them waiting")
	await _pad(1, true)
	await _frames(20)
	_check(_sim.is_alive(_p2.actor_id) and _p2.controls_enabled, "their pad back brings them in")
	_check(_count(_p1, "firewood") == had[0] and _count(_p2, "firewood") == had[1], "with nothing lost or doubled")
	# P2 down leaves, P1 saves and loads alone, P2 comes back down with the time they had.
	await _boot()
	await _place(OPEN, BESIDE)
	await _down(_p2)
	left = _sim.bleed_left(_p2.actor_id)
	_main.coop.leave()
	await _frames(30)
	var hour: float = _sim.hour_of_day()
	await _rest(0)
	_check(_passed(hour) > 0.9 and not _asks(0).visible, "with the fallen one gone, P1 rests at once")
	await _key(KEY_F5)
	await _key(KEY_F9)
	await _frames(30)
	await _tap(1, JOY_BUTTON_START)
	await _frames(40)
	_p2 = _main.coop.second
	_check(_p2 != null and _sim.is_downed(_p2.actor_id) and absf(_sim.bleed_left(_p2.actor_id) - left) < 2.0,
			"and P2 rejoins still down with their time: %.1f then %.1f" % [left, _sim.bleed_left(_p2.actor_id)])
	# A load while a rest question is open shuts it without resting or stranding either.
	await _boot()
	await _place(OPEN, APART)
	await _key(KEY_F5)
	hour = _sim.hour_of_day()
	await _rest(0)
	_check(_asks(0).visible and _asks(1).visible, "set up: a question is open at the load")
	_check(_main.load_game(), "the load runs")
	await _frames(20)
	_check(not _asks(0).visible and not _asks(1).visible, "which shuts both halves of the question")
	_check(_p1.controls_enabled and _p2 and _p2.controls_enabled, "and gives both their controls")
	_check(not _sim.rest_offer_holds() and _passed(hour) < 0.2, "with no rest")
	# P2 leaves holding the quest item; the party keeps it and can hand it in.
	await _boot()
	_sim.start_quest(TALLY)
	_sim.report_event("talk", "innkeeper", 1)
	_sim.report_event("reach", "bandit_camp", 1)
	_sim.report_event("reach", "bandit_chest", 1)
	await _frames(5)
	if _count(_p1, BOOK) > 0:
		_check(_sim.give(_p1.actor_id, _p2.actor_id, false, BOOK, 1) > 0, "set up: the one book goes to P2")
	else:
		_sim.pick_up_for(_p2.actor_id, 9000, BOOK)
	await _frames(5)
	_check(_sim.quest_stage(TALLY) == "found" and _count(_p2, BOOK) == 1 and _count(_p1, BOOK) == 0, "set up: P2 holds the one book")
	await _tap(1, JOY_BUTTON_START)
	await _frames(5)
	_main.pause_menu._leave()
	await _frames(30)
	_p2 = null
	_check(_main.coop.second == null and _count(_p1, BOOK) == 1 and _sim.owned("tally book") == 1,
			"P2 leaves by the menu holding the book, and it stays with the party: second=%s, p1=%d, owned=%d, stage=%s" % [_main.coop.second, _count(_p1, BOOK), _sim.owned("tally book"), _sim.quest_stage(TALLY)])
	var reeve: Villager = null
	for villager: Villager in _main.villagers:
		if villager.dialogue.id == "reeve":
			reeve = villager
	await _place(reeve.global_position + Vector3(0.9, 0.05, 0), OPEN)
	await _tap(0, JOY_BUTTON_Y)
	await _frames(5)
	var talk: DialoguePanel = _main.dialogue_panel
	var offered := false
	for btn: Button in talk.replies():
		if btn.text.contains("Here's your book"):
			offered = true
			btn.pressed.emit()
			break
	await _frames(5)
	_check(offered and _sim.quest_stage(TALLY) == "returned" and _sim.owned("tally book") == 0, "and P1 hands it in")
	talk.close()
	_finished += 1


func _both_pads_drop_in_question() -> void:
	await _boot()
	await _place(OPEN, APART)
	var hour: float = _sim.hour_of_day()
	await _rest(0)
	_check(_asks(0).visible and _asks(1).visible, "set up: a question is open")
	await _pad(0, false)
	await _pad(1, false)
	_check(paused and not _asks(0).visible and not _asks(1).visible, "both pads gone: paused and no question")
	_check(_main.pause_menu._notice.text.contains("Reconnect controller 1") or _main.pause_menu._notice.text.contains("P1"), "the pause menu asks for pads: %s" % _main.pause_menu._notice.text.c_escape())
	await _pad(1, true)
	await _pad(0, true)
	await _frames(5)
	var notice: String = _main.pause_menu._notice.text
	_check(notice.contains("Player 1: press L1") and notice.contains("Player 2: press R1"), "both are asked to claim: %s" % notice.c_escape())
	await _tap(1, JOY_BUTTON_RIGHT_SHOULDER)
	await _tap(0, JOY_BUTTON_LEFT_SHOULDER)
	await _frames(20)
	_check(not paused and _p1.input.device == 0 and _p2.input.device == 1, "each claim binds its own pad")
	_check(_passed(hour) < 0.2 and _p1.controls_enabled and _p2.controls_enabled, "resumed with no rest and both controls")
	for i in 2:
		var from := [_p1.global_position, _p2.global_position]
		var ev := InputEventJoypadMotion.new()
		ev.device = i
		ev.axis = JOY_AXIS_LEFT_X
		ev.axis_value = 1.0
		Input.parse_input_event(ev)
		await _frames(30)
		ev = InputEventJoypadMotion.new()
		ev.device = i
		ev.axis = JOY_AXIS_LEFT_X
		ev.axis_value = 0.0
		Input.parse_input_event(ev)
		await _frames(20)
		var mine: Player = [_p1, _p2][i]
		var other: Player = [_p1, _p2][1 - i]
		_check(Vector2(mine.global_position.x - from[i].x, mine.global_position.z - from[i].z).length() > 0.5 and
				Vector2(other.global_position.x - from[1 - i].x, other.global_position.z - from[1 - i].z).length() < 0.3,
				"pad %d drives P%d alone" % [i, i + 1])
	_finished += 1


func _solo() -> void:
	await _boot(false)
	await _tap(0, JOY_BUTTON_DPAD_UP)
	_check(_main.inventory_panel.visible and _gives(_main.inventory_panel) == 0, "solo: the backpack offers no Give")
	await _tap(0, JOY_BUTTON_B)
	var hour: float = _sim.hour_of_day()
	_main.open_rest(_p1)
	await _frames(3)
	_main.rest_menu._sliders["sleep"].value = 0
	_main.rest_menu._sliders["guard"].value = 1
	await _tap(0, JOY_BUTTON_A)
	await _frames(5)
	_check(_passed(hour) > 0.9 and not _main.rest_ask.visible and _p1.controls_enabled, "solo: rest starts at once")
	_check(_main.save_game(), "solo: saves")
	var wood := _count(_p1, "firewood")
	_check(_main.load_game(), "solo: loads")
	await _frames(10)
	_check(_count(_p1, "firewood") == wood, "solo: keeps their kit")
	_main.sim.apply_hit(_p1.actor_id, 10000.0, 0.0)
	await _frames(10)
	_check(not _sim.is_downed(_p1.actor_id) and _main.hud.down_text() == "", "solo: nobody goes down")
	await _frames(130)
	_check(_sim.is_alive(_p1.actor_id), "solo: defeat is as before")
	_finished += 1
