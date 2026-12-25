extends SceneTree
## Seeded random-input soak of the whole game. Reports, fixes nothing.
## godot --headless --audio-driver Dummy --fixed-fps 60 -s res://tests/soak.gd -- --seed=1 --minutes=60
## Every run is a pure function of its seed (checked by the `state` line at the end). Findings are
## printed as `FINDING <kind> seed=.. frame=.. {details}`; a replay stops at --stop=<frame>.
## Give each process its own XDG_DATA_HOME: the save file lives there.

const F := 60
## Never the player's own save: XDG_DATA_HOME does not move user:// on macOS.
const SAVE := "user://soak.ron"

var rng := RandomNumberGenerator.new()
var seed_n := 1
var limit := 60 * 60 * F
var frame := 0
var main: Node3D
var player: Player
var sim: SimWorld
var terrain: Terrain
var seen := {}
var counts := {}
var bandit_n := 0
var last_wake := -100000
var last_woke_at := Vector3.ZERO
var fell_at := Vector3.ZERO
var furthest := 0.0
var _air_f := 0
var defeats := 0
var saves := 0
var loads := 0
var relaunches := 0
var rests := 0
var ambushes := 0
var fires_built := 0
var fought := 0
var has_save := false
var trace := false
var samples: Array[String] = []
var _bandit_still := {}
var _inside_s := 0
var _done := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		match a.get_slice("=", 0):
			"--seed": seed_n = int(v)
			"--minutes": limit = int(float(v) * 60.0 * F)
			"--stop": limit = int(v)
			"--trace": trace = true
	node_added.connect(_seed_bandit)
	_run.call_deferred()


## A bandit's own generator is randomly seeded by default, which would make no run repeatable.
func _seed_bandit(n: Node) -> void:
	if n is Bandit:
		bandit_n += 1
		n.rng.seed = seed_n * 100003 + bandit_n


