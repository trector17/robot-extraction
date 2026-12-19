class_name BuildStats
extends RefCounted
## Build math for any loadout: weight, power and heat budgets, part-family
## set bonuses (2/3/4-piece tiers, C79), AI chip modifiers, and per-instance effects (condition,
## fusion stars, refine level, loot affixes, mounted attachments). Used by
## the garage UI and by robots at spawn, so the numbers the player sees
## are the numbers they get.
##
## compute() returns "part_data": slot -> effective part dictionary (a copy
## of the base part with every bonus applied). Robots read their health and
## weapon numbers from it.
##
## Modifiers ("mods") come from set bonuses and chips. Supported keys:
##   capacity_pct, cooling_pct, speed_pct, hp_pct, damage_pct (percent)
##   output_add, cargo_add                                       (flat)

const LOOT_SCRIPT := "res://scripts/loot/loot.gd"
const STAR_BONUS := 0.06      # +6% to a part's main stats per fusion star
const REFINE_BONUS := 0.10    # +10% per refine level (and +1 effective tier)
const MIN_CONDITION_HP := 0.6 # a part at 0% condition has 60% health
const MIN_CONDITION_DMG := 0.85
## Stats scaled by stars and refine level.
const SCALED_STATS: Array[String] = ["health", "damage", "output", "cooling", "capacity", "speed"]

const MOD_LABELS := {
	"capacity_pct": "%+d%% weight capacity",
	"cooling_pct": "%+d%% cooling",
	"speed_pct": "%+d%% speed",
	"hp_pct": "%+d%% part health",
	"damage_pct": "%+d%% weapon damage",
	"output_add": "%+d power output",
	"cargo_add": "%+d cargo",
	"armor_pct": "%+d%% armor",
	"spread_pct": "%+d%% weapon spread",
	"scanner_pct": "%+d%% scanner range",
}
## Mods where a lower number is better (shown green when negative).
const LOWER_IS_BETTER: Array[String] = ["spread_pct"]
const MAX_ARMOR := 0.30

static var _loot: Script = null
static var _loot_checked := false


## Human-readable list of a mods dictionary, e.g. "+25% cooling, +4 power output".
static func describe_mods(mods: Dictionary) -> String:
	var bits: Array[String] = []
	for k in mods:
		if MOD_LABELS.has(k):
			bits.append(MOD_LABELS[k] % int(mods[k]))
	return ", ".join(bits)


## Counts equipped parts per family. Returns {family_id: count}.
static func family_counts(lo: Dictionary) -> Dictionary:
	var counts := {}
	for slot in PartDB.SLOTS:
		var p := PartDB.get_part(String(lo.get(slot, "")))
		var fam := String(p.get("family", ""))
		if fam != "":
			counts[fam] = int(counts.get(fam, 0)) + 1
	return counts


## A family's set tiers, fewest pieces first: [{pieces, mods, weapon_special?,
## mechanic?}] (data/builder families, C79). Tiers stack. A family without
## "tiers" falls back to the old single {threshold, mods} bonus.
static func family_tiers(fam: String) -> Array:
	var def: Dictionary = PartDB.families.get(fam, {})
	if def.is_empty():
		return []
	var raw: Variant = def.get("tiers", null)
	if not (raw is Array) or (raw as Array).is_empty():
		return [{"pieces": int(def.get("threshold", 3)), "mods": def.get("mods", {})}]
	var out: Array = (raw as Array).duplicate()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("pieces", 0)) < int(b.get("pieces", 0)))
	return out


## Number of tiers of `fam` reached with `count` pieces equipped (0 = none).
static func set_level(fam: String, count: int) -> int:
	var lv := 0
	for t in family_tiers(fam):
		if count >= int((t as Dictionary).get("pieces", 99)):
			lv += 1
	return lv


## Pieces needed for the first tier of `fam` (2 by default data).
static func first_tier_pieces(fam: String) -> int:
	var tiers := family_tiers(fam)
	return int((tiers[0] as Dictionary).get("pieces", 3)) if not tiers.is_empty() else 3


## Summed mods of every tier of `fam` reached with `count` pieces.
static func set_mods(fam: String, count: int) -> Dictionary:
	var out := {}
	for t in family_tiers(fam):
		if count >= int((t as Dictionary).get("pieces", 99)):
			_merge(out, (t as Dictionary).get("mods", {}))
	return out


## One tier as text: its mods, then its mechanic ("+8% weight capacity").
static func tier_text(t: Dictionary) -> String:
	var bits: Array[String] = []
	var md := describe_mods(t.get("mods", {}))
	if md != "":
		bits.append(md)
	if String(t.get("mechanic", "")) != "":
		bits.append(String(t["mechanic"]))
	return ", ".join(bits)


## Highest tier reached per family: {family_id: pieces of that tier}.
static func set_tiers(lo: Dictionary) -> Dictionary:
	var out := {}
	var counts := family_counts(lo)
	for fam in counts:
		var best := 0
		for t in family_tiers(String(fam)):
			var need := int((t as Dictionary).get("pieces", 99))
			if int(counts[fam]) >= need:
				best = maxi(best, need)
		if best > 0:
			out[String(fam)] = best
	return out


