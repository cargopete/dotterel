class_name Player
extends CharacterBody3D

signal struck(target: Node3D, result: String)
## Any blow that reached the player, including "dodged", "block" and "parry".
signal hurt(result: String)
signal swung
signal dodged
signal jumped
## Down again after a jump, or a fall hard enough to hear.
signal landed
signal defeated

const WALK_SPEED := 4.0
const SPRINT_SPEED := 7.0
const SPRINT_COST_PER_S := 12.0
## Ground speed builds and sheds at these rates (m/s per second); braking is the quicker.
const ACCEL := 25.0
const DECEL := 35.0
const DODGE_COST := 15.0
const DODGE_SPEED := 9.0
const DODGE_TIME := 0.35
const IFRAME_TIME := 0.25
const JUMP_COST := 8.0
const JUMP_SPEED := 7.5
## A press this long before landing still jumps, and so does one this long after leaving the ground.
const JUMP_BUFFER := 0.12
const COYOTE_TIME := 0.1
const AIR_STEER := 10.0
const SWING := "player_swing"
const GUARD_SPEED := 0.45
## How far the camera sits over the right shoulder, and how close it may come to a wall there.
const SHOULDER := 1.8
const EYE_HEIGHT := 2.15
## The narrower view V swaps back to, to compare the two.
const NEAR_SHOULDER := 1.1
const NEAR_EYE_HEIGHT := 1.8
const SHOULDER_GAP := 0.2
## A press this long before the player is free still counts.
const BUFFER_TIME := 0.25
## Swings and guards turn to the nearest foe this close and inside the cone.
const AIM_RANGE := 3.4
const AIM_CONE := 0.35
const LUNGE_SPEED := 3.0
const HITSTOP := 0.045
## Height above the feet at which a wall in the way of a blow, or of a look, is checked for.
const CHEST := 1.2
const BLOCKED_STUN := 0.55
## Any open hit breaks off what the player was doing, so trading blows is a losing deal.
const FLINCH_STUN := 0.3
const GRAVITY := 20.0
## How far a wedged body is moved in one step to free it.
const WEDGE_PUSH := 0.05
## A drop that ends slower than this is just a step down: about 0.9 m of fall.
const HARD_LANDING := 6.0
## Where two bodies or two terrain triangles meet, the edge ahead can read this much steeper than the floor
## underfoot, past `floor_max_angle`, and stop the player like a wall.
const SEAM_SLACK := deg_to_rad(5.0)
const MOUSE_SENSITIVITY := 0.003
## Marks a player's camera, which belongs in a split-screen view and never in the root viewport.
const CAMERA_MARK := &"player_camera"

## Over the river as of the last step, so that only crossing over counts for a quest.
var on_far_bank := false
var sim: SimWorld
var actor_id := 0
var controls_enabled := true
## Where this player's controls come from.
var input := PlayerInput.new()
## Godot on macOS multiplies mouse motion by the screen scale, `screen_relative` included, so
## without this a Retina screen turns the camera twice as fast.
var mouse_units_per_point := DisplayServer.screen_get_max_scale() if OS.get_name() == "macOS" else 1.0
## The character model, and a colour washed over it.
var look_model := "res://assets/characters/Knight.glb"
var tint := Color.WHITE
## Out of the world's reach, while their controller is gone.
var safe := false

var _yaw: Node3D
var _pitch: Node3D
var _visual: Node3D
var _anim: CharAnim
var _sprinting := false
var _sweep: ShapeCast3D
var _swing_t := -1.0
var _swing_hits := {}
var _swing_yaw := 0.0
var _swing_lunge := false
## Guard and dodge may cancel a swing's recovery, but not buy the next swing sooner.
var _next_swing_t := 0.0
var _windup := 0.0
var _active_end := 0.0
var _swing_total := 0.0
var _guard_t := -1.0
var _guard_rest := 99.0
var _buffered := ""
var _buffer_t := 0.0
var _hitstop_t := 0.0
var _shake := 0.0
var _camera: Camera3D
var _arm: SpringArm3D
## Carries the camera while it lives in a viewport of its own.
var _mount: RemoteTransform3D
var _shoulder := SHOULDER
var _dodge_t := -1.0
## A dodge stops where it ends; its burst is not left to brake off like a run.
var _dodge_ended := false
var _dodge_dir := Vector3.ZERO
var _dodge_iframes := true
var _dodge_speed := DODGE_SPEED
var _stun_t := 0.0
var _air_t := 0.0
var _jumping := false
var _fall_speed := 0.0
var _jump_buffer_t := 0.0