func _run() -> void:
	seed(seed_n)
	rng.seed = seed_n
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	await _launch()
	print("mouse captured: ", Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
	var weights := {"travel": 30, "mash": 12, "fight": 16, "wait": 10, "lose": 4, "rest": 9,
		"chores": 10, "save": 4, "load": 4, "relaunch": 1, "fire_trip": 3, "march": 7}
	var total := 0
	for k in weights:
		total += weights[k]
	var next_sample := 0
	while frame < limit:
		if frame >= next_sample:
			_sample()
			next_sample += 5 * 60 * F
		var r := rng.randi() % total
		for k: String in weights:
			r -= weights[k]
			if r < 0:
				counts[k] = counts.get(k, 0) + 1
				if trace:
					print("t=%d %s at %s" % [frame, k, player.global_position.snappedf(0.1)])
				await call("_do_" + k)
				break
		_release()
		if player.controls_enabled == false:
			# E beside a villager opens a talk, which the bot only walks away from.
			main.dialogue_panel.close()
			main.rest_menu.close()
			await _step()
			if not player.controls_enabled:
				_find("softlock-controls", "", {"at": player.global_position})
	_sample()
	print("SAMPLES frame,nodes,objects,orphans,static_kB,sim_bandits_alive,scene_bandits,fires,save_bytes")
	for s in samples:
		print("SAMPLE ", s)
	print("STATS seed=%d sim_minutes=%d furthest=%d defeats=%d saves=%d loads=%d relaunches=%d rests=%d ambushes=%d fires=%d swings=%d %s" % [
		seed_n, frame / F / 60, furthest, defeats, saves, loads, relaunches, rests, ambushes, fires_built, fought, counts])
	print("state frame=%d pos=%s hash=%d" % [frame, player.global_position, hash(sim.save_string())])
	quit(0)


func _launch() -> void:
	main = load("res://main.tscn").instantiate()
	main.save_path = SAVE
	root.add_child(main)
	player = main.player
	sim = main.sim
	terrain = main.terrain
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	player.hurt.connect(_note_hurt)
	player.swung.connect(func(): fought += 1)
	_bandit_still.clear()
	await _step(30)


## `hurt` fires before main picks the player up, so this is where they fell.
func _note_hurt(result: String) -> void:
	if result.ends_with("+dead"):
		fell_at = player.global_position


func _defeated() -> void:
	defeats += 1
	if frame - last_wake < 8 * F:
		var foes := _roamers().map(func(f): return f.global_position)
		_find("defeat-within-8s-of-waking", _cell(fell_at, 4.0), {"fell": fell_at, "woke_at": last_woke_at,
			"foes_now": foes, "seconds": (frame - last_wake) / float(F), "fires": sim.fires()})
	last_wake = frame
	last_woke_at = player.global_position


# ------------------------------------------------------------- frames and detectors

func _step(n := 1) -> void:
	for i in n:
		if frame >= limit and limit > 0:
			return
		await physics_frame
		frame += 1
		var at := player.global_position
		furthest = maxf(furthest, Vector2(at.x, at.z).length())
		# Set from the defeat until main's next physics step, by a blow or by an empty belly alike.
		if main._defeat_handled:
			_defeated()
		# Never on a floor for 5 s on end: wedged, since no jump or fall lasts that long.
		_air_f = 0 if player.is_on_floor() else _air_f + 1
		if _air_f == 5 * F:
			_find("player-airborne-5s", _cell(at, 2.0), {"at": at, "vel": player.velocity})
		if _off_map(at):
			_find("player-fell", _cell(at, 16.0), {"at": at, "vel": player.velocity})
			player.recover()
			player.global_position = main._spawn_point
		if frame % F == 0:
			_each_second()


func _each_second() -> void:
	var at := player.global_position
	if _buried(at):
		_inside_s += 1
		if _inside_s == 3:
			_find("player-inside-solid", _cell(at, 2.0), {"at": at})
	else:
		_inside_s = 0
	var fires := sim.fires()
	var nodes: Array = main._fire_nodes
	if fires.size() == nodes.size():
		for i in fires.size():
			if is_instance_valid(nodes[i]) and nodes[i].global_position.distance_to(fires[i]) > 0.1:
				_find("campfire-drawn-elsewhere", "", {"sim": fires[i], "drawn": nodes[i].global_position})
	var in_scene := 0
	for b in main.bandits:
		if not is_instance_valid(b) or b.state == Bandit.State.DEAD or b.is_queued_for_deletion():
			continue
		in_scene += 1
		var p: Vector3 = b.global_position
		if _off_map(p):
			_find("bandit-fell", _cell(p, 16.0), {"at": p, "home": b.home})
		var key: int = b.get_instance_id()
		var was: Array = _bandit_still.get(key, [p, 0])
		var d: float = p.distance_to(player.global_position)
		if b.state == Bandit.State.CHASE and d > 3.0 and p.distance_to(was[0]) < 0.3:
			was[1] += 1
			if was[1] == 8:
				_find("bandit-wedged", _cell(p, 3.0), {"bandit": p, "player": player.global_position, "home": b.home})
		else:
			was = [p, 0]
		_bandit_still[key] = was
	var in_sim := _sim_bandits()
	if in_sim > in_scene:
		_find("sim-keeps-removed-bandits", "", {"sim_alive": in_sim, "scene": in_scene, "defeats": defeats})


func _sim_bandits() -> int:
	var n := 0
	for id in sim.actors_of_kind("bandit"):
		if sim.is_alive(id):
			n += 1
	return n


func _off_map(p: Vector3) -> bool:
	var edge := (Terrain.SIZE - 1) * 0.5
	return not p.is_finite() or absf(p.x) > edge or absf(p.z) > edge or p.y < terrain.height_at(p.x, p.z) - 2.0


## A thin core of the player's body overlaps something solid.
func _buried(at: Vector3) -> bool:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.15
	shape.height = 1.2
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = 1 | 4
	q.exclude = [terrain.get_rid(), player.get_rid()]
	q.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * 0.95)
	return not player.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


func _cell(p: Vector3, size: float) -> String:
	return "%d,%d" % [floori(p.x / size), floori(p.z / size)]


func _find(kind: String, where: String, details: Dictionary) -> void:
	var key := kind + where
	seen[key] = seen.get(key, 0) + 1
	if seen[key] == 1:
		print("FINDING %s seed=%d frame=%d %s" % [kind, seed_n, frame, details])


