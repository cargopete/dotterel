extends SceneTree
## What the Hollin Bridge map promises, whatever stands on it:
##   walk    a bot walking any of 16 headings from the spawn never leaves the world
##   bandit  the roaming bandit can be noticed from the main lane, and reaches a player there
##   ambush  no ambusher is ever put inside a house, a solid object or the river
##   solid   the bridge parapets and the large props stop a body
##   load    a save made before the props were solid, and waking by a fire, leave the player free
##   room    villagers walk through nothing solid; what the player reaches for stays in reach
## godot --headless --fixed-fps 60 -s res://tests/world_contract.gd

const HEADINGS := 16
## Game seconds per heading: long enough to walk past the far corner of the terrain.
const WALK_S := 70.0
const FALL_MARGIN := 1.5
## The main lane runs east-west through the village on z = 0.
const LANE_HALF_LENGTH := 45
const LANE_EDGES: Array[float] = [-2.0, 0.0, 2.0]
const REACH_LIMIT_S := 20.0
## A spot lower than this is in the river channel.
const DRY_Y := -0.3
const BODY_RADIUS := 0.38
const AMBUSHES_PER_SPOT := 8
## The parts of a prop a walking body runs into, in metres above its foot.
const BODY_BAND := Vector2(0.2, 1.2)

var _failures := 0
var _main: Node3D
var _player: Player
var _terrain: Terrain
var _sim: SimWorld
var _space: PhysicsDirectSpaceState3D


