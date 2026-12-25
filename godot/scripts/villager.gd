class_name Villager
extends StaticBody3D
## A KayKit character who stands about, turns to whoever speaks to them, gestures as they talk and
## walks between a day spot and an evening one.

## The pack has no talking clip; this hand gesture stands in for one.
const TALK := &"Interact"
const IDLE := &"Idle"
const BLEND := 0.2
const WALK := &"Walking_A"
## Metres a second.
const PACE := 1.2
## A walking villager waits rather than push into anyone this close ahead.
const ROOM := 1.2

var dialogue: Dialogue
var anim: AnimationPlayer

## Set before the villager enters the tree.
var terrain: Terrain
var passer: Node3D
## The second player, while there is one.
var partner: Node3D
## Day and evening spots, as (x, z, yaw).
var spots: Array[Vector3] = []

var _evening := false
var _talking := false


static func make(talk: Dialogue, character: String, hidden: Array) -> Villager:
	var v := Villager.new()
	v.name = "Villager_%s" % talk.id
	v.dialogue = talk

	var model: Node3D = load(character).instantiate()
	# The models face +z, and so does a villager at yaw 0.
	model.scale = Vector3.ONE * CharAnim.SCALE
	v.add_child(model)
	# The pack ships weapons and shields in the characters' hands.
	for slot: BoneAttachment3D in model.find_children("*", "BoneAttachment3D", true, false):
		if slot.bone_name.begins_with("handslot"):
			slot.free()
	for mesh: String in hidden:
		(model.find_child(mesh, true, false) as Node3D).hide()
	v.anim = model.find_children("*", "AnimationPlayer", true, false)[0]
	for clip: StringName in [IDLE, TALK, WALK]:
		v.anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	v.anim.autoplay = IDLE

	# Layer 3: bodies stop at a villager, but the camera arm, which only sees layer 1, does not.
	v.collision_layer = 4
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	shape.shape = capsule
	shape.position.y = 0.9
	v.add_child(shape)
	return v


## Heads for the spot for the time of day; `at_once` puts them there, for a new or loaded world.
func keep_hours(evening: bool, at_once := false) -> void:
	_evening = evening
	if at_once:
		var spot := _spot()
		position = Vector3(spot.x, terrain.height_at(spot.x, spot.y), spot.y)
		rotation.y = spot.z
		# Before it is in the tree the idle clip autoplays anyway.
		if is_inside_tree():
			_play(IDLE)


func _spot() -> Vector3:
	return spots[int(_evening)]


func _physics_process(delta: float) -> void:
	if _talking:
		return
	var spot := _spot()
	var to := Vector2(spot.x - position.x, spot.y - position.z)
	if to.is_zero_approx():
		rotation.y = spot.z
		_play(IDLE)
		return
	for other: Variant in [passer, partner]:
		if not is_instance_valid(other) or not other.visible:
			continue
		var near := Vector2(other.global_position.x - position.x, other.global_position.z - position.z)
		if near.length() < ROOM and near.dot(to) > 0.0:
			_play(IDLE)
			return
	var step := to.limit_length(PACE * delta)
	var x := position.x + step.x
	var z := position.z + step.y
	position = Vector3(x, terrain.height_at(x, z), z)
	rotation.y = atan2(to.x, to.y)
	_play(WALK)


func _play(clip: StringName) -> void:
	if anim.assigned_animation != clip:
		anim.play(clip, BLEND)


func start_talking(listener: Vector3) -> void:
	_talking = true
	var to := listener - global_position
	rotation.y = atan2(to.x, to.z)
	anim.play(TALK, BLEND)


func stop_talking() -> void:
	_talking = false
	rotation.y = _spot().z
	anim.play(IDLE, BLEND)
