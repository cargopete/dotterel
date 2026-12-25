extends SceneTree
## Shared by the soak probes and failing tests. Run one with:
## godot --headless --audio-driver Dummy --fixed-fps 60 -s res://tests/soak/<name>.gd
## A test exits 1 while its bug is present.

const SAVE := "user://soak_test.ron"

var main: Node3D
var player: Player
var sim: SimWorld
var terrain: Terrain


func _initialize() -> void:
	node_added.connect(func(n):
		if n is Bandit:
			n.rng.seed = 1)
	_start.call_deferred()


func _start() -> void:
	seed(1)
	await launch()
	await test()


func test() -> void:
	pass


func launch() -> void:
	if main:
		main.queue_free()
		await frames(2)
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	player = main.player
	sim = main.sim
	terrain = main.terrain
	await frames(30)


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func clear_bandits() -> void:
	for id in sim.actors_of_kind("bandit"):
		sim.apply_hit(id, 1000.0, 0.0)
	for b in main.bandits:
		b.queue_free()
	main.bandits.clear()
	await frames(2)


func put(at: Vector3, settle := 60) -> void:
	player.recover()
	player.global_position = at
	await frames(settle)


## Whether walking, with two jumps, gets the player 1.5 m from here on any of 16 headings.
func can_walk_away() -> bool:
	var from := player.global_position
	for i in 16:
		player.recover()
		player.global_position = from
		player._yaw.rotation.y = i * TAU / 16.0
		Input.action_press("move_forward")
		var away := false
		for f in 100:
			if f == 30 or f == 70:
				press(KEY_SPACE)
			await physics_frame
			if Vector2(player.global_position.x - from.x, player.global_position.z - from.z).length() > 1.5:
				away = true
				break
		Input.action_release("move_forward")
		if away:
			return true
	return false


func press(key: Key) -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = down
		Input.parse_input_event(ev)


func off_map(p: Vector3) -> bool:
	var edge := (Terrain.SIZE - 1) * 0.5
	return absf(p.x) > edge or absf(p.z) > edge or p.y < terrain.height_at(p.x, p.z) - 2.0


func done(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	quit(0 if ok else 1)
