extends SceneTree
## What one player sees of the other: the mirrored talk, the arrow to a partner far off, and who
## is told what, also with a partner down, under the pause menu and around the rest question. Driven by two synthetic pads: 0 is P1's, 1 is P2's. Given `-- <dir>` under a
## real renderer it also saves stills there, at 1080p and 4K.
##   godot --headless --fixed-fps 60 -s res://tests/coop_view.gd

## A script error ends only its coroutine, so count the sections that got to the end.
const SECTIONS := 9
const OPEN := Vector3(0, 0.05, 6)
const SIZES: Array[Vector2i] = [Vector2i(1920, 1080), Vector2i(3840, 2160)]

var _failures := 0
var _finished := 0
var _frame := 0
var _main: Node3D
var _sim: SimWorld
var _p1: Player
var _p2: Player
var _stills := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_stills = args[0] if args.size() > 0 else ""
	_run.call_deferred()


## A script error must not leave the run hanging.
func _process(_delta: float) -> bool:
	_frame += 1
	if _frame > 8000:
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


func _button(device: int, index: JoyButton, down: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = index
	ev.pressed = down
	Input.parse_input_event(ev)
	await process_frame
	await process_frame


func _tap(device: int, index: JoyButton) -> void:
	await _button(device, index, true)
	await _button(device, index, false)


func _run() -> void:
	root.size = SIZES[0]
	_main = load("res://main.tscn").instantiate()
	_main.save_path = "user://coop-view-test.ron"
	root.add_child(_main)
	await _frames(60)
	_sim = _main.sim
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
	Input.joy_connection_changed.emit(0, true)
	Input.joy_connection_changed.emit(1, true)
	_p1 = _main.player
	_p1.global_position = OPEN
	await _frames(10)
	await _check_solo()
	await _tap(1, JOY_BUTTON_START)
	await _frames(60)
	_p2 = _main.coop.second
	_check(_p2 != null, "P2 joins")
	await _check_mirror()
	await _check_hidden()
	await _check_arrow()
	await _check_messages()
	await _check_pause()
	await _check_rest_ask()
	await _check_downed()
	await _check_leave()
	_check(_finished == SECTIONS, "all %d sections ran: %d" % [SECTIONS, _finished])
	print("%d failure(s)" % _failures)
	quit(1 if _failures > 0 else 0)


func _mirror(slot: int) -> DialogueMirror:
	return _main.coop.mirrors[slot]


func _hud(slot: int) -> Hud:
	return [_main.hud, _main.coop.hud][slot]


func _talk_panel(slot: int) -> DialoguePanel:
	return [_main.dialogue_panel, _main.coop.dialogue_panel][slot]


func _place(one: Vector3, two: Vector3) -> void:
	_p1.global_position = one
	_p2.global_position = two
	await _frames(20)


func _half(slot: int) -> Rect2:
	return _main.split_screen.view(slot).get_global_rect()


func _inside(slot: int, r: Rect2) -> bool:
	return _half(slot).grow(1.0).encloses(r)


func _still(name_: String) -> void:
	if _stills.is_empty():
		return
	await _frames(4)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_stills.path_join("%s-%dp.png" % [name_, root.size.y]))


func _check_solo() -> void:
	_main.talk_to(_main.villagers[0], _p1)
	await _frames(5)
	_check(_main.find_children("*", "DialogueMirror", true, false).is_empty() and _main.hud.mirror == null, "alone, there is no mirror")
	_check(not _main.hud.arrow.visible and _main.hud._foot.offset_bottom == -16.0, "nor an arrow, and the foot stays put")
	await _tap(0, JOY_BUTTON_B)
	_finished += 1


