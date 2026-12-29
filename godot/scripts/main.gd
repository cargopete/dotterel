extends Node3D

const SAVE_PATH := "user://camp.ron"
const DANGER := 1.0
const PICKUP_COUNT := 14
const INTERACT_RANGE := 2.0
## Pickups this close to the player wear their names.
const TAG_RANGE := 7.0
## Where the bandit stands watch: the gap east of the fourth house, where the main lane can see him.
const ROAMER_HOME := Vector3(29, 0, -17)
const AMBUSH_RANGE := 7.0
## Where he sleeps, out of sight of the lane.
const CAMP_AT := Vector3(20, 0, -25)
## A loaded spot needs this much open ground on some side, or the player counts as shut in.
const WAY_OUT := 1.0
## How far a shut-in player may be moved, looking outwards in steps of this much.
const UNSTICK_RANGE := 4.0
const UNSTICK_STEP := 0.25
## The new spot's ground is within this of the saved height: lower than anything to stand on top of.
const UNSTICK_RISE := 0.4
## Only if nothing is at about the saved height: far enough down from the top of a parapet to the
## deck, and short of the river bed.
const UNSTICK_DROP := 1.2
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
## A key that throws away unsaved progress acts on a second press this soon after the first.
const CONFIRM_MS := 5000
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
## P1.
var player: Player
## Everyone in play, P1 first.
var players: Array[Player] = []
var coop: Coop
var dummy: Dummy
var hud: Hud
var rest_menu: RestMenu
var rest_ask: RestAsk
var inventory_panel: InventoryPanel
var cook_menu: CookMenu
var dialogue_panel: DialoguePanel
var journal_panel: JournalPanel
var map_panel: MapPanel
var pause_menu: PauseMenu
var router: InputRouter
var villagers: Array[Villager] = []
var camp: BanditCamp
var _camp_text: Dictionary
var sound: Soundscape
var split_screen: SplitScreen
var couch: Couch
## What followed `--` on the command line. A test gives its own.
var launch_args := OS.get_cmdline_user_args()
var bandits: Array[Bandit] = []
var pickups: Array[Node3D] = []

var _fire_nodes: Array[Node3D] = []
## Where those are, to notice a load or a new fire that leaves the count as it was.
var _fire_at := PackedVector3Array()
var _pack_node: Node3D
var _bedroll_node: Node3D
## Bag id to the pouch drawn for it.
var _bag_nodes := {}
var _spawn_point := Vector3(0, 0.5, 0)
var _defeat_handled := false
var day_night: DayNight
## How long you watch yourself fall before waking; 0 wakes at once, and the death clip is not seen.
const DEFEAT_S := 1.5
var _fallen_t := 0.0

## Set to an hour (0-24) to light the world for that time instead of the sim clock, for vistas.
var lighting_hour_override := -1.0
## Tests point this elsewhere, so they never write over the player's own save.
var save_path := SAVE_PATH
## What the quit key does once confirmed. A test swaps it out.
var quit_game := func(): get_tree().quit()

var _asked := ""
var _asked_ms := 0


func _ready() -> void:
	sim = SimWorld.new()
	sim.name = "SimWorld"
	add_child(sim)
	# Godot seeds its own generator afresh at every launch.
	sim.seed_rng(randi())
	day_night = DayNight.new()
	day_night.env = ($WorldEnvironment as WorldEnvironment).environment
	day_night.sun = $Sun
	day_night.lanterns = $Village/Lanterns
	add_child(day_night)
	if Scatter.old_look("shadows"):
		day_night.sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		day_night.sun.directional_shadow_max_distance = 110.0
	terrain = $Terrain

	sound = Soundscape.new()
	sound.sim = sim
	add_child(sound)

	couch = Couch.new()
	couch.main = self
	couch.read(launch_args)

	player = Player.new()
	player.sim = sim
	player.actor_id = sim.spawn("player")
	add_child(player)
	if couch.on:
		# PlayStation names before anything has been touched.
		player.input.last_used = PlayerInput.JOYPAD
	player.global_position = _spawn_point
	player.hurt.connect(_on_player_hurt)
	players.append(player)
	sound.follow_player(player)
	split_screen = SplitScreen.new()
	split_screen.sound = sound
	add_child(split_screen)
	split_screen.follow(player)
	if "--split-debug" in launch_args:
		split_screen.toggle_debug.call_deferred()

	dummy = Dummy.new()
	dummy.sim = sim
	dummy.actor_id = sim.spawn("dummy")
	add_child(dummy)
	dummy.global_position = Vector3(0, 0, -1.9)

	coop = Coop.new()
	coop.name = "Coop"
	coop.main = self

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
	camp = BanditCamp.make(terrain, CAMP_AT)
	add_child(camp)
	_camp_text = JSON.parse_string(FileAccess.get_file_as_string(CAMP_TEXT))
	spawn_bandit(_on_ground(ROAMER_HOME), false)

	# Before the panels, so that an open one hears P2 first.
	add_child(coop)

	hud = Hud.new()
	hud.sim = sim
	hud.player = player
	hud.bandits = func(): return bandits
	hud.prompt = prompt
	hud.screen = split_screen
	hud.partner = other_player.bind(player)
	if couch.on:
		hud.join_hint = couch.join_hint
	add_child(hud)
	add_child(couch)
	setup_hud_map(hud, player)

	rest_menu = make_rest(player, hud)
	add_child(rest_menu)
	rest_ask = make_rest_ask(player, hud)
	add_child(rest_ask)

	inventory_panel = make_inventory(player, hud)
	inventory_panel.bedroll_requested.connect(_on_bedroll_used.bind(player))
	add_child(inventory_panel)

	cook_menu = make_cook(player, hud)
	add_child(cook_menu)

	dialogue_panel = make_dialogue(player)
	add_child(dialogue_panel)
	player.hurt.connect(func(_result): close_talk(player))

	journal_panel = make_journal(player, hud)
	add_child(journal_panel)

	map_panel = make_map(player, hud)
	add_child(map_panel)

	# Ahead of the panels in hearing a press, and behind the router.
	pause_menu = PauseMenu.new()
	pause_menu.main = self
	add_child(pause_menu)

	# Last, so that it sees each event before anything that acts on it.
	router = InputRouter.new()
	add_child(router)
	router.add_source(player.input)
	hud.router = router
	router.join_requested.connect(coop.join)
	router.spare_pressed.connect(coop.on_spare_pressed)


