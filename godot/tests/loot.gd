extends SceneTree
## Looting and carrying, driven by the real keys: kill a bandit and take what he carried, pick
## things up by the bridge, put the backpack down and walk back for it, and use the panel.
##   godot --headless --fixed-fps 60 -s res://tests/loot.gd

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
		# Built-in actions such as ui_cancel match on the logical key.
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


func _weight() -> float:
	return _sim.carry()[0]


func _capacity() -> float:
	return _sim.carry()[1]


func _button(text: String, row: String = "") -> Button:
	for b: Button in _main.inventory_panel.find_children("*", "Button", true, false):
		if b.text != text:
			continue
		var labels := b.get_parent().find_children("*", "Label", false, false)
		if row.is_empty() or (labels.size() > 0 and (labels[0] as Label).text.begins_with(row)):
			return b
	return null


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	await _frames(60)
	_player = _main.player
	_sim = _main.sim
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED

	await _check_bandit_loot()
	await _check_world_pickups()
	await _check_backpack()
	await _check_panel()
	await _check_save()

	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _check_bandit_loot() -> void:
	var b: Bandit = _main.spawn_bandit(Vector3(4, 0.1, 4), false)
	b.set_physics_process(false)
	await _frames(5)
	_check(_sim.bag_ids().is_empty(), "nothing to loot while he lives")
	b.on_struck(_sim.apply_hit(b.actor_id, 999.0, 0.0))
	await _frames(5)
	_check(b.state == Bandit.State.DEAD, "bandit is killed")
	_check(_sim.bag_ids().size() == 1 and _main._bag_nodes.size() == 1, "he leaves a bag, and it is drawn")
	var tags: Array = _main._bag_nodes.values()[0].find_children("*", "Label3D", false, false)
	_check(tags.size() == 1 and tags[0].text == "Loot" and tags[0].no_depth_test, "the bag is named, and seen past your own body")
	var before := _weight()
	await _key(KEY_E)
	_check(is_equal_approx(_weight(), before), "too far away to loot")
	await _stand_at(Vector3(4, 0, 4.8))
	await _key(KEY_E)
	# At least the guaranteed 2.2 kg; the dice may add to it.
	_check(_weight() - before > 2.199, "E loots the body: %.1f -> %.1f kg" % [before, _weight()])
	_check(_sim.bag_ids().is_empty() and _main._bag_nodes.is_empty(), "the emptied bag is gone")


func _check_world_pickups() -> void:
	await _stand_at(Vector3(0, 0, -40))
	await process_frame
	var named: Array = _main.pickups.filter(func(p: Node3D): return p.get_node("Tag").visible and p.global_position.distance_to(_player.global_position) > _main.TAG_RANGE)
	_check(named.is_empty(), "far things wear no names")
	for wanted: String in ["herbs", "firewood", "water skin"]:
		var index := -1
		for i in range(_main.PICKUP_COUNT, _main.pickups.size()):
			if _main.pickups[i].get_meta("item") == wanted and _main.pickups[i].visible:
				index = i
				break
		var node: Node3D = _main.pickups[index]
		await _stand_at(node.global_position)
		await process_frame
		var tag: Label3D = node.get_node("Tag")
		_check(tag.is_visible_in_tree() and tag.text == wanted.capitalize() and tag.global_position.y > node.global_position.y + 0.4, "%s wears its name" % wanted)
		var before := _weight()
		await _key(KEY_E)
		_check(index >= 0 and not node.visible and _weight() > before, "picks up %s by the bridge: %.1f -> %.1f kg" % [wanted, before, _weight()])


func _check_backpack() -> void:
	await _stand_at(Vector3(0, 0, 2))
	var full := _capacity()
	var loaded := _weight()
	var worn := _sim.modifiers()
	await _key(KEY_G)
	_check(_sim.dropped_pack().size() == 1 and _main._pack_node.visible, "G puts the pack on the ground")
	_check(_capacity() < full and _weight() < loaded, "capacity falls with it: %.0f -> %.0f kg" % [full, _capacity()])
	_check(_sim.modifiers()[2] > worn[2] and _sim.modifiers()[0] > worn[0], "dodge and pace are better without it")
	var left: Vector3 = _sim.dropped_pack()[0]
	_player._yaw.rotation.y = 0.0
	Input.action_press("move_back")
	await _frames(60)
	Input.action_release("move_back")
	await _frames(10)
	await _key(KEY_E)
	_check(_capacity() < full, "out of reach %.1f m away" % _player.global_position.distance_to(left))
	Input.action_press("move_forward")
	for i in 120:
		await physics_frame
		if _player.global_position.distance_to(left) < 1.0:
			break
	Input.action_release("move_forward")
	await _frames(10)
	await _key(KEY_E)
	_check(_capacity() == full and is_equal_approx(_weight(), loaded), "walking back and pressing E takes it up again")
	await _key(KEY_G)
	await _key(KEY_G)
	_check(_capacity() == full, "G drops it and G picks it up")


func _check_panel() -> void:
	var panel: InventoryPanel = _main.inventory_panel
	for code: Key in [KEY_I, KEY_TAB]:
		var key := OS.get_keycode_string(code)
		await _key(code)
		_check(panel.visible and not _player.controls_enabled and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "%s opens the panel and frees the mouse" % key)
		await _key(code)
		_check(not panel.visible and _player.controls_enabled, "%s closes it" % key)
	await _key(KEY_I)
	var headings := panel.find_children("*", "Label", true, false).map(func(l: Label): return l.text)
	_check(headings.any(func(t: String): return t.begins_with("Pockets ") and t.ends_with("/ 5.0 kg")), "the panel shows the pouch limit")
	_check(headings.any(func(t: String): return t.begins_with("Backpack ") and t.ends_with("/ 50.0 kg")), "and the pack limit")
	var clock := _sim.clock_text()
	await _frames(240)
	_check(_sim.clock_text() != clock, "the world runs on while it is open")
	var before := _weight()
	_button("Use", "Ration").pressed.emit()
	_check(absf(before - _weight() - 0.5) < 0.001, "Use eats a ration")
	before = _weight()
	_button("Drop", "Firewood").pressed.emit()
	await _frames(3)
	_check(absf(before - _weight() - 1.0) < 0.001 and _sim.bag_ids().size() == 1, "Drop throws one firewood down")
	_button("Drop backpack").pressed.emit()
	await _frames(3)
	_check(_sim.dropped_pack().size() == 1 and _button("Drop backpack").disabled, "the pack can be dropped from the panel")
	await _key(KEY_ESCAPE)
	_check(not panel.visible and _player.controls_enabled, "Esc closes it")
	_check(_sim.pick_up_pack(), "pack back on")
	await _key(KEY_R)
	await _key(KEY_I)
	_check(_main.rest_menu.visible and not panel.visible, "it stays shut over the rest menu")
	_main.rest_menu.close()


func _check_save() -> void:
	var path := "user://loot.ron"
	var bags := _sim.bag_ids()
	var weight := _weight()
	var herbs: Node3D = _main.pickups[_main.PICKUP_COUNT]
	_check(_main.save_game(path), "save writes")
	_check(_main.load_game(path), "load reads")
	await _frames(5)
	_check(_sim.bag_ids() == bags and _main._bag_nodes.size() == bags.size(), "bags on the ground survive a load")
	_check(is_equal_approx(_weight(), weight) and not herbs.visible, "so do the load carried and what was picked up")
