extends "res://tests/soak_coop/bot.gd"
## Breaks the running game on purpose and checks that the bot's detectors report it, so that a clean
## soak means something. Exits 1 if a detector stays silent.
##   godot --headless --audio-driver Dummy --fixed-fps 60 -s res://tests/soak_coop/selftest.gd

var _silent := 0
var _break_save := false


func _expect(kind: String) -> void:
	var seen := faults.keys().any(func(k): return k.begins_with(kind))
	print("%s  detects %s" % ["ok  " if seen else "FAIL", kind])
	if not seen:
		_silent += 1


func _key(code: Key) -> void:
	# A save that comes back different from what was written.
	if code == KEY_F9 and _break_save:
		var text := FileAccess.get_file_as_string(SAVE)
		var file := FileAccess.open(SAVE, FileAccess.WRITE)
		file.store_string(text.replace("Firewood: 4", "Firewood: 3"))
		file.close()
	await super(code)


func _fresh() -> void:
	DirAccess.remove_absolute(SAVE)
	await _launch()
	await _join()
	await _step(3 * F)
	faults.clear()


func _run() -> void:
	seed(seed_n)
	rng.seed = seed_n
	DirAccess.make_dir_recursive_absolute(DIR)
	await _fresh()
	main.split_screen.view(1).get_child(0).get_camera_3d().current = false
	await _step(40)
	_expect("camera")

	await _fresh()
	main.coop.second.global_position = Vector3(0, -20, 6)
	# At once: the game itself lifts a sunk body back up on its next frame.
	_watch()
	_expect("off-map")

	await _fresh()
	var at: Vector3 = main.coop.second.global_position
	for k in 12:
		var wall := StaticBody3D.new()
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.6, 5.0, 0.2)
		col.shape = box
		wall.add_child(col)
		var a := TAU * k / 12.0
		wall.position = at + Vector3(sin(a), 0, cos(a)) * 0.65 + Vector3.UP * 2.0
		wall.rotation.y = a
		main.add_child(wall)
	await _step(10)
	await _probe_stuck(1)
	_expect("player-stuck")

	await _fresh()
	await _tap(1, JOY_BUTTON_DPAD_UP)
	main.coop.inventory_panel.set_process_input(false)
	await _close_all("selftest")
	_expect("panel-stuck")

	await _fresh()
	main.player.controls_enabled = false
	await _settle(0)
	_expect("controls-stuck")

	await _fresh()
	# P2 listening to P1's pad.
	main.coop.inventory_panel.input = main.player.input
	main.inventory_panel.set_process_input(false)
	await _tap(0, JOY_BUTTON_DPAD_UP)
	_expect("input-crossed")

	await _fresh()
	sim.apply_hit(main.coop.second.actor_id, 1000.0, 0.0)
	main.coop.set_physics_process(false)
	await _step(11 * F)
	_expect("never-woke")

	# A partner who lies long and then falls to the defeat of both is not one who never woke.
	await _fresh()
	sim.apply_hit(main.coop.second.actor_id, 1000.0, 0.0)
	# The frame a blow lands on, before the game has laid them down.
	_watch()
	await _step(12 * F)
	sim.apply_hit(main.player.actor_id, 1000.0, 0.0)
	await _step(3 * F)
	var cried := faults.keys().any(func(k): return k.begins_with("never-woke"))
	print("%s  quiet at the defeat of both" % ("FAIL" if cried else "ok  "))
	if cried:
		_silent += 1

	# Downed and never got up: the bleed-out alone is 45 s, so the detector allows that long, no more.
	await _fresh()
	sim.apply_hit(main.coop.second.actor_id, 1000.0, 0.0)
	sim.go_down(main.coop.second.actor_id)
	main.coop.set_physics_process(false)
	sim.set_process(false)
	await _step(51 * F)
	_expect("never-woke:p2-down")

	await _fresh()
	_break_save = true
	await _do_roundtrip()
	_expect("save-differs")

	print("%d silent detector(s)" % _silent)
	quit(1 if _silent else 0)
