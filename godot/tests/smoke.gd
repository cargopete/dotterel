extends SceneTree

var _failures := 0
## What reaches Master, for the checks that a sound comes out and not only that it was asked for.
var _tap := AudioEffectCapture.new()


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check_stream(sound: String, wav: AudioStreamWAV) -> void:
	var peak := 0
	var jump := 0
	var last := wav.data.decode_s16(0)
	for i in range(0, wav.data.size(), 2):
		var s := wav.data.decode_s16(i)
		peak = maxi(peak, absi(s))
		jump = maxi(jump, absi(s - last))
		last = s
	_check(peak > 20000 and peak < 32000, "%s is audible and unclipped (peak %d)" % [sound, peak])
	if wav.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		_check(absi(wav.data.decode_s16(0) - last) <= jump, "%s loops without a click" % sound)
	else:
		_check(absi(last) < 700, "%s ends in silence (%d)" % [sound, last])


## The loudest sample to reach Master in the next `ms`, in dBFS. Real milliseconds: the mixer keeps
## its own time whatever --fixed-fps says.
func _loudest_db(ms: int) -> float:
	_tap.clear_buffer()
	var peak := 0.0
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		await process_frame
		for frame in _tap.get_buffer(_tap.get_frames_available()):
			peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
		OS.delay_msec(8)
	return linear_to_db(maxf(peak, 1e-10))


## A missing bus sends its sounds to Master without a word, and a silent one swallows them.
func _check_buses(main: Node) -> void:
	AudioServer.add_bus_effect(0, _tap)
	for bus: String in ["Master", "Effects", "Ambience"]:
		var i := AudioServer.get_bus_index(bus)
		_check(i >= 0 and not AudioServer.is_bus_mute(i) and AudioServer.get_bus_volume_db(i) > -30.0, "the %s bus exists and is up" % bus)
	var effects := AudioServer.get_bus_index("Effects")
	var ambience := AudioServer.get_bus_index("Ambience")
	if effects < 0 or ambience < 0:
		return
	var at: Vector3 = main.player.global_position

	# One bus at a time, so that neither can stand in for the other.
	AudioServer.set_bus_mute(effects, true)
	var air: float = await _loudest_db(500)
	_check(main.sound._wind.playing and main.sound._wind.bus == &"Ambience" and air > -50.0, "the wind comes out of the Ambience bus (%.1f dBFS)" % air)
	AudioServer.set_bus_mute(effects, false)

	AudioServer.set_bus_mute(ambience, true)
	var levels := {}
	for sound: String in ["hit", "heavy_hit"]:
		# The same pitch for both.
		main.sound._rng.seed = 5
		main.sound.cue(sound, at)
		levels[sound] = await _loudest_db(600)
	_check(levels.hit > -20.0, "a blow comes out of the Effects bus (%.1f dBFS)" % levels.hit)
	_check(levels.heavy_hit - levels.hit > 2.0, "a heavy blow is louder than a light one at camera distance (%.1f against %.1f dBFS)" % [levels.heavy_hit, levels.hit])
	AudioServer.set_bus_mute(ambience, false)


