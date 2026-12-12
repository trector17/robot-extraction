extends RefCounted
## Builds the rich tooltip for a stash part: full effective stats, affixes,
## set info, and "vs equipped" deltas (green = better, red = worse) plus the
## effect on the whole build if you fitted it.

const Style := preload("res://scripts/garage/garage_style.gd")
const Logic := preload("res://scripts/garage/garage_logic.gd")

## [key, label, higher_is_better]
const STAT_ROWS := {
	"chassis": [["health", "Health", true], ["capacity", "Weight capacity", true], ["cargo", "Cargo", true], ["weight", "Weight", false], ["power", "Power draw", false]],
	"legs": [["speed", "Speed", true], ["health", "Health", true], ["weight", "Weight", false], ["power", "Power draw", false]],
	"weapon": [["dps", "DPS", true], ["damage", "Damage", true], ["fire_rate", "Fire rate", true], ["pellets", "Pellets", true], ["range", "Range", true], ["heat", "Heat / shot", false], ["spread", "Spread", false], ["health", "Health", true], ["weight", "Weight", false], ["power", "Power draw", false]],
	"core": [["output", "Power output", true], ["cooling", "Cooling", true], ["health", "Health", true], ["weight", "Weight", false]],
	"chip": [["weight", "Weight", false], ["power", "Power draw", false]],
}


static func _stat(p: Dictionary, key: String) -> float:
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
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return "(part not found)"
	var id := String(inst["id"])
	var base := PartDB.get_part(id)
	var p := BuildStats.effective_part(id, inst)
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
	var sub := "%s %s" % [PartDB.TIER_NAMES[Style.part_tier(id, inst)], Style.type_label(ptype)]
	if ptype == "weapon":
		sub += "  ·  %s %s" % [String(base.get("kind", "")), String(base.get("dmg_type", ""))]
	if ptype == "legs" and base.has("type"):
		sub += "  ·  %s" % String(base["type"])
	lines.append("[color=%s]%s[/color]" % [Style.hex(Style.TEXT_DIM), sub])
	if base.has("desc"):
		lines.append("[i][color=%s]%s[/color][/i]" % [Style.hex(Style.TEXT_FAINT), String(base["desc"])])
	if bool(base.get("junk", false)):
		lines.append("[color=%s]Junk: can't be lost, sold, fused or refined.[/color]" % Style.hex(Style.TEXT_FAINT))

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
	lines.append("Condition  [color=%s]%d%%[/color]" % [Style.hex(Style.condition_color(cond)), int(floor(cond * 100.0 + 0.001))])
	for row in STAT_ROWS.get(ptype, []):
		var key := String(row[0])
		if key == "pellets" and not base.has("pellets"):
			continue
		if key != "dps" and not p.has(key) and not (key in ["weight", "power"]):
			continue
		var v := _stat(p, key)
		var line := "%s  [b]%s[/b]" % [String(row[1]), Style.fmt_num(v)]
		if not cmp.is_empty():
			line += _delta(v - _stat(cmp, key), bool(row[2]))
		lines.append(line)
	if p.has("mods") and not (p["mods"] as Dictionary).is_empty():
		lines.append("Chip  [color=%s]%s[/color]" % [Style.hex(Style.GOOD), BuildStats.describe_mods(p["mods"])])
	if base.has("behaviour"):
		lines.append("Behaviour  %s" % String(base["behaviour"]).capitalize())
	if ptype == "core": lines.append(AbilityDB.tooltip_line(id))  # abilities: the core's Overdrive ability
	var affixes: Array = inst.get("affixes", [])
	for a in affixes:
		if a is Dictionary:
			lines.append("[color=%s]◆ %s[/color]" % [Style.hex(Style.COOL), Style.affix_text(a)])
	var fam := String(base.get("family", ""))
	if fam != "":
		var def: Dictionary = PartDB.families.get(fam, {})
		var counts := BuildStats.family_counts(GameState.loadout)
		lines.append("[color=%s]%s set[/color] (%d/%d equipped): %s" % [Style.hex(Style.ACCENT), PartDB.family_name(fam),
			int(counts.get(fam, 0)), int(def.get("threshold", 3)), BuildStats.describe_mods(def.get("mods", {}))])

	var where := GameState.equipped_slot(uid)
	if where != "":
		lines.append("[color=%s]Equipped: %s[/color]" % [Style.hex(Style.ACCENT), PartDB.SLOT_LABELS[where]])

	if compare_slot != "" and where != compare_slot:
		lines.append("")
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
		var oh_a := float(now["overheat_secs"])
		var oh_b := float(then["overheat_secs"])
		if not is_equal_approx(oh_a, oh_b):
			lines.append("Heat  %s → %s" % [_heat_word(oh_a), _heat_word(oh_b)])
		var new_sets: Array = (then["sets"] as Array).filter(func(f: String) -> bool: return not (now["sets"] as Array).has(f))
		for f in new_sets:
			lines.append("[color=%s]Completes the %s set![/color]" % [Style.hex(Style.GOOD), PartDB.family_name(String(f))])
		var lost_sets: Array = (now["sets"] as Array).filter(func(f: String) -> bool: return not (then["sets"] as Array).has(f))
		for f in lost_sets:
			lines.append("[color=%s]Breaks the %s set[/color]" % [Style.hex(Style.BAD), PartDB.family_name(String(f))])
		for e in then["errors"]:
			if not (now["errors"] as Array).has(e):
				lines.append("[color=%s]%s[/color]" % [Style.hex(Style.BAD), e])
		lines.append("[color=%s]Click to fit · Right-click: workshop[/color]" % Style.hex(Style.TEXT_FAINT))
	return "\n".join(lines)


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
	return r