## A backpack panel for `who`, who reads about it on `own`. The caller adds it to the tree.
func make_inventory(who: Player, own: Hud) -> InventoryPanel:
	var panel := InventoryPanel.new()
	panel.sim = sim
	panel.player = who
	panel.input = who.input
	panel.screen = split_screen
	panel.set_down = _set_down.bind(who)
	panel.can_open = func(): return who.controls_enabled and sim.is_alive(who.actor_id)
	own.menus.append(panel)
	panel.opened.connect(_take_controls.bind(who))
	panel.closed.connect(_on_menu_closed.bind(who))
	# On a half side by side the backpack reaches the minimap's corner.
	panel.opened.connect(func(): own.map.visible = false)
	panel.closed.connect(func(): own.map.visible = true)
	panel.used.connect(_flash_eaten.bind(who))
	panel.thrown.connect(func(item): own.flash("You drop the %s." % item))
	panel.pack_drop_requested.connect(_on_panel_pack_drop.bind(who, panel))
	panel.partner = _partner_of.bind(who)
	panel.give_requested.connect(_on_give.bind(who, panel))
	return panel


func make_journal(who: Player, own: Hud) -> JournalPanel:
	var panel := JournalPanel.new()
	panel.sim = sim
	panel.input = who.input
	panel.screen = split_screen
	panel.can_open = func(): return who.controls_enabled and sim.is_alive(who.actor_id)
	panel.opened.connect(_take_controls.bind(who))
	panel.opened.connect(func(): own.hush(true))
	panel.opened.connect(func(): own.map.visible = false)
	panel.closed.connect(_on_menu_closed.bind(who))
	panel.closed.connect(func(): own.hush(false))
	panel.closed.connect(func(): own.map.visible = true)
	who.hurt.connect(func(_result): panel.close())
	own.menus.append(panel)
	return panel


func make_map(who: Player, own: Hud) -> MapPanel:
	var panel := MapPanel.new()
	panel.sim = sim
	panel.input = who.input
	panel.screen = split_screen
	panel.can_open = func(): return who.controls_enabled and sim.is_alive(who.actor_id)
	panel.players = func(): return players
	panel.model_provider = _map_model
	panel.marker_provider = func(): return quest_markers(who)
	panel.clear_of = own.keep_clear
	panel.opened.connect(_take_controls.bind(who))
	panel.opened.connect(func(): own.hush(true))
	panel.opened.connect(func(): own.map.visible = false)
	panel.closed.connect(_on_menu_closed.bind(who))
	panel.closed.connect(func(): own.hush(false))
	panel.closed.connect(func(): own.map.visible = true)
	who.hurt.connect(func(_result): panel.close())
	own.menus.append(panel)
	return panel


## Hands a HUD its minimap model and tracked quest markers.
func setup_hud_map(own: Hud, who: Player) -> void:
	own.map_model = _map_model()
	own.markers = func(): return quest_markers(who)


## The live places the maps draw: house footprints from the village scene, the bridge from its
## mesh bounds, the camp and chest, the inn bed and the square. Stage 4 (#36) landmarks can be
## appended to extra_landmarks.
func _map_model() -> Dictionary:
	var buildings := []
	var houses := get_node_or_null("Village/Buildings")
	if houses:
		for node: Node3D in houses.get_children():
			var stem := node.scene_file_path.get_file().get_basename()
			var half: Vector2 = VillageLayout.HALF.get(stem, Vector2(3.6, 4.6))
			buildings.append({
				"x": node.global_position.x,
				"z": node.global_position.z,
				"yaw": rad_to_deg(node.rotation.y),
				"hx": half.x,
				"hz": half.y,
			})
	if buildings.is_empty():
		for h: Array in VillageLayout.HOUSES:
			var half: Vector2 = VillageLayout.HALF[h[0]]
			buildings.append({"x": h[1], "z": h[2], "yaw": h[3], "hx": half.x, "hz": half.y})
	var out := {
		"buildings": buildings,
		"bridge": _bridge_rect(),
		"camp": Vector2(camp.global_position.x, camp.global_position.z) if camp else Vector2(20.0, -25.0),
		"square": Vector2.ZERO,
	}
	if camp and camp.chest:
		out["chest"] = Vector2(camp.chest.global_position.x, camp.chest.global_position.z)
	var bed := sim.inn_bed()
	out["inn"] = Vector2(bed.x, bed.z)
	return out


## The stone bridge's footprint in world (x, z), read from the meshes in the village scene.
func _bridge_rect() -> Rect2:
	var bridge := get_node_or_null("Village/StoneBridge") as Node3D
	if bridge == null:
		return Rect2(-2.6, 16.7, 5.2, 14.6)
	var seen := false
	var lo := Vector2(1.0e9, 1.0e9)
	var hi := Vector2(-1.0e9, -1.0e9)
	for node: Node in bridge.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var box: AABB = mi.global_transform * mi.mesh.get_aabb()
		for corner in 8:
			var p: Vector3 = box.get_endpoint(corner)
			lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.z))
			hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.z))
			seen = true
	if not seen:
		return Rect2(-2.6, 16.7, 5.2, 14.6)
	return Rect2(lo, hi - lo)


## Where the tracked quest's current objectives point on the map. Objectives with no place in the
## world (flags) are left off.
func quest_markers(who: Player) -> Array:
	var out := []
	var tracked := sim.tracked_quest()
	if tracked == "":
		return out
	for o: Dictionary in sim.active_objectives():
		if o["quest"] != tracked or o["fails"] or o["have"] >= o["need"]:
			continue
		var at: Variant = _objective_at(o["type"], o["target"], who)
		if at == null:
			continue
		out.append({"at": Vector2(at.x, at.z), "label": o["text"], "kind": o["type"]})
	return out


