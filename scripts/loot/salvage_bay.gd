class_name SalvageBay
extends Control
## Salvage Bay: the garage's REMOTE FENCE (design decision D2). Opened from
## the garage as a full-screen overlay. It pays LootVault.fence_rate (60%)
## of the hub price for the exact copy you pick, so selling in person at
## Gearhead's on Vendor Row is always better. It does NOT crack crates or
## break parts down: the vault tab is a read-only view that says where to
## crack them (Pilot Bay crate counter, home Workbench), and break-down
## lives at the Workshop / Recycler. Tools can still be crafted here.
## All rules live in LootVault / VendorLogic; this file is presentation only.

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

var credits_label: Label
var scrap_label: Label
var status_label: Label
var _confirm_key: String = ""   # fence button armed by a first click (sale warning)
var tabs: TabContainer
var stash_box: VBoxContainer
var valuables_box: VBoxContainer
var collection_box: VBoxContainer
const COLLECTION_TYPES := ["collectible", "key", "treasure_map"]
var vault_box: VBoxContainer
var tools_box: VBoxContainer
## Set before adding: shown as a mech-bay tab under the top bar (no
## full-screen backdrop, tighter margins).
var embedded: bool = false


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
	l.add_theme_font_size_override("font_size", UiFont.size(size))  # C125 readable floor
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
	bg.visible = not embedded
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 4 if embedded else 24)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	# Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 24)
	root.add_child(header)
	var titles := VBoxContainer.new()
	titles.add_child(_label("SALVAGE BAY  -  REMOTE FENCE", 28, ACCENT))
	titles.add_child(_label("Sell from home for %d%% of hub prices. Gearhead's on Vendor Row pays full price in person." % roundi(LootVault.fence_rate() * 100), 14, DIM))
	header.add_child(titles)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	# Wallet readouts with currency icon + tooltip (C26).
	var ct := Currency.tag("credits", "", 22, CREDIT_COL)
	ct.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	credits_label = Currency.amount_label(ct)
	header.add_child(ct)
	var st := Currency.tag("scrap", "", 22, SCRAP_COL)
	st.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	scrap_label = Currency.amount_label(st)
	header.add_child(st)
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
	status_label = _label(default_status(), 15, DIM)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	status_panel.add_child(status_label)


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
	credits_label.text = "%d Cr" % LootVault.balance("credits")
	scrap_label.text = "%d Scrap" % LootVault.balance("scrap")
	_refresh_stash()
	_refresh_valuables()
	_refresh_collection()
	_refresh_vault()
	_refresh_tools()


## One row per copy, so you choose exactly which one goes (a starred or
## refined copy is never sold by accident).
func _refresh_stash() -> void:
	_clear(stash_box)
	stash_box.add_child(_label("Fence a spare copy for %d%% of Gearhead's price. Parts fitted to your bot are kept. Break parts down into Scrap at the Workshop." % roundi(LootVault.fence_rate() * 100), 14, DIM))
	var copies := VendorLogic.stash_copies()
	if copies.is_empty():
		stash_box.add_child(_label("Stash is empty. Go salvage something.", 16, DIM))
	for c in copies:
		var uid := String(c["uid"])
		var id := String(c["id"])
		var inst := GameState.get_instance(uid)
		var col := Loot.instance_color(inst)
		var h := _row(stash_box, col.darkened(0.55))
		var in_bay := HomeRecycler.stored_in_bay(uid)
		var name_l := _label(_copy_text(inst) + ("   [in bay %d build]" % (in_bay + 1) if in_bay >= 0 else ""), 17, col)
		name_l.tooltip_text = PartDB.describe(id)
		name_l.mouse_filter = Control.MOUSE_FILTER_PASS
		h.add_child(_expand(name_l, 380))
		var why := VendorLogic.sell_block_reason_uid(uid)
		if why == "Equipped":
			h.add_child(_label("Fitted to your bot", 15, DIM))
			continue
		if why == "Locked":
			h.add_child(_label("Locked (unlock in Workshop)", 15, DIM))
			continue
		if why != "":
			h.add_child(_label("Junk: no value", 15, DIM))
			continue
		h.add_child(_expand(Currency.tag("credits", "Gearhead's: %d CR" % VendorLogic.instance_price(inst), 14, DIM), 150))
		var pwarn := VendorLogic.sale_warning({"kind": "part", "id": id, "uid": uid, "n": 1})
		var pb := _button(("Fence  +%d CR" if _confirm_key != uid else "Sure? Fence  +%d CR") % LootVault.fence_part_value(uid),
			_do_warned.bind(uid, pwarn, LootVault.fence_part.bind(uid)), true, "" if pwarn == "" else _warn_tip(pwarn))
		h.add_child(Currency.on_button(pb, "credits"))
	# C37: parts stored inside a stashed chassis stay listed, so they never
	# look lost. Take one out to fence it.
	for hp in Holds.held_parts():
		var part: Dictionary = hp["part"]
		var pid := String(part.get("id", ""))
		var holder := PartDB.part_name(String((hp["container"] as Dictionary).get("id", "")))
		var hcol := Loot.instance_color(part)
		var hr := _row(stash_box, hcol.darkened(0.7))
		var hl := _label(_copy_text(part), 17, hcol.darkened(0.15))
		hl.tooltip_text = PartDB.describe(pid)
		hl.mouse_filter = Control.MOUSE_FILTER_PASS
		hr.add_child(_expand(hl, 380))
		hr.add_child(_expand(_label("In hold: %s" % holder, 14, DIM), 150))
		hr.add_child(_button("Take out", _take_out_held.bind(String(part.get("uid", "")), holder),
			true, "Move it from the %s's hold back into the stash" % holder))


