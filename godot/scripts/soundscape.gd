class_name Soundscape
extends Node
## Everything you hear. It listens to the player and the bandits; they know nothing about it.

## Every one-shot sound as it starts.
signal played(cue: String)

## Decibels on top of the stream. For one-shot effects this is what arrives at the camera from the
## player's side; birds and fire fade with distance on Godot's own curve.
const LEVELS_DB := {
	"step": -8.0, "swing": -4.0, "dodge": -6.0, "jump": -5.0, "land": -1.0,
	"hit": 3.0, "heavy_hit": 6.0, "fall": 4.0, "hurt": 6.0,
	"block": 2.0, "parry": 5.0, "guard_break": 6.0,
	"windup": 4.0, "overhead": 6.0, "pickup": -2.0, "pack": -2.0, "loot": 0.0,
	"robin": 4.0, "owl": 2.0, "fire": -6.0,
}
const AMBIENT := ["robin", "owl"]
## How far the camera is from the player it follows.
const CAMERA_DISTANCE := 4.5
## A wall can pull the camera in close; a one-shot then gets no more than this much louder.
const CLOSE_BOOST_DB := 3.0
## The player's own blows are not placed in the world. Without this they would come out louder
## than the same level heard from the camera.
const OWN_DB := -3.0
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
	follow_partner(p)


## Anyone else's steps and blows. The wind and the wild stay with the first player.
func follow_partner(p: Player) -> void:
	_add_walker(p)
	p.swung.connect(func(): cue("swing", p.global_position))
	p.dodged.connect(func(): cue("dodge", p.global_position))
	p.jumped.connect(func(): cue("jump", p.global_position))
	p.landed.connect(func(): cue("land", p.global_position))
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
	if sound not in AMBIENT:
		# Godot's default reach lifted these past its 3 dB cap at camera distance, which
		# flattened the loud ones together.
		p.unit_size = CAMERA_DISTANCE
		p.max_db = p.volume_db + CLOSE_BOOST_DB
	_start(p)
	p.global_position = at + Vector3.UP
	_play(p, sound)


## Plays a sound once that stays with the listener. A killing blow is followed at once by waking
## somewhere else, which would leave a sound placed in the world far behind.
func cue_own(sound: String) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = _streams[sound]
	p.volume_db = LEVELS_DB[sound] + OWN_DB
	p.bus = "Effects"
	_start(p)
	_play(p, sound)


func _start(p: Node) -> void:
	p.finished.connect(p.queue_free)
	p.pitch_scale = _rng.randf_range(0.93, 1.07)
	add_child(p)


func _play(p: Node, sound: String) -> void:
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
	# A blow met by a guard sounds like what the guard did, whoever's it was.
	if reaction in ["block", "parry", "guard_break"]:
		sound = reaction
	elif sound == "hit" and reaction in ["stagger", "knockdown"]:
		sound = "heavy_hit"
	_blow_cue(sound, victim)
	if reaction == "knockdown" or result.ends_with("+dead"):
		_blow_cue("fall", victim)


func _blow_cue(sound: String, victim: Node3D) -> void:
	if victim == player:
		cue_own(sound)
	else:
		cue(sound, victim.global_position)


func _on_bandit_state(state: Bandit.State, b: Bandit) -> void:
	if state == Bandit.State.WINDUP:
		cue("overhead" if b.attack == Bandit.OVERHEAD else "windup", b.global_position)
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