func _sample() -> void:
	var save := FileAccess.get_file_as_string(SAVE).length() if has_save else 0
	samples.append("%d,%d,%d,%d,%d,%d,%d,%d,%d" % [frame,
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_COUNT),
		Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), Performance.get_monitor(Performance.MEMORY_STATIC) / 1024,
		_sim_bandits(), main.bandits.size(), sim.fires().size(), save])
	print("SAMPLE ", samples[-1])


# ------------------------------------------------------------- input

func _key(key: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = pressed
		Input.parse_input_event(ev)


## Headless cannot capture the mouse, so a click there would only try to capture it: press directly.
func _click() -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if player.controls_enabled:
			player.press("attack")
		return
	for pressed: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		Input.parse_input_event(ev)


func _hold(action: String, on: bool) -> void:
	if on:
		Input.action_press(action)
	else:
		Input.action_release(action)


func _release() -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right", "sprint", "guard"]:
		Input.action_release(a)


func _face(to: Vector3, noise := 0.0) -> void:
	var d := to - player.global_position
	player._yaw.rotation.y = atan2(-d.x, -d.z) + rng.randf_range(-noise, noise)


func _roamers() -> Array:
	return main.bandits.filter(func(b): return is_instance_valid(b) and b.state != Bandit.State.DEAD)


func _goal() -> Vector3:
	var bz := Terrain.river_z(0.0)
	match rng.randi() % 8:
		0: return Vector3(rng.randf_range(-45, 45), 0, rng.randf_range(-20, 20))
		1:
			var solids := main.get_node("Village").find_children("*", "StaticBody3D", true, false)
			return (solids[rng.randi() % solids.size()] as Node3D).global_position
		2: return Vector3(rng.randf_range(-2.5, 2.5), 0, bz + rng.randf_range(-10, 10))
		3:
			var x := rng.randf_range(-110, 110)
			return Vector3(x, 0, Terrain.river_z(x) + rng.randf_range(-8, 8))
		4: return Vector3(rng.randf_range(-127, 127), 0, rng.randf_range(-127, 127))
		5:
			var a := rng.randf() * TAU
			return Vector3(cos(a), 0, sin(a)) * 200.0
		6:
			var h: Array = VillageLayout.HOUSES[rng.randi() % VillageLayout.HOUSES.size()]
			return Vector3(h[1] + rng.randf_range(-7, 7), 0, h[2] + rng.randf_range(-8, 8))
		_:
			var p: Node3D = main.pickups[rng.randi() % main.pickups.size()]
			return p.global_position


## Walk toward `goal` for up to `frames`, sidestepping, jumping and dodging on the way.
func _go(goal: Vector3, frames: int, antics := true) -> void:
	var end := frame + frames
	var last := player.global_position
	var veer := 0.0
	var tick := 0
	var stuck := 0
	var sprint := rng.randf() < 0.6
	while frame < end and frame < limit:
		if Vector2(goal.x - player.global_position.x, goal.z - player.global_position.z).length() < 1.2:
			break
		if tick % 20 == 0:
			_face(goal, 0.3)
			player._yaw.rotation.y += veer
		_hold("move_forward", true)
		_hold("sprint", sprint)
		if antics and rng.randf() < 0.01:
			_key(KEY_F)
		if antics and rng.randf() < 0.004:
			_key(KEY_SPACE)
		await _step()
		tick += 1
		if tick % 45 == 0:
			if player.global_position.distance_to(last) < 0.6 and player.controls_enabled:
				stuck += 1
				veer = rng.randf_range(-2.2, 2.2)
				_key(KEY_F)
				if stuck >= 4:
					_release()
					await _escape("travel")
					return
			else:
				stuck = 0
				veer = 0.0
			last = player.global_position
	_release()


## Can the player leave this spot at all? Tries 16 headings, walking, jumping and dodging.
func _escape(why: String) -> bool:
	var from := player.global_position
	var best := 0.0
	for i in 16:
		if i > 0:
			player.recover()
			player.global_position = from
		player._yaw.rotation.y = i * TAU / 16.0
		Input.action_press("move_forward")
		for f in 100:
			if f == 30 or f == 70:
				_key(KEY_F)
			await _step()
			best = maxf(best, Vector2(player.global_position.x - from.x, player.global_position.z - from.z).length())
			if best > 2.0:
				break
		Input.action_release("move_forward")
		if best > 2.0 or frame >= limit:
			return true
	_find("trapped-" + why, _cell(from, 2.0), {"at": from, "furthest": best, "solid": _buried(from),
		"foes": _roamers().map(func(f): return f.global_position)})
	player.recover()
	player.global_position = main._spawn_point
	await _step(30)
	return false


# ------------------------------------------------------------- behaviours

func _do_travel() -> void:
	await _go(_goal(), rng.randi_range(5, 40) * F)


## Hop one way for a long time, over whatever is there: the way to the edge of the map.
func _do_march() -> void:
	var heading := rng.randf() * TAU
	var veer := 0.0
	var last := player.global_position
	var sprint := rng.randf() < 0.7
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	for i in rng.randi_range(30, 90) * F:
		if frame >= limit:
			break
		player._yaw.rotation.y = heading + veer
		_hold("move_forward", true)
		_hold("sprint", sprint)
		if i % 40 == 0:
			_key(KEY_F)
		await _step()
		if i % 60 == 59:
			veer = side * 1.4 if player.global_position.distance_to(last) < 1.0 else 0.0
			last = player.global_position
	_release()


func _do_mash() -> void:
	var end := frame + rng.randi_range(3, 20) * F
	while frame < end and frame < limit:
		for a in ["move_forward", "move_back", "move_left", "move_right", "sprint", "guard"]:
			_hold(a, rng.randf() < (0.5 if a == "move_forward" else 0.25))
		player._yaw.rotation.y += rng.randf_range(-1.5, 1.5)
		for i in rng.randi_range(2, 30):
			if rng.randf() < 0.06:
				_key(KEY_F)
			if rng.randf() < 0.05:
				_key(KEY_SPACE)
			if rng.randf() < 0.08:
				_click()
			await _step()


func _do_fight() -> void:
	var foes := _roamers()
	if foes.is_empty() or rng.randf() < 0.08:
		foes = [main.dummy]
	var foe: Node3D = foes[rng.randi() % foes.size()]
	if foe.global_position.distance_to(player.global_position) > 14.0:
		await _go(foe.global_position, 40 * F, false)
	var end := frame + rng.randi_range(8, 40) * F
	var guard_bias := rng.randf()
	while frame < end and frame < limit and is_instance_valid(foe) and not foe.is_queued_for_deletion():
		if foe is Bandit and (foe.state == Bandit.State.DEAD or foe.global_position.distance_to(player.global_position) > 25.0):
			break
		_face(foe.global_position, 0.2)
		var d := foe.global_position.distance_to(player.global_position)
		_hold("move_forward", d > 1.8)
		_hold("move_back", d < 1.0)
		_hold("guard", rng.randf() < guard_bias * 0.6)
		if d < 2.8 and rng.randf() < 0.5:
			Input.action_release("guard")
			_click()
		if rng.randf() < 0.08:
			_key(KEY_SPACE)
		if rng.randf() < 0.03:
			_key(KEY_F)
		await _step(rng.randi_range(6, 25))


## Stand still near a bandit: he has to get to you.
func _do_wait() -> void:
	var foes := _roamers()
	if foes.is_empty():
		await _do_rest()
		return
	var foe: Bandit = foes[rng.randi() % foes.size()]
	if foe.global_position.distance_to(player.global_position) > 12.0:
		var around := Vector3(rng.randf_range(-9, 9), 0, rng.randf_range(-9, 9))
		await _go(foe.global_position + around, 50 * F)
	_release()
	await _step(F)
	if not is_instance_valid(foe) or foe.state == Bandit.State.DEAD or not player.controls_enabled:
		return
	var start := foe.global_position
	var at := player.global_position
	if start.distance_to(at) > 14.0 or foe.state == Bandit.State.FLEE or not player.is_on_floor():
		return
	var before := defeats
	var closest := INF
	var fled := false
	for i in 25 * F:
		await _step()
		if defeats != before or not is_instance_valid(foe) or foe.is_queued_for_deletion() or frame >= limit:
			return
		if foe.state in [Bandit.State.WINDUP, Bandit.State.STRIKE]:
			return
		fled = fled or foe.state == Bandit.State.FLEE
		closest = minf(closest, foe.global_position.distance_to(player.global_position))
	if not fled:
		_find("bandit-cannot-reach", _cell(at, 4.0), {"player": at, "bandit_from": start,
			"bandit_now": foe.global_position, "home": foe.home, "closest": closest, "state": Bandit.State.keys()[foe.state]})


## Let him kill you.
func _do_lose() -> void:
	var foes := _roamers()
	if foes.is_empty():
		return
	var foe: Bandit = foes[rng.randi() % foes.size()]
	await _go(foe.global_position, 40 * F, false)
	var before := defeats
	var end := frame + 60 * F
	while frame < end and frame < limit and defeats == before and is_instance_valid(foe) and foe.state != Bandit.State.DEAD:
		if foe.global_position.distance_to(player.global_position) > 3.0:
			await _go(foe.global_position, 2 * F, false)
		await _step(20)
	if defeats != before:
		await _after("defeat")


func _do_rest() -> void:
	_release()
	_key(KEY_R)
	await _step(3)
	var menu: RestMenu = main.rest_menu
	if not menu.visible:
		return
	if rng.randf() < 0.1:
		menu.close()
		return
	for k in ["sleep", "guard", "repair"]:
		menu._sliders[k].value = rng.randi_range(0, 8)
	await _step(rng.randi_range(1, 120))
	if not menu.visible:
		return
	if menu._rest_button.disabled:
		menu.close()
		return
	var n: int = main.bandits.size()
	menu._rest_button.pressed.emit()
	rests += 1
	if main.bandits.size() > n:
		ambushes += 1
		var b: Bandit = main.bandits[-1]
		if b.global_position.distance_to(player.global_position) > 14.0:
			_find("ambusher-far", "", {"at": b.global_position, "player": player.global_position})
	await _step(10)


func _do_chores() -> void:
	for i in rng.randi_range(1, 8):
		match rng.randi() % 6:
			0:
				var near: Array = main.pickups.filter(func(p): return p.visible)
				if not near.is_empty():
					await _go(near[rng.randi() % near.size()].global_position, 30 * F)
					_key(KEY_E)
			1:
				if sim.dropped_pack().size() > 0:
					await _go(sim.dropped_pack()[0], 30 * F)
				_key(KEY_E)
			2: _key(KEY_G)
			3: _key(KEY_1)
			4: _key(KEY_2)
			5:
				var n := sim.fires().size()
				_key(KEY_C)
				await _step(2)
				if sim.fires().size() > n:
					fires_built += 1
		await _step(5)


## Gather two armfuls, light a fire wherever the bot ends up, and go to get killed: the wake-up path.
func _do_fire_trip() -> void:
	for i in 2:
		var left: Array = main.pickups.filter(func(p): return p.visible)
		if left.is_empty():
			break
		await _go(left[rng.randi() % left.size()].global_position, 30 * F)
		_key(KEY_E)
		await _step(3)
	await _go(_goal(), rng.randi_range(3, 20) * F)
	await _step(F)
	var n := sim.fires().size()
	_key(KEY_C)
	await _step(3)
	if sim.fires().size() > n:
		fires_built += 1
		await _do_lose()


func _do_save() -> void:
	_key(KEY_F5)
	await _step(3)
	if FileAccess.file_exists(SAVE):
		has_save = true
		saves += 1


func _do_load() -> void:
	if not has_save:
		return
	_key(KEY_F9)
	await _step(2)
	loads += 1
	await _after("load")


## Quit and start again, then load: what a second sitting does.
func _do_relaunch() -> void:
	_release()
	main.queue_free()
	await physics_frame
	await physics_frame
	await _launch()
	relaunches += 1
	if has_save:
		await _do_load()


func _after(what: String) -> void:
	_release()
	await _step(90)
	if not sim.is_alive(player.actor_id):
		_find("softlock-dead-after-" + what, "", {"at": player.global_position})
	main.dialogue_panel.close()
	if not player.controls_enabled and not main.rest_menu.visible:
		_find("softlock-controls-after-" + what, "", {"at": player.global_position})
	if main.rest_menu.visible:
		main.rest_menu.close()
	if _buried(player.global_position):
		_find("inside-solid-after-" + what, _cell(player.global_position, 2.0), {"at": player.global_position, "fires": sim.fires()})
	if rng.randf() < 0.5 and frame < limit:
		await _escape("after-" + what)
