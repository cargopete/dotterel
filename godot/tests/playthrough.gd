extends SceneTree
## Scripted playthrough: three takes share one route out of the village and differ only in what the
## player does about the bandit, so each has to end differently. Exits non-zero on any failure.
## godot --headless --fixed-fps 60 -s res://tests/playthrough.gd [-- /abs/out/dir]
## With an output directory it needs a display, and saves one `scripted` still per take.

const ROUTE: Array[Vector3] = [Vector3(2, 0, 0), Vector3(0, 0, -20)]
## On from the route to where he can be seen: at its end a rock stands between them, and he does
## not come for someone he cannot see.
const INTO_SIGHT := Vector3(6, 0, -26)
const PAST_BANDIT := Vector3(-4, 0, -40)
const SWING_RANGE := 1.6
const DEFEATS := 5
const LEG_FRAMES := 60 * 40
const FIGHT_FRAMES := 60 * 60
## `height_at` snaps to the nearest vertex, so allow for a slope before calling it a fall.
const FALL_MARGIN := 1.5

var _failures := 0
var _out_dir := ""
var _main: Node3D
var _player: Player
var _sim: SimWorld
var _bandit: Bandit
var _fell := false
var _closest := INF


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out_dir = args[0]
		# Only the stills are worth drawing; software rendering every frame takes minutes.
		RenderingServer.render_loop_enabled = false
	for take: Callable in [_take_avoid, _take_fight, _take_defeat]:
		await _begin()
		await take.call()
		_check(not _fell, "player stays on top of the terrain")
		_stop()
		_main.free()
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _take_avoid() -> void:
	print("take  avoid: walk past the bandit")
	_check(await _follow(ROUTE), "leaves the village")
	await _still("playthrough_avoid")
	if _player.has_method("start_jump"):
		await _jump()
	_check(await _follow([PAST_BANDIT]), "reaches the far side of the bandit")
	_check(_closest > Bandit.AGGRO_RANGE, "keeps out of his sight (closest %.1f m)" % _closest)
	_check(_bandit.state == Bandit.State.IDLE and _sim.is_alive(_bandit.actor_id), "bandit is alive and never noticed")
	_check(_health(_player.actor_id) == 100.0, "player is unhurt")
	_check(_sim.weapon_durability() == 100.0, "blade is unused")


func _jump() -> void:
	_check(_player.call("start_jump"), "jumps in the lane")
	var ground := _player.global_position.y
	var peak := ground
	var airborne := false
	for i in 90:
		await _step()
		peak = maxf(peak, _player.global_position.y)
		airborne = airborne or not _player.is_on_floor()
	_check(airborne and peak - ground > 0.5, "the jump leaves the ground (%.2f m)" % (peak - ground))
	_check(_player.is_on_floor() and absf(_player.global_position.y - ground) < 0.1, "and lands safely")


func _take_fight() -> void:
	print("take  fight: same road, then attack him")
	_check(await _follow(ROUTE), "leaves the village")
	_check(await _follow([INTO_SIGHT]), "steps out where he can see")
	var results: Array[String] = []
	_player.struck.connect(func(_t, r): results.append(r))
	var id := _bandit.actor_id
	var stamina: float = _sim.vitals(_player.actor_id)[3]
	var frames := 0
	while _sim.is_alive(id) and frames < FIGHT_FRAMES:
		if _approach(_bandit.global_position, SWING_RANGE):
			_swing()
		await _step()
		frames += 1
		if results.size() == 1 and not has_meta("shot"):
			set_meta("shot", true)
			await _still("playthrough_fight")
	_stop()
	_check(not _sim.is_alive(id) and _bandit.state == Bandit.State.DEAD, "bandit is defeated in %.1f s: %s" % [frames / 60.0, results])
	_check(_sim.is_alive(_player.actor_id), "player survives (health %.0f)" % _health(_player.actor_id))
	_check(_sim.weapon_durability() == 100.0 - results.size(), "every hit wears the blade (%.0f%%)" % _sim.weapon_durability())
	_check(_sim.vitals(_player.actor_id)[3] < stamina, "swinging costs stamina")
	for i in 60 * 5:
		await _step()
	_check(not is_instance_valid(_bandit), "his body is cleared away")


## Losing has to stay playable however often it happens, so lose several times without sleeping.
func _take_defeat() -> void:
	print("take  defeat: same road, then never fight back")
	for n in range(1, DEFEATS + 1):
		await _follow(ROUTE)
		await _follow([INTO_SIGHT])
		var hour := _sim.hour_of_day()
		var fell_at := _player.global_position
		var frames := 0
		while frames < FIGHT_FRAMES:
			_approach(_bandit.global_position, SWING_RANGE)
			fell_at = _player.global_position
			await _step()
			frames += 1
			# Waking up at the spawn point is the only thing that moves the player this far at once.
			if _player.global_position.distance_to(fell_at) > 5.0:
				break
		_stop()
		if not _check(frames < FIGHT_FRAMES, "defeat %d: bandit beats a passive player (%.1f s)" % [n, frames / 60.0]):
			return
		if n == 1:
			_check(absf(fposmod(_sim.hour_of_day() - hour, 24.0) - 6.0) < 0.5, "six hours pass")
			_check(_sim.dropped_pack().size() == 1 and _sim.dropped_pack()[0].distance_to(fell_at) < 1.0, "pack lies where the player fell")
			await _still("playthrough_defeat")
		for i in 12:
			await _step()
		_check(absf(_player._visual.rotation.x) < 0.01, "defeat %d: player wakes standing (tilt %.2f)" % [n, _player._visual.rotation.x])
		if not _check(_sim.is_alive(_player.actor_id), "defeat %d: player wakes able to play on (health %.1f)" % [n, _health(_player.actor_id)]):
			return
	_check(_sim.is_alive(_bandit.actor_id), "bandit is still out there")


func _begin() -> void:
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	_player = _main.player
	_sim = _main.sim
	_bandit = _main.bandits[0]
	_fell = false
	_closest = INF
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	for i in 60:
		await physics_frame


func _step() -> void:
	await physics_frame
	var at := _player.global_position
	if at.y < _main.terrain.height_at(at.x, at.z) - FALL_MARGIN:
		_fell = true
	if is_instance_valid(_bandit):
		_closest = minf(_closest, at.distance_to(_bandit.global_position))


func _follow(points: Array[Vector3]) -> bool:
	for p in points:
		var frames := 0
		while not _approach(p, 0.5):
			await _step()
			frames += 1
			if frames > LEG_FRAMES:
				_stop()
				return false
	_stop()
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


## A real click where the mouse can be captured. The headless display server cannot capture it.
func _swing() -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_player.start_attack()
		return
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		Input.parse_input_event(click)


func _health(actor: int) -> float:
	return _sim.vitals(actor)[0]


func _still(name: String) -> void:
	if _out_dir.is_empty():
		return
	RenderingServer.render_loop_enabled = true
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_viewport().get_texture().get_image()
	RenderingServer.render_loop_enabled = false
	_check(image.save_png("%s/%s.png" % [_out_dir, name]) == OK, "saves %s.png (scripted)" % name)
	# A black world with the HUD on top still has thousands of colours, so look at how much is lit.
	image.resize(64, 36, Image.INTERPOLATE_BILINEAR)
	var lit := 0
	for y in 36:
		for x in 64:
			if image.get_pixel(x, y).get_luminance() > 0.06:
				lit += 1
	_check(lit > 64 * 36 * 0.6, "%s.png shows a lit world (%.0f%%)" % [name, lit * 100.0 / (64 * 36)])


func _check(ok: bool, what: String) -> bool:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)
	return ok
