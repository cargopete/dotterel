class_name Player
extends CharacterBody3D

signal struck(target: Node3D, result: String)
signal defeated

const WALK_SPEED := 4.0
const SPRINT_SPEED := 7.0
const SPRINT_COST_PER_S := 12.0
const DODGE_COST := 15.0
const DODGE_SPEED := 9.0
const DODGE_TIME := 0.35
const IFRAME_TIME := 0.25
const JUMP_COST := 8.0
const JUMP_SPEED := 6.5
## A press this long before landing still jumps, and so does one this long after leaving the ground.
const JUMP_BUFFER := 0.12
const COYOTE_TIME := 0.1
const AIR_STEER := 10.0
const ATTACK_COST := 12.0
const SWING_DAMAGE := 18.0
const SWING_IMPACT := 30.0
const WINDUP := 0.18
const ACTIVE_END := 0.34
const SWING_TOTAL := 0.6
const GRAVITY := 20.0
const MOUSE_SENSITIVITY := 0.003

var sim: SimWorld
var actor_id := 0
var controls_enabled := true

var _yaw: Node3D
var _pitch: Node3D
var _visual: Node3D
var _sword: Node3D
var _sweep: ShapeCast3D
var _swing_t := -1.0
var _swing_hits := {}
var _dodge_t := -1.0
var _dodge_dir := Vector3.ZERO
var _dodge_iframes := true
var _dodge_speed := DODGE_SPEED
var _stun_t := 0.0
var _air_t := 0.0
var _jumping := false
var _jump_buffer_t := 0.0


func _ready() -> void:
	var col := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	col.shape = capsule
	col.position.y = 0.9
	add_child(col)

	_visual = Node3D.new()
	add_child(_visual)
	_visual.add_child(_box_mesh(Vector3(0, 0.9, 0), null, 0.35))
	_visual.add_child(_box_mesh(Vector3(0, 1.5, -0.35), Vector3(0.15, 0.15, 0.3)))

	_sword = Node3D.new()
	_sword.position = Vector3(0.35, 1.2, 0)
	_visual.add_child(_sword)
	_sword.add_child(_box_mesh(Vector3(0, 0, -0.5), Vector3(0.06, 0.06, 1.0)))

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
	_yaw.position.y = 1.5
	add_child(_yaw)
	_pitch = Node3D.new()
	_pitch.rotation.x = -0.35
	_yaw.add_child(_pitch)
	var arm := SpringArm3D.new()
	arm.spring_length = 4.0
	arm.position.x = 0.6
	arm.add_excluded_object(get_rid())
	_pitch.add_child(arm)
	arm.add_child(Camera3D.new())


