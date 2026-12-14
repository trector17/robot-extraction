class_name RunDebrief
extends Control
## End-of-run XP breakdown, shown once in the mech bay after a run
## (Progression.last_debrief with seen == false). Lines tally in one by one,
## then the XP bar fills from the old total to the new one, flashing on each
## level gained. Click CONTINUE (or anywhere after the tally) to close;
## PILOT opens the Pilot screen.

signal closed

const PilotStyle := preload("res://scripts/progression/pilot_style.gd")
const LINE_TIME := 0.28

var debrief: Dictionary = {}
var host: Node
var rows: Array = []          # [{value: Label, xp: int}]
var total_label: Label
var level_label: Label
var xp_text: Label
var xp_fill: Control
var levelup_label: Label
var _tw: Tween
var done: bool = false
## C27: true when the tally sits inside the in-run debrief (RunEndScreen):
## no dim, no own buttons, no big EXTRACTED header (the host shows those).
var embedded: bool = false
var _panel: PanelContainer


## Opens the debrief over `host` if the last run has one not yet seen.
static func show_if_pending(p_host: Node) -> RunDebrief:
	var d := Progression.last_debrief
	if d.is_empty() or bool(d.get("seen", true)):
		return null
	return open_over(p_host, d)


static func open_over(p_host: Node, d: Dictionary) -> RunDebrief:
	var layer := CanvasLayer.new()
	layer.layer = 11
	p_host.add_child(layer)
	var s := RunDebrief.new()
	s.debrief = d
	s.host = p_host
	s.closed.connect(func() -> void: layer.queue_free())
	layer.add_child(s)
	d["seen"] = true
	Progression._save()
	return s