## Families with at least their first tier active. Returns family ids.
static func active_sets(lo: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for fam in set_tiers(lo):
		out.append(String(fam))
	out.sort()
	return out


static func _merge(into: Dictionary, mods: Dictionary) -> void:
	for k in mods:
		into[k] = float(into.get(k, 0.0)) + float(mods[k])


static func _loot_script() -> Script:
	if not _loot_checked:
		_loot_checked = true
		if ResourceLoader.exists(LOOT_SCRIPT):
			_loot = load(LOOT_SCRIPT)
	return _loot


## Applies one owned instance's condition, stars, refine level and affixes
## to a copy of its base part. Safe to call with an empty instance.
static func effective_part(id: String, inst: Dictionary = {}) -> Dictionary:
	var base := PartDB.get_part(id)
	if base.is_empty():
		return {}
	var p := base.duplicate(true)
	if inst.is_empty():
		return p
	# Jury-rigged (fitted over your assembly tier, GameState.equip): affixes
	# don't work and condition counts as at most HomeBase.JURY_CONDITION_CAP.
	# Stops applying as soon as the assembly can fit the part.
	var jury := is_jury(id, inst)
	var affixes: Array = [] if jury else inst.get("affixes", [])
	var loot := _loot_script()
	if not affixes.is_empty() and loot != null and loot.has_method("apply_affixes"):
		p = loot.call("apply_affixes", p, affixes)
	var stars := int(inst.get("stars", 0))
	var refine := int(inst.get("refine", 0))
	var mult := 1.0 + STAR_BONUS * stars + REFINE_BONUS * refine
	if mult != 1.0:
		for k in SCALED_STATS:
			if p.has(k):
				p[k] = float(p[k]) * (1.0 + (mult - 1.0) * (0.35 if k == "speed" else 1.0))
		if p.has("heat"):
			p["heat"] = float(p["heat"]) * HeatModel.star_mult(mult)  # more damage, more heat
	if refine > 0:
		p["tier"] = mini(int(base.get("tier", 0)) + refine, PartDB.TIER_NAMES.size() - 1)
	var cond := clampf(float(inst.get("condition", 1.0)), 0.0, 1.0)
	if jury:
		cond = minf(cond, HomeBase.JURY_CONDITION_CAP)
		p["jury"] = true
	if p.has("health"):
		p["health"] = float(p["health"]) * lerpf(MIN_CONDITION_HP, 1.0, cond)
	if p.has("damage"):
		p["damage"] = float(p["damage"]) * lerpf(MIN_CONDITION_DMG, 1.0, cond)
	var mods: Variant = inst.get("mods", {})
	if mods is Dictionary and not (mods as Dictionary).is_empty():
		p = Attachments.apply(p, mods)  # mounted attachments (data/attachments.json)
	p["condition"] = cond
	p["stars"] = stars
	p["refine"] = refine
	return p


## True if this instance is fitted jury-rigged and still over your assembly tier.
static func is_jury(id: String, inst: Dictionary) -> bool:
	return bool(inst.get("jury", false)) and HomeBase.is_tier_locked(int(PartDB.get_part(id).get("tier", 0)))


## lo: slot -> part id. instances: optional slot -> owned instance dict.
static func compute(lo: Dictionary, instances: Dictionary = {}) -> Dictionary:
	var part_data := {}
	for slot in PartDB.SLOTS:
		var id := String(lo.get(slot, ""))
		if id != "" and PartDB.parts.has(id):
			part_data[slot] = effective_part(id, instances.get(slot, {}))

	# Collect modifiers: set bonuses, then every fitted part's own "mods"
	# (AI chip, head and chassis tradeoffs).
	var mods := {}
	var sets := active_sets(lo)
	var counts := family_counts(lo)
	var set_specials: Array[String] = []
	for fam in sets:
		_merge(mods, set_mods(fam, int(counts[fam])))
		for t in family_tiers(fam):
			var ws := String((t as Dictionary).get("weapon_special", ""))
			if ws != "" and int(counts[fam]) >= int((t as Dictionary).get("pieces", 99)) and not set_specials.has(ws):
				set_specials.append(ws)
	# Set mechanics (C79): weapons with no on-hit special of their own get the
	# set's (first one wins when two 4-piece sets both grant one).
	if not set_specials.is_empty():
		for slot in ["weapon_l", "weapon_r"]:
			if part_data.has(slot) and String((part_data[slot] as Dictionary).get("special", "")) == "":
				part_data[slot]["special"] = set_specials[0]
				part_data[slot]["set_special"] = set_specials[0]
	for slot in PartDB.SLOTS:
		var pm: Variant = (part_data.get(slot, {}) as Dictionary).get("mods", {})
		if pm is Dictionary:
			_merge(mods, pm)
	# Gameplay mods (attachments with "effects", ModFx): robot-wide sum, and
	# the strongest optic on either arm (the HUD scroll zoom reads it).
	var mod_fx := {}
	var optic_zoom := 1.0
	for slot in part_data:
		_merge(mod_fx, (part_data[slot] as Dictionary).get("mod_fx", {}))
		optic_zoom = maxf(optic_zoom, float((part_data[slot] as Dictionary).get("optic_zoom", 1.0)))
	var hp_mult := 1.0 + float(mods.get("hp_pct", 0)) / 100.0
	var dmg_mult := 1.0 + float(mods.get("damage_pct", 0)) / 100.0

	var weight := 0.0
	var draw := 0.0
	var total_hp := 0.0
	var rating := 0
	var dps := 0.0
	for slot in part_data:
		var p: Dictionary = part_data[slot]
		if p.has("health"):
			p["health"] = float(p["health"]) * hp_mult
		if p.has("damage"):
			p["damage"] = float(p["damage"]) * dmg_mult
		weight += float(p.get("weight", 0))
		draw += float(p.get("power", 0))
		total_hp += float(p.get("health", 0))
		rating += int(p.get("tier", 0)) + int(p.get("stars", 0))
		if String(p.get("slot", "")) == "weapon":
			dps += float(p.get("damage", 0)) * float(p.get("fire_rate", 0)) * float(p.get("pellets", 1))
	var chassis: Dictionary = part_data.get("chassis", {})
	var legs: Dictionary = part_data.get("legs", {})
	var core: Dictionary = part_data.get("core", {})

	var capacity := float(chassis.get("capacity", 0)) * (1.0 + float(mods.get("capacity_pct", 0)) / 100.0)
	var output := float(core.get("output", 0)) + float(mods.get("output_add", 0))
	var cooling := HeatModel.build_cooling(float(core.get("cooling", 10)) * (1.0 + float(mods.get("cooling_pct", 0)) / 100.0))
	var base_speed := float(legs.get("speed", 0)) * (1.0 + float(mods.get("speed_pct", 0)) / 100.0)
	var cargo := int(chassis.get("cargo", 6)) + int(mods.get("cargo_add", 0))

	# Overweight never blocks deploy; each 10% over costs 15% speed (min 40%).
	var speed_mult := 1.0
	var over_steps := 0
	if capacity > 0.0 and weight > capacity:
		over_steps = int(ceil((weight / capacity - 1.0) / 0.1))
		speed_mult = maxf(0.4, 1.0 - 0.15 * over_steps)

	# Both arms held down from cold, played out with the raid's own rules.
	var heat_capacity := float(chassis.get("heat_capacity", 100.0))
	var hf := HeatModel.build_forecast({"part_data": part_data, "cooling": cooling, "heat_capacity": heat_capacity})

	var errors: Array[String] = []
	if chassis.is_empty():
		errors.append("No chassis fitted.")
	if legs.is_empty():
		errors.append("No locomotion fitted.")
	if core.is_empty():
		errors.append("No core fitted.")
	if String(lo.get("weapon_l", "")) == "" and String(lo.get("weapon_r", "")) == "":
		errors.append("Fit at least one weapon.")
	if draw > output:
		errors.append("Power over budget (%d / %d). Swap a part or fit a bigger core." % [int(draw), int(output)])

	return {
		"weight": weight,
		"capacity": capacity,
		"power_draw": draw,
		"power_output": output,
		"cooling": cooling,
		# Heat units per second with both arms held down, the cooling left while
		# firing, what the chassis can hold, and seconds to 85 / 100 heat (-1 = never).
		"heat_rate": hf["rate"],
		"cooling_firing": hf["cooling_firing"],
		"heat_capacity": heat_capacity,
		"redline_secs": hf["redline_secs"],
		"overheat_secs": hf["overheat_secs"],
		# Boost and dash heat multiplier from the locomotion type.
		"move_heat": float(legs.get("move_heat", 1.0)),
		"dps": dps,
		"speed": base_speed * speed_mult,
		"speed_mult": speed_mult,
		"over_steps": over_steps,
		"total_hp": total_hp,
		"hp_mult": hp_mult,
		"cargo": cargo,
		"rating": rating,
		"sets": sets,
		"set_tiers": set_tiers(lo),
		"set_specials": set_specials,
		"family_counts": counts,
		"mods": mods,
		# Combat hooks: incoming damage multiplier, weapon spread multiplier,
		# minimap scanner multiplier (a destroyed head worsens the last two in-run).
		"armor_mult": 1.0 - clampf(float(mods.get("armor_pct", 0)) / 100.0, -0.5, MAX_ARMOR),
		"spread_mult": clampf(1.0 + float(mods.get("spread_pct", 0)) / 100.0, 0.4, 2.5),
		"scanner_mult": clampf(1.0 + float(mods.get("scanner_pct", 0)) / 100.0, 0.3, 3.0),
		"mod_fx": mod_fx,
		"optic_zoom": optic_zoom,
		"part_data": part_data,
		"errors": errors,
	}
