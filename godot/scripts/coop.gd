class_name Coop
extends Node
## The second player: joining and leaving, a lost controller, and what their half of the screen
## says. P1 and the shared world stay with `main.gd`.

const NAME := "Elia"
const LOOK := "res://assets/characters/Rogue_Hooded.glb"
## Teal and rust: P2's body, and the chevrons that tell the two apart.
const TINT := Color(0.5, 0.95, 0.9)
const MARKS := [Color(0.95, 0.5, 0.2), Color(0.2, 0.85, 0.8)]
const BESIDE := 1.5
## A campfire this close will do when there is no room beside P1.
const NEAR_FIRE := 15.0

var main: Node3D
var second: Player
## How long a lost controller is waited for, in seconds.
var disconnect_timeout := 60.0

var _lost := false
var _lost_t := 0.0
var _defeat_handled := false
## How long P2 has been watching themselves fall.
var _fallen_t := 0.0
## A player who has left, until the screen has closed over their view.
var _leaving: Array[Player] = []
var _marks := {}
var _pack: Node3D
var _bedroll: Node3D
## True while P1 and P2 overlap at a spawn and must not push each other.
var _overlapping := false

var _ui: CanvasLayer
var _health: Bar
var _stamina: Bar
var _message: Label
var _message_t := 0.0
var _notice: Label
var _sheet: PanelContainer


func _ready() -> void:
	_pack = main._pack_mesh()
	main.add_child(_pack)
	_bedroll = main._bed_mesh(Color(0.16, 0.36, 0.4), 0.1)
	_bedroll.hide()
	main.add_child(_bedroll)


## Those a bandit may go for. P1 if nobody is standing, so there is always someone.
func targets() -> Array[Player]:
	var out: Array[Player] = []
	for p: Player in [main.player, second]:
		if p and not p.safe and main.sim.is_alive(p.actor_id):
			out.append(p)
	if out.is_empty():
		out.append(main.player)
	return out


## Whether someone other than `who` is in play and on their feet.
func partner_standing(who: Player) -> bool:
	return targets().any(func(p): return p != who and main.sim.is_alive(p.actor_id))


func join_prompt() -> String:
	var waiting: int = main.sim.waiting_player()
	if waiting == 0:
		return "Press Options to join"
	return "%s continues: press Options" % main.sim.player_name(waiting)


## A button on a controller nobody holds.
func on_spare_pressed(_device: int) -> void:
	if not second:
		main.hud.flash(join_prompt())


## Brings P2 in on pad `device`, beside P1.
func join(device: int) -> void:
	if second:
		return
	var actor: int = main.sim.add_player(NAME)
	# Saved dead: they pay for it now, with the pack left where they fell.
	var fallen: bool = not main.sim.is_alive(actor)
	if fallen:
		main.sim.defeat_for(actor)
	var input := PlayerInput.new(1, PlayerInput.JOYPAD)
	input.bind_pad(device, Input.get_joy_guid(device) if device in Input.get_connected_joypads() else "")
	second = Player.new()
	second.name = "SecondPlayer"
	second.sim = main.sim
	second.actor_id = actor
	second.input = input
	second.look_model = LOOK
	second.tint = TINT
	var spot := spawn_spot()
	# Placed before it enters the tree: a body that starts at the origin and then moves shoves
	# or carries off a player standing there.
	second.position = spot
	main.add_child(second)
	keep_apart()
	main.sound.follow_partner(second)
	second.hurt.connect(_on_hurt)
	main.sim.set_position(actor, spot)
	main.players.append(second)
	main.router.add_source(input)
	for v: Villager in main.villagers:
		v.partner = second
	main.split_screen.split(second)
	_make_ui()
	main.hud.notice_slot = 0
	_mark(main.player, MARKS[0])
	_mark(second, MARKS[1])
	_lost = false
	_defeat_handled = false
	_fallen_t = 0.0
	main.hud.flash("%s joins." % main.sim.player_name(actor))
	if fallen:
		flash("You come to. Your pouch is empty and your pack lies where you fell.")


