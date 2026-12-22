class_name TrainingCoach
extends CanvasLayer
## The foreman's headset comms card in the mech bay: one training mission at
## a time (Training, scripts/progression/training.gd), tab by tab. It says
## what the part of the screen is for and what to do, and rings the thing to
## press with a pulsing frame. It notices the action itself (slot picked,
## part fitted, budget broken and fixed, loadout saved, workshop actions,
## tabs opened, LINK IN), opens the right WORKSHOP sub-tab for each workshop
## mission, and hands out practice gear through Training.prepare().
## BACK / NEXT on the card step through earlier missions to reread them.
## The garage only needs one line to add it.
##
##   garage.gd _ready():  add_child(TrainingCoach.new())

const Style := preload("res://scripts/garage/garage_style.gd")
const PartCardScript := preload("res://scripts/garage/part_card.gd")
const WorkshopPanel := preload("res://scripts/garage/workshop_panel.gd")
const COMMS := Color(0.35, 0.9, 1.0)
const POLL := 0.2
const HOVER_SECS := 0.6
const MODE_NAMES := {"build": "BUILD", "workshop": "WORKSHOP", "paint": "PAINT", "inventory": "INVENTORY",
	"salvage": "SALVAGE BAY", "gadgets": "GADGETS", "pilot": "PILOT"}
## Missions whose action needs practice gear; without it GOT IT stands in.
const NEEDS_PRACTICE := ["budget", "ws_repair", "ws_fuse", "ws_refine", "ws_breakdown"]

var garage: Node
var card: PanelContainer
var pill: Button
var count_label: Label
var title_label: Label
var explain_label: Label
var todo_label: Label
var back_button: Button
var next_button: Button
var got_it: Button
var skip_button: Button
var ring: Control
var shown: String = "?"
## Index of the mission being reread (-1 = the current one).
var view: int = -1
var _skip_armed: bool = false
var _fit_base: String = ""
var _loadouts_base: String = ""
var _snap: Dictionary = {}
var _opened: Dictionary = {}   # "open" missions whose tab has been opened
var _tab_set: String = ""      # mission whose workshop sub-tab was opened
var _scrolled: String = ""     # mission that scrolled the Build column
var _hover_t: float = 0.0
var _poll_t: float = 0.0
var _t: float = 0.0


func _ready() -> void:
	layer = 4   # over the bay UI, under full-screen overlays (layer 10)
	name = "TrainingCoach"
	garage = get_parent()
	_build()
	_sync_link()
	_refresh()
	var dep: Variant = garage.get("deploy_button")
	if dep is Button:
		(dep as Button).pressed.connect(_after_deploy)
	var junk: Variant = garage.get("junk_button")
	if junk is Button:
		(junk as Button).pressed.connect(_after_deploy)


