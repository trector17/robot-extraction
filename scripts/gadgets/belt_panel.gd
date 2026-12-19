class_name GadgetBeltPanel
extends Control
## Mech bay overlay for the gadget belt. Opened from one button in the
## garage top bar (make_button). Pick what goes into the 4 belt slots, buy
## gadgets with Credits (HubState ledger) and craft them with Scrap. Uses the
## garage's own style helpers so it matches the bay; it does not change the
## garage layout. Presentation only: rules live in GadgetStock.

signal closed

const Style := preload("res://scripts/garage/garage_style.gd")

var selected_slot: int = 0
var credits_label: Label
var scrap_label: Label
var status_label: Label
var slot_cards: Array = []     # [{panel, icon, name, count, unload, add}]
var rows: Dictionary = {}      # id -> {owned, buy, craft, load}
var _garage: Node
## Set before adding: shown as a mech-bay tab under the top bar (no dim).
var embedded: bool = false


## The top-bar button for the garage (one-line hook in garage.gd).
static func make_button(garage: Node) -> Button:
	var b := Style.button("GADGETS", 15)
	b.name = "GadgetsButton"
	b.custom_minimum_size = Vector2(110, 34)
	refresh_button(b)
	b.pressed.connect(func() -> void: open(garage))
	return b


## Playtest 1 (RUST-10): a death empties the belt and the next run used to
## start with nothing loaded and no reminder. The GADGETS button now says so.
static func refresh_button(b: Button) -> void:
	if b == null or not is_instance_valid(b):
		return
	var empty := GadgetStock.belt_count() <= 0
	b.text = "GADGETS: EMPTY" if empty else "GADGETS"
	b.custom_minimum_size.x = 160.0 if empty else 110.0
	if empty:
		b.add_theme_color_override("font_color", Style.WARN)
	else:
		b.remove_theme_color_override("font_color")
	b.tooltip_text = ("Your gadget belt is empty (a severed link loses it). Buy, craft or load gadgets here before you link in.\n\n" if empty else "") \
		+ "Gadget belt: pick 4 slots of consumables for the next run, buy with Credits, craft with Scrap."


## Opens the panel. In the mech bay (a host with tab_screen) it is the
## GADGETS tab under the top bar; anywhere else it opens over `garage` on
## its own CanvasLayer. Returns it.
static func open(garage: Node) -> GadgetBeltPanel:
	if garage.has_method("tab_screen"):
		garage.call("set_mode", "gadgets")
		return garage.call("tab_screen") as GadgetBeltPanel
	var layer := CanvasLayer.new()
	layer.layer = 10
	layer.name = "GadgetBeltLayer"
	garage.add_child(layer)
	var p := GadgetBeltPanel.new()
	p._garage = garage
	p.closed.connect(func() -> void:
		layer.queue_free()
		if is_instance_valid(garage):
			refresh_button(garage.find_child("GadgetsButton", true, false) as Button)
		if is_instance_valid(garage) and garage.has_method("refresh_all"):
			garage.call("refresh_all"))
	layer.add_child(p)
	return p


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = Style.theme()
	_build()
	refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func close() -> void:
	GameState.save_game()
	closed.emit()


# ------------------------------------------------------------------ build
func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.visible = not embedded
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var frame := Style.panel(Style.PANEL, 14)
	frame.custom_minimum_size = Vector2(1000, 640)
	center.add_child(frame)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	frame.add_child(v)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	v.add_child(top)
	top.add_child(Style.label("GADGET BELT", 22, Style.ACCENT))
	var sub := Style.label("Consumables for the next run. Lost if the link is severed, kept if you extract.", 13, Style.TEXT_DIM)
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(sub)
	credits_label = Style.label("", 17, Color(1.0, 0.85, 0.3))
	credits_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(credits_label)
	scrap_label = Style.label("", 17, Style.SCRAP)
	scrap_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(scrap_label)
	var close_btn := Style.button("CLOSE", 14)
	close_btn.custom_minimum_size = Vector2(90, 32)
	close_btn.pressed.connect(close)
	top.add_child(close_btn)

	v.add_child(Style.header("Belt  (keys 1-4 in a run · Q cycles · F uses)"))
	var belt_row := HBoxContainer.new()
	belt_row.add_theme_constant_override("separation", 10)
	v.add_child(belt_row)
	for i in GadgetDB.belt_slots():
		belt_row.add_child(_slot_card(i))

	v.add_child(Style.hsep())
	v.add_child(Style.header("Catalog"))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	sc.add_child(list)
	for id in GadgetDB.ids():
		list.add_child(_catalog_row(String(id)))

	status_label = Style.label("Pick a belt slot, then Load a gadget into it.", 14, Style.TEXT_DIM)
	v.add_child(status_label)


func _slot_card(i: int) -> Control:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(232, 0)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			select_slot(i))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(h)
	var icon := GadgetIcon.make("", 52)
	h.add_child(icon)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var key := Style.label("SLOT %d" % (i + 1), 12, Style.TEXT_FAINT)
	v.add_child(key)
	var nm := Style.label("", 15)
	nm.clip_text = true
	v.add_child(nm)
	var cnt := Style.label("", 13, Style.TEXT_DIM)
	v.add_child(cnt)
	var btns := HBoxContainer.new()
	v.add_child(btns)
	var add := Style.button("+1", 12)
	add.tooltip_text = "Load one more from the stash"
	add.pressed.connect(func() -> void:
		var id := String(GadgetStock.slot(i)["id"])
		if id != "":
			load_gadget(id, i))
	btns.add_child(add)
	var unload := Style.button("Unload", 12)
	unload.pressed.connect(unload_slot.bind(i))
	btns.add_child(unload)
	slot_cards.append({"panel": p, "icon": icon, "name": nm, "count": cnt, "unload": unload, "add": add})
	return p


