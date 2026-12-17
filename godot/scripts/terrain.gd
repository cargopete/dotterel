class_name Terrain
extends StaticBody3D

## Vertices per side, one metre apart, centred on the origin.
const SIZE := 129
const AMPLITUDE := 14.0
## The village is a flat plateau at height 0 around VILLAGE_CENTER; hills rise beyond it.
const VILLAGE_CENTER := Vector2(0, 6)
const FLAT_RADIUS := 27.0
const BLEND := 24.0
const RIVER_Z := 18.0
const RIVER_BED := -1.6
const RIVER_HALF := 3.0
const BANK_END := 6.5
const WATER_Y := -0.55
const LANE_X := 0.0
const SQUARE_CENTER := Vector2(0, -4)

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
			var fade := smoothstep(FLAT_RADIUS, FLAT_RADIUS + BLEND, (Vector2(w.x, w.z) - VILLAGE_CENTER).length())
			var hills := pow(clampf(noise.get_noise_2d(x, z) * 1.4 + 0.35, 0.0, 1.0), 1.3) * AMPLITUDE
			var d := absf(w.z - river_z(w.x))
			var base := hills * fade * smoothstep(5.0, 18.0, d)
			heights[z * SIZE + x] = lerpf(base, RIVER_BED, 1.0 - smoothstep(RIVER_HALF, BANK_END, d))
	_build_mesh()
	_build_collider()


## The river's centre line; it meanders gently along x.
static func river_z(wx: float) -> float:
	return RIVER_Z + 3.0 * sin(wx * 0.07)


## 0..1 amount of worn dirt: the lane north from the bridge and the village square.
static func road_amount(wx: float, wz: float) -> float:
	var lane := 1.0 - smoothstep(1.6, 3.2, absf(wx - LANE_X + 1.2 * sin(wz * 0.12))) if wz < RIVER_Z - 6.0 and wz > -48.0 else 0.0
	var square := 1.0 - smoothstep(6.5, 9.5, (Vector2(wx, wz) - SQUARE_CENTER).length())
	return maxf(lane, square)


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
			var w := vertex_world(x, z, false)
			var wet := (1.0 - smoothstep(-1.0, 0.35, h)) * (1.0 - smoothstep(0.0, 1.0, absf(w.z - river_z(w.x)) - 9.0))
			st.set_color(Color(road_amount(w.x, w.z), wet, 0.0))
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
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain.gdshader")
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
