extends VBoxContainer
## Build budgets and headline stats: weight / power / heat bars, a grid of
## stat tiles, set bonuses (active and nearly complete), chip mods and
## errors. Call refresh(stats) with a BuildStats.compute result.

const Style := preload("res://scripts/garage/garage_style.gd")
const MeterBar := preload("res://scripts/garage/meter_bar.gd")

var weight_bar: Control
var power_bar: Control
var heat_bar: Control
var weight_note: Label
var power_note: Label
var heat_note: Label
var tiles: Dictionary = {}   # key -> value Label
var sets_text: RichTextLabel
var errors_text: RichTextLabel
var tile_grid: GridContainer

const TILES := [["dps", "DPS"], ["total_hp", "TOTAL HP"], ["speed", "SPEED m/s"], ["cargo", "CARGO"], ["rating", "RATING"], ["cooling", "COOLING/s"],
	["armor", "ARMOR"], ["aim", "SPREAD"], ["scanner", "SCANNER m"]]
const Tip := preload("res://scripts/garage/part_tooltip.gd")
## Hover text for the stat tiles (playtest 1, BUILDER-17: RATING had none).
const TILE_TIPS := {
	"rating": "Build rating: each fitted part adds its tier plus its fusion stars.\nMap cards and the Intel Table compare it with each map's recommended rating.",
	"aim": "Spread: how far shots stray from the crosshair. Lower is more accurate.",
	"cooling": "Heat drained per second when not firing (core, chip, sets and mods).\nWhile a weapon is cycling only part of it works, so the heat bar above shows the firing rate.",
}


func _init() -> void:
	add_theme_constant_override("separation", 4)
	add_child(Style.header("Budgets"))
	weight_bar = _bar()
	weight_note = _note()
	power_bar = _bar()
	power_note = _note()
	heat_bar = _bar()
	heat_note = _note()

	var grid := GridContainer.new()
	tile_grid = grid
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	add_child(grid)
	for t in TILES:
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", Style.box(Style.PANEL_LIGHT, Style.BORDER, 1, 4, 6))
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		p.add_child(v)
		v.add_child(Style.label(String(t[1]), 10, Style.TEXT_FAINT))
		p.tooltip_text = String(TILE_TIPS.get(t[0], ""))
		var val := Style.label("-", 18, Style.TEXT)
		v.add_child(val)
		tiles[t[0]] = val
		grid.add_child(p)

	sets_text = Style.rich(13)
	add_child(sets_text)
	errors_text = Style.rich(13)
	add_child(errors_text)


## A new pilot's bay (Onboarding) keeps just the budget bars: no stat tiles or
## set bonuses until the first raid is done.
func set_lean(on: bool) -> void:
	tile_grid.visible = not on
	sets_text.visible = not on


func _bar() -> Control:
	var b := MeterBar.new(22)
	b.font_size = 13
	b.ticks = 4
	add_child(b)
	return b


