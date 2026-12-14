extends PanelContainer
## One owned part instance as a card: name in tier colour, tier/type/family,
## condition bar, stars, refine level, affixes and an equipped marker.
## Hover shows a full stat tooltip with "vs equipped" deltas.

signal clicked(uid: String)
signal double_clicked(uid: String)
signal right_clicked(uid: String)

const Style := preload("res://scripts/garage/garage_style.gd")
const Tooltip := preload("res://scripts/garage/part_tooltip.gd")
const MeterBar := preload("res://scripts/garage/meter_bar.gd")

var uid: String = ""
var compare_slot: String = ""
var selected: bool = false
var dimmed: bool = false
var _hover: bool = false
var _equipped: bool = false
var _tier_col: Color = Color.WHITE


func _init(p_uid: String = "", p_compare_slot: String = "", compact: bool = false) -> void:
	uid = p_uid
	compare_slot = p_compare_slot
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = " "  # non-empty so _make_custom_tooltip is called
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build(compact)
	mouse_entered.connect(_set_hover.bind(true))
	mouse_exited.connect(_set_hover.bind(false))
	# C34: D-pad reachable while a pad drives the mech bay (PadFocus):
	# A = click (equip / select), X = right-click (workshop / repair).
	set_meta("pad_focus", true)
	focus_entered.connect(_restyle)
	focus_exited.connect(_restyle)


func _build(compact: bool) -> void:
	var inst := Holds.instance_anywhere(uid)
	var holder := Holds.holder_name(uid) if GameState.get_instance(uid).is_empty() else ""
	var id := String(inst.get("id", ""))
	var base := PartDB.get_part(id)
	var tier := Style.part_tier(id, inst)
	_tier_col = Style.tier_color(tier)
	_equipped = GameState.is_equipped(uid)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	var stripe := ColorRect.new()
	stripe.color = _tier_col
	stripe.custom_minimum_size = Vector2(4, 0)
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(stripe)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	# Tier lock, left of the name so it never clips: "NEEDS Mk II" until
	# your assembly can fit it, or "JURY-RIG" while fitted over-tier.
	var lock_t := int(base.get("tier", 0))
	if holder != "":
		top.add_child(_pill("IN HOLD", Style.COOL))
	if GameState.is_jury_rigged(uid):
		top.add_child(_pill("JURY-RIG", Style.WARN))
	elif HomeBase.is_tier_locked(lock_t):
		top.add_child(_pill("NEEDS " + HomeBase.tier_lock_badge(lock_t), Style.BAD))
	var name_l := Style.label(PartDB.part_name(id), 14 if compact else 15, _tier_col)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.clip_text = true
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top.add_child(name_l)
	var stars := int(inst.get("stars", 0))
	if stars > 0:
		top.add_child(Style.label(Style.stars_text(stars), 13, Style.SCRAP))
	if int(inst.get("refine", 0)) > 0:
		top.add_child(Style.label(Style.refine_text(int(inst["refine"])), 13, Style.COOL))
	if _equipped:
		var slot := GameState.equipped_slot(uid)
		var badge := Style.label(_short_slot(slot), 11, Color(0.1, 0.06, 0.02))
		var bp := PanelContainer.new()
		bp.add_theme_stylebox_override("panel", Style.box(Style.ACCENT, Style.ACCENT, 0, 3, 4))
		bp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bp.add_child(badge)
		top.add_child(bp)

	var mid := HBoxContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(mid)
	var sub := "%s %s" % [PartDB.TIER_NAMES[tier], Style.type_label(String(base.get("slot", "")))]
	var fam := String(base.get("family", ""))
	if holder != "":
		sub = "In %s's hold  ·  %s" % [holder, sub]  # C37: say where it went
	elif fam != "":
		sub += "  ·  " + PartDB.family_name(fam)
	var pip_l := Style.label(A11y.pips(tier), 10, _tier_col)  # C55: rarity without colour
	pip_l.name = "TierPips"
	mid.add_child(pip_l)
	var sub_l := Style.label(sub, 12, Style.TEXT_DIM)
	sub_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_l.clip_text = true
	sub_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	mid.add_child(sub_l)
	var cond := float(inst.get("condition", 1.0))
	mid.add_child(Style.label("%d%%" % int(floor(cond * 100.0 + 0.001)), 12, Style.condition_color(cond)))

	var bar := MeterBar.new(4)
	bar.set_values(cond, 1.0, Style.condition_color(cond))
	col.add_child(bar)

	var affixes: Array = inst.get("affixes", [])
	if not affixes.is_empty() and not compact:
		var bits: Array[String] = []
		for a in affixes:
			if a is Dictionary:
				bits.append(Style.affix_text(a))
		var al := Style.label("◆ " + "  ◆ ".join(bits), 11, Style.COOL)
		al.clip_text = true
		al.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		col.add_child(al)
	_restyle()


static func _pill(text: String, col: Color) -> PanelContainer:
	var bp := PanelContainer.new()
	bp.add_theme_stylebox_override("panel", Style.box(col.darkened(0.55), col, 1, 3, 4))
	bp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bp.add_child(Style.label(text, 11, col.lightened(0.2)))
	return bp


static func _short_slot(slot: String) -> String:
	match slot:
		"weapon_l":
			return "L ARM"
		"weapon_r":
			return "R ARM"
		"legs":
			return "LEGS"
		"chip":
			return "CHIP"
	return slot.to_upper()


func _set_hover(v: bool) -> void:
	_hover = v
	_restyle()


func set_selected(v: bool) -> void:
	selected = v
	_restyle()


func set_dimmed(v: bool) -> void:
	dimmed = v
	modulate = Color(1, 1, 1, 0.45) if v else Color.WHITE


func _restyle() -> void:
	var bg := Style.PANEL_LIGHT
	if _equipped:
		bg = Color(0.15, 0.12, 0.09)
	var border := Style.BORDER
	var bw := 1
	if _hover:
		bg = bg.lightened(0.06)
		border = Style.ACCENT_DIM
	if selected:
		border = Style.ACCENT
		bw = 2
	if has_focus():
		bg = bg.lightened(0.07)
		border = Color(1.0, 0.86, 0.55)
		bw = 2
	add_theme_stylebox_override("panel", Style.box(bg, border, bw, 5, 7))


var _pressed := false


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null:
		if event.is_action_pressed("ui_accept"):
			clicked.emit(uid)
			accept_event()
		elif event is InputEventJoypadButton and event.pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_X:
			right_clicked.emit(uid)
			accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed and mb.double_click:
			_pressed = false
			double_clicked.emit(uid)
		elif mb.pressed:
			_pressed = true
		elif _pressed:
			# Fire on release so a drag (to a slot row) doesn't also click.
			_pressed = false
			clicked.emit(uid)
		accept_event()
	elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		right_clicked.emit(uid)
		accept_event()


func _get_drag_data(_pos: Vector2) -> Variant:
	_pressed = false
	var inst := Holds.instance_anywhere(uid)
	var l := Style.label(PartDB.part_name(String(inst.get("id", ""))), 15, _tier_col)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Style.box(Color(0.1, 0.1, 0.12, 0.9), Style.ACCENT, 1, 4, 8))
	p.add_child(l)
	set_drag_preview(p)
	return {"uid": uid}


func _make_custom_tooltip(_for_text: String) -> Object:
	return Tooltip.make_control(uid, compare_slot)
