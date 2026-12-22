extends Node3D
## Guided first run in the hub (C22, playtest M-12 / N1). All in the world,
## no popups:
##   - the FIRST SHIFT duty board, hung on the pilaster above the link pods
##     (straight ahead of the Pilot Bay spawn): the six-step checklist with
##     ticks, the step to do now, and once the chain is done a permanent
##     NEXT UNLOCK line. E on the floor plate below it pans the camera up.
##   - a holo-marker (floor projector, spinning ring, chevron, light column,
##     tag) over the place to go: a free link pod, the crate counter,
##     Gearhead's Salvage or the HOME PIPE kiosk; plus a small one at the
##     roller door while the target is outside the bay.
##   - the bay PA: right after you register it tells you to sit in a link
##     pod (with a big call), and it reads out each new step.
## The chain itself (and its save) is FirstRun (scripts/progression/first_run.gd).

const BOARD_POS := Vector3(32.06, 0, 37.68)   # on the south-wall pilaster between pods 3 and 4
const BOARD_Y := 5.76
const BOARD_W := 4.4
const BOARD_H := 1.9
const READ_POS := Vector3(32.06, 0, 32.1)
const GEARHEAD_POS := Vector3(24.3 + 54.0, 0, -19.6)   # pavement in front of Gearhead's (vendors.gd SHOPS + Hub.MODULE_SHIFT)
const DOOR_MARK_POS := Vector3(21.4, 0, 20.5)   # just inside the Pilot Bay roller door
const MARK_H := 3.3                             # marker height over a pod / counter
const COLOR_DONE := Color(0.45, 1.0, 0.5)
const COLOR_NOW := Color(1.0, 0.8, 0.3)
const COLOR_TODO := Color(0.55, 0.6, 0.68)
const INTRO_DELAY := 1.2
const RECALL_DELAY := 3.0

var hub: Hub
var board: Node3D
var title_label: Label3D
var count_label: Label3D
var rows: Array[Label3D] = []
var detail_label: Label3D
var unlock_label: Label3D
var read_it: HubInteractable
var marker: Node3D
var door_marker: Node3D
var marker_tag: Label3D
var door_tag: Label3D
var marker_target: String = ""
var last_step: String = "?"
var pa_said: Array[String] = []        # PA lines this visit (tests)
var _ring: Node3D
var _door_ring: Node3D
var _t: float = 0.0
var _refresh_t: float = 0.0
var _goal_t: float = 0.0
var _say_t: float = -1.0
var _say_step: String = ""
var goal_panel: PanelContainer   # always-on "what now" strip at the top of the hub screen
var goal_route: Label
var goal_text: Label
var _mat_beam: StandardMaterial3D


func setup(p_hub: Hub) -> void:
	hub = p_hub
	name = "FirstRun"
	FirstRun.sync()
	_build_board()
	marker = _build_marker(1.0)
	marker_tag = marker.get_node("Tag")
	_ring = marker.get_node("Ring")
	door_marker = _build_marker(0.6)
	door_tag = door_marker.get_node("Tag")
	_door_ring = door_marker.get_node("Ring")
	door_marker.position = DOOR_MARK_POS
	_build_goal()
	HubState.profile_changed.connect(_on_profile_changed)
	last_step = FirstRun.current()
	refresh()
	if bool(HubState.profile.get("created", false)) and last_step != "":
		_queue_say(last_step, RECALL_DELAY)


# ------------------------------------------------------- goal strip
## A small strip at the top centre of the screen that says what to do next, in
## plain words, for as long as the FIRST SHIFT step is open (the board on the
## wall is too small to read from the spawn). For the first step it shows the
## route: 1 MECH BAY > 2 BUILD > 3 DEPLOY.
func _build_goal() -> void:
	goal_panel = PanelContainer.new()
	goal_panel.name = "GoalStrip"
	goal_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.06, 0.09, 0.82)
	sb.border_color = HubUI.CYAN.darkened(0.2)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	goal_panel.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	goal_panel.add_child(v)
	goal_route = Label.new()
	goal_route.add_theme_font_size_override("font_size", 18)
	goal_route.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(goal_route)
	goal_text = Label.new()
	goal_text.add_theme_font_size_override("font_size", 20)
	goal_text.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	goal_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	goal_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	goal_text.custom_minimum_size = Vector2(540, 0)   # clear of the PA toasts at the left and the wallet at the right
	v.add_child(goal_text)
	goal_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	goal_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	goal_panel.offset_top = 12.0
	goal_panel.visible = false
	if hub.ui_layer:
		hub.ui_layer.add_child(goal_panel)
	else:
		add_child(goal_panel)


