extends SceneTree
## The journal and tracker against the sim: a quest accepted from the reeve, followed through,
## finished, and saved and loaded on the way, with the real keys.
##   godot --headless --fixed-fps 60 -s res://tests/journal.gd

## A script error ends only its coroutine, so count the sections that got to the end.
const SECTIONS := 5
const SAVE := "user://journal_test.ron"
## A second quest, so that there is something to choose between.
const ERRAND := """{"id": "a_errand", "title": "An Errand", "start": "go", "stages": [
	{"id": "go", "text": "Wenna wants a word.", "objectives": [
		{"id": "w", "type": "talk", "npc": "wenna", "text": "Speak to Wenna"},
		{"id": "f", "type": "flag", "flag": "errand_flag", "text": "Raise the flag"}],
		"next": [{"to": "done"}]},
	{"id": "done", "text": "Done.", "outcome": "complete"}]}"""

var _failures := 0
var _finished := 0
var _main: Node3D
var _player: Player
var _sim: SimWorld
var _journal: JournalPanel
var _hud: Hud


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
	# The tracker and the panel redraw per drawn frame.
	await process_frame
	await process_frame


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		# Built-in actions such as ui_cancel match on the logical key.
		ev.keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await process_frame
		await process_frame
	await _frames(2)


func _stand_at(x: float, z: float) -> void:
	_player.global_position = Vector3(x, _main.terrain.height_at(x, z) + 0.05, z)
	_player.velocity = Vector3.ZERO
	await _frames(10)


func _has_line(part: String) -> bool:
	for line in _journal.lines():
		if part in line:
			return true
	return false


func _run() -> void:
	DirAccess.remove_absolute(SAVE)
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	await _frames(60)
	_player = _main.player
	_sim = _main.sim
	_journal = _main.journal_panel
	_hud = _main.hud
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED

	await _check_empty()
	await _check_accept()
	await _check_progress()
	await _check_tracking()
	await _check_complete()

	DirAccess.remove_absolute(SAVE)
	_check(_finished == SECTIONS, "every section ran to the end (%d of %d)" % [_finished, SECTIONS])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _check_empty() -> void:
	_check(_hud.tracker_text() == "", "no tracker before any quest")
	await _key(KEY_J)
	_check(_journal.visible and not _player.controls_enabled, "J opens the journal")
	_check(_journal.lines() == PackedStringArray(["Journal", "Nothing yet."]) or _journal.lines() == PackedStringArray(["Nothing yet."]),
			"which is empty: %s" % [_journal.lines()])
	await _key(KEY_I)
	_check(not _main.inventory_panel.visible, "the pack does not open over it")
	await _key(KEY_J)
	_check(not _journal.visible and _player.controls_enabled, "J closes it")
	await _key(KEY_J)
	await _key(KEY_ESCAPE)
	_check(not _journal.visible and _player.controls_enabled, "so does Esc")
	await _key(KEY_F)
	_check(not _journal.visible and _player.swinging(), "F still swings")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	_check(InputMap.event_is_action(click, "attack"), "and a left click is still bound to it")
	await _frames(90)
	_finished += 1


func _check_accept() -> void:
	var reeve: Villager
	for v: Villager in _main.villagers:
		if v.dialogue.id == "reeve":
			reeve = v
	var at := reeve.global_position + reeve.global_basis.z * 1.3
	await _stand_at(at.x, at.z)
	await _key(KEY_E)
	await _key(KEY_J)
	_check(not _journal.visible, "no journal in the middle of a talk")
	await _key(KEY_1)
	await _key(KEY_ESCAPE)
	_check(_sim.quest_stage("cold_hearth") == "wood", "the reeve's quest is accepted")
	var have := int(_sim.active_objectives()[0]["have"])
	_check(_hud.tracker_text() == "A Cold Hearth: Gather firewood (%d/6)" % have, "tracked: %s" % _hud.tracker_text())
	await _key(KEY_J)
	_check(_has_line("The stove needs six bundles") and _has_line("[ ] Gather firewood  %d/6" % have),
			"the journal has the stage and objective: %s" % [_journal.lines()])
	_journal.close()
	_finished += 1


