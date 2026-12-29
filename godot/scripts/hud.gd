class_name Hud
extends CanvasLayer

const HELP := """WASD move   Shift sprint   Space jump   Q or Alt dodge
LMB or F swing   RMB or K guard; raise it when he lights up to parry
E talk, pick up, loot, cook   I or Tab inventory   J journal   N map   G pack down or up
1 eat   2 drink   C fire   R rest   E at a bed or bedroll to sleep
P or F5 save   L or F9 load   H or F1 hide this
M mute   V camera   Esc release mouse   X quit"""
const TARGET_RANGE := 16.0
## The bottom-right minimap, in the half's own layout units.
const MINIMAP_SIZE := 200.0
const MINIMAP_MARGIN := 16.0
## Width taken from the foot and prompt at the bottom so nothing runs under the map.
const MAP_RESERVE := MINIMAP_SIZE + MINIMAP_MARGIN + 8.0
const EFFECT_COLOURS := {
	"Warmed": Color(0.75, 0.36, 0.1),
	"Invigorated": Color(0.2, 0.5, 0.25),
	"Sick": Color(0.45, 0.45, 0.1),
}

var sim: SimWorld
var player: Player
var screen: SplitScreen
## The second player's, whose help offers less.
var guest := false
## This player's panels, which on a half cover the key help.
var menus: Array[CanvasLayer] = []
var router: InputRouter
## Whose lost controller is named here: -1 for anyone's, 0 once P2 has a half that says its own.
var notice_slot := -1
## Returns the live Array[Bandit].
var bandits: Callable
## Returns what E would do now, or "".
var prompt: Callable
## The downed timer's lines, "" while nobody is down. Unset in a solo game.
var down_line: Callable
## Returns the other Player, or null.
var partner: Callable
## The partner's conversation as shown here, while there is a second player.
var mirror: DialogueMirror
var arrow: PartnerArrow
## Returns what to ask of a player yet to join, or "". Unset unless it is wanted.
var join_hint: Callable
## The bottom-right minimap and what it is drawn from.
var map: GameMap
var map_model := {}
## Returns the tracked quest markers for this player.
var markers: Callable

var _prompt: Label
var _root: HalfRoot
var _hushed := false
var _vitals: VBoxContainer
var _sky: VBoxContainer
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
var _join: Label
var _help: Label
var _foot: VBoxContainer
var _notice: Label
var _down: Label
var _message: Label
var _message_t := 0.0
var _target_box: VBoxContainer
var _target_health: Bar
var _target_stability: Bar
var _pain: ColorRect
var _told_about_pack := false
## Effect name to its badge.
var _badges := {}
var _spoiled := 0


func _ready() -> void:
	# Kept running through a pause, to ask for a lost controller.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = HalfRoot.on(self, screen, player.input.slot)
	_pain = ColorRect.new()
	_pain.color = Color(0.6, 0.0, 0.0, 0.0)
	_pain.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_pain)

	var box := VBoxContainer.new()
	box.position = Vector2(16, 16)
	_root.add_child(box)
	_vitals = box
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
	_root.add_child(sky)
	_sky = sky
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
	_tracker.size_flags_horizontal = Control.SIZE_SHRINK_END
	_tracker.hide()
	_join = _make_label(sky, 20)
	_join.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_join.hide()

	_target_box = VBoxContainer.new()
	_target_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_target_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_target_box.offset_top = 24
	_root.add_child(_target_box)
	var title := _make_label(_target_box, 18)
	title.text = "Bandit"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_target_health = Bar.make(Vector2(360, 14), Color(0.72, 0.16, 0.13))
	_target_stability = Bar.make(Vector2(360, 6), Color(0.85, 0.7, 0.3))
	_target_box.add_child(_target_health)
	_target_box.add_child(_target_stability)
	_target_box.hide()

	var foot := VBoxContainer.new()
	foot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	foot.offset_left = 16
	foot.offset_right = -16
	foot.offset_bottom = -16
	foot.alignment = BoxContainer.ALIGNMENT_END
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(foot)
	_foot = foot
	_message = _make_label(foot, 22)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help = _make_label(foot, 16)
	_help.text = HELP

	_down = _make_label(_root, 28)
	_down.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_down.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_down.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# Above the middle, clear of the bodies on the ground.
	_down.offset_bottom = -260.0
	_down.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice = _make_label(_root, 30)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_prompt = _make_label(_root, 24)
	_prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# All four: the preset alone keeps the label where it was, in the top left.
	_prompt.offset_left = 0
	_prompt.offset_right = 0
	_prompt.offset_top = -200
	_prompt.offset_bottom = -200

	arrow = PartnerArrow.new()
	_root.add_child(arrow)

	map = GameMap.new()
	map.local = true
	map.show_labels = false
	map.radius = GameMap.MINI_RADIUS
	map.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	map.offset_left = -(MINIMAP_SIZE + MINIMAP_MARGIN)
	map.offset_top = -(MINIMAP_SIZE + MINIMAP_MARGIN)
	map.offset_right = -MINIMAP_MARGIN
	map.offset_bottom = -MINIMAP_MARGIN
	_root.add_child(map)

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


