extends SceneTree
## Movement, feel and slope collision (issue #3), driven through the input actions a keyboard would drive.
##   godot --headless --fixed-fps 60 -s res://tests/movement.gd
## Flat ground and ramps of known angle are built high above the village, clear of everything in it;
## then the player walks the real village lane, the bridge and the northern hills.

const FLOOR_Y := 20.0
const DT := 1.0 / 60.0
## Where the ramps start to rise; they climb towards -z from here.
const TOE_Z := -8.0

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


func _run() -> void:
	# A script error stops this coroutine but not the tree, so give up after 400 simulated seconds.
	create_timer(400.0).timeout.connect(func():
		printerr("FAIL  movement test did not finish")
		quit(1))
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	await _frames(30)
	_player = _main.player
	_sim = _main.sim
	# Nobody to fight or bump into.
	_main.dummy.remove_from_group("foes")
	_main.dummy.position.y = -50.0
	for b: Bandit in _main.bandits:
		b.process_mode = Node.PROCESS_MODE_DISABLED

	var flat := _box(Vector3(0, FLOOR_Y - 0.5, 0), Vector3(30, 1, 120))
	await _walk_and_sprint()
	await _exhaustion()
	await _jump()
	await _jump_call()
	await _dodge()
	await _camera()
	flat.free()

	# The limit is 45 degrees.
	for degrees: float in [30.0, 40.0, 42.0, 44.0]:
		await _walkable(degrees)
	for degrees: float in [42.0, 44.0]:
		await _crest(degrees)
		await _dodge_down(degrees)
	for degrees: float in [50.0, 65.0]:
		await _steep(degrees)
	await _steeper_part_way(44.0, 48.0)
	await _curving_up()
	await _rocks()
	await _lane_and_bridge()
	await _hills()

	_release()
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _walk_and_sprint() -> void:
	await _place(Vector3(0, FLOOR_Y, 40))
	var walk := Player.WALK_SPEED * _sim.modifiers()[0]
	var sprint := Player.SPRINT_SPEED * _sim.modifiers()[0]
	var from := _player.global_position
	await _frames(30)
	_check(_player.is_on_floor() and _player.global_position.distance_to(from) < 0.01, "no input, no movement")

	Input.action_press("move_forward")
	var speeds := await _speeds(30)
	_check(speeds[1] > 0.0 and speeds[2] < walk * 0.8, "walking builds up speed (%.2f, %.2f m/s)" % [speeds[1], speeds[2]])
	_check(absf(speeds[-1] - walk) < 0.05, "walking settles at %.2f m/s (%.2f)" % [walk, speeds[-1]])
	var stamina := _stamina()
	from = _player.global_position
	await _frames(60)
	var walked := from.z - _player.global_position.z
	_check(absf(walked - walk) < 0.15, "walking moves at walk speed (%.2f m in 1 s, expected %.2f)" % [walked, walk])
	_check(_stamina() >= stamina, "walking costs no stamina")

	Input.action_press("sprint")
	await _frames(30)
	stamina = _stamina()
	from = _player.global_position
	await _frames(60)
	var sprinted := from.z - _player.global_position.z
	_check(absf(sprinted - sprint) < 0.2 and sprinted > walked * 1.5, "sprinting is faster than walking (%.2f m in 1 s, expected %.2f)" % [sprinted, sprint])
	_check(stamina - _stamina() > 9.0, "sprinting drains stamina in the sim (%.1f in 1 s)" % (stamina - _stamina()))

	_release()
	speeds = await _speeds(30)
	_check(speeds[1] > 0.0 and speeds[1] < sprint and speeds[-1] < 0.01, "letting go brakes to a stop (%.2f then %.2f m/s)" % [speeds[1], speeds[-1]])
	stamina = _stamina()
	await _frames(180)
	_check(_stamina() > stamina + 5.0, "stamina regenerates after sprinting (%.1f -> %.1f)" % [stamina, _stamina()])


