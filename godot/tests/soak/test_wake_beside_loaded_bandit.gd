extends "res://tests/soak/lib.gd"
## Soak `defeat-within-8s-of-waking`. A load makes the spot a bandit was saved at his home, so
## defeat "sends him home" to where the fight was, beside where the player wakes.


func test() -> void:
	var b: Bandit = main.bandits[0]
	b.global_position = main._spawn_point + Vector3(6, -0.5, 0)
	await frames(2)
	main.save_game(SAVE)
	main.load_game(SAVE)
	await frames(2)
	player.receive_hit(1000.0, 0.0)
	await frames(2)
	var seconds := -1.0
	var hits := [0]
	player.hurt.connect(func(_r): hits[0] += 1)
	for f in 600:
		await physics_frame
		if hits[0] > 0:
			seconds = f / 60.0
			break
	done(seconds < 0.0, "defeat: the player is left alone for 10 s after waking (struck after %.1f s)" % seconds)
