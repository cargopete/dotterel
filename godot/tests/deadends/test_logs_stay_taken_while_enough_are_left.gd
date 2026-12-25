extends "res://tests/deadends/lib.gd"
## The restock is only for a wood stage that cannot otherwise be finished.


func test() -> void:
	await accept_quest()
	var lying := wood_lying()
	await take_wood(1)
	await frames(10)
	done(sim.quest_stage(QUEST) == "wood" and wood_lying() == lying - 1,
		"stage \"%s\", logs lying %d -> %d after taking one" % [sim.quest_stage(QUEST), lying, wood_lying()])
