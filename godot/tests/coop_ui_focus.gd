extends SceneTree
## Each half's HUD, backpack and journal, driven by synthetic pads alone: 0 is P1's, 1 is P2's.
##   godot --headless --fixed-fps 60 -s res://tests/coop_ui_focus.gd

## A script error ends only its coroutine, so count the sections that got to the end.
const SECTIONS := 18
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


func _stick(device: int, axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = device
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)
	await process_frame
	await process_frame


func _mouse(at: Vector2, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = down
	ev.position = at
	ev.global_position = at
	root.push_input(ev, true)
	await process_frame


## Whether `device` can walk `who` while the other's panel is up.
func _walks(device: int, who: Player) -> bool:
	who.global_position = OPEN + Vector3(device * 4.0, 0, 0)
	await _frames(10)
	var from := who.global_position
	await _stick(device, JOY_AXIS_LEFT_X, 1.0)
	await _frames(20)
	await _stick(device, JOY_AXIS_LEFT_X, 0.0)
	return who.global_position.distance_to(from) > 0.5


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	_main = load("res://main.tscn").instantiate()
	_main.save_path = "user://coop-ui-test.ron"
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
	await _check_huds()
	await _check_inventory()
	await _check_both_open()
	await _check_journal()
	await _check_hurt_and_lost()
	await _check_full_pack()
	await _check_other_pad_and_menus()
	await _check_other_mouse_and_help()
	await _check_cook()
	await _check_rest()
	await _check_dialogue()
	await _check_pause()
	await _check_stacked()
	await _check_lost_pad()
	await _check_leave()
	await _check_leave_without_a_pad()
	await _check_timeout_under_menu()
	_check(_finished == SECTIONS, "all %d sections ran: %d" % [SECTIONS, _finished])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


## Where `control` is drawn on screen.
func _drawn(control: Control) -> Rect2:
	return control.get_global_transform() * Rect2(Vector2.ZERO, control.size)


## What of `control` can be seen: a list scrolls its rows out of sight.
func _on_show(control: Control) -> Rect2:
	var rect := _drawn(control)
	var parent := control.get_parent()
	while parent is Control:
		if parent is ScrollContainer:
			rect = rect.intersection(_drawn(parent))
		parent = parent.get_parent()
	return rect


func _inside(layer: CanvasLayer, slot: int) -> bool:
	var half: Rect2 = _main.split_screen.view(slot).get_global_rect().grow(1.0)
	var shown := layer.find_children("*", "Control", true, false).filter(
		func(c: Control): return c.is_visible_in_tree() and (c is Label or c is Button or c is Bar or c is PanelContainer) and c.size.x > 0.0)
	var out := shown.filter(func(c: Control): return _on_show(c).has_area() and not half.encloses(_on_show(c)))
	for c: Control in out:
		print("outside half ", slot, ": ", c.get_class(), " ", _drawn(c))
	return not shown.is_empty() and out.is_empty()


func _check_solo() -> void:
	var half: HalfRoot = _main.hud.get_child(0)
	_check(half.scale == Vector2.ONE and half.size == half.get_viewport_rect().size, "alone, the HUD has the whole screen unscaled")
	root.size = Vector2i(1024, 768)
	await _frames(5)
	var hud: Hud = _main.hud
	_check(hud._target_box.offset_top == 24.0 and hud._tracker.autowrap_mode == TextServer.AUTOWRAP_OFF, "and in a small window it is laid out as before")
	root.size = Vector2i(1920, 1080)
	await _frames(5)
	await _tap(0, JOY_BUTTON_DPAD_UP)
	await _frames(5)
	_check(_main.inventory_panel.visible and hud._help.modulate.a == 1.0, "alone, the key help stays up under the backpack, as before")
	await _tap(0, JOY_BUTTON_B)
	_finished += 1


func _check_huds() -> void:
	var one: Hud = _main.hud
	var two: Hud = _main.coop.hud
	_check(two != null and two != one and two.player == _p2, "P2 has a HUD of their own")
	_check(_inside(one, 0), "P1's HUD is inside the left half")
	_check(_inside(two, 1), "P2's HUD is inside the right half")
	_check(two._label.text.contains(_sim.inventory_text_for(_p2.actor_id)) and two._help.text == Glyphs.pad_help(true), "and reads P2's pack, with no offer to save or rest")
	# The chord the help names goes through Options, which must not open the menu.
	await _button(1, JOY_BUTTON_START, true)
	await _tap(1, JOY_BUTTON_A)
	await _button(1, JOY_BUTTON_START, false)
	_check(not two._help.visible and one._help.visible and not _main.pause_menu.visible and not paused, "Options+Cross hides P2's help alone, with no menu")
	_finished += 1


func _check_inventory() -> void:
	var panel: InventoryPanel = _main.coop.inventory_panel
	_sim.pick_up_for(_p2.actor_id, 900, "bread")
	await _tap(1, JOY_BUTTON_DPAD_UP)
	await _frames(5)
	_check(panel.visible and not _main.inventory_panel.visible and not _p2.controls_enabled and _p1.controls_enabled, "P2's inventory holds P2 alone")
	_check(_inside(panel, 1), "inside P2's half")
	_check(_main.coop.hud._help.modulate.a == 0.0 and _main.hud._help.modulate.a == 1.0, "with P2's key help out from under it")
	var first := panel.focus.current
	_check(first != null and first.has_theme_stylebox_override("normal"), "with a button ringed: %s" % (first.text if first else "none"))
	await _tap(1, JOY_BUTTON_DPAD_RIGHT)
	var second := panel.focus.current
	_check(second != first and not first.has_theme_stylebox_override("normal"), "D-pad moves it: %s" % second.text)
	await _tap(1, JOY_BUTTON_DPAD_DOWN)
	_check(panel.visible and panel.focus.current != second, "D-pad down moves on and opens no journal")
	await _tap(1, JOY_BUTTON_DPAD_UP)
	_check(panel.visible, "D-pad up moves back and does not close")
	var at := panel.focus.current
	await _stick(1, JOY_AXIS_LEFT_Y, 1.0)
	await _stick(1, JOY_AXIS_LEFT_Y, 0.9)
	_check(panel.focus.current != at, "the left stick moves it too")
	await _stick(1, JOY_AXIS_LEFT_Y, 0.0)
	await _stick(1, JOY_AXIS_LEFT_Y, -1.0)
	await _stick(1, JOY_AXIS_LEFT_Y, 0.0)
	_check(panel.focus.current == at, "one step for each push")
	var mine: Array = _sim.stacks_for(_p2.actor_id, false) + _sim.stacks_for(_p2.actor_id, true)
	var theirs: Array = _sim.stacks(false) + _sim.stacks(true)
	_check(panel.focus.current != panel._pack_button, "on a stack's button")
	while panel.focus.current.text != "Drop":
		await _tap(1, JOY_BUTTON_DPAD_RIGHT)
	await _tap(1, JOY_BUTTON_A)
	_check(_sim.stacks_for(_p2.actor_id, false) + _sim.stacks_for(_p2.actor_id, true) != mine, "Cross drops from P2's own")
	_check(_sim.stacks(false) + _sim.stacks(true) == theirs, "and nothing of P1's")
	_check(panel.focus.current != null and panel.focus.current.is_inside_tree(), "a ring is left after the rows are rebuilt")
	_check(await _walks(0, _p1), "P1 walks on meanwhile")
	await _tap(0, JOY_BUTTON_B)
	_check(panel.visible, "P1's Circle leaves it open")
	await _tap(1, JOY_BUTTON_B)
	_check(not panel.visible and _p2.controls_enabled, "Circle closes it")
	_finished += 1


func _check_both_open() -> void:
	var one: InventoryPanel = _main.inventory_panel
	var two: InventoryPanel = _main.coop.inventory_panel
	await _tap(0, JOY_BUTTON_DPAD_UP)
	await _tap(1, JOY_BUTTON_DPAD_UP)
	await _frames(5)
	_check(one.visible and two.visible and _inside(one, 0) and _inside(two, 1), "both inventories open, each in its half")
	var held := two.focus.current
	var moved := one.focus.current
	await _tap(0, JOY_BUTTON_DPAD_DOWN)
	_check(one.focus.current != moved and two.focus.current == held, "P1's D-pad moves P1's ring alone")
	await _tap(0, JOY_BUTTON_B)
	_check(not one.visible and two.visible and _p1.controls_enabled and not _p2.controls_enabled, "P1 closes theirs and P2's stays")
	await _tap(1, JOY_BUTTON_B)
	_finished += 1


func _check_journal() -> void:
	var panel: JournalPanel = _main.coop.journal_panel
	_sim.start_quest("cold_hearth")
	await _tap(1, JOY_BUTTON_DPAD_DOWN)
	await _frames(5)
	_check(panel.visible and not _main.journal_panel.visible and not _p2.controls_enabled and _p1.controls_enabled, "P2's journal holds P2 alone")
	_check(_inside(panel, 1) and panel.focus.current != null, "inside P2's half, with a button ringed")
	_check(await _walks(0, _p1), "P1 walks on meanwhile")
	await _tap(1, JOY_BUTTON_B)
	await _tap(0, JOY_BUTTON_DPAD_DOWN)
	await _frames(5)
	_check(_main.journal_panel.visible and not panel.visible and _inside(_main.journal_panel, 0), "P1's opens in the left half")
	_check(await _walks(1, _p2), "P2 walks on meanwhile")
	var close: Button = _main.journal_panel.focus.current
	while close.text != "Close":
		await _tap(0, JOY_BUTTON_DPAD_DOWN)
		close = _main.journal_panel.focus.current
	await _tap(0, JOY_BUTTON_A)
	_check(not _main.journal_panel.visible and _p1.controls_enabled, "Cross on Close closes it")
	_finished += 1


func _check_hurt_and_lost() -> void:
	var journal: JournalPanel = _main.coop.journal_panel
	var pack: InventoryPanel = _main.coop.inventory_panel
	await _tap(1, JOY_BUTTON_DPAD_DOWN)
	_p1.hurt.emit("hit")
	_check(journal.visible, "a blow to P1 leaves P2 reading")
	_p2.hurt.emit("hit")
	_check(not journal.visible and _p2.controls_enabled, "a blow to P2 shuts P2's journal")
	await _tap(1, JOY_BUTTON_DPAD_UP)
	Input.joy_connection_changed.emit(1, false)
	await _frames(5)
	_check(not pack.visible and not _p2.controls_enabled, "a lost pad shuts P2's inventory")
	Input.joy_connection_changed.emit(1, true)
	await _frames(5)
	_check(_p2.controls_enabled, "and the pad's return gives the controls back")
	_finished += 1


## The labels and bars of `hud` that are drawn outside its half, or over one another.
func _misplaced(hud: Hud, slot: int) -> Array:
	var half: Rect2 = _main.split_screen.view(slot).get_global_rect().grow(1.0)
	var shown := hud.find_children("*", "Control", true, false).filter(
		func(c: Control): return c.is_visible_in_tree() and (c is Label and c.text != "" and c.modulate.a > 0.0 or c is Bar))
	var out := []
	for i in shown.size():
		var a := _drawn(shown[i])
		if not half.encloses(a):
			out.append("outside: %s" % a)
		for j in range(i + 1, shown.size()):
			if a.grow(-1.0).intersects(_drawn(shown[j]).grow(-1.0)):
				out.append("overlap: %s %s" % [a, _drawn(shown[j])])
	return out


## A full pouch and pack make a long list, with a bandit's bars up as well.
func _check_full_pack() -> void:
	var n := 920
	for who: Player in [_p1, _p2]:
		for item: String in ["bread", "berries", "herbs", "ration", "raw meat", "cooked meat", "water", "water skin", "firewood", "stew", "bread", "herbs"]:
			_sim.pick_up_for(who.actor_id, n, item)
			n += 1
	var foe: Bandit = _main.bandits[0]
	# Up and about, though frozen, so that the HUDs show their bars.
	foe.state = Bandit.State.CHASE
	for size: Vector2i in [Vector2i(1920, 1080), Vector2i(3840, 2160)]:
		root.size = size
		for slot in 2:
			var who: Player = [_p1, _p2][slot]
			var hud: Hud = [_main.hud, _main.coop.hud][slot]
			who.global_position = OPEN + Vector3(slot * 4.0, 0, 0)
			foe.global_position = who.global_position + Vector3(0, 0, -3)
			await _frames(10)
			var bad := _misplaced(hud, slot)
			_check(hud._target_box.visible and bad.is_empty(), "%dp: P%d's HUD fits with a full pack %s" % [size.y, slot + 1, bad])
	root.size = Vector2i(1920, 1080)
	foe.state = Bandit.State.IDLE
	foe.global_position = OPEN + Vector3(0, 0, -40)
	await _frames(5)
	_finished += 1


## P2's pad is P2's: it moves nothing P1 has focused.
func _check_other_pad_and_menus() -> void:
	_p1.global_position = OPEN
	await _frames(10)
	_main.open_rest()
	await _frames(3)
	var slider: HSlider = _main.rest_menu._sliders["sleep"]
	slider.grab_focus()
	var hours := slider.value
	await _tap(1, JOY_BUTTON_DPAD_RIGHT)
	_check(slider.value == hours, "P2's D-pad leaves P1's rest slider")
	await _stick(1, JOY_AXIS_LEFT_X, -1.0)
	await _stick(1, JOY_AXIS_LEFT_X, 0.0)
	await _stick(1, JOY_AXIS_LEFT_Y, 1.0)
	await _stick(1, JOY_AXIS_LEFT_Y, 0.0)
	_check(slider.value == hours and root.gui_get_focus_owner() == slider, "and so does P2's stick, with P1's focus kept")
	await _tap(0, JOY_BUTTON_DPAD_RIGHT)
	_check(slider.value == hours + 1.0, "P1's own D-pad still moves it")
	slider.value = hours
	# P2 walking while P1's button is held down.
	var cancel: Button = _main.rest_menu.find_children("*", "Button", true, false).filter(func(b): return b.text == "Cancel")[0]
	await _mouse(_drawn(cancel).get_center(), true)
	await _stick(1, JOY_AXIS_LEFT_X, 1.0)
	await _stick(1, JOY_AXIS_LEFT_X, 0.0)
	await _mouse(_drawn(cancel).get_center(), false)
	_check(not _main.rest_menu.visible, "and P2's stick does not spoil P1's click")
	_main.rest_menu.close()
	await _frames(3)
	_finished += 1


func _check_other_mouse_and_help() -> void:
	await _tap(1, JOY_BUTTON_DPAD_UP)
	await _frames(3)
	var panel: InventoryPanel = _main.coop.inventory_panel
	var close: Button = panel.focus.root.find_children("*", "Button", true, false).filter(func(b): return b.text == "Close")[0]
	await _mouse(_drawn(close).get_center(), true)
	await _mouse(_drawn(close).get_center(), false)
	_check(panel.visible, "P1's mouse presses nothing in P2's panel")
	panel.close()
	await _tap(0, JOY_BUTTON_DPAD_UP)
	_p2.global_position = _main.villagers[0].global_position + Vector3(1, 0, 0)
	_main.talk_to(_main.villagers[0], _p2)
	await _frames(3)
	_main.close_talk(_p2)
	await _frames(3)
	_check(_main.inventory_panel.visible and _main.hud._help.modulate.a == 0.0, "P2's talk leaves P1's help away under P1's panel")
	await _tap(0, JOY_BUTTON_B)
	_finished += 1


## Moves `device`'s ring in the pause menu to `what` and presses it.
func _pick(device: int, what: String) -> void:
	var menu: PauseMenu = _main.pause_menu
	for i in 8:
		if menu.focus.current == menu.button(what):
			break
		await _tap(device, JOY_BUTTON_DPAD_DOWN)
	await _tap(device, JOY_BUTTON_A)


## A layer's panel inside the half of `slot`, at the window's size.
func _fits(layer: CanvasLayer, slot: int, what: String) -> void:
	for size: Vector2i in [Vector2i(3840, 2160), Vector2i(1920, 1080)]:
		root.size = size
		await _frames(5)
		_check(layer.visible and _inside(layer, slot), "%dp: %s is inside P%d's half" % [size.y, what, slot + 1])


func _fire_for(who: Player, at: Vector3) -> void:
	who.global_position = at
	await _frames(10)
	_sim.pick_up_for(who.actor_id, 960 + who.input.slot * 10, "firewood")
	_sim.pick_up_for(who.actor_id, 961 + who.input.slot * 10, "firewood")
	_check(_sim.build_fire_for(who.actor_id), "a fire for P%d" % (who.input.slot + 1))
	_sim.pick_up_for(who.actor_id, 962 + who.input.slot * 10, "raw meat")


func _check_cook() -> void:
	for roamer: Bandit in _main.bandits:
		_sim.set_position(roamer.actor_id, Vector3(200, 0, 200))
		roamer.global_position = Vector3(40, 1, 40)
	for slot in 2:
		var who: Player = [_p1, _p2][slot]
		var other: Player = [_p2, _p1][slot]
		await _fire_for(who, OPEN + Vector3(slot * 8.0, 0, 0))
		await _tap(slot, JOY_BUTTON_Y)
		var menu: CookMenu = [_main.cook_menu, _main.coop.cook_menu][slot]
		var theirs: CookMenu = [_main.coop.cook_menu, _main.cook_menu][slot]
		_check(menu.visible and not theirs.visible and not who.controls_enabled and other.controls_enabled, "P%d's Triangle at the fire opens their cooking alone" % (slot + 1))
		await _fits(menu, slot, "cooking")
		var first: Control = menu.focus.current
		_check(first is Button and first.text == "Cook" and first.has_theme_stylebox_override("normal"), "with a Cook button ringed")
		await _tap(slot, JOY_BUTTON_DPAD_DOWN)
		_check(menu.focus.current != first, "D-pad moves it")
		await _tap(slot, JOY_BUTTON_DPAD_UP)
		_check(await _walks(1 - slot, other), "the other walks on meanwhile")
		who.global_position = OPEN + Vector3(slot * 8.0, 0, 0)
		await _frames(5)
		var before: String = _sim.inventory_text_for(who.actor_id)
		var theirs_before: String = _sim.inventory_text_for(other.actor_id)
		await _tap(slot, JOY_BUTTON_A)
		_check(_sim.inventory_text_for(who.actor_id) != before and _sim.inventory_text_for(other.actor_id) == theirs_before, "Cross cooks from their own")
		await _tap(1 - slot, JOY_BUTTON_B)
		_check(menu.visible, "the other's Circle leaves it open")
		await _tap(slot, JOY_BUTTON_B)
		_check(not menu.visible and who.controls_enabled, "Circle closes it")
	_finished += 1


func _check_rest() -> void:
	for slot in 2:
		var who: Player = [_p1, _p2][slot]
		var other: Player = [_p2, _p1][slot]
		who.global_position = OPEN + Vector3(slot * 8.0, 0, 0)
		await _frames(10)
		await _button(slot, JOY_BUTTON_RIGHT_SHOULDER, true)
		await _tap(slot, JOY_BUTTON_B)
		await _button(slot, JOY_BUTTON_RIGHT_SHOULDER, false)
		var menu: RestMenu = [_main.rest_menu, _main.coop.rest_menu][slot]
		var theirs: RestMenu = [_main.coop.rest_menu, _main.rest_menu][slot]
		_check(menu.visible and not theirs.visible and not who.controls_enabled and other.controls_enabled, "P%d's R1+Circle opens their rest alone" % (slot + 1))
		await _fits(menu, slot, "rest")
		var sleep: HSlider = menu._sliders["sleep"]
		var guard: HSlider = menu._sliders["guard"]
		sleep.value = 6
		guard.value = 2
		_check(menu.focus.current == sleep and sleep.has_theme_stylebox_override("slider"), "with the sleep slider ringed")
		await _tap(slot, JOY_BUTTON_DPAD_RIGHT)
		_check(sleep.value == 7, "D-pad right adds an hour: %d" % sleep.value)
		await _stick(slot, JOY_AXIS_LEFT_X, -1.0)
		await _stick(slot, JOY_AXIS_LEFT_X, 0.0)
		_check(sleep.value == 6, "the stick takes it back")
		await _tap(slot, JOY_BUTTON_DPAD_DOWN)
		_check(menu.focus.current == guard, "down goes to guard")
		await _tap(slot, JOY_BUTTON_DPAD_LEFT)
		_check(guard.value == 1 and sleep.value == 6, "which left changes alone")
		await _tap(1 - slot, JOY_BUTTON_DPAD_RIGHT)
		_check(guard.value == 1, "the other's D-pad does not")
		_check(await _walks(1 - slot, other), "the other walks on meanwhile")
		who.global_position = OPEN + Vector3(slot * 8.0, 0, 0)
		await _frames(5)
		for i in 4:
			await _tap(slot, JOY_BUTTON_DPAD_DOWN)
		var button: Button = menu.focus.current
		while button.text != "Cancel":
			await _tap(slot, JOY_BUTTON_DPAD_RIGHT)
			button = menu.focus.current
		var hour: float = _sim.hour_of_day()
		await _tap(slot, JOY_BUTTON_A)
		_check(not menu.visible and who.controls_enabled and absf(_sim.hour_of_day() - hour) < 0.2, "Cross on Cancel closes it with no rest")
		_main.open_rest(who)
		await _frames(3)
		await _tap(slot, JOY_BUTTON_B)
		_check(not menu.visible, "so does Circle")
		_main.open_rest(who)
		await _frames(3)
		menu._sliders["sleep"].value = 1
		menu._sliders["guard"].value = 1
		hour = _sim.hour_of_day()
		await _tap(slot, JOY_BUTTON_A)
		_check(not menu.visible and absf(_sim.hour_of_day() - hour) < 0.2, "Cross on a slider asks the other first")
		await _frames(40)
		await _tap(1 - slot, JOY_BUTTON_A)
		_check(fposmod(_sim.hour_of_day() - hour, 24.0) > 0.9 and who.controls_enabled and other.controls_enabled, "and their Cross rests")
		await _frames(5)
		_check(who.is_on_floor() and other.is_on_floor(), "without a jump")
		for bandit: Bandit in _main.bandits.duplicate():
			if bandit.get_meta("ambush", false):
				_sim.set_position(bandit.actor_id, Vector3(200, 0, 200))
				_main.bandits.erase(bandit)
				bandit.free()
	# P2's own bedroll, from their backpack.
	if _sim.bedroll_for(_p2.actor_id).is_empty():
		var had := false
		for stack: Dictionary in _sim.stacks_for(_p2.actor_id, false) + _sim.stacks_for(_p2.actor_id, true):
			had = had or stack["name"] == "bedroll"
		if not had:
			_check(_sim.pick_up_for(_p2.actor_id, 990, "bedroll"), "a bedroll for P2")
		await _tap(1, JOY_BUTTON_DPAD_UP)
		var pack: InventoryPanel = _main.coop.inventory_panel
		var uses := pack._rows.find_children("*", "Button", true, false).filter(
			func(b: Button): return b.text == "Use" and (b.get_parent().get_child(0) as Label).text.begins_with("Bedroll"))
		_check(uses.size() == 1, "P2's bedroll has a Use button")
		for i in 12:
			await _tap(1, JOY_BUTTON_DPAD_LEFT)
			if pack.focus.current in uses:
				break
			await _tap(1, JOY_BUTTON_DPAD_DOWN)
		_check(pack.focus.current in uses, "reached with the pad")
		await _tap(1, JOY_BUTTON_A)
		_check(_sim.bedroll_for(_p2.actor_id).size() == 1 and _main.coop.rest_menu.visible and not _main.rest_menu.visible, "which lays it out and opens P2's rest")
		await _tap(1, JOY_BUTTON_X)
		_check(_sim.bedroll_for(_p2.actor_id).is_empty() and not _main.coop.rest_menu.visible, "Square rolls it up")
	_finished += 1


func _check_dialogue() -> void:
	var reeve: Villager = _main.villagers[0]
	var innkeeper: Villager = _main.villagers[1]
	for slot in 2:
		var who: Player = [_p1, _p2][slot]
		var other: Player = [_p2, _p1][slot]
		# The other first: a body put where one still stands is thrown clear.
		other.global_position = OPEN + Vector3(8, 0, 0)
		await _frames(5)
		who.global_position = reeve.global_position + Vector3(0, 0.05, 1.2)
		await _frames(10)
		await _tap(slot, JOY_BUTTON_Y)
		var panel: DialoguePanel = [_main.dialogue_panel, _main.coop.dialogue_panel][slot]
		var theirs: DialoguePanel = [_main.coop.dialogue_panel, _main.dialogue_panel][slot]
		_check(panel.visible and not theirs.visible and not who.controls_enabled and other.controls_enabled, "P%d's Triangle opens their talk alone" % (slot + 1))
		await _fits(panel, slot, "dialogue")
		var replies := panel.replies()
		_check(panel.focus.current == replies[0] and replies[0].has_theme_stylebox_override("normal"), "with the first reply ringed")
		if replies.size() > 1:
			await _tap(slot, JOY_BUTTON_DPAD_DOWN)
			_check(panel.focus.current == replies[1], "D-pad down moves to the next reply")
			await _stick(slot, JOY_AXIS_LEFT_Y, -1.0)
			await _stick(slot, JOY_AXIS_LEFT_Y, 0.0)
			_check(panel.focus.current == replies[0], "the stick moves back up")
		_check(await _walks(1 - slot, other), "the other walks on meanwhile")
		var node := panel.node
		var line := panel.line_text()
		await _tap(1 - slot, JOY_BUTTON_A)
		_check(panel.visible and panel.node == node, "the other's Cross answers nothing")
		await _tap(slot, JOY_BUTTON_A)
		_check(not panel.visible or panel.line_text() != line, "Cross picks the ringed reply")
		panel.close()
		_main.talk_to(reeve, who)
		await _frames(3)
		await _tap(slot, JOY_BUTTON_B)
		_check(not panel.visible and who.controls_enabled, "Circle walks away")
	_main.talk_to(reeve, _p1)
	_main.talk_to(reeve, _p2)
	_check(_main.dialogue_panel.visible and not _main.coop.dialogue_panel.visible and _p2.controls_enabled, "one villager speaks to one player at a time")
	_main.talk_to(innkeeper, _p2)
	await _frames(3)
	_check(_main.dialogue_panel.visible and _main.coop.dialogue_panel.visible, "another talks to the other meanwhile")
	await _fits(_main.dialogue_panel, 0, "one talk of two")
	await _fits(_main.coop.dialogue_panel, 1, "the other")
	_main.close_talk(_p1)
	_main.close_talk(_p2)
	_finished += 1


func _check_pause() -> void:
	var menu: PauseMenu = _main.pause_menu
	_p1.global_position = OPEN
	_p2.global_position = OPEN + Vector3(4, 0, 0)
	await _frames(10)
	for slot in 2:
		await _button(slot, JOY_BUTTON_START, true)
		_check(not menu.visible, "nothing yet with Options held")
		await _button(slot, JOY_BUTTON_START, false)
		_check(menu.visible and paused and menu.focus.current == menu.button("resume"), "P%d's Options opens the menu on Resume and stops the world" % (slot + 1))
		_check(not _main.hud.message_text().begins_with("Hold Options"), "without the hint for the chords")
		var hour: float = _sim.hour_of_day()
		var at: Vector3 = _p1.global_position
		await _stick(0, JOY_AXIS_LEFT_X, 1.0)
		await _frames(30)
		_check(_sim.hour_of_day() == hour and _p1.global_position == at, "no time passes and nobody walks")
		await _stick(0, JOY_AXIS_LEFT_X, 0.0)
		await _tap(slot, JOY_BUTTON_DPAD_DOWN)
		_check(menu.focus.current == menu.button("save"), "D-pad moves the ring")
		await _tap(1 - slot, JOY_BUTTON_DPAD_DOWN)
		_check(menu.focus.current == menu.button("load"), "either pad does")
		await _tap(slot, JOY_BUTTON_B)
		_check(not menu.visible and not paused, "Circle closes it")
	for size: Vector2i in [Vector2i(3840, 2160), Vector2i(1920, 1080)]:
		root.size = size
		await _tap(0, JOY_BUTTON_START)
		await _frames(5)
		var panel: Control = menu.button("resume").get_parent().get_parent()
		_check(Rect2(Vector2.ZERO, menu._dim.size).encloses(_drawn(panel)) and absf(_drawn(panel).get_center().x - menu._dim.size.x * 0.5) < 2.0, "%dp: the menu is whole and centred" % size.y)
		await _tap(0, JOY_BUTTON_START)
		_check(not menu.visible and not paused, "Options closes it again")
	await _tap(0, JOY_BUTTON_START)
	await _pick(0, "resume")
	await _frames(3)
	_check(not menu.visible and _p1.is_on_floor(), "Cross on Resume, without a jump")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_main.save_path))
	var saved := _p1.global_position
	await _tap(1, JOY_BUTTON_START)
	await _pick(1, "save")
	_check(not paused and FileAccess.file_exists(_main.save_path), "Save writes the game")
	_p1.global_position += Vector3(3, 0, 0)
	_main.talk_to(_main.villagers[1], _p2)
	await _tap(0, JOY_BUTTON_START)
	await _pick(0, "load")
	_check(menu.visible and _p1.global_position.distance_to(saved) > 2.0, "Load asks first")
	await _tap(0, JOY_BUTTON_A)
	await _frames(5)
	_check(not paused and _p1.global_position.distance_to(saved) < 0.5 and not _main.coop.dialogue_panel.visible and _p2.controls_enabled, "and a second Cross loads, shutting panels")
	var quits := [0]
	var real: Callable = _main.quit_game
	_main.quit_game = func(): quits[0] += 1
	await _tap(0, JOY_BUTTON_START)
	await _pick(0, "quit")
	_check(quits[0] == 0, "Quit asks first")
	await _tap(0, JOY_BUTTON_DPAD_UP)
	await _tap(0, JOY_BUTTON_DPAD_DOWN)
	await _tap(0, JOY_BUTTON_A)
	_check(quits[0] == 0, "and asks again once the ring has moved away")
	await _tap(0, JOY_BUTTON_A)
	_check(quits[0] == 1, "and a second Cross quits")
	_main.quit_game = real
	await _tap(0, JOY_BUTTON_B)
	_p1.global_position = OPEN
	_finished += 1


