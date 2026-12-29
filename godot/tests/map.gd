extends SceneTree
## The HUD minimap and the full map: drawn from the game's own terrain and layout, pins with
## facing, named landmarks, the tracked quest marker, open and close by key and pad, and no
## overlap with the rest of the HUD solo and split at 1280x720, 1440x900 and 4K.
##   godot --headless --fixed-fps 60 -s res://tests/map.gd

const SECTIONS := 9
const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1440, 900), Vector2i(3840, 2160)]
const SAVE := "user://map_test.ron"

var _failures := 0
var _finished := 0
var _frame := 0
var _main: Node3D
var _sim: SimWorld
var _p1: Player
var _p2: Player
var _hud0: Hud
var _hud1: Hud


func _initialize() -> void:
	_run.call_deferred()


## A script error must not leave the run hanging.
func _process(_delta: float) -> bool:
	_frame += 1
	if _frame > 10000:
		printerr("FAIL  timed out")
		quit(1)
	return false


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
	await process_frame
	await process_frame


func _button(device: int, index: JoyButton, down: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = index
	ev.pressed = down
	Input.parse_input_event(ev)
	await process_frame
	await process_frame


func _tap(device: int, index: JoyButton) -> void:
	await _button(device, index, true)
	await _button(device, index, false)


func _key(code: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)
	await process_frame
	await process_frame


func _tap_key(code: Key) -> void:
	await _key(code, true)
	await _key(code, false)


func _click(at: Vector2) -> void:
	for down: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = at
		ev.global_position = at
		root.push_input(ev, true)
		await process_frame
		await process_frame


func _run() -> void:
	root.size = SIZES[0]
	_main = load("res://main.tscn").instantiate()
	_main.save_path = SAVE
	root.add_child(_main)
	await _frames(60)
	_sim = _main.sim
	_p1 = _main.player
	_hud0 = _main.hud
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)
	_p1.global_position = Vector3(0, 0.05, 6)
	await _frames(10)

	await _check_drawn_from_world()
	await _check_pin_and_facing()
	await _check_markers()
	await _check_solo_open_close()
	await _check_solo_overlap()
	await _join_second()
	await _check_split_pins_and_open()
	await _check_fight_and_down()
	await _check_inventory_and_minimap()
	await _check_load_and_leave()

	_check(_finished == SECTIONS, "all %d sections ran: %d" % [SECTIONS, _finished])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


## Every visible HUD block and (with `with_talk`) the talk box, for overlap checks.
func _hud_rects(hud: Hud, with_talk: bool) -> Dictionary:
	var out := {}
	out["vitals"] = (hud._vitals as Control).get_global_rect()
	out["sky"] = (hud._sky as Control).get_global_rect()
	out["key help"] = (hud._help as Control).get_global_rect()
	out["message"] = (hud._message as Control).get_global_rect()
	out["prompt"] = (hud._prompt as Control).get_global_rect()
	if hud._target_box.visible:
		out["target"] = (hud._target_box as Control).get_global_rect()
	if with_talk and hud == _hud0 and _main.dialogue_panel.visible:
		var panel: Control = _main.dialogue_panel.find_children("*", "PanelContainer", true, false)[0]
		out["dialogue"] = panel.get_global_rect()
	if with_talk and hud == _hud1 and _main.coop.mirrors[1].visible:
		out["mirror"] = _main.coop.mirrors[1].rect()
	return out


func _no_overlap(map_rect: Rect2, others: Dictionary, where: String) -> void:
	for label: String in others:
		var rect: Rect2 = others[label]
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			continue
		_check(not map_rect.intersects(rect),
				"%s: minimap clear of the %s (%s vs %s)" % [where, label, map_rect, rect])


## Where a centred label's words are on the screen.
func _words(label: Label) -> Rect2:
	var words := label.get_combined_minimum_size()
	return label.get_global_transform() * Rect2((label.size - words) * 0.5, words)


