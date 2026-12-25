extends "res://tests/soak/lib.gd"
## Base for the trap tests: set down at a spot the bot walked into, can the player leave?


func trap(at: Vector3, what: String) -> void:
	await clear_bandits()
	await put(at, 90)
	var rested := player.global_position
	var floor_under := player.is_on_floor()
	var out := await can_walk_away()
	done(out, "%s: put at %s, rests at %s, on a floor: %s, can walk away: %s" % [what,
		at.snappedf(0.01), rested.snappedf(0.01), floor_under, out])
