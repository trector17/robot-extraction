class_name ModFx
extends RefCounted
## Gameplay mods: attachments that change HOW a robot plays, not just its
## numbers. Data: data/attachments/62_mods.json ("effects" per mod). The
## effects of mounted mods sum into each effective part's "mod_fx"
## (Attachments.apply) and into the robot-wide stats["mod_fx"]
## (BuildStats.compute), so a robot pays nothing when it has none.
##
## Weapon effects (read from the firing weapon's part, robot.weapon_data):
##   ricochet, ricochet_range           direct hit bounces to a 2nd hostile
##   ignite_time, ignite_dps, ignite_heat  hits set the target burning
##   arc_frac, arc_jumps, arc_range      hits arc to nearby hostiles (energy)
##   overcharge_time, overcharge_max, overcharge_min  hold to charge a shot
##   noise_pct                           AI hearing range of the shots
##   armor_pierce (0..1), plating_bonus_pct  ignores armour / reflect
##   knockback, stagger_chance           hits shove (and may stagger)
##   kill_repair, kill_cool              a kill repairs your worst part
##   homing, homing_cone, proj_speed_pct projectiles steer onto targets
##   bleed_dps, bleed_time               hits make the target bleed
##   lunge_pct, reach_add                melee lunges further
##   execute_below, execute_pct, execute_else_pct  finisher on worn parts
## Robot effects (stats["mod_fx"], any part):
##   reflect                             share of hits sent back
##   shield_hp, shield_regen, shield_delay  regenerating damage shield
##   emergency_vent_to, emergency_cd     overheat becomes an instant vent
##   vent_dump, vent_dump_range, vent_cd_pct  venting cooks nearby hostiles
##   heat_gen_pct, fire_rate_pct         overclock
##   dash_charges, dash_speed_pct, dash_heat_pct  extra dash charges
##   pickup_range_pct, loot_pull         magnetic pickups
##   stealth_pct, suspicion_pct          AI sight range / suspicion vs you
##   scan_radius                         unsearched containers show contents
##   parry_window_add, parry_riposte, guard_heat_pct  melee guard
##
## Hooks (all one-liners in the shared code): Robot.take_hit / add_heat /
## robot_tick, WeaponSystem (on-hit, overcharge, lunge), Projectile
## (homing, on-hit), CombatStatus (vent, fire rate), AIDirector (noise),
## AIBrain (stealth), PlayerRobot (dash, pickups, scanner), DashGuard (parry).

const Fx := preload("res://scripts/combat/combat_fx.gd")
const DOT_TYPES := ["burn", "bleed", "reflect", "arc"]


# ------------------------------------------------------------------ reads
static func weapon(r: Robot, slot: String) -> Dictionary:
	if r == null or slot == "" or not r.parts.has(slot):
		return {}
	var fx: Variant = r.weapon_data(slot).get("mod_fx", {})
	return fx if fx is Dictionary else {}


static func wnum(r: Robot, slot: String, key: String, fallback: float = 0.0) -> float:
	return float(weapon(r, slot).get(key, fallback))


static func robot_fx(r: Object) -> Dictionary:
	var rb := r as Robot
	if rb == null or not is_instance_valid(rb):
		return {}
	var fx: Variant = rb.stats.get("mod_fx", {})
	return fx if fx is Dictionary else {}


static func rnum(r: Object, key: String, fallback: float = 0.0) -> float:
	return float(robot_fx(r).get(key, fallback))


## Strongest optic zoom fitted (1 = none). slot "" = either arm. The HUD
## scroll zoom (UI thread) reads this; data only here.
static func optic_zoom(r: Robot, slot: String = "") -> float:
	if r == null:
		return 1.0
	if slot != "":
		return float(r.weapon_data(slot).get("optic_zoom", 1.0))
	return float(r.stats.get("optic_zoom", 1.0))


static func _state(r: Robot) -> Dictionary:
	return r.mod_state


static func _pct(v: float) -> float:
	return maxf(0.0, 1.0 + v / 100.0)


