extends SceneTree
## Dev tool: assembles the modular scenes under res://scenes from the CC0 pieces in res://assets.
## Run from godot/:  godot --headless --import && godot --headless -s res://dev/build_scenes.gd
## It only places and wires finished artist-made models; it generates no scenery geometry.

const MV := "res://assets/medieval_village/%s.gltf"
const WOOD := "res://assets/props/Wood.jpg"

var _wood: StandardMaterial3D


func _initialize() -> void:
	_run.call_deferred()


func _piece(n: String, pos := Vector3.ZERO, rot_deg := 0.0) -> Node3D:
	var inst: Node3D = load(MV % n).instantiate()
	inst.position = pos
	inst.rotation_degrees.y = rot_deg
	return inst


func _own(node: Node, owner_node: Node) -> void:
	for c in node.get_children():
		if c.owner == null:
			c.owner = owner_node
		if c.scene_file_path == "":
			_own(c, owner_node)


func _save(root_node: Node, path: String) -> void:
	_own(root_node, root_node)
	var ps := PackedScene.new()
	ps.pack(root_node)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err := ResourceSaver.save(ps, path)
	print("save ", path, " -> ", error_string(err))


func _scene(path: String) -> Node3D:
	return load(path).instantiate()


# ---------------------------------------------------------------- buildings

## Walls on one side: `kinds` are module names, centred, 2 m each. `axis_z` walls run along x.
func _side(r: Node3D, kinds: Array, y: float, dist: float, axis_z: bool, flip: bool, shutters: bool) -> void:
	var n := kinds.size()
	for i in n:
		var t := (i - (n - 1) * 0.5) * 2.0
		var p: Vector3
		var rot: float
		if axis_z:
			p = Vector3(t, y, -dist if flip else dist)
			rot = 180.0 if flip else 0.0
		else:
			p = Vector3(-dist if flip else dist, y, t)
			rot = -90.0 if flip else 90.0
		var k: String = kinds[i]
		r.add_child(_piece(k, p, rot))
		if k.contains("Window_Wide"):
			var round: bool = k.ends_with("Round")
			r.add_child(_piece("Window_Wide_Round1" if round else "Window_Wide_Flat1", p, rot))
			if shutters:
				r.add_child(_piece("WindowShutters_Wide_Round_Open" if round else "WindowShutters_Wide_Flat_Open", p, rot))
		elif k.contains("Door_Round"):
			var holder := Node3D.new()
			holder.position = p
			holder.rotation_degrees.y = rot
			var d := _piece("Door_1_Round", Vector3(-0.5, 0, 0))
			holder.add_child(d)
			r.add_child(holder)


func _row(lo: String, kinds: Array) -> Array:
	var out := []
	for k in kinds:
		out.append(lo + k)
	return out


func _cottage(name: String, w: int, l: int, spec: Dictionary) -> void:
	var r := Node3D.new()
	r.name = name
	var hw := float(w)
	var hl := float(l)
	var brick := "Wall_UnevenBrick"
	var plaster := "Wall_Plaster"
	var win_b := brick + "_Window_Wide_Round"
	var win_p := plaster + "_Window_Wide_Flat"
	var door := brick + "_Door_Round"
	var sb := brick + "_Straight"
	var sp := plaster + "_Straight"
	var front_lo: Array = []
	var back_lo: Array = []
	var front_up: Array = []
	var back_up: Array = []
	# Front and back are w modules wide (gable ends), the long sides are l modules.
	for i in w:
		front_lo.append(door if i == w / 2 else win_b)
		back_lo.append(sb if i % 2 == 0 else win_b)
		front_up.append(win_p if i % 2 == 0 or w == 4 else sp)
		back_up.append(sp if i % 2 == 0 else win_p)
	if w == 3:
		front_up = [win_p, sp, win_p]
	var side_lo: Array = []
	var side_up: Array = []
	for i in l:
		side_lo.append(win_b if i % 2 == 1 else sb)
		side_up.append(win_p if i % 2 == 1 or i == 2 else sp)
	_side(r, front_lo, 0.0, hl, true, false, true)
	_side(r, back_lo, 0.0, hl, true, true, true)
	_side(r, front_up, 3.0, hl, true, false, true)
	_side(r, back_up, 3.0, hl, true, true, false)
	for flip in [false, true]:
		_side(r, side_lo, 0.0, hw, false, flip, true)
		_side(r, side_up, 3.0, hw, false, flip, false)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			r.add_child(_piece("Corner_Exterior_Brick", Vector3(sx * hw, 0, sz * hl)))
			r.add_child(_piece("Corner_Exterior_Wood", Vector3(sx * hw, 3, sz * hl)))
	r.add_child(_piece(spec.roof, Vector3(0, 6, 0)))
	for sz in [-1, 1]:
		r.add_child(_piece(spec.gable, Vector3(0, 6, sz * hl), 0.0 if sz > 0 else 180.0))
	r.add_child(_piece("Prop_Chimney", Vector3(hw - 0.5, 6.4, spec.chimney_z)))
	# One box collider for the whole house: the player walks around it, not through it.
	var body := StaticBody3D.new()
	body.name = "Collider"
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(hw * 2.0 + 0.4, 9.0, hl * 2.0 + 0.4)
	cs.shape = box
	cs.position.y = 4.5
	body.add_child(cs)
	r.add_child(body)
	_save(r, "res://scenes/buildings/%s.tscn" % name.to_lower())


