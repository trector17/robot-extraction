extends PanelContainer
## PAINT mode of the mech bay: preset schemes, four colour channels
## (primary / secondary / trim / glow), finish, wear, emblem + colour and a
## hull number. Every change updates Customize.robot_paint and emits
## `paint_changed` so the garage rebuilds the turntable preview.

signal paint_changed
signal message(text: String, ok: bool)

const Style := preload("res://scripts/garage/garage_style.gd")
const Paint := preload("res://scripts/custom/robot_paint.gd")
const CHANNELS: Array = [["primary", "Primary"], ["secondary", "Secondary"], ["trim", "Trim"], ["glow", "Glow"]]

var paint: Dictionary = {}
var _scheme_buttons: Dictionary = {}
var _finish_buttons: Dictionary = {}
var _emblem_buttons: Dictionary = {}
var _channel_buttons: Dictionary = {}
var _active_channel: String = "primary"
var _picker: ColorPickerButton
var _channel_swatches: Dictionary = {}   # role -> ColorRect (current)
var _emblem_color_rect: ColorRect
var _wear_slider: HSlider
var _wear_label: Label
var _number_edit: LineEdit
var _channels_box: VBoxContainer
var _factory_note: Label
var _rng := RandomNumberGenerator.new()
var _dragging: bool = false
var _preview_pending: bool = false
var _preview_cooldown: float = 0.0
var _icons_built: bool = false
const PREVIEW_INTERVAL := 0.12   # live preview rebuilds at most ~8x a second


func _ready() -> void:
	_rng.randomize()
	add_theme_stylebox_override("panel", Style.box(Style.PANEL, Style.BORDER, 1, 6, 10))
	custom_minimum_size = Vector2(340, 0)
	paint = (Customize.robot_paint as Dictionary).duplicate(true)
	_build()
	refresh()
	Customize.paint_changed.connect(func() -> void:
		if Customize.robot_paint != paint:
			paint = (Customize.robot_paint as Dictionary).duplicate(true)
			refresh())


