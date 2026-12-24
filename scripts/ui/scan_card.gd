class_name ScanCard
extends PanelContainer
## C31 target scan card: while the crosshair is on an enemy robot, a compact
## card beside the crosshair lists that robot's parts with their health, and
## for each of your arms says EFFECTIVE / WEAK against each part (from
## Robot.DAMAGE_MULT) plus a scissors mark where that arm's damage type
## detaches the part intact (cutting; Robot._destroy_part) instead of
## breaking it into scrap. The card lingers briefly after the aim leaves the
## target so it can be read mid-fight.
##
## Detail follows your optics: with a sensor multiplier of 0.8 or better
## (Robot.sensor_mult(), head part scanner_pct; halved by a destroyed head)
## the card shows exact HP numbers, otherwise bars only.
##
## Hud owns one and calls track() each frame from _update_reticle; the rules
## live in the static helpers below so tests can check them without a scene.

const CombatCfg := preload("res://scripts/combat/combat_config.gd")
const LINGER := 1.5
## Sensor multiplier (Robot.sensor_mult) at or above which the card shows HP
## numbers: stock optics and most heads; the half-blind heads (-25% scanner
## or worse) and a destroyed head get bars only.
const FULL_DETAIL_SENSOR := 0.8
const ARMS := ["weapon_l", "weapon_r"]
const TAGS := {"chassis": "CHASSIS", "head": "HEAD", "legs": "LEGS", "weapon_l": "L ARM",
	"weapon_r": "R ARM", "core": "CORE", "chip": "CHIP"}
const COL_TITLE := Color(1.0, 0.55, 0.45)
const COL_TAG := Color(0.6, 0.8, 0.85)
const COL_AIMED := Color(1.0, 0.95, 0.55)
const COL_GOOD := Color(0.4, 1.0, 0.5)
const COL_WEAK := Color(1.0, 0.6, 0.3)
const COL_DIM := Color(0.6, 0.65, 0.68)
const COL_CUT := Color(1.0, 0.82, 0.25)
## Width of the card; the HUD places it right of the crosshair at this offset
## from the screen centre (clear of your own robot below the crosshair).
const WIDTH := 410.0
const CELL_W := 86.0
const CENTER_OFFSET := Vector2(70, -150)

var player: Robot
var target: Robot
var aimed_slot: String = ""
var full_detail: bool = true
var _linger: float = 0.0
var _title: Label
var _arms_label: Label
var _rows_box: VBoxContainer
var _legend: Label
var _rows: Dictionary = {}   # slot -> {row, tag, bar, hp, cells: {arm: {icon, label}}}
var _built_for: String = ""  # target id + slot list + arm types the rows were built for
var _shown_sig: int = 0  # hash of what the labels currently show (skip rewriting identical content)


func _init() -> void:
	name = "ScanCard"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	custom_minimum_size = Vector2(WIDTH, 0)
	add_theme_stylebox_override("panel", Hud._hud_box(Color(0.03, 0.04, 0.06, 0.72), Color(1.0, 0.45, 0.35, 0.5)))
	set_anchors_preset(Control.PRESET_CENTER)
	offset_left = CENTER_OFFSET.x
	offset_top = CENTER_OFFSET.y
	offset_right = CENTER_OFFSET.x + WIDTH
	offset_bottom = CENTER_OFFSET.y
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vb)
	_title = _label("", 15, COL_TITLE)
	vb.add_child(_title)
	_arms_label = _label("", 12, COL_DIM)
	vb.add_child(_arms_label)
	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 1)
	vb.add_child(_rows_box)
	_legend = _label("", 12, COL_DIM)
	_legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_legend.custom_minimum_size = Vector2(WIDTH - 24, 0)
	vb.add_child(_legend)


# ------------------------------------------------------------------ rules
## A weapon's damage type (data/parts.json dmg_type).
static func weapon_type(w: Dictionary) -> String:
	return String(w.get("dmg_type", "kinetic"))


## The damage type a combo weapon's finisher switches to ("" when none or
## the same as its normal hits).
static func finisher_type(w: Dictionary) -> String:
	var prof: Dictionary = CombatCfg.profile(w)
	if String(prof.get("behaviour", "")) != "combo":
		return ""
	var ft := String(prof.get("finisher_dmg_type", ""))
	return "" if ft == weapon_type(w) else ft


## "EFFECTIVE" when this damage type gets a bonus on the slot, "WEAK" when
## another type does and this one doesn't, "" when no type is favoured.
static func verdict(dmg_type: String, slot: String) -> String:
	if float((Robot.DAMAGE_MULT.get(dmg_type, {}) as Dictionary).get(slot, 1.0)) > 1.0:
		return "EFFECTIVE"
	for t in Robot.DAMAGE_MULT:
		if float((Robot.DAMAGE_MULT[t] as Dictionary).get(slot, 1.0)) > 1.0:
			return "WEAK"
	return ""


