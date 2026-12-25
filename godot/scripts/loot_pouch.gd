class_name LootPouch
extends Node3D
## A sack on the ground with a ring round it, a glint above it that shows over long grass, and
## its name.

const GOLD := Color(1.0, 0.82, 0.3)

var tag: Label3D
var glint: Node3D

var _age := 0.0


static func make() -> LootPouch:
	var pouch := LootPouch.new()
	var sack := SphereMesh.new()
	sack.radius = 0.24
	sack.height = 0.36
	pouch._part(sack, _cloth(Color(0.5, 0.36, 0.2)), Vector3(0, 0.18, 0))
	var neck := CylinderMesh.new()
	neck.top_radius = 0.11
	neck.bottom_radius = 0.06
	neck.height = 0.14
	pouch._part(neck, _cloth(Color(0.55, 0.4, 0.23)), Vector3(0, 0.42, 0))
	var tie := TorusMesh.new()
	tie.inner_radius = 0.05
	tie.outer_radius = 0.085
	pouch._part(tie, _cloth(Color(0.7, 0.16, 0.12)), Vector3(0, 0.37, 0))

	var ring := TorusMesh.new()
	ring.inner_radius = 0.42
	ring.outer_radius = 0.5
	var halo := pouch._part(ring, _light(), Vector3(0, 0.05, 0))
	halo.scale.y = 0.25

	# A four-pointed star: two thin diamonds facing the camera.
	var star := _light()
	star.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	star.billboard_keep_scale = true
	pouch.glint = Node3D.new()
	pouch.glint.position.y = 0.85
	pouch.add_child(pouch.glint)
	for size: Vector2 in [Vector2(0.07, 0.36), Vector2(0.36, 0.07)]:
		var ray := ArrayMesh.new()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		var x := size.x / 2
		var y := size.y / 2
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([
			Vector3(0, y, 0), Vector3(x, 0, 0), Vector3(0, -y, 0),
			Vector3(0, y, 0), Vector3(0, -y, 0), Vector3(-x, 0, 0),
		])
		ray.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var node := MeshInstance3D.new()
		node.mesh = ray
		node.material_override = star
		pouch.glint.add_child(node)

	# Names the pouch past your own body. The key to press is on each player's HUD.
	pouch.tag = Label3D.new()
	pouch.tag.text = "Loot"
	pouch.tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	pouch.tag.no_depth_test = true
	pouch.tag.pixel_size = 0.007
	pouch.tag.outline_size = 10
	pouch.tag.modulate = Color(1.0, 0.85, 0.35)
	pouch.tag.position.y = 1.55
	pouch.tag.visibility_range_end = 20.0
	pouch.add_child(pouch.tag)
	return pouch


func _process(delta: float) -> void:
	_age += delta
	var pulse := 0.5 + 0.5 * sin(_age * 4.0)
	glint.scale = Vector3.ONE * lerpf(0.55, 1.15, pulse)


func _part(mesh: Mesh, material: Material, at: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at
	add_child(node)
	return node


static func _cloth(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	return m


static func _light() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = GOLD
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
