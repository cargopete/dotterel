extends SceneTree
## Frame time and draw calls with one view and with two, at fixed spots. Needs a display.
##   xvfb-run -s "-screen 0 1920x1080x24" godot --audio-driver Dummy --fixed-fps 60 --resolution 1920x1080 \
##     --rendering-method gl_compatibility -s res://tests/soak_coop/perf.gd -- --frames=40
## [spot name, P1 at, P1 looks at, P2 at, P2 looks at]
const SPOTS := [
	["square-together", Vector3(0, 0, 6), Vector3(0, 0, -10), Vector3(1.6, 0, 6), Vector3(0, 0, -10)],
	["square-facing-apart", Vector3(0, 0, 6), Vector3(0, 0, -20), Vector3(1.6, 0, 6), Vector3(20, 0, 30)],
	["village-and-bridge", Vector3(0, 0, 6), Vector3(10, 0, -10), Vector3(0, 0, 14), Vector3(0, 0, 40)],
	["village-and-camp", Vector3(6, 0, -5), Vector3(30, 0, -17), Vector3(20, 0, -20), Vector3(0, 0, 0)],
]

var frames := 40
var main: Node3D


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--frames="):
			frames = int(arg.get_slice("=", 1))
	_run.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _place(p: Player, at: Vector3, look: Vector3) -> void:
	p.global_position = main._on_ground(at)
	p.velocity = Vector3.ZERO
	p._yaw.rotation.y = atan2(at.x - look.x, at.z - look.z)


func _measure(label: String, views: int) -> void:
	await _wait(10)
	var rids := []
	for i in views:
		var view: SubViewport = main.split_screen.view(i).get_child(0)
		rids.append(view.get_viewport_rid())
		RenderingServer.viewport_set_measure_render_time(rids[i], true)
	await _wait(3)
	var times: Array[float] = []
	var cpu := 0.0
	var last := Time.get_ticks_usec()
	for k in frames:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		for rid: RID in rids:
			cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
	times.sort()
	var per := []
	for i in views:
		var info := []
		for type in [RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW]:
			info.append(RenderingServer.viewport_get_render_info(rids[i], type, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME))
		var view: SubViewport = main.split_screen.view(i).get_child(0)
		per.append("p%d %dx%d x%.2f visible=%d shadow=%d" % [i + 1, view.size.x, view.size.y, view.scaling_3d_scale, info[0], info[1]])
	print("PERF %s views=%d median_ms=%.1f p95_ms=%.1f cpu_render_ms=%.1f total_draws=%d | %s" % [
		label, views, times[times.size() / 2], times[int(times.size() * 0.95)], cpu / frames,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), " | ".join(per)])


func _run() -> void:
	seed(1)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	main = load("res://main.tscn").instantiate()
	main.save_path = "user://soak-coop-perf.ron"
	root.add_child(main)
	await _wait(30)
	for b: Bandit in main.bandits:
		b.process_mode = Node.PROCESS_MODE_DISABLED
	print("PERF renderer=%s adapter=%s window=%s" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name(), root.size])
	for views in [1, 2]:
		if views == 2:
			Input.joy_connection_changed.emit(1, true)
			main.coop.join(1)
			await _wait(40)
		for spot: Array in SPOTS:
			_place(main.player, spot[1], spot[2])
			if views == 2:
				_place(main.coop.second, spot[3], spot[4])
			await _measure(spot[0], views)
	quit(0)