## Takes P2 out, keeping their character for next time. P1 carries on undisturbed.
func leave() -> void:
	if not second:
		return
	main.close_talk(second)
	if not _lost:
		main.sim.set_position(second.actor_id, second.global_position)
		main.sim.remove_player(second.actor_id)
	var name_: String = main.sim.player_name(second.actor_id)
	main.router.remove_source(second.input)
	main.players.erase(second)
	main.split_screen.unsplit()
	if _overlapping:
		main.player.remove_collision_exception_with(second)
		_overlapping = false
	second.controls_enabled = false
	second.hide()
	second.process_mode = Node.PROCESS_MODE_DISABLED
	_leaving.append(second)
	second = null
	_lost = false
	_ui.queue_free()
	_ui = null
	_sheet = null
	main.hud.notice_slot = -1
	main.hud.flash("%s leaves." % name_)


## 1.5 m beside P1 on open ground, else by the last campfire if it is near, else on P1's own spot.
func spawn_spot() -> Vector3:
	var at: Vector3 = main.player.global_position
	var spot: Variant = _open_ground(at)
	if spot != null:
		return spot
	var fires: PackedVector3Array = main.sim.fires()
	if not fires.is_empty() and fires[-1].distance_to(at) <= NEAR_FIRE:
		spot = _open_ground(fires[-1])
		if spot != null:
			return spot
	return at


## A place to stand 1.5 m from `from` with nothing in the way, or null.
func _open_ground(from: Vector3) -> Variant:
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var mine: Array[RID] = [main.player.get_rid()]
	if second and second.is_inside_tree():
		mine.append(second.get_rid())
	var ahead: Vector3 = main.player._camera_forward()
	var right := ahead.cross(Vector3.UP)
	var body := CapsuleShape3D.new()
	body.radius = 0.4
	body.height = 1.8
	for dir: Vector3 in [right, -right, -ahead, ahead, (right - ahead).normalized(), (-right - ahead).normalized()]:
		var over := from + dir * BESIDE
		var down := PhysicsRayQueryParameters3D.create(over + Vector3.UP * 1.2, over + Vector3.DOWN * 1.5, 1, mine)
		var floor_ := space.intersect_ray(down)
		# Not off a ledge, onto a steep bank or into the river.
		if floor_.is_empty() or floor_.normal.y < cos(deg_to_rad(40.0)) or floor_.position.y < -0.3:
			continue
		var ground: Vector3 = floor_.position
		var room := PhysicsShapeQueryParameters3D.new()
		room.shape = body
		room.transform.origin = ground + Vector3.UP * 1.1
		room.collision_mask = 1 | 2
		room.exclude = mine
		if not space.intersect_shape(room, 1).is_empty():
			continue
		var path := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 0.9, ground + Vector3.UP * 0.9, 1 | 2, mine)
		if not space.intersect_ray(path).is_empty():
			continue
		return ground + Vector3.UP * 0.05
	return null


## If one of them has been put on the other, lets the two walk apart before they collide again.
func keep_apart() -> void:
	if not second or _overlapping or not _overlap():
		return
	_overlapping = true
	main.player.add_collision_exception_with(second)


## Whether the two bodies are in each other's space. Height counts apart from the ground gap, as
## a capsule is far taller than it is wide.
func _overlap() -> bool:
	var gap: Vector3 = second.global_position - main.player.global_position
	return Vector2(gap.x, gap.z).length() < 0.8 and absf(gap.y) < 1.8


## Ahead of a save.
func write_position() -> void:
	if second and not _lost:
		main.sim.set_position(second.actor_id, second.global_position)


## The sim is new after a load. A P2 in play comes back as saved; if the save has none, they start
## afresh beside P1.
func after_load() -> void:
	if not second:
		return
	main.close_talk(second)
	var saved: bool = main.sim.waiting_player() != 0
	var actor: int = main.sim.add_player(NAME)
	second.actor_id = actor
	second.recover()
	second.global_position = main.open_spot(main.sim.position(actor)) if saved else spawn_spot()
	main.sim.set_position(actor, second.global_position)
	keep_apart()
	_defeat_handled = false
	if not main.sim.is_alive(actor):
		_on_defeated()
	if _lost:
		main.sim.remove_player(actor)


