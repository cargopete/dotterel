extends SceneTree
## Fights the bandit with scripted players, so a rules change shows up as a different outcome.
##   godot --headless --fixed-fps 60 -s res://tests/fight.gd                    checks
##   godot --headless --fixed-fps 60 -s res://tests/fight.gd -- parry 20        20 duels, summary
## The duellists see only the bandit's telegraph and answer it after a human reaction time.

const POLICIES: Array[String] = ["passive", "mash", "turtle", "parry", "dodge", "dodge_with_pack"]
const DUEL_LIMIT_S := 30.0
const REACTION_S := 0.26
const REACTION_SPREAD_S := 0.05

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
	# Patrol and aggro.
	var b := await _setup(25.0, 1)
	var from := b.global_position
	await _frames(240)
	_check(b.state == Bandit.State.IDLE and b.global_position.distance_to(from) > 1.0, "bandit patrols while the player is far off")
	_check(_hp(_player.actor_id) == 100.0, "keeping your distance costs nothing")
	b = await _setup(12.0, 1)
	_check(await _until(func(): return b.state == Bandit.State.CHASE), "bandit notices the player inside his range")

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
	Input.action_release("guard")

	# A press made just too early is kept.
	await _frames(45)
	_player.start_attack()
	await _frames(28)
	_player.press("attack")
	await _until(func(): return _player.swinging(), 0.5)
	_check(_player.swinging(), "an early press is buffered into the next swing")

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

	# Different play, different outcome.
	var r := {}
	for policy in ["passive", "mash", "parry", "dodge"]:
		r[policy] = await _duel(policy, 1)
		print("      %s: %s" % [policy, r[policy]])
	_check(r.passive.lost, "standing still loses")
	_check(r.parry.won and r.dodge.won, "answering the telegraph wins")
	_check(r.parry.health > r.mash.health + 20.0, "parrying beats mashing by a wide margin")