## "Brawler Hull [Standard]  92%  **  +1  (Keen)" for one stash copy.
static func _copy_text(inst: Dictionary) -> String:
	var s := Loot.describe_instance(inst)
	var stars := int(inst.get("stars", 0))
	if stars > 0:
		s += "  " + "*".repeat(stars)
	var ref := int(inst.get("refine", 0))
	if ref > 0:
		s += "  +%d refined" % ref
	return s


func _refresh_valuables() -> void:
	_clear(valuables_box)
	var total := LootVault.valuables_sale_price(LootVault.fence_rate())
	var top := HBoxContainer.new()
	top.add_child(_expand(_label("The fence takes valuables at %d%% of Gearhead's price. Components are kept for crafting." % roundi(LootVault.fence_rate() * 100), 14, DIM)))
	top.add_child(Currency.on_button(_button("FENCE ALL VALUABLES  +%d CR" % total, _do.bind(LootVault.sell_all_valuables.bind(LootVault.fence_rate())), total > 0), "credits"))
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
		h.add_child(Currency.on_button(_button("Fence 1  +%d CR" % LootVault.item_sale_price(id, 1, LootVault.fence_rate()), _do.bind(LootVault.fence_item.bind(id, 1))), "credits"))
		if n > 1:
			h.add_child(Currency.on_button(_button("Fence %d  +%d CR" % [n, LootVault.item_sale_price(id, n, LootVault.fence_rate())], _do.bind(LootVault.fence_item.bind(id, n))), "credits"))


## Collectibles (with set progress), keys and treasure maps.
func _refresh_collection() -> void:
	_clear(collection_box)
	collection_box.add_child(_label("Collectibles sell one by one, or as a full set for a collector's bonus (full price at Gearhead's, %d%% here), or go into the Collector's Case in your Base for a title and a permanent perk. Keys open locked rooms out in the yard; treasure maps mark dig sites. Both work straight from here: no need to carry them." % roundi(LootVault.fence_rate() * 100), 14, DIM))
	var sets: Dictionary = Loot.section("collection_sets")
	for sid in sets:
		var st: Dictionary = sets[sid]
		var prog := LootVault.set_progress(String(sid))
		var head := _row(collection_box, Color(0.16, 0.15, 0.12))
		var done := bool(prog["complete"])
		head.add_child(_expand(_label("%s   %d / %d" % [String(st.get("name", sid)), int(prog["have"]), int(prog["total"])], 18, ACCENT if done else Color.WHITE), 300))
		head.add_child(_expand(_label("Set bonus +%d CR" % int(prog["bonus"]), 14, CREDIT_COL), 140))
		head.add_child(Currency.on_button(_button("FENCE FULL SET  +%d CR" % LootVault.set_sale_price(String(sid), LootVault.fence_rate()), _do.bind(LootVault.sell_set.bind(String(sid), LootVault.fence_rate())), done), "credits"))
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
	# Keys and maps stowed in a stashed chassis still work in the yard (Keyring).
	var boxes := HoldStock.home_containers()
	for id in Loot.section("items"):
		if ["key", "treasure_map"].has(String(Loot.item_info(String(id)).get("type", ""))) \
				and LootVault.item_count(String(id)) <= 0 and HoldStock.count(boxes, String(id)) > 0:
			ids.append(String(id))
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
		var stowed := HoldStock.count(boxes, id) if t != "collectible" else 0
		h.add_child(_expand(_label("%s  x%d%s" % [Loot.item_name(id), n + stowed, "  (%d in a chassis)" % stowed if stowed > 0 else ""], 17, col), 280))
		h.add_child(_expand(_label("[%s %s]  %s" % [Loot.tier_name(int(info.get("tier", 1))), tag, String(info.get("desc", ""))], 13, DIM), 380))
		var each := Loot.item_sell_value(id)
		if each > 0 and t == "collectible":
			var iwarn := VendorLogic.sale_warning({"kind": "item", "id": id, "n": 1})
			var ck: String = "item:" + str(id)
			var ib := _button(("Fence 1  +%d CR" if _confirm_key != ck else "Sure? Fence 1  +%d CR") % LootVault.item_sale_price(id, 1, LootVault.fence_rate()),
				_do_warned.bind(ck, iwarn, LootVault.fence_item.bind(id, 1)), true, "" if iwarn == "" else _warn_tip(iwarn))
			h.add_child(Currency.on_button(ib, "credits"))
		elif t != "collectible":
			h.add_child(_label("Used in the yard", 14, ACCENT))


