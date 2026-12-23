class_name ArenaSim
extends RefCounted
## Deterministic fight simulation for The Ring. No nodes: give it two
## loadouts (slot -> part id) and an int seed, get back the winner, method,
## duration and a full timeline for 3D playback. Same seed + same builds =>
## identical result, so a fight can be committed (seed hash) before betting
## and re-watched later from just the seed and the builds.
##
## Model (2D ring, metres, fixed 10 ticks/s, 3 minute cap):
##  - each robot approaches its preferred range (melee close, ranged keeps
##    distance), strafes, turns toward the opponent (heavier = slower turn)
##  - weapons fire/swing when cooled down, in range and roughly facing;
##    every shot adds heat; 100% heat = 3 s shutdown (part data + core cooling)
##  - hits land on a weighted random part (core more likely from behind);
##    a destroyed arm loses its weapon, destroyed legs slow the robot, a
##    breached chassis sends further body hits into the core, and a
##    destroyed core is a KO
##  - floor saws and flame vents switch on after 60 s
##  - at the time limit the judges award the fight on damage dealt
## Parts are never lost in the Ring: the sim only reads the loadouts.
##
## The Ring fights the build you actually own: pass each side's instances
## (slot -> owned instance, see GameState.equipped_instances()) in opts as
## inst_a / inst_b and condition, fusion stars, refine levels, affixes, mods,
## set bonuses and chip modifiers all count (BuildStats.compute part_data).
## Weapon behaviour profiles (data/mechanics/weapons.json) shape delivery:
## cannons splash a second part, flamers add heat, charge weapons hit
## harder but slower, blades finish every third hit, saws ramp up.

const TICK_RATE := 10
const DT := 0.1
const MAX_TICKS := 1800                 # 3 minutes
const HAZARD_TICK := 600                # hazards switch on after 60 s
const RING_RADIUS := 5.8                # usable radius for robot centres
const SHUTDOWN_TICKS := 30              # 3 s overheat shutdown
const SPEED_SCALE := 0.35               # part speeds are open-yard speeds; the ring is small
const DAMAGE_SCALE := 0.07               # longer, more readable fights than the yard
const MIN_SEPARATION := 1.7
const LEGS_DESTROYED_SPEED := 0.35
const FRAME_STRIDE := 8                 # ax, ay, af, aheat, bx, by, bf, bheat
const WEAPON_SLOTS: Array[String] = ["weapon_l", "weapon_r"]
const PART_WEIGHTS := {"chassis": 36.0, "head": 8.0, "legs": 18.0, "weapon_l": 14.0, "weapon_r": 14.0, "core": 6.0}
const SAWS: Array[Vector2] = [Vector2(3.3, 3.3), Vector2(-3.3, 3.3), Vector2(3.3, -3.3), Vector2(-3.3, -3.3)]
const VENTS: Array[Vector2] = [Vector2(0, 4.2), Vector2(0, -4.2), Vector2(4.2, 0), Vector2(-4.2, 0)]
const SAW_RADIUS := 1.1
const VENT_RADIUS := 1.2
const SAW_DAMAGE := 1.5                 # per tick to locomotion
const FLAME_DAMAGE := 0.8               # per tick to chassis
const FLAME_HEAT := 3.0                 # per tick
const DAMAGE_MULT := {
	"kinetic": {"chassis": 1.2},
	"energy": {"core": 1.3},
	"cutting": {"weapon_l": 1.5, "weapon_r": 1.5, "legs": 1.5},
}


const CombatConfig := preload("res://scripts/combat/combat_config.gd")