func _exhaustion() -> void:
	await _place(Vector3(0, FLOOR_Y, 40))
	var walk := Player.WALK_SPEED * _sim.modifiers()[0]
	_sim.spend_stamina(_player.actor_id, _stamina() - 10.0)
	Input.action_press("move_forward")
	Input.action_press("sprint")
	# Shift stays down throughout: run dry, walk while winded, run again.
	var running := false
	var changes: Array[String] = []
	var resumed_at := 0.0
	for i in 60 * 4:
		var at := _player.global_position
		var stamina := _stamina()
		await physics_frame
		var now := _speed(at) > walk + 0.5
		if now == running:
			continue
		# Braking from a sprint takes a few frames; only the run and walk edges matter.
		running = now
		changes.append("run" if now else "walk")
		if changes.size() == 3:
			resumed_at = stamina / _sim.vitals(_player.actor_id)[5]
	_release()
	_check(changes == ["run", "walk", "run"], "exhaustion drops to a walk once, without flicker: %s" % [changes])
	_check(resumed_at > 0.22 and resumed_at < 0.35, "sprint returns once a quarter of stamina is back (%.0f%%)" % (resumed_at * 100.0))


## The Space key, standing and running.
func _jump() -> void:
	await _place(Vector3(0, FLOOR_Y, 20))
	for moving: bool in [false, true]:
		var what := "running" if moving else "standing"
		if moving:
			Input.action_press("move_forward")
			await _frames(30)
		var from := _player.global_position
		var stamina := _stamina()
		_check(_player.is_on_floor(), "grounded before the %s jump" % what)
		await _press_jump()
		# Read now: by the time he lands, regeneration has made it up again.
		_check(stamina - _stamina() > 7.0, "the %s jump spends stamina (%.1f -> %.1f)" % [what, stamina, _stamina()])
		var apex := 0.0
		var airborne := 0
		for i in 90:
			await physics_frame
			apex = maxf(apex, _player.global_position.y - FLOOR_Y)
			if not _player.is_on_floor():
				airborne += 1
		_check(apex > 0.8 and apex < 1.6 and airborne > 20, "a %s jump leaves the ground (apex %.2f m, %d frames)" % [what, apex, airborne])
		_check(_player.is_on_floor() and absf(_player.global_position.y - FLOOR_Y) < 0.05, "and lands back on it")
		if moving:
			_check(from.z - _player.global_position.z > 4.0, "a running jump carries forward (%.1f m)" % (from.z - _player.global_position.z))
	await _let_go_mid_air()
	_release()


## Letting go in the air stops him where he lands, so that a small rock can be landed on.
func _let_go_mid_air() -> void:
	await _press_jump()
	await _frames(20)
	_release()
	for i in 90:
		await physics_frame
		if _player.is_on_floor():
			break
	var down := _player.global_position
	await _frames(30)
	var slid := Vector2(_player.global_position.x - down.x, _player.global_position.z - down.z).length()
	_check(_player.is_on_floor() and slid < 0.08, "a jump let go in the air does not slide on landing (%.2f m)" % slid)


## The same jump asked of the player directly rather than by the key.
func _jump_call() -> void:
	await _place(Vector3(0, FLOOR_Y, 0))
	var stamina := _stamina()
	_check(_player.start_jump(), "a scripted jump starts")
	_check(_stamina() < stamina, "and spends stamina")
	var apex := 0.0
	for i in 90:
		await physics_frame
		apex = maxf(apex, _player.global_position.y - FLOOR_Y)
	_check(apex > 0.8, "and leaves the ground (apex %.2f m)" % apex)
	_check(_player.is_on_floor() and absf(_player.global_position.y - FLOOR_Y) < 0.05, "and lands back on it")


## Acceleration must not lengthen the dodge by letting its burst brake off afterwards.
func _dodge() -> void:
	await _place(Vector3(0, FLOOR_Y, 0))
	var from := _player.global_position
	_check(_player.start_dodge(Vector3.RIGHT), "dodge starts")
	await _frames(60)
	var rolled := _player.global_position.x - from.x
	# The worn pack slows the roll. Braking it off at `DECEL` would add half a metre or more.
	var burst: float = Player.DODGE_SPEED * _sim.modifiers()[1] * Player.DODGE_TIME
	_check(absf(rolled - burst) < 0.2, "a dodge covers only its own burst (%.2f m of %.2f)" % [rolled, burst])