## The open full map stays on its own screen or half, hushes the words at the foot and covers
## nothing that stays up.
func _check_full_map_fits(panel: MapPanel, hud: Hud, half: int, where: String) -> void:
	var was := root.size
	var stand_in := hud.prompt
	hud.prompt = _main.prompt.bind(_p1 if hud == _hud0 else _p2)
	for size: Vector2i in SIZES:
		root.size = size
		await _frames(8)
		var split: SplitScreen = _main.split_screen
		var area: Rect2 = split.view(half).get_global_rect() if split.view(1).visible \
				else Rect2(Vector2.ZERO, root.get_visible_rect().size)
		var rect := panel.rect()
		var at := "%s %s" % [where, size]
		_check(panel.visible and area.grow(1.0).encloses(rect),
				"%s: the full map fits (%s in %s)" % [at, rect, area])
		_check(hud._help.modulate.a == 0.0 and hud._message.modulate.a == 0.0 and hud._prompt.text == "",
				"%s: the key help, message and E line are hushed under the map" % at)
		_check(not rect.intersects(hud._vitals.get_global_rect()), "%s: the full map covers no vitals" % at)
		_check(not rect.intersects(hud._sky.get_global_rect()), "%s: the full map covers no sky" % at)
	hud.prompt = stand_in
	root.size = was
	await _frames(6)


func _show_hud_text() -> void:
	_hud0.flash("A message.")
	_hud0.prompt = func(): return "E Talk to the reeve"
	await _frames(3)


func _check_drawn_from_world() -> void:
	var hud := _hud0
	var mini: GameMap = hud.map
	_check(mini != null and mini.visible, "the minimap is in the HUD")
	_check(GameMap._terrain_tex != null, "the map terrain is built from Terrain")
	_check(hud.map_model.has("buildings") and hud.map_model["buildings"].size() == VillageLayout.HOUSES.size(),
			"all %d buildings come from the village" % VillageLayout.HOUSES.size())
	var bridge: Rect2 = hud.map_model["bridge"]
	_check(absf(bridge.get_center().x) < 1.0 and absf(bridge.get_center().y - 24.0) < 1.5,
			"the bridge is read from the village scene near (0, 24): %s" % bridge)
	var names := mini.landmark_names()
	for want: String in ["Hollin Bridge", "Inn", "Village Square", "Bandit Camp"]:
		_check(names.has(want), "landmark named %s" % want)
	# Stage 4 hooks: a landmark added later shows up beside the fixed ones.
	mini.add_landmark("Chapel", Vector2(10.0, -40.0))
	_check(mini.landmark_names().has("Chapel"), "Stage 4 landmark hook adds a named place")
	mini.extra_landmarks.clear()
	var camp: Vector2 = hud.map_model["camp"]
	_check(camp.distance_to(Vector2(20.0, -25.0)) < 0.5, "the bandit camp comes from the camp node (%s)" % camp)
	var inn: Vector2 = hud.map_model["inn"]
	_check(inn.distance_to(Vector2(12.5, 2.8)) < 0.1, "the inn comes from sim.inn_bed() (%s)" % inn)
	_finished += 1


func _check_pin_and_facing() -> void:
	var mini: GameMap = _hud0.map
	var at := _p1.global_position
	_check(mini.pins.size() == 1, "solo minimap has one pin")
	_check(mini.pin_map_position(0).distance_to(mini.world_to_map(Vector2(at.x, at.z))) < 0.01,
			"the pin is drawn at the player's world position")
	_check(mini.pin_map_position(0).distance_to(mini.map_rect().get_center()) < 0.5,
			"the minimap is centred on the player")
	# Facing against the world: turn the body and the arrow follows.
	_p1._visual.rotation.y = 0.0
	await _frames(2)
	var north := mini.pin_map_facing(0)
	_check(north.distance_to(Vector2(0, -1)) < 0.01, "facing north points the pin up the map")
	_p1._visual.rotation.y = PI * 0.5
	await _frames(2)
	var east := mini.pin_map_facing(0)
	var want := Vector2(_p1.facing().x, _p1.facing().z).normalized()
	_check(east.distance_to(want) < 0.01, "facing turned a quarter matches the player's facing")
	_check(east.distance_to(north) > 0.9, "turning the player turns the pin")
	_check(absf(east.x) > 0.99, "a quarter turn points along the map's x axis")
	# Moving the player scrolls the map and keeps the pin on the player.
	var bridge_at := mini.world_to_map(Vector2(0.0, 24.0))
	_p1.global_position = Vector3(at.x + 6.0, at.y, at.z)
	await _frames(3)
	var now := _p1.global_position
	_check(mini.pin_map_position(0).distance_to(mini.world_to_map(Vector2(now.x, now.z))) < 0.01,
			"after walking the pin still sits on the player's world position")
	_check(mini.focus.distance_to(Vector2(now.x, now.z)) < 0.01, "the minimap follows the player")
	_check(mini.world_to_map(Vector2(0.0, 24.0)).distance_to(bridge_at) > 2.0,
			"the bridge moves opposite to the player on the minimap")
	_p1._visual.rotation.y = 0.0
	_p1.global_position = at
	await _frames(3)
	_finished += 1


