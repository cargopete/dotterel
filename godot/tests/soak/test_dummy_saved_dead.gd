extends "res://tests/soak/lib.gd"
## Save within 3 s of felling the training dummy, quit, load: it has no respawn timer and stays dead.


func test() -> void:
	sim.apply_hit(main.dummy.actor_id, 1000.0, 0.0)
	main.dummy.on_struck("flinch+dead")
	main.save_game(SAVE)
	await launch()
	main.load_game(SAVE)
	await frames(600)
	done(sim.is_alive(main.dummy.actor_id), "load: the training dummy gets up again")
