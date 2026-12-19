class_name SoundSynth
extends RefCounted
## Procedural recipes for SoundKit (C50): UI blips, loot chimes by tier,
## extract / gate / ability stings, servo footsteps, thunder, looping
## ambient beds and two music layers. No assets: every sound is computed
## here as a PackedFloat32Array once and turned into an AudioStreamWAV by
## SoundKit (cached for the whole run). Pure static code, so tests and the
## WAV export script can call it without an audio driver.

const SR := 22050          # one-shots, beds, tension layer
const SR_PAD := 11025      # the soft pad needs no highs: half the work

## One-shot sounds, rendered once at startup (in a worker thread).
const ONE_SHOTS: Array[String] = [
	"ui_hover", "ui_click", "ui_confirm", "ui_back", "ui_deny",
	"ui_open", "ui_close", "ui_tab",
	"loot_0", "loot_1", "loot_2", "loot_3", "loot_4", "loot_5", "loot_6",
	"extract_start", "extract_done", "link_severed",
	"gate_seal", "gate_unseal", "ability", "gadget",
	"step_biped", "step_quad", "step_spider",
	"thunder_near", "thunder_far",
	"radio_blip",
]
## Seamless loops, rendered the first time they are needed.
const LOOPS: Array[String] = ["wind", "hum", "crowd", "rain", "music_pad", "music_tension", "engine"]
## Loot chime roots per tier (Junk..Mystic): G4 C5 E5 G5 A5 C6 E6.
const LOOT_ROOT: Array[float] = [392.0, 523.25, 659.25, 783.99, 880.0, 1046.5, 1318.5]


static func rate_of(sound: String) -> int:
	return SR_PAD if sound == "music_pad" else SR


static func is_loop(sound: String) -> bool:
	return LOOPS.has(sound)


## Renders one sound by name. Unknown names give an empty array.
static func render(sound: String) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(sound)
	if sound.begins_with("loot_"):
		return _loot(int(sound.substr(5)), rng)
	match sound:
		"ui_hover": return _ui_hover()
		"ui_click": return _ui_click(rng)
		"ui_confirm": return _ui_confirm()
		"ui_back": return _ui_back()
		"ui_deny": return _ui_deny()
		"ui_open": return _ui_swish(rng, true)
		"ui_close": return _ui_swish(rng, false)
		"ui_tab": return _ui_tab()
		"extract_start": return _extract_start()
		"extract_done": return _extract_done(rng)
		"link_severed": return _link_severed(rng)
		"gate_seal": return _gate(rng, true)
		"gate_unseal": return _gate(rng, false)
		"ability": return _ability(rng)
		"gadget": return _gadget(rng)
		"step_biped": return _step(rng, 0.30, 62.0, 1.0, 0.5)
		"step_quad": return _step(rng, 0.22, 88.0, 0.7, 0.35)
		"step_spider": return _step_spider(rng)
		"thunder_near": return _thunder(rng, true)
		"thunder_far": return _thunder(rng, false)
		"wind": return _wind(rng)
		"hum": return _hum(rng)
		"crowd": return _crowd(rng)
		"rain": return _rain(rng)
		"music_pad": return _music_pad()
		"music_tension": return _music_tension(rng)
		"radio_blip": return _radio_blip(rng)
		"engine": return _engine(rng)
	return SoundSynthExtra.render(sound)   # second pass: hub, casino, arena...


## 16-bit mono AudioStreamWAV; loops cover the whole buffer.
static func to_wav(samples: PackedFloat32Array, rate: int, loop: bool) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w


static func make(sound: String) -> AudioStreamWAV:
	var a := render(sound)
	if a.is_empty():
		return null
	return to_wav(a, rate_of(sound), is_loop(sound))


# ------------------------------------------------------------ helpers
static func _buf(seconds: float, rate: int = SR) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(int(seconds * rate))
	return a