func _check_markers() -> void:
	var mini: GameMap = _hud0.map
	_sim.start_quest("cold_hearth")
	await _frames(3)
	_check(_sim.tracked_quest() == "cold_hearth", "cold hearth is the tracked quest")
	_check(mini.markers.size() == 1, "one tracked marker is on the minimap")
	var reeve = _main.villagers[0]
	var want := Vector2(reeve.global_position.x, reeve.global_position.z)
	_check(mini.markers.size() > 0 and mini.markers[0]["at"].distance_to(want) < 0.05,
			"the talk objective marks the reeve (%s)" % [mini.markers[0]["at"] if mini.markers.size() else "none"])
	_sim.start_quest("reeves_tally")
	_sim.track_quest("reeves_tally")
	await _frames(3)
	_check(mini.markers.size() > 0 and mini.markers[0]["kind"] == "talk", "the tally's first marker is a talk")
	var bram = _main.villagers[1]
	_check(mini.markers.size() > 0 and mini.markers[0]["at"].distance_to(
			Vector2(bram.global_position.x, bram.global_position.z)) < 0.05,
			"it marks the innkeeper")
	_sim.report_event_for(0, "talk", "innkeeper", 1)
	await _frames(3)
	var camp := Vector2(_main.camp.global_position.x, _main.camp.global_position.z)
	_check(mini.markers.size() > 0 and mini.markers[0]["at"].distance_to(camp) < 0.05,
			"the reach objective marks the bandit camp")
	# The full map shows the same tracked marker.
	_main.map_panel.open()
	await _frames(3)
	var full: GameMap = _main.map_panel.canvas()
	_check(full.markers.size() == mini.markers.size() and full.markers[0]["at"].distance_to(camp) < 0.05,
			"the full map shows the tracked quest marker")
	_main.map_panel.close()
	await _frames(2)
	_sim.track_quest("cold_hearth")
	await _frames(2)
	_finished += 1


