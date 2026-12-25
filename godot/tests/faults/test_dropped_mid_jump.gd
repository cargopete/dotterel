extends "res://tests/soak/lib.gd"
## Soak `bag-in-mid-air` and review F15: what was set down during a jump hung up there.

var _ground := 0.0
var _high := 0.0


func test() -> void:
	await clear_bandits()
	await jump()
	# The fire first: its wood is in the pack. The pack last, for the same reason.
	press(KEY_C)
	await frames(1)
	await panel_drop()
	press(KEY_G)
	await frames(90)
	var at := {"fire": height(sim.fires()), "pack": height(sim.dropped_pack())}
	at["bag"] = sim.bag_position(sim.bag_ids()[-1]).y - _ground if sim.bag_ids().size() > 0 else INF
	press(KEY_E)
	await frames(10)
	# The bedroll is in the pack, so it must be on again.
	await jump()
	main.inventory_panel.bedroll_requested.emit()
	await frames(5)
	at["bedroll"] = height(sim.bedroll())
	var worst := 0.0
	for what: String in at:
		worst = maxf(worst, absf(at[what]))
	done(worst < 0.3 and _high > 1.0, "set down %.2f m up in a jump, left above the ground by %s" % [_high, at])


func jump() -> void:
	await put(Vector3(4, Terrain.height_fn(4, 8) + 0.2, 8), 90)
	_ground = player.global_position.y
	press(KEY_SPACE)
	await frames(18)
	_high = player.global_position.y - _ground


## The inventory panel's Drop button on the first Pockets row.
func panel_drop() -> void:
	press(KEY_I)
	await frames(2)
	for row in main.inventory_panel._rows.get_children():
		if row is HBoxContainer:
			(row.get_child(row.get_child_count() - 1) as Button).pressed.emit()
			break
	press(KEY_I)
	await frames(2)


func height(places: PackedVector3Array) -> float:
	return places[-1].y - _ground if places.size() > 0 else INF