# ------------------------------------------------------------------- UI
func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = Style.theme()
	add_child(root)

	card = PanelContainer.new()
	card.name = "TrainingCard"
	card.add_theme_stylebox_override("panel", Style.box(Color(0.02, 0.06, 0.08, 0.93), COMMS.darkened(0.25), 2, 6, 12))
	root.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	v.add_child(head)
	var src := Style.label("FOREMAN  ·  HEADSET COMMS", 13, COMMS)
	head.add_child(src)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(fill)
	count_label = Style.label("", 13, Style.TEXT_DIM)
	head.add_child(count_label)
	var hide := Style.button("Hide", 12)
	hide.tooltip_text = "Fold the training card. Click the TRAINING tab to open it again."
	hide.pressed.connect(func() -> void:
		Training.set_collapsed(true)
		_refresh())
	head.add_child(hide)

	title_label = Style.label("", 24, Style.ACCENT)
	title_label.add_theme_font_override("font", Style.HEADLINE)
	v.add_child(title_label)
	explain_label = Style.label("", 15, Style.TEXT)
	explain_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(explain_label)
	todo_label = Style.label("", 16, Style.GOOD)
	todo_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(todo_label)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	v.add_child(foot)
	back_button = Style.button("◀  Back", 13)
	back_button.name = "TrainingBack"
	back_button.tooltip_text = "Reread the previous training step."
	back_button.custom_minimum_size = Vector2(84, 32)
	back_button.pressed.connect(go_back)
	foot.add_child(back_button)
	got_it = Style.accent_button("GOT IT", 15)
	got_it.name = "TrainingGotIt"
	got_it.custom_minimum_size = Vector2(110, 32)
	got_it.pressed.connect(press_got_it)
	foot.add_child(got_it)
	next_button = Style.accent_button("Next  ▶", 14)
	next_button.name = "TrainingNext"
	next_button.tooltip_text = "Step forward again, back to where you are."
	next_button.custom_minimum_size = Vector2(96, 32)
	next_button.pressed.connect(go_next)
	foot.add_child(next_button)
	var fill2 := Control.new()
	fill2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(fill2)
	var reward := Style.label("+%d Cr per step" % Training.REWARD, 13, Style.SCRAP)
	reward.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(reward)
	skip_button = Style.button("Skip training", 12)
	skip_button.tooltip_text = "Hide training for good (click twice). The Pilot Bay board keeps the list."
	skip_button.pressed.connect(_on_skip)
	foot.add_child(skip_button)

	pill = Style.button("", 14)
	pill.name = "TrainingPill"
	pill.add_theme_stylebox_override("normal", Style.box(Color(0.02, 0.06, 0.08, 0.9), COMMS.darkened(0.25), 2, 5, 8))
	pill.add_theme_color_override("font_color", COMMS)
	pill.tooltip_text = "Open the training card."
	pill.pressed.connect(func() -> void:
		Training.set_collapsed(false)
		_refresh())
	root.add_child(pill)
	# The ring draws last, over the card (GOT IT) and the pill.
	ring = Control.new()
	ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.draw.connect(_draw_ring)
	root.add_child(ring)


func _on_skip() -> void:
	if not _skip_armed:
		_skip_armed = true
		skip_button.text = "Sure? Click again"
		return
	Training.skip()
	if garage.has_method("refresh_all"):
		garage.call("refresh_all")   # skipping opens every tab (Onboarding): show them now
	_refresh()


## The mission the card shows: the current one, or an earlier one while
## rereading with BACK.
func shown_id() -> String:
	var cur := Training.current()
	if cur == "" or view < 0:
		return cur
	var ids := Training.available_ids()
	return ids[view] if view < ids.find(cur) else cur


func go_back() -> void:
	var cur := Training.current()
	if cur == "":
		return
	var i := view if view >= 0 else Training.available_ids().find(cur)
	view = maxi(0, i - 1)
	_refresh()


func go_next() -> void:
	if view < 0:
		return
	view += 1
	if view >= Training.available_ids().find(Training.current()):
		view = -1
	_refresh()


## GOT IT on the card: finishes read missions, and "open" missions once
## their tab has been opened.
func press_got_it() -> void:
	var cur := Training.current()
	if cur != "" and view < 0 and _got_it_ok(cur):
		_complete(cur)


func _got_it_ok(id: String) -> bool:
	if Training.got_it_ok(id):
		return true
	if Training.kind(id) == "open":
		return _opened.has(id)
	return NEEDS_PRACTICE.has(id) and Training.practice(id).has("none")


