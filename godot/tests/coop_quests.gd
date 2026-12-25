extends SceneTree
## Quests belong to both players: whatever one can do for a quest, the other can too. Every kind of
## objective in the two shipped quests is done by the second player. Synthetic pads: 0 is P1's,
## 1 is P2's.
##   godot --headless --fixed-fps 60 -s res://tests/coop_quests.gd

## A script error ends only its coroutine, so count the sections that got to the end.
const SECTIONS := 11
const DIR := "user://coop-quest-test"
const SAVE := DIR + "/camp.ron"
const OPEN := Vector3(0, 0.05, 6)
const APART := Vector3(6, 0.05, 6)
const HEARTH := "cold_hearth"
const TALLY := "reeves_tally"
const BOOK := "tally book"

var _failures := 0
var _finished := 0
var _frame := 0
var _main: Node3D
var _sim: SimWorld
## Stands in for world pickup ids, to put things in a player's pockets.
var _next_pickup := 9000


func _initialize() -> void:
	_run.call_deferred()


## A script error must not leave the run hanging.
func _process(_delta: float) -> bool:
	_frame += 1
	if _frame > 20000:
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


func _tap(device: int, index: JoyButton) -> void:
	for down: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = device
		ev.button_index = index
		ev.pressed = down
		Input.parse_input_event(ev)
		await process_frame
		await process_frame


func _clear() -> void:
	if DirAccess.dir_exists_absolute(DIR):
		for f in DirAccess.get_files_at(DIR):
			DirAccess.remove_absolute(DIR + "/" + f)


func _boot() -> void:
	if _main != null:
		_main.free()
	_main = load("res://main.tscn").instantiate()
	_main.save_path = SAVE
	root.add_child(_main)
	await _frames(40)
	_sim = _main.sim
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)
	_main.player.global_position = OPEN
	await _frames(20)


## A new game with both players in.
func _start() -> void:
	await _boot()
	await _join()


func _join() -> void:
	await _tap(1, JOY_BUTTON_START)
	await _frames(20)


func _p1() -> int:
	return _main.player.actor_id


func _p2() -> int:
	return _main.coop.second.actor_id


func _count(actor: int, item: String) -> int:
	var n := 0
	for from_pack: bool in [false, true]:
		for s: Dictionary in _sim.stacks_for(actor, from_pack):
			if s["name"] == item:
				n += s["count"]
	return n


## Of P1 and P2, also while P2 is away.
func _both(item: String) -> int:
	var partner: int = _sim.waiting_player()
	if _main.coop.second:
		partner = _p2()
	return _count(_p1(), item) + (_count(partner, item) if partner != 0 else 0)


func _give(actor: int, item: String, n: int) -> int:
	var got := 0
	for i in n:
		_next_pickup += 1
		if _sim.pick_up_for(actor, _next_pickup, item):
			got += 1
	return got


## Until nothing more fits.
func _fill(actor: int) -> void:
	_give(actor, "ration", 200)
	_give(actor, "herbs", 200)


## Two starting kits hold eight bundles between them; burn `actor`'s share.
func _burn_wood(actor: int) -> void:
	while _sim.build_fire_for(actor):
		pass


func _have(quest: String, objective: String) -> int:
	for o: Dictionary in _sim.active_objectives():
		if o["quest"] == quest and o["id"] == objective:
			return o["have"]
	return -1


func _place(who: Player, at: Vector3) -> void:
	who.global_position = at
	await _frames(20)


func _villager(id: String) -> Villager:
	for v: Villager in _main.villagers:
		if v.dialogue.id == id:
			return v
	return null


## Each player talks in a panel of their own; this is the one of whoever spoke last.
var _panel: DialoguePanel


## `device`'s player walks up to a villager and presses Triangle.
func _talk(device: int, id: String) -> void:
	var who: Player = _main.player if device == 0 else _main.coop.second
	var v := _villager(id)
	await _place(who, v.global_position + Vector3(0.9, 0.05, 0))
	await _tap(device, JOY_BUTTON_Y)
	await _frames(5)
	_panel = _main.dialogue_panel if device == 0 else _main.coop.dialogue_panel
	_check(_panel.visible, "P%d is talking to %s" % [device + 1, id])


