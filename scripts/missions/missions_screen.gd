class_name MissionsScreen
extends Control
## Full-screen Missions UI (Missions, scripts/missions/missions.gd).
##   left    maps, in ladder order, with missions done per map; a locked
##           map says what opens it (unlock rules or access codes)
##   middle  the selected map's chains and their missions, each with its
##           status: LOCKED, available, TRACKED, DONE
##   right   the selected mission: handler's story, objective checklist,
##           rewards, map, and TRACK / UNTRACK (max Missions.max_tracked)
## Keyboard / pad: arrows or D-pad move focus (focusing a row selects it),
## Enter / A on a mission toggles tracking, Esc / B closes (handled).
## Opened from the mech bay top bar (MissionsScreen.bay_button) and the hub
## Job Board ([M], hub.open_panel). Styled with GarageStyle.

signal closed

const Style := preload("res://scripts/garage/garage_style.gd")
const COL := Color(0.45, 1.0, 0.85)

var selected_map: String = ""
var selected_mission: String = ""
var map_buttons: Dictionary = {}       # map id -> Button
var mission_buttons: Dictionary = {}   # mission id -> Button
var _maps_box: VBoxContainer
var _chains_box: VBoxContainer
var _detail_box: VBoxContainer
var _track_button: Button
var _tracked_label: Label
var _message: Label
var _paid_lines: Array[String] = []


## Opens the screen on a CanvasLayer over `host` (the mech bay).
static func open_over(host: Node) -> MissionsScreen:
	var layer := CanvasLayer.new()
	layer.layer = 10
	host.add_child(layer)
	var s := MissionsScreen.new()
	s.closed.connect(func() -> void:
		layer.queue_free()
		if is_instance_valid(host) and host.has_method("refresh_all"):
			host.call("refresh_all"))
	layer.add_child(s)
	return s


## The MISSIONS button for the mech bay's top bar.
static func bay_button(host: Node) -> Button:
	var b := Style.button(button_text(), 15)
	b.name = "MissionsButton"
	b.custom_minimum_size = Vector2(130, 34)
	b.tooltip_text = "Story missions on every map: the reason to go deeper. Track up to %d; they show in raids (J for details)." % Missions.max_tracked()
	b.pressed.connect(func() -> void:
		open_over(host).closed.connect(func() -> void:
			if is_instance_valid(b):
				b.text = button_text()))
	return b


static func button_text() -> String:
	var n := Missions.tracked().size()
	return "MISSIONS" + ("  %d/%d" % [n, Missions.max_tracked()] if n > 0 else "")


func _init() -> void:
	add_user_signal("close_requested")


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = Style.theme()
	_paid_lines = Missions.pay_pending()   # missions finished in a run settle here too
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.025, 0.03, 0.92)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 32
	root.offset_right = -32
	root.offset_top = 24
	root.offset_bottom = -24
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	root.add_child(_build_header())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	root.add_child(body)
	body.add_child(_column(0.8, func(v: VBoxContainer) -> void: _maps_box = v, "Maps"))
	body.add_child(_column(1.2, func(v: VBoxContainer) -> void: _chains_box = v, "Missions"))
	body.add_child(_column(1.5, func(v: VBoxContainer) -> void: _detail_box = v, "Briefing"))
	_message = Style.label("", 14, Style.TEXT_DIM)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_message)
	if not _paid_lines.is_empty():
		_msg("Mission rewards paid: " + "; ".join(_paid_lines), true)
	else:
		_msg("Arrows / D-pad move, Enter / A tracks a mission, Esc / B closes. Tracked missions show in raids on their map (J for the full checklist).", true)
	var start := GameState.current_deploy_map() if GameState.has_method("current_deploy_map") else ""
	if not Missions.map_ids().has(start):
		start = String(Missions.map_ids()[0])
	_build_maps()
	select_map(start)
	_focus_first.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and is_visible_in_tree():
		get_viewport().set_input_as_handled()
		close()