func _check_stacked() -> void:
	await _tap(0, JOY_BUTTON_START)
	await _pick(0, "split")
	await _frames(5)
	var one: Rect2 = _main.split_screen.view(0).get_global_rect()
	var two: Rect2 = _main.split_screen.view(1).get_global_rect()
	_check(_main.split_screen.stacked and one.end.y <= two.position.y and one.size.x == two.size.x, "Split turns to top and bottom: %s %s" % [one, two])
	await _tap(0, JOY_BUTTON_B)
	for slot in 2:
		var panels: Array = [
			[_main.inventory_panel, _main.coop.inventory_panel], [_main.journal_panel, _main.coop.journal_panel],
			[_main.cook_menu, _main.coop.cook_menu], [_main.rest_menu, _main.coop.rest_menu],
			[_main.dialogue_panel, _main.coop.dialogue_panel]]
		var who: Player = [_p1, _p2][slot]
		for pair: Array in panels:
			var panel: CanvasLayer = pair[slot]
			if panel is DialoguePanel:
				_main.talk_to(_main.villagers[0], who)
			else:
				panel.open()
			await _fits(panel, slot, "stacked %s" % panel.get_script().get_global_name())
			panel.close()
		var hud: Hud = [_main.hud, _main.coop.hud][slot]
		for size: Vector2i in [Vector2i(3840, 2160), Vector2i(1920, 1080)]:
			root.size = size
			await _frames(5)
			var bad := _misplaced(hud, slot)
			_check(bad.is_empty(), "%dp: P%d's HUD fits stacked %s" % [size.y, slot + 1, bad])
	await _tap(0, JOY_BUTTON_START)
	await _pick(0, "split")
	await _tap(0, JOY_BUTTON_B)
	await _frames(5)
	_check(not _main.split_screen.stacked and _main.split_screen.view(0).get_global_rect().end.x <= _main.split_screen.view(1).get_global_rect().position.x, "and back side by side")
	_finished += 1


