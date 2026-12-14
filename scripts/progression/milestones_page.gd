class_name MilestonesPage
extends Control
## The Milestones page of the Pilot screen (C89): every lifetime milestone
## track as a card (medal for the tier reached, the next goal, a progress bar
## and the title it grants) grouped by category, and the Titles column where
## any earned title (level or milestone) can be worn. Opened from the Pilot
## screen's MILESTONES button; Esc / BACK returns to the Neural Link.

signal closed

const PilotStyle := preload("res://scripts/progression/pilot_style.gd")
const COLUMNS := 4

var count_label: Label
var title_label: Label
var grid_box: VBoxContainer
var titles_box: VBoxContainer
var cards: Dictionary = {}   # track id -> card PanelContainer


func _ready() -> void:
	name = "MilestonesPage"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = PilotStyle.theme()
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.035, 0.045, 0.97)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 40
	root.offset_right = -40
	root.offset_top = 28
	root.offset_bottom = -28
	root.add_theme_constant_override("separation", 10)
	add_child(root)
	root.add_child(_build_header())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	root.add_child(body)
	var lp := PilotStyle.panel(PilotStyle.PANEL, 10)
	lp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(lp)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lp.add_child(sc)
	grid_box = VBoxContainer.new()
	grid_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_box.add_theme_constant_override("separation", 8)
	sc.add_child(grid_box)
	var rp := PilotStyle.panel(PilotStyle.PANEL, 12)
	rp.custom_minimum_size = Vector2(270, 0)
	body.add_child(rp)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	rp.add_child(rv)
	rv.add_child(PilotStyle.header("Titles"))
	var hint := PilotStyle.label("Pick one to wear next to your callsign on the Neural Link.", 12, PilotStyle.TEXT_FAINT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(hint)
	var tsc := ScrollContainer.new()
	tsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tsc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(tsc)
	titles_box = VBoxContainer.new()
	titles_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles_box.add_theme_constant_override("separation", 3)
	tsc.add_child(titles_box)
	Milestones.events.changed.connect(refresh)
	refresh()
	Milestones.mark_seen()


func _exit_tree() -> void:
	if Milestones.events.changed.is_connected(refresh):
		Milestones.events.changed.disconnect(refresh)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and is_visible_in_tree():
		close()
		get_viewport().set_input_as_handled()


func close() -> void:
	closed.emit()
	queue_free()


func _build_header() -> Control:
	var p := PilotStyle.panel(PilotStyle.PANEL, 12)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)
	p.add_child(hb)
	hb.add_child(MilestoneMedal.new(3, 56.0))
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 2)
	hb.add_child(mid)
	mid.add_child(PilotStyle.label("MILESTONES", 24, PilotStyle.ACCENT))
	title_label = PilotStyle.label("", 15, PilotStyle.TEXT_DIM)
	mid.add_child(title_label)
	var cp := PanelContainer.new()
	cp.add_theme_stylebox_override("panel", PilotStyle.box(Color(0.1, 0.11, 0.13), PilotStyle.BORDER, 1, 5, 12))
	cp.custom_minimum_size = Vector2(170, 0)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", -2)
	cp.add_child(cv)
	var ct := PilotStyle.label("REACHED", 11, PilotStyle.TEXT_DIM)
	ct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cv.add_child(ct)
	count_label = PilotStyle.label("0 / 0", 28, PilotStyle.TEXT)
	count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cv.add_child(count_label)
	hb.add_child(cp)
	var back := PilotStyle.button("BACK  [Esc]", 14)
	back.name = "BackButton"
	back.custom_minimum_size = Vector2(130, 0)
	back.pressed.connect(close)
	hb.add_child(back)
	return p


func refresh() -> void:
	if count_label == null:
		return
	count_label.text = "%d / %d" % [Milestones.earned_count(), Milestones.total_count()]
	var t := Progression.title()
	title_label.text = "Pilot %s  ·  %s" % [PilotScreen._callsign(), ("\"%s\"" % t) if t != "" else "no title yet"]
	_build_cards()
	_build_titles()


func _build_cards() -> void:
	for c in grid_box.get_children():
		c.queue_free()
	cards = {}
	var unseen := Milestones.unseen
	for cat in Milestones.categories():
		var head := HBoxContainer.new()
		grid_box.add_child(head)
		var hl := PilotStyle.header(String(cat))
		hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(hl)
		var n := 0
		var tot := 0
		for d in Milestones.defs():
			if String(d.get("cat", "")) == String(cat):
				n += Milestones.tier(String(d["id"]))
				tot += (d.get("goals", []) as Array).size()
		head.add_child(PilotStyle.label("%d / %d" % [n, tot], 12, PilotStyle.TEXT_FAINT))
		var g := GridContainer.new()
		g.columns = COLUMNS
		g.add_theme_constant_override("h_separation", 8)
		g.add_theme_constant_override("v_separation", 8)
		grid_box.add_child(g)
		for d in Milestones.defs():
			if String(d.get("cat", "")) == String(cat):
				var id := String(d["id"])
				var fresh := false
				for u in unseen:
					if String(u).get_slice(":", 0) == id:
						fresh = true
				var card := _card(d, fresh)
				cards[id] = card
				g.add_child(card)