func close() -> void:
	closed.emit()
	emit_signal("close_requested")


func _focus_first() -> void:
	if not is_inside_tree():
		return
	var b: Variant = mission_buttons.get(selected_mission, map_buttons.get(selected_map))
	if b is Button and is_instance_valid(b):
		(b as Button).grab_focus()


# ---------------------------------------------------------------- layout
func _build_header() -> Control:
	var p := Style.panel(Style.PANEL, 8)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	p.add_child(hb)
	var title := Style.label("MISSIONS", 26, Style.ACCENT)
	title.add_theme_font_override("font", Style.HEADLINE)
	hb.add_child(title)
	var sub := Style.label("Story chains on every map. Finish a map's chains for gear you can't get anywhere else, and access codes to the next map.", 14, Style.TEXT_DIM)
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hb.add_child(sub)
	_tracked_label = Style.label("", 15, COL)
	_tracked_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(_tracked_label)
	var close_b := Style.button("CLOSE  [Esc]", 15)
	close_b.custom_minimum_size = Vector2(120, 34)
	close_b.pressed.connect(close)
	hb.add_child(close_b)
	return p


func _column(ratio: float, bind: Callable, heading: String) -> Control:
	var p := Style.panel(Style.PANEL, 10)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = ratio
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	p.add_child(outer)
	outer.add_child(Style.header(heading))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	outer.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 5)
	sc.add_child(v)
	bind.call(v)
	return p


func _row_button(text: String, col: Color) -> Button:
	var b := Style.button(text, 15)
	b.focus_mode = Control.FOCUS_ALL
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_color_override("font_color", col)
	b.add_theme_color_override("font_focus_color", col.lightened(0.2))
	b.add_theme_color_override("font_hover_color", col.lightened(0.2))
	return b


# ------------------------------------------------------------------ maps
func _build_maps() -> void:
	_clear(_maps_box)
	map_buttons.clear()
	for mid in Missions.map_ids():
		var map_id := String(mid)
		var pr := Missions.map_progress(map_id)
		var lock := Missions.map_lock_text(map_id)
		var col := Style.TEXT if lock == "" else Style.TEXT_FAINT
		if pr.y > 0 and pr.x == pr.y:
			col = Style.GOOD
		var head := "%s   %d/%d" % [Missions.map_name(map_id).to_upper(), pr.x, pr.y]
		if lock != "":
			head = "LOCKED · " + head
		var b := _row_button(head + ("" if lock == "" else "\n" + lock), col)
		b.name = "Map_" + map_id
		b.tooltip_text = lock if lock != "" else "%d of %d missions done on %s." % [pr.x, pr.y, Missions.map_name(map_id)]
		b.toggle_mode = true
		b.pressed.connect(select_map.bind(map_id))
		b.focus_entered.connect(select_map.bind(map_id))
		_maps_box.add_child(b)
		map_buttons[map_id] = b


func select_map(map_id: String) -> void:
	if selected_map == map_id and not _chains_box.get_children().is_empty():
		return
	selected_map = map_id
	for k in map_buttons:
		(map_buttons[k] as Button).set_pressed_no_signal(k == map_id)
	_build_chains()
	# Select the first playable mission on that map (or the first one).
	var pick := ""
	for ch in Missions.chains_for_map(map_id):
		for m in (ch as Dictionary).get("missions", []):
			var st := Missions.status(String(m["id"]))
			if pick == "" or (st in ["active", "available"] and not (Missions.status(pick) in ["active", "available"])):
				pick = String(m["id"])
	select_mission(pick)


