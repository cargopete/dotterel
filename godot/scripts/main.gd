extends Node3D

const SAVE_PATH := "user://camp.ron"
const DANGER := 1.0
const PICKUP_COUNT := 14
const INTERACT_RANGE := 2.0
const ROAMER_HOME := Vector3(20, 0, -25)
const TALK_RANGE := 2.2
const QUESTS := ["res://data/quests/cold_hearth.json", "res://data/quests/reeves_tally.json"]
const TALLY := "reeves_tally"
const CAMP_TEXT := "res://data/camp.json"
## South of the river by this much counts as having reached the far bank.
const FAR_BANK_MARGIN := 8.0
## [dialogue file, model, meshes to hide, day spot, evening spot]; a spot is (x, z, yaw in degrees)
## and yaw 0 faces south (+z). They walk straight between the two, so keep that line clear.
const VILLAGERS := [
	["reeve", "Mage", ["Mage_Hat"], Vector3(3.2, -7.0, -65.0), Vector3(6.5, -7.4, 0.0)],
	["innkeeper", "Barbarian", ["Barbarian_Hat"], Vector3(10.2, 1.2, -90.0), Vector3(8.0, 2.6, -90.0)],
	["wenna", "Rogue", [], Vector3(-3.6, 10.8, 150.0), Vector3(-6.5, 9.8, 90.0)],
]
## What lies about near Hollin Bridge, as [item, x, z]. Their pickup ids follow the firewood's, so
## only ever append.
const BRIDGE_PICKUPS := [
	["herbs", -4.5, 14.0],
	["herbs", -5.4, 15.4],
	["firewood", 4.5, 14.2],
	["water skin", 3.6, 16.0],
	["berries", -3.8, 32.5],
	["ration", 4.2, 33.0],
	["raw meat", -5.0, 3.0],
	["raw meat", -7.5, 3.0],
	["berries", -5.0, 5.5],
	["berries", -7.5, 5.5],
	["bread", -5.0, 8.0],
]

var sim: SimWorld
var terrain: Terrain
var player: Player
var dummy: Dummy
var hud: Hud
var rest_menu: RestMenu
var inventory_panel: InventoryPanel
var cook_menu: CookMenu
var dialogue_panel: DialoguePanel
var journal_panel: JournalPanel
var router: InputRouter
var villagers: Array[Villager] = []
var camp: BanditCamp
var _camp_text: Dictionary
var sound: Soundscape
var split_screen: SplitScreen
var bandits: Array[Bandit] = []
var pickups: Array[Node3D] = []

var _fire_nodes: Array[Node3D] = []
var _pack_node: Node3D
var _bedroll_node: Node3D
## Bag id to the sack drawn for it.
var _bag_nodes := {}
var _spawn_point := Vector3(0, 0.5, 0)
var _defeat_handled := false
var _on_far_bank := false
var day_night: DayNight

## Set to an hour (0-24) to light the world for that time instead of the sim clock, for vistas.
var lighting_hour_override := -1.0
## Tests point this elsewhere, so they never write over the player's own save.
var save_path := SAVE_PATH