## Scales the buffer so its peak is `peak`.
static func _normalize(a: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var m := 0.0
	for v in a:
		m = maxf(m, absf(v))
	if m > 0.0001:
		var k := peak / m
		for i in a.size():
			a[i] *= k
	return a


## Makes a buffer rendered `fade` samples too long loop seamlessly: the tail
## is crossfaded into the head and cut off.
static func _loopify(a: PackedFloat32Array, fade: int) -> PackedFloat32Array:
	var n := a.size() - fade
	for i in fade:
		var k := float(i) / float(fade)
		a[i] = a[i] * k + a[n + i] * (1.0 - k)
	a.resize(n)
	return a


## Quick attack, exponential decay.
static func _env(t: float, attack: float, decay: float) -> float:
	return minf(1.0, t / maxf(attack, 0.0001)) * exp(-t * decay)


## Inharmonic metal partials (clank), decaying.
static func _metal(t: float, base: float, decay: float) -> float:
	return (sin(TAU * base * t) * 0.5 + sin(TAU * base * 2.56 * t) * 0.3
		+ sin(TAU * base * 4.17 * t) * 0.2 + sin(TAU * base * 6.3 * t) * 0.12) * exp(-t * decay)


## Chamberlin state-variable filter step (band-pass output). st = [low,
## band] is updated in place; f = 2 sin(pi fc / sr), q = damping.
static func _svf(st: PackedFloat32Array, x: float, f: float, q: float) -> float:
	st[0] += f * st[1]
	var high := x - st[0] - q * st[1]
	st[1] += f * high
	return st[1]


static func _f(fc: float, rate: int) -> float:
	return 2.0 * sin(PI * minf(fc, rate * 0.2) / rate)


# ------------------------------------------------------------ UI
static func _ui_hover() -> PackedFloat32Array:
	var a := _buf(0.035)
	for i in a.size():
		var t := float(i) / SR
		a[i] = sin(TAU * 2600.0 * t) * _env(t, 0.002, 140.0) * 0.22
	return a


static func _ui_click(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.08)
	var ph := 0.0
	for i in a.size():
		var t := float(i) / SR
		ph += TAU * (1500.0 - 6000.0 * t) / SR
		a[i] = sin(ph) * _env(t, 0.001, 70.0) * 0.4 + rng.randf_range(-1, 1) * exp(-t * 600.0) * 0.25
	return a


static func _ui_confirm() -> PackedFloat32Array:
	var a := _buf(0.22)
	for i in a.size():
		var t := float(i) / SR
		var v := 0.0
		if t < 0.09:
			v += (sin(TAU * 880.0 * t) + 0.2 * sin(TAU * 2640.0 * t)) * _env(t, 0.003, 30.0)
		if t >= 0.06:
			var u := t - 0.06
			v += (sin(TAU * 1318.5 * u) + 0.2 * sin(TAU * 3955.0 * u)) * _env(u, 0.003, 18.0)
		a[i] = v * 0.32
	return a


static func _ui_back() -> PackedFloat32Array:
	var a := _buf(0.11)
	var ph := 0.0
	for i in a.size():
		var t := float(i) / SR
		ph += TAU * (900.0 - 2800.0 * t) / SR
		a[i] = sin(ph) * _env(t, 0.002, 35.0) * 0.3
	return a


static func _ui_deny() -> PackedFloat32Array:
	var a := _buf(0.24)
	var st := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		var on := (t < 0.085) or (t > 0.115 and t < 0.2)
		var sq := 1.0 if sin(TAU * 196.0 * t) > 0.0 else -1.0
		var x := sq * (1.0 if on else 0.0)
		a[i] = _svf(st, x, _f(900.0, SR), 0.6) * 0.35
	return a


## C106 window open / close: a short band-passed air swish whose filter
## sweeps up (open) or down (close), under a soft servo tick.
static func _ui_swish(rng: RandomNumberGenerator, opening: bool) -> PackedFloat32Array:
	var dur := 0.16 if opening else 0.12
	var a := _buf(dur)
	var st := PackedFloat32Array([0.0, 0.0])
	var ph := 0.0
	for i in a.size():
		var t := float(i) / SR
		var k := t / dur
		var fc := lerpf(700.0, 2600.0, k) if opening else lerpf(2200.0, 600.0, k)
		var env := sin(PI * minf(k, 1.0)) * (1.0 - 0.3 * k)
		var air := _svf(st, rng.randf_range(-1, 1), _f(fc, SR), 0.5) * env
		ph += TAU * (fc * 0.5) / SR
		var tick := sin(ph) * _env(t if opening else maxf(t - dur * 0.6, 0.0), 0.002, 90.0) * (1.0 if opening or t > dur * 0.6 else 0.0)
		a[i] = air * 0.5 + tick * 0.12
	return _normalize(a, 0.4)


## C106 tab switch: two very short detents, like a rotary selector.
static func _ui_tab() -> PackedFloat32Array:
	var a := _buf(0.06)
	for i in a.size():
		var t := float(i) / SR
		var v := sin(TAU * 1900.0 * t) * _env(t, 0.001, 220.0)
		if t > 0.025:
			var u := t - 0.025
			v += sin(TAU * 2400.0 * u) * _env(u, 0.001, 200.0) * 0.8
		a[i] = v * 0.3
	return a


# ------------------------------------------------------------ loot
## Pickup chime. Higher tiers: higher root, more arpeggio notes, more
## harmonics (brighter), a sparkle tail at the top.
static func _loot(tier: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	tier = clampi(tier, 0, LOOT_ROOT.size() - 1)
	var root: float = LOOT_ROOT[tier]
	var steps := [1.0, 1.25, 1.5, 2.0, 2.5]   # major arpeggio
	var notes := 1 + mini(tier, 4)
	var gap := 0.06
	var dur := 0.28 + gap * notes + 0.1 * tier
	var a := _buf(dur)
	var h2 := 0.08 + 0.1 * tier
	var h3 := 0.03 * tier
	var decay := 14.0 - 1.5 * tier
	var st := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		# mechanical clack of the part landing in the bag
		var v := _svf(st, rng.randf_range(-1, 1), _f(1800.0, SR), 0.8) * exp(-t * 90.0) * 0.5
		if tier == 0:
			v += sin(TAU * 180.0 * t) * _env(t, 0.002, 30.0) * 0.5
		for n in notes:
			var start := 0.02 + n * gap
			if t < start:
				break
			var u := t - start
			var f: float = root * float(steps[n])
			v += (sin(TAU * f * u) + h2 * sin(TAU * f * 2.0 * u) + h3 * sin(TAU * f * 3.0 * u)) * _env(u, 0.003, decay) * 0.35
		if tier >= PartDB.TIER_ELITE:  # sparkle tail: faint for Elite, brighter up the ladder
			v += rng.randf_range(-1, 1) * sin(TAU * 9.0 * t) * sin(TAU * 9.0 * t) * exp(-t * 3.5) * 0.04 * (tier - 3)
		a[i] = v
	return _normalize(a, 0.55 + 0.06 * tier)


# ------------------------------------------------------------ extract
static func _extract_start() -> PackedFloat32Array:
	var a := _buf(1.0)
	for i in a.size():
		var t := float(i) / SR
		var v := sin(TAU * 110.0 * t) * minf(1.0, t * 3.0) * exp(-maxf(0.0, t - 0.6) * 6.0) * 0.25
		for k in 3:
			var s := 0.05 + k * 0.22
			if t >= s and t < s + 0.13:
				var u := t - s
				var f := 900.0 + 150.0 * k
				v += sin(TAU * f * u) * sin(PI * u / 0.13) * 0.35
		a[i] = v
	return a


static func _extract_done(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(1.8)
	var st := PackedFloat32Array([0.0, 0.0])
	var chord := [261.63, 329.63, 392.0, 523.25]
	for i in a.size():
		var t := float(i) / SR
		var fc := 300.0 + 3000.0 * minf(t / 0.7, 1.0)
		var whoosh := _svf(st, rng.randf_range(-1, 1), _f(fc, SR), 0.5) * sin(PI * minf(t / 0.9, 1.0)) * 0.4
		var sw := 0.0
		for k in chord.size():
			var s := 0.35 + k * 0.08
			if t >= s:
				var u := t - s
				sw += (sin(TAU * chord[k] * u) + 0.25 * sin(TAU * chord[k] * 2.0 * u)) * minf(1.0, u * 10.0) * exp(-u * 2.2)
		a[i] = whoosh + sw * 0.18
	return _normalize(a, 0.7)


static func _link_severed(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(1.3)
	var ph := 0.0
	for i in a.size():
		var t := float(i) / SR
		ph += TAU * (440.0 * exp(-t * 1.6)) / SR
		var saw := fposmod(ph / TAU, 1.0) * 2.0 - 1.0
		var saw2 := fposmod(ph * 1.012 / TAU, 1.0) * 2.0 - 1.0
		var stat := rng.randf_range(-1, 1) * (0.2 + 0.3 * t) * exp(-maxf(0.0, t - 1.0) * 8.0)
		a[i] = (saw + saw2) * 0.15 * exp(-t * 1.2) + stat * 0.25
	return a


# ------------------------------------------------------------ gates
## Heavy blast door: hydraulic hiss, servo, then a deep slam (seal) or a
## latch release and rising servo (unseal).
static func _gate(rng: RandomNumberGenerator, seal: bool) -> PackedFloat32Array:
	var a := _buf(1.5)
	var st := PackedFloat32Array([0.0, 0.0])
	var ph := 0.0
	var slam := 0.55 if seal else 1.0
	for i in a.size():
		var t := float(i) / SR
		var hiss := (rng.randf_range(-1, 1) - _svf(st, rng.randf_range(-1, 1), _f(1200.0, SR), 1.0)) * exp(-t * 4.0) * 0.18
		var sf := (260.0 - 120.0 * minf(t / slam, 1.0)) if seal else (180.0 + 260.0 * minf(t / 0.9, 1.0))
		ph += TAU * sf / SR
		var servo := (sin(ph) + 0.3 * sin(ph * 3.0)) * 0.12 * (1.0 if t < slam else exp(-(t - slam) * 20.0))
		var v := hiss + servo
		if t >= slam:
			var u := t - slam
			v += sin(TAU * (55.0 + 30.0 * exp(-u * 20.0)) * u) * _env(u, 0.002, 6.0) * (0.9 if seal else 0.4)
			v += _metal(u, 147.0 if seal else 233.0, 9.0) * 0.5
		if not seal and t < 0.12:
			v += _metal(t, 410.0, 40.0) * 0.4   # latch release
		a[i] = v
	return _normalize(a, 0.85)


# ------------------------------------------------------------ abilities
static func _ability(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.65)
	var ph := 0.0
	var st := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		var f := 200.0 + 1100.0 * pow(minf(t / 0.35, 1.0), 2.0) + sin(TAU * 18.0 * t) * 30.0
		ph += TAU * f / SR
		var charge := (sin(ph) + 0.4 * sin(ph * 2.0)) * minf(1.0, t * 8.0) * (1.0 if t < 0.35 else exp(-(t - 0.35) * 12.0)) * 0.3
		var air := _svf(st, rng.randf_range(-1, 1), _f(f * 1.5, SR), 0.4) * 0.2 * exp(-absf(t - 0.33) * 8.0)
		var ping := 0.0
		if t >= 0.33:
			var u := t - 0.33
			ping = (sin(TAU * 1568.0 * u) + 0.3 * sin(TAU * 3136.0 * u)) * _env(u, 0.002, 9.0) * 0.3
		a[i] = charge + air + ping
	return _normalize(a, 0.7)


static func _gadget(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.3)
	var ph := 0.0
	for i in a.size():
		var t := float(i) / SR
		ph += TAU * (600.0 + 900.0 * t) / SR
		a[i] = _metal(t, 820.0, 60.0) * 0.35 + rng.randf_range(-1, 1) * exp(-t * 300.0) * 0.3 \
			+ sin(ph) * minf(1.0, t * 30.0) * exp(-t * 14.0) * 0.18
	return a


# ------------------------------------------------------------ footsteps
## Robot leg stomp: short servo whine, a low thump, a little metal.
static func _step(rng: RandomNumberGenerator, dur: float, thump_f: float, weight: float, servo: float) -> PackedFloat32Array:
	var a := _buf(dur)
	var ph := 0.0
	var st := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		ph += TAU * (420.0 - 500.0 * t) / SR
		var whine := (sin(ph) + 0.25 * sin(ph * 3.0)) * sin(PI * minf(t / 0.09, 1.0)) * (1.0 if t < 0.09 else 0.0) * 0.08 * servo
		var u := t - 0.05
		var thump := 0.0
		var grit := 0.0
		if u >= 0.0:
			thump = sin(TAU * (thump_f - 20.0 * minf(u * 10.0, 1.0)) * u) * _env(u, 0.002, 16.0) * weight
			grit = _svf(st, rng.randf_range(-1, 1), _f(500.0, SR), 0.9) * exp(-u * 40.0) * 0.6
			grit += _metal(u, 310.0, 45.0) * 0.12
		a[i] = whine + thump + grit
	return _normalize(a, 0.75)


static func _step_spider(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.09)
	for i in a.size():
		var t := float(i) / SR
		a[i] = rng.randf_range(-1, 1) * exp(-t * 220.0) * 0.4 + _metal(t, 1250.0, 70.0) * 0.25 \
			+ sin(TAU * 140.0 * t) * _env(t, 0.001, 50.0) * 0.3
	return a


# ------------------------------------------------------------ C107
## Handler radio key-up: a squelch click, a two-tone chirp, then a short
## band-passed static tail (radio voice band, 300 Hz - 3 kHz).
static func _radio_blip(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.42)
	var st := PackedFloat32Array([0.0, 0.0])
	var ph := 0.0
	for i in a.size():
		var t := float(i) / SR
		var n := rng.randf_range(-1, 1)
		var click := n * exp(-t * 400.0) * 0.8
		var tone := 0.0
		if t >= 0.02 and t < 0.16:
			var f := 1250.0 if t < 0.09 else 1680.0
			ph += TAU * f / SR
			var seg := fmod(t - 0.02, 0.07)
			tone = (signf(sin(ph)) * 0.35 + sin(ph) * 0.4) * minf(1.0, seg * 300.0) * minf(1.0, (0.07 - seg) * 300.0) * 0.5
		var hiss := _svf(st, n, _f(1800.0, SR), 0.7) * (0.25 * smoothstep(0.12, 0.18, t) * exp(-maxf(t - 0.18, 0.0) * 9.0))
		a[i] = click + tone + hiss
	return _normalize(a, 0.7)


## Mech drive engine (looped; SoundKit's EngineHum pitches it with speed):
## a 55 Hz drone with odd harmonics, a gear whine at 8x and filtered
## mechanical rumble. Partials are whole multiples of 1/L so the loop wraps.
static func _engine(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var L := 2.0
	var fade := int(0.25 * SR)
	var a := _buf(L)
	a.resize(a.size() + fade)
	var lo := 0.0
	var lo2 := 0.0
	for i in a.size():
		var t := float(i) / SR
		var wob := 1.0 + 0.08 * sin(TAU * 6.0 * t)   # cylinder chug (6 Hz)
		var drone := sin(TAU * 55.0 * t) * 0.55 + sin(TAU * 110.0 * t) * 0.25 + sin(TAU * 165.0 * t) * 0.18 + sin(TAU * 275.0 * t) * 0.06
		var whine := sin(TAU * 440.0 * t + 0.6 * sin(TAU * 2.0 * t)) * 0.05
		var n := rng.randf_range(-1, 1)
		lo += (n - lo) * 0.05
		lo2 += (lo - lo2) * 0.12
		a[i] = (drone * wob + whine + lo2 * 2.5)
	return _normalize(_loopify(a, fade), 0.75)


# ------------------------------------------------------------ thunder
static func _thunder(rng: RandomNumberGenerator, near: bool) -> PackedFloat32Array:
	var a := _buf(3.6)
	var lp := 0.0
	var lp2 := 0.0
	var gust := 1.0
	for i in a.size():
		var t := float(i) / SR
		if i % 1100 == 0:
			gust = rng.randf_range(0.4, 1.0)
		var n := rng.randf_range(-1, 1)
		lp += (n - lp) * (0.04 if near else 0.02)
		lp2 += (lp - lp2) * 0.08
		var onset := minf(1.0, t / (0.05 if near else 0.35))
		var rumble := lp2 * 9.0 * onset * exp(-t * 0.9) * (0.6 + 0.4 * gust)
		var crack := 0.0
		if near:
			crack = n * exp(-t * 14.0) * 0.7 + lp * 3.0 * exp(-t * 6.0)
		a[i] = rumble + crack
	return _normalize(a, 0.9 if near else 0.6)


# ------------------------------------------------------------ ambient beds
## Yard wind: band-passed noise whose centre and level drift in slow gusts.
static func _wind(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var L := 8.0
	var fade := int(0.6 * SR)
	var a := _buf(L)
	a.resize(a.size() + fade)
	var st := PackedFloat32Array([0.0, 0.0])
	var lo := 0.0
	for i in a.size():
		var t := float(i) / SR
		var g := 0.6 + 0.25 * sin(TAU * t / L) + 0.15 * sin(TAU * 3.0 * t / L + 1.3)
		var fc := 380.0 + 260.0 * g
		var n := rng.randf_range(-1, 1)
		lo += (n - lo) * 0.01
		a[i] = (_svf(st, n, _f(fc, SR), 0.35) * 0.5 + lo * 3.0) * g
	return _normalize(_loopify(a, fade), 0.8)


## Industrial hum: mains buzz harmonics, a low rumble, a distant clank.
static func _hum(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var L := 4.0
	var fade := int(0.4 * SR)
	var a := _buf(L)
	a.resize(a.size() + fade)
	var lo := 0.0
	var lo2 := 0.0
	for i in a.size():
		var t := float(i) / SR
		var buzz := sin(TAU * 50.0 * t) * 0.5 + sin(TAU * 100.0 * t) * 0.3 + sin(TAU * 150.0 * t) * 0.12 + sin(TAU * 300.0 * t) * 0.05
		buzz *= 0.8 + 0.2 * sin(TAU * t / L * 2.0)
		var n := rng.randf_range(-1, 1)
		lo += (n - lo) * 0.02
		lo2 += (lo - lo2) * 0.05
		var clank := 0.0
		if t >= 1.4:
			clank = _metal(t - 1.4, 98.0, 5.0) * 0.18
		a[i] = buzz * 0.35 + lo2 * 6.0 + clank
	return _normalize(_loopify(a, fade), 0.75)


## Hub crowd: a handful of murmuring voices (formant-filtered noise in
## syllable bursts) over a low room tone.
static func _crowd(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var L := 6.0
	var fade := int(0.5 * SR)
	var a := _buf(L)
	a.resize(a.size() + fade)
	var voices := 6
	var sts: Array = []
	var fcs: Array = []
	var gate_t: Array = []
	var gate_len: Array = []
	var level: Array = []
	for v in voices:
		sts.append(PackedFloat32Array([0.0, 0.0]))
		fcs.append(rng.randf_range(300.0, 950.0))
		gate_t.append(rng.randf_range(0.0, 0.5))
		gate_len.append(0.2)
		level.append(rng.randf_range(0.5, 1.0))
	var room := 0.0
	for i in a.size():
		var t := float(i) / SR
		var s := 0.0
		var n := rng.randf_range(-1, 1)
		for v in voices:
			var gt := float(gate_t[v])
			if t >= gt + float(gate_len[v]):
				# next syllable (or a pause)
				gate_t[v] = t + (rng.randf_range(0.25, 0.9) if rng.randf() < 0.18 else rng.randf_range(0.01, 0.06))
				gate_len[v] = rng.randf_range(0.09, 0.26)
				fcs[v] = clampf(float(fcs[v]) + rng.randf_range(-120.0, 120.0), 280.0, 1100.0)
				gt = float(gate_t[v])
			var u := t - gt
			var env := 0.0
			if u >= 0.0:
				env = sin(PI * clampf(u / float(gate_len[v]), 0.0, 1.0))
			s += _svf(sts[v], n, _f(float(fcs[v]), SR), 0.25) * env * float(level[v])
		room += (n - room) * 0.03
		a[i] = s * 0.25 + room * 1.5
	return _normalize(_loopify(a, fade), 0.75)


static func _rain(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var L := 4.0
	var fade := int(0.4 * SR)
	var a := _buf(L)
	a.resize(a.size() + fade)
	var lp := 0.0
	var drip := 0.0
	for i in a.size():
		var n := rng.randf_range(-1, 1)
		lp += (n - lp) * 0.3
		if rng.randf() < 0.0012:
			drip = rng.randf_range(0.3, 0.8)
		drip *= 0.995
		a[i] = (n - lp) * 0.35 + lp * 0.25 + n * drip * 0.4
	return _normalize(_loopify(a, fade), 0.6)


# ------------------------------------------------------------ music
## Shared progression (Am9 - Fmaj7 - Cmaj7 - Em7), 4 s per chord, 16 s loop.
const CHORDS := [
	[110.0, 220.0, 261.63, 329.63, 493.88],
	[87.31, 174.61, 220.0, 261.63, 329.63],
	[65.41, 196.0, 246.94, 261.63, 329.63],
	[82.41, 164.81, 196.0, 246.94, 293.66],
]
const BAR := 4.0
const LOOP_LEN := 16.0


## Calm pad: slow-swelling detuned sines over the progression. Each chord's
## oscillators run on their own continuous clock, so the wrap is seamless.
static func _music_pad() -> PackedFloat32Array:
	var a := _buf(LOOP_LEN, SR_PAD)
	var rate := float(SR_PAD)
	for i in a.size():
		var t := float(i) / rate
		var v := 0.0
		for k in CHORDS.size():
			var tt := fposmod(t - k * BAR, LOOP_LEN)
			if tt > BAR + 1.5:
				continue
			var env := minf(1.0, tt / 1.5) * (1.0 if tt < BAR else maxf(0.0, 1.0 - (tt - BAR) / 1.5))
			env = env * env * (3.0 - 2.0 * env)
			var pt := k * BAR + tt
			var notes: Array = CHORDS[k]
			for n in notes.size():
				var f: float = notes[n]
				var amp := 0.5 if n == 0 else 0.3
				v += (sin(TAU * f * pt) + 0.6 * sin(TAU * f * 1.003 * pt) + 0.12 * sin(TAU * f * 2.0 * pt)) * amp * env
		a[i] = v * (0.85 + 0.15 * sin(TAU * t / 2.0))
	return _normalize(a, 0.7)


## Tension layer (120 bpm, same 16 s loop): pulsing 8th-note bass on the
## chord roots, a kick on the beat, metallic ticks on the 16ths.
static func _music_tension(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(LOOP_LEN)
	var rate := float(SR)
	var eighth := 0.25
	var sixteenth := 0.125
	for i in a.size():
		var t := float(i) / rate
		var k := int(t / BAR) % CHORDS.size()
		var root: float = float((CHORDS[k] as Array)[0])
		while root > 70.0:
			root *= 0.5
		while root < 41.0:
			root *= 2.0
		var ue := fmod(t, eighth)
		var bass_f := root * (2.0 if int(t / eighth) % 4 == 3 else 1.0)
		var bass := 0.0
		for h in range(1, 5):
			bass += sin(TAU * bass_f * h * ue) / float(h)
		bass *= exp(-ue * 9.0) * 0.5
		var ub := fmod(t, 0.5)
		var kick := sin(TAU * (50.0 + 90.0 * exp(-ub * 30.0)) * ub) * exp(-ub * 12.0) * 0.8
		var us := fmod(t, sixteenth)
		var accent := 1.0 if int(t / sixteenth) % 4 == 2 else 0.4
		var tick := (rng.randf_range(-1, 1) * 0.5 + _metal(us, 2100.0, 0.0) * 0.6) * exp(-us * 70.0) * 0.22 * accent
		a[i] = bass + kick + tick
	return _normalize(a, 0.75)
