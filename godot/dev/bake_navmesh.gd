extends SceneTree
## Dev tool: bakes the bandit's navigation mesh. Run again after moving or adding anything solid.
## Run from godot/:  godot --headless --import && godot --headless -s res://dev/bake_navmesh.gd


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var world := NavBake.world()
	root.add_child(world)
	await physics_frame
	var started := Time.get_ticks_usec()
	var mesh := NavBake.bake(world)
	var ms := (Time.get_ticks_usec() - started) / 1000.0
	var err := ResourceSaver.save(mesh, NavBake.PATH)
	print("save %s -> %s: %d polygons, baked in %.0f ms" % [NavBake.PATH, error_string(err), mesh.get_polygon_count(), ms])
	quit(0 if err == OK and mesh.get_polygon_count() > 0 else 1)