func _check_mirror() -> void:
	var reeve: Villager = _main.villagers[0]
	for slot in 2:
		var other := 1 - slot
		var who: Player = [_p1, _p2][slot]
		await _place(OPEN, OPEN + Vector3(3, 0, 0))
		_main.talk_to(reeve, who)
		await _frames(10)
		var panel := _talk_panel(slot)
		var mirror := _mirror(other)
		var title := "%s is talking" % _sim.player_name(who.actor_id)
		_check(panel.visible and mirror.visible and not _mirror(slot).visible, "P%d's talk shows on the other half alone" % (slot + 1))
		var said := mirror.text()
		_check(said.begins_with(title) and said.contains(panel.line_text()), "naming them, with the line: %s" % said.left(60))
		_check(panel.offered.size() > 0 and Array(panel.offered).all(func(r): return said.contains(r)), "and every reply")
		_check(mirror.find_children("*", "BaseButton", true, false).is_empty(), "none of which is a button")
		_check([_p1, _p2][other].controls_enabled, "the viewer keeps the controls")
		var node := panel.node
		for index: JoyButton in DialoguePanel.REPLY_BUTTONS:
			# Jump, attack and dodge stay the viewer's own; none answers.
			await _tap(other, index)
		_check(panel.visible and panel.node == node, "the viewer's reply buttons answer nothing")
		await _frames(60)
		for size in SIZES:
			for stacked in [false, true]:
				root.size = size
				_main.split_screen.stacked = stacked
				_hud(other).flash("Something to read above the mirrored talk.")
				await _frames(10)
				var how := "%dp%s" % [size.y, " stacked" if stacked else ""]
				_check(_inside(other, mirror.rect()) and _inside(slot, _panel_rect(panel)), "%s: both panels stay in their halves: %s in %s" % [how, mirror.rect(), _half(other)])
				var message: Rect2 = _hud(other)._message.get_global_transform() * Rect2(Vector2.ZERO, _hud(other)._message.size)
				_check(message.end.y <= mirror.rect().position.y + 1.0, "%s: the message sits above it" % how)
				if not stacked:
					await _still("mirror-on-p%d" % (other + 1))
		root.size = SIZES[0]
		_main.split_screen.stacked = false
		# The mirror follows the talk as it moves on, and goes with it.
		var first := panel.node
		await _tap(slot, DialoguePanel.REPLY_BUTTONS[0])
		await _frames(5)
		if panel.visible:
			_check(panel.node != first and mirror.text().contains(panel.line_text()), "it follows a reply")
			await _tap(slot, JOY_BUTTON_B)
		await _frames(5)
		_check(not panel.visible and not mirror.visible, "and goes when the talk ends")
	_finished += 1


func _panel_rect(panel: DialoguePanel) -> Rect2:
	var box := panel.find_children("*", "PanelContainer", true, false)[0] as Control
	return box.get_global_transform() * Rect2(Vector2.ZERO, box.size)


## The viewer's own panels and fights keep the mirror away.
func _check_hidden() -> void:
	await _place(OPEN, OPEN + Vector3(3, 0, 0))
	var reeve: Villager = _main.villagers[0]
	_main.talk_to(reeve, _p1)
	await _frames(5)
	for open: JoyButton in [JOY_BUTTON_DPAD_UP]:
		await _tap(1, open)
		await _frames(3)
		_check(_main.coop.inventory_panel.visible and not _mirror(1).visible, "not over the viewer's backpack")
		await _tap(1, JOY_BUTTON_B)
		await _frames(3)
		_check(_mirror(1).visible, "back once it is shut")
	_main.coop.journal_panel.open()
	await _frames(3)
	_check(not _mirror(1).visible, "not over their journal")
	_main.coop.journal_panel.close()
	_main.open_rest(_p2)
	await _frames(3)
	_check(_main.coop.rest_menu.visible and not _mirror(1).visible, "not over their rest menu")
	_main.coop.rest_menu.close()
	# Two talks at once: each has their own, and neither a mirror.
	_main.talk_to(_main.villagers[1], _p2)
	await _frames(5)
	_check(_talk_panel(0).visible and _talk_panel(1).visible and not _mirror(0).visible and not _mirror(1).visible, "two talks at once show no mirror")
	_main.close_talk(_p2)
	await _frames(5)
	_check(_mirror(1).visible, "the one who finishes first sees the other's")
	# A bandit who has noticed the viewer.
	await _place(OPEN, OPEN + Vector3(30, 0, 0))
	var bandit: Bandit = _main.bandits[0]
	var home := bandit.global_position
	bandit.global_position = _p2.global_position + Vector3(5, 0, 0)
	bandit.state = Bandit.State.CHASE
	await _frames(5)
	_check(_hud(1).in_fight() and not _mirror(1).visible and _talk_panel(0).visible, "none in the viewer's fight, and the talk goes on")
	bandit.state = Bandit.State.IDLE
	bandit.global_position = home
	await _frames(5)
	_check(_mirror(1).visible, "back when the fight is over")
	_main.close_talk(_p1)
	await _frames(3)
	_finished += 1