# ------------------------------------------------------------ weapon hits
## Called by WeaponSystem / Projectile after a direct weapon hit landed on
## `t` (not for splash, burn ticks, ricochets or arcs). `tick` is true for
## beam / grind ticks (10 Hz), which roll the per-shot effects less.
static func on_weapon_hit(att: Robot, slot: String, t: Robot, part_slot: String, dmg: float, dmg_type: String, tick: bool = false) -> void:
	var fx := weapon(att, slot)
	if fx.is_empty() or t == null or not is_instance_valid(t) or t.team == att.team:
		return
	var tick_scale := 0.1 if tick else 1.0
	if float(fx.get("ignite_time", 0.0)) > 0.0 and not t.dead:
		t.ignite(float(fx["ignite_time"]) * (0.5 if tick else 1.0), float(fx.get("ignite_dps", 3.0)), float(fx.get("ignite_heat", 5.0)), att)
	if float(fx.get("bleed_dps", 0.0)) > 0.0 and not t.dead:
		apply_bleed(t, float(fx["bleed_dps"]), float(fx.get("bleed_time", 3.0)), att)
	if float(fx.get("knockback", 0.0)) > 0.0 and not t.dead:
		var push := t.global_position - att.global_position
		push.y = 0.0
		if push.length() > 0.01:
			t.apply_knockback(push.normalized() * float(fx["knockback"]) * (0.25 if tick else 1.0))
		if randf() < float(fx.get("stagger_chance", 0.0)) * tick_scale:
			t.stagger()
	if float(fx.get("ricochet", 0.0)) > 0.0 and not tick:
		ricochet(att, slot, t, dmg * float(fx["ricochet"]), dmg_type, float(fx.get("ricochet_range", 12.0)))
	if float(fx.get("arc_frac", 0.0)) > 0.0:
		arc(att, slot, t, dmg * float(fx["arc_frac"]), int(fx.get("arc_jumps", 2)), float(fx.get("arc_range", 8.0)), tick)


## Nearest other hostile of `att` within `radius` of `from_bot`, with world
## line of sight, skipping anything in `skip`.
static func next_target(att: Robot, from_bot: Robot, radius: float, skip: Array) -> Robot:
	if not from_bot.is_inside_tree():
		return null
	var best: Robot = null
	var best_d := radius
	var space := from_bot.get_world_3d().direct_space_state
	for n in from_bot.get_tree().get_nodes_in_group(Robot.GROUP):
		var r := n as Robot
		if r == null or r == att or r.dead or r.linked_out or r.team == att.team or skip.has(r):
			continue
		var d := r.global_position.distance_to(from_bot.global_position)
		if d >= best_d:
			continue
		var q := PhysicsRayQueryParameters3D.create(from_bot.chest_point(), r.chest_point(), 1)
		if not space.intersect_ray(q).is_empty():
			continue
		best_d = d
		best = r
	return best


## Ricochet Rounds: the round bounces off `first` into the nearest other
## hostile for `dmg` (same damage type). One bounce, no further effects.
static func ricochet(att: Robot, slot: String, first: Robot, dmg: float, dmg_type: String, radius: float) -> Robot:
	var t := next_target(att, first, radius, [first])
	if t == null or dmg <= 0.0:
		return null
	_side_hit(att, slot, t, dmg, dmg_type)
	_tracer(att, first.chest_point(), t.chest_point(), dmg_type)
	return t


## Arc Coil: chains from `first` to up to `jumps` more hostiles.
static func arc(att: Robot, slot: String, first: Robot, dmg: float, jumps: int, radius: float, tick: bool) -> Array:
	var hit: Array = [first]
	var from := first
	for _i in jumps:
		var t := next_target(att, from, radius, hit)
		if t == null:
			break
		_side_hit(att, slot, t, dmg, "arc")
		if not tick or randf() < 0.25:
			_tracer(att, from.chest_point(), t.chest_point(), "energy")
		hit.append(t)
		from = t
	hit.pop_front()
	return hit


