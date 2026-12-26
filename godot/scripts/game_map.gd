class_name GameMap
extends Control
## Draws Hollin Bridge from the game's own data: Terrain.height_fn, road_weight and river_z for
## the ground and water, VillageLayout (or the live scene nodes passed in `model`) for the houses,
## and the live bridge, camp and inn positions. Used by the HUD minimap and the full map.

## The whole valley, in world (x, z) metres. North is up: -z maps to the top.
const FULL_BOUNDS := Rect2(-110.0, -100.0, 220.0, 200.0)
const TERRAIN_N := 128
## Metres either side of the player shown on the minimap.
const MINI_RADIUS := 38.0
const PIN_RADIUS := 7.0
const COLOUR_BACK := Color(0.06, 0.07, 0.08, 0.94)
const COLOUR_BORDER := Color(0.55, 0.48, 0.34, 0.95)
const COLOUR_HOUSE := Color(0.52, 0.38, 0.25, 0.98)
const COLOUR_HOUSE_EDGE := Color(0.2, 0.13, 0.08, 1.0)
const COLOUR_BRIDGE := Color(0.62, 0.6, 0.55, 1.0)
const COLOUR_BRIDGE_EDGE := Color(0.25, 0.24, 0.22, 1.0)
const COLOUR_ROAD := Color(0.56, 0.48, 0.34, 0.8)
const COLOUR_MARKER := Color(0.98, 0.78, 0.28, 1.0)
const COLOUR_LABEL := Color(0.96, 0.93, 0.84, 1.0)
const COLOUR_LABEL_SHADOW := Color(0.0, 0.0, 0.0, 0.85)

## True on the minimap: centred on `focus` at `radius` metres. False: the whole valley.
var local := false
var focus := Vector2.ZERO
var radius := MINI_RADIUS
## Live positions supplied by main.gd: buildings, bridge (Rect2 in x,z), camp, chest, inn, square,
## and optional extra_landmarks for Stage 4 (#36) and later. Missing keys fall back to the layout.
var model := {}
## One per player: {pos: Vector2 (x,z), facing: Vector3, colour: Color, label: String}.
var pins: Array = []
## Tracked quest objectives: {at: Vector2 (x,z), label: String, kind: String}.
var markers: Array = []
## Named places, drawn on the full map and listed by the legend.
var extra_landmarks: Array[Dictionary] = []
var show_labels := true

static var _terrain_tex: ImageTexture


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


func _ready() -> void:
	# The view is only ever the terrain and pins, so queue a redraw whenever it is shown.
	set_process(false)
	_ensure_terrain()


## The world rectangle this canvas shows, in (x, z) metres.
func view_bounds() -> Rect2:
	if local:
		return Rect2(focus - Vector2(radius, radius), Vector2(radius * 2.0, radius * 2.0))
	return FULL_BOUNDS


## Where the map is drawn inside the control, keeping x and z at the same scale.
func map_rect() -> Rect2:
	var bounds := view_bounds()
	var avail := Rect2(3.0, 3.0, maxf(size.x - 6.0, 1.0), maxf(size.y - 6.0, 1.0))
	var factor := minf(avail.size.x / bounds.size.x, avail.size.y / bounds.size.y)
	var drawn := bounds.size * factor
	return Rect2(avail.position + (avail.size - drawn) * 0.5, drawn)


## World (x, z) metres to this control's local point.
func world_to_map(at: Vector2) -> Vector2:
	var bounds := view_bounds()
	var rect := map_rect()
	return rect.position + (at - bounds.position) / bounds.size * rect.size


## This control's local point back to world (x, z) metres.
func map_to_world(at: Vector2) -> Vector2:
	var bounds := view_bounds()
	var rect := map_rect()
	return bounds.position + (at - rect.position) / rect.size * bounds.size


## A world facing direction (x, z) as a unit vector in map space.
func facing_to_map(facing: Vector3) -> Vector2:
	var dir := Vector2(facing.x, facing.z)
	return dir.normalized() if dir.length() > 0.0001 else Vector2(0.0, -1.0)


## Where pin `i` is drawn, in this control's local coordinates.
func pin_map_position(i: int) -> Vector2:
	return world_to_map(pins[i]["pos"])


