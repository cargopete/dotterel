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
## A joypad id that no controller is given.
const NO_PAD := 1000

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
## Those lying downed, whose panels have been shut and fall played.
var _down := {}

## P2's own, while they are in.
var hud: Hud
var inventory_panel: InventoryPanel
var journal_panel: JournalPanel
var map_panel: MapPanel
var cook_menu: CookMenu
var rest_menu: RestMenu
var dialogue_panel: DialoguePanel
var rest_ask: RestAsk
## Each one's conversation as the other sees it: P1's half first.
var mirrors: Array[DialogueMirror] = []
## The pad bindings of Godot's `ui_*` actions, each with the pad it answered to begin with.
var _ui_pads := {}


func _ready() -> void:
	_pack = main._pack_mesh()
	main.add_child(_pack)
	_bedroll = main._bed_mesh(Color(0.16, 0.36, 0.4), 0.1)
	_bedroll.hide()
	main.add_child(_bedroll)


## Whether `who`, at no health, lies waiting for their partner rather than being defeated.
func go_down(who: Player) -> bool:
	var actor := who.actor_id
	if main.sim.is_alive(actor) or not (main.sim.go_down(actor) or main.sim.is_downed(actor)):
		_down.erase(who)
		return false
	if not _down.has(who):
		_down[who] = true
		if who == main.player:
			main._close_panels()
		else:
			_close_panels()
			main.close_talk(who)
		who.fall()
	return true


## The downed partner `who` could get up from where they stand, or null.
func downed_beside(who: Player) -> Player:
	for p: Player in [main.player, second]:
		if p and p != who and main.sim.can_revive(who.actor_id, p.actor_id):
			return p
	return null


## Holding the interact button beside a downed partner gets them up.
func _revive(delta: float) -> void:
	for fallen: Player in [main.player, second]:
		if not main.sim.is_downed(fallen.actor_id):
			continue
		var by: Player = second if fallen == main.player else main.player
		var holding: bool = by.controls_enabled and not by.dodging() and by.input.pressed("interact")
		if main.sim.hold_revive(by.actor_id, fallen.actor_id, holding, delta):
			_down.erase(fallen)
			fallen.recover()
			var saved: String = main.sim.player_name(fallen.actor_id)
			main.hud.flash("%s is back up." % saved)
			flash("%s is back up." % saved)


## What the half of `who` says while either of them is down, "" otherwise.
func down_text(who: Player) -> String:
	if not second:
		return ""
	for p: Player in [main.player, second]:
		var left: float = main.sim.bleed_left(p.actor_id)
		if left <= 0.0:
			continue
		var other: Player = second if p == main.player else main.player
		var held: float = main.sim.revive_progress(p.actor_id)
		var mine := p == who
		var first := "%s down   %d s" % ["You are" if mine else "%s is" % main.sim.player_name(p.actor_id), ceili(left)]
		var then: String
		# Whichever of the two is down, nobody can revive without P2's pad.
		if _lost:
			then = "Waiting for %s's controller" % NAME
		elif held > 0.0:
			then = "Getting up %d%%" % (held * 100.0) if mine else "Reviving %d%%" % (held * 100.0)
		elif not mine:
			then = "Hold %s beside them to revive" % Glyphs.label("interact", who.input)
		else:
			then = "%s can revive you" % main.sim.player_name(other.actor_id)
		return first + "\n" + then
	return ""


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
	if second or get_tree().paused:
		return
	var actor: int = main.sim.add_player(NAME)
	# Saved dead: they pay for it now, with the pack left where they fell.
	var fallen: bool = not main.sim.is_alive(actor) and not main.sim.is_downed(actor)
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
	second.on_far_bank = main._is_far_bank(spot)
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
	_down.erase(second)
	main.hud.down_line = down_text.bind(main.player)
	hud.down_line = down_text.bind(second)
	main.hud.flash("%s joins." % main.sim.player_name(actor))
	if fallen:
		flash("You come to. Your pouch is empty and your pack lies where you fell.")


