extends SceneTree
## What a load or a new game brings back, and the edges of the map.
##   godot --headless --fixed-fps 60 -s res://tests/state.gd

const SAVE := "user://state.ron"

var _failures := 0
var _main: Node3D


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


func _new_game() -> void:
	if _main:
		_main.queue_free()
		await _frames(2)
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	# The roaming bandit has no part in these.
	for b: Bandit in _main.bandits:
		b.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(30)


func _run() -> void:
	await _new_game()
	await _fire_moves_with_a_load()
	await _new_game()
	await _dead_dummy_gets_up_after_a_load()
	await _new_games_roll_differently()
	await _new_game()
	await _the_map_is_closed()
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


## The saved game and the running one both have one fire, in different places.
func _fire_moves_with_a_load() -> void:
	var sim: SimWorld = _main.sim
	var player: Player = _main.player
	var first := player.global_position
	_check(sim.build_fire(), "a fire on the square")
	await _frames(2)
	_main.save_game(SAVE)
	sim.rest(0, 9, 0, 1.0)  # burns it out
	player.global_position = first + Vector3(8, 0, 0)
	await _frames(2)
	_check(sim.build_fire(), "another fire 8 m east")
	await _frames(2)
	_main.load_game(SAVE)
	await _frames(2)
	var drawn: Array = _main._fire_nodes.map(func(f): return f.global_position)
	var saved := Array(sim.fires())
	_check(saved.size() == 1 and drawn.size() == 1 and drawn[0].distance_to(saved[0]) < 0.01,
		"after a load the fire is drawn where it was saved: saved %s, drawn %s" % [saved, drawn])


func _dead_dummy_gets_up_after_a_load() -> void:
	var sim: SimWorld = _main.sim
	var dummy: Dummy = _main.dummy
	dummy.on_struck(sim.apply_hit(dummy.actor_id, 999.0, 0.0))
	_check(not sim.is_alive(dummy.actor_id), "the dummy is down")
	_main.save_game(SAVE)
	# A later session: the timer that would have stood it up is long gone.
	await _new_game()
	sim = _main.sim
	dummy = _main.dummy
	_check(_main.load_game(SAVE) and not sim.is_alive(dummy.actor_id), "a save made then loads with it down")
	await _frames(240)
	_check(sim.is_alive(dummy.actor_id), "and it gets up again")


## The sim's dice are saved, so a reload cannot reroll, but each new game casts its own.
func _new_games_roll_differently() -> void:
	var dice: Array[String] = []
	for i in 2:
		await _new_game()
		var saved: String = _main.sim.save_string()
		var at := saved.find("rng:")
		dice.append(saved.substr(at, saved.find("\n", at) - at))
	_check(dice[0] != dice[1], "two new games start with different dice: %s" % [dice])


## The terrain's last vertex is 128 m out.
const EDGE := (Terrain.SIZE - 1) * 0.5


func _the_map_is_closed() -> void:
	for east: float in [1.0, -1.0]:
		# From the village side of the river, down the bank and along the bed.
		var x := 10.0 * east
		await _walk_out(Vector3(x, 0.3, Terrain.river_z(x) - 9.0), Vector3(east, 0, 0), true,
			"along the riverbed, %s" % ("east" if east > 0.0 else "west"))
	for south: float in [1.0, -1.0]:
		var z := (EDGE - 8.0) * south
		await _walk_out(Vector3(0, _main.terrain.height_at(0, z) + 0.3, z), Vector3(0, 0, south), false,
			"off the %s side" % ("south" if south > 0.0 else "north"))


## Holds the movement keys towards `way`, following the river if asked, until the player is off
## the map or has stopped getting further.
func _walk_out(from: Vector3, way: Vector3, river: bool, what: String) -> void:
	var player: Player = _main.player
	player.velocity = Vector3.ZERO
	player.global_position = from
	await _frames(10)
	var keys := {"move_right": way.x > 0.0, "move_left": way.x < 0.0, "move_back": way.z > 0.0, "move_forward": way.z < 0.0}
	var best := -INF
	var stalled := 0
	var fell := false
	for i in 4000:
		for key: String in keys:
			if keys[key]:
				Input.action_press(key)
			else:
				Input.action_release(key)
		if river:
			var off := player.global_position.z - Terrain.river_z(player.global_position.x)
			keys["move_back"] = off < -0.5
			keys["move_forward"] = off > 0.5
		await physics_frame
		var at := player.global_position
		fell = at.y < Terrain.BED_Y - 5.0
		stalled = 0 if at.dot(way) > best + 0.01 else stalled + 1
		best = maxf(best, at.dot(way))
		if fell or stalled > 120:
			break
	for key: String in keys:
		Input.action_release(key)
	var at := player.global_position
	# Getting near the edge matters as much as not passing it, or a snag on the way would pass.
	_check(not fell and best > EDGE - 8.0 and best < EDGE,
		"the map holds walking %s: got %.1f m out, now at %s" % [what, best, at])