## Lays the card out: top-left of the bay on BUILD and PAINT, bottom-right
## on the WORKSHOP (its tabs sit on top) and on the other tab screens.
func _place() -> void:
	var host: Control = null
	var cs: Variant = garage.get("center_stack")
	if cs is Control and (cs as Control).is_visible_in_tree():
		host = cs
	else:
		var th: Variant = garage.get("tab_host")
		if th is Control and (th as Control).is_visible_in_tree():
			host = th
		elif cs is Control:
			host = cs
	if host == null:
		return
	var r := host.get_global_rect()
	var in_tab: bool = host != cs
	var w := clampf(r.size.x - 150.0, 340.0, 440.0 if in_tab else 560.0)
	card.size = Vector2(w, 0)
	card.custom_minimum_size = Vector2(w, 0)
	card.reset_size()
	var corner: bool = in_tab or String(garage.get("mode")) == "workshop"
	if corner:
		card.position = Vector2(r.end.x - w - 12, r.end.y - card.size.y - 12)
	else:
		card.position = r.position + Vector2(12, 12)
	pill.reset_size()
	pill.position = Vector2(r.end.x - pill.size.x - 12, r.end.y - pill.size.y - 12) if corner else r.position + Vector2(12, 12)


## True when the bay is on the tab this mission lives on.
func _on_mode(id: String) -> bool:
	var m := Training.mode(id)
	return m == "" or String(garage.get("mode")) == m


func _refresh() -> void:
	var cur := Training.current()
	if cur != shown:
		shown = cur
		view = -1
		_skip_armed = false
		skip_button.text = "Skip training"
		_start(cur)
	visible = cur != ""
	if cur == "":
		return
	var folded := Training.collapsed()
	card.visible = not folded
	pill.visible = folded
	var id := shown_id()
	var rereading := id != cur
	count_label.text = "TRAINING %d / %d" % [Training.shown_number(id), Training.shown_count()]
	title_label.text = Training.title(id)
	explain_label.text = Training.explain(id)
	if rereading:
		todo_label.text = "✓  Done. Next ▶ steps forward to where you are."
		todo_label.add_theme_color_override("font_color", Style.TEXT_DIM)
	else:
		todo_label.add_theme_color_override("font_color", Style.GOOD)
		todo_label.text = "▶  " + _todo_now(cur)
	back_button.visible = Training.available_ids().find(id) > 0
	next_button.visible = rereading
	got_it.visible = not rereading and _got_it_ok(cur)
	pill.text = "TRAINING %d/%d  ·  %s   ▸" % [Training.shown_number(cur), Training.shown_count(), Training.title(cur)]
	_place()


## What to do right now for the current mission.
func _todo_now(cur: String) -> String:
	var k := Training.kind(cur)
	if k == "open":
		return Training.todo2(cur) if _opened.has(cur) else Training.todo(cur)
	if not _on_mode(cur):
		return "Click %s to continue." % String(MODE_NAMES.get(Training.mode(cur), Training.mode(cur).to_upper()))
	if NEEDS_PRACTICE.has(cur) and Training.practice(cur).has("none"):
		return "Press GOT IT."
	return Training.todo(cur)


## A mission just became current: hand out its practice gear and remember
## the state its action has to change.
func _start(id: String) -> void:
	_hover_t = 0.0
	if id == "":
		return
	if NEEDS_PRACTICE.has(id):
		Training.prepare(id)
		if garage.has_method("refresh_all"):
			garage.call("refresh_all")
	_fit_base = JSON.stringify(GameState.loadout)
	_loadouts_base = JSON.stringify(Customize.loadouts)
	_snap = Training.stash_snapshot()


# -------------------------------------------------------------- detection
func _process(delta: float) -> void:
	_t += delta
	ring.queue_redraw()
	var cur := Training.current()
	if cur == "":
		if cur != shown:
			_refresh()
		return
	if visible:
		_place()
		_follow(cur)
	if cur == "hover":
		_hover_t = _hover_t + delta if _hovering_part() else 0.0
	_poll_t -= delta
	if _poll_t > 0.0:
		return
	_poll_t = POLL
	if Training.kind(cur) == "open" and not _opened.has(cur) and String(garage.get("mode")) == Training.mode(cur):
		_opened[cur] = true
		_refresh()
	if Training.kind(cur) != "open" and _on_mode(cur) and _detect(cur):
		_complete(cur)
	elif cur != shown:
		_refresh()
	elif not rereading_now():
		var want := "▶  " + _todo_now(cur)
		if todo_label.text != want or got_it.visible != _got_it_ok(cur):
			_refresh()


