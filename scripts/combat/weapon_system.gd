extends RefCounted
## Per-robot weapon behaviours. Robot.fire_weapon / release_weapon /
## robot_tick delegate here. Behaviour is chosen per weapon part from
## data/mechanics/weapons.json (keyed by the part's `model`, falling back by
## kind / dmg_type), while base damage, fire_rate, heat, range and spread
## come from the part itself.
##
## Behaviours:
##   hitscan    instant ray, spread bloom grows with sustained fire, tracer
##   beam       continuous ray while held, damage ticks at tick_rate (10 Hz),
##              heat per second, energy hits heat the TARGET
##   projectile physical slug with drop, direct hit + splash + knockback
##   flame      cone DoT while held, ignites targets (burn heat + DoT)
##   grind      continuous melee sweep while held (saw), ramps on one target
##   charge     hold to charge (fist/club/hammer), release to swing; tap =
##              light hit, full charge = up to max_mult, knockback, stagger
##   combo      fast melee chain (blade); every Nth hit is a cutting finisher
##
## Every model the parts catalog uses has its own entry (C30 step 1): rockets,
## missiles, howitzers and plasma are projectiles, tesla / prism / beam cutter
## beams, chainsaws and drills grind, claws and prods combo, cleavers, maces
## and rams charge. A part's `special` adds an on-hit effect (burn, stagger;
## see Projectile.apply_special); a part's `splash_radius` sizes the blast.
##
## AI note: non-player robots never need to call release_weapon. While they
## hold fire on a charge weapon, the swing auto-releases at a random charge
## in [AI_RELEASE_MIN, AI_RELEASE_MAX] picked when the charge starts.
## The player's charge is cancelled (no swing) if fire stops arriving for
## hold_timeout without a release call.

const Cfg := preload("res://scripts/combat/combat_config.gd")
const Fx := preload("res://scripts/combat/combat_fx.gd")
const ProjectileScript := preload("res://scripts/combat/projectile.gd")
const Magnet := preload("res://scripts/combat/melee_magnet.gd")
const SpecialFx := preload("res://scripts/combat/special_fx.gd")

const AI_RELEASE_MIN := 0.4
const AI_RELEASE_MAX := 1.0
const VISUAL_HIDE_AFTER := 0.06     # beam/flame hidden this long after last fire call
const MELEE_HEIGHTS := [0.0, -0.45]  # sweep ray height offsets from the chest
const SWING_DEPTH := 0.5
const CHAIN_SEGMENTS := 6           # zig-zag pieces per chain arc (a beam uses 14)
const CHARGE_PULLBACK := 0.35

var robot: Robot
var state: Dictionary = {}  # slot -> Dictionary
var _clock: float = 0.0


func _init(r: Robot) -> void:
	robot = r


func _st(slot: String) -> Dictionary:
	if not state.has(slot):
		state[slot] = {
			"bloom": 0.0, "since_shot": 99.0, "hold": 99.0,
			"charging": false, "charge": 0.0, "ai_release_at": 1.0,
			"combo": 0, "combo_timer": 0.0,
			"grind_time": 0.0, "grind_target": null,
			"jitter": Vector2.ZERO, "beam": null, "flame": null, "burst_n": 0,
			"last_aim": Vector3.ZERO, "set_stagger_at": {}, "chain_beams": [],
		}
	return state[slot]


func profile(slot: String) -> Dictionary:
	return Cfg.profile(robot.weapon_data(slot))


func behaviour(slot: String) -> String:
	return String(profile(slot).get("behaviour", "hitscan"))


# =================================================================== tick
func tick(delta: float) -> void:
	_clock += delta
	var hold_timeout := Cfg.num("global", "hold_timeout", 0.15)
	for slot in state:
		var st: Dictionary = state[slot]
		st["hold"] = float(st["hold"]) + delta
		st["since_shot"] = float(st["since_shot"]) + delta
		st["combo_timer"] = maxf(0.0, float(st["combo_timer"]) - delta)
		if float(st["combo_timer"]) <= 0.0:
			st["combo"] = 0
		var prof := profile(slot)
		if float(st["bloom"]) > 0.0 and float(st["since_shot"]) > float(prof.get("bloom_delay", 0.12)):
			st["bloom"] = maxf(0.0, float(st["bloom"]) - float(prof.get("bloom_recover", 9.0)) * delta)
		if float(st["hold"]) > VISUAL_HIDE_AFTER and float(st["hold"]) - delta <= VISUAL_HIDE_AFTER:
			_stop_visuals(st)
			st["grind_time"] = 0.0
			if prof.get("behaviour", "") == "grind":
				_pose(slot, Vector3.ZERO)
		if st["charging"]:
			var lost := not robot.can_act() or robot.is_venting() or not robot.has_weapon(slot)
			if lost or (robot.team == "player" and float(st["hold"]) > hold_timeout):
				_cancel_charge(slot)


func _stop_visuals(st: Dictionary) -> void:
	var b: Node3D = st["beam"]
	if b and is_instance_valid(b):
		b.visible = false
	var f: CPUParticles3D = st["flame"]
	if f and is_instance_valid(f):
		f.emitting = false
	_hide_chain(st, 0)


func release_all() -> void:
	for slot in state:
		_cancel_charge(slot)
		_stop_visuals(state[slot])


# ============================================================== HUD API
func get_charge(slot: String) -> float:
	if not state.has(slot):
		return 0.0
	var st: Dictionary = state[slot]
	return float(st["charge"]) if st["charging"] else 0.0


## Current total spread cone in degrees (base + bloom + damaged arm).
func get_bloom(slot: String) -> float:
	if not robot.parts.has(slot):
		return 0.0
	var w := robot.weapon_data(slot)
	return (float(w.get("spread", 0.0)) + float(_st(slot)["bloom"]) + robot.status.arm_spread(slot)) * robot.aim_mult()


