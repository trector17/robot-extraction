extends RefCounted
## Builds the rich tooltip for a stash part: full effective stats, affixes,
## set info, and "vs equipped" deltas (green = better, red = worse) plus the
## effect on the whole build if you fitted it.

const Style := preload("res://scripts/garage/garage_style.gd")
const Logic := preload("res://scripts/garage/garage_logic.gd")

## [key, label, higher_is_better]
const STAT_ROWS := {
	"chassis": [["health", "Health", true], ["capacity", "Weight capacity", true], ["heat_capacity", "Heat capacity", true], ["cargo", "Cargo", true], ["weight", "Weight", false], ["power", "Power draw", false]],
	"legs": [["speed", "Speed", true], ["move_heat", "Boost heat x", false], ["health", "Health", true], ["weight", "Weight", false], ["power", "Power draw", false]],
	"weapon": [["dps", "DPS", true], ["damage", "Damage", true], ["fire_rate", "Fire rate", true], ["pellets", "Pellets", true], ["range", "Range", true], ["heat", "Heat / shot", false], ["heat_s", "Heat / s held", false], ["spread", "Spread", false], ["health", "Health", true], ["weight", "Weight", false], ["power", "Power draw", false]],
	"core": [["output", "Power output", true], ["cooling", "Cooling", true], ["health", "Health", true], ["weight", "Weight", false]],
	"chip": [["weight", "Weight", false], ["power", "Power draw", false]],
	"head": [["health", "Health", true], ["weight", "Weight", false], ["power", "Power draw", false]],
}
## Build-level combat stats derived from mods: [stats key, label, higher_is_better, format]
const COMBAT_ROWS := [["armor", "Armor", true, "%d%%"], ["aim", "Spread", false, "x%.2f"], ["scanner", "Scanner range", true, "%d m"]]
const SCANNER_BASE_M := 70.0


## Readable build combat stats from BuildStats.compute output.
static func combat_stats(s: Dictionary) -> Dictionary:
	return {
		"armor": (1.0 - float(s.get("armor_mult", 1.0))) * 100.0,
		"aim": float(s.get("spread_mult", 1.0)),
		"scanner": SCANNER_BASE_M * float(s.get("scanner_mult", 1.0)),
	}


## One coloured line per mod: green strengths, red drawbacks, with the
## change versus the compared part's mods when given.
static func mod_lines(mods: Dictionary, cmp_mods: Variant = null) -> Array[String]:
	var out: Array[String] = []
	var keys: Array = mods.keys()
	if cmp_mods is Dictionary:
		for k in cmp_mods:
			if not keys.has(k):
				keys.append(k)
	for k in keys:
		if not BuildStats.MOD_LABELS.has(k):
			continue
		var v := float(mods.get(k, 0.0))
		if is_zero_approx(v) and not (cmp_mods is Dictionary):
			continue
		var lower_better := BuildStats.LOWER_IS_BETTER.has(k)
		var good := (v > 0.0) != lower_better
		var text := String(BuildStats.MOD_LABELS[k]) % int(v)
		var col := Style.GOOD if good else Style.BAD
		var icon := "▲" if good else "▼"
		if is_zero_approx(v):
			col = Style.TEXT_FAINT
			icon = "·"
		var line := "[color=%s]%s %s[/color]" % [Style.hex(col), icon, text]
		if cmp_mods is Dictionary:
			var d := v - float((cmp_mods as Dictionary).get(k, 0.0))
			if absf(d) >= 0.5:
				line += _delta(d, not lower_better)
		out.append(line)
	return out


static func _stat(p: Dictionary, key: String) -> float:
	if key == "heat_s":
		return HeatModel.weapon_rate(p)
	if key == "dps":
		return float(p.get("damage", 0)) * float(p.get("fire_rate", 0)) * float(p.get("pellets", 1))
	return float(p.get(key, 0))


static func _delta(d: float, higher_better: bool) -> String:
	if absf(d) < 0.05:
		return ""
	var good := (d > 0) == higher_better
	return " [color=%s](%s%s)[/color]" % [Style.hex(Style.GOOD if good else Style.BAD), "+" if d > 0 else "", Style.fmt_num(d)]