func _check_arrow() -> void:
	await _place(OPEN, OPEN + Vector3(3, 0, 0))
	var at1: Vector3 = _p1.global_position
	for far: float in [59.0, 62.0]:
		_p2.global_position = at1 + Vector3(0, 0, -far)
		await process_frame
		await process_frame
		var shown: bool = far > PartnerArrow.FAR
		_check(_hud(0).arrow.visible == shown and _hud(1).arrow.visible == shown, "%d m: arrows %s" % [far, "on" if shown else "off"])
	# Held still, so that a long drop or a wall does not move them.
	_p2.process_mode = Node.PROCESS_MODE_DISABLED
	var camera: Camera3D = _p1.camera()
	var ahead := -camera.global_basis.z
	ahead = Vector3(ahead.x, 0, ahead.z).normalized()
	var right := ahead.cross(Vector3.UP)
	for way: Array in [["ahead", ahead, Vector2.UP], ["behind", -ahead, Vector2.DOWN], ["right", right, Vector2.RIGHT], ["left", -right, Vector2.LEFT]]:
		_p2.global_position = _p1.global_position + (way[1] as Vector3) * 70.0
		await process_frame
		await process_frame
		var arrow := _hud(0).arrow
		_check(arrow.visible and arrow.toward().dot(way[2]) > 0.95, "a partner %s points %s: %s" % [way[0], way[0], arrow.toward()])
		_check(arrow.text() == "%s 70 m" % _sim.player_name(_p2.actor_id), "with their name and how far: %s" % arrow.text())
		for size in SIZES:
			for stacked in [false, true]:
				root.size = size
				_main.split_screen.stacked = stacked
				await _frames(4)
				_p2.global_position = _p1.global_position + (way[1] as Vector3) * 70.0
				await process_frame
				await process_frame
				var how := "%s, %dp%s" % [way[0], size.y, " stacked" if stacked else ""]
				for slot in 2:
					var r := _hud(slot).arrow.rect()
					var words: Array[Control] = [_hud(slot)._vitals, _hud(slot)._sky]
					_check(_inside(slot, r) and not words.any(func(c: Control): return (c.get_global_transform() * Rect2(Vector2.ZERO, c.size)).intersects(r)), "%s: P%d's arrow is in their half, off the top words: %s" % [how, slot + 1, r])
				if way[0] == "right" and not stacked:
					await _still("arrow")
		root.size = SIZES[0]
		_main.split_screen.stacked = false
		await _frames(4)
	await _tap(0, JOY_BUTTON_DPAD_UP)
	await _frames(3)
	_check(not _hud(0).arrow.visible and _hud(1).arrow.visible, "an open panel puts its owner's arrow away")
	await _tap(0, JOY_BUTTON_B)
	_p2.process_mode = Node.PROCESS_MODE_INHERIT
	await _place(OPEN, OPEN + Vector3(3, 0, 0))
	_check(not _hud(0).arrow.visible and not _hud(1).arrow.visible, "close again, no arrows")
	_finished += 1