func rereading_now() -> bool:
	return shown_id() != Training.current()


## Keeps the screen on what the mission talks about: opens its WORKSHOP
## sub-tab, and scrolls the Build column down to the Budgets for the
## missions that talk about them.
func _follow(cur: String) -> void:
	var tab := Training.workshop_tab(cur)
	if tab != "" and _tab_set != cur and String(garage.get("mode")) == "workshop":
		var wp: Variant = garage.get("workshop_panel")
		if wp is Object and (wp as Object).has_method("show_tab"):
			(wp as Object).call("show_tab", tab)
			_tab_set = cur
	if ["budget_fix", "bonuses"].has(cur) and _scrolled != cur and String(garage.get("mode")) == "build":
		var sc: Variant = garage.get("build_scroll")
		var sp: Variant = garage.get("stats_panel")
		if sc is ScrollContainer and sp is Control:
			(sc as ScrollContainer).ensure_control_visible(sp as Control)
			_scrolled = cur


## True when the current mission's action has happened.
func _detect(id: String) -> bool:
	match id:
		"slot":
			return String(garage.get("selected_slot")) != ""
		"fit":
			return _fit_base != "" and JSON.stringify(GameState.loadout) != _fit_base
		"hover":
			return _hover_t >= HOVER_SECS
		"budget":
			return not Training.practice(id).has("none") and Training.over_budget()
		"budget_fix":
			return not Training.over_budget()
		"loadouts":
			return JSON.stringify(Customize.loadouts) != _loadouts_base
		"ws_repair":
			return float(Training.stash_snapshot()["cond"]) > float(_snap.get("cond", 0.0)) + 0.001
		"ws_fuse":
			return int(Training.stash_snapshot()["stars"]) > int(_snap.get("stars", 0))
		"ws_refine":
			return int(Training.stash_snapshot()["refine"]) > int(_snap.get("refine", 0))
		"ws_breakdown":
			return int(Training.stash_snapshot()["parts"]) < int(_snap.get("parts", 0))
		"link":
			return GameState.runs > 0 or GameState.in_run()
	return false


## Is the mouse over a part card in the stash?
func _hovering_part() -> bool:
	var c: Control = get_viewport().gui_get_hovered_control()
	while c != null:
		if c.get_script() == PartCardScript:
			return true
		c = c.get_parent() as Control
	return false


func _complete(id: String) -> void:
	if not Training.mark(id):
		return
	if SoundKit and SoundKit.has_method("ui"):
		SoundKit.call("ui", "confirm")
	if garage.has_method("_msg"):
		var nxt := Training.current()
		var tail := ("  Next: " + Training.title(nxt)) if nxt != "" else "  Training complete."
		garage.call("_msg", "TRAINING: %s done, +%d Cr.%s" % [Training.title(id), Training.REWARD, tail], true)
	if garage.has_method("refresh_all"):
		garage.call("refresh_all")   # the Credits readout
	_refresh()


## Pilots who already raided get the LINK IN mission (and its pay) at once.
func _sync_link() -> void:
	if GameState.runs > 0 and Training.current() == "link":
		Training.mark("link")


func _after_deploy() -> void:
	if GameState.in_run() or GameState.runs > 0:
		Training.mark("link")


