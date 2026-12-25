class_name Hud
extends CanvasLayer

const HELP := """WASD move   Shift sprint   Space jump   Q or Alt dodge
LMB or F swing   RMB or K guard; raise it when he lights up to parry
E talk, pick up, loot, cook   I or Tab inventory   J journal   G pack down or up
1 eat   2 drink   C fire   R rest   E at a bed or bedroll to sleep
P or F5 save   L or F9 load   H or F1 hide this
M mute   V camera   Esc release mouse   X quit"""
const TARGET_RANGE := 16.0
const EFFECT_COLOURS := {
	"Warmed": Color(0.75, 0.36, 0.1),
	"Invigorated": Color(0.2, 0.5, 0.25),
	"Sick": Color(0.45, 0.45, 0.1),
}

var sim: SimWorld
var player: Player
var router: InputRouter
## Whose lost controller is named here: -1 for anyone's, 0 once P2 has a half that says its own.
var notice_slot := -1
## Returns the live Array[Bandit].
var bandits: Callable
## Returns what E would do now, or "".
var prompt: Callable

var _prompt: Label
var _health: Bar
var _stamina: Bar
var _guard: Bar
var _label: Label
var _clock: Label
var _warmth: Bar
var _warmth_label: Label
var _fatigue: Bar
var _fatigue_label: Label
var _tracker: Label
var _help: Label
var _notice: Label
var _message: Label
var _message_t := 0.0
var _hushed := false
var _target_box: VBoxContainer
var _target_health: Bar
var _target_stability: Bar
var _pain: ColorRect
var _told_about_pack := false
## Effect name to its badge.
var _badges := {}
var _spoiled := 0


func _ready() -> void:
	_pain = ColorRect.new()
	_pain.color = Color(0.6, 0.0, 0.0, 0.0)
	_pain.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_pain)

	var box := VBoxContainer.new()
	box.position = Vector2(16, 16)
	add_child(box)
	_health = Bar.make(Vector2(300, 18), Color(0.72, 0.16, 0.13))
	_stamina = Bar.make(Vector2(300, 12), Color(0.35, 0.62, 0.25))
	_guard = Bar.make(Vector2(300, 6), Color(0.8, 0.78, 0.65))
	for b: Bar in [_health, _stamina, _guard]:
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		box.add_child(b)
	_label = _make_label(box, 16)
	var row := HBoxContainer.new()
	box.add_child(row)
	for effect: String in EFFECT_COLOURS:
		var back := StyleBoxFlat.new()
		back.bg_color = EFFECT_COLOURS[effect]
		back.set_content_margin_all(5)
		back.set_corner_radius_all(5)
		var badge := PanelContainer.new()
		badge.add_theme_stylebox_override("panel", back)
		_make_label(badge, 15)
		badge.hide()
		row.add_child(badge)
		_badges[effect] = badge

	var sky := VBoxContainer.new()
	sky.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	sky.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	sky.offset_right = -16
	sky.offset_top = 16
	add_child(sky)
	_clock = _make_label(sky, 24)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_warmth = Bar.make(Vector2(180, 10), Color(0.9, 0.5, 0.15))
	_warmth.size_flags_horizontal = Control.SIZE_SHRINK_END
	sky.add_child(_warmth)
	_warmth_label = _make_label(sky, 16)
	_warmth_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_fatigue = Bar.make(Vector2(180, 10), Color(0.6, 0.5, 0.8))
	_fatigue.size_flags_horizontal = Control.SIZE_SHRINK_END
	sky.add_child(_fatigue)
	_fatigue_label = _make_label(sky, 16)
	_fatigue_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_tracker = _make_label(sky, 18)
	_tracker.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_tracker.add_theme_color_override("font_color", Color(0.95, 0.75, 0.4))
	# Gold on sunlit cobbles is faint without an edge.
	_tracker.add_theme_color_override("font_outline_color", Color(0.1, 0.07, 0.04))
	_tracker.add_theme_constant_override("outline_size", 6)
	_tracker.hide()

	_target_box = VBoxContainer.new()
	_target_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_target_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_target_box.offset_top = 24
	add_child(_target_box)
	var title := _make_label(_target_box, 18)
	title.text = "Bandit"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_target_health = Bar.make(Vector2(360, 14), Color(0.72, 0.16, 0.13))
	_target_stability = Bar.make(Vector2(360, 6), Color(0.85, 0.7, 0.3))
	_target_box.add_child(_target_health)
	_target_box.add_child(_target_stability)
	_target_box.hide()

	var foot := VBoxContainer.new()
	foot.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	foot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	foot.offset_left = 16
	foot.offset_bottom = -16
	add_child(foot)
	_message = _make_label(foot, 22)
	_help = _make_label(foot, 16)
	_help.text = HELP

	_notice = _make_label(self, 30)
	_notice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_prompt = _make_label(self, 24)
	_prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# All four: the preset alone keeps the label where it was, in the top left.
	_prompt.offset_left = 0
	_prompt.offset_right = 0
	_prompt.offset_top = -200
	_prompt.offset_bottom = -200

	player.hurt.connect(_on_hurt)


func _make_label(parent: Node, font_size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	# A dark rim, so small white text still reads over plaster and sky.
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 5)
	parent.add_child(l)
	return l


