extends SceneTree
## What a death leaves (#55): the pouch beside the body, its glint, name and HUD prompt, the toast and sound,
## who gets it, saving it, and a full player still reaching quest things past it.
##   godot --headless --fixed-fps 60 -s res://tests/loot_drops.gd

## A script error ends the run's coroutine without quitting, so give up after this many frames.
const FRAME_CAP := 3000

var _failures := 0
var _frame := 0
var _main: Node3D
var _player: Player
var _sim: SimWorld
var _sounds: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == FRAME_CAP:
		printerr("FAIL  loot drops: gave up after %d frames" % FRAME_CAP)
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


func _press_interact() -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_E
		ev.keycode = KEY_E
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await process_frame
		await process_frame
	await _frames(2)


func _stand_at(at: Vector3) -> void:
	_player.global_position = Vector3(at.x, _main.terrain.height_at(at.x, at.z) + 0.05, at.z)
	_player.velocity = Vector3.ZERO
	await _frames(10)


## A bandit who drops where he is put, still lying there.
func _kill_at(at: Vector3) -> Bandit:
	var b: Bandit = _main.spawn_bandit(_main._on_ground(at), false)
	b.set_physics_process(false)
	await _frames(5)
	b.on_struck(_sim.apply_hit(b.actor_id, 999.0, 0.0))
	await _frames(5)
	return b


func _toast() -> String:
	return _main.hud._message.text


func _pouch() -> LootPouch:
	return _main._bag_nodes.values()[0]


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	await _frames(60)
	_player = _main.player
	_sim = _main.sim
	_main.sound.played.connect(func(sound): _sounds.append(sound))
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
		_sim.set_position(roamer.actor_id, roamer.global_position)

	await _check_drop_and_pick_up()
	await _check_save()
	await _check_full_at_the_chest(_sim.add_player("Player 2"))

	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _check_drop_and_pick_up() -> void:
	await _stand_at(Vector3(4, 0, 9))
	var body := await _kill_at(Vector3(4, 0, 4))
	_check(_sim.bag_ids().size() == 1 and _main._bag_nodes.size() == 1, "a death leaves one bag, and it is drawn")
	var pouch := _pouch()
	var apart := Vector2(pouch.global_position.x - body.global_position.x, pouch.global_position.z - body.global_position.z).length()
	_check(apart > 0.6 and apart < 1.2, "the pouch lies beside the body: %.2f m" % apart)
	_check(pouch.glint.is_visible_in_tree(), "it glints")
	var size := pouch.glint.scale.x
	await create_timer(0.3).timeout
	_check(not is_equal_approx(pouch.glint.scale.x, size), "and the glint moves")
	_check(pouch.tag.text == "Loot" and pouch.tag.no_depth_test, "it is named, and seen past your own body")
	_check(not _main.prompt().contains("loot"), "no prompt from 5 m off")
	await _stand_at(Vector3(4, 0, 5.2))
	_check(_main.prompt() == "E   loot the bag", "in reach it asks: %s" % _main.prompt())
	var rations: int = _count("ration")
	var coin := _sim.coin()
	_sounds.clear()
	await _press_interact()
	var got := _sim.coin() - coin
	_check(_count("ration") == rations + 2 and got >= 1 and got <= 4, "E takes the items and %d coin" % got)
	_check(_toast().begins_with("Looted: ") and _toast().contains("2 ration") and _toast().contains("1 water")
			and _toast().contains("2 herbs") and _toast().contains("%d coin" % got), "the toast names them: %s" % _toast())
	_check(_sounds.has("loot"), "with a sound")
	_check(_sim.bag_ids().is_empty() and _main._bag_nodes.is_empty(), "the pouch is gone")


func _count(item: String) -> int:
	var n := 0
	for from_pack: bool in [false, true]:
		for row: Dictionary in _sim.stacks(from_pack):
			if row["name"] == item:
				n += row["count"]
	return n


func _check_save() -> void:
	await _stand_at(Vector3(4, 0, 9))
	await _kill_at(Vector3(4, 0, 4))
	var path := "user://loot_drops.ron"
	var ids := _sim.bag_ids()
	var at := _sim.bag_position(ids[0])
	_check(_main.save_game(path), "save writes")
	await _stand_at(Vector3(4, 0, 5.2))
	await _press_interact()
	var first := _toast()
	_check(_sim.bag_ids().is_empty(), "looted after saving")
	_check(_main.load_game(path), "load reads")
	await _frames(5)
	_check(_sim.bag_ids() == ids and _sim.bag_position(ids[0]) == at and _main._bag_nodes.size() == 1, "the bag is back where it was")
	await _stand_at(Vector3(4, 0, 5.2))
	_check(_main.prompt() == "E   loot the bag", "with its prompt")
	await _press_interact()
	_check(_toast() == first, "holding the same things: %s" % _toast())


func _check_full_at_the_chest(p2: int) -> void:
	_sim.start_quest("reeves_tally")
	_sim.report_event("talk", "innkeeper", 1)
	_check(_sim.quest_stage("reeves_tally") == "search", "the book is being looked for")
	var chest: Vector3 = _main.camp.chest.global_position
	await _stand_at(chest)
	_check(_sim.quest_stage("reeves_tally") == "camp", "at the camp")
	await _stand_at(Vector3(4, 0, 9))
	var pickup := 1000
	while _sim.pick_up(pickup, "herbs"):
		pickup += 1
	# A bag by the chest, left by P2, that nothing more fits from.
	_sim.set_position(p2, chest)
	_check(_sim.drop_item_for(p2, false, "water", 1), "a bag lies by the chest")
	await _frames(5)
	var bags := _sim.bag_ids().size()
	await _stand_at(chest)
	await _press_interact()
	_check(_sim.quest_stage("reeves_tally") == "found", "a full player still searches the chest past it: %s" % _sim.quest_stage("reeves_tally"))
	_check(_sim.bag_ids().size() == bags, "and the bag stays for later")
	_check(_sim.drop_item(false, "ration", 2), "making room")
	await _frames(5)
	# One book in the party: whose pockets it lands in is the quest's business.
	var books := _count("tally book")
	for from_pack: bool in [false, true]:
		books += _sim.stacks_for(p2, from_pack).filter(func(r): return r["name"] == "tally book").size()
	_check(books == 1, "brings the book")
	await _check_coin_past_a_full_pack()


## Coin weighs nothing, so a full player still gets it, and the prompt says so.
func _check_coin_past_a_full_pack() -> void:
	await _stand_at(Vector3(4, 0, 9))
	await _kill_at(Vector3(4, 0, 4))
	# Something else in reach but farther off than the bag, which a full player would be offered
	# if the coin did not count.
	await _stand_at(Vector3(4, 0, 6.8))
	_check(_sim.build_fire(), "a fire is built past it")
	await _stand_at(Vector3(4, 0, 5.2))
	var pickup := 2000
	while _sim.pick_up(pickup, "herbs"):
		pickup += 1
	while _sim.pick_up(pickup, "berries"):
		pickup += 1
	var carry: PackedFloat32Array = _sim.carry()
	var bag := _sim.bag_ids()[-1]
	_check(_sim.bag_coin(bag) > 0, "the bag holds coin")
	_check(_main.prompt() == "E   loot the bag", "a full player is offered it: %s (%.1f of %.1f)" % [_main.prompt(), carry[0], carry[1]])
	var coin := _sim.coin()
	await _press_interact()
	_check(_sim.coin() > coin and _sim.bag_ids().has(bag) and _toast().ends_with("No room for the rest."), "and takes the coin: %s" % _toast())
