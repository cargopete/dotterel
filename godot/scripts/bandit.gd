class_name Bandit
extends CharacterBody3D

signal died
signal state_changed(state: State)

const SPEED := 3.4
const AGGRO_RANGE := 16.0
const REACH := 1.9
const SWING := "bandit_swing"
const OVERHEAD := "bandit_overhead"
const OVERHEAD_CHANCE := 0.3
const GUARD_CHANCE := 0.85
const GUARD_S := 0.7
const STAGGER_S := 0.5
const PARRIED_S := 1.4
const DOWN_S := 1.6
## The telegraph lights up this long before the blow. A parry has to be raised within
## `PARRY_WINDOW_S` of it, so the difference is the time the player gets to react.
const CUE_LEAD := 0.4
const SWING_COMMIT := 0.15
const SWING_ARC := 0.5
const OVERHEAD_ARC := 0.85
const STEP_SPEED := 1.2
const LUNGE_SPEED := 5.0
const PATROL := Vector3(6, 0, 3)
const PATROL_PAUSE_S := 2.0
const PATROL_TIMEOUT_S := 12.0
## How long he follows the face of something in his way before heading for his goal again.
const DETOUR_S := 0.5
const FLEE_BELOW := 0.2
## Fleeing, he picks a place this far off to run for, and thinks again this often.
const FLEE_LEG := 10.0
const FLEE_REPLAN_S := 0.5
## The headings he considers, in degrees off straight away from the player.
const FLEE_TURNS: Array[float] = [0.0, 30.0, -30.0, 60.0, -60.0, 90.0, -90.0, 120.0, -120.0, 150.0, -150.0]
## A way that brings him this close to the player is no escape.
const FLEE_BERTH := 4.0
## The baked mesh floats this far above flat ground. Asked from his feet instead, the nearest
## point of a slightly tilted piece is off to one side, and he dithers between it and the way on.
const MESH_LIFT := 0.5
## Further than this from the navigation mesh and he is not on it: beyond the village there is none.
const OFF_MESH := 1.0
## A turn of the way this close along the ground is behind him. Any looser and he cuts corners
## into the wall.
const AT_TURN := 0.1
## The way starts where the mesh takes him to be standing. Walking back there only matters when
## he is this far from it; on a bank, where the mesh steps and tilts, anything less is noise.
const ASTRAY := 0.25
## A way ending further than this from where it was asked to go has stopped short.
const SHORT := 0.5
const GRAVITY := 20.0
const BASE_COLOUR := Color(1.0, 1.0, 1.0)
const WARN_COLOUR := Color(1.0, 0.55, 0.1)
const OVERHEAD_COLOUR := Color(1.0, 0.1, 0.1)

enum State { IDLE, CHASE, GUARD, WINDUP, STRIKE, RECOVER, STAGGERED, DOWN, FLEE, DEAD }

var sim: SimWorld
var actor_id := 0
var target: Player
## Returns the players who can be gone for, never empty. Without it, `target` stays as set.
var targets: Callable
var _retarget_t := 0.0
var home := Vector3.ZERO
var state := State.IDLE
var attack := SWING
var rng := RandomNumberGenerator.new()

var _t := 0.0
var _landed := false
var _visual: Node3D
var _mat: StandardMaterial3D
var _anim: CharAnim
var _timing := PackedFloat32Array()
var _stagger_s := STAGGER_S
var _hitstop_t := 0.0
var _saw_swing := false
var _outbound := true
var _pause_t := PATROL_PAUSE_S
var _flee_to := Vector3.ZERO
var _flee_plan_t := 0.0
var _detour := Vector3.ZERO
var _detour_t := 0.0
## Which way round he is going; kept, so he does not dither in front of a rock.
var _detour_side := 1.0


func _ready() -> void:
	# Layer 1 is the world, 2 is anyone who can be hit, 3 is villagers; the camera arm only
	# sees the world.
	collision_layer = 2
	collision_mask = 1 | 2 | 4
	platform_floor_layers = 1
	add_to_group("foes")
	var col := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.8
	col.shape = capsule
	col.position.y = 0.9
	add_child(col)

	_visual = Node3D.new()
	add_child(_visual)
	_anim = CharAnim.load_rig(_visual, "res://assets/characters/Rogue_Hooded.glb", "res://assets/characters/axe_1handed.gltf")
	# A material of its own, so the warning and hit flashes tint this bandit only.
	_mat = _anim.body_meshes[0].mesh.surface_get_material(0).duplicate()
	for mi in _anim.body_meshes:
		mi.material_override = _mat
	_mat.albedo_color = BASE_COLOUR