## Every way a guard can meet a blow, from both sides, and the two wind-ups.
func _check_guard_cues(main: Node, heard: Array[String]) -> void:
	var player: Player = main.player
	player.global_position = Vector3(0, 0.1, 8)
	player._visual.rotation.y = 0.0
	player._yaw.rotation.y = 0.0
	var foe: Bandit = main.spawn_bandit(Vector3(0, 0.1, 6.6), true)
	# Still solid, so the blade can find them, but they do nothing unprompted.
	foe.set_physics_process(false)
	foe.rotation.y = PI
	await _frames(30)

	Input.action_press("guard")
	await _frames(30)
	heard.clear()
	var result := player.receive_attack(foe, Bandit.SWING)
	_check(result == "block" and heard == ["block"], "a blocked blow has its own sound: %s %s" % [result, heard])
	Input.action_release("guard")
	await _frames(40)
	Input.action_press("guard")
	await _frames(3)
	heard.clear()
	result = player.receive_attack(foe, Bandit.SWING)
	_check(result == "parry" and heard == ["parry"], "a parry has its own sound: %s %s" % [result, heard])
	await _frames(30)
	heard.clear()
	result = player.receive_attack(foe, Bandit.OVERHEAD)
	_check(result == "guard_break" and heard == ["guard_break"], "a broken guard has its own sound: %s %s" % [result, heard])
	Input.action_release("guard")
	await _frames(60)

	for expected: String in ["block", "guard_break"]:
		foe._enter(Bandit.State.GUARD)
		heard.clear()
		player.start_attack()
		await _frames(60)
		var met := heard.filter(func(cue): return cue in ["block", "guard_break", "hit", "heavy_hit"])
		_check(met == [expected], "the player's blow on a raised guard sounds as a %s: %s" % [expected, heard])

	heard.clear()
	foe._start_attack(Bandit.OVERHEAD)
	_check(heard == ["overhead"], "the overhead wind-up has its own sound: %s" % [heard])
	heard.clear()
	foe._start_attack(Bandit.SWING)
	_check(heard == ["windup"], "the swing wind-up keeps the old one: %s" % [heard])
	# Dead in the sim, so that the save and load below do not bring them back.
	foe.on_struck(main.sim.apply_hit(foe.actor_id, 999.0, 0.0))


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await _frames(90)
	var player: Player = main.player
	var terrain: Terrain = main.terrain
	var sim: SimWorld = main.sim

	_check(player.is_on_floor(), "player settles on the terrain")
	_check(absf(player.global_position.y) < 0.1, "player stands at ground height (y=%.3f)" % player.global_position.y)

	var normals: PackedVector3Array = terrain.mesh_instance.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	_check(normals[0].y > 0.5, "terrain mesh faces up")

	# A transposed heightfield renders perfectly and lets you walk into hills that are not drawn.
	_check(absf(terrain.vertex_height(10, 30) - terrain.vertex_height(30, 10)) > 0.5, "probe points are asymmetric")
	var space := player.get_world_3d().direct_space_state
	for v: Vector2i in [Vector2i(10, 30), Vector2i(30, 10), Vector2i(110, 40), Vector2i(20, 115), Vector2i(95, 100)]:
		var w := terrain.vertex_world(v.x, v.y)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(w.x, 50, w.z), Vector3(w.x, -50, w.z), 1))
		var got = hit.get("position", null)
		_check(got != null and absf(got.y - w.y) < 0.02, "collider matches mesh at %s: mesh %.3f, collider %s" % [v, w.y, got])

	# Hollin Bridge: the player starts on the village square, the river is carved to the south,
	# the bridge deck and the houses are solid, and the ground under the lanes is level.
	_check(Vector2(player.global_position.x, player.global_position.z).length() < 4.0, "player spawns on the village square")
	var bridge_z := Terrain.river_z(0.0)
	var bed := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(8, 50, bridge_z), Vector3(8, -50, bridge_z), 1))
	_check(not bed.is_empty() and bed.position.y < Terrain.WATER_Y - 0.5, "river channel is carved below the waterline: %s" % [bed.get("position", null)])
	var deck := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0, 50, bridge_z), Vector3(0, -50, bridge_z), 1))
	_check(not deck.is_empty() and absf(deck.position.y) < 0.15, "bridge deck is solid at street level: %s" % [deck.get("position", null)])
	var house := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-7, 50, -13), Vector3(-7, -50, -13), 1))
	_check(not house.is_empty() and house.position.y > 5.0, "houses have colliders: %s" % [house.get("position", null)])
	var lane := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0, 50, 8), Vector3(0, -50, 8), 1))
	_check(not lane.is_empty() and absf(lane.position.y) < 0.05, "the lane to the bridge is level")
	# The camera sits over the right shoulder. With a house on that side it must not end up beyond it.
	var wall := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-16, 1.8, -13), Vector3(-7, 1.8, -13), 1))
	player.global_position = Vector3(wall.position.x - 0.4, 0.05, -13)
	player._yaw.rotation.y = 0.0
	await _frames(10)
	var sight := PhysicsRayQueryParameters3D.create(player._yaw.global_position, player._camera.global_position, 1, [player.get_rid()])
	_check(space.intersect_ray(sight).is_empty(), "the camera stays on the player's side of a wall at their shoulder: %s" % player._camera.global_position)

	# Walk onto the bridge: the player crosses the deck without falling into the river.
	player.global_position = Vector3(0, 0.3, bridge_z - 12.0)
	Input.action_press("move_back")
	for i in 600:
		await physics_frame
		if player.global_position.z > bridge_z + 10.0:
			break
	Input.action_release("move_back")
	_check(player.global_position.z > bridge_z + 9.0 and player.global_position.y > -0.2, "player walks over the bridge to the far bank (z=%.1f, y=%.2f)" % [player.global_position.z, player.global_position.y])
	player.velocity = Vector3.ZERO
	player.global_position = Vector3(0, 0.5, 0)
	player._visual.rotation.y = 0.0  # face the dummy again
	await _frames(30)

	var results: Array[String] = []
	player.struck.connect(func(_t, r): results.append(r))

	for sound: String in main.sound._streams:
		_check_stream(sound, main.sound._streams[sound])
	await _check_buses(main)
	# The birds call when they like; everything else must have a cause.
	var heard: Array[String] = []
	# The roaming bandit's patrol is heard too, so he holds still while we listen.
	for roamer: Bandit in main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
		roamer.velocity = Vector3.ZERO
	main.sound.played.connect(func(cue):
		if cue not in Soundscape.AMBIENT:
			heard.append(cue))
	await _frames(30)
	_check(heard.is_empty(), "standing still is quiet: %s" % [heard])

	for i in 4:
		_check(player.start_attack(), "swing %d starts" % (i + 1))
		await _frames(40)
	_check(results == ["flinch", "stagger", "stagger", "knockdown"], "one hit per swing, stability ladder: %s" % [results])
	# A swing may lunge a stride towards the target; footsteps are checked further down.
	var blows := heard.filter(func(cue): return cue != "step")
	_check(blows == ["swing", "hit", "swing", "heavy_hit", "swing", "heavy_hit", "swing", "heavy_hit", "fall"], "each swing and hit is heard once: %s" % [heard])

	var pv := sim.vitals(player.actor_id)
	var dv := sim.vitals(main.dummy.actor_id)
	_check(absf(pv[4] - 4 * 12.0 * 0.03) < 0.01, "3%% of stamina spent is burnt (%.3f)" % pv[4])
	_check(is_equal_approx(dv[0], 100.0 - 4 * 18.0), "dummy took 4 x 18 damage (%.1f)" % dv[0])

	# The pack: worn costs the dodge its i-frames, dropped it lies where you left it.
	_check(sim.modifiers()[2] == 0.0, "worn pack removes dodge i-frames")
	_check(player.start_dodge(Vector3.RIGHT) and player.receive_hit(5.0, 0.0) != "dodged", "dodge with the pack on is hit")
	await _frames(40)
	_check(sim.drop_pack() and sim.dropped_pack().size() == 1, "pack drops at your feet")
	_check(sim.modifiers()[2] == 1.0, "i-frames return without the pack")
	heard.clear()
	_check(player.start_dodge(Vector3.LEFT) and player.receive_hit(5.0, 0.0) == "dodged", "dodge without the pack is clean")
	_check(heard == ["dodge"], "a dodged blow makes no hit sound: %s" % [heard])
	await _frames(40)
	_check(not sim.pick_up_pack(), "pack out of reach after dodging away")
	player.global_position = sim.dropped_pack()[0]
	sim.set_position(player.actor_id, player.global_position)
	_check(sim.pick_up_pack(), "pack picked up when standing on it")

	var t := sim.temperature()
	_check(sim.build_fire(), "fire built from the pack's firewood")
	var warm := sim.temperature()
	_check(is_equal_approx(warm[1] - t[1], 15.0), "fire adds 15 degrees felt")
	await _frames(2)
	_check(main._fire_nodes.size() == 1, "fire is drawn")
	_check(main._fire_nodes[0].find_children("*", "AudioStreamPlayer3D", true, false).any(func(p): return p.playing), "fire crackles")

	var r := sim.rest(4, 4, 0, 1.0)
	_check(r[0] == 8 and r[1] == 0, "guarded rest runs 8 hours unambushed: %s" % [r])
	await _frames(2)
	_check(main._fire_nodes.size() == 0, "fire burnt out during the rest")

	var stood := player.global_position
	await _check_guard_cues(main, heard)
	player.global_position = stood
	await _frames(30)

	heard.clear()
	var hp: float = sim.vitals(player.actor_id)[0]
	var b: Bandit = main.spawn_bandit(player.global_position + Vector3(4, 0.2, 0), true)
	await _frames(200)
	_check(sim.vitals(player.actor_id)[0] < hp, "bandit closes and lands a blow (%.0f -> %.0f)" % [hp, sim.vitals(player.actor_id)[0]])
	# Which attack he opens with is his own roll, and each has its wind-up.
	var warned := heard.find_custom(func(cue): return cue in ["windup", "overhead"])
	_check(heard.has("step") and warned >= 0 and warned < heard.find("hurt"), "bandit is heard coming and winding up before he hits: %s" % [heard])
	b.on_struck(sim.apply_hit(b.actor_id, 999.0, 0.0))
	_check(b.state == Bandit.State.DEAD, "bandit dies")

	await _frames(2)
	heard.clear()
	# Walks into the body on the way, which must not make it take steps.
	var from := player.global_position
	Input.action_press("move_right")
	await _frames(90)
	Input.action_release("move_right")
	var strides := Vector2(player.global_position.x - from.x, player.global_position.z - from.z).length() / 1.4
	_check(heard.count("step") == heard.size() and absf(heard.size() - strides) <= 1.0, "footsteps match the ground covered: %d heard, %.1f strides" % [heard.size(), strides])
	await _frames(20)
	heard.clear()
	player.global_position = Vector3(0, 0.1, 0)
	await _frames(20)
	_check(heard.is_empty(), "being moved is not walking: %s" % [heard])
	_check(Soundscape.wind_level(14.0) > Soundscape.wind_level(0.0), "wind rises with height")
	_check(Soundscape.caller_at(12.0) == "robin" and Soundscape.caller_at(0.0) == "owl", "robins by day, owls by night")
	var mute := InputEventKey.new()
	mute.physical_keycode = KEY_M
	mute.pressed = true
	Input.parse_input_event(mute)
	# Input arrives per drawn frame, and a slow machine fits several physics ticks into one.
	await process_frame
	await process_frame
	_check(AudioServer.is_bus_mute(0), "M mutes the game")

	var path := "user://smoke.ron"
	# The blow-while-down check below presses save; it must not reach camp.ron.
	main.save_path = path
	_check(main.save_game(path), "save writes")
	var saved: String = sim.save_string()
	var before := player.global_position
	player.global_position += Vector3(5, 3, 5)
	sim.apply_hit(main.dummy.actor_id, 10.0, 10.0)
	_check(sim.save_string() != saved, "state changed after save")
	_check(main.load_game(path), "load reads")
	_check(sim.save_string() == saved, "load restores the sim exactly")
	_check(player.global_position.distance_to(before) < 0.001, "load restores the player position")

	# The bandit is spawned again on load, and must not carry off a player at the world origin.
	player.recover()
	player.global_position = Vector3.ZERO
	await _frames(10)
	_check(main.save_game(path) and main.load_game(path), "save and load at the spawn")
	await _frames(10)
	_check(player.global_position.length() < 0.1, "loading at the spawn leaves the player there: %s" % player.global_position)

	# Space jumps: off the ground for a price, with no dodge or second jump until landing.
	_check(player.is_on_floor(), "player is grounded before the jump")
	# Loading brought the roaming bandit back, awake; still them again while we listen.
	for roamer: Bandit in main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
		roamer.velocity = Vector3.ZERO
	var burnt: float = sim.vitals(player.actor_id)[4]
	heard.clear()
	var jump := InputEventKey.new()
	jump.physical_keycode = KEY_SPACE
	jump.pressed = true
	Input.parse_input_event(jump)
	await process_frame
	await process_frame
	await _frames(10)
	_check(not player.is_on_floor() and player.global_position.y > 0.5, "Space leaves the ground (y=%.2f)" % player.global_position.y)
	_check(sim.vitals(player.actor_id)[4] > burnt, "jumping spends stamina")
	_check(not player.start_jump() and not player.start_dodge(Vector3.RIGHT), "no second jump or dodge in the air")
	await _frames(60)
	_check(player.is_on_floor() and absf(player.global_position.y) < 0.1, "player lands again (y=%.3f)" % player.global_position.y)
	_check(heard == ["jump", "land"], "a jump is heard leaving the ground and coming down: %s" % [heard])

	# Half a metre is where a waking player is put down; three metres is a fall.
	for drop: Array in [[0.5, []], [3.0, ["land"]]]:
		heard.clear()
		player.global_position = Vector3(0, drop[0], 8)
		await _frames(60)
		_check(heard == drop[1], "a drop of %.1f m sounds as %s: %s" % [drop[0], drop[1], heard])

	# The killing blow, far from where the player wakes. It has to be heard, and waking is silent.
	main.sound.toggle_mute()
	var ambience := AudioServer.get_bus_index("Ambience")
	if ambience >= 0:
		AudioServer.set_bus_mute(ambience, true)
	await _loudest_db(600)
	# On the ground, so that nothing is heard but the blow.
	var fell := Vector3(0, Terrain.height_fn(0, 70) + 0.2, 70)
	player.global_position = fell
	await _frames(120)
	_check(player.is_on_floor(), "player stands on the hillside before the blow")
	fell = player.global_position
	heard.clear()
	_check(player.receive_hit(999.0, 0.0).ends_with("+dead"), "the blow kills")
	# Waking waits for DEFEAT_S, longer than the blow sounds, so the listener is carried off here
	# to show that the sound does not depend on where he stood.
	player.global_position = Vector3(0, 0.1, 8)
	var last := await _loudest_db(600)
	_check(heard == ["hurt", "fall"] and last > -12.0, "the killing blow is heard away from where it fell: %s at %.1f dBFS" % [heard, last])
	await _frames(int(main.DEFEAT_S * 60.0) + 60)
	_check(player.global_position.distance_to(Vector3(0, 0.1, 8)) > 4.0, "the player has woken elsewhere")
	_check(heard == ["hurt", "fall"], "nothing lands on waking: %s" % [heard])

	await _check_bindings(player)
	await _check_animations(player)
	await _check_jump_clip(player)
	player.set_physics_process(false)
	await _check_rig("player", player, player._anim)
	player.set_physics_process(true)
	var foe: Bandit = main.spawn_bandit(player.global_position + Vector3(8, 0.2, 0), true)
	foe.set_physics_process(false)
	await _check_rig("bandit", foe, foe._anim)

	# A script that calls start_jump() between physics frames gets the same jump as the F key.
	player.recover()
	sim.revive(player.actor_id)
	player.global_position = Vector3(0, 0.1, 0)
	Input.action_press("move_back")
	Input.action_press("sprint")
	await _frames(30)
	_check(player.start_jump(), "a direct start_jump() jumps")
	await _frames(4)
	Input.action_release("move_back")
	Input.action_release("sprint")
	var takeoff := Vector2(player.velocity.x, player.velocity.z).length()
	await _frames(4)
	var carried := Vector2(player.velocity.x, player.velocity.z).length()
	_check(takeoff > Player.WALK_SPEED and is_equal_approx(carried, takeoff), "it keeps its take-off speed (%.2f -> %.2f)" % [takeoff, carried])
	_check(not player.start_jump() and not player.start_dodge(Vector3.RIGHT), "and allows no second jump or dodge in the air")
	await _frames(90)

	# The terrain stops 128 m out. Walking and hopping at any edge must not leave it.
	var edges := {"north": Vector3.FORWARD, "south": Vector3.BACK, "east": Vector3.RIGHT, "west": Vector3.LEFT}
	for side: String in edges:
		var out: Vector3 = edges[side]
		var at := out * 122.0
		player.recover()
		sim.revive(player.actor_id)
		player.global_position = Vector3(at.x, terrain.height_at(at.x, at.z) + 0.3, at.z)
		player._yaw.rotation.y = atan2(-out.x, -out.z)
		await _frames(30)
		Input.action_press("move_forward")
		var furthest := 0.0
		var lowest := player.global_position.y
		for i in 180:
			if i % 6 < 2:
				jump.pressed = i % 6 == 0
				Input.parse_input_event(jump)
			await physics_frame
			furthest = maxf(furthest, player.global_position.dot(out))
			lowest = minf(lowest, player.global_position.y)
		Input.action_release("move_forward")
		_check(furthest < (Terrain.SIZE - 1) * 0.5 and lowest > 0.0, "the %s edge holds the player (furthest %.1f m, lowest y=%.1f)" % [side, furthest, lowest])

	# A blow has to show on a textured model, and clear again. Twice over, the second mid-flash.
	var struck: Bandit = main.spawn_bandit(player.global_position + Vector3(12, 0.2, 0), false)
	struck.set_physics_process(false)
	for target: Node3D in [main.dummy, struck]:
		var body: MeshInstance3D = target.find_children("*", "MeshInstance3D", true, false)[0]
		var skin := body.get_active_material(0) as StandardMaterial3D
		var tint := skin.albedo_color
		_check(body.material_overlay == null, "%s is unmarked before a hit" % target.get_script().get_global_name())
		target.on_struck("flinch")
		var first := body.material_overlay as StandardMaterial3D
		_check(first != null and first.albedo_color.a > 0.5, "a hit changes the material on the %s" % target.get_script().get_global_name())
		await create_timer(0.1).timeout
		target.on_struck("flinch")
		await create_timer(0.2).timeout
		_check(body.material_overlay != null, "a second hit flashes for its full time")
		await create_timer(0.3).timeout
		_check(body.material_overlay == null and body.get_active_material(0) == skin and skin.albedo_color == tint,
			"the material returns to normal")

	# A blow taken on a lit wind-up does not wipe the warning.
	struck.state = Bandit.State.WINDUP
	struck.attack = Bandit.OVERHEAD
	struck._timing = main.sim.attack_timing(Bandit.OVERHEAD)
	struck._telegraph(0.1)
	var warning: StandardMaterial3D = struck._mat
	var lit_colour := warning.albedo_color
	struck.on_struck("flinch")
	await create_timer(0.1).timeout
	_check(lit_colour != Bandit.BASE_COLOUR and warning.albedo_color == lit_colour, "a blow leaves the warning colour on: %s" % warning.albedo_color)

	await _check_defeat(main)

	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