func _ready() -> void:
	sim = SimWorld.new()
	sim.name = "SimWorld"
	add_child(sim)
	day_night = DayNight.new()
	day_night.env = ($WorldEnvironment as WorldEnvironment).environment
	day_night.sun = $Sun
	day_night.lanterns = $Village/Lanterns
	add_child(day_night)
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
	split_screen = SplitScreen.new()
	split_screen.sound = sound
	add_child(split_screen)
	split_screen.follow(player)
	if "--split-debug" in OS.get_cmdline_user_args():
		split_screen.toggle_debug.call_deferred()

	dummy = Dummy.new()
	dummy.sim = sim
	dummy.actor_id = sim.spawn("dummy")
	add_child(dummy)
	dummy.global_position = Vector3(0, 0, -1.9)

	_place_pickups()
	_pack_node = _pack_mesh()
	add_child(_pack_node)
	_bedroll_node = _bed_mesh(Color(0.42, 0.2, 0.16), 0.1)
	_bedroll_node.hide()
	add_child(_bedroll_node)
	_place_inn_bed()
	for quest: String in QUESTS:
		sim.load_quests(FileAccess.get_file_as_string(quest))
	_place_villagers()
	camp = BanditCamp.make(terrain, ROAMER_HOME)
	add_child(camp)
	_camp_text = JSON.parse_string(FileAccess.get_file_as_string(CAMP_TEXT))
	spawn_bandit(_on_ground(ROAMER_HOME), false)

	hud = Hud.new()
	hud.sim = sim
	hud.player = player
	hud.bandits = func(): return bandits
	add_child(hud)

	rest_menu = RestMenu.new()
	rest_menu.sim = sim
	rest_menu.input = player.input
	rest_menu.danger = DANGER
	rest_menu.rested.connect(_on_rested)
	rest_menu.closed.connect(_on_menu_closed)
	rest_menu.roll_up_requested.connect(_on_roll_up)
	add_child(rest_menu)

	inventory_panel = InventoryPanel.new()
	inventory_panel.sim = sim
	inventory_panel.input = player.input
	inventory_panel.can_open = func(): return player.controls_enabled
	inventory_panel.opened.connect(_take_controls)
	inventory_panel.closed.connect(_on_menu_closed)
	inventory_panel.used.connect(_flash_eaten)
	inventory_panel.thrown.connect(func(item): hud.flash("You drop the %s." % item))
	inventory_panel.pack_drop_requested.connect(_on_panel_pack_drop)
	inventory_panel.bedroll_requested.connect(_on_bedroll_used)
	add_child(inventory_panel)

	cook_menu = CookMenu.new()
	cook_menu.sim = sim
	cook_menu.input = player.input
	cook_menu.cooked.connect(_on_cooked)
	cook_menu.closed.connect(_on_menu_closed)
	add_child(cook_menu)

	dialogue_panel = DialoguePanel.new()
	dialogue_panel.sim = sim
	dialogue_panel.input = player.input
	dialogue_panel.closed.connect(_on_menu_closed)
	dialogue_panel.closed.connect(func(): hud.hush(false))
	add_child(dialogue_panel)
	player.hurt.connect(func(_result): dialogue_panel.close())

	journal_panel = JournalPanel.new()
	journal_panel.sim = sim
	journal_panel.input = player.input
	journal_panel.can_open = func(): return player.controls_enabled
	journal_panel.opened.connect(_take_controls)
	journal_panel.opened.connect(func(): hud.hush(true))
	journal_panel.closed.connect(_on_menu_closed)
	journal_panel.closed.connect(func(): hud.hush(false))
	add_child(journal_panel)
	player.hurt.connect(func(_result): journal_panel.close())

	# Last, so that it sees each event before anything that acts on it.
	router = InputRouter.new()
	add_child(router)
	router.add_source(player.input)
	hud.router = router


func _process(_delta: float) -> void:
	day_night.show_hour(sim.hour_of_day() if lighting_hour_override < 0.0 else lighting_hour_override)
	camp.set_opened(sim.quest_stage(TALLY) in ["found", "returned", "kept"])
	for v in villagers:
		v.keep_hours(_evening())


func _physics_process(_delta: float) -> void:
	sim.set_position(player.actor_id, player.global_position)
	bandits = bandits.filter(func(b): return is_instance_valid(b))
	for b in bandits:
		sim.set_position(b.actor_id, b.global_position)
	_sync_world()
	_report_far_bank()
	_report_camp()
	_report_empty_road()
	if sim.is_alive(player.actor_id):
		_defeat_handled = false
	elif not _defeat_handled:
		_on_defeated()


func _unhandled_input(event: InputEvent) -> void:
	var input := player.input
	if not player.controls_enabled or not input.accepts(event):
		return
	if input.event_pressed(event, "save"):
		hud.flash("Saved." if save_game() else "Save failed.")
	elif input.event_pressed(event, "load"):
		if load_game():
			hud.flash("Loaded.")
		elif FileAccess.file_exists(save_path):
			hud.flash("The save cannot be read. Saving keeps a copy of it and of any backup, camp.ron.bak.")
		else:
			hud.flash("No save to load.")
	elif input.event_pressed(event, "interact"):
		interact()
	elif input.event_pressed(event, "eat"):
		eat(sim.best_food(), "Nothing fit to eat within reach.")
	elif input.event_pressed(event, "drink"):
		drink()
	elif input.event_pressed(event, "build_fire"):
		hud.flash("You build a fire." if sim.build_fire() else "A fire takes two firewood, within reach.")
	elif input.event_pressed(event, "drop_pack"):
		if not drop_pack() and not take_pack():
			hud.flash("Your pack is out of reach.")
	elif input.event_pressed(event, "mute"):
		hud.flash("Sound off." if sound.toggle_mute() else "Sound on.")
	elif input.event_pressed(event, "rest"):
		open_rest()
	elif input.event_pressed(event, "system"):
		hud.flash("Hold Options: Square saves, Triangle loads, Circle mutes, Cross shows help.")