func _build() -> void:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 7)
	sc.add_child(v)

	var hh := HBoxContainer.new()
	v.add_child(hh)
	hh.add_child(Style.header("Paint shop"))
	var sub := Style.label("Free · cosmetic only", 12, Style.TEXT_FAINT)
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hh.add_child(sub)

	# --- schemes
	v.add_child(Style.label("SCHEMES", 12, Style.TEXT_DIM))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	v.add_child(grid)
	for id in Paint.SCHEME_ORDER:
		var b := _scheme_button(id)
		grid.add_child(b)
		_scheme_buttons[id] = b

	# --- channels
	_factory_note = Style.label("Factory paint shows each part's tier colour. Pick a scheme or a colour to paint your bot.", 12, Style.TEXT_FAINT)
	_factory_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(Style.hsep())
	v.add_child(_factory_note)
	_channels_box = VBoxContainer.new()
	_channels_box.add_theme_constant_override("separation", 4)
	v.add_child(_channels_box)
	_channels_box.add_child(Style.label("COLOURS  ·  pick a channel, then a swatch", 12, Style.TEXT_DIM))
	var cg := GridContainer.new()
	cg.columns = 2
	cg.add_theme_constant_override("h_separation", 5)
	cg.add_theme_constant_override("v_separation", 5)
	_channels_box.add_child(cg)
	var chan_group := ButtonGroup.new()
	for row in CHANNELS:
		cg.add_child(_channel_button(String(row[0]), String(row[1]), chan_group))
	_channels_box.add_child(_palette_row(func(c: Color) -> void: set_channel(_active_channel, c), 20))
	var pr := HBoxContainer.new()
	_channels_box.add_child(pr)
	var pl := Style.label("Exact colour", 12, Style.TEXT_FAINT)
	pl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pr.add_child(pl)
	_picker = ColorPickerButton.new()
	_picker.text = "Custom..."
	_picker.custom_minimum_size = Vector2(110, 26)
	_picker.edit_alpha = false
	_picker.focus_mode = Control.FOCUS_NONE
	_picker.color_changed.connect(func(c: Color) -> void: set_channel(_active_channel, c, false))
	_picker.popup_closed.connect(func() -> void: _commit(true))
	pr.add_child(_picker)

	# --- finish
	v.add_child(Style.hsep())
	v.add_child(Style.label("FINISH", 12, Style.TEXT_DIM))
	var fg := GridContainer.new()
	fg.columns = 4
	fg.add_theme_constant_override("h_separation", 4)
	fg.add_theme_constant_override("v_separation", 4)
	v.add_child(fg)
	for id in Paint.FINISH_ORDER:
		var f: Dictionary = Paint.FINISHES[id]
		var b := Style.button(String(f["name"]).split(" ")[0], 12)
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(72, 30)
		b.clip_text = true
		b.pressed.connect(_set_finish.bind(String(id)))
		fg.add_child(b)
		_finish_buttons[id] = b

	var wr := HBoxContainer.new()
	v.add_child(wr)
	wr.add_child(Style.label("Wear", 13))
	_wear_slider = HSlider.new()
	_wear_slider.min_value = 0.0
	_wear_slider.max_value = 1.0
	_wear_slider.step = 0.05
	_wear_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wear_slider.focus_mode = Control.FOCUS_NONE
	_wear_slider.value_changed.connect(func(x: float) -> void:
		paint["wear"] = x
		_wear_label.text = _wear_name(x)
		_commit(not _dragging))
	_wear_slider.drag_started.connect(func() -> void: _dragging = true)
	_wear_slider.drag_ended.connect(func(_c: bool) -> void:
		_dragging = false
		_commit(true))
	wr.add_child(_wear_slider)
	_wear_label = Style.label("", 12, Style.ACCENT)
	_wear_label.custom_minimum_size = Vector2(86, 0)
	wr.add_child(_wear_label)

	# --- emblem
	v.add_child(Style.hsep())
	v.add_child(Style.label("EMBLEM  (both flanks)", 12, Style.TEXT_DIM))
	var eg := GridContainer.new()
	eg.columns = 7
	eg.add_theme_constant_override("h_separation", 4)
	eg.add_theme_constant_override("v_separation", 4)
	v.add_child(eg)
	for id in Paint.EMBLEM_ORDER:
		var b := _emblem_button(String(id))
		eg.add_child(b)
		_emblem_buttons[id] = b
	var ec := HBoxContainer.new()
	v.add_child(ec)
	ec.add_child(Style.label("Emblem colour", 13))
	_emblem_color_rect = ColorRect.new()
	_emblem_color_rect.custom_minimum_size = Vector2(22, 22)
	ec.add_child(_emblem_color_rect)
	ec.add_child(_palette_row(func(c: Color) -> void:
		paint["emblem_color"] = "#" + c.to_html(false)
		_commit(true), 10))

	var nr := HBoxContainer.new()
	v.add_child(nr)
	nr.add_child(Style.label("Hull number", 13))
	_number_edit = LineEdit.new()
	_number_edit.max_length = 3
	_number_edit.placeholder_text = "e.g. 07"
	_number_edit.custom_minimum_size = Vector2(90, 0)
	_number_edit.text_changed.connect(func(t: String) -> void:
		paint["number"] = t.strip_edges().to_upper()
		_commit(true))
	nr.add_child(_number_edit)

	# --- actions
	v.add_child(Style.hsep())
	var ar := HBoxContainer.new()
	v.add_child(ar)
	var rnd := Style.button("Randomize", 13)
	rnd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rnd.pressed.connect(randomize_paint)
	ar.add_child(rnd)
	var fac := Style.button("Factory paint", 13)
	fac.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fac.pressed.connect(func() -> void: apply_scheme("factory"))
	ar.add_child(fac)


func _scheme_button(id: String) -> Button:
	var s: Dictionary = Paint.SCHEMES[id]
	var b := Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 42)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.tooltip_text = String(s["name"])
	b.pressed.connect(apply_scheme.bind(id))
	var hb := HBoxContainer.new()
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 6
	hb.offset_right = -6
	hb.offset_top = 6
	hb.offset_bottom = -6
	hb.add_theme_constant_override("separation", 6)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(hb)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 0)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(chips)
	var cols: Array = []
	if id == "factory":
		for t in [1, 2, 3, PartDB.TIER_LEGENDARY]:
			cols.append(RobotBuilder.TIER_COLORS[t])
	else:
		for k in ["primary", "secondary", "trim", "glow"]:
			cols.append(Color.from_string(String(s[k]), Color.WHITE))
	for c in cols:
		var cr := ColorRect.new()
		cr.color = c
		cr.custom_minimum_size = Vector2(9, 28)
		cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chips.add_child(cr)
	var l := Style.label(String(s["name"]).replace(" (tier colours)", ""), 12)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.clip_text = true
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(l)
	return b