## Clears the key help and the message out from under a panel, without forgetting whether F1 hid
## the help. The message's time does not run while it is held back.
func hush(on: bool) -> void:
	_hushed = on
	_help.modulate.a = 0.0 if on else 1.0
	_message.modulate.a = 0.0 if on else 1.0


func flash(text: String) -> void:
	_message.text = text
	_message_t = 5.0


## The tracker's one line as shown, "" while it is hidden.
func tracker_text() -> String:
	return _tracker.text if _tracker.visible else ""


## The tracked quest's current goal. Read from the sim every frame, so a load needs nothing extra.
func _update_tracker() -> void:
	var tracked := sim.tracked_quest()
	var goals := PackedStringArray()
	var title := ""
	for o: Dictionary in sim.active_objectives():
		if o["quest"] != tracked or o["fails"] or o["have"] >= o["need"]:
			continue
		title = o["title"]
		goals.append(o["text"] + (" (%d/%d)" % [o["have"], o["need"]] if o["need"] > 1 else ""))
		# A stage wanting all of them shows one at a time; a choice shows every way.
		if not o["any"]:
			break
	_tracker.visible = not goals.is_empty()
	_tracker.text = "%s: %s" % [title, "  or  ".join(goals)] if _tracker.visible else ""


func _unhandled_input(event: InputEvent) -> void:
	if player.input.event_pressed(event, "toggle_help"):
		_help.visible = not _help.visible


func _on_hurt(result: String) -> void:
	var soaked := result == "dodged" or result == "block" or result.begins_with("parry")
	if soaked:
		return
	_pain.color.a = 0.18
	if player.dodging() and sim.modifiers()[2] < 0.5 and not _told_about_pack:
		_told_about_pack = true
		flash("The pack drags at your dodge. %s drops it." % Glyphs.label("drop_pack", player.input))


## The nearest bandit who has noticed the player.
func _target() -> Bandit:
	var best: Bandit = null
	var best_dist := TARGET_RANGE
	for b in bandits.call():
		if not is_instance_valid(b) or b.state == Bandit.State.IDLE or b.state == Bandit.State.DEAD:
			continue
		var dist: float = b.global_position.distance_to(player.global_position)
		if dist < best_dist:
			best = b
			best_dist = dist
	return best


## A badge with the game minutes left for each buff or sickness, and a word when food turns.
func _update_food() -> void:
	var left := {}
	for effect: Dictionary in sim.effects():
		left[effect["name"]] = effect["minutes"]
	for effect: String in _badges:
		var badge: PanelContainer = _badges[effect]
		badge.visible = left.has(effect)
		if badge.visible:
			(badge.get_child(0) as Label).text = "%s %d:%02d" % [effect, left[effect] / 60, left[effect] % 60]
	var spoiled := sim.spoiled()
	if spoiled > _spoiled:
		# Time has just passed, so what is on screen may be what passed it: add to it.
		var note := "Some of your food has spoiled."
		var shown := _message.text if _message_t > 0.0 else ""
		if not shown.ends_with(note):
			shown = note if shown.is_empty() else "%s\n%s" % [shown, note]
		flash(shown)
	_spoiled = spoiled


func _process(delta: float) -> void:
	_help.text = Glyphs.pad_help() if Glyphs.uses_pad(player.input) else HELP
	_notice.text = router.notice(notice_slot) if router else ""
	_update_food()
	_update_tracker()
	_prompt.text = prompt.call()
	_prompt.visible = _prompt.text != ""
	if not _hushed:
		_message_t -= delta
	_message.visible = _message_t > 0.0
	_pain.color.a = move_toward(_pain.color.a, 0.0, 0.8 * delta)

	var p := sim.vitals(player.actor_id)
	if p.size() < 7:
		return
	_health.set_values(p[0] / p[2], p[1] / p[2])
	_stamina.set_values(p[3] / p[5], p[4] / p[5])
	var guard := sim.guard_fraction(player.actor_id)
	_guard.set_values(guard)
	_guard.modulate.a = 1.0 if player.guarding() or guard < 1.0 else 0.0

	var foe := _target()
	_target_box.visible = foe != null
	if foe:
		var v := sim.vitals(foe.actor_id)
		_target_health.set_values(v[0] / v[2])
		_target_stability.set_values(v[6] / 100.0)

	var n := sim.needs()
	var t := sim.temperature()
	var statuses := sim.statuses()
	var warmth := sim.warmth()
	var thermal := sim.thermal()
	_clock.text = sim.clock_text()
	_warmth.set_values(warmth)
	_warmth.fill_colour = Color(0.9, 0.5, 0.15) if thermal == "Comfortable" or thermal == "Hot" else Color(0.35, 0.6, 0.9)
	_warmth_label.text = "Warmth %.0f%%   %s" % [warmth * 100.0, thermal]
	var fatigue: float = 1.0 - n[2] / 1000.0
	_fatigue.set_values(fatigue)
	_fatigue_label.text = "Fatigue %.0f%%%s" % [fatigue * 100.0, "   Tired" if statuses.has("Tired") else ""]
	_label.text = "\n".join([
		"%.0f °C, feels %.0f °C" % [t[0], t[1]],
		"Food %.0f%%   Drink %.0f%%   Rest %.0f%%   Blade %.0f%%" % [n[0] / 10.0, n[1] / 10.0, n[2] / 10.0, sim.weapon_durability()],
		"Status: %s" % (", ".join(statuses) if statuses.size() > 0 else "fine"),
		sim.inventory_text(),
	])
