class_name MapCard
extends PanelContainer
## Selected deployment map, shown as the hover tooltip of the MAP button
## (MapButton) beside LINK IN; it no longer sits under the stash. A small top-down sketch of the map (PvE yard, Red Yard band,
## extraction beacons, your spawn), its name and blurb, what each zone can
## drop, the map hazard and the Intel Table forecast. The
## arrows cycle through unlocked maps (same rules as the MAP button by the
## deploy button). Everything comes from data/maps.json via MapDB.

const Style := preload("res://scripts/garage/garage_style.gd")

signal cycle_requested(step: int)

var map_id: String = ""
var title_label: Label
var count_label: Label
var info: RichTextLabel
var ladder: RichTextLabel   # C65: the whole map ladder with each map's unlock rules
var preview: Control
var prev_button: Button
var next_button: Button


func _init() -> void:
	name = "MapCard"
	add_theme_stylebox_override("panel", Style.box(Style.PANEL_LIGHT, Style.BORDER, 1, 6, 10))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	v.add_child(head)
	var h := Style.header("Deploy map")
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(h)
	count_label = Style.label("", 12, Style.TEXT_FAINT)
	head.add_child(count_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	preview = Control.new()
	preview.custom_minimum_size = Vector2(112, 112)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.draw.connect(_draw_preview)
	row.add_child(preview)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 4)
	col.add_child(nav)
	prev_button = Style.button("◂", 16)
	prev_button.tooltip_text = "Previous unlocked map"
	prev_button.custom_minimum_size = Vector2(30, 30)
	prev_button.pressed.connect(func() -> void: cycle_requested.emit(-1))
	nav.add_child(prev_button)
	title_label = Style.label("", 19, Style.ACCENT)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.clip_text = true
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nav.add_child(title_label)
	next_button = Style.button("▸", 16)
	next_button.tooltip_text = "Next unlocked map"
	next_button.custom_minimum_size = Vector2(30, 30)
	next_button.pressed.connect(func() -> void: cycle_requested.emit(1))
	nav.add_child(next_button)
	info = Style.rich(12)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(info)
	ladder = Style.rich(12)
	ladder.name = "Ladder"
	ladder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(ladder)


## Redraws the card for `p_map_id` (normally GameState.current_deploy_map()).
func show_map(p_map_id: String) -> void:
	map_id = p_map_id
	var m := MapDB.get_map(map_id)
	title_label.text = String(m.get("name", map_id)).to_upper()
	var ids := MapDB.map_ids()
	var unlocked := 0
	for id in ids:
		if GameState.map_unlocked(String(id)):
			unlocked += 1
	count_label.text = "%d/%d unlocked" % [unlocked, ids.size()]
	prev_button.disabled = unlocked < 2
	next_button.disabled = unlocked < 2
	info.text = info_text(map_id)
	ladder.text = ladder_text(map_id)
	preview.queue_redraw()


