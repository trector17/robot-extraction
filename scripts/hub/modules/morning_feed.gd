extends Node3D
## Hub module (C90 / improvements H34): the morning feed. The first time you
## come into the hub on a new day, the PA chimes and today's SCRAPLINE WIRE
## comes up in front of you: a folded newsprint sheet (masthead, dateline,
## columns, a cut-out photo of Gearhead's best piece dressed for its tier,
## a coffee ring) listing what reset overnight. Any key, click or Esc puts
## it down, and it won't come back until tomorrow.
## What it says (and the once-a-day rule) is MorningFeed
## (scripts/progression/morning_feed.gd).

const PAPER := Vector2(1.9, 1.25)        # sheet width x height (metres)
## Kept a little under white: unlit, so it must stay below the glow threshold.
const PAPER_COLOR := Color(0.74, 0.71, 0.63)
const INK := Color(0.02, 0.018, 0.015)
const INK_SOFT := Color(0.1, 0.09, 0.075)
const INK_BOLD := 3                      # Label3D outline (font px) that thickens the ink
const PIXEL := 0.0011                    # Label3D pixel size on the sheet
const MARGIN := 0.08
const COLS := 3
const GUTTER := 0.05
const COL_TOP := 0.34                    # first column line, from the sheet centre
const COL_BOTTOM := -0.56
## The sheet is built full size (PAPER) and shown at SHEET_SCALE, held just
## in front of the pilot's head, so it never pokes into nearby props.
const SHEET_SCALE := 0.32
const READ_DIST := 1.3 * SHEET_SCALE     # focus camera to sheet
const HOLD_DIST := 0.22                  # sheet in front of the pilot
const HOLD_HEIGHT := 1.55
const PHOTO_H := 0.2

const MAIN_SCRIPT := "res://scripts/main.gd"
const PartModelsLib := preload("res://scripts/hub/vendors/part_models.gd")

## Seconds after the hub loads before the paper comes up (tests set 0).
static var show_delay: float = 1.2
## The paper only comes up in the real game (hub under Main), so the many
## tests and shot scripts that build a hub on their own never get a sheet
## over their camera. Tests of this module set it false.
static var only_in_main: bool = true

var hub: Hub
var paper: Node3D
var showing: bool = false
var shown_today: bool = false     # this visit put the paper up (tests)
var section_ids: Array[String] = []
var cut_titles: Array[String] = []   # sections with no room left on the sheet
var due_at_load: bool = false     # decided once, when you walk in
var _wait: float = 0.0


func setup(p_hub: Hub) -> void:
	hub = p_hub
	name = "MorningFeed"
	var parent := hub.get_parent()
	var in_game := parent != null and parent.get_script() != null and (parent.get_script() as Script).resource_path == MAIN_SCRIPT
	due_at_load = (in_game or not only_in_main) and MorningFeed.due()
	shown_today = not due_at_load   # nothing to print: never poll


func _process(delta: float) -> void:
	if showing or shown_today or hub == null or hub.pilot == null:
		return
	_wait += delta
	if _wait < show_delay:
		return
	if hub.is_panel_open() or hub.is_focused():
		return   # pilot creator, a rank-up card's toast, a counter: wait for it
	show_paper()


## Puts today's edition in front of the pilot and pans the camera onto it.
## `reread`: the pilot asked for it at the Wire board (wire_board.gd), so it
## comes up whatever the day's flag says and says so in the greeting.
func show_paper(reread: bool = false) -> void:
	if showing:
		return
	if MorningFeed.unread():
		MorningFeed.mark_seen()   # once a day, even if you quit while reading
	shown_today = true
	showing = true
	var cam_basis := hub.pilot.camera.global_transform.basis
	var f := -cam_basis.z
	f.y = 0.0
	f = f.normalized() if f.length() > 0.01 else Vector3(0, 0, -1)
	var centre := hub.pilot.global_position + f * HOLD_DIST + Vector3(0, HOLD_HEIGHT, 0)
	paper = build_paper(MorningFeed.sections(_ring_state()), MorningFeed.today())
	add_child(paper)
	# The sheet's +Z (its printed face) looks back at the pilot.
	paper.global_transform = Transform3D(Basis.looking_at(f, Vector3.UP).scaled(Vector3.ONE * SHEET_SCALE), centre)
	var eye := centre - f * READ_DIST
	hub.announce("Today's Wire, again." if reread else "Morning, pilot. The Wire's in.", 2.2, HubUI.ACCENT, 28)
	hub.focus_view(self, Hub.view(eye, centre), "Any key or click: put the paper down", _on_closed, 0.9)