func _clear_messages() -> void:
	for slot in 2:
		_hud(slot)._message_t = 0.0
	await _frames(3)


func _said() -> Array:
	return [_main.hud.message_text(), _main.coop.message_text()]


func _check_messages() -> void:
	await _place(OPEN, OPEN + Vector3(3, 0, 0))
	for slot in 2:
		await _clear_messages()
		_main.drink([_p1, _p2][slot])
		await _frames(3)
		_check(_said()[slot] != "" and _said()[1 - slot] == "", "P%d's own drink is told to them alone: %s" % [slot + 1, _said()])
	await _clear_messages()
	_main.save_game()
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F5
	key.keycode = KEY_F5
	key.pressed = true
	Input.parse_input_event(key)
	await _frames(3)
	_check(_said() == ["Saved.", "Saved."], "a save holds both, so both are told: %s" % [_said()])
	await _clear_messages()
	key = key.duplicate()
	key.physical_keycode = KEY_F9
	key.keycode = KEY_F9
	Input.parse_input_event(key)
	await _frames(20)
	_check(_said()[0].begins_with("Loaded.") and _said()[1] == "Loaded.", "so is a load: %s" % [_said()])
	for roamer: Bandit in _main.bandits:
		roamer.process_mode = Node.PROCESS_MODE_DISABLED
	var bandit: Bandit = _main.bandits[0]
	for near: Array in [[0], [1], [0, 1]]:
		var spot := bandit.global_position
		await _place(spot + Vector3(3 if 0 in near else 40, 0.5, 0), spot + Vector3(-3 if 1 in near else -40, 0.5, 0))
		await _clear_messages()
		bandit.died.emit()
		await _frames(3)
		for slot in 2:
			_check(_said()[slot].begins_with("The bandit is down") == (slot in near), "bandit down beside %s: P%d %s" % [near, slot + 1, "told" if slot in near else "not told"])
	_finished += 1


func _hud_paused_still(name_: String) -> void:
	for stacked in [false, true]:
		_main.split_screen.stacked = stacked
		await _frames(4)
		await _still(name_ + ("-stacked" if stacked else ""))
	_main.split_screen.stacked = false


## The pause menu goes over the mirror, and a talk that ends under it takes its mirror along.
func _check_pause() -> void:
	await _place(OPEN, OPEN + Vector3(3, 0, 0))
	_main.talk_to(_main.villagers[0], _p1)
	await _frames(5)
	var node := _talk_panel(0).node
	var said := _mirror(1).text()
	await _tap(1, JOY_BUTTON_START)
	await _frames(5)
	_check(paused and _main.pause_menu.visible, "the viewer can pause over the mirror")
	_check(_main.pause_menu.layer > _mirror(1).layer and _main.pause_menu.layer > _mirror(0).layer, "the menu is drawn over it")
	_check(_mirror(1).visible and _mirror(1).text() == said and _talk_panel(0).visible, "the talk and its mirror stay as they were beneath")
	await _hud_paused_still("mirror-paused")
	await _tap(1, JOY_BUTTON_B)
	await _frames(5)
	_check(not paused and _talk_panel(0).node == node and _mirror(1).text() == said, "resuming answers nothing, and the mirror is still there")
	_main.close_talk(_p1)
	await _frames(3)
	# P2 is talking when their pad goes: the talk is shut with the world stopped.
	_main.talk_to(_main.villagers[0], _p2)
	await _frames(5)
	_check(_mirror(0).visible, "P1 is watching P2 talk")
	Input.joy_connection_changed.emit(1, false)
	await _frames(10)
	_check(paused and not _talk_panel(1).visible, "P2's pad going stops the world and shuts their talk")
	_check(not _mirror(0).visible, "and P1 is not left looking at it")
	Input.joy_connection_changed.emit(1, true)
	await _frames(10)
	if paused:
		await _tap(0, JOY_BUTTON_B)
		await _frames(5)
	_check(not paused and not _mirror(0).visible and _p2.controls_enabled, "the pad back, nothing is left over")
	_finished += 1