## BBCode text for one owned instance. compare_slot: the slot it would be
## fitted into ("" = no comparison).
static func build_text(uid: String, compare_slot: String) -> String:
	var inst := Holds.instance_anywhere(uid)
	if inst.is_empty():
		return "(part not found)"
	var id := String(inst["id"])
	var base := PartDB.get_part(id)
	# C123 (playtest 2 TIERS-5): an unfitted part that can only go on
	# jury-rigged shows the jury-rigged numbers (affixes off, condition cap).
	var lock_t := int(base.get("tier", 0))
	var jury_preview := GameState.equipped_slot(uid) == "" and HomeBase.can_jury_rig(lock_t)
	var p := BuildStats.effective_part(id, _as_jury(inst) if jury_preview else inst)
	var ptype := String(base.get("slot", ""))
	var lines: Array[String] = []
	var tcol := Style.hex(Style.tier_color(Style.part_tier(id, inst)))
	var head := "[font_size=17][b][color=%s]%s[/color][/b][/font_size]" % [tcol, PartDB.part_name(id)]
	var st := Style.stars_text(int(inst["stars"]))
	if st != "":
		head += "  [color=%s]%s[/color]" % [Style.hex(Style.SCRAP), st]
	if int(inst["refine"]) > 0:
		head += "  [color=%s]%s[/color]" % [Style.hex(Style.COOL), Style.refine_text(int(inst["refine"]))]
	lines.append(head)
	var sub := "[color=%s]%s[/color] %s %s" % [tcol, A11y.pips(Style.part_tier(id, inst)), PartDB.TIER_NAMES[Style.part_tier(id, inst)], Style.type_label(ptype)]  # C55 pips
	if ptype == "weapon":
		sub += "  ·  %s %s" % [String(base.get("kind", "")), String(base.get("dmg_type", ""))]
	if ptype == "legs" and base.has("type"):
		sub += "  ·  %s" % String(base["type"])
	lines.append("[color=%s]%s[/color]" % [Style.hex(Style.TEXT_DIM), sub])
	if base.has("desc"):
		lines.append("[i][color=%s]%s[/color][/i]" % [Style.hex(Style.TEXT_FAINT), String(base["desc"])])
	if bool(base.get("junk", false)):
		lines.append("[color=%s]Junk: can't be lost, sold, fused or refined.[/color]" % Style.hex(Style.TEXT_FAINT))
	lines.append_array(lock_lines(uid))
	var holder := Holds.holder_name(uid) if GameState.get_instance(uid).is_empty() else ""
	if holder != "":
		lines.append("[color=%s][b]IN HOLD[/b]: stored inside your %s. Fitting it takes it out first.[/color]" % [Style.hex(Style.COOL), holder])

	# Comparison target: what is in that slot now (unless it is this part).
	var cmp := {}
	var cmp_name := ""
	if compare_slot != "":
		var cur_uid := String(GameState.equipped.get(compare_slot, ""))
		if cur_uid != "" and cur_uid != uid:
			cmp = Logic.effective(cur_uid)
			cmp_name = PartDB.part_name(String(GameState.get_instance(cur_uid)["id"]))
		elif cur_uid == "":
			cmp_name = "(empty)"

	var cond := float(inst["condition"])
	var cond_line := "Condition  [color=%s]%d%%[/color]" % [Style.hex(Style.condition_color(cond)), int(floor(cond * 100.0 + 0.001))]
	if bool(p.get("jury", false)) and cond > HomeBase.JURY_CONDITION_CAP:
		cond_line += "  [color=%s]→ works as %d%% %s[/color]" % [Style.hex(Style.WARN), int(HomeBase.JURY_CONDITION_CAP * 100.0),
			"if jury-rigged" if jury_preview else "(jury-rigged)"]
	lines.append(cond_line)
	for row in STAT_ROWS.get(ptype, []):
		var key := String(row[0])
		if key == "pellets" and not base.has("pellets"):
			continue
		if key == "heat_s" and not p.has("heat"):
			continue
		if not (key in ["dps", "heat_s", "weight", "power"]) and not p.has(key):
			continue
		var v := _stat(p, key)
		var line := "%s  [b]%s[/b]" % [String(row[1]), Style.fmt_num(v)]
		if not cmp.is_empty():
			line += _delta(v - _stat(cmp, key), bool(row[2]))
		lines.append(line)
	var hl := heat_line(p, ptype)
	if hl != "":
		lines.append(hl)
	var pm: Variant = p.get("mods", {})
	var cm: Variant = cmp.get("mods", {}) if not cmp.is_empty() else null
	if (pm is Dictionary and not (pm as Dictionary).is_empty()) or (cm is Dictionary and not (cm as Dictionary).is_empty()):
		lines.append("[color=%s]STRENGTHS AND DRAWBACKS[/color]" % Style.hex(Style.ACCENT))
		lines.append_array(mod_lines(pm if pm is Dictionary else {}, cm))
	if base.has("behaviour"):
		lines.append("Behaviour  %s" % String(base["behaviour"]).capitalize())
	for t in PartTraits.describe(base.get("traits", {})):  # More Parts: build-around traits
		lines.append("[color=%s]✦ %s[/color]" % [Style.hex(Style.ACCENT), t])
	var only_maps: Variant = base.get("maps", [])
	if only_maps is Array and not (only_maps as Array).is_empty():
		var names: Array[String] = []
		for m in only_maps:
			names.append(String(m).capitalize())
		lines.append("[color=%s]Found only in: %s[/color]" % [Style.hex(Style.TEXT_DIM), ", ".join(names)])
	if ptype == "core": lines.append(AbilityDB.tooltip_line(id, inst))  # abilities: the core's Overdrive ability (refine raises power)
	var affixes: Array = inst.get("affixes", [])
	var jury := bool(p.get("jury", false))
	for a in affixes:
		if a is Dictionary:
			if jury:
				lines.append("[color=%s][s]◆ %s[/s]  (off: jury-rigged)[/color]" % [Style.hex(Style.TEXT_FAINT), Style.affix_text(a)])
			else:
				lines.append("[color=%s]◆ %s[/color]" % [Style.hex(Style.COOL), Style.affix_text(a)])
	var fam := String(base.get("family", ""))
	if fam != "":
		# Set tiers (C79): 2/3/4-piece bonuses, reached ones in green.
		var n := int(BuildStats.family_counts(GameState.loadout).get(fam, 0))
		lines.append("[color=%s]%s set[/color] (%d equipped)" % [Style.hex(Style.ACCENT), PartDB.family_name(fam), n])
		for t in BuildStats.family_tiers(fam):
			var need := int((t as Dictionary).get("pieces", 3))
			var col := Style.GOOD if n >= need else (Style.TEXT_DIM if n + 1 >= need else Style.TEXT_FAINT)
			lines.append("[color=%s]  %s %dpc  %s[/color]" % [Style.hex(col), "■" if n >= need else "□", need, BuildStats.tier_text(t)])

	var where := GameState.equipped_slot(uid)
	if where != "":
		lines.append("[color=%s]Equipped: %s[/color]" % [Style.hex(Style.ACCENT), PartDB.SLOT_LABELS[where]])

	if compare_slot != "" and where != compare_slot:
		lines.append("")
		if jury_preview:
			lines.append("[color=%s]IF FITTED JURY-RIGGED TO %s[/color] [color=%s](replaces %s)[/color]" % [Style.hex(Style.WARN),
				String(PartDB.SLOT_LABELS[compare_slot]).to_upper(), Style.hex(Style.TEXT_FAINT), cmp_name if cmp_name != "" else "nothing"])
		else:
			lines.append("[color=%s]IF FITTED TO %s[/color] [color=%s](replaces %s)[/color]" % [Style.hex(Style.ACCENT),
				String(PartDB.SLOT_LABELS[compare_slot]).to_upper(), Style.hex(Style.TEXT_FAINT), cmp_name if cmp_name != "" else "nothing"])
		var now := Logic.current_stats()
		var then := Logic.preview_stats(compare_slot, uid)
		for row in [["dps", "DPS", true], ["total_hp", "Total HP", true], ["speed", "Speed", true], ["weight", "Weight", false], ["power_draw", "Power draw", false], ["cargo", "Cargo", true], ["rating", "Rating", true]]:
			var a := float(now[row[0]])
			var b := float(then[row[0]])
			if absf(a - b) < 0.05:
				continue
			lines.append("%s  %s → [b]%s[/b]%s" % [row[1], Style.fmt_num(a), Style.fmt_num(b), _delta(b - a, bool(row[2]))])
		var ca := combat_stats(now)
		var cb := combat_stats(then)
		for row in COMBAT_ROWS:
			var a2 := float(ca[row[0]])
			var b2 := float(cb[row[0]])
			if absf(a2 - b2) < 0.005:
				continue
			var fa: Variant = roundi(a2) if String(row[3]).contains("%d") else a2
			var fb: Variant = roundi(b2) if String(row[3]).contains("%d") else b2
			lines.append("%s  %s → [b]%s[/b]%s" % [row[1], String(row[3]) % fa, String(row[3]) % fb, _delta(b2 - a2, bool(row[2]))])
		var oh_a := float(HeatModel.build_forecast(now, HeatModel.ARMS, true)["overheat_secs"])
		var oh_b := float(HeatModel.build_forecast(then, HeatModel.ARMS, true)["overheat_secs"])
		if not is_equal_approx(oh_a, oh_b):
			var hot_better := oh_b < 0.0 or (oh_a >= 0.0 and oh_b > oh_a)
			lines.append("Both arms overheat  %s → [b]%s[/b] [color=%s](%s)[/color]" % [_heat_word(oh_a), _heat_word(oh_b),
				Style.hex(Style.GOOD if hot_better else Style.BAD), "cooler" if hot_better else "hotter"])
		for l in set_change_lines(now.get("set_tiers", {}), then.get("set_tiers", {})):
			lines.append(l)
		for e in then["errors"]:
			if not (now["errors"] as Array).has(e):
				lines.append("[color=%s]%s[/color]" % [Style.hex(Style.BAD), e])
		var t := int(base.get("tier", 0))
		if HomeBase.is_tier_locked(t) and where == "":
			if HomeBase.can_jury_rig(t):
				lines.append("[color=%s]Jury-rig: %s[/color]" % [Style.hex(Style.WARN), HomeBase.jury_cost_text(t)])
				var short := HomeBase.jury_pay_block(t)
				if short != "":
					lines.append("[color=%s]%s[/color]" % [Style.hex(Style.BAD), short])
				lines.append("[color=%s]%s · Click twice to jury-rig · Right-click: workshop[/color]" % [Style.hex(Style.BAD), HomeBase.tier_lock_label(t)])
			else:
				lines.append("[color=%s]%s · Right-click: workshop[/color]" % [Style.hex(Style.BAD), HomeBase.tier_lock_label(t)])
		else:
			lines.append("[color=%s]Click to fit · Right-click: workshop[/color]" % Style.hex(Style.TEXT_FAINT))
	return "\n".join(lines)