func _camera() -> void:
	await _place(Vector3(0, FLOOR_Y, 0))
	await _frames(10)
	var clear := _camera_distance()
	# Part way along the arm itself, which sits out over the shoulder, not above the player.
	var between := _player._arm.global_position.lerp(_player._camera.global_position, 0.6)
	var at := Vector3(between.x, between.y - 0.9, between.z)
	var space := _player.get_world_3d().direct_space_state
	# A disabled bandit is out of the physics space and could not block anything; hold him still instead.
	var bandit: Bandit = _main.bandits[0]
	bandit.set_physics_process(false)
	bandit.process_mode = Node.PROCESS_MODE_INHERIT
	_main.dummy.add_to_group("foes")
	for foe: Node3D in [bandit, _main.dummy]:
		var home := foe.global_position
		foe.global_position = at
		await _frames(10)
		var back := _player._arm.global_position + _player._arm.global_basis.z * _player._arm.spring_length
		var sight := PhysicsRayQueryParameters3D.create(_player._arm.global_position, back, 2, [_player.get_rid()])
		var who := "bandit" if foe is Bandit else "dummy"
		_check(space.intersect_ray(sight).get("collider") == foe, "the %s stands in the camera arm's way" % who)
		_check(absf(_camera_distance() - clear) < 0.01, "the camera ignores the %s (%.2f of %.2f m)" % [who, _camera_distance(), clear])
		foe.global_position = home
	bandit.process_mode = Node.PROCESS_MODE_DISABLED
	_main.dummy.remove_from_group("foes")
	var wall := _box(between, Vector3(4, 3, 0.2))
	await _frames(10)
	_check(_camera_distance() < clear - 0.5, "a wall in the same place pulls the camera in (%.2f m)" % _camera_distance())
	wall.free()
	await _frames(10)
	await _sees_past_shoulder()


## A foe straight ahead at fighting range is not behind your own body: the line of sight from the
## camera to his chest and head passes clear of it. V swaps to the narrower view and back.
func _sees_past_shoulder() -> void:
	var wide := [_sight_gap(2.0), _sight_gap(3.5)]
	_check(wide.min() > 0.55, "a foe ahead is clear of your body (%.2f and %.2f m)" % wide)
	_player.swap_camera()
	# The camera sits in the split-screen rig's viewport and follows the arm a frame later.
	await _frames(10)
	var near := [_sight_gap(2.0), _sight_gap(3.5)]
	_check(near.max() < wide.min() and is_equal_approx(_player._arm.position.x, Player.NEAR_SHOULDER), "the narrower view hides more of him (%.2f and %.2f m)" % near)
	_player.swap_camera()


## Level distance from your body's axis to the camera's line to a point on a foe `ahead` metres away,
## taken where that line passes you.
func _sight_gap(ahead: float) -> float:
	var forward := _player._camera_forward()
	var camera := _player._camera.global_position - _player.global_position
	var foe := forward * ahead
	var t := -camera.dot(forward) / (foe - camera).dot(forward)
	var passing := camera.lerp(foe, t)
	return Vector2(passing.x, passing.z).length()


