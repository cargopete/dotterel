extends "res://tests/soak/lib.gd"
## A save from before props were solid can hold the bandit inside one. Loads him at points inside
## every solid prop and asks whether he can then get to a player standing about 5 m off.


func test() -> void:
	var space := player.get_world_3d().direct_space_state
	var spots: Array = []
	for group: String in ["Props", "Lanterns", "Fences"]:
		for prop: Node3D in main.get_node("Village/" + group).get_children():
			var at := prop.global_position
			if not prop.find_children("*", "CollisionShape3D", true, false).is_empty() and absf(at.y) < 1.0:
				spots.append([prop.name, Vector3(at.x, 0.05, at.z)])
	print("props=%d" % spots.size())
	var stuck: Array = []
	var perched: Array = []
	var no_room := 0
	var tried := 0
	for s: Array in spots:
		var at: Vector3 = s[1]
		await clear_bandits()
		await put(Vector3(0, 0.05, 6), 1)
		var b: Bandit = main.spawn_bandit(at, false)
		main.save_game(SAVE)
		main.load_game(SAVE)
		b = main.bandits[-1]
		var reached := false
		var loaded_at := Vector3.ZERO
		var standable := 0
		for i in 8:
			var a := i * TAU / 8.0
			var stand := Vector3(at.x + cos(a) * 5.0, 0.05, at.z + sin(a) * 5.0)
			if not main._can_leave(stand) or not player.wall_between(at + Vector3.UP * 2.0, stand + Vector3.UP * 2.0).is_empty():
				continue
			standable += 1
			await put(stand, 1)
			b.global_position = b.home
			b.velocity = Vector3.ZERO
			for f in 480:
				sim.revive(player.actor_id)
				await physics_frame
				if f == 90:
					loaded_at = b.global_position
				if b.global_position.distance_to(player.global_position) <= Bandit.REACH + 0.1:
					reached = true
					break
			if reached:
				break
		if standable == 0:
			no_room += 1
			continue
		tried += 1
		if loaded_at.y > 0.3:
			perched.append([s[0], at.snappedf(0.1), loaded_at.snappedf(0.1)])
		if not reached:
			stuck.append([s[0], at.snappedf(0.1), b.global_position.snappedf(0.1)])
	print("tried=%d without-a-standing-spot=%d" % [tried, no_room])
	print("cannot reach: %d %s" % [stuck.size(), stuck.slice(0, 12)])
	print("standing on top after load: %d %s" % [perched.size(), perched.slice(0, 8)])
	done(stuck.is_empty(), "a bandit loaded inside a prop gets out and reaches the player")
