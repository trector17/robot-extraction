class_name TrainingCoach
extends CanvasLayer
## The foreman's headset comms card in the mech bay: one training mission at
## a time (Training, scripts/progression/training.gd). It sits on the bay
## view, says what the current tab or panel is for and what to do, and rings
## the button to press with a pulsing frame. It notices the action itself
## (slot picked, part fitted, panel opened, mode switched, LINK IN) so the
## garage only needs one line to add it.
##
##   garage.gd _ready():  add_child(TrainingCoach.new())

const Style := preload("res://scripts/garage/garage_style.gd")
const COMMS := Color(0.35, 0.9, 1.0)
const POLL := 0.2

var garage: Node
var card: PanelContainer
var pill: Button
var count_label: Label
var title_label: Label
var explain_label: Label
var todo_label: Label
var got_it: Button
var skip_button: Button
var ring: Control
var shown: String = "?"
var _skip_armed: bool = false
var _fit_base: String = ""
var _poll_t: float = 0.0
var _t: float = 0.0


func _ready() -> void:
	layer = 4   # over the bay UI, under full-screen panels (layer 10)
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
	got_it = Style.accent_button("GOT IT", 15)
	got_it.custom_minimum_size = Vector2(110, 32)
	got_it.pressed.connect(func() -> void: _complete("purpose"))
	foot.add_child(got_it)
	var fill2 := Control.new()
	fill2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(fill2)
	var reward := Style.label("+%d Cr per mission" % Training.REWARD, 13, Style.SCRAP)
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
	_refresh()


## Lays the card out on the bay view (top-left; bottom-right in the
## workshop, whose tabs sit on top).
func _place() -> void:
	var cs: Variant = garage.get("center_stack")
	if not (cs is Control):
		return
	var r := (cs as Control).get_global_rect()
	var w := clampf(r.size.x - 150.0, 340.0, 560.0)
	card.size = Vector2(w, 0)
	card.custom_minimum_size = Vector2(w, 0)
	card.reset_size()
	var ws := String(garage.get("mode")) == "workshop"
	if ws:
		card.position = Vector2(r.end.x - w - 12, r.end.y - card.size.y - 12)
	else:
		card.position = r.position + Vector2(12, 12)
	pill.reset_size()
	pill.position = Vector2(r.end.x - pill.size.x - 12, r.end.y - pill.size.y - 12) if ws else r.position + Vector2(12, 12)


func _refresh() -> void:
	var cur := Training.current()
	if cur != shown:
		shown = cur
		_skip_armed = false
		skip_button.text = "Skip training"
		if cur == "fit":
			_fit_base = JSON.stringify(GameState.loadout)
	visible = cur != ""
	if cur == "":
		return
	var folded := Training.collapsed()
	card.visible = not folded
	pill.visible = folded
	count_label.text = "TRAINING %d / %d" % [Training.number(cur), Training.count()]
	title_label.text = Training.title(cur)
	explain_label.text = Training.explain(cur)
	todo_label.text = "▶  " + Training.todo(cur)
	got_it.visible = cur == "purpose"
	pill.text = "TRAINING %d/%d  ·  %s   ▸" % [Training.number(cur), Training.count(), Training.title(cur)]
	_place()


# -------------------------------------------------------------- detection
func _process(delta: float) -> void:
	_t += delta
	ring.queue_redraw()
	if visible:
		_place()
	_poll_t -= delta
	if _poll_t > 0.0:
		return
	_poll_t = POLL
	var cur := Training.current()
	if cur != "" and _detect(cur):
		_complete(cur)
	elif cur != shown:
		_refresh()


## True when the current mission's action has happened.
func _detect(id: String) -> bool:
	match id:
		"slot":
			return String(garage.get("selected_slot")) != ""
		"fit":
			return _fit_base != "" and JSON.stringify(GameState.loadout) != _fit_base
		"gadgets":
			return _panel_open("GadgetBeltPanel")
		"inventory":
			return _panel_open("InventoryScreen")
		"salvage":
			return _panel_open("SalvageBay")
		"pilot":
			return _panel_open("PilotScreen")
		"workshop":
			return String(garage.get("mode")) == "workshop"
		"paint":
			return String(garage.get("mode")) == "paint"
		"link":
			return GameState.runs > 0 or GameState.in_run()
	return false


## Is a full-screen panel of this class open over the bay?
func _panel_open(cls: String) -> bool:
	var tab := String({"GadgetBeltPanel": "gadgets", "InventoryScreen": "inventory", "SalvageBay": "salvage", "PilotScreen": "pilot"}.get(cls, ""))
	if tab != "" and String(garage.get("mode")) == tab:  # mech-bay tab screens
		return true
	for c in garage.get_children():
		if c is CanvasLayer and c != self:
			for k in c.get_children():
				if _is_class(k, cls):
					return true
	return false


static func _is_class(n: Node, cls: String) -> bool:
	var s: Script = n.get_script()
	while s:
		if String(s.get_global_name()) == cls:
			return true
		s = s.get_base_script()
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
## The control the current mission wants pressed (null = none).
func target() -> Control:
	var cur := Training.current()
	match cur:
		"purpose":
			return got_it if not Training.collapsed() else pill
		"slot":
			var rows: Variant = garage.get("slot_rows")
			return (rows as Dictionary).get("chassis") as Control if rows is Dictionary else null
		"fit":
			return garage.get("stash_panel") as Control
		"gadgets":
			return garage.find_child("GadgetsButton", true, false) as Control
		"pilot":
			return garage.find_child("PilotButton", true, false) as Control
		"inventory":
			return _button_with("INVENTORY")
		"salvage":
			return _button_with("SALVAGE BAY")
		"workshop", "paint":
			var mb: Variant = garage.get("mode_buttons")
			return (mb as Dictionary).get(cur) as Control if mb is Dictionary else null
		"link":
			return garage.get("deploy_button") as Control
	return null


func _button_with(text: String) -> Control:
	var ui: Variant = garage.get("ui")
	if not (ui is Control):
		return null
	for b in (ui as Control).find_children("*", "Button", true, false):
		if (b as Button).text == text:
			return b
	return null


func _draw_ring() -> void:
	if not visible:
		return
	var t := target()
	if t == null or not t.is_visible_in_tree():
		return
	var r := t.get_global_rect().grow(4.0)
	var a := 0.55 + 0.45 * sin(_t * 5.0)
	var c := Color(Style.ACCENT, a)
	ring.draw_rect(r, c, false, 3.0)
	ring.draw_rect(r.grow(4.0 + 3.0 * sin(_t * 5.0)), Color(Style.ACCENT, a * 0.35), false, 2.0)
	if t == got_it or t == pill:
		return   # on the card itself: the ring is enough
	# A bobbing arrow above the target (below it when it hugs the top).
	var down := r.position.y > 60.0
	var tip := Vector2(r.get_center().x, r.position.y - 6.0 - 4.0 * sin(_t * 6.0)) if down else Vector2(r.get_center().x, r.end.y + 6.0 + 4.0 * sin(_t * 6.0))
	var s := 1.0 if down else -1.0
	ring.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-11, -16 * s), tip + Vector2(11, -16 * s)]), c)