# ============================================================ fire entry
func fire(slot: String, aim: Vector3, extra_spread: float) -> void:
	var st := _st(slot)
	st["hold"] = 0.0
	st["last_aim"] = aim
	if not robot.has_weapon(slot) or not robot.can_act() or robot.is_venting() or robot.status.is_jammed() or _blocked(slot):  # EMP jams the arms
		_stop_visuals(st)
		_cancel_charge(slot)
		return
	var w := robot.weapon_data(slot)
	var prof := profile(slot)
	if _overcharge(slot, w, prof, aim, extra_spread):
		return  # gameplay mods: Overcharge Capacitor (hold to charge, release to fire)
	match String(prof.get("behaviour", "hitscan")):
		"beam":
			_fire_beam(slot, w, prof, aim, extra_spread)
		"flame":
			_fire_flame(slot, w, prof, aim)
		"projectile":
			if _ready(slot):
				_fire_projectile(slot, w, prof, aim, extra_spread)
		"grind":
			if _ready(slot):
				_fire_grind(slot, w, prof, aim)
		"charge":
			_fire_charge(slot, w, prof, aim)
		"combo":
			if _ready(slot):
				_fire_combo(slot, w, prof, aim)
		_:
			if _ready(slot):
				_fire_hitscan(slot, w, prof, aim, extra_spread)


func release(slot: String, aim: Vector3) -> void:
	if not state.has(slot):
		return
	var st: Dictionary = state[slot]
	_stop_visuals(st)
	if st["charging"] and bool(st.get("oc", false)):
		_release_overcharge(slot, aim)
	elif st["charging"]:
		_release_charge(slot, aim)


# ======================================================= overcharge (mods)
## Overcharge Capacitor on a gun or launcher: holding fire charges instead
## of shooting; releasing fires one shot at overcharge_min..overcharge_max
## damage (and heat). Non-player bots release at full charge. Returns true
## while the mod owns this trigger pull.
func _overcharge(slot: String, w: Dictionary, prof: Dictionary, aim: Vector3, extra: float) -> bool:
	var ct := ModFx.wnum(robot, slot, "overcharge_time")
	if ct <= 0.0 or not String(prof.get("behaviour", "hitscan")) in ["hitscan", "projectile"]:
		return false
	var st := _st(slot)
	st["oc_extra"] = extra
	if not st["charging"]:
		if not _ready(slot):
			return true
		st["charging"] = true
		st["oc"] = true
		st["charge"] = 0.0
	st["charge"] = minf(1.0, float(st["charge"]) + _dt() / maxf(0.05, ct / maxf(0.1, robot.status.arm_rate_mult(slot))))
	_pose(slot, Vector3(0, 0, 0.12 * float(st["charge"])))
	if robot.team != "player" and float(st["charge"]) >= 1.0:
		_release_overcharge(slot, aim)
	return true


func _release_overcharge(slot: String, aim: Vector3) -> void:
	var st := _st(slot)
	var c := float(st["charge"])
	st["charging"] = false
	st["oc"] = false
	st["charge"] = 0.0
	_pose(slot, Vector3.ZERO)
	if not robot.has_weapon(slot) or not robot.can_act() or robot.is_venting() or robot.status.is_jammed() or _blocked(slot):
		return
	var w := robot.weapon_data(slot)
	var prof := profile(slot)
	st["shot_mult"] = lerpf(ModFx.wnum(robot, slot, "overcharge_min", 0.7), ModFx.wnum(robot, slot, "overcharge_max", 2.5), c)
	st["shot_heat"] = 1.0 + c
	if String(prof.get("behaviour", "hitscan")) == "projectile":
		_fire_projectile(slot, w, prof, aim, float(st.get("oc_extra", 0.0)))
	else:
		_fire_hitscan(slot, w, prof, aim, float(st.get("oc_extra", 0.0)))
	st["shot_mult"] = 1.0
	st["shot_heat"] = 1.0


## Cooldown done AND the robot agrees the arm may fire. Robot.weapon_ready
## is the single gate subclasses override (e.g. a stunned or disabled arm).
func _ready(slot: String) -> bool:
	return robot.weapon_ready(slot)


## True when weapon_ready says no for a reason other than the cooldown.
func _blocked(slot: String) -> bool:
	return float(robot.cooldowns.get(slot, 0.0)) <= 0.0 and not robot.weapon_ready(slot)


func _set_cooldown(slot: String, interval: float) -> void:
	robot.cooldowns[slot] = interval / maxf(0.1, robot.status.arm_rate_mult(slot))
	robot.fire_load = maxf(robot.fire_load, float(robot.cooldowns[slot]) + HeatModel.firing_grace())


# ============================================================== helpers
func _dt() -> float:
	return robot.get_physics_process_delta_time() if robot.is_inside_tree() else 1.0 / 60.0


func _tick_interval() -> float:
	return 1.0 / maxf(1.0, Cfg.num("global", "tick_rate", 10.0))


func _muzzle_pos(slot: String) -> Vector3:
	var m: Node3D = robot.muzzles.get(slot)
	return m.global_position if m and m.is_inside_tree() else robot.chest_point()


func _hostile(t: Robot) -> bool:
	if t == null or t == robot or t.team == robot.team or t.untouchable:  # Tyler 12/18 #6
		return false
	return not t.dead or t.is_shreddable_wreck()  # wreck shredding: wrecks stay shootable


## One direct weapon hit: tags the hit with the firing slot (progression,
## ModFx armour piercing / execute / kills), then the slot's gameplay mods.
func _land(slot: String, t: Robot, part_slot: String, dmg: float, dt: String, tick: bool) -> void:
	robot.hit_weapon_slot = slot  # progression: the hit knows which weapon landed it
	robot.fx_slot = slot
	t.take_hit(part_slot, dmg, dt, robot)
	robot.hit_weapon_slot = ""
	ModFx.on_weapon_hit(robot, slot, t, part_slot, dmg, dt, tick)  # gameplay mods
	robot.fx_slot = ""


