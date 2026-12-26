extends SceneTree
## Co-op soak (issue #48): two seeded bots on synthetic pads 0 (P1) and 1 (P2). It prints one
## FAULT line per new fault and exits 1 if there was any. A seed replays the same run.
##   godot --headless --audio-driver Dummy --fixed-fps 60 -s res://tests/soak_coop/bot.gd -- --seed=1 --minutes=20 [--trace]
## Saves go to user://soak-coop/, never to camp.ron.

const DIR := "user://soak-coop"
const SAVE := DIR + "/camp.ron"
const F := 60
const A := JOY_BUTTON_A
const B := JOY_BUTTON_B
const X := JOY_BUTTON_X
const Y := JOY_BUTTON_Y
const L1 := JOY_BUTTON_LEFT_SHOULDER
const R1 := JOY_BUTTON_RIGHT_SHOULDER
const START := JOY_BUTTON_START
const QUEST_ITEM := "tally book"

var seed_n := 1
var limit := 20 * 60 * F
var trace := false
var rng := RandomNumberGenerator.new()
var main: Node3D
var sim: SimWorld
var frame := 0
var counts := {}
var faults := {}
var stages := {}
var history: Array[String] = []
var _dead_since := [-1, -1]
var _down_since := [-1, -1]
var _split_since := 0
var _was_split := false
var _idle := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			seed_n = int(arg.get_slice("=", 1))
		elif arg.begins_with("--minutes="):
			limit = int(float(arg.get_slice("=", 1)) * 60 * F)
		elif arg == "--trace":
			trace = true
	_run.call_deferred()


## A script error ends the bot's coroutine and would otherwise leave the game running for ever.
func _process(_delta: float) -> bool:
	_idle += 1
	if _idle > 3000:
		printerr("FAULT seed=%d frame=%d bot-stalled %s" % [seed_n, frame, history.slice(-8)])
		quit(1)
	return false


func _run() -> void:
	seed(seed_n)
	rng.seed = seed_n
	DirAccess.make_dir_recursive_absolute(DIR)
	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + file)
	# Threaded navigation updates land whenever the thread gets to them, so a seed would not replay.
	NavigationServer3D.map_set_use_async_iterations(root.get_world_3d().navigation_map, false)
	ProjectSettings.set_setting("navigation/world/region_use_async_iterations", false)
	await _launch()
	await _join()
	var weights := {"apart": 10, "together": 6, "solo_walk": 5, "fight": 9, "lose": 3, "cook": 4,
		"rest": 4, "panels": 9, "both_panels": 6, "talk": 4, "quest": 22, "drop": 3, "unplug": 4,
		"unplug_both": 1, "cross": 12, "long_unplug": 1, "save": 5, "load": 5, "roundtrip": 4, "mash": 6, "relaunch": 1}
	var total := 0
	for k in weights:
		total += weights[k]
	while frame < limit:
		var r := rng.randi() % total
		for k: String in weights:
			r -= weights[k]
			if r < 0:
				counts[k] = counts.get(k, 0) + 1
				_note("%s p1=%s p2=%s" % [k, _p(0).global_position.snappedf(0.1), _p(1).global_position.snappedf(0.1) if _p(1) else "-"])
				if not _p(1) and k != "relaunch" and rng.randf() < 0.8:
					await _join()
				await call("_do_" + k)
				break
		await _settle(r)
		for quest in ["cold_hearth", "reeves_tally"]:
			stages["%s:%s" % [quest, sim.quest_stage(quest)]] = true
	print("STATS seed=%d sim_minutes=%d %s" % [seed_n, frame / F / 60, counts])
	print("COVER seed=%d stages=%s" % [seed_n, stages.keys()])
	# Sorted: some of the save's maps come out in a different order in each process.
	var lines: Array = Array(sim.save_string().split("\n"))
	lines.sort()
	print("STATE seed=%d frame=%d hash=%d p1=%s" % [seed_n, frame, hash(lines), main.player.global_position])
	print("RESULT seed=%d faults=%d %s" % [seed_n, faults.size(), faults.keys()])
	quit(1 if faults else 0)


func _note(what: String) -> void:
	history.append("t=%d %s" % [frame, what])
	if history.size() > 40:
		history.pop_front()
	if trace:
		print(history[-1])


func _fault(kind: String, key: String, data: Dictionary = {}) -> void:
	var id := "%s:%s" % [kind, key]
	if faults.has(id):
		faults[id] += 1
		return
	faults[id] = 1
	print("FAULT seed=%d frame=%d %s %s" % [seed_n, frame, id, data])
	for line in history.slice(-6):
		print("    ", line)


# ------------------------------------------------------------- the game and the pads

func _launch() -> void:
	if main:
		main.free()
	main = load("res://main.tscn").instantiate()
	main.save_path = SAVE
	root.add_child(main)
	sim = main.sim
	# Mashing may find Quit in the pause menu.
	main.quit_game = func(): counts["quit"] = counts.get("quit", 0) + 1
	await _step(30)
	for id in [0, 1]:
		Input.joy_connection_changed.emit(id, false)
		Input.joy_connection_changed.emit(id, true)
		_neutral(id)
	_dead_since = [-1, -1]
	await _step(30)


func _p(i: int) -> Player:
	if i == 0:
		return main.player
	return main.coop.second


## The pad player `i` holds; -1 if theirs is out.
func _pad(i: int) -> int:
	return _p(i).input.device if _p(i) else _spare()


