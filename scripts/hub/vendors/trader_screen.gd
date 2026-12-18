extends Control
## Trader screen for Vendor Row (Tyler 12/16: "more of a UI similar to
## tarkov"). Walk up to Gearhead's Salvage or the Quartermaster and press E:
## the trader's goods sit in a grid on the left, your stash grid on the
## right, and a deal panel at the bottom adds everything up.
##
##   BUY      click a good (or drag it onto your stash) to put one in the
##            deal, right-click takes one back out. DEAL [Enter] pays.
##   SELL     click a stash item (or drag it onto the sell window) to offer
##            it; every stash tile shows what the trader pays, or why not.
##            Click it in the sell window to take it back. DEAL sells all.
##   BUYBACK  Gearhead's: today's sold parts, for what you got (C40).
##
## Tabs: [1] [2] [3]. Esc closes (Hub.close_panel). All rules stay in
## VendorLogic, Quartermaster and LootVault; this file only shows them and
## calls them. Give it to Hub.open_panel (it has the close_requested signal).

const Style := preload("res://scripts/garage/garage_style.gd")
const TraderGrid := preload("res://scripts/hub/vendors/trader_grid.gd")

const PANEL_SIZE := Vector2(1560, 862)
const LEFT_W := 800.0
const GOODS_COLS := 10
const GOODS_CELL := 78
const SELL_ROWS := 6
const GRID_H := 488.0

const TRADERS := {
	"broker": {"name": "GEARHEAD'S SALVAGE", "keeper": "Gearhead", "color": Color(1.0, 0.6, 0.15),
		"tabs": ["buy", "sell", "buyback"],
		"hello": ["Shelf's buying, grid's selling, %s. Have a look.", "Fresh salvage today, %s.", "%s! Got spares? I've got Credits."],
		"bought": ["Pleasure, %s. It's in your stash.", "Good pick, %s. Bolts included.", "Sold. Don't break it too fast, %s."],
		"sold": ["Into the bin it goes. Pleasure, %s.", "Sold. Don't spend it all at the casino, %s.", "Done. Bring me more, %s."]},
	"quartermaster": {"name": "QUARTERMASTER", "keeper": "Sarge", "color": Color(0.75, 0.9, 0.35),
		"tabs": ["buy"],
		"hello": ["%s. Red Yard supplies, daily limits, no haggling.", "Pack spares, %s. Smart pilots do.", "Callsign %s. What do you need?"],
		"bought": ["Signed out to you, %s.", "Logged. Bring it back in one piece, %s.", "Done. Don't waste it, %s."],
		"sold": ["I don't buy, %s."]},
}
const TAB_LABEL := {"buy": "BUY", "sell": "SELL", "buyback": "BUYBACK"}

var trader: String = "broker"
var tab: String = "buy"
var hub: Node = null
## "" = today. Tests pin a date so the stock is known.
var date: String = ""

## Goods key -> how many are in the deal (buy and buyback).
var cart: Dictionary = {}
## Stash entry keys offered in the sell window, in the order they went in.
var sell_keys: Array[String] = []
## Goods key -> {entry, price, left, why}
var goods: Dictionary = {}
## Stash key -> entry (current stash, sold-out keys included)
var stash: Dictionary = {}
var keeper_line: String = ""

var goods_grid: TraderGrid
var stash_grid: TraderGrid
var goods_scroll: ScrollContainer
var stash_scroll: ScrollContainer
var title_label: Label
var quote_label: Label
var balance_label: Label
var left_title: Label
var stash_title: Label
var details: Label
var deal_title: Label
var deal_rows: VBoxContainer
var total_label: Label
var after_label: Label
var deal_button: Button
var clear_button: Button
var sets_row: HBoxContainer
var tab_buttons: Dictionary = {}
var ghost: Control
var _ghost_icon: TextureRect
var _ghost_label: Label
var _flash_t: float = 0.0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	add_user_signal("close_requested")
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


## Call before adding to the tree.
func setup(p_trader: String, p_hub: Node = null, p_date: String = "") -> void:
	trader = p_trader if TRADERS.has(p_trader) else "broker"
	hub = p_hub
	date = p_date
	tab = "buy"
	_rng.randomize()
	_build()
	keeper_line = _line("hello")
	refresh()


func info() -> Dictionary:
	return TRADERS[trader]


func _line(kind: String) -> String:
	var lines: Array = info()[kind]
	return "%s: \"%s\"" % [String(info()["keeper"]), String(lines[_rng.randi() % lines.size()]) % String(HubState.profile.get("callsign", "pilot"))]


