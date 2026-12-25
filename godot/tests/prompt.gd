extends SceneTree
## The line that says what E would do, and that E then does it.
##   godot --headless --fixed-fps 60 -s res://tests/prompt.gd

var _failures := 0
var _main: Node3D
var _player: Player
var _sim: SimWorld


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _stand_at(at: Vector3) -> void:
	_player.global_position = Vector3(at.x, _main.terrain.height_at(at.x, at.z) + 0.05, at.z)
	_player.velocity = Vector3.ZERO
	await _frames(10)
	await process_frame
	await process_frame


func _prompt() -> String:
	var label: Label = _main.hud._prompt
	return label.text if label.visible else ""


func _run() -> void:
	# A script error stops this coroutine but not the tree.
	create_timer(100.0).timeout.connect(func():
		printerr("FAIL  prompt test did not finish")
		quit(1))
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	await _frames(30)
	_player = _main.player
	_sim = _main.sim
	_main.dummy.position.y = -50.0
	for b: Bandit in _main.bandits:
		b.process_mode = Node.PROCESS_MODE_DISABLED

	await _stand_at(Vector3(0, 0, 6))
	_check(_prompt() == "", "no prompt with nothing in reach: '%s'" % _prompt())

	var herbs: Node3D
	for i in range(_main.PICKUP_COUNT, _main.pickups.size()):
		if _main.pickups[i].get_meta("item") == "herbs":
			herbs = _main.pickups[i]
			break
	await _stand_at(herbs.global_position)
	_check(_prompt() == "E   pick up herbs", "herbs in reach are named: '%s'" % _prompt())
	var view := root.get_visible_rect().size
	var at: Vector2 = (_main.hud._prompt as Label).get_global_rect().get_center()
	_check(absf(at.x - view.x * 0.5) < 2.0 and at.y > view.y * 0.6 and at.y < view.y, "it sits low in the middle of the screen: %s of %s" % [at, view])
	_main.inventory_panel.open()
	await _frames(3)
	_check(_prompt() == "", "no prompt under an open panel")
	_main.inventory_panel.close()
	await _frames(3)
	_main.interact()
	await _frames(3)
	_check(not herbs.visible, "and E takes them")

	var b: Bandit = _main.spawn_bandit(Vector3(4, 0.1, 4), false)
	b.set_physics_process(false)
	await _frames(5)
	b.on_struck(_sim.apply_hit(b.actor_id, 999.0, 0.0))
	await _stand_at(Vector3(4, 0, 4.8))
	_check(_prompt() == "E   loot the bag", "a bag in reach says so: '%s'" % _prompt())
	_main.interact()
	await _frames(3)
	_check(_sim.bag_ids().is_empty(), "and E loots it")

	await _stand_at(Vector3(0, 0, 6))
	_main.drop_pack()
	await _frames(3)
	_check(_prompt() == "E   take the backpack", "a dropped pack says so: '%s'" % _prompt())
	_main.interact()
	await _frames(3)
	_check(_sim.dropped_pack().is_empty(), "and E takes it")

	_check(_sim.build_fire(), "a fire is built")
	await _frames(3)
	_check(_prompt() == "E   cook at the fire", "a fire in reach says so: '%s'" % _prompt())
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