## Damage multiplier from the robot itself (enemy damage_mult, redline).
func _out_mult() -> float:
	var m := robot.damage_mult * PartTraits.out_mult(robot)  # part traits: Heat Fury, Cold Focus, Momentum
	if robot.heat >= Cfg.num("redline", "threshold", 85.0):
		m *= Cfg.num("redline", "damage_mult", 1.15)
	return m


## Redline gamble: firing hot may cook your own core. `scale` lets
## high-frequency ticks roll a proportionally smaller chance.
func _redline_risk(scale: float) -> void:
	var rl := Cfg.section("redline")
	if robot.heat < float(rl.get("threshold", 85.0)):
		return
	if randf() < float(rl.get("self_damage_chance", 0.05)) * scale:
		robot._log("%s: REDLINE - core scorched!" % robot.display_name)
		if robot is PlayerRobot:
			robot.set_meta(RunEndScreen.CAUSE_META, "Redline: your own core cooked")  # C27
		robot.take_hit("core", float(rl.get("self_damage", 4.0)), "kinetic", null)


func _spread_dir(dir: Vector3, spread_deg: float) -> Vector3:
	var spread := deg_to_rad(spread_deg)
	if spread <= 0.0:
		return dir
	var axis := dir.cross(Vector3.UP)
	if axis.length() < 0.01:
		axis = Vector3.RIGHT
	dir = dir.rotated(axis.normalized(), randf_range(-spread, spread))
	return dir.rotated(Vector3.UP, randf_range(-spread, spread))


func _aim_dir(from: Vector3, aim: Vector3) -> Vector3:
	var d := aim - from
	if d.length() < 0.01:
		d = -robot.global_transform.basis.z
	return d.normalized()


## Ray against world + hitboxes. Returns {end, robot, slot}.
func _ray(from: Vector3, to: Vector3, from_inside: bool = false, skip: Array[RID] = []) -> Dictionary:
	var res := {"end": to, "robot": null, "slot": "", "rid": RID()}
	if not robot.is_inside_tree():
		return res
	var ex: Array[RID] = robot.exclude_rids
	if not skip.is_empty():
		ex = robot.exclude_rids.duplicate()
		ex.append_array(skip)
	var q := PhysicsRayQueryParameters3D.create(from, to, Robot.RAY_MASK, ex)
	q.collide_with_areas = true
	q.collide_with_bodies = true
	q.hit_from_inside = from_inside
	var hit := robot.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		res["end"] = hit["position"]
		var col: Object = hit["collider"]
		if col is Area3D and col.has_meta("robot"):
			res["robot"] = col.get_meta("robot")
			res["slot"] = String(col.get_meta("slot"))
			res["rid"] = (col as Area3D).get_rid()
	return res


# =============================================================== hitscan
## More Parts (2026-12-19) profile keys on top of plain hitscan:
##   pellets       rays per shot (the part's own `pellets` wins); each ray
##                 rolls its own spread (+ pellet_spread deg) and deals the
##                 part's full `damage`, so dps = damage x fire_rate x pellets
##   burst         shots per trigger cycle, burst_interval s apart; the pause
##                 after a burst keeps the AVERAGE rate at the part's
##                 fire_rate, so the listed dps stays honest
##   pull          a hit yanks the target toward the shooter (m/s impulse)
func _fire_hitscan(slot: String, w: Dictionary, prof: Dictionary, aim: Vector3, extra: float) -> void:
	var st := _st(slot)
	_set_cooldown(slot, _shot_interval(st, w, prof))
	var mult := _out_mult() * float(st.get("shot_mult", 1.0))
	robot.add_heat(float(w.get("heat", 0)) * float(st.get("shot_heat", 1.0)))
	var from := _muzzle_pos(slot)
	var spread := get_bloom(slot) + extra
	var pellets := maxi(1, int(w.get("pellets", prof.get("pellets", 1))))
	if pellets > 1:
		spread += float(prof.get("pellet_spread", 0.0))
	var dt := String(w.get("dmg_type", "kinetic"))
	var last_end := from
	var pulled := {}
	var hit_dmg := float(w.get("damage", 0)) * mult
	var pierce_n := _pierce_n(prof)
	var pc := Cfg.special("pierce")
	for i in pellets:
		var dir := _spread_dir(_aim_dir(from, aim), spread)
		var far := from + dir * float(w.get("range", 30))
		var skip: Array[RID] = []
		var r := _ray(from, far)
		var step := 0
		while true:
			var t: Robot = r["robot"]
			if not _hostile(t):
				break
			var was_wreck := t.dead
			var d := hit_dmg * pow(float(pc.get("falloff", 0.6)), step)
			_land(slot, t, r["slot"], d, dt, false)
			ProjectileScript.apply_special(t, String(prof.get("special", "")), robot, true,
				_ctx(slot, w, prof, d, dt, false, r["end"]))
			if float(prof.get("pull", 0.0)) > 0.0 and not pulled.has(t) and not t.dead:
				pulled[t] = true
				_pull(t, float(prof["pull"]))
			# Pierce: the slug carries on through this part and strikes the next
			# one in its path (same bot or the next), weaker each time.
			if step >= pierce_n or was_wreck:
				break
			step += 1
			skip.append(r["rid"])
			SpecialFx.sparks(robot.get_parent(), r["end"], Fx.color_for(dt), 5, 4.0, 0.25)
			r = _ray(r["end"] + dir * 0.05, far, false, skip)
		if step > 0:
			SpecialFx.cue(robot, "fx_pierce", -4.0, 0.12)
		Fx.spawn_tracer(robot.get_parent(), from, r["end"], dt, float(prof.get("tracer_width", 0.07)), w)
		last_end = r["end"]
	st["bloom"] = minf(float(prof.get("bloom_max", 6.0)), float(st["bloom"]) + float(prof.get("bloom_per_shot", 0.0)))
	st["since_shot"] = 0.0
	Fx.muzzle_flash(robot.muzzles.get(slot), dt, w)
	_recoil(slot, 0.12 if pellets == 1 else 0.22)
	_redline_risk(1.0)
	robot.weapon_fired.emit(slot, from, last_end)