## Where pin `i` points, in this control's local coordinates.
func pin_map_facing(i: int) -> Vector2:
	return facing_to_map(pins[i]["facing"])


## Every named place on the map: the fixed landmarks plus any Stage 4 hooks.
func landmarks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var bridge: Rect2 = model.get("bridge", Rect2(-2.6, 16.7, 5.2, 14.6))
	out.append({"name": "Hollin Bridge", "at": bridge.get_center()})
	out.append({"name": "Inn", "at": model.get("inn", Vector2(12.5, 2.8))})
	out.append({"name": "Village Square", "at": model.get("square", Vector2.ZERO)})
	out.append({"name": "Bandit Camp", "at": model.get("camp", Vector2(20.0, -25.0))})
	for entry: Variant in model.get("extra_landmarks", []):
		out.append(entry)
	for entry: Dictionary in extra_landmarks:
		out.append(entry)
	return out


func landmark_names() -> PackedStringArray:
	var out := PackedStringArray()
	for entry: Dictionary in landmarks():
		out.append(entry["name"])
	return out


## Adds a Stage 4 (#36) landmark hook: `name` at world (x, z) `at`.
func add_landmark(label: String, at: Vector2) -> void:
	extra_landmarks.append({"name": label, "at": at})
	queue_redraw()


## Buildings as {x, z, yaw, hx, hz}. Falls back to VillageLayout when the model has none.
func _buildings() -> Array:
	if model.has("buildings"):
		return model["buildings"]
	var out := []
	for h: Array in VillageLayout.HOUSES:
		var half: Vector2 = VillageLayout.HALF[h[0]]
		out.append({"x": h[1], "z": h[2], "yaw": h[3], "hx": half.x, "hz": half.y})
	return out


static func _ensure_terrain() -> void:
	if _terrain_tex != null:
		return
	var n := TERRAIN_N
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for py in n:
		for px in n:
			var x := FULL_BOUNDS.position.x + (px + 0.5) / n * FULL_BOUNDS.size.x
			var z := FULL_BOUNDS.position.y + (py + 0.5) / n * FULL_BOUNDS.size.y
			img.set_pixel(px, py, _terrain_colour(x, z))
	_terrain_tex = ImageTexture.create_from_image(img)


static func _terrain_colour(x: float, z: float) -> Color:
	var h := Terrain.height_fn(x, z)
	if h < Terrain.WATER_Y:
		var deep := clampf((Terrain.WATER_Y - h) / 1.4, 0.0, 1.0)
		return Color(0.16, 0.3, 0.42).lerp(Color(0.09, 0.2, 0.32), deep)
	var road := Terrain.road_weight(x, z)
	var grass := Color(0.26, 0.35, 0.2).lerp(Color(0.36, 0.42, 0.26), clampf(h / 8.0, 0.0, 1.0))
	grass = grass.lerp(Color(0.42, 0.4, 0.35), smoothstep(10.0, 28.0, h))
	return grass.lerp(Color(COLOR_ROAD_R, COLOR_ROAD_G, COLOR_ROAD_B, 1.0), clampf(road, 0.0, 1.0))


const COLOR_ROAD_R := 0.56
const COLOR_ROAD_G := 0.48
const COLOR_ROAD_B := 0.34


func _draw() -> void:
	_ensure_terrain()
	var rect := map_rect()
	draw_rect(Rect2(Vector2.ZERO, size), COLOUR_BACK)
	_draw_terrain(rect)
	_draw_land_marks(rect)
	_draw_buildings()
	_draw_bridge()
	_draw_camp()
	_draw_markers(rect)
	_draw_labels(rect)
	_draw_pins()
	draw_rect(rect, COLOUR_BORDER, false, 2.0)