func _physics_process(delta: float) -> void:
	if _hitstop_t > 0.0:
		_hitstop_t -= delta
		return
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta
	_t += delta
	_choose_target(delta)
	var to := target.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	var swing_started := target.swinging() and not _saw_swing
	_saw_swing = target.swinging()
	var clear := target.wall_between(global_position, target.global_position).is_empty()
	# A downed player is let be. `targets` can still name one when there is nobody else.
	var spared := sim.is_downed(target.actor_id)
	if spared and state in [State.CHASE, State.GUARD, State.WINDUP, State.RECOVER]:
		_enter(State.IDLE)

	match state:
		State.IDLE:
			_patrol()
			# Coming on needs sight of the player; a hit brings him on without it (`on_struck`).
			if dist < AGGRO_RANGE and clear and not spared:
				_enter(State.CHASE)
		State.CHASE:
			if _health_fraction() < FLEE_BELOW:
				_enter(State.FLEE)
			elif dist > AGGRO_RANGE * 1.5:
				_enter(State.IDLE)
			elif clear and swing_started and dist <= REACH + 0.8 and rng.randf() < GUARD_CHANCE:
				_enter(State.GUARD)
			elif clear and dist <= REACH:
				_start_attack(OVERHEAD if rng.randf() < OVERHEAD_CHANCE else SWING)
			else:
				_move(_way_to(target.global_position) - global_position, SPEED)
		State.GUARD:
			_move(to, 0.0)
			if _t >= GUARD_S:
				_enter(State.CHASE)
		State.WINDUP:
			var left := _timing[0] - _t
			# He follows you until he commits, and he commits to the overhead early.
			if left > (CUE_LEAD if attack == OVERHEAD else SWING_COMMIT):
				_move(to, STEP_SPEED if dist > REACH * 0.8 else 0.0)
			else:
				velocity = Vector3(0, velocity.y, 0)
			_telegraph(left)
			if left <= 0.0:
				_landed = false
				_enter(State.STRIKE)
		State.STRIKE:
			var facing := -global_basis.z
			var lunge := facing * (LUNGE_SPEED if dist > REACH * 0.8 else 0.0)
			velocity = Vector3(lunge.x, velocity.y, lunge.z)
			var arc := OVERHEAD_ARC if attack == OVERHEAD else SWING_ARC
			if not _landed and clear and dist <= REACH + 0.3 and facing.dot(to.normalized()) > arc:
				_landed = true
				_on_landed(target.receive_attack(self, attack))
			if state == State.STRIKE and _t >= _timing[1]:
				_enter(State.RECOVER)
		State.RECOVER:
			_move(Vector3.ZERO, 0.0)
			if _t >= _timing[2]:
				_enter(State.CHASE)
		State.STAGGERED:
			_move(Vector3.ZERO, 0.0)
			if _t >= _stagger_s:
				_enter(State.FLEE if _health_fraction() < FLEE_BELOW else State.GUARD)
		State.DOWN:
			_move(Vector3.ZERO, 0.0)
			if _t >= DOWN_S:
				_enter(State.CHASE)
		State.FLEE:
			_flee(delta)
			if dist > AGGRO_RANGE * 2.0:
				_enter(State.IDLE)
		State.DEAD:
			_move(Vector3.ZERO, 0.0)
	var wanted := Vector3(velocity.x, 0, velocity.z)
	move_and_slide()
	Terrain.surface(self)
	_steer_round(wanted, delta)
	_animate()


## Where to walk to reach `goal`: the next turn of the way the navigation mesh finds round
## everything solid. Straight there if he is off the mesh, the mesh is not up yet, or the way
## has taken him as near as it goes.
## This asks the map itself: a NavigationAgent3D counts a turn reached by its distance in three
## dimensions, which with the mesh off the ground has to be so loose that he cuts corners.
func _way_to(goal: Vector3) -> Vector3:
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return goal
	var lift := Vector3.UP * MESH_LIFT
	var path := NavigationServer3D.map_get_path(map, global_position + lift, goal + lift, true)
	if path.is_empty() or _along_ground(path[0]) > OFF_MESH:
		return goal
	# At the end of a way that stopped short he goes on straight. Sent back to that end each time
	# he stepped past it, he would stand at the edge of the mesh for ever.
	var end := path[path.size() - 1]
	if Vector2(goal.x - end.x, goal.z - end.z).length() > SHORT and _along_ground(end) < OFF_MESH:
		return goal
	for i in path.size():
		if _along_ground(path[i]) > (ASTRAY if i == 0 else AT_TURN):
			return path[i]
	return goal


func _along_ground(to: Vector3) -> float:
	return Vector2(to.x - global_position.x, to.z - global_position.z).length()


