class_name SplitScreen
extends CanvasLayer
## Draws the world through one SubViewport per player, side by side. With one player the first
## view fills the screen. The root viewport has no camera of its own, so nothing is rendered
## twice. A test or tool that makes a camera current in the root viewport gets the whole screen.

const DIVIDER := 4
const SLIDE_TIME := 0.4

var sound: Soundscape
## One view above the other instead of side by side.
var stacked := false:
	set(value):
		stacked = value
		if _box:
			_box.vertical = value

var _backdrop: ColorRect
var _views: Array[SubViewportContainer] = []
var _players: Array[Player] = [null, null]
var _split := false
var _box: BoxContainer
## How far the second view has slid in: 0 is one player, 1 is half the screen.
var _slide := 0.0
## The second player that `--split-debug` makes, to be freed again.
var _stand_in: Player


func _init() -> void:
	name = "SplitRoot"
	layer = 0


func _ready() -> void:
	_backdrop = ColorRect.new()
	_backdrop.color = Color.BLACK
	_fill(_backdrop)
	var box := BoxContainer.new()
	_box = box
	box.vertical = stacked
	box.name = "SplitBox"
	box.add_theme_constant_override("separation", DIVIDER)
	_fill(box)
	for i in 2:
		_views.append(_make_view(box, "P%dView" % (i + 1)))
	_views[1].hide()
	# One listener, in the first view; the second stays deaf.
	_viewport(0).audio_listener_enable_3d = true


## Gives the first view to `player`.
func follow(player: Player) -> void:
	_players[0] = player
	player.mount_camera(_viewport(0))
	sound.listen_from(_viewport(0))
	sound.set_views([player.camera()], 0.0)


## Slides in a second view that follows `second`.
func split(second: Player) -> void:
	if _split:
		return
	if _players[1] and _players[1] != second:
		_drop_second()
	_players[1] = second
	second.mount_camera(_viewport(1))
	_players[0].camera_ignores(second, true)
	second.camera_ignores(_players[0], true)
	_split = true
	_views[1].show()
	_viewport(1).render_target_update_mode = SubViewport.UPDATE_ALWAYS


## Slides the second view away. It is let go of once it is off the screen, so do not free it
## before then.
func unsplit() -> void:
	_split = false


func is_split() -> bool:
	return _split


## Whether a view still carries `player`'s camera.
func holds(player: Player) -> bool:
	return _players.has(player)


func view(i: int) -> SubViewportContainer:
	return _views[i]


## Splits with a stand-in second player, or puts the screen back. For testing until there is a
## real second player.
func toggle_debug() -> void:
	if _split:
		unsplit()
		return
	if not is_instance_valid(_stand_in):
		var first := _players[0]
		_stand_in = Player.new()
		_stand_in.name = "StandIn"
		_stand_in.sim = first.sim
		_stand_in.controls_enabled = false
		# Placed before it enters the tree: a body that starts at the origin and then moves
		# carries off a player standing there.
		_stand_in.position = first.global_position + Vector3(2.0, 0.5, 0.0)
		get_parent().add_child(_stand_in)
	split(_stand_in)


func _process(delta: float) -> void:
	var rooted := get_viewport().get_camera_3d()
	# Godot makes any camera current in a viewport that has none: a player's who has yet to join
	# or has left, or one picked when another camera there goes. None of those takes the screen.
	if rooted and rooted.has_meta(Player.CAMERA_MARK):
		rooted.clear_current(false)
		rooted = null
	var taken := rooted != null
	if visible == taken:
		visible = not taken
		_viewport(0).audio_listener_enable_3d = not taken
	_slide = move_toward(_slide, 1.0 if _split else 0.0, delta / SLIDE_TIME)
	var share := smoothstep(0.0, 1.0, _slide) * 0.5
	_views[0].size_flags_stretch_ratio = 1.0 - share
	# A ratio of zero is not allowed to be exact: the container would divide by it.
	_views[1].size_flags_stretch_ratio = maxf(share, 0.001)
	if not _split and _slide == 0.0 and _views[1].visible:
		_drop_second()
	var cameras: Array[Camera3D] = [_players[0].camera()]
	if _players[1]:
		cameras.append(_players[1].camera())
	sound.set_views(cameras, _slide)


func _drop_second() -> void:
	_views[1].hide()
	_viewport(1).render_target_update_mode = SubViewport.UPDATE_DISABLED
	var second := _players[1]
	_players[1] = null
	if is_instance_valid(second):
		_players[0].camera_ignores(second, false)
		second.camera_ignores(_players[0], false)
		second.unmount_camera()
		if second == _stand_in:
			second.queue_free()
			_stand_in = null


func _viewport(i: int) -> SubViewport:
	return _views[i].get_child(0)


func _fill(control: Control) -> void:
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# The mouse belongs to the game underneath, not to these.
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(control)


func _make_view(box: BoxContainer, view_name: String) -> SubViewportContainer:
	var container := SubViewportContainer.new()
	container.name = view_name
	container.stretch = true
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var root := get_tree().root
	var viewport := SubViewport.new()
	viewport.world_3d = root.world_3d
	viewport.own_world_3d = false
	viewport.handle_input_locally = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# Drawn the way the root viewport would draw it.
	viewport.msaa_3d = root.msaa_3d
	viewport.screen_space_aa = root.screen_space_aa
	viewport.use_taa = root.use_taa
	viewport.use_debanding = root.use_debanding
	viewport.scaling_3d_mode = root.scaling_3d_mode
	viewport.scaling_3d_scale = root.scaling_3d_scale
	viewport.mesh_lod_threshold = root.mesh_lod_threshold
	viewport.anisotropic_filtering_level = root.anisotropic_filtering_level
	viewport.positional_shadow_atlas_size = root.positional_shadow_atlas_size
	container.add_child(viewport)
	box.add_child(container)
	return container