func _objective_at(kind: String, target: String, who: Player) -> Variant:
	match kind:
		"talk":
			for v: Villager in villagers:
				if is_instance_valid(v) and v.dialogue.id == target:
					return v.global_position
			for entry: Array in VILLAGERS:
				if entry[0] == target:
					return Vector3(entry[3].x, 0.0, entry[3].y)
		"reach":
			match target:
				"far_bank":
					return Vector3(0.0, 0.0, Terrain.river_z(0.0) + FAR_BANK_MARGIN + 4.0)
				"bandit_camp":
					if camp:
						return camp.global_position
				"bandit_chest":
					if camp and camp.chest:
						return camp.chest.global_position
		"kill":
			var best: Variant = null
			var best_d := 1.0e9
			for b in bandits:
				if not is_instance_valid(b) or b.state == Bandit.State.DEAD:
					continue
				var d: float = b.global_position.distance_to(who.global_position)
				if d < best_d:
					best = b.global_position
					best_d = d
			if best != null:
				return best
			if camp:
				return camp.global_position
		"collect":
			var best_node: Variant = null
			var best_d := 1.0e9
			for node: Node3D in pickups:
				if not is_instance_valid(node) or not node.visible or String(node.get_meta("item", "")) != target:
					continue
				var d: float = node.global_position.distance_to(who.global_position)
				if d < best_d:
					best_node = node.global_position
					best_d = d
			return best_node
	return null


func make_cook(who: Player, own: Hud) -> CookMenu:
	var menu := CookMenu.new()
	menu.sim = sim
	menu.player = who
	menu.input = who.input
	menu.screen = split_screen
	menu.cooked.connect(_on_cooked.bind(who))
	menu.closed.connect(_on_menu_closed.bind(who))
	own.menus.append(menu)
	return menu


func make_rest(who: Player, own: Hud) -> RestMenu:
	var menu := RestMenu.new()
	menu.sim = sim
	menu.player = who
	menu.input = who.input
	menu.screen = split_screen
	menu.danger = DANGER
	menu.rested.connect(_on_rested.bind(who))
	menu.closed.connect(_on_menu_closed.bind(who))
	menu.roll_up_requested.connect(_on_roll_up.bind(who))
	own.menus.append(menu)
	return menu


func make_rest_ask(who: Player, own: Hud) -> RestAsk:
	var ask := RestAsk.new()
	ask.input = who.input
	ask.screen = split_screen
	ask.agreed.connect(_on_rest_agreed.bind(who))
	ask.closed.connect(_on_ask_closed.bind(who))
	own.menus.append(ask)
	return ask


func make_dialogue(who: Player) -> DialoguePanel:
	var panel := DialoguePanel.new()
	panel.sim = sim
	panel.input = who.input
	panel.screen = split_screen
	panel.closed.connect(_on_talk_closed.bind(who))
	return panel


func _process(_delta: float) -> void:
	var mouse := next_mouse_mode(Input.mouse_mode)
	if mouse != Input.mouse_mode:
		Input.mouse_mode = mouse
	day_night.show_hour(sim.hour_of_day() if lighting_hour_override < 0.0 else lighting_hour_override)
	camp.set_opened(sim.quest_stage(TALLY) in ["found", "returned", "kept"])
	for v in villagers:
		v.keep_hours(_evening())
	_show_name_tags()


## On the couch the pointer stays out of the picture.
func pointer_unwanted() -> bool:
	return couch.on or (coop.second != null and Glyphs.uses_pad(player.input))


## What the mouse should be doing this frame, given what it does now.
func next_mouse_mode(now: Input.MouseMode) -> Input.MouseMode:
	if coop.second and Glyphs.uses_pad(player.input):
		return Input.MOUSE_MODE_HIDDEN
	if couch.on and now == Input.MOUSE_MODE_VISIBLE:
		return Input.MOUSE_MODE_HIDDEN
	# P2 has left, P1 has gone back to the mouse, or `--couch` has nothing left open.
	if now == Input.MOUSE_MODE_HIDDEN and player.controls_enabled:
		return Input.MOUSE_MODE_CAPTURED
	return now


func _physics_process(delta: float) -> void:
	sim.set_position(player.actor_id, player.global_position)
	bandits = bandits.filter(func(b): return is_instance_valid(b))
	for b in bandits:
		sim.set_position(b.actor_id, b.global_position)
	_sync_world()
	_report_far_bank()
	_report_camp()
	_report_empty_road()
	_restock_wood()
	# An enemy coming close ends the question; a fall, a blow or a lost pad shuts it elsewhere.
	if rest_ask.visible and not sim.rest_offer_holds():
		_end_rest_asks("You cannot rest with enemies about." if sim.enemy_near() else "No rest after all.")
	if sim.is_alive(player.actor_id):
		_defeat_handled = false
		_fallen_t = 0.0
	elif coop.go_down(player):
		# Not zero: they are already on the ground, so running out of time does not fell them twice.
		_fallen_t = delta
	elif not _defeat_handled:
		# Cold and hunger kill without a blow, so no hit has dropped him yet.
		if _fallen_t == 0.0:
			_close_panels()
			player.fall()
		_fallen_t += delta
		if _fallen_t >= DEFEAT_S:
			_on_defeated()


## A panel left open would let the fallen eat or throw things away.
func _close_panels() -> void:
	inventory_panel.close()
	close_talk(player)
	journal_panel.close()
	map_panel.close()
	cook_menu.close()
	rest_menu.close()
	rest_ask.close()


func _unhandled_input(event: InputEvent) -> void:
	var input := player.input
	if not input.accepts(event):
		return
	# Ahead of the controls check: the quit key also works with the rest menu open.
	if input.event_pressed(event, "quit"):
		if _confirmed("quit"):
			quit_game.call()
		else:
			hud.flash("Press X again to quit. Unsaved progress is lost.")
		return
	# The fallen may load, but not save, eat or build.
	if not player.controls_enabled or not (sim.is_alive(player.actor_id) or input.event_pressed(event, "load")):
		return
	if input.event_pressed(event, "save"):
		# The save holds both, so both are told.
		var said := "Saved." if save_game() else "Save failed."
		hud.flash(said)
		coop.flash(said)
	elif input.event_pressed(event, "load"):
		# L is next to K, the guard key, so unlike F9 it asks first.
		if event is InputEventKey and event.physical_keycode == KEY_L and not _confirmed("load"):
			hud.flash("Press L again to load. Unsaved progress is lost.")
			return
		if load_game():
			hud.flash(coop.loaded_text())
			coop.flash("Loaded.")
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
		hud.flash("You build a fire." if _set_down(sim.build_fire) else "A fire takes two firewood, within reach.")
	elif input.event_pressed(event, "drop_pack"):
		if not drop_pack() and not take_pack():
			hud.flash("Your pack is out of reach.")
	elif input.event_pressed(event, "mute"):
		hud.flash("Sound off." if sound.toggle_mute() else "Sound on.")
	elif input.event_pressed(event, "rest"):
		open_rest()
	elif input.event_pressed(event, "system") and not coop.second:
		hud.flash("Hold Options: Square saves, Triangle loads, Circle mutes, Cross shows help.")


