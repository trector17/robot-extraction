extends PanelContainer
## Filterable Parts Lab rack. The single thumbnail sheet keeps all 240
## high detail PackedScenes out of memory until a part is actually fitted.

signal slot_changed(key: String)
signal picked(id: String)

const Style := preload("res://scripts/garage/garage_style.gd")
const PORTRAITS := preload("res://art/robots/catalog/portraits.webp")
const MANIFEST := "res://data/catalog_portraits.json"
const TABS := {
	"chassis": "Hull", "head": "Head", "legs": "Drive", "core": "Core",
	"weapon_l": "Left arm", "weapon_r": "Right arm", "chip": "AI chip", "companion": "Helper",
}
const FOCUS := Color("ffad3e")
const DECK := Color("0c141c")
const SECTION := Color("15212c")
const MUTED := Color("a3b6c4")

var slot := "chassis"
var fitted := ""
var entries := {}
var portraits: Dictionary
var search := LineEdit.new()
var tier := OptionButton.new()

var _tabs := {}
var _count: Label
var _scroll := ScrollContainer.new()
var _list: VBoxContainer
var _ids: Array[String] = []
var _seek := false


func _ready() -> void:
	portraits = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	custom_minimum_size.x = 426
	var backdrop := Style.box(DECK, Style.BORDER, 0, 0, 20)
	backdrop.border_width_right = 1
	backdrop.content_margin_bottom = 8
	add_theme_stylebox_override("panel", backdrop)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 11)
	add_child(stack)
	var heading := HBoxContainer.new()
	var title := _label("PARTS LAB", 48)
	title.add_theme_font_override("font", Style.HEADLINE)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.add_child(title)
	var summary := VBoxContainer.new()
	summary.add_theme_constant_override("separation", 0)
	summary.size_flags_vertical = SIZE_SHRINK_CENTER
	summary.add_child(_label("SCRAPLINE   /   FOUNDRY", 16, FOCUS))
	summary.add_child(_label("%d  MODELS" % PartDB.parts.size(), 18, MUTED))
	heading.add_child(summary)
	stack.add_child(heading)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	stack.add_child(grid)
	for key in TABS:
		var button := Style.button(TABS[key], 20)
		button.custom_minimum_size = Vector2(90, 42)
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.pressed.connect(slot_changed.emit.bind(key))
		_tabs[key] = button
		grid.add_child(button)
	var filters := HBoxContainer.new()
	stack.add_child(filters)
	search.placeholder_text = "Search this slot"
	search.size_flags_horizontal = SIZE_EXPAND_FILL
	search.custom_minimum_size.y = 40
	search.clear_button_enabled = true
	search.add_theme_font_size_override("font_size", 17)
	search.add_theme_color_override("font_placeholder_color", MUTED)
	search.text_changed.connect(func(_value: String) -> void: _filter())
	search.text_submitted.connect(_pick_first)
	filters.add_child(search)
	tier.add_item("All tiers")
	for label in PartDB.TIER_NAMES:
		tier.add_item(label)
	tier.custom_minimum_size.x = 133
	tier.add_theme_font_override("font", Style.CONDENSED)
	tier.add_theme_font_size_override("font_size", 19)
	tier.item_selected.connect(func(_value: int) -> void: _filter())
	filters.add_child(tier)
	_count = _label("", 17, MUTED)
	stack.add_child(_count)
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.get_v_scroll_bar().custom_minimum_size.x = 9
	_scroll.get_v_scroll_bar().changed.connect(_reveal, CONNECT_DEFERRED)
	stack.add_child(_scroll)


static func ids_for(key: String) -> Array[String]:
	var ids: Array[String] = []
	if key == "companion":
		for kind in PartDB.PART_TYPES:
			for id in PartDB.ids_of_type(kind):
				if PartDB.get_part(id).get("companion_only", false):
					ids.append(id)
	else:
		for id in PartDB.ids_of_type(PartDB.SLOT_TYPES[key]):
			if not PartDB.get_part(id).get("companion_only", false):
				ids.append(id)
	return ids


func show_slot(key: String, id: String) -> void:
	slot = key
	fitted = id
	for other in _tabs:
		activate(_tabs[other], other == key)
	_ids = ids_for(key)
	search.clear()
	search.release_focus()
	tier.select(0)
	_filter()
	_seek = true


