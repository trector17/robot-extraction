extends Node3D
## The garage: pick a part for each slot from your stash, check the build
## budgets, then link in. The junkyard bot is always free to deploy.

var preview_root: Node3D
var slot_options: Dictionary = {}   # slot -> OptionButton
var stats_label: RichTextLabel
var stash_label: RichTextLabel
var report_label: Label
var message_label: Label
var deploy_button: Button


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_scene()
	_build_ui()
	_refresh_all()


# ------------------------------------------------------------------ 3D bay
func _build_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.07, 0.08, 0.1)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.4, 0.42, 0.5)
	env.ambient_light_energy = 0.5
	env.glow_enabled = true
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	RobotBuilder.add_box(self, Vector3(30, 0.2, 30), Vector3(0, -0.1, 0), Color(0.2, 0.21, 0.23))
	RobotBuilder.add_box(self, Vector3(30, 12, 0.3), Vector3(0, 6, -6), Color(0.16, 0.17, 0.2))
	RobotBuilder.add_cylinder(self, 2.2, 0.25, Vector3(0, 0.12, 0), Vector3.ZERO, Color(0.3, 0.32, 0.36))
	RobotBuilder.add_cylinder(self, 2.3, 0.05, Vector3(0, 0.02, 0), Vector3.ZERO, Color(1.0, 0.6, 0.15))

	var key := SpotLight3D.new()
	key.position = Vector3(2.5, 6, 4)
	key.look_at_from_position(key.position, Vector3(0, 1, 0))
	key.spot_range = 20
	key.spot_angle = 35
	key.light_energy = 6
	key.shadow_enabled = true
	add_child(key)
	var rim := OmniLight3D.new()
	rim.position = Vector3(-3, 3, -3)
	rim.light_color = Color(0.3, 0.7, 1.0)
	rim.light_energy = 2
	rim.omni_range = 10
	add_child(rim)

	var cam := Camera3D.new()
	cam.position = Vector3(0, 2.6, 6.8)
	add_child(cam)
	cam.look_at(Vector3(0, 1.1, 0))
	cam.current = true

	preview_root = Node3D.new()
	preview_root.position = Vector3(0, 0.25, 0)
	add_child(preview_root)


func _process(delta: float) -> void:
	if preview_root:
		preview_root.rotate_y(delta * 0.4)


func _rebuild_preview() -> void:
	for c in preview_root.get_children():
		c.queue_free()
	var holder := Node3D.new()
	preview_root.add_child(holder)
	RobotBuilder.build(holder, GameState.loadout, "player")


