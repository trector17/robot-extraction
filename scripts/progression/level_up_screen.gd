class_name LevelUpScreen
extends Control
## Full-screen level-up card, shown after the run-end debrief (extract or
## death) when the run's XP crossed one or more pilot levels. One screen
## covers every level gained: old -> new level, perk points, every unlock,
## and what comes next. Any key, click or pad button continues. Level-ups
## outside raids (jobs) keep the LevelToast card.

signal continued

const PilotStyle := preload("res://scripts/progression/pilot_style.gd")
const MIN_HOLD := 0.6          # presses before this are ignored (the one that closed the debrief)
const AUTO_HEADLESS := 0.3     # headless only, like RunEndScreen: continue on its own
const ROWS_PER_COLUMN := 12

var from_level: int = 1
var to_level: int = 2
var panel: PanelContainer
var _age: float = 0.0
var _done: bool = false


## Opens over `parent` if the debrief says levels were gained, else null.
static func open_if_leveled(parent: Node, debrief: Dictionary) -> LevelUpScreen:
	var a := int(debrief.get("level_before", 0))
	var b := int(debrief.get("level_after", 0))
	if parent == null or a < 1 or b <= a:
		return null
	var s := LevelUpScreen.new()
	s.name = "LevelUpScreen"
	s.from_level = a
	s.to_level = b
	parent.add_child(s)
	return s


## Perk points granted by levels from+1 .. to (bonus points included).
static func points_between(from: int, to: int) -> int:
	var n := 0
	for lv in range(from + 1, to + 1):
		n += LevelRewards.points_at(lv)
	return n


## Every unlock of levels from+1 .. to. Bonus perk points are in the total.
static func unlocks_between(from: int, to: int) -> Array:
	return LevelRewards.all().filter(func(r: Dictionary) -> bool:
		return int(r["level"]) > from and int(r["level"]) <= to and String(r["kind"]) != "perk_point")


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = PilotStyle.theme()
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.025, 0.015, 0.88)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", PilotStyle.box(Color(0.09, 0.07, 0.04, 0.97), PilotStyle.ACCENT, 2, 8, 28))
	panel.custom_minimum_size = Vector2(720, 0)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)

	_line(v, "NEURAL LINK UPGRADED", 16, PilotStyle.TEXT_DIM)
	_line(v, "PILOT LEVEL  %d  →  %d" % [from_level, to_level], 46, PilotStyle.ACCENT).name = "Levels"
	var pts := points_between(from_level, to_level)
	_line(v, "+%d perk point%s  ·  open PILOT to spend %s" % [pts, "" if pts == 1 else "s", "it" if pts == 1 else "them"], 18, PilotStyle.TEXT).name = "Points"
	v.add_child(HSeparator.new())
	var got := unlocks_between(from_level, to_level)
	if not got.is_empty():
		_line(v, "UNLOCKED", 15, PilotStyle.GOOD)
		_build_unlocks(v, got)
		v.add_child(HSeparator.new())
	var nxt := LevelRewards.upcoming(to_level, 1)
	_line(v, "NEXT  " + LevelRewards.line(nxt[0]) if not nxt.is_empty() else "Every level unlock is yours", 15, PilotStyle.TEXT_DIM).name = "Next"
	_line(v, "Press any key to continue", 14, PilotStyle.TEXT_FAINT)

	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.25)
	SoundKit.ui("confirm")


func _line(v: Control, text: String, size_px: int, col: Color) -> Label:
	var l := PilotStyle.label(text, size_px, col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	return l


## One row per unlock. A long list drops the descriptions and adds columns.
func _build_unlocks(v: Control, got: Array) -> void:
	var cols := ceili(float(got.size()) / ROWS_PER_COLUMN)
	var g := GridContainer.new()
	g.name = "Unlocks"
	g.columns = cols
	g.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	g.add_theme_constant_override("h_separation", 28)
	g.add_theme_constant_override("v_separation", 6)
	v.add_child(g)
	for r in got:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		g.add_child(h)
		var lv := PilotStyle.label("Lv %d" % int(r["level"]), 14, PilotStyle.TEXT_FAINT)
		lv.custom_minimum_size = Vector2(46, 0)
		h.add_child(lv)
		h.add_child(PilotStyle.label(String(r["name"]), 17, PilotStyle.GOOD))
		if cols == 1 and String(r["desc"]) != "":
			var d := PilotStyle.label(String(r["desc"]), 13, PilotStyle.TEXT_DIM)
			d.custom_minimum_size = Vector2(420, 0)
			d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(d)


func _process(delta: float) -> void:
	_age += delta
	if DisplayServer.get_name() == "headless" and not RunEndScreen.hold_in_headless and _age >= AUTO_HEADLESS:
		press()


func _input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	var pressed: bool = (event is InputEventKey and event.pressed and not event.echo) \
		or (mb != null and mb.pressed and mb.button_index < MOUSE_BUTTON_WHEEL_UP) \
		or (event is InputEventJoypadButton and event.pressed)
	if not pressed:
		return
	get_viewport().set_input_as_handled()
	if _age >= MIN_HOLD:
		press()


func press() -> void:
	if _done:
		return
	_done = true
	continued.emit()
