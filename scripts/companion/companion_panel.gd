extends VBoxContainer
## Garage "Companion" tab: enable toggle, frame/weapon pickers, chip slots
## (buy more with Scrap), preset rule sets and the IF/THEN rule editor.
## Built entirely in code; no-arg constructor. Every change is written to
## GameState.companion and saved immediately.
##
## Public API (also used by tests): set_enabled, select_frame, select_weapon,
## buy_slot, add_rule, remove_rule, move_rule, set_rule_field, apply_preset,
## refresh.

signal changed

var enable_toggle: CheckButton
var frame_pick: OptionButton
var weapon_pick: OptionButton
var stats_label: Label
var icon_strip: HBoxContainer   # pictures of the fitted frame and weapon parts
var slots_label: Label
var buy_slot_button: Button
var scrap_label: Label
var status_label: Label
var rules_box: VBoxContainer
var add_rule_button: Button
var preset_buttons: Dictionary = {}
var _frame_ids: Array[String] = []
var _weapon_ids: Array[String] = []
var _building := false


func _init() -> void:
	name = "Companion"
	custom_minimum_size = Vector2(880, 380)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	CompanionData.ensure_default()
	_build()
	refresh()


func _ready() -> void:
	refresh()


func _engine() -> RuleEngine:
	return CompanionData.engine()


func _c() -> Dictionary:
	return CompanionData.ensure_default()


# ------------------------------------------------------------------- layout
func _build() -> void:
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	add_child(top)
	enable_toggle = CheckButton.new()
	enable_toggle.text = "Deploy companion"
	enable_toggle.toggled.connect(func(on: bool) -> void:
		if not _building:
			set_enabled(on))
	top.add_child(enable_toggle)
	top.add_child(_label("Frame"))
	frame_pick = OptionButton.new()
	frame_pick.custom_minimum_size.x = 190
	frame_pick.fit_to_longest_item = false
	frame_pick.clip_text = true
	frame_pick.item_selected.connect(func(i: int) -> void:
		if not _building:
			select_frame(_frame_ids[i]))
	top.add_child(frame_pick)
	top.add_child(_label("Weapon"))
	weapon_pick = OptionButton.new()
	weapon_pick.custom_minimum_size.x = 190
	weapon_pick.fit_to_longest_item = false
	weapon_pick.clip_text = true
	weapon_pick.item_selected.connect(func(i: int) -> void:
		if not _building:
			select_weapon(_weapon_ids[i]))
	top.add_child(weapon_pick)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	scrap_label = _label("")
	top.add_child(scrap_label)

	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 10)
	add_child(stats_row)
	icon_strip = HBoxContainer.new()
	icon_strip.name = "PartIcons"
	icon_strip.add_theme_constant_override("separation", 4)
	icon_strip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stats_row.add_child(icon_strip)

	stats_label = _label("")
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats_label.add_theme_font_size_override("font_size", 13)
	stats_label.modulate = Color(0.8, 0.85, 0.9)
	stats_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_row.add_child(stats_label)

	var mid := HBoxContainer.new()
	mid.add_theme_constant_override("separation", 8)
	add_child(mid)
	slots_label = _label("")
	mid.add_child(slots_label)
	buy_slot_button = Button.new()
	buy_slot_button.pressed.connect(func() -> void: buy_slot())
	mid.add_child(buy_slot_button)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 6)
	add_child(prow)
	prow.add_child(_label("Preset chip sets:"))
	for p in CompanionData.presets():
		var b := Button.new()
		var pname := String(p["name"])
		b.text = pname
		b.tooltip_text = String(p.get("desc", ""))
		b.pressed.connect(func() -> void: apply_preset(pname))
		prow.add_child(b)
		preset_buttons[pname] = b

	var hdr := _label("LOGIC CHIPS: checked top to bottom every 0.2 s, the first rule that matches wins.")
	hdr.add_theme_font_size_override("font_size", 13)
	hdr.modulate = Color(0.6, 1.0, 0.7)
	add_child(hdr)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 190
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	rules_box = VBoxContainer.new()
	rules_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rules_box.add_theme_constant_override("separation", 4)
	scroll.add_child(rules_box)

	var bottom := HBoxContainer.new()
	add_child(bottom)
	add_rule_button = Button.new()
	add_rule_button.text = "+ Add rule"
	add_rule_button.pressed.connect(func() -> void: add_rule())
	bottom.add_child(add_rule_button)
	status_label = _label("")
	status_label.modulate = Color(1.0, 0.8, 0.4)
	bottom.add_child(status_label)


func _label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


