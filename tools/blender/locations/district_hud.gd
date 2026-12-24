extends CanvasLayer
## Two slim strips on the review's 1600 x 900 canvas. Keep the center clear.
signal action(key: Key)
signal jump(index: int)
signal quality_changed

const Display := preload("res://review/display_menu.gd")
const Meter := preload("res://review/field_performance.gd")
const HEAVY := preload("res://art/barlow/BarlowCondensed-Black.ttf")
const TEXT := preload("res://art/barlow/BarlowCondensed-SemiBold.ttf")
const PAPER := Color("fcf8eb")
const AMBER := Color("ffc158")
const MINT := Color("8ae3cf")
const INK := Color("101a21")
const SHADE := Color("0b141cef")

var display := Display.new()
var meter := Meter.new()
var buttons := {}
var code := Label.new()
var title := MenuButton.new()
var inventory := Label.new()
var hint := Label.new()
var strip := ProgressBar.new()
var _root := Control.new()
var _bars := []
var _view_count := 0


func _box(tint: Color, x: int = 11, y: int = 6) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = tint
	box.set_corner_radius_all(4)
	box.set_content_margin_all(y)
	box.content_margin_left = x
	box.content_margin_right = x
	return box


func _panel(right: bool, bottom: bool) -> HBoxContainer:
	var panel := PanelContainer.new()
	_root.add_child(panel)
	var style := _box(SHADE, 11, 9)
	if not right and not bottom:
		style.border_width_left = 4
		style.border_color = AMBER
	panel.add_theme_stylebox_override("panel", style)
	var at := Vector2(1 if right else 0, 1 if bottom else 0)
	panel.anchor_left = at.x
	panel.anchor_right = at.x
	panel.anchor_top = at.y
	panel.anchor_bottom = at.y
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN if right else Control.GROW_DIRECTION_END
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN if bottom else Control.GROW_DIRECTION_END
	panel.offset_left = -28 if right else 28
	panel.offset_right = panel.offset_left
	panel.offset_top = -24 if bottom else 24
	panel.offset_bottom = panel.offset_top
	var row := HBoxContainer.new()
	panel.add_child(row)
	row.add_theme_constant_override("separation", 6)
	_bars.append(panel)
	return row


func _label(label: Label, size: int, color: Color) -> void:
	label.add_theme_font_override("font", TEXT)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)


func _button(row: HBoxContainer, key: Key, label: String, explanation: String = "") -> void:
	var button := Button.new()
	row.add_child(button)
	buttons[key] = button
	button.text = label
	button.tooltip_text = explanation
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", TEXT)
	button.add_theme_font_size_override("font_size", 22)
	for state in ["hover", "pressed"]:
		button.add_theme_stylebox_override(state, _box(PAPER))
		button.add_theme_color_override("font_" + state + "_color", INK)
	button.pressed.connect(action.emit.bind(key))


func setup(areas: Array, has_palettes: bool) -> void:
	add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var left := _panel(false, false)
	left.add_child(code)
	_label(code, 20, AMBER)
	left.add_child(title)
	title.focus_mode = Control.FOCUS_NONE
	title.add_theme_font_override("font", HEAVY)
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", PAPER)
	title.tooltip_text = "Jump to any district"
	Display.add_arrow(title, AMBER)
	var menu := title.get_popup()
	menu.add_theme_font_override("font", TEXT)
	menu.add_theme_font_size_override("font_size", 23)
	for i in areas.size():
		_view_count = maxi(_view_count, areas[i].views.size())
		menu.add_item("  %02d     %s   " % [i + 1, areas[i].name], i)
	menu.id_pressed.connect(jump.emit)
	_button(left, KEY_PAGEUP, "<", "Previous district   /   Shift + Tab")
	_button(left, KEY_PAGEDOWN, "Tab   >", "Next district")
	var right := _panel(true, false)
	_button(right, KEY_SPACE, "", "Compare the same camera and clock")
	_button(right, KEY_T, "", "Switch time of day")
	_button(right, KEY_V, "", "Toggle local work lights")
	right.add_child(display)
	display.preset_changed.connect(quality_changed.emit)
	var views := _panel(false, true)
	for i in _view_count:
		_button(views, KEY_1 + i, "")
	_button(views, KEY_K, "K   Tour", "Start a continuous tour here, or leave it at this frame")
	_button(views, KEY_P, "")
	var tools := _panel(true, true)
	if has_palettes:
		_button(tools, KEY_C, "", "Cycle Rustfield paint palettes. Source shows the unmodified models.")
		buttons[KEY_C].custom_minimum_size.x = 176
	_button(tools, KEY_L, "", "Cycle distance settings for the proposed artwork")
	_button(tools, KEY_M, "M   Stats", "Measure the whole frame, including the original scene")
	_button(tools, KEY_H, "H   Hide")
	for label in [hint, inventory]:
		_root.add_child(label)
		_label(label, 20, PAPER)
		label.add_theme_color_override("font_shadow_color", Color.BLACK)
		label.add_theme_constant_override("shadow_outline_size", 5)
		label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
		label.offset_left = 31
		label.offset_top = -119
	inventory.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	inventory.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	inventory.offset_right = -31
	inventory.offset_top = -119
	_root.add_child(strip)
	strip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	strip.offset_top = -5
	strip.show_percentage = false
	strip.max_value = 1.0
	strip.step = 0.0
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_theme_stylebox_override("background", _box(SHADE, 0, 0))
	strip.add_theme_stylebox_override("fill", _box(AMBER, 0, 0))
	_root.add_child(meter)