## True on the second ask for the same thing within CONFIRM_MS.
func _confirmed(what: String) -> bool:
	var now := Time.get_ticks_msec()
	var again := _asked == what and now - _asked_ms <= CONFIRM_MS
	_asked = "" if again else what
	_asked_ms = now
	return again


## Eats or drinks one of `item`; "" means there is nothing suitable. `who` is P1 unless given.
func eat(item: String, otherwise: String, who: Player = null) -> void:
	who = who if who else player
	var result := sim.eat_for(who.actor_id, item) if item != "" else ""
	if result == "":
		_tell(who, otherwise)
	else:
		_flash_eaten(item, result, who)


## Water first, then the water skin.
func drink(who: Player = null) -> void:
	who = who if who else player
	for item: String in ["water", "water skin"]:
		var result := sim.eat_for(who.actor_id, item)
		if result != "":
			_flash_eaten(item, result, who)
			return
	_tell(who, "Nothing to drink within reach.")


func _flash_eaten(item: String, result: String, who: Player = null) -> void:
	var verb := "drink" if item.begins_with("water") else "use" if item == "herbs" else "eat"
	var text := "You %s the %s." % [verb, item]
	if result.begins_with("stale"):
		text += " It has gone stale."
	elif result.begins_with("spoiled"):
		text += " It had spoiled."
	if result.ends_with("+sick"):
		text += " You feel sick."
	_tell(who if who else player, text)


## Each player reads their own messages.
func _tell(who: Player, text: String) -> void:
	if who == player:
		hud.flash(text)
	else:
		coop.flash(text)


func open_cooking(who: Player = null) -> void:
	who = who if who else player
	if sim.enemy_near():
		_tell(who, "You cannot cook with enemies about.")
		return
	_take_controls(who)
	(cook_menu if who == player else coop.cook_menu).open()


func _on_cooked(item: String, who: Player) -> void:
	sound.cue("pickup", who.global_position)
	_tell(who, "You cook %s." % item)


func drop_pack(who: Player = null) -> bool:
	who = who if who else player
	if not _set_down(sim.drop_pack_for.bind(who.actor_id), who):
		return false
	sound.cue("pack", who.global_position)
	_tell(who, "You drop the pack.")
	return true


func take_pack(who: Player = null) -> bool:
	who = who if who else player
	if not sim.pick_up_pack_for(who.actor_id):
		return false
	sound.cue("pack", who.global_position)
	_tell(who, "You shoulder the pack.")
	return true


func _on_panel_pack_drop(who: Player, panel: InventoryPanel) -> void:
	drop_pack(who)
	_sync_world()
	panel.refresh()


## What E can act on besides the pack, nearest first: the bags, the things lying about, a villager,
## and the bed or the fire, whichever of those two is closer. Each is [distance, kind, bag id,
## pickup index or villager].
func _reach(who: Player) -> Array:
	var choices: Array = []
	for id: int in sim.bag_ids():
		if sim.bag_position(id).distance_to(who.global_position) <= INTERACT_RANGE:
			choices.append([_flat_distance(sim.bag_position(id), who), "bag", id])
	for i in pickups.size():
		var node := pickups[i]
		if node.visible and node.global_position.distance_to(who.global_position) <= INTERACT_RANGE:
			choices.append([_flat_distance(node.global_position, who), "pickup", i])
	if sim.quest_stage(TALLY) == "camp" and _flat_distance(camp.chest.global_position, who) <= INTERACT_RANGE:
		choices.append([_flat_distance(camp.chest.global_position, who), "chest", 0])
	var bed := _bed_distance(who)
	var villager := _villager_in_reach(who)
	if villager:
		choices.append([_flat_distance(villager.global_position, who), "talk", villager])
	if sim.near_fire_for(who.actor_id) and _fire_distance(who) < bed:
		choices.append([_fire_distance(who), "cook", 0])
	elif bed < INF:
		choices.append([bed, "rest", 0])
	choices.sort_custom(func(a, b): return a[0] < b[0])
	return choices


## The line that says what E would do, or "". The pack first, then the nearest thing that can give
## something; if none can, the nearest, and E says why not.
func prompt(who: Player = null) -> String:
	who = who if who else player
	if not who.controls_enabled or not sim.is_alive(who.actor_id):
		return ""
	var key := Glyphs.label("interact", who.input)
	var fallen: Player = coop.downed_beside(who)
	if fallen:
		return key + " (hold)   revive %s" % sim.player_name(fallen.actor_id)
	var dropped := sim.dropped_pack_for(who.actor_id)
	if dropped.size() > 0 and dropped[0].distance_to(who.global_position) <= INTERACT_RANGE:
		return key + "   take the backpack"
	var choices := _reach(who)
	if choices.is_empty():
		return ""
	var at: Array = choices[0]
	# The same limit the sim puts on picking up and looting.
	var carry := sim.carry_for(who.actor_id)
	if carry[0] + 0.001 >= carry[1]:
		for choice: Array in choices:
			# Coin weighs nothing, so a bag holding some still gives.
			if choice[1] in ["chest", "talk", "cook", "rest"] or (choice[1] == "bag" and sim.bag_coin(choice[2]) > 0):
				at = choice
				break
	match at[1]:
		"bag":
			return key + "   loot the bag"
		"pickup":
			return key + "   pick up %s" % pickups[at[2]].get_meta("item")
		"chest":
			return key + "   search the chest"
		"cook":
			return key + "   cook at the fire"
		"talk":
			return key + "   talk to %s" % at[2].dialogue.speaker
	return key + "   rest"


