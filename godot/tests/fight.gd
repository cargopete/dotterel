extends SceneTree
## Fights the bandit with scripted players, so a rules change shows up as a different outcome.
##   godot --headless --fixed-fps 60 -s res://tests/fight.gd                    checks
##   godot --headless --fixed-fps 60 -s res://tests/fight.gd -- parry 20        20 duels, summary
## The duellists see only the bandit's telegraph and answer it after a human reaction time.

const POLICIES: Array[String] = ["passive", "mash", "turtle", "parry", "dodge", "dodge_with_pack"]
const DUEL_LIMIT_S := 30.0
const REACTION_S := 0.26
const REACTION_SPREAD_S := 0.05
## Two sides of the north-west corner of the east cottage (Village/Buildings/House3): well within
## reach of each other, with the corner between.
const CORNER_PLAYER := Vector3(18.76, 0.05, -18.25)
const CORNER_BANDIT := Vector3(19.75, 0.05, -19.36)

var _failures := 0
var _main: Node3D
var _player: Player
var _sim: SimWorld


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


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	await _frames(30)
	_player = _main.player
	_sim = _main.sim
	_main.dummy.remove_from_group("foes")
	_main.dummy.process_mode = Node.PROCESS_MODE_DISABLED
	_main.dummy.position.y = -50.0
	var args := OS.get_cmdline_user_args()
	if args.size() == 2:
		await _summarise(args[0], int(args[1]))
	else:
		await _checks()
		print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


## A fresh player and one bandit `gap` metres ahead.
func _setup(gap: float, bandit_seed: int, pack := true) -> Bandit:
	for b: Bandit in _main.bandits:
		b.queue_free()
	_main.bandits.clear()
	for action in ["guard", "move_forward", "sprint"]:
		Input.action_release(action)
	await _frames(2)
	_sim.revive(_player.actor_id)
	_player.recover()
	_player.global_position = Vector3(0, 0.05, 0)
	_player._yaw.rotation.y = 0.0
	_player._visual.rotation.y = 0.0
	_sim.set_position(_player.actor_id, _player.global_position)
	if pack and _sim.dropped_pack().size() > 0:
		_sim.set_position(_player.actor_id, _sim.dropped_pack()[0])
		_sim.pick_up_pack()
	elif not pack:
		_sim.drop_pack()
	var b: Bandit = _main.spawn_bandit(Vector3(0, 0.1, -gap), false)
	b.rng.seed = bandit_seed
	return b


func _hp(id: int) -> float:
	return _sim.vitals(id)[0]


func _until(what: Callable, limit_s := 5.0) -> bool:
	for i in int(limit_s * 60):
		if what.call():
			return true
		await physics_frame
	return false


func _look_at(b: Bandit) -> void:
	var to := b.global_position - _player.global_position
	_player._yaw.rotation.y = atan2(-to.x, -to.z)


func _duel(policy: String, bandit_seed: int) -> Dictionary:
	var b := await _setup(5.0, bandit_seed, policy != "dodge")
	var human := RandomNumberGenerator.new()
	human.seed = bandit_seed + 1000
	var out := {"won": false, "lost": false, "seconds": 0.0, "health": 100.0}
	var id := b.actor_id
	b.died.connect(func(): out.won = true)
	var on_defeat := func(): out.lost = true
	_player.defeated.connect(on_defeat)
	var answer_in := -1.0
	var answered := false
	var t := 0.0
	while t < DUEL_LIMIT_S and not out.won and not out.lost:
		_look_at(b)
		var dist := b.global_position.distance_to(_player.global_position)
		var lit := b.state == Bandit.State.WINDUP and b._mat.emission_enabled
		if not lit and b.state != Bandit.State.STRIKE:
			answered = false
			answer_in = -1.0
			Input.action_release("guard")
		elif lit and not answered and answer_in < 0.0:
			answer_in = maxf(human.randfn(REACTION_S, REACTION_SPREAD_S), 0.15)
		var act := false
		if answer_in >= 0.0 and not answered:
			answer_in -= 1.0 / 60.0
			act = answer_in < 0.0
			answered = act
		var fleeing := b.state == Bandit.State.FLEE
		var open := fleeing or b.state in [Bandit.State.STAGGERED, Bandit.State.DOWN, Bandit.State.RECOVER]
		match policy:
			"mash":
				if dist < 2.4:
					_player.press("attack")
			"turtle":
				Input.action_press("guard")
			"parry":
				if act:
					Input.action_press("guard")
			"dodge", "dodge_with_pack":
				if act:
					_player.start_dodge(_player._visual.global_basis.z)
		if open and dist < 2.4 and policy not in ["passive", "mash", "turtle"]:
			_player.press("attack")
		var chase := policy != "passive" and policy != "turtle" and dist > 2.0 and not lit
		if chase:
			Input.action_press("move_forward")
		else:
			Input.action_release("move_forward")
		if fleeing and policy != "passive":
			Input.action_press("sprint")
		else:
			Input.action_release("sprint")
		await physics_frame
		t += 1.0 / 60.0
	_player.defeated.disconnect(on_defeat)
	out.seconds = t
	out.health = 0.0 if out.lost else _hp(_player.actor_id)
	out.bandit = _hp(id)
	return out