# ---------------------------------------------------------------- props and characters

func _wood_material() -> StandardMaterial3D:
	if _wood == null:
		_wood = StandardMaterial3D.new()
		_wood.albedo_texture = load(WOOD)
		_wood.roughness = 0.9
	return _wood


## Wraps the first mesh of a CC0 model in its own scene, with `mat` on every surface, scaled so the
## model is `height` metres tall and standing on the origin.
func _prop(name: String, glb: String, height: float, mats: Array = []) -> void:
	var inst: Node3D = load("res://assets/props/%s.glb" % glb).instantiate()
	var mi: MeshInstance3D = inst.find_children("*", "MeshInstance3D", true, false)[0]
	var mesh: Mesh = mi.mesh.duplicate()
	for i in mesh.get_surface_count():
		mesh.surface_set_material(i, mats[i] if i < mats.size() else _wood_material())
	var path := "res://assets/props/%s.res" % glb
	ResourceSaver.save(mesh, path)
	var out := MeshInstance3D.new()
	out.name = name
	out.mesh = load(path)
	var box: AABB = mi.transform * mesh.get_aabb()
	var xf := mi.transform
	var corners := AABB(xf * mesh.get_aabb().position, Vector3.ZERO)
	for c in 8:
		corners = corners.expand(xf * mesh.get_aabb().get_endpoint(c))
	var s := height / corners.size.y
	var root := Node3D.new()
	root.name = name
	out.name = "Model"
	out.transform = Transform3D(xf.basis * s, Vector3(-(corners.position.x + corners.size.x * 0.5) * s, -corners.position.y * s, -(corners.position.z + corners.size.z * 0.5) * s))
	root.add_child(out)
	box = corners
	_save(root, "res://scenes/props/%s.tscn" % name.to_snake_case())


func _lamp(name: String, glb: String) -> void:
	# One surface: dark weathered timber and iron. The lantern's warmth comes from its light.
	var iron := StandardMaterial3D.new()
	iron.albedo_texture = load(WOOD)
	iron.albedo_color = Color(0.45, 0.36, 0.3)
	iron.roughness = 0.8
	_prop(name, glb, 3.4, [iron])
	var packed: PackedScene = load("res://scenes/props/%s.tscn" % name.to_snake_case())
	var r: Node3D = packed.instantiate()
	var light := OmniLight3D.new()
	light.name = "LanternLight"
	light.light_color = Color(1.0, 0.66, 0.34)
	light.light_energy = 2.4
	light.omni_range = 11.0
	light.omni_attenuation = 1.6
	light.position = Vector3(0, 2.7, 0)
	r.add_child(light)
	_save(r, "res://scenes/props/%s.tscn" % name.to_snake_case())


