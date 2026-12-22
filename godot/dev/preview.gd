extends SceneTree
## godot -s res://dev/preview.gd -- scene.tscn out.png  cam_x cam_y cam_z  look_x look_y look_z
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var s: Node = load(a[0]).instantiate()
	root.add_child(s)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.6, 0.75, 0.9)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.7, 0.75)
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 35, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.global_position = Vector3(float(a[2]), float(a[3]), float(a[4]))
	cam.look_at(Vector3(float(a[5]), float(a[6]), float(a[7])))
	for i in 8:
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(a[1])
	quit()
