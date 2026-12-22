class_name Dummy
extends StaticBody3D

const BASE_COLOUR := Color(0.55, 0.42, 0.3)

var sim: SimWorld
var actor_id := 0
var last_result := ""

var _visual: Node3D
var _label: Label3D
var _mat: StandardMaterial3D


func _ready() -> void:
	collision_layer = 2
	add_to_group("foes")
	var col := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	col.shape = capsule
	col.position.y = 0.9
	add_child(col)

	_visual = Node3D.new()
	add_child(_visual)
	var mi := MeshInstance3D.new()
	var m := CapsuleMesh.new()
	m.radius = 0.4
	m.height = 1.8
	mi.mesh = m
	mi.position.y = 0.9
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = BASE_COLOUR
	mi.material_override = _mat
	_visual.add_child(mi)

	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.position.y = 2.3
	_label.font_size = 48
	add_child(_label)


func on_struck(result: String) -> void:
	last_result = result
	_label.text = result
	_mat.albedo_color = Color.WHITE
	create_tween().tween_property(_mat, "albedo_color", BASE_COLOUR, 0.25)
	match result.get_slice("+", 0):
		"stagger":
			var tw := create_tween()
			tw.tween_property(_visual, "rotation:z", 0.3, 0.08)
			tw.tween_property(_visual, "rotation:z", 0.0, 0.3)
		"knockdown":
			var tw := create_tween()
			tw.tween_property(_visual, "rotation:x", -1.45, 0.25)
			tw.tween_interval(1.2)
			tw.tween_property(_visual, "rotation:x", 0.0, 0.4)
	if result.ends_with("+dead"):
		get_tree().create_timer(3.0).timeout.connect(_respawn)


func _respawn() -> void:
	sim.revive(actor_id)
	_label.text = ""
