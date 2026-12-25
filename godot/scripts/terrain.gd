class_name Terrain
extends StaticBody3D
## The Hollin Bridge valley: a village floor at y=0, a carved river channel to the south, hills on
## every side. Heights come from `height_fn`, a pure function of (x, z), so the mesh, the collider
## and anything placed on the ground (see dev/build_scenes.gd, scatter.gd) always agree.

## Vertices per side, one metre apart, centred on the origin.
const SIZE := 257
const WATER_Y := -1.0
const BED_Y := -2.2
## Nobody standing on the ground is this far under it.
const SUNK := 0.5
const TEX := "res://assets/terrain/%s_%s_1k.jpg"
const LAYERS := ["leafy_grass", "cobblestone_floor_01", "aerial_rocks_02", "river_small_rocks"]
const TILE := [6.0, 5.0, 8.0, 4.0]

static var _noise: FastNoiseLite
static var _detail: FastNoiseLite

var heights := PackedFloat32Array()
var mesh_instance: MeshInstance3D


static func _n() -> FastNoiseLite:
	if _noise == null:
		_noise = FastNoiseLite.new()
		_noise.seed = 7
		_noise.frequency = 0.016
		_noise.fractal_octaves = 4
		_detail = FastNoiseLite.new()
		_detail.seed = 21
		_detail.frequency = 0.07
		_detail.fractal_octaves = 2
	return _noise


## The river's centre line (z) at world x. Straight and level at the bridge, drifting south.
static func river_z(x: float) -> float:
	return 24.0 + 4.0 * (1.0 - cos(x * 0.04)) + 1.5 * (1.0 - cos(x * 0.1))


static func river_distance(x: float, z: float) -> float:
	return absf(z - river_z(x))


static func height_fn(x: float, z: float) -> float:
	var n := _n()
	var dz := z - river_z(x)
	var north := smoothstep(58.0, 104.0, -dz)
	var south := smoothstep(24.0, 64.0, dz)
	var sides := smoothstep(66.0, 116.0, absf(x))
	var mask := 1.0 - (1.0 - north) * (1.0 - south) * (1.0 - sides)
	var big := n.get_noise_2d(x, z) * 0.5 + 0.5
	var h := pow(mask, 1.4) * (8.0 + 30.0 * big) + mask * _detail.get_noise_2d(x, z) * 3.0
	# Gentle undulation on the valley floor, none near the village.
	h += _detail.get_noise_2d(x + 311.0, z - 97.0) * 0.45 * smoothstep(46.0, 84.0, Vector2(x, z).length())
	# The river channel.
	var bank := smoothstep(3.5, 7.5, absf(dz))
	return lerpf(BED_Y + _detail.get_noise_2d(x * 2.0, z * 2.0) * 0.15, h, bank)


## The height of the collider's surface, which is flat between vertices a metre apart and so as much
## as 1.7 m from `height_fn`. The lower of the two ways to split a cell into triangles.
static func ground_under(x: float, z: float) -> float:
	var i := floorf(x)
	var k := floorf(z)
	var fx := x - i
	var fz := z - k
	var a := height_fn(i, k)
	var b := height_fn(i + 1.0, k)
	var c := height_fn(i, k + 1.0)
	var d := height_fn(i + 1.0, k + 1.0)
	var one := a + (b - a) * fx + (c - a) * fz if fx + fz <= 1.0 else d + (c - d) * (1.0 - fx) + (b - d) * (1.0 - fz)
	var other := a + (b - a) * fx + (d - b) * fz if fz <= fx else a + (d - c) * fx + (c - a) * fz
	return minf(one, other)


## The collider has no inside: a body squeezed through it on a steep fold hangs there, or falls for
## ever. Puts such a body back on top.
static func surface(body: CharacterBody3D) -> void:
	var at := body.global_position
	var ground := ground_under(at.x, at.z)
	if at.y < ground - SUNK:
		body.global_position.y = ground + 0.15
		body.velocity = Vector3.ZERO


## 0..1 where the dirt of lanes and the village square lies.
static func road_weight(x: float, z: float) -> float:
	var lane_z := 0.0 if absf(x) < 46.0 else 3.5 * sin((absf(x) - 46.0) * 0.045) * signf(x)
	var d := minf(absf(z - lane_z), absf(x) - 0.0)
	var square := Vector2(x, z).length()
	var w := 1.0 - smoothstep(1.6, 2.8, d)
	return maxf(w, 1.0 - smoothstep(6.0, 8.5, square))


func _ready() -> void:
	collision_layer = 1
	heights.resize(SIZE * SIZE)
	for z in SIZE:
		for x in SIZE:
			var w := vertex_world(x, z, false)
			heights[z * SIZE + x] = height_fn(w.x, w.z)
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


func _splat() -> ImageTexture:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for z in SIZE:
		for x in SIZE:
			var w := vertex_world(x, z)
			var slope := Vector2(
				height_fn(w.x + 1.0, w.z) - height_fn(w.x - 1.0, w.z),
				height_fn(w.x, w.z + 1.0) - height_fn(w.x, w.z - 1.0)).length() * 0.5
			var rock := clampf(smoothstep(0.62, 1.0, slope) + smoothstep(24.0, 38.0, w.y) * 0.4, 0.0, 1.0)
			var gravel := (1.0 - smoothstep(0.5, 2.5, w.y)) * (1.0 - smoothstep(4.0, 8.5, river_distance(w.x, w.z))) * (1.0 - rock)
			var road := road_weight(w.x, w.z) * (1.0 - rock) * (1.0 - gravel)
			var grass := maxf(0.0, 1.0 - rock - gravel - road)
			var sum := grass + road + rock + gravel
			img.set_pixel(x, z, Color(grass / sum, road / sum, rock / sum, gravel / sum))
	return ImageTexture.create_from_image(img)


func _material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain.gdshader")
	mat.set_shader_parameter("splat", _splat())
	for i in LAYERS.size():
		mat.set_shader_parameter("albedo_%d" % i, load(TEX % [LAYERS[i], "diff"]))
		mat.set_shader_parameter("normal_%d" % i, load(TEX % [LAYERS[i], "nor"]))
	mat.set_shader_parameter("tiles", Vector4(TILE[0], TILE[1], TILE[2], TILE[3]))
	return mat


func _build_mesh() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in SIZE:
		for x in SIZE:
			st.set_uv(Vector2((x + 0.5) / SIZE, (z + 0.5) / SIZE))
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
	st.set_material(_material())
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
	# The riverbed runs level out of the map (and hopping climbs the hills), so close off the edge.
	for inward: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var edge := WorldBoundaryShape3D.new()
		edge.plane = Plane(inward, -((SIZE - 1) * 0.5 - 2.0))
		var wall := CollisionShape3D.new()
		wall.shape = edge
		add_child(wall)