func _refresh_goal() -> void:
	if goal_panel == null:
		return
	var cur := FirstRun.current()
	var show := cur != "" and bool(HubState.profile.get("created", false)) and not hub.is_panel_open() and not hub.is_focused()
	goal_panel.visible = show
	if not show:
		return
	goal_text.text = FirstRun.goal_text(cur)
	goal_route.visible = cur == "link"
	if cur == "link":
		goal_route.text = "NEXT  ▸  1  " + FirstRun.ROUTE[0] + "   ›   2  " + FirstRun.ROUTE[1] + "   ›   3  " + FirstRun.ROUTE[2]
		goal_route.add_theme_color_override("font_color", COLOR_NOW)


# ---------------------------------------------------------------- board
func _build_board() -> void:
	board = Node3D.new()
	board.name = "FirstShiftBoard"
	board.position = BOARD_POS
	add_child(board)
	var y := BOARD_Y
	var dark := BayKit.steel(Color(0.12, 0.13, 0.15), 0.4)
	var trim := BayKit.steel(Color(0.5, 0.52, 0.56), 0.3)
	# Bracket arms back to the pilaster, frame, glass screen, top hood.
	for sx in [-1.5, 1.5]:
		BayKit.bx(board, Vector3(0.08, 0.08, 0.3), Vector3(sx, y + 0.6, 0.1), trim)
		BayKit.bx(board, Vector3(0.08, 0.08, 0.3), Vector3(sx, y - 0.6, 0.1), trim)
	BayKit.bb(board, Vector3(BOARD_W, BOARD_H, 0.12), Vector3(0, y, 0), dark, Vector3.ZERO, 0.03)
	BayKit.bx(board, Vector3(BOARD_W - 0.16, BOARD_H - 0.14, 0.01), Vector3(0, y, -0.065), BayKit.glow(Color(0.02, 0.04, 0.07), 1.0))
	BayKit.bb(board, Vector3(BOARD_W + 0.12, 0.08, 0.26), Vector3(0, y + BOARD_H / 2 + 0.03, -0.06), BayKit.painted(Color(0.9, 0.62, 0.12)), Vector3.ZERO, 0.02)
	BayKit.bx(board, Vector3(BOARD_W, 0.03, 0.03), Vector3(0, y - BOARD_H / 2 - 0.02, -0.07), BayKit.glow(HubUI.CYAN, 2.2))
	var pts: Array = []
	for x in [-BOARD_W / 2 + 0.06, BOARD_W / 2 - 0.06]:
		for yy in [y - BOARD_H / 2 + 0.06, y + BOARD_H / 2 - 0.06]:
			pts.append(Vector3(x, yy, -0.062))
	BayKit.rivets(board, pts, 0.02, BayKit.chrome(), Vector3.FORWARD)
	# Clipboard icon (top-left, viewer's left is local +X: the front is -Z).
	var icon := Node3D.new()
	icon.position = Vector3(BOARD_W / 2 - 0.24, y + 0.72, -0.07)
	board.add_child(icon)
	BayKit.bx(icon, Vector3(0.2, 0.26, 0.01), Vector3.ZERO, BayKit.painted(Color(0.62, 0.45, 0.26), 0.7))
	BayKit.bx(icon, Vector3(0.1, 0.04, 0.012), Vector3(0, 0.13, -0.004), BayKit.chrome())
	for i in 3:
		BayKit.bx(icon, Vector3(0.13, 0.015, 0.012), Vector3(0, 0.05 - i * 0.06, -0.004), BayKit.glow(HubUI.CYAN, 1.6))
	var left := BOARD_W / 2 - 0.46
	title_label = BayKit.label(board, Vector3(left, y + 0.72, -0.075), "", COLOR_NOW, 40, 0.004, PI, 6)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	count_label = BayKit.label(board, Vector3(-BOARD_W / 2 + 0.16, y + 0.72, -0.075), "", Color.WHITE, 36, 0.004, PI, 6)
	count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for i in FirstRun.STEPS.size():
		var l := BayKit.label(board, Vector3(BOARD_W / 2 - 0.2, y + 0.5 - i * 0.15, -0.075), "", COLOR_TODO, 32, 0.004, PI, 5)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		rows.append(l)
	# Divider, then the NOW line (wraps to two lines) and NEXT UNLOCK.
	BayKit.bx(board, Vector3(BOARD_W - 0.3, 0.012, 0.005), Vector3(0, y - 0.37, -0.072), BayKit.glow(HubUI.CYAN.darkened(0.4), 1.2))
	detail_label = BayKit.label(board, Vector3(0, y - 0.52, -0.075), "", HubUI.CYAN, 27, 0.004, PI, 5)
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_label.width = (BOARD_W - 0.3) / 0.004
	detail_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	unlock_label = BayKit.label(board, Vector3(0, y - 0.79, -0.075), "", COLOR_NOW, 27, 0.004, PI, 5)
	# Floor plate under it: walk up and press E to read it close.
	var plate := Node3D.new()
	plate.position = READ_POS
	add_child(plate)
	BayKit.bb(plate, Vector3(1.2, 0.03, 0.7), Vector3(0, 0.015, 0), BayKit.diamond_plate(), Vector3.ZERO, 0.01)
	BayKit.stencil(plate, Vector3(0, 0.035, 0), "FIRST SHIFT  ^", Color(1.0, 0.8, 0.3, 0.85), 48, 0.006, Vector3(-PI / 2, PI, 0))
	read_it = HubInteractable.make("Read the FIRST SHIFT board", read, 1.3)
	plate.add_child(read_it)


