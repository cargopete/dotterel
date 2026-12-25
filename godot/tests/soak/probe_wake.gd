extends "res://tests/soak/lib.gd"
## Every spot a campfire could be built at (player standing, dry, clear), and where defeat would
## then wake them. Suspects (where the old fire + (1.5, 0.5, 0) was bad) are then simulated with
## the spot `main.wake_spot` picks.


func test() -> void:
	await clear_bandits()
	var space := player.get_world_3d().direct_space_state
	var cands: Array[Vector3] = []
	var n := 0
	for area: Array in [[-48.0, 48.0, -24.0, 48.0, 0.5], [-126.0, 126.0, -126.0, 126.0, 2.0]]:
		var x: float = area[0]
		while x <= area[1]:
			var z: float = area[2]
			while z <= area[3]:
				var q := PhysicsRayQueryParameters3D.create(Vector3(x, 60, z), Vector3(x, -5, z), 1, [player.get_rid()])
				# Under roofs and tree crowns too: start low near the village floor.
				if Terrain.height_fn(x, z) < 1.0:
					q.from.y = 1.5
				var hit := space.intersect_ray(q)
				z += area[4]
				if hit.is_empty() or hit.position.y < -0.3 or hit.normal.angle_to(Vector3.UP) > deg_to_rad(44):
					continue
				var at: Vector3 = hit.position + Vector3.UP * 0.02
				var wake := at + Vector3(1.5, 0.5, 0)
				var under := Terrain.height_fn(wake.x, wake.z) - wake.y
				var bad: bool = not _clear(wake) or under > 0.05
				var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(wake + Vector3.UP * 0.5, wake + Vector3.DOWN * 3.0, 1, [player.get_rid()]))
				bad = bad or down.is_empty() or down.position.y < -0.3
				if bad and _clear(at):
					cands.append(at)
				n += 1
			x += area[4]
	print("spots=%d suspects=%d" % [n, cands.size()])
	var results := {}
	var tried := {}
	# --shard=i/n splits the slow part between processes.
	var shard := [0, 1]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shard="):
			shard = [int(a.get_slice("=", 1).get_slice("/", 0)), int(a.get_slice("/", 1))]
	for at in cands:
		# One per square metre is plenty.
		var cell := Vector2i(roundi(at.x), roundi(at.z))
		if tried.has(cell):
			continue
		tried[cell] = true
		if tried.size() % shard[1] != shard[0]:
			continue
		await put(at, 20)
		# Only where the player really can stay.
		if player.global_position.distance_to(at) > 0.4 or not player.is_on_floor():
			continue
		var fire := player.global_position
		await put(main.wake_spot(fire), 90)
		var now := player.global_position
		var kind := ""
		if off_map(now):
			kind = "fell-out-of-world"
		elif now.y < -0.3:
			kind = "in-river"
		elif not await can_walk_away():
			kind = "stuck"
		if not kind.is_empty():
			if not results.has(kind):
				results[kind] = []
			results[kind].append([fire.snappedf(0.01), now.snappedf(0.01)])
			print("HIT %s fire=%s woke=%s" % [kind, fire.snappedf(0.01), now.snappedf(0.01)])
	for k in results:
		print("%s: %d (fire -> woke) %s" % [k, results[k].size(), results[k].slice(0, 8)])
	done(results.is_empty(), "wake: %d square metres of suspects tried" % tried.size())


## Whether a body standing at `at` overlaps nothing solid but the ground.
func _clear(at: Vector3) -> bool:
	var body := CapsuleShape3D.new()
	body.radius = 0.33
	body.height = 1.6
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = body
	q.exclude = [terrain.get_rid(), player.get_rid()]
	q.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * 0.95)
	return player.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()