func _check_solo_open_close() -> void:
	var panel: MapPanel = _main.map_panel
	_check(not panel.visible, "the full map starts closed")
	await _tap_key(KEY_N)
	_check(panel.visible, "N opens the full map")
	_check(not _p1.controls_enabled, "the world leaves the player alone while the map is open")
	await _tap_key(KEY_N)
	_check(not panel.visible, "N closes the full map")
	_check(_p1.controls_enabled, "closing the map gives the controls back")
	await _tap_key(KEY_N)
	_check(panel.visible, "N opens it again")
	await _tap_key(KEY_ESCAPE)
	_check(not panel.visible, "Esc closes the full map")
	# The mouse presses Close on P1's map and gives the controls back.
	await _tap_key(KEY_N)
	await _frames(3)
	var close_button: Button = panel.find_children("*", "Button", true, false)[0]
	_check(close_button.mouse_filter != Control.MOUSE_FILTER_IGNORE, "P1's Close button takes the mouse")
	await _click(close_button.get_global_rect().get_center())
	_check(not panel.visible and _p1.controls_enabled, "the mouse Close button shuts the map")
	# The pad: Create/Select opens and Circle closes.
	await _tap(0, JOY_BUTTON_BACK)
	_check(panel.visible, "Create/Select opens the full map")
	await _tap(0, JOY_BUTTON_B)
	_check(not panel.visible, "Circle closes the full map")
	# Pad only: Create opens, and Cross presses the focused Close.
	await _tap(0, JOY_BUTTON_BACK)
	await _tap(0, JOY_BUTTON_A)
	await _frames(3)
	_check(not panel.visible and _p1.controls_enabled, "Cross on the Close button shuts the map")
	# A blow shuts the map like the other panels.
	await _tap(0, JOY_BUTTON_BACK)
	_check(panel.visible, "the map reopens on Create/Select")
	_p1.hurt.emit("hit")
	await _frames(3)
	_check(not panel.visible, "a blow shuts the map")
	_check(_p1.controls_enabled, "and gives the controls back")
	# The full map pin sits at the player's world position, and moves with them.
	await _tap(0, JOY_BUTTON_BACK)
	await _frames(3)
	var full: GameMap = panel.canvas()
	var at := _p1.global_position
	_check(full.pins.size() == 1, "the full map has one pin solo")
	_check(full.pin_map_position(0).distance_to(full.world_to_map(Vector2(at.x, at.z))) < 0.01,
			"the full map pin matches the player's world position")
	var before := full.pin_map_position(0)
	_p1.global_position = at + Vector3(0, 0, -14)
	await _frames(3)
	_check(full.pin_map_position(0).distance_to(before) > 2.0, "the full map pin moves with the player")
	_check(full.pin_map_position(0).distance_to(before + Vector2(0, -14.0) * full.map_rect().size.y / GameMap.FULL_BOUNDS.size.y) < 0.05,
			"and moves north by the map's own scale")
	_p1.global_position = at
	await _frames(3)
	await _tap(0, JOY_BUTTON_B)
	_finished += 1


func _check_solo_overlap() -> void:
	_show_hud_text()
	for i in SIZES.size():
		root.size = SIZES[i]
		await _frames(8)
		var map_rect: Rect2 = _hud0.map.get_global_rect()
		var view := Rect2(Vector2.ZERO, root.get_visible_rect().size)
		_check(view.encloses(map_rect), "solo %dp: the minimap is on screen" % (SIZES[i].y))
		_check(absf(map_rect.end.x - (view.end.x - 16.0)) < 1.0 and absf(map_rect.end.y - (view.end.y - 16.0)) < 1.0,
				"solo %dp: it sits in the bottom-right corner" % (SIZES[i].y))
		_no_overlap(map_rect, _hud_rects(_hud0, false), "solo %dp" % (SIZES[i].y))
		# With a talk open the dialogue box is in the bottom-centre.
		_main.talk_to(_main.villagers[0])
		await _frames(4)
		_no_overlap(_hud0.map.get_global_rect(), _hud_rects(_hud0, true), "solo %dp with talk" % (SIZES[i].y))
		_main.dialogue_panel.close()
		await _frames(4)
	root.size = SIZES[0]
	await _frames(4)
	_hud0.prompt = _main.prompt.bind(_p1)
	await _tap(0, JOY_BUTTON_BACK)
	await _check_full_map_fits(_main.map_panel, _hud0, 0, "solo")
	await _tap(0, JOY_BUTTON_B)
	_hud0.prompt = _main.prompt.bind(_p1)
	_finished += 1


func _join_second() -> void:
	await _tap(1, JOY_BUTTON_START)
	await _frames(70)
	_p2 = _main.coop.second
	_hud1 = _main.coop.hud
	_check(_p2 != null and _hud1 != null, "P2 joins with their own HUD")
	if _p2 == null:
		return
	_hud1.flash("A message.")
	_hud1.prompt = func(): return "E Talk to the reeve"