func _check_lost_pad() -> void:
	var menu: PauseMenu = _main.pause_menu
	for slot in 2:
		await _tap(slot, JOY_BUTTON_RIGHT_STICK)
		Input.joy_connection_changed.emit(slot, false)
		await _frames(5)
		_check(menu.visible and paused and menu._notice.text == "Reconnect controller %d" % (slot + 1), "losing P%d's pad stops the world: %s" % [slot + 1, menu._notice.text])
		var hour: float = _sim.hour_of_day()
		await _frames(30)
		_check(_sim.hour_of_day() == hour, "and no time passes")
		Input.joy_connection_changed.emit(slot, true)
		await _frames(5)
		_check(not menu.visible and not paused and [_p1, _p2][slot].controls_enabled, "its return carries on")
		Input.joy_connection_changed.emit(slot, false)
		await _frames(5)
		await _tap(1 - slot, JOY_BUTTON_B)
		await _frames(5)
		var gone: Player = [_p1, _p2][slot]
		_check(not paused and gone.safe, "the other can play on, with P%d out of harm's way" % (slot + 1))
		Input.joy_connection_changed.emit(slot, true)
		await _frames(5)
		_check(not gone.safe and gone.controls_enabled, "until the pad is back")
	# P1 drops mid-talk and P2 plays on: P1 cannot end it, so the villager is not theirs to keep.
	var reeve: Villager = _main.villagers[0]
	_p1.global_position = reeve.global_position + Vector3(-0.7, 0.05, 1.2)
	_p2.global_position = reeve.global_position + Vector3(0.7, 0.05, 1.2)
	await _frames(20)
	await _tap(0, JOY_BUTTON_Y)
	_check(_main.dialogue_panel.visible, "P1 talks to the reeve")
	Input.joy_connection_changed.emit(0, false)
	await _frames(5)
	await _tap(1, JOY_BUTTON_B)
	await _tap(1, JOY_BUTTON_Y)
	_check(_main.coop.dialogue_panel.visible and not _main.dialogue_panel.visible, "a talk held without a pad gives way to the other player")
	await _tap(1, JOY_BUTTON_B)
	Input.joy_connection_changed.emit(0, true)
	await _frames(5)
	_check(_p1.controls_enabled and not _p1.safe, "and P1 is back in control")
	_p1.global_position = OPEN
	_p2.global_position = OPEN + Vector3(4, 0, 0)
	await _frames(10)
	_finished += 1