## The Wire board (wire_board.gd) asks for today's edition again. False if
## it can't come up right now (a panel or close-up is open, it's already up).
func reread() -> bool:
	if showing or hub == null or hub.pilot == null:
		return false
	if hub.is_panel_open() or hub.is_focused():
		return false
	show_paper(true)
	return true


func _ring_state() -> Dictionary:
	var arena := hub.module("arena")
	if arena and arena.has_method("state"):
		return arena.call("state")
	return {}


func _unhandled_input(event: InputEvent) -> void:
	if not showing or hub == null or hub.focus_owner != self:
		return
	var press := false
	if event is InputEventKey:
		press = event.pressed and not event.echo
	elif event is InputEventMouseButton or event is InputEventJoypadButton:
		press = event.pressed
	if press:
		get_viewport().set_input_as_handled()
		hub.end_focus()


## Leaving the close-up (any key, click, Esc): the sheet folds away.
func _on_closed() -> void:
	showing = false
	if paper == null or not is_instance_valid(paper):
		return
	var p := paper
	paper = null
	var tw := create_tween().set_parallel(true)
	tw.tween_property(p, "position", p.position + Vector3(0, -0.9, 0), 0.45).set_ease(Tween.EASE_IN)
	tw.tween_property(p, "scale", Vector3(1, 0.2, 1), 0.45)
	tw.chain().tween_callback(p.queue_free)


# =============================================================== the sheet
## Builds the newsprint sheet (origin = sheet centre, printed face +Z).
func build_paper(sections: Array, day: String) -> Node3D:
	var root := Node3D.new()
	root.name = "ScraplineWire"
	section_ids.clear()
	var card := _flat(PAPER_COLOR)
	# Sheet, a slightly yellowed back page peeking out, the centre fold.
	_box(root, Vector3(PAPER.x, PAPER.y, 0.004), Vector3.ZERO, card)
	var back := _flat(PAPER_COLOR.darkened(0.12))
	_box(root, Vector3(PAPER.x - 0.03, PAPER.y - 0.02, 0.003), Vector3(0.025, -0.018, -0.006), back).rotation.z = -0.012
	_box(root, Vector3(0.006, PAPER.y, 0.001), Vector3(0, 0, 0.0025), _flat(PAPER_COLOR.darkened(0.18)))
	_box(root, Vector3(PAPER.x, 0.005, 0.001), Vector3(0, -0.06, 0.0025), _flat(PAPER_COLOR.darkened(0.1)))
	_coffee_ring(root, Vector3(PAPER.x * 0.5 - 0.17, -PAPER.y * 0.5 + 0.12, 0.003))
	# Masthead, rules and dateline.
	var top := PAPER.y * 0.5
	_text(root, "THE SCRAPLINE WIRE", Vector3(0, top - 0.06, 0.004), 104, PAPER.x - 2 * MARGIN, HORIZONTAL_ALIGNMENT_CENTER, INK, "Masthead")
	_rule(root, top - 0.2, 0.008)
	_text(root, "MORNING EDITION   ·   %s   ·   WHAT RESET OVERNIGHT" % _date_line(day), Vector3(0, top - 0.212, 0.004), 30,
		PAPER.x - 2 * MARGIN, HORIZONTAL_ALIGNMENT_CENTER, INK_SOFT, "Dateline")
	_rule(root, top - 0.262, 0.004)
	# Columns: sections flow top to bottom, then into the next column.
	# A section that won't fit what's left of the last column is cut to fit
	# ("+N more"); one that can't fit even cut is left out and named in the
	# footer, so nothing ever runs off the sheet.
	var col_w := (PAPER.x - 2 * MARGIN - GUTTER * (COLS - 1)) / COLS
	var col := 0
	var y := COL_TOP
	var left_out: Array[String] = []
	for s in sections:
		var sec: Dictionary = s
		if not left_out.is_empty():
			left_out.append(String(sec.get("title", "")))
			continue
		if y - _section_height(sec, col_w) < COL_BOTTOM and y < COL_TOP and col < COLS - 1:
			col += 1
			y = COL_TOP
		sec = _fit_section(sec, col_w, y - COL_BOTTOM)
		if sec.is_empty():
			left_out.append(String((s as Dictionary).get("title", "")))
			continue
		var x := -PAPER.x * 0.5 + MARGIN + col_w * 0.5 + col * (col_w + GUTTER)   # column centre
		y = _section(root, sec, x, y, col_w)
		section_ids.append(String(sec.get("id", "")))
	cut_titles = left_out
	for c in range(1, COLS):   # column rules
		var cx := -PAPER.x * 0.5 + MARGIN + c * (col_w + GUTTER) - GUTTER * 0.5
		_box(root, Vector3(0.003, COL_TOP - COL_BOTTOM, 0.001), Vector3(cx, (COL_TOP + COL_BOTTOM) * 0.5, 0.003), _flat(INK_SOFT))
	_rule(root, COL_BOTTOM - 0.02, 0.003)
	var foot := "Printed at dawn by the Plaza PA office. One edition a day, and this is it."
	if not left_out.is_empty():
		foot = "No room for %s today: see the boards. %s" % [", ".join(left_out), foot]
	_text(root, foot, Vector3(0, COL_BOTTOM - 0.03, 0.004), 22,
		PAPER.x - 2 * MARGIN, HORIZONTAL_ALIGNMENT_CENTER, INK_SOFT, "Footer")
	return root


