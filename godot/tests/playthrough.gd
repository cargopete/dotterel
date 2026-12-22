extends SceneTree
## Scripted Stage 1 playthrough, run by tools/playthrough.sh. Exits non-zero if any step fails.
## godot --fixed-fps 60 -s res://tests/playthrough.gd -- [/abs/vista/dir]
## Without a directory no vistas are captured, so it also runs with --headless.

## On the flat ground around the spawn point, outside the bandit's aggro range and clear of the dummy.
const VILLAGE_LOOP: Array[Vector3] = [
	Vector3(4, 0, 0), Vector3(6, 0, -6), Vector3(-6, 0, -6),
	Vector3(-6, 0, 6), Vector3(6, 0, 6), Vector3(0, 0, 3),
]
## Out into the hills and back by the same gentle line; steeper ground nearby stops the player.
const TERRAIN_LOOP: Array[Vector3] = [
	Vector3(-18, 0, 4), Vector3(-14, 0, 20), Vector3(-18, 0, 4), Vector3(0, 0, 3),
]
## [name, camera height above ground, camera x/z, look-at x/z]. `main` has no bridge yet;
## move the "bridge" point onto it when the village lands.
const VISTAS := [
	["village_spawn", 4.0, Vector2(8, 10), Vector2(0, -2)],
	["bridge", 6.0, Vector2(-14, 6), Vector2(4, -6)],
	["surroundings", 30.0, Vector2(-45, 45), Vector2(0, 0)],
]
const LEG_FRAMES := 60 * 30
## `height_at` snaps to the nearest vertex, so allow for a slope before calling it a fall.
const FALL_MARGIN := 1.5

var _results: Array[String] = []
var _failures := 0
var _out_dir := ""
var _main: Node3D
var _player: Player
var _fell_at = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out_dir = args[0]
		# Only the captures need drawing; software rendering every frame is very slow.
		RenderingServer.render_loop_enabled = false
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	_player = _main.player

	await _spawn()
	await _vistas()
	await _village_loop()
	await _jump()
	await _terrain_loop()
	var bandit: Bandit = await _find_bandit()
	if bandit != null:
		await _fight(bandit)
	_report("never fell through the terrain", _fell_at == null, "" if _fell_at == null else "fell at %s" % _fell_at)

	print("\n== playthrough summary (scripted)")
	for line in _results:
		print(line)
	print("RESULT %s: %d failure(s)" % ["FAIL" if _failures > 0 else "PASS", _failures])
	quit(1 if _failures > 0 else 0)


func _spawn() -> void:
	for i in 90:
		await _step()
	var at := _player.global_position
	_report("spawn in Hollin Bridge", _player.is_on_floor() and Vector2(at.x, at.z).length() < 1.0, "at %s" % at)


func _village_loop() -> void:
	_report("walk the village loop", await _follow(VILLAGE_LOOP) and _fell_at == null, "ended at %s" % _player.global_position)


func _terrain_loop() -> void:
	_report("walk the nearby terrain", await _follow(TERRAIN_LOOP) and _fell_at == null, "ended at %s" % _player.global_position)


## `main` has no jump yet (Space is dodge). This starts checking once a "jump" action exists.
func _jump() -> void:
	if not InputMap.has_action("jump"):
		_skip("jump", "no \"jump\" input action yet")
		return
	var ground := _player.global_position.y
	var peak := ground
	# Both forms, so it works whether the player polls the action or handles the event.
	var press := InputEventAction.new()
	press.action = "jump"
	press.pressed = true
	Input.parse_input_event(press)
	Input.action_press("jump")
	for i in 90:
		await _step()
		if i == 5:
			Input.action_release("jump")
		peak = maxf(peak, _player.global_position.y)
	_report("jump", peak - ground > 0.3 and _player.is_on_floor(), "rose %.2f m" % (peak - ground))


