class_name AbilityAI
extends RefCounted
## When AI robots use core abilities. Called from the AI think loops with a
## one-line hook (ai_brain.gd _think, rival_robot.gd _think):
##   AbilityAI.think(robot, dt)
## Only some bots qualify (data/abilities.json "ai.profiles"):
##   elite  - Red Yard rogue bots (meta zone == "red"): Bulwark when hurt
##   boss   - the Vault Warden (meta boss): Shock Pulse up close, Bulwark when hurt
##   rival  - AI rival pilots: Phase Step away when they flee, sometimes Overclock
## Everyone else returns at once, so the Outer Yard plays exactly as before.
## Tests can force a profile with robot.set_meta("ability_profile", "elite").

const META_KIND := "abl_ai_kind"
const RETRY := 3.0   # a failed chance roll waits this long before rolling again


static func profile_kind(r: Robot) -> String:
	if r.has_meta("ability_profile"):
		return String(r.get_meta("ability_profile"))
	if r.is_in_group("rivals"):
		return "rival"
	if r.has_meta("boss"):
		return "boss"
	if EnemyScaling.class_of(r) == "elite":  # enemy scaling: elites use abilities on every map/zone
		return "elite"
	if String(r.get_meta("zone", "")) == "red":
		return "elite"
	return ""


static func think(r: Robot, _dt: float) -> void:
	if r == null or r.dead or not r.is_inside_tree() or r is PlayerRobot:
		return
	var kind: String
	if r.has_meta(META_KIND) and not r.has_meta("ability_profile"):
		kind = String(r.get_meta(META_KIND))
	else:
		kind = profile_kind(r)
		r.set_meta(META_KIND, kind)
	if kind == "":
		return
	var rules := AbilityDB.ai_profile(kind)
	if rules.is_empty():
		return
	var a := CoreAbility.of(r)
	if a == null:
		a = CoreAbility.attach(r, String((rules[0] as Dictionary).get("ability", "")), AbilityDB.ai_power(kind))
		a.cooldown_mult = AbilityDB.ai_cooldown_mult()
	for rule in rules:
		var rd := rule as Dictionary
		var id := String(rd.get("ability", ""))
		if id == "" or not a.is_ready(id):
			continue
		if not _fires(r, rd):
			continue
		if randf() > float(rd.get("chance", 1.0)):
			a.cooldowns[id] = RETRY
			a.cooldown_total[id] = RETRY
			continue
		if a.try_use(id, _dir(r, rd)):
			return


static func _target(r: Robot) -> Robot:
	var t: Variant = r.get("target")
	var tr := t as Robot
	if tr == null or not is_instance_valid(tr) or tr.dead:
		return null
	return tr


static func _aware(r: Robot) -> bool:
	var b: Variant = r.get("brain")
	if b is Object and (b as Object).has_method("is_aware"):
		return bool((b as Object).call("is_aware"))
	return String(r.get("state")) in ["engage", "flee"]


static func hp_ratio(r: Robot) -> float:
	var hp := 0.0
	var mx := 0.0
	for s in r.parts:
		hp += maxf(0.0, float(r.parts[s]["hp"]))
		mx += float(r.parts[s]["max_hp"])
	return hp / maxf(1.0, mx)


static func _fires(r: Robot, rule: Dictionary) -> bool:
	var tgt := _target(r)
	var st := String(r.get("state"))
	match String(rule.get("when", "")):
		"hurt":
			return tgt != null and _aware(r) and hp_ratio(r) < float(rule.get("hp_below", 0.6))
		"close":
			return tgt != null and _aware(r) and r.global_position.distance_to(tgt.global_position) <= float(rule.get("range", 7.0))
		"flee":
			return st == "flee" or st == "retreat"
		"engage":
			var d := r.global_position.distance_to(tgt.global_position) if tgt != null else INF
			return tgt != null and st == "engage" and d < float(rule.get("range", 30.0)) and d >= float(rule.get("min_range", 0.0))
	return false


## Phase Step goes away from the threat when fleeing; everything else faces it.
static func _dir(r: Robot, rule: Dictionary) -> Vector3:
	if String(rule.get("when", "")) == "flee":
		var from: Variant = r.get("flee_from")
		var threat: Vector3 = from if from is Vector3 and from != Vector3.ZERO else (_target(r).global_position if _target(r) else r.global_position - r.global_transform.basis.z)
		var away := r.global_position - threat
		away.y = 0.0
		return away.normalized() if away.length() > 0.1 else r.global_transform.basis.z
	var tgt := _target(r)
	if tgt:
		var to := tgt.global_position - r.global_position
		to.y = 0.0
		return to.normalized()
	return Vector3.ZERO
