class_name Digging
extends RefCounted
## Who can dig buried treasure: a robot with an intact equipped part, or a
## mounted attachment, that has "dig" > 0. The value is a speed multiplier
## (1.0 = the base dig time from data/loot/treasure.json dig.dig_time).


## Best dig speed on the robot (0.0 = can't dig).
static func dig_speed(robot: Robot) -> float:
	if robot == null:
		return 0.0
	var best := 0.0
	for slot in robot.parts:
		var p: Dictionary = robot.parts[slot]
		if bool(p.get("destroyed", false)):
			continue
		best = maxf(best, float(PartDB.get_part(String(p.get("id", ""))).get("dig", 0.0)))
	# Mods ride on the pilot's own instances (junkyard bots have none).
	if robot.team == "player" and not robot.is_junk:
		var insts: Dictionary = GameState.active_instances()
		for slot in insts:
			if robot.parts.has(slot) and bool(robot.parts[slot].get("destroyed", false)):
				continue
			var mods: Dictionary = (insts[slot] as Dictionary).get("mods", {})
			for sock in mods:
				var aid := String((mods[sock] as Dictionary).get("id", ""))
				best = maxf(best, float(Attachments.info(aid).get("dig", 0.0)))
	return best


static func can_dig(robot: Robot) -> bool:
	return dig_speed(robot) > 0.0


static func config() -> Dictionary:
	return Loot.section("dig")


## Names of digging gear, for "you need ..." prompts.
static func gear_hint() -> String:
	return "a digging arm or a Spade Edge mod"