## Struck down, he is seen to fall and lies there, deaf to the keys, before he wakes.
func _check_defeat(main: Node3D) -> void:
	var player: Player = main.player
	var sim: SimWorld = main.sim
	player.recover()
	sim.revive(player.actor_id)
	player.global_position = Vector3(0, 0.1, 6)
	await _frames(30)
	var fell_at := player.global_position
	var hour := sim.hour_of_day()
	var saved := FileAccess.get_md5(main.save_path)
	main.inventory_panel.open()
	player.receive_hit(999.0, 0.0)
	await _frames(2)
	_check(not main.inventory_panel.visible and not main.inventory_panel.can_open.call(), "the pack shuts as he falls, and stays shut")
	Input.action_press("move_back")
	Input.action_press("guard")
	var save := InputEventAction.new()
	save.action = "save"
	save.pressed = true
	main._unhandled_input(save)
	# Long enough to see: this fails if he wakes at once.
	await _frames(43)
	var clip := player._anim.assigned_animation
	_check(clip == "death" and not sim.is_alive(player.actor_id), "his death is seen before he wakes (%s)" % clip)
	_check(player.global_position.distance_to(fell_at) < 0.1 and not player.guarding() and not player.start_jump(), "and he lies where he fell")
	_check(FileAccess.get_md5(main.save_path) == saved, "with no saving while he does")
	Input.action_release("move_back")
	Input.action_release("guard")
	await _frames(maxi(int(main.DEFEAT_S * 60) - 45, 0) + 40)
	_check(sim.is_alive(player.actor_id) and player._anim.current_animation == "idle"
		and absf(fposmod(sim.hour_of_day() - hour, 24.0) - 6.0) < 0.5, "then he wakes six hours on (%s)" % player._anim.current_animation)

	# Cold or hunger: the sim kills him and no blow reaches the body.
	sim.apply_hit(player.actor_id, 999.0, 0.0)
	await _frames(45)
	clip = player._anim.assigned_animation
	_check(clip == "death" and not player.start_jump(), "a death with no blow drops him too (%s)" % clip)


