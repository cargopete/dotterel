class_name Soundscape
extends Node
## Everything you hear. It listens to the player and the bandits; they know nothing about it.

## Every one-shot sound as it starts.
signal played(cue: String)

const LEVELS_DB := {
	"step": -14.0, "swing": -10.0, "dodge": -12.0, "hit": -3.0, "heavy_hit": 0.0, "fall": -2.0,
	"hurt": 0.0, "windup": -2.0, "pickup": -8.0, "pack": -8.0, "robin": 4.0, "owl": 2.0,
	"fire": -6.0,
}
const AMBIENT := ["robin", "owl"]
## Louder wind up to this height.
const WINDY_HEIGHT := 14.0
## Seconds between bird calls. Long, because the quiet is the point.
const CALL_GAP := Vector2(9.0, 24.0)

var sim: SimWorld
var player: Player
## The one pair of ears: on the first player's camera, or half way between two.
var listener := AudioListener3D.new()

var _streams := SoundBank.make()
# Its own generator, so sounds never disturb the game's random rolls.
var _rng := RandomNumberGenerator.new()
var _wind: AudioStreamPlayer
var _call_t := 4.0
var _walkers: Array[Walker] = []


class Walker:
	var body: CharacterBody3D
	var walked := 0.0


func _ready() -> void:
	_wind = AudioStreamPlayer.new()
	_wind.stream = _streams["wind"]
	_wind.bus = "Ambience"
	_wind.volume_linear = 0.0
	add_child(_wind)
	_wind.play()


func follow_player(p: Player) -> void:
	player = p
	_add_walker(p)
	p.swung.connect(func(): cue("swing", p.global_position))
	p.dodged.connect(func(): cue("dodge", p.global_position))
	p.struck.connect(func(target: Node3D, result: String): _on_blow("hit", target, result))
	p.hurt.connect(func(result: String): _on_blow("hurt", p, result))


func follow_bandit(b: Bandit) -> void:
	_add_walker(b)
	b.state_changed.connect(_on_bandit_state.bind(b))


## Puts the listener in `viewport`, which must be the one with 3D audio switched on.
func listen_from(viewport: Viewport) -> void:
	viewport.add_child(listener)
	listener.make_current()


## `apart` runs from 0, on the first camera, to 1, midway between the two. It faces as the first.
func set_views(cameras: Array[Camera3D], apart: float) -> void:
	var at := cameras[0].global_transform
	if cameras.size() > 1:
		at.origin = at.origin.lerp(cameras[1].global_position, apart * 0.5)
	listener.global_transform = at


## Plays a sound once at a point in the world.
func cue(sound: String, at: Vector3) -> void:
	var p := _source(sound)
	p.finished.connect(p.queue_free)
	p.pitch_scale = _rng.randf_range(0.93, 1.07)
	add_child(p)
	p.global_position = at + Vector3.UP
	p.play()
	played.emit(sound)


## A looping sound that lives and dies with `parent`.
func attach_loop(sound: String, parent: Node3D) -> void:
	var p := _source(sound)
	p.autoplay = true
	parent.add_child(p)


func toggle_mute() -> bool:
	var muted := not AudioServer.is_bus_mute(0)
	AudioServer.set_bus_mute(0, muted)
	return muted


static func wind_level(height: float) -> float:
	return lerpf(0.3, 1.0, clampf(height / WINDY_HEIGHT, 0.0, 1.0))


static func caller_at(hour: float) -> String:
	return "robin" if hour >= 6.0 and hour < 18.0 else "owl"


func _source(sound: String) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = _streams[sound]
	p.volume_db = LEVELS_DB[sound]
	p.bus = "Ambience" if sound in AMBIENT else "Effects"
	p.max_distance = 60.0
	return p


func _on_blow(sound: String, victim: Node3D, result: String) -> void:
	# Nothing landed: the target was already dead, or it was dodged.
	if result.is_empty() or result == "dodged":
		return
	var reaction := result.get_slice("+", 0)
	# A blow taken on the guard lands, but does not wound.
	if reaction in ["block", "parry"]:
		sound = "hit"
	var heavy := sound == "hit" and reaction in ["stagger", "knockdown"]
	cue("heavy_hit" if heavy else sound, victim.global_position)
	if reaction == "knockdown" or result.ends_with("+dead"):
		cue("fall", victim.global_position)


func _on_bandit_state(state: Bandit.State, b: Bandit) -> void:
	if state == Bandit.State.WINDUP:
		cue("windup", b.global_position)
	elif state == Bandit.State.STRIKE:
		cue("swing", b.global_position)


func _add_walker(body: CharacterBody3D) -> void:
	var w := Walker.new()
	w.body = body
	_walkers.append(w)


func _physics_process(delta: float) -> void:
	_walkers = _walkers.filter(func(w): return is_instance_valid(w.body))
	for w in _walkers:
		# Its own velocity, not where it went: a shoved corpse or a loaded save is not walking.
		var speed := Vector2(w.body.velocity.x, w.body.velocity.z).length()
		if not w.body.is_on_floor():
			continue
		w.walked += speed * delta
		# Strides lengthen with pace: 1.4 m walking, 2 m sprinting.
		if w.walked >= 0.6 + 0.2 * speed and speed > 0.5:
			w.walked = 0.0
			cue("step", w.body.global_position + Vector3.DOWN)


func _process(delta: float) -> void:
	_wind.volume_linear = move_toward(_wind.volume_linear, wind_level(player.global_position.y), 0.3 * delta)
	_call_t -= delta
	if _call_t <= 0.0:
		_call_t = _rng.randf_range(CALL_GAP.x, CALL_GAP.y)
		var away := Vector3.FORWARD.rotated(Vector3.UP, _rng.randf() * TAU) * _rng.randf_range(12.0, 30.0)
		cue(caller_at(sim.hour_of_day()), player.global_position + away + Vector3.UP * 4.0)