func loaded_text() -> String:
	var waiting: int = main.sim.waiting_player()
	if second or waiting == 0:
		return "Loaded."
	return "Loaded. %s continues: press Options on a second controller." % main.sim.player_name(waiting)


func _on_defeated() -> void:
	if _defeat_handled or not second:
		return
	_defeat_handled = true
	_close_sheet()
	main.close_talk(second)
	var before: String = main.sim.clock_text()
	var alone := not partner_standing(second)
	main.sim.defeat_for(second.actor_id)
	if alone:
		main.scatter_bandits()
	var fires: PackedVector3Array = main.sim.fires()
	var wake: Vector3 = main.wake_spot(fires[0], second) if fires.size() > 0 else spawn_spot()
	second.recover()
	second.global_position = wake
	main.sim.set_position(second.actor_id, wake)
	keep_apart()
	var when := " six hours later" if main.sim.clock_text() != before else ""
	flash("You come to%s. Your pouch is empty and your pack lies where you fell." % when)


func _on_hurt(result: String) -> void:
	if result != "dodged" and result != "block" and not result.begins_with("parry"):
		main.close_talk(second)


func _physics_process(delta: float) -> void:
	if not second:
		return
	if _overlapping and not _overlap():
		main.player.remove_collision_exception_with(second)
		_overlapping = false
	if second.input.lost:
		if not _lost:
			_go_still()
		_lost_t += delta
		if _lost_t >= disconnect_timeout:
			leave()
		return
	if _lost:
		_come_back()
	main.sim.set_position(second.actor_id, second.global_position)
	if main.sim.is_alive(second.actor_id):
		_defeat_handled = false
		_fallen_t = 0.0
	elif not _defeat_handled:
		# As for P1: they watch themselves fall before waking, whatever killed them.
		if _fallen_t == 0.0:
			_close_sheet()
			main.close_talk(second)
		second.fall()
		_fallen_t += delta
		if _fallen_t >= main.DEFEAT_S:
			_on_defeated()


## A lost controller: they stand where they are, and nothing in the world touches them.
func _go_still() -> void:
	_lost = true
	_lost_t = 0.0
	_close_sheet()
	main.close_talk(second)
	second.controls_enabled = false
	second.safe = true
	main.sim.set_position(second.actor_id, second.global_position)
	main.sim.remove_player(second.actor_id)


func _come_back() -> void:
	_lost = false
	main.sim.add_player(NAME)
	second.safe = false
	second.controls_enabled = true


func _unhandled_input(event: InputEvent) -> void:
	if not second or _lost:
		return
	var input := second.input
	if _sheet and _sheet.visible:
		if input.event_pressed(event, "jump"):
			get_viewport().set_input_as_handled()
			leave()
		elif input.is_cancel(event):
			get_viewport().set_input_as_handled()
			_close_sheet()
		return
	# The fallen may not eat, build or open anything.
	if not second.controls_enabled or not input.accepts(event) or not main.sim.is_alive(second.actor_id):
		return
	if input.event_pressed(event, "system"):
		second.controls_enabled = false
		_sheet.show()
	elif input.event_pressed(event, "interact"):
		main.interact(second)
	elif input.event_pressed(event, "eat"):
		main.eat(main.sim.best_food_for(second.actor_id), "Nothing fit to eat within reach.", second)
	elif input.event_pressed(event, "drink"):
		main.drink(second)
	elif input.event_pressed(event, "build_fire"):
		var built: bool = main._set_down(main.sim.build_fire_for.bind(second.actor_id), second)
		flash("You build a fire." if built else "A fire takes two firewood, within reach.")
	elif input.event_pressed(event, "drop_pack"):
		if not main.drop_pack(second) and not main.take_pack(second):
			flash("Your pack is out of reach.")
	else:
		for action: String in ["inventory", "journal", "rest"]:
			if input.event_pressed(event, action):
				flash("Only the first player can open that for now.")


