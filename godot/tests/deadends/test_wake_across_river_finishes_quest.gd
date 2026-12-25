extends "res://tests/deadends/lib.gd"
## A campfire on the far bank, lit before the road stage: losing a fight on the village side wakes
## the player beside it, which counts as having slipped past the bandit.


func test() -> void:
	# A live bandit, far off and still: with none, the road stage clears itself.
	var bandit: Bandit = main.spawn_bandit(main._on_ground(Vector3(40, 0, -40)), false)
	bandit.process_mode = Node.PROCESS_MODE_DISABLED
	await accept_quest()
	var bz := Terrain.river_z(0.0)
	await stand(Vector3(0, 0, bz + 14.0))
	await light_fire()
	await stand(Vector3(4, 0, 8))
	await take_wood(4)
	await stand(Vector3(4, 0, 8))
	var before := sim.quest_stage(QUEST)
	await lose()
	var woke := player.global_position.snappedf(0.1)
	var after := sim.quest_stage(QUEST)
	# Walking back and across again still counts.
	await stand(Vector3(4, 0, 8))
	await stand(Vector3(0, 0, bz + 14.0))
	done(before == "road" and after == "road" and sim.quest_stage(QUEST) == "slipped",
		"stage %s -> %s while down, woke at %s (river z %.1f); after crossing again %s" % [before, after, woke, bz, sim.quest_stage(QUEST)])