func _refresh_vault() -> void:
	_clear(vault_box)
	var max_slots := int(Loot.section("vault").get("max_slots", 12))
	var top := HBoxContainer.new()
	var ov := ("  %d waiting in overflow." % LootVault.overflow.size()) if not LootVault.overflow.is_empty() else ""
	top.add_child(_expand(_label("Vault %d / %d slots used.%s Crack crates at %s." % [LootVault.vault.size(), LootVault.vault_slots, ov, crack_where()], 14, DIM)))
	var cost := LootVault.next_slot_cost()
	if cost < 0:
		top.add_child(_button("Vault maxed (%d)" % max_slots, func() -> void: pass, false))
	else:
		top.add_child(Currency.on_button(_button("BUY SLOT  %d CR" % cost, _do.bind(LootVault.buy_vault_slot), LootVault.balance("credits") >= cost,
			"Next slot costs %d Credits." % cost), "credits"))
	vault_box.add_child(top)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	vault_box.add_child(grid)
	for i in max_slots:
		grid.add_child(_vault_cell(i))
	_refresh_overflow()


## Crates that came home to a full vault wait here (C36), never deleted.
func _refresh_overflow() -> void:
	if LootVault.overflow.is_empty():
		return
	var head := HBoxContainer.new()
	head.add_child(_expand(_label("OVERFLOW: %d crate(s) waiting. Your vault was full when they came home. Free a slot (crack, or buy a slot), then claim them." % LootVault.overflow.size(), 15, ACCENT)))
	var free := LootVault.vault_slots - LootVault.vault.size()
	head.add_child(_button("CLAIM ALL", _do.bind(LootVault.claim_overflow.bind(-1)), free > 0,
		"Move waiting crates into free vault slots." if free > 0 else "No free vault slot."))
	vault_box.add_child(head)
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 12)
	row.add_theme_constant_override("v_separation", 12)
	vault_box.add_child(row)
	for i in LootVault.overflow.size():
		var tier := int(LootVault.overflow[i].get("tier", 1))
		var p := PanelContainer.new()
		p.custom_minimum_size = Vector2(250, 90)
		p.add_theme_stylebox_override("panel", _box_style(Color(0.1, 0.08, 0.06), Loot.crate_color(tier), 2))
		var v := VBoxContainer.new()
		p.add_child(v)
		v.add_child(_label("%s  (tier %d)" % [String(Loot.crate_info(tier).get("name", "Crate")).to_upper(), tier], 16, Loot.crate_color(tier)))
		v.add_child(_button("Claim into vault", _do.bind(LootVault.claim_overflow.bind(i)), free > 0, "" if free > 0 else "No free vault slot."))
		row.add_child(p)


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
		v.add_child(_label("Bring locked crates home from a raid.", 13, Color(0.5, 0.5, 0.55)))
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
		v.add_child(_label("Pilot Bay counter: %d Cr (her %s)" % [BayData.crate_fee(tier), Loot.item_name(LootVault.tool_needed_for(tier))], 13, DIM))
	else:
		v.add_child(_label("Pilot Bay counter: %d Cr with your %s (%d left)" % [BayData.own_tool_fee(tier), Loot.item_name(tool), LootVault.tool_charges(tool)], 13, GOOD_COL))
	if HomeBase.is_built("workbench"):
		v.add_child(_label("Workbench: free with your own tool" if tool != "" else "Workbench: needs %s" % Loot.item_name(LootVault.tool_needed_for(tier)), 13, DIM))
	return p


