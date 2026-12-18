class_name RaidCompare
extends RefCounted
## In-raid "vs fitted" comparison for a part you're carrying or looting:
## its effective stats (condition, stars, refine, affixes, mounted mods via
## BuildStats.effective_part) next to the part your robot is wearing in the
## matching slot (both arms for a weapon), with green / red deltas, the
## fitted part's live health this raid, and what the whole build would look
## like with it swapped in. Used by the Tab inventory and the loot window.
##
##   details.text = RaidCompare.text(player, "scrap_rifle", inst)

const Style := preload("res://scripts/garage/garage_style.gd")
const Tip := preload("res://scripts/garage/part_tooltip.gd")

## Build-level rows: [BuildStats.compute key, label, higher_is_better].
const BUILD_ROWS := [["dps", "DPS", true], ["total_hp", "Total HP", true], ["speed", "Speed", true],
	["weight", "Weight", false], ["power_draw", "Power draw", false], ["cargo", "Cargo", true]]


## Slots a part of `id` could replace on this robot (both arms for weapons).
static func slots_for(id: String) -> Array:
	var ptype := String(PartDB.get_part(id).get("slot", ""))
	var out: Array = []
	if ptype == "":
		return out
	for slot in PartDB.SLOTS:
		if String(PartDB.SLOT_TYPES.get(slot, "")) == ptype:
			out.append(String(slot))
	return out


## What the robot wears in `slot` right now: {id, eff, hp, max_hp, destroyed}
## or {} when the slot is empty.
static func fitted(p: PlayerRobot, slot: String) -> Dictionary:
	var fid := String(p.loadout.get(slot, ""))
	if fid == "":
		return {}
	var inst: Dictionary = p.part_instances.get(slot, {}) if p.part_instances.get(slot) is Dictionary else {}
	var live: Dictionary = p.parts.get(slot, {})
	return {"id": fid, "eff": BuildStats.effective_part(fid, inst),
		"hp": float(live.get("hp", 0.0)), "max_hp": float(live.get("max_hp", 0.0)),
		"destroyed": bool(live.get("destroyed", false))}


## Short slot tag for a column header.
static func slot_tag(slot: String) -> String:
	match slot:
		"weapon_l": return "L ARM"
		"weapon_r": return "R ARM"
	return String(PartDB.SLOT_LABELS.get(slot, slot)).to_upper()


## "HP 120 / 200" coloured by health, or DESTROYED.
static func hp_text(f: Dictionary) -> String:
	if f.is_empty():
		return ""
	if bool(f["destroyed"]):
		return "[color=%s][b]DESTROYED[/b][/color]" % Style.hex(Style.BAD)
	var mx := maxf(1.0, float(f["max_hp"]))
	var r := clampf(float(f["hp"]) / mx, 0.0, 1.0)
	return "[color=%s]HP %d / %d[/color]" % [Style.hex(Style.condition_color(r)), int(round(float(f["hp"]))), int(round(mx))]


## Numeric deltas of `p` (the new part) against each fitted slot, per stat:
## {slot: {stat: delta}}. Used by the text and by tests.
static func deltas(p: PlayerRobot, id: String, inst: Dictionary) -> Dictionary:
	var eff := BuildStats.effective_part(id, inst)
	var ptype := String(PartDB.get_part(id).get("slot", ""))
	var out := {}
	for slot in slots_for(id):
		var f := fitted(p, String(slot))
		var row := {}
		for st in Tip.STAT_ROWS.get(ptype, []):
			var key := String(st[0])
			var cmp: Dictionary = f.get("eff", {})
			row[key] = Tip._stat(eff, key) - Tip._stat(cmp, key)
		out[slot] = row
	return out


