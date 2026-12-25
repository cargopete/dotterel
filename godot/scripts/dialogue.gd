class_name Dialogue
extends RefCounted
## One villager's dialogue file, read against the sim's quests and flags. docs/dialogue.md has the
## format. Holds no state: what a villager says follows from the sim, so it survives a save.

var id := ""
var speaker := ""

var _entries: Array = []
var _nodes := {}


## Null, with the reasons pushed as errors, if the file is not sound.
static func load_file(path: String) -> Dialogue:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var problems := validate(data)
	for p in problems:
		push_error("%s: %s" % [path, p])
	if not problems.is_empty():
		return null
	var d := Dialogue.new()
	d.id = data["id"]
	d.speaker = data["name"]
	d._entries = data["entries"]
	d._nodes = data["nodes"]
	return d


static func validate(data: Variant) -> PackedStringArray:
	var out := PackedStringArray()
	if not data is Dictionary or not data.has_all(["id", "name", "entries", "nodes"]):
		out.append("needs id, name, entries and nodes")
		return out
	var nodes: Dictionary = data["nodes"]
	# The last entry has no conditions, so there is always something to say.
	if data["entries"].is_empty() or data["entries"][-1].has("when"):
		out.append("the last entry must have no 'when'")
	for e: Dictionary in data["entries"]:
		_check_keys(e, ["when", "node"], "entry", out)
		_check_conditions(e, out)
		if not nodes.has(e.get("node", "")):
			out.append("entry names a missing node '%s'" % e.get("node", ""))
	for key: String in nodes:
		var node: Dictionary = nodes[key]
		_check_keys(node, ["line", "choices"], key, out)
		if str(node.get("line", "")).is_empty():
			out.append("%s: no line" % key)
		var choices: Array = node.get("choices", [])
		if not choices.any(func(c): return not c.has("when")):
			out.append("%s: needs a choice without 'when'" % key)
		for c: Dictionary in choices:
			_check_keys(c, ["text", "when", "do", "to"], key, out)
			_check_conditions(c, out)
			if str(c.get("text", "")).is_empty():
				out.append("%s: a choice has no text" % key)
			if c.has("to") and not nodes.has(c["to"]):
				out.append("%s: choice leads to a missing node '%s'" % [key, c["to"]])
			for action: Dictionary in c.get("do", []):
				if action.size() != 1 or not (action.has("start_quest") or action.has("set_flag")):
					out.append("%s: unknown action %s" % [key, action])
	return out


static func _check_keys(d: Dictionary, known: Array, where: String, out: PackedStringArray) -> void:
	for k: String in d:
		if not known.has(k):
			out.append("%s: unknown field '%s'" % [where, k])


static func _check_conditions(d: Dictionary, out: PackedStringArray) -> void:
	for c: Dictionary in d.get("when", []):
		var flag := c.has("flag") and c.keys().all(func(k): return k in ["flag", "value"])
		var quest: bool = c.has("quest") and c.size() == 2 and (c.has("state") or c.has("stage"))
		var item: bool = c.has("item") and c.size() == 1
		if not (flag or quest or item):
			out.append("unknown condition %s" % [c])


static func _holds(sim: SimWorld, conditions: Array) -> bool:
	for c: Dictionary in conditions:
		if c.has("flag"):
			if sim.flags().has(c["flag"]) != c.get("value", true):
				return false
		elif c.has("item"):
			if not _carries(sim, c["item"]):
				return false
		elif c.has("state"):
			if sim.quest_state(c["quest"]) != c["state"]:
				return false
		elif sim.quest_stage(c["quest"]) != c["stage"]:
			return false
	return true


## In either player's pockets or worn pack; one left lying, or still owed, is not carried.
static func _carries(sim: SimWorld, item: String) -> bool:
	return sim.carried(item) > 0


## The first entry whose conditions hold, so list the most specific first.
func entry(sim: SimWorld) -> String:
	for e: Dictionary in _entries:
		if _holds(sim, e.get("when", [])):
			return e["node"]
	return ""


func line(node: String) -> String:
	return _nodes[node]["line"]


func choices(sim: SimWorld, node: String) -> Array:
	return _nodes[node]["choices"].filter(func(c): return _holds(sim, c.get("when", [])))


## Does what `choice` says and returns the node it leads to, "" to end the talk. `actor` is who
## picked it; 0 stands for the first player.
func choose(sim: SimWorld, choice: Dictionary, actor := 0) -> String:
	# The reply may have stopped being true since it was put on screen.
	if not _holds(sim, choice.get("when", [])):
		return ""
	for action: Dictionary in choice.get("do", []):
		if action.has("set_flag"):
			sim.report_event_for(actor, "flag", action["set_flag"], 1)
		elif sim.start_quest_for(actor, action["start_quest"]):
			# The conversation that started it counts as talking to this villager.
			sim.report_event_for(actor, "talk", id, 1)
	return choice.get("to", "")
