class_name Bar
extends Control
## A flat meter. The burnt part of a pool is drawn as a dark stripe the fill can never reach.

var fill_colour := Color.WHITE
var _fill := 1.0
var _burnt := 0.0


static func make(size_px: Vector2, colour: Color) -> Bar:
	var b := Bar.new()
	b.custom_minimum_size = size_px
	b.fill_colour = colour
	return b


## Both as fractions of the full, unburnt maximum.
func set_values(fill: float, burnt := 0.0) -> void:
	if is_equal_approx(fill, _fill) and is_equal_approx(burnt, _burnt):
		return
	_fill = clampf(fill, 0.0, 1.0)
	_burnt = clampf(burnt, 0.0, 1.0)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.05, 0.05, 0.7))
	draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * _fill, size.y)), fill_colour)
	if _burnt > 0.0:
		var w := size.x * _burnt
		draw_rect(Rect2(Vector2(size.x - w, 0), Vector2(w, size.y)), Color(0.3, 0.1, 0.08, 0.95))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.8), false, 1.0)
