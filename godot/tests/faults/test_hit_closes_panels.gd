extends "res://tests/soak/lib.gd"
## Review F5: the inventory, cook and rest panels stayed open while the player was hit.


func test() -> void:
	await clear_bandits()
	press(KEY_C)
	await frames(5)
	var left := []
	for panel: Array in [
		["inventory", func(): press(KEY_I), func(): return main.inventory_panel.visible],
		["cook", func(): press(KEY_E), func(): return main.cook_menu.visible],
		["rest", func(): press(KEY_R), func(): return main.rest_menu.visible],
	]:
		player.recover()
		panel[1].call()
		await frames(5)
		if not panel[2].call():
			left.append("%s did not open" % panel[0])
			continue
		player.receive_hit(1.0, 1.0)
		await frames(5)
		if panel[2].call():
			left.append("%s stayed open" % panel[0])
			panel_close()
		elif not player.controls_enabled:
			left.append("%s shut but the controls stayed off" % panel[0])
		await frames(120)
	done(left.is_empty(), "a hit closes the panels %s" % [left])


func panel_close() -> void:
	main.inventory_panel.close()
	main.cook_menu.close()
	main.rest_menu.close()
