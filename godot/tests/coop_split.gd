extends SceneTree
## The split-screen rig: one view for one player, two views of one world for two.
##   godot --headless --fixed-fps 60 -s res://tests/coop_split.gd

var _failures := 0
var _main: Node3D
var _split: SplitScreen
var _frame := 0
var _mouse_events := 0


class MouseProbe:
	extends Node
	var seen: Callable

	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventMouse:
			seen.call()


func _initialize() -> void:
	_run.call_deferred()


## A script error must not leave the run hanging.
func _process(_delta: float) -> bool:
	_frame += 1
	if _frame > 3000:
		printerr("FAIL  timed out")
		quit(1)
	return false


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
		await process_frame


func _screen() -> Vector2:
	return root.get_visible_rect().size


func _view_camera(i: int) -> Camera3D:
	return (_split.view(i).get_child(0) as SubViewport).get_camera_3d()


func _run() -> void:
	# Headless windows are tiny; take the project's size.
	root.size = Vector2i(1600, 900)
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	_main.save_path = "user://coop_split_test.ron"
	await _frames(20)
	_split = _main.split_screen
	var first: Player = _main.player
	await _one_view(first, "at the start")

	var probe := MouseProbe.new()
	probe.seen = func(): _mouse_events += 1
	root.add_child(probe)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_MIDDLE
	click.pressed = true
	click.position = _screen() / 2
	root.push_input(click, true)
	_check(_mouse_events == 1, "the views let the mouse through to the game")

	var stood := first.global_position
	_split.toggle_debug()
	await _frames(12)
	var part: float = _split.view(1).size.x / _screen().x
	_check(part > 0.05 and part < 0.45, "the second view is sliding in (%.2f)" % part)
	await _frames(30)
	var second: Player = _main.get_node("StandIn")
	var a: SubViewport = _split.view(0).get_child(0)
	var b: SubViewport = _split.view(1).get_child(0)
	_check(_split.view(1).visible, "two views are shown")
	_check(a.find_world_3d() == b.find_world_3d() and a.find_world_3d() == root.world_3d, "both see one world")
	var half := (_screen().x - SplitScreen.DIVIDER) / 2
	for i in 2:
		var width: float = _split.view(i).size.x
		_check(absf(width - half) <= 2.0, "view %d is half the width (%.0f of %.0f)" % [i + 1, width, _screen().x])
		var port: SubViewport = _split.view(i).get_child(0)
		_check(port.size == Vector2i(_split.view(i).size), "view %d renders at its own size %s" % [i + 1, port.size])
	_check(_view_camera(0) == first.camera() and _view_camera(1) == second.camera(), "each view has its own player's camera")
	_check(first.camera().current and second.camera().current, "both cameras are current")
	_check(root.get_camera_3d() == null, "the root viewport draws no third view")

	_check(first.global_position.distance_to(stood) < 0.05, "the stand-in does not move the first player")
	var at_a := first.camera().global_position
	var at_b := second.camera().global_position
	second.global_position += Vector3(0, 0, 3)
	await _frames(10)
	_check(second.camera().global_position.distance_to(at_b) > 2.0, "the second camera follows the second player")
	_check(first.camera().global_position.distance_to(at_a) < 0.05, "and the first camera stays put")
	at_b = second.camera().global_position
	first.global_position += Vector3(-3, 0, 0)
	await _frames(10)
	_check(first.camera().global_position.distance_to(at_a) > 2.0, "the first camera follows the first player")
	_check(second.camera().global_position.distance_to(at_b) < 0.05, "and the second camera stays put")

	var ears: AudioListener3D = _main.sound.listener
	var middle := (first.camera().global_position + second.camera().global_position) / 2
	_check(ears.is_current() and ears.get_viewport() == a, "the one listener is current")
	_check(a.is_audio_listener_3d() and not b.is_audio_listener_3d(), "only the first view hears")
	_check(ears.global_position.distance_to(middle) < 0.05, "the listener is midway between the views")

	_split.toggle_debug()
	await _frames(45)
	await _one_view(first, "after joining back")
	_check(not is_instance_valid(second), "the stand-in is gone")

	_split.toggle_debug()
	await _frames(45)
	_check(_split.view(1).visible and _view_camera(1) != null, "it splits a second time")
	_split.toggle_debug()
	await _frames(45)

	var other := Camera3D.new()
	root.add_child(other)
	other.make_current()
	await _frames(3)
	_check(not _split.visible, "a camera in the root viewport takes the screen")
	other.free()
	await _frames(3)
	_check(_split.visible, "and gives it back")

	await _real_second_player(first)

	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


## A second player who stays in the world, before joining and after leaving. Godot hands the root
## viewport to any camera in it when it has no other, which must never be a player's.
func _real_second_player(first: Player) -> void:
	var second := Player.new()
	second.sim = _main.sim
	second.actor_id = _main.sim.spawn("player")
	second.controls_enabled = false
	second.position = first.global_position + Vector3(2.0, 0.5, 0.0)
	_main.add_child(second)
	await _frames(3)
	_check(root.get_camera_3d() == null and _split.visible, "a player yet to join does not take the screen")

	_split.split(second)
	await _frames(45)
	_split.unsplit()
	await _frames(45)
	_check(root.get_camera_3d() == null and _split.visible, "nor does one who has left")
	await _one_view(first, "after a second player leaves")

	var other := Camera3D.new()
	root.add_child(other)
	other.make_current()
	await _frames(3)
	other.free()
	await _frames(3)
	_check(root.get_camera_3d() == null and _split.visible, "nor when another root camera goes")

	_split.split(second)
	await _frames(45)
	_check(_split.visible and _view_camera(1) == second.camera() and second.camera().current, "and can join again")
	_split.unsplit()
	await _frames(45)
	second.queue_free()
	await _frames(3)


func _one_view(player: Player, when: String) -> void:
	_check(not _split.view(1).visible and not _split.is_split(), "one view %s" % when)
	_check(_split.view(0).size.is_equal_approx(_screen()), "it fills the screen %s %s" % [when, _split.view(0).size])
	_check(_view_camera(0) == player.camera() and player.camera().current, "with the player's camera %s" % when)
	var ears: AudioListener3D = _main.sound.listener
	_check(ears.is_current() and ears.global_position.distance_to(player.camera().global_position) < 0.05,
			"and the listener on it %s" % when)
