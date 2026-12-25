extends "res://tests/deadends/lib.gd"
## A defeat empties the pouch for good, logs included, and none come back. Three lost fights while
## gathering and a single campfire leave fewer than the 6 the quest wants.


func test() -> void:
	var lost := []
	for i in 3:
		await take_wood(5)
		var had := wood_carried()
		await stand(Vector3(4, 0, 8))
		await lose()
		lost.append(had - wood_carried())
		# Back for the pack, as a player would.
		if sim.dropped_pack().size() > 0:
			await put(sim.dropped_pack()[0] + Vector3(0, 0.3, 0), 10)
			sim.set_position(player.actor_id, player.global_position)
			main.take_pack()
	await stand(Vector3(4, 0, 8))
	await light_fire()
	await accept_quest()
	await take_wood(99)
	await frames(10)
	done(sim.quest_stage(QUEST) != "wood" or wood_carried() + wood_lying() >= 6,
		"logs lost at each defeat %s, one fire: stage \"%s\", %d carried, %d lying, 6 wanted" % [lost, sim.quest_stage(QUEST), wood_carried(), wood_lying()])
