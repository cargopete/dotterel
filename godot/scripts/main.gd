extends Node3D

const SAVE_PATH := "user://camp.ron"
const DANGER := 1.0
const PICKUP_COUNT := 14
const INTERACT_RANGE := 2.0
const CAMP_ENEMY_RANGE := 20.0
const ROAMER_HOME := Vector3(20, 0, -25)

var sim: SimWorld
var terrain: Terrain
var player: Player
var dummy: Dummy
var hud: Hud
var rest_menu: RestMenu
var sound: Soundscape
var bandits: Array[Bandit] = []
var pickups: Array[Node3D] = []

var _fire_nodes: Array[Node3D] = []
var _pack_node: Node3D
var _spawn_point := Vector3(0, 0.5, 0)
var _defeat_handled := false
var _sun: DirectionalLight3D
var _sky_mat: PanoramaSkyMaterial
var _env: Environment

## Set to an hour (0-24) to light the world for that time instead of the sim clock, for vistas.
var lighting_hour_override := -1.0


func _ready() -> void:
	_bind_inputs()
	sim = SimWorld.new()
	sim.name = "SimWorld"
	add_child(sim)
	_env = ($WorldEnvironment as WorldEnvironment).environment
	_sky_mat = _env.sky.sky_material
	_sun = $Sun
	terrain = $Terrain

	sound = Soundscape.new()
	sound.sim = sim
	add_child(sound)

	player = Player.new()
	player.sim = sim
	player.actor_id = sim.spawn("player")
	add_child(player)
	player.global_position = _spawn_point
	player.defeated.connect(_on_defeated)
	sound.follow_player(player)

	dummy = Dummy.new()
	dummy.sim = sim
	dummy.actor_id = sim.spawn("dummy")
	add_child(dummy)
	dummy.global_position = Vector3(0, 0, -1.9)

	_place_pickups()
	_pack_node = _pack_mesh()
	add_child(_pack_node)
	spawn_bandit(_on_ground(ROAMER_HOME), false)

	hud = Hud.new()
	hud.sim = sim
	hud.player = player
	hud.bandits = func(): return bandits
	add_child(hud)

	rest_menu = RestMenu.new()
	rest_menu.sim = sim
	rest_menu.danger = DANGER
	rest_menu.rested.connect(_on_rested)
	rest_menu.closed.connect(_on_menu_closed)
	add_child(rest_menu)


func _process(_delta: float) -> void:
	# Sun up at 06:00, down at 18:00. Low sun is warm; the light only fades close to the horizon.
	var hour := sim.hour_of_day() if lighting_hour_override < 0.0 else lighting_hour_override
	var angle := (hour - 6.0) / 12.0 * PI
	var daylight := clampf(sin(angle) * 2.5, 0.0, 1.0)
	var warmth := 1.0 - clampf(sin(angle) * 1.8, 0.0, 1.0)
	_sun.rotation = Vector3(-clampf(angle, 0.05, PI - 0.05), -0.6, 0)
	_sun.light_energy = 1.5 * daylight
	_sun.light_color = Color(1.0, 0.95, 0.88).lerp(Color(1.0, 0.72, 0.45), warmth)
	_sky_mat.energy_multiplier = 0.06 + 0.94 * daylight
	_env.ambient_light_energy = 0.12 + 0.88 * daylight
	_env.fog_light_color = Color(0.05, 0.06, 0.09).lerp(Color(0.88, 0.76, 0.64).lerp(Color(0.72, 0.78, 0.82), 1.0 - warmth), daylight)


func _physics_process(_delta: float) -> void:
	sim.set_position(player.actor_id, player.global_position)
	bandits = bandits.filter(func(b): return is_instance_valid(b))
	for b in bandits:
		sim.set_position(b.actor_id, b.global_position)
	_sync_world()
	if sim.is_alive(player.actor_id):
		_defeat_handled = false
	elif not _defeat_handled:
		_on_defeated()


