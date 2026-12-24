extends SceneTree
## Day, night, warmth and the village lamps (issue #18).
##   godot --headless --fixed-fps 60 -s res://tests/daynight.gd [-- /abs/still-dir]
## With a directory and a display it also saves one `scripted` still per time of day.

const HOUR := 3600

var _failures := 0
var _main: Node3D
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
		await process_frame


func _lit() -> int:
	return _main.day_night.lamps.filter(func(l): return l.visible).size()


func _run() -> void:
	# A script error stops this coroutine but not the tree.
	create_timer(60.0).timeout.connect(func():
		printerr("FAIL  day and night test did not finish")
		quit(1))
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	await _frames(30)
	_sim = _main.sim
	for b: Bandit in _main.bandits:
		b.process_mode = Node.PROCESS_MODE_DISABLED
	var player: Player = _main.player
	var sun: DirectionalLight3D = _main.get_node("Sun")
	var env: Environment = _main.day_night.env

	_sim.wait(3 * HOUR)
	await _frames(3)
	_check(_sim.clock_text().begins_with("Day 1  12:0"), "noon: %s" % _sim.clock_text())
	_check(_lit() == 0, "lamps are off at noon")
	_check(_main.day_night.lamps.size() > VillageLayout.HOUSES.size(), "lanterns and door lights: %d" % _main.day_night.lamps.size())
	_check(_sim.thermal() == "Comfortable" and is_equal_approx(_sim.warmth(), 1.0), "warm at noon")
	var noon_sun := sun.light_energy

	_sim.wait(6 * HOUR)
	await _frames(3)
	_check(_lit() == _main.day_night.lamps.size(), "lamps light at dusk")

	_sim.wait(9 * HOUR)
	await _frames(3)
	_check(_sim.clock_text().begins_with("Day 2  03:0"), "night: %s" % _sim.clock_text())
	_check(_sim.fires().is_empty() and _sim.thermal() == "Cold", "cold at 03:00 away from fire: %s" % _sim.thermal())
	var night: float = _sim.warmth()
	_check(night < 0.4, "a night in the open costs warmth (%.2f)" % night)
	_check(sun.light_energy > 0.1 and sun.light_energy < 0.3 * noon_sun, "moonlight is dim but there (%.2f, noon %.2f)" % [sun.light_energy, noon_sun])
	_check(env.ambient_light_energy >= 0.5 and env.ambient_light_sky_contribution < 0.1, "night has an ambient floor")
	await _frames(3)
	_check(_main.hud._clock.text == _sim.clock_text(), "HUD shows the clock: %s" % _main.hud._clock.text)
	_check(_main.hud._warmth_label.text.ends_with("Cold"), "HUD shows warmth: %s" % _main.hud._warmth_label.text)

	_check(_sim.build_fire(), "fire lit")
	_sim.wait(HOUR)
	_check(_sim.thermal() == "Comfortable" and _sim.warmth() > night + 0.5, "warmth recovers by the fire (%.2f -> %.2f)" % [night, _sim.warmth()])

	var at := player.global_position
	_sim.set_position(player.actor_id, at + Vector3(10, 0, 0))
	_check(_sim.thermal() == "Cold", "the fire does not reach ten metres")
	_sim.set_position(player.actor_id, at)

	_sim.wait(4 * HOUR)
	await _frames(3)
	_check(_lit() == 0, "lamps are off after dawn (%s)" % _sim.clock_text())

	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		await _stills(args[0])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _stills(dir: String) -> void:
	_main.player.controls_enabled = false
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.fov = 68.0
	cam.global_position = Vector3(9.0, Terrain.height_fn(9.0, 5.0) + 2.6, 5.0)
	cam.look_at(Vector3(-4.0, 1.8, -8.0))
	cam.make_current()
	for hour: float in [6.0, 12.0, 18.0, 0.0]:
		_main.lighting_hour_override = hour
		await _frames(6)
		var path := "%s/daynight_%02d.png" % [dir, int(hour)]
		_check(root.get_viewport().get_texture().get_image().save_png(path) == OK, "saves %s (scripted)" % path)
