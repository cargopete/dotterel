class_name Hud
extends CanvasLayer

var sim: SimWorld
var player: Player
var dummy: Dummy

var _label: Label
var _message: Label
var _message_t := 0.0


func _ready() -> void:
	_label = _make_label(Vector2(16, 16))
	_message = _make_label(Vector2(16, 0))
	_message.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_message.position = Vector2(16, -60)
	_message.add_theme_font_size_override("font_size", 22)


func _make_label(pos: Vector2) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	add_child(l)
	return l


func flash(text: String) -> void:
	_message.text = text
	_message_t = 5.0


func _process(delta: float) -> void:
	_message_t -= delta
	_message.visible = _message_t > 0.0
	var p := sim.vitals(player.actor_id)
	var d := sim.vitals(dummy.actor_id)
	var n := sim.needs()
	var t := sim.temperature()
	if p.size() < 7 or d.size() < 7:
		return
	var statuses := sim.statuses()
	_label.text = "\n".join([
		"%s    %.1f °C, feels %.1f °C" % [sim.clock_text(), t[0], t[1]],
		"Health   %3.0f / %3.0f   burnt %.1f" % [p[0], p[2] - p[1], p[1]],
		"Stamina  %3.0f / %3.0f   burnt %.1f" % [p[3], p[5] - p[4], p[4]],
		"Food %4.0f   Drink %4.0f   Rest %4.0f" % [n[0], n[1], n[2]],
		"Status: %s" % (", ".join(statuses) if statuses.size() > 0 else "fine"),
		"Blade %.0f%%" % sim.weapon_durability(),
		sim.inventory_text(),
		"",
		"Dummy  health %3.0f   stability %3.0f   %s" % [d[0], d[6], dummy.last_result],
		"",
		"WASD move   Shift sprint   Space dodge   F jump   LMB swing   Esc release mouse",
		"E pick up   1 eat   2 drink   C fire   G drop pack   R rest   F5 save   F9 load   M mute",
	])