func _skin(name: String, tex: String, height: float) -> void:
	var m: ArrayMesh = load("res://assets/characters/%s.obj" % name)
	var texture: Texture2D = load("res://assets/characters/%s_Texture.png" % name)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = texture
	mat.roughness = 0.85
	var s := height / m.get_aabb().size.y
	var root := Node3D.new()
	root.name = name
	# The models face +z; the game faces -z.
	var model := Node3D.new()
	model.name = "Model"
	model.scale = Vector3(s, s, s)
	model.rotation_degrees.y = 180.0
	root.add_child(model)
	var body_mesh := ArrayMesh.new()
	var sword_mesh: ArrayMesh = null
	for i in m.get_surface_count():
		var sname := m.surface_get_name(i)
		var arrays := m.surface_get_arrays(i)
		if sname.contains("Dagger"):
			continue
		if name == "Warrior" and sname.contains("Sword"):
			sword_mesh = ArrayMesh.new()
			sword_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			sword_mesh.surface_set_material(0, load_sword_material())
		else:
			body_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			body_mesh.surface_set_material(body_mesh.get_surface_count() - 1, mat)
	ResourceSaver.save(body_mesh, "res://assets/characters/%s_body.res" % name.to_lower())
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = load("res://assets/characters/%s_body.res" % name.to_lower())
	model.add_child(body)
	if sword_mesh != null:
		ResourceSaver.save(sword_mesh, "res://assets/characters/%s_sword.res" % name.to_lower())
		# The sword pivots at the hand: Sword is the pivot node, SwordMesh offset back by the pivot.
		var pivot := Vector3(-0.455, 1.15, 0.05)
		var sword := Node3D.new()
		sword.name = "Sword"
		sword.position = pivot
		model.add_child(sword)
		var sm := MeshInstance3D.new()
		sm.name = "SwordMesh"
		sm.mesh = load("res://assets/characters/%s_sword.res" % name.to_lower())
		sm.position = -pivot
		sword.add_child(sm)
	_save(root, "res://scenes/characters/%s.tscn" % name.to_lower())


func load_sword_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/characters/Warrior_Sword_Texture.png")
	m.roughness = 0.5
	m.metallic = 0.3
	return m


# ---------------------------------------------------------------- landmarks

func _bridge() -> void:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/landmarks/stone_bridge_diffuse.jpg")
	m.roughness = 0.92
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(0.86, 0.8, 0.74)
	var mesh: Mesh = load("res://assets/landmarks/stone_bridge.obj").duplicate()
	mesh.surface_set_material(0, m)
	ResourceSaver.save(mesh, "res://assets/landmarks/stone_bridge.res")
	var r := Node3D.new()
	r.name = "StoneBridge"
	# The mesh is one bridge module: a pier with half an arch either side, deck along z (2.77 m,
	# from 0), 3.5 m wide, deck top at y = 1.9. Three of them end to end make three arches;
	# stretched so the deck top lands on y = 0 and the piers reach down into the river bed.
	var sx := 1.22
	var sy := 1.35
	var sz := 1.75
	var length := 2.768 * sz
	for k in 3:
		var mi := MeshInstance3D.new()
		mi.name = "Module%d" % k
		mi.mesh = load("res://assets/landmarks/stone_bridge.res")
		mi.transform = Transform3D(Basis.from_scale(Vector3(sx, sy, sz)), Vector3(0.0, 0.0 - 1.9 * sy, (k - 1.5) * length))
		r.add_child(mi)
	var body := StaticBody3D.new()
	body.name = "Collider"
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.6, 0.4, 14.6)
	cs.shape = box
	cs.position = Vector3(0, -0.2, 0)
	body.add_child(cs)
	r.add_child(body)
	_save(r, "res://scenes/landmarks/stone_bridge.tscn")


# ---------------------------------------------------------------- terrain, water, village, main

func _terrain_scene() -> void:
	var r := StaticBody3D.new()
	r.name = "Terrain"
	r.set_script(load("res://scripts/terrain.gd"))
	_save(r, "res://scenes/terrain/terrain.tscn")


func _water_scene() -> void:
	var r := MeshInstance3D.new()
	r.name = "Water"
	var plane := PlaneMesh.new()
	plane.size = Vector2(260, 260)
	plane.subdivide_width = 1
	plane.subdivide_depth = 1
	r.mesh = plane
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/water.gdshader")
	var noise := FastNoiseLite.new()
	noise.frequency = 0.03
	noise.fractal_octaves = 3
	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	tex.as_normal_map = true
	tex.bump_strength = 6.0
	tex.width = 512
	tex.height = 512
	mat.set_shader_parameter("ripples", tex)
	r.material_override = mat
	r.position.y = -1.0
	r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_save(r, "res://scenes/terrain/water.tscn")


func _place(parent: Node3D, scene: String, x: float, z: float, yaw: float, sink := 0.0, scale := 1.0) -> Node3D:
	var n: Node3D = _scene(scene)
	n.position = Vector3(x, Terrain.height_fn(x, z) - sink, z)
	n.rotation_degrees.y = yaw
	if scale != 1.0:
		n.scale = Vector3(scale, scale, scale)
	parent.add_child(n)
	return n


func _scatter(parent: Node3D, name: String, scene: String, count: int, seed_value: int, props := {}) -> void:
	var s := Scatter.new()
	s.name = name
	s.scene_path = scene
	s.count = count
	s.seed_value = seed_value
	for k in props:
		s.set(k, props[k])
	parent.add_child(s)


