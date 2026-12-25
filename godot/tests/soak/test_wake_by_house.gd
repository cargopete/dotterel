extends "res://tests/soak/lib.gd"
## probe_wake.gd: the one level-ground spot where the wake position ends up unable to move. A fire
## built 1.5 m west of a house wall.


func test() -> void:
	await clear_bandits()
	await put(Vector3(4.5, 0.02, -9.0), 30)
	sim.pick_up(100, "firewood")
	sim.pick_up(101, "firewood")
	sim.build_fire()
	player.receive_hit(1000.0, 0.0)
	await frames(180)
	var woke := player.global_position
	var free := await can_walk_away()
	done(free, "wake beside a house: woke at %s from a fire at %s, free to walk: %s" % [woke.snappedf(0.01), sim.fires(), free])