## BBCode body: zones with loot caps, rating vs recommended, entry fee,
## hazard, forecast and blurb. The ladder below lists every map (C65).
static func info_text(p_map_id: String) -> String:
	var m := MapDB.get_map(p_map_id)
	var lines: Array[String] = []
	var zones: Dictionary = m.get("zones", {})
	for zid in ["outer", "red"]:
		if not zones.has(zid):
			continue
		var z: Dictionary = zones[zid]
		var cap := int(z.get("loot_tier_cap", 1))
		var tag := "[color=%s]PvP%s[/color]" % [Style.hex(Style.BAD), ", one-way" if bool(z.get("one_way", false)) else ""] if bool(z.get("pvp", false)) else "[color=%s]PvE[/color]" % Style.hex(Style.GOOD)
		lines.append("%s · %s · [color=%s]%s[/color] loot" % [String(z.get("name", zid)), tag, Style.hex(Style.tier_color(cap)), PartDB.TIER_NAMES[clampi(cap, 0, PartDB.TIER_NAMES.size() - 1)]])
	# C42: build rating vs the map's recommendation, entry fee, real hazard.
	var rating := MapAccess.build_rating()
	var band := MapAccess.rating_band(rating, MapAccess.recommended_rating(p_map_id))
	lines.append("[color=%s]%s[/color]" % [Style.hex(MapAccess.band_color(band)), MapAccess.rating_text(p_map_id, rating)])
	var fee := MapAccess.entry_fee(p_map_id)
	if fee > 0:
		var short := MapAccess.fee_block(p_map_id) != ""
		lines.append("Entry fee: [color=%s]%d Cr[/color]%s" % [Style.hex(Style.BAD if short else Style.WARN), fee, " (you have %d Cr)" % HubState.credits if short else ", paid at link-in"])
	var hz := String(m.get("hazard", ""))
	if hz != "":
		var hz_desc := String(m.get("hazard_desc", ""))
		lines.append("Hazard: [color=%s]%s[/color]%s" % [Style.hex(Style.WARN), hz.capitalize(), (" - " + hz_desc) if hz_desc != "" else ""])
	lines.append("[color=%s]%s[/color]" % [Style.hex(Style.COOL), ExitPlan.briefing_line(p_map_id)])  # C47: this run's live exits
	var wreck := WreckRecovery.for_map(p_map_id)  # C57: your lost bot is still out there
	if not wreck.is_empty():
		lines.append("[color=%s]%s[/color]" % [Style.hex(WreckRecovery.COL), WreckRecovery.status_line(wreck)])
	var wx := HomeBase.forecast_weather(p_map_id)
	if wx != "":
		lines.append("Intel forecast: [color=%s]%s[/color]" % [Style.hex(Style.COOL), YardConditions.weather_name(p_map_id, wx)])
	var cond := YardConditions.condition(p_map_id)  # C61: this run's yard condition
	if not YardConditions.is_quiet(cond):
		lines.append("Yard condition: [color=%s]%s[/color] - %s" % [Style.hex(Style.WARN), String(cond.get("name", "")), String(cond.get("short", ""))])
	var biome_line := Biome.briefing_line(p_map_id)  # biomes: underground / lunar
	if biome_line != "":
		lines.append("[color=%s]%s[/color]" % [Style.hex(Style.WARN), biome_line])
	var blurb := String(m.get("blurb", ""))
	if blurb != "":
		lines.append("[color=%s]%s[/color]" % [Style.hex(Style.TEXT_FAINT), blurb])
	return "\n".join(lines)


## BBCode map ladder (C65): every map in order, the selected one marked,
## OPEN or LOCKED with each unlock rule green (met) or red (still to do),
## plus the rating and fee waiting at the next rung.
static func ladder_text(selected: String) -> String:
	var lines: Array[String] = ["[color=%s]MAP LADDER[/color]" % Style.hex(Style.TEXT_DIM)]
	for rung in MapAccess.ladder():
		var mid := String(rung["id"])
		var mark := "[color=%s]▸[/color] " % Style.hex(Style.ACCENT) if mid == selected else "   "
		var head := "%s%d. [b]%s[/b]" % [mark, int(rung["order"]), String(rung["name"])]
		if bool(rung["unlocked"]):
			lines.append("%s · [color=%s]OPEN[/color]" % [head, Style.hex(Style.GOOD)])
			continue
		var rules: Array[String] = []
		for r in rung["requirements"]:
			rules.append("[color=%s]%s[/color]" % [Style.hex(Style.GOOD if bool(r["met"]) else Style.BAD), String(r["text"])])
		var fee := MapAccess.entry_fee(mid)
		lines.append("%s · [color=%s]LOCKED[/color] [color=%s](rec. rating %d%s)[/color]\n      %s" % [head, Style.hex(Style.BAD), Style.hex(Style.TEXT_FAINT),
			MapAccess.recommended_rating(mid), ", %d Cr entry" % fee if fee > 0 else "", ", ".join(rules)])
	return "\n".join(lines)