class Fighter:
	var idx: int = 0
	var loadout: Dictionary = {}
	var stats: Dictionary = {}
	var parts: Dictionary = {}      # slot -> {"id", "hp", "max", "destroyed"}
	var weapons: Dictionary = {}    # slot -> part data
	var profiles: Dictionary = {}   # slot -> behaviour profile (weapons.json)
	var combo: Dictionary = {}      # slot -> hits landed (blade finishers)
	var cooldowns: Dictionary = {}
	var pos: Vector2 = Vector2.ZERO
	var vel: Vector2 = Vector2.ZERO
	var facing: float = 0.0
	var heat: float = 0.0
	var shutdown: int = 0
	var fire_load: float = 0.0      # > 0 while a weapon cycles: reduced cooling (HeatModel)
	var throttle: float = 100.0     # holds fire above this heat (>= 100: never)
	var strafe: float = 1.0
	var strafe_timer: float = 0.0
	var turn_rate: float = 3.0
	var dealt: float = 0.0
	var taken: float = 0.0
	var overheats: int = 0
	var shots: int = 0
	var hits: int = 0
	# Weapon specials (C30 step 2), all in sim ticks
	var shred_bonus: float = 0.0    # extra damage taken (0.12 = +12%) until shred_until
	var shred_until: int = 0
	var shred_cap: float = 0.0
	var shred_last: int = -99       # tick weapons add a stack once per tick_interval
	var jam_until: int = 0          # EMP: no firing until this tick
	var emp_immune_until: int = 0


## Runs a whole fight. opts (all optional): max_ticks (int),
## no_throttle (bool: both pilots fire until they overheat),
## inst_a / inst_b (slot -> owned instance dict for each side).
static func simulate(lo_a: Dictionary, lo_b: Dictionary, seed_value: int, opts: Dictionary = {}) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var max_ticks: int = int(opts.get("max_ticks", MAX_TICKS))
	var ia: Dictionary = opts.get("inst_a", {})
	var ib: Dictionary = opts.get("inst_b", {})
	var a := _make_fighter(0, lo_a, ia, Vector2(-4.2, 0), 0.0, rng, opts)
	var b := _make_fighter(1, lo_b, ib, Vector2(4.2, 0), PI, rng, opts)
	var f: Array[Fighter] = [a, b]
	var frames := PackedFloat32Array()
	var events: Array = []
	_record(frames, f)
	var tick := 0
	var ko_side := -1
	while tick < max_ticks:
		tick += 1
		var hazards := tick >= HAZARD_TICK
		if tick == HAZARD_TICK:
			events.append({"k": "hazards_on", "t": tick})
		for x in f:
			_timers(x)
		for i in 2:
			_move(f[i], f[1 - i], rng, tick, hazards)
		_separate(a, b)
		var order: Array[int] = [0, 1]
		if tick % 2 == 1:
			order = [1, 0]
		for i in order:
			_attack(f[i], f[1 - i], rng, tick, events)
		if hazards:
			for x in f:
				_hazards(x, tick, events)
		_record(frames, f)
		var a_ko := bool(a.parts["core"]["destroyed"]) if a.parts.has("core") else true
		var b_ko := bool(b.parts["core"]["destroyed"]) if b.parts.has("core") else true
		if a_ko or b_ko:
			if a_ko and b_ko:
				ko_side = 0 if a.dealt <= b.dealt else 1
			else:
				ko_side = 0 if a_ko else 1
			events.append({"k": "ko", "t": tick, "who": ko_side})
			break

	var winner := 0
	var method := "KO"
	if ko_side >= 0:
		winner = 1 - ko_side
	else:
		method = "Decision"
		if absf(a.dealt - b.dealt) > 0.05:
			winner = 0 if a.dealt > b.dealt else 1
		else:
			var ha := _hp_fraction(a)
			var hb := _hp_fraction(b)
			if absf(ha - hb) > 0.0001:
				winner = 0 if ha > hb else 1
			else:
				winner = seed_value % 2
		events.append({"k": "decision", "t": tick, "who": winner})
	return {
		"seed": seed_value,
		"winner": winner,
		"loser": 1 - winner,
		"method": method,
		"ticks": tick,
		"duration": float(tick) * DT,
		"frames": frames,
		"events": events,
		"dealt": [snappedf(a.dealt, 0.1), snappedf(b.dealt, 0.1)],
		"taken": [snappedf(a.taken, 0.1), snappedf(b.taken, 0.1)],
		"overheats": [a.overheats, b.overheats],
		"accuracy": [_accuracy(a), _accuracy(b)],
		"parts": [_parts_copy(a), _parts_copy(b)],
		"loadouts": [lo_a.duplicate(), lo_b.duplicate()],
		"insts": [ia.duplicate(true), ib.duplicate(true)],
		"max_hp": [_max_copy(a), _max_copy(b)],
	}


