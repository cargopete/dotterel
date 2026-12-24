extends SceneTree
## Stage 2 from start to morning, driven by the real keys and the panels' own buttons: loot a
## bandit, gather, light a fire, cook, eat, sleep the night beside it, save and load.
##   godot --headless --fixed-fps 60 -s res://tests/survival.gd

const CAMP := Vector3(0, 0, 6)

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
		# Input arrives per drawn frame.
		await process_frame
		await process_frame
	await _frames(2)


func _stand_at(at: Vector3) -> void:
	_player.global_position = Vector3(at.x, _main.terrain.height_at(at.x, at.z) + 0.05, at.z)
	_player.velocity = Vector3.ZERO
	await _frames(10)


func _count(item: String) -> int:
	var n := 0
	for from_pack: bool in [false, true]:
		for stack: Dictionary in _sim.stacks(from_pack):
			if stack["name"] == item:
				n += stack["count"]
	return n


func _button(under: Node, text: String, row: String = "") -> Button:
	for b: Button in under.find_children("*", "Button", true, false):
		if b.text != text:
			continue
		var labels := b.get_parent().find_children("*", "Label", false, false)
		if row.is_empty() or (labels.size() > 0 and (labels[0] as Label).text.begins_with(row)):
			return b
	return null


func _cook(item: String) -> void:
	for row in _main.cook_menu._rows.get_children():
		if (row.get_child(0) as Label).text.begins_with(item.capitalize() + ":"):
			(row.get_child(1) as Button).pressed.emit()
	await _frames(3)