func _catalog_row(id: String) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Style.box(Style.PANEL_LIGHT, Style.BORDER, 1, 5, 8))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	p.add_child(h)
	h.add_child(GadgetIcon.make(id, 46))
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 1)
	h.add_child(v)
	var title := Style.rich(15)
	var tc := GadgetDB.tier_color(id)
	var kind: String = {"self": "Instant", "place": "Placed", "throw": "Thrown"}.get(GadgetDB.use_kind(id), "")
	title.text = "[b]%s[/b]  [color=%s]%s[/color]  [color=#8a90a0]%s · stack %d · %ds cooldown[/color]" % [
		GadgetDB.gadget_name(id), Style.hex(tc), GadgetDB.tier_name(id), kind, GadgetDB.stack(id), int(GadgetDB.cooldown(id))]
	v.add_child(title)
	var d := Style.label(GadgetDB.desc(id), 12, Style.TEXT_DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(d)
	var owned := Style.label("", 14)
	owned.custom_minimum_size = Vector2(80, 0)
	owned.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	owned.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(owned)
	var buy := Style.button("Buy %d Cr" % GadgetDB.price(id), 13)
	buy.custom_minimum_size = Vector2(104, 32)
	buy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	buy.pressed.connect(buy_gadget.bind(id))
	h.add_child(buy)
	var craft := Style.button("Craft %d Scrap" % GadgetDB.craft_cost(id), 13)
	craft.custom_minimum_size = Vector2(124, 32)
	craft.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	craft.pressed.connect(craft_gadget.bind(id))
	h.add_child(craft)
	if GadgetDB.loot_only(id):
		buy.text = "Field find"
		buy.tooltip_text = "Not sold or crafted. Drops from containers, wrecks and crates."
		craft.visible = false
	var load_b := Style.accent_button("Load", 13)
	load_b.custom_minimum_size = Vector2(110, 32)
	load_b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	load_b.pressed.connect(func() -> void: load_gadget(id, selected_slot))
	h.add_child(load_b)
	rows[id] = {"owned": owned, "buy": buy, "craft": craft, "load": load_b}
	return p


# ---------------------------------------------------------------- actions
func select_slot(i: int) -> void:
	selected_slot = clampi(i, 0, GadgetDB.belt_slots() - 1)
	refresh()


func buy_gadget(id: String) -> String:
	var err := GadgetStock.buy(id)
	_status(err if err != "" else "Bought %s for %d Cr." % [GadgetDB.gadget_name(id), GadgetDB.price(id)], err == "")
	refresh()
	return err


func craft_gadget(id: String) -> String:
	var err := GadgetStock.craft(id)
	_status(err if err != "" else "Crafted %s for %d Scrap." % [GadgetDB.gadget_name(id), GadgetDB.craft_cost(id)], err == "")
	refresh()
	return err


func load_gadget(id: String, slot: int) -> String:
	var err := GadgetStock.load_slot(slot, id, 1)
	if err == "":
		GameState.save_game()
	_status(err if err != "" else "%s loaded in slot %d." % [GadgetDB.gadget_name(id), slot + 1], err == "")
	refresh()
	return err


func unload_slot(slot: int) -> int:
	var n := GadgetStock.unload_slot(slot)
	if n > 0:
		GameState.save_game()
		_status("Slot %d unloaded (%d back to the stash)." % [slot + 1, n], true)
	refresh()
	return n


func _status(text: String, ok: bool) -> void:
	if status_label:
		status_label.text = text
		status_label.add_theme_color_override("font_color", Style.GOOD if ok else Style.BAD)


# ---------------------------------------------------------------- refresh
func refresh() -> void:
	if credits_label == null:
		return
	credits_label.text = "%d Cr" % HubState.credits
	scrap_label.text = "%d Scrap" % GameState.scrap
	for i in slot_cards.size():
		var card: Dictionary = slot_cards[i]
		var s := GadgetStock.slot(i)
		var id := String(s["id"])
		(card["icon"] as GadgetIcon).set_gadget(id)
		(card["name"] as Label).text = GadgetDB.gadget_name(id) if id != "" else "Empty"
		(card["name"] as Label).add_theme_color_override("font_color", GadgetDB.tier_color(id) if id != "" else Style.TEXT_FAINT)
		(card["count"] as Label).text = "x%d / %d" % [int(s["count"]), GadgetDB.stack(id)] if id != "" else "Load from the catalog"
		(card["unload"] as Button).disabled = id == ""
		(card["add"] as Button).disabled = id == "" or GadgetStock.owned(id) <= 0 or int(s["count"]) >= GadgetDB.stack(id)
		var sel := i == selected_slot
		(card["panel"] as PanelContainer).add_theme_stylebox_override("panel",
			Style.box(Color(0.16, 0.12, 0.08) if sel else Style.PANEL_LIGHT, Style.ACCENT if sel else Style.BORDER, 2 if sel else 1, 6, 8))
	for id in rows:
		var r: Dictionary = rows[id]
		var own := GadgetStock.owned(String(id))
		(r["owned"] as Label).text = "Stash %d" % own
		(r["owned"] as Label).add_theme_color_override("font_color", Style.TEXT if own > 0 else Style.TEXT_FAINT)
		(r["buy"] as Button).disabled = GadgetDB.loot_only(String(id)) or HubState.credits < GadgetDB.price(String(id))
		(r["craft"] as Button).disabled = GameState.scrap < GadgetDB.craft_cost(String(id))
		(r["load"] as Button).text = "Load ▸ %d" % (selected_slot + 1)
		(r["load"] as Button).disabled = own <= 0