## Up a ramp, over its crest, and back down at a sprint.
func _walkable(degrees: float) -> void:
	var height := 3.0
	var run := height / tan(deg_to_rad(degrees))
	var ground := _ramp(degrees, height)
	await _place(Vector3(0, FLOOR_Y, TOE_Z + 4.0))
	var top_z := TOE_Z - run - 3.0
	var airborne := 0
	var lowest := 0.0
	var highest := 0.0
	for down: bool in [false, true]:
		_player._yaw.rotation.y = PI if down else 0.0
		Input.action_press("move_forward")
		if down:
			Input.action_press("sprint")
		for i in 600:
			await physics_frame
			var z := _player.global_position.z
			if not _player.is_on_floor():
				airborne += 1
			var off := _player.global_position.y - (FLOOR_Y + height * clampf((TOE_Z - z) / run, 0.0, 1.0))
			lowest = minf(lowest, off)
			highest = maxf(highest, off)
			if (not down and z <= top_z) or (down and z >= TOE_Z + 4.0):
				break
		_release()
		await _frames(30)
		var goal := FLOOR_Y if down else FLOOR_Y + height
		_check(absf(_player.global_position.y - goal) < 0.05, "%.0f degrees: %s (y=%.2f)" % [degrees, "sprints down" if down else "walks up", _player.global_position.y - FLOOR_Y])
	# The round capsule rides a little high on a slope, by up to radius * (1 / cos - 1).
	_check(airborne == 0 and lowest > -0.05 and highest < 0.5, "%.0f degrees: stays on the slope (%d frames airborne, %.2f to %.2f m off)" % [degrees, airborne, lowest, highest])
	ground.free()


func _steep(degrees: float) -> void:
	var ground := _ramp(degrees, 4.0)
	await _place(Vector3(0, FLOOR_Y, TOE_Z + 3.0))
	Input.action_press("move_forward")
	Input.action_press("sprint")
	var highest := 0.0
	for i in 120:
		await physics_frame
		highest = maxf(highest, _player.global_position.y - FLOOR_Y)
	_check(highest < 0.3 and _player.global_position.z < TOE_Z + 1.0, "%.0f degrees: stopped at the foot (rose %.2f m)" % [degrees, highest])
	for n in 6:
		await _press_jump()
		for i in 60:
			await physics_frame
			highest = maxf(highest, _player.global_position.y - FLOOR_Y)
	_release()
	await _frames(60)
	_check(highest < 1.6 and _player.global_position.y - FLOOR_Y < 0.1, "%.0f degrees: jumping does not climb it (peak %.2f m, ends %.2f m)" % [degrees, highest, _player.global_position.y - FLOOR_Y])

	# Put down halfway up with no input, the player slides back.
	var run := 4.0 / tan(deg_to_rad(degrees))
	await _place(Vector3(0, FLOOR_Y + 2.3, TOE_Z - run * 0.5), 90)
	_check(_player.global_position.y - FLOOR_Y < 0.1, "%.0f degrees: slides down it (ends %.2f m)" % [degrees, _player.global_position.y - FLOOR_Y])
	ground.free()


## Whether a crest stops the player depends on where its steps happen to fall, so try a spread of them.
func _crest(degrees: float) -> void:
	var height := 3.0
	var over := TOE_Z - height / tan(deg_to_rad(degrees)) - 0.5
	var ground := _ramp(degrees, height)
	var stuck := 0
	for i in 16:
		await _place(Vector3(0, FLOOR_Y, TOE_Z + 1.0 + i * 0.004), 5)
		Input.action_press("move_forward")
		for f in 200:
			await physics_frame
			if _player.global_position.z <= over:
				break
		stuck += int(_player.global_position.z > over)
		_release()
	_check(stuck == 0, "%.0f degrees: gets over the crest from any step (%d of 16 stuck)" % [degrees, stuck])
	ground.free()


## A dodge is the fastest the player moves, so the furthest the slope drops in one tick.
func _dodge_down(degrees: float) -> void:
	var height := 3.0
	var run := height / tan(deg_to_rad(degrees))
	var ground := _ramp(degrees, height)
	await _place(Vector3(0, FLOOR_Y + height * 0.8, TOE_Z - run * 0.8))
	var airborne := 0
	_check(_player.start_dodge(Vector3.BACK), "%.0f degrees: a dodge downhill starts" % degrees)
	for i in 30:
		await physics_frame
		airborne += int(not _player.is_on_floor())
	_check(airborne == 0, "%.0f degrees: a dodge downhill stays on the slope (%d frames airborne)" % [degrees, airborne])
	ground.free()