# ---------------------------------------------------------------------- UI
func _label(text: String, size: int, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	# Left: build panel
	var left := PanelContainer.new()
	left.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left.offset_right = 470
	layer.add_child(left)
	var lm := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		lm.add_theme_constant_override("margin_" + side, 16)
	left.add_child(lm)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	lm.add_child(lv)
	lv.add_child(_label("SCRAPLINE: GARAGE", 26, Color(1.0, 0.65, 0.2)))
	lv.add_child(_label("Link rig online. Build a bot, then link in to the Outer Yard.", 14, Color(0.75, 0.75, 0.8)))
	lv.add_child(HSeparator.new())

	for slot in PartDB.SLOTS:
		var row := HBoxContainer.new()
		var l := _label(PartDB.SLOT_LABELS[slot], 16)
		l.custom_minimum_size = Vector2(105, 0)
		row.add_child(l)
		var ob := OptionButton.new()
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ob.clip_text = true
		ob.item_selected.connect(_on_slot_selected.bind(slot))
		row.add_child(ob)
		lv.add_child(row)
		slot_options[slot] = ob

	lv.add_child(HSeparator.new())
	stats_label = RichTextLabel.new()
	stats_label.bbcode_enabled = true
	stats_label.fit_content = true
	stats_label.add_theme_font_size_override("normal_font_size", 15)
	lv.add_child(stats_label)

	message_label = _label("", 14, Color(1.0, 0.45, 0.35))
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	lv.add_child(message_label)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lv.add_child(spacer)

	var bay := Button.new()  # Salvage Bay overlay (scripts/loot/salvage_bay.gd)
	bay.text = "SALVAGE BAY"
	bay.custom_minimum_size = Vector2(0, 36)
	bay.pressed.connect(_open_salvage_bay)
	lv.add_child(bay)

	deploy_button = Button.new()
	deploy_button.text = "LINK IN: Deploy to Outer Yard"
	deploy_button.custom_minimum_size = Vector2(0, 48)
	deploy_button.add_theme_font_size_override("font_size", 18)
	deploy_button.pressed.connect(_on_deploy)
	lv.add_child(deploy_button)

	var junk := Button.new()
	junk.text = "Deploy free Junkyard Bot"
	junk.tooltip_text = "Free weak loadout (junk parts can't be lost, sold or stripped). Anything you salvage is kept if you extract."
	junk.custom_minimum_size = Vector2(0, 36)
	junk.pressed.connect(func() -> void: GameState.deploy(true))
	lv.add_child(junk)

	var reset := Button.new()
	reset.text = "Reset save (new pilot)"
	reset.pressed.connect(_on_reset)
	lv.add_child(reset)

	# Right: stash + last run
	var right := PanelContainer.new()
	right.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	right.offset_left = -400
	layer.add_child(right)
	var rm := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		rm.add_theme_constant_override("margin_" + side, 16)
	right.add_child(rm)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	rm.add_child(rv)
	rv.add_child(_label("LAST RUN", 18, Color(1.0, 0.65, 0.2)))
	report_label = _label("", 15)
	report_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	rv.add_child(report_label)
	rv.add_child(HSeparator.new())
	rv.add_child(_label("STASH", 18, Color(1.0, 0.65, 0.2)))
	stash_label = RichTextLabel.new()
	stash_label.bbcode_enabled = true
	stash_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stash_label.add_theme_font_size_override("normal_font_size", 14)
	rv.add_child(stash_label)

	var hint := _label("Tip: cutting weapons (Buzz Saw) detach parts intact. Bullets and lasers break them into scrap.", 13, Color(0.7, 0.7, 0.75))
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.offset_left = -330
	hint.offset_right = 330
	hint.offset_top = -40
	hint.offset_bottom = -16
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	layer.add_child(hint)


# ------------------------------------------------------------------ logic
func _refresh_all() -> void:
	for slot in PartDB.SLOTS:
		_populate_slot(slot)
	_refresh_stats()
	_refresh_stash()
	report_label.text = GameState.last_report
	_rebuild_preview()


func _populate_slot(slot: String) -> void:
	var ob: OptionButton = slot_options[slot]
	ob.clear()
	var stype: String = PartDB.SLOT_TYPES[slot]
	var current := String(GameState.loadout.get(slot, ""))
	var selected := -1
	if stype == "weapon":
		ob.add_item("(empty)")
		ob.set_item_metadata(0, "")
		if current == "":
			selected = 0
	var ids: Array = GameState.inventory.keys()
	ids.sort()
	for id in ids:
		var p := PartDB.get_part(String(id))
		if p.is_empty() or String(p["slot"]) != stype or GameState.owned(String(id)) <= 0:
			continue
		var idx := ob.item_count
		ob.add_item("%s  (x%d)" % [PartDB.part_name(String(id)), GameState.owned(String(id))])
		ob.set_item_metadata(idx, String(id))
		ob.set_item_tooltip(idx, PartDB.describe(String(id)))
		if String(id) == current:
			selected = idx
	ob.select(selected)


func _on_slot_selected(index: int, slot: String) -> void:
	var ob: OptionButton = slot_options[slot]
	var id := String(ob.get_item_metadata(index))
	var test := GameState.loadout.duplicate()
	test[slot] = id
	if id != "" and GameState.count_in_loadout(test, id) > GameState.owned(id):
		message_label.text = "You only own %d %s. Salvage more in the yard." % [GameState.owned(id), PartDB.part_name(id)]
		_populate_slot(slot)
		return
	message_label.text = ""
	GameState.loadout = test
	GameState.save_game()
	_refresh_stats()
	_refresh_stash()
	_rebuild_preview()


func _refresh_stats() -> void:
	var s := GameState.compute_stats(GameState.loadout)
	var lines: Array[String] = []
	var wcol := "lime" if s["over_steps"] == 0 else "orange"
	var wnote := "" if s["over_steps"] == 0 else "  OVERWEIGHT: speed x%.2f" % s["speed_mult"]
	lines.append("Weight   [color=%s]%d / %d[/color]%s" % [wcol, int(s["weight"]), int(s["capacity"]), wnote])
	var pcol := "lime" if s["power_draw"] <= s["power_output"] else "red"
	lines.append("Power    [color=%s]%d / %d[/color]" % [pcol, int(s["power_draw"]), int(s["power_output"])])
	lines.append("Cooling  %d heat/s" % int(s["cooling"]))
	lines.append("Speed    %.1f m/s" % float(s["speed"]))
	lines.append("Part HP  %d total" % int(s["total_hp"]))
	lines.append("Cargo    %d parts" % int(s["cargo"]))
	lines.append("Rating   %d" % int(s["rating"]))
	for slot in ["weapon_l", "weapon_r"]:
		var id := String(GameState.loadout.get(slot, ""))
		if id != "":
			var w := PartDB.get_part(id)
			lines.append("[color=gray]%s: %s %s, %d dmg x %.1f/s, %d heat/shot[/color]" % [
				PartDB.SLOT_LABELS[slot], w["kind"], w["dmg_type"], int(w["damage"]), float(w["fire_rate"]), int(w["heat"])])
	var errors: Array = s["errors"]
	if not GameState.loadout_fits_inventory(GameState.loadout):
		errors.append("Loadout uses parts you don't own.")
	for e in errors:
		lines.append("[color=red]%s[/color]" % e)
	stats_label.text = "\n".join(lines)
	deploy_button.disabled = errors.size() > 0


func _refresh_stash() -> void:
	var lines: Array[String] = ["Scrap: [color=yellow]%d[/color]    Runs: %d    Extracts: %d" % [GameState.scrap, GameState.runs, GameState.extracts], ""]
	var by_slot := {"chassis": [], "legs": [], "weapon": [], "core": []}
	for id in GameState.inventory:
		var p := PartDB.get_part(String(id))
		if p.is_empty() or GameState.owned(String(id)) <= 0:
			continue
		(by_slot[String(p["slot"])] as Array).append(String(id))
	for st in ["chassis", "legs", "weapon", "core"]:
		var ids: Array = by_slot[st]
		if ids.is_empty():
			continue
		ids.sort()
		lines.append("[b]%s[/b]" % st.capitalize())
		for id in ids:
			var eq := GameState.count_in_loadout(GameState.loadout, id)
			var eq_txt := "  [color=gray](%d equipped)[/color]" % eq if eq > 0 else ""
			lines.append("  x%d %s [%s]%s" % [GameState.owned(id), PartDB.part_name(id), PartDB.tier_name(id), eq_txt])
	stash_label.text = "\n".join(lines)


func _on_deploy() -> void:
	var s := GameState.compute_stats(GameState.loadout)
	if (s["errors"] as Array).size() > 0 or not GameState.loadout_fits_inventory(GameState.loadout):
		message_label.text = "Build can't deploy yet. Fix the red items above."
		return
	GameState.deploy(false)


func _open_salvage_bay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	var bay := SalvageBay.new()
	bay.closed.connect(func() -> void:
		layer.queue_free()
		_refresh_all())
	layer.add_child(bay)


func _on_reset() -> void:
	GameState.new_game()
	message_label.text = "Save reset. Starter parts restored."
	_refresh_all()