## Extra parts a shot carries on through (the Needle Rail's `pierce`), 0 for
## any weapon whose special isn't pierce.
func _pierce_n(prof: Dictionary) -> int:
	if String(prof.get("special", "")) != "pierce":
		return 0
	return maxi(0, int(prof.get("pierce", Cfg.special("pierce").get("extra_hits", 2))))


## What apply_special needs to know about a hit (see Projectile.apply_special).
func _ctx(slot: String, w: Dictionary, prof: Dictionary, dmg: float, dt: String, tick: bool, point: Vector3) -> Dictionary:
	return {"prof": prof, "w": w, "slot": slot, "dmg": dmg, "dt": dt, "tick": tick, "point": point}


## Seconds until the next shot. Burst weapons fire `burst` shots
## burst_interval apart, then pause so the average rate is the part's
## fire_rate. A trigger let go mid-burst starts a fresh burst next time.
func _shot_interval(st: Dictionary, w: Dictionary, prof: Dictionary) -> float:
	var base := 1.0 / maxf(0.1, float(w.get("fire_rate", 1.0)))
	var n := int(prof.get("burst", 0))
	if n <= 1:
		return base
	var gap := float(prof.get("burst_interval", 0.07))
	if float(st["since_shot"]) > base * float(n):
		st["burst_n"] = 0
	st["burst_n"] = int(st.get("burst_n", 0)) + 1
	if int(st["burst_n"]) < n:
		return gap
	st["burst_n"] = 0
	return maxf(gap, base * float(n) - gap * float(n - 1))


## Grapple: shove `t` toward this robot (knockback resists heavy targets).
func _pull(t: Robot, strength: float) -> void:
	var d := robot.global_position - t.global_position
	d.y = 0.0
	if d.length() < 2.5:
		return
	t.apply_knockback(d.normalized() * strength)


# ================================================================== chain
## Chain special (Arc Caster, Tempest Coil, Stormcaller Spindle, Ninefold
## Halo): a tesla hit forks on to other live hostile bots, nearest first,
## each within chain `radius` m of the last with a clear line. An arc deals
## `mult` of the hit, and each jump after the first `falloff` less. One-on-one
## there is nothing to fork to, so a lone target only takes the main beam.
## `ctx` is the hit (see Projectile.apply_special); `first` the bot it hit.
func chain_arc(slot: String, ctx: Dictionary, first: Robot) -> void:
	var st := _st(slot)
	var prof: Dictionary = ctx.get("prof", {})
	var c := Cfg.special("chain")
	var jumps := int(prof.get("chain", c.get("jumps", 2)))
	var base := float(ctx.get("dmg", 0.0)) * float(c.get("mult", 0.5))
	var used := 0
	if jumps > 0 and base > 0.0 and robot.is_inside_tree() and first != null:
		var radius := float(c.get("radius", 6.0))
		var fall := float(c.get("falloff", 0.8))
		var dt := String(ctx.get("dt", "energy"))
		var tick := bool(ctx.get("tick", false))
		var space := robot.get_world_3d().direct_space_state
		var done: Array = [first]
		var cur: Robot = first
		var d := base
		for j in jumps:
			var best: Robot = null
			var best_d := radius
			var from_p := cur.chest_point()
			for n in robot.get_tree().get_nodes_in_group(Robot.GROUP):
				var r := n as Robot
				if r == null or r.dead or r.linked_out or done.has(r) or not _hostile(r):
					continue
				var dist := r.chest_point().distance_to(from_p)
				if dist >= best_d:
					continue
				var q := PhysicsRayQueryParameters3D.create(from_p, r.chest_point(), 1, robot.exclude_rids)
				if not space.intersect_ray(q).is_empty():
					continue
				best = r
				best_d = dist
			if best == null:
				break
			if j > 0:
				d *= fall
			_land(slot, best, "chassis", d, dt, tick)
			_draw_chain(st, used, ctx.get("w", {}), from_p, best.chest_point())
			used += 1
			done.append(best)
			cur = best
		if used > 0:
			SpecialFx.cue(first, "fx_chain", -7.0, 0.3)
	_hide_chain(st, used)


## Arc `i` of this weapon's chain pool, drawn between two chests. The pool
## grows to the most arcs the weapon has used and is reused after that.
func _draw_chain(st: Dictionary, i: int, w: Dictionary, a: Vector3, b: Vector3) -> void:
	var pool: Array = st["chain_beams"]
	while pool.size() <= i:
		pool.append(Fx.make_beam(robot, w, 0.05, CHAIN_SEGMENTS))
	var beam: Node3D = pool[i]
	if not is_instance_valid(beam):
		beam = Fx.make_beam(robot, w, 0.05, CHAIN_SEGMENTS)
		pool[i] = beam
	Fx.update_beam(beam, a, b, _clock)


## Hides chain arcs from index `from` on (all of them with 0).
func _hide_chain(st: Dictionary, from: int) -> void:
	var pool: Array = st["chain_beams"]
	for i in range(from, pool.size()):
		if is_instance_valid(pool[i]):
			(pool[i] as Node3D).visible = false