## Tier-lock lines for any owned part: "Needs Assembly Mk II (pilot Lv12)" plus
## whether it can be jury-rigged, or a note that it is jury-rigged now.
static func lock_lines(uid: String) -> Array[String]:
	var out: Array[String] = []
	var inst := Holds.instance_anywhere(uid)
	var id := String(inst.get("id", ""))
	var t := int(PartDB.get_part(id).get("tier", 0))
	if not HomeBase.is_tier_locked(t):
		return out
	var cap := int(HomeBase.JURY_CONDITION_CAP * 100.0)
	var wm := HomeBase.jury_wear_mult()
	if GameState.is_jury_rigged(uid):
		out.append("[color=%s][b]JURY-RIGGED[/b]: affixes off, condition counts as %d%% at most%s. %s, then it fits properly.[/color]" % [Style.hex(Style.WARN), cap,
			", wears %sx faster" % str(snappedf(wm, 0.1)).trim_suffix(".0") if wm > 1.0 else "", HomeBase.tier_lock_label(t)])
		return out
	out.append("[color=%s][b]LOCKED[/b]  %s[/color]" % [Style.hex(Style.BAD), HomeBase.tier_lock_label(t)])
	if HomeBase.can_jury_rig(t):
		out.append("[color=%s]Can be jury-rigged now: click it twice (%s; affixes off, condition capped at %d%%). Or keep it for later.[/color]" % [Style.hex(Style.TEXT_DIM), HomeBase.jury_cost_text(t), cap])
	else:
		out.append("[color=%s]Too far over your assembly to jury-rig. Keep it for later.[/color]" % Style.hex(Style.TEXT_DIM))
	return out


