class_name SoundSynthExtra
extends RefCounted
## Procedural recipes for the second sound pass (hub, casino, arena, loot
## handling, movement, workshop, arcade). Same rules as SoundSynth: no
## assets, pure static code, every sound returns a mono PackedFloat32Array
## at SoundSynth.SR. SoundSynth.render() falls through to render() here.

const SR := 22050

## Every one-shot this file knows (SoundKit renders them at startup).
const NAMES: Array[String] = [
	# casino
	"card_deal", "card_flip", "chip_clack", "chip_slide", "roulette_ball",
	"roulette_drop", "slot_spin", "slot_stop", "slot_lever", "coin_shower",
	"win_small", "win_big", "lose", "register",
	# arena
	"ring_bell", "crowd_cheer", "crowd_oh", "arena_hit", "countdown", "fight_go",
	# hub / pilot
	"pilot_step",
	# loot handling
	"container_open", "crate_crack", "crate_open", "dig",
	# robot movement
	"dash",
	# garage / workshop
	"part_fit", "part_remove", "workshop_fab",
	# arcade
	"arcade_coin", "arcade_blip", "arcade_win",
	# weapon specials (C30 step 2)
	"fx_pierce", "fx_chain", "fx_shred", "fx_emp",
]


static func render(sound: String) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(sound) + 991
	match sound:
		"card_deal": return _card_deal(rng)
		"card_flip": return _card_flip(rng)
		"chip_clack": return _chip_clack(rng)
		"chip_slide": return _chip_slide(rng)
		"roulette_ball": return _roulette_ball(rng)
		"roulette_drop": return _roulette_drop(rng)
		"slot_spin": return _slot_spin(rng)
		"slot_stop": return _slot_stop(rng)
		"slot_lever": return _slot_lever(rng)
		"coin_shower": return _coin_shower(rng)
		"win_small": return _win(false)
		"win_big": return _win(true)
		"lose": return _lose()
		"register": return _register(rng)
		"ring_bell": return _ring_bell()
		"crowd_cheer": return _crowd_cheer(rng)
		"crowd_oh": return _crowd_oh(rng)
		"arena_hit": return _arena_hit(rng)
		"countdown": return _beep(880.0, 0.16)
		"fight_go": return _beep(1320.0, 0.45)
		"pilot_step": return _pilot_step(rng)
		"container_open": return _container_open(rng)
		"crate_crack": return _crate_crack(rng)
		"crate_open": return _crate_open(rng)
		"dig": return _dig(rng)
		"dash": return _dash(rng)
		"part_fit": return _part_fit(rng, true)
		"part_remove": return _part_fit(rng, false)
		"workshop_fab": return _workshop_fab(rng)
		"arcade_coin": return _arcade_coin()
		"arcade_blip": return _arcade_blip()
		"arcade_win": return _arcade_win()
		"fx_pierce": return _fx_pierce(rng)
		"fx_chain": return _fx_chain(rng)
		"fx_shred": return _fx_shred(rng)
		"fx_emp": return _fx_emp(rng)
	return PackedFloat32Array()


# ------------------------------------------------------------ helpers
static func _buf(seconds: float) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(int(seconds * SR))
	return a


static func _env(t: float, attack: float, decay: float) -> float:
	return minf(1.0, t / maxf(attack, 0.0001)) * exp(-t * decay)


static func _f(fc: float) -> float:
	return 2.0 * sin(PI * minf(fc, SR * 0.2) / SR)


## Chamberlin SVF, band-pass out. st = [low, band].
static func _bp(st: PackedFloat32Array, x: float, fc: float, q: float) -> float:
	var f := _f(fc)
	st[0] += f * st[1]
	var high := x - st[0] - q * st[1]
	st[1] += f * high
	return st[1]


## Same filter, low-pass out.
static func _lp(st: PackedFloat32Array, x: float, fc: float, q: float = 1.0) -> float:
	var f := _f(fc)
	st[0] += f * st[1]
	var high := x - st[0] - q * st[1]
	st[1] += f * high
	return st[0]


