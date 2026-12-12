class_name SalvageBay
extends Control
## Salvage Bay: the base's loot desk, opened from the garage as a
## full-screen overlay. Sell or break down spare parts, fence valuables,
## crack vault crates with tools (with a reveal animation), and craft or
## buy tools. All rules live in LootVault; this file is presentation only.

signal closed

const ACCENT := Color(1.0, 0.65, 0.2)
const DIM := Color(0.7, 0.7, 0.75)
const BG := Color(0.06, 0.065, 0.08, 0.97)
const PANEL_BG := Color(0.11, 0.12, 0.14)
const CREDIT_COL := Color(1.0, 0.85, 0.3)
const SCRAP_COL := Color(0.8, 0.8, 0.65)
const BAD_COL := Color(1.0, 0.45, 0.35)
const GOOD_COL := Color(0.45, 1.0, 0.5)
const REVEAL_MAX_TIME := 3.0      # longest crate shake, seconds
const DROP_INTERVAL := 0.35

## Skips the shake and pop timing (tests / impatient pilots).
var instant_reveal: bool = false

var credits_label: Label
var scrap_label: Label
var status_label: Label
var tabs: TabContainer
var stash_box: VBoxContainer
var valuables_box: VBoxContainer
var collection_box: VBoxContainer
const COLLECTION_TYPES := ["collectible", "key", "treasure_map"]
var vault_box: VBoxContainer
var tools_box: VBoxContainer
var reveal_layer: Control
var _crate_panel: PanelContainer
var _crate_base_pos: Vector2
var _reveal_tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	LootVault.changed.connect(refresh)
	refresh()


