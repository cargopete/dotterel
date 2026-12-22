extends SceneTree
## Two takes of the same scripted walk from the spawn, driven through the input actions. Both share
## one opening (walk, sprint, jump) and then fork: one walks past the bandit, the other fights it.
## Headless: godot --headless --fixed-fps 60 -s res://tests/playthrough.gd
## Windowed, also saving a PNG per beat: godot --fixed-fps 60 -s res://tests/playthrough.gd -- /abs/out/dir

const HALF_WAY := Vector3(12, 0, -3)
## Into the bandit's sight, then off down the lane.
const WAY_PAST: Array[Vector3] = [Vector3(15, 0, -12), Vector3(15, 0, 1), Vector3(-20, 0, 1)]
const SWING_RANGE := 1.8
const FIGHT_LIMIT_S := 60.0
## Game time. A script error would otherwise leave the tree running for ever.
const RUN_LIMIT_S := 240.0

var main: Node3D
var player: Player
var sim: SimWorld
var bandit: Bandit

var _failures := 0
var _out_dir := ""


func _initialize() -> void:
	create_timer(RUN_LIMIT_S).timeout.connect(func():
		printerr("FAIL  the playthrough did not finish")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out_dir = args[0]
		# Software rendering is slow, so only the captured frames are drawn.
		RenderingServer.render_loop_enabled = false

	var passed: Dictionary = await _take("pass", _walk_past)
	var fought: Dictionary = await _take("fight", _fight)

	# The floor contact settles to within a tenth of a millimetre, so positions get a tolerance.
	var apart: float = passed.fork_at.distance_to(fought.fork_at)
	_check(apart < 0.01 and passed.fork == fought.fork, "both takes are in the same state at the fork (%.4f m apart): %s" % [apart, passed.fork])
	_check(passed.bandit_alive and passed.bandit_health == 60.0, "pass: the bandit is alive and unhurt")
	_check(passed.arrived and passed.health == 100.0, "pass: the player gets by unhurt (health %.0f)" % passed.health)
	_check(passed.noticed and passed.gave_up, "pass: the bandit gave chase, then gave up")
	_check(passed.blade == 100.0, "pass: the blade was never used")
	_check(not fought.bandit_alive, "fight: the bandit is dead")
	_check(fought.player_alive, "fight: the player survives (health %.0f)" % fought.health)
	_check(fought.blade == 100.0 - fought.hits and fought.hits >= 4, "fight: every hit wore the blade (%d hits, blade %.0f%%)" % [fought.hits, fought.blade])

	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _take(take: String, ending: Callable) -> Dictionary:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	player = main.player
	sim = main.sim
	bandit = main.bandits[0]
	var seen := {"hits": 0, "noticed": false}
	player.struck.connect(func(target, _result): seen.hits += int(target == bandit))
	await _frames(60)
	await _opening(take)
	var state := [sim.clock_text(), bandit.state]
	for v in sim.vitals(player.actor_id) + sim.vitals(bandit.actor_id):
		state.append(snappedf(v, 0.1))
	var result := {"fork": state, "fork_at": player.global_position}
	result.arrived = await ending.call(take, seen)
	_release_all()
	result.merge(seen)
	var id := bandit.actor_id if is_instance_valid(bandit) else -1
	result.gave_up = is_instance_valid(bandit) and bandit.state == Bandit.State.IDLE
	result.bandit_alive = sim.is_alive(id)
	result.bandit_health = sim.vitals(id)[0] if result.bandit_alive else 0.0
	result.player_alive = sim.is_alive(player.actor_id)
	result.health = sim.vitals(player.actor_id)[0]
	result.blade = sim.weapon_durability()
	await _capture("%s_end" % take)
	main.queue_free()
	await _frames(2)
	return result


## Walk off the spawn, then sprint and jump on the way to the fork.
func _opening(take: String) -> void:
	var from := player.global_position
	var walked := await _travel_x(false, 60)
	var sprinted := await _travel_x(true, 60)
	_check(walked > 3.0 and sprinted > walked * 1.3, "%s: sprinting covers more ground than walking (%.1f m, %.1f m in a second)" % [take, walked, sprinted])
	Input.action_release("sprint")

	var ground := player.global_position.y
	var stamina := sim.vitals(player.actor_id)[3]
	_press("jump")
	var peak := ground
	var frames := 0
	await _frames(2)
	_check(not player.is_on_floor() and stamina - sim.vitals(player.actor_id)[3] > 7.0, "%s: the jump leaves the ground and costs stamina" % take)
	_check(not player.start_jump() and not player.start_dodge(Vector3.RIGHT), "%s: no second jump or dodge in the air" % take)
	while not player.is_on_floor() and frames < 120:
		peak = maxf(peak, player.global_position.y)
		frames += 1
		if frames == 18:
			await _capture("%s_jump" % take)
		await _frames(1)
	_check(peak - ground > 0.8 and peak - ground < 1.4 and frames < 60, "%s: the jump peaks %.2f m up and lands after %d frames" % [take, peak - ground, frames])
	await _walk_to(HALF_WAY, false, 10.0)
	Input.action_release("move_forward")
	await _frames(30)
	_check(player.global_position.distance_to(from) > 8.0 and bandit.state == Bandit.State.IDLE, "%s: reaches the fork with the bandit still idle" % take)


func _travel_x(sprint: bool, frames: int) -> float:
	var from := player.global_position
	for i in frames:
		_steer(HALF_WAY, sprint)
		await _frames(1)
	return player.global_position.distance_to(from)


func _walk_past(_take_name: String, seen: Dictionary) -> bool:
	for at in WAY_PAST:
		if not await _walk_to(at, true, 12.0, seen):
			return false
	_release_all()
	for i in 600:
		if bandit.state == Bandit.State.IDLE:
			break
		await _frames(1)
	return true


## Swing when the bandit is in reach and not winding up; step back out of its blow when it is.
func _fight(take: String, seen: Dictionary) -> bool:
	var captured := false
	for i in int(FIGHT_LIMIT_S * 60.0):
		if not is_instance_valid(bandit) or bandit.state == Bandit.State.DEAD:
			return true
		seen.noticed = seen.noticed or bandit.state != Bandit.State.IDLE
		var to := bandit.global_position - player.global_position
		to.y = 0.0
		if bandit.state in [Bandit.State.WINDUP, Bandit.State.STRIKE] and to.length() < 3.0:
			_steer(player.global_position - to, false)
		elif to.length() > SWING_RANGE:
			_steer(bandit.global_position, bandit.state == Bandit.State.FLEE)
		else:
			_steer(bandit.global_position, false)
			if _facing(to) and player.start_attack():
				Input.action_release("move_forward")
				await _frames(16)
				if not captured:
					captured = true
					await _capture("%s_swing" % take)
				await _frames(20)
		await _frames(1)
	return false


func _facing(to: Vector3) -> bool:
	return (-player._visual.global_basis.z).dot(to.normalized()) > 0.9


## Aim the camera at the target and hold forward, as a player with a mouse would.
func _steer(target: Vector3, sprint: bool) -> void:
	var to := target - player.global_position
	player._yaw.rotation.y = atan2(-to.x, -to.z)
	Input.action_press("move_forward")
	if sprint:
		Input.action_press("sprint")
	else:
		Input.action_release("sprint")


func _walk_to(target: Vector3, sprint: bool, limit_s: float, seen := {}) -> bool:
	for i in int(limit_s * 60.0):
		var to := target - player.global_position
		if Vector2(to.x, to.z).length() < 0.5:
			return true
		_steer(target, sprint)
		if bandit.state == Bandit.State.CHASE:
			seen.noticed = true
		await _frames(1)
	return false


func _press(action: String) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = pressed
		Input.parse_input_event(ev)


func _release_all() -> void:
	for action in ["move_forward", "sprint"]:
		Input.action_release(action)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## The names say `scripted`, as docs/plan.md asks of every capture.
func _capture(beat: String) -> void:
	if _out_dir.is_empty():
		return
	RenderingServer.render_loop_enabled = true
	for i in 2:
		await process_frame
	await RenderingServer.frame_post_draw
	var path := "%s/scripted_%s.png" % [_out_dir, beat]
	_check(root.get_viewport().get_texture().get_image().save_png(path) == OK, "saved %s" % path)
	RenderingServer.render_loop_enabled = false


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)
