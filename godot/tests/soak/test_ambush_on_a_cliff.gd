extends "res://tests/soak/lib.gd"
## Soak `ambusher-far`, seeds 16 (frame 84921) and 10: resting down in the western river gorge, the
## ambusher is put up on the cliff, 25 m above, though `ambush_spot` means "about 7 m away".


func test() -> void:
	await clear_bandits()
	await put(Vector3(-111.8511, -1.6, 33.69157), 60)
	var at := player.global_position
	var worst := at
	for i in 32:
		var spot: Vector3 = main.ambush_spot(at, i * TAU / 32.0)
		if absf(spot.y - at.y) > absf(worst.y - at.y):
			worst = spot
	done(absf(worst.y - at.y) < 3.0, "ambush: a spot %.0f m above the player at %s: %s" % [worst.y - at.y, at.snappedf(0.1), worst.snappedf(0.1)])