# ================================================================ layout
func _build() -> void:
	var accent: Color = info()["color"]
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Style.box(Color(0.045, 0.055, 0.065, 0.985), accent.darkened(0.25), 2, 6, 12))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = PANEL_SIZE
	panel.offset_left = -PANEL_SIZE.x / 2
	panel.offset_top = -PANEL_SIZE.y / 2
	panel.offset_right = PANEL_SIZE.x / 2
	panel.offset_bottom = PANEL_SIZE.y / 2
	add_child(panel)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	panel.add_child(outer)

	# -- header: trader name + keeper line, tabs, Credits, close
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	outer.add_child(head)
	var bar := ColorRect.new()
	bar.color = accent
	bar.custom_minimum_size = Vector2(6, 58)
	head.add_child(bar)
	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", 0)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(names)
	title_label = _label(String(info()["name"]), 32, accent, Style.HEADLINE)
	names.add_child(title_label)
	quote_label = _label("", 16, Style.TEXT_DIM)
	quote_label.clip_text = true
	quote_label.custom_minimum_size = Vector2(560, 0)
	names.add_child(quote_label)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_child(tabs)
	var n := 1
	for tb in info()["tabs"]:
		var key := String(tb)
		var b := Button.new()
		b.text = "%s  [%d]" % [TAB_LABEL[key], n]
		b.custom_minimum_size = Vector2(150, 46)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", Style.HEADLINE)
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(set_tab.bind(key))
		tabs.add_child(b)
		tab_buttons[key] = b
		n += 1
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(24, 0)
	head.add_child(spacer)
	var wallet := VBoxContainer.new()
	wallet.add_theme_constant_override("separation", 0)
	head.add_child(wallet)
	var wl := _label("YOUR CREDITS", 13, Style.TEXT_FAINT)
	wl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wallet.add_child(wl)
	balance_label = _label("", 28, Style.SCRAP, Style.HEADLINE)
	balance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	balance_label.custom_minimum_size = Vector2(170, 0)
	wallet.add_child(balance_label)
	var close := Button.new()
	close.text = "CLOSE  [Esc]"
	close.focus_mode = Control.FOCUS_NONE
	close.custom_minimum_size = Vector2(130, 46)
	close.pressed.connect(func() -> void: emit_signal("close_requested"))
	head.add_child(close)
	var line := ColorRect.new()
	line.color = Color(accent, 0.35)
	line.custom_minimum_size = Vector2(0, 2)
	outer.add_child(line)

	# -- body: trader grid (left), stash grid (right)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	outer.add_child(body)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(LEFT_W, 0)
	left.add_theme_constant_override("separation", 4)
	body.add_child(left)
	left_title = _label("", 20, accent, Style.HEADLINE)
	left.add_child(left_title)
	goods_scroll = _scroll(Vector2(LEFT_W, GRID_H))
	left.add_child(goods_scroll)
	goods_grid = _grid()
	goods_grid.cell_px = GOODS_CELL
	goods_scroll.add_child(goods_grid)
	sets_row = HBoxContainer.new()
	sets_row.add_theme_constant_override("separation", 6)
	left.add_child(sets_row)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 4)
	body.add_child(right)
	stash_title = _label("YOUR STASH", 20, Style.TEXT, Style.HEADLINE)
	right.add_child(stash_title)
	var right_w := PANEL_SIZE.x - 24 - LEFT_W - 14
	stash_scroll = _scroll(Vector2(right_w, GRID_H))
	right.add_child(stash_scroll)
	stash_grid = _grid()
	var cols := int(InvItems.num("stash_columns", 10))
	stash_grid.cell_px = int(floor((right_w - 16) / cols))
	stash_scroll.add_child(stash_grid)

	# -- bottom: hovered item details (left), deal (right)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 14)
	bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(bottom)
	var det_box := PanelContainer.new()
	det_box.add_theme_stylebox_override("panel", Style.box(Color(0.07, 0.085, 0.1), Style.BORDER, 1, 4, 10))
	det_box.custom_minimum_size = Vector2(LEFT_W, 0)
	bottom.add_child(det_box)
	details = _label("", 15, Style.TEXT)
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	details.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	det_box.add_child(details)

	var deal_box := PanelContainer.new()
	deal_box.add_theme_stylebox_override("panel", Style.box(Color(0.07, 0.085, 0.1), accent.darkened(0.35), 1, 4, 10))
	deal_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(deal_box)
	var dv := HBoxContainer.new()
	dv.add_theme_constant_override("separation", 12)
	deal_box.add_child(dv)
	var list_col := VBoxContainer.new()
	list_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_col.add_theme_constant_override("separation", 2)
	dv.add_child(list_col)
	deal_title = _label("DEAL", 16, accent, Style.HEADLINE)
	list_col.add_child(deal_title)
	var rows_scroll := ScrollContainer.new()
	rows_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rows_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows_scroll.custom_minimum_size = Vector2(0, 110)
	list_col.add_child(rows_scroll)
	deal_rows = VBoxContainer.new()
	deal_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deal_rows.add_theme_constant_override("separation", 1)
	rows_scroll.add_child(deal_rows)
	var sum_col := VBoxContainer.new()
	sum_col.custom_minimum_size = Vector2(240, 0)
	sum_col.add_theme_constant_override("separation", 4)
	dv.add_child(sum_col)
	total_label = _label("", 26, Style.SCRAP, Style.HEADLINE)
	total_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sum_col.add_child(total_label)
	after_label = _label("", 14, Style.TEXT_DIM)
	after_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sum_col.add_child(after_label)
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_END
	btns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btns.add_theme_constant_override("separation", 6)
	sum_col.add_child(btns)
	clear_button = Button.new()
	clear_button.text = "CLEAR"
	clear_button.focus_mode = Control.FOCUS_NONE
	clear_button.custom_minimum_size = Vector2(80, 52)
	clear_button.size_flags_vertical = Control.SIZE_SHRINK_END
	clear_button.pressed.connect(clear_deal)
	btns.add_child(clear_button)
	deal_button = Button.new()
	deal_button.text = "DEAL  [Enter]"
	deal_button.focus_mode = Control.FOCUS_NONE
	deal_button.custom_minimum_size = Vector2(150, 52)
	deal_button.size_flags_vertical = Control.SIZE_SHRINK_END
	deal_button.add_theme_font_override("font", Style.HEADLINE)
	deal_button.add_theme_font_size_override("font_size", 24)
	deal_button.add_theme_stylebox_override("normal", Style.box(Color(0.12, 0.3, 0.16), Style.GOOD, 2, 4, 6))
	deal_button.add_theme_stylebox_override("hover", Style.box(Color(0.16, 0.4, 0.2), Style.GOOD.lightened(0.3), 2, 4, 6))
	deal_button.add_theme_stylebox_override("pressed", Style.box(Color(0.1, 0.22, 0.12), Style.GOOD, 2, 4, 6))
	deal_button.add_theme_stylebox_override("disabled", Style.box(Color(0.1, 0.11, 0.12), Style.BORDER, 1, 4, 6))
	deal_button.pressed.connect(func() -> void: deal())
	btns.add_child(deal_button)

	# Drag ghost (follows the mouse while a tile is dragged).
	ghost = PanelContainer.new()
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.add_theme_stylebox_override("panel", Style.box(Color(0.05, 0.06, 0.07, 0.85), Style.ACCENT, 2, 4, 4))
	ghost.visible = false
	ghost.z_index = 10
	var gv := VBoxContainer.new()
	gv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.add_child(gv)
	_ghost_icon = TextureRect.new()
	_ghost_icon.custom_minimum_size = Vector2(72, 72)
	_ghost_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ghost_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_ghost_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gv.add_child(_ghost_icon)
	_ghost_label = _label("", 13, Style.TEXT)
	gv.add_child(_ghost_label)
	add_child(ghost)

	for g in [goods_grid, stash_grid]:
		var grid := g as TraderGrid
		grid.hover_changed.connect(_on_hover.bind(grid))
		grid.tile_clicked.connect(_on_tile_clicked.bind(grid))
		grid.drag_begin.connect(_on_drag_begin.bind(grid))
		grid.drag_end.connect(_on_drag_end.bind(grid))