func _check_progress() -> void:
	var before := int(_sim.active_objectives()[0]["have"])
	_sim.pick_up(1, "firewood")
	await _key(KEY_J)
	_check(_has_line("%d/6" % (before + 1)), "an open journal counts the wood: %s" % [_journal.lines()])
	_journal.close()
	var line := "A Cold Hearth: Gather firewood (%d/6)" % (before + 1)
	_check(_hud.tracker_text() == line, "so does the tracker: %s" % _hud.tracker_text())
	_check(_main.save_game(SAVE), "saves part way")

	for i in range(2, 8):
		_sim.pick_up(i, "firewood")
	await _frames(20)
	var road := "A Cold Hearth: Kill the bandit  or  Reach the far bank"
	_check(_hud.tracker_text() == road, "both ways on are shown, the deadline is not: %s" % _hud.tracker_text())
	await _key(KEY_J)
	_check(_has_line("or [ ] Reach the far bank") and _has_line("Mind: Be back"), "the journal shows the choice: %s" % [_journal.lines()])
	_journal.close()

	_check(_main.load_game(SAVE), "loads")
	await _frames(5)
	_check(_hud.tracker_text() == line, "the load brings the count back: %s" % _hud.tracker_text())
	await _key(KEY_J)
	_check(_has_line("%d/6" % (before + 1)) and not _has_line("far bank"), "and the journal entry")
	_journal.close()
	_finished += 1


func _check_tracking() -> void:
	_check(_sim.load_quests(ERRAND).is_empty() and _sim.start_quest("a_errand"), "a second quest starts")
	_check(_sim.track_quest("cold_hearth") and not _sim.track_quest("nothing"), "only a real quest is tracked")
	await _key(KEY_J)
	_check(_journal.track_button("cold_hearth").disabled, "the tracked quest is marked")
	_journal.track_button("a_errand").pressed.emit()
	await _frames(2)
	_check(_hud.tracker_text() == "An Errand: Speak to Wenna", "Track moves the tracker, one goal at a time: %s" % _hud.tracker_text())
	_check(_journal.track_button("a_errand").disabled, "and the mark")
	_journal.close()
	_check(_main.save_game(SAVE), "saves the choice")
	_sim.track_quest("cold_hearth")
	_check(_main.load_game(SAVE), "loads")
	await _frames(5)
	_check(_sim.tracked_quest() == "a_errand" and _hud.tracker_text().begins_with("An Errand"), "the choice survives")

	_sim.report_event("talk", "wenna", 1)
	await _frames(2)
	_check(_hud.tracker_text() == "An Errand: Raise the flag", "then the next goal: %s" % _hud.tracker_text())
	_sim.report_event("flag", "errand_flag", 1)
	await _frames(2)
	_check(_hud.tracker_text().begins_with("A Cold Hearth"), "a finished quest hands the tracker on: %s" % _hud.tracker_text())
	_finished += 1


func _check_complete() -> void:
	for i in range(2, 8):
		_sim.pick_up(i, "firewood")
	await _frames(20)
	await _stand_at(0.0, Terrain.river_z(0.0) + 10.0)
	_check(_sim.quest_state("cold_hearth") == "completed", "crossing the river completes it")
	_check(_hud.tracker_text() == "", "nothing left to track: %s" % _hud.tracker_text())
	_check(_main.save_game(SAVE) and _main.load_game(SAVE), "a finished game saves and loads")
	await _frames(5)
	await _key(KEY_J)
	_check(_has_line("Finished") and _has_line("A Cold Hearth   (completed)") and _has_line("You got through"),
			"the journal keeps it: %s" % [_journal.lines()])
	_check(_journal.track_button("cold_hearth") == null and _hud.tracker_text() == "", "and offers no tracking")
	_player.hurt.emit("hit")
	await _frames(2)
	_check(not _journal.visible and _player.controls_enabled, "a blow closes the journal")

	# Cold and hunger kill with no blow: the journal must shut as he drops, not as he wakes.
	await _key(KEY_J)
	_check(_journal.visible, "J opens it again")
	_sim.apply_hit(_player.actor_id, 1000.0, 0.0)
	await _frames(2)
	_check(not _sim.is_alive(_player.actor_id) and not _journal.visible, "dying with no blow shuts the journal at once")
	_finished += 1