## A secondary hit (ricochet / arc) on the target's chassis. The firing
## slot stays set so armour piercing and kill effects still apply.
static func _side_hit(att: Robot, slot: String, t: Robot, dmg: float, dmg_type: String) -> void:
	var prev := att.fx_slot
	att.fx_slot = slot
	t.take_hit("chassis", dmg, dmg_type, att)
	att.fx_slot = prev
	if dmg_type == "arc" and not t.dead:
		t.status.on_energy_hit(dmg)


static func _tracer(att: Robot, from: Vector3, to: Vector3, dmg_type: String) -> void:
	var parent := att.get_parent() if att.is_inside_tree() else null
	if parent != null:
		Fx.spawn_tracer(parent, from, to, dmg_type, 0.05, {})


## Bleeder Edge: damage over time with no heat; refreshing extends it.
static func apply_bleed(t: Robot, dps: float, seconds: float, att: Robot) -> void:
	var st := _state(t)
	st["bleed_t"] = minf(float(st.get("bleed_t", 0.0)) + seconds, seconds * 2.0)
	st["bleed_dps"] = maxf(float(st.get("bleed_dps", 0.0)), dps)
	st["bleed_att"] = att


static func is_bleeding(t: Robot) -> bool:
	return float(_state(t).get("bleed_t", 0.0)) > 0.0


# ------------------------------------------------------- incoming damage
## Robot.take_hit: the armour term (the build's armor_mult), pierced by an
## armour-piercing weapon of the attacker.
static func armor_term(victim: Robot, attacker: Robot) -> float:
	var a := float(victim.stats.get("armor_mult", 1.0))
	if attacker == null or not is_instance_valid(attacker):
		return a
	var pierce := clampf(wnum(attacker, attacker.fx_slot, "armor_pierce"), 0.0, 1.0)
	return lerpf(a, 1.0, pierce) if a < 1.0 else a


## Robot.take_hit: extra multiplier from the attacker's weapon mods
## (plating bonus vs chassis, executioner on worn parts).
static func hit_mult(victim: Robot, slot: String, attacker: Robot, dmg_type: String) -> float:
	if attacker == null or not is_instance_valid(attacker) or attacker.fx_slot == "" or dmg_type in DOT_TYPES:
		return 1.0
	var fx := weapon(attacker, attacker.fx_slot)
	if fx.is_empty():
		return 1.0
	var m := 1.0
	if slot == "chassis":
		m *= _pct(float(fx.get("plating_bonus_pct", 0.0)))
	if float(fx.get("execute_below", 0.0)) > 0.0 and victim.parts.has(slot):
		var p: Dictionary = victim.parts[slot]
		var ratio := float(p["hp"]) / maxf(1.0, float(p["max_hp"]))
		m *= _pct(float(fx.get("execute_pct", 0.0)) if ratio <= float(fx["execute_below"]) else float(fx.get("execute_else_pct", 0.0)))
	return m


## Shield Emitter: soaks damage before it reaches the part. Returns what
## is left. Any hit (soaked or not) pauses the recharge.
static func shield_absorb(victim: Robot, amount: float) -> float:
	var cap := rnum(victim, "shield_hp")
	if cap <= 0.0 or amount <= 0.0:
		return amount
	var st := _state(victim)
	if not st.has("shield"):
		st["shield"] = cap
	st["shield_wait"] = rnum(victim, "shield_delay", 4.0)
	var s := float(st["shield"])
	var soak := minf(s, amount)
	st["shield"] = s - soak
	return amount - soak


static func shield(victim: Robot) -> float:
	if rnum(victim, "shield_hp") <= 0.0:
		return 0.0
	return float(_state(victim).get("shield", rnum(victim, "shield_hp")))


## After damage landed: Reactive Plating returns a share to the attacker
## (never for DoTs, reflections, or armour-piercing hits).
static func after_hit(victim: Robot, dealt: float, dmg_type: String, attacker: Robot) -> void:
	var refl := rnum(victim, "reflect")
	if refl <= 0.0 or dealt <= 0.0 or dmg_type in DOT_TYPES:
		return
	if attacker == null or not is_instance_valid(attacker) or attacker == victim or attacker.dead or attacker.team == victim.team:
		return
	if wnum(attacker, attacker.fx_slot, "armor_pierce") >= 1.0:
		return
	var prev := attacker.fx_slot
	attacker.fx_slot = ""
	attacker.take_hit("chassis", dealt * refl, "reflect", victim)
	attacker.fx_slot = prev