## Flame vents cycle 2 s on, 3 s off once hazards are live.
static func vent_active(tick: int) -> bool:
	return tick >= HAZARD_TICK and (tick % 50) < 20


static func hazards_live(tick: int) -> bool:
	return tick >= HAZARD_TICK


## Frame i (0..ticks) for one side: {pos: Vector2, facing: float, heat: float}.
static func frame_of(frames: PackedFloat32Array, i: int, side: int) -> Dictionary:
	var n := frames.size() / FRAME_STRIDE
	i = clampi(i, 0, n - 1)
	var o := i * FRAME_STRIDE + side * 4
	return {"pos": Vector2(frames[o], frames[o + 1]), "facing": frames[o + 2], "heat": frames[o + 3]}


## Starting part health for a loadout (and its instances): slot -> max hp.
static func max_hp(lo: Dictionary, insts: Dictionary = {}) -> Dictionary:
	var out := {}
	var pd: Dictionary = GameState.compute_stats(lo, insts)["part_data"]
	for slot in pd:
		out[slot] = float((pd[slot] as Dictionary).get("health", 50))
	return out


## Short human summary, e.g. "Rustjaw wins by KO at 1:12".
static func describe(result: Dictionary, names: Array) -> String:
	var w := int(result["winner"])
	var s := "%s wins by %s" % [String(names[w]), String(result["method"])]
	return s + " at " + clock(float(result["duration"]))


static func clock(seconds: float) -> String:
	var s := int(seconds)
	return "%d:%02d" % [s / 60, s % 60]


# ----------------------------------------------------------------- internals
static func _make_fighter(idx: int, lo: Dictionary, insts: Dictionary, pos: Vector2, facing: float, rng: RandomNumberGenerator, opts: Dictionary) -> Fighter:
	var x := Fighter.new()
	x.idx = idx
	x.loadout = lo.duplicate()
	x.stats = GameState.compute_stats(lo, insts)
	x.pos = pos
	x.facing = facing
	var pd: Dictionary = x.stats["part_data"]
	for slot in PartDB.SLOTS:
		if not pd.has(slot):
			continue
		var id := String(lo.get(slot, ""))
		var p: Dictionary = pd[slot]
		var hp := float(p.get("health", 50))
		x.parts[slot] = {"id": id, "hp": hp, "max": hp, "destroyed": false}
		if WEAPON_SLOTS.has(slot):
			x.weapons[slot] = p
			x.profiles[slot] = CombatConfig.profile(p)
			x.combo[slot] = 0
			x.cooldowns[slot] = rng.randf_range(0.0, 0.6)
	var weight := maxf(10.0, float(x.stats.get("weight", 60.0)))
	x.turn_rate = clampf(3.5 * 70.0 / weight, 1.5, 5.0)
	x.throttle = 999.0 if bool(opts.get("no_throttle", false)) else rng.randf_range(80.0, 115.0)
	x.strafe = 1.0 if rng.randf() < 0.5 else -1.0
	x.strafe_timer = rng.randf_range(1.0, 3.0)
	return x


static func _record(frames: PackedFloat32Array, f: Array[Fighter]) -> void:
	for x in f:
		frames.append(x.pos.x)
		frames.append(x.pos.y)
		frames.append(x.facing)
		frames.append(x.heat)