func _box_mesh(pos: Vector3, size, capsule_radius := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if capsule_radius > 0.0:
		var m := CapsuleMesh.new()
		m.radius = capsule_radius
		m.height = 1.8
		mi.mesh = m
	else:
		var m := BoxMesh.new()
		m.size = size
		mi.mesh = m
	mi.position = pos
	return mi


func _unhandled_input(event: InputEvent) -> void:
	if not controls_enabled:
		return
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and captured:
		_yaw.rotation.y -= event.relative.x * MOUSE_SENSITIVITY
		_pitch.rotation.x = clampf(_pitch.rotation.x - event.relative.y * MOUSE_SENSITIVITY, -1.2, 0.4)
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event.is_action_pressed("attack"):
		if captured:
			start_attack()
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("dodge"):
		start_dodge(_wish_dir())
	elif event.is_action_pressed("jump"):
		_jump_buffer_t = JUMP_BUFFER


func _wish_dir() -> Vector3:
	if not controls_enabled or _stun_t > 0.0:
		return Vector3.ZERO
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	return Vector3(input.x, 0, input.y).rotated(Vector3.UP, _yaw.rotation.y)


func invulnerable() -> bool:
	return _dodge_t >= 0.0 and _dodge_t < IFRAME_TIME and _dodge_iframes


func receive_hit(damage: float, impact: float) -> String:
	if invulnerable():
		return "dodged"
	var result: String = sim.apply_hit(actor_id, damage, impact)
	match result.get_slice("+", 0):
		"stagger":
			_interrupt(0.45)
		"knockdown":
			_interrupt(1.3)
			var tw := create_tween()
			tw.tween_property(_visual, "rotation:x", 1.3, 0.2)
			tw.tween_interval(0.8)
			tw.tween_property(_visual, "rotation:x", 0.0, 0.3)
	if result.ends_with("+dead"):
		defeated.emit()
	return result


func recover() -> void:
	_interrupt(0.0)
	_stun_t = 0.0
	_dodge_t = -1.0
	_jumping = false
	_jump_buffer_t = 0.0
	_visual.rotation.x = 0.0
	velocity = Vector3.ZERO


func _interrupt(stun: float) -> void:
	_swing_t = -1.0
	_sword.rotation.y = 0.0
	_stun_t = maxf(_stun_t, stun)


func start_attack() -> bool:
	if _swing_t >= 0.0 or _dodge_t >= 0.0 or _stun_t > 0.0:
		return false
	if not sim.spend_stamina(actor_id, ATTACK_COST):
		return false
	_swing_t = 0.0
	_swing_hits.clear()
	return true


func start_jump() -> bool:
	if _jumping or _air_t > COYOTE_TIME or _swing_t >= 0.0 or _dodge_t >= 0.0 or _stun_t > 0.0:
		return false
	if not sim.spend_stamina(actor_id, JUMP_COST):
		return false
	velocity.y = JUMP_SPEED
	_jumping = true
	return true


func start_dodge(dir: Vector3) -> bool:
	if _jumping or _dodge_t >= 0.0 or _swing_t >= 0.0 or _stun_t > 0.0:
		return false
	if not sim.spend_stamina(actor_id, DODGE_COST):
		return false
	if dir.length() < 0.1:
		dir = _visual.global_basis.z
	var m := sim.modifiers()
	_dodge_speed = DODGE_SPEED * m[1]
	_dodge_iframes = m[2] > 0.5
	_dodge_dir = dir.normalized()
	_dodge_t = 0.0
	return true


func _physics_process(delta: float) -> void:
	if is_on_floor():
		_air_t = 0.0
		_jumping = false
	else:
		_air_t += delta
		velocity.y -= GRAVITY * delta
	var dir := _wish_dir()
	_stun_t = maxf(_stun_t - delta, 0.0)
	if _jump_buffer_t > 0.0:
		_jump_buffer_t = 0.0 if start_jump() else _jump_buffer_t - delta

	if _dodge_t >= 0.0:
		_dodge_t += delta
		velocity.x = _dodge_dir.x * _dodge_speed
		velocity.z = _dodge_dir.z * _dodge_speed
		if _dodge_t >= DODGE_TIME:
			_dodge_t = -1.0
	elif _jumping:
		# A jump keeps its take-off speed; the stick only bends it.
		if dir.length() > 0.1:
			var flat := Vector2(velocity.x, velocity.z)
			var wish := Vector2(dir.x, dir.z) * maxf(flat.length(), WALK_SPEED * sim.modifiers()[0])
			flat = flat.move_toward(wish, AIR_STEER * delta)
			velocity.x = flat.x
			velocity.z = flat.y
	elif _swing_t >= 0.0 or _stun_t > 0.0:
		velocity.x = move_toward(velocity.x, 0.0, 30.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 30.0 * delta)
	else:
		var speed := WALK_SPEED
		var moving := dir.length() > 0.1
		if moving and Input.is_action_pressed("sprint") and sim.spend_stamina(actor_id, SPRINT_COST_PER_S * delta):
			speed = SPRINT_SPEED
		speed *= sim.modifiers()[0]
		velocity.x = dir.x * speed
		velocity.z = dir.z * speed
		if moving:
			_visual.rotation.y = lerp_angle(_visual.rotation.y, atan2(-dir.x, -dir.z), 12.0 * delta)

	_advance_swing(delta)
	move_and_slide()


func _advance_swing(delta: float) -> void:
	if _swing_t < 0.0:
		return
	_swing_t += delta
	if _swing_t < WINDUP:
		_sword.rotation.y = lerpf(0.0, -1.4, _swing_t / WINDUP)
	elif _swing_t <= ACTIVE_END:
		_sword.rotation.y = lerpf(-1.4, 1.4, (_swing_t - WINDUP) / (ACTIVE_END - WINDUP))
		_sweep_hits()
	else:
		_sword.rotation.y = lerpf(1.4, 0.0, clampf((_swing_t - ACTIVE_END) / (SWING_TOTAL - ACTIVE_END), 0, 1))
	if _swing_t >= SWING_TOTAL:
		_swing_t = -1.0
		_sword.rotation.y = 0.0


func _sweep_hits() -> void:
	_sweep.force_shapecast_update()
	for i in _sweep.get_collision_count():
		var target := _sweep.get_collider(i) as Node3D
		if target == null or not target.has_method("on_struck"):
			continue
		var key := target.get_instance_id()
		if _swing_hits.has(key):
			continue
		_swing_hits[key] = true
		var result: String = sim.player_strike(target.actor_id, SWING_DAMAGE, SWING_IMPACT)
		target.on_struck(result)
		struck.emit(target, result)