## What the HUD says just now, "" if nothing.
func message_text() -> String:
	return _message.text if _message.visible else ""


func notice_text() -> String:
	return _notice.text


func down_text() -> String:
	return _down.text


## Clears the key help and the message out from under a panel, without forgetting whether F1 hid
## the help. The message's time does not run while it is held back.
func hush(on: bool) -> void:
	_hushed = on
	_show_help()
	_message.modulate.a = 0.0 if on else 1.0


## On a half a panel covers the key help too; on a whole screen it stays clear of it.
func _show_help() -> void:
	var covered := screen != null and screen.view(1).visible and menus.any(func(m): return m.visible)
	_help.modulate.a = 0.0 if _hushed or covered else 1.0


## What the full map must leave readable, in this HUD's layout units: the vitals, the clock block,
## the bandit's bars and any words in the middle of the half.
func keep_clear() -> Array[Rect2]:
	var out: Array[Rect2] = [_vitals.get_rect(), _sky.get_rect()]
	if _target_box.visible:
		out.append(_target_box.get_rect())
	for l: Label in [_down, _notice]:
		if l.visible and l.text != "":
			out.append(_words(l))
	return out


## Where a centred label's words are, not the whole of the label.
func _words(l: Label) -> Rect2:
	var width := -1.0 if l.autowrap_mode == TextServer.AUTOWRAP_OFF else l.size.x
	var words := l.get_theme_font("font").get_multiline_string_size(l.text,
			HORIZONTAL_ALIGNMENT_CENTER, width, l.get_theme_font_size("font_size"))
	return Rect2(l.position + (l.size - words) * 0.5, words)


func flash(text: String) -> void:
	_message.text = text
	_message_t = 5.0


## The tracker's one line as shown, "" while it is hidden.
func tracker_text() -> String:
	return _tracker.text if _tracker.visible else ""


## What the HUD asks of a player yet to join, "" while it asks nothing.
func join_text() -> String:
	return _join.text if _join.visible else ""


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
	if get_tree().paused:
		return
	if player.input.event_pressed(event, "toggle_help"):
		_help.visible = not _help.visible


func _on_hurt(result: String) -> void:
	var soaked := result == "dodged" or result == "block" or result.begins_with("parry")
	if soaked:
		return
	_pain.color.a = 0.18
	if player.dodging() and sim.modifiers_for(player.actor_id)[2] < 0.5 and not _told_about_pack:
		_told_about_pack = true
		flash("The pack drags at your dodge. %s drops it." % Glyphs.label("drop_pack", player.input))


## True while a bandit who has noticed this player is close enough for the bars to show.
func in_fight() -> bool:
	return _target() != null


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
	for effect: Dictionary in sim.effects_for(player.actor_id):
		left[effect["name"]] = effect["minutes"]
	for effect: String in _badges:
		var badge: PanelContainer = _badges[effect]
		badge.visible = left.has(effect)
		if badge.visible:
			(badge.get_child(0) as Label).text = "%s %d:%02d" % [effect, left[effect] / 60, left[effect] % 60]
	var spoiled := sim.spoiled_for(player.actor_id)
	if spoiled > _spoiled:
		# Time has just passed, so what is on screen may be what passed it: add to it.
		var note := "Some of your food has spoiled."
		var shown := _message.text if _message_t > 0.0 else ""
		if not shown.ends_with(note):
			shown = note if shown.is_empty() else "%s\n%s" % [shown, note]
		flash(shown)
	_spoiled = spoiled


## The two blocks in the top corners share a half's width, so their long lines wrap and the
## bandit's bars go under them. A whole screen is laid out as it always was.
func _fit_half() -> void:
	var half := screen != null and screen.view(1).visible
	var wrap := TextServer.AUTOWRAP_WORD_SMART if half else TextServer.AUTOWRAP_OFF
	var right := minf(_root.size.x * 0.45, 520.0)
	_tracker.autowrap_mode = wrap
	_tracker.custom_minimum_size.x = right if half else 0.0
	_label.autowrap_mode = wrap
	# The margins at both edges, and a gap between the blocks.
	_label.custom_minimum_size.x = _root.size.x - right - 48.0 if half else 0.0
	_target_box.offset_top = maxf(_vitals.size.y, _sky.size.y) + 24.0 if half else 24.0
	# The message and key help stop short of the minimap in the bottom-right corner.
	_foot.offset_right = -MAP_RESERVE
	_help.autowrap_mode = wrap
	_help.custom_minimum_size.x = _root.size.x - MAP_RESERVE - 16.0 if half else 0.0


## Feeds the minimap this player's position and facing, the partner's if there is one, the live
## world model and the tracked quest marker.
func _update_map() -> void:
	if map == null:
		return
	map.model = map_model
	map.focus = Vector2(player.global_position.x, player.global_position.z)
	var list := []
	if partner.is_valid():
		var other: Player = partner.call()
		if is_instance_valid(other):
			list.append(_pin(other))
	list.append(_pin(player))
	# P1 first in every half, so both maps number the pins the same way.
	list.sort_custom(func(a: Dictionary, b: Dictionary): return a["label"] < b["label"])
	map.pins = list
	map.markers = markers.call() if markers.is_valid() else []
	map.queue_redraw()


