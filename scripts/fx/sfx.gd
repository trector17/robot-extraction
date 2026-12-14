class_name Sfx
extends Node
## Procedural sound effects. Every sound is synthesised once per process
## into an AudioStreamWAV (16-bit mono) and played through small pools of
## AudioStreamPlayer3D (world sounds) and AudioStreamPlayer (headset/UI
## sounds). No external assets. Safe headless: the dummy audio driver just
## accepts play() calls.

const MIX_RATE := 22050
const POOL_3D := 18
const POOL_2D := 8
const PITCH_JITTER := 0.08      # +- fraction
const VOLUME_JITTER_DB := 1.5   # +- dB
const UNIT_SIZE := 12.0         # 3D attenuation reference distance
const MAX_DISTANCE := 140.0
const BUS := "SFX"   # created by the Settings autoload; falls back to Master if missing

## name -> AudioStreamWAV. Static so the buffers are generated once per run
## of the game, not every time a yard is entered.
static var buffers: Dictionary = {}

var _pool3d: Array[AudioStreamPlayer3D] = []
var _pool2d: Array[AudioStreamPlayer] = []
var _next3d: int = 0
var _next2d: int = 0
var _rng := RandomNumberGenerator.new()
## Sounds requested so far, by name (counted even when muted headless).
var plays: Dictionary = {}
## Headless runs have no audio output; skipping playback there also avoids
## the dummy driver holding stream playbacks past a fast test exit.
var _silent: bool = DisplayServer.get_name() == "headless"


func _ready() -> void:
	_rng.randomize()
	Sfx.ensure_buffers()
	for i in POOL_3D:
		var p := AudioStreamPlayer3D.new()
		p.bus = BUS if AudioServer.get_bus_index(BUS) >= 0 else &"Master"
		p.unit_size = UNIT_SIZE
		p.max_distance = MAX_DISTANCE
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p)
		_pool3d.append(p)
	for i in POOL_2D:
		var p2 := AudioStreamPlayer.new()
		p2.bus = BUS if AudioServer.get_bus_index(BUS) >= 0 else &"Master"
		add_child(p2)
		_pool2d.append(p2)


func _exit_tree() -> void:
	# Stop playback so the audio server releases its stream playbacks.
	for p in _pool3d:
		p.stop()
		p.stream = null
	for p2 in _pool2d:
		p2.stop()
		p2.stream = null


