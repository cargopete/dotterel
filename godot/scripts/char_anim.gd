class_name CharAnim
extends AnimationPlayer
## Whole-body animation for the Quaternius characters. They ship here as unrigged meshes (no
## skeleton and no clips), so each clip moves, tilts and squashes a "Rig" node above the model.
## Swapping in a rigged model means replacing the library and keeping the clip names.

const BLEND := 0.15
## Locomotion waits for these to finish.
const ONE_SHOTS: Array[StringName] = [&"attack", &"dodge", &"hit", &"death"]

var _released := false
var _dead := false


## Puts `parts` under a new "Rig" child of `visual` and animates that.
static func attach(visual: Node3D, parts: Array[Node3D]) -> CharAnim:
	var rig := Node3D.new()
	rig.name = "Rig"
	visual.add_child(rig)
	for part in parts:
		part.reparent(rig, false)
	var anim := CharAnim.new()
	anim.name = "AnimationPlayer"
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	anim.add_animation_library(&"", _library())
	visual.add_child(anim)
	anim.play(&"idle")
	return anim


func busy() -> bool:
	return _dead or (not _released and is_playing() and current_animation in ONE_SHOTS)


## Idle, walk, run, jump or guard; ignored while a one-shot plays.
func base(clip: StringName) -> void:
	if not busy() and assigned_animation != clip:
		play(clip, BLEND)


## A one-shot, stretched to last `seconds` if given.
func act(clip: StringName, seconds := 0.0) -> void:
	if _dead:
		return
	_released = false
	_dead = clip == &"death"
	var again := assigned_animation == clip
	play(clip, BLEND, get_animation(clip).length / seconds if seconds > 0.0 else 1.0)
	if again:
		seek(0.0, true)


## The game cut the move short (a guard raised in recovery), so locomotion may take over.
func cancel() -> void:
	_released = true


func reset() -> void:
	_dead = false
	_released = false
	play(&"idle", BLEND)


static func _library() -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	# Keys are [time, position, rotation, scale]. The models face -z, so -x pitches forward.
	var still := Vector3.ZERO
	var one := Vector3.ONE
	_clip(lib, &"idle", true, [
		[0.0, still, still, one], [1.2, still, still, Vector3(0.99, 1.02, 0.99)], [2.4, still, still, one]])
	_clip(lib, &"walk", true, [
		[0.0, still, Vector3(-0.04, 0, 0.05), one], [0.18, Vector3(0, 0.06, 0), Vector3(-0.04, 0.08, 0), one],
		[0.36, still, Vector3(-0.04, 0, -0.05), one], [0.54, Vector3(0, 0.06, 0), Vector3(-0.04, -0.08, 0), one],
		[0.72, still, Vector3(-0.04, 0, 0.05), one]])
	_clip(lib, &"run", true, [
		[0.0, still, Vector3(-0.22, 0, 0.08), one], [0.12, Vector3(0, 0.13, 0), Vector3(-0.22, 0.14, 0), one],
		[0.24, still, Vector3(-0.22, 0, -0.08), one], [0.36, Vector3(0, 0.13, 0), Vector3(-0.22, -0.14, 0), one],
		[0.48, still, Vector3(-0.22, 0, 0.08), one]])
	_clip(lib, &"jump", false, [
		[0.0, still, still, Vector3(1.1, 0.85, 1.1)], [0.12, still, Vector3(-0.1, 0, 0), Vector3(0.92, 1.12, 0.92)],
		[0.45, still, Vector3(-0.2, 0, 0), Vector3(1.02, 0.95, 1.02)]])
	_clip(lib, &"guard", true, [
		[0.0, Vector3(0, -0.06, 0), Vector3(-0.1, -0.35, 0), Vector3(1.04, 0.95, 1.04)],
		[0.8, Vector3(0, -0.07, 0), Vector3(-0.12, -0.35, 0), Vector3(1.04, 0.94, 1.04)],
		[1.6, Vector3(0, -0.06, 0), Vector3(-0.1, -0.35, 0), Vector3(1.04, 0.95, 1.04)]])
	_clip(lib, &"attack", false, [
		[0.0, still, still, one], [0.3, still, Vector3(0.12, -0.55, 0), one],
		[0.55, Vector3(0, -0.05, -0.15), Vector3(-0.25, 0.6, 0), one], [1.0, still, still, one]])
	_clip(lib, &"dodge", false, [
		[0.0, still, still, one], [0.1, Vector3(0, -0.02, 0), Vector3(-0.4, 0, 0), Vector3(1.08, 0.8, 1.08)],
		[0.25, Vector3(0, -0.02, 0), Vector3(-0.5, 0, 0), Vector3(1.1, 0.75, 1.1)], [0.35, still, still, one]])
	_clip(lib, &"hit", false, [
		[0.0, still, still, one], [0.08, Vector3(0, 0, 0.14), Vector3(0.35, 0, 0.12), one], [0.35, still, still, one]])
	_clip(lib, &"death", false, [
		[0.0, still, still, one], [0.15, still, Vector3(0.25, 0, 0), Vector3(1.05, 0.9, 1.05)],
		[0.55, Vector3(0, 0.2, 0), Vector3(1.5, 0, 0.15), one]])
	return lib


static func _clip(lib: AnimationLibrary, clip: StringName, loop: bool, keys: Array) -> void:
	var a := Animation.new()
	a.length = keys[-1][0]
	a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	var tracks := [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]
	for type in tracks:
		a.track_set_path(a.add_track(type), ^"Rig")
	for k in keys:
		a.position_track_insert_key(0, k[0], k[1])
		a.rotation_track_insert_key(1, k[0], Quaternion.from_euler(k[2]))
		a.scale_track_insert_key(2, k[0], k[3])
	lib.add_animation(clip, a)