func _unhandled_input(event: InputEvent) -> void:
	if not player.controls_enabled:
		return
	if event.is_action_pressed("save"):
		hud.flash("Saved." if save_game() else "Save failed.")
	elif event.is_action_pressed("load"):
		hud.flash("Loaded." if load_game() else "No save to load.")
	elif event.is_action_pressed("interact"):
		interact()
	elif event.is_action_pressed("eat"):
		hud.flash("You eat a ration." if sim.consume("ration") else "Nothing to eat within reach.")
	elif event.is_action_pressed("drink"):
		hud.flash("You drink." if sim.consume("water") else "Nothing to drink within reach.")
	elif event.is_action_pressed("build_fire"):
		hud.flash("You build a fire." if sim.build_fire() else "A fire takes two firewood, within reach.")
	elif event.is_action_pressed("drop_pack"):
		var dropped := sim.drop_pack()
		if dropped:
			sound.cue("pack", player.global_position)
		hud.flash("You drop the pack." if dropped else "No pack on your back.")
	elif event.is_action_pressed("mute"):
		hud.flash("Sound off." if sound.toggle_mute() else "Sound on.")
	elif event.is_action_pressed("rest"):
		open_rest()


func interact() -> void:
	if sim.pick_up_pack():
		sound.cue("pack", player.global_position)
		hud.flash("You shoulder the pack.")
		return
	for i in pickups.size():
		var node := pickups[i]
		if not node.visible or node.global_position.distance_to(player.global_position) > INTERACT_RANGE:
			continue
		if sim.pick_up(i, "firewood"):
			node.hide()
			sound.cue("pickup", node.global_position)
			hud.flash("Firewood.")
		else:
			hud.flash("No room for it.")
		return


func open_rest() -> void:
	for b in bandits:
		if b.state != Bandit.State.IDLE and b.state != Bandit.State.DEAD \
				and b.global_position.distance_to(player.global_position) < CAMP_ENEMY_RANGE:
			hud.flash("You cannot rest with enemies about.")
			return
	player.controls_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	rest_menu.open()


func _on_menu_closed() -> void:
	player.controls_enabled = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_rested(sleep: int, guard: int, repair: int) -> void:
	var r := sim.rest(sleep, guard, repair, DANGER)
	if r[1] == 1:
		var angle := randf() * TAU
		spawn_bandit(_on_ground(player.global_position + Vector3(cos(angle), 0, sin(angle)) * 7.0), true)
		hud.flash("Ambushed after %d hours." % r[0])
	else:
		hud.flash("You rest %d hours." % r[0])


func spawn_bandit(at: Vector3, ambush: bool, existing_id := 0) -> Bandit:
	var b := Bandit.new()
	b.sim = sim
	b.actor_id = existing_id if existing_id != 0 else sim.spawn("bandit")
	b.target = player
	b.home = at
	b.set_meta("ambush", ambush)
	# Placed before it enters the tree: a body that starts at the origin and then moves shoves
	# or carries off a player standing there.
	b.position = at
	b.died.connect(func(): hud.flash("The bandit is down."))
	add_child(b)
	bandits.append(b)
	sound.follow_bandit(b)
	return b


## Robbed and left: ambushers go, the roamer goes home, you wake by a fire if there is one.
func _on_defeated() -> void:
	if _defeat_handled:
		return
	_defeat_handled = true
	sim.defeat()
	for b in bandits:
		if b.get_meta("ambush", false):
			b.queue_free()
		elif b.state != Bandit.State.DEAD:
			b.reset_to_home()
	var fires := sim.fires()
	var wake := _spawn_point
	if fires.size() > 0:
		wake = fires[0] + Vector3(1.5, 0.5, 0)
	player.recover()
	player.global_position = wake
	sim.set_position(player.actor_id, wake)
	hud.flash("You come to six hours later. Your pouch is empty and your pack lies where you fell.")


func save_game(path: String = SAVE_PATH) -> bool:
	sim.set_position(player.actor_id, player.global_position)
	for b in bandits:
		sim.set_position(b.actor_id, b.global_position)
	return sim.save_to(ProjectSettings.globalize_path(path))