## The nearest standing player, looked at again every second. A blow under way is seen through.
func _choose_target(delta: float) -> void:
	if not targets.is_valid():
		return
	_retarget_t -= delta
	var list: Array[Player] = targets.call()
	if is_instance_valid(target) and list.has(target) \
			and (_retarget_t > 0.0 or state == State.WINDUP or state == State.STRIKE):
		return
	_retarget_t = 1.0
	var best := list[0]
	for p in list:
		if p.global_position.distance_squared_to(global_position) < best.global_position.distance_squared_to(global_position):
			best = p
	if best != target:
		target = best
		# A swing already in the air is not news.
		_saw_swing = best.swinging()


## What the mesh does not know of, such as anything put down after the bake, still stops him: turn
## along its face.
func _steer_round(wanted: Vector3, delta: float) -> void:
	_detour_t -= delta
	if state not in [State.IDLE, State.CHASE, State.FLEE] or wanted.length() < 0.5:
		return
	var made := get_position_delta()
	made.y = 0.0
	if made.dot(wanted.normalized()) > wanted.length() * delta * 0.5:
		return
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var normal := hit.get_normal()
		normal.y = 0.0
		if not hit.get_collider() is StaticBody3D or normal.length() < 0.3:
			continue
		var along := Vector3.UP.cross(normal.normalized())
		if _detour_t < -DETOUR_S:
			# A new obstacle: take the side nearer to where he was heading.
			_detour_side = -1.0 if along.dot(wanted) < 0.0 else 1.0
		elif _detour_t > 0.0:
			# Blocked while going round: try the other way.
			_detour_side = -_detour_side
		_detour = along * _detour_side
		_detour_t = DETOUR_S
		return


func _animate() -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	if state == State.GUARD:
		_anim.base(&"guard")
	elif speed < 0.2:
		_anim.base(&"idle")
	else:
		_anim.base(&"run" if speed > SPEED * 0.7 else &"walk")


## Between home and a point near it, with a pause at each end.
func _patrol() -> void:
	var to := (home + PATROL if _outbound else home) - global_position
	to.y = 0.0
	if to.length() > 0.6 and _t < PATROL_TIMEOUT_S:
		_pause_t = PATROL_PAUSE_S
		_move(_way_to(_on_mesh(global_position + to)) - global_position, SPEED * 0.4)
		return
	_move(Vector3.ZERO, 0.0)
	_pause_t -= get_physics_process_delta_time()
	if _pause_t <= 0.0:
		_outbound = not _outbound
		_t = 0.0


## Runs for the best place he can find, which straight away from the player often is not: there
## may be a house there.
func _flee(delta: float) -> void:
	_flee_plan_t -= delta
	if _flee_plan_t <= 0.0 or _along_ground(_flee_to) < 1.0:
		_flee_to = _escape()
		_flee_plan_t = FLEE_REPLAN_S
	_move(_way_to(_flee_to) - global_position, SPEED * 1.1)


## The place, of those around him, whose way there ends farthest from the player for its length
## without passing near the player. Turning back on the last choice counts against it.
func _escape() -> Vector3:
	var here := Vector2(global_position.x, global_position.z)
	var them := Vector2(target.global_position.x, target.global_position.z)
	var away := (here - them).normalized()
	var last := (Vector2(_flee_to.x, _flee_to.z) - here).normalized()
	var berth := minf(here.distance_to(them), FLEE_BERTH) - 0.5
	var lift := Vector3.UP * MESH_LIFT
	var map := get_world_3d().navigation_map
	var best := global_position + Vector3(away.x, 0, away.y) * FLEE_LEG
	var best_score := -INF
	for turn: float in FLEE_TURNS:
		var heading := away.rotated(deg_to_rad(turn))
		var goal := _on_mesh(global_position + Vector3(heading.x, 0, heading.y) * FLEE_LEG)
		var path := PackedVector3Array([global_position, goal])
		if NavigationServer3D.map_get_iteration_id(map) != 0:
			var way := NavigationServer3D.map_get_path(map, global_position + lift, goal + lift, true)
			# Off the mesh there is only open ground, and the straight line stands.
			if not way.is_empty() and _along_ground(way[0]) <= OFF_MESH:
				path = way
		var length := 0.0
		var nearest := INF
		for i in path.size() - 1:
			var a := Vector2(path[i].x, path[i].z)
			var b := Vector2(path[i + 1].x, path[i + 1].z)
			length += a.distance_to(b)
			nearest = minf(nearest, Geometry2D.get_closest_point_to_segment(them, a, b).distance_to(them))
		var end := Vector2(path[path.size() - 1].x, path[path.size() - 1].z)
		var score := end.distance_to(them) - 0.3 * length + 2.0 * heading.dot(last)
		if nearest < berth:
			score -= 100.0
		if score > best_score:
			best_score = score
			best = path[path.size() - 1]
	return best