func _draw_terrain(rect: Rect2) -> void:
	var bounds := view_bounds()
	var n := float(TERRAIN_N)
	var sx := (bounds.position.x - FULL_BOUNDS.position.x) / FULL_BOUNDS.size.x * n
	var sy := (bounds.position.y - FULL_BOUNDS.position.y) / FULL_BOUNDS.size.y * n
	var sw := bounds.size.x / FULL_BOUNDS.size.x * n
	var sh := bounds.size.y / FULL_BOUNDS.size.y * n
	# Keep the source inside the texture if a player runs to the map edge.
	var x0 := clampf(sx, 0.0, n)
	var y0 := clampf(sy, 0.0, n)
	var x1 := clampf(sx + sw, 0.0, n)
	var y1 := clampf(sy + sh, 0.0, n)
	var src := Rect2(x0, y0, maxf(x1 - x0, 0.01), maxf(y1 - y0, 0.01))
	var dst := Rect2(
		rect.position + Vector2((x0 - sx) / sw, (y0 - sy) / sh) * rect.size,
		Vector2((x1 - x0) / sw, (y1 - y0) / sh) * rect.size)
	draw_texture_rect_region(_terrain_tex, dst, src)


## The river line as a blue thread, so it reads even at minimap scale.
func _draw_land_marks(rect: Rect2) -> void:
	var bounds := view_bounds()
	var left := maxf(bounds.position.x, FULL_BOUNDS.position.x)
	var right := minf(bounds.end.x, FULL_BOUNDS.end.x)
	if right <= left:
		return
	var river := PackedVector2Array()
	var steps := 48
	for i in steps + 1:
		var x := lerpf(left, right, float(i) / steps)
		var p := world_to_map(Vector2(x, Terrain.river_z(x)))
		if rect.grow(1.0).has_point(p):
			river.append(p)
	if river.size() > 1:
		draw_polyline(river, Color(0.2, 0.42, 0.58, 0.9), 2.0)


func _draw_buildings() -> void:
	for b: Dictionary in _buildings():
		var yaw := deg_to_rad(float(b["yaw"]))
		var centre := Vector2(float(b["x"]), float(b["z"]))
		var hx := float(b["hx"])
		var hz := float(b["hz"])
		var corners := PackedVector2Array()
		for c: Vector2 in [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]:
			corners.append(world_to_map(c.rotated(-yaw) + centre))
		if corners.size() == 4:
			draw_colored_polygon(corners, COLOUR_HOUSE)
			var ring := corners.duplicate()
			ring.append(corners[0])
			draw_polyline(ring, COLOUR_HOUSE_EDGE, 1.2)


func _draw_bridge() -> void:
	var bridge: Rect2 = model.get("bridge", Rect2(-2.6, 16.7, 5.2, 14.6))
	var corners := PackedVector2Array([
		world_to_map(bridge.position),
		world_to_map(Vector2(bridge.end.x, bridge.position.y)),
		world_to_map(Vector2(bridge.end.x, bridge.end.y)),
		world_to_map(Vector2(bridge.position.x, bridge.end.y)),
	])
	draw_colored_polygon(corners, COLOUR_BRIDGE)
	var ring := corners.duplicate()
	ring.append(corners[0])
	draw_polyline(ring, COLOUR_BRIDGE_EDGE, 1.5)
	# Plank strokes across the deck.
	for i in 5:
		var z := lerpf(bridge.position.y, bridge.end.y, (i + 0.5) / 5.0)
		draw_line(world_to_map(Vector2(bridge.position.x, z)), world_to_map(Vector2(bridge.end.x, z)),
				COLOUR_BRIDGE_EDGE, 1.0)


func _draw_camp() -> void:
	var camp: Vector2 = model.get("camp", Vector2(20.0, -25.0))
	var p := world_to_map(camp)
	# A tent and its fire.
	var size_t := maxf(radius * 0.02, 4.0) if local else 5.0
	draw_colored_polygon(PackedVector2Array([p + Vector2(0, -size_t), p + Vector2(size_t, size_t * 0.7),
			p + Vector2(-size_t, size_t * 0.7)]), Color(0.45, 0.36, 0.24, 1.0))
	draw_circle(p + Vector2(0, size_t * 0.35), maxf(size_t * 0.28, 1.5), Color(0.95, 0.45, 0.15, 1.0))
	if model.has("chest"):
		var c := world_to_map(model["chest"])
		draw_rect(Rect2(c - Vector2(2.5, 2.0), Vector2(5.0, 4.0)), Color(0.78, 0.6, 0.25, 1.0))