func _check_split_pins_and_open() -> void:
	if _p2 == null:
		return
	# Both minimaps pin both players with their own facing.
	_p1._visual.rotation.y = 0.0
	_p2._visual.rotation.y = PI
	await _frames(4)
	for hud: Hud in [_hud0, _hud1]:
		var mini: GameMap = hud.map
		_check(mini.pins.size() == 2, "split minimap has both player pins")
		if mini.pins.size() != 2:
			continue
		for p: Player in [_p1, _p2]:
			var i := 0 if p == _p1 else 1
			var at := p.global_position
			var want := Vector2(at.x, at.z)
			_check(mini.pin_map_position(i).distance_to(mini.world_to_map(want)) < 0.01,
					"pin %d matches the player's world position on the minimap" % (i + 1))
			var f := p.facing()
			_check(mini.pin_map_facing(i).distance_to(Vector2(f.x, f.z).normalized()) < 0.01,
					"pin %d faces the player's world facing" % (i + 1))
		_check(mini.pin_map_facing(0).distance_to(mini.pin_map_facing(1)) > 1.5,
				"the two pins face opposite ways")
	# P2's map opens on P2's pad only, in P2's own half.
	var map2: MapPanel = _main.coop.map_panel
	var map1: MapPanel = _main.map_panel
	await _tap(1, JOY_BUTTON_BACK)
	await _frames(4)
	_check(map2.visible and not map1.visible, "P2's Create opens P2's map only")
	_check(_p1.controls_enabled and not _p2.controls_enabled, "P1 keeps playing while P2 reads the map")
	var close2: Button = map2.find_children("*", "Button", true, false)[0]
	_check(close2.mouse_filter == Control.MOUSE_FILTER_IGNORE, "P2's Close button ignores P1's mouse")
	await _click(close2.get_global_rect().get_center())
	_check(map2.visible, "P1's mouse does not close P2's map")
	_check(not map1.visible, "and not P1's map either")
	var split: SplitScreen = _main.split_screen
	var half1 := split.view(0).get_global_rect()
	var half2 := split.view(1).get_global_rect()
	var r2: Rect2 = map2.rect()
	_check(half2.encloses(r2), "P2's full map stays in P2's half")
	_check(not r2.intersects(half1), "P2's full map does not cross into P1's half")
	_check(map2.canvas().pins.size() == 2, "P2's full map pins both players")
	_check(map2.canvas().pin_map_position(1).distance_to(map2.canvas().world_to_map(
			Vector2(_p2.global_position.x, _p2.global_position.z))) < 0.01,
			"P2's full map pin matches P2's world position")
	await _check_full_map_fits(map2, _hud1, 1, "split P2")
	await _tap(1, JOY_BUTTON_B)
	await _frames(3)
	_check(not map2.visible and _p2.controls_enabled, "P2's Circle closes the map")
	# P1's pad opens P1's map in P1's half, and a blow on P1 shuts it.
	await _tap(0, JOY_BUTTON_BACK)
	await _frames(4)
	_check(map1.visible and not map2.visible, "P1's Create opens P1's map only")
	var r1: Rect2 = map1.rect()
	_check(half1.encloses(r1), "P1's full map stays in P1's half")
	_check(not r1.intersects(half2), "P1's full map does not cross into P2's half")
	await _check_full_map_fits(map1, _hud0, 0, "split P1")
	_p1.hurt.emit("hit")
	await _frames(3)
	_check(not map1.visible and _p1.controls_enabled, "a blow on P1 shuts P1's full map")
	await _tap(1, JOY_BUTTON_BACK)
	await _frames(3)
	_check(map2.visible, "P2 reopens the map")
	_p2.hurt.emit("hit")
	await _frames(3)
	_check(not map2.visible and _p2.controls_enabled, "a blow on P2 shuts P2's full map")
	# No overlap in split, at both sizes, with a talk and its mirror open.
	for i in SIZES.size():
		root.size = SIZES[i]
		await _frames(10)
		var share: SplitScreen = _main.split_screen
		var v0: Rect2 = share.view(0).get_global_rect()
		var v1: Rect2 = share.view(1).get_global_rect()
		var m0: Rect2 = _hud0.map.get_global_rect()
		var m1: Rect2 = _hud1.map.get_global_rect()
		_check(v0.encloses(m0), "split %dp: P1's minimap is inside P1's half" % SIZES[i].y)
		_check(v1.encloses(m1), "split %dp: P2's minimap is inside P2's half" % SIZES[i].y)
		_check(not m0.intersects(m1), "split %dp: the minimaps do not overlap each other" % SIZES[i].y)
		_no_overlap(m0, _hud_rects(_hud0, false), "split %dp P1" % SIZES[i].y)
		_no_overlap(m1, _hud_rects(_hud1, false), "split %dp P2" % SIZES[i].y)
		_main.talk_to(_main.villagers[0])
		await _frames(5)
		_no_overlap(m0, _hud_rects(_hud0, true), "split %dp P1 with talk" % SIZES[i].y)
		_no_overlap(m1, _hud_rects(_hud1, true), "split %dp P2 with mirror" % SIZES[i].y)
		_main.dialogue_panel.close()
		await _frames(4)
	root.size = SIZES[0]
	await _frames(4)
	# Stacked split: both minimaps and both full maps stay inside their own half.
	_main.split_screen.stacked = true
	await _frames(8)
	var stack: SplitScreen = _main.split_screen
	for slot in 2:
		var half_s: Rect2 = stack.view(slot).get_global_rect()
		var hud_s: Hud = [_hud0, _hud1][slot]
		_check(half_s.grow(1.0).encloses(hud_s.map.get_global_rect()),
				"stacked 1080p: P%d's minimap is inside P%d's half" % [slot + 1, slot + 1])
	await _tap_key(KEY_N)
	await _frames(5)
	var stacked_map1: Rect2 = map1.rect()
	_check(map1.visible and stack.view(0).get_global_rect().grow(1.0).encloses(stacked_map1),
			"stacked 1080p: P1's full map is inside P1's half: %s" % stacked_map1)
	_check(not stacked_map1.intersects(stack.view(1).get_global_rect()),
			"stacked 1080p: P1's full map does not cross into P2's half")
	await _tap_key(KEY_N)
	await _frames(3)
	await _tap(1, JOY_BUTTON_BACK)
	await _frames(5)
	var stacked_map2: Rect2 = map2.rect()
	_check(map2.visible and stack.view(1).get_global_rect().grow(1.0).encloses(stacked_map2),
			"stacked 1080p: P2's full map is inside P2's half: %s" % stacked_map2)
	await _tap(1, JOY_BUTTON_B)
	await _frames(3)
	_main.split_screen.stacked = false
	await _frames(6)
	_finished += 1