func _summarise(policy: String, count: int) -> void:
	var won := 0
	var lost := 0
	var health := 0.0
	var seconds := 0.0
	for i in count:
		var r := await _duel(policy, i + 1)
		won += int(r.won)
		lost += int(r.lost)
		health += r.health
		seconds += r.seconds
	print("DUEL %-16s won %2d  lost %2d  of %d   health left %3.0f   %4.1f s" % [policy, won, lost, count, health / count, seconds / count])


func _checks() -> void:
	await _check_patrol()
	await _check_aggro()
	var b: Bandit

	# He spawns where the player stands without carrying the player off.
	b = await _setup(3.0, 1)
	await _frames(3)
	_check(_player.global_position.length() < 0.3, "a spawning bandit does not move the player: %s" % _player.global_position)

	# A swing turns to the foe you look at, costs stamina once and hits once.
	b = await _setup(1.8, 1)
	b.set_physics_process(false)
	_player._visual.rotation.y = PI
	var before := _hp(b.actor_id)
	_check(_player.start_attack(), "swing starts")
	_check(is_equal_approx(_sim.vitals(_player.actor_id)[3], 88.0), "a swing costs 12 stamina")
	await _frames(45)
	_check(is_equal_approx(before - _hp(b.actor_id), 18.0), "facing away, the swing still turns and hits once")

	# Guarding does not shorten the time between swings.
	Input.action_press("guard")
	_player.start_attack()
	await _frames(30)
	_check(_player.guarding() and not _player.start_attack(), "guard cancels the recovery but not the wait for the next swing")
	_check(_player._anim.current_animation == "guard", "and the swing clip gives way to the guard (%s)" % _player._anim.current_animation)
	Input.action_release("guard")

	# A press made just too early is kept.
	await _frames(45)
	_player.start_attack()
	await _frames(28)
	_player.press("attack")
	await _until(func(): return _player.swinging(), 0.5)
	_check(_player.swinging(), "an early press is buffered into the next swing")

	# The guard holds the blade up, whatever model and clip carry it.
	await _frames(45)
	var blade: MeshInstance3D = _player.find_child("Weapon", true, false).find_children("*", "MeshInstance3D", true, false)[0]
	var height := func(): return (blade.global_transform * blade.mesh.get_aabb().get_center()).y
	var at_rest: float = height.call()
	Input.action_press("guard")
	await _frames(10)
	_check(height.call() > at_rest + 0.03, "guarding raises the blade (%.2f m from %.2f m)" % [height.call(), at_rest])
	Input.action_release("guard")

	# A guard held through a stun is not a fresh one.
	b = await _setup(1.7, 1)
	b.set_physics_process(false)
	Input.action_press("guard")
	await _frames(60)
	_player.receive_attack(b, Bandit.OVERHEAD)
	await _frames(46)
	_check(_player.receive_attack(b, Bandit.SWING) != "parry", "a guard held through a stun does not parry")
	Input.action_release("guard")

	# The same blow, taken four ways.
	var taken := {}
	for way in ["open", "early guard", "timed guard", "guard, back turned"]:
		b = await _setup(1.7, 1)
		b.set_physics_process(false)
		if way != "open":
			Input.action_press("guard")
		await _frames(6 if way == "timed guard" else 30)
		if way == "guard, back turned":
			_player._visual.rotation.y = PI
		taken[way] = [_player.receive_attack(b, Bandit.SWING), _hp(_player.actor_id)]
		if way == "timed guard":
			_check(_sim.vitals(b.actor_id)[6] < 50.0, "a parry staggers the bandit")
	_check(taken["open"] == ["flinch", 80.0], "an open hit hurts: %s" % [taken["open"]])
	_check(taken["early guard"] == ["block", 100.0], "a guard soaks it: %s" % [taken["early guard"]])
	_check(taken["timed guard"] == ["parry", 100.0], "a late guard parries it: %s" % [taken["timed guard"]])
	_check(taken["guard, back turned"] == ["flinch", 80.0], "a guard does not cover your back: %s" % [taken["guard, back turned"]])

	b = await _setup(1.7, 1)
	b.set_physics_process(false)
	Input.action_press("guard")
	await _frames(30)
	_check(_player.receive_attack(b, Bandit.OVERHEAD) == "guard_break" and not _player.guarding(), "an overhead breaks a held guard")

	# His guard turns a swing and leaves the player open.
	b = await _setup(1.8, 1)
	await physics_frame
	b._enter(Bandit.State.GUARD)
	_player.start_attack()
	await _until(func(): return b.state == Bandit.State.WINDUP, 1.0)
	_check(b.state == Bandit.State.WINDUP and not _player.start_attack(), "swinging into his guard gets a riposte")

	await _check_dead_stays_dead()
	await _check_goes_round()
	await _check_walls()
	await _check_hit_window()
	await _check_dodge()
	await _check_ladder()

	# Different play, different outcome.
	var r := {}
	for policy in ["passive", "mash", "parry", "dodge"]:
		r[policy] = await _duel(policy, 1)
		print("      %s: %s" % [policy, r[policy]])
	_check(r.passive.lost, "standing still loses")
	_check(r.parry.won and r.dodge.won, "answering the telegraph wins")
	_check(r.parry.health > r.mash.health + 20.0, "parrying beats mashing by a wide margin")


