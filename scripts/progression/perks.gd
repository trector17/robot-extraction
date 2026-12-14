class_name Perks
extends RefCounted
## The one place game systems ask what the pilot's perks do. Every perk in
## data/progression.json lists per-rank effects by key:
##   Perks.mult("heat_dissipation")  -> 1 + sum(rank * value)   (multipliers)
##   Perks.add("cargo")              -> sum(rank * value)       (flat bonuses)
## C86 keystones add positive values to "lower is better" keys (damage taken,
## heat, cooldowns, noise): those are their drawbacks, summed like any rank.
## Robot-side helpers only apply to the pilot's own robot (PlayerRobot), so
## rogue bots, rivals and the arena never get perk bonuses.
##
## Keys and where they are read (hooks are marked "# progression:"):
##   part_damage_taken, vent_exposure, weapon_damage  Robot.take_hit (incoming_mult)
##   last_stand                       Robot.take_hit (try_last_stand)
##   intact_salvage                   Robot.take_hit (salvage_dmg_type)
##   heat_dissipation                 Robot.robot_tick
##   heat_generation, overheat_shutdown  Robot.add_heat
##   part_health                      DeployWorld._spawn_player (health_mult)
##   dash_cooldown, strip_speed, wreck_scrap, cargo  PlayerRobot
##   search_speed, loot_noise         LootInteract
##   extract_time, gate_scan          DeployWorld._ready
##   scanner_range                    Minimap._scanner_mult
##   ability_cooldown                 CoreAbility.full_cooldown (abilities: hook point, no perk uses it yet)
##   wear                             GameState.apply_wear

## Keys shown as flat numbers instead of percentages in perk text.
const FLAT_KEYS: Array[String] = ["cargo", "last_stand"]
const MIN_MULT := 0.05


static func add(key: String) -> float:
	var total := 0.0
	for id in Progression.perks:
		var r := int(Progression.perks[id])
		if r <= 0:
			continue
		var fx: Dictionary = Progression.perk_def(String(id)).get("effects", {})
		if fx.has(key):
			total += float(fx[key]) * r
	return total


static func mult(key: String) -> float:
	return maxf(MIN_MULT, 1.0 + add(key))


static func has(key: String) -> bool:
	return absf(add(key)) > 0.0001


static func applies_to(robot: Object) -> bool:
	return robot is PlayerRobot


## mult(key) for the pilot's robot, 1.0 for anyone else.
static func robot_mult(robot: Object, key: String) -> float:
	return mult(key) if applies_to(robot) else 1.0


static func cargo_bonus() -> int:
	return int(round(add("cargo")))


## Extra damage multiplier for a hit on `victim` by `attacker`: the pilot's
## armour and vent perks when the pilot is hit, weapon damage when the pilot
## hits, and full immunity during Last Stand.
static func incoming_mult(victim: Robot, attacker: Robot) -> float:
	var m := 1.0
	if applies_to(victim):
		if last_stand_active(victim):
			return 0.0
		m *= mult("part_damage_taken")
		if victim.is_venting():
			m *= mult("vent_exposure")
	if attacker != null and is_instance_valid(attacker) and applies_to(attacker) and attacker != victim:
		m *= mult("weapon_damage")
	return m


static func last_stand_active(robot: Robot) -> bool:
	return robot.has_meta("last_stand_until") and Time.get_ticks_msec() < int(robot.get_meta("last_stand_until"))


## Called when a hit would destroy `slot`. If the pilot has Last Stand and it
## is unused this run, a killing blow on the chassis or core is cancelled:
## the part keeps 1 HP and the frame is immune for the perk's seconds.
## Returns true when the part was saved.
static func try_last_stand(robot: Robot, slot: String) -> bool:
	if not applies_to(robot) or (slot != "chassis" and slot != "core"):
		return false
	var secs := add("last_stand")
	if secs <= 0.0 or robot.has_meta("last_stand_used"):
		return false
	robot.set_meta("last_stand_used", true)
	robot.set_meta("last_stand_until", Time.get_ticks_msec() + int(secs * 1000.0))
	robot.parts[slot]["hp"] = 1.0
	robot.get_tree().call_group("yard", "log_msg", "LAST STAND! Frame holding at 1 HP for %d s. Get out!" % int(secs))
	var tracker := RunTracker.find(robot)
	if tracker:
		tracker.note("last_stand")
	return true


## Salvage Cutter: when the pilot breaks a part, it may detach intact as if
## cut. Returns the damage type to destroy the part with.
static func salvage_dmg_type(victim: Robot, attacker: Robot, slot: String, dmg_type: String) -> String:
	if dmg_type == "cutting" or slot == "chassis" or applies_to(victim):
		return dmg_type
	if attacker == null or not is_instance_valid(attacker) or not applies_to(attacker):
		return dmg_type
	var chance := add("intact_salvage")
	if chance > 0.0 and randf() < chance:
		return "cutting"
	return dmg_type