## Fills the board from FirstRun.
func refresh() -> void:
	var cur := FirstRun.current()
	var who := String(HubState.profile.get("callsign", "PILOT")).to_upper()
	if cur == "":
		title_label.text = "PILOT BAY  ·  %s" % who
		count_label.text = "SHIFT DONE"
		count_label.modulate = COLOR_DONE
	else:
		title_label.text = "FIRST SHIFT  ·  %s" % who
		count_label.text = "%d / %d" % [FirstRun.done_count(), FirstRun.STEPS.size()]
		count_label.modulate = Color.WHITE
	for i in FirstRun.STEPS.size():
		var id := FirstRun.STEPS[i]
		var l := rows[i]
		if FirstRun.is_done(id):
			l.text = "[x]  %s" % FirstRun.short(id)
			l.modulate = COLOR_DONE
		elif id == cur:
			l.text = ">>  %s" % FirstRun.short(id)
			l.modulate = COLOR_NOW
		else:
			l.text = "[ ]  %s" % FirstRun.short(id)
			l.modulate = COLOR_TODO
	detail_label.text = "Shift done. Raid, extract, sell, level up." if cur == "" else "NOW:  " + FirstRun.hub_text(cur)
	unlock_label.text = "NEXT UNLOCK:  " + FirstRun.next_unlock()


## Every line on the board (tests).
func board_text() -> String:
	var out: Array[String] = [title_label.text, count_label.text]
	for l in rows:
		out.append(l.text)
	out.append(detail_label.text)
	out.append(unlock_label.text)
	return "\n".join(out)


func read() -> void:
	if hub.is_focused():
		return
	refresh()
	var c := board.to_global(Vector3(0, BOARD_Y - 0.1, 0))
	hub.focus_view(self, Hub.view(c + Vector3(0, -0.6, -3.4), c), "Esc  back", Callable(), 0.8)


# --------------------------------------------------------------- marker
func _build_marker(s: float) -> Node3D:
	var m := Node3D.new()
	m.name = "GuideMarker"
	add_child(m)
	# Floor projector puck: steel housing, rubber foot, chrome rim, lit lens.
	BayKit.mi(m, BayKit.cyl(0.28 * s, 0.32 * s, 0.05, 20), Vector3(0, 0.025, 0), BayKit.rubber())
	BayKit.mi(m, BayKit.cyl(0.24 * s, 0.27 * s, 0.09, 20), Vector3(0, 0.09, 0), BayKit.steel(Color(0.26, 0.28, 0.31), 0.35))
	BayKit.mi(m, BayKit.torus(0.22 * s, 0.25 * s), Vector3(0, 0.135, 0), BayKit.chrome())
	BayKit.mi(m, BayKit.cyl(0.16 * s, 0.16 * s, 0.02, 20), Vector3(0, 0.14, 0), BayKit.glow(HubUI.CYAN, 3.0))
	# Light column up to the chevron.
	_mat_beam = BayKit.glass(Color(0.35, 0.95, 1.0, 0.12))
	_mat_beam.emission_enabled = true
	_mat_beam.emission = HubUI.CYAN
	_mat_beam.emission_energy_multiplier = 0.8
	BayKit.mi(m, BayKit.cyl(0.05 * s, 0.12 * s, MARK_H - 0.4, 12), Vector3(0, (MARK_H - 0.4) / 2 + 0.15, 0), _mat_beam)
	# Spinning ring + down chevron.
	var ring := Node3D.new()
	ring.name = "Ring"
	ring.position = Vector3(0, MARK_H, 0)
	m.add_child(ring)
	BayKit.mi(ring, BayKit.torus(0.42 * s, 0.48 * s), Vector3(0, 0.3 * s, 0), BayKit.glow(HubUI.CYAN, 2.6))
	for k in 2:   # a down-pointing chevron, crossed so it reads from any side
		var arm := Node3D.new()
		arm.rotation.y = k * PI / 2
		ring.add_child(arm)
		for sx in [-1.0, 1.0]:
			BayKit.bx(arm, Vector3(0.5 * s, 0.11 * s, 0.08 * s), Vector3(sx * 0.17 * s, 0.0, 0), BayKit.glow(COLOR_NOW, 2.8), Vector3(0, 0, sx * 0.8))
	var tag := Label3D.new()
	tag.name = "Tag"
	tag.font_size = int(46 * s) + 10
	tag.pixel_size = 0.005
	tag.modulate = HubUI.CYAN
	tag.outline_size = 10
	tag.outline_modulate = Color(0, 0, 0, 0.9)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.position = Vector3(0, MARK_H + 0.75 * s, 0)
	m.add_child(tag)
	return m


