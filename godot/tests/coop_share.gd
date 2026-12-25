extends SceneTree
## Giving things to the partner and agreeing to rest, driven by two synthetic pads alone: 0 is
## P1's, 1 is P2's.
##   godot --headless --fixed-fps 60 -s res://tests/coop_share.gd

## A script error ends only its coroutine, so count the sections that got to the end.
const SECTIONS := 7
const OPEN := Vector3(0, 0.05, 6)

var _failures := 0
var _finished := 0
var _frame := 0
var _main: Node3D
var _sim: SimWorld
var _p1: Player
var _p2: Player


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


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	_main = load("res://main.tscn").instantiate()
	_main.save_path = "user://coop-share-test.ron"
	root.add_child(_main)
	await _frames(60)
	_sim = _main.sim
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)
	_p1 = _main.player
	_p1.global_position = OPEN
	await _frames(10)
	await _check_solo()
	await _tap(1, JOY_BUTTON_START)
	await _frames(60)
	_p2 = _main.coop.second
	_check(_p2 != null, "P2 joins")
	await _check_give()
	await _check_full()
	await _check_agree()
	await _check_decline()
	await _check_lapse()
	await _check_leave()
	_check(_finished == SECTIONS, "all %d sections ran: %d" % [SECTIONS, _finished])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _count(who: Player, item: String) -> int:
	var n := 0
	for stack: Dictionary in _sim.stacks_for(who.actor_id, false) + _sim.stacks_for(who.actor_id, true):
		if stack["name"] == item:
			n += stack["count"]
	return n


func _place(one: Vector3, two: Vector3) -> void:
	_p1.global_position = one
	_p2.global_position = two
	await _frames(10)


func _panel(slot: int) -> InventoryPanel:
	return [_main.inventory_panel, _main.coop.inventory_panel][slot]


## Walks `slot`'s ring to the Give button of the first row of `item` and presses Cross.
func _give(slot: int, item: String) -> bool:
	var panel := _panel(slot)
	if not panel.visible:
		await _tap(slot, JOY_BUTTON_DPAD_UP)
	for i in 30:
		await _tap(slot, JOY_BUTTON_DPAD_UP)
	for row in 30:
		for column in 3:
			var at := panel.focus.current as Button
			if at and at.text == "Give" and (at.get_parent().get_child(0) as Label).text.begins_with(item.capitalize() + " x"):
				await _tap(slot, JOY_BUTTON_A)
				return true
			await _tap(slot, JOY_BUTTON_DPAD_RIGHT)
		for column in 3:
			await _tap(slot, JOY_BUTTON_DPAD_LEFT)
		await _tap(slot, JOY_BUTTON_DPAD_DOWN)
	return false


func _gives() -> int:
	return _main.inventory_panel._rows.find_children("*", "Button", true, false).filter(func(b: Button): return b.text == "Give").size()


func _check_solo() -> void:
	await _tap(0, JOY_BUTTON_DPAD_UP)
	_check(_main.inventory_panel.visible and _gives() == 0, "alone, the backpack offers nothing to give")
	await _tap(0, JOY_BUTTON_B)
	var hour: float = _sim.hour_of_day()
	_main.open_rest()
	_main.rest_menu._sliders["sleep"].value = 0
	_main.rest_menu._sliders["guard"].value = 1
	await _tap(0, JOY_BUTTON_A)
	_check(fposmod(_sim.hour_of_day() - hour, 24.0) > 0.9 and not _main.rest_ask.visible and _p1.controls_enabled, "alone, rest starts at once")
	_finished += 1


func _check_give() -> void:
	await _place(OPEN, OPEN + Vector3(6, 0, 0))
	var had := [_count(_p1, "firewood"), _count(_p2, "firewood")]
	_check(await _give(0, "firewood"), "P1's pad reaches Give")
	_check(_count(_p1, "firewood") == had[0] and _main.hud.message_text().contains("too far"), "6 m off nothing moves: %s" % _main.hud.message_text())
	_check(_panel(0)._note.text == _main.hud.message_text(), "and the backpack says so itself")
	await _place(OPEN, OPEN + Vector3(2, 0, 0))
	_check(await _give(0, "firewood"), "and again beside them")
	_check(_count(_p1, "firewood") == 0 and _count(_p2, "firewood") == had[0] + had[1], "the stack crosses: %d and %d" % [_count(_p1, "firewood"), _count(_p2, "firewood")])
	_check(_main.hud.message_text().contains("You give") and _main.coop.message_text().contains("gives you firewood x%d" % had[0]), "both are told: %s / %s" % [_main.hud.message_text(), _main.coop.message_text()])
	_check(_panel(0).visible and _panel(0).focus.current != null, "with a ring left in the backpack")
	await _tap(0, JOY_BUTTON_B)
	# The other way, with both backpacks open: the receiver's rows follow.
	await _tap(0, JOY_BUTTON_DPAD_UP)
	_check(await _give(1, "firewood"), "P2 gives some back")
	var back := _count(_p1, "firewood")
	_check(back > 0 and back + _count(_p2, "firewood") == had[0] + had[1], "one stack of theirs comes across: %d" % back)
	var shown := _panel(0)._rows.find_children("*", "Label", true, false).filter(func(l: Label): return l.text.begins_with("Firewood"))
	_check(shown.size() > 0, "and P1's open backpack shows it")
	await _tap(0, JOY_BUTTON_B)
	await _tap(1, JOY_BUTTON_B)
	_finished += 1


