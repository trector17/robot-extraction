extends PanelContainer
## One robot slot in the BUILD panel: slot label, fitted part in tier colour,
## condition bar, stars, refine level and family tag. Click to select the
## slot (filters the stash); drop a stash card here to fit it. Arm rows can
## be dragged onto the other arm to swap the two weapons.

signal selected(slot: String)
signal unequip_requested(slot: String)
signal part_dropped(slot: String, uid: String)
signal recall_toggled(slot: String)

const Style := preload("res://scripts/garage/garage_style.gd")
const Tooltip := preload("res://scripts/garage/part_tooltip.gd")
const MeterBar := preload("res://scripts/garage/meter_bar.gd")
const EMPTY_CLIP_TIP := "Empty slot: this Recall Tag clip is waiting for a part and uses no tag.\nWhatever you fit here is protected while a tag is free. Click to unclip."

var slot: String = ""
var is_selected: bool = false
var _hover: bool = false
var _name_l: Label
var _slot_l: Label
var _fam_l: Label
var _stars_l: Label
var _refine_l: Label
var _cond_l: Label
var _bar: Control
var _unequip: Button
var _tag: Button   # Recall Tag clip (C7)


func _init(p_slot: String = "") -> void:
	slot = p_slot
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = " "
	custom_minimum_size = Vector2(0, 58)
	mouse_entered.connect(_set_hover.bind(true))
	mouse_exited.connect(_set_hover.bind(false))
	# C34: reachable with the D-pad while a pad drives the mech bay (PadFocus).
	set_meta("pad_focus", true)
	focus_entered.connect(_restyle)
	focus_exited.connect(_restyle)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 1)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	_slot_l = Style.label(String(PartDB.SLOT_LABELS.get(slot, slot)), 11, Style.TEXT_FAINT)
	_slot_l.uppercase = true
	_slot_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_slot_l)
	_fam_l = Style.label("", 11, Style.ACCENT)
	top.add_child(_fam_l)

	var mid := HBoxContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(mid)
	_name_l = Style.label("", 16)
	_name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_l.clip_text = true
	_name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	mid.add_child(_name_l)
	_stars_l = Style.label("", 13, Style.SCRAP)
	mid.add_child(_stars_l)
	_refine_l = Style.label("", 13, Style.COOL)
	mid.add_child(_refine_l)
	_cond_l = Style.label("", 12)
	mid.add_child(_cond_l)

	_bar = MeterBar.new(4)
	col.add_child(_bar)

	_tag = Button.new()
	_tag.name = "RecallTag"
	_tag.text = "TAG"
	_tag.focus_mode = Control.FOCUS_NONE
	_tag.add_theme_font_size_override("font_size", UiFont.MIN_SIZE)  # C125
	_tag.custom_minimum_size = Vector2(40, 28)
	_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tag.pressed.connect(func() -> void: recall_toggled.emit(slot))
	row.add_child(_tag)
	if PartDB.OPTIONAL_SLOTS.has(slot):
		_unequip = Style.button("✕", 13)
		_unequip.tooltip_text = "Unequip"
		_unequip.custom_minimum_size = Vector2(28, 28)
		_unequip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_unequip.pressed.connect(func() -> void: unequip_requested.emit(slot))
		row.add_child(_unequip)
	refresh()


func refresh() -> void:
	var uid := String(GameState.equipped.get(slot, ""))
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		_name_l.text = "— empty —"
		_name_l.add_theme_color_override("font_color", Style.BAD if not PartDB.OPTIONAL_SLOTS.has(slot) else Style.TEXT_FAINT)
		_stars_l.text = ""
		_refine_l.text = ""
		_cond_l.text = ""
		_fam_l.text = ""
		_bar.set_values(0, 1, Style.TEXT_FAINT)
		if _unequip:
			_unequip.visible = false
	else:
		var id := String(inst["id"])
		_name_l.text = "%s %s" % [A11y.pips(Style.part_tier(id, inst)), PartDB.part_name(id)]  # C55 pips
		_name_l.add_theme_color_override("font_color", Style.tier_color(Style.part_tier(id, inst)))
		_stars_l.text = Style.stars_text(int(inst["stars"]))
		_refine_l.text = Style.refine_text(int(inst["refine"]))
		var cd := Style.cond_display(id, inst)  # C123: "95→60%" while jury-rigged
		_cond_l.text = String(cd["text"])
		_cond_l.add_theme_color_override("font_color", cd["color"])
		_bar.set_values(float(cd["value"]), 1.0, cd["color"])
		var fam := String(PartDB.get_part(id).get("family", ""))
		_fam_l.text = PartDB.family_name(fam).to_upper() if fam != "" else ""
		if _unequip:
			_unequip.visible = true
	_refresh_tag(inst)
	_restyle()