# -------------------------------------------------------------- highlight
## The screen rect the shown mission points at (empty = none).
func target_rect() -> Rect2:
	var id := shown_id()
	if id == "":
		return Rect2()
	if id == Training.current():
		var k := Training.kind(id)
		if got_it.visible and not Training.collapsed() and (k == "read" or k == "open" or NEEDS_PRACTICE.has(id)):
			return _rect(got_it)
		if Training.collapsed():
			return _rect(pill)
		if not _on_mode(id) and Training.kind(id) != "open":
			return _rect(_mode_button(Training.mode(id)))
	var tab := Training.workshop_tab(id)
	if tab != "":
		return _workshop_tab_rect(tab)
	match id:
		"purpose":
			return _rect(got_it)
		"slot":
			var rows: Variant = garage.get("slot_rows")
			return _rect((rows as Dictionary).get("chassis") as Control) if rows is Dictionary else Rect2()
		"fit", "hover", "budget":
			return _rect(garage.get("stash_panel") as Control)
		"budget_fix", "bonuses":
			return _rect(garage.get("stats_panel") as Control)
		"loadouts":
			return _rect(garage.get("loadout_panel") as Control)
		"deploymap":
			return _rect(garage.get("map_button") as Control)
		"deploy":
			var dep: Variant = garage.get("deploy_button")
			if dep is Control:
				var strip := (dep as Control).get_parent()
				if strip and strip.get_parent() and strip.get_parent().get_parent() is Control:
					return _rect(strip.get_parent().get_parent() as Control)
			return Rect2()
		"link":
			return _rect(garage.get("deploy_button") as Control)
	if Training.kind(id) == "open":
		return _rect(_mode_button(Training.mode(id)))
	return Rect2()


## Kept for older callers and tests: the control the mission rings, if it
## rings a whole control.
func target() -> Control:
	var id := shown_id()
	match id:
		"purpose":
			return got_it if not Training.collapsed() else pill
		"slot":
			var rows: Variant = garage.get("slot_rows")
			return (rows as Dictionary).get("chassis") as Control if rows is Dictionary else null
		"fit", "hover", "budget":
			return garage.get("stash_panel") as Control
		"link":
			return garage.get("deploy_button") as Control
	if Training.kind(id) == "open":
		return _mode_button(Training.mode(id))
	return null


func _mode_button(m: String) -> Control:
	var mb: Variant = garage.get("mode_buttons")
	if mb is Dictionary and (mb as Dictionary).has(m):
		return (mb as Dictionary)[m] as Control
	match m:
		"gadgets":
			return garage.find_child("GadgetsButton", true, false) as Control
		"pilot":
			return garage.find_child("PilotButton", true, false) as Control
	return null


func _rect(c: Control) -> Rect2:
	if c == null or not is_instance_valid(c) or not c.is_visible_in_tree():
		return Rect2()
	return c.get_global_rect()


## The WORKSHOP sub-tab's header (or the WORKSHOP button when the bay is on
## another tab).
func _workshop_tab_rect(tab: String) -> Rect2:
	var wp: Variant = garage.get("workshop_panel")
	if not (wp is TabContainer) or not (wp as TabContainer).is_visible_in_tree():
		return _rect(_mode_button("workshop"))
	var tc := wp as TabContainer
	var i := WorkshopPanel.TAB_KEYS.find(tab)
	var bar := tc.get_tab_bar()
	if i < 0 or bar == null or i >= bar.tab_count:
		return _rect(tc)
	var tr := bar.get_tab_rect(i)
	return Rect2(bar.get_global_rect().position + tr.position, tr.size)


func _draw_ring() -> void:
	if not visible:
		return
	var tr := target_rect()
	if tr.size == Vector2.ZERO:
		return
	var r := tr.grow(4.0)
	var a := 0.55 + 0.45 * sin(_t * 5.0)
	var c := Color(Style.ACCENT, a)
	ring.draw_rect(r, c, false, 3.0)
	ring.draw_rect(r.grow(4.0 + 3.0 * sin(_t * 5.0)), Color(Style.ACCENT, a * 0.35), false, 2.0)
	if tr == _rect(got_it) or tr == _rect(pill):
		return   # on the card itself: the ring is enough
	# A bobbing arrow above the target (below it when it hugs the top).
	var down := r.position.y > 60.0
	var tip := Vector2(r.get_center().x, r.position.y - 6.0 - 4.0 * sin(_t * 6.0)) if down else Vector2(r.get_center().x, r.end.y + 6.0 + 4.0 * sin(_t * 6.0))
	var s := 1.0 if down else -1.0
	ring.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-11, -16 * s), tip + Vector2(11, -16 * s)]), c)