## Picks the reply that holds `text`, if it is offered.
func _say(text: String) -> bool:
	for b: Button in _panel.replies():
		if b.text.contains(text):
			b.pressed.emit()
			await _frames(3)
			return true
	return false


func _close_talk() -> void:
	_panel.close()
	await _frames(3)


func _kill_bandit(by: int) -> void:
	var id: int = _sim.actors_of_kind("bandit")[0]
	for i in 100:
		if not _sim.is_alive(id):
			break
		_sim.strike(by, Player.SWING, id, false, 0.0, 0.0)
	await _frames(5)


func _to_road() -> void:
	_sim.start_quest(HEARTH)
	_sim.report_event("talk", "reeve", 1)
	_give(_p1(), "firewood", 6)
	await _frames(5)
	_check(_sim.quest_stage(HEARTH) == "road", "set up: at the road (%s)" % _sim.quest_stage(HEARTH))


## Bram's errand, up to the book being in hand.
func _to_found() -> void:
	_sim.start_quest(TALLY)
	_sim.report_event("talk", "innkeeper", 1)
	_sim.report_event("reach", "bandit_camp", 1)
	_sim.report_event("reach", "bandit_chest", 1)
	await _frames(5)
	_check(_sim.quest_stage(TALLY) == "found" and _both(BOOK) == 1, "set up: one book found")


## Moves the one book to `actor`.
func _hand_book(actor: int) -> void:
	for other: int in [_p1(), _p2()]:
		if _count(other, BOOK) > 0 and other != actor:
			_sim.drop_item_for(other, false, BOOK, 1)
			_give(actor, BOOK, 1)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_clear()
	await _check_hearth_talk_collect_reach()
	await _check_hearth_kill_and_flag()
	await _check_tally_by_p2()
	await _check_hand_in_from_partner()
	await _check_keep()
	await _check_full_talker()
	await _check_leave_and_rejoin()
	await _check_save_and_load()
	await _check_left_with_wood()
	await _check_arriving_over_there()
	await _check_down_or_away_finds_nothing()
	_clear()
	DirAccess.remove_absolute(DIR)
	_check(_finished == SECTIONS, "all %d sections ran: %d" % [SECTIONS, _finished])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _check_hearth_talk_collect_reach() -> void:
	await _start()
	_burn_wood(_p1())
	_burn_wood(_p2())
	_give(_p1(), "firewood", 1)
	await _talk(1, "reeve")
	await _say("I'll feed your stove")
	await _close_talk()
	_check(_sim.quest_stage(HEARTH) == "wood", "talk: P2 takes the job (%s)" % _sim.quest_stage(HEARTH))
	_give(_p2(), "firewood", 3)
	var held: int = _count(_p1(), "firewood") + _count(_p2(), "firewood")
	await _frames(5)
	_check(_have(HEARTH, "firewood") == 4 and held == 4, "collect: both loads count: %d of %d" % [_have(HEARTH, "firewood"), held])
	_give(_p2(), "firewood", 6 - held)
	await _frames(5)
	_check(_sim.quest_stage(HEARTH) == "road", "collect: P2's wood finishes it (%s)" % _sim.quest_stage(HEARTH))
	_check(_count(_p1(), "firewood") + _count(_p2(), "firewood") >= 6, "and none of it is taken")
	var x := 20.0
	var near := Vector3(x, 3.0, Terrain.river_z(x) - 8.0)
	var far := Vector3(x, 3.0, Terrain.river_z(x) + _main.FAR_BANK_MARGIN + 3.0)
	await _place(_main.coop.second, near)
	await _place(_main.coop.second, far)
	_check(_sim.quest_stage(HEARTH) == "slipped", "reach: P2 alone on the far bank (%s)" % _sim.quest_stage(HEARTH))
	_check(_sim.coin() == 5, "and the reeve pays once: %d" % _sim.coin())
	_finished += 1


