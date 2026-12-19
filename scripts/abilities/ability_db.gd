class_name AbilityDB
extends RefCounted
## Read-only access to data/abilities.json: the core ability catalog, which
## core grants which ability, the per-tier power scale and the AI profiles.
## Static and cached. See docs/abilities.md.
##
## Lookup order for a core part (so cores added by other data files work
## without touching this file): cores[id] -> families[family] ->
## risk[risk] -> by_tier[tier] -> default.

const PATH := "res://data/abilities.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f else null
		if parsed is Dictionary:
			_data = parsed
		else:
			push_error("AbilityDB: cannot read %s" % PATH)
			_data = {"abilities": {}}
	return _data


static func reload() -> void:
	_data = {}


static func ids() -> Array:
	return (data().get("abilities", {}) as Dictionary).keys()


static func exists(id: String) -> bool:
	return (data().get("abilities", {}) as Dictionary).has(id)


static func info(id: String) -> Dictionary:
	return (data().get("abilities", {}) as Dictionary).get(id, {})


static func ability_name(id: String) -> String:
	return String(info(id).get("name", id.capitalize()))


static func short(id: String) -> String:
	return String(info(id).get("short", ""))


static func desc(id: String) -> String:
	return String(info(id).get("desc", ""))


static func color(id: String) -> Color:
	var c: Variant = info(id).get("color", [0.6, 1.0, 1.0])
	if c is Array and (c as Array).size() >= 3:
		return Color(float(c[0]), float(c[1]), float(c[2]))
	return Color(0.6, 1.0, 1.0)


static func cooldown(id: String) -> float:
	return float(info(id).get("cooldown", 20.0))


static func duration(id: String) -> float:
	return float(info(id).get("duration", 0.0))


static func heat_cost(id: String) -> float:
	return float(info(id).get("heat", 0.0))


## Combat charge config (data/abilities.json "charge").
static func charge_cfg() -> Dictionary:
	return data().get("charge", {})


## Seconds of cooldown one point of combat damage shaves off `id`.
static func charge_per_damage(id: String) -> float:
	return float(info(id).get("charge_per_damage", charge_cfg().get("default_per_damage", 0.0)))


## Raw param (unscaled).
static func raw(id: String, key: String, fallback: float = 0.0) -> float:
	return float((info(id).get("params", {}) as Dictionary).get(key, fallback))


## Param scaled by `power` when the ability lists it as scaled.
static func param(id: String, key: String, power: float = 1.0, fallback: float = 0.0) -> float:
	var v := raw(id, key, fallback)
	var inf := info(id)
	if (inf.get("scaled", []) as Array).has(key):
		return v * power
	if (inf.get("scaled_bonus", []) as Array).has(key):
		return 1.0 + (v - 1.0) * power
	return v


## Power scale for a core tier (0 junk .. 6 Mystic).
static func tier_power(tier: int) -> float:
	var tp: Array = data().get("tier_power", [1.0])
	if tp.is_empty():
		return 1.0
	return float(tp[clampi(tier, 0, tp.size() - 1)])


## Ability id granted by a core part id. Unknown or missing cores fall back
## by family, risk, then tier, then the default ability.
static func for_core(core_id: String) -> String:
	var d := data()
	var by_id: Dictionary = d.get("cores", {})
	if by_id.has(core_id) and exists(String(by_id[core_id])):
		return String(by_id[core_id])
	var part: Dictionary = PartDB.get_part(core_id) if core_id != "" else {}
	var fam := String(part.get("family", ""))
	var fams: Dictionary = d.get("families", {})
	if fam != "" and fams.has(fam) and exists(String(fams[fam])):
		return String(fams[fam])
	var risk := String(part.get("risk", ""))
	var risks: Dictionary = d.get("risk", {})
	if risk != "" and risks.has(risk) and exists(String(risks[risk])):
		return String(risks[risk])
	var tiers: Array = d.get("by_tier", [])
	if not part.is_empty() and not tiers.is_empty():
		var t := clampi(int(part.get("tier", 1)), 0, tiers.size() - 1)
		if exists(String(tiers[t])):
			return String(tiers[t])
	return String(d.get("default", "bulwark"))


## Power scale of a core part (by its tier). An owned instance's refine
## levels raise the effective tier one step each, capped at the top tier,
## the same rule as the Workshop (Workshop.can_refine / repair costs).
static func core_power(core_id: String, inst: Dictionary = {}) -> float:
	var part: Dictionary = PartDB.get_part(core_id) if core_id != "" else {}
	var tier := int(part.get("tier", 1))
	var refine := int(inst.get("refine", 0)) if String(inst.get("id", core_id)) == core_id else 0
	if refine > 0:
		tier = mini(tier + refine, PartDB.TIER_NAMES.size() - 1)
	return tier_power(tier)


## One BBCode line for the garage tooltip of a core part.
static func tooltip_line(core_id: String, inst: Dictionary = {}) -> String:
	var id := for_core(core_id)
	var pw := core_power(core_id, inst)
	var c := color(id).lerp(Color.WHITE, 0.25)
	return "[color=#%s]Overdrive [C]: [b]%s[/b][/color]  %s · %ds cooldown%s\n[color=#a0a8b0][i]%s[/i][/color]" % [
		c.to_html(false), ability_name(id), short(id), int(round(cooldown(id))),
		"" if absf(pw - 1.0) < 0.01 else " · power %d%%" % int(round(pw * 100.0)), desc(id)]


# ------------------------------------------------------------------- AI
static func ai_cfg() -> Dictionary:
	return data().get("ai", {})


static func ai_profile(kind: String) -> Array:
	return ((ai_cfg().get("profiles", {}) as Dictionary).get(kind, []) as Array)


static func ai_power(kind: String) -> float:
	return float((ai_cfg().get("power", {}) as Dictionary).get(kind, 1.0))


static func ai_cooldown_mult() -> float:
	return float(ai_cfg().get("cooldown_mult", 1.5))
