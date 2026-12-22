class_name HitSpark
extends CPUParticles3D
## A one-shot burst where a blow lands. The colour says what happened to it.

const COLOURS := {
	"hit": Color(0.85, 0.12, 0.08),
	"block": Color(0.95, 0.85, 0.6),
	"guard_break": Color(1.0, 0.45, 0.1),
	"parry": Color(0.55, 0.85, 1.0),
}


static func burst(parent: Node, at: Vector3, result: String) -> void:
	var kind := result.get_slice("+", 0)
	var spark := HitSpark.new()
	spark._setup(COLOURS.get(kind, COLOURS["hit"]), kind == "parry")
	parent.add_child(spark)
	spark.global_position = at
	spark.finished.connect(spark.queue_free)
	spark.emitting = true


func _setup(colour: Color, big: bool) -> void:
	emitting = false
	one_shot = true
	explosiveness = 1.0
	amount = 28 if big else 14
	lifetime = 0.35
	spread = 180.0
	initial_velocity_min = 2.0
	initial_velocity_max = 6.0 if big else 4.0
	gravity = Vector3(0, -9, 0)
	var m := BoxMesh.new()
	m.size = Vector3.ONE * 0.08
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = colour
	m.material = mat
	mesh = m
