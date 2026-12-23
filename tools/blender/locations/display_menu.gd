extends MenuButton
## Use the existing Settings code. All values live only in this review session.
signal preset_changed

const FONT := preload("res://art/barlow/BarlowCondensed-SemiBold.ttf")
const RESOLUTION := 10
const FILTER := 20


static func add_arrow(button: MenuButton, color: Color) -> void:
	# The packaged font has no triangle glyph and Windows fallback fonts vary.
	var bitmap := Image.create_empty(14, 8, false, Image.FORMAT_RGBA8)
	for y in 7:
		for x in range(y, 14 - y):
			bitmap.set_pixel(x, y, color)
	button.icon = ImageTexture.create_from_image(bitmap)
	button.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	add_arrow(self, Color.WHITE)
	tooltip_text = "Quality, resolution and edge smoothing"
	add_theme_font_override("font", FONT)
	add_theme_font_size_override("font_size", 22)
	var menu := get_popup()
	menu.add_theme_font_override("font", FONT)
	menu.add_theme_font_size_override("font_size", 20)
	menu.about_to_popup.connect(populate)
	menu.id_pressed.connect(choose)
	get_window().size_changed.connect(refresh)
	refresh()


func refresh() -> void:
	var size := Vector2i((Vector2(get_window().size) * get_window().scaling_3d_scale).round())
	text = " %s   %d × %d " % [Settings.POSTFX_LEVELS[int(Settings.get_value("postfx"))], size.x, size.y]


func _choices(heading: String, labels: Array[String], active: int, base: int) -> void:
	var menu := get_popup()
	menu.add_separator(heading)
	for i in labels.size():
		menu.add_radio_check_item(labels[i], base + i)
		menu.set_item_checked(menu.item_count - 1, i == active)


func populate() -> void:
	get_popup().clear()
	_choices("Quality · reloads scene", Settings.POSTFX_LEVELS, int(Settings.get_value("postfx")), 0)
	_choices("Resolution", Settings.RESOLUTION_LABELS, int(Settings.get_value("resolution")), RESOLUTION)
	_choices("Edge smoothing", Settings.SCREEN_AA_LEVELS, int(Settings.get_value("screen_aa")), FILTER)


func choose(id: int) -> void:
	if id >= FILTER and id < FILTER + Settings.SCREEN_AA_LEVELS.size():
		Settings.set_value("screen_aa", id - FILTER, false)
	elif id >= RESOLUTION and id < RESOLUTION + Settings.RESOLUTIONS.size():
		Settings.set_value("resolution", id - RESOLUTION, false)
	elif id >= 0 and id < Settings.POSTFX_LEVELS.size():
		Settings.apply_preset(id, false)
		preset_changed.emit()
	refresh()