func _event(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _button(device: int, index: JoyButton, down: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = index
	ev.pressed = down
	_event(ev)


func _axis(device: int, axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = device
	ev.axis = axis
	ev.axis_value = value
	_event(ev)


func _stick(device: int, v: Vector2) -> void:
	_axis(device, JOY_AXIS_LEFT_X, v.x)
	_axis(device, JOY_AXIS_LEFT_Y, v.y)


func _neutral(device: int) -> void:
	_stick(device, Vector2.ZERO)
	_axis(device, JOY_AXIS_RIGHT_X, 0.0)
	_axis(device, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	for index in [A, B, X, Y, L1, R1, START]:
		if Input.is_joy_button_pressed(device, index):
			_button(device, index, false)


func _key(code: Key) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = down
		_event(ev)
		await _step(2)


## What player `i` has that only their own pad should change.
func _private(i: int) -> Dictionary:
	var p := _p(i)
	if not p:
		return {}
	return {"panels": _open(i).map(func(n): return n[0]), "pockets": sim.stacks_for(p.actor_id, false).map(func(s): return [s["name"], s["count"]])}


## One press on player `i`'s pad, with `mod` held if given, which must leave the partner alone.
func _tap(i: int, index: JoyButton, mod := -1, wait := 4) -> void:
	var device := _pad(i)
	if device < 0:
		return
	var other := _p(1 - i)
	var before := _private(1 - i)
	var hp: float = _health(1 - i)
	# The pause menu and a rest question are shared: what is pressed in one may rightly change either.
	var shared: bool = main.pause_menu.visible or _rest_asking()
	if mod >= 0:
		_button(device, mod, true)
		await _step(1)
	_button(device, index, true)
	await _step(2)
	_button(device, index, false)
	if mod >= 0:
		_button(device, mod, false)
	await _step(wait)
	if other and is_instance_valid(other) and _p(1 - i) == other and _alive(1 - i) and _health(1 - i) >= hp:
		var after := _private(1 - i)
		# A load, a rest or a pause by one player may rightly change the other.
		if after["panels"] != before["panels"] and mod != START and index != START and not shared and not _rest_asking():
			_fault("input-crossed", "p%d-button%d" % [i + 1, index], {"partner_before": before, "partner_after": after})


## Whether either half is showing the shared rest question.
func _rest_asking() -> bool:
	if is_instance_valid(main.rest_ask) and main.rest_ask.visible:
		return true
	return main.coop.rest_ask != null and is_instance_valid(main.coop.rest_ask) and main.coop.rest_ask.visible


func _health(i: int) -> float:
	var p := _p(i)
	if not p:
		return 0.0
	var re := RegEx.create_from_string("(?s)\n        %d: \\(.*?current: ([0-9.]+)" % p.actor_id)
	var m := re.search(sim.save_string())
	return float(m.get_string(1)) if m else 0.0


func _alive(i: int) -> bool:
	return _p(i) != null and sim.is_alive(_p(i).actor_id)


func _downed(i: int) -> bool:
	return _p(i) != null and sim.is_downed(_p(i).actor_id)


# ------------------------------------------------------------- watching

func _step(n: int = 1) -> void:
	for k in n:
		await physics_frame
		frame += 1
		_idle = 0
		if frame % 20 == 0 and main:
			_watch()
	await process_frame


func _watch() -> void:
	for b in main.bandits:
		if is_instance_valid(b) and not b.has_meta("seeded"):
			b.set_meta("seeded", true)
			b.rng.seed = seed_n * 1000 + b.actor_id
	for i in 2:
		var p := _p(i)
		if not p:
			_dead_since[i] = -1
			_down_since[i] = -1
			continue
		var at := p.global_position
		if at.y < -6.0 or absf(at.x) > Terrain.SIZE * 0.5 or absf(at.z) > Terrain.SIZE * 0.5:
			_fault("off-map", "p%d" % (i + 1), {"at": at})
		if sim.is_alive(p.actor_id) or p.input.lost:
			_dead_since[i] = -1
			_down_since[i] = -1
		elif _downed(i):
			# Downed: a partner gets them up, or the bleed runs out into the usual defeat.
			# The clock holds while the game is paused or a pad is lost, or with no partner in.
			# A defeat that ends it starts the usual clock afresh.
			_dead_since[i] = -1
			if _down_since[i] < 0 or paused or main.coop._lost or main.coop.second == null:
				_down_since[i] = frame
			elif frame - _down_since[i] >= 40 and not _open(i).is_empty():
				_fault("dead-with-a-panel", "p%d-%s" % [i + 1, _open(i)[0][0]], {})
			elif frame - _down_since[i] > 50 * F:
				_fault("never-woke", "p%d-down" % (i + 1), {"at": at, "bleed_left": sim.bleed_left(p.actor_id)})
		elif _dead_since[i] < 0 or paused:
			_dead_since[i] = frame
			_down_since[i] = -1
		elif frame - _dead_since[i] >= 40 and not _open(i).is_empty():
			_fault("dead-with-a-panel", "p%d-%s" % [i + 1, _open(i)[0][0]], {})
		elif frame - _dead_since[i] > 10 * F:
			_fault("never-woke", "p%d" % (i + 1), {"at": at})
	# Cameras, once the split has had time to slide.
	var split: bool = main.coop.second != null
	if split != _was_split:
		_was_split = split
		_split_since = frame
	if frame - _split_since < 2 * F:
		return
	if main.split_screen.is_split() != split:
		_fault("camera", "split-state", {"second": split})
	if root.get_camera_3d() != null:
		_fault("camera", "root-has-a-camera", {})
	for i in 2 if split else 1:
		var cam: Camera3D = _p(i).camera()
		var view: SubViewport = main.split_screen.view(i).get_child(0)
		if view.get_camera_3d() != cam:
			_fault("camera", "p%d-view-lost" % (i + 1), {"has": view.get_camera_3d()})
		elif cam.global_position.distance_to(_p(i).global_position) > 7.0:
			_fault("camera", "p%d-camera-far" % (i + 1), {"cam": cam.global_position, "player": _p(i).global_position})


## The panels player `i` has open, as [name, node].
func _open(i: int) -> Array:
	var p := _p(i)
	var out := []
	if not p:
		return out
	var owner: Object = main if i == 0 else main.coop
	for what: String in ["inventory_panel", "journal_panel", "cook_menu", "rest_menu", "rest_ask", "dialogue_panel"]:
		var panel: CanvasLayer = owner.get(what)
		if is_instance_valid(panel) and panel.visible:
			out.append([what.get_slice("_", 0), panel])
	return out


## Shuts the pause menu with Circle.
func _resume() -> void:
	for i in 2:
		if main.pause_menu.visible and _p(i) and _pad(i) >= 0:
			await _tap(i, B, -1, 6)
	if main.pause_menu.visible:
		_fault("panel-stuck", "shared-pause", {"sources": main.router.sources.map(func(s): return [s.slot, s.device, s.lost])})
		main.pause_menu.close()


## Closes everything with Circle, then neither player may be left without controls.
func _close_all(why: String) -> void:
	await _resume()
	for i in 2:
		if not _p(i) or _pad(i) < 0:
			continue
		for attempt in 3:
			if _open(i).is_empty():
				break
			await _tap(i, B, -1, 6)
		for pair in _open(i):
			_fault("panel-stuck", "p%d-%s" % [i + 1, pair[0]], {"why": why})
			pair[1].close()


func _settle(_r: int) -> void:
	for i in 2:
		if _p(i) and _pad(i) >= 0:
			_neutral(_pad(i))
	await _step(5)
	await _close_all("after-behaviour")
	await _step(5)
	for i in 2:
		var p := _p(i)
		if p and not p.input.lost and _alive(i) and not p.controls_enabled:
			_fault("controls-stuck", "p%d" % (i + 1), {"at": p.global_position, "lost": main.coop._lost})


# ------------------------------------------------------------- walking

## Which way to push the stick to go towards `to`, along the navigation mesh.
func _towards(p: Player, to: Vector3) -> Vector2:
	var at := p.global_position
	var next := to
	for point in NavigationServer3D.map_get_path(root.get_world_3d().navigation_map, at, to, true):
		if Vector2(point.x - at.x, point.z - at.z).length() > 0.6:
			next = point
			break
	var dir := Vector3(next.x - at.x, 0, next.z - at.z).normalized()
	var ahead: Vector3 = p._camera_forward()
	var right := ahead.cross(Vector3.UP)
	return Vector2(dir.dot(right), -dir.dot(ahead)).limit_length()


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Walks each player towards their goal, null to stand, until all are there or `frames` pass.
## True if all arrived. One that makes no headway is probed for being stuck.
func _walk(goals: Array, frames := 12 * F, near := 1.2) -> bool:
	var last := [Vector3.ZERO, Vector3.ZERO]
	var sprint := rng.randf() < 0.3
	for i in 2:
		if _p(i):
			last[i] = _p(i).global_position
	var t := 0
	while t < frames:
		var going := false
		for i in 2:
			var p := _p(i)
			if not p or goals[i] == null or _pad(i) < 0 or not _alive(i):
				continue
			if _flat(p.global_position, goals[i]) <= near:
				_stick(_pad(i), Vector2.ZERO)
				continue
			going = true
			_stick(_pad(i), _towards(p, goals[i]))
			_axis(_pad(i), JOY_AXIS_TRIGGER_RIGHT, 1.0 if sprint else 0.0)
		if not going:
			break
		await _step(10)
		t += 10
		if t % (3 * F) == 0:
			for i in 2:
				var p := _p(i)
				if p and goals[i] != null and _alive(i) and _pad(i) >= 0 and _flat(p.global_position, goals[i]) > near:
					if p.global_position.distance_to(last[i]) < 0.4:
						await _probe_stuck(i)
						if rng.randf() < 0.5:
							await _tap(i, A, -1, 40)
					last[i] = p.global_position
		# A bandit in the way is fought off, so that a walk can end.
		for i in 2:
			if _p(i) and _alive(i) and _pad(i) >= 0 and _foe(_p(i), 2.5) and rng.randf() < 0.3:
				await _tap(i, X, -1, 2)
	var arrived := true
	for i in 2:
		if _p(i) and _pad(i) >= 0:
			_neutral(_pad(i))
			if goals[i] != null and _flat(_p(i).global_position, goals[i]) > near:
				arrived = false
	return arrived


## Stuck means eight directions of stick and a jump with each get nowhere.
func _probe_stuck(i: int) -> void:
	var p := _p(i)
	if not p.controls_enabled or not _alive(i) or _foe(p, 4.0) or not _open(i).is_empty():
		return
	counts["stuck_probes"] = counts.get("stuck_probes", 0) + 1
	var from := p.global_position
	var far := 0.0
	for k in 8:
		if _p(i) != p or not _alive(i):
			return
		var a := k * TAU / 8.0
		_stick(_pad(i), Vector2(cos(a), sin(a)))
		await _step(30)
		if k % 2 == 1:
			await _tap(i, A, -1, 30)
		# Across the ground: a jump on the spot goes nowhere.
		far = maxf(far, _flat(p.global_position, from))
		if far > 0.7:
			break
	_stick(_pad(i), Vector2.ZERO)
	if far <= 0.7:
		_fault("player-stuck", "p%d-%d_%d" % [i + 1, roundi(from.x), roundi(from.z)], {"at": from, "moved": far, "stamina_health": _health(i)})


func _foe(p: Player, within: float) -> Bandit:
	for b in main.bandits:
		if is_instance_valid(b) and sim.is_alive(b.actor_id) and b.global_position.distance_to(p.global_position) <= within:
			return b
	return null


func _somewhere() -> Vector3:
	var places := [Vector3(0, 0, 6), Vector3(6.5, 0, -5), Vector3(10, 0, 3), Vector3(-5, 0, 9), Vector3(0, 0, 14),
		Vector3(0, 0, 33), Vector3(-6, 0, 3), Vector3(20, 0, -25), Vector3(29, 0, -15), Vector3(-20, 0, -15),
		Vector3(15, 0, 15), Vector3(-25, 0, 20), Vector3(35, 0, 5)]
	var at: Vector3 = places[rng.randi() % places.size()] + Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3))
	return main._on_ground(at)


# ------------------------------------------------------------- behaviours

## The pad P1 does not hold.
func _spare() -> int:
	return 0 if _p(0).input.device == 1 else 1


func _join() -> void:
	if _p(1):
		return
	await _resume()
	var device := _spare()
	Input.joy_connection_changed.emit(device, true)
	_button(device, START, true)
	await _step(3)
	_button(device, START, false)
	await _step(60)
	if not _p(1):
		_fault("join-failed", "options", {"sources": main.router.sources.map(func(s): return [s.slot, s.device, s.lost])})


func _do_apart() -> void:
	await _walk([_somewhere(), _somewhere() if _p(1) else null])


func _do_together() -> void:
	var at := _somewhere()
	await _walk([at, at + Vector3(1.6, 0, 0) if _p(1) else null])


## One walks while the other's pad rests: the resting one may not move or turn.
func _do_solo_walk() -> void:
	var i := rng.randi() % 2
	if not _p(i) or not _p(1 - i) or _pad(i) < 0:
		return
	await _step(30)
	var other := _p(1 - i)
	var from := other.global_position
	var facing: Vector3 = other._camera_forward()
	var hp := _health(1 - i)
	var quiet := other.is_on_floor() and _alive(1 - i) and not _foe(other, 30.0) and other.velocity.length() < 0.05
	for k in 6:
		if _pad(i) < 0 or not _alive(i):
			break
		_stick(_pad(i), Vector2.from_angle(rng.randf() * TAU))
		_axis(_pad(i), JOY_AXIS_RIGHT_X, rng.randf_range(-1, 1))
		await _step(30)
	if _pad(i) >= 0:
		_neutral(_pad(i))
	if quiet and _p(1 - i) == other and _alive(1 - i) and _health(1 - i) >= hp and not _foe(other, 3.0):
		counts["solo_checked"] = counts.get("solo_checked", 0) + 1
		# Bodies can push each other, so only a partner out of reach counts.
		if other.global_position.distance_to(from) > 0.3 and other.global_position.distance_to(_p(i).global_position) > 2.0:
			_fault("input-crossed", "p%d-stick-moves-partner" % (i + 1), {"from": from, "to": other.global_position})
		if facing.angle_to(other._camera_forward()) > 0.05:
			_fault("input-crossed", "p%d-stick-turns-partner" % (i + 1), {})


func _do_fight() -> void:
	var foes: Array = main.bandits.filter(func(b): return is_instance_valid(b) and sim.is_alive(b.actor_id))
	if foes.is_empty():
		await _do_rest()
		return
	var foe: Bandit = foes[rng.randi() % foes.size()]
	var both := rng.randf() < 0.7
	await _walk([foe.global_position, foe.global_position if both and _p(1) else null], 20 * F, 2.2)
	var bold := rng.randf()
	for k in 40:
		if not is_instance_valid(foe) or not sim.is_alive(foe.actor_id):
			break
		for i in 2:
			if not _p(i) or not _alive(i) or _pad(i) < 0 or not is_instance_valid(foe):
				continue
			var p := _p(i)
			var d: Vector3 = foe.global_position - p.global_position
			if d.length() > 25.0:
				continue
			p._yaw.rotation.y = atan2(-d.x, -d.z)
			_stick(_pad(i), Vector2(0, -1) if d.length() > 1.8 else Vector2.ZERO)
			var r := rng.randf()
			if r < bold * 0.6:
				await _tap(i, X, -1, 8)
			elif r < bold * 0.6 + 0.15:
				_button(_pad(i), L1, true)
				await _step(20)
				_button(_pad(i), L1, false)
			elif r < bold * 0.6 + 0.22:
				await _tap(i, B, -1, 15)
		await _step(8)


func _do_lose() -> void:
	var down := []
	var first := rng.randi() % 2
	var both := rng.randf() < 0.4 and _p(1) != null
	for i in [first, 1 - first] if both else [first]:
		if _alive(i):
			# With a panel open as often as not.
			if rng.randf() < 0.5 and _pad(i) >= 0:
				await _tap(i, JOY_BUTTON_DPAD_UP if rng.randf() < 0.5 else JOY_BUTTON_DPAD_DOWN)
			_p(i).receive_hit(1000.0, 0.0)
			down.append(i)
			await _step(rng.randi() % 60)
	if down.is_empty():
		return
	var fallen: int = down[0]
	if down.size() > 1:
		# Both down is the usual defeat: both are up again after the fall.
		await _step(4 * F)
		for i in down:
			if _p(i) and not _p(i).input.lost and not _alive(i) and not _downed(i):
				_fault("never-woke", "p%d-after-blow" % (i + 1), {})
		return
	if not _downed(fallen):
		# A lone fall (partner gone), or one that ended at once: the usual defeat.
		await _step(4 * F)
		if _p(fallen) and not _p(fallen).input.lost and not _alive(fallen) and not _downed(fallen):
			_fault("never-woke", "p%d-after-blow" % (fallen + 1), {})
		return
	var by := 1 - fallen
	# Sometimes let the partner bleed out: 45 s, then the usual defeat.
	if rng.randf() < 0.25 or not _p(by) or not _alive(by) or _pad(by) < 0:
		counts["bled_out"] = counts.get("bled_out", 0) + 1
		var waited := 0
		while waited < 50 * F and _p(fallen) and not _alive(fallen) and not _p(fallen).input.lost:
			await _step(F)
			waited += F
		if _p(fallen) and not _p(fallen).input.lost and not _alive(fallen) and not _downed(fallen):
			_fault("never-woke", "p%d-after-blow" % (fallen + 1), {"waited_s": waited / F})
		return
	# A downed partner is got up by holding Triangle beside them, maybe after a false start.
	counts["revived"] = counts.get("revived", 0) + 1
	await _stand_beside(by, fallen)
	if _downed(fallen) and _alive(by) and _pad(by) >= 0:
		var device := _pad(by)
		_button(device, Y, true)
		await _step(rng.randi() % 60 + 200)
		_button(device, Y, false)
		await _step(20)
	if _downed(fallen) and _p(by) and _alive(by) and _pad(by) >= 0:
		# Once more: a bandit may have broken the first hold.
		await _stand_beside(by, fallen)
		_button(_pad(by), Y, true)
		var held := 0
		while held < 4 * F and _downed(fallen) and _alive(by) and _p(fallen):
			await _step(10)
			held += 10
		_button(_pad(by), Y, false)
		await _step(10)
	if _p(fallen) and not _p(fallen).input.lost and not _alive(fallen) and not _downed(fallen):
		_fault("never-woke", "p%d-after-blow" % (fallen + 1), {})
	if _downed(fallen) and _p(fallen) and not _p(fallen).input.lost and not _p(fallen).controls_enabled:
		_fault("controls-stuck", "p%d-downed" % (fallen + 1), {})


## Walks `by` up to a downed partner, within reach of a revive.
func _stand_beside(by: int, fallen: int) -> void:
	var at: Vector3 = _p(fallen).global_position
	if _flat(_p(by).global_position, at) > 1.4:
		await _walk([at, at], 8 * F, 1.4)
	if _flat(_p(by).global_position, at) > 1.9 and _p(by) and _alive(by) and _downed(fallen):
		await _hop(by, at)
	if _p(by) and _pad(by) >= 0:
		_neutral(_pad(by))


func _fire_near(i: int) -> bool:
	return sim.near_fire_for(_p(i).actor_id)


## P1 builds or finds a fire and cooks while P2 goes about.
func _do_cook() -> void:
	var i := rng.randi() % 2 if _p(1) else 0
	if not _alive(i) or _pad(i) < 0:
		return
	await _make_fire(i)
	await _tap(i, Y, -1, 10)
	if (main.cook_menu if i == 0 else main.coop.cook_menu).visible:
		counts["cooked_menu_p%d" % (i + 1)] = counts.get("cooked_menu_p%d" % (i + 1), 0) + 1
		_meanwhile(1 - i)
		for k in rng.randi() % 4 + 1:
			await _tap(i, A, -1, 20)
	_rest_pad(1 - i)


## A fire within reach of player `i`, built if need be.
func _make_fire(i: int) -> void:
	if _fire_near(i):
		return
	await _tap(i, X, R1, 10)
	if not _fire_near(i):
		await _gather(i)
		await _gather(i)
		await _tap(i, X, R1, 10)


func _rest_pad(i: int) -> void:
	if _p(i) and _pad(i) >= 0:
		_neutral(_pad(i))


func _meanwhile(i: int) -> void:
	if _p(i) and _pad(i) >= 0:
		_stick(_pad(i), Vector2.from_angle(rng.randf() * TAU))


func _do_rest() -> void:
	var i := rng.randi() % 2 if _p(1) else 0
	if not _alive(i) or _pad(i) < 0:
		return
	await _tap(i, B, R1, 10)
	if (main.rest_menu if i == 0 else main.coop.rest_menu).visible:
		counts["rest_menu_p%d" % (i + 1)] = counts.get("rest_menu_p%d" % (i + 1), 0) + 1
		_meanwhile(1 - i)
		await _step(30)
		var yes := rng.randf() < 0.8
		await _tap(i, A if yes else X, -1, 30)
		if yes:
			await _rest_answer(i)
	_rest_pad(1 - i)


## The other half is asked to agree to a shared rest: answer as the asked player, or call it off.
func _rest_answer(asker: int) -> void:
	if not _rest_asking():
		return
	var other := 1 - asker
	counts["rest_asked"] = counts.get("rest_asked", 0) + 1
	# The question ignores a press already on its way while it settles.
	await _step(35)
	if not _rest_asking():
		return
	if _p(other) and _pad(other) >= 0 and rng.randf() < 0.7:
		counts["rest_agreed"] = counts.get("rest_agreed", 0) + 1
		await _tap(other, A, -1, 30)
	elif (_p(other) and _pad(other) >= 0) or _pad(asker) >= 0:
		counts["rest_declined"] = counts.get("rest_declined", 0) + 1
		# The asked player's Circle says not now; the asker's calls it off.
		var by := other if _p(other) and _pad(other) >= 0 and rng.randf() < 0.7 else asker
		await _tap(by, B, -1, 20)


func _do_panels() -> void:
	var i := rng.randi() % 2
	if not _p(i) or not _alive(i) or _pad(i) < 0:
		return
	var which := JOY_BUTTON_DPAD_UP if rng.randf() < 0.6 else JOY_BUTTON_DPAD_DOWN
	await _tap(i, which)
	if _open(i).is_empty() and _p(i).controls_enabled and _alive(i) and not _foe(_p(i), 6.0):
		_fault("panel-wont-open", "p%d-%d" % [i + 1, which], {})
	_meanwhile(1 - i)
	for k in rng.randi() % 8:
		var buttons := [A, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, A]
		if _open(i).is_empty():
			break
		await _tap(i, buttons[rng.randi() % buttons.size()], -1, 8)
	if _p(1 - i) and _pad(1 - i) >= 0:
		_neutral(_pad(1 - i))


func _do_both_panels() -> void:
	if not _p(1) or not _alive(0) or not _alive(1) or _pad(0) < 0 or _pad(1) < 0:
		return
	var first := rng.randi() % 2
	for i in [first, 1 - first]:
		await _tap(i, JOY_BUTTON_DPAD_UP if rng.randf() < 0.5 else JOY_BUTTON_DPAD_DOWN)
	for k in 10:
		await _tap(rng.randi() % 2, [A, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN][rng.randi() % 3], -1, 6)


func _talk(i: int, v: Villager) -> void:
	var spot: Vector3 = v.global_position + Vector3(0, 0, 1.3)
	if not await _walk([spot if i == 0 else null, spot if i == 1 else null], 25 * F, 0.9):
		await _hop(i, spot)
	if not _p(i) or not _alive(i) or _pad(i) < 0:
		return
	await _tap(i, Y, -1, 10)
	var panel: DialoguePanel = main.dialogue_panel if i == 0 else main.coop.dialogue_panel
	if panel.visible:
		counts["talked_p%d" % (i + 1)] = counts.get("talked_p%d" % (i + 1), 0) + 1
	for k in 4:
		if not _p(i) or not is_instance_valid(panel) or not panel.visible:
			break
		# The partner presses their own pad meanwhile, which may not answer for this one.
		if _p(1 - i) and _alive(1 - i) and rng.randf() < 0.5:
			var said: String = panel.node
			await _tap(1 - i, A, -1, 6)
			if panel.visible and panel.node != said:
				_fault("input-crossed", "p%d-answers-partners-talk" % (2 - i), {})
		var n: int = panel.replies().size()
		var pick := 0 if rng.randf() < 0.7 else rng.randi() % maxi(n, 1)
		await _tap(i, panel.REPLY_BUTTONS[pick], -1, 10)


func _do_talk() -> void:
	var i := rng.randi() % 2
	if _p(i):
		await _talk(i, main.villagers[rng.randi() % main.villagers.size()])


## A short cut when the walk does not get there, counted so the report can say how often.
func _hop(i: int, to: Vector3) -> void:
	if not _p(i) or not _alive(i):
		return
	counts["hops"] = counts.get("hops", 0) + 1
	var spot: Vector3 = main.open_spot(main._on_ground(to))
	var other := _p(1 - i)
	if other and _flat(other.global_position, spot) < 1.0:
		spot = main.open_spot(spot + Vector3(1.4, 0, 0))
	_p(i).global_position = spot
	_p(i).velocity = Vector3.ZERO
	await _step(20)


func _gather(i: int) -> void:
	for n in main.pickups.size():
		var node: Node3D = main.pickups[n]
		if node.get_meta("item") != "firewood" or not node.visible:
			continue
		if not await _walk([node.global_position if i == 0 else null, node.global_position if i == 1 else null], 15 * F, 1.0):
			await _hop(i, node.global_position)
		if _p(i) and _pad(i) >= 0 and _alive(i):
			await _tap(i, Y, -1, 8)
		return


## The next step of whichever quest is open, by either player. Reaching a place counts for P1 only
## (a known limit), so P1 goes there.
func _do_quest() -> void:
	var i := rng.randi() % 2 if _p(1) else 0
	var cold: String = sim.quest_stage("cold_hearth")
	var tally: String = sim.quest_stage("reeves_tally")
	var reeve: Villager = main.villagers[0]
	var bram: Villager = main.villagers[1]
	_note("quest step i=%d cold=%s tally=%s wood=%d health=%.0f/%.0f" % [i, cold, tally, sim.owned("firewood"), _health(0), _health(1)] + " %s" % [sim.active_objectives().map(func(o): return "%s %d/%d" % [o["id"], o["have"], o["need"]])])
	if cold in ["", "ask"]:
		await _talk(i, reeve)
	elif cold == "wood":
		if rng.randf() < 0.8:
			for k in 3:
				await _gather(0)
		else:
			await _talk(i, reeve)
	elif cold == "road" and rng.randf() < 0.5:
		var bank: Vector3 = main._on_ground(Vector3(0, 0, 33))
		if not await _walk([bank, null], 30 * F, 2.0):
			await _walk([bank, null], 20 * F, 2.0)
	elif cold == "road" or tally == "camp":
		if tally == "camp" and rng.randf() < 0.6:
			var chest: Vector3 = main.camp.chest.global_position
			if not await _walk([chest if i == 0 else null, chest if i == 1 else null], 30 * F, 1.6):
				await _hop(i, chest)
			if _alive(i) and _pad(i) >= 0:
				await _tap(i, Y, -1, 8)
		else:
			await _do_fight()
	elif tally in ["", "ask"]:
		await _talk(i, bram)
	elif tally == "search":
		if not await _walk([main.camp.global_position, null], 30 * F, 2.0):
			await _hop(0, main.camp.global_position)
	elif tally == "found":
		await _talk(i, reeve if rng.randf() < 0.6 else bram)
	else:
		await _talk(i, main.villagers[rng.randi() % 3])


func _do_drop() -> void:
	if not _p(1):
		await _join()
		return
	if not _alive(1) or _pad(1) < 0:
		return
	var kit := _private(1)
	await _leave_by_menu(1)
	if _p(1):
		_fault("panel-stuck", "p2-leave", {})
		return
	_meanwhile(0)
	await _step(rng.randi() % (3 * F))
	_rest_pad(0)
	await _join()
	if _p(1) and _alive(1):
		var back: Array = _private(1)["pockets"]
		# A quest item does not leave with a partner: it goes to those still in (journal.rs).
		var own := func(stack): return stack[0] != QUEST_ITEM
		if back.filter(own) != kit["pockets"].filter(own):
			_fault("drop-in", "p2-kit-differs", {"left_with": kit["pockets"], "back_with": back})
		if kit["pockets"].any(func(stack): return stack[0] == QUEST_ITEM) and not _party_holds(QUEST_ITEM):
			_fault("drop-in", "quest-item-lost", {"left_with": kit["pockets"]})


func _party_holds(item: String) -> bool:
	return [0, 1].any(func(i): return _p(i) != null and [false, true].any(func(pack):
		return sim.stacks_for(_p(i).actor_id, pack).any(func(s): return s["name"] == item)))


## Player `i` picks "Leave co-op" from the pause menu, which takes P2 out.
func _leave_by_menu(i: int) -> void:
	await _tap(i, START, -1, 8)
	var menu: PauseMenu = main.pause_menu
	if not menu.visible:
		_fault("panel-wont-open", "p%d-pause" % (i + 1), {"open": _open(i).map(func(n): return n[0])})
		return
	for k in 8:
		if menu.focus.current == menu.button("leave"):
			break
		await _tap(i, JOY_BUTTON_DPAD_DOWN)
	await _tap(i, A, -1, 60)


## Player `i` must answer their stick again.
func _moves(i: int, why: String) -> void:
	await _close_all(why)
	var p := _p(i)
	if not p or not _alive(i) or _foe(p, 5.0):
		return
	if _pad(i) < 0:
		_fault("pad", "p%d-not-rebound-%s" % [i + 1, why], {"sources": main.router.sources.map(func(s): return [s.slot, s.device, s.lost])})
		return
	await _probe_stuck(i)


func _do_unplug() -> void:
	var i := rng.randi() % 2
	if not _p(i) or _pad(i) < 0:
		return
	var device := _pad(i)
	if rng.randf() < 0.5:
		await _tap(i, [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, Y, START][rng.randi() % 4])
	if rng.randf() < 0.5:
		_stick(device, Vector2(1, 0))
		await _step(10)
	Input.joy_connection_changed.emit(device, false)
	_neutral(device)
	await _step(10)
	var p := _p(i)
	var from := p.global_position
	var quiet: bool = p.is_on_floor() and not _foe(p, 8.0)
	if rng.randf() < 0.6:
		await _resume()
	_meanwhile(1 - i)
	if rng.randf() < 0.3:
		await _key(KEY_F5) if rng.randf() < 0.5 else await _key(KEY_F9)
	await _step(rng.randi() % (4 * F))
	if quiet and _p(i) == p and counts.get("load", 0) == 0 and p.global_position.distance_to(from) > 2.5:
		_fault("pad", "p%d-moves-unplugged" % (i + 1), {"from": from, "to": p.global_position})
	if _p(1 - i) and _pad(1 - i) >= 0:
		_neutral(_pad(1 - i))
	Input.joy_connection_changed.emit(device, true)
	await _step(20)
	await _moves(i, "replug")


func _do_unplug_both() -> void:
	if not _p(1) or _pad(0) < 0 or _pad(1) < 0:
		return
	var devices := [_pad(0), _pad(1)]
	for d in devices:
		Input.joy_connection_changed.emit(d, false)
		_neutral(d)
	await _step(F + rng.randi() % F)
	var first := rng.randi() % 2
	Input.joy_connection_changed.emit(devices[first], true)
	await _step(10)
	Input.joy_connection_changed.emit(devices[1 - first], true)
	await _step(10)
	# Each claims the pad in their hands, in either order.
	var claims := rng.randi() % 2
	for i in [claims, 1 - claims]:
		_button(devices[i], InputRouter.CLAIMS[i], true)
		await _step(3)
		_button(devices[i], InputRouter.CLAIMS[i], false)
		await _step(10)
	# P2 may have timed out or left meanwhile.
	for i in 2:
		if _p(i) and _pad(i) != devices[i]:
			_fault("pad", "p%d-holds-the-wrong-pad" % (i + 1), {"held": _pad(i), "theirs": devices[i]})
		await _moves(i, "replug-both")


func _summary() -> Dictionary:
	var out := {"quests": [sim.quest_stage("cold_hearth"), sim.quest_stage("reeves_tally")], "fires": sim.fires(), "bags": sim.bag_ids()}
	for i in 2:
		if _p(i):
			out["p%d" % (i + 1)] = [_private(i)["pockets"], sim.stacks_for(_p(i).actor_id, true).map(func(s): return [s["name"], s["count"]]), sim.dropped_pack_for(_p(i).actor_id), sim.bedroll_for(_p(i).actor_id)]
	return out


func _do_save() -> void:
	if rng.randf() < 0.5:
		await _key(KEY_F5)
	elif _alive(0):
		await _tap(0, X, START, 8)


func _do_load() -> void:
	if not FileAccess.file_exists(SAVE):
		return
	if rng.randf() < 0.4:
		var i := rng.randi() % 2
		if _p(i) and _alive(i):
			await _tap(i, JOY_BUTTON_DPAD_UP if rng.randf() < 0.5 else JOY_BUTTON_DPAD_DOWN)
	await _key(KEY_F9)
	await _step(30)


## F5, F9 at once: what comes back must be what was saved.
func _do_roundtrip() -> void:
	await _close_all("roundtrip")
	for i in 2:
		if _p(i) and (not _alive(i) or _p(i).input.lost or not _p(i).is_on_floor()):
			return
	counts["roundtrip_checked"] = counts.get("roundtrip_checked", 0) + 1
	await _key(KEY_F5)
	var saved := _summary()
	var at := [_p(0).global_position, _p(1).global_position if _p(1) else Vector3.ZERO]
	var text := FileAccess.get_file_as_string(SAVE)
	await _step(F)
	await _key(KEY_F9)
	var loaded := _summary()
	for key: String in saved:
		if str(loaded.get(key)) != str(saved[key]):
			_fault("save-differs", key, {"saved": saved[key], "loaded": loaded.get(key)})
	for i in 2:
		if _p(i) and _alive(i) and _flat(_p(i).global_position, at[i]) > 0.6:
			_fault("save-differs", "p%d-position" % (i + 1), {"saved": at[i], "loaded": _p(i).global_position})
	if FileAccess.get_file_as_string(SAVE) != text:
		_fault("save-differs", "load-rewrote-the-file", {})
	# And the same with no frame between, so every saved number can be compared exactly.
	main.save_game()
	var before := _without_positions(sim.save_string())
	main.load_game()
	var after := _without_positions(sim.save_string())
	if before != after:
		var lost := before.filter(func(l): return not l in after)
		var gained := after.filter(func(l): return not l in before)
		_fault("save-differs", "text", {"saved": lost.slice(0, 5), "loaded": gained.slice(0, 5)})


## The save's lines, sorted as its maps have no fixed order. A load may move a body to open ground,
## so actor positions are left to the check above.
func _without_positions(text: String) -> Array:
	var re := RegEx.create_from_string("\\bposition: \\([^)]*\\)")
	var lines: Array = Array(re.sub(text, "position", true).split("\n"))
	lines.sort()
	return lines


## Player `i` opens whatever `what` names; true if something of theirs is up.
func _open_something(i: int, what: int) -> bool:
	match what:
		0:
			await _tap(i, JOY_BUTTON_DPAD_UP)
		1:
			await _tap(i, JOY_BUTTON_DPAD_DOWN)
		2:
			await _talk_open(i)
		3:
			await _make_fire(i)
			await _tap(i, Y, -1, 10)
		_:
			await _tap(i, B, R1, 10)
	return not _open(i).is_empty()


func _talk_open(i: int) -> void:
	var v: Villager = main.villagers[rng.randi() % 3]
	await _hop(i, v.global_position + Vector3(0, 0, 1.3))
	if _p(i) and _alive(i):
		await _tap(i, Y, -1, 10)


## Something happens while one player has a menu or a talk up.
func _do_cross() -> void:
	var i := rng.randi() % 2
	if not _p(i) or not _alive(i) or _pad(i) < 0 or not await _open_something(i, rng.randi() % 5):
		return
	var menu: String = _open(i)[0][0]
	var what := rng.randi() % 8
	counts["crossed_%d" % what] = counts.get("crossed_%d" % what, 0) + 1
	_note("cross p%d %s event %d" % [i + 1, menu, what])
	var o := 1 - i
	match what:
		0:
			await _key(KEY_F9)
		1:
			await _key(KEY_F5)
		2:
			if _p(o) and _alive(o):
				_p(o).receive_hit(1000.0, 0.0)
				await _step(3 * F)
		3:
			_p(i).receive_hit(1000.0, 0.0)
			await _step(3 * F)
		4:
			_p(i).receive_hit(5.0, 0.0)
			await _step(20)
		5:
			var device := _pad(i)
			Input.joy_connection_changed.emit(device, false)
			_neutral(device)
			await _step(2 * F)
			Input.joy_connection_changed.emit(device, true)
			await _step(20)
		6:
			# The partner stops the world, and may leave from there.
			if _p(o) and _alive(o) and _pad(o) >= 0:
				if _p(1) and rng.randf() < 0.3:
					await _leave_by_menu(o)
				else:
					await _tap(o, START, -1, 30)
		_:
			if _p(o) and _alive(o) and _pad(o) >= 0:
				await _open_something(o, rng.randi() % 5)
				for k in 4:
					await _tap(o, [A, JOY_BUTTON_DPAD_DOWN, X][rng.randi() % 3], -1, 6)
	await _step(30)


## Past the wait for a lost controller P2 leaves, and can come back.
func _do_long_unplug() -> void:
	if not _p(1) or _pad(1) < 0:
		return
	var device := _pad(1)
	Input.joy_connection_changed.emit(device, false)
	_neutral(device)
	await _step(62 * F)
	if _p(1):
		_fault("pad", "p2-still-in-after-the-timeout", {})
	Input.joy_connection_changed.emit(device, true)
	await _join()


func _do_mash() -> void:
	var buttons := [A, B, X, Y, L1, R1, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, START]
	for k in 30:
		var i := rng.randi() % 2
		if not _p(i) or _pad(i) < 0:
			continue
		if rng.randf() < 0.3:
			_stick(_pad(i), Vector2.from_angle(rng.randf() * TAU))
		var mod := -1
		if rng.randf() < 0.15:
			mod = R1 if rng.randf() < 0.6 else START
		var index: JoyButton = buttons[rng.randi() % buttons.size()]
		if index == mod:
			mod = -1
		await _tap(i, index, mod, rng.randi() % 10 + 1)


func _do_relaunch() -> void:
	if rng.randf() < 0.5:
		DirAccess.remove_absolute(SAVE)
	await _launch()
	if FileAccess.file_exists(SAVE):
		await _key(KEY_F9)
	await _join()