## Walkable ground that turns too steep part way up, where the player is already on a slope.
func _steeper_part_way(walkable: float, too_steep: float) -> void:
	var ground := Node3D.new()
	_main.add_child(ground)
	_box(Vector3(0, FLOOR_Y - 0.5, TOE_Z + 6.0), Vector3(8, 1, 12)).reparent(ground)
	var bend := TOE_Z - 1.5 / tan(deg_to_rad(walkable))
	var end := bend - 3.0 / tan(deg_to_rad(too_steep))
	for piece: Array in [[TOE_Z, 0.0, bend, 1.5], [bend, 1.5, end, 4.5]]:
		var points := PackedVector3Array()
		for x: float in [-4.0, 4.0]:
			points.append(Vector3(x, FLOOR_Y - 1.0, piece[0]))
			points.append(Vector3(x, FLOOR_Y + piece[1], piece[0]))
			points.append(Vector3(x, FLOOR_Y + piece[3], piece[2]))
			points.append(Vector3(x, FLOOR_Y - 1.0, piece[2]))
		var wedge := ConvexPolygonShape3D.new()
		wedge.points = points
		var body := StaticBody3D.new()
		var col := CollisionShape3D.new()
		col.shape = wedge
		body.add_child(col)
		ground.add_child(body)
	await _place(Vector3(0, FLOOR_Y, TOE_Z + 3.0))
	Input.action_press("move_forward")
	Input.action_press("sprint")
	var highest := 0.0
	for i in 240:
		await physics_frame
		highest = maxf(highest, _player.global_position.y - FLOOR_Y)
	_release()
	_check(highest > 1.0 and highest < 1.6, "%.0f then %.0f degrees: stops at the bend (rose %.2f m)" % [walkable, too_steep, highest])
	ground.free()


## A slope that steepens a quarter degree every 5 cm, as rounded ground does: no part of it past the
## limit may ever count as floor. (Godot itself allows about half a degree over.)
func _curving_up() -> void:
	var faces := PackedVector3Array()
	var from := Vector2(TOE_Z, FLOOR_Y)
	for i in 65:
		var angle := deg_to_rad(40.0 + i * 0.25)
		var to := from + Vector2(-cos(angle), sin(angle)) * 0.05
		for c: Vector2 in [Vector2(-4, 0), Vector2(4, 1), Vector2(4, 0), Vector2(-4, 0), Vector2(-4, 1), Vector2(4, 1)]:
			var end := to if c.y > 0.0 else from
			faces.append(Vector3(c.x, end.y, end.x))
		from = to
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	_main.add_child(body)
	var ground := _box(Vector3(0, FLOOR_Y - 0.5, TOE_Z + 6.0), Vector3(8, 1, 12))
	var steepest := 0.0
	var highest := 0.0
	for i in 8:
		await _place(Vector3(0, FLOOR_Y, TOE_Z + 1.0 + i * 0.008), 5)
		Input.action_press("move_forward")
		for f in 180:
			await physics_frame
			highest = maxf(highest, _player.global_position.y - FLOOR_Y)
			if _player.is_on_floor():
				steepest = maxf(steepest, rad_to_deg(_player.get_floor_angle()))
		_release()
	_check(highest > 0.6, "ground curving up: climbs to the limit without sticking on the way (rose %.2f m)" % highest)
	_check(steepest < 45.7, "and nothing past the limit counts as floor (steepest %.1f degrees)" % steepest)
	body.free()
	ground.free()


