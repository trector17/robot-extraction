extends RefCounted
## Per-robot combat status owned by Robot: knockback, stagger (with
## diminishing returns), manual venting, burning, coolant disruption, and
## the location-damage modifiers (backstab, damaged arms and legs).
##
## Knockback: PlayerRobot/EnemyRobot lerp their velocity toward input every
## frame, so a velocity impulse would be eaten. Instead the robot keeps a
## separate `knock_velocity` that is applied as a displacement with
## move_and_collide() inside Robot.robot_tick() (which every subclass calls
## first in _physics_process) and decays exponentially. No subclass changes.

const Cfg := preload("res://scripts/combat/combat_config.gd")

var robot: Robot

# Stagger diminishing returns
var _dr_count: int = 0
var _dr_timer: float = 0.0

# Venting
var vent_timer: float = 0.0
var vent_cooldown: float = 0.0
var _vent_rate: float = 0.0

# Burning
var burn_timer: float = 0.0
var burn_dps: float = 0.0
var burn_heat: float = 0.0
var burn_attacker: Robot
var _burn_tick: float = 0.0

# Energy hits disrupt the target's coolant loop for a moment.
var coolant_disrupt: float = 0.0

# Shred (weapon special): armour stripped, extra damage taken until it times out.
var shred_bonus: float = 0.0      # fraction, 0.12 = +12% damage taken
var shred_cap: float = 0.0        # highest cap among the live stacks (a weaker weapon can't lower it)
var shred_stacks: int = 0
var shred_timer: float = 0.0

# EMP (weapon special): weapons jammed for emp_timer, then immune for emp_immune.
var emp_timer: float = 0.0
var emp_immune: float = 0.0


func _init(r: Robot) -> void:
	robot = r


func tick(delta: float) -> void:
	if robot.stagger_timer > 0.0:
		robot.stagger_timer = maxf(0.0, robot.stagger_timer - delta)
	if _dr_count > 0:
		_dr_timer -= delta
		if _dr_timer <= 0.0:
			_dr_count = 0
	coolant_disrupt = maxf(0.0, coolant_disrupt - delta)
	if shred_timer > 0.0:
		shred_timer -= delta
		if shred_timer <= 0.0:
			shred_bonus = 0.0
			shred_cap = 0.0
			shred_stacks = 0
	if emp_timer > 0.0:
		emp_timer -= delta
	elif emp_immune > 0.0:
		emp_immune -= delta
	vent_cooldown = maxf(0.0, vent_cooldown - delta)
	if vent_timer > 0.0:
		vent_timer -= delta
		robot.heat = maxf(0.0, robot.heat - _vent_rate * delta)
	_tick_burn(delta)
	_tick_knockback(delta)


# ---------------------------------------------------------------- cooling
## Energy damage cooks the target: adds heat proportional to the damage
## and halves its passive cooling briefly ("burns their cooling").
func on_energy_hit(dealt: float) -> void:
	var g := Cfg.section("global")
	coolant_disrupt = maxf(coolant_disrupt, float(g.get("coolant_disrupt_time", 0.6)))
	robot.add_heat(dealt * float(g.get("energy_target_heat_per_damage", 0.3)))


## Multiplier on the robot's passive cooling this frame.
func cooling_mult() -> float:
	return Cfg.num("global", "coolant_disrupt_mult", 0.7) if coolant_disrupt > 0.0 else 1.0


# -------------------------------------------------------------- knockback
func weight_factor() -> float:
	var kb := Cfg.section("knockback")
	var w := float(robot.stats.get("weight", 50.0))
	return clampf(w / float(kb.get("ref_weight", 55.0)), float(kb.get("min_mass_factor", 0.6)), float(kb.get("max_mass_factor", 2.5)))


## Impulse in "m/s for a reference-weight robot"; heavier robots move less.
func apply_knockback(impulse: Vector3, ignore_weight: bool = false) -> void:
	if robot.dead or (not ignore_weight and DashGuard.immune(robot)):  # C72: graze / parry
		return
	var v := impulse
	v.y = 0.0
	if not ignore_weight:
		v /= weight_factor()
	robot.knock_velocity += v
	var cap := Cfg.num("knockback", "max_speed", 16.0)
	if robot.knock_velocity.length() > cap:
		robot.knock_velocity = robot.knock_velocity.normalized() * cap


