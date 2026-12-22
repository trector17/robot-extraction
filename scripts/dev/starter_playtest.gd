extends Control
## Optional entry point for starter art playtests. Uses the actual bay and
## range, without equipping, granting or consuming anything in a pilot save.

const BayView := preload("res://scripts/garage/bay_view.gd")
const PilotCamera := preload("res://scripts/input/pilot_camera.gd")
const Style := preload("res://scripts/garage/garage_style.gd")

var lane: FiringRangeWorld
var _previous_drone_view: bool


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	theme = Style.theme()
	var bay := BayView.new()
	add_child(bay)
	bay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bay.frame_starter()
	bay.rebuild(PartDB.starter_loadout)

	var plaque := PanelContainer.new()
	var backdrop := Style.box(Color("09131be6"), Style.ACCENT, 0, 0, 20)
	backdrop.border_width_left = 4
	plaque.add_theme_stylebox_override("panel", backdrop)
	plaque.position = Vector2(38, 33)
	add_child(plaque)
	var title := VBoxContainer.new()
	title.add_theme_constant_override("separation", -6)
	var kicker := Style.label("SCRAPLINE    /    PHASE 01", 22, Style.ACCENT)
	kicker.add_theme_font_override("font", Style.CONDENSED)
	title.add_child(kicker)
	var heading := Style.label(PartDB.part_name(PartDB.starter_loadout.chassis).to_upper(), 66)
	heading.add_theme_font_override("font", Style.HEADLINE)
	title.add_child(heading)
	for label in [kicker, heading]:
		label.add_theme_color_override("font_outline_color", Color("09131be0"))
		label.add_theme_constant_override("outline_size", 6)
	plaque.add_child(title)

	var bar := PanelContainer.new()
	add_child(bar)
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -98
	var panel := Style.box(Color("0a131bf2"), Style.BORDER, 0, 0, 0)
	panel.border_width_top = 2
	panel.content_margin_left = 46
	panel.content_margin_right = 46
	bar.add_theme_stylebox_override("panel", panel)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 18)
	bar.add_child(actions)
	var hint := Style.label("Drag to rotate     /     Scroll to zoom", 24, Color("c7d5dc"))
	hint.add_theme_font_override("font", Style.CONDENSED)
	hint.size_flags_horizontal = SIZE_EXPAND_FILL
	actions.add_child(hint)
	var menu := Style.button("FULL GAME", 24)
	var drive := Style.accent_button("TEST DRIVE", 24)
	for button in [menu, drive]:
		button.focus_mode = FOCUS_ALL
		button.size_flags_vertical = SIZE_SHRINK_CENTER
		button.custom_minimum_size = Vector2(210, 56)
		button.add_theme_font_override("font", Style.CONDENSED)
		actions.add_child(button)
	drive.add_theme_color_override("font_focus_color", Color("15100c"))
	drive.grab_focus()
	menu.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/launch.tscn"))
	drive.pressed.connect(_drive)


func _drive() -> void:
	if lane:
		return
	for child in get_children():
		child.queue_free()
	_previous_drone_view = PilotCamera.drone_view
	PilotCamera.drone_view = true
	lane = FiringRangeWorld.new()
	lane.preview_loadout = PartDB.starter_loadout
	add_child(lane)
	lane.hud.objective_text = "TEST DRIVE    ·    V changes view. Fire with left and right mouse. Backspace returns to inspection."
	GameState.scene_change_requested.connect(_return_to_bay, CONNECT_ONE_SHOT)


func _unhandled_key_input(event: InputEvent) -> void:
	if lane and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_BACKSPACE:
		get_viewport().set_input_as_handled()
		_return_to_bay("hub")


func _return_to_bay(_scene: String) -> void:
	get_tree().change_scene_to_file(scene_file_path)


func _exit_tree() -> void:
	if lane != null:
		PilotCamera.drone_view = _previous_drone_view