func _initialize() -> void:
	create_timer(3600.0).timeout.connect(func():
		printerr("FAIL  the world contract did not finish")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	seed(1)
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	_player = _main.player
	_terrain = _main.terrain
	_sim = _main.sim
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await _frames(60)
	_space = _player.get_world_3d().direct_space_state

	_solid_parapets()
	await _parapets_hold()
	await _parapets_hold_a_jump()
	_solid_props()
	_room_rule()
	await _bandit_rule()
	for b: Bandit in _main.bandits:
		b.queue_free()
	_main.bandits.clear()
	await _frames(2)
	# Before the ambushes, which leave hundreds of bandits in the sim for every load to bring back.
	await _old_saves_load_free()
	_ambush_on_rest()
	_ambush_sweep()
	await _frames(2)
	await _walk_rule()

	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


# ---------------------------------------------------------------- walk

func _walk_rule() -> void:
	var fallen: Array[String] = []
	var furthest := 0.0
	for i in HEADINGS:
		var degrees := i * 360.0 / HEADINGS
		var result := await _walk(deg_to_rad(degrees))
		furthest = maxf(furthest, result.furthest)
		if result.fell != null:
			fallen.append("%.1f deg at %s" % [degrees, result.fell])
	_check(fallen.is_empty(), "walk: %d headings from the spawn stay in the world (furthest %.0f m); %d fell: %s" % [HEADINGS, furthest, fallen.size(), "; ".join(fallen)])


## Walks on one compass heading (0 is north), jumping and sidestepping whatever stops the bot.
func _walk(heading: float) -> Dictionary:
	_player.recover()
	_player.global_position = _main._spawn_point
	var edge := (Terrain.SIZE - 1) * 0.5
	var last := _player.global_position
	var veer := 0.0
	var side := 1.0
	var furthest := 0.0
	var fell = null
	for f in int(WALK_S * 60.0):
		_player._yaw.rotation.y = -(heading + veer)
		Input.action_press("move_forward")
		Input.action_press("sprint")
		await physics_frame
		var at := _player.global_position
		furthest = maxf(furthest, Vector2(at.x, at.z).length())
		if absf(at.x) > edge or absf(at.z) > edge or at.y < _terrain.height_at(at.x, at.z) - FALL_MARGIN:
			fell = at.snappedf(0.1)
			break
		if f % 60 == 59:
			if at.distance_to(last) < 1.0:
				_player.start_jump()
				veer = side * deg_to_rad(80.0)
				side = -side
			else:
				veer = 0.0
			last = at
	Input.action_release("move_forward")
	Input.action_release("sprint")
	return {"fell": fell, "furthest": furthest}


# ---------------------------------------------------------------- bandit

func _bandit_rule() -> void:
	var bandit: Bandit = _main.bandits[0]
	var home := bandit.home
	var seen_from: Array[Vector3] = []
	var closest := INF
	for x in range(-LANE_HALF_LENGTH, LANE_HALF_LENGTH + 1):
		for z in LANE_EDGES:
			var p := Vector3(x, 0.0, z)
			var d := Vector2(p.x - home.x, p.z - home.z).length()
			closest = minf(closest, d)
			if d < Bandit.AGGRO_RANGE - 0.5 and _ray(p + Vector3.UP * 1.6, home + Vector3.UP * 1.2).is_empty():
				seen_from.append(p)
	_check(not seen_from.is_empty(), "bandit: in sight and within %.0f m of the main lane (%d spots; nearest lane point is %.1f m from his home %s)" % [Bandit.AGGRO_RANGE, seen_from.size(), closest, home.snappedf(0.1)])

	# With nowhere to be noticed from, still ask whether he could get to the lane at all.
	var from: Array[Vector3] = seen_from
	if from.is_empty():
		from = [Vector3(clampf(home.x, -LANE_HALF_LENGTH, LANE_HALF_LENGTH), 0.0, 0.0)]
	var tried := 0
	var stuck: Array[Vector3] = []
	for i in range(0, from.size(), 4):
		tried += 1
		if not await _reaches(bandit, from[i]):
			stuck.append(from[i])
	_check(stuck.is_empty(), "bandit: notices and reaches a player on the lane from %d of %d sampled spots %s" % [tried - stuck.size(), tried, stuck])


func _reaches(bandit: Bandit, at: Vector3) -> bool:
	_player.recover()
	_player.global_position = at + Vector3.UP * 0.1
	bandit.reset_to_home()
	for f in int(REACH_LIMIT_S * 60.0):
		await physics_frame
		if bandit.state != Bandit.State.IDLE and bandit.global_position.distance_to(_player.global_position) <= Bandit.REACH:
			# Away before the blow, so one trial does not wear the player down for the next.
			bandit.reset_to_home()
			_player.global_position = _main._spawn_point
			return true
	return false


# ---------------------------------------------------------------- ambush

## Why a bandit must not stand at `at`, or "".
func _bad_spot(at: Vector3) -> String:
	if Terrain.height_fn(at.x, at.z) < DRY_Y:
		return "river"
	if VillageLayout.footprint_distance(at.x, at.z) < BODY_RADIUS:
		return "house"
	var shape := CapsuleShape3D.new()
	shape.radius = BODY_RADIUS
	shape.height = 1.8
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = 1
	q.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, Terrain.height_fn(at.x, at.z) + 1.2, at.z))
	for hit: Dictionary in _space.intersect_shape(q):
		if hit.collider != _terrain:
			return "solid object"
	return ""


## Where resting is riskiest: against every side of every house, on the bridge and on the banks.
func _rest_spots() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for h: Array in VillageLayout.HOUSES:
		var half: Vector2 = VillageLayout.HALF[h[0]]
		for side: Vector2 in [Vector2(half.x + 1.0, 0), Vector2(-half.x - 1.0, 0), Vector2(0, half.y + 1.0), Vector2(0, -half.y - 1.0)]:
			var p := side.rotated(-deg_to_rad(h[3])) + Vector2(h[1], h[2])
			out.append(Vector3(p.x, 0.1, p.y))
	var bridge_z := Terrain.river_z(VillageLayout.BRIDGE_X)
	out.append(Vector3(0, 0.1, bridge_z))
	for x: float in [-20.0, -8.0, 8.0, 20.0]:
		out.append(Vector3(x, 0.1, Terrain.river_z(x) - 8.0))
	return out