# ================================================================== beam
func _fire_beam(slot: String, w: Dictionary, prof: Dictionary, aim: Vector3, extra: float) -> void:
	var st := _st(slot)
	var dt := String(w.get("dmg_type", "energy"))
	var from := _muzzle_pos(slot)
	var dir := _aim_dir(from, aim)
	var ticking := _ready(slot)
	if ticking:
		# Aim wobble re-rolls per tick, so the beam drifts rather than strobes.
		var s := deg_to_rad((float(w.get("spread", 0.0)) + robot.status.arm_spread(slot)) * robot.aim_mult() + extra)
		st["jitter"] = Vector2(randf_range(-s, s), randf_range(-s, s))
	var j: Vector2 = st["jitter"]
	var axis := dir.cross(Vector3.UP)
	if axis.length() > 0.01:
		dir = dir.rotated(axis.normalized(), j.y)
	dir = dir.rotated(Vector3.UP, j.x)
	var r := _ray(from, from + dir * float(w.get("range", 60)))
	if st["beam"] == null or not is_instance_valid(st["beam"]):
		st["beam"] = Fx.make_beam(robot, w, float(prof.get("beam_width", 0.09)))
	Fx.update_beam(st["beam"], from, r["end"], _clock)
	if not ticking:
		return
	var iv := _tick_interval()
	_set_cooldown(slot, iv)
	var rate := float(w.get("fire_rate", 1.0))
	var mult := _out_mult()
	robot.add_heat(float(w.get("heat", 0)) * rate * iv)
	var t: Robot = r["robot"]
	mult *= _beam_ramp(st, prof, t if _hostile(t) else null, iv)
	if _hostile(t):
		var dmg := float(w.get("damage", 0)) * rate * iv * float(prof.get("dps_mult", 1.0)) * mult
		_land(slot, t, r["slot"], dmg, dt, true)
		_tick_special(st, slot, w, prof, t, dmg, dt, r["end"])
	if st["chain_beams"].size() > 0 and (not _hostile(t) or String(prof.get("special", "")) != "chain"):
		_hide_chain(st, 0)
	st["since_shot"] = 0.0
	_redline_risk(rate * iv)
	robot.weapon_fired.emit(slot, from, r["end"])


## Focus beams (profile ramp_time): damage climbs from ramp_min to ramp_max
## while the beam stays on one target; a new target or letting go resets it
## (tick() clears grind_time when the trigger is released).
func _beam_ramp(st: Dictionary, prof: Dictionary, t: Robot, iv: float) -> float:
	if not prof.has("ramp_time"):
		return 1.0
	if t != null and t == st["grind_target"]:
		st["grind_time"] = float(st["grind_time"]) + iv
	else:
		st["grind_time"] = 0.0
	st["grind_target"] = t
	return lerpf(float(prof.get("ramp_min", 1.0)), float(prof.get("ramp_max", 1.0)),
		clampf(float(st["grind_time"]) / maxf(0.01, float(prof["ramp_time"])), 0.0, 1.0))


# ================================================================= flame
func _fire_flame(slot: String, w: Dictionary, prof: Dictionary, aim: Vector3) -> void:
	var st := _st(slot)
	var cone := float(prof.get("cone_deg", 28.0))
	var reach := float(w.get("range", prof.get("range", 8.0)))
	reach = minf(reach, float(prof.get("range", reach)))
	var from := _muzzle_pos(slot)
	var dir := _aim_dir(from, aim)
	var muzzle: Node3D = robot.muzzles.get(slot)
	if muzzle and (st["flame"] == null or not is_instance_valid(st["flame"])):
		st["flame"] = Fx.make_flame(muzzle, cone * 0.5, reach, w)
	if is_instance_valid(st["flame"]):
		var flame: CPUParticles3D = st["flame"]
		flame.direction = flame.global_basis.inverse() * dir
		flame.emitting = true
	if not _ready(slot):
		return
	var iv := _tick_interval()
	_set_cooldown(slot, iv)
	var rate := float(w.get("fire_rate", 1.0))
	var mult := _out_mult()
	robot.add_heat(float(w.get("heat", 0)) * rate * iv)
	var dt := String(w.get("dmg_type", "energy"))
	var dmg := float(w.get("damage", 0)) * rate * iv * float(prof.get("dps_mult", 1.0)) * mult
	for t in cone_targets(from, dir, reach, cone):
		var r: Robot = t["robot"]
		_land(slot, r, String(t["slot"]), dmg, dt, true)
		if r.dead:
			continue  # wreck shredding: wrecks don't burn
		r.ignite(float(prof.get("burn_time", 3.0)), float(prof.get("burn_dps", 4.0)), float(prof.get("burn_heat_per_sec", 7.0)), robot)
	st["since_shot"] = 0.0
	_redline_risk(rate * iv)
	robot.weapon_fired.emit(slot, from, from + dir * reach)


## Hostile robots inside a cone (full angle `cone_deg`) with world line of
## sight. Each entry: {robot, slot} where slot is the intact part nearest
## the cone origin (flames lick the facing part).
func cone_targets(from: Vector3, dir: Vector3, reach: float, cone_deg: float) -> Array:
	var out: Array = []
	if not robot.is_inside_tree():
		return out
	var space := robot.get_world_3d().direct_space_state
	for n in robot.get_tree().get_nodes_in_group(Robot.GROUP):
		var r := n as Robot
		if not _hostile(r):
			continue
		var to := r.chest_point() - from
		var dist := to.length()
		if dist > reach + 0.8 or dist < 0.01:
			continue
		# Allow for the target's bulk so the edge of the cone still licks it.
		var allowance := rad_to_deg(atan2(0.6, dist))
		if rad_to_deg(dir.angle_to(to)) > cone_deg * 0.5 + allowance:
			continue
		var q := PhysicsRayQueryParameters3D.create(from, r.chest_point(), 1, robot.exclude_rids)
		if not space.intersect_ray(q).is_empty():
			continue
		var best := "chassis"
		var best_d := INF
		for s in r.parts:
			if r.parts[s]["destroyed"]:
				continue
			var pv: Node3D = r.pivots.get(s)
			if pv and pv.global_position.distance_to(from) < best_d:
				best_d = pv.global_position.distance_to(from)
				best = s
		out.append({"robot": r, "slot": best})
	return out