func _card(d: Dictionary, fresh: bool) -> PanelContainer:
	var id := String(d["id"])
	var pr := Milestones.progress(id)
	var t := int(pr["tier"])
	var col := Milestones.tier_color(t)
	var card := PanelContainer.new()
	card.name = "Card_" + id
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bg := PilotStyle.PANEL_LIGHT if t > 0 else Color(0.09, 0.098, 0.115)
	card.add_theme_stylebox_override("panel", PilotStyle.box(bg, col.darkened(0.25) if t > 0 else PilotStyle.BORDER, 2 if t >= 3 else 1, 5, 10))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	card.add_child(h)
	var medal := MilestoneMedal.new(t, 46.0)
	medal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(medal)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 2)
	h.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var nm := PilotStyle.label(String(d.get("name", id)), 15, PilotStyle.TEXT if t > 0 else PilotStyle.TEXT_DIM)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.clip_text = true
	top.add_child(nm)
	if fresh:
		top.add_child(PilotStyle.label("NEW", 11, PilotStyle.GOOD))
	top.add_child(PilotStyle.label(("%s %s" % [Milestones.tier_metal(t).to_upper(), Milestones.tier_name(t)]) if t > 0 else "LOCKED", 11, col.lightened(0.2) if t > 0 else PilotStyle.TEXT_FAINT))
	var maxed := bool(pr["maxed"])
	var mid := HBoxContainer.new()
	v.add_child(mid)
	var goal := PilotStyle.label("All tiers reached" if maxed else Milestones.goal_text(id, t + 1), 12, PilotStyle.TEXT_DIM)
	goal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	goal.clip_text = true
	mid.add_child(goal)
	mid.add_child(PilotStyle.label(PilotScreen._num(int(pr["value"])) if maxed else "%s / %s" % [PilotScreen._num(int(pr["value"])), PilotScreen._num(int(pr["goal"]))], 12, PilotStyle.TEXT))
	var bar := PilotStyle.bar(6, Milestones.tier_color(mini(t + 1, Milestones.tier_count())) if not maxed else col)
	v.add_child(bar["root"])
	PilotStyle.set_bar(bar["fill"], float(pr["ratio"]))
	var nt := "\"%s\"" % Milestones.title_of(id, t) if maxed else "Next title  \"%s\"" % Milestones.title_of(id, t + 1)
	var tl := PilotStyle.label(nt, 11, PilotStyle.ACCENT if maxed else PilotStyle.TEXT_FAINT)
	tl.clip_text = true
	v.add_child(tl)
	var tips: Array[String] = []
	for i in Milestones.goals(id).size():
		tips.append("%s %s  %s  ->  \"%s\"%s" % [Milestones.tier_metal(i + 1), Milestones.tier_name(i + 1), Milestones.goal_text(id, i + 1), Milestones.title_of(id, i + 1), "  (reached)" if i < t else ""])
	card.tooltip_text = "\n".join(tips)
	return card


func _build_titles() -> void:
	for c in titles_box.get_children():
		c.queue_free()
	var worn := Progression.title()
	var list := Milestones.titles()
	if list.is_empty():
		var none := PilotStyle.label("No titles yet. Reach a milestone (or pilot level 8) to earn your first.", 13, PilotStyle.TEXT_DIM)
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		titles_box.add_child(none)
		return
	# Strongest first: platinum .. bronze, then level titles.
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["tier"]) != int(b["tier"]):
			return int(a["tier"]) > int(b["tier"])
		return int(a.get("level", 0)) > int(b.get("level", 0)))
	for e in list:
		var ttl := String(e["title"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		titles_box.add_child(row)
		if String(e["kind"]) == "milestone":
			row.add_child(MilestoneMedal.new(int(e["tier"]), 24.0))
		else:
			var lv := PilotStyle.label("Lv%d" % int(e["level"]), 10, PilotStyle.ACCENT)
			lv.custom_minimum_size = Vector2(24, 0)
			lv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(lv)
		var b := PilotStyle.button(ttl, 13)
		b.name = "Title_" + ttl.replace(" ", "_")
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggle_mode = true
		b.button_pressed = ttl == worn
		if ttl == worn:
			b.text = ttl + "   (worn)"
			b.add_theme_color_override("font_color", PilotStyle.ACCENT)
			b.add_theme_color_override("font_pressed_color", PilotStyle.ACCENT)
		b.pressed.connect(func() -> void: wear(ttl))
		row.add_child(b)


## Wears a title (the page and the Pilot screen redraw).
func wear(ttl: String) -> bool:
	return Milestones.equip(ttl)