func _ready() -> void:
	var timing := sim.attack_timing(SWING)
	_windup = timing[0]
	_active_end = _windup + timing[1]
	_swing_total = _active_end + timing[2]
	# The world, the foes, and the barriers on layer 3 that only the player's body meets.
	collision_mask = 1 | 2 | 4
	# Only the ground carries the player; standing on someone's head must not.
	platform_floor_layers = 1
	# Sprinting downhill drops more per frame than the default 0.1 m snap, and would skip off.
	floor_snap_length = 0.25

	var col := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	col.shape = capsule
	col.position.y = 0.9
	add_child(col)

	_visual = Node3D.new()
	add_child(_visual)
	_anim = CharAnim.load_rig(_visual, look_model, "res://assets/characters/sword_1handed.gltf")
	if tint != Color.WHITE:
		var mat: StandardMaterial3D = _anim.body_meshes[0].mesh.surface_get_material(0).duplicate()
		mat.albedo_color = tint
		for mi in _anim.body_meshes:
			mi.material_override = mat

	_sweep = ShapeCast3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 0.8, 0.3)
	_sweep.shape = box
	_sweep.position = Vector3(0, 1.1, -0.3)
	_sweep.target_position = Vector3(0, 0, -1.4)
	_sweep.collision_mask = 2
	_sweep.enabled = false
	_sweep.add_exception(self)
	_visual.add_child(_sweep)

	_yaw = Node3D.new()
	_yaw.position.y = EYE_HEIGHT
	add_child(_yaw)
	_pitch = Node3D.new()
	_pitch.rotation.x = -0.35
	_yaw.add_child(_pitch)
	_arm = SpringArm3D.new()
	_arm.spring_length = 4.0
	# Far enough over the shoulder that the body does not hide who you are fighting.
	_arm.position.x = _shoulder
	# Only the world pulls the camera in. Foes live on layer 2 and must not yank the view about.
	_arm.collision_mask = 1
	_arm.add_excluded_object(get_rid())
	_pitch.add_child(_arm)
	_camera = Camera3D.new()
	_camera.set_meta(CAMERA_MARK, true)
	_arm.add_child(_camera)


func camera() -> Camera3D:
	return _camera


## Which way the character faces, on the ground plane, in world space.
func facing() -> Vector3:
	if not is_instance_valid(_visual):
		return Vector3.FORWARD
	return Vector3.FORWARD.rotated(Vector3.UP, _visual.rotation.y)


## Moves the camera into `viewport`, still riding the spring arm.
func mount_camera(viewport: Viewport) -> void:
	if not _mount:
		# The arm sweeps the near plane of a camera that is its child. The camera is about to
		# leave, so give the arm the same shape, or it would stop at walls differently.
		var half_h := _camera.near * tan(deg_to_rad(_camera.fov) * 0.5)
		var half_w := half_h * get_viewport().get_visible_rect().size.aspect()
		var pyramid := ConvexPolygonShape3D.new()
		var points := PackedVector3Array([Vector3.ZERO])
		for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			points.append(Vector3(corner.x * half_w, corner.y * half_h, -_camera.near))
		pyramid.points = points
		_arm.shape = pyramid
		_mount = RemoteTransform3D.new()
		_mount.transform = _camera.transform
		_arm.add_child(_mount)
	_camera.reparent(viewport, false)
	_camera.global_transform = _mount.global_transform
	_mount.remote_path = _mount.get_path_to(_camera)
	_camera.make_current()


## Keeps a partner's body from pulling this camera in.
func camera_ignores(other: Player, ignore: bool) -> void:
	if ignore:
		_arm.add_excluded_object(other.get_rid())
	else:
		_arm.remove_excluded_object(other.get_rid())


## Puts the camera back on the spring arm.
func unmount_camera() -> void:
	_mount.remote_path = NodePath()
	_camera.clear_current(false)
	_camera.reparent(_arm, false)
	_camera.transform = _mount.transform


