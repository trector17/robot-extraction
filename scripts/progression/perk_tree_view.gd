class_name PerkTreeView
extends Control
## The Neural Link perk tree: three branch columns, perk nodes on a small
## grid (pos [col 0-2, row 0-3] in data/progression.json) and connecting
## lines from each prerequisite. Lines and nodes light up as perks unlock.
## Emits perk_selected on click and perk_activated on double-click.

signal perk_selected(id: String)
signal perk_activated(id: String)

const PilotStyle := preload("res://scripts/progression/pilot_style.gd")
const NODE_SIZE := Vector2(156, 64)
const HEADER_H := 54.0
const COLS := 3
const ROWS := 4

var selected: String = ""
var nodes: Dictionary = {}        # perk id -> PerkNode
var _branch_labels: Dictionary = {}


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_PASS
	for b in Progression.branches():
		var head := VBoxContainer.new()
		head.add_theme_constant_override("separation", 0)
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var t := PilotStyle.label(String(b["name"]).to_upper(), 15, _branch_color(String(b["id"])))
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.add_child(t)
		var pts := PilotStyle.label("", 12, PilotStyle.TEXT_FAINT)
		pts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.add_child(pts)
		add_child(head)
		_branch_labels[String(b["id"])] = {"root": head, "points": pts}
	for d in Progression.perk_defs():
		var n := PerkNode.new()
		n.perk_id = String(d["id"])
		n.branch_color = _branch_color(String(d["branch"]))
		n.custom_minimum_size = Vector2(60, NODE_SIZE.y)
		n.size = NODE_SIZE
		n.pressed.connect(_on_node_pressed.bind(n.perk_id))
		n.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.double_click and ev.button_index == MOUSE_BUTTON_LEFT:
				perk_activated.emit(n.perk_id))
		add_child(n)
		nodes[n.perk_id] = n
	resized.connect(_layout)
	refresh()
	_layout.call_deferred()


static func _branch_color(branch: String) -> Color:
	for b in Progression.branches():
		if String(b["id"]) == branch:
			var c: Array = b.get("color", [1, 0.62, 0.18])
			return Color(float(c[0]), float(c[1]), float(c[2]))
	return PilotStyle.ACCENT


func _branch_index(branch: String) -> int:
	var i := 0
	for b in Progression.branches():
		if String(b["id"]) == branch:
			return i
		i += 1
	return 0


## Top-left position of a node inside this control.
func node_rect(id: String) -> Rect2:
	var d := Progression.perk_def(id)
	var nb := maxi(1, Progression.branches().size())
	var bw := size.x / nb
	var bi := _branch_index(String(d.get("branch", "")))
	var pos: Array = d.get("pos", [1, 0])
	# Edge columns sit flush with the branch padding so nodes never cross
	# into the neighbouring branch; column 1 is centred between them.
	var pad := 12.0
	var w := clampf((bw - pad * 2.0 - 14.0) * 0.5, 60.0, NODE_SIZE.x)
	var row_h := (size.y - HEADER_H - 8.0) / ROWS
	var cx := bi * bw + pad + w * 0.5 + (bw - pad * 2.0 - w) * float(pos[0]) / float(COLS - 1)
	var cy := HEADER_H + row_h * (float(pos[1]) + 0.5)
	return Rect2(Vector2(cx - w * 0.5, cy - NODE_SIZE.y * 0.5), Vector2(w, NODE_SIZE.y))


func _layout() -> void:
	var nb := maxi(1, Progression.branches().size())
	var bw := size.x / nb
	var i := 0
	for b in Progression.branches():
		var head: Control = _branch_labels[String(b["id"])]["root"]
		head.position = Vector2(i * bw, 6)
		head.size = Vector2(bw, HEADER_H - 10)
		i += 1
	for id in nodes:
		var r := node_rect(String(id))
		var n: Control = nodes[id]
		n.position = r.position
		n.size = r.size
	queue_redraw()


func refresh() -> void:
	for id in nodes:
		(nodes[id] as PerkNode).selected = String(id) == selected
		(nodes[id] as PerkNode).refresh()
	for b in Progression.branches():
		var bid := String(b["id"])
		var total := 0
		for d in Progression.perk_defs():
			if String(d["branch"]) == bid:
				total += int(d.get("ranks", 1))
		(_branch_labels[bid]["points"] as Label).text = "%d / %d ranks" % [Progression.branch_points(bid), total]
	queue_redraw()


func select(id: String) -> void:
	selected = id
	refresh()


func _on_node_pressed(id: String) -> void:
	select(id)
	perk_selected.emit(id)