## Takes P2 out, keeping their character for next time. P1 carries on undisturbed.
func leave() -> void:
	if not second:
		return
	_close_panels()
	main.close_talk(second)
	if not _lost:
		main.sim.set_position(second.actor_id, second.global_position)
		main.sim.remove_player(second.actor_id)
	else:
		# No longer expected back, so a downed P1 is not kept waiting.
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
	for node: Node in [hud, inventory_panel, journal_panel, map_panel, cook_menu, rest_menu, rest_ask, dialogue_panel]:
		node.queue_free()
	for mirror in mirrors:
		main.hud.menus.erase(mirror)
		mirror.hide()
		mirror.queue_free()
	mirrors.clear()
	main.hud.mirror = null
	hud = null
	inventory_panel = null
	journal_panel = null
	map_panel = null
	cook_menu = null
	rest_menu = null
	dialogue_panel = null
	rest_ask = null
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
	# The load has stood everyone up; whoever it has down is laid down again.
	_down.clear()
	if not second:
		return
	_close_panels()
	main.close_talk(second)
	var saved: bool = main.sim.waiting_player() != 0
	var actor: int = main.sim.add_player(NAME)
	second.actor_id = actor
	second.recover()
	second.global_position = main.open_spot(main.sim.position(actor)) if saved else spawn_spot()
	main.sim.set_position(actor, second.global_position)
	second.on_far_bank = main._is_far_bank(second.global_position)
	keep_apart()
	_defeat_handled = false
	_fallen_t = 0.0
	if not main.sim.is_alive(actor) and not main.sim.is_downed(actor):
		_on_defeated()
	if _lost:
		# Lay them down here: `_physics_process` leaves them alone until the pad is back.
		go_down(second)
		main.sim.lose_player(actor)


func loaded_text() -> String:
	var waiting: int = main.sim.waiting_player()
	if second or waiting == 0:
		return "Loaded."
	return "Loaded. %s continues: press Options on a second controller." % main.sim.player_name(waiting)


func _on_defeated() -> void:
	if _defeat_handled or not second:
		return
	_defeat_handled = true
	_close_panels()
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
	second.on_far_bank = main._is_far_bank(wake)
	main.sim.set_position(second.actor_id, wake)
	keep_apart()
	var when := " six hours later" if main.sim.clock_text() != before else ""
	flash("You come to%s. Your pouch is empty and your pack lies where you fell." % when)


## As for P1: a blow that lands shuts whatever is open and gives back the controls.
func _on_hurt(result: String) -> void:
	if result != "dodged" and result != "block" and not result.begins_with("parry"):
		main.close_talk(second)
		inventory_panel.close()
		map_panel.close()
		cook_menu.close()
		rest_menu.close()
		rest_ask.close()


func _physics_process(delta: float) -> void:
	if not second:
		return
	if _overlapping and not _overlap():
		main.player.remove_collision_exception_with(second)
		_overlapping = false
	if wait_for_pad(delta):
		return
	main.sim.set_position(second.actor_id, second.global_position)
	_revive(delta)
	if main.sim.is_alive(second.actor_id):
		_defeat_handled = false
		_fallen_t = 0.0
	elif go_down(second):
		_fallen_t = delta
	elif not _defeat_handled:
		# As for P1: they watch themselves fall before waking, whatever killed them.
		if _fallen_t == 0.0:
			# Cold and hunger kill without a blow: a panel left open would let the fallen eat.
			_close_panels()
			main.close_talk(second)
		second.fall()
		_fallen_t += delta
		if _fallen_t >= main.DEFEAT_S:
			_on_defeated()


## Waits out P2's lost controller, or takes it back up. True while it is gone. The pause menu calls
## this too, so the wait is no longer with the game stopped.
func wait_for_pad(delta: float) -> bool:
	if not second:
		return false
	if second.input.lost:
		if not _lost:
			_go_still()
		_lost_t += delta
		if _lost_t >= disconnect_timeout:
			leave()
		return true
	if _lost:
		_come_back()
	return false


## A lost controller: they stand where they are, and nothing in the world touches them.
func _go_still() -> void:
	_lost = true
	_lost_t = 0.0
	_close_panels()
	main.close_talk(second)
	second.controls_enabled = false
	second.safe = true
	main.sim.set_position(second.actor_id, second.global_position)
	main.sim.lose_player(second.actor_id)


