class_name PartTraits
extends RefCounted
## Build-around part traits (More Parts thread, 2026-12-19). A part may carry
##   "traits": {"<key>": value, ...}
## Values from every fitted, still-intact part add up, so stacking one trait
## across arms, chip and core is a build, and shooting a part off a robot
## takes its trait away. Enemies fitted with these parts get them too.
##
##   leech           share of damage dealt that repairs your most damaged part
##   heat_fury       extra weapon damage at full heat (scales with heat 0..100)
##   cold_focus      extra weapon damage while heat is under COLD_HEAT
##   momentum        extra weapon damage at full move speed (scales with speed)
##   executioner     extra damage to enemy parts under EXECUTE_RATIO health
##   bastion         less damage taken while standing still
##   thorns          share of damage taken from a robot within THORNS_RANGE
##                   bounced back into its chassis
##   kill_vent       heat vented each time you break an enemy part
##   overdrive_charge  extra Overdrive combat charge (1.0 = twice as fast)
##
## Hooks: WeaponSystem._out_mult (out_mult), Robot.take_hit (hit_mult,
## after_hit), CoreAbility.add_charge (overdrive_charge).

const COLD_HEAT := 35.0
const EXECUTE_RATIO := 0.35
const STILL_SPEED := 0.6
const THORNS_RANGE := 6.0
const MAX_LEECH_PER_HIT := 40.0

## key -> [label, text with %s for the value]
const INFO := {
	"leech": ["Leech", "%s of damage you deal repairs your most damaged part"],
	"heat_fury": ["Heat Fury", "up to %s weapon damage as heat climbs"],
	"cold_focus": ["Cold Focus", "%s weapon damage while heat stays under 35%%"],
	"momentum": ["Momentum", "up to %s weapon damage at full speed"],
	"executioner": ["Executioner", "%s damage to enemy parts under 35%% health"],
	"bastion": ["Bastion", "%s less damage taken while standing still"],
	"thorns": ["Thorns", "%s of damage from close attackers bounces back"],
	"kill_vent": ["Kill Vent", "breaking an enemy part vents %s heat"],
	"overdrive_charge": ["Overcharger", "%s faster Overdrive charge in combat"],
}
const FLAT := ["kill_vent"]


## Sum of `key` over a robot's fitted parts that are not destroyed.
static func of(r: Object, key: String) -> float:
	if r == null or not is_instance_valid(r) or not ("parts" in r):
		return 0.0
	var total := 0.0
	var parts: Dictionary = r.get("parts")
	for slot in parts:
		var e: Dictionary = parts[slot]
		if bool(e.get("destroyed", false)):
			continue
		var t: Variant = (e.get("data", {}) as Dictionary).get("traits", {})
		if t is Dictionary:
			total += float((t as Dictionary).get(key, 0.0))
	return total


## Summed traits of a loadout's effective parts (BuildStats part_data).
static func of_part_data(part_data: Dictionary) -> Dictionary:
	var out := {}
	for slot in part_data:
		var t: Variant = (part_data[slot] as Dictionary).get("traits", {})
		if t is Dictionary:
			for k in t:
				out[k] = float(out.get(k, 0.0)) + float(t[k])
	return out


static func _flat_speed(r: Robot) -> float:
	return Vector2(r.velocity.x, r.velocity.z).length()


## Outgoing weapon damage multiplier from the shooter's own state.
static func out_mult(r: Robot) -> float:
	var m := 1.0
	var fury := of(r, "heat_fury")
	if fury > 0.0:
		m += fury * clampf(r.heat / 100.0, 0.0, 1.0)
	var cold := of(r, "cold_focus")
	if cold > 0.0 and r.heat < COLD_HEAT:
		m += cold
	var mo := of(r, "momentum")
	if mo > 0.0:
		m += mo * clampf(_flat_speed(r) / maxf(1.0, r.move_speed()), 0.0, 1.0)
	return m


## Extra multiplier on one hit: the attacker's Executioner on a weak part,
## the victim's Bastion while it stands still.
static func hit_mult(victim: Robot, slot: String, attacker: Robot) -> float:
	var m := 1.0
	if attacker != null and is_instance_valid(attacker) and attacker != victim:
		var ex := of(attacker, "executioner")
		if ex > 0.0 and victim.parts.has(slot):
			var p: Dictionary = victim.parts[slot]
			if float(p["hp"]) < float(p["max_hp"]) * EXECUTE_RATIO:
				m += ex
	var bas := of(victim, "bastion")
	if bas > 0.0 and _flat_speed(victim) < STILL_SPEED:
		m *= maxf(0.1, 1.0 - bas)
	return m


## After real damage landed: attacker Leech and Kill Vent, victim Thorns.
static func after_hit(victim: Robot, attacker: Robot, dealt: float, broke: bool) -> void:
	if dealt <= 0.0 or attacker == null or not is_instance_valid(attacker) or attacker == victim:
		return
	if attacker.team == victim.team or attacker.dead:
		return
	var leech := of(attacker, "leech")
	if leech > 0.0:
		heal_worst(attacker, minf(dealt * leech, MAX_LEECH_PER_HIT))
	if broke:
		var vent := of(attacker, "kill_vent")
		if vent > 0.0:
			attacker.heat = maxf(0.0, attacker.heat - vent)
	var thorns := of(victim, "thorns")
	if thorns > 0.0 and not victim.dead and attacker.global_position.distance_to(victim.global_position) <= THORNS_RANGE:
		attacker.take_hit("chassis", dealt * thorns, "kinetic", null)  # no attacker: thorns never bounce twice


## Repairs the robot's most damaged intact part (lowest health ratio).
static func heal_worst(r: Robot, amount: float) -> void:
	var best := ""
	var best_ratio := 1.0
	for slot in r.parts:
		var p: Dictionary = r.parts[slot]
		if bool(p["destroyed"]):
			continue
		var ratio := float(p["hp"]) / maxf(1.0, float(p["max_hp"]))
		if ratio < best_ratio:
			best_ratio = ratio
			best = slot
	if best == "":
		return
	var p: Dictionary = r.parts[best]
	p["hp"] = minf(float(p["max_hp"]), float(p["hp"]) + amount)
	r._update_tint(best)


## Display lines for a traits dictionary, e.g. "Leech: 8% of damage you deal ...".
static func describe(traits: Variant) -> Array[String]:
	var out: Array[String] = []
	if not (traits is Dictionary):
		return out
	for k in traits:
		var info: Array = INFO.get(String(k), [String(k).capitalize(), "%s"])
		var v := float(traits[k])
		var val := ("%d" % int(round(v))) if FLAT.has(String(k)) else ("%d%%" % int(round(v * 100.0)))
		out.append("%s: %s" % [info[0], String(info[1]) % val])
	return out