func _draw() -> void:
	var nb := maxi(1, Progression.branches().size())
	var bw := size.x / nb
	# Branch column backgrounds and dividers.
	for i in nb:
		var col := _branch_color(String(Progression.branches()[i]["id"]))
		draw_rect(Rect2(i * bw + 4, 4, bw - 8, size.y - 8), Color(col.r, col.g, col.b, 0.035))
		draw_rect(Rect2(i * bw + 4, HEADER_H - 6, bw - 8, 2), Color(col.r, col.g, col.b, 0.45))
		if i > 0:
			draw_line(Vector2(i * bw, 10), Vector2(i * bw, size.y - 10), PilotStyle.BORDER, 1.0)
	var links: Array = []
	# Prerequisite links: an elbow from the bottom of the parent to the top of the child.
	for d in Progression.perk_defs():
		var id := String(d["id"])
		var parents: Array = []
		for rid in (d.get("requires", {}) as Dictionary):
			parents.append(String(rid))
		for rid in d.get("requires_any", []):
			parents.append(String(rid))
		var child := node_rect(id)
		for pid in parents:
			if not nodes.has(pid):
				continue
			var par := node_rect(pid)
			var a := Vector2(par.get_center().x, par.end.y)
			var b := Vector2(child.get_center().x, child.position.y)
			var lit := Progression.rank(pid) > 0
			var col := _branch_color(String(d["branch"]))
			var c := col if lit else PilotStyle.BORDER
			var w := 3.0 if lit else 2.0
			var mid := (a.y + b.y) * 0.5
			var pts := PackedVector2Array([a, Vector2(a.x, mid), Vector2(b.x, mid), b])
			links.append({"pts": pts, "lit": lit, "col": col, "c": c, "w": w, "b": b})
	# Dim links first so a lit path is never painted over where they share a stub.
	for pass_lit in [false, true]:
		for l in links:
			if bool(l["lit"]) != pass_lit:
				continue
			var col: Color = l["col"]
			if pass_lit:
				draw_polyline(l["pts"], Color(col.r, col.g, col.b, 0.18), 9.0)
			draw_polyline(l["pts"], l["c"], float(l["w"]))
			draw_circle(l["b"], 3.5 if pass_lit else 2.5, l["c"])


## One perk node: name, rank, rank pips. Colour shows its state.
class PerkNode extends Button:
	const PS := preload("res://scripts/progression/pilot_style.gd")
	var perk_id: String = ""
	var branch_color: Color = Color(1, 0.62, 0.18)
	var selected: bool = false
	var state: String = "locked"   # locked | available | owned | maxed

	func _init() -> void:
		focus_mode = Control.FOCUS_NONE
		clip_text = true
		add_theme_font_size_override("font_size", 14)
		alignment = HORIZONTAL_ALIGNMENT_CENTER
		vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP

	func refresh() -> void:
		var d := Progression.perk_def(perk_id)
		var r := Progression.rank(perk_id)
		var mx := int(d.get("ranks", 1))
		if r >= mx:
			state = "maxed"
		elif r > 0:
			state = "owned"
		elif Progression.is_unlocked(perk_id):
			state = "available"
		else:
			state = "locked"
		text = String(d.get("name", perk_id))
		tooltip_text = "%s\n%s\n%s" % [d.get("name", ""), Progression.perk_effect_text(perk_id, maxi(r, 1)), Progression.missing_requirements(perk_id)]
		var bg := PS.PANEL_LIGHT
		var border := PS.BORDER
		var bw := 1
		var fc := PS.TEXT_FAINT
		match state:
			"maxed":
				bg = branch_color.darkened(0.62)
				border = branch_color
				bw = 2
				fc = Color.WHITE
			"owned":
				bg = branch_color.darkened(0.78)
				border = branch_color.darkened(0.15)
				bw = 2
				fc = PS.TEXT
			"available":
				bg = Color(0.11, 0.12, 0.145)
				border = branch_color.darkened(0.45)
				fc = PS.TEXT
			_:
				bg = Color(0.07, 0.075, 0.09)
				border = Color(0.16, 0.17, 0.2)
		if selected:
			border = Color(1, 1, 1)
			bw = 2
		var sb := PS.box(bg, border, bw, 6, 6)
		sb.content_margin_bottom = 20
		add_theme_stylebox_override("normal", sb)
		var hv := sb.duplicate() as StyleBoxFlat
		hv.bg_color = bg.lightened(0.08)
		if not selected:
			hv.border_color = border.lightened(0.25)
		add_theme_stylebox_override("hover", hv)
		add_theme_stylebox_override("pressed", hv)
		add_theme_stylebox_override("hover_pressed", hv)
		add_theme_color_override("font_color", fc)
		add_theme_color_override("font_hover_color", Color.WHITE)
		add_theme_color_override("font_pressed_color", Color.WHITE)
		queue_redraw()

	func _draw() -> void:
		var d := Progression.perk_def(perk_id)
		var mx := int(d.get("ranks", 1))
		var r := Progression.rank(perk_id)
		var pip := Vector2(16, 5)
		var gap := 5.0
		var total_w := mx * pip.x + (mx - 1) * gap
		var x0 := (size.x - total_w) * 0.5
		var y := size.y - 15.0
		for i in mx:
			var rect := Rect2(Vector2(x0 + i * (pip.x + gap), y), pip)
			if i < r:
				draw_rect(rect, branch_color)
			else:
				draw_rect(rect, Color(0.2, 0.21, 0.25) if state != "locked" else Color(0.13, 0.14, 0.16))
		if state == "locked":
			# Small padlock mark in the corner.
			var c := Vector2(size.x - 14, 12)
			draw_rect(Rect2(c + Vector2(-5, -1), Vector2(10, 8)), PS.TEXT_FAINT)
			draw_arc(c + Vector2(0, -1), 3.5, PI, TAU, 8, PS.TEXT_FAINT, 1.5)
		elif state == "available" and Progression.points_available() > 0:
			draw_circle(Vector2(size.x - 12, 12), 4.0, branch_color)
