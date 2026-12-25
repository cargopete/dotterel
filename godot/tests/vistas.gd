extends SceneTree
## Scripted vista captures (no HUD, no debug text), from fixed viewpoints at golden hour.
## Windowed: godot -s res://tests/vistas.gd -- /abs/out/dir [name ...]
## Each viewpoint is {name, eye, target, fov}; eye.y is metres above the terrain at that spot.

const GOLDEN_HOUR := 16.7
const VIEWS := [
	{"name": "village_square", "eye": Vector3(4.5, 1.8, 6.5), "target": Vector3(-3.0, 3.2, -12.0), "fov": 68.0},
	{"name": "stone_bridge", "eye": Vector3(1.4, 1.9, 7.0), "target": Vector3(0.0, 0.7, 26.0), "fov": 56.0},
	{"name": "overlook", "eye": Vector3(-62.0, 8.0, -50.0), "target": Vector3(6.0, 0.0, 8.0), "fov": 58.0},
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	main.lighting_hour_override = GOLDEN_HOUR
	main.hud.hide()
	# These are shots of the place: Old Wenna by the bridge would fill a corner of one and
	# tip it over the gate's limit for clipped pixels.
	for villager: Node3D in main.villagers:
		villager.hide()
	main.player.controls_enabled = false
	var cam := Camera3D.new()
	root.add_child(cam)
	for i in 8:
		await process_frame
	for v: Dictionary in VIEWS:
		if args.size() > 1 and not args.has(v.name):
			continue
		var eye: Vector3 = v.eye
		eye.y += Terrain.height_fn(eye.x, eye.z)
		cam.fov = v.fov
		cam.global_position = eye
		cam.look_at(v.target)
		cam.make_current()
		for i in 3:
			await process_frame
		var path := "%s/%s.png" % [args[0], v.name]
		root.get_viewport().get_texture().get_image().save_png(path)
		print("saved ", path)
	quit()