func _unhandled_input(event: InputEvent) -> void:
	if not controls_enabled or not input.accepts(event):
		return
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and captured:
		_look(event)
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif input.event_pressed(event, "attack"):
		# The first click only takes the mouse back; a key swings either way.
		if event is InputEventMouseButton and not captured:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		else:
			press("attack")
	elif input.event_pressed(event, "dodge"):
		press("dodge")
	elif input.event_pressed(event, "jump"):
		_jump_buffer_t = JUMP_BUFFER
	elif input.event_pressed(event, "camera_swap"):
		swap_camera()
	else:
		input.toggle_sprint(event)


## Right and down are positive, in radians.
func _turn_camera(by: Vector2) -> void:
	_yaw.rotation.y -= by.x
	_pitch.rotation.x = clampf(_pitch.rotation.x - by.y, -1.2, 0.4)


func _look(motion: InputEventMouseMotion) -> void:
	# Not `relative`, which the window stretch rescales.
	var moved := motion.screen_relative / mouse_units_per_point
	_turn_camera(moved * MOUSE_SENSITIVITY)


func _wish_dir() -> Vector3:
	if not controls_enabled or _stun_t > 0.0:
		return Vector3.ZERO
	var stick := input.vector("move_left", "move_right", "move_forward", "move_back")
	return Vector3(stick.x, 0, stick.y).rotated(Vector3.UP, _yaw.rotation.y)


func invulnerable() -> bool:
	return _dodge_t >= 0.0 and _dodge_t < IFRAME_TIME and _dodge_iframes


func guarding() -> bool:
	return _guard_t >= 0.0


func swinging() -> bool:
	return _swing_t >= 0.0 and _swing_t <= _active_end


func dodging() -> bool:
	return _dodge_t >= 0.0


## Attack or dodge now, or as soon as the current move lets go.
func press(action: String) -> void:
	if not _try(action):
		_buffered = action
		_buffer_t = BUFFER_TIME


func _try(action: String) -> bool:
	return start_attack() if action == "attack" else start_dodge(_wish_dir())


## A raw hit from nobody in particular; it cannot be guarded.
func receive_hit(damage: float, impact: float) -> String:
	if safe:
		return ""
	if invulnerable():
		hurt.emit("dodged")
		return "dodged"
	return _react(sim.apply_hit(actor_id, damage, impact))


func receive_attack(from: Node3D, attack: String) -> String:
	if safe:
		return ""
	if invulnerable():
		hurt.emit("dodged")
		return "dodged"
	var to := from.global_position - global_position
	to.y = 0.0
	var faced := guarding() and (-_visual.global_basis.z).dot(to.normalized()) > AIM_CONE
	var result: String = sim.strike(from.actor_id, attack, actor_id, faced, _guard_t, _guard_rest)
	if not result.is_empty():
		HitSpark.burst(get_parent(), global_position + to * 0.5 + Vector3.UP * 1.5, result)
	return _react(result)


func _react(result: String) -> String:
	if result.is_empty():
		return result
	_shake = 0.05 if result.begins_with("block") else 0.12
	match result.get_slice("+", 0):
		"parry":
			_hitstop_t = HITSTOP
		"guard_break":
			_interrupt(0.7)
		"flinch":
			_interrupt(FLINCH_STUN)
		"stagger":
			_interrupt(0.45)
		"knockdown":
			_interrupt(1.3)
			_anim.knockdown(1.3)
	hurt.emit(result)
	if result.ends_with("+dead"):
		fall()
		defeated.emit()
	return result


## Down for good: no move or input works until `recover`.
func fall() -> void:
	_interrupt(0.0)
	_stun_t = INF
	_anim.act(&"death")


func recover() -> void:
	_interrupt(0.0)
	_stun_t = 0.0
	_dodge_t = -1.0
	_jumping = false
	_jump_buffer_t = 0.0
	_dodge_ended = false
	_buffered = ""
	_next_swing_t = 0.0
	_guard_rest = 99.0
	_fall_speed = 0.0
	velocity = Vector3.ZERO
	_anim.reset()