# ============================================================ projectile
func _fire_projectile(slot: String, w: Dictionary, prof: Dictionary, aim: Vector3, extra: float) -> void:
	var st := _st(slot)
	_set_cooldown(slot, 1.0 / maxf(0.1, float(w.get("fire_rate", 1.0))))
	var mult := _out_mult() * float(st.get("shot_mult", 1.0))
	robot.add_heat(float(w.get("heat", 0)) * float(st.get("shot_heat", 1.0)))
	var from := _muzzle_pos(slot)
	var dir := _spread_dir(_aim_dir(from, aim), (float(w.get("spread", 0.0)) + robot.status.arm_spread(slot)) * robot.aim_mult() + extra)
	var speed := float(prof.get("speed", 65.0)) * maxf(0.2, 1.0 + ModFx.wnum(robot, slot, "proj_speed_pct") / 100.0)  # gameplay mods: Seeker Lock
	var dt := String(w.get("dmg_type", "kinetic"))
	var parent := robot.get_parent()
	if parent:
		var p: Node3D = ProjectileScript.new()
		parent.add_child(p)
		p.setup(robot, slot, from, dir * speed, prof, float(w.get("damage", 0)) * mult, dt, float(w.get("range", 70)), w)
	Fx.muzzle_flash(robot.muzzles.get(slot), dt, w)
	_recoil(slot, 0.3)
	# Small recoil shove on the shooter.
	robot.apply_knockback(-Vector3(dir.x, 0, dir.z).normalized() * float(prof.get("knockback", 7.0)) * 0.15)
	_redline_risk(1.0)
	robot.weapon_fired.emit(slot, from, aim)


# ================================================================= melee
## Forgiving melee check: a fan of rays across `arc_deg` at chest and hip
## height. Returns one entry per hostile robot hit: {robot, slot, point},
## choosing the hit closest to the aim centre.
func sweep(aim: Vector3, arc_deg: float, rays: int, reach: float) -> Array:
	var from := robot.chest_point()
	var dir := _aim_dir(from, aim)
	var best: Dictionary = {}  # Robot -> entry
	rays = maxi(1, rays)
	for hi in MELEE_HEIGHTS.size():
		var o := from + Vector3(0, float(MELEE_HEIGHTS[hi]), 0)
		for i in rays:
			var f := 0.5 if rays == 1 else float(i) / float(rays - 1)
			var ang := deg_to_rad(lerpf(-arc_deg * 0.5, arc_deg * 0.5, f))
			var d := dir.rotated(Vector3.UP, ang)
			var r := _ray(o, o + d * reach, true)
			var t: Robot = r["robot"]
			if not _hostile(t):
				continue
			var score := absf(ang) + hi * 0.01
			if not best.has(t) or score < float(best[t]["score"]):
				best[t] = {"robot": t, "slot": r["slot"], "point": r["end"], "score": score}
	return best.values()


func _melee_reach(w: Dictionary, prof: Dictionary) -> float:
	return float(w.get("range", 3.0)) + float(prof.get("reach_bonus", 1.0)) + float((w.get("mod_fx", {}) as Dictionary).get("reach_add", 0.0))  # gameplay mods: Lunge Servos


## Gameplay mods (Lunge Servos): multiplier on a swing's lunge.
func _lunge_mult(slot: String) -> float:
	return maxf(0.0, 1.0 + ModFx.wnum(robot, slot, "lunge_pct") / 100.0)


## C69 melee magnetism (scripts/combat/melee_magnet.gd). For robots that opt
## in (the player in the headset), bends a lunging swing up to max_bend_deg
## toward the best hostile in a short cone and adds a pull that closes the
## gap. It never lengthens the sweep: a swing only lands on a target inside
## the weapon's own reach (Tyler 12/23: hits must need range, not just aim).
## Returns {aim, fwd (flat unit lunge direction), pull_v (extra lunge speed),
## reach, target}.
## Without a target (or for AI) it is the plain swing.
func _magnetize(slot: String, w: Dictionary, prof: Dictionary, aim: Vector3, arc_deg: float) -> Dictionary:
	var from := robot.chest_point()
	var fwd := _aim_dir(from, aim)
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var reach := _melee_reach(w, prof)
	var out := {"aim": aim, "fwd": fwd, "pull_v": 0.0, "reach": reach, "target": null}
	if not Magnet.active_for(robot):
		return out
	var tgt := Magnet.find_target(robot, fwd, reach, arc_deg)
	if tgt.is_empty():
		return out
	var t: Robot = tgt["robot"]
	var b := Magnet.bend(tgt)
	var bent := fwd.rotated(Vector3.UP, b).normalized()
	var pull := Magnet.pull(tgt)
	# Knockback speed decays exponentially, so distance = speed / decay.
	out["pull_v"] = pull * Cfg.num("knockback", "decay", 7.0)
	out["fwd"] = bent
	out["target"] = t
	# Sweep centre: along the bent heading, at the target's chest height.
	var d := maxf(1.0, from.distance_to(t.chest_point()))
	out["aim"] = from + bent * d + Vector3(0, t.chest_point().y - from.y, 0)
	if robot.has_method("on_melee_magnet"):
		robot.call("on_melee_magnet", slot, t, float(tgt["angle"]))
	return out