## Does what `prompt` says. One that can give nothing, such as a bag with no room for any of it, lets
## the next try.
func interact(who: Player = null) -> void:
	who = who if who else player
	# The button is being held for a partner on the ground.
	if coop.downed_beside(who):
		return
	if take_pack(who):
		return
	var refusal := ""
	for choice: Array in _reach(who):
		var why := ""
		match choice[1]:
			"bag":
				why = _loot_bag(choice[2], who)
			"pickup":
				why = _pick_up(choice[2], who)
			"chest":
				search_chest(who)
			"talk":
				talk_to(choice[2], who)
			"cook":
				open_cooking(who)
			"rest":
				open_rest(who)
		if why.is_empty():
			return
		if refusal.is_empty():
			refusal = why
	if not refusal.is_empty():
		_tell(who, refusal)


func _no_room(base: String, who: Player) -> String:
	if sim.dropped_pack_for(who.actor_id).size() > 0:
		return "%s Your backpack is on the ground." % base
	return base


## Each of these takes what it can and returns "", or returns why it cannot.
func _loot_bag(id: int, who: Player) -> String:
	var at := sim.bag_position(id)
	var taken := sim.loot_for(who.actor_id, id)
	if taken.is_empty():
		return _no_room("No room for any of it.", who)
	sound.cue("loot", at)
	var rest := (" " + _no_room("No room for the rest.", who)) if sim.bag_ids().has(id) else ""
	_tell(who, "Looted: %s.%s" % [", ".join(taken), rest])
	return ""


func _pick_up(i: int, who: Player) -> String:
	var node := pickups[i]
	var item: String = node.get_meta("item")
	if not sim.pick_up_for(who.actor_id, i, item):
		return _no_room("No room for it.", who)
	node.hide()
	sound.cue("pickup", node.global_position)
	_tell(who, "You pick up %s." % item)
	return ""


## Across the ground to the bed or bedroll in reach; INF if there is neither.
func _bed_distance(who: Player) -> float:
	match sim.shelter_for(who.actor_id):
		"bed":
			return _flat_distance(sim.inn_bed(), who)
		"bedroll":
			return _flat_distance(sim.bedroll_for(who.actor_id)[0], who)
	return INF


func _fire_distance(who: Player) -> float:
	var best := INF
	for at in sim.fires():
		best = minf(best, _flat_distance(at, who))
	return best


func _flat_distance(at: Vector3, who: Player = null) -> float:
	var from := (who if who else player).global_position
	return Vector2(at.x - from.x, at.z - from.z).length()


## The nearest villager close enough to speak to, or null.
func _villager_in_reach(who: Player) -> Villager:
	var best: Villager = null
	for v in villagers:
		if _flat_distance(v.global_position, who) > TALK_RANGE:
			continue
		if not best or _flat_distance(v.global_position, who) < _flat_distance(best.global_position, who):
			best = v
	return best


func talk_to(villager: Villager, who: Player = null) -> void:
	who = who if who else player
	if sim.enemy_near():
		_tell(who, "Not with enemies about.")
		return
	# A villager speaks to one at a time.
	var other: DialoguePanel = coop.dialogue_panel if who == player else dialogue_panel
	if other and other.visible and other.speaker == villager:
		# One whose pad is gone cannot end it, so it ends for them.
		if not (other.input.lost and other.input.last_used == PlayerInput.JOYPAD):
			_tell(who, "Wait for the other talk to end.")
			return
		other.close()
	_take_controls(who)
	_hud_of(who).hush(true)
	var mine: DialoguePanel = dialogue_panel if who == player else coop.dialogue_panel
	mine.actor = who.actor_id
	sim.report_event_for(who.actor_id, "talk", villager.dialogue.id, 1)
	villager.start_talking(who.global_position)
	mine.open(villager)


## Ends `who`'s conversation, if they are in one.
func close_talk(who: Player) -> void:
	var panel: DialoguePanel = dialogue_panel if who == player else coop.dialogue_panel
	if panel:
		panel.close()


func _on_talk_closed(who: Player) -> void:
	_on_menu_closed(who)
	_hud_of(who).hush((journal_panel if who == player else coop.journal_panel).visible)


func _hud_of(who: Player) -> Hud:
	return hud if who == player else coop.hud


## Reported on crossing over, so already being there when a quest asks for it does not count.
## Either player's crossing does.
func _report_far_bank() -> void:
	for p in players:
		if p.safe:
			continue
		var there := _is_far_bank(p.global_position)
		if there and not p.on_far_bank:
			sim.report_event_for(p.actor_id, "reach", "far_bank", 1)
		p.on_far_bank = there


func _is_far_bank(at: Vector3) -> bool:
	return at.z > Terrain.river_z(at.x) + FAR_BANK_MARGIN


## Reported for as long as the quest asks, so being there already counts.
func _report_camp() -> void:
	if sim.quest_stage(TALLY) != "search":
		return
	for p in players:
		if not p.safe and sim.is_alive(p.actor_id) and _flat_distance(camp.global_position, p) <= BanditCamp.RADIUS:
			sim.report_event_for(p.actor_id, "reach", "bandit_camp", 1)
			return


## The other way to the book, for someone who would rather not fight, or has already.
func search_chest(who: Player = null) -> void:
	sound.cue("pickup", camp.chest.global_position)
	who = who if who else player
	_tell(who, _camp_text["chest_searched"])
	sim.report_event_for(who.actor_id, "reach", "bandit_chest", 1)


## A bandit killed before the quest asked for it still leaves the road open. Looks at the bandits
## in the scene, as ambushers removed by a defeat stay alive in the sim.
func _report_empty_road() -> void:
	if sim.quest_stage("cold_hearth") != "road":
		return
	if not bandits.any(func(b): return sim.is_alive(b.actor_id)):
		sim.report_event("kill", "bandit", 1)


## Fires and defeats use firewood up for good. While the reeve waits for more than is left
## anywhere, just enough collected logs lie where they did again.
func _restock_wood() -> void:
	if sim.quest_stage("cold_hearth") != "wood":
		return
	var short := 0
	for o: Dictionary in sim.active_objectives():
		if o["quest"] == "cold_hearth" and o["id"] == "firewood":
			short = o["need"] - sim.owned("firewood")
	var taken: Array[int] = []
	for i in pickups.size():
		if pickups[i].get_meta("item") != "firewood":
			continue
		if sim.is_taken(i):
			taken.append(i)
		else:
			short -= 1
	for i in taken.slice(0, maxi(short, 0)):
		sim.restore_pickup(i)
		pickups[i].show()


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