func load_game(path: String = SAVE_PATH) -> bool:
	if not sim.load_from(ProjectSettings.globalize_path(path)):
		return false
	player.recover()
	player.global_position = sim.position(player.actor_id)
	for b in bandits:
		b.queue_free()
	bandits.clear()
	for id in sim.actors_of_kind("bandit"):
		if sim.is_alive(id):
			spawn_bandit(sim.position(id), false, id)
	for i in pickups.size():
		pickups[i].visible = not sim.is_taken(i)
	_sync_world()
	return true


func _sync_world() -> void:
	var fires := sim.fires()
	if fires.size() != _fire_nodes.size():
		for f in _fire_nodes:
			f.queue_free()
		_fire_nodes.clear()
		for at in fires:
			var f := _fire_mesh()
			add_child(f)
			f.global_position = at
			sound.attach_loop("fire", f)
			_fire_nodes.append(f)
	var dropped := sim.dropped_pack()
	_pack_node.visible = dropped.size() > 0
	if _pack_node.visible:
		_pack_node.global_position = dropped[0]


func _on_ground(at: Vector3) -> Vector3:
	return Vector3(at.x, terrain.height_at(at.x, at.z) + 0.2, at.z)


func _place_pickups() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.36, 0.25, 0.16)
	for i in PICKUP_COUNT:
		var angle := rng.randf() * TAU
		var r := rng.randf_range(5.0, 40.0)
		var at := Vector3(cos(angle) * r, 0, sin(angle) * r)
		# Not in the river or inside a house; draw again.
		while terrain.height_at(at.x, at.z) < -0.3 or VillageLayout.footprint_distance(at.x, at.z) < 1.0:
			angle = rng.randf() * TAU
			r = rng.randf_range(5.0, 40.0)
			at = Vector3(cos(angle) * r, 0, sin(angle) * r)
		var node := MeshInstance3D.new()
		var m := CylinderMesh.new()
		m.top_radius = 0.08
		m.bottom_radius = 0.1
		m.height = 0.9
		node.mesh = m
		node.material_override = wood
		node.rotation = Vector3(0, rng.randf() * TAU, PI / 2)
		add_child(node)
		node.global_position = Vector3(at.x, terrain.height_at(at.x, at.z) + 0.1, at.z)
		pickups.append(node)


func _pack_mesh() -> Node3D:
	var node := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = Vector3(0.5, 0.6, 0.35)
	node.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.5, 0.38, 0.2)
	node.material_override = mat
	node.position.y = 0.3
	var root := Node3D.new()
	root.add_child(node)
	root.hide()
	return root


func _fire_mesh() -> Node3D:
	var root := Node3D.new()
	var flame := MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = 0.25
	m.height = 0.6
	flame.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.5, 0.1)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.45, 0.1)
	mat.emission_energy_multiplier = 3.0
	flame.material_override = mat
	flame.position.y = 0.3
	root.add_child(flame)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.6, 0.3)
	light.light_energy = 2.5
	light.omni_range = 8.0
	light.position.y = 0.8
	root.add_child(light)
	return root


func _bind_inputs() -> void:
	var keys := {
		"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D,
		"sprint": KEY_SHIFT, "dodge": KEY_SPACE, "jump": KEY_F, "save": KEY_F5, "load": KEY_F9,
		"interact": KEY_E, "eat": KEY_1, "drink": KEY_2, "build_fire": KEY_C,
		"drop_pack": KEY_G, "rest": KEY_R, "toggle_help": KEY_F1, "mute": KEY_M,
	}
	for action: String in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var ev := InputEventKey.new()
		ev.physical_keycode = keys[action]
		InputMap.action_add_event(action, ev)
	if not InputMap.has_action("guard"):
		InputMap.add_action("guard")
		var right := InputEventMouseButton.new()
		right.button_index = MOUSE_BUTTON_RIGHT
		InputMap.action_add_event("guard", right)
	if not InputMap.has_action("attack"):
		InputMap.add_action("attack")
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("attack", click)
