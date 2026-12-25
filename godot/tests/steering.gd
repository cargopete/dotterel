extends SceneTree
## Does the bandit get about among solid things, and is the mesh he plans on up to date?
##   godot --headless --fixed-fps 60 -s res://tests/steering.gd

const LIMIT_S := 12.0
## [what is in the way, the player, the bandit]. A still player, out of reach, the bandit after him.
const PLACES := [
	["the barrels by the wagon", Vector3(-7.39, 0.05, -5.95), Vector3(-3.41, 0.05, -10.45)],
	["the wheelbarrow", Vector3(-6.46, 0.05, 4.8), Vector3(-12.34, 0.05, 3.6)],
	["the bench by the second house", Vector3(2.65, 0.05, -7.34), Vector3(4.55, 0.05, -1.66)],
	["a lantern post", Vector3(7.14, 0.05, -2.6), Vector3(1.26, 0.05, -3.8)],
	["a lantern post by the river", Vector3(2.45, 0.05, 11.16), Vector3(4.35, 0.05, 16.84)],
	["the fence west of the bridge", Vector3(-4.06, 0.05, 16.9), Vector3(-9.94, 0.05, 15.7)],
	["the fence, end on", Vector3(-11.94, 0.05, 15.7), Vector3(-6.06, 0.05, 16.9)],
	["a corner of the east cottage", Vector3(18.76, 0.05, -18.25), Vector3(19.75, 0.05, -19.36)],
	["the whole east cottage", Vector3(23, 0.05, -7.2), Vector3(23, 0.05, -19.9)],
	# These four caught faults in following the mesh itself.
	["a house corner", Vector3(-6.44, 0.05, 12.0), Vector3(-18.56, 0.05, 5.0)],
	["a house across the river", Vector3(-3.94, 0.05, 43.5), Vector3(-16.06, 0.05, 36.5)],
	["the uneven river bank", Vector3(-27.88, 0.06, 44.06), Vector3(-30.81, -0.15, 36.44)],
	["the end of the mesh, to open ground beyond", Vector3(70, 0.3, 0), Vector3(58, 0.05, 3)],
]

var _failures := 0
var _main: Node3D
var _player: Player
var _bandit: Bandit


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


## The player and a new bandit at the given places.
func _place(player_at: Vector3, bandit_at: Vector3) -> void:
	_main.bandits.erase(_bandit)
	_bandit.queue_free()
	await physics_frame
	_player.global_position = player_at
	_player.velocity = Vector3.ZERO
	_main.sim.revive(_player.actor_id)
	_player.recover()
	_bandit = _main.spawn_bandit(bandit_at, false)
	_bandit.rng.seed = 1
	_main.sim.set_position(_player.actor_id, player_at)


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	await _frames(30)
	_player = _main.player
	# The training dummy is not what is being tested.
	_main.dummy.process_mode = Node.PROCESS_MODE_DISABLED
	_main.dummy.position.y = -50.0
	_bandit = _main.bandits[0]

	for place: Array in PLACES:
		await _place(place[1], place[2])
		_bandit._enter(Bandit.State.CHASE)
		var frames := 0
		while _bandit.state != Bandit.State.WINDUP and frames < LIMIT_S * 60:
			await physics_frame
			frames += 1
		var up := Vector3.UP * 1.2
		var ray := PhysicsRayQueryParameters3D.create(_bandit.global_position + up, _player.global_position + up, 1, [_player.get_rid()])
		var clear := _player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
		_check(_bandit.state == Bandit.State.WINDUP and clear, "he gets round %s to a clear blow (%.1f s, ended %s)" % [place[0], frames / 60.0, _bandit.global_position.snappedf(0.1)])

	await _check_patrol()
	await _check_flee()
	_check_mesh(_main)
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