# ---------------------------------------------------------------- chains
func _build_chains() -> void:
	_clear(_chains_box)
	mission_buttons.clear()
	var chs := Missions.chains_for_map(selected_map)
	if chs.is_empty():
		_chains_box.add_child(Style.label("No missions on this map yet.", 14, Style.TEXT_FAINT))
		return
	var blurb := String((Missions.data().get("maps", {}) as Dictionary).get(selected_map, {}).get("blurb", MapDB.get_map(selected_map).get("blurb", "")))
	if blurb != "":
		var bl := Style.label(blurb, 13, Style.TEXT_DIM)
		bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_chains_box.add_child(bl)
	for ch in chs:
		var c: Dictionary = ch
		var done := Missions.chain_done(String(c["id"]))
		var h := Style.label(String(c.get("name", c["id"])).to_upper() + ("   COMPLETE" if done else ""), 17, Style.GOOD if done else Style.ACCENT)
		h.add_theme_font_override("font", Style.HEADLINE)
		_chains_box.add_child(h)
		var cb := Style.label(String(c.get("blurb", "")), 13, Style.TEXT_DIM)
		cb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_chains_box.add_child(cb)
		var ms: Array = c.get("missions", [])
		for i in ms.size():
			var id := String(ms[i]["id"])
			var b := _row_button("", Style.TEXT)
			b.name = "Mission_" + id
			b.toggle_mode = true
			# Reviewer 12/19: a mouse click grabs focus (which selects) before
			# `pressed`, so a toggle-on-second-click tracked on the first click.
			# Rows only select; the Track button tracks.
			b.pressed.connect(select_mission.bind(id))
			b.focus_entered.connect(select_mission.bind(id))
			_chains_box.add_child(b)
			mission_buttons[id] = b
		_chains_box.add_child(Style.hsep())
	_refresh_mission_buttons()


func _refresh_mission_buttons() -> void:
	for id in mission_buttons:
		var b := mission_buttons[id] as Button
		var st := Missions.status(String(id))
		var m := Missions.mission(String(id))
		var n: int = (Missions.chain_of(String(id)).get("missions", []) as Array).find(m) + 1
		var tag := ""
		var col := Style.TEXT
		match st:
			"done":
				tag = "DONE"
				col = Style.GOOD
			"active":
				tag = "TRACKED · step %d/%d" % [Missions.step_index(String(id)) + 1, Missions.steps(String(id)).size()]
				col = COL
			"locked":
				tag = "LOCKED"
				col = Style.TEXT_FAINT
			_:
				var si := Missions.step_index(String(id))
				tag = "available" if si == 0 else "in progress · step %d/%d" % [si + 1, Missions.steps(String(id)).size()]
		b.text = "%d. %s   ·  %s" % [n, String(m.get("title", id)), tag]
		b.add_theme_color_override("font_color", col)
		b.add_theme_color_override("font_pressed_color", col.lightened(0.25))
		b.set_pressed_no_signal(String(id) == selected_mission)


# --------------------------------------------------------------- details
func select_mission(id: String) -> void:
	selected_mission = id
	_refresh_mission_buttons()
	_build_detail()