func refresh(viewer: Node) -> void:
	var i: int = viewer.index
	var area: Dictionary = viewer.host.areas[i]
	var stats: Dictionary = viewer.assets.areas[area.id]
	code.text = " %s    %02d / %02d" % [viewer.site.to_upper(), i + 1, viewer.host.areas.size()]
	title.text = area.name.to_upper() + " "
	for j in _view_count:
		var button: Button = buttons[KEY_1 + j]
		button.visible = j < area.views.size()
		if button.visible:
			button.text = "%d   %s" % [j + 1, area.views[j].name]
	buttons[KEY_SPACE].text = "Space   " + ("Proposed" if viewer.proposed else "Original")
	buttons[KEY_T].text = "T   " + ("Night" if viewer.night else "Day")
	buttons[KEY_V].text = "V   Lights " + ("on" if viewer.lights.visible else "off")
	if buttons.has(KEY_C):
		buttons[KEY_C].text = "C   Palette   " + viewer.palette.capitalize()
	buttons[KEY_P].visible = viewer.touring or viewer.host.has_method("seek")
	buttons[KEY_P].text = "P   Play" if viewer.paused else "P   Pause"
	buttons[KEY_L].text = "L   " + viewer.assets.MODES[viewer.assets.mode].capitalize()
	strip.visible = viewer.touring
	hint.text = "Right-drag   Look     /     Wheel   Zoom     /     WASD   Move     /     Q E   Height     /     R   Reset     /     F   Fullscreen     /     Esc   Exit"
	if viewer.touring:
		hint.text = "Tour    /    P   Play or pause     /     Left and right   Step     /     Home   Restart shot     /     K   Leave tour"
	if not viewer.proposed:
		hint.text = "Space   Return to proposed artwork     /     Camera and clock held during comparison"
	var tier := maxi(0, viewer.assets.mode - 1)
	inventory.text = "%d placements    /    %d models    /    %d triangles at %s detail" % [
		stats.placements, stats.models.size(), stats.triangles[tier], viewer.assets.MODES[tier + 1]] if viewer.proposed else "Original location"
	if not viewer.missing.is_empty():
		inventory.text = "Partial study    /    " + inventory.text
	var selected := [KEY_K if viewer.touring else (KEY_1 + viewer.view if not viewer.free_camera else 0)]
	if meter.visible:
		selected.append(KEY_M)
	for key in buttons:
		var b: Button = buttons[key]
		b.disabled = (key in [KEY_V, KEY_C, KEY_L, KEY_K, KEY_P] and not viewer.proposed) or (key == KEY_V and not stats.placements)
		var tint := AMBER if key in selected else Color("24343f")
		if key == KEY_SPACE:
			tint = MINT if viewer.proposed else PAPER
		b.add_theme_color_override("font_color", PAPER if tint == Color("24343f") else INK)
		b.add_theme_stylebox_override("normal", _box(tint))


func fits() -> bool:
	for j in [0, 2]:
		if _bars[j].get_combined_minimum_size().x + _bars[j + 1].get_combined_minimum_size().x > 1520:
			return false
	return hint.get_combined_minimum_size().x + inventory.get_combined_minimum_size().x <= 1520