func _check_hearth_kill_and_flag() -> void:
	await _start()
	await _to_road()
	var before := [_count(_p1(), "ration"), _count(_p2(), "ration")]
	await _kill_bandit(_p2())
	_check(_sim.quest_stage(HEARTH) == "cleared", "kill: P2's blows clear the road (%s)" % _sim.quest_stage(HEARTH))
	_check(_count(_p2(), "ration") == before[1] + 2 and _count(_p1(), "ration") == before[0],
			"and the rations are P2's: %d and %d" % [_count(_p1(), "ration"), _count(_p2(), "ration")])
	await _start()
	await _to_road()
	_sim.report_event("flag", "chapel_stove_cold", 1)
	await _frames(5)
	_check(_sim.quest_stage(HEARTH) == "too_late", "flag: the cold stove fails it for both")
	# Joining beside a partner who is already over the river is not a crossing.
	await _boot()
	var x := 20.0
	await _place(_main.player, Vector3(x, 3.0, Terrain.river_z(x) + _main.FAR_BANK_MARGIN + 6.0))
	await _to_road()
	await _join()
	await _frames(20)
	_check(_sim.quest_stage(HEARTH) == "road", "reach: P2 joining over there is not a crossing (%s)" % _sim.quest_stage(HEARTH))
	_finished += 1


func _check_tally_by_p2() -> void:
	await _start()
	await _talk(1, "innkeeper")
	await _say("Anything need doing")
	await _say("I'll find it")
	await _close_talk()
	_check(_sim.quest_stage(TALLY) == "search", "talk: P2 hears Bram out (%s)" % _sim.quest_stage(TALLY))
	await _place(_main.coop.second, _main.camp.global_position + Vector3(4, 1.0, 0))
	_check(_sim.quest_stage(TALLY) == "camp", "reach: P2 alone finds the camp (%s)" % _sim.quest_stage(TALLY))
	await _place(_main.coop.second, _main.camp.chest.global_position + Vector3(0.9, 0.3, 0))
	await _tap(1, JOY_BUTTON_Y)
	await _frames(5)
	_check(_sim.quest_stage(TALLY) == "found", "reach: P2 searches the chest (%s)" % _sim.quest_stage(TALLY))
	_check(_count(_p2(), BOOK) == 1 and _count(_p1(), BOOK) == 0, "and the one book is P2's")
	await _talk(1, "reeve")
	_check(await _say("Here's your book"), "flag: P2 can offer the reeve the book")
	await _close_talk()
	_check(_sim.quest_stage(TALLY) == "returned" and _both(BOOK) == 0, "and it is handed over")
	_check(_sim.coin() == 15, "for fifteen coin: %d" % _sim.coin())
	await _start()
	_sim.start_quest(TALLY)
	_sim.report_event("talk", "innkeeper", 1)
	_sim.report_event("reach", "bandit_camp", 1)
	await _kill_bandit(_p2())
	_check(_sim.quest_stage(TALLY) == "found" and _count(_p2(), BOOK) == 1 and _both(BOOK) == 1,
			"kill: P2's blows win P2 the book")
	_finished += 1


func _check_hand_in_from_partner() -> void:
	for talker: int in [0, 1]:
		await _start()
		await _to_found()
		var holder: int = _p2() if talker == 0 else _p1()
		_hand_book(holder)
		await _talk(talker, "reeve")
		_check(await _say("Here's your book"), "P%d can offer the book the partner carries" % (talker + 1))
		await _close_talk()
		_check(_sim.quest_stage(TALLY) == "returned" and _both(BOOK) == 0, "and it comes out of the partner's pack")
	# One each, as an old or odd save might have: the talker's goes.
	await _start()
	await _to_found()
	_give(_p2(), BOOK, 1)
	await _talk(1, "reeve")
	await _say("Here's your book")
	await _close_talk()
	_check(_count(_p2(), BOOK) == 0 and _count(_p1(), BOOK) == 1, "the talker's pack is taken from first")
	_finished += 1