## Walks towards the roaming bandit until he notices. Null if that never happens.
func _find_bandit() -> Bandit:
	if _main.bandits.is_empty():
		_report("find the bandit", false, "no bandit in the world")
		return null
	var bandit: Bandit = _main.bandits[0]
	var frames := 0
	while bandit.state == Bandit.State.IDLE and frames < LEG_FRAMES:
		_approach(bandit.global_position, 2.0)
		await _step()
		frames += 1
	_stop()
	var found := bandit.state != Bandit.State.IDLE
	_report("find the bandit", found, "%.1f m away" % _player.global_position.distance_to(bandit.global_position))
	return bandit if found else null


## STUB until #4 (melee combat) lands. The real step must attack until the bandit is dead, and FAIL
## if he survives a time limit or the player dies.
func _fight(bandit: Bandit) -> void:
	_skip("defeat the bandit", "stubbed until #4 lands")
	# Face him so the capture shows the encounter.
	var to := bandit.global_position - _player.global_position
	_player._yaw.rotation.y = atan2(-to.x, -to.z)
	await _capture("fight")


func _vistas() -> void:
	if _out_dir.is_empty():
		_skip("vista captures", "run without an output directory")
		return
	var player_camera := root.get_camera_3d()
	var camera := Camera3D.new()
	_main.add_child(camera)
	camera.make_current()
	for v: Array in VISTAS:
		var from: Vector2 = v[2]
		var to: Vector2 = v[3]
		camera.position = Vector3(from.x, _ground(from) + v[1], from.y)
		camera.look_at(Vector3(to.x, _ground(to) + 1.0, to.y))
		await _capture(v[0])
	player_camera.make_current()
	camera.queue_free()


func _capture(name: String) -> void:
	if _out_dir.is_empty():
		return
	RenderingServer.render_loop_enabled = true
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	RenderingServer.render_loop_enabled = false
	if image == null or image.is_empty():
		_report("vista %s" % name, false, "nothing rendered")
		return
	var saved := image.save_png("%s/%s.png" % [_out_dir, name]) == OK
	# The HUD alone adds colours to a blank frame, so judge the spread of a small downscale.
	image.resize(64, 36, Image.INTERPOLATE_BILINEAR)
	var colours := {}
	var lit := 0
	for y in 36:
		for x in 64:
			var c := image.get_pixel(x, y)
			colours[Color(snappedf(c.r, 0.04), snappedf(c.g, 0.04), snappedf(c.b, 0.04))] = true
			if c.get_luminance() > 0.06:
				lit += 1
	var share := lit / (64.0 * 36.0)
	_report("vista %s" % name, saved and colours.size() > 16 and share > 0.6,
		"%d colours, %.0f%% lit" % [colours.size(), share * 100.0])


func _ground(at: Vector2) -> float:
	return _main.terrain.height_at(at.x, at.y)


func _step() -> void:
	await physics_frame
	var at := _player.global_position
	if _fell_at == null and at.y < _main.terrain.height_at(at.x, at.z) - FALL_MARGIN:
		_fell_at = at


func _follow(points: Array[Vector3]) -> bool:
	for p in points:
		var frames := 0
		while not _approach(p, 0.5):
			await _step()
			frames += 1
			if frames > LEG_FRAMES:
				_stop()
				print("stuck on the way to ", p)
				return false
	return true


## Turns the camera towards `to` and holds the forward key. True, with the key up, once in range.
func _approach(to: Vector3, within: float) -> bool:
	var d := to - _player.global_position
	d.y = 0.0
	if d.length() <= within:
		_stop()
		return true
	_player._yaw.rotation.y = atan2(-d.x, -d.z)
	Input.action_press("move_forward")
	return false


func _stop() -> void:
	Input.action_release("move_forward")


func _report(step: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	_results.append("%s  %s  %s" % ["PASS" if ok else "FAIL", step, detail])


func _skip(step: String, why: String) -> void:
	_results.append("SKIP  %s  (%s)" % [step, why])