func _build_detail() -> void:
	_clear(_detail_box)
	_track_button = null
	_tracked_label.text = "TRACKED %d/%d" % [Missions.tracked().size(), Missions.max_tracked()]
	var id := selected_mission
	var m := Missions.mission(id)
	if m.is_empty():
		_detail_box.add_child(Style.label("Pick a mission.", 14, Style.TEXT_FAINT))
		return
	var ch := Missions.chain_of(id)
	var map_id := String(ch.get("map", ""))
	var st := Missions.status(id)
	var t := Style.label(String(m.get("title", id)).to_upper(), 24, Style.TEXT)
	t.add_theme_font_override("font", Style.HEADLINE)
	_detail_box.add_child(t)
	_detail_box.add_child(Style.label("%s  ·  %s" % [Missions.map_name(map_id), String(ch.get("name", ""))], 14, Style.ACCENT))
	var stc := {"done": Style.GOOD, "active": COL, "locked": Style.BAD}.get(st, Style.TEXT_DIM) as Color
	var st_text := {"done": "DONE", "active": "TRACKED", "locked": "LOCKED: " + Missions.lock_reason(id), "available": "AVAILABLE"}.get(st, st) as String
	var stl := Style.label(st_text, 14, stc)
	stl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_box.add_child(stl)
	_detail_box.add_child(Style.hsep())
	var who := Style.label("%s on the radio:" % String(Missions.data().get("handler", "HANDLER")), 13, Style.TEXT_DIM)
	_detail_box.add_child(who)
	var story := Style.label("\"%s\"" % String(m.get("story", "")), 15, Style.TEXT)
	story.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_box.add_child(story)
	_detail_box.add_child(Style.hsep())
	_detail_box.add_child(Style.header("Objectives"))
	var cur := Missions.step_index(id)
	var steps := Missions.steps(id)
	for i in steps.size():
		var mark := "✓" if (st == "done" or i < cur) else ("▸" if i == cur else "○")
		var col := Style.GOOD if (st == "done" or i < cur) else (COL if i == cur else Style.TEXT_DIM)
		var l := Style.label("%s  %s" % [mark, Missions.step_text(steps[i])], 15, col)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail_box.add_child(l)
	if steps.any(func(s: Dictionary) -> bool: return String(s.get("kind", "")) == "recover"):
		var note := Style.label("Recovered items only count once you extract with them. A severed link puts them back in the yard.", 12, Style.TEXT_FAINT)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail_box.add_child(note)
	_detail_box.add_child(Style.hsep())
	_detail_box.add_child(Style.header("Rewards"))
	for r in m.get("rewards", []):
		var k := String(r.get("kind", ""))
		var rc := Style.TEXT
		if k in ["blueprint", "unique_tag", "part"]:
			rc = Style.SCRAP
		elif k == "access_code":
			rc = COL
		var rl := Style.label("•  " + Missions.reward_line(r) + ("   (missions only)" if k == "unique_tag" else ""), 15, rc)
		_detail_box.add_child(rl)
	_detail_box.add_child(Style.hsep())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_detail_box.add_child(row)
	_track_button = Style.accent_button("UNTRACK" if st == "active" else "TRACK", 17)
	_track_button.name = "TrackButton"
	_track_button.focus_mode = Control.FOCUS_ALL
	_track_button.custom_minimum_size = Vector2(160, 40)
	_track_button.disabled = st in ["done", "locked"]
	_track_button.tooltip_text = Missions.track_block(id) if st != "active" else "Stop tracking (progress is kept)."
	_track_button.pressed.connect(func() -> void: toggle_track(selected_mission))
	row.add_child(_track_button)
	var deploy_hint := Style.label("", 13, Style.TEXT_DIM)
	deploy_hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	deploy_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	deploy_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if st == "active":
		deploy_hint.text = "Deploy to %s: it shows on your HUD and in the briefing." % Missions.map_name(map_id)
	row.add_child(deploy_hint)


## Tracks or untracks. Returns "" on success or the reason it couldn't.
func toggle_track(id: String) -> String:
	var why := ""
	var refocus := _track_button != null and _track_button.has_focus()
	if Missions.is_tracked(id):
		Missions.untrack(id)
		_msg("Untracked \"%s\". Progress is kept." % Missions.mission(id).get("title", id), true)
	else:
		why = Missions.track_block(id)
		if why == "":
			Missions.track(id)
			_msg("Tracking \"%s\". It shows in raids on %s." % [Missions.mission(id).get("title", id), Missions.map_name(Missions.map_of(id))], true)
		else:
			_msg(why, false)
	_refresh_mission_buttons()
	_build_detail()
	if refocus and _track_button:
		_track_button.grab_focus()
	return why


## Empties a column. Buttons there may be emitting the signal that got us
## here (TRACK), so they leave the tree now and are freed at frame end.
static func _clear(box: Container) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


func _msg(text: String, ok: bool) -> void:
	if _message:
		_message.text = text
		_message.add_theme_color_override("font_color", Style.TEXT_DIM if ok else Style.WARN)
