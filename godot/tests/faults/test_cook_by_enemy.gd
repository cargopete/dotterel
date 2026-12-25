extends "res://tests/soak/lib.gd"
## Review F4: cooking worked with a bandit at hand, and skipped half an hour.


func test() -> void:
	var roamer: Bandit = main.bandits[0]
	roamer.process_mode = Node.PROCESS_MODE_DISABLED
	roamer.global_position = Vector3(100, 2, 100)
	await frames(2)
	sim.pick_up(900, "raw meat")
	press(KEY_C)
	await frames(5)
	press(KEY_E)
	await frames(5)
	var opens_alone: bool = main.cook_menu.visible
	# He walks up while the menu is open.
	roamer.global_position = player.global_position + Vector3(3, 0, 0)
	await frames(2)
	var clock := sim.clock_text()
	var refused: String = sim.cook("cooked meat")
	var cooks_open := refused == "" or sim.clock_text() != clock
	main.cook_menu.close()
	await frames(2)
	press(KEY_E)
	await frames(5)
	var opens: bool = main.cook_menu.visible
	done(opens_alone and not cooks_open and not opens and player.controls_enabled,
		"alone the menu opens: %s; with him 3 m off it cooks: %s, opens: %s" % [opens_alone, cooks_open, opens])