func open_rest(who: Player = null) -> void:
	who = who if who else player
	if sim.enemy_near():
		_tell(who, "You cannot rest with enemies about.")
		return
	_take_controls(who)
	(rest_menu if who == player else coop.rest_menu).open()


## `Use` on the bedroll in the inventory: unroll it here and lie down.
func _on_bedroll_used(who: Player) -> void:
	if sim.bedroll_for(who.actor_id).size() > 0 or not _set_down(sim.lay_bedroll_for.bind(who.actor_id), who):
		_tell(who, "Your bedroll is already laid out.")
		return
	(inventory_panel if who == player else coop.inventory_panel).close()
	sound.cue("pack", who.global_position)
	_tell(who, "You lay out your bedroll.")
	_sync_world()
	open_rest(who)


func _on_roll_up(who: Player) -> void:
	if sim.roll_up_bedroll_for(who.actor_id):
		sound.cue("pack", who.global_position)
		_tell(who, "You roll up your bedroll.")
		_sync_world()
	else:
		_tell(who, _no_room("No room for your bedroll.", who))


## Runs `action`, which leaves something where the player is, with the sim taking him to be on the
## ground below, so that nothing is left in the air from a jump or a fall.
func _set_down(action: Callable, who: Player = null) -> bool:
	who = who if who else player
	var at := who.global_position
	if not who.is_on_floor():
		var down := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.2, at + Vector3.DOWN * 60.0, 1, [who.get_rid()])
		var ground := get_world_3d().direct_space_state.intersect_ray(down)
		if not ground.is_empty():
			sim.set_position(who.actor_id, ground.position)
	var done: bool = action.call()
	sim.set_position(who.actor_id, at)
	return done


## For a menu: that player stands, while the world and their partner carry on. P1 alone has a
## mouse to free.
func _take_controls(who: Player = null) -> void:
	who = who if who else player
	who.controls_enabled = false
	if who == player:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if pointer_unwanted() else Input.MOUSE_MODE_VISIBLE


func _on_menu_closed(who: Player = null) -> void:
	who = who if who else player
	who.controls_enabled = true
	if who == player:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_rested(sleep: int, guard: int, repair: int, who: Player = null) -> void:
	who = who if who else player
	var danger := (rest_menu if who == player else coop.rest_menu).danger
	var other := _partner_of(who)
	if other:
		_ask_to_rest(who, other, sleep, guard, repair, danger)
	else:
		_report_rest(sim.rest(sleep, guard, repair, danger), who)


## The other player in the game, standing or not, else null.
func other_player(who: Player) -> Player:
	for p: Player in players:
		if p != who:
			return p
	return null


## The other player, if they are in the game and on their feet, else null.
func _partner_of(who: Player) -> Player:
	var actor := sim.partner_of(who.actor_id)
	for p: Player in players:
		if p.actor_id == actor:
			return p
	return null


func _ask_of(who: Player) -> RestAsk:
	return rest_ask if who == player else coop.rest_ask


## Nothing passes until `other` agrees.
func _ask_to_rest(who: Player, other: Player, sleep: int, guard: int, repair: int, danger: float) -> void:
	var theirs := sim.player_name(other.actor_id)
	if (dialogue_panel if other == player else coop.dialogue_panel).visible:
		_tell(who, "%s is talking. Ask again in a moment." % theirs)
		return
	var chance := sim.ambush_chance(sleep, guard, repair, danger)
	if not sim.propose_rest(who.actor_id, sleep, guard, repair, danger):
		_tell(who, "You cannot rest with enemies about." if sim.enemy_near() else "No rest just now.")
		return
	for panel: CanvasLayer in [inventory_panel, journal_panel, cook_menu, rest_menu] if other == player else [coop.inventory_panel, coop.journal_panel, coop.cook_menu, coop.rest_menu]:
		panel.close()
	var hours: PackedStringArray = []
	for part: Array in [[sleep, "asleep"], [guard, "on guard"], [repair, "at repairs"]]:
		if part[0] > 0:
			hours.append("%d h %s" % part)
	_take_controls(who)
	_take_controls(other)
	_ask_of(who).open("Waiting for %s to agree to rest." % theirs, false)
	_ask_of(other).open("%s asks to rest: %s. Ambush chance %.0f%% for each hour asleep or at repairs." % [sim.player_name(who.actor_id), ", ".join(hours), chance * 100.0], true)


func _on_rest_agreed(who: Player) -> void:
	var asker := player if who != player else coop.second
	var r := sim.accept_rest(who.actor_id)
	_end_rest_asks("")
	if r.is_empty():
		_tell(who, "No rest after all.")
		_tell(asker, "No rest after all.")
	else:
		_report_rest(r, asker)


## Shut without a yes. Whoever shut it, the question is off for both.
func _on_ask_closed(who: Player) -> void:
	_on_menu_closed(who)
	if sim.decline_rest(who.actor_id):
		var theirs := coop.second if who == player else player
		# Also after a blow or a fall, so it blames nobody.
		_tell(who, "The rest with %s is off." % sim.player_name(theirs.actor_id))
		_tell(theirs, "The rest with %s is off." % sim.player_name(who.actor_id))
		_ask_of(theirs).close()


## Shuts both halves of the question, saying `why` to both if it is not "".
func _end_rest_asks(why: String) -> void:
	# Closed in the sim first, so that shutting the panels reads as nobody declining.
	sim.decline_rest(player.actor_id)
	rest_ask.close()
	if coop.rest_ask:
		coop.rest_ask.close()
	if why != "":
		hud.flash(why)
		coop.flash(why)


func _on_give(from_pack: bool, item: String, count: int, who: Player, panel: InventoryPanel) -> void:
	var other := _partner_of(who)
	if not other:
		# Gone since the rows were built.
		panel.refresh()
		return
	var theirs := sim.player_name(other.actor_id)
	var their_panel: InventoryPanel = inventory_panel if other == player else coop.inventory_panel
	var moved := sim.give(who.actor_id, other.actor_id, from_pack, item, count)
	var said := ""
	if moved == -1:
		said = "%s is too far away to hand anything to." % theirs
	elif moved == 0:
		said = "%s has no room for the %s." % [theirs, item]
	elif moved > 0:
		var left := "" if moved == count else " %d left: %s has no more room." % [count - moved, theirs]
		said = "You give %s %s x%d.%s" % [theirs, item, moved, left]
		var got := "%s gives you %s x%d." % [sim.player_name(who.actor_id), item, moved]
		_tell(other, got)
		their_panel.note(got)
		sound.cue("pack", who.global_position)
	_tell(who, said)
	panel.note(said)
	panel.refresh()
	if their_panel.visible:
		their_panel.refresh()