## On his real beat in Hollin Bridge: a pause at each end, a steady walk between them.
func _check_patrol() -> void:
	var b := await _setup(25.0, 1)
	b.home = _main._on_ground(_main.ROAMER_HOME)
	b.global_position = b.home
	var ends := {"home": b.home, "post": b.home + Bandit.PATROL}
	var stops: Array[String] = []
	var pauses: Array[int] = []
	var still := 0
	var stride := 0.0
	var last := b.global_position
	var calm := true
	var walked := false
	for i in 60 * 30:
		await physics_frame
		calm = calm and b.state == Bandit.State.IDLE
		walked = walked or b._anim.current_animation == "walk"
		var moved := b.global_position - last
		stride = maxf(stride, Vector2(moved.x, moved.z).length())
		last = b.global_position
		if Vector2(b.velocity.x, b.velocity.z).length() < 0.01:
			still += 1
		elif still > 0:
			var here := "nowhere"
			for end: String in ends:
				var off: Vector3 = b.global_position - ends[end]
				if Vector2(off.x, off.z).length() < 0.7:
					here = end
			stops.append(here)
			pauses.append(still)
			still = 0
			if stops.size() == 3:
				break
	_check(calm and stops == ["post", "home", "post"], "bandit patrols between his waypoints while the player is far off: %s" % [stops])
	var wanted := int(Bandit.PATROL_PAUSE_S * 60)
	_check(pauses.size() == 3 and pauses.all(func(n): return absi(n - wanted) <= 3), "he pauses %.0f s at each: %s frames" % [Bandit.PATROL_PAUSE_S, pauses])
	_check(stride < Bandit.SPEED / 60.0, "he walks his beat without jumps (longest step %.3f m)" % stride)
	_check(walked, "and his legs walk it")
	_check(_hp(_player.actor_id) == 100.0, "keeping your distance costs nothing")


## Walking into his range, or hitting him from outside it, brings him on to attack.
func _check_aggro() -> void:
	var b := await _setup(10.0, 1)
	b.home = _main._on_ground(_main.CAMP_AT)
	b.global_position = b.home
	# West of his beat, where no house stands in the way.
	_player.global_position = _main._on_ground(b.home + Vector3(-24, 0, 0)) + Vector3.UP * 0.05
	await _frames(30)
	_check(b.state == Bandit.State.IDLE, "24 m off, he has not noticed")
	for i in 60 * 10:
		if b.state != Bandit.State.IDLE:
			break
		_look_at(b)
		Input.action_press("move_forward")
		await physics_frame
	Input.action_release("move_forward")
	var gap := b.global_position.distance_to(_player.global_position)
	_check(b.state == Bandit.State.CHASE and gap <= Bandit.AGGRO_RANGE + 0.2, "bandit notices the player walking into his range (%.1f m)" % gap)
	_check(await _until(func(): return b.state == Bandit.State.WINDUP, 10.0), "he closes and telegraphs an attack")
	_check(b._anim.current_animation in ["attack", "overhead"], "swinging his axe as he does (%s)" % b._anim.current_animation)
	_check(await _until(func(): return _hp(_player.actor_id) < 100.0, 3.0), "and the attack lands on a player who does nothing")

	b = await _setup(20.0, 1)
	await _frames(5)
	_check(b.state == Bandit.State.IDLE, "20 m off is outside his range")
	b.on_struck(_sim.apply_hit(b.actor_id, 5.0, 5.0))
	await _frames(30)
	_check(b.state == Bandit.State.CHASE, "being hit brings him on from outside his range")
	_check(await _until(func(): return b.state == Bandit.State.WINDUP, 10.0), "and he attacks")