## The place on the navigation mesh under or over `at`, whatever height `at` was guessed at.
## Outside the baked box there is no mesh to put it on.
func _on_mesh(at: Vector3) -> Vector3:
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0 or not NavBake.AREA.has_point(Vector3(at.x, 0, at.z)):
		return at
	return NavigationServer3D.map_get_closest_point_to_segment(map, at + Vector3.UP * 8.0, at + Vector3.DOWN * 8.0)


func _start_attack(which: String) -> void:
	if not sim.begin_attack(actor_id, which):
		_timing = sim.attack_timing(SWING)
		_enter(State.RECOVER)
		return
	attack = which
	_timing = sim.attack_timing(which)
	_enter(State.WINDUP)


## What the player made of the blow.
func _on_landed(result: String) -> void:
	if result.begins_with("parry"):
		_hitstop_t = Player.HITSTOP
		if result.ends_with("+knockdown"):
			_enter(State.DOWN)
		else:
			_stagger(PARRIED_S)


func _stagger(seconds: float) -> void:
	_stagger_s = seconds
	_enter(State.STAGGERED)


## His guard is up and the attacker is in front of it.
func guards_against(attacker: Node3D) -> bool:
	var to := attacker.global_position - global_position
	to.y = 0.0
	return state == State.GUARD and (-global_basis.z).dot(to.normalized()) > SWING_ARC


## Warms up through the wind-up, then lights up `CUE_LEAD` before the blow: raise the guard on it.
func _telegraph(left: float) -> void:
	var colour := OVERHEAD_COLOUR if attack == OVERHEAD else WARN_COLOUR
	var lit := left <= CUE_LEAD
	_mat.albedo_color = colour if lit else BASE_COLOUR.lerp(colour, 0.6 * _t / _timing[0])
	_mat.emission_enabled = lit
	_mat.emission = colour
	_mat.emission_energy_multiplier = 2.0


func _enter(next: State) -> void:
	# The dead stay dead: no timer, blow or reset moves him on.
	if state == State.DEAD:
		return
	state = next
	_t = 0.0
	if next == State.FLEE:
		_flee_to = global_position
		_flee_plan_t = 0.0
	if next != State.STRIKE:
		_mat.albedo_color = BASE_COLOUR
		_mat.emission_enabled = false
	match next:
		State.WINDUP:
			var clip := &"overhead" if attack == OVERHEAD else &"attack"
			_anim.swing(clip, _timing[0], _timing[0] + _timing[1] + _timing[2])
		State.STAGGERED:
			_anim.act(&"hit", _stagger_s)
		State.DOWN:
			_anim.knockdown(DOWN_S)
		State.GUARD, State.IDLE:
			_anim.cancel()
	state_changed.emit(next)


func _move(dir: Vector3, speed: float) -> void:
	dir.y = 0.0
	if _detour_t > 0.0 and speed > STEP_SPEED:
		dir = _detour
	if dir.length() > 0.01:
		rotation.y = atan2(-dir.x, -dir.z)
	var v := dir.normalized() * speed
	velocity.x = v.x
	velocity.z = v.z


func _health_fraction() -> float:
	var v := sim.vitals(actor_id)
	return v[0] / v[2] if v.size() >= 3 else 0.0


func reset_to_home() -> void:
	if state == State.DEAD:
		return
	global_position = home
	velocity = Vector3.ZERO
	_enter(State.IDLE)


func on_struck(result: String) -> void:
	if state == State.DEAD or result.is_empty():
		return
	_hitstop_t = Player.HITSTOP
	if result.ends_with("+dead"):
		_enter(State.DEAD)
		_anim.act(&"death")
		collision_layer = 0
		died.emit()
		get_tree().create_timer(4.0).timeout.connect(queue_free)
		return
	match result.get_slice("+", 0):
		"block":
			_start_attack(SWING)
			return
		"guard_break":
			_stagger(PARRIED_S)
		"stagger":
			# He is committed to the overhead: only a knockdown stops it.
			if state != State.WINDUP or attack != OVERHEAD:
				_stagger(STAGGER_S)
		"knockdown":
			_enter(State.DOWN)
		_:
			if state == State.IDLE:
				_enter(State.CHASE)
			# A light hit does not stop a swing already under way, so it keeps its clip.
			if state != State.WINDUP and state != State.STRIKE:
				_anim.act(&"hit")
	HitSpark.flash(_visual)