## Whether breaking `slot` with weapon `w` drops it intact, mirroring
## Robot._destroy_part: "yes" (every hit cuts), "finisher" (only the combo
## finisher cuts) or "" (it breaks into scrap). Chassis and junk parts never
## detach intact.
static func cuts_intact(w: Dictionary, slot: String, part: Dictionary) -> String:
	if w.is_empty() or slot == "chassis" or bool(part.get("junk", false)):
		return ""
	if weapon_type(w) == "cutting":
		return "yes"
	if finisher_type(w) == "cutting":
		return "finisher"
	return ""


## The card's content as plain data: [{slot, tag, ratio, hp, max_hp,
## destroyed, aimed, arms: {arm: {verdict, cut}}}] for every part `foe`
## still has a record for, in PartDB.SLOTS order. `arms` only lists the
## viewer's working weapons.
static func rows_for(viewer: Robot, foe: Robot, aimed: String = "") -> Array:
	var out: Array = []
	if foe == null:
		return out
	for slot in PartDB.SLOTS:
		if not foe.parts.has(slot):
			continue
		var p: Dictionary = foe.parts[slot]
		var arms := {}
		if viewer != null:
			for arm in ARMS:
				if not viewer.has_weapon(arm):
					continue
				var w := viewer.weapon_data(arm)
				arms[arm] = {"verdict": verdict(weapon_type(w), slot),
					"cut": cuts_intact(w, slot, p.get("data", {}) as Dictionary)}
		out.append({"slot": slot, "tag": String(TAGS.get(slot, slot.to_upper())),
			"hp": float(p["hp"]), "max_hp": float(p["max_hp"]),
			"ratio": clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0),
			"destroyed": bool(p["destroyed"]), "aimed": slot == aimed, "arms": arms})
	return out


# ------------------------------------------------------------------ update
## Called by the HUD every frame with what the crosshair is on (foe may be
## null). Keeps the last target up for LINGER seconds after the aim leaves.
func track(p_player: Robot, foe: Robot, slot: String, delta: float, blocked: bool = false) -> void:
	player = p_player
	if foe != null:
		target = foe
		aimed_slot = slot
		_linger = LINGER
	else:
		_linger = maxf(0.0, _linger - delta)
		aimed_slot = ""
	if target != null and (not is_instance_valid(target) or target.dead or target.linked_out):
		target = null
	if target == null or _linger <= 0.0 or blocked:
		visible = false
		if target == null or _linger <= 0.0:
			target = null
		return
	visible = true
	refresh()


## Rebuilds (when the target, its parts or your arms changed) and fills the card.
func refresh() -> void:
	if target == null or not is_instance_valid(target):
		return
	full_detail = player == null or player.sensor_mult() >= FULL_DETAIL_SENSOR
	var rows := rows_for(player, target, aimed_slot)
	var key := "%d|%s|%s" % [target.get_instance_id(), ",".join(rows.map(func(r: Dictionary) -> String: return String(r["slot"]))), _arm_key()]
	if key != _built_for:
		_build_rows(rows)
		_built_for = key
	var arms_text := _arms_text()
	# Redraw-only-on-change (docs/raid-ui-performance.md): re-applying the same
	# colours and texts to ~40 labels every frame made each one re-layout. The
	# card only changes when the numbers it shows change.
	var sig := hash([key, full_detail, arms_text, rows])
	if sig == _shown_sig:
		return
	_shown_sig = sig
	_title.text = "SCAN  %s%s" % [target.display_name.to_upper(), "" if full_detail else "   (weak optics)"]
	_arms_label.text = arms_text
	var any_cut := false
	var any_finisher := false
	for r in rows:
		var ui: Dictionary = _rows[r["slot"]]
		var aimed := bool(r["aimed"])
		var tag: Label = ui["tag"]
		tag.text = ("> " if aimed else "  ") + String(r["tag"])
		tag.add_theme_color_override("font_color", COL_AIMED if aimed else COL_TAG)
		(ui["row"] as Control).modulate = Color(1, 1, 1, 1.0 if not r["destroyed"] else 0.55)
		var bar: ProgressBar = ui["bar"]
		bar.value = float(r["ratio"]) * 100.0
		bar.modulate = Color(1.0, 0.25, 0.2).lerp(Color(0.3, 1.0, 0.4), float(r["ratio"]))
		var hp: Label = ui["hp"]
		if r["destroyed"]:
			hp.text = "GONE"
			hp.add_theme_color_override("font_color", Color(1, 0.35, 0.3))
		else:
			hp.text = "%d" % ceili(float(r["hp"])) if full_detail else ""
			hp.add_theme_color_override("font_color", Color(0.9, 0.95, 1.0))
		for arm in ARMS:
			var cell: Dictionary = (ui["cells"] as Dictionary).get(arm, {})
			if cell.is_empty():
				continue
			var info: Dictionary = (r["arms"] as Dictionary).get(arm, {})
			var v := String(info.get("verdict", ""))
			var cut := String(info.get("cut", ""))
			var lab: Label = cell["label"]
			if r["destroyed"]:
				v = ""
			lab.text = v if v != "" else "-"
			lab.add_theme_color_override("font_color", COL_GOOD if v == "EFFECTIVE" else (COL_WEAK if v == "WEAK" else COL_DIM))
			var icon: ScissorsIcon = cell["icon"]
			var icon_mode: String = "" if r["destroyed"] else cut
			if icon.mode != icon_mode:  # redraw only when the scissors change
				icon.mode = icon_mode
				icon.queue_redraw()
			any_cut = any_cut or (cut == "yes" and not r["destroyed"])
			any_finisher = any_finisher or (cut == "finisher" and not r["destroyed"])
	if any_cut or any_finisher:
		_legend.text = "Scissors: that arm cuts the part off INTACT (salvage)." + (
			" Dim = only the combo finisher cuts." if any_finisher else "")
		_legend.add_theme_color_override("font_color", COL_CUT)
	else:
		_legend.text = "No cutting weapon: broken parts shatter into scrap."
		_legend.add_theme_color_override("font_color", COL_DIM)