## Every rock low enough to jump is solid from the side and holds a player who lands on it.
func _rocks() -> void:
	var rocks := []
	var solid := 0
	for body: StaticBody3D in _main.find_children("Colliders", "StaticBody3D", true, false):
		for col: CollisionShape3D in body.get_children():
			solid += 1
			var box := AABB(col.global_transform * (col.shape as ConvexPolygonShape3D).points[0], Vector3.ZERO)
			for point: Vector3 in (col.shape as ConvexPolygonShape3D).points:
				box = box.expand(col.global_transform * point)
			var mid := box.get_center()
			var ground: float = _main.terrain.height_at(mid.x, mid.z)
			var rise := box.end.y - ground
			# Dry, level ground, away from the edge of the map.
			var level := absf(_main.terrain.height_at(mid.x + 2.0, mid.z) - ground) < 0.4 and absf(_main.terrain.height_at(mid.x, mid.z + 2.0) - ground) < 0.4
			if rise > 0.6 and rise < 1.35 and level and ground > -0.3 and ground < 2.0:
				rocks.append({"mid": mid, "ground": ground, "rise": rise, "half": maxf(box.size.x, box.size.z) * 0.5})
	_check(solid == 36, "all 36 scattered rocks have colliders (%d)" % solid)
	var mounted := 0
	var blocked := 0
	for rock: Dictionary in rocks:
		if await _walk_into(rock):
			blocked += 1
		if await _jump_onto(rock):
			mounted += 1
		else:
			print("      could not stand on the rock at %s, %.2f m high" % [rock.mid, rock.rise])
	_check(rocks.size() >= 2 and mounted == rocks.size(), "the player jumps onto a rock and stands on it (%d of %d)" % [mounted, rocks.size()])
	_check(blocked > 0, "and cannot walk through one (%d of %d stopped him or lifted him)" % [blocked, rocks.size()])


func _approach(rock: Dictionary, angle: float) -> void:
	var from: Vector3 = rock.mid + Vector3(sin(angle), 0, cos(angle)) * (rock.half + 1.5)
	from.y = _main.terrain.height_at(from.x, from.z) + 0.1
	await _place(from)
	_player._yaw.rotation.y = angle


func _over(rock: Dictionary) -> float:
	return Vector2(_player.global_position.x - rock.mid.x, _player.global_position.z - rock.mid.z).length()


## True if walking at the rock never puts his feet inside its middle at ground level.
func _walk_into(rock: Dictionary) -> bool:
	await _approach(rock, 0.0)
	Input.action_press("move_forward")
	var through := false
	for i in 90:
		await physics_frame
		through = through or (_over(rock) < 0.25 and _player.global_position.y - rock.ground < 0.15)
	_release()
	return not through


func _jump_onto(rock: Dictionary) -> bool:
	for side in 4:
		await _approach(rock, side * PI / 2.0)
		Input.action_press("move_forward")
		var jumped := false
		for i in 120:
			await physics_frame
			if not jumped and _over(rock) < rock.half + 0.7:
				jumped = true
				_key(KEY_SPACE, true)
			if jumped and _over(rock) < 0.3:
				break
		_release()
		_key(KEY_SPACE, false)
		await _frames(60)
		var height: float = _player.global_position.y - rock.ground
		var stood := true
		for i in 30:
			await physics_frame
			stood = stood and _player.is_on_floor() and absf(_player.global_position.y - rock.ground - height) < 0.05
		if stood and height > 0.4:
			return true
	return false


## A real key event: the jump is buffered from input, as in play.
func _key(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)


## South from the square, down the lane and over the bridge to the far bank.
func _lane_and_bridge() -> void:
	var goal := Terrain.river_z(0.0) + 10.0
	await _place(Vector3(0, 0.3, 0), 60)
	_player._yaw.rotation.y = PI
	await _travel("the lane and bridge", func(): return _player.global_position.z > goal, 60 * 10)
	_check(_player.global_position.z > goal, "reaches the far bank (z=%.1f, y=%.2f)" % [_player.global_position.z, _player.global_position.y])


## Up the northern hills and back. Past z = -60 they are too steep to walk.
func _hills() -> void:
	var start := Vector3(0, 0, -52)
	await _place(Vector3(start.x, _main.terrain.height_at(start.x, start.z) + 0.2, start.z), 60)
	var low := _player.global_position.y
	_player._yaw.rotation.y = 0.0
	await _travel("the hill up", func(): return _player.global_position.z < -59.0, 60 * 6)
	var high := _player.global_position.y
	_check(_player.global_position.z < -59.0 and high - low > 4.0, "climbs the hill (%.1f m up, z=%.1f)" % [high - low, _player.global_position.z])
	# Stop first: with ground acceleration, turning straight back would read as a snag.
	await _frames(30)
	_player._yaw.rotation.y = PI
	await _travel("the hill down", func(): return _player.global_position.z > start.z, 60 * 6)
	_check(_player.global_position.z > start.z, "comes back down (z=%.1f)" % _player.global_position.z)


