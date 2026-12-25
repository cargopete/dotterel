class_name SoundBank
extends RefCounted
## Gray-box sounds, synthesised at start-up so the repo carries no audio files. To use a recording
## instead, put its stream in the dictionary under the same name.

const RATE := 22050
## Wind has nothing above a few hundred hertz, so it can be cheaper.
const WIND_RATE := 11025
const PEAK := 0.8


static func make() -> Dictionary[String, AudioStreamWAV]:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	return {
		"step": _wav(_mix(
			_shape(_noise(rng, 0.11, 60, 1100, 300), 0.004, 2.0), 1.0,
			_shape(_tone(0.09, 95, 55), 0.004, 2.0), 0.35)),
		"swing": _wav(_shape(_noise(rng, 0.26, 500, 900, 4200), 0.13, 1.5)),
		"dodge": _wav(_shape(_noise(rng, 0.32, 200, 1800, 500), 0.08, 1.5)),
		"hit": _wav(_mix(
			_shape(_noise(rng, 0.16, 250, 6000, 1200), 0.001, 3.0), 1.0,
			_shape(_tone(0.14, 170, 70), 0.002, 2.0), 0.5)),
		"heavy_hit": _wav(_mix(
			_shape(_noise(rng, 0.3, 120, 3500, 400), 0.001, 3.0), 1.0,
			_shape(_tone(0.28, 120, 42), 0.002, 1.5), 0.8)),
		"fall": _wav(_mix(
			_shape(_noise(rng, 0.42, 50, 800, 150), 0.006, 2.5), 1.0,
			_shape(_tone(0.35, 75, 36), 0.006, 1.5), 0.8)),
		"hurt": _wav(_mix(
			_shape(_noise(rng, 0.2, 100, 1600, 300), 0.002, 2.5), 0.8,
			_shape(_tone(0.26, 210, 95, 4), 0.01, 1.5), 0.6)),
		"windup": _wav(_mix(
			_shape(_tone(0.45, 80, 150, 7), 0.3, 1.0), 1.0,
			_shape(_noise(rng, 0.45, 300, 700, 1800), 0.3, 1.0), 0.5)),
		# A dull knock of blade on blade.
		"block": _wav(_mix(
			_shape(_noise(rng, 0.09, 300, 2600, 900), 0.001, 3.0), 1.0,
			_shape(_tone(0.18, 330, 290, 3), 0.001, 3.0), 0.8)),
		# Bright, and it rings on.
		"parry": _wav(_parry(rng)),
		"guard_break": _wav(_guard_break(rng)),
		# Longer than the other wind-up, starting lower and climbing further, with a shudder.
		"overhead": _wav(_overhead(rng)),
		"jump": _wav(_mix(
			_shape(_noise(rng, 0.18, 350, 700, 3000), 0.06, 1.5), 1.0,
			_shape(_tone(0.12, 130, 230), 0.02, 1.5), 0.5)),
		# Two feet, not quite together.
		"land": _wav(_land(rng)),
		"pickup": _wav(_mix(
			_shape(_tone(0.1, 540, 500, 2), 0.001, 3.0), 1.0,
			_shape(_noise(rng, 0.05, 400, 4000, 1500), 0.001, 2.0), 0.5)),
		"loot": _wav(_mix(
			_shape(_tone(0.22, 880, 880, 3), 0.001, 3.0), 0.7,
			_shape(_tone(0.34, 1320, 1330, 2), 0.09, 2.0), 1.0)),
		"pack": _wav(_shape(_noise(rng, 0.32, 120, 2200, 350), 0.03, 2.0)),
		"robin": _wav(_robin(rng)),
		"owl": _wav(_owl()),
		"wind": _wav(_wind(rng), WIND_RATE, true),
		"fire": _wav(_fire(rng), RATE, true),
	}


## White noise between two cutoffs; the upper one slides from `high_from` to `high_to`.
static func _noise(rng: RandomNumberGenerator, seconds: float, low: float, high_from: float, high_to: float, rate := RATE) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(seconds * rate))
	var low_k := 1.0 - exp(-TAU * low / rate)
	var below := 0.0
	var kept := 0.0
	for i in out.size():
		var high := lerpf(high_from, high_to, float(i) / out.size())
		kept += (rng.randf_range(-1.0, 1.0) - kept) * (1.0 - exp(-TAU * high / rate))
		below += (kept - below) * low_k
		out[i] = kept - below
	return _normalised(out)


## A sliding tone. More harmonics sound rougher.
static func _tone(seconds: float, from_hz: float, to_hz: float, harmonics := 1) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(seconds * RATE))
	var phase := 0.0
	for i in out.size():
		phase += TAU * lerpf(from_hz, to_hz, float(i) / out.size()) / RATE
		for h in range(1, harmonics + 1):
			out[i] += sin(phase * h) / h
	return _normalised(out)


## Rise over `attack` seconds, then fall to silence at the end; a higher `power` falls sooner.
static func _shape(samples: PackedFloat32Array, attack: float, power: float) -> PackedFloat32Array:
	var rise := attack * RATE
	for i in samples.size():
		samples[i] *= minf(i / rise, 1.0) * pow(1.0 - float(i) / samples.size(), power)
	return samples