## The Recall Tag clip: green "TAG" pill when a tag is clipped on, a faint
## outline when the slot could take one, hidden for empty / junk slots.
func _refresh_tag(inst: Dictionary) -> void:
	var clipped := GameState.recall_slots.has(slot)
	# Only the clips the current tag count covers protect anything (a spare
	# used up on a death leaves the later clips without a tag).
	var tagged := GameState.active_recall_slots().slice(0, GameState.recall_capacity()).has(slot)
	var id := String(inst.get("id", ""))
	var can := id != "" and not bool(PartDB.get_part(id).get("junk", false))
	_tag.visible = can or clipped
	if clipped and id == "":
		# A clip left on an emptied slot is waiting for a part, not out of tags
		# (playtest 2 TAGBJ-4): dashed-looking faint outline, its own tooltip.
		var faint := Style.TEXT_FAINT
		_tag.add_theme_color_override("font_color", faint)
		_tag.add_theme_color_override("font_hover_color", Style.TEXT)
		_tag.add_theme_stylebox_override("normal", Style.box(Color(0, 0, 0, 0), faint, 1, 4, 4))
		_tag.add_theme_stylebox_override("hover", Style.box(Color(1, 1, 1, 0.06), faint, 1, 4, 4))
		_tag.add_theme_stylebox_override("pressed", Style.box(Color(0, 0, 0, 0), faint, 1, 4, 4))
		_tag.tooltip_text = EMPTY_CLIP_TIP
		return
	if clipped and not tagged:
		_tag.add_theme_color_override("font_color", Style.WARN)
		_tag.add_theme_stylebox_override("normal", Style.box(Color(0, 0, 0, 0), Style.WARN, 1, 4, 4))
		_tag.tooltip_text = "No Recall Tag left for this clip: this part is NOT protected.\nBuy a spare at the Quartermaster, or click to unclip."
		return
	var col := Color(0.4, 1.0, 0.55) if tagged else Style.TEXT_FAINT
	_tag.add_theme_color_override("font_color", col.darkened(0.75) if tagged else col)
	_tag.add_theme_color_override("font_hover_color", col.darkened(0.6) if tagged else Style.TEXT)
	var bg := col if tagged else Color(0, 0, 0, 0)
	_tag.add_theme_stylebox_override("normal", Style.box(bg, col.darkened(0.2), 1, 4, 4))
	_tag.add_theme_stylebox_override("hover", Style.box(bg.lightened(0.15) if tagged else Color(1, 1, 1, 0.06), col, 1, 4, 4))
	_tag.add_theme_stylebox_override("pressed", Style.box(bg, col, 1, 4, 4))
	_tag.tooltip_text = ("Recall Tag clipped on: a Red Yard death keeps this part.\nClick to unclip." if tagged
		else "Clip a Recall Tag here: a Red Yard death keeps this part.\nUntagged Recall Tags keep your best parts.")


func set_selected(v: bool) -> void:
	is_selected = v
	_restyle()


func _set_hover(v: bool) -> void:
	_hover = v
	_restyle()


func _restyle() -> void:
	var bg := Style.PANEL_LIGHT
	var border := Style.BORDER
	var bw := 1
	if _hover:
		bg = bg.lightened(0.05)
		border = Style.ACCENT_DIM
	if is_selected:
		bg = Color(0.17, 0.12, 0.07)
		border = Style.ACCENT
		bw = 2
	if has_focus():
		bg = bg.lightened(0.07)
		border = Color(1.0, 0.86, 0.55)
		bw = 2
	var sb := Style.box(bg, border, bw, 5, 8)
	sb.border_width_left = 4
	add_theme_stylebox_override("panel", sb)
	_slot_l.add_theme_color_override("font_color", Style.ACCENT if is_selected else Style.TEXT_FAINT)


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		selected.emit(slot)
		accept_event()
	elif event.is_action_pressed("ui_accept"):
		selected.emit(slot)  # pad A / Enter on the focused row (C34)
		accept_event()


func _make_custom_tooltip(_for_text: String) -> Object:
	var uid := String(GameState.equipped.get(slot, ""))
	if uid == "":
		return null
	return Tooltip.make_control(uid, "")


## Arm rows only: drag the fitted weapon onto the other arm row to swap.
func _get_drag_data(_pos: Vector2) -> Variant:
	if not slot in ["weapon_l", "weapon_r"]:
		return null
	var uid := String(GameState.equipped.get(slot, ""))
	if uid == "":
		return null
	if get_viewport() and get_viewport().gui_is_dragging():  # false when tests call this directly
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", Style.box(Color(0.1, 0.1, 0.12, 0.9), Style.ACCENT, 1, 4, 8))
		p.add_child(Style.label("⇄ " + PartDB.part_name(String(GameState.get_instance(uid).get("id", ""))), 15, Style.ACCENT))
		set_drag_preview(p)
	return {"uid": uid, "from_slot": slot}


func _can_drop_data(_pos: Vector2, data: Variant) -> bool:
	if not (data is Dictionary and (data as Dictionary).has("uid")):
		return false
	var inst := Holds.instance_anywhere(String(data["uid"]))
	return String(PartDB.get_part(String(inst.get("id", ""))).get("slot", "")) == String(PartDB.SLOT_TYPES.get(slot, ""))


func _drop_data(_pos: Vector2, data: Variant) -> void:
	part_dropped.emit(slot, String(data["uid"]))