## The bandit's bars and the downed partner's timer stay readable beside the open map, side by side
## and in the short halves above and below.
func _check_fight_and_down() -> void:
	if _p2 == null:
		return
	var roamer: Bandit = _main.bandits[0]
	var home := roamer.global_position
	var idle := roamer.state
	_p1.global_position = Vector3(0, 0.05, 6)
	_p2.global_position = Vector3(1.4, 0.05, 6)
	roamer.global_position = Vector3(0, 0.05, -2)
	roamer.state = Bandit.State.CHASE
	await _frames(10)
	for slot in 2:
		var who: Player = [_p1, _p2][slot]
		var other: Player = [_p2, _p1][slot]
		var hud: Hud = [_hud0, _hud1][slot]
		var panel: MapPanel = _main.map_panel if slot == 0 else _main.coop.map_panel
		_sim.apply_hit(other.actor_id, 10000.0, 0.0)
		await _frames(10)
		_check(_sim.is_downed(other.actor_id), "P%d is down beside P%d" % [2 - slot, slot + 1])
		for stacked: bool in [false, true]:
			for size: Vector2i in [SIZES[0], SIZES[1]]:
				root.size = size
				_main.split_screen.stacked = stacked
				await _frames(8)
				await _tap(slot, JOY_BUTTON_BACK)
				await _frames(5)
				var at := "%s %s P%d" % ["stacked" if stacked else "side by side", size, slot + 1]
				var rect := panel.rect()
				var half: Rect2 = _main.split_screen.view(slot).get_global_rect()
				_check(panel.visible and who.controls_enabled == false, "%s: the map is open" % at)
				_check(half.grow(1.0).encloses(rect), "%s: the map stays in its half (%s)" % [at, rect])
				_check(hud._target_box.is_visible_in_tree() and hud._target_box.modulate.a > 0.0,
						"%s: the bandit's bars are up" % at)
				_check(not rect.intersects(hud._target_box.get_global_rect()),
						"%s: the map covers no target bars (%s vs %s)" % [at, rect, hud._target_box.get_global_rect()])
				_check(hud._down.is_visible_in_tree() and hud.down_text().contains(" down "),
						"%s: the partner's timer is up: %s" % [at, hud.down_text().get_slice("\n", 0)])
				_check(not rect.intersects(_words(hud._down)),
						"%s: the map covers no downed timer (%s vs %s)" % [at, rect, _words(hud._down)])
				_check(not rect.intersects(hud._vitals.get_global_rect()) and not rect.intersects(hud._sky.get_global_rect()),
						"%s: the map covers no vitals or clock" % at)
				var drawn := panel.canvas().size
				_check(drawn.y >= 180.0 and panel.canvas().map_rect().size.y >= 170.0,
						"%s: the map is still big enough to read (%s)" % [at, drawn])
				await _tap(slot, JOY_BUTTON_B)
				await _frames(3)
		_main.split_screen.stacked = false
		root.size = SIZES[0]
		_sim.revive(other.actor_id)
		await _frames(10)
	roamer.state = idle
	roamer.global_position = home
	await _frames(5)
	_finished += 1


