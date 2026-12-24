class_name InputRouter
extends Node
## Shares the pads out among the players' sources in the order they connect.

## Options or Cross on a pad that belongs to nobody.
signal join_requested(device: int)

var sources: Array[PlayerInput] = []


func _ready() -> void:
	PlayerInput.pads.clear()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	for id in Input.get_connected_joypads():
		_on_joy_connection_changed(id, true)


func add_source(source: PlayerInput) -> void:
	sources.append(source)
	_share_out()


## The source that takes `event`, or null.
func source_for(event: InputEvent) -> PlayerInput:
	for source in sources:
		if source.accepts(event):
			return source
	return null


## One line for each player waiting on a pad.
func notice() -> String:
	var lines := PackedStringArray()
	for source in sources:
		if source.lost and source.last_used == PlayerInput.JOYPAD:
			lines.append("Reconnect controller %d" % (source.slot + 1))
	return "\n".join(lines)


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed and not source_for(event):
		if event.button_index in [JOY_BUTTON_START, JOY_BUTTON_A]:
			join_requested.emit(event.device)
		return
	for source in sources:
		source.note(event)


func _on_joy_connection_changed(id: int, connected: bool) -> void:
	if connected:
		if not id in PlayerInput.pads:
			PlayerInput.pads.append(id)
	else:
		PlayerInput.pads.erase(id)
		for source in sources:
			if source.device == id:
				source.unbind_pad()
	_share_out()


## Gives each spare pad to a player who lost one (the same model first), else to the first without.
func _share_out() -> void:
	for id in PlayerInput.pads:
		if sources.any(func(s): return s.device == id):
			continue
		# Asking about an id the engine does not know logs an error.
		var guid := Input.get_joy_guid(id) if id in Input.get_connected_joypads() else ""
		var best: PlayerInput = null
		for source in sources:
			if source.device >= 0:
				continue
			if not best or _claim(source, guid) > _claim(best, guid):
				best = source
		if best:
			best.bind_pad(id, guid)


func _claim(source: PlayerInput, guid: String) -> int:
	if not source.lost:
		return 0
	return 2 if source.joy_guid == guid else 1