func _draw_preview() -> void:
	var m := MapDB.get_map(map_id)
	var r := Rect2(Vector2.ZERO, preview.size)
	preview.draw_rect(r, Color(0.07, 0.08, 0.06))
	if m.is_empty():
		return
	var hs := float(m.get("half_size", 240))
	var to_px := func(p: Vector2) -> Vector2:
		return Vector2((p.x + hs) / (hs * 2.0), (p.y + hs) / (hs * 2.0)) * r.size
	# PvE ground with faint district blocks.
	preview.draw_rect(r.grow(-2), Biome.card_color(map_id, Color(0.2, 0.22, 0.15) if String(m.get("hazard", "")) == "" else Color(0.26, 0.17, 0.11)))  # biomes: cave / lunar ground
	var grid := Color(1, 1, 1, 0.05)
	for i in range(1, 6):
		var t := r.size.x * i / 6.0
		preview.draw_line(Vector2(t, 2), Vector2(t, r.size.y - 2), grid)
		preview.draw_line(Vector2(2, t), Vector2(r.size.x - 2, t), grid)
	# Red Yard band and its gates.
	var red: Dictionary = (m.get("zones", {}) as Dictionary).get("red", {})
	var b: Dictionary = red.get("bounds", {})
	if not b.is_empty():
		var bx: Array = b.get("x", [-hs, hs])
		var bz: Array = b.get("z", [-hs, -hs * 0.4])
		var a: Vector2 = to_px.call(Vector2(float(bx[0]), float(bz[0])))
		var c: Vector2 = to_px.call(Vector2(float(bx[1]), float(bz[1])))
		var rr := Rect2(a, c - a).intersection(r.grow(-2))
		preview.draw_rect(rr, Color(0.55, 0.1, 0.08, 0.75))
		preview.draw_line(Vector2(rr.position.x, rr.end.y), rr.end, Color(1.0, 0.35, 0.3), 2.0)
		for g in red.get("gates", []):
			var gp: Vector2 = to_px.call(Vector2(float(g[0]), float(g[1])))
			preview.draw_rect(Rect2(gp - Vector2(4, 2), Vector2(8, 4)), Color(1.0, 0.8, 0.3))
	# Extraction beacons.
	for e in ExitPlan.live_extracts(map_id):  # C47: only this run's live exits
		var pos: Array = e.get("pos", [0, 0]) if e is Dictionary else e
		var p: Vector2 = to_px.call(Vector2(float(pos[0]), float(pos[1])))
		var ecol: Color = ExtractPoint.KIND_COL.get(String(e.get("kind", "")), Style.COOL) if e is Dictionary else Style.COOL
		preview.draw_circle(p, 3.5, ecol)
		preview.draw_arc(p, 6.0, 0, TAU, 16, Color(ecol, 0.5), 1.0)
	# C57: your wreck from an earlier run.
	var wreck := WreckRecovery.for_map(map_id)
	if not wreck.is_empty():
		var wp3 := WreckRecovery.pos_of(wreck)
		var wp: Vector2 = to_px.call(Vector2(wp3.x, wp3.z))
		preview.draw_circle(wp, 6.5, Color(0, 0, 0, 0.7))
		preview.draw_arc(wp, 6.0, 0, TAU, 16, WreckRecovery.COL, 1.5)
		preview.draw_line(wp + Vector2(-3.5, -3.5), wp + Vector2(3.5, 3.5), WreckRecovery.COL, 2.0)
		preview.draw_line(wp + Vector2(-3.5, 3.5), wp + Vector2(3.5, -3.5), WreckRecovery.COL, 2.0)
	# Spawn marker.
	var sp: Array = m.get("spawn", [0, hs * 0.9])
	var s: Vector2 = to_px.call(Vector2(float(sp[0]), float(sp[1])))
	preview.draw_colored_polygon(PackedVector2Array([s + Vector2(0, -7), s + Vector2(6, 5), s + Vector2(-6, 5)]), Style.ACCENT)
	preview.draw_rect(r, Style.BORDER, false, 1.0)
