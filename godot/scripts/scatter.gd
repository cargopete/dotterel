class_name Scatter
extends Node3D
## Scatters one CC0 scene's meshes (a tree, a grass tuft, a rock) over the valley with MultiMeshes.
## Positions are deterministic from `seed_value` and come from Terrain.height_fn, so they sit on
## the ground the collider uses. Buildings, lanes and the river are kept clear.

@export_file("*.gltf", "*.glb") var scene_path := ""
@export var count := 100
@export var seed_value := 1
@export var radius_min := 0.0
@export var radius_max := 60.0
@export var min_height := -0.5
@export var max_height := 100.0
@export var max_slope := 0.6
@export var river_clear := 12.0
@export var road_clear := true
@export var building_clear := 3.0
@export var scale_range := Vector2(0.85, 1.25)
@export var sink := 0.0
@export var keep_vistas_clear := false
## Gives every instance a collider on the world layer, shaped to its mesh.
@export var solid := false
@export var casts_shadow := true
## Side of the square cells, in metres, that get a MultiMesh each, so that cells out of view are
## culled. 0 keeps one MultiMesh for the whole map.
@export var chunk_size := 0.0
## Cells whose centre is further than this from the camera are not drawn. 0 draws at any distance.
@export var range_end := 0.0


## For comparing old and new vegetation on one build: DOTTEREL_OLD_VEG=1 restores both the old
## plants and the old sun shadows, =plants or =shadows only that one.
static func old_look(part: String) -> bool:
	return OS.get_environment("DOTTEREL_OLD_VEG") in ["1", part]


func _ready() -> void:
	var pieces: Array = []
	var template: Node = load(scene_path).instantiate()
	_collect(template, Transform3D.IDENTITY, pieces)
	template.free()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var spots: Array[Transform3D] = []
	var tries := 0
	while spots.size() < count and tries < count * 30:
		tries += 1
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf_range(radius_min * radius_min, radius_max * radius_max))
		var x := cos(a) * r
		var z := sin(a) * r
		if absf(x) > 124.0 or absf(z) > 124.0:
			continue
		var h := Terrain.height_fn(x, z)
		if h < min_height or h > max_height:
			continue
		if Terrain.river_distance(x, z) < river_clear and h < 1.0:
			continue
		if road_clear and Terrain.road_weight(x, z) > 0.04:
			continue
		if VillageLayout.footprint_distance(x, z) < building_clear:
			continue
		if keep_vistas_clear and VillageLayout.VISTA_CLEAR.any(func(v: Vector3): return Vector2(x - v.x, z - v.y).length() < v.z):
			continue
		var slope := Vector2(
			Terrain.height_fn(x + 1.0, z) - Terrain.height_fn(x - 1.0, z),
			Terrain.height_fn(x, z + 1.0) - Terrain.height_fn(x, z - 1.0)).length() * 0.5
		if slope > max_slope:
			continue
		var s := rng.randf_range(scale_range.x, scale_range.y)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s))
		# Checked after the draws above, so nothing else on the map moves.
		var bed := VillageLayout.INN_BED_CLEAR
		if not solid and Vector2(x - bed.x, z - bed.y).length() < bed.z:
			continue
		spots.append(Transform3D(basis, Vector3(x, h - sink, z)))
	var old := old_look("plants")
	var cells := {}
	for spot in spots:
		var cell := Vector2i.ZERO
		if chunk_size > 0.0 and not old:
			cell = Vector2i(floori(spot.origin.x / chunk_size), floori(spot.origin.z / chunk_size))
		if not cells.has(cell):
			cells[cell] = []
		cells[cell].append(spot)
	for cell: Vector2i in cells:
		var here: Array = cells[cell]
		# Each cell's node sits among its plants; one MultiMesh for the map stays at the origin.
		var centre := Vector3.ZERO
		if chunk_size > 0.0 and not old:
			var height := 0.0
			for spot: Transform3D in here:
				height += spot.origin.y
			centre = Vector3((cell.x + 0.5) * chunk_size, height / here.size(), (cell.y + 0.5) * chunk_size)
		for p: Array in pieces:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = p[0]
			mm.instance_count = here.size()
			for i in here.size():
				var xf: Transform3D = here[i] * (p[1] as Transform3D)
				xf.origin -= centre
				mm.set_instance_transform(i, xf)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.position = centre
			if not old:
				mmi.visibility_range_end = range_end
				if not casts_shadow:
					mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mmi)
	if solid:
		_add_colliders(pieces, spots)


## One convex hull per mesh, shared by all its instances. Scales are uniform, so shapes may be too.
func _add_colliders(pieces: Array, spots: Array[Transform3D]) -> void:
	var body := StaticBody3D.new()
	body.name = "Colliders"
	body.collision_layer = 1
	body.collision_mask = 0
	for p: Array in pieces:
		var hull := (p[0] as Mesh).create_convex_shape(true, false)
		for spot in spots:
			var col := CollisionShape3D.new()
			col.shape = hull
			col.transform = spot * (p[1] as Transform3D)
			body.add_child(col)
	add_child(body)


func _collect(node: Node, xf: Transform3D, out: Array) -> void:
	var here := xf
	if node is Node3D:
		here = xf * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append([(node as MeshInstance3D).mesh, here])
	for c in node.get_children():
		_collect(c, here, out)