## Eats or drinks one of `item`; "" means there is nothing suitable.
func eat(item: String, otherwise: String) -> void:
	var result := sim.eat(item) if item != "" else ""
	if result == "":
		hud.flash(otherwise)
	else:
		_flash_eaten(item, result)


## Water first, then the water skin.
func drink() -> void:
	for item: String in ["water", "water skin"]:
		var result := sim.eat(item)
		if result != "":
			_flash_eaten(item, result)
			return
	hud.flash("Nothing to drink within reach.")


func _flash_eaten(item: String, result: String) -> void:
	var verb := "drink" if item.begins_with("water") else "use" if item == "herbs" else "eat"
	var text := "You %s the %s." % [verb, item]
	if result.begins_with("stale"):
		text += " It has gone stale."
	elif result.begins_with("spoiled"):
		text += " It had spoiled."
	if result.ends_with("+sick"):
		text += " You feel sick."
	hud.flash(text)


func open_cooking() -> void:
	_take_controls()
	cook_menu.open()


func _on_cooked(item: String) -> void:
	sound.cue("pickup", player.global_position)
	hud.flash("You cook %s." % item)


func drop_pack() -> bool:
	if not sim.drop_pack():
		return false
	sound.cue("pack", player.global_position)
	hud.flash("You drop the pack.")
	return true


func take_pack() -> bool:
	if not sim.pick_up_pack():
		return false
	sound.cue("pack", player.global_position)
	hud.flash("You shoulder the pack.")
	return true


func _on_panel_pack_drop() -> void:
	drop_pack()
	_sync_world()
	inventory_panel.refresh()


## The pack first, then a bag, then whatever else lies within reach, then a villager, the bed or
## the fire, whichever is closest.
func interact() -> void:
	if take_pack():
		return
	for id: int in sim.bag_ids():
		if sim.bag_position(id).distance_to(player.global_position) > INTERACT_RANGE:
			continue
		var taken := sim.loot(id)
		if taken.is_empty():
			hud.flash("No room for any of it.")
		else:
			sound.cue("pickup", player.global_position)
			hud.flash("You take %s." % ", ".join(taken))
		return
	for i in pickups.size():
		var node := pickups[i]
		if not node.visible or node.global_position.distance_to(player.global_position) > INTERACT_RANGE:
			continue
		var item: String = node.get_meta("item")
		if sim.pick_up(i, item):
			node.hide()
			sound.cue("pickup", node.global_position)
			hud.flash("You pick up %s." % item)
		else:
			hud.flash("No room for it.")
		return
	if sim.quest_stage(TALLY) == "camp" and _flat_distance(camp.chest.global_position) <= INTERACT_RANGE:
		search_chest()
		return
	var bed := _bed_distance()
	var fire := _fire_distance() if sim.near_fire() else INF
	var villager := _villager_in_reach()
	if villager and _flat_distance(villager.global_position) < minf(bed, fire):
		talk_to(villager)
	elif fire < bed:
		open_cooking()
	elif bed < INF:
		open_rest()


## Across the ground to the bed or bedroll in reach; INF if there is neither.
func _bed_distance() -> float:
	match sim.shelter():
		"bed":
			return _flat_distance(sim.inn_bed())
		"bedroll":
			return _flat_distance(sim.bedroll()[0])
	return INF


func _fire_distance() -> float:
	var best := INF
	for at in sim.fires():
		best = minf(best, _flat_distance(at))
	return best


func _flat_distance(at: Vector3) -> float:
	return Vector2(at.x - player.global_position.x, at.z - player.global_position.z).length()


## The nearest villager close enough to speak to, or null.
func _villager_in_reach() -> Villager:
	var best: Villager = null
	for v in villagers:
		if _flat_distance(v.global_position) > TALK_RANGE:
			continue
		if not best or _flat_distance(v.global_position) < _flat_distance(best.global_position):
			best = v
	return best


func talk_to(villager: Villager) -> void:
	if sim.enemy_near():
		hud.flash("Not with enemies about.")
		return
	_take_controls()
	hud.hush(true)
	sim.report_event("talk", villager.dialogue.id, 1)
	villager.start_talking(player.global_position)
	dialogue_panel.open(villager)


## Reported on crossing over, so already being there when a quest asks for it does not count.
func _report_far_bank() -> void:
	var at := player.global_position
	var there := at.z > Terrain.river_z(at.x) + FAR_BANK_MARGIN
	if there and not _on_far_bank:
		sim.report_event("reach", "far_bank", 1)
	_on_far_bank = there