func _fire_grind(slot: String, w: Dictionary, prof: Dictionary, aim: Vector3) -> void:
	var st := _st(slot)
	var iv := _tick_interval()
	_set_cooldown(slot, iv)
	var rate := float(w.get("fire_rate", 1.0))
	var mult := _out_mult()
	robot.add_heat(float(w.get("heat", 0)) * rate * iv)
	var hits := sweep(aim, float(prof.get("arc_deg", 50.0)), int(prof.get("rays", 5)), _melee_reach(w, prof))
	var first: Robot = hits[0]["robot"] if hits.size() > 0 else null
	if first != null and first == st["grind_target"]:
		st["grind_time"] = float(st["grind_time"]) + iv
	else:
		st["grind_time"] = 0.0
	st["grind_target"] = first
	var ramp := lerpf(float(prof.get("ramp_min", 0.85)), float(prof.get("ramp_max", 1.25)),
		clampf(float(st["grind_time"]) / maxf(0.01, float(prof.get("ramp_time", 1.2))), 0.0, 1.0))
	var dmg := float(w.get("damage", 0)) * rate * iv * ramp * mult
	var dt := String(w.get("dmg_type", "cutting"))
	var end := robot.chest_point() + _aim_dir(robot.chest_point(), aim) * _melee_reach(w, prof)
	for h in hits:
		_land(slot, (h["robot"] as Robot), String(h["slot"]), dmg, dt, true)
		_tick_special(st, slot, w, prof, h["robot"], dmg, dt, h["point"])
		end = h["point"]
	_jitter(slot)
	st["since_shot"] = 0.0
	_redline_risk(rate * iv)
	robot.weapon_fired.emit(slot, robot.chest_point(), end)


## On-hit special for one beam / grind tick. A weapon's own stagger stays
## off for ticks (it would land every frame), but a set-granted stagger
## (C79 4-piece Hydraulic) lands at most once per specials.stagger
## tick_interval on each target.
func _tick_special(st: Dictionary, slot: String, w: Dictionary, prof: Dictionary, t: Robot, dmg: float, dt: String, point: Vector3) -> void:
	var sp := String(prof.get("special", ""))
	var allow := false
	if sp == "stagger" and String(w.get("set_special", "")) == "stagger" and t != null:
		var last: Dictionary = st["set_stagger_at"]
		var key := t.get_instance_id()
		var iv := float(Cfg.special("stagger").get("tick_interval", 1.0))
		if not last.has(key) or _clock - float(last[key]) >= iv:
			last[key] = _clock
			allow = true
	ProjectileScript.apply_special(t, sp, robot, allow, _ctx(slot, w, prof, dmg, dt, true, point))


func _fire_charge(slot: String, w: Dictionary, prof: Dictionary, aim: Vector3) -> void:
	var st := _st(slot)
	if not st["charging"]:
		if not _ready(slot):
			return
		st["charging"] = true
		st["charge"] = 0.0
		st["ai_release_at"] = randf_range(AI_RELEASE_MIN, AI_RELEASE_MAX)
	var ct := float(prof.get("charge_time", 0.9)) / maxf(0.1, robot.status.arm_rate_mult(slot))
	st["charge"] = minf(1.0, float(st["charge"]) + _dt() / maxf(0.05, ct))
	robot.fire_load = maxf(robot.fire_load, HeatModel.firing_grace())
	_pose(slot, Vector3(0, 0, CHARGE_PULLBACK * float(st["charge"])))
	if _auto_release() and float(st["charge"]) >= float(st["ai_release_at"]):
		_release_charge(slot, aim)


func _cancel_charge(slot: String) -> void:
	var st := _st(slot)
	if st["charging"]:
		st["charging"] = false
		st["oc"] = false
		st["charge"] = 0.0
		_pose(slot, Vector3.ZERO)


func _release_charge(slot: String, aim: Vector3) -> void:
	var st := _st(slot)
	var c := float(st["charge"])
	st["charging"] = false
	st["charge"] = 0.0
	if not robot.has_weapon(slot) or not robot.can_act() or robot.is_venting() or robot.status.is_jammed() or _blocked(slot):
		_pose(slot, Vector3.ZERO)
		return
	var w := robot.weapon_data(slot)
	var prof := profile(slot)
	_set_cooldown(slot, 1.0 / maxf(0.1, float(w.get("fire_rate", 1.0))))
	var full := c >= float(prof.get("full_at", 0.95))
	var mult := lerpf(float(prof.get("tap_mult", 1.0)), float(prof.get("max_mult", 2.2)), c) * _out_mult()
	robot.add_heat(float(w.get("heat", 0)) * (1.0 + float(prof.get("heat_charge_mult", 0.5)) * c))
	var mag := _magnetize(slot, w, prof, aim, float(prof.get("arc_deg", 70.0)))
	aim = mag["aim"]
	var fwd: Vector3 = mag["fwd"]
	robot.status.apply_knockback(fwd * (float(prof.get("lunge", 4.0)) * _lunge_mult(slot) * (0.3 + 0.7 * c) + float(mag["pull_v"])), true)
	var hits := sweep(aim, float(prof.get("arc_deg", 70.0)), int(prof.get("rays", 7)), float(mag["reach"]))
	var dt := String(w.get("dmg_type", "kinetic"))
	var end := robot.chest_point() + _aim_dir(robot.chest_point(), aim) * _melee_reach(w, prof)
	for h in hits:
		var t: Robot = h["robot"]
		_land(slot, t, String(h["slot"]), float(w.get("damage", 0)) * mult, dt, false)
		var push := t.global_position - robot.global_position
		push.y = 0.0
		t.apply_knockback(push.normalized() * float(prof.get("knockback", 8.0)) * c)
		if full:
			t.stagger()
		# On-hit special (burn; C79 set burn on a fist or club). A full swing
		# already staggered; a set-granted stagger also lands on a tap.
		ProjectileScript.apply_special(t, String(prof.get("special", "")), robot,
			not full and String(w.get("set_special", "")) == "stagger",
			_ctx(slot, w, prof, float(w.get("damage", 0)) * mult, dt, false, h["point"]))
		end = h["point"]
	_pose(slot, Vector3.ZERO)
	_swing(slot, SWING_DEPTH * (1.0 + c))
	_redline_risk(1.0)
	robot.weapon_fired.emit(slot, robot.chest_point(), end)


