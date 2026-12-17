extends SceneTree
## Windowed: godot -s res://tests/screenshot.gd -- /abs/out.png [hours to skip]. The HUD in the capture can lag the sim.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 120:
		await process_frame
	var args := OS.get_cmdline_user_args()
	if args.size() > 1:
		main.sim.rest(0, int(args[1]), 0, 0.0)
	main.player.start_attack()
	for i in 14:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	quit()
