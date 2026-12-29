extends SceneTree
## What the maps cost: script time per redraw, and canvas draw calls with each shown or hidden.
## Run by hand under a renderer, not part of the gate.
##   godot --path godot --resolution 1600x900 -s res://tests/map_cost.gd


class Timed extends GameMap:
	var usec := 0
	var draws := 0

	func _draw() -> void:
		var t := Time.get_ticks_usec()
		super()
		usec += Time.get_ticks_usec() - t
		draws += 1


var _main: Node3D
var _frame := 0


func _initialize() -> void:
	_run.call_deferred()


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame > 10000:
		printerr("FAIL  timed out")
		quit(1)
	return false


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _canvas_calls() -> int:
	var total := 0
	for view: Node in [root] + root.find_children("*", "SubViewport", true, false):
		total += RenderingServer.viewport_get_render_info((view as Viewport).get_viewport_rid(),
				RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS,
				RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
	return total


## Median render time of the window's own canvas (the 3D is drawn in SubViewports), with the
## minimaps shown and hidden by turns so that drift in the machine's load hits both alike.
func _canvas_ms(huds: Array) -> Array:
	var view := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	var seen := [[], []]
	for block in 8:
		for hud: Hud in huds:
			hud.map.modulate.a = 1.0 if block % 2 == 0 else 0.0
		await _wait(4)
		for i in 15:
			await process_frame
			seen[block % 2].append(RenderingServer.viewport_get_measured_render_time_cpu(view)
					+ RenderingServer.viewport_get_measured_render_time_gpu(view))
	for hud: Hud in huds:
		hud.map.modulate.a = 1.0
	for list: Array in seen:
		list.sort()
	return [seen[0][30], seen[1][30]]


## Draws one stand-in map like `like` for 60 frames and reports its mean script time.
func _time(like: GameMap, label: String) -> void:
	var map := Timed.new()
	for prop: String in ["local", "focus", "radius", "model", "pins", "markers", "show_labels"]:
		map.set(prop, like.get(prop))
	map.size = like.size
	var layer := CanvasLayer.new()
	layer.add_child(map)
	root.add_child(layer)
	for i in 61:
		map.queue_redraw()
		await process_frame
	print("%s redraw: %.0f us mean over %d draws" % [label, float(map.usec) / map.draws, map.draws])
	layer.queue_free()
	await _wait(2)


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	_main.save_path = "user://map-cost-test.ron"
	root.add_child(_main)
	await _wait(30)
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
	_main.sim.start_quest("cold_hearth")
	await _wait(5)
	var hud: Hud = _main.hud
	var shown := _canvas_calls()
	# Hidden on the node's parent side: the HUD goes on feeding it, so only drawing differs.
	hud.map.modulate.a = 0.0
	await _wait(5)
	var hidden := _canvas_calls()
	hud.map.modulate.a = 1.0
	var solo := await _canvas_ms([hud])
	print("solo canvas render: %.2f ms with the minimap, %.2f ms without" % solo)
	_main.map_panel.open()
	await _wait(5)
	var full := _canvas_calls()
	print("canvas draw calls: minimap shown %d, minimap hidden %d, full map open %d" % [shown, hidden, full])
	await _time(hud.map, "minimap")
	await _time(_main.map_panel.canvas(), "full map")
	var t := Time.get_ticks_usec()
	for i in 1000:
		hud._update_map()
	print("hud map feed: %.1f us" % (float(Time.get_ticks_usec() - t) / 1000.0))
	t = Time.get_ticks_usec()
	for i in 100:
		_main._map_model()
	print("map model build (once per HUD): %.0f us" % (float(Time.get_ticks_usec() - t) / 100.0))
	_main.map_panel.close()
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)
	var join := InputEventJoypadButton.new()
	join.device = 1
	join.button_index = JOY_BUTTON_START
	join.pressed = true
	Input.parse_input_event(join)
	await _wait(60)
	if _main.coop.hud:
		var both := await _canvas_ms([hud, _main.coop.hud])
		print("split canvas render: %.2f ms with both minimaps, %.2f ms without" % both)
		var with_calls := _canvas_calls()
		hud.map.modulate.a = 0.0
		_main.coop.hud.map.modulate.a = 0.0
		await _wait(5)
		print("split canvas draw calls: %d with both minimaps, %d without" % [with_calls, _canvas_calls()])
	quit()
