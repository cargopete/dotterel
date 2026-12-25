extends SceneTree
# The quest bridge as GDScript sees it. The rules themselves are tested in rust/sim.

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)


func _run() -> void:
	var sim := SimWorld.new()
	var text := FileAccess.get_file_as_string("res://data/quests/cold_hearth.json")
	_check(sim.load_quests(text).is_empty(), "sample quest loads")
	_check(not sim.load_quests(text).is_empty(), "loading it twice is refused")
	_check(sim.quest_state("cold_hearth") == "", "not started yet")
	_check(sim.start_quest("cold_hearth") and not sim.start_quest("cold_hearth"), "starts once")
	var first: Array = sim.active_objectives()
	_check(first.size() == 1 and first[0]["type"] == "talk" and first[0]["target"] == "reeve"
			and first[0]["have"] == 0 and first[0]["need"] == 1, "talk objective is listed: %s" % [first])
	_check(sim.report_event("talk", "reeve", 1), "talking advances")
	_check(sim.quest_stage("cold_hearth") == "wood", "on to the firewood")

	var path := ProjectSettings.globalize_path("user://quests_test.ron")
	_check(sim.save_to(path), "saves")
	sim.report_event("flag", "met", 1)
	_check(sim.flags() == PackedStringArray(["met"]), "flag is set")
	_check(sim.load_from(path), "loads")
	var bare := SimWorld.new()
	_check(bare.load_from(path), "loads without the quest files")
	bare.report_event("reach", "nowhere", 1)
	var warnings := bare.quest_warnings()
	_check(warnings.size() == 1 and "cold_hearth" in warnings[0] and bare.quest_stage("cold_hearth") == "wood",
			"a quest with no file is warned about and kept: %s" % [warnings])
	bare.free()
	DirAccess.remove_absolute(path)
	_check(sim.flags().is_empty(), "load restores the flags")
	_check(sim.active_objectives().size() == 1, "definitions survive a load")

	sim.pick_up(1, "firewood")
	sim.pick_up(2, "firewood")
	# Collect objectives are noticed on the next sim tick, or with any reported event.
	sim.report_event("reach", "nowhere", 1)
	_check(sim.quest_stage("cold_hearth") == "road", "enough firewood advances")
	sim.report_event("kill", "bandit", 1)
	_check(sim.quest_state("cold_hearth") == "completed", "quest completes")
	_check(sim.coin() == 12 and sim.flags() == PackedStringArray(["road_clear"]), "rewards paid")
	_check(sim.active_objectives().is_empty(), "nothing left to do")

	sim.free()
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