static func _timers(x: Fighter) -> void:
	for slot in x.cooldowns:
		x.cooldowns[slot] = maxf(0.0, float(x.cooldowns[slot]) - DT)
	var cooling := _heat_pct(x, float(x.stats.get("cooling", 10.0)))
	if x.fire_load > 0.0 and x.shutdown <= 0:
		cooling *= HeatModel.firing_cooling()
	x.fire_load = maxf(0.0, x.fire_load - DT)
	if x.shutdown > 0:
		x.shutdown -= 1
		x.heat = maxf(0.0, x.heat - cooling * 1.5 * DT)
		if x.shutdown == 0:
			x.heat = minf(x.heat, 40.0)
	else:
		x.heat = maxf(0.0, x.heat - cooling * DT)


static func has_weapon(x: Fighter, slot: String) -> bool:
	return x.weapons.has(slot) and not bool(x.parts[slot]["destroyed"])


static func _preferred_range(x: Fighter) -> float:
	var melee := false
	var ranged := 999.0
	for slot in WEAPON_SLOTS:
		if not has_weapon(x, slot):
			continue
		var w: Dictionary = x.weapons[slot]
		if String(w.get("kind", "ranged")) == "melee":
			melee = true
		else:
			ranged = minf(ranged, float(w.get("range", 30)))
	if melee:
		return 2.2
	if ranged < 999.0:
		return clampf(ranged * 0.12, 4.5, 8.0)
	return 99.0  # unarmed: keep away


static func _speed(x: Fighter) -> float:
	var s := float(x.stats.get("speed", 5.0)) * SPEED_SCALE
	if x.parts.has("legs") and bool(x.parts["legs"]["destroyed"]):
		s *= LEGS_DESTROYED_SPEED
	return s


static func _move(me: Fighter, op: Fighter, rng: RandomNumberGenerator, tick: int, hazards: bool) -> void:
	if me.shutdown > 0:
		me.vel = Vector2.ZERO
		return
	var to := op.pos - me.pos
	var dist := to.length()
	var dir := to / dist if dist > 0.001 else Vector2.RIGHT
	var want := _preferred_range(me)
	var radial := clampf((dist - want) / 1.5, -1.0, 1.0)
	me.strafe_timer -= DT
	if me.strafe_timer <= 0.0:
		me.strafe = 1.0 if rng.randf() < 0.5 else -1.0
		me.strafe_timer = rng.randf_range(1.5, 4.0)
	var perp := Vector2(-dir.y, dir.x) * me.strafe
	var strafe_amt := 0.45 if want < 3.0 else 0.85
	var move := dir * radial + perp * strafe_amt * (1.0 - absf(radial) * 0.5)
	var r := me.pos.length()
	if r > RING_RADIUS - 1.0:
		move -= me.pos.normalized() * ((r - (RING_RADIUS - 1.0)) * 1.5)
	if hazards:
		for s in SAWS:
			move += _repel(me.pos, s, 2.0)
		if vent_active(tick) or vent_active(tick + 5):
			for v in VENTS:
				move += _repel(me.pos, v, 2.2)
	if move.length() > 1.0:
		move = move.normalized()
	me.vel = move * _speed(me)
	me.pos += me.vel * DT
	if me.pos.length() > RING_RADIUS:
		me.pos = me.pos.normalized() * RING_RADIUS
	me.facing = wrapf(rotate_toward(me.facing, dir.angle(), me.turn_rate * DT), -PI, PI)


static func _repel(p: Vector2, hazard: Vector2, radius: float) -> Vector2:
	var d := p - hazard
	var l := d.length()
	if l >= radius or l < 0.001:
		return Vector2.ZERO
	return d / l * (radius - l) * 0.9


static func _separate(a: Fighter, b: Fighter) -> void:
	var d := b.pos - a.pos
	var l := d.length()
	if l >= MIN_SEPARATION:
		return
	var n := d / l if l > 0.001 else Vector2.RIGHT
	var push := (MIN_SEPARATION - l) * 0.5
	a.pos -= n * push
	b.pos += n * push