func _key(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)
	await process_frame
	await process_frame


func _check_bindings(player: Player) -> void:
	# Headless cannot capture the mouse, so it is free here: this click must only take it back.
	player.recover()
	await _frames(60)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	player._unhandled_input(click)
	await _frames(2)
	_check(not player.swinging(), "a click with the mouse free does not swing")
	for code: Key in [KEY_F, KEY_Q, KEY_ALT]:
		player.recover()
		await _frames(60)
		await _key(code, true)
		await _frames(2)
		var dodge := code == KEY_Q or code == KEY_ALT
		_check(player.dodging() if dodge else player.swinging(), "%s %s" % [OS.get_keycode_string(code), "dodges" if dodge else "swings"])
		await _key(code, false)
	await _frames(60)
	await _key(KEY_K, true)
	await _frames(5)
	_check(player.guarding(), "holding K guards")
	await _key(KEY_K, false)
	await _frames(5)
	_check(not player.guarding(), "letting go of K lowers the guard")


func _check_jump_clip(player: Player) -> void:
	player.recover()
	await _frames(60)
	await _key(KEY_SPACE, true)
	await _frames(12)
	_check(player._anim.current_animation == "jump", "jumping plays jump (%s)" % player._anim.current_animation)
	await _key(KEY_SPACE, false)
	await _frames(60)