func _check_full() -> void:
	# Ground pickups until P2 can take no more.
	var id := 2000
	while _sim.pick_up_for(_p2.actor_id, id, "firewood"):
		id += 1
	var mine := _count(_p1, "firewood")
	var theirs := _count(_p2, "firewood")
	_check(await _give(0, "firewood"), "Give to a full partner")
	_check(_count(_p1, "firewood") == mine and _count(_p2, "firewood") == theirs, "moves and loses nothing")
	_check(_main.hud.message_text().contains("no room"), "and says why: %s" % _main.hud.message_text())
	# Room for one or two: what fits goes, the rest stays.
	await _tap(0, JOY_BUTTON_B)
	_check(_sim.drop_item_for(_p2.actor_id, false, "firewood", 1) or _sim.drop_item_for(_p2.actor_id, true, "firewood", 1), "P2 throws one away")
	theirs = _count(_p2, "firewood")
	var all := mine + theirs
	_check(await _give(0, "firewood"), "Give again")
	var moved := _count(_p2, "firewood") - theirs
	_check(moved >= 1 and moved < mine and _count(_p1, "firewood") + _count(_p2, "firewood") == all, "only what fits goes: %d of %d" % [moved, mine])
	_check(_main.hud.message_text().contains("left:"), "and the giver is told what stayed: %s" % _main.hud.message_text())
	await _tap(0, JOY_BUTTON_B)
	_finished += 1


## `slot` chooses one hour on guard and presses Cross on the slider.
func _ask(slot: int) -> void:
	var who: Player = [_p1, _p2][slot]
	_main.open_rest(who)
	await _frames(3)
	var menu: RestMenu = [_main.rest_menu, _main.coop.rest_menu][slot]
	menu._sliders["sleep"].value = 0
	menu._sliders["guard"].value = 1
	await _tap(slot, JOY_BUTTON_A)


func _asks(slot: int) -> RestAsk:
	return [_main.rest_ask, _main.coop.rest_ask][slot]


func _passed(since: float) -> float:
	return fposmod(_sim.hour_of_day() - since, 24.0)


func _neither_asked() -> bool:
	return not _asks(0).visible and not _asks(1).visible and _p1.controls_enabled and _p2.controls_enabled


func _check_agree() -> void:
	await _place(OPEN, OPEN + Vector3(8, 0, 0))
	for slot in 2:
		# The other is busy in their backpack when asked.
		await _tap(1 - slot, JOY_BUTTON_DPAD_UP)
		var hour: float = _sim.hour_of_day()
		await _ask(slot)
		_check(_asks(0).visible and _asks(1).visible and not _p1.controls_enabled and not _p2.controls_enabled, "P%d's rest asks the other" % (slot + 1))
		_check(not _panel(1 - slot).visible and _asks(1 - slot).text().contains("1 h on guard"), "who sees the plan: %s" % _asks(1 - slot).text())
		# At once: a jump already on its way is no answer.
		await _tap(1 - slot, JOY_BUTTON_A)
		await _frames(40)
		await _tap(slot, JOY_BUTTON_A)
		_check(_passed(hour) < 0.2 and _asks(1 - slot).visible, "no time passes on an early press or the asker's own")
		await _tap(1 - slot, JOY_BUTTON_A)
		await _frames(10)
		_check(_passed(hour) > 0.9 and _passed(hour) < 1.3, "their Cross rests one hour, once: %.2f" % _passed(hour))
		_check(_neither_asked() and _p1.is_on_floor() and _p2.is_on_floor(), "both get the controls back without a jump")
		_check(_main.hud.message_text().contains("You rest") and _main.coop.message_text().contains("You rest"), "both are told")
	_finished += 1


func _check_decline() -> void:
	for slot in 2:
		for by in [slot, 1 - slot]:
			var hour: float = _sim.hour_of_day()
			await _ask(slot)
			await _frames(40)
			await _tap(by, JOY_BUTTON_B)
			_check(_passed(hour) < 0.2 and _neither_asked(), "P%d asks and P%d's Circle calls it off" % [slot + 1, by + 1])
			var other: Hud = [_main.hud, _main.coop.hud][1 - by]
			_check(other.message_text().contains("is off"), "and the other is told: %s" % other.message_text())
	_finished += 1


func _check_lapse() -> void:
	var hour: float = _sim.hour_of_day()
	# A blow to the one asked.
	await _ask(0)
	_p2.hurt.emit("hit")
	await _frames(3)
	_check(_neither_asked() and _passed(hour) < 0.2, "a blow to the one asked ends it")
	# A blow that is blocked does not.
	await _ask(0)
	_p2.hurt.emit("block")
	await _frames(3)
	_check(_asks(1).visible, "a blocked one does not")
	await _tap(0, JOY_BUTTON_B)
	# An enemy coming close.
	await _ask(1)
	var id: int = _sim.spawn("bandit")
	_sim.set_position(id, _p1.global_position + Vector3(5, 0, 0))
	await _frames(3)
	_check(_neither_asked() and _passed(hour) < 0.2 and _main.hud.message_text().contains("enemies"), "so does an enemy coming close: %s" % _main.hud.message_text())
	_sim.despawn(id)
	# A talking partner is not asked.
	var reeve: Villager = _main.villagers[0]
	_main.talk_to(reeve, _p2)
	await _frames(3)
	await _ask(0)
	_check(not _asks(0).visible and not _asks(1).visible and _main.coop.dialogue_panel.visible and _p1.controls_enabled, "one who is talking is left to it")
	_main.close_talk(_p2)
	_finished += 1


func _check_leave() -> void:
	var hour: float = _sim.hour_of_day()
	await _ask(0)
	_main.coop.leave()
	await _frames(60)
	_check(not _main.rest_ask.visible and _p1.controls_enabled and _passed(hour) < 0.2, "the one asked leaving ends it with no rest")
	await _ask(0)
	await _frames(5)
	_check(_passed(hour) > 0.9 and not _main.rest_ask.visible and _p1.controls_enabled, "and alone again, rest starts at once")
	_finished += 1