func _interrupt(stun: float) -> void:
	_swing_t = -1.0
	_lower_guard()
	_stun_t = maxf(_stun_t, stun)
	if stun > 0.0:
		_anim.act(&"hit", stun)


func start_attack() -> bool:
	if _swing_t >= 0.0 or _next_swing_t > 0.0 or _dodge_t >= 0.0 or _stun_t > 0.0:
		return false
	if not sim.begin_attack(actor_id, SWING):
		return false
	_lower_guard()
	_aim_swing()
	_swing_t = 0.0
	_next_swing_t = _swing_total
	_swing_hits.clear()
	_anim.swing(&"attack", (_windup + _active_end) * 0.5, _swing_total)
	swung.emit()
	return true


func start_jump() -> bool:
	if _jumping or _air_t > COYOTE_TIME or _swing_t >= 0.0 or _dodge_t >= 0.0 or _stun_t > 0.0:
		return false
	if not sim.spend_stamina(actor_id, JUMP_COST):
		return false
	velocity.y = JUMP_SPEED
	_jumping = true
	jumped.emit()
	return true


func start_dodge(dir: Vector3) -> bool:
	if _jumping or _dodge_t >= 0.0 or (_swing_t >= 0.0 and _swing_t <= _active_end) or _stun_t > 0.0:
		return false
	if not sim.spend_stamina(actor_id, DODGE_COST):
		return false
	_end_swing()
	_lower_guard()
	if dir.length() < 0.1:
		dir = _visual.global_basis.z
	var m := sim.modifiers()
	_dodge_speed = DODGE_SPEED * m[1]
	_dodge_iframes = m[2] > 0.5
	_dodge_dir = dir.normalized()
	_dodge_t = 0.0
	_anim.act(_dodge_clip(), DODGE_TIME)
	dodged.emit()
	return true


## The dodge that matches the way he is moving, seen from the way he faces.
func _dodge_clip() -> StringName:
	var local := _visual.global_basis.inverse() * _dodge_dir
	if absf(local.x) > absf(local.z):
		return &"dodge_right" if local.x > 0.0 else &"dodge_left"
	return &"dodge" if local.z < 0.0 else &"dodge_back"


## The nearest living foe in reach towards `dir`, or null.
func _foe_towards(dir: Vector3) -> Node3D:
	var best: Node3D = null
	var best_dist := AIM_RANGE
	for foe: Node3D in get_tree().get_nodes_in_group("foes"):
		var to := foe.global_position - global_position
		to.y = 0.0
		if to.length() < best_dist and dir.dot(to.normalized()) > AIM_CONE and sim.is_alive(foe.actor_id):
			best = foe
			best_dist = to.length()
	return best


func _camera_forward() -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.UP, _yaw.rotation.y)


## Swing where the player steers or looks, not where the body happened to stop.
func _aim_swing() -> void:
	var dir := _wish_dir()
	if dir.length() < 0.1:
		dir = _camera_forward()
	dir = dir.normalized()
	var foe := _foe_towards(dir)
	_swing_lunge = false
	if foe:
		dir = foe.global_position - global_position
		dir.y = 0.0
		_swing_lunge = dir.length() > 1.5
	_swing_yaw = atan2(-dir.x, -dir.z)


func _lower_guard() -> void:
	if guarding():
		_guard_t = -1.0
		_guard_rest = 0.0


func _update_guard(delta: float) -> void:
	var free := controls_enabled and _stun_t <= 0.0 and _dodge_t < 0.0 and not swinging()
	var pressed := input.pressed("guard")
	if not free or not pressed:
		_lower_guard()
		# Only letting go rests the guard: one held through a stun must not parry on the way back up.
		if not pressed:
			_guard_rest += delta
		return
	if not guarding():
		_end_swing()
		_anim.cancel()
		_guard_t = 0.0
	else:
		_guard_t += delta
	var dir := _camera_forward()
	var foe := _foe_towards(dir)
	if foe:
		dir = foe.global_position - global_position
	_visual.rotation.y = lerp_angle(_visual.rotation.y, atan2(-dir.x, -dir.z), minf(25.0 * delta, 1.0))


