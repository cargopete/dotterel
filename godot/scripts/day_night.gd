class_name DayNight
extends Node
## Lights the world for an hour of the day: the one directional light is the sun by day and the
## moon by night, the sky and ambient light follow, and the village lamps burn from dusk to dawn.

const LAMPS_ON := 17.75
const LAMPS_OFF := 6.25
## Lighting is redone once the hour has moved this far (one game minute).
const STEP_H := 1.0 / 60.0
const MOON_ENERGY := 0.22
const MOON_COLOUR := Color(0.55, 0.66, 0.95)
const NIGHT_AMBIENT := Color(0.22, 0.28, 0.45)
const DOOR_LIGHT_COLOUR := Color(1.0, 0.62, 0.3)

var env: Environment
var sun: DirectionalLight3D
## Parent of the street lamp scenes.
var lanterns: Node3D
## Every village light that is switched at dusk and dawn.
var lamps: Array[OmniLight3D] = []

var _sky_mat: PanoramaSkyMaterial
var _hour := -100.0


func _ready() -> void:
	_sky_mat = env.sky.sky_material
	for found in lanterns.find_children("*", "OmniLight3D", true, false):
		lamps.append(found)
	# A light by each front door, where a building's local +z is its front.
	for h: Array in VillageLayout.HOUSES:
		var front := Vector2(0, VillageLayout.HALF[h[0]].y + 0.6).rotated(-deg_to_rad(h[3]))
		var x: float = h[1] + front.x
		var z: float = h[2] + front.y
		var light := OmniLight3D.new()
		light.light_color = DOOR_LIGHT_COLOUR
		light.light_energy = 1.4
		light.omni_range = 7.0
		light.distance_fade_enabled = true
		light.distance_fade_begin = 60.0
		light.distance_fade_length = 15.0
		add_child(light)
		light.position = Vector3(x, Terrain.height_fn(x, z) + 2.2, z)
		lamps.append(light)


static func lamps_lit(hour: float) -> bool:
	return hour >= LAMPS_ON or hour < LAMPS_OFF


func show_hour(hour: float) -> void:
	if absf(hour - _hour) < STEP_H:
		return
	_hour = hour
	for l in lamps:
		l.visible = lamps_lit(hour)

	# Sun up at 06:00, down at 18:00. Low sun is warm; the light only fades close to the horizon,
	# where it hands over to the moon on the opposite path.
	var angle := (hour - 6.0) / 12.0 * PI
	var height := sin(angle)
	var daylight := clampf(height * 2.5, 0.0, 1.0)
	var glow := 1.0 - clampf(height * 1.8, 0.0, 1.0)
	# Twilight keeps some light in the sky for a while after sunset and before sunrise.
	var sky := smoothstep(-0.3, 0.35, height)
	# Mornings run pink, evenings amber.
	var dawn := hour < 12.0
	var low_sun := Color(1.0, 0.68, 0.6) if dawn else Color(1.0, 0.72, 0.45)
	var low_fog := Color(0.86, 0.7, 0.72) if dawn else Color(0.88, 0.76, 0.64)
	var up := height >= 0.0
	var path := angle if up else fposmod(angle, PI)
	sun.rotation = Vector3(-clampf(path, 0.2 if not up else 0.05, PI - (0.2 if not up else 0.05)), -0.6, 0)
	if up:
		sun.light_energy = 1.5 * daylight
		sun.light_color = Color(1.0, 0.95, 0.88).lerp(low_sun, glow)
	else:
		sun.light_energy = MOON_ENERGY * clampf(-height * 4.0, 0.0, 1.0)
		sun.light_color = MOON_COLOUR

	_sky_mat.energy_multiplier = lerpf(0.05, 1.0, sky)
	# By night the sky is too dark to see by, so a flat blue floor takes over the ambient light.
	env.ambient_light_color = NIGHT_AMBIENT
	env.ambient_light_sky_contribution = sky
	env.ambient_light_energy = lerpf(0.7, 1.0, sky)

	var day_fog := Color(0.72, 0.78, 0.82).lerp(low_fog, glow)
	env.fog_light_color = Color(0.05, 0.06, 0.1).lerp(day_fog, sky)