## Reported for as long as the quest asks, so being there already counts.
func _report_camp() -> void:
	if sim.quest_stage(TALLY) == "search" and sim.is_alive(player.actor_id) \
			and _flat_distance(camp.global_position) <= BanditCamp.RADIUS:
		sim.report_event("reach", "bandit_camp", 1)


## The other way to the book, for someone who would rather not fight, or has already.
func search_chest() -> void:
	sound.cue("pickup", camp.chest.global_position)
	hud.flash(_camp_text["chest_searched"])
	sim.report_event("reach", "bandit_chest", 1)


## A bandit killed before the quest asked for it still leaves the road open. Looks at the bandits
## in the scene, as ambushers removed by a defeat stay alive in the sim.
func _report_empty_road() -> void:
	if sim.quest_stage("cold_hearth") != "road":
		return
	if not bandits.any(func(b): return sim.is_alive(b.actor_id)):
		sim.report_event("kill", "bandit", 1)


func _place_villagers() -> void:
	for entry: Array in VILLAGERS:
		var talk := Dialogue.load_file("res://data/dialogue/%s.json" % entry[0])
		if not talk:
			continue
		var v := Villager.make(talk, "res://assets/characters/%s.glb" % entry[1], entry[2])
		v.terrain = terrain
		v.passer = player
		for spot: Vector3 in [entry[3], entry[4]]:
			v.spots.append(Vector3(spot.x, spot.y, deg_to_rad(spot.z)))
		v.keep_hours(_evening(), true)
		add_child(v)
		villagers.append(v)


## Villagers go to their evening spots while the lamps burn.
func _evening() -> bool:
	return DayNight.lamps_lit(sim.hour_of_day())


func open_rest() -> void:
	if sim.enemy_near():
		hud.flash("You cannot rest with enemies about.")
		return
	_take_controls()
	rest_menu.open()


## `Use` on the bedroll in the inventory: unroll it here and lie down.
func _on_bedroll_used() -> void:
	if sim.bedroll().size() > 0 or not sim.lay_bedroll():
		hud.flash("Your bedroll is already laid out.")
		return
	inventory_panel.close()
	sound.cue("pack", player.global_position)
	hud.flash("You lay out your bedroll.")
	_sync_world()
	open_rest()


func _on_roll_up() -> void:
	if sim.roll_up_bedroll():
		sound.cue("pack", player.global_position)
		hud.flash("You roll up your bedroll.")
		_sync_world()
	else:
		hud.flash("No room for your bedroll.")


## For a menu: the player stands and the mouse is free, while the world carries on.
func _take_controls() -> void:
	player.controls_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_menu_closed() -> void:
	player.controls_enabled = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_rested(sleep: int, guard: int, repair: int) -> void:
	var r := sim.rest(sleep, guard, repair, rest_menu.danger)
	match r[1]:
		1:
			var angle := randf() * TAU
			spawn_bandit(_on_ground(player.global_position + Vector3(cos(angle), 0, sin(angle)) * 7.0), true)
			hud.flash("Ambushed after %d hours." % r[0])
		2:
			hud.flash("You cannot rest with enemies about.")
		3:
			hud.flash("The cold wakes you after %d hours." % r[0])
		_:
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
	b.died.connect(func(): hud.flash("The bandit is down. %s takes what he carried." % Glyphs.label("interact", player.input)))
	add_child(b)
	bandits.append(b)
	sound.follow_bandit(b)
	return b


## Robbed and left: ambushers go, the roamer goes home, you wake by a fire if there is one.
func _on_defeated() -> void:
	if _defeat_handled:
		return
	_defeat_handled = true
	inventory_panel.close()
	dialogue_panel.close()
	journal_panel.close()
	cook_menu.close()
	rest_menu.close()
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


func save_game(path: String = "") -> bool:
	if path.is_empty():
		path = save_path
	sim.set_position(player.actor_id, player.global_position)
	for b in bandits:
		sim.set_position(b.actor_id, b.global_position)
	return sim.save_to(ProjectSettings.globalize_path(path))


