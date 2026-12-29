class_name MapPanel
extends CanvasLayer
## The full map of the Hollin Bridge valley, in this player's own half or whole screen. Opens and
## closes on the map key or Create/Select, and on Esc or Circle. The world keeps running.

signal opened
signal closed

var sim: SimWorld
var input := PlayerInput.new()
var screen: SplitScreen
var focus: PadFocus
## Returns false while something else has the controls.
var can_open: Callable
## Returns the players to pin, P1 first.
var players: Callable
## Returns the live model dictionary (buildings, bridge, camp, inn) for the map.
var model_provider: Callable
## Returns the tracked quest markers for this player.
var marker_provider: Callable
## Returns the rects of the HUD the map must not cover, in the same layout units as the panel.
var clear_of: Callable

## The map's height with room to spare, and the least it shrinks to.
const CANVAS_HEIGHT := 400.0
const CANVAS_LEAST := 120.0
## Kept between the panel and the HUD, and between the panel and the edges.
const GAP := 12.0
const EDGE := 8.0

var _map: GameMap
var _legend: Label
var _panel: PanelContainer


func _ready() -> void:
	layer = 9
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.08, 0.07, 0.06, 0.95)
	back.set_content_margin_all(14)
	back.set_corner_radius_all(6)
	_panel.add_theme_stylebox_override("panel", back)
	HalfRoot.on(self, screen, input.slot).add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_panel.add_child(box)

	var title := Label.new()
	title.text = "Hollin Bridge"
	title.add_theme_font_size_override("font_size", 24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	_map = GameMap.new()
	_map.local = false
	_map.show_labels = true
	_map.custom_minimum_size = Vector2(440, CANVAS_HEIGHT)
	box.add_child(_map)

	_legend = Label.new()
	_legend.add_theme_font_size_override("font_size", 14)
	_legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legend.custom_minimum_size.x = 440
	box.add_child(_legend)

	var close_button := Button.new()
	close_button.text = "Close"
	close_button.focus_mode = Control.FOCUS_NONE
	# The mouse is P1's: it presses nothing of P2's.
	if input.slot != 0:
		close_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	close_button.pressed.connect(close)
	box.add_child(close_button)
	var scroll := ScrollContainer.new()
	add_child(scroll)
	scroll.hide()
	focus = PadFocus.new(box, scroll)
	focus.input = input
	hide()


func _input(event: InputEvent) -> void:
	if visible:
		if focus.handle(event):
			get_viewport().set_input_as_handled()
		elif input.event_pressed(event, "map") or input.is_cancel(event):
			get_viewport().set_input_as_handled()
			close()
	elif input.event_pressed(event, "map") and can_open.call():
		get_viewport().set_input_as_handled()
		open()


func _process(delta: float) -> void:
	if not visible:
		return
	refresh()
	_clear_blocks()
	focus.tick(delta)


func open() -> void:
	show()
	refresh()
	focus.reset()
	opened.emit()
	_clear_blocks()


func close() -> void:
	if not visible:
		return
	hide()
	closed.emit()


## Centred at full size where that covers nothing. Otherwise the clear place with the most height,
## nearest the middle, with the map shrunk to fit: a half above or below has no room underneath.
func _clear_blocks() -> void:
	var area: Vector2 = (_panel.get_parent() as Control).size
	var least := _panel.get_combined_minimum_size()
	var chrome := least.y - _map.custom_minimum_size.y
	var blocks: Array[Rect2] = []
	if clear_of.is_valid():
		for block: Rect2 in clear_of.call():
			blocks.append(block.grow(GAP))
	var middle := (area.x - least.x) * 0.5
	var columns: Array[float] = [middle, EDGE, area.x - least.x - EDGE]
	for block in blocks:
		columns.append_array([block.position.x - least.x, block.end.x])
	var best := Rect2(middle, (area.y - chrome - CANVAS_LEAST) * 0.5, least.x, chrome + CANVAS_LEAST)
	var best_away := INF
	for x in columns:
		if x < EDGE or x > area.x - least.x - EDGE:
			continue
		for gap in _gaps(blocks, x, least.x, area.y):
			var height := minf(gap.y - gap.x, chrome + CANVAS_HEIGHT)
			var y := clampf((area.y - height) * 0.5, gap.x, gap.y - height)
			var away := Vector2(x - middle, y + (height - area.y) * 0.5).length()
			if height > best.size.y or (height == best.size.y and away < best_away):
				best = Rect2(x, y, least.x, height)
				best_away = away
	_map.custom_minimum_size.y = best.size.y - chrome
	_panel.size = best.size
	_panel.position = best.position


## The stretches (top, bottom) of a column `width` wide at `x` that no block reaches into.
func _gaps(blocks: Array[Rect2], x: float, width: float, height: float) -> Array[Vector2]:
	var across := blocks.filter(func(b: Rect2): return b.position.x < x + width and b.end.x > x)
	across.sort_custom(func(a: Rect2, b: Rect2): return a.position.y < b.position.y)
	var out: Array[Vector2] = []
	var top := EDGE
	for block: Rect2 in across:
		if block.position.y > top:
			out.append(Vector2(top, block.position.y))
		top = maxf(top, block.end.y)
	if height - EDGE > top:
		out.append(Vector2(top, height - EDGE))
	return out


## The map canvas, for tests and stills.
func canvas() -> GameMap:
	return _map


## The panel's place on the screen.
func rect() -> Rect2:
	return _panel.get_global_transform() * Rect2(Vector2.ZERO, _panel.size)


func legend_text() -> String:
	return _legend.text


## Reads the live players, landmarks and tracked quest markers into the map.
func refresh() -> void:
	var list := []
	if players.is_valid():
		for p: Player in players.call():
			if not is_instance_valid(p):
				continue
			list.append({
				"pos": Vector2(p.global_position.x, p.global_position.z),
				"facing": p.facing(),
				"colour": Coop.MARKS[clampi(p.input.slot, 0, 1)],
				"label": "P%d" % (p.input.slot + 1),
			})
	_map.pins = list
	_map.model = model_provider.call() if model_provider.is_valid() else {}
	_map.markers = marker_provider.call() if marker_provider.is_valid() else []
	_map.queue_redraw()
	var close_hint := "%s or %s" % [Glyphs.label("map", input), "Circle" if Glyphs.uses_pad(input) else "Esc"]
	_legend.text = "Gold diamond: tracked quest    Arrow: player facing\nClose: %s" % close_hint
