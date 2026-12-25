extends "res://tests/soak/lib.gd"
## Soak `bandit-fell`, seed 31 frame 131760: a bandit in the western river gorge (home from a save)
## goes through the terrain and falls for ever.


func test() -> void:
	await clear_bandits()
	var home := Vector3(-105.4541, -1.512894, 36.32442)
	print("ground under home: %.2f" % Terrain.height_fn(home.x, home.z))
	var worst := 0.0
	for offset: Vector3 in [Vector3(-10, 0, -3), Vector3(10, 0, -3), Vector3(0, 0, -6), Vector3(0, 0, 6), Vector3(-6, 0, 3), Vector3(6, 0, 3)]:
		var at := home + offset
		var stand := Vector3(at.x, Terrain.height_fn(at.x, at.z) + 0.1, at.z)
		await clear_bandits()
		await put(stand, 30)
		var b: Bandit = main.spawn_bandit(home, false)
		b._enter.call_deferred(Bandit.State.CHASE)
		for f in 30 * 60:
			sim.revive(player.actor_id)
			await physics_frame
			worst = minf(worst, b.global_position.y - Terrain.height_fn(b.global_position.x, b.global_position.z))
			if b.global_position.y < -10.0:
				break
		print("player at %s: bandit at %s" % [player.global_position.snappedf(0.1), b.global_position.snappedf(0.1)])
		if b.global_position.y < -10.0:
			done(false, "bandit fell through the terrain: %s" % b.global_position.snappedf(0.1))
			return
	done(true, "bandit stayed above the terrain (lowest %.2f m under)" % -worst)
