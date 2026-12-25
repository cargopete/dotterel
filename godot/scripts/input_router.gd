class_name InputRouter
extends Node
## Shares the pads out among the players' sources in the order they connect.

## Options or Cross on a pad that belongs to nobody.
signal join_requested(device: int)
## Any other button on such a pad.
signal spare_pressed(device: int)

## What each slot presses to say a pad is theirs, when two are waiting and it could be either's:
## left for player 1, right for player 2.
const CLAIMS := [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]

## The waiting players have been asked to claim their pads.
var _claiming := false

var sources: Array[PlayerInput] = []


func _ready() -> void:
	# A pad comes back while the game is paused for it.
	process_mode = Node.PROCESS_MODE_ALWAYS
	PlayerInput.pads.clear()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	for id in Input.get_connected_joypads():
		_on_joy_connection_changed(id, true)


func add_source(source: PlayerInput) -> void:
	sources.append(source)
	_share_out()


## Lets `source`'s pad go spare.
func remove_source(source: PlayerInput) -> void:
	sources.erase(source)
	_share_out()


## The source that takes `event`, or null.
func source_for(event: InputEvent) -> PlayerInput:
	for source in sources:
		if source.accepts(event):
			return source
	return null


## One line for each player waiting on a pad, or for the one in `slot` alone.
func notice(slot := -1) -> String:
	var lines := PackedStringArray()
	var spare := PlayerInput.pads.any(func(id): return not _held(id))
	for source in sources:
		if not source.lost or not slot in [-1, source.slot]:
			continue
		if _claiming and spare:
			lines.append("Player %d: press %s on your controller" % [source.slot + 1, Glyphs.button(CLAIMS[source.slot])])
		elif source.last_used == PlayerInput.JOYPAD:
			lines.append("Reconnect controller %d" % (source.slot + 1))
	return "\n".join(lines)


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed and not source_for(event):
		var guid := _guid(event.device)
		var tied := _tied(guid)
		if not tied.is_empty():
			# Nothing but a claim does anything: not even Options asks to join.
			for source in tied:
				if event.button_index == CLAIMS[source.slot]:
					source.bind_pad(event.device, guid)
					source.last_used = PlayerInput.JOYPAD
			get_viewport().set_input_as_handled()
			return
		var waiting := _give(event.device, func(s): return s.lost)
		if waiting:
			# The press only takes the pad over.
			waiting.last_used = PlayerInput.JOYPAD
			get_viewport().set_input_as_handled()
		elif event.button_index in [JOY_BUTTON_START, JOY_BUTTON_A]:
			join_requested.emit(event.device)
			# The press only joins.
			get_viewport().set_input_as_handled()
		else:
			spare_pressed.emit(event.device)
		return
	for source in sources:
		source.note(event)


func _on_joy_connection_changed(id: int, connected: bool) -> void:
	if connected:
		if not id in PlayerInput.pads:
			PlayerInput.pads.append(id)
			# A pad that has just arrived is what a player who lost one is waiting for. With two
			# waiting for the same model there is no telling whose it is, so they are asked.
			if _tied(_guid(id)).is_empty():
				_give(id, func(_s): return true)
			else:
				_claiming = true
	else:
		PlayerInput.pads.erase(id)
		for source in sources:
			if source.device == id:
				source.unbind_pad()
				# A first loss is a fresh start.
				if sources.filter(func(s): return s.lost).size() == 1:
					_claiming = false


## Gives each spare pad to a player who has none. One who lost theirs is left waiting for it.
func _share_out() -> void:
	for id in PlayerInput.pads:
		_give(id, func(s): return not s.lost)


## Binds pad `id`, if nobody holds it, to a player without one for whom `takes` is true: one who
## lost the same model first, then any who lost one. Returns that player, or null.
func _give(id: int, takes: Callable) -> PlayerInput:
	if _held(id):
		return null
	var guid := _guid(id)
	var best: PlayerInput = null
	for source in sources:
		if source.device >= 0 or not takes.call(source):
			continue
		if not best or _claim(source, guid) > _claim(best, guid):
			best = source
	if best:
		best.bind_pad(id, guid)
	return best


## The players waiting on a pad that `guid` cannot choose between; empty unless two or more.
func _tied(guid: String) -> Array[PlayerInput]:
	var out: Array[PlayerInput] = []
	var most := 0
	for source in sources:
		var claim := _claim(source, guid)
		if claim > most:
			most = claim
			out.clear()
		if claim == most and claim > 0:
			out.append(source)
	if out.size() < 2:
		out.clear()
	return out


func _held(id: int) -> bool:
	return sources.any(func(s): return s.device == id)


## Asking about an id the engine does not know logs an error.
func _guid(id: int) -> String:
	return Input.get_joy_guid(id) if id in Input.get_connected_joypads() else ""


func _claim(source: PlayerInput, guid: String) -> int:
	if not source.lost:
		return 0
	return 2 if source.joy_guid == guid else 1
