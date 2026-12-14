extends VBoxContainer
## Saved loadouts in the BUILD panel: five slots, each with a load button
## (name + parts on hover), Save (overwrite with the current build + paint)
## and Clear. Right-click a saved name to rename it.

signal applied(message: String, ok: bool)

const Style := preload("res://scripts/garage/garage_style.gd")

var _rows: Array = []   # [{load: Button, save: Button, clear: Button}]
var _rename_edit: LineEdit = null
var _jury_offer: int = -1   # loadout whose next click jury-rigs its over-tier parts


func _ready() -> void:
	add_theme_constant_override("separation", 4)
	var hh := HBoxContainer.new()
	add_child(hh)
	hh.add_child(Style.header("Saved loadouts"))
	var hint := Style.label("Save a build, swap in one click", 12, Style.TEXT_FAINT)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hh.add_child(hint)
	for i in Customize.LOADOUT_SLOTS:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 4)
		add_child(h)
		var num := Style.label(str(i + 1), 13, Style.TEXT_FAINT)
		num.custom_minimum_size = Vector2(12, 0)
		h.add_child(num)
		var load_b := Style.button("", 13)
		load_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		load_b.clip_text = true
		load_b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		load_b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		load_b.custom_minimum_size = Vector2(0, 28)
		load_b.pressed.connect(load_slot.bind(i))
		load_b.gui_input.connect(_on_load_input.bind(i))
		h.add_child(load_b)
		var save_b := Style.button("Save", 12)
		save_b.custom_minimum_size = Vector2(46, 28)
		save_b.tooltip_text = "Save the current build and paint here"
		save_b.pressed.connect(save_slot.bind(i))
		h.add_child(save_b)
		var clear_b := Style.button("×", 13)
		clear_b.custom_minimum_size = Vector2(26, 28)
		clear_b.tooltip_text = "Clear this slot"
		clear_b.pressed.connect(func() -> void:
			Customize.clear_loadout(i)
			refresh())
		h.add_child(clear_b)
		_rows.append({"load": load_b, "save": save_b, "clear": clear_b})
	Customize.loadouts_changed.connect(refresh)
	refresh()


func refresh() -> void:
	for i in _rows.size():
		var r: Dictionary = _rows[i]
		var e := Customize.get_loadout(i)
		var lb: Button = r["load"]
		var empty := e.is_empty()
		lb.text = "Empty" if empty else String(e.get("name", "Build %d" % (i + 1)))
		lb.disabled = empty
		lb.tooltip_text = "" if empty else _summary(e) + "\n\nClick to fit this build and its paint · right-click to rename"
		(r["clear"] as Button).disabled = empty
		var cur := not empty and _matches_current(e)
		lb.add_theme_color_override("font_color", Style.ACCENT if cur else Style.TEXT)


func _summary(e: Dictionary) -> String:
	var ids: Dictionary = e.get("ids", {})
	var lines: Array[String] = []
	for s in PartDB.SLOTS:
		var id := String(ids.get(s, ""))
		var owned := id == "" or GameState.owned(id) > 0
		var tag := ""
		if not owned:
			# C37: a copy inside a stashed chassis still counts; say where it is.
			var held := Holds.find_held_id(id)
			tag = "  [MISSING]" if held.is_empty() else "  [in %s's hold]" % PartDB.part_name(String((held["container"] as Dictionary).get("id", "")))
		lines.append("%s: %s%s" % [PartDB.SLOT_LABELS[s], PartDB.part_name(id) if id != "" else "(empty)", tag])
	var pk: Variant = e.get("perks", null)
	if pk is Dictionary and not (pk as Dictionary).is_empty():
		lines.append("Perks: %s" % Progression.perk_set_summary(pk))  # C86: bay perk loadout
	return "\n".join(lines)


func _matches_current(e: Dictionary) -> bool:
	var ids: Dictionary = e.get("ids", {})
	for s in PartDB.SLOTS:
		if String(ids.get(s, "")) != String(GameState.loadout.get(s, "")):
			return false
	return true