## [what is in the way, his home]. The leg of his beat from there runs into it.
const BEATS := [
	["the corner of a house", Vector3(2.0, 0.05, -10.0)],
	["a rock in the west meadow", Vector3(-35.9, 0.3, -31.2)],
	["the rock next to it", Vector3(-34.6, 0.3, -31.5)],
	["a rock beyond the river", Vector3(-16.1, 0.4, 54.6)],
	["the fence west of the bridge", Vector3(-10.0, 0.05, 14.8)],
	["a lantern post", Vector3(1.2, 0.05, -4.1)],
]
## [what is behind him, the player, the bandit]. Straight away from the player leads into it.
const CORNERED := [
	["a house", Vector3(8, 0.05, -1.0), Vector3(8, 0.05, -6.5)],
	["the barrels by the wagon", Vector3(-2.6, 0.05, -11.35), Vector3(-4.6, 0.05, -9.6)],
	["the fence west of the bridge", Vector3(-7.0, 0.05, 11.5), Vector3(-7.0, 0.05, 14.8)],
	["the corner of the east cottage", Vector3(12.5, 0.05, -24.5), Vector3(17.6, 0.05, -20.2)],
	["the end of the bridge", Vector3(-5.2, 0.1, 13.6), Vector3(-4.0, 0.1, 15.8)],
	["the rocks in the west meadow", Vector3(-32.7, 0.6, -35.2), Vector3(-32.9, 0.4, -32.7)],
]
## Far enough that he has not merely sidled along what is behind him.
const AWAY := 14.0
const AWAY_LIMIT_S := 6.0


## Both ends of his beat, each well before he would give up on it.
func _check_patrol() -> void:
	for beat: Array in BEATS:
		var home: Vector3 = beat[1]
		await _place(Vector3(60, 0.3, 60), home)
		var took: Array[String] = []
		var all := true
		for end: Vector3 in [home + Bandit.PATROL, home]:
			var frames := 0
			while Vector2(_bandit.global_position.x - end.x, _bandit.global_position.z - end.z).length() > 0.7 and frames < 10 * 60:
				await physics_frame
				frames += 1
			took.append("%.1f s" % (frames / 60.0))
			all = all and frames < 10 * 60
		_check(all and _bandit.state == Bandit.State.IDLE, "he walks his beat round %s (%s, ended %s)" % [beat[0], took, _bandit.global_position.snappedf(0.1)])


## Badly hurt, he gets well away however the village stands behind him.
func _check_flee() -> void:
	for place: Array in CORNERED:
		await _place(place[1], place[2])
		var hp: float = _main.sim.vitals(_bandit.actor_id)[0]
		_main.sim.apply_hit(_bandit.actor_id, hp * 0.85, 0.0)
		_bandit._enter(Bandit.State.FLEE)
		var frames := 0
		var far := 0.0
		while far < AWAY and frames < AWAY_LIMIT_S * 60:
			await physics_frame
			frames += 1
			var off := _bandit.global_position - _player.global_position
			far = Vector2(off.x, off.z).length()
		_check(far >= AWAY, "hurt, with %s behind him, he gets away (%.1f m in %.1f s, ended %s)" % [place[0], far, frames / 60.0, _bandit.global_position.snappedf(0.1)])


func _check_mesh(main: Node3D) -> void:
	var region := main.get_node_or_null("Navigation") as NavigationRegion3D
	var bake: GDScript = load("res://scripts/nav_bake.gd") if ResourceLoader.exists("res://scripts/nav_bake.gd") else null
	_check(region != null and region.navigation_mesh != null and bake != null, "the village has a baked navigation mesh")
	if region == null or region.navigation_mesh == null or bake == null:
		return
	var saved := region.navigation_mesh
	var now: NavigationMesh = bake.bake(main)
	var same := now.get_polygon_count() == saved.get_polygon_count() and now.get_vertices().size() == saved.get_vertices().size()
	if same:
		var a := now.get_vertices()
		var b := saved.get_vertices()
		for i in a.size():
			same = same and a[i].distance_to(b[i]) < 0.01
	_check(same, "the saved mesh matches the village as it stands (if not, run dev/bake_navmesh.gd): %d polygons saved, %d now" % [saved.get_polygon_count(), now.get_polygon_count()])

	# Over the bridge, not down through the river bed.
	var from := Vector3(0, 0.5, 12)
	var to := Vector3(0, 0.5, 36)
	var path := NavigationServer3D.map_get_path(main.get_world_3d().navigation_map, from, to, true)
	var lowest := INF
	for i in path.size() - 1:
		for k in 21:
			lowest = minf(lowest, path[i].lerp(path[i + 1], k / 20.0).y)
	var arrives := not path.is_empty() and path[path.size() - 1].distance_to(to) < 0.6
	_check(arrives and lowest > 0.0, "the mesh carries across the bridge (%d turns, lowest %.2f m)" % [path.size(), lowest])
