extends "res://tests/soak/lib.gd"
## probe_wake.gd, and the first untested case of trap-and-parapet.md. A fire built on a hillside:
## `fire + (1.5, 0.5, 0)` is under the terrain, and the player wakes frozen there. The whole path is
## played: walk up from the spawn, press C, lose, then try to walk, then save and load.

const SPOT := Vector3(17.95, 0, -63.98)


func test() -> void:
	await clear_bandits()
	Input.action_press("move_forward")
	for f in 60 * 60:
		var to := SPOT - player.global_position
		if Vector2(to.x, to.z).length() < 0.5:
			break
		player._yaw.rotation.y = atan2(-to.x, -to.z)
		await physics_frame
	Input.action_release("move_forward")
	await frames(60)
	var at := player.global_position
	print("walked to %s, on a floor: %s" % [at.snappedf(0.01), player.is_on_floor()])
	sim.pick_up(100, "firewood")
	sim.pick_up(101, "firewood")
	press(KEY_C)
	await frames(10)
	print("fires: ", sim.fires())
	player.receive_hit(1000.0, 0.0)
	await frames(300)
	var woke := player.global_position
	print("woke at %s, ground there %.2f, on a floor: %s, velocity %s" % [woke.snappedf(0.01),
		Terrain.height_fn(woke.x, woke.z), player.is_on_floor(), player.velocity.snappedf(0.1)])
	var free := await can_walk_away()
	print("can walk away: ", free)
	player.recover()
	player.global_position = woke
	main.save_game(SAVE)
	await launch()
	await clear_bandits()
	main.load_game(SAVE)
	await frames(120)
	print("after save, quit and load: at %s on a floor: %s" % [player.global_position.snappedf(0.01), player.is_on_floor()])
	var free_loaded := await can_walk_away()
	done(free and free_loaded, "wake by a hillside fire: free to walk %s, after save and load %s" % [free, free_loaded])
