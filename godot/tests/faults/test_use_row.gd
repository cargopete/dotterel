extends "res://tests/soak/lib.gd"
## Review F16: "Use" on a Pockets row could eat the Backpack's unit, and the other way round.

var _bad := []


func test() -> void:
	await clear_bandits()
	# Three logs fill the pockets, so the berries go in the pack; an hour later, fresher ones
	# go in the pockets.
	for id in [901, 902, 903]:
		sim.pick_up(id, "firewood")
	sim.pick_up(904, "berries")
	sim.wait(3600)
	sim.drop_item(false, "firewood", 1)
	sim.pick_up(905, "berries")
	if count(false, "berries") != 1 or count(true, "berries") != 1:
		done(false, "setup: berries in pockets %d, pack %d" % [count(false, "berries"), count(true, "berries")])
		return
	press(KEY_I)
	await frames(5)
	# Pockets hold the newer berry; the older one, in the pack, was eaten instead.
	await use(false, "berries")
	# And the pockets' ration was eaten from a Backpack row.
	await use(true, "ration")
	done(_bad.is_empty(), "Use takes from its own row %s" % [_bad])


func count(from_pack: bool, item: String) -> int:
	var n := 0
	for stack: Dictionary in sim.stacks(from_pack):
		if stack["name"] == item:
			n += stack["count"]
	return n


## Presses Use on `item` in the Pockets or the Backpack section of the open panel.
func use(from_pack: bool, item: String) -> void:
	var mine := count(from_pack, item)
	var other := count(not from_pack, item)
	var in_pack := false
	var pressed := false
	for row in main.inventory_panel._rows.get_children():
		if row is Label:
			# A section title carries its weight after the name.
			if row.text.begins_with("Pockets") or row.text.begins_with("Backpack"):
				in_pack = row.text.begins_with("Backpack")
		elif in_pack == from_pack and (row.get_child(0) as Label).text.begins_with(item.capitalize() + " x"):
			(row.get_child(1) as Button).pressed.emit()
			pressed = true
			break
	if not pressed:
		_bad.append("no %s row in the %s" % [item, "Backpack" if from_pack else "Pockets"])
	await frames(3)
	if count(from_pack, item) != mine - 1 or count(not from_pack, item) != other:
		_bad.append("%s row of %s: %d and %d, then %d and %d" % ["Backpack" if from_pack else "Pockets", item,
			mine, other, count(from_pack, item), count(not from_pack, item)])
