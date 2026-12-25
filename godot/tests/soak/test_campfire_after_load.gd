extends "res://tests/soak/lib.gd"
## Soak `campfire-drawn-elsewhere`, seed 28. Loading a save with as many fires as are lit now leaves
## the drawn campfires where they were: the fire you see is not the one you warm by and wake at.


func test() -> void:
	await clear_bandits()
	var a := Vector3(-3, 0.05, 6)
	var b := Vector3(10, 0.05, 2)
	await _fire_at(a)
	main.save_game(SAVE)
	await launch()
	await clear_bandits()
	await _fire_at(b)
	main.load_game(SAVE)
	await frames(10)
	var lit: Vector3 = sim.fires()[0]
	var drawn: Vector3 = main._fire_nodes[0].global_position
	done(drawn.distance_to(lit) < 0.1, "load: campfire drawn at %s, the sim has it at %s" % [drawn.snappedf(0.1), lit.snappedf(0.1)])


func _fire_at(at: Vector3) -> void:
	await put(at, 10)
	sim.pick_up(100, "firewood")
	sim.pick_up(101, "firewood")
	sim.build_fire()
	await frames(5)
