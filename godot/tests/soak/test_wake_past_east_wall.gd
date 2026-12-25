extends "res://tests/soak/lib.gd"
## Soak `player-fell`, seed 36 frame 27606: a fire built against the east boundary wall. The wake
## spot, 1.5 m east of it, is inside that wall and past the edge of the terrain.


func test() -> void:
	await clear_bandits()
	var fire := Vector3(126.6, Terrain.height_fn(126.6, -55.39) + 0.1, -55.39)
	await put(fire, 90)
	print("standing at %s, on a floor: %s" % [player.global_position.snappedf(0.01), player.is_on_floor()])
	sim.pick_up(100, "firewood")
	sim.pick_up(101, "firewood")
	sim.build_fire()
	player.receive_hit(1000.0, 0.0)
	await frames(180)
	var woke := player.global_position
	var free := await can_walk_away()
	done(free and not off_map(woke), "wake by the east wall: woke at %s, free to walk: %s" % [woke.snappedf(0.01), free])