func _village() -> void:
	var r := Node3D.new()
	r.name = "Village"
	var houses := Node3D.new()
	houses.name = "Buildings"
	r.add_child(houses)
	var i := 0
	for h: Array in VillageLayout.HOUSES:
		var n := _place(houses, "res://scenes/buildings/%s.tscn" % h[0], h[1], h[2], h[3], 0.1)
		n.name = "House%d" % i
		i += 1
	var bridge := _scene("res://scenes/landmarks/stone_bridge.tscn")
	bridge.name = "StoneBridge"
	bridge.position = Vector3(VillageLayout.BRIDGE_X, 0.0, Terrain.river_z(VillageLayout.BRIDGE_X))
	r.add_child(bridge)

	var props := Node3D.new()
	props.name = "Props"
	r.add_child(props)
	var P := "res://scenes/props/%s.tscn"
	var list := [
		["wagon", -5.0, -6.4, 24.0], ["bench", 5.6, -8.0, 4.0], ["bench", -5.8, 3.4, 90.0],
		["barrel", -5.4, -8.2, 0.0], ["barrel", -4.6, -8.7, 40.0], ["barrel", -5.9, -9.0, 10.0],
		["crate", 11.8, -8.4, 12.0], ["crate", 12.7, -8.9, -20.0], ["crate", 11.9, -7.6, 33.0],
		["pile_of_logs", -29.0, -8.0, 4.0], ["wheel_barrow", -8.6, 3.0, 35.0], ["barrel", -9.4, 4.2, 5.0],
		["crate", 8.6, 4.4, 20.0], ["barrel", 9.5, 4.0, 0.0], ["pile_of_logs", 29.5, -7.5, -6.0],
		["barrel", 26.5, -7.8, 15.0], ["crate", 3.6, -4.5, 40.0],
	]
	for e: Array in list:
		_place(props, P % e[0], e[1], e[2], e[3])
	# Lanterns along the lanes and at both ends of the bridge.
	var lamps := Node3D.new()
	lamps.name = "Lanterns"
	r.add_child(lamps)
	for e: Array in [[4.2, -3.2, 0.0], [-4.2, 3.2, 180.0], [14.0, 2.6, 0.0], [-14.0, -2.6, 180.0], [3.4, 14.0, 0.0], [-3.4, 14.0, 180.0],
			[3.4, 34.5, 0.0], [-3.4, 34.5, 180.0], [-27.0, 2.6, 0.0], [27.0, -2.6, 180.0]]:
		_place(lamps, P % "street_lamp", e[0], e[1], e[2])
	# Fences along the bank either side of the bridge approach.
	var fences := Node3D.new()
	fences.name = "Fences"
	r.add_child(fences)
	for side in [-1, 1]:
		for k in 5:
			var x: float = side * (5.0 + k * 2.0)
			_place(fences, MV % "Prop_WoodenFence_Single", x, 16.3, 0.0, 0.0, 1.0)

	var nature := Node3D.new()
	nature.name = "Nature"
	r.add_child(nature)
	var N := "res://assets/nature/%s.gltf"
	_scatter(nature, "GrassTall", N % "Grass_Common_Tall", 1700, 11, {radius_max = 78.0, max_slope = 0.35, river_clear = 6.0, building_clear = 0.5, scale_range = Vector2(0.45, 0.95)})
	_scatter(nature, "GrassShort", N % "Grass_Common_Short", 1800, 12, {radius_max = 70.0, max_slope = 0.4, river_clear = 5.0, building_clear = 0.3, scale_range = Vector2(0.6, 1.1)})
	_scatter(nature, "Fern", N % "Fern_1", 80, 13, {radius_max = 90.0, river_clear = 7.0})
	_scatter(nature, "FlowersA", N % "Flower_3_Group", 110, 14, {radius_max = 70.0, max_slope = 0.3, river_clear = 5.0, scale_range = Vector2(0.35, 0.65)})
	_scatter(nature, "FlowersB", N % "Flower_4_Group", 110, 15, {radius_max = 70.0, max_slope = 0.3, river_clear = 5.0, scale_range = Vector2(0.35, 0.65)})
	_scatter(nature, "Bushes", N % "Bush_Common", 70, 16, {scale_range = Vector2(0.6, 1.0), radius_max = 85.0, building_clear = 2.5, river_clear = 8.0})
	_scatter(nature, "BushesFlowering", N % "Bush_Common_Flowers", 24, 17, {scale_range = Vector2(0.5, 0.85), radius_max = 70.0, building_clear = 2.5, river_clear = 8.0})
	_scatter(nature, "Rocks1", N % "Rock_Medium_1", 12, 18, {radius_max = 100.0, max_slope = 0.9, river_clear = 4.0, scale_range = Vector2(0.45, 1.3), sink = 0.15})
	_scatter(nature, "Rocks2", N % "Rock_Medium_2", 12, 19, {radius_max = 100.0, max_slope = 0.9, river_clear = 4.0, scale_range = Vector2(0.45, 1.3), sink = 0.15})
	_scatter(nature, "Rocks3", N % "Rock_Medium_3", 12, 20, {radius_max = 100.0, max_slope = 0.9, river_clear = 4.0, scale_range = Vector2(0.45, 1.3), sink = 0.15})
	_scatter(nature, "OaksA", N % "CommonTree_1", 26, 21, {radius_min = 30.0, radius_max = 125.0, building_clear = 7.0, river_clear = 10.0, scale_range = Vector2(0.9, 1.5), sink = 0.1, keep_vistas_clear = true})
	_scatter(nature, "OaksB", N % "CommonTree_2", 26, 22, {radius_min = 30.0, radius_max = 125.0, building_clear = 7.0, river_clear = 10.0, scale_range = Vector2(0.9, 1.5), sink = 0.1, keep_vistas_clear = true})
	_scatter(nature, "OaksC", N % "CommonTree_3", 26, 23, {radius_min = 34.0, radius_max = 125.0, building_clear = 7.0, river_clear = 10.0, scale_range = Vector2(0.9, 1.5), sink = 0.1, keep_vistas_clear = true})
	_scatter(nature, "PinesA", N % "Pine_1", 40, 24, {radius_min = 50.0, radius_max = 125.0, min_height = 4.0, building_clear = 7.0, scale_range = Vector2(1.0, 1.7), sink = 0.2, keep_vistas_clear = true})
	_scatter(nature, "PinesB", N % "Pine_2", 40, 25, {radius_min = 50.0, radius_max = 125.0, min_height = 4.0, building_clear = 7.0, scale_range = Vector2(1.0, 1.7), sink = 0.2, keep_vistas_clear = true})
	_save(r, "res://scenes/village/village.tscn")