## A talk and the rest question never share the screen.
func _check_rest_ask() -> void:
	await _place(OPEN, OPEN + Vector3(3, 0, 0))
	_main.talk_to(_main.villagers[0], _p1)
	await _frames(5)
	_main.open_rest(_p2)
	await _frames(3)
	var hour: float = _sim.hour_of_day()
	_main._on_rested(1, 0, 0, _p2)
	_main.coop.rest_menu.close()
	await _frames(5)
	_check(not _main.rest_ask.visible and not _main.coop.rest_ask.visible and absf(_sim.hour_of_day() - hour) < 0.1, "no question reaches someone who is talking")
	_check(_mirror(1).visible and _talk_panel(0).visible, "and the asker sees the talk again")
	_main.close_talk(_p1)
	await _frames(3)
	_p2.process_mode = Node.PROCESS_MODE_DISABLED
	await _place(OPEN, OPEN + Vector3(0, 0, -70))
	_check(_hud(0).arrow.visible and _hud(1).arrow.visible, "set up: arrows, far apart")
	_main.open_rest(_p1)
	_main._on_rested(1, 0, 0, _p1)
	_main.rest_menu.close()
	_main._take_controls(_p1)
	await _frames(5)
	_check(_main.rest_ask.visible and _main.coop.rest_ask.visible, "the question is on both halves")
	_check(not _mirror(0).visible and not _mirror(1).visible, "with no mirror")
	_check(not _hud(0).arrow.visible and not _hud(1).arrow.visible, "and no arrow over it")
	await _tap(1, JOY_BUTTON_B)
	await _frames(5)
	_check(not _main.coop.rest_ask.visible and _hud(0).arrow.visible and _hud(1).arrow.visible, "declined, the arrows are back")
	_p2.process_mode = Node.PROCESS_MODE_INHERIT
	await _place(OPEN, OPEN + Vector3(3, 0, 0))
	_finished += 1


## The down timer's words on screen.
func _down_words(slot: int) -> Rect2:
	var label: Label = _hud(slot)._down
	var size := label.get_theme_font("font").get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_CENTER, -1, label.get_theme_font_size("font_size"))
	var box := label.get_global_transform()
	return box * Rect2((label.size - size) * 0.5, size)


func _get_up(fallen: int) -> void:
	var them: Player = [_p1, _p2][fallen]
	var me: Player = [_p1, _p2][1 - fallen]
	them.process_mode = Node.PROCESS_MODE_INHERIT
	me.global_position = them.global_position + Vector3(1.4, 0.05, 0)
	await _frames(20)
	await _button(1 - fallen, JOY_BUTTON_Y, true)
	await _frames(200)
	await _button(1 - fallen, JOY_BUTTON_Y, false)
	await _frames(5)
	_check(_sim.is_alive(them.actor_id) and them.controls_enabled, "P%d is got up" % (fallen + 1))


