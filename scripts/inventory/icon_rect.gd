class_name ItemIconRect
extends TextureRect
## A TextureRect showing an item's rendered art (ItemIcons); fills itself
## in when the render finishes.
##   row.add_child(ItemIconRect.make("part", "scrap_rifle", Vector2(48, 48)))

var kind: String = ""
var item_id: String = ""
var cells: Vector2i = Vector2i.ONE
var tier: int = -1   # rarity look to render; -1 = the item's own


static func make(p_kind: String, p_id: String, min_size: Vector2, p_cells: Vector2i = Vector2i.ONE, p_tier: int = -1) -> ItemIconRect:
	var r := ItemIconRect.new()
	r.tier = p_tier
	r.kind = p_kind
	r.item_id = p_id
	r.cells = p_cells
	r.custom_minimum_size = min_size
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _ready() -> void:
	texture = ItemIcons.icon(kind, item_id, cells, tier)
	if texture == null and ItemIcons.node() != null:
		ItemIcons.node().icon_ready.connect(_on_ready_icon)


func _on_ready_icon(key: String) -> void:
	if key == ItemIcons.key_for(kind, item_id, cells, tier):
		texture = ItemIcons.icon(kind, item_id, cells, tier)
		if ItemIcons.node().icon_ready.is_connected(_on_ready_icon):
			ItemIcons.node().icon_ready.disconnect(_on_ready_icon)