func _main_scene() -> void:
	var r := Node3D.new()
	r.name = "Main"
	r.set_script(load("res://scripts/main.gd"))

	var sky_mat := PanoramaSkyMaterial.new()
	sky_mat.panorama = load("res://assets/sky/evening_road_01_puresky_2k.hdr")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.sky_rotation = Vector3(0, deg_to_rad(40.0), 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.86, 0.74, 0.62)
	env.fog_density = 0.0035
	env.fog_sun_scatter = 0.15
	env.fog_aerial_perspective = 0.25
	env.glow_enabled = false
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	r.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color(1.0, 0.82, 0.6)
	sun.light_energy = 1.5
	sun.rotation_degrees = Vector3(-22.0, -35.0, 0.0)
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_max_distance = 110.0
	r.add_child(sun)

	var terrain := _scene("res://scenes/terrain/terrain.tscn")
	terrain.name = "Terrain"
	r.add_child(terrain)
	var water := _scene("res://scenes/terrain/water.tscn")
	r.add_child(water)
	var village := _scene("res://scenes/village/village.tscn")
	r.add_child(village)
	_save(r, "res://main.tscn")


func _run() -> void:
	_cottage("Cottage_A", 3, 4, {roof = "Roof_RoundTiles_6x8", gable = "Roof_Front_Brick6", chimney_z = 1.0})
	_cottage("Cottage_B", 4, 5, {roof = "Roof_RoundTiles_8x10", gable = "Roof_Front_Brick8", chimney_z = 1.0})
	_prop("Barrel", "Barrel", 0.95)
	_prop("Crate", "Crate", 0.8)
	_prop("Bench", "Bench", 0.85)
	_prop("Wagon", "Wagon", 1.3)
	_prop("WheelBarrow", "WheelBarrow", 0.7)
	_prop("PileOfLogs", "PileOfLogs", 0.8)
	_lamp("StreetLamp", "StreetLamp_Hanging")
	_skin("Warrior", "", 1.8)
	_skin("Rogue", "", 1.8)
	_skin("Monk", "", 1.8)
	_bridge()
	_terrain_scene()
	_water_scene()
	_village()
	_main_scene()
	quit()