## Whether any of the world stands between two places, at chest height.
func _walled(a: Vector3, b: Vector3) -> bool:
	var up := Vector3.UP * 1.2
	var ray := PhysicsRayQueryParameters3D.create(a + up, b + up, 1, [_player.get_rid()])
	return not _player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


## The player and one bandit at the given places, facing each other, with him held still.
func _place(player_at: Vector3, bandit_at: Vector3) -> Bandit:
	var b := await _setup(25.0, 1)
	b.set_physics_process(false)
	_player.global_position = player_at
	_sim.set_position(_player.actor_id, player_at)
	b.global_position = bandit_at
	b.home = bandit_at
	_sim.set_position(b.actor_id, bandit_at)
	var to := bandit_at - player_at
	_look_at(b)
	_player._visual.rotation.y = atan2(-to.x, -to.z)
	b.rotation.y = atan2(to.x, to.z)
	await _frames(2)
	return b


## Puts the blow itself in the air, with no wind-up to walk him elsewhere.
func _strike(b: Bandit) -> void:
	b._timing = _sim.attack_timing(Bandit.SWING)
	b.attack = Bandit.SWING
	b._landed = false
	b._enter(Bandit.State.STRIKE)
	b.set_physics_process(true)
	await _frames(20)
	b.set_physics_process(false)


## A house between them stops blows both ways, and stops him starting on the player at all.
func _check_walls() -> void:
	var b := await _place(CORNER_PLAYER, CORNER_BANDIT)
	_check(_walled(CORNER_PLAYER, CORNER_BANDIT), "the corner of the house is between them")
	var before := _hp(b.actor_id)
	var blade := _sim.weapon_durability()
	_check(_player.start_attack(), "swing at the corner starts")
	await _frames(45)
	_check(_hp(b.actor_id) == before and _sim.weapon_durability() == blade, "the player cannot cut him through the wall (bandit %.0f of %.0f)" % [_hp(b.actor_id), before])

	b = await _place(CORNER_PLAYER, CORNER_BANDIT)
	await _strike(b)
	_check(_hp(_player.actor_id) == 100.0, "he cannot hit through the wall (player %.0f)" % _hp(_player.actor_id))
	# The same forced blow in the open, so the check above cannot pass by never striking.
	b = await _place(Vector3(0, 0.05, 0), Vector3(0, 0.05, -1.5))
	await _strike(b)
	_check(_hp(_player.actor_id) < 100.0, "the same blow lands in the open")

	# The whole depth of the house between them, well inside his range.
	var hidden := Vector3(23, 0.05, -7.2)
	var post := Vector3(23, 0.05, -19.9)
	b = await _place(hidden, post)
	_check(_walled(hidden, post) and hidden.distance_to(post) < Bandit.AGGRO_RANGE, "the house hides the player, %.1f m off" % hidden.distance_to(post))
	b.set_physics_process(true)
	await _frames(60)
	_check(b.state == Bandit.State.IDLE, "he does not notice the player through the house (%s)" % Bandit.State.keys()[b.state])
	b.on_struck(_sim.apply_hit(b.actor_id, 5.0, 5.0))
	await _frames(30)
	_check(b.state != Bandit.State.IDLE, "a hit brings him on all the same")
	# The same distance with nothing between, so the check above cannot pass by his being blind.
	b = await _place(Vector3(0, 0.05, 0), Vector3(0, 0.05, -hidden.distance_to(post)))
	b.set_physics_process(true)
	await _frames(5)
	_check(b.state == Bandit.State.CHASE, "in the open he notices at that distance")


## Something solid between them, dead ahead: he goes round it instead of pressing into it.
func _check_goes_round() -> void:
	var b := await _setup(8.0, 1)
	var rock := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 1.5
	shape.height = 3.0
	col.shape = shape
	rock.add_child(col)
	rock.position = Vector3(0, 1.5, -4.0)
	_main.add_child(rock)
	_check(await _until(func(): return b.global_position.distance_to(_player.global_position) <= Bandit.REACH + 0.3, 10.0), "bandit goes round a rock to reach the player (%.1f m off)" % b.global_position.distance_to(_player.global_position))
	rock.free()