# ------------------------------------------------------------- building
func _label(text: String, size: int, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _box_style(bg: Color, border: Color, width: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(3)
	sb.set_content_margin_all(10)
	return sb


func _button(text: String, cb: Callable, enabled: bool = true, tip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = not enabled
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(0, 32)
	b.pressed.connect(cb)
	return b


func _build() -> void:
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	# Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 24)
	root.add_child(header)
	var titles := VBoxContainer.new()
	titles.add_child(_label("SALVAGE BAY", 28, ACCENT))
	titles.add_child(_label("Fence the haul, crack crates, keep your tools sharp.", 14, DIM))
	header.add_child(titles)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	credits_label = _label("", 22, CREDIT_COL)
	credits_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(credits_label)
	scrap_label = _label("", 22, SCRAP_COL)
	scrap_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(scrap_label)
	var close := _button("CLOSE", close_bay)
	close.custom_minimum_size = Vector2(120, 40)
	close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(close)
	root.add_child(HSeparator.new())

	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.add_theme_font_size_override("font_size", 16)
	root.add_child(tabs)
	stash_box = _add_tab("STASH")
	valuables_box = _add_tab("VALUABLES")
	collection_box = _add_tab("COLLECTION")
	vault_box = _add_tab("VAULT")
	tools_box = _add_tab("TOOLS")

	var status_panel := PanelContainer.new()
	status_panel.add_theme_stylebox_override("panel", _box_style(PANEL_BG, Color(0.25, 0.26, 0.3)))
	root.add_child(status_panel)
	status_label = _label("Welcome to the Salvage Bay.", 15, DIM)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	status_panel.add_child(status_label)

	reveal_layer = Control.new()
	reveal_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	reveal_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	reveal_layer.visible = false
	add_child(reveal_layer)


func _add_tab(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 12)
	scroll.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	m.add_child(v)
	return v


func _clear(box: Node) -> void:
	for c in box.get_children():
		c.queue_free()
		box.remove_child(c)


## A bordered row appended to `box`; returns its HBox for content.
func _row(box: Container, color: Color) -> HBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box_style(PANEL_BG, color))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	p.add_child(h)
	box.add_child(p)
	return h


func _expand(c: Control, min_w: float = 0.0) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.custom_minimum_size.x = min_w
	return c


# -------------------------------------------------------------- refresh
func refresh() -> void:
	if not is_inside_tree():
		return
	credits_label.text = "%d CR" % LootVault.balance("credits")
	scrap_label.text = "%d SCRAP" % LootVault.balance("scrap")
	_refresh_stash()
	_refresh_valuables()
	_refresh_collection()
	_refresh_vault()
	_refresh_tools()


func _refresh_stash() -> void:
	_clear(stash_box)
	stash_box.add_child(_label("Spare parts can be sold for Credits or broken down into Scrap. Parts fitted to your bot are kept.", 14, DIM))
	var ids: Array = []
	for id in LootVault.stash_part_ids():
		if GameState.owned(String(id)) > 0 and not PartDB.get_part(String(id)).is_empty():
			ids.append(String(id))
	ids.sort_custom(func(a: String, b: String) -> bool:
		var ta := Loot.part_tier(a)
		var tb := Loot.part_tier(b)
		return ta > tb if ta != tb else PartDB.part_name(a) < PartDB.part_name(b))
	if ids.is_empty():
		stash_box.add_child(_label("Stash is empty. Go salvage something.", 16, DIM))
	for id in ids:
		var tier := Loot.part_tier(id)
		var col := Loot.tier_color(tier)
		var spare := LootVault.spare_count(id)
		var eq := GameState.count_in_loadout(GameState.loadout, id)
		var h := _row(stash_box, col.darkened(0.55))
		var name_l := _label("%s  [%s]" % [PartDB.part_name(id), Loot.tier_name(tier)], 17, col)
		name_l.tooltip_text = PartDB.describe(id)
		name_l.mouse_filter = Control.MOUSE_FILTER_PASS
		h.add_child(_expand(name_l, 300))
		var count_txt := "x%d" % GameState.owned(id)
		if eq > 0:
			count_txt += "  (%d equipped)" % eq
		h.add_child(_expand(_label(count_txt, 15, DIM), 160))
		if PartDB.is_junk(id):
			h.add_child(_label("Junk: no value", 15, DIM))
			continue
		var sell_v := LootVault.part_sell_value(id)
		var scrap_v := LootVault.part_scrap_value(id)
		var tip := "" if spare > 0 else "Fitted to your bot. Unequip it in the garage first."
		h.add_child(_button("Sell  +%d CR" % sell_v, _do.bind(LootVault.sell_part.bind(id)), spare > 0, tip))
		h.add_child(_button("Break down  +%d Scrap" % scrap_v, _do.bind(LootVault.break_down_part.bind(id)), spare > 0, tip))


func _refresh_valuables() -> void:
	_clear(valuables_box)
	var total := LootVault.valuables_value()
	var top := HBoxContainer.new()
	top.add_child(_expand(_label("Valuables fence for Credits. Components are kept for crafting.", 14, DIM)))
	top.add_child(_button("SELL ALL VALUABLES  +%d CR" % total, _do.bind(LootVault.sell_all_valuables), total > 0))
	valuables_box.add_child(top)
	var ids: Array = []
	for id in LootVault.items:
		if LootVault.item_count(String(id)) > 0 and not COLLECTION_TYPES.has(String(Loot.item_info(String(id)).get("type", ""))):
			ids.append(String(id))
	ids.sort_custom(func(a: String, b: String) -> bool:
		return Loot.item_sell_value(a) > Loot.item_sell_value(b))
	if ids.is_empty():
		valuables_box.add_child(_label("Nothing here yet. Search bags, lockers and safes out in the yard.", 16, DIM))
	for id in ids:
		var info := Loot.item_info(id)
		var col := Loot.tier_color(int(info.get("tier", 1)))
		var n := LootVault.item_count(id)
		var h := _row(valuables_box, col.darkened(0.55))
		var name_l := _label("%s  x%d" % [Loot.item_name(id), n], 17, col)
		h.add_child(_expand(name_l, 260))
		h.add_child(_expand(_label(String(info.get("desc", "")), 14, DIM), 320))
		if String(info.get("type", "")) != "valuable":
			h.add_child(_label("Component: keep for crafting", 14, ACCENT))
			continue
		var each := Loot.item_sell_value(id)
		h.add_child(_button("Sell 1  +%d CR" % each, _do.bind(LootVault.sell_item.bind(id, 1))))
		if n > 1:
			h.add_child(_button("Sell %d  +%d CR" % [n, each * n], _do.bind(LootVault.sell_item.bind(id, n))))


## Collectibles (with set progress), keys and treasure maps.
func _refresh_collection() -> void:
	_clear(collection_box)
	collection_box.add_child(_label("Collectibles sell one by one, or as a full set for a collector's bonus. Keys open locked rooms out in the yard; treasure maps mark dig sites. Both work straight from here: no need to carry them.", 14, DIM))
	var sets: Dictionary = Loot.section("collection_sets")
	for sid in sets:
		var st: Dictionary = sets[sid]
		var prog := LootVault.set_progress(String(sid))
		var head := _row(collection_box, Color(0.16, 0.15, 0.12))
		var done := bool(prog["complete"])
		head.add_child(_expand(_label("%s   %d / %d" % [String(st.get("name", sid)), int(prog["have"]), int(prog["total"])], 18, ACCENT if done else Color.WHITE), 300))
		head.add_child(_expand(_label("Set bonus +%d CR" % int(prog["bonus"]), 14, CREDIT_COL), 140))
		head.add_child(_button("SELL FULL SET  +%d CR" % (int(prog["value"]) + int(prog["bonus"])), _do.bind(LootVault.sell_set.bind(String(sid))), done))
		var strip := HFlowContainer.new()
		strip.add_theme_constant_override("separation", 6)
		collection_box.add_child(strip)
		for pid in st.get("items", []):
			var info := Loot.item_info(String(pid))
			var have := LootVault.item_count(String(pid))
			var col := Loot.tier_color(int(info.get("tier", 1)))
			var chip := PanelContainer.new()
			chip.add_theme_stylebox_override("panel", _box_style(col.darkened(0.6) if have > 0 else Color(0.08, 0.08, 0.09), col if have > 0 else Color(0.22, 0.22, 0.24), 2 if have > 0 else 1))
			var l := _label(("%s%s" % [Loot.item_name(String(pid)), "  x%d" % have if have > 1 else ""]) if have > 0 else "? ? ?", 13, col if have > 0 else DIM)
			l.tooltip_text = String(info.get("desc", ""))
			l.mouse_filter = Control.MOUSE_FILTER_PASS
			chip.add_child(l)
			strip.add_child(chip)
	var ids: Array = []
	for id in LootVault.items:
		if LootVault.item_count(String(id)) > 0 and COLLECTION_TYPES.has(String(Loot.item_info(String(id)).get("type", ""))):
			ids.append(String(id))
	ids.sort_custom(func(a: String, b: String) -> bool:
		var ta := COLLECTION_TYPES.find(String(Loot.item_info(a).get("type", "")))
		var tb := COLLECTION_TYPES.find(String(Loot.item_info(b).get("type", "")))
		return ta < tb if ta != tb else Loot.item_sell_value(a) > Loot.item_sell_value(b))
	collection_box.add_child(HSeparator.new())
	if ids.is_empty():
		collection_box.add_child(_label("No collectibles, keys or maps yet. Try registers, safes, couriers and locked rooms.", 16, DIM))
	for id in ids:
		var info := Loot.item_info(id)
		var t := String(info.get("type", ""))
		var col := Loot.tier_color(int(info.get("tier", 1)))
		var n := LootVault.item_count(id)
		var h := _row(collection_box, col.darkened(0.55))
		var tag: String = {"collectible": String(info.get("category", "collectible")).capitalize(), "key": "Key", "treasure_map": "Treasure map"}.get(t, t)
		h.add_child(_expand(_label("%s  x%d" % [Loot.item_name(id), n], 17, col), 280))
		h.add_child(_expand(_label("[%s %s]  %s" % [Loot.tier_name(int(info.get("tier", 1))), tag, String(info.get("desc", ""))], 13, DIM), 380))
		var each := Loot.item_sell_value(id)
		if each > 0 and t == "collectible":
			h.add_child(_button("Sell 1  +%d CR" % each, _do.bind(LootVault.sell_item.bind(id, 1))))
		elif t != "collectible":
			h.add_child(_label("Used in the yard", 14, ACCENT))


func _refresh_vault() -> void:
	_clear(vault_box)
	var max_slots := int(Loot.section("vault").get("max_slots", 12))
	var top := HBoxContainer.new()
	top.add_child(_expand(_label("Vault %d / %d slots used. Crates need a tool to crack; the weakest tool that fits is used." % [LootVault.vault.size(), LootVault.vault_slots], 14, DIM)))
	var cost := LootVault.next_slot_cost()
	if cost < 0:
		top.add_child(_button("Vault maxed (%d)" % max_slots, func() -> void: pass, false))
	else:
		top.add_child(_button("BUY SLOT  %d CR" % cost, _do.bind(LootVault.buy_vault_slot), LootVault.balance("credits") >= cost,
			"Next slot costs %d Credits." % cost))
	vault_box.add_child(top)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	vault_box.add_child(grid)
	for i in max_slots:
		grid.add_child(_vault_cell(i))


func _vault_cell(i: int) -> Control:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(250, 150)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	if i >= LootVault.vault_slots:
		p.add_theme_stylebox_override("panel", _box_style(Color(0.07, 0.07, 0.08), Color(0.15, 0.15, 0.17)))
		v.add_child(_label("LOCKED SLOT", 15, Color(0.35, 0.35, 0.38)))
		return p
	if i >= LootVault.vault.size():
		p.add_theme_stylebox_override("panel", _box_style(Color(0.09, 0.095, 0.11), Color(0.25, 0.26, 0.3)))
		v.add_child(_label("EMPTY SLOT", 15, DIM))
		v.add_child(_label("Bring crates home from the red zone.", 13, Color(0.5, 0.5, 0.55)))
		return p
	var tier := int(LootVault.vault[i].get("tier", 1))
	var info := Loot.crate_info(tier)
	var ccol := Color(0.5, 0.5, 0.5)
	var c: Array = info.get("color", [0.5, 0.5, 0.5])
	ccol = Color(float(c[0]), float(c[1]), float(c[2]))
	var rim := Loot.crate_color(tier)
	p.add_theme_stylebox_override("panel", _box_style(ccol.darkened(0.45), rim, 2))
	v.add_child(_label(String(info.get("name", "Crate")).to_upper(), 18, rim))
	v.add_child(_label("Tier %d  |  floor: %s+" % [tier, Loot.tier_name(int(info.get("floor", 1)))], 13, DIM))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(spacer)
	var tool := LootVault.best_tool_for(tier)
	if tool == "":
		v.add_child(_button("Need %s" % Loot.item_name(LootVault.tool_needed_for(tier)), func() -> void: pass, false))
	else:
		v.add_child(_button("OPEN  (%s, %d left)" % [Loot.item_name(tool), LootVault.tool_charges(tool)], open_crate.bind(i)))
	return p


func _refresh_tools() -> void:
	_clear(tools_box)
	tools_box.add_child(_label("Cracking tools open vault crates. Each use spends one charge.", 14, DIM))
	var all := Loot.section("tools")
	var ids: Array = all.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return int(all[a].get("opens", 0)) < int(all[b].get("opens", 0)))
	for id in ids:
		var t: Dictionary = all[id]
		var info := Loot.item_info(String(id))
		var col := Loot.crate_color(int(t.get("opens", 1)))
		var h := _row(tools_box, col.darkened(0.55))
		var left := VBoxContainer.new()
		left.add_child(_label(Loot.item_name(String(id)), 17, col))
		var nc := int(t.get("charges", 1))
		left.add_child(_label("%s  %d charge%s per tool." % [String(info.get("desc", "")), nc, "" if nc == 1 else "s"], 13, DIM))
		h.add_child(_expand(left, 320))
		var copies := (LootVault.tools.get(id, []) as Array).size()
		var owned_txt := "Owned: %d (%d charges)" % [copies, LootVault.tool_charges(String(id))] if copies > 0 else "Not owned"
		h.add_child(_expand(_label(owned_txt, 15, GOOD_COL if copies > 0 else DIM), 200))
		var craft: Dictionary = t.get("craft", {})
		if not craft.is_empty():
			var can := LootVault.can_craft(String(id))
			h.add_child(_button("Craft  %s" % _cost_text(craft), _do.bind(LootVault.craft_tool.bind(String(id))), can["ok"], String(can["msg"])))
		var buy := int(t.get("buy", 0))
		if buy > 0:
			h.add_child(_button("Buy  %d CR" % buy, _do.bind(LootVault.buy_tool.bind(String(id))), LootVault.balance("credits") >= buy))
		if craft.is_empty() and buy <= 0:
			h.add_child(_label("Found only in the field", 14, ACCENT))


func _cost_text(craft: Dictionary) -> String:
	var parts: Array[String] = []
	if int(craft.get("scrap", 0)) > 0:
		parts.append("%d Scrap" % int(craft["scrap"]))
	if int(craft.get("credits", 0)) > 0:
		parts.append("%d CR" % int(craft["credits"]))
	var need: Dictionary = craft.get("items", {})
	for item_id in need:
		parts.append("%dx %s" % [int(need[item_id]), Loot.item_name(String(item_id))])
	return ", ".join(parts)


# -------------------------------------------------------------- actions
## Runs a LootVault operation and shows its message.
func _do(op: Callable) -> void:
	var r: Dictionary = op.call()
	show_status(String(r.get("msg", "")), bool(r.get("ok", false)))
	refresh()


func show_status(msg: String, ok: bool = true) -> void:
	status_label.text = msg
	status_label.add_theme_color_override("font_color", GOOD_COL if ok else BAD_COL)


func open_crate(index: int) -> Dictionary:
	if reveal_layer.visible:
		return {"ok": false, "msg": "Already cracking a crate."}
	var tier := int(LootVault.vault[index].get("tier", 1)) if index < LootVault.vault.size() else 1
	var r := LootVault.open_crate(index)
	show_status(String(r["msg"]), bool(r["ok"]))
	if r["ok"]:
		_play_reveal(tier, r["drops"], int(r["credits"]), float(r["open_time"]))
	return r


func close_bay() -> void:
	if _reveal_tween and _reveal_tween.is_valid():
		_reveal_tween.kill()
	closed.emit()
	queue_free()


# --------------------------------------------------------------- reveal
## Shake time scales with the crate's open_time so the top tier takes
## REVEAL_MAX_TIME and the others proportionally less.
static func reveal_time(open_time: float) -> float:
	var longest := 1.0
	var crates := Loot.section("crates")
	for k in crates:
		longest = maxf(longest, float(crates[k].get("open_time", 1.0)))
	return clampf(REVEAL_MAX_TIME * open_time / longest, 0.6, REVEAL_MAX_TIME)


func _play_reveal(tier: int, drops: Array, credits_won: int, open_time: float) -> void:
	_clear(reveal_layer)
	reveal_layer.visible = true
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.8)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	reveal_layer.add_child(dim)
	var flash := ColorRect.new()
	flash.color = Color(1, 1, 1, 0)
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	reveal_layer.add_child(center)
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(620, 0)
	col.add_theme_constant_override("separation", 8)
	center.add_child(col)

	var info := Loot.crate_info(tier)
	var c: Array = info.get("color", [0.5, 0.5, 0.5])
	var ccol := Color(float(c[0]), float(c[1]), float(c[2]))
	var rim := Loot.crate_color(tier)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(620, 150)
	col.add_child(holder)
	_crate_panel = PanelContainer.new()
	_crate_panel.add_theme_stylebox_override("panel", _box_style(ccol, rim, 4))
	_crate_panel.size = Vector2(260, 140)
	_crate_base_pos = Vector2(180, 5)
	_crate_panel.position = _crate_base_pos
	_crate_panel.pivot_offset = _crate_panel.size * 0.5
	holder.add_child(_crate_panel)
	var cl := _label("%s\nCRACKING..." % String(info.get("name", "Crate")).to_upper(), 20, Color.WHITE)
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_crate_panel.add_child(cl)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	col.add_child(list)
	var collect := _button("COLLECT", _end_reveal)
	collect.custom_minimum_size = Vector2(0, 44)
	collect.visible = false
	col.add_child(collect)
	reveal_layer.add_child(flash)

	var rows: Array = []
	if credits_won > 0:
		rows.append(_drop_row("+%d Credits" % credits_won, CREDIT_COL, "CREDITS", list))
	for d in drops:
		var tname := ""
		var tier_of := 1
		match String(d["kind"]):
			"part":
				tier_of = Loot.part_tier(String(d["instance"]["id"]))
			"item":
				tier_of = int(Loot.item_info(String(d["id"])).get("tier", 1))
			"gadget":
				tier_of = GadgetDB.tier(String(d["id"]))
			"crate":
				tier_of = int(d["tier"])
		tname = Loot.tier_name(tier_of).to_upper() if String(d["kind"]) != "scrap" else "SCRAP"
		if String(d["kind"]) == "crate":
			tname = "CRATE"
		var row := _drop_row(Loot.describe_drop(d), Loot.drop_color(d), tname, list)
		# Crates flash from Steel (tier 2) up, everything else from Refined.
		var flash_at := 2 if String(d["kind"]) == "crate" else 3
		row.set_meta("flash", tier_of >= flash_at and String(d["kind"]) != "scrap")
		rows.append(row)

	if instant_reveal:
		_crate_panel.visible = false
		for row in rows:
			row.modulate.a = 1.0
		collect.visible = true
		return

	var shake := reveal_time(open_time)
	_reveal_tween = create_tween()
	_reveal_tween.tween_method(_shake_step, 0.0, 1.0, shake)
	_reveal_tween.tween_callback(func() -> void:
		cl.text = "%s\nOPEN" % String(info.get("name", "Crate")).to_upper()
		_crate_panel.position = _crate_base_pos
		_crate_panel.rotation = 0.0)
	_reveal_tween.tween_property(_crate_panel, "modulate:a", 0.35, 0.2)
	for row in rows:
		_reveal_tween.tween_callback(_pop_row.bind(row, flash))
		_reveal_tween.tween_interval(DROP_INTERVAL)
	_reveal_tween.tween_callback(func() -> void: collect.visible = true)