## The victim just died to `attacker`: Leech Targeter repairs the killer.
static func on_kill(attacker: Robot, _victim: Robot) -> void:
	if attacker == null or not is_instance_valid(attacker) or attacker.dead or attacker.fx_slot == "":
		return
	var rep := wnum(attacker, attacker.fx_slot, "kill_repair")
	if rep > 0.0:
		var worst := ""
		var worst_r := 2.0
		for s in attacker.parts:
			var p: Dictionary = attacker.parts[s]
			if p["destroyed"]:
				continue
			var ratio := float(p["hp"]) / maxf(1.0, float(p["max_hp"]))
			if ratio < worst_r:
				worst_r = ratio
				worst = String(s)
		if worst != "":
			var wp: Dictionary = attacker.parts[worst]
			wp["hp"] = minf(float(wp["max_hp"]), float(wp["hp"]) + float(wp["max_hp"]) * rep)
			attacker._update_tint(worst)
			attacker._log("Leech: %s repaired %d%%" % [PartDB.part_name(String(wp["id"])), int(rep * 100.0)])
	var cool := wnum(attacker, attacker.fx_slot, "kill_cool")
	if cool > 0.0:
		attacker.heat = maxf(0.0, attacker.heat - cool)


# ------------------------------------------------------------------- heat
static func heat_gen_mult(r: Robot) -> float:
	return _pct(rnum(r, "heat_gen_pct"))


static func fire_rate_mult(r: Robot) -> float:
	return _pct(rnum(r, "fire_rate_pct"))


## Robot.add_heat at the cap: Emergency Coolant dumps the heat instead of
## shutting down, then recharges. Returns true if it fired.
static func try_emergency_vent(r: Robot) -> bool:
	if not robot_fx(r).has("emergency_vent_to"):
		return false
	var to := rnum(r, "emergency_vent_to")
	var st := _state(r)
	if float(st.get("coolant_cd", 0.0)) > 0.0:
		return false
	r.heat = to
	st["coolant_cd"] = rnum(r, "emergency_cd", 60.0)
	st["coolant_fired"] = int(st.get("coolant_fired", 0)) + 1
	r._log("%s: EMERGENCY COOLANT - heat dumped" % r.display_name)
	return true


static func coolant_ready(r: Robot) -> bool:
	return robot_fx(r).has("emergency_vent_to") and float(_state(r).get("coolant_cd", 0.0)) <= 0.0


static func vent_cooldown_mult(r: Robot) -> float:
	return _pct(rnum(r, "vent_cd_pct"))


## CombatStatus.vent: Thermal Sink pushes part of the vented heat into
## every hostile in range. Returns how many were cooked.
static func on_vent(r: Robot, vented: float) -> int:
	var frac := rnum(r, "vent_dump")
	if frac <= 0.0 or not r.is_inside_tree():
		return 0
	var radius := rnum(r, "vent_dump_range", 9.0)
	var n := 0
	for node in r.get_tree().get_nodes_in_group(Robot.GROUP):
		var t := node as Robot
		if t == null or t == r or t.dead or t.linked_out or t.team == r.team:
			continue
		if t.global_position.distance_to(r.global_position) <= radius:
			t.add_heat(vented * frac)
			t.status.coolant_disrupt = maxf(t.status.coolant_disrupt, 1.5)
			n += 1
	if n > 0:
		r._log("%s: THERMAL SINK cooked %d bot%s" % [r.display_name, n, "" if n == 1 else "s"])
	return n