## Through the real rest menu handler, so this holds for however main.gd picks the spot.
func _ambush_on_rest() -> void:
	var counts := {}
	var total := 0
	var example := ""
	for spot in _rest_spots():
		var got := 0
		for attempt in AMBUSHES_PER_SPOT * 5:
			if got == AMBUSHES_PER_SPOT:
				break
			_player.global_position = spot
			_sim.set_position(_player.actor_id, spot)
			var before: int = _main.bandits.size()
			_main._on_rested(8, 0, 0)
			if _main.bandits.size() == before:
				continue
			got += 1
			total += 1
			var b: Bandit = _main.bandits.pop_back()
			var why := _bad_spot(b.position)
			if not why.is_empty():
				counts[why] = counts.get(why, 0) + 1
				if example.is_empty():
					example = "e.g. resting at %s put one in the %s at %s" % [spot.snappedf(0.1), why, b.position.snappedf(0.1)]
			# Out of the tree at once, so he is not an obstacle for the next one.
			_main.remove_child(b)
			b.queue_free()
	_player.recover()
	_check(total > 100 and counts.is_empty(), "ambush: %d ambushes after resting, bad spots %s %s" % [total, counts, example])


## Every place a player can stand in and around the village, at every draw of the ambush angle.
func _ambush_sweep() -> void:
	if not _main.has_method("ambush_spot"):
		_check(false, "ambush: main.gd has no ambush_spot(), so spawn spots cannot be swept")
		return
	var bad := 0
	var total := 0
	var example := ""
	for x in range(-60, 61, 2):
		for z in range(-40, 57, 2):
			var around := Vector3(x, 0.0, z)
			if not _bad_spot(around).is_empty():
				continue
			for i in HEADINGS:
				total += 1
				var at: Vector3 = _main.ambush_spot(around, i * TAU / HEADINGS)
				var why := _bad_spot(at)
				var d := Vector2(at.x - x, at.z - z).length()
				if why.is_empty() and (d < 4.0 or d > 12.0):
					why = "wrong distance %.1f" % d
				if not why.is_empty():
					bad += 1
					example = "e.g. around %s: %s at %s" % [around, why, at.snappedf(0.1)]
	_check(bad == 0, "ambush: %d of %d swept spawn spots are bad %s" % [bad, total, example])


# ---------------------------------------------------------------- solid

func _solid_parapets() -> void:
	var bridge_z := Terrain.river_z(VillageLayout.BRIDGE_X)
	var open := 0
	var total := 0
	for side: float in [-1.0, 1.0]:
		for i in range(-14, 15):
			for y: float in [0.2, 0.7]:
				total += 1
				var z := bridge_z + i * 0.5
				# The visible parapet's inner face is 1.31 m out from the middle of the deck.
				var hit := _ray(Vector3(0, y, z), Vector3(side * 2.5, y, z))
				if hit.is_empty() or absf(hit.position.x) > 1.45:
					open += 1
	_check(open == 0, "solid: bridge parapets stop a ray (%d of %d probes pass through)" % [open, total])


func _parapets_hold() -> void:
	var bridge_z := Terrain.river_z(VillageLayout.BRIDGE_X)
	var over: Array[String] = []
	var walks := 0
	for side: float in [-1.0, 1.0]:
		for dz: float in [-4.0, 0.0, 4.0]:
			walks += 1
			_player.recover()
			_player.global_position = Vector3(0, 0.1, bridge_z + dz)
			_player._yaw.rotation.y = -side * PI / 2.0
			Input.action_press("move_forward")
			await _frames(120)
			Input.action_release("move_forward")
			var at := _player.global_position
			if at.y < -0.2 or absf(at.x) > 1.35:
				over.append(str(at.snappedf(0.1)))
	_check(over.is_empty(), "solid: walking sideways on the bridge stays on the deck (%d of %d walked off %s)" % [over.size(), walks, over])