func _ready() -> void:
	theme = PilotStyle.theme()
	var p := PanelContainer.new()
	_panel = p
	if embedded:
		mouse_filter = Control.MOUSE_FILTER_PASS
		p.add_theme_stylebox_override("panel", PilotStyle.box(Color(0.06, 0.065, 0.08, 0.9), PilotStyle.BORDER, 1, 6, 14))
		p.custom_minimum_size = Vector2(440, 0)
		p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		p.minimum_size_changed.connect(update_minimum_size)
		add_child(p)
	else:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_STOP
		var dim := ColorRect.new()
		dim.color = Color(0, 0, 0, 0.55)
		dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(dim)
		var center := CenterContainer.new()
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(center)
		p.add_theme_stylebox_override("panel", PilotStyle.box(Color(0.075, 0.08, 0.095, 0.98), PilotStyle.ACCENT_DIM, 1, 8, 22))
		p.custom_minimum_size = Vector2(560, 0)
		center.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	var ok := bool(debrief.get("extracted", false))
	var head := HBoxContainer.new()
	v.add_child(head)
	var t := PilotStyle.label("PILOT XP" if embedded else "RUN DEBRIEF", 13, PilotStyle.ACCENT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	if bool(debrief.get("junk", false)):
		head.add_child(PilotStyle.label("JUNKYARD BOT", 12, PilotStyle.TEXT_FAINT))
	if not embedded:
		v.add_child(PilotStyle.label("EXTRACTED" if ok else "LINK SEVERED", 30, PilotStyle.GOOD if ok else PilotStyle.BAD))
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 8)
	v.add_child(sep)

	for l in debrief.get("lines", []):
		var detail := ""
		if bool(l.get("time", false)):
			detail = "%d:%02d" % [int(l["count"]) / 60, int(l["count"]) % 60]
		elif int(l.get("count", 0)) > 0:
			detail = "x%d" % int(l["count"])
		_row(v, String(l["label"]), detail, int(l["xp"]), PilotStyle.TEXT)
	# C43: per-map and per-boss multipliers.
	if float(debrief.get("map_mult", 1.0)) > 1.0:
		_row(v, "%s bonus" % String(MapDB.get_map(String(debrief.get("map", ""))).get("name", "Map")), "x%.2f" % float(debrief["map_mult"]), 0, PilotStyle.ACCENT, true)
	if float(debrief.get("boss_mult", 1.0)) > 1.0:
		_row(v, "Boss takedown bonus", "x%.1f" % float(debrief["boss_mult"]), 0, PilotStyle.ACCENT, true)
	if float(debrief.get("red_mult", 1.0)) > 1.0:
		_row(v, "Red Yard bonus", "x%.1f" % float(debrief["red_mult"]), 0, PilotStyle.ACCENT, true)
	if float(debrief.get("junk_mult", 1.0)) < 1.0:
		_row(v, "Junkyard bot: half XP, no Red Yard bonus", "x%.1f" % float(debrief["junk_mult"]), 0, PilotStyle.TEXT_DIM, true)
	if float(debrief.get("death_fraction", 1.0)) < 1.0:
		var why := String(debrief.get("reason", ""))  # C121: "Raid timer expired"
		_row(v, "Link severed%s: XP banked" % ((" (%s)" % why.to_lower()) if why != "" else ""), "%d%%" % int(round(float(debrief["death_fraction"]) * 100.0)), 0, PilotStyle.BAD, true)
	if int(debrief.get("streak_bonus", 0)) > 0:  # C58
		var sd: Dictionary = debrief.get("streak", {})
		_row(v, "Extract streak %d" % int(sd.get("before", 0)), "+%d%%" % int(round(float(sd.get("xp_bonus", 0.0)) * 100.0)), int(debrief["streak_bonus"]), PilotStyle.GOOD)
	if int(debrief.get("rested_bonus", 0)) > 0:
		_row(v, "Well rested (home bunk)", "", int(debrief["rested_bonus"]), PilotStyle.GOOD)
	if int(debrief.get("case_bonus", 0)) > 0:
		_row(v, "Collector's Case perks", "", int(debrief["case_bonus"]), PilotStyle.GOOD)
	for c in debrief.get("challenges", []):  # debriefs saved before C44
		_row(v, "Challenge: %s" % String(c["name"]), "+%d Cr" % int(c.get("credits", 0)), int(c["xp"]), PilotStyle.GOOD)
	var jobs_done := JobBoard.ready_jobs()  # C44: they pay when torn off the board
	for id in jobs_done:
		_row(v, "Job done: %s" % String(JobBoard.def(String(id)).get("text", id)), "collect at the Job Board", 0, PilotStyle.GOOD, true)
	if (debrief.get("lines", []) as Array).is_empty() and (debrief.get("challenges", []) as Array).is_empty() and jobs_done.is_empty():
		v.add_child(PilotStyle.label("Nothing worth logging this time.", 14, PilotStyle.TEXT_DIM))

	# Tier locks (D4): parts in the stash your assembly can't fit yet, so
	# they read as goals to keep rather than junk to sell.
	for w in waiting_lines():
		var wl := PilotStyle.label(w, 14, PilotStyle.BAD.lightened(0.15))
		wl.tooltip_text = "Mech bay stash: \"Can't fit\" filter. Upgrade your home Robot Assembly to fit them."
		wl.mouse_filter = Control.MOUSE_FILTER_PASS
		v.add_child(wl)

	var sep2 := HSeparator.new()
	sep2.add_theme_constant_override("separation", 10)
	v.add_child(sep2)
	var tot := HBoxContainer.new()
	v.add_child(tot)
	var tl := PilotStyle.label("PILOT XP BANKED", 16, PilotStyle.TEXT)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tot.add_child(tl)
	total_label = PilotStyle.label("+0", 26, PilotStyle.XP)
	tot.add_child(total_label)

	var lvrow := HBoxContainer.new()
	lvrow.add_theme_constant_override("separation", 10)
	v.add_child(lvrow)
	level_label = PilotStyle.label("LV %d" % int(debrief.get("level_before", 1)), 18, PilotStyle.ACCENT)
	lvrow.add_child(level_label)
	var bar := PilotStyle.bar(12, PilotStyle.ACCENT)
	bar["root"].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar["root"].size_flags_vertical = Control.SIZE_SHRINK_CENTER
	xp_fill = bar["fill"]
	lvrow.add_child(bar["root"])
	xp_text = PilotStyle.label("", 12, PilotStyle.TEXT_DIM)
	xp_text.custom_minimum_size = Vector2(120, 0)
	xp_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lvrow.add_child(xp_text)
	levelup_label = PilotStyle.label("", 18, PilotStyle.ACCENT)
	levelup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	levelup_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(levelup_label)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 8)
	btns.visible = not embedded  # C27: the run-end screen continues on any key
	v.add_child(btns)
	var pilot := PilotStyle.button("OPEN PILOT", 15)
	pilot.custom_minimum_size = Vector2(160, 40)
	pilot.pressed.connect(func() -> void:
		close()
		if is_instance_valid(host):
			PilotScreen.open_over(host))
	btns.add_child(pilot)
	var cont := PilotStyle.accent_button("CONTINUE", 16)
	cont.custom_minimum_size = Vector2(0, 40)
	cont.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cont.pressed.connect(close)
	btns.add_child(cont)
	_set_xp(int(debrief.get("xp_before", 0)))
	_animate()


