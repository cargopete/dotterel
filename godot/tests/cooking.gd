extends SceneTree
## Food, driven by the real keys: pick up raw meat and berries, cook at a lit fire, eat, and let
## the clock spoil what is left.
##   godot --headless --fixed-fps 60 -s res://tests/cooking.gd

var _failures := 0
var _main: Node3D
var _player: Player
var _sim: SimWorld


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await process_frame
		await process_frame
	await _frames(2)


func _stand_at(at: Vector3) -> void:
	_player.global_position = Vector3(at.x, _main.terrain.height_at(at.x, at.z) + 0.05, at.z)
	_player.velocity = Vector3.ZERO
	await _frames(10)


## Walks to every uncollected pickup of `item` near the square and takes it.
func _gather(item: String, count: int) -> void:
	for node: Node3D in _main.pickups:
		if count > 0 and node.visible and node.get_meta("item") == item and node.global_position.z < 12.0 and node.global_position.x < 0.0:
			await _stand_at(node.global_position)
			await _key(KEY_E)
			if not node.visible:
				count -= 1
	_check(count == 0, "E picks up %s" % item)


func _count(item: String) -> int:
	var n := 0
	for from_pack: bool in [false, true]:
		for stack: Dictionary in _sim.stacks(from_pack):
			if stack["name"] == item:
				n += stack["count"]
	return n


func _cook_button(item: String) -> Button:
	for row in _main.cook_menu._rows.get_children():
		if (row.get_child(0) as Label).text.begins_with(item.capitalize() + ":"):
			return row.get_child(1)
	return null


func _message() -> String:
	return _main.hud._message.text


## Guard hours pass the time with no sleep and no ambush.
func _wait_hours(hours: int) -> void:
	_sim.rest(0, hours, 0, 0.0)
	await _frames(5)


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	await _frames(60)
	_player = _main.player
	_sim = _main.sim
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED

	await _gather("raw meat", 1)
	await _gather("berries", 2)
	var menu: CookMenu = _main.cook_menu

	await _stand_at(Vector3(0, 0, 6))
	await _key(KEY_E)
	_check(not menu.visible, "no cooking without a fire")
	_check(_sim.cook("cooked meat") == "You need a lit fire.", "and the sim refuses too")
	await _key(KEY_C)
	await _key(KEY_E)
	_check(menu.visible and not _player.controls_enabled, "E at a lit fire opens the cooking menu")
	_check(not _cook_button("cooked meat").disabled and not _cook_button("stew").disabled, "both recipes are ready")
	var before := _sim.hour_of_day()
	_cook_button("cooked meat").pressed.emit()
	await _frames(3)
	_check(_count("cooked meat") == 1 and _count("raw meat") == 0, "raw meat becomes cooked meat")
	_check(_sim.hour_of_day() - before >= 0.5, "cooking takes game time")
	_check(_cook_button("cooked meat").disabled and _cook_button("stew").disabled, "no meat left to cook")
	await _key(KEY_E)
	_check(not menu.visible and _player.controls_enabled, "E closes the menu")
	await _key(KEY_E)
	await _key(KEY_ESCAPE)
	_check(not menu.visible and _player.controls_enabled, "so does Esc")

	await _wait_hours(12)
	var food: float = _sim.needs()[0]
	await _key(KEY_1)
	_check(_count("cooked meat") == 0 and _sim.needs()[0] > food + 100.0, "1 eats the cooked meat and restores food: %.0f -> %.0f" % [food, _sim.needs()[0]])
	_check(_message() == "You eat the cooked meat.", "with a word about it: %s" % _message())
	_check(_main.hud._badges["Warmed"].visible, "and a warmth badge")

	await _gather("raw meat", 1)
	await _wait_hours(12)
	_check(not _main.hud._badges["Warmed"].visible, "the warmth wears off")
	_check(_sim.stacks(false).any(func(s): return s["name"] == "raw meat" and s["state"] == "1 stale"), "raw meat is stale after half a day")
	_check(_sim.spoiled() == 0, "nothing has spoiled yet")
	await _wait_hours(12)
	_check(_sim.spoiled() == 1, "raw meat spoils after a day")
	_check(_message().ends_with("Some of your food has spoiled."), "and the HUD says so: %s" % _message().replace("\n", " / "))

	var path := "user://cooking.ron"
	_check(_main.save_game(path) and _main.load_game(path), "save and load")
	_check(_sim.spoiled() == 1, "spoiled food is still spoiled after a load")

	await _key(KEY_I)
	for b: Button in _main.inventory_panel.find_children("*", "Button", true, false):
		var labels := b.get_parent().find_children("*", "Label", false, false)
		if b.text == "Use" and labels.size() > 0 and (labels[0] as Label).text.begins_with("Raw Meat"):
			food = _sim.needs()[0]
			b.pressed.emit()
			break
	_check(_count("raw meat") == 0 and is_equal_approx(_sim.needs()[0] - food, 25.0), "spoiled meat eaten from the panel gives a quarter: %.0f" % (_sim.needs()[0] - food))
	_check(_message().begins_with("You eat the raw meat. It had spoiled."), "and is called spoiled: %s" % _message())

	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