func _draw_markers(rect: Rect2) -> void:
	var inner := rect.grow(-8.0)
	for m: Dictionary in markers:
		var p := world_to_map(m["at"])
		if not rect.has_point(p):
			# A local minimap pins a far marker to the edge in its direction.
			if not local:
				continue
			var centre := rect.get_center()
			var dir := (p - centre).normalized()
			if dir == Vector2.ZERO:
				continue
			p = centre + dir * minf((rect.size.x * 0.5 - 10.0), (rect.size.y * 0.5 - 10.0))
		p = Vector2(clampf(p.x, inner.position.x, inner.end.x), clampf(p.y, inner.position.y, inner.end.y))
		var r := 6.0
		var diamond := PackedVector2Array([p + Vector2(0, -r), p + Vector2(r, 0), p + Vector2(0, r), p + Vector2(-r, 0)])
		draw_colored_polygon(diamond, COLOUR_MARKER)
		draw_polyline(PackedVector2Array([diamond[0], diamond[1], diamond[2], diamond[3], diamond[0]]),
				Color(0.18, 0.1, 0.0, 1.0), 1.5)
		if local:
			draw_circle(p, r + 3.0, Color(0.98, 0.78, 0.28, 0.25))


func _draw_pins() -> void:
	for i in pins.size():
		var pin: Dictionary = pins[i]
		var p := pin_map_position(i)
		var dir := pin_map_facing(i)
		var perp := Vector2(-dir.y, dir.x)
		var colour: Color = pin.get("colour", Coop.MARKS[0])
		var r := PIN_RADIUS + (2.0 if local else 0.0)
		# A soft halo, then an arrow pointing where the player faces.
		draw_circle(p, r + 3.0, Color(colour.r, colour.g, colour.b, 0.28))
		var tip := p + dir * r * 1.6
		var left := p - dir * r * 0.6 + perp * r
		var right := p - dir * r * 0.6 - perp * r
		var body := PackedVector2Array([tip, left, p - dir * r * 0.15, right])
		draw_colored_polygon(body, colour)
		var ring := body.duplicate()
		ring.append(tip)
		draw_polyline(ring, Color(0.05, 0.05, 0.05, 0.95), 1.6)
		draw_circle(p, r * 0.42, Color(0.98, 0.97, 0.93, 1.0))


func _draw_labels(rect: Rect2) -> void:
	var font := ThemeDB.fallback_font
	if font == null:
		return
	var placed: Array[Rect2] = []
	for entry: Dictionary in landmarks():
		var at: Vector2 = entry["at"]
		var p := world_to_map(at)
		if rect.has_point(p):
			draw_circle(p, 3.0 if show_labels else 2.0, COLOUR_LABEL)
			draw_arc(p, 5.0 if show_labels else 3.5, 0.0, TAU, 16, COLOUR_LABEL_SHADOW, 1.2)
		if not show_labels or not rect.grow(40.0).has_point(p):
			continue
		var text: String = entry["name"]
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
		var offsets: Array[Vector2] = [
			Vector2(8.0, -8.0), Vector2(8.0, 20.0), Vector2(-text_size.x - 8.0, -8.0),
			Vector2(-text_size.x - 8.0, 20.0), Vector2(-text_size.x * 0.5, -26.0),
			Vector2(-text_size.x * 0.5, 34.0), Vector2(14.0, -30.0), Vector2(14.0, 42.0),
		]
		var pos := Vector2.ZERO
		for offset: Vector2 in offsets:
			pos = p + offset
			pos.x = clampf(pos.x, rect.position.x + 4.0, maxf(rect.end.x - text_size.x - 4.0, rect.position.x + 4.0))
			pos.y = clampf(pos.y, rect.position.y + 16.0, maxf(rect.end.y - 6.0, rect.position.y + 16.0))
			var box := Rect2(pos.x - 2.0, pos.y - text_size.y + 2.0, text_size.x + 4.0, text_size.y + 2.0)
			if not placed.any(func(r: Rect2) -> bool: return r.intersects(box)):
				break
		placed.append(Rect2(pos.x - 2.0, pos.y - text_size.y + 2.0, text_size.x + 4.0, text_size.y + 2.0))
		draw_string(font, pos + Vector2(1, 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, COLOUR_LABEL_SHADOW)
		draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, COLOUR_LABEL)