func _reveal() -> void:
	# Layout and scrollbar range are updated separately. Wait for both
	# before centering a card in a list longer than the previous one.
	if not _seek or not entries.has(fitted) or not is_visible_in_tree():
		return
	var card: Control = entries[fitted]
	var bottom := card.position.y + card.size.y
	if card.size.y == 0 or _scroll.get_v_scroll_bar().max_value < bottom:
		return
	_scroll.scroll_vertical = roundi(card.position.y - (_scroll.size.y - card.size.y) * 0.5)
	_seek = false


func select(id: String) -> void:
	if entries.has(fitted):
		_mark(entries[fitted], false)
	fitted = id
	if entries.has(id):
		_mark(entries[id], true)
	search.release_focus()


func _pick_first(_value: String) -> void:
	if entries.size():
		picked.emit(entries.keys()[0])
		_seek = true
		_reveal()


func _filter() -> void:
	_seek = false
	entries.clear()
	if _list:
		_scroll.remove_child(_list)
		_list.queue_free()
	_list = VBoxContainer.new()
	_list.sort_children.connect(_reveal, CONNECT_DEFERRED)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 5)
	_scroll.add_child(_list)
	var query := search.text.strip_edges().to_lower()
	for id in _ids:
		var part := PartDB.get_part(id)
		if tier.selected > 0 and int(part.tier) != tier.selected - 1:
			continue
		var words := "%s %s %s %s" % [part.name, PartDB.family_name(part.get("family", "")), part.get("kind", ""), part.get("model", "")]
		if not query.is_empty() and not words.to_lower().contains(query):
			continue
		var row := _card(id)
		entries[id] = row
		_list.add_child(row)
	_count.text = "%s     /     %d OF %d" % [String(TABS[slot]).to_upper(), entries.size(), _ids.size()]
	_scroll.scroll_vertical = 0
	_scroll.queue_sort()
	if entries.is_empty():
		var clear := Style.button("No matches    /    Clear filters", 21)
		clear.pressed.connect(show_slot.bind(slot, fitted))
		_list.add_child(clear)


func _card(id: String) -> Button:
	var part := PartDB.get_part(id)
	var color := Style.tier_color(int(part.tier))
	var card := Style.button("")
	card.custom_minimum_size.y = 66
	card.pressed.connect(picked.emit.bind(id))
	card.add_theme_stylebox_override("hover", Style.box(Color("233442"), Color("647c8a"), 1, 2, 0))
	card.set_meta("color", color)
	_mark(card, id == fitted)
	var row := HBoxContainer.new()
	row.mouse_filter = MOUSE_FILTER_IGNORE
	card.add_child(row)
	row.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	row.offset_left = 9
	row.offset_right = -12
	row.add_theme_constant_override("separation", 13)
	var thumb := TextureRect.new()
	thumb.mouse_filter = MOUSE_FILTER_IGNORE
	thumb.custom_minimum_size = Vector2(87, 60)
	thumb.size_flags_vertical = SIZE_SHRINK_CENTER
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	if portraits.has(id):
		var region: Array = portraits[id]
		var sprite := AtlasTexture.new()
		sprite.atlas = PORTRAITS
		sprite.region = Rect2(region[0], region[1], region[2], region[3])
		sprite.filter_clip = true
		thumb.texture = sprite
	row.add_child(thumb)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = SIZE_EXPAND_FILL
	text.mouse_filter = MOUSE_FILTER_IGNORE
	text.add_theme_constant_override("separation", -1)
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(text)
	var label := _label(part.name, 23)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.add_child(label)
	var kind := String(part.get("kind", "")).capitalize()
	if slot == "companion":
		kind = Style.type_label(part.slot)
	var caption := PartDB.tier_name(id).to_upper()
	if kind != "":
		caption += "    /    " + kind.to_upper()
	text.add_child(_label(caption, 16, color))
	return card


static func _mark(card: Button, active: bool) -> void:
	var sb := Style.box(Color("34281b") if active else SECTION, FOCUS if active else card.get_meta("color"), 1 if active else 0, 2, 0)
	sb.border_width_left = 4
	card.add_theme_stylebox_override("normal", sb)


static func activate(button: Button, active: bool) -> void:
	var sb := Style.box(Color("392a19") if active else SECTION, Style.ACCENT if active else Style.BORDER, 1, 2, 4)
	button.add_theme_stylebox_override("normal", sb)
	button.add_theme_color_override("font_color", Style.ACCENT if active else Style.TEXT)


static func _label(text: String, px: int, color: Color = Style.TEXT) -> Label:
	var label := Style.label(text, px, color)
	label.add_theme_font_override("font", Style.CONDENSED)
	label.mouse_filter = MOUSE_FILTER_IGNORE
	return label