func _drop_row(text: String, color: Color, tag: String, list: VBoxContainer) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box_style(color.darkened(0.8), color, 2))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	p.add_child(h)
	var tag_l := _label(tag, 13, color)
	tag_l.custom_minimum_size.x = 100
	h.add_child(tag_l)
	var l := _label(text, 17, color.lightened(0.2))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	h.add_child(_expand(l))
	p.modulate.a = 0.0
	list.add_child(p)
	return p


func _shake_step(t: float) -> void:
	if not is_instance_valid(_crate_panel):
		return
	var amp := 2.0 + 10.0 * t * t
	_crate_panel.position = _crate_base_pos + Vector2(randf_range(-amp, amp), randf_range(-amp * 0.5, amp * 0.5))
	_crate_panel.rotation = randf_range(-0.03, 0.03) * (1.0 + 3.0 * t)


func _pop_row(row: Control, flash: ColorRect) -> void:
	if not is_instance_valid(row):
		return
	row.pivot_offset = row.size * 0.5
	row.scale = Vector2(0.6, 0.6)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(row, "modulate:a", 1.0, 0.15)
	tw.tween_property(row, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if bool(row.get_meta("flash", false)):
		var sb := row.get_theme_stylebox("panel") as StyleBoxFlat
		flash.color = Color(sb.border_color if sb else Color.WHITE, 0.55)
		var ft := create_tween()
		ft.tween_property(flash, "color:a", 0.0, 0.45)


func _end_reveal() -> void:
	if _reveal_tween and _reveal_tween.is_valid():
		_reveal_tween.kill()
	_clear(reveal_layer)
	reveal_layer.visible = false
	refresh()
