extends "res://tests/soak/lib.gd"
## Review F9 and the checklist dry run: a bag or a log within 2 m took E, so the fire beside the
## player could not be used.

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
	await e_opens_cooking("a log 1.2 m off, the fire 0.3 m")
	if not log.visible:
		_bad.append("the log was taken")
	log.show()
	await stand(AT + Vector3(1.4, 0, 0))
	press(KEY_E)
	await frames(5)
	if log.visible or main.cook_menu.visible:
		_bad.append("beside the log E should take it")
	log.hide()
	main.cook_menu.close()

	# A thing thrown down 1 m from the fire, then the player loaded until nothing more fits.
	await stand(AT + Vector3(1.0, 0, 0))
	sim.drop_item(false, "ration", 1)
	# Each pickup id works once.
	var id := 901
	while sim.pick_up(id, "water skin"):
		id += 1
	await stand(AT + Vector3(0.9, 0, 0))
	await e_opens_cooking("no room for the bag 0.1 m off, the fire 0.9 m")
	done(_bad.is_empty(), "E by a fire %s" % [_bad])


func stand(at: Vector3) -> void:
	await put(main._on_ground(at), 20)


func e_opens_cooking(what: String) -> void:
	press(KEY_E)
	await frames(5)
	if not main.cook_menu.visible:
		_bad.append("%s: no cook menu, \"%s\"" % [what, main.hud._message.text])
	main.cook_menu.close()
	await frames(2)
