extends SceneTree

var _failures := 0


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


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(90)
	var player: Player = main.player
	var terrain: Terrain = main.terrain
	var sim: SimWorld = main.sim

	_check(player.is_on_floor(), "player settles on the terrain")
	_check(absf(player.global_position.y) < 0.1, "player stands at ground height (y=%.3f)" % player.global_position.y)

	var normals: PackedVector3Array = terrain.mesh_instance.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	_check(normals[0].y > 0.5, "terrain mesh faces up")

	# A transposed heightfield renders perfectly and lets you walk into hills that are not drawn.
	_check(absf(terrain.vertex_height(10, 30) - terrain.vertex_height(30, 10)) > 0.5, "probe points are asymmetric")
	var space := player.get_world_3d().direct_space_state
	for v: Vector2i in [Vector2i(10, 30), Vector2i(30, 10), Vector2i(110, 40), Vector2i(20, 115), Vector2i(95, 100)]:
		var w := terrain.vertex_world(v.x, v.y)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(w.x, 50, w.z), Vector3(w.x, -50, w.z), 1))
		var got = hit.get("position", null)
		_check(got != null and absf(got.y - w.y) < 0.02, "collider matches mesh at %s: mesh %.3f, collider %s" % [v, w.y, got])

	# Hollin Bridge: the player starts on the village square, the river is carved to the south,
	# the bridge deck and the houses are solid, and the ground under the lanes is level.
	_check(Vector2(player.global_position.x, player.global_position.z).length() < 4.0, "player spawns on the village square")
	var bridge_z := Terrain.river_z(0.0)
	var bed := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(8, 50, bridge_z), Vector3(8, -50, bridge_z), 1))
	_check(not bed.is_empty() and bed.position.y < Terrain.WATER_Y - 0.5, "river channel is carved below the waterline: %s" % [bed.get("position", null)])
	var deck := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0, 50, bridge_z), Vector3(0, -50, bridge_z), 1))
	_check(not deck.is_empty() and absf(deck.position.y) < 0.15, "bridge deck is solid at street level: %s" % [deck.get("position", null)])
	var house := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-7, 50, -13), Vector3(-7, -50, -13), 1))
	_check(not house.is_empty() and house.position.y > 5.0, "houses have colliders: %s" % [house.get("position", null)])
	var lane := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0, 50, 8), Vector3(0, -50, 8), 1))
	_check(not lane.is_empty() and absf(lane.position.y) < 0.05, "the lane to the bridge is level")
	# Walk onto the bridge: the player crosses the deck without falling into the river.
	player.global_position = Vector3(0, 0.3, bridge_z - 12.0)
	Input.action_press("move_back")
	for i in 600:
		await physics_frame
		if player.global_position.z > bridge_z + 10.0:
			break
	Input.action_release("move_back")
	_check(player.global_position.z > bridge_z + 9.0 and player.global_position.y > -0.2, "player walks over the bridge to the far bank (z=%.1f, y=%.2f)" % [player.global_position.z, player.global_position.y])
	player.velocity = Vector3.ZERO
	player.global_position = Vector3(0, 0.5, 0)
	player._visual.rotation.y = 0.0  # face the dummy again
	await _frames(30)

	var results: Array[String] = []
	player.struck.connect(func(_t, r): results.append(r))
	for i in 4:
		_check(player.start_attack(), "swing %d starts" % (i + 1))
		await _frames(40)
	_check(results == ["flinch", "stagger", "stagger", "knockdown"], "one hit per swing, stability ladder: %s" % [results])

	var pv := sim.vitals(player.actor_id)
	var dv := sim.vitals(main.dummy.actor_id)
	_check(absf(pv[4] - 4 * 12.0 * 0.03) < 0.01, "3%% of stamina spent is burnt (%.3f)" % pv[4])
	_check(is_equal_approx(dv[0], 100.0 - 4 * 18.0), "dummy took 4 x 18 damage (%.1f)" % dv[0])

	# The pack: worn costs the dodge its i-frames, dropped it lies where you left it.
	_check(sim.modifiers()[2] == 0.0, "worn pack removes dodge i-frames")
	_check(player.start_dodge(Vector3.RIGHT) and player.receive_hit(5.0, 0.0) != "dodged", "dodge with the pack on is hit")
	await _frames(40)
	_check(sim.drop_pack() and sim.dropped_pack().size() == 1, "pack drops at your feet")
	_check(sim.modifiers()[2] == 1.0, "i-frames return without the pack")
	_check(player.start_dodge(Vector3.LEFT) and player.receive_hit(5.0, 0.0) == "dodged", "dodge without the pack is clean")
	await _frames(40)
	_check(not sim.pick_up_pack(), "pack out of reach after dodging away")
	player.global_position = sim.dropped_pack()[0]
	sim.set_position(player.actor_id, player.global_position)
	_check(sim.pick_up_pack(), "pack picked up when standing on it")

	var t := sim.temperature()
	_check(sim.build_fire(), "fire built from the pack's firewood")
	var warm := sim.temperature()
	_check(is_equal_approx(warm[1] - t[1], 15.0), "fire adds 15 degrees felt")
	await _frames(2)
	_check(main._fire_nodes.size() == 1, "fire is drawn")

	var r := sim.rest(4, 4, 0, 1.0)
	_check(r[0] == 8 and r[1] == 0, "guarded rest runs 8 hours unambushed: %s" % [r])
	await _frames(2)
	_check(main._fire_nodes.size() == 0, "fire burnt out during the rest")

	var hp: float = sim.vitals(player.actor_id)[0]
	var b: Bandit = main.spawn_bandit(player.global_position + Vector3(4, 0.2, 0), true)
	await _frames(200)
	_check(sim.vitals(player.actor_id)[0] < hp, "bandit closes and lands a blow (%.0f -> %.0f)" % [hp, sim.vitals(player.actor_id)[0]])
	b.on_struck(sim.apply_hit(b.actor_id, 999.0, 0.0))
	_check(b.state == Bandit.State.DEAD, "bandit dies")

	var path := "user://smoke.ron"
	_check(main.save_game(path), "save writes")
	var saved: String = sim.save_string()
	var before := player.global_position
	player.global_position += Vector3(5, 3, 5)
	sim.apply_hit(main.dummy.actor_id, 10.0, 10.0)
	_check(sim.save_string() != saved, "state changed after save")
	_check(main.load_game(path), "load reads")
	_check(sim.save_string() == saved, "load restores the sim exactly")
	_check(player.global_position.distance_to(before) < 0.001, "load restores the player position")

	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