func _process(delta: float) -> void:
	_shake = move_toward(_shake, 0.0, 0.5 * delta)
	_camera.h_offset = randf_range(-_shake, _shake)
	_camera.v_offset = randf_range(-_shake, _shake)
	if controls_enabled:
		var turn := input.look() * input.look_sensitivity * delta
		_turn_camera(turn)


## What of the world stands between two places at chest height; empty if the way is clear.
## No blow, his or the player's, lands through it.
func wall_between(from: Vector3, to: Vector3) -> Dictionary:
	var up := Vector3.UP * CHEST
	# The player is on the world's layer too, and is not a wall.
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from + up, to + up, 1, [get_rid()]))


func swap_camera() -> void:
	var near := _shoulder == SHOULDER
	_shoulder = NEAR_SHOULDER if near else SHOULDER
	_yaw.position.y = NEAR_EYE_HEIGHT if near else EYE_HEIGHT


## The spring arm only looks behind it, so a wall beside the player needs its own cast, or the arm
## starts inside the house and the camera ends up on the far side of the wall.
func _keep_shoulder_clear() -> void:
	var from := _yaw.global_position
	var to := from + _yaw.global_basis.x * (_shoulder + SHOULDER_GAP)
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1, [get_rid()]))
	_arm.position.x = _shoulder if hit.is_empty() else maxf(from.distance_to(hit.position) - SHOULDER_GAP, 0.0)


func _physics_process(delta: float) -> void:
	input.settle()
	_keep_shoulder_clear()
	if _hitstop_t > 0.0:
		_hitstop_t -= delta
		return
	# A jump started outside physics still reads as on the floor for one frame.
	var landed_now := false
	if is_on_floor() and not (_jumping and velocity.y > 0.0):
		landed_now = _jumping
		if _air_t > 0.0 and (_jumping or _fall_speed > HARD_LANDING):
			landed.emit()
		_air_t = 0.0
		_fall_speed = 0.0
		_jumping = false
	else:
		_air_t += delta
		velocity.y -= GRAVITY * delta
		_fall_speed = -velocity.y
	var dir := _wish_dir()
	_stun_t = maxf(_stun_t - delta, 0.0)
	_next_swing_t -= delta
	_buffer_t -= delta
	if not _buffered.is_empty() and (_buffer_t <= 0.0 or _try(_buffered)):
		_buffered = ""
	if _jump_buffer_t > 0.0:
		_jump_buffer_t = 0.0 if start_jump() else _jump_buffer_t - delta
	_update_guard(delta)

	var just_dodged := _dodge_ended
	_dodge_ended = false
	if _dodge_t >= 0.0:
		_dodge_t += delta
		velocity.x = _dodge_dir.x * _dodge_speed
		velocity.z = _dodge_dir.z * _dodge_speed
		if _dodge_t >= DODGE_TIME:
			_dodge_t = -1.0
			_dodge_ended = true
	elif _jumping:
		# A jump keeps its take-off speed; the stick only bends it.
		if dir.length() > 0.1:
			var flat := Vector2(velocity.x, velocity.z)
			var wish := Vector2(dir.x, dir.z) * maxf(flat.length(), WALK_SPEED * sim.modifiers()[0])
			flat = flat.move_toward(wish, AIR_STEER * delta)
			velocity.x = flat.x
			velocity.z = flat.y
	elif _swing_t >= 0.0 and _swing_t < _windup and _swing_lunge:
		var ahead := Vector3.FORWARD.rotated(Vector3.UP, _swing_yaw) * LUNGE_SPEED
		velocity.x = ahead.x
		velocity.z = ahead.z
	elif _swing_t >= 0.0 or _stun_t > 0.0:
		velocity.x = move_toward(velocity.x, 0.0, 30.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 30.0 * delta)
	else:
		var speed := WALK_SPEED
		var moving := dir.length() > 0.1
		_sprinting = moving and not guarding() and input.pressed("sprint") and sim.sprint(actor_id, SPRINT_COST_PER_S * delta)
		if _sprinting:
			speed = SPRINT_SPEED
		speed *= sim.modifiers()[0]
		if guarding():
			speed *= GUARD_SPEED
		var flat := Vector2(velocity.x, velocity.z)
		var wish := Vector2(dir.x, dir.z) * speed
		var rate := ACCEL if wish.length() > flat.length() else DECEL
		# Nor does a jump slide on where it lands, which would carry him off a small rock.
		flat = wish if just_dodged or landed_now else flat.move_toward(wish, rate * delta)
		velocity.x = flat.x
		velocity.z = flat.y
		if moving and not guarding():
			_visual.rotation.y = lerp_angle(_visual.rotation.y, atan2(-dir.x, -dir.z), 12.0 * delta)

	_advance_swing(delta)
	var from := global_position
	var wanted := velocity
	_move()
	_unwedge(from, wanted)
	Terrain.surface(self)
	_animate()


