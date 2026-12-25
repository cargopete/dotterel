extends SceneTree
## An ambusher that a defeat removes is gone from the sim too, so it cannot block rest.
##   godot --headless --fixed-fps 60 -s res://tests/ambusher.gd

const SAVE := "user://ambusher.ron"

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


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	await _frames(30)
	var sim: SimWorld = _main.sim
	var player: Player = _main.player
	# The roamer has no part in this.
	for b: Bandit in _main.bandits:
		b.process_mode = Node.PROCESS_MODE_DISABLED
		b.global_position = Vector3(100, 2, 100)
	await _frames(2)
	_main.spawn_bandit(_main._on_ground(player.global_position + Vector3(7, 0, 0)), true)
	await _frames(10)
	player.receive_hit(1000.0, 0.0)
	await _frames(int(_main.DEFEAT_S * 60) + 30)
	_check(_main.bandits.size() == 1, "the ambusher is gone after the defeat")
	_check(not sim.enemy_near(), "nothing unseen blocks resting")
	_main.save_game(SAVE)
	_main.load_game(SAVE)
	await _frames(2)
	_check(_main.bandits.size() == 1, "and a load does not bring him back")
	_finished = true


func _process(_delta: float) -> bool:
	if _finished:
		print("%d failure(s)" % _failures)
		quit(1 if _failures > 0 else 0)
	return false