## Rebuilds every widget from GameState.companion.
func refresh() -> void:
	if enable_toggle == null:
		return
	_building = true
	var c := _c()
	enable_toggle.button_pressed = bool(c["enabled"])
	_fill_pick(frame_pick, CompanionData.frames(), _frame_ids, String(c["frame"]))
	_fill_pick(weapon_pick, CompanionData.weapons(), _weapon_ids, String(c["weapon"]))
	stats_label.text = CompanionData.describe(String(c["frame"])) + "\n" + CompanionData.describe(String(c["weapon"]))
	_fill_icons(c)
	var slots := int(c["slots"])
	var rules: Array = c["rules"]
	slots_label.text = "Chip slots: %d used / %d unlocked (max %d)" % [rules.size(), slots, CompanionData.max_slots()]
	var cost := CompanionData.next_slot_cost(slots)
	buy_slot_button.text = "Buy chip slot (%d Scrap)" % cost if cost >= 0 else "All slots unlocked"
	buy_slot_button.disabled = cost < 0 or GameState.scrap < cost
	scrap_label.text = "Scrap: %d" % GameState.scrap
	add_rule_button.disabled = rules.size() >= slots
	add_rule_button.tooltip_text = "All chip slots are full. Buy another slot." if add_rule_button.disabled else ""
	for child in rules_box.get_children():
		rules_box.remove_child(child)
		child.queue_free()
	for i in rules.size():
		rules_box.add_child(_rule_row(i, rules[i]))
	if rules.is_empty():
		rules_box.add_child(_label("(no rules: the companion just follows you)"))
	var fallback := _label("ELSE  %s" % _engine().action_label(_engine().default_action) + " " +
		RuleEngine.format_param(_engine().actions.get(_engine().default_action, {}), _engine().default_action_param))
	fallback.modulate = Color(0.7, 0.7, 0.7)
	rules_box.add_child(fallback)
	_building = false


## Frame (shell + legs) and weapon pictures, from the cached part renders.
func _fill_icons(c: Dictionary) -> void:
	for child in icon_strip.get_children():
		icon_strip.remove_child(child)
		child.queue_free()
	var f := CompanionData.get_def(String(c["frame"]))
	var w := CompanionData.get_def(String(c["weapon"]))
	var shown := [[String(f.get("chassis", "")), String(f.get("name", ""))], [String(f.get("legs", "")), String(f.get("name", ""))],
		[String(w.get("part", "")), String(w.get("name", ""))]]
	for e in shown:
		var id := String(e[0])
		if id == "" or PartDB.get_part(id).is_empty():
			continue
		var frame := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.07, 0.09)
		sb.border_color = Color(0.3, 0.34, 0.4)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(5)
		sb.set_content_margin_all(2)
		frame.add_theme_stylebox_override("panel", sb)
		frame.tooltip_text = "%s: %s" % [String(e[1]), PartDB.part_name(id)]
		frame.add_child(ItemIconRect.make("part", id, Vector2(38, 38), InvItems.part_size(id)))
		icon_strip.add_child(frame)


func _fill_pick(pick: OptionButton, defs: Array, ids: Array[String], current: String) -> void:
	pick.clear()
	ids.clear()
	for d in defs:
		var id := String(d["id"])
		var txt := String(d["name"])
		if not CompanionData.is_unlocked(id):
			txt += "  (build: %d Scrap)" % int(d.get("cost", 0))
		pick.add_item(txt)
		pick.set_item_tooltip(pick.item_count - 1, CompanionData.describe(id))
		ids.append(id)
	pick.select(maxi(0, ids.find(current)))


func _rule_row(i: int, rule: Dictionary) -> Control:
	var eng := _engine()
	var row := HBoxContainer.new()
	row.name = "Rule%d" % i
	row.add_theme_constant_override("separation", 5)
	var num := _label("#%d IF" % (i + 1))
	num.custom_minimum_size.x = 52
	row.add_child(num)
	var neg := CheckBox.new()
	neg.name = "Not"
	neg.text = "NOT"
	neg.button_pressed = bool(rule["not"])
	neg.toggled.connect(func(on: bool) -> void:
		if not _building:
			set_rule_field(i, "not", on))
	row.add_child(neg)

	var cond := OptionButton.new()
	cond.name = "Cond"
	cond.custom_minimum_size.x = 200
	cond.fit_to_longest_item = false
	cond.clip_text = true
	for id in eng.condition_order:
		cond.add_item(eng.condition_label(id))
	cond.select(eng.condition_order.find(String(rule["if"])))
	cond.item_selected.connect(func(idx: int) -> void:
		if not _building:
			set_rule_field(i, "if", eng.condition_order[idx]))
	row.add_child(cond)
	row.add_child(_param_spin(i, "if_param", eng.conditions[String(rule["if"])], float(rule["if_param"]), "CondParam"))

	row.add_child(_label("THEN"))
	var act := OptionButton.new()
	act.name = "Action"
	act.custom_minimum_size.x = 190
	act.fit_to_longest_item = false
	act.clip_text = true
	for id in eng.action_order:
		act.add_item(eng.action_label(id))
		act.set_item_tooltip(act.item_count - 1, String(eng.actions[id].get("desc", "")))
	act.select(eng.action_order.find(String(rule["then"])))
	act.item_selected.connect(func(idx: int) -> void:
		if not _building:
			set_rule_field(i, "then", eng.action_order[idx]))
	row.add_child(act)
	row.add_child(_param_spin(i, "then_param", eng.actions[String(rule["then"])], float(rule["then_param"]), "ActionParam"))

	var n := (_c()["rules"] as Array).size()
	for spec in [["Up", -1, i > 0], ["Down", 1, i < n - 1]]:
		var b := Button.new()
		b.text = String(spec[0])
		b.disabled = not bool(spec[2])
		var dir := int(spec[1])
		b.pressed.connect(func() -> void: move_rule(i, dir))
		row.add_child(b)
	var del := Button.new()
	del.name = "Delete"
	del.text = "X"
	del.tooltip_text = "Delete rule"
	del.pressed.connect(func() -> void: remove_rule(i))
	row.add_child(del)
	return row