## A copy of `inst` flagged jury-rigged (for previews; the real one is untouched).
static func _as_jury(inst: Dictionary) -> Dictionary:
	var c := inst.duplicate(true)
	c["jury"] = true
	return c


## What this part does to heat, in seconds: a weapon held alone on your
## current core and chassis, or a core's cooling while firing. Pilot heat
## perks count, as in the raid. "" for other parts.
static func heat_line(p: Dictionary, ptype: String) -> String:
	var dim := Style.hex(Style.TEXT_DIM)
	match ptype:
		"weapon":
			if float(p.get("heat", 0.0)) <= 0.0:
				return ""
			var s := Logic.current_stats()
			var f := HeatModel.forecast([p], float(s.get("cooling", 10.0)) * Perks.mult("heat_dissipation"),
				float(s.get("heat_capacity", HeatModel.FULL)), Perks.mult("heat_generation"))
			var secs := float(f["overheat_secs"])
			if secs < 0.0:
				return "[color=%s]Held alone on your build: never overheats[/color]" % dim
			return "[color=%s]Held alone on your build: overheats after [b]%.1f s[/b][/color]" % [Style.hex(Style.BAD if secs < 6.0 else Style.WARN), secs]
		"core":
			var c := float(p.get("cooling", 0.0))
			if c <= 0.0:
				return ""
			return "[color=%s]Cooling while firing  [b]%s/s[/b][/color]" % [dim, Style.fmt_num(c * HeatModel.firing_cooling())]
	return ""