static func _mix(a: PackedFloat32Array, gain_a: float, b: PackedFloat32Array, gain_b: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(maxi(a.size(), b.size()))
	for i in a.size():
		out[i] = a[i] * gain_a
	for i in b.size():
		out[i] += b[i] * gain_b
	return out


static func _add_at(out: PackedFloat32Array, samples: PackedFloat32Array, at_s: float, gain := 1.0) -> void:
	var start := int(at_s * RATE)
	for i in mini(samples.size(), out.size() - start):
		out[start + i] += samples[i] * gain


static func _parry(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(0.6 * RATE))
	_add_at(out, _shape(_noise(rng, 0.04, 1500, 8000, 4000), 0.0005, 2.0), 0.0, 0.7)
	# Partials that are not whole multiples of one another: struck steel rather than a note.
	for partial: Vector2 in [Vector2(1250, 1.0), Vector2(2090, 0.7), Vector2(3370, 0.5), Vector2(4610, 0.3)]:
		_add_at(out, _shape(_tone(0.6, partial.x, partial.x * 0.99), 0.001, 3.0), 0.0, partial.y)
	return out


## A crack, then the blade knocked rattling aside as the tone drops away.
static func _guard_break(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(0.55 * RATE))
	_add_at(out, _shape(_noise(rng, 0.1, 200, 7000, 1500), 0.001, 2.0), 0.0)
	_add_at(out, _shape(_tone(0.5, 260, 60, 5), 0.002, 1.5), 0.02, 0.8)
	for at: float in [0.13, 0.21, 0.27]:
		_add_at(out, _shape(_noise(rng, 0.05, 600, 4000, 2000), 0.001, 2.0), at, 0.6)
	return out


static func _overhead(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := _mix(
		_shape(_tone(0.8, 55, 210, 10), 0.6, 1.0), 1.0,
		_shape(_noise(rng, 0.8, 150, 300, 2400), 0.6, 1.0), 0.4)
	for i in out.size():
		out[i] *= 0.6 + 0.4 * sin(TAU * 14.0 * i / RATE)
	return out


static func _land(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(0.24 * RATE))
	var thud := _mix(
		_shape(_noise(rng, 0.17, 40, 900, 200), 0.002, 2.5), 1.0,
		_shape(_tone(0.15, 115, 48), 0.003, 2.0), 0.8)
	_add_at(out, thud, 0.0)
	_add_at(out, thud, 0.055, 0.6)
	return out


## A short run of thin, falling and rising notes.
static func _robin(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(1.3 * RATE))
	var at := 0.0
	while at < 1.1:
		var from := rng.randf_range(3200.0, 5200.0)
		var length := rng.randf_range(0.05, 0.16)
		_add_at(out, _shape(_tone(length, from, from * rng.randf_range(0.75, 1.2)), 0.012, 1.0), at, rng.randf_range(0.5, 1.0))
		at += length + rng.randf_range(0.01, 0.07)
	return out


## One long hoot, a pause, then the wavering answer.
static func _owl() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(3.0 * RATE))
	_add_at(out, _shape(_tone(0.7, 390, 370, 2), 0.12, 0.8), 0.0)
	_add_at(out, _shape(_tone(0.16, 360, 370, 2), 0.05, 0.8), 1.5, 0.5)
	var last := _shape(_tone(1.1, 400, 365, 2), 0.2, 0.8)
	for i in last.size():
		last[i] *= 0.75 + 0.25 * sin(TAU * 9.0 * i / RATE)
	_add_at(out, last, 1.8)
	return out


static func _wind(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := _looped(_noise(rng, 6.5, 60, 420, 420, WIND_RATE), int(0.5 * WIND_RATE))
	# Whole cycles, so the gusts meet at the seam.
	for i in out.size():
		var turn := TAU * i / out.size()
		out[i] *= 0.65 + 0.2 * sin(turn) + 0.15 * sin(turn * 3.0 + 1.0)
	return out


static func _fire(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := _looped(_noise(rng, 3.2, 80, 600, 600), int(0.2 * RATE))
	for i in out.size():
		out[i] *= 0.25
	for pop in 26:
		var length := rng.randf_range(0.008, 0.03)
		var snap := _shape(_noise(rng, length, 700, 7000, 2500), 0.0005, 3.0)
		_add_at(out, snap, rng.randf_range(0.0, 2.95), rng.randf_range(0.2, 1.0))
	return out


## Folds the last `overlap` samples into the first ones, so the end runs on into the start.
static func _looped(samples: PackedFloat32Array, overlap: int) -> PackedFloat32Array:
	var n := samples.size() - overlap
	for i in overlap:
		var t := float(i) / overlap
		samples[i] = samples[i] * sqrt(t) + samples[n + i] * sqrt(1.0 - t)
	return samples.slice(0, n)


static func _normalised(samples: PackedFloat32Array) -> PackedFloat32Array:
	var peak := 0.0
	for s in samples:
		peak = maxf(peak, absf(s))
	if peak > 0.0:
		for i in samples.size():
			samples[i] *= PEAK / peak
	return samples


static func _wav(samples: PackedFloat32Array, rate := RATE, loop := false) -> AudioStreamWAV:
	samples = _normalised(samples)
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(samples[i] * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = samples.size()
	return wav