func _param_spin(i: int, key: String, def: Dictionary, value: float, node_name: String) -> Control:
	var spec := RuleEngine.param_spec(def)
	if not RuleEngine.has_param(def):
		var pad := Control.new()
		pad.name = node_name
		pad.custom_minimum_size.x = 76
		return pad
	var sb := SpinBox.new()
	sb.name = node_name
	sb.min_value = float(spec.get("min", 0))
	sb.max_value = float(spec.get("max", 100))
	sb.step = float(spec.get("step", 1))
	sb.rounded = String(spec.get("type", "")) == "int"
	sb.value = value
	sb.suffix = String(spec.get("unit", ""))
	sb.custom_minimum_size.x = 76
	sb.value_changed.connect(func(v: float) -> void:
		if not _building:
			set_rule_field(i, key, v, false))
	return sb


# ---------------------------------------------------------------- actions
func _commit(rebuild: bool = true) -> void:
	GameState.save_game()
	changed.emit()
	if not rebuild:
		return
	if is_inside_tree():
		refresh.call_deferred()
	else:
		refresh()


func _status(text: String) -> void:
	if status_label:
		status_label.text = text


func set_enabled(on: bool) -> void:
	_c()["enabled"] = on
	_status("Companion will deploy with you." if on else "Companion stays in the garage.")
	_commit()


func _select(key: String, id: String) -> String:
	var err := CompanionData.unlock(id)
	if err != "":
		_status(err)
		_commit()
		return err
	_c()[key] = id
	_status("%s fitted." % String(CompanionData.get_def(id).get("name", id)))
	_commit()
	return ""


## Selects a frame, building (unlocking) it with Scrap if needed.
func select_frame(id: String) -> String:
	return _select("frame", id)


func select_weapon(id: String) -> String:
	return _select("weapon", id)


func buy_slot() -> String:
	var err := CompanionData.buy_slot()
	_status(err if err != "" else "Chip slot unlocked (%d)." % int(_c()["slots"]))
	_commit()
	return err


## Appends a default rule. Returns false when all chip slots are full.
func add_rule(rule: Dictionary = {}) -> bool:
	var c := _c()
	var rules: Array = c["rules"]
	if rules.size() >= int(c["slots"]):
		_status("All chip slots are full.")
		return false
	var r := _engine().normalize(rule) if not rule.is_empty() else {}
	if r.is_empty():
		r = _engine().default_rule("enemy_within", "attack_nearest")
	rules.append(r)
	_status("")
	_commit()
	return true


func remove_rule(i: int) -> void:
	var rules: Array = _c()["rules"]
	if i >= 0 and i < rules.size():
		rules.remove_at(i)
		_commit()


func move_rule(i: int, dir: int) -> void:
	var rules: Array = _c()["rules"]
	var j := i + dir
	if i < 0 or i >= rules.size() or j < 0 or j >= rules.size():
		return
	var tmp: Variant = rules[i]
	rules[i] = rules[j]
	rules[j] = tmp
	_commit()


## key: "if", "if_param", "not", "then", "then_param". Changing the
## condition/action resets its number to the new default.
func set_rule_field(i: int, key: String, value: Variant, rebuild: bool = true) -> void:
	var rules: Array = _c()["rules"]
	if i < 0 or i >= rules.size():
		return
	var r: Dictionary = (rules[i] as Dictionary).duplicate()
	var eng := _engine()
	match key:
		"if":
			r["if"] = String(value)
			r["if_param"] = RuleEngine.default_param(eng.conditions.get(String(value), {}))
		"then":
			r["then"] = String(value)
			r["then_param"] = RuleEngine.default_param(eng.actions.get(String(value), {}))
		"not":
			r["not"] = bool(value)
		"if_param", "then_param":
			r[key] = float(value)
	var n := eng.normalize(r)
	if n.is_empty():
		return
	rules[i] = n
	_commit(rebuild and (key == "if" or key == "then"))


## Replaces the rules with a preset, truncated to the unlocked chip slots.
func apply_preset(preset_name: String) -> void:
	var p := CompanionData.preset(preset_name)
	if p.is_empty():
		return
	var c := _c()
	var out: Array = []
	for r in p.get("rules", []):
		var n := _engine().normalize(r)
		if not n.is_empty():
			out.append(n)
	var total := out.size()
	out = out.slice(0, int(c["slots"]))
	c["rules"] = out
	_status("%s loaded%s." % [preset_name, "" if out.size() == total else " (first %d of %d rules: buy chip slots for the rest)" % [out.size(), total]])
	_commit()