## The idle status line: fence cut, where crates crack (the Workbench is
## named only once it is built; playtest SELL-3), where parts break down.
static func default_status() -> String:
	return "The fence takes a %d%% cut. Crack crates at %s; break parts down at the Workshop." % [roundi(100 - LootVault.fence_rate() * 100), crack_where()]


## Tools tab "owned" line. Players count charges (one per crack), so charges
## lead: "51 charges (17 tools)" rather than "Owned: 17 (51 charges)" (SMELTER-10).
static func owned_tools_text(copies: int, charges: int) -> String:
	if copies <= 0:
		return "Not owned"
	return "%d charge%s (%d tool%s)" % [charges, "" if charges == 1 else "s", copies, "" if copies == 1 else "s"]


## Where crates can be cracked (hub venues only).
static func crack_where() -> String:
	if HomeBase.is_built("workbench"):
		return "your Workbench (own tools, free) or the Pilot Bay crate counter (fee, cheaper with your own tool)"
	return "the Pilot Bay crate counter (fee, cheaper with your own tool)"


func _refresh_tools() -> void:
	_clear(tools_box)
	tools_box.add_child(_label("Your cracking tools cut the Pilot Bay counter fee (she uses yours, one charge per crate) and work free at a home Workbench.", 14, DIM))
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
		var owned_txt := owned_tools_text(copies, LootVault.tool_charges(String(id)))
		h.add_child(_expand(_label(owned_txt, 15, GOOD_COL if copies > 0 else DIM), 200))
		var craft: Dictionary = t.get("craft", {})
		if not craft.is_empty():
			var can := LootVault.can_craft(String(id))
			var cb := _button("Craft  %s" % _cost_text(craft), _do.bind(LootVault.craft_tool.bind(String(id))), can["ok"], String(can["msg"]))
			if int(craft.get("scrap", 0)) > 0:
				Currency.on_button(cb, "scrap")
			h.add_child(cb)
		var buy := int(t.get("buy", 0))
		if buy > 0:
			h.add_child(Currency.on_button(_button("Buy  %d CR" % buy, _do.bind(LootVault.buy_tool.bind(String(id))), LootVault.balance("credits") >= buy), "credits"))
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
## C37: moves a part from a stashed chassis's hold back into the stash.
func _take_out_held(uid: String, holder: String) -> void:
	var u := Holds.take_out_part(uid)
	if u == "":
		show_status("That part isn't in a hold any more.", false)
	else:
		GameState.save_game()
		show_status("Took %s out of %s's hold." % [PartDB.part_name(String(GameState.get_instance(u).get("id", ""))), holder])
	refresh()


## Runs a LootVault operation and shows its message.
func _do(op: Callable) -> void:
	_confirm_key = ""
	var r: Dictionary = op.call()
	show_status(String(r.get("msg", "")), bool(r.get("ok", false)))
	refresh()


## Fences straight away, or, when `warn` says the sale costs you something
## (a part a stored build uses, the last piece of a complete set), only on a
## second click of the same button (playtest 2 SELL-7, SELL-12).
func _do_warned(key: String, warn: String, op: Callable) -> void:
	if warn != "" and _confirm_key != key:
		_confirm_key = key
		show_status("Careful: %s. Click again to fence it anyway." % warn, false)
		refresh()
		return
	_do(op)


static func _warn_tip(warn: String) -> String:
	return "Careful: %s.\nFencing asks for a second click." % warn


func show_status(msg: String, ok: bool = true) -> void:
	status_label.text = msg
	status_label.add_theme_color_override("font_color", GOOD_COL if ok else BAD_COL)


## Esc closes the bay like the Pilot screen, Inventory and Gadget Belt do,
## instead of opening the pause menu on top of it (playtest 2 SCREEN-9).
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and is_visible_in_tree():
		get_viewport().set_input_as_handled()
		close_bay()


func close_bay() -> void:
	closed.emit()
	queue_free()


# --------------------------------------------------------------- reveal
## Crate reveal timing shared by the hub crate venues (Workbench, Pilot Bay).
## Shake time scales with the crate's open_time so the top tier takes
## REVEAL_MAX_TIME and the others proportionally less.
static func reveal_time(open_time: float) -> float:
	var longest := 1.0
	var crates := Loot.section("crates")
	for k in crates:
		longest = maxf(longest, float(crates[k].get("open_time", 1.0)))
	return clampf(REVEAL_MAX_TIME * open_time / longest, 0.6, REVEAL_MAX_TIME)