## Side by side at 16:9 the backpack reaches the minimap's corner, so the minimap makes way.
func _check_inventory_and_minimap() -> void:
	if _p2 == null:
		return
	root.size = SIZES[0]
	await _frames(8)
	for slot in 2:
		var hud: Hud = [_hud0, _hud1][slot]
		var panel: InventoryPanel = _main.inventory_panel if slot == 0 else _main.coop.inventory_panel
		var corner := hud.map.get_global_rect()
		panel.open()
		await _frames(5)
		var back: Control = panel.find_children("*", "PanelContainer", true, false)[0]
		_check(back.get_global_rect().intersects(corner),
				"P%d's backpack reaches the minimap's place (%s vs %s)" % [slot + 1, back.get_global_rect(), corner])
		_check(not hud.map.visible, "P%d's minimap is out of the way of the backpack" % (slot + 1))
		panel.close()
		await _frames(3)
		_check(hud.map.visible, "P%d's minimap is back once the backpack shuts" % (slot + 1))
	_finished += 1


## P2 loads, or leaves, from the pause menu while P1 reads the map.
func _check_load_and_leave() -> void:
	if _p2 == null:
		return
	var map1: MapPanel = _main.map_panel
	_check(_main.save_game(), "a game to load is saved")
	for what: String in ["Load", "Leave co-op"]:
		map1.close()
		await _frames(3)
		await _tap(0, JOY_BUTTON_BACK)
		await _frames(3)
		await _tap(1, JOY_BUTTON_START)
		await _frames(3)
		_check(map1.visible and not _p1.controls_enabled and paused,
				"%s: P2 pauses while P1 reads the map" % what)
		if what == "Load":
			# Twice: it asks first.
			_main.pause_menu._load()
			_main.pause_menu._load()
		else:
			_main.pause_menu._leave()
		await _frames(8)
		_check(not paused, "%s: the world runs again" % what)
		_check(not map1.visible, "%s: P1's map is shut" % what)
		_check(_p1.controls_enabled, "%s: P1 has the controls" % what)
		_check(_hud0.map.visible, "%s: P1's minimap is back" % what)
	_check(_main.coop.second == null, "P2 has left")
	# The talk marker still finds the reeve without their body to read.
	var reeve: Array = _main.VILLAGERS[0]
	var kept: Array = _main.villagers.duplicate()
	_main.villagers.clear()
	var found: Variant = _main._objective_at("talk", reeve[0], _p1)
	_main.villagers.assign(kept)
	_check(found == Vector3(reeve[3].x, 0.0, reeve[3].y),
			"without the villager the talk marker is at their spot (%s)" % found)
	_finished += 1