func _arm_key() -> String:
	var s := ""
	for arm in ARMS:
		s += (String(player.loadout.get(arm, "")) if player != null and player.has_weapon(arm) else "-") + ";"
	return s


func _arms_text() -> String:
	var bits: PackedStringArray = []
	for arm in ARMS:
		if player == null or not player.has_weapon(arm):
			continue
		var w := player.weapon_data(arm)
		bits.append("%s %s (%s)" % ["L" if arm == "weapon_l" else "R",
			String(w.get("name", "?")), weapon_type(w)])
	return "   ".join(bits) if not bits.is_empty() else "No working weapons"


func _build_rows(rows: Array) -> void:
	for c in _rows_box.get_children():
		_rows_box.remove_child(c)
		c.queue_free()
	_rows.clear()
	# Column headings line up with the per-arm cells.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.add_child(_fixed(_label("", 11, COL_DIM), 74))
	head.add_child(_fixed(_label("HEALTH", 11, COL_DIM), 112))
	for arm in ARMS:
		if player != null and player.has_weapon(arm):
			# Indented past the scissors slot so it sits over the verdicts.
			head.add_child(_fixed(_label(("     L ARM" if arm == "weapon_l" else "     R ARM"), 11, COL_DIM), CELL_W))
	_rows_box.add_child(head)
	for r in rows:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var tag := _fixed(_label("", 13, COL_TAG), 74)
		row.add_child(tag)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(72, 9)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.show_percentage = false
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		Hud._style_bar(bar)
		row.add_child(bar)
		var hp := _fixed(_label("", 12), 34)
		hp.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(hp)
		var cells := {}
		for arm in ARMS:
			if player == null or not player.has_weapon(arm):
				continue
			var cell := HBoxContainer.new()
			cell.add_theme_constant_override("separation", 2)
			cell.custom_minimum_size = Vector2(CELL_W, 0)
			var icon := ScissorsIcon.new()
			cell.add_child(icon)
			var lab := _label("", 13)
			cell.add_child(lab)
			row.add_child(cell)
			cells[arm] = {"icon": icon, "label": lab}
		_rows_box.add_child(row)
		_rows[r["slot"]] = {"row": row, "tag": tag, "bar": bar, "hp": hp, "cells": cells}


func _label(text: String, size: int, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", UiFont.size(size))  # C125 readable floor
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 4)
	return l


func _fixed(l: Label, w: float) -> Label:
	l.custom_minimum_size = Vector2(w, 0)
	l.clip_text = true
	return l


## Small drawn scissors (the default font has no glyph for it): bright when
## every hit cuts, dim when only the combo finisher does, empty otherwise.
class ScissorsIcon:
	extends Control
	var mode: String = ""

	func _init() -> void:
		custom_minimum_size = Vector2(14, 14)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if mode == "":
			return
		var c := ScanCard.COL_CUT if mode == "yes" else Color(ScanCard.COL_CUT, 0.45)
		var s := size
		# Blades crossing at the pivot, finger loops at the bottom.
		draw_line(Vector2(s.x * 0.15, s.y * 0.05), Vector2(s.x * 0.68, s.y * 0.62), c, 2.0, true)
		draw_line(Vector2(s.x * 0.85, s.y * 0.05), Vector2(s.x * 0.32, s.y * 0.62), c, 2.0, true)
		draw_arc(Vector2(s.x * 0.24, s.y * 0.78), s.x * 0.17, 0.0, TAU, 12, c, 1.6, true)
		draw_arc(Vector2(s.x * 0.76, s.y * 0.78), s.x * 0.17, 0.0, TAU, 12, c, 1.6, true)
