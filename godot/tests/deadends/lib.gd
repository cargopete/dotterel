extends SceneTree
## Quest dead ends found by the Stage 3 soak. tools/check.sh runs every test_*.gd here, or run one:
## godot --headless --audio-driver Dummy --fixed-fps 60 -s res://tests/deadends/<name>.gd
## A test exits 1 while its bug is present.

const SAVE := "user://deadends_test.ron"

var main: Node3D
var player: Player
var sim: SimWorld
var terrain: Terrain
const QUEST := "cold_hearth"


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
	main.save_path = SAVE
	await clear_bandits()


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


func press(key: Key) -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = down
		Input.parse_input_event(ev)


func stand(at: Vector3) -> void:
	await put(main._on_ground(at), 20)


## Through the reeve's own dialogue.
func accept_quest() -> void:
	var reeve: Villager = main.villagers[0]
	await stand(reeve.global_position + Vector3(0, 0, 1.3))
	press(KEY_E)
	await frames(5)
	press(KEY_1)
	await frames(5)
	main.dialogue_panel.close()
	await frames(5)


func wood_carried() -> int:
	var n := 0
	var re := RegEx.create_from_string("Firewood: (\\d+)")
	for m in re.search_all(sim.save_string()):
		n += int(m.get_string(1))
	return n


func wood_lying() -> int:
	var n := 0
	for i in main.pickups.size():
		if main.pickups[i].get_meta("item") == "firewood" and not sim.is_taken(i):
			n += 1
	return n


## Walks up to and takes `count` logs, with E's own code.
func take_wood(count: int) -> void:
	for i in main.pickups.size():
		if count <= 0:
			return
		var p: Node3D = main.pickups[i]
		if p.get_meta("item") != "firewood" or sim.is_taken(i):
			continue
		await put(p.global_position + Vector3(0, 0.3, 0), 10)
		sim.set_position(player.actor_id, player.global_position)
		main.interact()
		count -= 1


func light_fire() -> void:
	press(KEY_C)
	await frames(5)


## Killed where he stands; main wakes him a second and a half later.
func lose() -> void:
	sim.apply_hit(player.actor_id, 1000.0, 0.0)
	await frames(150)


func done(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	quit(0 if ok else 1)
