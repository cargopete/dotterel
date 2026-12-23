class_name CharAnim
extends AnimationPlayer
## Skeletal animation for the KayKit characters. `load_rig` puts the model and its weapon under a
## node and keeps only the clips the game plays, renamed to what the game calls them.

const BLEND := 0.13
## Locomotion waits for these to finish.
const ONE_SHOTS: Array[StringName] = [
	&"attack", &"overhead", &"dodge", &"dodge_back", &"dodge_left", &"dodge_right",
	&"hit", &"knockdown", &"getup", &"death"]
const LOOPS: Array[StringName] = [&"idle", &"walk", &"run", &"jump", &"guard"]
## Game clip name to the pack's clip name.
const CLIPS := {
	&"idle": &"Idle",
	&"walk": &"Walking_A",
	&"run": &"Running_A",
	&"jump": &"Jump_Idle",
	&"guard": &"Blocking",
	&"attack": &"1H_Melee_Attack_Slice_Diagonal",
	&"overhead": &"1H_Melee_Attack_Chop",
	&"dodge": &"Dodge_Forward",
	&"dodge_back": &"Dodge_Backward",
	&"dodge_left": &"Dodge_Left",
	&"dodge_right": &"Dodge_Right",
	&"hit": &"Hit_A",
	&"knockdown": &"Death_A",
	&"getup": &"Lie_StandUp",
	&"death": &"Death_A",
}
## Seconds into the source clip at which the blade comes through.
const STRIKE_AT := {&"attack": 0.43, &"overhead": 0.6}
const FALL_S := 0.5
const GETUP_S := 0.5
## The pack's characters are about 2.4 m tall.
const SCALE := 0.76

## The character's own meshes, without the weapon: what a flash or a warning tints.
var body_meshes: Array[MeshInstance3D] = []

var _released := false
var _dead := false
## Seconds left on the ground after a knockdown; zero when standing.
var _down_t := 0.0
## Where in a swing the playback rate changes, and what it changes to.
var _strike_at := -1.0
var _rest_scale := 1.0


static func load_rig(visual: Node3D, character: String, weapon: String) -> CharAnim:
	var model: Node3D = load(character).instantiate()
	model.name = "Model"
	# The models face +z; the game faces -z.
	model.transform = Transform3D(Basis(Vector3.UP, PI).scaled(Vector3(SCALE, SCALE, SCALE)), Vector3.ZERO)
	var skeleton: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	# The pack ships every weapon and shield in the character's hands.
	for slot in skeleton.get_children():
		if slot is BoneAttachment3D and (slot as BoneAttachment3D).bone_name.begins_with("handslot"):
			slot.free()
	var source: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	var library := AnimationLibrary.new()
	for clip: StringName in CLIPS:
		var a: Animation = source.get_animation(CLIPS[clip]).duplicate()
		a.loop_mode = Animation.LOOP_LINEAR if clip in LOOPS else Animation.LOOP_NONE
		library.add_animation(clip, a)
	source.free()
	visual.add_child(model)

	var anim := CharAnim.new()
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		anim.body_meshes.append(mi)
	var hand := BoneAttachment3D.new()
	hand.name = "Weapon"
	hand.bone_name = "handslot.r"
	skeleton.add_child(hand)
	hand.add_child(load(weapon).instantiate())

	anim.name = "AnimationPlayer"
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	anim.add_animation_library(&"", library)
	model.add_child(anim)
	anim.play(&"idle")
	return anim


func _physics_process(delta: float) -> void:
	if _strike_at >= 0.0 and is_playing() and current_animation_position >= _strike_at:
		speed_scale = _rest_scale
		_strike_at = -1.0
	if _down_t > 0.0:
		_down_t -= delta
		if _down_t <= GETUP_S and assigned_animation == &"knockdown":
			_start(&"getup", get_animation(&"getup").length / GETUP_S)
		if _down_t <= 0.0:
			_down_t = 0.0


func busy() -> bool:
	if _dead or _down_t > 0.0:
		return true
	return not _released and is_playing() and current_animation in ONE_SHOTS


## Idle, walk, run, jump or guard; ignored while a one-shot plays. `rate` matches feet to ground.
func base(clip: StringName, rate := 1.0) -> void:
	if busy():
		return
	if assigned_animation != clip:
		_start(clip, rate)


## A one-shot, stretched to last `seconds` if given.
func act(clip: StringName, seconds := 0.0) -> void:
	if _dead or (_down_t > GETUP_S and clip == &"hit"):
		return
	_released = false
	if clip == &"death":
		_dead = true
		# Killed where he lies: stay there instead of standing up to fall again.
		var lying := _down_t > GETUP_S
		_down_t = 0.0
		_start(clip, 1.0)
		if lying:
			seek(get_animation(clip).length, true)
		return
	_down_t = 0.0
	_start(clip, get_animation(clip).length / seconds if seconds > 0.0 else 1.0)


## A swing whose blade comes through `impact` seconds from now and which ends after `total`.
func swing(clip: StringName, impact: float, total: float) -> void:
	if _dead:
		return
	_released = false
	_down_t = 0.0
	var at: float = STRIKE_AT[clip]
	var rate := at / maxf(impact, 0.01)
	_start(clip, rate)
	_strike_at = at
	_rest_scale = (get_animation(clip).length - at) / maxf(total - impact, 0.01) / rate


## Falls, lies, and is back on his feet after `seconds`.
func knockdown(seconds: float) -> void:
	if _dead:
		return
	_released = false
	_down_t = maxf(seconds, FALL_S + GETUP_S)
	_start(&"knockdown", get_animation(&"knockdown").length / FALL_S)


## The game cut the move short (a guard raised in recovery), so locomotion may take over.
func cancel() -> void:
	_released = true


func reset() -> void:
	_dead = false
	_released = false
	_down_t = 0.0
	_start(&"idle", 1.0)


func _start(clip: StringName, rate: float) -> void:
	var again := assigned_animation == clip
	_strike_at = -1.0
	speed_scale = 1.0
	play(clip, BLEND, rate)
	if again:
		seek(0.0, true)
