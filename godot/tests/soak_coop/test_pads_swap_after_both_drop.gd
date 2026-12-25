extends "res://tests/soak_coop/bot.gd"
## Found by the soak, seed 2 (first bot version): both controllers drop and P2's is the first back.
## It went to P1, and P1's to P2, so each pad drove the other player. Now neither is given away
## until claimed: L1 for player 1, R1 for player 2.
## Synthetic pads have no GUID; two real DualSenses share one, which ties the same way (inferred).
##   godot --headless --audio-driver Dummy --fixed-fps 60 -s res://tests/soak_coop/test_pads_swap_after_both_drop.gd

var _failed := 0


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _run() -> void:
	seed(seed_n)
	rng.seed = seed_n
	DirAccess.make_dir_recursive_absolute(DIR)
	DirAccess.remove_absolute(SAVE)
	await _launch()
	await _join()
	_check(_p(0).input.device == 0 and _p(1).input.device == 1, "P1 holds pad 0 and P2 pad 1")
	# P2's back first and claimed first, then the other way round on both counts.
	await _drop_both()
	await _return(1)
	_check(_p(0).input.device == -1 and _p(1).input.device == -1, "the first pad back is nobody's yet")
	_check(main.pause_menu._notice.text == "Player 1: press L1 on your controller\nPlayer 2: press R1 on your controller",
			"both are told what to press: %s" % main.pause_menu._notice.text.c_escape())
	for other in [START, A, B]:
		await _press(1, other)
	_check(_p(0).input.device == -1 and _p(1).input.device == -1 and main.pause_menu.visible, "no other button claims it, joins or resumes")
	await _press(1, R1)
	_check(_p(1).input.device == 1 and _p(0).input.device == -1, "R1 makes it P2's")
	await _return(0)
	await _press(0, L1)
	await _moves_own("P2 first")
	await _drop_both()
	await _return(0)
	await _return(1)
	await _press(0, L1)
	_check(main.pause_menu._notice.text == "Player 2: press R1 on your controller", "P2 is still asked: %s" % main.pause_menu._notice.text)
	await _press(1, R1)
	await _moves_own("P1 first")
	# One lost on its own needs no claim.
	Input.joy_connection_changed.emit(1, false)
	await _step(10)
	await _return(1)
	_check(_p(1).input.device == 1, "a single lost pad is taken back as before")
	quit(1 if _failed else 0)


func _drop_both() -> void:
	for device in [0, 1]:
		Input.joy_connection_changed.emit(device, false)
	await _step(F)


func _return(device: int) -> void:
	Input.joy_connection_changed.emit(device, true)
	await _step(10)


func _press(device: int, index: JoyButton) -> void:
	_button(device, index, true)
	await _step(3)
	_button(device, index, false)
	await _step(10)


func _moves_own(why: String) -> void:
	_check(not paused and not main.pause_menu.visible and main.router.notice() == "", "%s: the game carries on" % why)
	for i in 2:
		var from := [_p(0).global_position, _p(1).global_position]
		_stick(i, Vector2(1, 0))
		await _step(30)
		_stick(i, Vector2.ZERO)
		await _step(30)
		var own := _flat(_p(i).global_position, from[i])
		var other := _flat(_p(1 - i).global_position, from[1 - i])
		_check(own > 0.5 and other < 0.3, "%s: pad %d moves P%d alone (%.2f, partner %.2f)" % [why, i, i + 1, own, other])