func _channel_button(role: String, label: String, group: ButtonGroup) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_group = group
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 32)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.button_pressed = role == _active_channel
	b.pressed.connect(func() -> void:
		_active_channel = role
		refresh())
	var hb := HBoxContainer.new()
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 6
	hb.offset_right = -6
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(hb)
	var cur := ColorRect.new()
	cur.custom_minimum_size = Vector2(18, 18)
	cur.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(cur)
	_channel_swatches[role] = cur
	var l := Style.label(label, 13)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(l)
	_channel_buttons[role] = b
	return b


func _palette_row(cb: Callable, count: int) -> Control:
	var g := GridContainer.new()
	g.columns = 10
	g.add_theme_constant_override("h_separation", 2)
	g.add_theme_constant_override("v_separation", 2)
	for i in mini(count, Paint.PALETTE.size()):
		var c := Color.from_string(Paint.PALETTE[i], Color.WHITE)
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(26, 16)
		var sb := Style.box(c, c.darkened(0.4), 1, 2, 0)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", Style.box(c.lightened(0.15), Color.WHITE, 1, 2, 0))
		b.add_theme_stylebox_override("pressed", Style.box(c, Style.ACCENT, 2, 2, 0))
		b.tooltip_text = Paint.PALETTE[i]
		b.pressed.connect(func() -> void: cb.call(c))
		g.add_child(b)
	return g


func _emblem_button(id: String) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(40, 40)
	var e: Dictionary = Paint.EMBLEMS[id]
	b.tooltip_text = String(e["name"])
	if id == "":
		b.text = "∅"
	else:
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.pressed.connect(_set_emblem.bind(id))
	return b


# ------------------------------------------------------------------ actions
func apply_scheme(id: String) -> void:
	paint = Paint.from_scheme(id, paint)
	if id != "factory" and not Paint.unlocked((Paint.FINISHES.get(String(paint["finish"]), {}) as Dictionary).get("unlock", {})):
		paint["finish"] = "satin"
	_commit(true)
	message.emit("Paint: %s" % String(Paint.SCHEMES[id]["name"]), true)


func set_channel(role: String, c: Color, persist: bool = true) -> void:
	paint[role] = "#" + c.to_html(false)
	paint["scheme"] = "custom"
	_commit(persist)


func _set_finish(id: String) -> void:
	var f: Dictionary = Paint.FINISHES[id]
	if not Paint.unlocked(f.get("unlock", {})):
		message.emit("%s locked: %s" % [String(f["name"]), Paint.unlock_text(f["unlock"])], false)
		refresh()
		return
	paint["finish"] = id
	if Paint.is_factory(paint):
		paint["scheme"] = "custom"
	_commit(true)


func _set_emblem(id: String) -> void:
	var e: Dictionary = Paint.EMBLEMS[id]
	if not Paint.unlocked(e.get("unlock", {})):
		message.emit("%s emblem locked: %s" % [String(e["name"]), Paint.unlock_text(e["unlock"])], false)
		refresh()
		return
	paint["emblem"] = id
	_commit(true)


