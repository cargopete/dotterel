extends SceneTree

var _failures := 0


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
	heard.clear()
	player.hurt.emit("block")
	player.hurt.emit("parry")
	_check(heard == ["hit", "hit"], "a blow taken on the guard does not sound like a wound: %s" % [heard])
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

	heard.clear()
	var hp: float = sim.vitals(player.actor_id)[0]
	var b: Bandit = main.spawn_bandit(player.global_position + Vector3(4, 0.2, 0), true)
	await _frames(200)
	_check(sim.vitals(player.actor_id)[0] < hp, "bandit closes and lands a blow (%.0f -> %.0f)" % [hp, sim.vitals(player.actor_id)[0]])
	var warned := heard.find("windup")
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
	var burnt: float = sim.vitals(player.actor_id)[4]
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

	await _check_bindings(player)
	await _check_animations(player)
	await _check_jump_clip(player)
	player.set_physics_process(false)
	await _check_rig("player", player, player._anim)
	player.set_physics_process(true)
	var foe: Bandit = main.spawn_bandit(player.global_position + Vector3(8, 0.2, 0), true)
	foe.set_physics_process(false)
	await _check_rig("bandit", foe, foe._anim)

	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _key(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)
	await process_frame
	await process_frame


func _check_bindings(player: Player) -> void:
	for code: Key in [KEY_J, KEY_F, KEY_Q, KEY_ALT]:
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
