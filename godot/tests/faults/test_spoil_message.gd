extends "res://tests/soak/lib.gd"
## Review F7: "Some of your food has spoiled" replaced the result of the rest that spoiled it.


func test() -> void:
	await clear_bandits()
	sim.pick_up(900, "raw meat")
	sim.wait(2 * 3600)
	sim.pick_up(901, "raw meat")
	await frames(5)
	# Raw meat keeps a day; the last hour of the first one goes by on watch.
	sim.wait(22 * 3600 - 1800)
	await frames(400)
	main._on_rested(0, 1, 0)
	await frames(10)
	var text: String = main.hud._message.text
	var first := sim.spoiled()
	# The second turns while that is still on screen.
	sim.wait(2 * 3600)
	await frames(10)
	var again: String = main.hud._message.text
	done(first == 1 and sim.spoiled() == 2 and text.contains("You rest 1 hours.") and text.contains("spoiled") and again == text,
		"after the rest the message reads: %s; when more spoils: %s" % [text.replace("\n", " / "), again.replace("\n", " / ")])