## The full BBCode comparison ("" when `id` isn't a part).
static func text(p: PlayerRobot, id: String, inst: Dictionary = {}) -> String:
	var base := PartDB.get_part(id)
	if p == null or base.is_empty():
		return ""
	var ptype := String(base.get("slot", ""))
	var eff := BuildStats.effective_part(id, inst)
	var slots := slots_for(id)
	var lines: Array[String] = []
	lines.append("[color=%s][b]VS FITTED[/b][/color]  [color=%s]%s[/color]" % [Style.hex(Style.ACCENT), Style.hex(Style.TEXT_DIM), PartDB.part_name(id)])
	var fits: Array = []
	for slot in slots:
		var f := fitted(p, String(slot))
		fits.append(f)
		var nm := PartDB.part_name(String(f["id"])) if not f.is_empty() else "(empty)"
		lines.append("[color=%s]%s[/color]  %s  %s" % [Style.hex(Style.TEXT_DIM), slot_tag(String(slot)), nm, hp_text(f)])
	# Stat table: stat | this part | each fitted slot (value + delta).
	var cols := 2 + slots.size()
	var tb := "[table=%d]" % cols
	tb += "[cell][color=%s]STAT[/color][/cell][cell][color=%s] THIS [/color][/cell]" % [Style.hex(Style.TEXT_FAINT), Style.hex(Style.TEXT_FAINT)]
	for slot in slots:
		tb += "[cell][color=%s] %s[/color][/cell]" % [Style.hex(Style.TEXT_FAINT), slot_tag(String(slot))]
	var rows := 0
	for st in Tip.STAT_ROWS.get(ptype, []):
		var key := String(st[0])
		if key == "pellets" and not base.has("pellets"):
			continue
		if key != "dps" and not eff.has(key) and not (key in ["weight", "power"]):
			continue
		var v := Tip._stat(eff, key)
		tb += "[cell]%s[/cell][cell] [b]%s[/b] [/cell]" % [String(st[1]), Style.fmt_num(v)]
		for f in fits:
			if (f as Dictionary).is_empty():
				tb += "[cell] [color=%s]—[/color][/cell]" % Style.hex(Style.TEXT_FAINT)
				continue
			var fv := Tip._stat(f["eff"], key)
			tb += "[cell] %s%s[/cell]" % [Style.fmt_num(fv), Tip._delta(v - fv, bool(st[2]))]
		rows += 1
	tb += "[/table]"
	if rows > 0:
		lines.append(tb)
	# Part tradeoffs (AI chips, heads, chassis mods) vs the first fitted one.
	var pm: Variant = eff.get("mods", {})
	var first: Dictionary = fits[0] if not fits.is_empty() else {}
	var cm: Variant = (first.get("eff", {}) as Dictionary).get("mods", {}) if not first.is_empty() else null
	if (pm is Dictionary and not (pm as Dictionary).is_empty()) or (cm is Dictionary and not (cm as Dictionary).is_empty()):
		lines.append_array(Tip.mod_lines(pm if pm is Dictionary else {}, cm))
	# Build effect if worn where Wear would put it.
	var target := FieldSwap.slot_for(p, id)
	if target != "":
		var lo := p.loadout.duplicate()
		var insts := p.part_instances.duplicate()
		var now := BuildStats.compute(lo, insts)
		lo[target] = id
		insts[target] = inst
		var then := BuildStats.compute(lo, insts)
		var bl: Array[String] = []
		for row in BUILD_ROWS:
			var a := float(now.get(row[0], 0.0))
			var b := float(then.get(row[0], 0.0))
			if absf(a - b) < 0.05:
				continue
			bl.append("%s %s → [b]%s[/b]%s" % [row[1], Style.fmt_num(a), Style.fmt_num(b), Tip._delta(b - a, bool(row[2]))])
		var wcol := Style.BAD if float(then["weight"]) > float(then["capacity"]) else Style.TEXT_DIM
		bl.append("[color=%s]Weight %s / %s capacity[/color]" % [Style.hex(wcol), Style.fmt_num(float(then["weight"])), Style.fmt_num(float(then["capacity"]))])
		var pcol := Style.BAD if float(then["power_draw"]) > float(then["power_output"]) else Style.TEXT_DIM
		bl.append("[color=%s]Power %s / %s[/color]" % [Style.hex(pcol), Style.fmt_num(float(then["power_draw"])), Style.fmt_num(float(then["power_output"]))])
		lines.append("[color=%s]IF WORN IN %s[/color]" % [Style.hex(Style.ACCENT), slot_tag(target)])
		lines.append_array(bl)
	return "\n".join(lines)
