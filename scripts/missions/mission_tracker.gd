class_name MissionTracker
extends PanelContainer
## In-raid mission tracker (HUD, left edge under the part list). Compact: one
## line per tracked mission on this map (title, current objective, metres).
## Expanded (J, or while the tactical map is open, so it also works on a
## pad): the whole step checklist of each mission, and missions tracked on
## other maps. MissionRun puts it on its own CanvasLayer (3, above the
## tactical map): it shows only while the Hud is visible and no HUD screen
## (inventory, loot) is open; with the tactical map open it moves to the
## map panel's bottom-right, under the legend. hud.gd is not touched.

const COL := MissionSite.COL
const DIM := Color(0.6, 0.68, 0.7)
const DONE_COL := Color(0.45, 0.8, 0.5)
const WIDTH := 330.0
const FONT := preload("res://art/barlow/BarlowCondensed-SemiBold.ttf")

var run: MissionRun
var hud: CanvasLayer
var expanded: bool = false
var _box: VBoxContainer
var _t: float = 0.0
var _last_key: String = ""
var _shape: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("08131bc8")
	sb.border_color = Color(COL, 0.7)
	sb.border_width_left = 3
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	add_theme_stylebox_override("panel", sb)
	custom_minimum_size = Vector2(WIDTH, 0)
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2(16, 300)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 1)
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_box)
	refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(MissionRun.TOGGLE_ACTION) and not event.is_echo():
		toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	expanded = not expanded
	refresh(true)


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.25
	refresh()
	_place()


## Shown with the HUD only; beside the tactical map when that is open,
## otherwise just under the HUD's part damage panel.
func _place() -> void:
	var layer := get_parent() as CanvasLayer
	var hud_on := hud == null or (is_instance_valid(hud) and hud.visible and not (hud.has_method("modal_open") and bool(hud.call("modal_open"))))
	if layer:
		layer.visible = hud_on
	if _map_open():
		var vs := get_viewport_rect().size
		position = Vector2(vs.x * 0.9 - size.x - 20.0, vs.y * 0.9 - size.y - 20.0)
	else:
		_follow_part_list()


func _map_open() -> bool:
	var mm: Variant = run.world.get("minimap") if run and run.world else null
	return mm is Minimap and is_instance_valid(mm) and (mm as Minimap).full_open


## Sits just under the HUD's part damage panel (its height changes with the
## build), read from the Hud without changing hud.gd.
func _follow_part_list() -> void:
	var box: Variant = hud.get("part_list_box") if hud and is_instance_valid(hud) else null
	if box is Control and is_instance_valid(box):
		var pnl := (box as Control).get_parent()
		while pnl != null and not (pnl is PanelContainer):
			pnl = pnl.get_parent()
		if pnl is Control:
			var c := pnl as Control
			position = Vector2(c.position.x, c.position.y + c.size.y + 10.0)


## Expanded view is on when toggled (J) or while the tactical map is open.
func is_expanded() -> bool:
	return expanded or _map_open()


## The text lines shown now: [[text, color, size]].
func lines() -> Array:
	var out: Array = []
	var big := is_expanded()
	var here: Array = run.entries if run else []
	var map_id := run.map_id if run else ""
	if here.is_empty() and Missions.tracked().is_empty():
		return out
	out.append(["MISSIONS%s" % ("  ·  J: less" if big else "  ·  J: details"), COL, 13])
	for e in here:
		var id := String(e["id"])
		if Missions.is_done(id):
			continue
		var m := Missions.mission(id)
		var d := run.distance(e)
		out.append(["◆ " + String(m.get("title", id)).to_upper(), Color(0.95, 0.97, 0.9), 15])
		if big:
			var st := Missions.steps(id)
			var cur := Missions.step_index(id)
			for i in st.size():
				if i < cur:
					out.append(["   ✓ " + Missions.step_text(st[i]), DONE_COL, 13])
				elif i == cur:
					out.append(["   ▸ " + run.step_text(e) + ("" if d < 0 else "  · %dm" % d), COL, 14])
				else:
					out.append(["   ○ " + Missions.step_text(st[i]), DIM, 13])
		else:
			out.append(["   " + run.step_text(e) + ("" if d < 0 else "  · %dm" % d), COL, 14])
	# Missions done this run stay listed until the run ends.
	if run:
		for l in run.report:
			if big:
				out.append(["   done: " + l, DONE_COL, 12])
	var other := Missions.tracked().filter(func(id: Variant) -> bool: return Missions.map_of(String(id)) != map_id)
	if not other.is_empty():
		if big:
			for id in other:
				out.append(["○ %s (on %s)" % [Missions.mission(String(id)).get("title", id), Missions.map_name(Missions.map_of(String(id)))], DIM, 12])
		elif here.is_empty():
			out.append(["%d tracked on other maps" % other.size(), DIM, 12])
	return out


func refresh(force: bool = false) -> void:
	if _box == null:
		return
	var ls := lines()
	var key := str(ls)
	if key == _last_key and not force:
		return
	_last_key = key
	visible = not ls.is_empty()
	var shape := str(ls.map(func(l: Array) -> int: return int(l[2])))
	if shape == _shape:
		for i in ls.size():   # same rows: update in place (distances tick 4x a second)
			var row := _box.get_child(i) as Label
			row.text = String(ls[i][0])
			row.add_theme_color_override("font_color", ls[i][1])
		return
	_shape = shape
	for c in _box.get_children():
		c.free()
	for l in ls:
		var lab := Label.new()
		lab.text = String(l[0])
		lab.add_theme_font_override("font", FONT)
		lab.add_theme_font_size_override("font_size", int(l[2]) + 2)
		lab.add_theme_color_override("font_color", l[1])
		lab.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		lab.add_theme_constant_override("outline_size", 3)
		lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lab.custom_minimum_size = Vector2(WIDTH - 20, 0)
		lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
		A11y.scale_text(lab)
		_box.add_child(lab)
	reset_size()