static func _attack(me: Fighter, op: Fighter, rng: RandomNumberGenerator, tick: int, events: Array) -> void:
	if me.shutdown > 0 or tick < me.jam_until:  # overheated, or EMP-jammed
		return
	var to := op.pos - me.pos
	var dist := to.length()
	var off := absf(angle_difference(me.facing, to.angle()))
	for slot in WEAPON_SLOTS:
		if not has_weapon(me, slot) or float(me.cooldowns[slot]) > 0.0:
			continue
		if me.shutdown > 0:
			return
		var w: Dictionary = me.weapons[slot]
		var melee := String(w.get("kind", "ranged")) == "melee"
		if dist > float(w.get("range", 30)):
			continue
		if off > (0.6 if melee else 0.35):
			continue
		var wh := float(w.get("heat", 0))
		if me.throttle < 100.0 and me.heat + _heat_pct(me, wh) > me.throttle:
			continue
		var prof: Dictionary = me.profiles.get(slot, {})
		var beh := String(prof.get("behaviour", "hitscan"))
		var cd := 1.0 / maxf(0.1, float(w.get("fire_rate", 1.0)))
		var dmg_mult := 1.0
		match beh:
			"charge":
				# pilots charge about half their swings: harder hits, slower rhythm
				var charge := 0.5
				dmg_mult = lerpf(float(prof.get("tap_mult", 1.0)), float(prof.get("max_mult", 2.0)), charge)
				cd += float(prof.get("charge_time", 0.8)) * charge
			"grind":
				dmg_mult = (float(prof.get("ramp_min", 1.0)) + float(prof.get("ramp_max", 1.0))) * 0.5
		me.cooldowns[slot] = cd
		me.fire_load = maxf(me.fire_load, cd + HeatModel.firing_grace())
		me.shots += 1
		var chance := 0.0
		if melee:
			chance = 0.82 - op.vel.length() * 0.03
		else:
			# Head/body spread tradeoffs; a destroyed head blinds (+50%).
			var aim := float(me.stats.get("spread_mult", 1.0)) * (1.5 if bool((me.parts.get("head", {}) as Dictionary).get("destroyed", false)) else 1.0)
			chance = 0.92 - float(w.get("spread", 0)) * aim * 0.06 - dist / maxf(1.0, float(w.get("range", 30))) * 0.15 - op.vel.length() * 0.04
		if op.shutdown > 0:
			chance += 0.15
		chance = clampf(chance, 0.15, 0.97)
		var dtype := String(w.get("dmg_type", "kinetic"))
		var ev := {"k": "shot", "t": tick, "by": me.idx, "slot": slot, "melee": melee, "dtype": dtype, "hit": false}
		if rng.randf() < chance:
			me.hits += 1
			var part := _pick_part(op, me, rng)
			if beh == "combo":
				me.combo[slot] = int(me.combo[slot]) + 1
				if int(me.combo[slot]) % maxi(1, int(prof.get("combo_length", 3))) == 0:
					dmg_mult *= float(prof.get("finisher_mult", 1.0))
			var mult: float = float((DAMAGE_MULT.get(dtype, {}) as Dictionary).get(part, 1.0))
			var base_dmg := float(w.get("damage", 10)) * float(w.get("pellets", 1)) * DAMAGE_SCALE * dmg_mult
			var res := _damage(op, part, base_dmg * mult, tick, events)
			me.dealt += float(res["dmg"])
			ev["hit"] = true
			ev["part"] = res["part"]
			ev["dmg"] = snappedf(float(res["dmg"]), 0.01)
			ev["hp"] = snappedf(float(res["hp"]), 0.01)
			# destroyed/ko events were appended by _damage; keep the shot first
			events.insert(events.size() - int(res["extra"]), ev)
			_special(me, op, prof, w, beh, base_dmg, tick, rng, events)
			if beh == "projectile":
				# splash catches a second part
				var part2 := _pick_part(op, me, rng)
				var sres := _damage(op, part2, base_dmg * float(prof.get("splash_mult", 0.5)) * float(prof.get("splash_falloff", 1.0)), tick, events)
				me.dealt += float(sres["dmg"])
				if float(sres["dmg"]) > 0.0:
					events.insert(events.size() - int(sres["extra"]), {"k": "splash", "t": tick, "who": op.idx, "part": sres["part"], "dmg": snappedf(float(sres["dmg"]), 0.01), "hp": snappedf(float(sres["hp"]), 0.01)})
			elif beh == "flame":
				# the target burns: extra heat (no damage spike)
				_add_heat(op, float(prof.get("burn_heat_per_sec", 0.0)) * float(prof.get("burn_time", 0.0)) * 0.5, tick, events)
		else:
			events.append(ev)
		_add_heat(me, wh, tick, events)