func _label(text: String, size: int, color: Color, font: Font = null) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if font:
		l.add_theme_font_override("font", font)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _scroll(min_size: Vector2) -> ScrollContainer:
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = min_size
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.add_theme_stylebox_override("panel", Style.box(Color(0.03, 0.035, 0.045), Style.BORDER, 1, 2, 4))
	return sc


func _grid() -> TraderGrid:
	var g := TraderGrid.new()
	g.min_cell = 40
	g.max_cell = 120
	return g


# ================================================================ state
func set_tab(key: String) -> void:
	if not (info()["tabs"] as Array).has(key):
		return
	tab = key
	_confirm_valuables = false
	keeper_line = keeper_line if keeper_line != "" else _line("hello")
	details.text = ""
	refresh()


func is_selling() -> bool:
	return tab == "sell"


## Rebuilds both grids, the tags and the deal panel from the game state.
func refresh() -> void:
	balance_label.text = HubUI.money(HubState.credits)
	quote_label.text = keeper_line
	for k in tab_buttons:
		var b := tab_buttons[k] as Button
		var on := String(k) == tab
		b.add_theme_stylebox_override("normal", Style.box(Color(info()["color"], 0.28) if on else Color(0.09, 0.1, 0.12), info()["color"] if on else Style.BORDER, 2 if on else 1, 4, 6))
		b.add_theme_color_override("font_color", Style.TEXT if on else Style.TEXT_DIM)
	_build_goods()
	_build_stash()
	_build_sets()
	_build_deal()


