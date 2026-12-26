class_name Couch
extends Node
## Launch options for playing from the couch, given after `--`. All are off by default.
##   --couch                  no pointer, PlayStation names from the start, asks P2 to join
##   --half-scale=S or S1,S2  3D render scale while the screen is split (0.5 to 1): both halves,
##                            or P1's and P2's
##   --half-shadows=low|off   cheaper sun shadows while the screen is split. There is one sun,
##                            so this is the same for both halves.

const MIN_SCALE := 0.5
const LOW_SHADOW_DISTANCE := 35.0
const SHADOWS := ["low", "off"]

var main: Node3D
## Whether `--couch` was given.
var on := false
var scales: Array[float] = [1.0, 1.0]
## "" leaves the sun as it is.
var shadows := ""

var _cheap := false
var _sun_as_was := {}


## Reads the options out of `args`. A value that makes no sense is warned of and ignored.
func read(args: PackedStringArray) -> void:
	for arg in args:
		var value := arg.get_slice("=", 1)
		if arg == "--couch":
			on = true
		elif arg.begins_with("--half-scale="):
			var parts := value.split(",")
			if parts.size() > 2 or not Array(parts).all(func(p: String): return p.is_valid_float()):
				push_warning("Ignored %s: give one scale, or P1's and P2's, such as 1,0.75." % arg)
				continue
			for i in 2:
				scales[i] = clampf(parts[mini(i, parts.size() - 1)].to_float(), MIN_SCALE, 1.0)
		elif arg.begins_with("--half-shadows="):
			if value in SHADOWS:
				shadows = value
			else:
				push_warning("Ignored %s: give low or off." % arg)


## What P1's HUD asks of the second player, "" once they are in or without `--couch`.
func join_hint() -> String:
	if not on or main.coop.second:
		return ""
	if main.sim.waiting_player() == 0:
		return "Player 2: press Options to join"
	return main.coop.join_prompt()


func _process(_delta: float) -> void:
	var split: bool = main.split_screen.view(1).visible
	if scales != [1.0, 1.0]:
		var full: float = get_tree().root.scaling_3d_scale
		for i in 2:
			var viewport: SubViewport = main.split_screen.view(i).get_child(0)
			viewport.scaling_3d_scale = full * (scales[i] if split else 1.0)
	if shadows != "" and split != _cheap:
		_cheap = split
		_set_sun(split)


func _set_sun(cheap: bool) -> void:
	var sun: DirectionalLight3D = main.day_night.sun
	if not cheap:
		for property: String in _sun_as_was:
			sun.set(property, _sun_as_was[property])
		return
	for property: String in ["shadow_enabled", "directional_shadow_mode", "directional_shadow_max_distance"]:
		_sun_as_was[property] = sun.get(property)
	if shadows == "off":
		sun.shadow_enabled = false
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = minf(LOW_SHADOW_DISTANCE, sun.directional_shadow_max_distance)