func _tick_knockback(delta: float) -> void:
	var kv: Vector3 = robot.knock_velocity
	if kv.length() < Cfg.num("knockback", "min_speed", 0.05) or robot.dead:
		robot.knock_velocity = Vector3.ZERO
		return
	if robot.is_inside_tree():
		var col := robot.move_and_collide(kv * delta)
		if col:
			# Slide along whatever we hit, losing the into-wall component.
			robot.knock_velocity = kv.slide(col.get_normal())
	robot.knock_velocity *= exp(-Cfg.num("knockback", "decay", 7.0) * delta)


# ---------------------------------------------------------------- stagger
## Staggers for `duration` (clamped to the configured window). Each stagger
## inside the DR window is shorter, and after `immune_after` the robot
## shrugs them off until the window resets. Returns the applied duration.
func stagger(duration: float = -1.0) -> float:
	if robot.dead or DashGuard.immune(robot):  # C72: graze / parry
		return 0.0
	var st := Cfg.section("stagger")
	var base := float(st.get("base", 0.5)) if duration < 0.0 else duration
	base = clampf(base, float(st.get("min", 0.3)), float(st.get("max", 0.6)))
	if _dr_count >= int(st.get("immune_after", 3)):
		return 0.0
	var d := base * pow(float(st.get("dr_factor", 0.6)), _dr_count)
	_dr_count += 1
	_dr_timer = float(st.get("dr_reset", 2.5))
	robot.stagger_timer = maxf(robot.stagger_timer, d)
	return d


# ------------------------------------------------------------------ vent
func can_vent() -> bool:
	return not robot.dead and vent_timer <= 0.0 and vent_cooldown <= 0.0 \
		and robot.shutdown_timer <= 0.0 and robot.heat > 0.0


func vent() -> bool:
	if not can_vent():
		return false
	var v := Cfg.section("vent")
	var dur := float(v.get("duration", 1.0))
	vent_timer = dur
	vent_cooldown = dur + float(v.get("cooldown", 1.5)) * ModFx.vent_cooldown_mult(robot)  # gameplay mods
	_vent_rate = float(v.get("amount", 65.0)) / maxf(0.05, dur)
	robot.release_all_weapons()
	ModFx.on_vent(robot, minf(robot.heat, float(v.get("amount", 65.0))))  # gameplay mods: Thermal Sink
	return true


func is_venting() -> bool:
	return vent_timer > 0.0


# --------------------------------------------------------------- burning
func ignite(seconds: float, dps: float, heat_per_sec: float, attacker: Robot) -> void:
	if robot.dead:
		return
	burn_timer = minf(maxf(burn_timer, 0.0) + seconds, Cfg.num("burning", "max_time", 6.0))
	burn_dps = maxf(burn_dps if burn_timer > seconds else 0.0, dps)
	burn_heat = heat_per_sec
	burn_attacker = attacker


func is_burning() -> bool:
	return burn_timer > 0.0


func _tick_burn(delta: float) -> void:
	if burn_timer <= 0.0:
		return
	burn_timer -= delta
	robot.add_heat(burn_heat * delta)
	_burn_tick -= delta
	if _burn_tick <= 0.0:
		var iv := Cfg.num("burning", "tick_interval", 0.5)
		_burn_tick = iv
		var att: Robot = burn_attacker if is_instance_valid(burn_attacker) else null
		# Route through take_hit with the igniting attacker. "burn" has no
		# location multiplier and never detaches parts intact.
		robot.take_hit("chassis", burn_dps * iv, "burn", att)
	if burn_timer <= 0.0 or robot.dead:
		burn_timer = 0.0
		burn_dps = 0.0