# ---------------------------------------------------------------- goods
func _build_goods() -> void:
	goods.clear()
	var entries: Array = []
	match tab:
		"buy":
			left_title.text = "%s'S STOCK  ·  click or drag to your stash to add it to the deal" % String(info()["keeper"]).to_upper()
			if trader == "broker":
				for e in VendorLogic.daily_stock(date):
					var id := String(e["id"])
					var ent := {"key": "stock:" + id, "kind": "part", "id": id, "size": InvItems.part_size(id), "ref": {}}
					var why := VendorLogic.buy_block_reason(id, date)
					goods[ent["key"]] = {"entry": ent, "price": int(e["price"]), "left": VendorLogic.stock_left(id, date), "why": "" if why == "Not enough Credits" else why}
					entries.append(ent)
			else:
				for e in Quartermaster.stock():
					var ent := _qm_entry(e)
					var id := String(e["id"])
					var left := Quartermaster.left_today(id, _date())
					var why := ""
					if Quartermaster.rank_lock(id) != "":
						why = "Needs " + Quartermaster.rank_lock(id)
					elif left <= 0:
						why = "Sold out today"
					goods[ent["key"]] = {"entry": ent, "price": int(e.get("price", 0)), "left": left, "why": why, "qm": id}
					entries.append(ent)
		"buyback":
			left_title.text = "SOLD TODAY  ·  buy it back for what you got"
			var items := VendorLogic.buyback_list()
			for i in items.size():
				var inst: Dictionary = items[i]["inst"]
				var id := String(inst.get("id", ""))
				var ent := {"key": "bb:%d" % i, "kind": "part", "id": id, "size": InvItems.part_size(id), "ref": inst}
				goods[ent["key"]] = {"entry": ent, "price": int(items[i]["price"]), "left": 1, "why": "", "bb": i}
				entries.append(ent)
		"sell":
			left_title.text = "SELL TO %s  ·  click or drag stash items here" % String(info()["keeper"]).to_upper()
			for k in sell_keys:
				if stash.has(k):
					entries.append(stash[k])
	# Keep the cart honest (stock may have changed).
	for k in cart.keys():
		if not goods.has(k) and tab != "sell":
			if (tab == "buy" and String(k).begins_with("bb:")) or (tab == "buyback" and not String(k).begins_with("bb:")):
				continue
			cart.erase(k)
	var bag: GridBag
	if tab == "sell":
		bag = GridBag.build(GOODS_COLS, SELL_ROWS, entries)
	else:
		var rows := 4
		bag = GridBag.build(GOODS_COLS, rows, entries)
		while not bag.overflow.is_empty() and rows < 40:
			rows += 1
			bag = GridBag.build(GOODS_COLS, rows, entries)
	goods_grid.tags.clear()
	goods_grid.blocked.clear()
	goods_grid.badges.clear()
	for k in goods:
		var g: Dictionary = goods[k]
		var afford := HubState.credits >= int(g["price"])
		goods_grid.tags[k] = {"text": HubUI.money(int(g["price"])), "color": Style.SCRAP if afford else Style.BAD}
		if String(g["why"]) != "":
			goods_grid.blocked[k] = _short_why(String(g["why"]))
		var inn := int(cart.get(k, 0))
		if inn > 0:
			goods_grid.badges[k] = "IN DEAL x%d" % inn if inn > 1 else "IN DEAL"
	if tab == "sell":
		for k in sell_keys:
			goods_grid.tags[k] = {"text": "+" + HubUI.money(sell_price(k)), "color": Style.GOOD}
	goods_grid.caption = ""
	if entries.is_empty():
		goods_grid.caption = {"buy": "Nothing on the shelf today", "buyback": "You haven't sold anything today", "sell": "Click or drag items from your stash to sell them"}[tab]
	goods_grid.set_bag(bag, entries)


func _date() -> String:
	return date if date != "" else VendorLogic.today()


func _qm_entry(e: Dictionary) -> Dictionary:
	var id := String(e["id"])
	var kind := String(e.get("kind", "item"))
	var ent := {"key": "qm:" + id, "id": id, "size": Vector2i.ONE, "ref": id}
	match kind:
		"attachment":
			ent["kind"] = "attachment"
			ent["ref"] = {"uid": "", "id": id}
			ent["size"] = InvItems.attachment_size(id)
		"item", "tool":
			ent["kind"] = "item"
			ent["count"] = 1
		_:
			ent["kind"] = "trade"
			ent["title"] = Quartermaster.display_name(e)
			if kind == "crate":
				ent["tier"] = int(e.get("tier", 1))
				ent["icon_kind"] = "item"
				ent["icon_id"] = "crate_%d" % int(e.get("tier", 1))
				ent["size"] = Vector2i(2, 2)
				ent["sub"] = "CRATE"
			else:
				ent["tier"] = 2
				ent["icon_kind"] = "gadget"
				ent["icon_id"] = String(e.get("gadget", id))
				ent["sub"] = "x%d" % int(e.get("n", 1))
	ent["desc"] = String(e.get("desc", ""))
	return ent


static func _short_why(why: String) -> String:
	var w := why.to_lower()
	if w.contains("sold out"):
		return "SOLD OUT"
	if w.contains("rank") or w.contains("locked"):
		return "LOCKED"
	if w.contains("equipped"):
		return "EQUIPPED"
	if w.contains("junk") or w.contains("worthless"):
		return "WORTHLESS"
	return "NO SALE"


# ---------------------------------------------------------------- stash
func _build_stash() -> void:
	stash.clear()
	var entries := InvItems.stash_entries()
	for e in entries:
		stash[String(e["key"])] = e
	var kept: Array[String] = []
	for k in sell_keys:
		if stash.has(k):
			kept.append(k)
	sell_keys = kept
	var bag := InvItems.stash_bag(entries, GameState.stash_layout)
	if is_selling():
		for k in sell_keys:
			bag.remove(k)
	stash_grid.tags.clear()
	stash_grid.blocked.clear()
	stash_grid.badges.clear()
	if is_selling():
		stash_title.text = "YOUR STASH  ·  %s's offer on each item" % String(info()["keeper"])
		for k in stash:
			if sell_keys.has(k):
				continue
			var why := sell_block(k)
			if why != "":
				stash_grid.blocked[k] = _short_why(why)
			else:
				stash_grid.tags[k] = {"text": HubUI.money(sell_price(k)), "color": Style.GOOD}
	else:
		stash_title.text = "YOUR STASH  ·  %d items" % stash.size()
	stash_grid.set_bag(bag, entries)
	stash_grid.caption = "Empty" if entries.is_empty() else ""