func save_slot(i: int) -> void:
	var prev := Customize.get_loadout(i)
	var e := Customize.save_loadout(i, String(prev.get("name", "")) if not prev.is_empty() and not _is_auto(prev) else "")
	refresh()
	applied.emit("Saved loadout %d: %s" % [i + 1, String(e.get("name", ""))], true)


func _is_auto(e: Dictionary) -> bool:
	return String(e.get("name", "")) == Customize.auto_name(e.get("ids", {}))


func load_slot(i: int) -> void:
	var paint0: Dictionary = Customize.robot_paint.duplicate(true)
	var r := Customize.apply_loadout(i, true, _jury_offer == i)
	_jury_offer = -1
	if not bool(r["ok"]):
		return
	var e := Customize.get_loadout(i)
	var missing: Array = r["missing"]
	var msg := "Fitted loadout %d: %s" % [i + 1, String(e.get("name", ""))]
	if Customize.robot_paint != paint0:
		msg += ". Paint switched to the loadout's"  # playtest 1 (BUILDER-13): say so
	var unheld: Array = r.get("unheld", [])
	if unheld.size() > 0:
		msg += ". Took out %s" % ", ".join(unheld)
	var emptied: Array = r.get("emptied", [])
	if missing.size() > 0:
		msg += ". Missing: %s (kept current part)" % ", ".join(missing)
	if emptied.size() > 0:
		msg += ". Missing: %s (slot left empty)" % ", ".join(emptied)
	var blocked: Array = r.get("blocked", [])
	if blocked.size() > 0:
		var names: Array[String] = []
		var can_jury := false
		for b in blocked:
			names.append(String((b as Dictionary).get("part", "?")))
			can_jury = can_jury or bool((b as Dictionary).get("jury_ok", false))
		msg += ". Too high a tier for your assembly: %s (kept current part)" % ", ".join(names)
		if can_jury:
			# Same rule as a stash card: a second click fits it jury-rigged.
			_jury_offer = i
			msg += ". Click loadout %d again to jury-rig it" % (i + 1)
		missing.append_array(names)
	var pr: Dictionary = r.get("perks", {})
	if bool(pr.get("changed", false)) or not bool(pr.get("ok", true)):
		msg += ". " + String(pr.get("msg", ""))  # C86: the slot's perk set
	var jury: Array = r.get("jury", [])
	if jury.size() > 0:
		msg += ". Jury-rigged: %s" % ", ".join(jury)
	if missing.is_empty() and emptied.is_empty() and (r["substituted"] as Array).size() > 0:
		msg += " (used your best copy of %s)" % ", ".join(r["substituted"])
	refresh()
	applied.emit(msg, missing.is_empty() and emptied.is_empty())


func _on_load_input(ev: InputEvent, i: int) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
		if Customize.get_loadout(i).is_empty():
			return
		accept_event()
		_start_rename(i)


func _start_rename(i: int) -> void:
	# Commit any rename already open before starting a new one.
	if _rename_edit and is_instance_valid(_rename_edit):
		_rename_edit.release_focus()
	var lb: Button = _rows[i]["load"]
	var edit := LineEdit.new()
	_rename_edit = edit
	var original := String(Customize.get_loadout(i).get("name", ""))
	edit.text = original
	# Playtest 1 (BUILDER-11): auto names can run past 32 chars; a cap below
	# the current name cut it on open, and cancelling then saved the cut.
	edit.max_length = maxi(Customize.NAME_MAX, original.length())
	edit.set_anchors_preset(Control.PRESET_FULL_RECT)
	lb.add_child(edit)
	var state := {"done": false, "cancel": false}
	var done := func(_t: String = "") -> void:
		if state["done"] or not is_instance_valid(edit):
			return
		state["done"] = true
		if not state["cancel"] and edit.text != original:
			Customize.rename_loadout(i, edit.text)
		edit.queue_free()
		if _rename_edit == edit:
			_rename_edit = null
		refresh()
	edit.text_submitted.connect(done)
	edit.focus_exited.connect(done)
	edit.gui_input.connect(func(ev: InputEvent) -> void:
		if ev.is_action_pressed("ui_cancel") and is_instance_valid(edit):
			state["cancel"] = true  # Esc: keep the old name
			edit.accept_event()
			done.call())
	edit.grab_focus()
	edit.select_all()
