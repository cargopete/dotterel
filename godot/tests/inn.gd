extends SceneTree
## The rest panel warns of cold only where sleep would in fact suffer for it.
##   godot --headless --fixed-fps 60 -s res://tests/inn.gd

var _failures := 0
var _finished := false
var _main: Node3D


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


func _panel_warns() -> bool:
	_main.open_rest()
	await _frames(2)
	var text: String = _main.rest_menu._summary.text
	_main.rest_menu.close()
	_main._on_menu_closed()
	return text.contains("sleep will do you less good")


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	await _frames(30)
	var sim: SimWorld = _main.sim
	var player: Player = _main.player
	for b: Bandit in _main.bandits:
		b.process_mode = Node.PROCESS_MODE_DISABLED
		b.global_position = Vector3(100, 2, 100)
	# From 09:00 to 03:00.
	sim.wait(18 * 3600)
	await _frames(2)
	_check(await _panel_warns(), "on open ground at night it warns of cold")
	var bed := sim.inn_bed()
	player.global_position = _main._on_ground(bed + Vector3(0.8, 0, 0))
	await _frames(10)
	_check(sim.shelter() == "bed", "standing by the inn bed")
	_check(not await _panel_warns(), "at the inn bed it does not")
	_finished = true


func _process(_delta: float) -> bool:
	if _finished:
		print("%d failure(s)" % _failures)
		quit(1 if _failures > 0 else 0)
	return false