static func _heat_word(secs: float) -> String:
	return "runs cool" if secs < 0.0 else "%.1fs" % secs


## A tooltip Control (RichTextLabel needs an explicit width to wrap).
static func make_control(uid: String, compare_slot: String) -> Control:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.custom_minimum_size = Vector2(340, 0)
	r.add_theme_font_size_override("normal_font_size", 13)
	r.add_theme_font_size_override("bold_font_size", 13)
	r.text = build_text(uid, compare_slot)
	r.custom_minimum_size.x = 340.0 * A11y.text_scale  # C55: text size
	A11y.scale_text(r)
	return r


## Set-tier changes between two builds' "set_tiers" (C79): "Hydraulic
## 3-piece bonus!" when a tier is reached, "Drops the Arc set to 2-piece" /
## "Breaks the Arc set" when one is lost.
static func set_change_lines(now_t: Dictionary, then_t: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var fams: Array = now_t.keys()
	for f in then_t:
		if not fams.has(f):
			fams.append(f)
	fams.sort()
	for f in fams:
		var a := int(now_t.get(f, 0))
		var b := int(then_t.get(f, 0))
		if b > a:
			out.append("[color=%s]%s %d-piece bonus![/color]" % [Style.hex(Style.GOOD), PartDB.family_name(String(f)), b])
		elif b < a and b > 0:
			out.append("[color=%s]Drops the %s set to %d-piece[/color]" % [Style.hex(Style.BAD), PartDB.family_name(String(f)), b])
		elif b < a:
			out.append("[color=%s]Breaks the %s set[/color]" % [Style.hex(Style.BAD), PartDB.family_name(String(f))])
	return out