## A skeleton with bones, and five clips that each pose it differently.
func _check_rig(who: String, body: Node3D, anim: AnimationPlayer) -> void:
	var skeletons := body.find_children("*", "Skeleton3D", true, false)
	var bones: int = (skeletons[0] as Skeleton3D).get_bone_count() if skeletons.size() == 1 else 0
	_check(bones > 0, "%s has a skeleton (%d bones)" % [who, bones])
	if bones == 0:
		return
	var skeleton: Skeleton3D = skeletons[0]
	var poses := {}
	for clip: String in ["idle", "walk", "run", "jump", "attack"]:
		anim.play(clip, 0.0)
		anim.seek(anim.current_animation_length * 0.4, true)
		await process_frame
		var pose: Array[Quaternion] = []
		for i in bones:
			pose.append(skeleton.get_bone_pose_rotation(i))
		_check(anim.current_animation == clip and anim.get_animation(clip).get_track_count() > 10, "%s plays a skeletal %s clip" % [who, clip])
		for other: String in poses:
			var apart := 0.0
			for i in bones:
				apart = maxf(apart, pose[i].angle_to(poses[other][i]))
			_check(apart > 0.1, "%s: %s and %s pose the bones differently (%.2f rad)" % [who, clip, other, apart])
		poses[clip] = pose
	anim.play(&"idle")