func _report_rest(r: PackedInt32Array, who: Player) -> void:
	var text := "You rest %d hours." % r[0]
	match r[1]:
		1:
			var angle := randf() * TAU
			spawn_bandit(ambush_spot(who.global_position, angle), true)
			text = "Ambushed after %d hours." % r[0]
		2:
			text = "You cannot rest with enemies about."
		3:
			text = "The cold wakes you after %d hours." % r[0]
	# The hours pass for both, so both are told.
	hud.flash(text)
	coop.flash(text)


## A place about AMBUSH_RANGE from `around`, turning from `angle`, where a man can stand: on dry
## ground inside the world, clear of houses and of everything else solid.
func ambush_spot(around: Vector3, angle: float) -> Vector3:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.38
	shape.height = 1.8
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 1
	query.exclude = [terrain.get_rid()]
	var space := get_world_3d().direct_space_state
	var edge := (Terrain.SIZE - 1) * 0.5 - 3.0
	for distance: float in [AMBUSH_RANGE, AMBUSH_RANGE - 1.5, AMBUSH_RANGE + 1.5]:
		for i in 16:
			var a := angle + i * TAU / 16.0
			var at := around + Vector3(cos(a), 0, sin(a)) * distance
			var ground := Terrain.height_fn(at.x, at.z)
			if ground < -0.3 or absf(at.x) > edge or absf(at.z) > edge \
					or VillageLayout.footprint_distance(at.x, at.z) < 0.6:
				continue
			query.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, ground + 1.2, at.z))
			if space.intersect_shape(query, 1).is_empty():
				return _on_ground(at)
	return _on_ground(ROAMER_HOME)


## `at` if the player can stand there and walk away, else the nearest spot where they can. A save
## records only a position, and what was open ground when it was written may be solid now.
func open_spot(at: Vector3) -> Vector3:
	if _can_leave(at):
		return at
	var space := get_world_3d().direct_space_state
	for drop: float in [UNSTICK_RISE, UNSTICK_DROP]:
		for ring in range(1, roundi(UNSTICK_RANGE / UNSTICK_STEP) + 1):
			for i in 32:
				var a := i * TAU / 32.0
				var near := at + Vector3(cos(a), 0, sin(a)) * ring * UNSTICK_STEP
				# Something to stand on: not the river beside the bridge.
				var down := PhysicsRayQueryParameters3D.create(near + Vector3.UP * UNSTICK_RISE, near + Vector3.DOWN * drop, 1, _movers())
				var floor_hit := space.intersect_ray(down)
				if floor_hit.is_empty():
					continue
				near.y = floor_hit.position.y + 0.05
				if _can_leave(near):
					return near
	return at


## Whether the player's body is clear of everything solid at `at`, with room to go WAY_OUT in at
## least one of 16 directions. The terrain is left out: a slope is not a trap.
func _can_leave(at: Vector3) -> bool:
	var shape := CapsuleShape3D.new()
	# A shade under the player's own capsule, so that leaning on a wall does not count.
	shape.radius = 0.33
	shape.height = 1.6
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	# Everything that stops the player, but not the foes on layer 2: they move.
	query.collision_mask = player.collision_mask & ~2
	query.exclude = _movers() + [terrain.get_rid()]
	# Its foot is clear of the deck or the top of whatever the player stands on.
	query.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * 0.95)
	var space := get_world_3d().direct_space_state
	if not space.intersect_shape(query, 1).is_empty():
		return false
	for i in 16:
		var a := i * TAU / 16.0
		query.motion = Vector3(cos(a), 0, sin(a)) * WAY_OUT
		if space.cast_motion(query)[0] >= 1.0:
			return true
	return false


## The player, and the villagers, who may not yet be where the loaded hour puts them.
func _movers() -> Array[RID]:
	var out: Array[RID] = []
	for p in players:
		out.append(p.get_rid())
	for v in villagers:
		out.append(v.get_rid())
	return out


func spawn_bandit(at: Vector3, ambush: bool, existing_id := 0) -> Bandit:
	var b := Bandit.new()
	b.sim = sim
	b.actor_id = existing_id if existing_id != 0 else sim.spawn("bandit")
	b.target = player
	b.targets = coop.targets
	b.home = at
	b.set_meta("ambush", ambush)
	# Placed before it enters the tree: a body that starts at the origin and then moves shoves
	# or carries off a player standing there.
	b.position = at
	b.died.connect(_on_bandit_died.bind(b))
	add_child(b)
	bandits.append(b)
	sound.follow_bandit(b)
	return b


## With two, only those close enough to have been in it are told, each with their own button.
func _on_bandit_died(b: Bandit) -> void:
	for p: Player in players:
		if players.size() == 1 or _flat_distance(b.global_position, p) <= Hud.TARGET_RANGE:
			_tell(p, "The bandit is down. %s takes what he carried." % Glyphs.label("interact", p.input))


## A blow that lands shuts whatever is open and gives back the controls.
func _on_player_hurt(result: String) -> void:
	if result == "dodged" or result == "block" or result.begins_with("parry"):
		return
	inventory_panel.close()
	map_panel.close()
	cook_menu.close()
	rest_menu.close()
	rest_ask.close()


## Robbed and left: ambushers go, the roamer goes home, you wake by a fire if there is one.
func _on_defeated() -> void:
	if _defeat_handled:
		return
	_defeat_handled = true
	_close_panels()
	var before := sim.clock_text()
	var alone := not coop.partner_standing(player)
	sim.defeat()
	# While a partner is still standing, their fight goes on.
	if alone:
		scatter_bandits()
	var fires := sim.fires()
	var wake := _spawn_point
	if fires.size() > 0:
		wake = wake_spot(fires[0])
	player.recover()
	player.global_position = wake
	coop.keep_apart()
	sim.set_position(player.actor_id, wake)
	# Being carried to a fire across the river is not a crossing.
	player.on_far_bank = _is_far_bank(wake)
	var when := " six hours later" if sim.clock_text() != before else ""
	hud.flash("You come to%s. Your pouch is empty and your pack lies where you fell." % when)