## World position for a marker target ("" = hide).
func target_position(t: String) -> Vector3:
	match t:
		"pod":
			var bay: Node3D = hub.module("pilot_bay")
			if bay == null:
				return Vector3.INF
			var best: BayPod = null
			var best_d := INF
			for p in bay.call("free_pods"):
				var d: float = (p as BayPod).global_position.distance_to(Hub.BAY_SPAWN)
				if d < best_d:
					best_d = d
					best = p
			return best.to_global(Vector3(0, 0, -0.4)) if best else Vector3.INF
		"counter":
			var bay2: Node3D = hub.module("pilot_bay")
			if bay2 == null or bay2.get("counter") == null:
				return Vector3.INF
			return (bay2.get("counter") as Node3D).to_global(Vector3(0, 0, -1.4))
		"gearhead":
			return GEARHEAD_POS
		"kiosk":
			return HomePipe.KIOSK_POS + Vector3(0.9, 0, -0.9)
	return Vector3.INF


func _place_markers() -> void:
	var cur := FirstRun.current()
	marker_target = FirstRun.target(cur) if cur != "" and bool(HubState.profile.get("created", false)) else ""
	var pos := target_position(marker_target) if marker_target != "" else Vector3.INF
	marker.visible = pos != Vector3.INF
	if marker.visible:
		marker.global_position = pos
		marker_tag.text = FirstRun.tag(cur)
	var outside := marker.visible and hub.zone_at(pos) != "pilot_bay"
	var in_bay := hub.pilot != null and hub.zone_at(hub.pilot.global_position) == "pilot_bay"
	door_marker.visible = outside and in_bay
	if door_marker.visible:
		door_tag.text = {"gearhead": "< GEARHEAD'S", "kiosk": "< HOME PIPE KIOSK"}.get(marker_target, "< EXIT")


# ------------------------------------------------------------------ PA
func _on_profile_changed() -> void:
	if not bool(HubState.profile.get("created", false)):
		return
	var st: Dictionary = HubState.flags.get(FirstRun.FLAG, {})
	if bool(st.get("intro", false)) or FirstRun.current() != "link":
		return
	FirstRun._state()["intro"] = true
	HubState.save_game()
	refresh()
	_place_markers()
	hub.announce("GO BUILD YOUR ROBOT: SIT IN THE GLOWING POD", 8.0, HubUI.CYAN, 34)
	_queue_say("link", INTRO_DELAY)


func _queue_say(step: String, delay: float) -> void:
	_say_step = step
	_say_t = delay


## The PA reads out a step (bubbles by the bay speakers + a toast).
func say_step(step: String) -> String:
	var line := FirstRun.pa_line(step)
	if line == "":
		return ""
	pa_said.append(line)
	var bay: Node3D = hub.module("pilot_bay")
	if bay:
		for s in bay.get("speakers"):
			HubFX.say(s, "PA: " + line, 5.0, 0.55, Color(1.0, 0.92, 0.7))
	hub.toast("[PA] " + line, 6.0)
	return line


func _process(delta: float) -> void:
	_t += delta
	for r in [_ring, _door_ring]:
		r.rotation.y = _t * 1.6
		r.position.y = MARK_H + sin(_t * 2.2) * 0.12
	if _say_t >= 0.0:
		_say_t -= delta
		if _say_t < 0.0 and _say_step == FirstRun.current():
			say_step(_say_step)
	_goal_t -= delta
	if _goal_t <= 0.0:
		_goal_t = 0.25
		_refresh_goal()
	_refresh_t -= delta
	if _refresh_t > 0.0:
		return
	_refresh_t = 0.5
	FirstRun.sync()
	var cur := FirstRun.current()
	if cur != last_step:
		var was := last_step
		last_step = cur
		if was != "?" and bool(HubState.profile.get("created", false)):
			if cur == "":
				hub.toast("FIRST SHIFT done. Next unlock: " + FirstRun.next_unlock(), 6.0)
			else:
				_queue_say(cur, 0.6)
	refresh()
	_place_markers()