func _fire_combo(slot: String, w: Dictionary, prof: Dictionary, aim: Vector3) -> void:
	var st := _st(slot)
	_set_cooldown(slot, 1.0 / maxf(0.1, float(w.get("fire_rate", 1.0))))
	st["combo"] = (int(st["combo"]) + 1) if float(st["combo_timer"]) > 0.0 else 1
	st["combo_timer"] = float(prof.get("combo_window", 0.9))
	var finisher := int(st["combo"]) >= int(prof.get("combo_length", 3))
	var mult := _out_mult() * (float(prof.get("finisher_mult", 1.8)) if finisher else 1.0)
	var dt := String(prof.get("finisher_dmg_type", "cutting")) if finisher else String(w.get("dmg_type", "cutting"))
	robot.add_heat(float(w.get("heat", 0)))
	var mag := _magnetize(slot, w, prof, aim, float(prof.get("arc_deg", 85.0)))
	aim = mag["aim"]
	var fwd: Vector3 = mag["fwd"]
	robot.status.apply_knockback(fwd * (float(prof.get("lunge", 2.5)) * _lunge_mult(slot) + float(mag["pull_v"])), true)
	var hits := sweep(aim, float(prof.get("arc_deg", 85.0)), int(prof.get("rays", 7)), float(mag["reach"]))
	var end := robot.chest_point() + _aim_dir(robot.chest_point(), aim) * _melee_reach(w, prof)
	for h in hits:
		var t: Robot = h["robot"]
		_land(slot, t, String(h["slot"]), float(w.get("damage", 0)) * mult, dt, false)
		ProjectileScript.apply_special(t, String(prof.get("special", "")), robot, true,
			_ctx(slot, w, prof, float(w.get("damage", 0)) * mult, dt, false, h["point"]))
		if finisher:
			var push := t.global_position - robot.global_position
			push.y = 0.0
			t.apply_knockback(push.normalized() * float(prof.get("finisher_knockback", 4.0)))
		end = h["point"]
	if finisher:
		st["combo"] = 0
		st["combo_timer"] = 0.0
	_swing(slot, SWING_DEPTH * (1.6 if finisher else 1.0))
	_redline_risk(1.0)
	robot.weapon_fired.emit(slot, robot.chest_point(), end)


## Current blade chain position (0 = idle). For HUD / tests.
func get_combo(slot: String) -> int:
	return int(_st(slot)["combo"]) if state.has(slot) else 0


# =============================================================== visuals
func _rest(slot: String) -> Variant:
	var pv: Node3D = robot.pivots.get(slot)
	if pv == null:
		return null
	if not pv.has_meta("rest_pos"):
		pv.set_meta("rest_pos", pv.position)
	return pv.get_meta("rest_pos")


func _pose(slot: String, offset: Vector3) -> void:
	var rest: Variant = _rest(slot)
	if rest != null:
		(robot.pivots[slot] as Node3D).position = (rest as Vector3) + offset


## Melee thrust: snaps out (expo ease-out), holds a beat, eases home.
## RobotAnim adds the arc, chop and torso twist (weapon_kick). The offset is
## re-read against the arm's live rest each step, so the body bob carries
## through. Visual only: the hit already landed.
func _swing(slot: String, depth: float) -> void:
	var rest: Variant = _rest(slot)
	if rest == null or not robot.is_inside_tree():
		return
	_anim_kick(slot, depth, true)
	var tw := _arm_tween(slot)
	var out := Vector3(0, 0, -depth)
	tw.tween_method(_arm_at.bind(slot), Vector3.ZERO, out, 0.07).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.03)
	tw.tween_method(_arm_at.bind(slot), out, Vector3.ZERO, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Gun recoil: the arm slams back, then returns with a small forward
## overshoot (back ease-out); RobotAnim adds the muzzle climb.
func _recoil(slot: String, depth: float) -> void:
	var rest: Variant = _rest(slot)
	if rest == null or not robot.is_inside_tree():
		return
	_anim_kick(slot, depth, false)
	_pose(slot, Vector3(0, 0, depth))
	var tw := _arm_tween(slot)
	tw.tween_method(_arm_at.bind(slot), Vector3(0, 0, depth), Vector3.ZERO, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


var _arm_tweens := {}   # slot -> Tween (a new shot replaces the last one's)


func _arm_tween(slot: String) -> Tween:
	var old: Variant = _arm_tweens.get(slot)
	if old is Tween and (old as Tween).is_valid():
		(old as Tween).kill()
	var tw := robot.create_tween()
	_arm_tweens[slot] = tw
	return tw


func _arm_at(offset: Vector3, slot: String) -> void:
	if robot.pivots.get(slot) is Node3D and is_instance_valid(robot.pivots[slot]):
		_pose(slot, offset)


func _anim_kick(slot: String, depth: float, melee: bool) -> void:
	var vr: Variant = robot.get("visual_root")
	if vr is Node and is_instance_valid(vr):
		var a := (vr as Node).get_node_or_null("Anim")
		if a and a.has_method("weapon_kick"):
			a.call("weapon_kick", slot, depth, melee)


func _jitter(slot: String) -> void:
	_pose(slot, Vector3(randf_range(-0.03, 0.03), randf_range(-0.03, 0.03), -0.08))


## Non-player robots without a brain that times its own releases swing
## automatically. EnemyRobot's AIBrain calls release_weapon itself.
func _auto_release() -> bool:
	if robot.team == "player":
		return false
	return not ("brain" in robot and robot.get("brain") != null)
