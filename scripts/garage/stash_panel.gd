extends VBoxContainer
## The stash: every spare part as a card in a scrolling grid, with type
## filters, sort order and a name search. Parts fitted to a robot are left
## out, except in the workshop, where the active robot's can be worked on. Emits card signals; the garage
## decides what a click means (fit in build mode, select in workshop mode).

signal card_clicked(uid: String)
signal card_double_clicked(uid: String)
signal card_right_clicked(uid: String)
signal filter_changed(filter: String)

const Style := preload("res://scripts/garage/garage_style.gd")
const Logic := preload("res://scripts/garage/garage_logic.gd")
const PartCard := preload("res://scripts/garage/part_card.gd")

const CARD_MIN_W := 270.0

var filter: String = "all"
var sort: String = "tier"
var search: String = ""
var focus_uid: String = ""
## Returns the slot that clicks fit into (for tooltip comparisons).
var selected_slot_getter: Callable = func() -> String: return ""

## Returns true while fitted parts should be listed too (workshop).
var show_fitted_getter: Callable = func() -> bool: return false

var title_l: Label
var hint_l: Label
var filter_buttons: Dictionary = {}
var sort_button: OptionButton
var search_edit: LineEdit
var scroll: ScrollContainer
var grid: GridContainer
var empty_l: Label
var cards: Dictionary = {}   # uid -> card
## C21: the display order is pinned while the filter and sort stay the same,
## so fitting a part never reshuffles the cards under the cursor. A fresh
## sort (equipped first) happens when the filter or sort changes, or when the
## mech bay opens again.
var _order: Array[String] = []
var _order_key: String = ""


func _init() -> void:
	add_theme_constant_override("separation", 6)
	var head := HBoxContainer.new()
	add_child(head)
	title_l = Style.header("Stash")
	head.add_child(title_l)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	hint_l = Style.label("", 12, Style.TEXT_DIM)
	head.add_child(hint_l)

	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 3)
	add_child(frow)
	var group := ButtonGroup.new()
	for f in Logic.FILTERS:
		var b := Style.button(String(Logic.FILTER_LABELS[f]), 12)
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 28)
		b.button_pressed = f == filter
		b.pressed.connect(set_type_filter.bind(f))
		if f == "locked":
			b.tooltip_text = "Can't fit yet: parts above your assembly tier. Keep them for when you build the next mark."
			b.add_theme_color_override("font_color", Style.BAD.lightened(0.2))
		frow.add_child(b)
		filter_buttons[f] = b

	var srow := HBoxContainer.new()
	add_child(srow)
	search_edit = LineEdit.new()
	search_edit.placeholder_text = "Search parts..."
	search_edit.clear_button_enabled = true
	search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_edit.add_theme_font_size_override("font_size", 13)
	search_edit.text_changed.connect(set_search)
	srow.add_child(search_edit)
	srow.add_child(Style.label("Sort", 12, Style.TEXT_DIM))
	sort_button = OptionButton.new()
	sort_button.focus_mode = Control.FOCUS_NONE
	sort_button.add_theme_font_size_override("font_size", 13)
	for i in Logic.SORTS.size():
		sort_button.add_item(String(Logic.SORT_LABELS[Logic.SORTS[i]]), i)
	sort_button.item_selected.connect(func(i: int) -> void: set_sort(Logic.SORTS[i]))
	srow.add_child(sort_button)

	scroll = ScrollContainer.new()
	scroll.follow_focus = true  # C34: the pad-focused card scrolls into view
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inner)
	grid = GridContainer.new()
	grid.columns = 1
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 5)
	inner.add_child(grid)
	empty_l = Style.label("No parts match. Salvage more in the Outer Yard.", 13, Style.TEXT_FAINT)
	empty_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inner.add_child(empty_l)
	scroll.resized.connect(_update_columns)

	var tip := Style.label("Click: fit to slot · Drag onto a slot · Right-click: workshop", 11, Style.TEXT_FAINT)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(tip)


func _update_columns() -> void:
	var w := scroll.size.x - 12.0
	grid.columns = maxi(1, int(floor(w / CARD_MIN_W)))


func set_type_filter(f: String) -> void:
	if not Logic.FILTERS.has(f):
		return
	filter = f
	# set_pressed_no_signal skips the ButtonGroup, so light only this one
	for k in filter_buttons:
		(filter_buttons[k] as Button).set_pressed_no_signal(k == f)
	refresh()
	filter_changed.emit(f)


