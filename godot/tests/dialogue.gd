extends SceneTree
## Talking to the villagers with the real keys: one quest branch from refusal to reward, the flag
## one villager gives that opens a reply with another, E beside the bed and a pickup, and the walk
## to the evening spots and back.
##   godot --headless --fixed-fps 60 -s res://tests/dialogue.gd

## A script error ends only its coroutine, so count the sections that got to the end.
const SECTIONS := 6

var _failures := 0
var _finished := 0
var _main: Node3D
var _player: Player
var _sim: SimWorld
var _panel: DialoguePanel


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


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		# Built-in actions such as ui_cancel match on the logical key.
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		# Input arrives per drawn frame.
		await process_frame
		await process_frame
	await _frames(2)


func _stand_at(x: float, z: float) -> void:
	_player.global_position = Vector3(x, _main.terrain.height_at(x, z) + 0.05, z)
	_player.velocity = Vector3.ZERO
	await _frames(10)


func _villager(id: String) -> Villager:
	for v: Villager in _main.villagers:
		if v.dialogue.id == id:
			return v
	return null


## Stands in front of a villager and presses E.
func _talk(id: String) -> void:
	var v := _villager(id)
	var at := v.global_position + v.global_basis.z * 1.3
	await _stand_at(at.x, at.z)
	await _key(KEY_E)


func _replies() -> PackedStringArray:
	var out := PackedStringArray()
	for b in _panel.replies():
		out.append(b.text)
	return out


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	await _frames(60)
	_player = _main.player
	_sim = _main.sim
	_panel = _main.dialogue_panel
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED

	_check_files()
	await _check_branch()
	await _check_far_bank()
	await _check_use_key()
	await _check_schedule()
	await _check_early_kill()

	_check(_finished == SECTIONS, "every section ran to the end (%d of %d)" % [_finished, SECTIONS])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _check_files() -> void:
	_check(_main.villagers.size() == 3, "three villagers stand in Hollin Bridge")
	var arm: SpringArm3D = _player.find_children("*", "SpringArm3D", true, false)[0]
	for v: Villager in _main.villagers:
		_check(v.anim.current_animation == "Idle", "%s idles" % v.dialogue.id)
		_check(v.collision_layer & _player.collision_mask != 0 and v.collision_layer & arm.collision_mask == 0,
				"%s stops the player but not the camera" % v.dialogue.id)
		for i in _main.pickups.size():
			var gap: float = v.global_position.distance_to(_main.pickups[i].global_position)
			if gap < 1.5:
				_check(false, "%s stands on pickup %d" % [v.dialogue.id, i])
	var broken := {"id": "x", "name": "X", "entries": [{"node": "gone"}],
			"nodes": {"a": {"line": "Hm.", "choices": [{"text": "Go", "to": "nowhere", "do": [{"pay": 1}]}]}}}
	var problems := Dialogue.validate(broken)
	_check(problems.size() == 3, "a broken file is refused: %s" % [problems])
	_finished += 1


func _check_branch() -> void:
	await _talk("reeve")
	var reeve := _villager("reeve")
	_check(_panel.visible and _panel.node == "greet" and _replies().size() == 3, "E opens the reeve's greeting")
	_check(not _player.controls_enabled, "the player stands while talking")
	_check(reeve.anim.current_animation == "Interact", "the reeve gestures as he talks")
	await _key(KEY_3)
	_check(_panel.node == "refused" and _sim.flags().has("refused_reeve"), "refusing sets a flag")
	_check(_sim.quest_state("cold_hearth") == "", "and starts nothing")
	await _key(KEY_1)
	_check(not _panel.visible and _player.controls_enabled, "the last reply ends the talk")
	_check(reeve.anim.current_animation == "Idle", "he goes back to idling")

	await _talk("innkeeper")
	_check(_panel.node == "gossip", "the innkeeper has heard about the refusal")
	await _key(KEY_ESCAPE)
	_check(not _panel.visible, "Esc walks away")

	await _talk("reeve")
	_check(_panel.node == "again", "the reeve remembers")
	await _key(KEY_1)
	_check(_sim.quest_stage("cold_hearth") == "wood", "accepting starts the quest and counts as the talk")
	await _key(KEY_E)
	_check(not _panel.visible, "E walks away")

	for i in range(1, 7):
		_sim.pick_up(i, "firewood")
	await _frames(20)
	_check(_sim.quest_stage("cold_hearth") == "road", "six bundles move it on")
	await _talk("reeve")
	_check(_panel.node == "road" and _replies().size() == 1, "no word of the bridge yet: %s" % [_replies()])
	_panel.close()

	await _talk("wenna")
	await _key(KEY_1)
	_check(_sim.flags().has("knows_far_bank"), "asking Wenna sets a flag")
	_panel.close()
	await _talk("reeve")
	_check(_replies().size() == 2, "which opens a reply with the reeve")
	await _key(KEY_1)
	_check(_panel.node == "bridge", "and he answers it")
	_panel.close()
	_finished += 1