func _come_back() -> void:
	_lost = false
	main.sim.add_player(NAME)
	second.safe = false
	second.controls_enabled = true


func _unhandled_input(event: InputEvent) -> void:
	if not second or _lost:
		return
	var input := second.input
	# The fallen may not eat, build or open anything.
	if not second.controls_enabled or not input.accepts(event) or not main.sim.is_alive(second.actor_id):
		return
	if input.event_pressed(event, "interact"):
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
	elif input.event_pressed(event, "rest"):
		main.open_rest(second)


func _close_panels() -> void:
	if inventory_panel:
		for panel: CanvasLayer in [inventory_panel, journal_panel, map_panel, cook_menu, rest_menu, rest_ask]:
			panel.close()
		main.close_talk(second)


## Says `text` in P2's half.
func flash(text: String) -> void:
	if hud:
		hud.flash(text)


## What P2's half says just now, "" if nothing.
func message_text() -> String:
	return hud.message_text() if hud else ""


func notice_text() -> String:
	return hud.notice_text() if hud else ""


## P2's HUD and panels. Children of this node, which sits ahead of the router in the tree, so
## the router still notes each event before a panel takes it.
func _make_ui() -> void:
	hud = Hud.new()
	hud.name = "SecondHud"
	hud.sim = main.sim
	hud.player = second
	hud.screen = main.split_screen
	hud.router = main.router
	hud.notice_slot = 1
	hud.guest = true
	hud.bandits = func(): return main.bandits
	hud.prompt = main.prompt.bind(second)
	hud.partner = main.other_player.bind(second)
	add_child(hud)
	main.setup_hud_map(hud, second)
	inventory_panel = main.make_inventory(second, hud)
	inventory_panel.bedroll_requested.connect(main._on_bedroll_used.bind(second))
	add_child(inventory_panel)
	journal_panel = main.make_journal(second, hud)
	add_child(journal_panel)
	map_panel = main.make_map(second, hud)
	add_child(map_panel)
	cook_menu = main.make_cook(second, hud)
	add_child(cook_menu)
	rest_menu = main.make_rest(second, hud)
	add_child(rest_menu)
	rest_ask = main.make_rest_ask(second, hud)
	add_child(rest_ask)
	dialogue_panel = main.make_dialogue(second)
	add_child(dialogue_panel)
	mirrors = [
		_make_mirror(main.player, main.hud, second, dialogue_panel),
		_make_mirror(second, hud, main.player, main.dialogue_panel),
	]


func _make_mirror(viewer: Player, own: Hud, talker: Player, source: DialoguePanel) -> DialogueMirror:
	var mirror := DialogueMirror.new()
	mirror.sim = main.sim
	mirror.screen = main.split_screen
	mirror.viewer = viewer
	mirror.hud = own
	mirror.talker = talker
	mirror.source = source
	own.mirror = mirror
	own.menus.append(mirror)
	add_child(mirror)
	return mirror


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


## Godot's `ui_*` actions answer every pad. While P2 is in they answer P1's alone, so that P2's
## moves nothing P1 has clicked; P2's panels read their pad themselves.
func _bind_ui() -> void:
	if _ui_pads.is_empty():
		for action: StringName in InputMap.get_actions():
			if not action.begins_with("ui_"):
				continue
			for event: InputEvent in InputMap.action_get_events(action):
				if event is InputEventJoypadButton or event is InputEventJoypadMotion:
					_ui_pads[event] = event.device
	# Without a pad of P1's, one that no controller has.
	var mine: int = main.player.input.device if main.player.input.device >= 0 else NO_PAD
	for event: InputEvent in _ui_pads:
		event.device = mine if second else _ui_pads[event]


## The bindings outlive the scene.
func _exit_tree() -> void:
	for event: InputEvent in _ui_pads:
		event.device = _ui_pads[event]


func _process(delta: float) -> void:
	_bind_ui()
	for gone: Player in _leaving.duplicate():
		if not main.split_screen.holds(gone):
			_leaving.erase(gone)
			gone.queue_free()
	for p in _marks.keys():
		if not is_instance_valid(p):
			_marks.erase(p)
		else:
			_marks[p].visible = main.split_screen.is_split()