func _pin(who: Player) -> Dictionary:
	return {
		"pos": Vector2(who.global_position.x, who.global_position.z),
		"facing": who.facing(),
		"colour": Coop.MARKS[clampi(who.input.slot, 0, 1)],
		"label": "P%d" % (who.input.slot + 1),
	}


## Below the two top blocks and the down timer and above the E line, so the arrow covers no words.
func _point_to_partner() -> void:
	var other: Player = partner.call() if partner.is_valid() else null
	if other == null or not player.controls_enabled:
		arrow.hide()
		return
	var top := maxf(_vitals.position.y + _vitals.size.y, _sky.position.y + _sky.size.y) + 30.0
	if _target_box.visible:
		top = maxf(top, _target_box.position.y + _target_box.size.y + 30.0)
	if _down.text != "":
		# Its words sit in the middle of the label.
		var words := _down.get_combined_minimum_size().y
		top = maxf(top, _down.position.y + (_down.size.y + words) * 0.5 + 30.0)
	var bottom := _root.size.y + _prompt.offset_top - _prompt.size.y - 30.0
	var within := Rect2(40.0, top, _root.size.x - 80.0, maxf(bottom - top, 1.0))
	arrow.point(player.camera(), player.global_position, other.global_position, within,
			sim.player_name(other.actor_id))


## The message and the key help grow upwards from the foot, further on a half where they wrap. The
## E line sits above whatever of them shows.
func _clear_foot() -> void:
	# A mirrored talk sits at the foot, so the message goes above it.
	var under := _help.size.y if _help.visible else 0.0
	var mirrored := is_instance_valid(mirror) and mirror.visible
	var lift := mirror.reach() + 8.0 - under if mirrored else 0.0
	_foot.offset_bottom = -16.0 - maxf(lift, 0.0)
	var bottom := minf(-200.0, -mirror.reach() - 8.0) if mirrored else -200.0
	# Keep the prompt centred unless it is wide enough on a half to reach the minimap.
	var shift := 0.0
	if screen != null and screen.view(1).visible:
		var font := _prompt.get_theme_font("font")
		if font != null:
			var width := font.get_string_size(_prompt.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
					_prompt.get_theme_font_size("font_size")).x
			shift = maxf(0.0, width * 0.5 - _root.size.x * 0.5 + MAP_RESERVE)
	_prompt.offset_left = -shift
	_prompt.offset_right = -shift
	for l: Label in [_message, _help]:
		if l.visible and l.modulate.a > 0.0:
			bottom = minf(bottom, l.get_global_transform().origin.y / _root.scale.y - _root.position.y / _root.scale.y - _root.size.y - 4.0)
	_prompt.offset_top = bottom
	_prompt.offset_bottom = bottom


func _process(delta: float) -> void:
	_help.text = Glyphs.pad_help(guest) if guest or Glyphs.uses_pad(player.input) else HELP
	_fit_half()
	_show_help()
	_notice.text = router.notice(notice_slot) if router else ""
	# The pause menu says it in the middle of the screen.
	_notice.visible = not get_tree().paused
	_down.visible = _notice.visible
	if get_tree().paused:
		return
	_down.text = down_line.call() if down_line.is_valid() else ""
	_update_food()
	_update_tracker()
	_join.text = join_hint.call() if join_hint.is_valid() else ""
	_join.visible = _join.text != ""
	_update_map()
	_prompt.text = prompt.call()
	_prompt.visible = _prompt.text != ""
	_clear_foot()
	_point_to_partner()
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

	var who := player.actor_id
	var n := sim.needs_for(who)
	var t := sim.temperature_for(who)
	var statuses := sim.statuses_for(who)
	var warmth := sim.warmth_for(who)
	var thermal := sim.thermal_for(who)
	_clock.text = sim.clock_text()
	_warmth.set_values(warmth)
	_warmth.fill_colour = Color(0.9, 0.5, 0.15) if thermal == "Comfortable" or thermal == "Hot" else Color(0.35, 0.6, 0.9)
	_warmth_label.text = "Warmth %.0f%%   %s" % [warmth * 100.0, thermal]
	var fatigue: float = 1.0 - n[2] / 1000.0
	_fatigue.set_values(fatigue)
	_fatigue_label.text = "Fatigue %.0f%%%s" % [fatigue * 100.0, "   Tired" if statuses.has("Tired") else ""]
	_label.text = "\n".join([
		"%.0f °C, feels %.0f °C" % [t[0], t[1]],
		"Food %.0f%%   Drink %.0f%%   Rest %.0f%%   Blade %.0f%%" % [n[0] / 10.0, n[1] / 10.0, n[2] / 10.0, sim.weapon_durability_for(who)],
		"Status: %s" % (", ".join(statuses) if statuses.size() > 0 else "fine"),
		sim.inventory_text_for(who),
	])