## Plays a world sound at `pos`. `pitch`/`volume_db` are base values that
## get a little random variation so repeated shots don't sound identical.
func play_3d(sound: String, pos: Vector3, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	plays[sound] = int(plays.get(sound, 0)) + 1
	var s: AudioStreamWAV = buffers.get(sound)
	if s == null or _pool3d.is_empty() or _silent:
		return
	var p := _pool3d[_next3d]
	_next3d = (_next3d + 1) % _pool3d.size()
	if not p.is_inside_tree():
		return
	p.stream = s
	p.global_position = pos
	p.volume_db = volume_db + _rng.randf_range(-VOLUME_JITTER_DB, VOLUME_JITTER_DB)
	p.pitch_scale = maxf(0.05, pitch * (1.0 + _rng.randf_range(-PITCH_JITTER, PITCH_JITTER)))
	p.play()


## Plays a non-positional (headset) sound.
func play_2d(sound: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	plays[sound] = int(plays.get(sound, 0)) + 1
	var s: AudioStreamWAV = buffers.get(sound)
	if s == null or _pool2d.is_empty() or _silent:
		return
	var p := _pool2d[_next2d]
	_next2d = (_next2d + 1) % _pool2d.size()
	p.stream = s
	p.volume_db = volume_db + _rng.randf_range(-VOLUME_JITTER_DB * 0.5, VOLUME_JITTER_DB * 0.5)
	p.pitch_scale = maxf(0.05, pitch * (1.0 + _rng.randf_range(-PITCH_JITTER * 0.5, PITCH_JITTER * 0.5)))
	p.play()


# ------------------------------------------------------------- synthesis
static func ensure_buffers() -> void:
	if not buffers.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 7741
	buffers["gunshot"] = _make(_gunshot(rng))
	buffers["laser"] = _make(_laser())
	buffers["cannon"] = _make(_cannon(rng))
	buffers["clank"] = _make(_clank(rng))
	buffers["saw"] = _make(_saw(rng))
	buffers["flame"] = _make(_flame(rng))
	buffers["swing"] = _make(_swing(rng))
	buffers["crunch"] = _make(_crunch(rng))
	buffers["explosion"] = _make(_explosion(rng))
	buffers["tick"] = _make(_tick())
	buffers["kill_tick"] = _make(_kill_tick())
	buffers["thud"] = _make(_thud(rng))
	buffers["alarm"] = _make(_alarm())
	buffers["boot"] = _make(_boot(rng))
	buffers["clock_sting"] = _make(_clock_sting())
	buffers["rare_sting"] = _make(_rare_sting())


## Which firing sound a weapon uses. Keys off the part's `model`, falls back
## to `kind`/`dmg_type` for models this file doesn't know yet.
static func weapon_sound(data: Dictionary) -> String:
	var model := String(data.get("model", ""))
	match model:
		"gun":
			return "gunshot"
		"laser":
			return "laser"
		"cannon":
			return "cannon"
		"saw":
			return "saw"
		"flamer":
			return "flame"
		"club", "fist", "hammer", "blade":
			return "swing"
	if String(data.get("kind", "ranged")) == "melee":
		return "swing"
	if String(data.get("dmg_type", "kinetic")) == "energy":
		return "laser"
	return "gunshot"


static func _make(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = MIX_RATE
	w.stereo = false
	w.data = bytes
	return w


static func _buf(seconds: float) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(int(seconds * MIX_RATE))
	return a


## One-pole low-passed white noise; `k` in 0..1 (lower = darker).
static func _noise_lp(rng: RandomNumberGenerator, state: Array, k: float) -> float:
	state[0] = float(state[0]) + (rng.randf_range(-1.0, 1.0) - float(state[0])) * k
	return float(state[0])


static func _gunshot(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.22)
	var st := [0.0]
	for i in a.size():
		var t := float(i) / MIX_RATE
		var crack := _noise_lp(rng, st, 0.7) * exp(-t * 38.0)
		var thump := sin(TAU * (110.0 - 200.0 * t) * t) * exp(-t * 22.0)
		a[i] = crack * 0.8 + thump * 0.6
	return a


static func _laser() -> PackedFloat32Array:
	var a := _buf(0.28)
	var phase := 0.0
	for i in a.size():
		var t := float(i) / MIX_RATE
		var f := 1800.0 * exp(-t * 9.0) + 220.0
		phase += TAU * f / MIX_RATE
		var env := minf(1.0, t * 400.0) * exp(-t * 9.0)
		a[i] = (sin(phase) * 0.6 + sin(phase * 2.01) * 0.2) * env
	return a


static func _cannon(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.9)
	var st := [0.0]
	var phase := 0.0
	for i in a.size():
		var t := float(i) / MIX_RATE
		phase += TAU * (70.0 - 30.0 * minf(t * 2.0, 1.0)) / MIX_RATE
		var boom := sin(phase) * exp(-t * 5.0)
		var blast := _noise_lp(rng, st, 0.25) * exp(-t * 9.0) * 1.6
		a[i] = boom * 0.85 + blast * 0.6
	return a


static func _clank(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.35)
	var st := [0.0]
	for i in a.size():
		var t := float(i) / MIX_RATE
		var ring := (sin(TAU * 523.0 * t) + sin(TAU * 1307.0 * t) * 0.6 + sin(TAU * 2217.0 * t) * 0.35) * exp(-t * 14.0)
		var hit := _noise_lp(rng, st, 0.5) * exp(-t * 60.0)
		a[i] = ring * 0.35 + hit * 0.8
	return a


static func _saw(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.2)
	var st := [0.0]
	for i in a.size():
		var t := float(i) / MIX_RATE
		var tooth := fposmod(t * 180.0, 1.0) * 2.0 - 1.0
		var grit := _noise_lp(rng, st, 0.9)
		var env := minf(1.0, t * 80.0) * minf(1.0, (0.2 - t) * 40.0)
		a[i] = (tooth * 0.45 + grit * 0.35) * env * (0.7 + 0.3 * sin(TAU * 34.0 * t))
	return a


static func _flame(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.3)
	var st := [0.0]
	for i in a.size():
		var t := float(i) / MIX_RATE
		var env := minf(1.0, t * 30.0) * minf(1.0, (0.3 - t) * 12.0)
		a[i] = _noise_lp(rng, st, 0.18) * 1.8 * env * (0.8 + 0.2 * sin(TAU * 13.0 * t))
	return a


static func _swing(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.18)
	var st := [0.0]
	for i in a.size():
		var t := float(i) / MIX_RATE
		var env := sin(PI * t / 0.18)
		a[i] = _noise_lp(rng, st, 0.08 + 0.25 * env) * 1.6 * env
	return a


static func _crunch(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.5)
	var st := [0.0]
	for i in a.size():
		var t := float(i) / MIX_RATE
		var crackle := 1.0 if rng.randf() < 0.08 * exp(-t * 4.0) else 0.0
		var body := _noise_lp(rng, st, 0.35) * exp(-t * 9.0)
		var ring := sin(TAU * 310.0 * t) * exp(-t * 18.0)
		a[i] = body * 1.1 + crackle * rng.randf_range(-0.8, 0.8) + ring * 0.3
	return a


static func _explosion(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(1.6)
	var st := [0.0]
	var st2 := [0.0]
	for i in a.size():
		var t := float(i) / MIX_RATE
		var rumble := _noise_lp(rng, st, 0.06) * 3.0 * exp(-t * 2.2)
		var blast := _noise_lp(rng, st2, 0.5) * exp(-t * 12.0)
		var sub := sin(TAU * (48.0 - 16.0 * t) * t) * exp(-t * 3.0)
		a[i] = rumble * 0.6 + blast * 0.7 + sub * 0.7
	return a


static func _tick() -> PackedFloat32Array:
	var a := _buf(0.06)
	for i in a.size():
		var t := float(i) / MIX_RATE
		a[i] = sin(TAU * 2600.0 * t) * exp(-t * 90.0) * 0.6
	return a


static func _kill_tick() -> PackedFloat32Array:
	var a := _buf(0.32)
	for i in a.size():
		var t := float(i) / MIX_RATE
		var f := 1500.0 if t < 0.08 else 2250.0
		a[i] = sin(TAU * f * t) * exp(-fposmod(t, 0.08) * 30.0) * 0.5 * exp(-t * 4.0)
	return a


static func _thud(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.3)
	var st := [0.0]
	for i in a.size():
		var t := float(i) / MIX_RATE
		var low := sin(TAU * (90.0 - 60.0 * t) * t) * exp(-t * 14.0)
		a[i] = low * 0.9 + _noise_lp(rng, st, 0.2) * exp(-t * 30.0) * 0.8
	return a


static func _alarm() -> PackedFloat32Array:
	var a := _buf(0.16)
	for i in a.size():
		var t := float(i) / MIX_RATE
		var sq := 1.0 if sin(TAU * 880.0 * t) > 0.0 else -1.0
		var env := minf(1.0, t * 300.0) * minf(1.0, (0.16 - t) * 100.0)
		a[i] = sq * 0.25 * env
	return a


static func _boot(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(1.2)
	var st := [0.0]
	var phase := 0.0
	for i in a.size():
		var t := float(i) / MIX_RATE
		var hiss := _noise_lp(rng, st, 0.9) * exp(-t * 3.0) * 0.35
		phase += TAU * (300.0 + 700.0 * minf(t / 0.9, 1.0)) / MIX_RATE
		var sweep := sin(phase) * 0.25 * minf(1.0, t * 4.0) * minf(1.0, (1.2 - t) * 6.0)
		a[i] = hiss + sweep
	return a


## C121: raid clock 60 s warning. Two falling bell tones (E6 -> B5) with a
## soft square edge, ~0.6 s: distinct from the low-integrity alarm.
static func _clock_sting() -> PackedFloat32Array:
	var a := _buf(0.62)
	for i in a.size():
		var t := float(i) / MIX_RATE
		var second := t >= 0.22
		var f := 987.8 if second else 1318.5
		var lt := t - (0.22 if second else 0.0)
		var tone := sin(TAU * f * lt) + 0.35 * sin(TAU * f * 2.0 * lt) + 0.15 * (1.0 if sin(TAU * f * 0.5 * lt) > 0.0 else -1.0)
		var env := minf(1.0, lt * 400.0) * exp(-lt * (9.0 if second else 14.0))
		a[i] = tone * env * 0.32
	return a


## C104: rare-drop fanfare. A quick rising bell arpeggio (G5 B5 D6 G6)
## that rings out over a soft shimmer, ~1.3 s. Mystic finds play it lower.
static func _rare_sting() -> PackedFloat32Array:
	var a := _buf(1.3)
	var notes := [783.99, 987.77, 1174.66, 1567.98]
	var step := 0.075
	for i in a.size():
		var t := float(i) / MIX_RATE
		var v := 0.0
		for n in notes.size():
			var lt := t - n * step
			if lt < 0.0:
				continue
			var f: float = notes[n]
			var ring := 2.6 if n == notes.size() - 1 else 6.0
			var bell := sin(TAU * f * lt) + 0.4 * sin(TAU * f * 2.0 * lt) + 0.18 * sin(TAU * f * 3.01 * lt)
			v += bell * minf(1.0, lt * 500.0) * exp(-lt * ring)
		var shimmer := sin(TAU * 3135.96 * t + 2.0 * sin(TAU * 7.0 * t)) * 0.08 * minf(1.0, t * 3.0) * exp(-t * 2.2)
		a[i] = (v * 0.16 + shimmer) * minf(1.0, (1.3 - t) * 12.0)
	return a