## After a defeat ambushers go and the roamer goes home.
func scatter_bandits() -> void:
	for b in bandits:
		if not is_instance_valid(b):
			continue
		if b.get_meta("ambush", false):
			sim.despawn(b.actor_id)
			b.queue_free()
		elif b.state != Bandit.State.DEAD:
			b.reset_to_home()


## Beside `fire` where a man can stand: dry, walkable, inside the walls, clear of anything solid and
## not through a wall from it. Failing that the fire itself, where whoever built it stood.
func wake_spot(fire: Vector3, who: Player = null) -> Vector3:
	who = who if who else player
	var space := get_world_3d().direct_space_state
	var body := CapsuleShape3D.new()
	body.radius = 0.35
	body.height = 1.7
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = body
	# The ground is found by the ray below; a slope touching his feet is not in the way.
	query.exclude = [terrain.get_rid(), who.get_rid()]
	# The unseen edge walls stand 2 m inside the terrain.
	var edge := (Terrain.SIZE - 1) * 0.5 - 2.5
	for distance: float in [1.5, 1.0, 2.0]:
		for i in 16:
			var a := i * TAU / 16.0
			var at := fire + Vector3(cos(a), 0, sin(a)) * distance
			if absf(at.x) > edge or absf(at.z) > edge:
				continue
			var down := PhysicsRayQueryParameters3D.create(Vector3(at.x, fire.y + 2.0, at.z),
					Vector3(at.x, fire.y - 2.0, at.z), 1, [who.get_rid()])
			var ground := space.intersect_ray(down)
			if ground.is_empty() or ground.position.y < -0.3 or ground.normal.angle_to(Vector3.UP) > who.floor_max_angle:
				continue
			# Not on top of a barrel or the like: only the terrain may stand well above the fire.
			if ground.collider != terrain and ground.position.y > fire.y + UNSTICK_RISE:
				continue
			at.y = ground.position.y + 0.2
			var sight := PhysicsRayQueryParameters3D.create(fire + Vector3.UP * 1.2, at + Vector3.UP, 1, [who.get_rid()])
			query.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * 0.9)
			if space.intersect_ray(sight).is_empty() and space.intersect_shape(query, 1).is_empty():
				return at
	return fire


func save_game(path: String = "") -> bool:
	if path.is_empty():
		path = save_path
	sim.set_position(player.actor_id, player.global_position)
	coop.write_position()
	for b in bandits:
		sim.set_position(b.actor_id, b.global_position)
	return sim.save_to(ProjectSettings.globalize_path(path))


func load_game(path: String = "") -> bool:
	if path.is_empty():
		path = save_path
	if not sim.load_from(ProjectSettings.globalize_path(path)):
		return false
	# The new game has no question open.
	rest_ask.close()
	if coop.rest_ask:
		coop.rest_ask.close()
	player.recover()
	player.global_position = open_spot(sim.position(player.actor_id))
	sim.set_position(player.actor_id, player.global_position)
	# A save made across the river has already had its crossing.
	player.on_far_bank = _is_far_bank(player.global_position)
	for b in bandits:
		b.queue_free()
	bandits.clear()
	# The save holds only where each one stood. The first ever spawned is the roamer, whose home is
	# not there; any other was an ambusher, and goes again at the next defeat.
	var ids := sim.actors_of_kind("bandit")
	for i in ids.size():
		if not sim.is_alive(ids[i]):
			continue
		var b := spawn_bandit(open_spot(sim.position(ids[i])), i > 0, ids[i])
		if i == 0:
			b.home = _on_ground(ROAMER_HOME)
	for i in pickups.size():
		pickups[i].visible = not sim.is_taken(i)
	# A loaded game may reuse a bag id for a bag somewhere else.
	for node: Node3D in _bag_nodes.values():
		node.queue_free()
	_bag_nodes.clear()
	dummy.after_load()
	coop.after_load()
	_fallen_t = 0.0
	_sync_world()
	for v in villagers:
		v.keep_hours(_evening(), true)
	return true


func _sync_world() -> void:
	var fires := sim.fires()
	if fires != _fire_at:
		_fire_at = fires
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
	coop.sync_world()


func _sync_bags() -> void:
	var ids := sim.bag_ids()
	for id: int in _bag_nodes.keys():
		if not ids.has(id):
			_bag_nodes[id].queue_free()
			_bag_nodes.erase(id)
	for id: int in ids:
		if not _bag_nodes.has(id):
			var node := LootPouch.make()
			add_child(node)
			node.global_position = _beside_body(sim.bag_position(id))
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
	for node in pickups:
		_name_tag(node)


## The name over a pickup. A child, so it goes when the thing is taken.
func _name_tag(node: Node3D) -> void:
	var tag := Label3D.new()
	tag.name = "Tag"
	tag.text = String(node.get_meta("item")).capitalize()
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.pixel_size = 0.007
	tag.outline_size = 10
	# The thing may lie on its side, so "up" is put into its own space.
	tag.position = node.basis.inverse() * Vector3(0, 0.55, 0)
	tag.hide()
	node.add_child(tag)


func _show_name_tags() -> void:
	for node in pickups:
		# Close to either player who is free to take it.
		(node.get_node("Tag") as Label3D).visible = players.any(func(p: Player): return p.controls_enabled \
				and node.global_position.distance_to(p.global_position) <= TAG_RANGE)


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


## Where to draw a bag at `at`: clear of a body lying there, and not through a wall. The sim keeps
## the bag at the body, so reach is measured from there.
func _beside_body(at: Vector3) -> Vector3:
	for b in bandits:
		if sim.is_alive(b.actor_id) or b.global_position.distance_to(at) > 0.5:
			continue
		var space := get_world_3d().direct_space_state
		var side := b.global_basis.x
		var front := b.global_basis.z
		for way: Vector3 in [side, -side, front, -front]:
			var spot := at + way * 0.9
			var up := Vector3.UP * 0.6
			if space.intersect_ray(PhysicsRayQueryParameters3D.create(at + up, spot + up)):
				continue
			var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(spot + up, spot - up * 2.0))
			if down:
				return down["position"]
	return at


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