## One down: they see no mirror, the other still has an arrow to them, and can rest.
func _check_downed() -> void:
	for fallen in [1, 0]:
		var up: int = 1 - fallen
		var them: Player = [_p1, _p2][fallen]
		var me: Player = [_p1, _p2][up]
		var name_ := "P%d" % (fallen + 1)
		await _place(OPEN, OPEN + Vector3(3, 0, 0))
		_main.talk_to(_main.villagers[0], me)
		await _frames(5)
		_check(_mirror(fallen).visible, "%s is watching the talk" % name_)
		_sim.apply_hit(them.actor_id, 10000.0, 0.0)
		await _frames(10)
		_check(_sim.is_downed(them.actor_id), "%s goes down" % name_)
		_check(not _mirror(fallen).visible and _talk_panel(up).visible, "and sees no mirror, while the talk goes on")
		_main.close_talk(me)
		await _frames(3)
		_main.talk_to(_main.villagers[0], me)
		await _frames(5)
		_check(not _mirror(fallen).visible and _talk_panel(up).visible, "nor of a talk begun after")
		_main.close_talk(me)
		# Far apart: held still, so that the ground out there does not move them.
		them.process_mode = Node.PROCESS_MODE_DISABLED
		var ahead := -me.camera().global_basis.z
		ahead = Vector3(ahead.x, 0, ahead.z).normalized()
		me.process_mode = Node.PROCESS_MODE_DISABLED
		me.global_position = them.global_position + Vector3(0, 0, 70)
		await _frames(10)
		var arrow := _hud(up).arrow
		_check(arrow.visible and arrow.text() == "%s 70 m" % _sim.player_name(them.actor_id), "the one standing has an arrow to them: %s" % arrow.text())
		var right: Vector3 = me.camera().global_basis.x
		var want := Vector2(-Vector2(right.x, right.z).normalized().y, ahead.z).normalized()
		_check(arrow.toward().dot(want) > 0.9, "pointing their way: %s for %s" % [arrow.toward(), want])
		for size in SIZES:
			for stacked in [false, true]:
				root.size = size
				_main.split_screen.stacked = stacked
				await _frames(6)
				var how := "%dp%s" % [size.y, " stacked" if stacked else ""]
				_check(_inside(up, arrow.rect()) and _hud(up).down_text() != "" and not arrow.rect().intersects(_down_words(up)), "%s: the arrow is clear of the down timer: %s and %s" % [how, arrow.rect(), _down_words(up)])
				if not stacked:
					await _still("arrow-to-downed-p%d" % (fallen + 1))
		root.size = SIZES[0]
		_main.split_screen.stacked = false
		await _frames(4)
		# A rest with a partner down asks nobody and does nothing for them.
		var hour: float = _sim.hour_of_day()
		var tired: float = _sim.needs_for(me.actor_id)[2]
		var left: float = _sim.bleed_left(them.actor_id)
		_main._on_rested(1, 0, 0, me)
		await _frames(5)
		var passed := fposmod(_sim.hour_of_day() - hour, 24.0)
		_check(not _main.rest_ask.visible and not _main.coop.rest_ask.visible and passed > 0.9 and passed < 1.3, "a rest runs once, unasked: %.2f h" % passed)
		_check(_sim.needs_for(me.actor_id)[2] > tired, "it rests the one standing: %.0f then %.0f" % [tired, _sim.needs_for(me.actor_id)[2]])
		_check(_sim.is_downed(them.actor_id) and _sim.vitals(them.actor_id)[0] == 0.0, "the fallen gets no recovery")
		_check(left - _sim.bleed_left(them.actor_id) < 1.0, "and loses no time to it: %.1f then %.1f" % [left, _sim.bleed_left(them.actor_id)])
		# The night may have brought someone.
		for b: Bandit in _main.bandits.duplicate():
			if b.get_meta("ambush", false):
				_sim.despawn(b.actor_id)
				b.queue_free()
			else:
				b.process_mode = Node.PROCESS_MODE_DISABLED
		me.process_mode = Node.PROCESS_MODE_INHERIT
		await _get_up(fallen)
	_finished += 1


func _check_leave() -> void:
	await _place(OPEN, OPEN + Vector3(3, 0, 0))
	_main.talk_to(_main.villagers[0], _p2)
	await _frames(5)
	_check(_mirror(0).visible, "P1 is watching P2 talk")
	_main.coop.leave()
	await _frames(60)
	_check(_main.find_children("*", "DialogueMirror", true, false).is_empty() and _main.hud.mirror == null, "P2 leaving takes the mirrors with them")
	_check(_main.hud.menus.all(func(m): return is_instance_valid(m)) and not _main.hud.arrow.visible, "and leaves nothing behind")
	_finished += 1