func _gather(item: String) -> void:
	for node: Node3D in _main.pickups:
		if node.visible and node.get_meta("item") == item and node.global_position.z < 12.0 and node.global_position.x < 0.0:
			await _stand_at(node.global_position)
			await _key(KEY_E)
			_check(not node.visible, "E picks up %s" % item)
			return
	_check(false, "there is %s to gather" % item)


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	# Never the player's own save: XDG_DATA_HOME does not move user:// on macOS.
	_main.save_path = "user://survival.ron"
	root.add_child(_main)
	await _frames(60)
	_player = _main.player
	_sim = _main.sim
	var menu: RestMenu = _main.rest_menu
	# Ambushes are dice, covered by the sim's tests; this night has to come out the same each run.
	menu.danger = 0.0
	var roamer: Bandit = _main.bandits[0]
	roamer.process_mode = Node.PROCESS_MODE_DISABLED
	var bandit_id := roamer.actor_id

	await _stand_at(roamer.global_position + Vector3(0, 0, 8))
	await _key(KEY_R)
	_check(not menu.visible and _main.hud._message.text == "You cannot rest with enemies about.", "no rest near a living bandit")

	_sim.apply_hit(roamer.actor_id, 999.0, 0.0)
	await _frames(5)
	var bag: int = _sim.bag_ids()[0]
	await _stand_at(_sim.bag_position(bag))
	var rations := _count("ration")
	await _key(KEY_E)
	_check(_count("ration") == rations + 2 and _sim.bag_ids().is_empty(), "E loots the bandit")
	await _gather("raw meat")

	# The inn's bed is there for the taking.
	var clear := VillageLayout.INN_BED_CLEAR
	_check(is_equal_approx(clear.x, _sim.inn_bed().x) and is_equal_approx(clear.y, _sim.inn_bed().z), "the grass is cleared where the bed stands")
	await _stand_at(_sim.inn_bed())
	await _key(KEY_E)
	_check(menu.visible and menu._title.text == "Rest at the inn", "E at the inn bed opens the rest panel")
	await _key(KEY_ESCAPE)
	_check(not menu.visible and _player.controls_enabled, "Esc closes it")

	_sim.wait(int((22.0 - _sim.hour_of_day()) * 3600.0))
	await _stand_at(CAMP)
	_check(_sim.thermal() == "Comfortable" or _sim.thermal() == "Cold", "a cool evening: %s" % _sim.thermal())
	await _key(KEY_C)
	_check(_sim.near_fire(), "C lights a fire")
	await _key(KEY_E)
	_check(_main.cook_menu.visible, "E at the fire opens cooking")
	await _cook("cooked meat")
	_check(_count("cooked meat") == 1, "the raw meat is cooked")
	await _key(KEY_E)
	var food: float = _sim.needs()[0]
	await _key(KEY_1)
	_check(_sim.needs()[0] > food, "1 eats: food %.0f -> %.0f" % [food, _sim.needs()[0]])
	await _key(KEY_2)

	# Lay the bedroll a step from the fire, from the inventory panel.
	await _stand_at(CAMP + Vector3(1.5, 0, 0))
	await _key(KEY_I)
	_button(_main.inventory_panel, "Use", "Bedroll").pressed.emit()
	await _frames(5)
	_check(_sim.bedroll().size() == 1 and _count("bedroll") == 0, "Use lays the bedroll out")
	_check(menu.visible and not _main.inventory_panel.visible and menu._title.text == "Rest on your bedroll", "and offers a rest on it")
	await _key(KEY_ESCAPE)
	await _key(KEY_E)
	_check(menu.visible, "E on the bedroll opens the rest panel, not the cooking menu")

	menu._sliders["sleep"].value = 8
	menu._sliders["guard"].value = 0
	await _frames(2)
	var before: PackedFloat32Array = _sim.needs()
	var health: float = _sim.vitals(_player.actor_id)[0]
	_button(menu, "Rest").pressed.emit()
	await _frames(10)
	var after: PackedFloat32Array = _sim.needs()
	_check(_sim.clock_text().begins_with("Day 2  06:"), "asleep until morning: %s" % _sim.clock_text())
	_check(_main.hud._message.text == "You rest 8 hours.", "undisturbed: %s" % _main.hud._message.text)
	_check(after[2] > before[2] and after[2] > 900.0, "rested: %.0f -> %.0f" % [before[2], after[2]])
	_check(after[0] < before[0] and after[1] < before[1], "the night cost food and water")
	_check(after[0] > 250.0 and after[1] > 250.0, "neither hungry nor thirsty: %.0f, %.0f" % [after[0], after[1]])
	_check(_sim.is_alive(_player.actor_id) and _sim.vitals(_player.actor_id)[0] >= health, "alive and no worse")
	_check(_sim.warmth() > 0.5, "warm enough: %.2f" % _sim.warmth())
	for status: String in ["Hungry", "Thirsty", "Tired", "Freezing"]:
		_check(not _sim.statuses().has(status), "not %s in the morning" % status)
	_check(_main.hud._fatigue_label.text.begins_with("Fatigue "), "the HUD shows fatigue: %s" % _main.hud._fatigue_label.text)

	await _key(KEY_F5)
	var saved := FileAccess.get_file_as_string(_main.save_path)
	_check(saved.contains("bedroll: Some"), "F5 saves the night's end")
	await _key(KEY_E)
	_button(menu, "Roll up bedroll").pressed.emit()
	await _frames(5)
	_check(_sim.bedroll().is_empty() and _count("bedroll") == 1, "the bedroll rolls up")
	await _key(KEY_G)
	_sim.wait(3600)
	await _key(KEY_F9)
	# The world ticks on between frames, so compare what a few frames cannot change.
	_check(_sim.clock_text().begins_with("Day 2  06:"), "load brings back the morning: %s" % _sim.clock_text())
	_check(_sim.bedroll().size() == 1 and _main._bedroll_node.visible and _count("bedroll") == 0, "and the bedroll on the ground")
	_check(_sim.dropped_pack().is_empty(), "and the pack on your back")
	_check(_count("ration") == rations + 2 and _sim.bag_ids().is_empty() and not _sim.is_alive(bandit_id), "and the loot, with the bandit still dead")
	# With no frame in between, the loaded world must be the saved one to the byte.
	_check(_main.load_game() and _sim.save_string() == saved, "every saved field survives a load")

	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