func _check_animations(player: Player) -> void:
	var anim: AnimationPlayer = player.find_child("AnimationPlayer", true, false)
	player.recover()
	player.global_position = Vector3(0, 0.1, 6)
	await _frames(30)
	_check(anim.current_animation == "idle", "standing plays idle (%s)" % anim.current_animation)
	Input.action_press("move_back")
	await _frames(20)
	_check(anim.current_animation == "walk", "moving plays walk (%s)" % anim.current_animation)
	Input.action_press("sprint")
	await _frames(20)
	_check(anim.current_animation == "run", "sprinting plays run (%s)" % anim.current_animation)
	Input.action_release("sprint")
	player.start_attack()
	await _frames(20)
	_check(anim.current_animation == "attack", "walking does not override the attack (%s)" % anim.current_animation)
	await _frames(60)
	_check(anim.current_animation == "walk", "walking resumes after the attack (%s)" % anim.current_animation)
	Input.action_release("move_back")
	player.receive_hit(1.0, 1000.0)
	await _frames(5)
	_check(anim.current_animation == "knockdown", "a heavy blow knocks him down (%s)" % anim.current_animation)
	await _frames(60)
	_check(anim.current_animation == "getup", "and he gets up (%s)" % anim.current_animation)
	await _frames(60)
	_check(anim.current_animation == "idle", "to stand again (%s)" % anim.current_animation)
	player.receive_hit(1.0, 1.0)
	await _frames(5)
	_check(anim.current_animation == "hit", "a light blow plays hit (%s)" % anim.current_animation)
	await _frames(60)
	player.start_dodge(Vector3.ZERO)
	await _frames(5)
	_check(anim.current_animation == "dodge_back", "a standing dodge plays the backward clip (%s)" % anim.current_animation)
	await _frames(60)
	player._anim.act(&"death")
	player.recover()
	Input.action_press("move_back")
	await _frames(20)
	_check(anim.current_animation == "walk", "after a death and a recovery he animates again (%s)" % anim.current_animation)
	Input.action_release("move_back")