func _check_far_bank() -> void:
	var z := Terrain.river_z(0.0) + 10.0
	await _stand_at(0.0, z)
	_check(_sim.quest_stage("cold_hearth") == "slipped", "crossing the river slips past the bandit")
	_check(_sim.coin() == 5, "and pays five coin")
	await _talk("reeve")
	_check(_panel.node == "slipped", "the reeve knows how it went")
	_panel.close()
	_finished += 1


func _check_use_key() -> void:
	var inn := _sim.inn_bed()
	await _stand_at(inn.x, inn.z + 0.5)
	await _key(KEY_E)
	_check(_main.rest_menu.visible and not _panel.visible, "E by the inn bed still rests")
	_main.rest_menu.close()
	# Between the innkeeper and the bed, the nearer one wins.
	var keeper := _villager("innkeeper").global_position
	await _stand_at(lerpf(keeper.x, inn.x, 0.3), lerpf(keeper.z, inn.z, 0.3))
	await _key(KEY_E)
	_check(_panel.visible and not _main.rest_menu.visible, "nearer the innkeeper, E talks")
	_panel.close()

	# A thing on the ground is taken before anyone is spoken to.
	var v := _villager("wenna")
	var item: Node3D = _main.pickups[_main.pickups.size() - 1]
	item.global_position = v.global_position + v.global_basis.z * 0.8
	await _talk("wenna")
	_check(not item.visible and not _panel.visible, "E picks up before it talks")

	await _talk("wenna")
	_player.hurt.emit("hit")
	await _frames(2)
	_check(not _panel.visible and _player.controls_enabled, "a blow ends the talk")

	# Cold and hunger kill with no blow: the talk must end as he drops, not as he wakes.
	await _talk("wenna")
	_check(_panel.visible, "she talks again")
	_sim.apply_hit(_player.actor_id, 1000.0, 0.0)
	await _frames(2)
	_check(not _sim.is_alive(_player.actor_id) and not _panel.visible, "dying with no blow ends the talk at once")
	await _frames(int(_main.DEFEAT_S * 60) + 30)
	_finished += 1


## Winds the clock on to `hour` of the day.
func _wait_until(hour: float) -> void:
	_sim.wait(int(fposmod(hour - _sim.hour_of_day(), 24.0) * 3600.0))


## Whether every villager stands idle on spot 0 (day) or 1 (evening).
func _all_at(spot: int) -> bool:
	return _main.villagers.all(func(v: Villager):
		return Vector2(v.position.x, v.position.z).distance_to(Vector2(v.spots[spot].x, v.spots[spot].y)) < 0.05 \
				and v.anim.assigned_animation == "Idle")


## Metres from the line `v` walks to the nearest house, pickup or the inn bed.
func _clearance(v: Villager) -> float:
	var from := Vector2(v.spots[0].x, v.spots[0].y)
	var to := Vector2(v.spots[1].x, v.spots[1].y)
	var best := INF
	for i in 21:
		var p := from.lerp(to, i / 20.0)
		best = minf(best, VillageLayout.footprint_distance(p.x, p.y))
		for item: Node3D in _main.pickups:
			best = minf(best, p.distance_to(Vector2(item.global_position.x, item.global_position.z)))
	var bed := _sim.inn_bed()
	# Nor may an evening spot crowd the bed, or E there would talk when the player means to sleep.
	return minf(best, to.distance_to(Vector2(bed.x, bed.z)) - _main.TALK_RANGE)


func _check_schedule() -> void:
	await _stand_at(0.0, 0.0)
	for v: Villager in _main.villagers:
		_check(_clearance(v) > 0.5, "%s has a clear walk: %.2f m" % [v.dialogue.id, _clearance(v)])

	_wait_until(12.0)
	await _frames(600)
	_check(_all_at(0), "by day they stand at their day spots")
	_wait_until(20.0)
	await _frames(30)
	var reeve := _villager("reeve")
	_check(reeve.anim.assigned_animation == "Walking_A" and not _all_at(1), "at dusk they set off walking")
	await _talk("reeve")
	var held := reeve.position
	await _frames(30)
	_check(_panel.visible and reeve.position == held, "a villager stops to talk")
	_panel.close()
	await _stand_at(0.0, 0.0)
	await _frames(600)
	_check(_all_at(1), "and arrive at their evening spots")

	_wait_until(8.0)
	await _frames(600)
	_check(_all_at(0), "by morning they are back")

	_wait_until(20.0)
	await _frames(2)
	_check(_main.save_game("user://evening.ron"), "saved in the evening")
	_wait_until(8.0)
	_check(_main.load_game("user://evening.ron") and _all_at(1), "loading it puts them straight there")
	_finished += 1


## The only bandit dies before the sixth log, so nothing is left to kill at the road stage.
func _check_early_kill() -> void:
	_main.queue_free()
	await _frames(5)
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	await _frames(30)
	_sim = _main.sim
	var bandit: Bandit = _main.bandits[0]
	_sim.start_quest("cold_hearth")
	_sim.report_event("talk", "reeve", 1)
	bandit.on_struck(_sim.apply_hit(bandit.actor_id, 999.0, 0.0))
	await _frames(10)
	for i in range(1, 7):
		_sim.pick_up(i, "firewood")
	await _frames(20)
	_check(_sim.quest_stage("cold_hearth") == "cleared", "a bandit killed early leaves the road clear")
	_finished += 1
