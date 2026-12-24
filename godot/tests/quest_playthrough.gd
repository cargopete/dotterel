extends SceneTree
## The first quest from Bram's counter to its end, both ways, with the real keys: walk into the
## camp, fight or search the chest, lose a fight on the way, and at every stage save, start the
## game afresh and load. Moves between places by teleport; the last stretch into camp is walked.
##   godot --headless --fixed-fps 60 -s res://tests/quest_playthrough.gd [-- <folder for stills>]
## Stills are only taken when a folder is given and the game is rendered.

const TALLY := "reeves_tally"
const SAVE := "user://quest_playthrough.ron"
## A script error ends only its coroutine, so count the branches that got to the end.
const BRANCHES := 5

var _failures := 0
var _finished := 0
var _main: Node3D
var _player: Player
var _sim: SimWorld
var _panel: DialoguePanel
var _stills := ""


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
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		# Input arrives per drawn frame.
		await process_frame
		await process_frame
	await _frames(2)


func _still(name: String) -> void:
	if _stills.is_empty() or DisplayServer.get_name() == "headless":
		return
	await _frames(20)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/quest_%s.png" % [_stills, name])


## A new game in place of the old one, as after quitting. The bandit is held still unless a
## section lets him go.
func _start() -> void:
	if _main:
		_main.queue_free()
		await _frames(2)
	_main = load("res://main.tscn").instantiate()
	# Never the player's own save: XDG_DATA_HOME does not move user:// on macOS.
	_main.save_path = SAVE
	root.add_child(_main)
	await _frames(30)
	_player = _main.player
	_sim = _main.sim
	_panel = _main.dialogue_panel
	_hold_bandit()


func _hold_bandit() -> void:
	for b: Bandit in _main.bandits:
		# Still solid while held, so the sword can find him.
		b.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE
		b.process_mode = Node.PROCESS_MODE_DISABLED


func _stage() -> String:
	return _sim.quest_stage(TALLY)


func _count(item: String) -> int:
	var n := 0
	for from_pack: bool in [false, true]:
		for stack: Dictionary in _sim.stacks(from_pack):
			if stack["name"] == item:
				n += stack["count"]
	return n


## Saves with the key, starts the game afresh, loads with the key and compares.
func _through_a_save(label: String) -> void:
	var stage := _stage()
	var book := _count("tally book")
	var coin := _sim.coin()
	var flags := _sim.flags()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	await _key(KEY_F5)
	_check(FileAccess.file_exists(SAVE), "%s: saved" % label)
	await _start()
	_check(_stage() == "", "%s: a new game has no quest yet" % label)
	await _key(KEY_F9)
	_hold_bandit()
	await _frames(10)
	_check(_stage() == stage and _count("tally book") == book and _sim.coin() == coin and _sim.flags() == flags,
			"%s: loaded at '%s' with %d book, %d coin" % [label, _stage(), _count("tally book"), _sim.coin()])


func _stand_at(x: float, z: float) -> void:
	_player.global_position = Vector3(x, _main.terrain.height_at(x, z) + 0.05, z)
	_player.velocity = Vector3.ZERO
	await _frames(10)


func _face(at: Vector3) -> void:
	var to := at - _player.global_position
	_player._yaw.rotation.y = atan2(-to.x, -to.z)


func _villager(id: String) -> Villager:
	for v: Villager in _main.villagers:
		if v.dialogue.id == id:
			return v
	return null


func _talk(id: String) -> void:
	var v := _villager(id)
	var at := v.global_position + v.global_basis.z * 1.3
	await _stand_at(at.x, at.z)
	_face(v.global_position)
	await _key(KEY_E)


## Presses the number of the reply that leads to `node`; "" is one that ends the talk. Chosen by
## where it goes, so that rewording a line does not fail the test.
func _reply(node: String) -> void:
	var choices: Array = _panel.speaker.dialogue.choices(_sim, _panel.node)
	for i in choices.size():
		if choices[i].get("to", "") == node:
			await _key(KEY_1 + i)
			return
	_check(false, "%s has a reply leading to '%s'" % [_panel.node, node])


## Holds W towards `goal` until `done` or the time runs out.
func _walk(goal: Vector3, done: Callable, frames: int) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_W
	ev.keycode = KEY_W
	ev.pressed = true
	Input.parse_input_event(ev)
	for i in frames:
		if done.call():
			break
		_face(goal)
		await physics_frame
	ev = ev.duplicate()
	ev.pressed = false
	Input.parse_input_event(ev)
	await _frames(20)


func _take_the_quest() -> void:
	await _talk("innkeeper")
	_check(_panel.visible and _panel.node == "greet", "Bram greets")
	await _reply("tally_offer")
	await _still("1_offer")
	await _reply("tally_where")
	_check(_stage() == "search", "accepting starts the quest and counts as hearing him out: '%s'" % _stage())
	await _reply("")
	_check(not _panel.visible and _player.controls_enabled, "the talk ends")
	await _through_a_save("search")


