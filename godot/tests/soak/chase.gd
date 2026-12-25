extends "res://tests/soak/lib.gd"
## Base for the reach tests: the player stands still and the bandit has 25 s to get to them.


func chase(bandit_at: Vector3, home: Vector3, stand: Vector3, what: String) -> void:
	await put(stand, 30)
	var b: Bandit = main.bandits[0]
	b.home = home
	b.global_position = bandit_at
	b.velocity = Vector3.ZERO
	b._enter(Bandit.State.CHASE)
	var closest := INF
	for f in 25 * 60:
		sim.revive(player.actor_id)
		await physics_frame
		closest = minf(closest, b.global_position.distance_to(player.global_position))
		if b.state in [Bandit.State.WINDUP, Bandit.State.STRIKE]:
			break
	done(b.state in [Bandit.State.WINDUP, Bandit.State.STRIKE], "%s: came within %.1f m, now at %s in %s" % [
		what, closest, b.global_position.snappedf(0.01), Bandit.State.keys()[b.state]])