## Credits the trader pays for a stash entry (whole stack for items).
func sell_price(key: String) -> int:
	var e: Dictionary = stash.get(key, {})
	match String(e.get("kind", "")):
		"part":
			return VendorLogic.instance_price(e["ref"])
		"item":
			return Loot.item_sell_value(String(e["id"])) * int(e.get("count", 1))
	return 0


## "" if the trader will buy this stash entry, else why not.
func sell_block(key: String) -> String:
	var e: Dictionary = stash.get(key, {})
	if trader != "broker":
		return "%s doesn't buy" % String(info()["keeper"])
	match String(e.get("kind", "")):
		"part":
			var why := VendorLogic.sell_block_reason_uid(key)
			if why == "" and sell_price(key) <= 0:
				why = "Worthless"
			return why
		"item":
			var t := String(Loot.item_info(String(e["id"])).get("type", ""))
			if not t in ["valuable", "collectible"] or Loot.item_sell_value(String(e["id"])) <= 0:
				return "Gearhead doesn't buy %s" % (t + "s" if t != "" else "that")
			return ""
		"attachment":
			return "Gearhead doesn't buy loose mods"
	return "Gone"


# ---------------------------------------------------------------- sets
func _build_sets() -> void:
	for c in sets_row.get_children():
		sets_row.remove_child(c)
		c.queue_free()
	# Tyler 12/17: one button sells every sell-only item in the stash.
	sets_row.visible = trader == "broker"
	if trader != "broker":
		return
	var vb := Button.new()
	vb.focus_mode = Control.FOCUS_NONE
	vb.name = "SellValuables"
	vb.custom_minimum_size = Vector2(0, 34)
	vb.add_theme_font_override("font", Style.HEADLINE)
	vb.add_theme_font_size_override("font_size", 18)
	var vn := valuables_count()
	var vv := valuables_value()
	if vn == 0:
		vb.text = "SELL STASH VALUABLES  (none)"
		vb.disabled = true
	elif _confirm_valuables:
		vb.text = "CONFIRM: SELL %d VALUABLE%s  +%s" % [vn, "" if vn == 1 else "S", HubUI.money(vv)]
		vb.add_theme_stylebox_override("normal", Style.box(Color(0.35, 0.2, 0.05), Style.ACCENT, 2, 4, 6))
	else:
		vb.text = "SELL STASH VALUABLES  ·  %d  +%s" % [vn, HubUI.money(vv)]
		vb.add_theme_stylebox_override("normal", Style.box(Color(0.1, 0.24, 0.13), Style.GOOD, 1, 4, 6))
	vb.tooltip_text = "Sells every valuable in your stash (sell-only loot, never parts, mods, keys, tools or components). Click twice to confirm."
	vb.pressed.connect(func() -> void:
		if _confirm_valuables:
			_confirm_valuables = false
			sell_valuables()
		else:
			_confirm_valuables = true
			refresh())
	sets_row.add_child(vb)
	if not is_selling():
		return
	var all_sets: Dictionary = Loot.section("collection_sets")
	for set_id in all_sets:
		var prog := LootVault.set_progress(String(set_id))
		if not bool(prog["complete"]):
			continue
		var sid := String(set_id)
		var price := int(prog["value"]) + int(prog["bonus"])
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.text = "Sell full %s set  +%s" % [String(all_sets[set_id].get("name", sid)), HubUI.money(price)]
		b.pressed.connect(func() -> void:
			var r := LootVault.sell_set(sid)
			if bool(r.get("ok", false)):
				_after_deal("sold", int(r.get("credits", 0)), "Sold the %s set for %s." % [String(all_sets[sid].get("name", sid)), HubUI.money(int(r.get("credits", 0)))])
			else:
				_toast(String(r.get("msg", "Can't sell that set."))))
		sets_row.add_child(b)


# ------------------------------------------------------- sell valuables
var _confirm_valuables: bool = false


## Stash item ids that exist only to be sold: valuables, plus collectibles
## that aren't a piece of a collection set (those wait for the set bonus).
static func valuable_ids() -> Array[String]:
	var in_sets := {}
	var all_sets: Dictionary = Loot.section("collection_sets")
	for set_id in all_sets:
		for piece in (all_sets[set_id] as Dictionary).get("items", []):
			in_sets[String(piece)] = true
	var out: Array[String] = []
	for id in LootVault.items:
		var sid := String(id)
		if LootVault.item_count(sid) <= 0 or Loot.item_sell_value(sid) <= 0:
			continue
		var t := String(Loot.item_info(sid).get("type", ""))
		if t == "valuable" or (t == "collectible" and not in_sets.has(sid)):
			out.append(sid)
	return out


func valuables_count() -> int:
	var n := 0
	for id in valuable_ids():
		n += LootVault.item_count(id)
	return n