## Jumps at both parapets, straight and aslant, and again from wherever the last one ended.
func _parapets_hold_a_jump() -> void:
	var bridge_z := Terrain.river_z(VillageLayout.BRIDGE_X)
	var over: Array[String] = []
	var tried := 0
	var unjumped := 0
	for side: float in [-1.0, 1.0]:
		for dz: float in [-4.0, 0.0, 4.0]:
			for slant: float in [-0.7, 0.0, 0.7]:
				# From the middle of the deck, and from hard against the parapet.
				for x: float in [0.0, 0.9]:
					tried += 1
					var rose := false
					_player.recover()
					_player.global_position = Vector3(side * x, 0.05, bridge_z + dz)
					_player._yaw.rotation.y = -side * PI / 2.0 + slant
					await _frames(30)
					Input.action_press("move_forward")
					for f in 180:
						if f % 45 == 0:
							_press(KEY_SPACE)
						await physics_frame
						var at := _player.global_position
						rose = rose or at.y > 0.5
						# Past the parapet's outer face, alongside the bridge and not off its end.
						if absf(at.x) > 1.9 and absf(at.z - bridge_z) < 7.0:
							over.append("from %s at %s" % [Vector3(side * x, 0, bridge_z + dz).snappedf(0.1), at.snappedf(0.1)])
							break
					Input.action_release("move_forward")
					if not rose:
						unjumped += 1
	_check(over.is_empty() and unjumped == 0, "solid: a jump does not clear the bridge parapets (%d of %d tries got over, %d never jumped) %s" % [over.size(), tried, unjumped, ", ".join(over.slice(0, 3))])