func set_sort(s: String) -> void:
	if not Logic.SORTS.has(s):
		return
	sort = s
	sort_button.select(Logic.SORTS.find(s))
	refresh()


func set_search(q: String) -> void:
	search = q.strip_edges().to_lower()
	if search_edit.text.strip_edges().to_lower() != search:
		search_edit.text = q
	refresh()


func set_focus(uid: String) -> void:
	focus_uid = uid
	for u in cards:
		(cards[u] as Control).call("set_selected", u == uid)


## uids currently shown, in display order.
func visible_uids() -> Array[String]:
	var out: Array[String] = []
	for c in grid.get_children():
		if not c.is_queued_for_deletion():
			out.append(String(c.get("uid")))
	return out


func refresh() -> void:
	# C34: a pad-focused card keeps focus across the rebuild.
	var fo := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var refocus := String(fo.get("uid")) if fo != null and fo.get_parent() == grid else ""
	var refocus_at := fo.get_index() if refocus != "" else 0
	for c in grid.get_children():
		grid.remove_child(c)
		c.queue_free()
	cards.clear()
	var sel_slot := String(selected_slot_getter.call())
	var fitted := bool(show_fitted_getter.call())
	var list := Logic.stash(filter, sort, fitted)
	var total := Logic.stash("all", sort, fitted).size()
	# C37: parts stored inside a stashed chassis stay listed, marked IN HOLD.
	var held_uids := {}
	for h in Logic.held(filter, sort):
		held_uids[String(h["uid"])] = true
		list.append(h)
	var key := "%s|%s|%s" % [filter, sort, fitted]
	if key == _order_key:
		list = Logic.keep_order(list, _order)
	_order_key = key
	_order.clear()
	for inst in list:
		_order.append(String(inst["uid"]))
	var keep_scroll := scroll.scroll_vertical
	var shown_held := 0
	for inst in list:
		var uid := String(inst["uid"])
		if search != "":
			var p := PartDB.get_part(String(inst["id"]))
			var hay := (PartDB.part_name(String(inst["id"])) + " " + String(p.get("family", "")) + " " + String(p.get("dmg_type", "")) + " " + String(p.get("kind", ""))).to_lower()
			if hay.find(search) < 0:
				continue
		var card: Control = PartCard.new(uid, Logic.target_slot(uid, sel_slot))
		card.call("set_selected", uid == focus_uid)
		card.connect("clicked", func(u: String) -> void: card_clicked.emit(u))
		card.connect("double_clicked", func(u: String) -> void: card_double_clicked.emit(u))
		card.connect("right_clicked", func(u: String) -> void: card_right_clicked.emit(u))
		grid.add_child(card)
		cards[uid] = card
		if held_uids.has(uid):
			shown_held += 1
	var nheld := Holds.held_parts().size()
	var nloose := cards.size() - shown_held
	title_l.text = "STASH  %d / %d" % [nloose, total] if nloose != total else "STASH  %d PARTS" % total
	if nheld > 0:
		title_l.text += "  +%d IN HOLDS" % nheld
	empty_l.visible = cards.is_empty()
	empty_l.text = "Nothing waiting on a bigger assembly. Every part you own fits." if filter == "locked" else "No parts match. Salvage more in the Outer Yard."
	var nlocked := Logic.stash("locked", sort).size() + Logic.held("locked", sort).size()
	(filter_buttons["locked"] as Button).text = "Can't fit (%d)" % nlocked if nlocked > 0 else "Can't fit"
	if sel_slot != "":
		hint_l.text = "Fitting: %s" % String(PartDB.SLOT_LABELS.get(sel_slot, sel_slot))
	else:
		hint_l.text = ""
	_update_columns()
	# Rebuilding the grid can snap the scroll to the top: put it back (C21).
	if keep_scroll > 0:
		scroll.set_deferred("scroll_vertical", keep_scroll)
	if refocus != "" and not cards.has(refocus) and not cards.is_empty():
		# The focused part was fitted and left the list: focus what took its place.
		refocus = String(grid.get_child(mini(refocus_at, grid.get_child_count() - 1)).get("uid"))
	if refocus != "" and cards.has(refocus) and (cards[refocus] as Control).focus_mode != Control.FOCUS_NONE:
		(cards[refocus] as Control).call_deferred("grab_focus")