func _check_keep() -> void:
	await _start()
	await _to_found()
	_hand_book(_p1())
	var stew := _count(_p2(), "stew")
	await _talk(1, "innkeeper")
	_check(await _say("It stays in my pack"), "flag: P2 can tell Bram, with the book on P1")
	await _close_talk()
	_check(_sim.quest_stage(TALLY) == "kept" and _count(_p1(), BOOK) == 1, "the book stays where it was")
	_check(_count(_p2(), "stew") == stew + 2, "and the stew is for the one who talked")
	_finished += 1


func _check_full_talker() -> void:
	for talker: int in [0, 1]:
		await _start()
		await _to_found()
		var me: int = _p1() if talker == 0 else _p2()
		var partner: int = _p2() if talker == 0 else _p1()
		_hand_book(partner)
		_fill(me)
		var stew := _both("stew")
		var theirs := _count(partner, "stew")
		await _talk(talker, "innkeeper")
		await _say("It stays in my pack")
		await _close_talk()
		await _frames(5)
		_check(_count(partner, "stew") == theirs + 2 and _both("stew") == stew + 2,
				"P%d is full, so the partner takes the stew" % (talker + 1))
	_finished += 1


func _check_leave_and_rejoin() -> void:
	await _start()
	await _to_found()
	_hand_book(_p2())
	var p2 := _p2()
	_main.coop.leave()
	await _frames(20)
	_check(_count(_p1(), BOOK) == 1 and _count(p2, BOOK) == 0, "P2 leaves, and the book is not lost with them")
	await _join()
	_check(_both(BOOK) == 1, "P2 rejoins: one book")
	await _talk(1, "reeve")
	await _say("Here's your book")
	await _close_talk()
	_check(_sim.quest_stage(TALLY) == "returned" and _both(BOOK) == 0, "and it can be handed in")
	_finished += 1


func _check_save_and_load() -> void:
	await _start()
	await _to_found()
	_hand_book(_p2())
	_check(_main.save_game(SAVE), "saved with the book on P2")
	_check(_main.load_game(SAVE), "loaded with P2 in")
	await _frames(20)
	_check(_count(_p2(), BOOK) == 1 and _both(BOOK) == 1, "P2 still has the one book after a load")
	await _boot()
	_check(_main.load_game(SAVE), "a new game loads it, P2 away")
	await _frames(20)
	_check(_count(_p1(), BOOK) == 1 and _both(BOOK) == 1, "P1 alone has the one book")
	await _talk(0, "reeve")
	_check(await _say("Here's your book"), "and can finish alone")
	await _close_talk()
	_check(_main.save_game(SAVE) and _main.load_game(SAVE), "saved and loaded again")
	await _join()
	_check(_sim.quest_stage(TALLY) == "returned" and _both(BOOK) == 0 and _sim.coin() == 15, "nothing comes back or is paid twice")
	_finished += 1


## P2 leaves while carrying the world's wood: the stove must still be fillable.
func _check_left_with_wood() -> void:
	await _start()
	_burn_wood(_p1())
	_sim.start_quest(HEARTH)
	_sim.report_event("talk", "reeve", 1)
	# P2 takes their kit's four; P1 burns every other log there is.
	for i in _main.pickups.size():
		if _main.pickups[i].get_meta("item") == "firewood" and not _sim.is_taken(i):
			_sim.pick_up_for(_p1(), i, "firewood")
			_burn_wood(_p1())
	_check(_sim.quest_stage(HEARTH) == "wood", "set up: still gathering")
	await _frames(5)
	_main.coop.leave()
	await _frames(20)
	var lying := 0
	for i in _main.pickups.size():
		if _main.pickups[i].get_meta("item") == "firewood" and not _sim.is_taken(i):
			lying += 1
	_check(_sim.quest_stage(HEARTH) != "wood" or _count(_p1(), "firewood") + lying >= 6,
			"collect: P1 can still find six after P2 left with the wood: %d held, %d lying" % [_count(_p1(), "firewood"), lying])
	_finished += 1


