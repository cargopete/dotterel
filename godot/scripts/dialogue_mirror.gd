class_name DialogueMirror
extends CanvasLayer
## What the partner is hearing and may answer, shown on the other half to read only. It takes no
## controls and hears no presses. Not shown over a panel of the viewer's own, or in their fight.

var sim: SimWorld
var screen: SplitScreen
## Whose half it is on.
var viewer: Player
var hud: Hud
## The partner's conversation, and who they are.
var source: DialoguePanel
var talker: Player

var _panel: PanelContainer
var _title: Label
var _name: Label
var _line: Label
var _replies: VBoxContainer
var _shown := PackedStringArray()


func _ready() -> void:
	layer = 9
	# A lost pad stops the world and shuts its owner's talk: the mirror has to go with it.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel.offset_bottom = -40
	# A half has the bottom-right minimap; the mirror sits to its left.
	_panel.offset_left = -130
	_panel.offset_right = -130
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.08, 0.07, 0.06, 0.75)
	back.set_content_margin_all(14)
	back.set_corner_radius_all(8)
	_panel.add_theme_stylebox_override("panel", back)
	HalfRoot.on(self, screen, viewer.input.slot).add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.custom_minimum_size.x = 440
	_panel.add_child(box)
	_title = _label(box, 17, Color(0.95, 0.75, 0.4))
	_name = _label(box, 16, Color(0.75, 0.72, 0.68))
	_line = _label(box, 19, Color.WHITE)
	_replies = VBoxContainer.new()
	box.add_child(_replies)
	hide()


## The whole of what is shown, "" while hidden.
func text() -> String:
	if not visible:
		return ""
	return "\n".join(PackedStringArray([_title.text, _name.text, _line.text]) + _shown)


## The panel's place on the screen.
func rect() -> Rect2:
	return _panel.get_global_transform() * Rect2(Vector2.ZERO, _panel.size)


## How far up its half the panel reaches, in the half's own units.
func reach() -> float:
	return _panel.size.y - _panel.offset_bottom if visible else 0.0


func _wanted() -> bool:
	return source.visible and viewer.controls_enabled and sim.is_alive(viewer.actor_id) and not hud.in_fight()


func _process(_delta: float) -> void:
	visible = _wanted()
	if not visible:
		return
	_title.text = "%s is talking" % sim.player_name(talker.actor_id)
	_name.text = source.speaker.dialogue.speaker
	_line.text = source.line_text()
	if source.offered == _shown:
		return
	_shown = source.offered.duplicate()
	for old in _replies.get_children():
		_replies.remove_child(old)
		old.queue_free()
	for reply in _shown:
		_label(_replies, 17, Color(0.7, 0.68, 0.64)).text = "-  " + reply


func _label(parent: Node, font_size: int, colour: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", colour)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l
