extends "res://tests/deadends/lib.gd"
## The world holds 19 logs (4 in the starting pack, 15 lying), none come back, a fire takes 2 and
## the quest wants 6 at once. After seven fires it can never be handed in.


func test() -> void:
	var fires := 0
	while fires < 7:
		if wood_carried() < 2:
			await take_wood(2)
		await stand(Vector3(4 + fires * 1.5, 0, 8))
		var before := wood_carried()
		await light_fire()
		if wood_carried() == before:
			break
		fires += 1
	await accept_quest()
	await take_wood(99)
	await frames(10)
	var total := wood_carried() + wood_lying()
	done(sim.quest_stage(QUEST) != "wood" or total >= 6,
		"after %d fires: stage \"%s\", %d logs carried, %d lying, 6 wanted" % [fires, sim.quest_stage(QUEST), wood_carried(), wood_lying()])