## Walks forward until `done`, on the real ground: never falling through it, leaving it, or snagging.
func _travel(where: String, done: Callable, limit: int) -> void:
	var space := _player.get_world_3d().direct_space_state
	var walk := Player.WALK_SPEED * _sim.modifiers()[0]
	var airborne := 0
	var lowest := 0.0
	var highest := 0.0
	var stalled := 0
	var longest_stall := 0
	Input.action_press("move_forward")
	for i in limit:
		var from := _player.global_position
		await physics_frame
		var p := _player.global_position
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.0, p + Vector3.DOWN * 20.0, 1, [_player.get_rid()]))
		var gap: float = p.y - hit.position.y if not hit.is_empty() else INF
		lowest = minf(lowest, gap)
		highest = maxf(highest, gap)
		if not _player.is_on_floor():
			airborne += 1
		# Under half walking pace is a snag if it lasts.
		stalled = stalled + 1 if Vector2(p.x - from.x, p.z - from.z).length() * 60.0 < walk * 0.5 else 0
		longest_stall = maxi(longest_stall, stalled)
		if done.call():
			break
	_release()
	_check(airborne < 10 and lowest > -0.05 and highest < 0.3, "%s: stays on the ground (%d frames airborne, %.2f to %.2f m above it)" % [where, airborne, lowest, highest])
	_check(longest_stall < 10, "%s: does not snag (longest stall %d frames)" % [where, longest_stall])


func _place(at: Vector3, settle := 20) -> void:
	_release()
	_player.recover()
	_sim.revive(_player.actor_id)
	_player.global_position = at
	_player._yaw.rotation.y = 0.0
	_player._visual.rotation.y = 0.0
	await _frames(settle)


func _release() -> void:
	for action: String in ["move_forward", "sprint"]:
		Input.action_release(action)


## Down and up again, as a tap of the jump key is.
func _press_jump() -> void:
	_key(KEY_SPACE, true)
	_key(KEY_SPACE, false)
	# Input arrives per drawn frame.
	await process_frame
	await process_frame


## Ground speed over one physics frame, measured from where the player was.
func _speed(from: Vector3) -> float:
	var d := _player.global_position - from
	return Vector2(d.x, d.z).length() / DT


func _speeds(n: int) -> Array[float]:
	var out: Array[float] = []
	for i in n:
		var from := _player.global_position
		await physics_frame
		out.append(_speed(from))
	return out


func _stamina() -> float:
	return _sim.vitals(_player.actor_id)[3]


func _camera_distance() -> float:
	return _player._yaw.global_position.distance_to(_player._camera.global_position)


func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	body.position = at
	_main.add_child(body)
	return body


## A floor, a ramp of the given angle rising towards -z from `TOE_Z`, and a flat top.
func _ramp(degrees: float, height: float) -> Node3D:
	var ramp := Node3D.new()
	_main.add_child(ramp)
	var run := height / tan(deg_to_rad(degrees))
	var wedge := ConvexPolygonShape3D.new()
	var points := PackedVector3Array()
	for x: float in [-4.0, 4.0]:
		points.append(Vector3(x, FLOOR_Y - 1.0, TOE_Z))
		points.append(Vector3(x, FLOOR_Y, TOE_Z))
		points.append(Vector3(x, FLOOR_Y + height, TOE_Z - run))
		points.append(Vector3(x, FLOOR_Y - 1.0, TOE_Z - run))
	wedge.points = points
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = wedge
	body.add_child(col)
	ramp.add_child(body)
	_box(Vector3(0, FLOOR_Y - 0.5, TOE_Z + 6.0), Vector3(8, 1, 12)).reparent(ramp)
	_box(Vector3(0, FLOOR_Y + height - 0.5, TOE_Z - run - 4.0), Vector3(8, 1, 8)).reparent(ramp)
	return ramp
