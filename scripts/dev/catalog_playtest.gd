extends Control
## Optional Parts Lab entry point. Fit catalog IDs into a private rig and
## take it to the real firing range. No part grants or pilot save edits.

const Style := preload("res://scripts/garage/garage_style.gd")
const Picker := preload("res://scripts/dev/catalog_picker.gd")
const Bay := preload("res://scripts/dev/catalog_bay.gd")
const Presets := preload("res://scripts/dev/catalog_presets.gd")
const PilotCamera := preload("res://scripts/input/pilot_camera.gd")
const MUTED := Picker.MUTED

var lane: FiringRangeWorld
var picker := Picker.new()
var bay := Bay.new()
var build := {}
var preset := 1
var single := false
var focused := false
var _helper := "comp_shell_tinker"
var _previous_drone_view: bool
var _details_enabled: bool
var _desk := HBoxContainer.new()
var _canvas := Control.new()
var _bars: Array[Control] = []
var _presets := OptionButton.new()
var _single: Button
var _whole: Button
var _spin: Button
var _drive: Button
var _reset: Button
var _actuate: Button
var _title: Label
var _section: Label
var _description: Label
var _weight: Label
var _power: Label
var _status: Label
var _metrics: HBoxContainer


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_desk.theme = Style.theme()
	_desk.add_theme_constant_override("separation", 0)
	add_child(_desk)
	_desk.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_desk.add_child(picker)
	picker.slot_changed.connect(show_slot)
	picker.picked.connect(fit_part)
	_bars.append(picker)
	var stage := VBoxContainer.new()
	stage.size_flags_horizontal = SIZE_EXPAND_FILL
	stage.add_theme_constant_override("separation", 0)
	_desk.add_child(stage)
	_toolbar(stage)
	_canvas.size_flags_vertical = SIZE_EXPAND_FILL
	stage.add_child(_canvas)
	_canvas.add_child(bay)
	_canvas.resized.connect(_size_bay)
	get_tree().root.size_changed.connect(_size_bay)
	_view_controls(stage)
	_readout(stage)
	_details_enabled = PostFX.detail_textures()
	Settings.changed.connect(_quality)
	load_preset(preset)


func _quality(key: String) -> void:
	if key in ["gfx_preset", "postfx", "*"] and _details_enabled != PostFX.detail_textures():
		_details_enabled = PostFX.detail_textures()
		_refresh()


func _size_bay() -> void:
	# The canvas uses a virtual 1600x900 layout. Render the SubViewport
	# at the actual display pixel count even on a 1440p or 4K screen.
	if not _canvas.is_visible_in_tree() or _canvas.size.y <= 0:
		return
	var ratio := Vector2(get_window().size) / get_viewport_rect().size
	var pixels := (_canvas.size * ratio.max(Vector2.ONE)).round()
	bay.size = pixels
	bay.scale = _canvas.size / pixels