## The key itself, as a player presses it.
func _press(key: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.keycode = key
		ev.pressed = pressed
		Input.parse_input_event(ev)


func _solid_props() -> void:
	var hollow: Array[String] = []
	var total := 0
	for group: String in ["Props", "Lanterns", "Fences"]:
		for prop: Node3D in _main.get_node("Village/" + group).get_children():
			var points := _body_points(prop)
			if points.is_empty():
				continue
			total += 1
			var covered := 0
			for p in points:
				if _inside(prop, p):
					covered += 1
			if covered < points.size() * 0.9:
				var model := prop.scene_file_path.get_file().get_basename()
				hollow.append("%s (%d%%)" % [model, covered * 100 / points.size()])
	_check(total > 30 and hollow.is_empty(), "solid: props a body can run into have colliders (%d of %d do not: %s)" % [hollow.size(), total, ", ".join(hollow)])


## Points spread over the surface of `prop`'s meshes, at the height a walking body meets them.
func _body_points(prop: Node3D) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var foot := prop.global_position.y
	for mi: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
		var faces := mi.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			var a := mi.global_transform * faces[i]
			var b := mi.global_transform * faces[i + 1]
			var c := mi.global_transform * faces[i + 2]
			var n := clampi(ceili(maxf(a.distance_to(b), a.distance_to(c)) / 0.25), 1, 16)
			for u in n + 1:
				for v in n + 1 - u:
					var p := a + (b - a) * (float(u) / n) + (c - a) * (float(v) / n)
					if p.y - foot >= BODY_BAND.x and p.y - foot <= BODY_BAND.y:
						out.append(p)
	# A few hundred, spread evenly, are plenty.
	var step := maxi(out.size() / 300, 1)
	var some: Array[Vector3] = []
	for i in range(0, out.size(), step):
		some.append(out[i])
	return some


## Whether `p` is within 15 cm of a collider that belongs to `prop`.
func _inside(prop: Node3D, p: Vector3) -> bool:
	var ball := SphereShape3D.new()
	ball.radius = 0.15
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = ball
	q.collision_mask = 1
	q.transform = Transform3D(Basis.IDENTITY, p)
	for hit: Dictionary in _space.intersect_shape(q):
		if prop.is_ancestor_of(hit.collider):
			return true
	return false


# ---------------------------------------------------------------- room

func _room_rule() -> void:
	# A villager is moved by setting their position, which no collider stops.
	var through: Array[String] = []
	for entry: Array in _main.VILLAGERS:
		var from := Vector2(entry[3].x, entry[3].y)
		var to := Vector2(entry[4].x, entry[4].y)
		var steps := ceili(from.distance_to(to) / 0.1)
		for i in steps + 1:
			var p := from.lerp(to, float(i) / steps)
			var what := _solid_at(Vector3(p.x, Terrain.height_fn(p.x, p.y), p.y), 0.4)
			if what:
				through.append("%s walks into %s at %s" % [entry[0], what.owner.name if what.owner else what.name, p.snappedf(0.1)])
				break
	_check(through.is_empty(), "room: villagers walk through nothing solid %s" % [through])

	var reach: Array[Vector3] = []
	for node: Node3D in _main.pickups:
		reach.append(node.global_position)
	reach.append(_main.camp.chest.global_position)
	reach.append(_sim.inn_bed())
	var shut: Array[String] = []
	for at in reach:
		var free := false
		# Somewhere to stand within INTERACT_RANGE of it.
		for d: float in [0.0, 0.7, 1.2, 1.7]:
			for i in 16:
				var p := at + Vector3(cos(i * TAU / 16.0), 0, sin(i * TAU / 16.0)) * d
				if not _solid_at(Vector3(p.x, Terrain.height_fn(p.x, p.z), p.z), 0.38):
					free = true
		if not free:
			shut.append(str(at.snappedf(0.1)))
	_check(shut.is_empty(), "room: %d pickups, chest and bed, %d out of reach %s" % [reach.size(), shut.size(), shut])
	# The log pile's collider is for the village stacks. What you pick up, drop or light is not solid.
	var solid: Array = (_main.pickups + _main._fire_nodes + [_main._pack_node, _main._bedroll_node, _main.camp]).filter(
			func(n): return not n.find_children("*", "CollisionShape3D", true, false).is_empty())
	_check(solid.is_empty(), "room: pickups, pack, bedroll, fires and camp can be walked through: %d are solid" % solid.size())


## The first solid thing a body of `radius` standing at `foot` would be in, villagers and the ground aside.
func _solid_at(foot: Vector3, radius: float) -> Node:
	var shape := CapsuleShape3D.new()
	shape.radius = radius
	shape.height = 1.6
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = 1
	q.exclude = [_terrain.get_rid()]
	q.transform = Transform3D(Basis.IDENTITY, foot + Vector3.UP * 1.1)
	for hit: Dictionary in _space.intersect_shape(q):
		if not hit.collider is Villager:
			return hit.collider
	return null


# ---------------------------------------------------------------- load

## Saving writes wherever the player stands, so putting them inside what is solid now and saving is
## what a save from before it was solid looks like.
func _old_saves_load_free() -> void:
	var path := "user://world_contract.ron"
	var trapped: Array[String] = []
	var perched: Array[String] = []
	var total := 0
	# The three barrels near (-5.3, -8.8), and the ground between and round them.
	for i in 9:
		for j in 7:
			var at := Vector3(-6.1 + i * 0.2, 0.05, -9.2 + j * 0.2)
			total += 1
			await _save_and_load(path, at)
			if _player.global_position.y > 0.3:
				perched.append(str(_player.global_position.snappedf(0.1)))
			if not await _can_walk_away():
				trapped.append(str(at.snappedf(0.1)))
	_check(trapped.is_empty(), "load: of %d saves among the barrels, %d leave the player stuck %s" % [total, trapped.size(), ", ".join(trapped.slice(0, 6))])
	# Against the foot of a lantern, which is low enough to be taken for ground.
	for dx: float in [-0.3, 0.0, 0.3]:
		for dz: float in [-0.3, 0.0, 0.3]:
			await _save_and_load(path, Vector3(4.2 + dx, 0.05, -3.2 + dz))
			if _player.global_position.y > 0.3:
				perched.append(str(_player.global_position.snappedf(0.1)))
	_check(perched.is_empty(), "load: nobody is put on top of a barrel or a lantern's foot (%d were: %s)" % [perched.size(), ", ".join(perched.slice(0, 4))])

	# Where a parapet now stands, at the edge of the deck.
	var bridge_z := Terrain.river_z(VillageLayout.BRIDGE_X)
	var lost: Array[String] = []
	total = 0
	for x: float in [-1.75, -1.65, -1.55, 1.55, 1.65, 1.75]:
		# On the deck, and on top of the parapet, where a jump used to be able to end.
		for dz_y: Vector2 in [Vector2(-4, 0.05), Vector2(0, 0.05), Vector2(4, 0.05), Vector2(0, 0.92)]:
			var at := Vector3(x, dz_y.y, bridge_z + dz_y.x)
			total += 1
			await _save_and_load(path, at)
			var now := _player.global_position
			if now.y < -0.2 or absf(now.x) > 1.35 or absf(now.z - at.z) > 1.0 or not await _can_walk_away():
				lost.append("%s -> %s" % [at.snappedf(0.01), now.snappedf(0.01)])
	_check(lost.is_empty(), "load: of %d saves at the edge of the bridge deck, %d do not load onto the deck %s" % [total, lost.size(), ", ".join(lost.slice(0, 4))])

	# A spot that was never in anything is not to be touched.
	var moved: Array[String] = []
	# The last is against a house wall, and the one before it on top of a barrel.
	for at: Vector3 in [Vector3(0, 0.05, 6), Vector3(1.29 - 0.36, 0.05, bridge_z), Vector3(-5.4, 0.97, -8.2), Vector3(-7.0, 0.05, -7.9)]:
		_player.recover()
		_player.global_position = at
		_main.save_game(path)
		_main.load_game(path)
		if _player.global_position.distance_to(at) > 0.001:
			moved.append("%s -> %s" % [at, _player.global_position])
	_check(moved.is_empty(), "load: a clear spot loads exactly where it was saved %s" % [moved])
	await _wake_is_free()
	await _bandit_loads_free(path)


## He walked through the barrels before they were solid, so a save can hold him among them.
func _bandit_loads_free(path: String) -> void:
	var held: Array[String] = []
	for at: Vector3 in [Vector3(-5.4, 0.05, -8.2), Vector3(-5.0, 0.05, -8.8)]:
		_player.recover()
		_player.global_position = _main._spawn_point
		var bandit: Bandit = _main.spawn_bandit(at, false)
		await _frames(1)
		bandit.global_position = at
		_main.save_game(path)
		_main.load_game(path)
		for b: Bandit in _main.bandits:
			if _solid_at(b.global_position, 0.3):
				held.append("%s -> %s" % [at, b.global_position.snappedf(0.1)])
			# Gone from the sim too, or the next load would bring him back.
			_sim.set_position(b.actor_id, Vector3(100, 0, 100))
			b.queue_free()
		_main.bandits.clear()
		await _frames(2)
	_check(held.is_empty(), "load: a bandit saved among the barrels loads clear of them %s" % [held])


## A fire lit 1.5 m west of a barrel would wake a beaten player inside it.
func _wake_is_free() -> void:
	_player.recover()
	_player.global_position = Vector3(-6.9, 0.05, -8.2)
	_sim.set_position(_player.actor_id, _player.global_position)
	for i in [0, 1]:
		_sim.pick_up(i, "firewood")
	if not _sim.build_fire():
		_check(false, "load: could not build the fire for the waking check")
		return
	_main._defeat_handled = false
	_main._on_defeated()
	await _frames(60)
	var at := _player.global_position
	_check(at.y < 0.3 and await _can_walk_away(), "load: waking by a fire beside a barrel leaves the player free %s" % at.snappedf(0.1))


## Saves at `at`, loads from somewhere else, and lets the player come to rest.
func _save_and_load(path: String, at: Vector3) -> void:
	_player.recover()
	_player.global_position = at
	_main.save_game(path)
	_player.global_position = _main._spawn_point
	_main.load_game(path)
	# The save brings the bandit back, and this is not about him.
	for b: Bandit in _main.bandits:
		b.queue_free()
	_main.bandits.clear()
	await _frames(60)


## Whether the player gets 1.5 m from where they are on one of 8 headings.
func _can_walk_away() -> bool:
	var from := _player.global_position
	for i in 8:
		_player.recover()
		_player.global_position = from
		_player._yaw.rotation.y = i * TAU / 8.0
		Input.action_press("move_forward")
		var away := false
		for f in 90:
			await physics_frame
			if Vector2(_player.global_position.x - from.x, _player.global_position.z - from.z).length() > 1.5:
				away = true
				break
		Input.action_release("move_forward")
		if away:
			return true
	return false


# ---------------------------------------------------------------- helpers

func _ray(from: Vector3, to: Vector3) -> Dictionary:
	return _space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1, [_player.get_rid()]))


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)