func _reach_the_camp() -> void:
	var camp: Vector3 = _main.camp.global_position
	# In from the village side.
	var from := camp + Vector3(-10.0, 0, 9.0)
	await _stand_at(from.x, from.z)
	_check(_stage() == "search", "short of the camp nothing happens")
	await _walk(camp, func(): return _stage() == "camp", 600)
	_check(_stage() == "camp", "walking in finds the camp: %.1f m from the middle" % _main._flat_distance(camp))
	_face(_main.camp.chest.global_position)
	await _still("2_camp")
	await _through_a_save("camp")


## Stands by the bandit and does nothing until he has had his way.
func _lose_a_fight(label: String) -> void:
	var before := _stage()
	var book := _count("tally book")
	var b: Bandit = _main.bandits[0]
	await _stand_at(b.global_position.x - 1.5, b.global_position.z)
	b.process_mode = Node.PROCESS_MODE_INHERIT
	# The wake-up can follow the blow within one frame, so listen for the fall itself.
	var fallen := [false]
	_player.defeated.connect(func(): fallen[0] = true, CONNECT_ONE_SHOT)
	for i in 3600:
		if fallen[0]:
			break
		await physics_frame
	_check(fallen[0], "%s: the bandit wins" % label)
	for i in 600:
		if _sim.is_alive(_player.actor_id):
			break
		await physics_frame
	await _frames(30)
	_hold_bandit()
	_check(_sim.is_alive(_player.actor_id) and _stage() == before and _count("tally book") == book,
			"%s: waking, the quest is still at '%s' with %d book" % [label, _stage(), _count("tally book")])
	await _through_a_save("%s, after the defeat" % label)


func _kill_the_bandit() -> void:
	var b: Bandit = _main.bandits[0]
	# Wherever he had got to, meet him on open ground so that nothing comes between.
	b.global_position = _main._on_ground(_main.camp.global_position + Vector3(0, 0, -3.0))
	await _frames(2)
	await _stand_at(b.global_position.x - 1.3, b.global_position.z)
	for i in 3000:
		if not _sim.is_alive(b.actor_id):
			break
		_face(b.global_position)
		if i % 20 == 0:
			_player.press("attack")
		await physics_frame
	_check(not _sim.is_alive(b.actor_id), "the bandit is killed with the sword")
	await _frames(10)


func _search_the_chest() -> void:
	var chest: Vector3 = _main.camp.chest.global_position
	await _stand_at(chest.x - 1.2, chest.z + 0.5)
	_face(chest)
	await _key(KEY_E)


## The reeve gets it back, after a defeat in the camp and the chest.
func _return_branch() -> void:
	print("--- return: chest, then the reeve")
	await _start()
	await _take_the_quest()
	await _reach_the_camp()
	await _lose_a_fight("at the camp")
	await _search_the_chest()
	_check(_stage() == "found" and _count("tally book") == 1, "the chest gives up the book")
	await _key(KEY_E)
	_check(_stage() == "found" and _count("tally book") == 1, "and is not searched twice")
	await _still("3_chest_return")
	await _through_a_save("found")
	await _talk("reeve")
	_check(_panel.node == "tally_found", "the reeve asks for it: '%s'" % _panel.node)
	await _still("4_reeve")
	await _reply("tally_given")
	_check(_stage() == "returned" and _count("tally book") == 0 and _sim.coin() == 15,
			"returned: the book goes and fifteen coin comes")
	_check(_sim.flags().has("tally_returned") and not _sim.flags().has("tally_kept"), "and only that is remembered")
	await _reply("")
	await _through_a_save("returned")
	await _talk("reeve")
	_check(_panel.node == "tally_returned", "the reeve remembers after a load")
	_panel.close()
	await _talk("innkeeper")
	_check(_panel.node == "tally_returned", "and so does Bram")
	_panel.close()
	_finished += 1


## Bram hears it is staying, after a kill and a defeat with the book in hand. The bandit is dead by
## then, so the man who wins that fight is one who jumped a sleeper.
func _keep_branch() -> void:
	print("--- keep: fight, then Bram")
	await _start()
	await _take_the_quest()
	await _reach_the_camp()
	await _kill_the_bandit()
	_check(_stage() == "found" and _count("tally book") == 1, "the kill gives up the book")
	await _still("5_fight_keep")
	await _through_a_save("found")
	var ambusher: Bandit = _main.spawn_bandit(_main.camp.global_position + Vector3(0, 0.3, 0), true)
	_main.bandits.erase(ambusher)
	_main.bandits.push_front(ambusher)
	await _frames(10)
	await _lose_a_fight("holding the book")
	var stew := _count("stew")
	await _talk("innkeeper")
	_check(_panel.node == "tally_found", "Bram asks what happens to it: '%s'" % _panel.node)
	await _reply("tally_keep")
	_check(_stage() == "kept" and _count("tally book") == 1 and _count("stew") == stew + 2 and _sim.coin() == 0,
			"kept: the book stays and two stews come (%d book, %d stew)" % [_count("tally book"), _count("stew")])
	_check(_sim.flags().has("tally_kept") and not _sim.flags().has("tally_returned"), "and only that is remembered")
	await _still("6_kept")
	await _reply("")
	await _through_a_save("kept")
	await _talk("reeve")
	_check(_panel.node == "tally_kept", "the reeve has a bad feeling after a load: '%s'" % _panel.node)
	_panel.close()
	_finished += 1