func valuables_value() -> int:
	var v := 0
	for id in valuable_ids():
		v += Loot.item_sell_value(id) * LootVault.item_count(id)
	return v


## Sells every stash valuable at Gearhead's full price. Returns Credits.
func sell_valuables() -> int:
	_confirm_valuables = false
	var got := 0
	var n := 0
	for id in valuable_ids():
		var c := LootVault.item_count(id)
		var r := LootVault.sell_item(id, c)
		if bool(r.get("ok", false)):
			got += int(r.get("credits", 0))
			n += c
	# Anything of theirs sitting in the sell window is gone now.
	var kept: Array[String] = []
	for k in sell_keys:
		var e: Dictionary = stash.get(k, {})
		if String(e.get("kind", "")) == "item" and LootVault.item_count(String(e["id"])) <= 0:
			continue
		kept.append(k)
	sell_keys = kept
	GameState.save_game()
	HubState.save_game()
	_after_deal("sold", got, "Sold %d valuable%s for %s." % [n, "" if n == 1 else "s", HubUI.money(got)] if n > 0 else "No valuables to sell.")
	return got


# ---------------------------------------------------------------- deal
func deal_total() -> int:
	var total := 0
	if is_selling():
		for k in sell_keys:
			total += sell_price(k)
	else:
		for k in cart:
			if goods.has(k):
				total += int(goods[k]["price"]) * int(cart[k])
			else:
				total += _cart_price_offtab(String(k)) * int(cart[k])
	return total


## Price of a cart line from the other buy tab (cart spans BUY + BUYBACK).
func _cart_price_offtab(k: String) -> int:
	if k.begins_with("bb:"):
		var items := VendorLogic.buyback_list()
		var i := int(k.substr(3))
		return int(items[i]["price"]) if i >= 0 and i < items.size() else 0
	if k.begins_with("stock:"):
		return VendorLogic.buy_price(k.substr(6))
	return 0


func deal_count() -> int:
	if is_selling():
		return sell_keys.size()
	var n := 0
	for k in cart:
		n += int(cart[k])
	return n


func _build_deal() -> void:
	for c in deal_rows.get_children():
		deal_rows.remove_child(c)
		c.queue_free()
	var total := deal_total()
	if is_selling():
		deal_title.text = "SELLING %d ITEM%s" % [sell_keys.size(), "" if sell_keys.size() == 1 else "S"]
		for k in sell_keys:
			_deal_row(InvItems.display_name(stash[k]) + (" x%d" % int(stash[k].get("count", 1)) if String(stash[k]["kind"]) == "item" else ""), "+" + HubUI.money(sell_price(k)), Style.GOOD, k)
		total_label.text = "+" + HubUI.money(total)
		total_label.add_theme_color_override("font_color", Style.GOOD)
		after_label.text = "You'll have %s" % HubUI.money(HubState.credits + total)
		after_label.add_theme_color_override("font_color", Style.TEXT_DIM)
		deal_button.disabled = sell_keys.is_empty()
	else:
		var n := deal_count()
		deal_title.text = "BUYING %d ITEM%s" % [n, "" if n == 1 else "S"]
		for k in cart:
			var nm := _goods_name(String(k))
			var each := int(goods[k]["price"]) if goods.has(k) else _cart_price_offtab(String(k))
			_deal_row("%s%s" % [nm, " x%d" % int(cart[k]) if int(cart[k]) > 1 else ""], HubUI.money(each * int(cart[k])), Style.SCRAP, String(k))
		var short := total > HubState.credits
		total_label.text = HubUI.money(total)
		total_label.add_theme_color_override("font_color", Style.BAD if short else Style.SCRAP)
		after_label.text = ("Need %s more" % HubUI.money(total - HubState.credits)) if short else "You'll have %s left" % HubUI.money(HubState.credits - total)
		after_label.add_theme_color_override("font_color", Style.BAD if short else Style.TEXT_DIM)
		deal_button.disabled = n == 0 or short
	clear_button.disabled = deal_count() == 0
	if deal_count() == 0:
		deal_rows.add_child(_label("Nothing in the deal yet. %s" % ("Click your stash items to offer them." if is_selling() else "Click the trader's goods to add them."), 14, Style.TEXT_FAINT))


func _goods_name(k: String) -> String:
	if goods.has(k):
		var e: Dictionary = goods[k]["entry"]
		return String(e["title"]) if String(e["kind"]) == "trade" else InvItems.display_name(e)
	if k.begins_with("stock:"):
		return PartDB.part_name(k.substr(6))
	if k.begins_with("bb:"):
		var items := VendorLogic.buyback_list()
		var i := int(k.substr(3))
		return PartDB.part_name(String((items[i]["inst"] as Dictionary).get("id", ""))) + " (buyback)" if i < items.size() else "?"
	return k