func _close_sheet() -> void:
	if _sheet and _sheet.visible:
		_sheet.hide()
		second.controls_enabled = true


## Says `text` in P2's half.
func flash(text: String) -> void:
	if _message:
		_message.text = text
		_message_t = 5.0


## What P2's half says just now, "" if nothing.
func message_text() -> String:
	return _message.text if _message and _message.visible else ""


func notice_text() -> String:
	return _notice.text if _notice else ""


func sheet_open() -> bool:
	return _sheet != null and _sheet.visible


func _make_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.name = "SecondUi"
	main.split_screen.view(1).get_child(0).add_child(_ui)

	var foot := VBoxContainer.new()
	foot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	foot.offset_left = 16
	foot.offset_right = -16
	foot.offset_bottom = -16
	foot.alignment = BoxContainer.ALIGNMENT_END
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(foot)
	_message = _label(foot, 22)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message_t = 0.0
	_health = Bar.make(Vector2(300, 18), Color(0.72, 0.16, 0.13))
	_stamina = Bar.make(Vector2(300, 12), Color(0.35, 0.62, 0.25))
	for bar: Bar in [_health, _stamina]:
		bar.size_flags_horizontal = Control.SIZE_SHRINK_END
		foot.add_child(bar)

	_notice = _label(_ui, 30)
	_notice.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_sheet = PanelContainer.new()
	_sheet.set_anchors_preset(Control.PRESET_CENTER)
	_sheet.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_sheet.grow_vertical = Control.GROW_DIRECTION_BOTH
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.08, 0.07, 0.06, 0.93)
	back.set_content_margin_all(18)
	back.set_corner_radius_all(8)
	_sheet.add_theme_stylebox_override("panel", back)
	_ui.add_child(_sheet)
	var box := VBoxContainer.new()
	_sheet.add_child(box)
	_label(box, 24).text = "%s's menu" % NAME
	_label(box, 20).text = "%s: Leave co-op" % Glyphs.button(JOY_BUTTON_A)
	_label(box, 20).text = "%s: Back" % Glyphs.button(JOY_BUTTON_B)
	_sheet.hide()


func _label(parent: Node, font_size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	parent.add_child(l)
	return l


## A small chevron over a head, shown only while the screen is split.
func _mark(player: Player, colour: Color) -> void:
	if is_instance_valid(_marks.get(player)):
		return
	var cone := CylinderMesh.new()
	cone.top_radius = 0.13
	cone.bottom_radius = 0.0
	cone.height = 0.18
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mark := MeshInstance3D.new()
	mark.name = "Chevron"
	mark.mesh = cone
	mark.material_override = mat
	mark.position.y = 2.25
	player.add_child(mark)
	_marks[player] = mark


## Draws what P2 has left lying, also while they are away.
func sync_world() -> void:
	var actor: int = second.actor_id if second else main.sim.waiting_player()
	var dropped: PackedVector3Array = main.sim.dropped_pack_for(actor)
	_pack.visible = dropped.size() > 0
	if _pack.visible:
		_pack.global_position = dropped[0]
	var bedroll: PackedVector3Array = main.sim.bedroll_for(actor)
	_bedroll.visible = bedroll.size() > 0
	if _bedroll.visible:
		_bedroll.global_position = bedroll[0]


func _process(delta: float) -> void:
	for gone: Player in _leaving.duplicate():
		if not main.split_screen.holds(gone):
			_leaving.erase(gone)
			gone.queue_free()
	for p in _marks.keys():
		if not is_instance_valid(p):
			_marks.erase(p)
		else:
			_marks[p].visible = main.split_screen.is_split()
	if not second:
		return
	_message_t -= delta
	_message.visible = _message_t > 0.0
	_notice.text = main.router.notice(1)
	var v: PackedFloat32Array = main.sim.vitals(second.actor_id)
	if v.size() >= 7:
		_health.set_values(v[0] / v[2], v[1] / v[2])
		_stamina.set_values(v[3] / v[5], v[4] / v[5])