## Weighted random target part. Attacks from behind find the core more often.
static func _pick_part(target: Fighter, attacker: Fighter, rng: RandomNumberGenerator) -> String:
	var from_dir := (attacker.pos - target.pos).angle()
	var behind := absf(angle_difference(target.facing, from_dir)) > 2.2
	var total := 0.0
	var weights := {}
	for slot in PART_WEIGHTS:
		if not target.parts.has(slot):
			continue
		var wgt := float(PART_WEIGHTS[slot])
		if slot == "core" and behind:
			wgt *= 4.0
		weights[slot] = wgt
		total += wgt
	var roll := rng.randf() * total
	for slot in weights:
		roll -= float(weights[slot])
		if roll <= 0.0:
			return String(slot)
	return "chassis"


## Applies damage with redirects: missing/destroyed parts -> chassis,
## breached chassis -> core. Returns {part, dmg (actual), hp, extra (events added)}.
static func _damage(x: Fighter, part: String, amount: float, tick: int, events: Array) -> Dictionary:
	if not x.parts.has(part) or bool(x.parts[part]["destroyed"]):
		part = "chassis"
	if not x.parts.has(part) or bool(x.parts[part]["destroyed"]):
		part = "core"
	if not x.parts.has(part):
		return {"part": part, "dmg": 0.0, "hp": 0.0, "extra": 0}
	var p: Dictionary = x.parts[part]
	if bool(p["destroyed"]):
		return {"part": part, "dmg": 0.0, "hp": 0.0, "extra": 0}
	amount *= float(x.stats.get("armor_mult", 1.0))  # body/head armor tradeoffs
	if x.shred_bonus > 0.0 and tick < x.shred_until:
		amount *= 1.0 + x.shred_bonus  # shred special: armour stripped
	var before := float(p["hp"])
	var after := maxf(0.0, before - amount)
	p["hp"] = after
	var dealt := before - after
	x.taken += dealt
	var extra := 0
	if after <= 0.0:
		p["destroyed"] = true
		events.append({"k": "destroyed", "t": tick, "who": x.idx, "part": part})
		extra += 1
	return {"part": part, "dmg": dealt, "hp": after, "extra": extra}


