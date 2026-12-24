extends SceneTree
## A second player's state through the bridge: their own kit and body, one shared world.
##   godot --headless -s res://tests/coop_state.gd

var _failures := 0
var _frames_run := 0


func _initialize() -> void:
	_run.call_deferred()


## A script error stops _run without quitting, so give up after a while.
func _process(_delta: float) -> bool:
	_frames_run += 1
	if _frames_run > 600:
		printerr("FAIL  timed out")
		quit(1)
	return false


func _check(ok: bool, what: String) -> void:
	if ok:
		print("ok    ", what)
	else:
		_failures += 1
		printerr("FAIL  ", what)


func _run() -> void:
	var sim := SimWorld.new()
	var p1: int = sim.spawn("player")
	var p2: int = sim.add_player("Player 2")
	_check(sim.players() == PackedInt64Array([p1, p2]), "P1 first, then P2")
	sim.set_position(p2, Vector3(40, 1, 0))

	var kit: PackedFloat32Array = sim.carry()
	_check(sim.carry_for(p1) == kit and sim.carry_for(p2) == kit, "both start with the same kit")
	_check(sim.drop_item_for(p2, false, "ration", 1), "P2 drops a ration")
	_check(sim.carry() == kit and sim.carry_for(p2)[0] < kit[0], "only P2 is lighter")
	_check(sim.stacks_for(p2, false) != sim.stacks(false), "their pouches differ")
	var bag: int = sim.bag_ids()[0]
	sim.set_position(p1, Vector3(40, 1, 0))
	_check(sim.loot_for(p1, bag).size() == 1 and sim.bag_ids().is_empty(), "P1 picks it up")
	sim.set_position(p1, Vector3.ZERO)

	_check(sim.drop_pack_for(p2), "P2 drops their pack")
	_check(sim.dropped_pack_for(p2).size() == 1 and sim.dropped_pack().is_empty(), "P1 keeps theirs")
	_check(not sim.pick_up_pack(), "P1 cannot pick it up from afar")
	_check(sim.pick_up_pack_for(p2), "P2 takes it back")

	_check(sim.lay_bedroll_for(p2), "P2 lays a bedroll")
	_check(sim.shelter_for(p2) == "bedroll" and sim.bedroll().is_empty(), "and it is theirs")
	_check(sim.build_fire_for(p2) and sim.near_fire_for(p2) and not sim.near_fire(), "a fire by P2")
	_check(sim.temperature_for(p2)[1] > sim.temperature()[1], "P2 is the warmer")
	_check(sim.recipes_for(p2).size() == sim.recipes().size(), "recipes for P2")
	_check(sim.cook_for(p2, "cooked meat") != "", "P2 has no meat to cook")

	var food: float = sim.needs()[0]
	_check(sim.eat_for(p2, "water") != "", "P2 drinks")
	_check(sim.needs_for(p2)[1] >= sim.needs()[1] and sim.needs()[0] == food, "P1 is unaffected")
	_check(sim.warmth_for(p2) == 1.0 and sim.modifiers_for(p2).size() == 3, "P2 has a body")
	_check(sim.thermal_for(p2) != "", "and a condition")

	var mine: PackedFloat32Array = sim.carry()
	_check(sim.defeat_for(p2), "P2 is defeated")
	_check(sim.dropped_pack().is_empty() and sim.carry() == mine, "P1 is not robbed")

	_check(sim.needs_for(999).is_empty() and not sim.drop_pack_for(999), "nor any action")
	_check(sim.needs_for(p1) == sim.needs(), "the old names mean P1")

	sim.free()
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)
