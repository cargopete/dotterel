extends "res://tests/soak/lib.gd"
## Bandit seeds: any soak seed that loses after an ambush (finding `sim-keeps-removed-bandits`).
## An ambusher that defeat removes from the world stays alive in the sim, so save + load brings him back.


func test() -> void:
	main.spawn_bandit(main._on_ground(player.global_position + Vector3(7, 0, 0)), true)
	await frames(10)
	player.receive_hit(1000.0, 0.0)
	await frames(10)
	var before: int = main.bandits.size()
	main.save_game(SAVE)
	main.load_game(SAVE)
	await frames(2)
	done(main.bandits.size() == before, "load: bandits in the world %d before the save, %d after" % [before, main.bandits.size()])