# ----------------------------------------------------------------- shred
## One shred stack: +`pct` percent damage taken, up to `max_stacks` stacks,
## kept alive for `duration` s from the last one. Returns the stack count.
func add_shred(pct: float, max_stacks: int, duration: float) -> int:
	if robot.dead or robot.untouchable or DashGuard.immune(robot):  # a graze or parry defends the hit, so no shred
		return 0
	var cap := maxi(1, max_stacks)
	shred_stacks = mini(shred_stacks + 1, cap)
	shred_cap = maxf(shred_cap, cap * pct / 100.0)
	shred_bonus = minf(shred_bonus + pct / 100.0, shred_cap)
	shred_timer = maxf(shred_timer, duration)
	return shred_stacks


# ------------------------------------------------------------------- emp
## EMP pulse: jams the robot's weapons for `jam_time` s (it can still move)
## and dumps `heat` into it. A jammed or recently jammed bot shrugs off
## another pulse's jam for `immune_time` s after the jam ends (the heat still
## lands). Returns the jam applied in seconds.
func emp(jam_time: float, heat: float, immune_time: float) -> float:
	if robot.dead or robot.untouchable or DashGuard.immune(robot):
		return 0.0
	robot.add_heat(heat)
	if emp_timer > 0.0 or emp_immune > 0.0:
		return 0.0
	emp_timer = jam_time
	emp_immune = immune_time  # starts counting down once the jam is over
	robot.release_all_weapons()
	return jam_time


func is_jammed() -> bool:
	return emp_timer > 0.0


# --------------------------------------------------- location modifiers
## Incoming damage multiplier from venting and attack direction.
func incoming_mult(slot: String, attacker: Robot) -> float:
	var m := 1.0
	if shred_bonus > 0.0:
		m *= 1.0 + shred_bonus
	if is_venting():
		m *= Cfg.num("vent", "damage_taken_mult", 1.25)
	if attacker and is_instance_valid(attacker) and attacker != robot and (slot == "core" or slot == "chassis"):
		if is_behind(attacker.global_position):
			var loc := Cfg.section("location")
			m *= float(loc.get("backstab_core_mult", 1.35)) if slot == "core" else float(loc.get("backstab_chassis_mult", 1.15))
	return m


## True when `pos` is roughly behind this robot (robots face -Z).
func is_behind(pos: Vector3) -> bool:
	var to := pos - robot.global_position
	to.y = 0.0
	if to.length() < 0.01:
		return false
	var fwd := -robot.global_transform.basis.z
	fwd.y = 0.0
	return fwd.normalized().dot(to.normalized()) < Cfg.num("location", "backstab_dot", -0.35)


## 0 when the part is healthy (>= threshold hp ratio), up to 1 at 0 hp.
func damage_severity(slot: String, threshold: float) -> float:
	if not robot.parts.has(slot):
		return 0.0
	var p: Dictionary = robot.parts[slot]
	if p["destroyed"]:
		return 1.0
	var ratio := float(p["hp"]) / maxf(1.0, float(p["max_hp"]))
	return clampf((threshold - ratio) / maxf(0.01, threshold), 0.0, 1.0)


## Extra spread in degrees from a damaged arm.
func arm_spread(slot: String) -> float:
	var loc := Cfg.section("location")
	return damage_severity(slot, float(loc.get("arm_threshold", 0.5))) * float(loc.get("arm_spread_max", 7.0))


## Fire-rate multiplier (1 = healthy) from a damaged arm.
func arm_rate_mult(slot: String) -> float:
	var loc := Cfg.section("location")
	return (1.0 - damage_severity(slot, float(loc.get("arm_threshold", 0.5))) * float(loc.get("arm_rate_penalty_max", 0.45))) * CoreAbility.fire_rate_mult(robot) * ModFx.fire_rate_mult(robot)  # abilities: Overclock; gameplay mods: Overclock Core


## Speed multiplier from damaged (not yet destroyed) locomotion.
func legs_speed_mult() -> float:
	var loc := Cfg.section("location")
	var sev := damage_severity("legs", float(loc.get("legs_threshold", 0.5)))
	return lerpf(1.0, float(loc.get("legs_speed_min_mult", 0.6)), sev)