static func _metal(t: float, base: float, decay: float) -> float:
	return (sin(TAU * base * t) * 0.5 + sin(TAU * base * 2.56 * t) * 0.3
		+ sin(TAU * base * 4.17 * t) * 0.2 + sin(TAU * base * 6.3 * t) * 0.12) * exp(-t * decay)


static func _normalize(a: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var m := 0.0
	for v in a:
		m = maxf(m, absf(v))
	if m > 0.0001:
		var k := peak / m
		for i in a.size():
			a[i] *= k
	return a


## Adds a short click (a decaying resonance) at time `at`.
static func _click(a: PackedFloat32Array, at: float, freq: float, decay: float, amp: float, rng: RandomNumberGenerator, noise: float = 0.3) -> void:
	var s0 := int(at * SR)
	var n := mini(a.size() - s0, int(SR * 6.0 / decay) + 1)
	for i in maxi(n, 0):
		var t := float(i) / SR
		var e := exp(-t * decay)
		a[s0 + i] += (sin(TAU * freq * t) + 0.5 * sin(TAU * freq * 1.47 * t)) * e * amp \
			+ rng.randf_range(-1, 1) * exp(-t * decay * 3.0) * amp * noise


static func _square(ph: float) -> float:
	return 1.0 if fposmod(ph, 1.0) < 0.5 else -1.0


# ------------------------------------------------------------ casino
## A card leaves the shoe: papery swish, then a soft snap on the felt.
static func _card_deal(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.24)
	var st := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		var sw := sin(PI * clampf(t / 0.17, 0.0, 1.0))
		a[i] = _bp(st, rng.randf_range(-1, 1), 2600.0 + 3000.0 * t, 0.9) * sw * sw * 0.6
	_click(a, 0.17, 1900.0, 160.0, 0.35, rng, 0.8)
	return _normalize(a, 0.6)


static func _card_flip(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.12)
	var st := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		a[i] = _bp(st, rng.randf_range(-1, 1), 3800.0, 0.7) * _env(t, 0.004, 45.0) * 0.5
	_click(a, 0.035, 2400.0, 200.0, 0.4, rng, 0.6)
	return _normalize(a, 0.5)


## Clay chips landing on each other: two or three bright clicks.
static func _chip_clack(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.16)
	_click(a, 0.0, 3300.0, 120.0, 0.6, rng, 0.5)
	_click(a, 0.028, 4100.0, 150.0, 0.35, rng, 0.4)
	_click(a, 0.055, 3600.0, 180.0, 0.18, rng, 0.4)
	return _normalize(a, 0.55)


## A stack pushed across felt: soft brushed noise with a couple of ticks.
static func _chip_slide(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.42)
	var st := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		var e := sin(PI * clampf(t / 0.36, 0.0, 1.0))
		a[i] = _lp(st, rng.randf_range(-1, 1), 1400.0, 0.8) * e * 0.5
	_click(a, 0.06, 3500.0, 160.0, 0.12, rng)
	_click(a, 0.33, 3200.0, 130.0, 0.3, rng)
	return _normalize(a, 0.4)


## The ball's whole run (matches RouletteTable.BALL_TIME = 6.5 s): a smooth
## whir round the track that slows, then rattles over the deflectors.
static func _roulette_ball(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 6.5
	var a := _buf(dur)
	var st := PackedFloat32Array([0.0, 0.0])
	var ph := 0.0
	for i in a.size():
		var t := float(i) / SR
		var k := t / dur
		var rev := lerpf(3.2, 0.9, k)        # revolutions per second
		ph += TAU * rev / SR
		var roll_amp := (1.0 - smoothstep(0.55, 0.85, k)) * minf(1.0, t * 4.0)
		var swirl := 0.65 + 0.35 * sin(ph)
		a[i] = _bp(st, rng.randf_range(-1, 1), lerpf(2400.0, 1300.0, k), 0.5) * roll_amp * swirl * 0.45
	# Clatter: deflector hits, then pocket fret bounces, getting sparser.
	var t2 := 3.6
	while t2 < dur - 0.25:
		var k2 := (t2 - 3.6) / (dur - 3.6)
		_click(a, t2, rng.randf_range(2600.0, 4200.0), 140.0, lerpf(0.45, 0.2, k2), rng, 0.5)
		t2 += lerpf(0.07, 0.45, k2) * rng.randf_range(0.6, 1.4)
	return _normalize(a, 0.55)


## The ball drops into its pocket: three settling clicks and a soft thud.
static func _roulette_drop(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.5)
	_click(a, 0.0, 3000.0, 110.0, 0.6, rng)
	_click(a, 0.13, 3400.0, 140.0, 0.35, rng)
	_click(a, 0.22, 3200.0, 170.0, 0.2, rng)
	_click(a, 0.27, 3500.0, 200.0, 0.1, rng)
	for i in int(0.2 * SR):
		var t := float(i) / SR
		a[i] += sin(TAU * 140.0 * t) * _env(t, 0.002, 30.0) * 0.3
	return _normalize(a, 0.6)


## Three reels spinning up (ratchet buzz over a motor hum), ~1.9 s.
static func _slot_spin(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 1.95
	var a := _buf(dur)
	var ph := 0.0
	var tick_ph := 0.0
	var st := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		var up := minf(1.0, t / 0.25)
		# Reels stop one by one (0.9, 1.35, 1.8 s): the buzz thins out.
		var live := 3.0 - float(t > 0.95) - float(t > 1.4) - float(t > 1.85)
		ph += TAU * (90.0 + 40.0 * up) / SR
		tick_ph += (28.0 * up) / SR
		var tick := exp(-fposmod(tick_ph, 1.0) * 30.0)
		a[i] = (sin(ph) * 0.15 + _bp(st, rng.randf_range(-1, 1), 3000.0, 0.6) * tick * 0.6) * up * live / 3.0
	return _normalize(a, 0.4)


## A reel locks: clunk + latch click.
static func _slot_stop(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.2)
	for i in a.size():
		var t := float(i) / SR
		a[i] = sin(TAU * (160.0 - 200.0 * t) * t) * _env(t, 0.002, 28.0) * 0.6
	_click(a, 0.0, 1700.0, 90.0, 0.4, rng)
	return _normalize(a, 0.6)


## Lever pulled: ratchet clicks then a spring release.
static func _slot_lever(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.5)
	for k in 6:
		_click(a, 0.02 + k * 0.035, 2200.0 + k * 60.0, 180.0, 0.3, rng, 0.6)
	for i in int(0.25 * SR):
		var t := float(i) / SR
		var s0 := int(0.24 * SR) + i
		if s0 < a.size():
			a[s0] += sin(TAU * (520.0 + 140.0 * sin(TAU * 18.0 * t)) * t) * _env(t, 0.003, 14.0) * 0.25
	return _normalize(a, 0.55)


## Payout tray: a cascade of coins.
static func _coin_shower(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 1.3
	var a := _buf(dur)
	var t := 0.0
	while t < dur - 0.2:
		var k := t / dur
		_click(a, t, rng.randf_range(3800.0, 6200.0), rng.randf_range(35.0, 60.0), lerpf(0.4, 0.15, k) * rng.randf_range(0.5, 1.0), rng, 0.2)
		t += rng.randf_range(0.015, 0.06) * (1.0 + k * 2.0)
	return _normalize(a, 0.5)


## Win jingle: bright major arpeggio; the big one climbs higher with a
## bell shimmer on top.
static func _win(big: bool) -> PackedFloat32Array:
	var notes: Array = [523.25, 659.25, 783.99, 1046.5] if not big else [523.25, 659.25, 783.99, 1046.5, 1318.5, 1568.0, 2093.0]
	var gap := 0.085 if not big else 0.075
	var dur := 0.5 + notes.size() * gap + (0.7 if big else 0.0)
	var a := _buf(dur)
	for i in a.size():
		var t := float(i) / SR
		var v := 0.0
		for n in notes.size():
			var u := t - n * gap
			if u < 0.0:
				break
			var f: float = notes[n]
			var last := n == notes.size() - 1
			v += (sin(TAU * f * u) + 0.3 * sin(TAU * f * 2.0 * u) + 0.12 * _square(f * u)) * _env(u, 0.003, 4.0 if last else 9.0) * 0.3
		if big and t > notes.size() * gap:
			var u2 := t - notes.size() * gap
			v += _metal(u2, 2093.0, 3.0) * 0.18 * (0.6 + 0.4 * sin(TAU * 7.0 * u2))
		a[i] = v
	return _normalize(a, 0.6)


## Loss: two soft falling tones (no buzz: losing should not feel punished).
static func _lose() -> PackedFloat32Array:
	var a := _buf(0.7)
	for i in a.size():
		var t := float(i) / SR
		var v := 0.0
		v += sin(TAU * 392.0 * t) * _env(t, 0.01, 7.0) * clampf((0.34 - t) / 0.06, 0.0, 1.0)
		if t >= 0.22:
			var u := t - 0.22
			var f := 330.0 - 40.0 * minf(u / 0.4, 1.0)
			v += (sin(TAU * f * u) + 0.2 * sin(TAU * f * 2.0 * u)) * _env(u, 0.01, 4.0)
		a[i] = v * 0.35
	return _normalize(a, 0.45)


## Cashier: drawer clunk and a two-note bell (ka-ching).
static func _register(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.9)
	for i in a.size():
		var t := float(i) / SR
		var v := sin(TAU * (110.0 - 60.0 * t) * t) * _env(t, 0.002, 25.0) * 0.5
		if t >= 0.12:
			var u := t - 0.12
			v += _metal(u, 1760.0, 6.0) * 0.4
		if t >= 0.2:
			var u2 := t - 0.2
			v += _metal(u2, 2349.0, 5.0) * 0.4
		a[i] = v
	_click(a, 0.0, 1200.0, 80.0, 0.3, rng)
	return _normalize(a, 0.6)


# ------------------------------------------------------------ arena
## Ring bell: one hard strike, long inharmonic ring.
static func _ring_bell() -> PackedFloat32Array:
	var a := _buf(2.2)
	for i in a.size():
		var t := float(i) / SR
		var trem := 1.0 + 0.15 * sin(TAU * 5.5 * t)
		a[i] = (sin(TAU * 830.0 * t) * 0.5 * exp(-t * 1.6)
			+ sin(TAU * 1993.0 * t) * 0.3 * exp(-t * 2.4)
			+ sin(TAU * 2770.0 * t) * 0.18 * exp(-t * 3.5)
			+ sin(TAU * 4152.0 * t) * 0.12 * exp(-t * 6.0)) * trem * minf(1.0, t * 800.0)
	return _normalize(a, 0.7)


## Crowd roar swelling and falling (KO / win), with a few whistles.
static func _crowd_cheer(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 3.0
	var a := _buf(dur)
	var st1 := PackedFloat32Array([0.0, 0.0])
	var st2 := PackedFloat32Array([0.0, 0.0])
	var st3 := PackedFloat32Array([0.0, 0.0])
	var whistles: Array = []
	for w in 3:
		whistles.append([rng.randf_range(0.3, 1.8), rng.randf_range(1800.0, 2600.0)])
	for i in a.size():
		var t := float(i) / SR
		var swell := minf(1.0, t / 0.35) * (1.0 if t < 1.4 else exp(-(t - 1.4) * 1.6))
		var n := rng.randf_range(-1, 1)
		var voices := _bp(st1, n, 650.0 + 80.0 * sin(TAU * 3.1 * t), 0.5) * 0.6 \
			+ _bp(st2, n, 1150.0 + 120.0 * sin(TAU * 2.3 * t), 0.6) * 0.4 \
			+ _bp(st3, n, 2600.0, 0.8) * 0.2
		var v := voices * swell * (0.85 + 0.15 * sin(TAU * 7.0 * t + sin(TAU * 1.3 * t)))
		for w in whistles:
			var u := t - float(w[0])
			if u > 0.0 and u < 0.45:
				var f: float = float(w[1]) * (1.0 + 0.25 * sin(PI * u / 0.45))
				v += sin(TAU * f * u) * sin(PI * u / 0.45) * 0.12
		a[i] = v
	return _normalize(a, 0.6)


## Crowd "ooh" for a big hit: short vowel-ish swell.
static func _crowd_oh(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 1.1
	var a := _buf(dur)
	var st1 := PackedFloat32Array([0.0, 0.0])
	var st2 := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		var e := sin(PI * clampf(t / dur, 0.0, 1.0)) * minf(1.0, t * 6.0)
		var n := rng.randf_range(-1, 1)
		var fm := 1.0 - 0.25 * t / dur
		a[i] = (_bp(st1, n, 450.0 * fm, 0.35) * 0.7 + _bp(st2, n, 800.0 * fm, 0.45) * 0.4) * e
	return _normalize(a, 0.45)


## Heavy metal-on-metal hit heard from the stands.
static func _arena_hit(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.45)
	var st := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		a[i] = sin(TAU * (90.0 - 60.0 * t) * t) * _env(t, 0.001, 14.0) * 0.6 \
			+ _metal(t, 260.0, 11.0) * 0.5 \
			+ _bp(st, rng.randf_range(-1, 1), 1800.0, 0.7) * exp(-t * 40.0) * 0.6
	return _normalize(a, 0.75)


## Plain announcer beep (countdown, FIGHT).
static func _beep(f: float, dur: float) -> PackedFloat32Array:
	var a := _buf(dur)
	for i in a.size():
		var t := float(i) / SR
		var e := minf(1.0, t * 300.0) * minf(1.0, (dur - t) * 40.0)
		a[i] = (sin(TAU * f * t) + 0.25 * _square(f * t)) * e * 0.35
	return a


# ------------------------------------------------------------ pilot
## A person's boot on concrete / steel grating (hub, home base).
static func _pilot_step(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.14)
	var st := PackedFloat32Array([0.0, 0.0])
	var st2 := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		var n := rng.randf_range(-1, 1)
		var heel := sin(TAU * 95.0 * t) * _env(t, 0.002, 45.0) * 0.5
		var scuff := _bp(st, n, 1600.0, 0.8) * _env(t, 0.003, 38.0) * 0.5
		var toe := 0.0
		if t > 0.045:
			toe = _lp(st2, n, 900.0) * _env(t - 0.045, 0.002, 60.0) * 0.6
		a[i] = heel + scuff + toe
	return _normalize(a, 0.55)


# ------------------------------------------------------------ loot handling
## Container opened and rummaged: latch, hinge creak, rattle of contents.
static func _container_open(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 0.85
	var a := _buf(dur)
	var st := PackedFloat32Array([0.0, 0.0])
	var ph := 0.0
	for i in a.size():
		var t := float(i) / SR
		var v := 0.0
		if t > 0.05 and t < 0.5:
			var u := t - 0.05
			ph += TAU * (380.0 + 220.0 * u + 30.0 * sin(TAU * 23.0 * u) + rng.randf_range(-15.0, 15.0)) / SR
			v += (sin(ph) + 0.4 * sin(ph * 2.0)) * sin(PI * u / 0.45) * 0.14
		if t > 0.4:
			var u2 := t - 0.4
			v += _bp(st, rng.randf_range(-1, 1), 900.0, 0.7) * sin(PI * clampf(u2 / 0.45, 0.0, 1.0)) * 0.45
		a[i] = v
	_click(a, 0.0, 1500.0, 90.0, 0.5, rng)
	for k in 4:
		_click(a, 0.45 + k * 0.08 + rng.randf_range(0.0, 0.04), rng.randf_range(900.0, 2600.0), 70.0, 0.2, rng)
	return _normalize(a, 0.6)


## Crate being cracked open at the counter: grinder whine and sparks (~1.2 s).
static func _crate_crack(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 1.3
	var a := _buf(dur)
	var st := PackedFloat32Array([0.0, 0.0])
	var ph := 0.0
	for i in a.size():
		var t := float(i) / SR
		var e := minf(1.0, t * 6.0) * minf(1.0, (dur - t) * 5.0)
		ph += TAU * (1800.0 + 250.0 * sin(TAU * 4.0 * t)) / SR
		var grind := _bp(st, rng.randf_range(-1, 1), 3400.0, 0.3) * 0.5
		var crackle := (rng.randf_range(-1, 1) if rng.randf() < 0.04 else 0.0) * 0.6
		a[i] = (sin(ph) * 0.15 + grind + crackle) * e
	return _normalize(a, 0.5)


## Crate lid pops: pneumatic hiss and a heavy latch.
static func _crate_open(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 0.9
	var a := _buf(dur)
	var st := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		var hiss := _bp(st, rng.randf_range(-1, 1), 5200.0, 0.5) * _env(t, 0.01, 4.5) * 0.4
		var thunk := sin(TAU * (120.0 - 50.0 * t) * t) * _env(t, 0.001, 18.0) * 0.6
		a[i] = hiss + thunk + _metal(t, 340.0, 14.0) * 0.35
	return _normalize(a, 0.65)


## One shovel/claw bite into dirt.
static func _dig(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.4)
	var st := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		var e := _env(t, 0.01, 9.0)
		var grit := _lp(st, rng.randf_range(-1, 1) * (1.0 if rng.randf() < 0.6 else 0.2), 1100.0, 0.7)
		a[i] = grit * e * 0.7 + sin(TAU * 80.0 * t) * _env(t, 0.002, 30.0) * 0.4
	_click(a, 0.0, 800.0, 60.0, 0.25, rng)
	return _normalize(a, 0.55)


# ------------------------------------------------------------ movement
## Dash: servo kick and an air whoosh that sweeps up then away.
static func _dash(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 0.42
	var a := _buf(dur)
	var st := PackedFloat32Array([0.0, 0.0])
	var ph := 0.0
	for i in a.size():
		var t := float(i) / SR
		var k := t / dur
		var fc := 500.0 + 2600.0 * sin(PI * minf(k * 1.3, 1.0))
		var air := _bp(st, rng.randf_range(-1, 1), fc, 0.45) * sin(PI * k) * 0.7
		ph += TAU * (300.0 + 900.0 * minf(t / 0.08, 1.0)) / SR
		var servo := sin(ph) * _env(t, 0.003, 22.0) * 0.18
		a[i] = air + servo + sin(TAU * 70.0 * t) * _env(t, 0.001, 35.0) * 0.4
	return _normalize(a, 0.6)


# ------------------------------------------------------------ garage
## Part bolted on (ratchet + clamp) or taken off (release + clatter).
static func _part_fit(rng: RandomNumberGenerator, fit: bool) -> PackedFloat32Array:
	var a := _buf(0.5)
	var n := 4 if fit else 2
	for k in n:
		_click(a, 0.01 + k * 0.045, 2000.0 + rng.randf_range(-150.0, 150.0), 170.0, 0.3, rng, 0.6)
	var at := 0.01 + n * 0.045 + 0.02
	for i in int(0.3 * SR):
		var s0 := int(at * SR) + i
		if s0 >= a.size():
			break
		var t := float(i) / SR
		a[s0] += (_metal(t, 210.0 if fit else 290.0, 13.0) * 0.5 + sin(TAU * 75.0 * t) * _env(t, 0.001, 25.0) * (0.6 if fit else 0.3))
	return _normalize(a, 0.6)


## Workshop job done: arc-weld crackle then a confirmation ding.
static func _workshop_fab(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 1.05
	var a := _buf(dur)
	var st := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		var v := 0.0
		if t < 0.7:
			var e := minf(1.0, t * 20.0) * minf(1.0, (0.7 - t) * 12.0)
			var buzz := sin(TAU * 120.0 * t) * 0.2 + sin(TAU * 240.0 * t) * 0.1
			var arc := _bp(st, rng.randf_range(-1, 1), 4200.0, 0.4) * (0.4 + 0.6 * float(rng.randf() < 0.3))
			v += (buzz + arc * 0.6) * e
		if t >= 0.72:
			var u := t - 0.72
			v += (sin(TAU * 1568.0 * u) + 0.3 * sin(TAU * 3136.0 * u)) * _env(u, 0.003, 9.0) * 0.4
		a[i] = v
	return _normalize(a, 0.6)


# ------------------------------------------------------------ arcade
static func _arcade_coin() -> PackedFloat32Array:
	var a := _buf(0.3)
	for i in a.size():
		var t := float(i) / SR
		var f := 988.0 if t < 0.07 else 1319.0
		a[i] = _square(f * t) * _env(t, 0.002, 9.0) * 0.25
	return a


static func _arcade_blip() -> PackedFloat32Array:
	var a := _buf(0.08)
	for i in a.size():
		var t := float(i) / SR
		a[i] = _square((660.0 + 2200.0 * t) * t) * _env(t, 0.001, 30.0) * 0.22
	return a


static func _arcade_win() -> PackedFloat32Array:
	var notes := [523.25, 659.25, 783.99, 1046.5, 783.99, 1046.5]
	var gap := 0.08
	var a := _buf(notes.size() * gap + 0.25)
	for i in a.size():
		var t := float(i) / SR
		var n := mini(int(t / gap), notes.size() - 1)
		var u := t - n * gap
		var f: float = notes[n]
		a[i] = _square(f * t) * _env(u, 0.002, 6.0 if n == notes.size() - 1 else 14.0) * 0.22
	return a


# ------------------------------------------------------ weapon specials
## Pierce: a flat crack, then a thin whistle falling away as the slug exits.
static func _fx_pierce(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.3)
	var ph := 0.0
	for i in a.size():
		var t := float(i) / SR
		ph += TAU * (2400.0 * exp(-t * 7.0) + 500.0) / SR
		var crack := rng.randf_range(-1, 1) * _env(t, 0.0005, 70.0)
		a[i] = crack * 0.8 + sin(ph) * _env(t, 0.004, 9.0) * 0.45
	return _normalize(a, 0.6)


## Chain: a buzzing zap with a few random crackle ticks.
static func _fx_chain(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.34)
	var ph := 0.0
	for i in a.size():
		var t := float(i) / SR
		ph += TAU * (150.0 + 60.0 * sin(t * 40.0)) / SR
		var buzz := _square(ph / TAU) * 0.35 + sin(ph * 3.0) * 0.2
		a[i] = buzz * _env(t, 0.003, 8.0)
	for k in 7:
		_click(a, rng.randf_range(0.0, 0.26), rng.randf_range(2200.0, 4200.0), 260.0, 0.3, rng, 0.9)
	return _normalize(a, 0.55)


## Shred: a ragged metal rasp, grinding teeth biting plate.
static func _fx_shred(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.3)
	var st := PackedFloat32Array([0.0, 0.0])
	for i in a.size():
		var t := float(i) / SR
		var teeth := 0.55 + 0.45 * _square(t * 70.0)
		var n := _bp(st, rng.randf_range(-1, 1), 1700.0 + 600.0 * sin(t * 31.0), 0.5)
		a[i] = n * teeth * _env(t, 0.004, 9.0) + sin(TAU * 210.0 * t) * _env(t, 0.002, 25.0) * 0.25
	return _normalize(a, 0.6)


## EMP: a power-down whine falling through a tremolo, with crackle on top.
static func _fx_emp(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := _buf(0.55)
	var ph := 0.0
	for i in a.size():
		var t := float(i) / SR
		ph += TAU * (1500.0 * exp(-t * 4.5) + 160.0) / SR
		var trem := 0.65 + 0.35 * sin(TAU * 26.0 * t)
		a[i] = sin(ph) * trem * _env(t, 0.004, 4.0) * 0.5
	for k in 9:
		_click(a, rng.randf_range(0.0, 0.4), rng.randf_range(1800.0, 3800.0), 200.0, 0.22, rng, 0.9)
	return _normalize(a, 0.55)