func _bar(parent: VBoxContainer, fill: Color, padding: int, gap: int) -> HBoxContainer:
	var box := PanelContainer.new()
	var skin := Style.box(fill, Style.BORDER, 0, 0, padding)
	skin.border_width_top = 1
	skin.content_margin_left = 24
	skin.content_margin_right = 24
	box.add_theme_stylebox_override("panel", skin)
	parent.add_child(box)
	_bars.append(box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", gap)
	box.add_child(row)
	return row


func _toolbar(parent: VBoxContainer) -> void:
	var row := _bar(parent, Picker.DECK, 18, 8)
	row.add_child(_label("PRESET", 18, MUTED))
	_button(row, "‹", 40, _step.bind(-1), 26).tooltip_text = "Previous build  ["
	_presets.fit_to_longest_item = false
	_presets.custom_minimum_size = Vector2(236, 42)
	_presets.size_flags_vertical = SIZE_SHRINK_CENTER
	_presets.add_theme_font_override("font", Style.CONDENSED)
	_presets.add_theme_font_size_override("font_size", 22)
	_presets.get_popup().add_theme_font_override("font", Style.CONDENSED)
	_presets.get_popup().add_theme_font_size_override("font_size", 20)
	for i in Presets.BUILDS.size():
		_presets.add_item("%02d    %s" % [i + 1, PartDB.part_name(Presets.BUILDS[i][0])])
	_presets.item_selected.connect(load_preset)
	row.add_child(_presets)
	_button(row, "›", 40, _step.bind(1), 26).tooltip_text = "Next build  ]"
	_reset = _button(row, "Restore", 84, _restore)
	_reset.tooltip_text = "Restore all seven parts of this preset"
	_spacer(row)
	_whole = _button(row, "Whole robot", 116, show_single.bind(false))
	_single = _button(row, "Part only", 105, show_single.bind(true))
	_spacer(row)
	_button(row, "FULL GAME", 124, _full_game).tooltip_text = "Open the main menu. Restart to return here."


func _view_controls(parent: VBoxContainer) -> void:
	var row := _bar(parent, Color("101922"), 9, 10)
	var hint := _label("Drag to rotate     /     Right-drag to pan     /     Scroll to zoom", 18, MUTED)
	hint.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(hint)
	_actuate = _button(row, "Cycle action", 114, _animate_weapon, 18)
	_spin = _button(row, "Auto spin", 98, _toggle_spin, 18)
	_button(row, "Reset view", 103, bay.reset_view, 18)
	_button(row, "Hide UI   [F]", 106, _toggle_focus, 18)


func _readout(parent: VBoxContainer) -> void:
	var row := _bar(parent, Picker.DECK, 19, 22)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", -2)
	info.size_flags_horizontal = SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(info)
	_section = _label("", 18, Style.ACCENT)
	info.add_child(_section)
	_title = _label("", 42)
	_title.add_theme_font_override("font", Style.HEADLINE)
	info.add_child(_title)
	_description = Style.label("", 17, MUTED)
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_description.custom_minimum_size.y = 50
	info.add_child(_description)
	var totals := VBoxContainer.new()
	totals.custom_minimum_size.x = 255
	totals.size_flags_vertical = SIZE_SHRINK_CENTER
	totals.add_theme_constant_override("separation", 4)
	row.add_child(totals)
	_metrics = HBoxContainer.new()
	_metrics.add_theme_constant_override("separation", 22)
	totals.add_child(_metrics)
	_weight = _value("WEIGHT")
	_power = _value("POWER")
	_status = _label("", 17, Style.GOOD)
	totals.add_child(_status)
	_drive = Style.accent_button("TEST DRIVE", 26)
	_drive.custom_minimum_size = Vector2(206, 61)
	_drive.size_flags_vertical = SIZE_SHRINK_CENTER
	_drive.pressed.connect(_drive_or_return)
	row.add_child(_drive)


func _value(key: String) -> Label:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", -2)
	column.custom_minimum_size.x = 112
	_metrics.add_child(column)
	column.add_child(_label(key, 17, MUTED))
	var number := _label("", 26)
	column.add_child(number)
	return number


static func _label(text: String, px: int, color: Color = Style.TEXT) -> Label:
	var label := Style.label(text, px, color)
	label.add_theme_font_override("font", Style.CONDENSED)
	return label


static func _spacer(row: HBoxContainer) -> void:
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(spacer)


static func _button(row: HBoxContainer, text: String, width: int, action: Callable, px: int = 20) -> Button:
	var b := Style.button(text, px)
	b.custom_minimum_size = Vector2(width, 42 if px >= 20 else 34)
	b.size_flags_vertical = SIZE_SHRINK_CENTER
	b.pressed.connect(action)
	row.add_child(b)
	return b


func _step(direction: int) -> void:
	load_preset(preset + direction)


func _restore() -> void:
	load_preset(preset)


func load_preset(index: int) -> void:
	preset = posmod(index, Presets.BUILDS.size())
	_presets.select(preset)
	build = Presets.rig(preset)
	single = false
	show_slot("chassis")


func show_slot(key: String) -> void:
	if key == "chip":
		single = true
	elif picker.slot == "chip":
		single = false
	picker.show_slot(key, _helper if key == "companion" else build[key])
	_refresh()


func fit_part(id: String) -> void:
	if not picker.entries.has(id):
		return
	if picker.slot == "companion":
		_helper = id
	else:
		build[picker.slot] = id
	picker.select(id)
	_refresh()


func show_single(on: bool) -> void:
	if single != on:
		single = on
		_refresh()


func _refresh() -> void:
	var id := picker.fitted
	var part := PartDB.get_part(id)
	var helper := picker.slot == "companion"
	var rig := Presets.companion(id) if helper else build
	var slot: String = part.slot if helper else picker.slot
	if helper and slot == "weapon":
		slot = "weapon_l"
	bay.present(rig, slot, id if single else "")
	Picker.activate(_single, single)
	Picker.activate(_whole, not single)
	_reset.disabled = build == Presets.rig(preset)
	_actuate.visible = single and part.slot == "weapon" and bay.has_action()
	_drive.text = "BACK TO ROBOT" if helper else "TEST DRIVE"
	_metrics.visible = not helper
	_title.text = String(part.name).to_upper()
	var section := "HELPER   /   " + Style.type_label(part.slot) if helper else String(PartDB.SLOT_LABELS[slot])
	if part.has("family"):
		section += "   /   " + PartDB.family_name(part.family)
	if slot == "chip":
		section += "   /   INTERNAL"
	_section.text = (PartDB.tier_name(id) + "    /    " + section).to_upper()
	_section.add_theme_color_override("font_color", Style.tier_color(int(part.tier)))
	_description.text = _describe(part)
	if helper:
		_status.text = "Companion preview only"
		_status.add_theme_color_override("font_color", MUTED)
		return
	var stats := GameState.compute_stats(build)
	var over := int(stats.over_steps) > 0
	var weak := not (stats.errors as Array).is_empty()
	_weight.text = "%s / %s" % [Style.fmt_num(stats.weight), String.num(stats.capacity, 2)]
	_power.text = "%s / %s" % [Style.fmt_num(stats.power_draw), Style.fmt_num(stats.power_output)]
	_weight.add_theme_color_override("font_color", Style.WARN if over else Style.TEXT)
	_power.add_theme_color_override("font_color", Style.BAD if weak else Style.TEXT)
	_status.text = "Ready for the range"
	if weak:
		_status.text = "Range only   /   Needs more power"
	elif over:
		_status.text = "Heavy load   /   %d%% speed" % roundi(float(stats.speed_mult) * 100.0)
	_status.add_theme_color_override("font_color", Style.BAD if weak else (Style.WARN if over else Style.GOOD))


static func _describe(part: Dictionary) -> String:
	if part.has("desc"):
		return String(part.desc)
	var bits: Array[String] = []
	if part.has("health") and not part.get("companion_only", false):
		bits.append("%d HP" % int(part.health))
	match part.slot:
		"chassis":
			bits.append("%d cargo slots" % int(part.get("cargo", 0)))
			bits.append("%d base capacity" % int(part.capacity))
		"legs":
			bits.append("%s m/s base speed" % Style.fmt_num(part.speed))
		"weapon":
			bits.append("%d %s damage" % [part.damage, part.dmg_type])
			bits.append("%s attacks per second" % Style.fmt_num(part.fire_rate))
		"core":
			bits.append("%d power output" % part.output)
			bits.append("%s cooling" % Style.fmt_num(part.cooling))
	if part.has("mods"):
		bits.append(BuildStats.describe_mods(part.mods))
	return "   ·   ".join(bits)


func _toggle_focus() -> void:
	focused = not focused
	picker.search.release_focus()
	for bar in _bars:
		bar.visible = not focused


func _toggle_spin() -> void:
	bay.toggle_spin()
	Picker.activate(_spin, bay.spinning)


func _animate_weapon() -> void:
	for node in bay.robot_holder.find_children("*", "RobotAnim", true, false):
		var anim := node as RobotAnim
		anim._cycle_weapon("Detail", Vector3.ZERO, Vector3.ZERO)


func _drive_or_return() -> void:
	if lane:
		return
	if picker.slot == "companion":
		single = false
		show_slot("chassis")
		return
	picker.search.release_focus()
	_previous_drone_view = PilotCamera.drone_view
	PilotCamera.drone_view = true
	_desk.hide()
	_desk.process_mode = PROCESS_MODE_DISABLED
	lane = FiringRangeWorld.new()
	lane.preview_loadout = build.duplicate()
	add_child(lane)
	lane.hud.objective_text = "TEST DRIVE    ·    V changes view. Fire with left and right mouse. Backspace returns to Parts Lab."
	GameState.scene_change_requested.connect(_back)


func _back(_scene: String = "") -> void:
	if not lane:
		return
	GameState.scene_change_requested.disconnect(_back)
	lane.run_over = true
	lane.player.controls_enabled = false
	lane.player.release_all_weapons()
	lane.queue_free()
	lane = null
	PilotCamera.drone_view = _previous_drone_view
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_desk.process_mode = PROCESS_MODE_INHERIT
	_desk.show()
	_size_bay()


func _full_game() -> void:
	get_tree().change_scene_to_file("res://scenes/launch.tscn")


func _exit_tree() -> void:
	if lane:
		PilotCamera.drone_view = _previous_drone_view


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or PauseMenu.is_open:
		return
	if lane:
		if event.keycode == KEY_BACKSPACE:
			get_viewport().set_input_as_handled()
			_back()
		return
	if picker.search.has_focus():
		if event.keycode == KEY_ESCAPE:
			picker.search.release_focus()
			get_viewport().set_input_as_handled()
		return
	match event.keycode:
		KEY_F:
			_toggle_focus()
		KEY_ESCAPE:
			if not focused:
				return
			_toggle_focus()
		KEY_R:
			bay.reset_view()
		KEY_I:
			show_single(not single)
		KEY_T:
			_drive_or_return()
		KEY_BRACKETLEFT:
			_step(-1)
		KEY_BRACKETRIGHT:
			_step(1)
		_:
			return
	get_viewport().set_input_as_handled()