# ------------------------------------------------------------------- tick
## Robot.robot_tick: bleed, shield recharge, coolant recharge.
static func tick(r: Robot, delta: float) -> void:
	var st := r.mod_state
	if st.is_empty() and robot_fx(r).is_empty():
		return
	if float(st.get("coolant_cd", 0.0)) > 0.0:
		st["coolant_cd"] = maxf(0.0, float(st["coolant_cd"]) - delta)
	var cap := rnum(r, "shield_hp")
	if cap > 0.0:
		var wait := float(st.get("shield_wait", 0.0)) - delta
		st["shield_wait"] = wait
		if wait <= 0.0:
			st["shield"] = minf(cap, float(st.get("shield", cap)) + rnum(r, "shield_regen", 10.0) * delta)
	if float(st.get("bleed_t", 0.0)) > 0.0 and not r.dead:
		st["bleed_t"] = float(st["bleed_t"]) - delta
		st["bleed_acc"] = float(st.get("bleed_acc", 0.0)) + delta
		if float(st["bleed_acc"]) >= 0.5 or float(st["bleed_t"]) <= 0.0:
			var dmg := float(st.get("bleed_dps", 0.0)) * float(st["bleed_acc"])
			st["bleed_acc"] = 0.0
			var att: Robot = st.get("bleed_att") if is_instance_valid(st.get("bleed_att")) else null
			r.take_hit("chassis", dmg, "bleed", att)
		if float(st.get("bleed_t", 0.0)) <= 0.0:
			st["bleed_dps"] = 0.0


# ------------------------------------------------------------- movement
static func dash_charges(r: Robot) -> int:
	return int(rnum(r, "dash_charges"))


static func dash_speed_mult(r: Robot) -> float:
	return _pct(rnum(r, "dash_speed_pct"))


static func dash_heat_mult(r: Robot) -> float:
	return _pct(rnum(r, "dash_heat_pct"))


static func pickup_range_mult(r: Robot) -> float:
	return _pct(rnum(r, "pickup_range_pct"))


## Mag-Lift: loose pickups within loot_pull metres glide toward the bot.
static func pull_pickups(r: Robot, delta: float) -> void:
	var radius := rnum(r, "loot_pull")
	if radius <= 0.0 or not r.is_inside_tree():
		return
	for n in r.get_tree().get_nodes_in_group("pickups"):
		var p := n as Node3D
		if p == null or not is_instance_valid(p):
			continue
		var to := r.global_position - p.global_position
		to.y = 0.0
		var d := to.length()
		if d < 0.6 or d > radius:
			continue
		p.global_position += to / d * minf(d - 0.5, 7.0 * delta)


# ---------------------------------------------------------------- stealth
## AIBrain: multiplier on an enemy's sight range against `target`.
static func detect_mult(target: Object) -> float:
	return clampf(_pct(rnum(target, "stealth_pct")) * Flashlight.detect_mult(target), 0.2, 2.0)  # flashlight: a lit beam in the dark is seen from farther


static func suspicion_mult(target: Object) -> float:
	return clampf(_pct(rnum(target, "suspicion_pct")), 0.1, 3.0)


## AIDirector hearing: multiplier on how far a shot from `slot` carries.
static func noise_mult(r: Robot, slot: String) -> float:
	return _pct(wnum(r, slot, "noise_pct"))


# ---------------------------------------------------------------- scanner
## Salvage Scanner: unsearched containers within scan_radius show what is
## inside. Called a couple of times a second by PlayerRobot.
static func scan_containers(r: Robot) -> int:
	var radius := rnum(r, "scan_radius")
	if radius <= 0.0 or not r.is_inside_tree():
		return 0
	var n := 0
	for node in r.get_tree().get_nodes_in_group(LootContainer.GROUP):
		var c := node as LootContainer
		if c == null or c.is_searched or c.sealed or c.has_meta("mod_scanned"):
			continue
		if c.global_position.distance_to(r.global_position) <= radius:
			c.scan_reveal()
			n += 1
	return n


# ------------------------------------------------------------------ guard
static func parry_window_add(r: Object) -> float:
	return rnum(r, "parry_window_add")


static func guard_heat_mult(r: Object) -> float:
	return _pct(rnum(r, "guard_heat_pct"))


## Parry Grip riposte: the parried blow goes back into the attacker.
static func on_parry(r: Robot, amount: float, attacker: Robot) -> void:
	var rip := rnum(r, "parry_riposte")
	if rip <= 0.0 or attacker == null or not is_instance_valid(attacker) or attacker.dead:
		return
	attacker.take_hit("chassis", amount * rip, "reflect", r)