## Throws the book down with the button in the inventory.
func _drop_the_book() -> void:
	await _key(KEY_I)
	for row: Node in _main.inventory_panel.find_children("*", "HBoxContainer", true, false):
		var labels := row.find_children("*", "Label", false, false)
		if labels.is_empty() or not labels[0].text.begins_with("Tally Book"):
			continue
		for b: Button in row.find_children("*", "Button", false, false):
			if b.text == "Drop":
				b.pressed.emit()
		break
	await _key(KEY_I)
	_check(_count("tally book") == 0, "the book is thrown down")


## Talks to both without the book, pressing the first reply as someone handing it over would.
func _try_both_without_the_book(label: String) -> void:
	for id: String in ["reeve", "innkeeper"]:
		await _talk(id)
		var offered: Array = _panel.speaker.dialogue.choices(_sim, _panel.node).map(func(c): return c.get("to", ""))
		_check(_panel.node == "tally_found" and not offered.has("tally_given") and not offered.has("tally_keep"),
				"%s: the %s is offered no hand-in" % [label, id])
		await _key(KEY_1)
		_panel.close()
	_check(_stage() == "found" and _sim.coin() == 0 and not _sim.flags().has("tally_give_reeve")
			and not _sim.flags().has("tally_keep"), "%s: nothing is chosen" % label)


## Thrown down before either of them is asked; only the choice made with it in hand counts.
func _dropped_book_branch() -> void:
	print("--- the book is dropped before the hand-in")
	await _start()
	await _take_the_quest()
	await _reach_the_camp()
	await _search_the_chest()
	await _drop_the_book()
	var at := _player.global_position
	await _try_both_without_the_book("dropped")
	await _stand_at(at.x, at.z)
	await _key(KEY_E)
	await _frames(10)
	_check(_count("tally book") == 1 and _stage() == "found" and _sim.coin() == 0,
			"picking it up finishes nothing: '%s'" % _stage())
	await _talk("innkeeper")
	await _reply("tally_keep")
	_check(_stage() == "kept" and _sim.coin() == 0, "and it is kept when Bram is told so")
	await _reply("")
	_finished += 1


## Full pockets put the book in the pack, and the pack stays at the camp.
func _pack_left_branch() -> void:
	print("--- the book is left behind in the pack")
	await _start()
	await _take_the_quest()
	await _reach_the_camp()
	for i in 3:
		_sim.pick_up(1000 + i, "firewood")
	await _search_the_chest()
	var in_pack: bool = _sim.stacks(true).any(func(s): return s["name"] == "tally book")
	_check(_stage() == "found" and in_pack, "the book goes into the pack")
	var at := _player.global_position
	await _key(KEY_G)
	_check(_count("tally book") == 0, "the pack is left")
	await _try_both_without_the_book("left in the pack")
	await _stand_at(at.x, at.z)
	await _key(KEY_G)
	await _frames(10)
	_check(_count("tally book") == 1 and _stage() == "found" and _sim.coin() == 0,
			"taking the pack back finishes nothing: '%s'" % _stage())
	await _talk("reeve")
	await _reply("tally_given")
	_check(_stage() == "returned" and _sim.coin() == 15, "and it can then be returned")
	await _reply("")
	_finished += 1


## He is dead before anyone asks for the book, so the chest is the only way left to it.
func _early_kill_branch() -> void:
	print("--- the bandit dies before the quest asks")
	await _start()
	var b: Bandit = _main.bandits[0]
	b.on_struck(_sim.apply_hit(b.actor_id, 999.0, 0.0))
	await _frames(10)
	_check(not _sim.is_alive(b.actor_id) and _stage() == "", "he is down with no quest yet")
	await _through_a_save("dead before the quest")
	_check(_main.bandits.is_empty(), "and stays down after a load")
	await _take_the_quest()
	await _reach_the_camp()
	await _search_the_chest()
	_check(_stage() == "found" and _count("tally book") == 1, "the chest still gives up the book")
	await _talk("reeve")
	await _reply("tally_given")
	_check(_stage() == "returned" and _sim.coin() == 15, "and the quest can be finished")
	await _reply("")
	_finished += 1


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_stills = args[0]
	await _return_branch()
	await _keep_branch()
	await _dropped_book_branch()
	await _pack_left_branch()
	await _early_kill_branch()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	_check(_finished == BRANCHES, "every branch ran to the end (%d of %d)" % [_finished, BRANCHES])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