func _get_minimum_size() -> Vector2:
	return _panel.get_combined_minimum_size() if embedded and _panel else Vector2.ZERO


## "2 parts waiting on Assembly Mk II (pilot Lv12)", one line per mark.
static func waiting_lines() -> Array[String]:
	var spare: Array = GameState.inventory.filter(func(i: Dictionary) -> bool: return not GameState.is_equipped(String(i.get("uid", ""))))
	var out: Array[String] = []
	for w in HomeBase.waiting_counts(spare):
		var n := int(w["count"])
		out.append("%d part%s waiting on Assembly %s (pilot Lv%d)" % [n, "" if n == 1 else "s", String(w["mark"]), int(w["level"])])
	return out


func _row(parent: Control, text: String, detail: String, xp: int, color: Color, modifier: bool = false) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var l := PilotStyle.label(text, 15, color)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	h.add_child(l)
	var d := PilotStyle.label(detail, 14, PilotStyle.TEXT_DIM)
	d.custom_minimum_size = Vector2(70, 0)
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(d)
	var x := PilotStyle.label("" if modifier else "+0", 15, PilotStyle.XP)
	x.custom_minimum_size = Vector2(80, 0)
	x.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(x)
	h.modulate.a = 0.0
	parent.add_child(h)
	rows.append({"row": h, "value": x, "xp": xp, "modifier": modifier})


func _animate() -> void:
	_tw = create_tween()
	for r in rows:
		var row: Control = r["row"]
		_tw.tween_property(row, "modulate:a", 1.0, 0.12)
		if not bool(r["modifier"]):
			var lab: Label = r["value"]
			_tw.parallel().tween_method(func(n: float) -> void: lab.text = "+%d" % int(n), 0.0, float(r["xp"]), LINE_TIME)
		_tw.tween_interval(0.05)
	var total := int(debrief.get("total", 0))
	_tw.tween_method(func(n: float) -> void: total_label.text = "+%s" % PilotScreen._num(int(n)), 0.0, float(total), 0.5)
	_tw.tween_method(func(n: float) -> void: _set_xp(int(n)), float(debrief.get("xp_before", 0)), float(debrief.get("xp_after", 0)), 1.0).set_ease(Tween.EASE_OUT)
	_tw.tween_callback(func() -> void: done = true)


## Jumps to the end of the tally (tests, screenshots, impatient pilots).
func finish_now() -> void:
	if _tw and _tw.is_valid():
		_tw.kill()
	for r in rows:
		(r["row"] as Control).modulate.a = 1.0
		if not bool(r["modifier"]):
			(r["value"] as Label).text = "+%d" % int(r["xp"])
	total_label.text = "+%s" % PilotScreen._num(int(debrief.get("total", 0)))
	_set_xp(int(debrief.get("xp_after", 0)))
	done = true


func _set_xp(total: int) -> void:
	var lp := Progression.level_progress(total)
	var lv := int(lp["level"])
	if level_label.text != "LV %d" % lv:
		level_label.text = "LV %d" % lv
		if lv > int(debrief.get("level_before", 1)):
			var lv0 := int(debrief.get("level_before", 1))
			var pts := 0
			var got: Array[String] = []
			for L in range(lv0 + 1, lv + 1):
				pts += LevelRewards.points_at(L)
				for r in LevelRewards.at(L):
					if String(r["kind"]) != "perk_point":
						got.append(String(r["name"]))
			levelup_label.text = "LEVEL UP!  Pilot level %d  ·  +%d perk point%s" % [lv, pts, "" if pts == 1 else "s"]
			if not got.is_empty():
				levelup_label.text += "\nUnlocked: " + ", ".join(got)
			level_label.pivot_offset = level_label.size * 0.5
			level_label.scale = Vector2(1.4, 1.4)
			create_tween().tween_property(level_label, "scale", Vector2.ONE, 0.3)
	if int(lp["need"]) <= 0:
		# C91: past the cap the bar tracks the next Link Sync rank.
		var sp := LinkSync.progress(total)
		PilotStyle.set_bar(xp_fill, float(sp["ratio"]))
		xp_text.text = ("SYNC %d  %s / %s" % [int(sp["rank"]), PilotScreen._num(int(sp["into"])), PilotScreen._num(int(sp["need"]))]) if int(sp["need"]) > 0 else "SYNC %d" % int(sp["rank"])
		return
	PilotStyle.set_bar(xp_fill, float(lp["ratio"]))
	xp_text.text = "%s / %s" % [PilotScreen._num(int(lp["into"])), PilotScreen._num(int(lp["need"]))]


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and not done:
		finish_now()
		accept_event()


func close() -> void:
	closed.emit()
