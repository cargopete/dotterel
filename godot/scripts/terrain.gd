class_name Terrain
extends StaticBody3D

## Vertices per side, one metre apart, centred on the origin.
const SIZE := 129
const AMPLITUDE := 14.0
const FLAT_RADIUS := 8.0
const BLEND := 22.0

var heights := PackedFloat32Array()
var mesh_instance: MeshInstance3D


func _ready() -> void:
	collision_layer = 1
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.02
	noise.fractal_octaves = 4
	heights.resize(SIZE * SIZE)
	for z in SIZE:
		for x in SIZE:
			var w := vertex_world(x, z, false)
			var fade := smoothstep(FLAT_RADIUS, FLAT_RADIUS + BLEND, Vector2(w.x, w.z).length())
			heights[z * SIZE + x] = noise.get_noise_2d(x, z) * AMPLITUDE * fade
	_build_mesh()
	_build_collider()


func vertex_height(x: int, z: int) -> float:
	return heights[z * SIZE + x]


## Nearest vertex; good enough for placing props, not for physics.
func height_at(wx: float, wz: float) -> float:
	var half := (SIZE - 1) * 0.5
	var x := clampi(roundi(wx + half), 0, SIZE - 1)
	var z := clampi(roundi(wz + half), 0, SIZE - 1)
	return vertex_height(x, z)


func vertex_world(x: int, z: int, with_height := true) -> Vector3:
	var half := (SIZE - 1) * 0.5
	return Vector3(x - half, vertex_height(x, z) if with_height else 0.0, z - half)


func _build_mesh() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in SIZE:
		for x in SIZE:
			var h := vertex_height(x, z)
			st.set_color(Color(0.33, 0.4, 0.22).lerp(Color(0.48, 0.43, 0.36), clampf(h / AMPLITUDE + 0.3, 0, 1)))
			st.add_vertex(vertex_world(x, z))
	# Clockwise seen from above, which is Godot's front face.
	for z in SIZE - 1:
		for x in SIZE - 1:
			var i := z * SIZE + x
			st.add_index(i)
			st.add_index(i + 1)
			st.add_index(i + SIZE)
			st.add_index(i + 1)
			st.add_index(i + SIZE + 1)
			st.add_index(i + SIZE)
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.95
	st.set_material(mat)
	mesh_instance = MeshInstance3D.new()
	mesh_instance.mesh = st.commit()
	add_child(mesh_instance)


func _build_collider() -> void:
	var shape := HeightMapShape3D.new()
	shape.map_width = SIZE
	shape.map_depth = SIZE
	shape.map_data = heights
	var col := CollisionShape3D.new()
	col.shape = shape
	add_child(col)