## `sec` cut down to fit `room` metres of column: trailing lines give way
## to a "+N more" line, then the photo goes; {} if even the head won't fit.
func _fit_section(sec: Dictionary, w: float, room: float) -> Dictionary:
	if _section_height(sec, w) <= room:
		return sec
	var all: Array = sec.get("lines", [])
	var cut := sec.duplicate()
	for drop_photo in [false, true]:
		if drop_photo:
			cut.erase("part")
		for keep in range(all.size() - 1, -1, -1):
			var lines: Array[String] = []
			for i in keep:
				lines.append(String(all[i]))
			lines.append("+%d more" % (all.size() - keep))
			cut["lines"] = lines
			if _section_height(cut, w) <= room:
				return cut
	return {}


func _section_height(sec: Dictionary, w: float) -> float:
	var h := 0.075
	var probe := _make_label("\n".join(sec.get("lines", [])), 26, w, HORIZONTAL_ALIGNMENT_LEFT, INK)
	h += SignKit.text_size(probe).y + 0.045
	probe.free()
	if sec.has("part"):
		h += PHOTO_H + 0.02
	return h


## Prints one section from `y` down; returns the y below it.
func _section(root: Node3D, sec: Dictionary, x: float, y: float, w: float) -> float:
	var left := x - w * 0.5   # left-aligned ink is anchored at its left edge
	_text(root, String(sec.get("title", "")), Vector3(left, y, 0.004), 44, w, HORIZONTAL_ALIGNMENT_LEFT, INK, "Head_" + String(sec.get("id", "")))
	y -= 0.062
	_box(root, Vector3(w, 0.003, 0.001), Vector3(x, y, 0.003), _flat(INK))
	y -= 0.012
	if sec.has("part"):
		_photo(root, String(sec["part"]), int(sec.get("tier", 0)), Vector3(x, y - PHOTO_H * 0.5, 0.003), w)
		y -= PHOTO_H + 0.02
	var body := _text(root, "\n".join(sec.get("lines", [])), Vector3(left, y, 0.004), 26, w, HORIZONTAL_ALIGNMENT_LEFT, INK, "Body_" + String(sec.get("id", "")))
	return y - SignKit.text_size(body).y - 0.045


