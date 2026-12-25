extends "res://tests/deadends/lib.gd"
## J works on the body during the fall, and closing the journal hands the fallen his controls back.


func test() -> void:
	await stand(Vector3(4, 0, 8))
	sim.apply_hit(player.actor_id, 1000.0, 0.0)
	await frames(20)
	press(KEY_J)
	await frames(5)
	var opened: bool = main.journal_panel.visible
	var fallen := not sim.is_alive(player.actor_id)
	press(KEY_J)
	await frames(5)
	var alive := sim.is_alive(player.actor_id)
	done(not (opened and fallen), "journal opened: %s, on a fallen player: %s; after closing it, alive=%s controls=%s" % [opened, fallen, alive, player.controls_enabled])
