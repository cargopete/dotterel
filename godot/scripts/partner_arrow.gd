class_name PartnerArrow
extends Control
## An arrow at the edge of a half toward a partner too far off to find: up is ahead of the
## camera, down is behind it.

const FAR := 60.0
const COLOUR := Color(0.95, 0.75, 0.4)

var _label: Label
var _toward := Vector2.UP


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_label.add_theme_constant_override("outline_size", 6)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.size = Vector2(160, 26)
	add_child(_label)
	hide()


func text() -> String:
	return _label.text if visible else ""


## Which way it points on the screen, a unit vector.
func toward() -> Vector2:
	return _toward


## The arrow and its words, on the screen.
func rect() -> Rect2:
	var own := Rect2(Vector2(-22, -22), Vector2(44, 44))
	return get_global_transform() * own.merge(Rect2(_label.position, _label.size))


## Places it on the edge of `within`, the part of the half clear of the HUD's words.
func point(camera: Camera3D, from: Vector3, to: Vector3, within: Rect2, who: String) -> void:
	var gap := Vector2(to.x - from.x, to.z - from.z)
	visible = gap.length() > FAR
	if not visible:
		return
	var ahead := -camera.global_basis.z
	var right := camera.global_basis.x
	var flat_ahead := Vector2(ahead.x, ahead.z).normalized()
	var flat_right := Vector2(right.x, right.z).normalized()
	_toward = Vector2(gap.dot(flat_right), -gap.dot(flat_ahead)).normalized()
	var half := within.size * 0.5
	var reach := minf(half.x / maxf(absf(_toward.x), 0.001), half.y / maxf(absf(_toward.y), 0.001))
	position = within.get_center() + _toward * reach
	_label.text = "%s %d m" % [who, roundi(gap.length())]
	# The words go inward of the arrow, and stay within the sides.
	var x := clampf(-80.0, within.position.x - position.x - 30.0, within.end.x - position.x - 130.0)
	_label.position = Vector2(x, 24.0 if _toward.y < 0.0 else -50.0)
	queue_redraw()


func _draw() -> void:
	var side := _toward.orthogonal()
	var points := PackedVector2Array([_toward * 22.0, -_toward * 14.0 + side * 16.0,
			-_toward * 6.0, -_toward * 14.0 - side * 16.0])
	draw_colored_polygon(points, COLOUR)
	points.append(points[0])
	draw_polyline(points, Color(0.1, 0.07, 0.04), 2.0, true)
