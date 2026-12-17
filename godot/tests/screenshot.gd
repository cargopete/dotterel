extends SceneTree
## Windowed: godot -s res://tests/screenshot.gd -- /abs/out_dir [hours to skip]
## Scripted vistas from fixed cameras with the HUD hidden: village.png, bridge.png, overlook.png.

const VISTAS := {
	"village": [Vector3(-3.0, 2.6, 8.0), Vector3(2.0, 1.5, -6.0)],
	"bridge": [Vector3(-9.0, 2.2, 28.0), Vector3(0.0, 0.8, 17.0)],
	"overlook": [Vector3(-30.0, 27.0, 46.0), Vector3(3.0, 0.0, 6.0)],
}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 60:
		await process_frame
	var args := OS.get_cmdline_user_args()
	if args.size() > 1:
		main.sim.rest(0, int(args[1]), 0, 0.0)
	main.hud.hide()
	var cam := Camera3D.new()
	cam.fov = 62.0
	main.add_child(cam)
	cam.make_current()
	for vista: String in VISTAS:
		cam.global_position = VISTAS[vista][0]
		cam.look_at(VISTAS[vista][1])
		for i in 20:
			await process_frame
		var img := root.get_viewport().get_texture().get_image()
		img.save_png("%s/%s.png" % [args[0], vista])
	quit()
