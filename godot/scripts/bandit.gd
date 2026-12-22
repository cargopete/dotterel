class_name Bandit
extends CharacterBody3D

signal died
signal state_changed(state: State)

const SPEED := 3.4
const AGGRO_RANGE := 16.0
const REACH := 1.9
const WINDUP_S := 0.6
const STRIKE_S := 0.15
const RECOVER_S := 0.8
const ATTACK_COST := 20.0
const DAMAGE := 14.0
const IMPACT := 35.0
const FLEE_BELOW := 0.2
const GRAVITY := 20.0
const BASE_COLOUR := Color(0.45, 0.18, 0.14)
const WARN_COLOUR := Color(1.0, 0.55, 0.1)

enum State { IDLE, CHASE, WINDUP, STRIKE, RECOVER, STAGGERED, DOWN, FLEE, DEAD }

var sim: SimWorld
var actor_id := 0
var target: Player
var home := Vector3.ZERO
var state := State.IDLE

var _t := 0.0
var _landed := false
var _visual: Node3D
var _mat: StandardMaterial3D


func _ready() -> void:
	collision_layer = 1 | 2
	collision_mask = 1
	var col := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.8
	col.shape = capsule
	col.position.y = 0.9
	add_child(col)

	_visual = Node3D.new()
	add_child(_visual)
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = BASE_COLOUR
	var body := MeshInstance3D.new()
	var m := CapsuleMesh.new()
	m.radius = 0.38
	m.height = 1.8
	body.mesh = m
	body.position.y = 0.9
	body.material_override = _mat
	_visual.add_child(body)
	var club := MeshInstance3D.new()
	var cb := BoxMesh.new()
	cb.size = Vector3(0.1, 0.1, 0.9)
	club.mesh = cb
	club.position = Vector3(0.4, 1.1, -0.45)
	_visual.add_child(club)


func _physics_process(delta: float) -> void:
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta
	_t += delta
	var to := target.global_position - global_position
	to.y = 0.0
	var dist := to.length()

	match state:
		State.IDLE:
			_move((home - global_position) * Vector3(1, 0, 1), SPEED * 0.5 if global_position.distance_to(home) > 1.0 else 0.0)
			if dist < AGGRO_RANGE:
				_enter(State.CHASE)
		State.CHASE:
			if _health_fraction() < FLEE_BELOW:
				_enter(State.FLEE)
			elif dist > AGGRO_RANGE * 1.5:
				_enter(State.IDLE)
			elif dist <= REACH:
				if sim.spend_stamina(actor_id, ATTACK_COST):
					_enter(State.WINDUP)
				else:
					_enter(State.RECOVER)
			else:
				_move(to, SPEED)
		State.WINDUP:
			_move(to, 0.0)
			_mat.albedo_color = BASE_COLOUR.lerp(WARN_COLOUR, _t / WINDUP_S)
			if _t >= WINDUP_S:
				_landed = false
				_enter(State.STRIKE)
		State.STRIKE:
			_move(Vector3.ZERO, 0.0)
			var facing := -global_basis.z
			if not _landed and dist <= REACH + 0.3 and facing.dot(to.normalized()) > 0.5:
				_landed = true
				target.receive_hit(DAMAGE, IMPACT)
			if _t >= STRIKE_S:
				_mat.albedo_color = BASE_COLOUR
				_enter(State.RECOVER)
		State.RECOVER:
			_move(Vector3.ZERO, 0.0)
			if _t >= RECOVER_S:
				_enter(State.CHASE)
		State.STAGGERED:
			_move(Vector3.ZERO, 0.0)
			if _t >= 0.6:
				_enter(State.CHASE)
		State.DOWN:
			_move(Vector3.ZERO, 0.0)
			if _t >= 1.6:
				_visual.rotation.x = 0.0
				_enter(State.CHASE)
		State.FLEE:
			_move(-to, SPEED * 1.1)
			if dist > AGGRO_RANGE * 2.0:
				_enter(State.IDLE)
		State.DEAD:
			_move(Vector3.ZERO, 0.0)
	move_and_slide()


func _enter(next: State) -> void:
	state = next
	_t = 0.0
	state_changed.emit(next)


func _move(dir: Vector3, speed: float) -> void:
	dir.y = 0.0
	if dir.length() > 0.01:
		rotation.y = atan2(-dir.x, -dir.z)
	var v := dir.normalized() * speed
	velocity.x = v.x
	velocity.z = v.z


func _health_fraction() -> float:
	var v := sim.vitals(actor_id)
	return v[0] / v[2] if v.size() >= 3 else 0.0


func reset_to_home() -> void:
	global_position = home
	velocity = Vector3.ZERO
	_mat.albedo_color = BASE_COLOUR
	_enter(State.IDLE)


func on_struck(result: String) -> void:
	if state == State.DEAD or result.is_empty():
		return
	_mat.albedo_color = Color.WHITE
	create_tween().tween_property(_mat, "albedo_color", BASE_COLOUR, 0.25)
	if result.ends_with("+dead"):
		_enter(State.DEAD)
		create_tween().tween_property(_visual, "rotation:x", -1.5, 0.4)
		collision_layer = 0
		died.emit()
		get_tree().create_timer(4.0).timeout.connect(queue_free)
		return
	match result.get_slice("+", 0):
		"stagger":
			_enter(State.STAGGERED)
		"knockdown":
			_enter(State.DOWN)
			create_tween().tween_property(_visual, "rotation:x", -1.45, 0.25)