## Weapon specials in the sim (C30 step 2), after a hit has landed for
## `dmg` base damage. pierce: the round may carry on into a second and third
## part (each ~half as likely and `falloff` weaker; ~half of real rail shots
## find a part behind the first, measured in tests/weapon_specials_test).
## shred / emp mirror CombatStatus. chain only forks to other bots, so it
## does nothing one-on-one.
static func _special(me: Fighter, op: Fighter, prof: Dictionary, w: Dictionary, beh: String, dmg: float, tick: int, rng: RandomNumberGenerator, events: Array) -> void:
	var sp := String(prof.get("special", ""))
	match sp:
		"pierce":
			var pc := CombatConfig.special("pierce")
			var n := int(prof.get("pierce", pc.get("extra_hits", 2)))
			var fall := float(pc.get("falloff", 0.6))
			var dtype := String(w.get("dmg_type", "kinetic"))
			for k in n:
				if rng.randf() >= 0.5:
					break
				var part2 := _pick_part(op, me, rng)
				var m2: float = float((DAMAGE_MULT.get(dtype, {}) as Dictionary).get(part2, 1.0))
				var res := _damage(op, part2, dmg * pow(fall, k + 1) * m2, tick, events)
				me.dealt += float(res["dmg"])
				if float(res["dmg"]) > 0.0:
					events.insert(events.size() - int(res["extra"]), {"k": "splash", "t": tick, "who": op.idx, "part": res["part"], "dmg": snappedf(float(res["dmg"]), 0.01), "hp": snappedf(float(res["hp"]), 0.01)})
		"shred":
			var c := CombatConfig.special("shred")
			var gap := int(round(float(c.get("tick_interval", 0.4)) / DT)) if beh in ["grind", "beam"] else 0
			if tick - op.shred_last >= gap:
				op.shred_last = tick
				var pct := float(prof.get("shred_pct", c.get("stack_pct", 4.0))) / 100.0
				var live := tick < op.shred_until
				op.shred_cap = maxf(op.shred_cap if live else 0.0, float(c.get("max_stacks", 5)) * pct)
				op.shred_bonus = minf(op.shred_bonus + pct if live else pct, op.shred_cap)
				op.shred_until = tick + int(round(float(c.get("duration", 4.0)) / DT))
		"emp":
			var c2 := CombatConfig.special("emp")
			_add_heat(op, float(c2.get("heat", 10.0)), tick, events)
			if tick >= op.jam_until and tick >= op.emp_immune_until:
				var jam := int(round(float(c2.get("jam_time", 1.0)) / DT))
				op.jam_until = tick + jam
				op.emp_immune_until = op.jam_until + int(round(float(c2.get("immune_time", 2.0)) / DT))


static func _heat_pct(x: Fighter, units: float) -> float:
	return units * 100.0 / maxf(1.0, float(x.stats.get("heat_capacity", 100.0)))


static func _add_heat(x: Fighter, amount: float, tick: int, events: Array) -> void:
	if x.shutdown > 0:
		return
	x.heat += _heat_pct(x, amount)
	if x.heat >= 100.0:
		x.heat = 100.0
		x.shutdown = SHUTDOWN_TICKS
		x.overheats += 1
		events.append({"k": "overheat", "t": tick, "who": x.idx})


static func _hazards(x: Fighter, tick: int, events: Array) -> void:
	for s in SAWS:
		if x.pos.distance_to(s) < SAW_RADIUS:
			var res := _damage(x, "legs", SAW_DAMAGE, tick, events)
			if float(res["dmg"]) > 0.0:
				events.insert(events.size() - int(res["extra"]), {"k": "hazard", "t": tick, "who": x.idx, "kind": "saw", "part": res["part"], "dmg": snappedf(float(res["dmg"]), 0.01), "hp": snappedf(float(res["hp"]), 0.01)})
	if vent_active(tick):
		for v in VENTS:
			if x.pos.distance_to(v) < VENT_RADIUS:
				var res := _damage(x, "chassis", FLAME_DAMAGE, tick, events)
				if float(res["dmg"]) > 0.0:
					events.insert(events.size() - int(res["extra"]), {"k": "hazard", "t": tick, "who": x.idx, "kind": "flame", "part": res["part"], "dmg": snappedf(float(res["dmg"]), 0.01), "hp": snappedf(float(res["hp"]), 0.01)})
				_add_heat(x, FLAME_HEAT, tick, events)


static func _hp_fraction(x: Fighter) -> float:
	var hp := 0.0
	var mx := 0.0
	for slot in x.parts:
		hp += float(x.parts[slot]["hp"])
		mx += float(x.parts[slot]["max"])
	return hp / maxf(1.0, mx)


static func _accuracy(x: Fighter) -> float:
	return float(x.hits) / float(x.shots) if x.shots > 0 else 0.0


static func _max_copy(x: Fighter) -> Dictionary:
	var out := {}
	for slot in x.parts:
		out[slot] = float(x.parts[slot]["max"])
	return out


static func _parts_copy(x: Fighter) -> Dictionary:
	var out := {}
	for slot in x.parts:
		var p: Dictionary = x.parts[slot]
		out[slot] = {"id": p["id"], "hp": snappedf(float(p["hp"]), 0.01), "max": p["max"], "destroyed": p["destroyed"]}
	return out