## Killed on his feet, mid-swing or on the ground, he never gets up, gives chase or strikes again.
func _check_dead_stays_dead() -> void:
	for when: Bandit.State in [Bandit.State.CHASE, Bandit.State.WINDUP, Bandit.State.DOWN]:
		var name: String = Bandit.State.keys()[when]
		var b := await _setup(1.7, 1)
		var id := b.actor_id
		await _frames(2)
		if when == Bandit.State.WINDUP:
			b._start_attack(Bandit.SWING)
		else:
			b._enter(when)
		await _frames(30 if when == Bandit.State.DOWN else 2)
		var after: Array[Bandit.State] = []
		b.on_struck(_sim.apply_hit(id, 500.0, 1.0))
		b.state_changed.connect(func(s): after.append(s))
		var health := _hp(_player.actor_id)
		var stayed := true
		for i in 60 * 6:
			await physics_frame
			if i == 60:
				b.reset_to_home()
				b._enter(Bandit.State.CHASE)
				b.on_struck("flinch")
			stayed = stayed and not _sim.is_alive(id)
			if is_instance_valid(b):
				stayed = stayed and b.state == Bandit.State.DEAD and b._anim.assigned_animation == "death"
		_check(stayed and after.is_empty(), "killed in %s, he stays dead for 6 s: %s" % [name, after])
		_check(_hp(_player.actor_id) == health, "and lands nothing afterwards (%s)" % name)


## A swing hurts only while its hit window is open, whenever the target turns up.
func _check_hit_window() -> void:
	var timing := _sim.attack_timing(Player.SWING)
	var opens := timing[0]
	var closes := timing[0] + timing[1]

	var b := await _setup(1.8, 1)
	b.set_physics_process(false)
	var full := _hp(b.actor_id)
	_player.start_attack()
	var landed := -1
	for frame in range(1, 46):
		await physics_frame
		if _hp(b.actor_id) < full:
			landed = frame
			break
	_check(landed >= ceili(opens * 60) and landed <= ceili(closes * 60), "no damage during the wind-up: the swing lands on frame %d, the window opens at %.2f s" % [landed, opens])

	b = await _setup(10.0, 1)
	b.set_physics_process(false)
	full = _hp(b.actor_id)
	_player.start_attack()
	await _frames(ceili(closes * 60) + 2)
	b.global_position = _player.global_position + Vector3(0, 0.05, -1.8)
	await _frames(45)
	_check(_hp(b.actor_id) == full, "a foe arriving after the window is not hit")


## A dodge avoids the blow while its i-frames last, unless the pack weighs you down.
func _check_dodge() -> void:
	var late := ceili(Player.IFRAME_TIME * 60) + 2
	for case: Array in [[false, 1, "dodged", 100.0], [false, late, "flinch", 80.0], [true, 1, "flinch", 80.0]]:
		var pack: bool = case[0]
		var b := await _setup(1.7, 1, pack)
		b.set_physics_process(false)
		var stamina: float = _sim.vitals(_player.actor_id)[3]
		_player.start_dodge(Vector3.RIGHT)
		_check(is_equal_approx(stamina - _sim.vitals(_player.actor_id)[3], Player.DODGE_COST), "a dodge costs %.0f stamina" % Player.DODGE_COST)
		await _frames(case[1])
		var got := [_player.receive_attack(b, Bandit.SWING), _hp(_player.actor_id)]
		_check(got == [case[2], case[3]], "swing %d frames into a dodge, pack %s: %s" % [case[1], "on" if pack else "off", got])


## Repeated hits stagger the bandit and then put him down.
func _check_ladder() -> void:
	var b := await _setup(1.8, 1)
	b.set_physics_process(false)
	var results: Array[String] = []
	var states: Array[Bandit.State] = []
	var on_struck := func(_target: Node3D, result: String):
		results.append(result)
		states.append(b.state)
	_player.struck.connect(on_struck)
	for i in 4:
		_player.start_attack()
		await _frames(45)
	_player.struck.disconnect(on_struck)
	_check(results == ["flinch", "stagger", "stagger", "knockdown"], "four swings climb the bandit's ladder: %s" % [results])
	_check(states.slice(1) == [Bandit.State.STAGGERED, Bandit.State.STAGGERED, Bandit.State.DOWN], "he reels, then goes down: %s" % [states])
