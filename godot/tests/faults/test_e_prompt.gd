extends "res://tests/soak/lib.gd"
## The E line has to name what E then does, when something nearer than another is in reach and when
## the nearest can give nothing.

const AT := Vector3(4, 0, 8)

var _bad := []


func test() -> void:
	await clear_bandits()
	await stand(AT)
	press(KEY_C)
	await frames(5)
	var log: Node3D = main.pickups[0]
	log.global_position = main._on_ground(AT + Vector3(1.5, 0, 0))

	await stand(AT + Vector3(0.3, 0, 0))
	says("E   cook at the fire", "a log 1.2 m off, the fire 0.3 m")
	await stand(AT + Vector3(1.4, 0, 0))
	says("E   pick up %s" % log.get_meta("item"), "the log 0.1 m off, the fire 1.4 m")

	# A thing thrown down 1 m from the fire, then the player loaded until nothing more fits.
	await stand(AT + Vector3(1.0, 0, 0))
	sim.drop_item(false, "ration", 1)
	await stand(AT + Vector3(0.9, 0, 0))
	says("E   loot the bag", "a bag 0.1 m off, with room for it")
	# Each pickup id works once.
	var id := 901
	while sim.pick_up(id, "water skin"):
		id += 1
	await stand(AT + Vector3(0.9, 0, 0))
	says("E   cook at the fire", "no room for the bag 0.1 m off, the fire 0.9 m")
	press(KEY_E)
	await frames(5)
	if not main.cook_menu.visible:
		_bad.append("E did not cook, \"%s\"" % main.hud._message.text)
	main.cook_menu.close()

	# A villager is passed over to no more than the fire is: still loaded, a log at the feet.
	var wenna: Villager = main.villagers.filter(func(v): return v.dialogue.id == "wenna")[0]
	var beside := wenna.global_position + wenna.global_basis.z * 1.3
	log.global_position = main._on_ground(beside)
	await stand(beside)
	says("E   talk to %s" % wenna.dialogue.speaker, "no room for the log underfoot, Wenna 1.3 m")
	press(KEY_E)
	await frames(5)
	if not main.dialogue_panel.visible:
		_bad.append("E did not talk, \"%s\"" % main.hud._message.text)
	main.dialogue_panel.close()
	done(_bad.is_empty(), "the E line agrees with E %s" % [_bad])


func stand(at: Vector3) -> void:
	await put(main._on_ground(at), 20)
	await process_frame
	await process_frame


func says(line: String, what: String) -> void:
	var label: Label = main.hud._prompt
	var got := label.text if label.visible else ""
	if got != line:
		_bad.append("%s: \"%s\", not \"%s\"" % [what, got, line])