func _check_leave() -> void:
	var two: Hud = _main.coop.hud
	var half: HalfRoot = _main.hud.get_child(0)
	await _tap(1, JOY_BUTTON_START)
	await _pick(1, "leave")
	await _frames(60)
	_check(_main.coop.second == null and not is_instance_valid(two) and _main.coop.inventory_panel == null, "leaving takes P2's HUD and panels")
	_check(half.scale == Vector2.ONE and half.size == half.get_viewport_rect().size, "and P1's HUD has the screen again")
	var devices := InputMap.action_get_events("ui_left").filter(func(e): return not e is InputEventKey).map(func(e): return e.device)
	_check(devices.all(func(d): return d == -1), "and the GUI answers every pad again, as before")
	_finished += 1


## P2 may resume without P1 and then leave, which would set the world going with nobody holding P1.
func _check_leave_without_a_pad() -> void:
	var menu: PauseMenu = _main.pause_menu
	await _tap(1, JOY_BUTTON_START)
	await _frames(60)
	await _tap(0, JOY_BUTTON_RIGHT_STICK)
	Input.joy_connection_changed.emit(0, false)
	await _frames(5)
	await _tap(1, JOY_BUTTON_B)
	_check(_main.coop.second != null and not paused, "P2 is back and plays on without P1")
	await _tap(1, JOY_BUTTON_START)
	await _pick(1, "leave")
	await _frames(30)
	_check(_main.coop.second == null and menu.visible and paused and menu._notice.text == "Reconnect controller 1", "leaving then stops the world for P1's pad")
	Input.joy_connection_changed.emit(0, true)
	await _frames(5)
	_check(not menu.visible and not paused and _p1.controls_enabled and not _p1.safe, "which carries on when it is back")
	_finished += 1


## P2's wait can run out while the menu is up, taking the buttons the ring may be on.
func _check_timeout_under_menu() -> void:
	var menu: PauseMenu = _main.pause_menu
	await _tap(1, JOY_BUTTON_START)
	await _frames(60)
	await _tap(0, JOY_BUTTON_START)
	await _pick(0, "resume")
	await _tap(0, JOY_BUTTON_START)
	for i in 4:
		await _tap(0, JOY_BUTTON_DPAD_DOWN)
	_check(menu.focus.current == menu.button("leave"), "ring on Leave")
	_main.coop.disconnect_timeout = 1.0
	Input.joy_connection_changed.emit(1, false)
	await _frames(120)
	_check(_main.coop.second == null and menu.visible and menu.focus.current == menu.button("resume"), "once P2 has timed out the ring is back on Resume")
	await _tap(0, JOY_BUTTON_B)
	_finished += 1