## Gearhead's photo: a halftone-grey plate with the actual part standing on
## it as a cut-out, framed in its tier colour (higher tiers get TierStyle's
## seams, plates and gems, so a Legendary looks the part on paper too).
func _photo(root: Node3D, id: String, tier: int, pos: Vector3, w: float) -> void:
	var frame_col := TierStyle.seam_color(tier) if tier >= 3 else INK_SOFT
	_box(root, Vector3(w, PHOTO_H, 0.002), pos, _flat(Color(0.52, 0.5, 0.46)))
	for e in [[Vector3(w, 0.008, 0.003), Vector3(0, PHOTO_H * 0.5, 0)], [Vector3(w, 0.008, 0.003), Vector3(0, -PHOTO_H * 0.5, 0)],
			[Vector3(0.008, PHOTO_H, 0.003), Vector3(-w * 0.5, 0, 0)], [Vector3(0.008, PHOTO_H, 0.003), Vector3(w * 0.5, 0, 0)]]:
		_box(root, e[0], pos + e[1], _flat(frame_col))
	for i in 7:   # halftone dot rows
		_box(root, Vector3(w - 0.03, 0.004, 0.0005), pos + Vector3(0, -PHOTO_H * 0.5 + 0.02 + i * 0.026, 0.0012), _flat(Color(0.44, 0.42, 0.39)))
	var holder := Node3D.new()
	holder.name = "Photo"
	holder.position = pos + Vector3(-w * 0.16, -PHOTO_H * 0.36, 0.03)
	holder.rotation = Vector3(0.3, -0.7, 0)
	root.add_child(holder)
	var model := PartModelsLib.build(holder, id, PHOTO_H * 0.8)
	if tier >= 2:
		TierStyle.apply(model, tier, id, true, false)
	holder.set_meta("part_id", id)
	_text(root, PartDB.tier_name(id).to_upper(), pos + Vector3(w * 0.27, PHOTO_H * 0.3, 0.002), 30, w * 0.4,
		HORIZONTAL_ALIGNMENT_CENTER, frame_col.darkened(0.35) if tier >= 3 else INK, "PhotoTag")



func _coffee_ring(root: Node3D, pos: Vector3) -> void:
	var t := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.07
	tm.outer_radius = 0.082
	tm.rings = 24
	t.mesh = tm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.45, 0.3, 0.16, 0.35)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	t.material_override = m
	t.rotation.x = PI / 2
	t.scale = Vector3(1, 0.05, 1)
	t.position = pos
	t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(t)


func _rule(root: Node3D, y: float, thick: float) -> void:
	_box(root, Vector3(PAPER.x - 2 * MARGIN, thick, 0.001), Vector3(0, y, 0.003), _flat(INK))


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 1.0
	# Printed sheet: unlit, so it reads the same under any hub light. A lit
	# sheet held 0.4 m from the pilot's head blew out to white and the glow
	# swallowed the ink.
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _make_label(text: String, size: int, w: float, align: HorizontalAlignment, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = PIXEL
	l.modulate = col
	# The sheet is shown small, so thin strokes fade to grey: thicken the ink
	# a touch with a same-colour outline and sample sharply.
	l.outline_size = INK_BOLD
	l.outline_modulate = col
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	l.double_sided = false
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.width = w / PIXEL
	return l


## Ink on the sheet: top-anchored, wrapped to `w` metres, shrunk to fit.
func _text(root: Node3D, text: String, pos: Vector3, size: int, w: float, align: HorizontalAlignment, col: Color, nm: String) -> Label3D:
	var l := _make_label(text, size, w, align, col)
	if align == HORIZONTAL_ALIGNMENT_CENTER:   # one-liners: shrink rather than wrap
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.font_size = SignKit.fit_size(text, w, 1.0, size, PIXEL)
	l.name = nm
	l.position = pos
	root.add_child(l)
	return l


## "2026-12-14" -> "MONDAY, DECEMBER 14".
static func _date_line(day: String) -> String:
	var t := Time.get_datetime_dict_from_datetime_string(day + "T00:00:00", true)
	if int(t.get("month", 0)) < 1:
		return day
	var months := ["JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE", "JULY", "AUGUST", "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER"]
	var days := ["SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY"]
	return "%s, %s %d" % [days[int(t["weekday"]) % 7], months[int(t["month"]) - 1], int(t["day"])]