## `move_and_slide`, but not stopped on a walkable slope by an edge that only looks like a wall.
func _move() -> void:
	var from := global_position
	var wanted := velocity
	move_and_slide()
	if not (is_on_floor() and is_on_wall()) or get_wall_normal().angle_to(get_floor_normal()) > SEAM_SLACK:
		return
	var limit := floor_max_angle
	var blocked_at := global_position
	var blocked_velocity := velocity
	global_position = from
	velocity = wanted
	floor_max_angle = limit + SEAM_SLACK
	move_and_slide()
	floor_max_angle = limit
	# Only if that ends on ground that is walkable anyway; a slope past the limit stays unclimbable.
	if not is_on_floor() or get_floor_angle() > limit:
		global_position = blocked_at
		# Standing still for a move brings the floor and wall flags back to the real limit.
		velocity = Vector3.ZERO
		move_and_slide()
		velocity = blocked_velocity


## Pressed a few millimetres into a rock and the ground at once, the body has no motion left, not
## even straight up: every cast starts inside something, and walking and jumping do nothing. A push
## out along what it touches frees it.
func _unwedge(from: Vector3, wanted: Vector3) -> void:
	if wanted.length() < 0.5 or global_position.distance_to(from) > 0.001:
		return
	# Against a wall there is still room overhead.
	var up := KinematicCollision3D.new()
	if not test_move(global_transform, Vector3.UP * WEDGE_PUSH, up, safe_margin, false, 6) or up.get_travel().length() > 0.001:
		return
	var out := Vector3.ZERO
	for i in up.get_collision_count():
		out += up.get_normal(i)
	# Only up or sideways: a ceiling must not push him into the floor.
	out.y = maxf(out.y, 0.0)
	global_position += out.normalized() * WEDGE_PUSH


func _animate() -> void:
	if guarding():
		_anim.base(&"guard")
	elif _jumping or _air_t > COYOTE_TIME:
		_anim.base(&"jump")
	elif Vector2(velocity.x, velocity.z).length() < 0.3:
		_anim.base(&"idle")
	else:
		_anim.base(&"run" if _sprinting else &"walk", 1.2 if _sprinting else 1.6)


func _advance_swing(delta: float) -> void:
	if _swing_t < 0.0:
		return
	_swing_t += delta
	_visual.rotation.y = lerp_angle(_visual.rotation.y, _swing_yaw, minf(25.0 * delta, 1.0))
	if _swing_t >= _windup and _swing_t <= _active_end:
		_sweep_hits()
	if _swing_t >= _swing_total:
		_end_swing()


func _end_swing() -> void:
	_swing_t = -1.0


func _sweep_hits() -> void:
	_sweep.force_shapecast_update()
	for i in _sweep.get_collision_count():
		var target := _sweep.get_collider(i) as Node3D
		if target == null or not target.has_method("on_struck"):
			continue
		var key := target.get_instance_id()
		# Not counted as hit, so the blade can still land if the wall is cleared mid-swing.
		if _swing_hits.has(key) or not wall_between(global_position, target.global_position).is_empty():
			continue
		_swing_hits[key] = true
		var guarded: bool = target.has_method("guards_against") and target.guards_against(self)
		var result: String = sim.strike(actor_id, SWING, target.actor_id, guarded, 0.0, 0.0)
		if result.is_empty():
			continue
		HitSpark.burst(get_parent(), _sweep.get_collision_point(i), result)
		_hitstop_t = HITSTOP
		target.on_struck(result)
		struck.emit(target, result)
		if result == "block":
			_interrupt(BLOCKED_STUN)
			return