## Being carried or loaded across the river is not a crossing, for either player.
func _check_arriving_over_there() -> void:
	var x := 20.0
	var near := Vector3(x, 3.0, Terrain.river_z(x) - 8.0)
	var far := Vector3(x, 3.0, Terrain.river_z(x) + _main.FAR_BANK_MARGIN + 6.0)
	for device: int in [0, 1]:
		# Loading a save made over there.
		await _start()
		var who: Player = _main.player if device == 0 else _main.coop.second
		_burn_wood(_p1())
		_burn_wood(_p2())
		_sim.start_quest(HEARTH)
		_sim.report_event("talk", "reeve", 1)
		await _place(who, far)
		_give(_p1(), "firewood", 6)
		await _frames(5)
		_check(_main.save_game(SAVE) and _sim.quest_stage(HEARTH) == "road", "set up: saved over the river at the road")
		await _place(who, near)
		_check(_main.load_game(SAVE), "loaded")
		await _frames(20)
		_check(_sim.quest_stage(HEARTH) == "road", "reach: P%d loading over there is not a crossing (%s)" % [device + 1, _sim.quest_stage(HEARTH)])
		# Waking by a fire over there.
		await _start()
		who = _main.player if device == 0 else _main.coop.second
		var actor: int = who.actor_id
		await _place(who, far)
		_check(_sim.build_fire_for(actor), "set up: a fire over the river")
		await _place(who, near)
		await _to_road()
		_sim.apply_hit(actor, 1000.0, 0.0)
		# Beside a standing partner they go down first: let that time run out.
		await _frames(2)
		_sim.bleed(60.0)
		await _frames(150)
		_check(_sim.is_alive(actor) and _main._is_far_bank(who.global_position), "set up: P%d wakes over there" % (device + 1))
		_check(_sim.quest_stage(HEARTH) == "road", "reach: and that is not a crossing (%s)" % _sim.quest_stage(HEARTH))
	_finished += 1


## A partner who is down, or whose pad is lost, finds nothing and crosses nothing.
func _check_down_or_away_finds_nothing() -> void:
	await _start()
	await _place(_main.coop.second, _main.camp.global_position + Vector3(4, 1.0, 0))
	_sim.apply_hit(_p2(), 1000.0, 0.0)
	_sim.start_quest(TALLY)
	_sim.report_event("talk", "innkeeper", 1)
	await _frames(20)
	_check(_sim.quest_stage(TALLY) == "search", "reach: a fallen P2 does not find the camp (%s)" % _sim.quest_stage(TALLY))
	await _start()
	await _place(_main.coop.second, _main.camp.global_position + Vector3(4, 1.0, 0))
	Input.joy_connection_changed.emit(1, false)
	await _frames(5)
	_sim.start_quest(TALLY)
	_sim.report_event("talk", "innkeeper", 1)
	await _frames(20)
	_check(_sim.quest_stage(TALLY) == "search", "reach: nor does one whose pad is lost (%s)" % _sim.quest_stage(TALLY))
	Input.joy_connection_changed.emit(1, true)
	await _frames(20)
	_check(_sim.quest_stage(TALLY) == "camp", "reach: back, they are there (%s)" % _sim.quest_stage(TALLY))
	await _start()
	await _to_road()
	Input.joy_connection_changed.emit(1, false)
	await _frames(5)
	var x := 20.0
	await _place(_main.coop.second, Vector3(x, 3.0, Terrain.river_z(x) + _main.FAR_BANK_MARGIN + 6.0))
	_check(_sim.quest_stage(HEARTH) == "road", "reach: nor cross, carried over with a lost pad (%s)" % _sim.quest_stage(HEARTH))
	_finished += 1