func _deal_row(text: String, price: String, col: Color, key: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var x := Button.new()
	x.text = "x"
	x.focus_mode = Control.FOCUS_NONE
	x.custom_minimum_size = Vector2(26, 24)
	x.tooltip_text = "Take it out of the deal"
	x.pressed.connect(func() -> void:
		if is_selling():
			unoffer(key)
		else:
			cart.erase(key)
			refresh())
	row.add_child(x)
	var l := _label(text, 15, Style.TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	row.add_child(l)
	row.add_child(_label(price, 15, col))
	deal_rows.add_child(row)


# ================================================================ actions
## Puts one more of a good in the deal. "" = done, else why not.
func add_to_cart(key: String) -> String:
	if not goods.has(key):
		return "Not on the shelf"
	var g: Dictionary = goods[key]
	if String(g["why"]) != "":
		return String(g["why"])
	if int(cart.get(key, 0)) >= int(g["left"]):
		return "Only %d left today" % int(g["left"]) if int(g["left"]) > 1 else "Only one left"
	cart[key] = int(cart.get(key, 0)) + 1
	return ""


func remove_from_cart(key: String) -> void:
	if not cart.has(key):
		return
	cart[key] = int(cart[key]) - 1
	if int(cart[key]) <= 0:
		cart.erase(key)


## Moves a stash entry into the sell window. "" = done, else why not.
func offer(key: String) -> String:
	if not stash.has(key) or sell_keys.has(key):
		return "Not in your stash"
	var why := sell_block(key)
	if why != "":
		return why
	var test_entries: Array = []
	for k in sell_keys:
		test_entries.append(stash[k])
	test_entries.append(stash[key])
	if not GridBag.build(GOODS_COLS, SELL_ROWS, test_entries).overflow.is_empty():
		return "The sell window is full. Make this deal first."
	sell_keys.append(key)
	refresh()
	return ""


func unoffer(key: String) -> void:
	sell_keys.erase(key)
	refresh()


func clear_deal() -> void:
	if is_selling():
		sell_keys.clear()
	else:
		cart.clear()
	refresh()


## Makes the current deal. Returns Credits moved (paid when buying,
## received when selling); 0 = nothing happened.
func deal() -> int:
	if is_selling():
		return _deal_sell()
	return _deal_buy()


func _deal_buy() -> int:
	if cart.is_empty():
		return 0
	var total := deal_total()
	if total > HubState.credits:
		_toast("You need %s for this deal. You have %s." % [HubUI.money(total), HubUI.money(HubState.credits)])
		return 0
	var before := {}
	for inst in GameState.inventory:
		before[String(inst["uid"])] = true
	var spent := 0
	var got := 0
	var fail := ""
	# Buybacks first, highest index first (buying one shifts the rest).
	var keys: Array = cart.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool:
		var ab := String(a).begins_with("bb:")
		var bb := String(b).begins_with("bb:")
		if ab != bb:
			return ab
		if ab:
			return int(String(a).substr(3)) > int(String(b).substr(3))
		return String(a) < String(b))
	for k in keys:
		var key := String(k)
		for i in int(cart[k]):
			var c0 := HubState.credits
			var ok := false
			if key.begins_with("stock:"):
				ok = VendorLogic.buy_part(key.substr(6), date)
				if not ok:
					fail = VendorLogic.buy_block_reason(key.substr(6), date)
			elif key.begins_with("bb:"):
				ok = VendorLogic.buy_back(int(key.substr(3))) != ""
				if not ok:
					fail = VendorLogic.buyback_block(int(key.substr(3)))
			elif key.begins_with("qm:"):
				var r := Quartermaster.buy(key.substr(3), _date())
				ok = bool(r["ok"])
				if not ok:
					fail = String(r["msg"])
			if not ok:
				break
			spent += c0 - HubState.credits
			got += 1
	cart.clear()
	GameState.save_game()
	HubState.save_game()
	# Flash the new parts in the stash.
	stash_grid.flash.clear()
	for inst in GameState.inventory:
		if not before.has(String(inst["uid"])):
			stash_grid.flash[String(inst["uid"])] = 1.0
	_flash_t = 1.2
	var msg := "Bought %d item%s for %s." % [got, "" if got == 1 else "s", HubUI.money(spent)] if got > 0 else ""
	if fail != "":
		msg = (msg + " " if msg != "" else "") + "Stopped: %s." % fail.trim_suffix(".")
	_after_deal("bought" if got > 0 else "hello", -spent, msg)
	return spent


func _deal_sell() -> int:
	if sell_keys.is_empty():
		return 0
	var got := 0
	var n := 0
	var items := {}
	for k in sell_keys:
		var e: Dictionary = stash.get(k, {})
		match String(e.get("kind", "")):
			"part":
				var p := VendorLogic.sell_uid(k)
				if p > 0:
					got += p
					n += 1
			"item":
				items[String(e["id"])] = int(items.get(String(e["id"]), 0)) + int(e.get("count", 1))
	for id in items:
		var r := LootVault.sell_item(String(id), int(items[id]))
		if bool(r.get("ok", false)):
			got += int(r.get("credits", 0))
			n += int(items[id])
	sell_keys.clear()
	GameState.save_game()
	HubState.save_game()
	_after_deal("sold", got, "Sold %d item%s for %s." % [n, "" if n == 1 else "s", HubUI.money(got)] if n > 0 else "")
	return got


func _after_deal(mood: String, credits: int, msg: String) -> void:
	keeper_line = _line(mood) if (info() as Dictionary).has(mood) else keeper_line
	if msg != "":
		_toast(msg)
	refresh()
	if credits != 0:
		_pulse(balance_label, Style.GOOD if credits > 0 else Style.SCRAP)


func _toast(text: String) -> void:
	if hub and hub.has_method("toast"):
		hub.call("toast", text)
	details.text = text


func _pulse(l: Label, col: Color) -> void:
	if not is_inside_tree():
		return
	l.add_theme_color_override("font_color", col)
	var tw := l.create_tween()
	tw.tween_interval(0.6)
	tw.tween_callback(func() -> void: l.add_theme_color_override("font_color", Style.SCRAP))


# ================================================================ input
func _on_tile_clicked(key: String, button: int, grid: TraderGrid) -> void:
	if grid == goods_grid:
		if is_selling():
			unoffer(key)
		elif button == MOUSE_BUTTON_RIGHT:
			remove_from_cart(key)
			refresh()
		else:
			var why := add_to_cart(key)
			if why != "":
				_toast("%s: %s." % [_goods_name(key), why.trim_suffix(".")])
			refresh()
	else:
		if is_selling():
			var why2 := offer(key)
			if why2 != "":
				_toast("%s: %s." % [InvItems.display_name(stash.get(key, {})), why2.trim_suffix(".")])


func _on_drag_begin(key: String, grid: TraderGrid) -> void:
	var e: Dictionary = grid.entries.get(key, {})
	if e.is_empty():
		return
	# Only drags that can go somewhere: goods -> stash (buy), stash <-> sell.
	if grid == stash_grid and not is_selling():
		grid.drag_key = ""
		grid.queue_redraw()
		return
	_ghost_icon.texture = ItemIcons.for_entry(e) if String(e["kind"]) != "trade" else ItemIcons.icon(String(e.get("icon_kind", "item")), String(e.get("icon_id", "")), e.get("size", Vector2i.ONE))
	_ghost_label.text = String(e["title"]) if String(e["kind"]) == "trade" else InvItems.display_name(e)
	ghost.visible = true
	ghost.reset_size()
	_move_ghost()


func _on_drag_end(key: String, gpos: Vector2, grid: TraderGrid) -> void:
	ghost.visible = false
	var target := stash_grid if grid == goods_grid else goods_grid
	var scroll := stash_scroll if target == stash_grid else goods_scroll
	if not scroll.get_global_rect().has_point(gpos):
		return
	if grid == goods_grid:
		if is_selling():
			unoffer(key)
		else:
			var why := add_to_cart(key)
			if why != "":
				_toast("%s: %s." % [_goods_name(key), why.trim_suffix(".")])
			refresh()
	elif is_selling():
		var why2 := offer(key)
		if why2 != "":
			_toast("%s: %s." % [InvItems.display_name(stash.get(key, {})), why2.trim_suffix(".")])


func _on_hover(key: String, grid: TraderGrid) -> void:
	if key == "":
		return
	details.text = describe(key, grid == goods_grid)


## Text for the details box.
func describe(key: String, from_goods: bool) -> String:
	var lines: Array[String] = []
	if from_goods and goods.has(key):
		var g: Dictionary = goods[key]
		var e: Dictionary = g["entry"]
		if String(e["kind"]) == "trade":
			lines.append("%s  [%s]" % [String(e["title"]), String(e.get("sub", ""))])
		else:
			lines.append(InvItems.describe(e))
		if String(e.get("desc", "")) != "" and String(e["kind"]) != "part":
			lines.append(String(e["desc"]))
		var tail := "Price %s" % HubUI.money(int(g["price"]))
		if tab == "buy":
			tail += "  ·  %d left today" % int(g["left"])
		if String(g["why"]) != "":
			tail += "  ·  " + String(g["why"])
		elif HubState.credits < int(g["price"]):
			tail += "  ·  not enough Credits"
		lines.append(tail)
	elif stash.has(key):
		lines.append(InvItems.describe(stash[key]))
		if is_selling():
			var why := sell_block(key)
			lines.append(("%s pays %s" % [String(info()["keeper"]), HubUI.money(sell_price(key))]) if why == "" else "Can't sell: " + why)
	return "\n".join(lines)


func _move_ghost() -> void:
	ghost.position = get_local_mouse_position() + Vector2(14, 10)


func _process(delta: float) -> void:
	if ghost.visible:
		_move_ghost()
	if _flash_t > 0.0:
		_flash_t -= delta
		for k in stash_grid.flash.keys():
			stash_grid.flash[k] = clampf(_flash_t / 1.2, 0.0, 1.0)
		if _flash_t <= 0.0:
			stash_grid.flash.clear()
		stash_grid.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k := (event as InputEventKey).keycode
	var tabs: Array = info()["tabs"]
	if k >= KEY_1 and k <= KEY_3 and k - KEY_1 < tabs.size():
		set_tab(String(tabs[k - KEY_1]))
		get_viewport().set_input_as_handled()
	elif k == KEY_ENTER or k == KEY_KP_ENTER:
		deal()
		get_viewport().set_input_as_handled()