func load_game(path: String = "") -> bool:
	if path.is_empty():
		path = save_path
	if not sim.load_from(ProjectSettings.globalize_path(path)):
		return false
	player.recover()
	player.global_position = sim.position(player.actor_id)
	# A save made across the river has already had its crossing.
	_on_far_bank = player.global_position.z > Terrain.river_z(player.global_position.x) + FAR_BANK_MARGIN
	for b in bandits:
		b.queue_free()
	bandits.clear()
	for id in sim.actors_of_kind("bandit"):
		if sim.is_alive(id):
			spawn_bandit(sim.position(id), false, id)
	for i in pickups.size():
		pickups[i].visible = not sim.is_taken(i)
	# A loaded game may reuse a bag id for a bag somewhere else.
	for node: Node3D in _bag_nodes.values():
		node.queue_free()
	_bag_nodes.clear()
	_sync_world()
	for v in villagers:
		v.keep_hours(_evening(), true)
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
	_sync_bags()
	var dropped := sim.dropped_pack()
	_pack_node.visible = dropped.size() > 0
	if _pack_node.visible:
		_pack_node.global_position = dropped[0]
	var bedroll := sim.bedroll()
	_bedroll_node.visible = bedroll.size() > 0
	if _bedroll_node.visible:
		_bedroll_node.global_position = bedroll[0]


func _sync_bags() -> void:
	var ids := sim.bag_ids()
	for id: int in _bag_nodes.keys():
		if not ids.has(id):
			_bag_nodes[id].queue_free()
			_bag_nodes.erase(id)
	for id: int in ids:
		if not _bag_nodes.has(id):
			var node := _bag_mesh()
			add_child(node)
			node.global_position = sim.bag_position(id)
			_bag_nodes[id] = node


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
		node.set_meta("item", "firewood")
		pickups.append(node)
	for entry: Array in BRIDGE_PICKUPS:
		var node := _item_mesh(entry[0])
		add_child(node)
		node.global_position = Vector3(entry[1], terrain.height_at(entry[1], entry[2]) + 0.12, entry[2])
		node.set_meta("item", entry[0])
		pickups.append(node)


func _item_mesh(item: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	match item:
		"raw meat", "bread":
			var m := BoxMesh.new()
			m.size = Vector3(0.34, 0.16, 0.22)
			node.mesh = m
			mat.albedo_color = Color(0.7, 0.22, 0.2) if item == "raw meat" else Color(0.82, 0.6, 0.28)
		"herbs":
			var m := CylinderMesh.new()
			m.top_radius = 0.28
			m.bottom_radius = 0.04
			m.height = 0.7
			node.mesh = m
			mat.albedo_color = Color(0.3, 0.55, 0.22)
		"firewood":
			var m := CylinderMesh.new()
			m.top_radius = 0.1
			m.bottom_radius = 0.12
			m.height = 0.9
			node.mesh = m
			node.rotation.z = PI / 2
			mat.albedo_color = Color(0.36, 0.25, 0.16)
		"ration":
			var m := BoxMesh.new()
			m.size = Vector3(0.3, 0.18, 0.22)
			node.mesh = m
			mat.albedo_color = Color(0.72, 0.62, 0.42)
		_:
			var m := SphereMesh.new()
			m.radius = 0.17
			m.height = 0.3
			node.mesh = m
			mat.albedo_color = Color(0.55, 0.12, 0.2) if item == "berries" else Color(0.42, 0.27, 0.14)
	# A faint glow, so a small thing can be found in long grass.
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = 0.5
	node.material_override = mat
	return node


func _bag_mesh() -> Node3D:
	var sack := MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = 0.28
	m.height = 0.4
	sack.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.35, 0.22)
	sack.material_override = mat
	sack.position.y = 0.2
	var root := Node3D.new()
	root.add_child(sack)
	return root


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


## The inn's bed stands outside under its sign, on the south side of the square. No collider, so
## nobody gets stuck on it.
func _place_inn_bed() -> void:
	var at := sim.inn_bed()
	var bed := _bed_mesh(Color(0.6, 0.16, 0.14), 0.45)
	add_child(bed)
	bed.global_position = Vector3(at.x, terrain.height_at(at.x, at.z), at.z)
	bed.rotation.y = PI / 2
	var sign_text := Label3D.new()
	sign_text.text = "Inn bed"
	sign_text.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign_text.pixel_size = 0.006
	sign_text.outline_size = 8
	sign_text.position.y = 1.5
	bed.add_child(sign_text)


## A mattress or bedroll `height` thick with a pillow at one end.
func _bed_mesh(blanket: Color, height: float) -> Node3D:
	var root := Node3D.new()
	for part: Array in [
		[Vector3(0.8, height, 1.9), Vector3(0, height / 2, 0), blanket],
		[Vector3(0.6, 0.12, 0.35), Vector3(0, height + 0.05, -0.7), Color(0.85, 0.82, 0.72)],
	]:
		var node := MeshInstance3D.new()
		var m := BoxMesh.new()
		m.size = part[0]
		node.mesh = m
		var mat := StandardMaterial3D.new()
		mat.albedo_color = part[2]
		node.material_override = mat
		node.position = part[1]
		root.add_child(node)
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
