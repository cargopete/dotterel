extends SceneTree
## Scripted stills of the minimap and the full map, solo and split.
##   godot --path godot --resolution 1280x720 -s res://tests/map_stills.gd -- /abs/out/dir
## Still names carry the window size.

var _main: Node3D
var _stills := ""
var _frame := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_stills = args[0] if args.size() > 0 else ""
	_run.call_deferred()


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame > 10000:
		printerr("FAIL  timed out")
		quit(1)
	return false


func _wait(n: int) -> void:
	RenderingServer.render_loop_enabled = false
	for i in n:
		await process_frame
	await process_frame


func _button(device: int, index: JoyButton, down: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = index
	ev.pressed = down
	Input.parse_input_event(ev)
	await process_frame


func _tap(device: int, index: JoyButton) -> void:
	await _button(device, index, true)
	await _button(device, index, false)


func _still(name: String) -> void:
	if _stills.is_empty():
		return
	RenderingServer.render_loop_enabled = true
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var shot := root.get_texture().get_image()
	var path := _stills.path_join("%s_%dx%d.png" % [name, shot.get_width(), shot.get_height()])
	shot.save_png(path)
	print("saved ", path)
	RenderingServer.render_loop_enabled = false


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	_main.save_path = "user://map-stills-test.ron"
	root.add_child(_main)
	await _wait(40)
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)
	var p1: Player = _main.player
	p1.global_position = Vector3(0.0, 0.05, 6.0)
	p1._visual.rotation.y = PI
	_main.sim.start_quest("cold_hearth")
	await _wait(12)
	await _still("minimap_solo")
	_main.map_panel.open()
	await _wait(8)
	await _still("map_solo")
	_main.map_panel.close()
	await _wait(4)
	await _tap(1, JOY_BUTTON_START)
	await _wait(70)
	if _main.coop.second:
		_main.coop.second.global_position = Vector3(4.0, 0.05, 2.0)
		_main.coop.second._visual.rotation.y = 0.0
	await _wait(12)
	await _still("minimap_split")
	_main.talk_to(_main.villagers[0])
	await _wait(8)
	await _still("talk_split")
	_main.dialogue_panel.close()
	await _wait(4)
	if _main.coop.map_panel:
		_main.coop.map_panel.open()
		await _wait(8)
		await _still("map_split")
	quit()