func randomize_paint() -> void:
	var p := Paint.default_paint()
	p.merge(paint, true)
	p["scheme"] = "custom"
	var h := _rng.randf()
	var prim := Color.from_hsv(h, _rng.randf_range(0.35, 0.9), _rng.randf_range(0.45, 0.95))
	var sec := Color.from_hsv(fposmod(h + _rng.randf_range(0.35, 0.65), 1.0), _rng.randf_range(0.1, 0.6), _rng.randf_range(0.15, 0.5))
	p["primary"] = "#" + prim.to_html(false)
	p["secondary"] = "#" + sec.to_html(false)
	p["trim"] = "#" + sec.darkened(0.55).to_html(false)
	p["glow"] = "#" + Color.from_hsv(fposmod(h + 0.5, 1.0), 0.8, 1.0).to_html(false)
	var fins: Array = Paint.FINISH_ORDER.filter(func(f: String) -> bool: return Paint.unlocked(Paint.FINISHES[f]["unlock"]))
	p["finish"] = fins[_rng.randi() % fins.size()]
	p["wear"] = snappedf(_rng.randf_range(0.0, 0.6), 0.05)
	var ems: Array = Paint.EMBLEM_ORDER.filter(func(e: String) -> bool: return Paint.unlocked(Paint.EMBLEMS[e]["unlock"]))
	p["emblem"] = ems[_rng.randi() % ems.size()]
	p["emblem_color"] = "#" + Color.from_hsv(_rng.randf(), 0.3, 1.0).to_html(false)
	paint = p
	_commit(true)
	message.emit("Random paint job", true)


func _commit(persist: bool) -> void:
	Customize.set_paint(paint, persist)
	refresh()
	_request_preview()


## Throttled preview rebuild: drags (colour picker, wear) rebuild the bay
## robot at most every PREVIEW_INTERVAL, plus once at the end.
func _request_preview() -> void:
	if _preview_cooldown <= 0.0:
		_preview_cooldown = PREVIEW_INTERVAL
		paint_changed.emit()
	else:
		_preview_pending = true


func _process(delta: float) -> void:
	if _preview_cooldown > 0.0:
		_preview_cooldown -= delta
		if _preview_cooldown <= 0.0 and _preview_pending:
			_preview_pending = false
			_preview_cooldown = PREVIEW_INTERVAL
			paint_changed.emit()
	if visible and not _icons_built:
		_build_next_icon()


## Emblem icons are rasterised lazily, one per frame, once PAINT is shown.
func _build_next_icon() -> void:
	for id in _emblem_buttons:
		var b := _emblem_buttons[id] as Button
		if id != "" and b.icon == null:
			b.icon = Paint.emblem_texture(String(id))
			return
	_icons_built = true


static func _wear_name(x: float) -> String:
	if x < 0.1:
		return "Showroom"
	if x < 0.35:
		return "Used"
	if x < 0.65:
		return "Scuffed"
	return "Battle-worn"


func refresh() -> void:
	var scheme := String(paint.get("scheme", "factory"))
	for id in _scheme_buttons:
		(_scheme_buttons[id] as Button).set_pressed_no_signal(id == scheme)
	var factory := Paint.is_factory(paint)
	_factory_note.visible = factory
	_channels_box.modulate.a = 0.55 if factory else 1.0
	for row in CHANNELS:
		var role := String(row[0])
		var c := Paint.color_of(paint, role)
		(_channel_swatches[role] as ColorRect).color = c
		(_channel_buttons[role] as Button).set_pressed_no_signal(role == _active_channel)
	_picker.color = Paint.color_of(paint, _active_channel)
	var fin := String(paint.get("finish", "satin"))
	for id in _finish_buttons:
		var f: Dictionary = Paint.FINISHES[id]
		var b := _finish_buttons[id] as Button
		var ok := Paint.unlocked(f.get("unlock", {}))
		b.set_pressed_no_signal(id == fin and not factory)
		b.modulate.a = 1.0 if ok else 0.45
		b.tooltip_text = String(f["name"]) + ("" if ok else "\n" + Paint.unlock_text(f["unlock"]))
	_wear_slider.set_value_no_signal(float(paint.get("wear", 0.0)))
	_wear_label.text = _wear_name(float(paint.get("wear", 0.0)))
	var em := String(paint.get("emblem", ""))
	for id in _emblem_buttons:
		var e: Dictionary = Paint.EMBLEMS[id]
		var b := _emblem_buttons[id] as Button
		var ok := Paint.unlocked(e.get("unlock", {}))
		b.set_pressed_no_signal(id == em)
		b.modulate.a = 1.0 if ok else 0.35
		b.tooltip_text = String(e["name"]) + ("" if ok else "\n" + Paint.unlock_text(e["unlock"]))
	_emblem_color_rect.color = Color.from_string(String(paint.get("emblem_color", "#f2f2f2")), Color.WHITE)
	if _number_edit.text != String(paint.get("number", "")):
		_number_edit.text = String(paint.get("number", ""))