func _note() -> Label:
	var l := Style.label("", 12, Style.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(l)
	return l


func refresh(s: Dictionary, extra_errors: Array = []) -> void:
	var w := float(s["weight"])
	var cap := float(s["capacity"])
	var over := int(s["over_steps"]) > 0
	weight_bar.set_values(w, cap, Style.WARN if over else Style.GOOD.darkened(0.15),
		"WEIGHT  %d / %d" % [int(w), int(cap)], "OVERWEIGHT" if over else "%d spare" % int(cap - w))
	weight_note.text = ("Overweight: speed x%.2f (each 10%% over costs 15%%)" % float(s["speed_mult"])) if over else ""
	weight_note.add_theme_color_override("font_color", Style.WARN)
	weight_note.visible = over

	var draw := float(s["power_draw"])
	var out := float(s["power_output"])
	var pover := draw > out
	power_bar.set_values(draw, out, Style.BAD if pover else Color(0.95, 0.8, 0.25),
		"POWER  %d / %d" % [int(draw), int(out)], "OVER BY %d" % int(draw - out) if pover else "%d spare" % int(out - draw))
	power_note.text = "Power over budget blocks deploy. Fit a bigger core or lighter parts." if pover else ""
	power_note.add_theme_color_override("font_color", Style.BAD)
	power_note.visible = pover

	# Heat (playtest feedback item 9): both arms held down from cold, with the
	# pilot's heat perks, played out by the same rules the raid uses.
	var hf := heat_forecast(s)
	var hr := float(hf["rate"])
	var cool_f := float(hf["cooling_firing"])
	var secs := float(hf["overheat_secs"])
	var hot := secs >= 0.0
	var hcol := Style.COOL
	if hot:
		hcol = Style.BAD if secs < 6.0 else Style.WARN
	heat_bar.set_values(hr, cool_f, hcol, "HEAT  %s/s vs %s/s cooling while firing" % [Style.fmt_num(hr), Style.fmt_num(cool_f)],
		"%.1fs" % secs if hot else "RUNS COOL")
	heat_note.text = heat_note_text(hf)
	heat_note.add_theme_color_override("font_color", hcol if hot else Style.TEXT_DIM)

	var cs := Tip.combat_stats(s)
	for k in tiles:
		var v := float(cs.get(k, s.get(k, 0)))
		var txt := Style.fmt_num(v) if k == "speed" else str(int(round(v)))
		var col := Style.TEXT
		match k:
			"armor":
				txt = "%d%%" % int(round(v))
				col = Style.GOOD if v > 0.5 else (Style.BAD if v < -0.5 else Style.TEXT)
			"aim":
				txt = "x%.2f" % v
				col = Style.GOOD if v < 0.995 else (Style.BAD if v > 1.005 else Style.TEXT)
			"scanner":
				col = Style.GOOD if v > Tip.SCANNER_BASE_M + 0.5 else (Style.BAD if v < Tip.SCANNER_BASE_M - 0.5 else Style.TEXT)
		(tiles[k] as Label).text = txt
		(tiles[k] as Label).add_theme_color_override("font_color", col)
	(tiles["speed"] as Label).add_theme_color_override("font_color", Style.WARN if over else Style.TEXT)

	# Sets (C79): every family you wear, with its 2/3/4-piece tiers. Reached
	# tiers in green, the next one highlighted, the rest faint. A lone piece
	# shows one line: how many more for the first tier.
	var lines: Array[String] = []
	var counts: Dictionary = s.get("family_counts", {})
	var fams: Array = counts.keys()
	fams.sort_custom(func(a: String, b: String) -> bool: return int(counts[a]) > int(counts[b]) if int(counts[a]) != int(counts[b]) else a < b)
	for fam in fams:
		lines.append_array(set_lines(String(fam), int(counts[fam])))
	var mods: Dictionary = s.get("mods", {})
	if not mods.is_empty():
		var md := BuildStats.describe_mods(mods)
		if md != "":
			lines.append("[color=%s]Mods:[/color] %s" % [Style.hex(Style.TEXT_DIM), md])
	if not lines.is_empty():
		lines.push_front("[color=%s]SET BONUSES[/color]" % Style.hex(Style.ACCENT))
	sets_text.text = "\n".join(lines)
	sets_text.visible = not lines.is_empty()

	var errs: Array = (s["errors"] as Array).duplicate()
	errs.append_array(extra_errors)
	var el: Array[String] = []
	for e in errs:
		el.append("[color=%s]✖ %s[/color]" % [Style.hex(Style.BAD), String(e)])
	errors_text.text = "\n".join(el)
	errors_text.visible = not el.is_empty()


## HeatModel forecast for a BuildStats.compute result: both arms held, pilot
## perks counted.
static func heat_forecast(s: Dictionary) -> Dictionary:
	return HeatModel.build_forecast(s, HeatModel.ARMS, true)


## "Overheats after 7.4 s of full fire on both arms (redline at 6.1 s) ..."
static func heat_note_text(hf: Dictionary) -> String:
	var secs := float(hf["overheat_secs"])
	var cap := "Holds %d heat, cools %s/s (%s/s while firing), back from redline in %.1f s." % [int(round(float(hf["capacity"]))),
		Style.fmt_num(float(hf["cooling"])), Style.fmt_num(float(hf["cooling_firing"])), float(hf["recover_secs"])]
	if secs < 0.0:
		return "Runs cool: you can fire both arms non-stop. " + cap
	var red := float(hf["redline_secs"])
	var line := "Overheats after %.1f s of full fire on both arms" % secs
	if red >= 0.0 and red < secs - 0.05:
		line += " (redline at %.1f s)" % red
	return line + ". " + cap


## The set-bonus lines for one family with `n` pieces equipped (C79).
static func set_lines(fam: String, n: int) -> Array[String]:
	var out: Array[String] = []
	var tiers := BuildStats.family_tiers(fam)
	if tiers.is_empty():
		return out
	var top := int((tiers[tiers.size() - 1] as Dictionary).get("pieces", 3))
	var first := int((tiers[0] as Dictionary).get("pieces", 3))
	if n < first:
		out.append("[color=%s]□ %s %d/%d[/color]  [color=%s]%d more for %s[/color]" % [Style.hex(Style.ACCENT if first - n == 1 else Style.TEXT_DIM),
			PartDB.family_name(fam), n, first, Style.hex(Style.TEXT_FAINT), first - n, BuildStats.tier_text(tiers[0])])
		return out
	out.append("[color=%s]■ %s SET %d/%d[/color]" % [Style.hex(Style.GOOD), PartDB.family_name(fam).to_upper(), mini(n, top), top])
	var next_shown := false
	for t in tiers:
		var need := int((t as Dictionary).get("pieces", 3))
		var txt := BuildStats.tier_text(t)
		if n >= need:
			out.append("   [color=%s]■ %dpc  %s[/color]" % [Style.hex(Style.GOOD), need, txt])
		elif not next_shown:
			next_shown = true
			out.append("   [color=%s]□ %dpc  %s[/color]  [color=%s](%d more)[/color]" % [Style.hex(Style.ACCENT), need, txt, Style.hex(Style.TEXT_FAINT), need - n])
		else:
			out.append("   [color=%s]□ %dpc  %s[/color]" % [Style.hex(Style.TEXT_FAINT), need, txt])
	return out
