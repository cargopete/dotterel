extends SceneTree
## No item is lost or doubled by handing things over and then leaving, rejoining, saving, loading
## or starting the game again. After every step each player holds exactly what they should, counted
## over pocket and pack. Synthetic pads: 0 is P1's, 1 is P2's.
##   godot --headless --fixed-fps 60 -s res://tests/coop_items.gd

## A script error ends only its coroutine, so count the sections that got to the end.
const SECTIONS := 5
const SAVE := "user://coop-items-test.ron"
const OPEN := Vector3(0, 0.05, 6)
const BESIDE := Vector3(2, 0.05, 6)

var _failures := 0
var _finished := 0
var _frame := 0
var _main: Node3D
var _sim: SimWorld
var _one := 0
var _two := 0


func _initialize() -> void:
	_run.call_deferred()


## A script error must not leave the run hanging.
func _process(_delta: float) -> bool:
	_frame += 1
	if _frame > 6000:
		printerr("FAIL  timed out")
		quit(1)
	return false


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
	await process_frame
	await process_frame


func _tap(device: int, index: JoyButton) -> void:
	for down: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = device
		ev.button_index = index
		ev.pressed = down
		Input.parse_input_event(ev)
		await process_frame
		await process_frame


func _start() -> void:
	_main = load("res://main.tscn").instantiate()
	_main.save_path = SAVE
	root.add_child(_main)
	await _frames(60)
	_sim = _main.sim
	_quiet()
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)


## A load spawns the bandits afresh, so this follows each one.
func _quiet() -> void:
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED


func _join() -> void:
	_main.player.global_position = OPEN
	await _frames(5)
	await _tap(1, JOY_BUTTON_START)
	await _frames(60)
	_check(_main.coop.second != null, "P2 is in")
	_one = _main.player.actor_id
	_two = _main.coop.second.actor_id
	await _together()


func _leave() -> void:
	_main.coop.leave()
	await _frames(30)
	_check(_main.coop.second == null, "P2 is out")


func _together() -> void:
	_main.player.global_position = OPEN
	if _main.coop.second:
		_main.coop.second.global_position = BESIDE
	await _frames(10)


func _save() -> void:
	_check(_main.save_game(), "saved")


func _load() -> void:
	_check(_main.load_game(), "loaded")
	_quiet()
	await _frames(30)
	await _together()


## What one character holds, pocket and pack together, by item name.
func _holds(actor: int) -> Dictionary:
	var out := {}
	for from_pack: bool in [false, true]:
		for stack: Dictionary in _sim.stacks_for(actor, from_pack):
			out[stack["name"]] = out.get(stack["name"], 0) + stack["count"]
	return out


func _both() -> Array:
	return [_holds(_one), _holds(_two)]


func _same(want: Array, when: String) -> void:
	var got := _both()
	_check(got == want, "%s, each holds what they should" % when if got == want else "%s: %s, not %s" % [when, got, want])


func _total(of: Array) -> Dictionary:
	var out := {}
	for held: Dictionary in of:
		for item: String in held:
			out[item] = out.get(item, 0) + held[item]
	return out


## Hands a stack of `from`'s over, as the backpack's button does, and checks that it only changed
## hands. `from_pack` asks for one out of the worn pack; else the pocket goes first.
func _give(from: int, from_pack := false) -> void:
	var who: Player = _main.player if from == _one else _main.coop.second
	var panel: InventoryPanel = _main.inventory_panel if from == _one else _main.coop.inventory_panel
	var to := _two if from == _one else _one
	var before := _both()
	var theirs := _holds(to)
	if _sim.stacks_for(from, from_pack).is_empty():
		from_pack = not from_pack
	var stack: Dictionary = _sim.stacks_for(from, from_pack)[0]
	_main._on_give(from_pack, stack["name"], stack["count"], who, panel)
	_check(_holds(to) != theirs and _total(_both()) == _total(before), "%s x%d changes hands from the %s" % [stack["name"], stack["count"], "pack" if from_pack else "pocket"])


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	await _start()
	await _join()
	var kit := _total(_both())
	await _check_rejoin(kit)
	await _check_save_load(kit)
	await _check_load_while_out(kit)
	await _check_restart(kit)
	await _check_stale_button(kit)
	_check(_finished == SECTIONS, "all %d sections ran: %d" % [SECTIONS, _finished])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _check_rejoin(kit: Dictionary) -> void:
	await _give(_one)
	await _give(_one, true)
	var held := _both()
	for i in 2:
		await _leave()
		_same(held, "with P2 gone")
		await _join()
		_same(held, "back again")
	_check(_total(_both()) == kit, "nothing made or lost by leaving")
	_finished += 1


func _check_save_load(kit: Dictionary) -> void:
	var saved := _both()
	_save()
	await _give(_one)
	await _give(_two, true)
	await _give(_two)
	await _load()
	_same(saved, "a load with P2 in puts both back")
	await _load()
	_same(saved, "and a second load changes nothing")
	await _give(_two)
	var held := _both()
	_save()
	await _load()
	_same(held, "a gift that was saved stays with its new owner")
	_check(_total(_both()) == kit, "nothing made or lost by loading")
	_finished += 1


func _check_load_while_out(kit: Dictionary) -> void:
	await _give(_one, true)
	var held := _both()
	await _leave()
	_save()
	await _load()
	_same(held, "saved and loaded without P2")
	_save()
	await _load()
	_same(held, "twice over")
	await _join()
	_same(held, "then P2 rejoins")
	# A save made with P2 in, loaded after they have left.
	_save()
	await _give(_two)
	await _leave()
	await _load()
	_same(held, "a save with P2 in, loaded after they left")
	await _join()
	_same(held, "and joined again")
	_check(_total(_both()) == kit, "nothing made or lost")
	_finished += 1


func _check_restart(kit: Dictionary) -> void:
	await _give(_two, true)
	var held := _both()
	_save()
	_main.queue_free()
	await _frames(10)
	await _start()
	_check(_main.load_game(), "a fresh game loads the save")
	_quiet()
	_same(held, "before P2 joins")
	await _join()
	_same(held, "and after")
	_check(_total(_both()) == kit, "nothing made or lost by starting again")
	_finished += 1


## P1's backpack still shows Give after the partner goes, until something rebuilds it.
func _check_stale_button(kit: Dictionary) -> void:
	await _tap(0, JOY_BUTTON_DPAD_UP)
	var gives: Array = _main.inventory_panel.find_children("*", "Button", true, false).filter(func(b: Button): return b.text == "Give")
	_check(not gives.is_empty(), "P1's backpack offers Give")
	var held := _both()
	await _leave()
	if not gives.is_empty() and is_instance_valid(gives[0]):
		(gives[0] as Button).pressed.emit()
		await _frames(5)
	_same(held, "Give pressed after P2 left")
	await _join()
	_same(held, "and after they return")
	_check(_total(_both()) == kit, "nothing made or lost")
	_finished += 1
