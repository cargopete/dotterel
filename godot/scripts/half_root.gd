class_name HalfRoot
extends Control
## Where one player's HUD or panel is laid out: the whole screen while there is one player, their
## half once it is split, scaled to the half so it reads the same at any resolution.

## A half side by side is laid out as if it were at least this wide and tall.
const LAYOUT := Vector2(800, 900)
## A half above or below is short, so it is laid out as if it were this tall.
const SHORT := 600.0

var screen: SplitScreen
var slot := 0


## A new root on `layer` for the player in `p_slot`.
static func on(layer: CanvasLayer, p_screen: SplitScreen, p_slot: int) -> HalfRoot:
	var root := HalfRoot.new()
	root.screen = p_screen
	root.slot = p_slot
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	root.fit()
	return root


func _process(_delta: float) -> void:
	fit()


func fit() -> void:
	var full := get_viewport_rect().size
	var area := Rect2(Vector2.ZERO, full)
	var factor := 1.0
	if screen and screen.view(1).visible:
		area = screen.view(slot).get_global_rect()
		if screen.stacked:
			factor = maxf(minf(full.x / LAYOUT.x, full.y * 0.5 / SHORT), 0.1)
		else:
			factor = maxf(minf(full.x * 0.5 / LAYOUT.x, full.y / LAYOUT.y), 0.1)
	visible = slot == 0 or not screen or screen.visible
	position = area.position
	scale = Vector2(factor, factor)
	size = area.size / factor
