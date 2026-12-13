extends Node3D
## The mech bay (garage). Left: BUILD panel (slots, budgets, set bonuses).
## Centre: 3D turntable preview, or the WORKSHOP tabs in workshop mode.
## Right: the STASH. Bottom centre: deploy controls. Top bar: Scrap balance,
## mode switch and the message line.
##
## Pieces live in scripts/garage/: slot_row, part_card, part_tooltip,
## stats_panel, stash_panel, workshop_panel, bay_view, garage_logic,
## garage_style, meter_bar. Public helpers below (select_slot, equip_part,
## unequip_slot, set_mode, ...) are what the UI calls and what tests drive.

const Style := preload("res://scripts/garage/garage_style.gd")
const Logic := preload("res://scripts/garage/garage_logic.gd")
const SlotRow := preload("res://scripts/garage/slot_row.gd")
const StatsPanel := preload("res://scripts/garage/stats_panel.gd")
const StashPanel := preload("res://scripts/garage/stash_panel.gd")
const WorkshopPanel := preload("res://scripts/garage/workshop_panel.gd")
const BayView := preload("res://scripts/garage/bay_view.gd")
const PaintPanel := preload("res://scripts/garage/paint_panel.gd")
const LoadoutPanel := preload("res://scripts/garage/loadout_panel.gd")

const ARMS: Array[String] = ["weapon_l", "weapon_r"]
const JUNK_TOOLTIP := "Free weak loadout (junk parts can't be lost, sold or stripped). Anything you salvage is kept if you extract."

var mode: String = "build"
var selected_slot: String = ""

var ui: Control
var bay: SubViewportContainer
var slot_rows: Dictionary = {}   # slot -> SlotRow
var stats_panel: VBoxContainer
var stash_panel: VBoxContainer
var workshop_panel: TabContainer
var left_column: Control
var paint_panel: Control
var loadout_panel: Control
var center_stack: Control
var bay_overlay: Control
var mode_buttons: Dictionary = {}
var scrap_label: Label
var record_label: Label
var message_label: Label
var _jury_offer: String = ""   # uid whose next click fits it jury-rigged
var report_label: Label
var build_hint: Label
var deploy_button: Button
var swap_button: Button
var junk_button: Button
var map_button: Button
var map_card: PanelContainer
var reset_button: Button
var _reset_armed: bool = false
var _last_scrap: int = -1
var _shown_loadout: Dictionary = {}
var _shown_paint: Dictionary = {}


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_ui()
	refresh_all()
	RunDebrief.show_if_pending(self)  # progression: end-of-run XP breakdown


# ---------------------------------------------------------------------- UI
func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.theme = Style.theme()
	layer.add_child(ui)
	var bg := ColorRect.new()
	bg.color = Style.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 8
	root.offset_top = 8
	root.offset_right = -8
	root.offset_bottom = -8
	root.add_theme_constant_override("separation", 8)
	ui.add_child(root)

	root.add_child(_build_top_bar())

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	root.add_child(body)

	left_column = _build_left()
	body.add_child(left_column)
	paint_panel = PaintPanel.new()
	paint_panel.visible = false
	paint_panel.size_flags_stretch_ratio = 0.9
	paint_panel.connect("paint_changed", func() -> void:
		_shown_paint = Customize.robot_paint.duplicate(true)
		bay.call("rebuild", GameState.loadout))
	paint_panel.connect("message", func(t: String, ok: bool) -> void: _msg(t, ok))
	body.add_child(paint_panel)
	body.add_child(_build_center())
	body.add_child(_build_right())


func _build_top_bar() -> Control:
	var p := Style.panel(Style.PANEL, 8)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	p.add_child(hb)
	var title := Style.label("SCRAPLINE", 24, Style.ACCENT)
	hb.add_child(title)
	var sub := Style.label("MECH BAY", 15, Style.TEXT_DIM)
	sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(12, 0)
	hb.add_child(gap)
	var group := ButtonGroup.new()
	for m in [["build", "BUILD"], ["workshop", "WORKSHOP"], ["paint", "PAINT"]]:
		var b := Style.button(String(m[1]), 15)
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size = Vector2(120, 34)
		b.button_pressed = m[0] == mode
		b.pressed.connect(set_mode.bind(String(m[0])))
		hb.add_child(b)
		mode_buttons[m[0]] = b
	var inv_btn := Style.button("INVENTORY", 15)  # scripts/inventory/inventory_screen.gd
	inv_btn.custom_minimum_size = Vector2(130, 34)
	inv_btn.tooltip_text = "Stash grid: equip parts and mount or remove attachments."
	inv_btn.pressed.connect(open_inventory)
	hb.add_child(inv_btn)
	var salvage_btn := Style.button("SALVAGE BAY", 15)  # Loot: scripts/loot/salvage_bay.gd
	salvage_btn.custom_minimum_size = Vector2(140, 34)
	salvage_btn.tooltip_text = "Remote fence: sell from home for 60% of hub prices, view your crate vault and craft cracking tools. Gearhead's on Vendor Row pays full price; crack crates at the Pilot Bay crate counter or your Workbench."
	salvage_btn.pressed.connect(_open_salvage_bay)
	hb.add_child(salvage_btn)
	hb.add_child(GadgetBeltPanel.make_button(self))  # gadgets: opens the gadget belt panel
	hb.add_child(PilotScreen.bay_button(self))  # progression: Pilot screen
	message_label = Style.label("", 14, Style.TEXT_DIM)
	message_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# Wraps to two lines so lock / equip messages aren't cut to one word.
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.max_lines_visible = 2
	message_label.custom_minimum_size = Vector2(160, 0)
	message_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hb.add_child(message_label)
	record_label = Style.label("", 13, Style.TEXT_DIM)
	record_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(record_label)
	var sp := PanelContainer.new()
	sp.add_theme_stylebox_override("panel", Style.box(Color(0.16, 0.13, 0.06), Style.SCRAP.darkened(0.4), 1, 5, 10))
	scrap_label = Style.label("0 SCRAP", 22, Style.SCRAP)
	sp.add_child(scrap_label)
	hb.add_child(sp)
	return p


func _build_left() -> Control:
	var p := Style.panel(Style.PANEL, 10)
	p.custom_minimum_size = Vector2(320, 0)
	p.size_flags_horizontal = Control.SIZE_FILL
	p.size_flags_stretch_ratio = 0.9
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	p.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 5)
	sc.add_child(v)
	var hh := HBoxContainer.new()
	v.add_child(hh)
	hh.add_child(Style.header("Build"))
	build_hint = Style.label("", 12, Style.TEXT_FAINT)
	build_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	build_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hh.add_child(build_hint)
	for slot in PartDB.SLOTS:
		var row: Control = SlotRow.new(slot)
		row.connect("selected", select_slot)
		row.connect("unequip_requested", unequip_slot)
		row.connect("part_dropped", func(s: String, u: String) -> void: equip_part(u, s))
		v.add_child(row)
		slot_rows[slot] = row
		if slot == "weapon_l":
			v.add_child(_build_swap_row())
	v.add_child(Style.hsep())
	loadout_panel = LoadoutPanel.new()
	loadout_panel.connect("applied", func(t: String, ok: bool) -> void:
		_msg(t, ok)
		refresh_all())
	v.add_child(loadout_panel)
	v.add_child(Style.hsep())
	stats_panel = StatsPanel.new()
	v.add_child(stats_panel)
	return p


## Small "⇄ Swap arms" button that sits between the two arm rows.
func _build_swap_row() -> Control:
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	swap_button = Style.button("⇄  Swap arms", 12)
	swap_button.custom_minimum_size = Vector2(130, 24)
	swap_button.tooltip_text = "Trade the left- and right-arm weapons.\nYou can also drag one arm onto the other."
	swap_button.pressed.connect(swap_arms)
	h.add_child(swap_button)
	return h


func _build_center() -> Control:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_stretch_ratio = 1.6
	v.add_theme_constant_override("separation", 8)

	center_stack = Control.new()
	center_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_stack.clip_contents = true
	v.add_child(center_stack)

	bay = BayView.new()
	bay.set_anchors_preset(Control.PRESET_FULL_RECT)
	center_stack.add_child(bay)
	var frame := Panel.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", Style.box(Color(0, 0, 0, 0), Style.BORDER, 1, 6, 0))
	center_stack.add_child(frame)

	# Overlays on the bay: last run report (top left) and controls hint (bottom).
	bay_overlay = Control.new()
	bay_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	bay_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_stack.add_child(bay_overlay)
	var rp := PanelContainer.new()
	rp.add_theme_stylebox_override("panel", Style.box(Color(0.05, 0.055, 0.07, 0.82), Style.BORDER, 1, 5, 10))
	rp.position = Vector2(12, 12)
	rp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bay_overlay.add_child(rp)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 2)
	rp.add_child(rv)
	rv.add_child(Style.header("Last run"))
	report_label = Style.label("", 13, Style.TEXT)
	report_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	report_label.custom_minimum_size = Vector2(300, 0)
	rv.add_child(report_label)
	var hint := Style.label("Drag to rotate · Scroll to zoom   |   Tip: cutting weapons (Buzz Saw) detach parts intact. Bullets and lasers break them into scrap.", 12, Style.TEXT_FAINT)
	hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -48
	hint.offset_bottom = -10
	hint.offset_left = 16
	hint.offset_right = -16
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bay_overlay.add_child(hint)

	workshop_panel = WorkshopPanel.new()
	workshop_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	workshop_panel.visible = false
	workshop_panel.connect("action_done", _on_workshop_action)
	workshop_panel.connect("part_focused", func(u: String) -> void: stash_panel.call("set_focus", u))
	center_stack.add_child(workshop_panel)

	# Deploy bar.
	var dp := Style.panel(Style.PANEL, 8)
	v.add_child(dp)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	dp.add_child(hb)
	deploy_button = Style.accent_button("LINK IN: Deploy to Outer Yard", 19)
	deploy_button.custom_minimum_size = Vector2(0, 56)
	deploy_button.clip_text = true
	deploy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deploy_button.size_flags_stretch_ratio = 1.8
	deploy_button.pressed.connect(_on_deploy)
	hb.add_child(deploy_button)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 4)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(side)
	map_button = Style.button("MAP: Rustfield", 14)  # loot: map picker (cycles unlocked maps)
	map_button.clip_text = true
	map_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_button.pressed.connect(_on_cycle_map)
	side.add_child(map_button)
	junk_button = Style.button("Deploy free Junkyard Bot", 14)
	junk_button.tooltip_text = JUNK_TOOLTIP
	junk_button.clip_text = true
	junk_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	junk_button.pressed.connect(func() -> void: GameState.deploy(true))
	side.add_child(junk_button)
	var unplug := Style.button("Unplug: back to your Base", 13)  # Overworld hub
	unplug.tooltip_text = "Take off the headset and walk the hub (casino, arena, vendors)."
	unplug.clip_text = true
	unplug.pressed.connect(func() -> void: GameState.request_scene("hub"))
	side.add_child(unplug)
	reset_button = Style.button("Reset save", 12)
	reset_button.tooltip_text = "Start over as a new pilot (click twice)."
	reset_button.clip_text = true
	reset_button.pressed.connect(_on_reset)
	side.add_child(reset_button)
	return v


func _build_right() -> Control:
	var p := Style.panel(Style.PANEL, 10)
	p.custom_minimum_size = Vector2(360, 0)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = 0.55
	stash_panel = StashPanel.new()
	stash_panel.set("selected_slot_getter", func() -> String: return selected_slot if mode == "build" else "")
	stash_panel.connect("card_clicked", _on_card_clicked)
	stash_panel.connect("card_double_clicked", _on_card_double_clicked)
	stash_panel.connect("card_right_clicked", _on_card_right_clicked)
	stash_panel.connect("filter_changed", _on_filter_changed)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	p.add_child(col)
	stash_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(stash_panel)
	map_card = MapCard.new()   # selected deploy map under the stash
	map_card.cycle_requested.connect(_on_cycle_map)
	col.add_child(map_card)
	return p


# ------------------------------------------------------------ public API
func set_mode(m: String) -> void:
	mode = m
	(mode_buttons[m] as Button).set_pressed_no_signal(true)
	var ws := m == "workshop"
	workshop_panel.visible = ws
	bay.visible = not ws
	bay_overlay.visible = not ws
	left_column.visible = not ws and m != "paint"
	paint_panel.visible = m == "paint"
	refresh_all()


## Selects a slot in the BUILD panel and filters the stash to parts that fit.
## Selecting the selected slot again clears the selection.
func select_slot(slot: String) -> void:
	if mode != "build":
		set_mode("build")
	if slot == selected_slot:
		selected_slot = ""
		stash_panel.call("set_type_filter", "all")
	else:
		selected_slot = slot
		stash_panel.call("set_type_filter", String(PartDB.SLOT_TYPES.get(slot, "all")))
	_refresh_selection()


## Fits an owned part. slot "" picks the slot automatically (see
## garage_logic.target_slot). Returns an error message or "".
func equip_part(uid: String, slot: String = "") -> String:
	if slot == "":
		slot = Logic.target_slot(uid, selected_slot)
	if slot == "":
		return _msg("That part doesn't fit anywhere.", false)
	if GameState.equipped_slot(uid) == slot:
		_msg("%s is already fitted to %s." % [_name(uid), PartDB.SLOT_LABELS[slot]], true)
		return ""
	# A weapon already on one arm, sent to the other (occupied) arm: trade
	# places instead of bumping the other weapon back to the stash.
	var from := GameState.equipped_slot(uid)
	if from in ARMS and slot in ARMS and String(GameState.equipped.get(slot, "")) != "":
		return swap_arms()
	# Over-tier part: the first click explains the lock; if it can be
	# jury-rigged, a second click on the same part fits it that way.
	var tier := int(PartDB.get_part(String(GameState.get_instance(uid).get("id", ""))).get("tier", 0))
	var jury := _jury_offer == uid and HomeBase.can_jury_rig(tier)
	var err := GameState.equip(slot, uid, jury)
	if err != "":
		# Offer the jury-rig only for the tier-lock error itself; any other
		# failure (wrong slot, etc.) shows its real message.
		if not jury and err == HomeBase.tier_block_reason(tier) and HomeBase.can_jury_rig(tier) and GameState.equipped_slot(uid) == "":
			_jury_offer = uid
			_msg("%s. Click it again to jury-rig it: affixes off, condition capped at %d%%." % [HomeBase.tier_lock_label(tier), int(HomeBase.JURY_CONDITION_CAP * 100.0)], false)
			return err
		_jury_offer = ""
		_msg(err, false)
		return err
	_jury_offer = ""
	GameState.save_game()
	if GameState.is_jury_rigged(uid):
		_msg("Jury-rigged %s to %s: affixes off, condition capped at %d%% until %s." % [_name(uid), PartDB.SLOT_LABELS[slot], int(HomeBase.JURY_CONDITION_CAP * 100.0), HomeBase.tier_lock_label(tier).trim_prefix("Needs ")], true)
	else:
		_msg("Fitted %s to %s." % [_name(uid), PartDB.SLOT_LABELS[slot]], true)
	refresh_all()
	return ""


## Trades the left- and right-arm weapons. Returns an error message or "".
func swap_arms() -> String:
	var err := GameState.swap_arms()
	if err != "":
		return _msg(err, false)
	GameState.save_game()
	var l := String(GameState.equipped.get("weapon_l", ""))
	var r := String(GameState.equipped.get("weapon_r", ""))
	_msg("Swapped arms: %s on the left, %s on the right." % [_name(l) if l != "" else "nothing", _name(r) if r != "" else "nothing"], true)
	refresh_all()
	return ""


func unequip_slot(slot: String) -> String:
	if not PartDB.OPTIONAL_SLOTS.has(slot):
		return _msg("The %s can't be left empty." % PartDB.SLOT_LABELS[slot], false)
	var uid := String(GameState.equipped.get(slot, ""))
	var err := GameState.equip(slot, "")
	if err == "":
		GameState.save_game()
		if uid != "":
			_msg("Removed %s from %s." % [_name(uid), PartDB.SLOT_LABELS[slot]], true)
	refresh_all()
	return err


func focus_part(uid: String) -> void:
	stash_panel.call("set_focus", uid)
	workshop_panel.call("set_focus", uid)


func refresh_all() -> void:
	for slot in slot_rows:
		(slot_rows[slot] as Control).call("refresh")
	if swap_button:
		swap_button.disabled = String(GameState.equipped.get("weapon_l", "")) == "" and String(GameState.equipped.get("weapon_r", "")) == ""
	var s := Logic.current_stats()
	var extra: Array = []
	if not GameState.loadout_fits_inventory(GameState.loadout):
		extra.append("Loadout uses parts you don't own.")
	stats_panel.call("refresh", s, extra)
	deploy_button.disabled = (s["errors"] as Array).size() + extra.size() > 0
	_refresh_map_button()
	deploy_button.tooltip_text = "Fix the red items in the BUILD panel first." if deploy_button.disabled else "Deploy this build. Equipped parts wear down; a severed link loses your haul."
	stash_panel.call("refresh")
	if workshop_panel.visible:
		workshop_panel.call("refresh")
	report_label.text = GameState.last_report if GameState.last_report != "" else "No runs yet."
	record_label.text = "RUNS %d  ·  EXTRACTS %d" % [GameState.runs, GameState.extracts]
	_update_scrap()
	_refresh_selection()
	if loadout_panel:
		loadout_panel.call("refresh")
	if _shown_loadout != GameState.loadout or _shown_paint != Customize.robot_paint:
		_shown_loadout = GameState.loadout.duplicate()
		_shown_paint = Customize.robot_paint.duplicate(true)
		bay.call("rebuild", GameState.loadout)


# --------------------------------------------------------------- internals
func _refresh_selection() -> void:
	for slot in slot_rows:
		(slot_rows[slot] as Control).call("set_selected", slot == selected_slot and mode == "build")
	bay.call("set_highlight", selected_slot if mode != "paint" else "")
	if selected_slot != "":
		build_hint.text = "Fitting %s · click again to clear" % String(PartDB.SLOT_LABELS[selected_slot]).to_lower()
	else:
		build_hint.text = "Click a slot to filter the stash"


func _update_scrap() -> void:
	scrap_label.text = "%d SCRAP" % GameState.scrap
	if _last_scrap >= 0 and _last_scrap != GameState.scrap:
		var up := GameState.scrap > _last_scrap
		scrap_label.modulate = Color(0.6, 1.4, 0.6) if up else Color(1.5, 0.6, 0.5)
		var tw := create_tween()
		tw.tween_property(scrap_label, "modulate", Color.WHITE, 0.6)
	_last_scrap = GameState.scrap


func _name(uid: String) -> String:
	return PartDB.part_name(String(GameState.get_instance(uid).get("id", "")))


func _msg(text: String, ok: bool) -> String:
	message_label.text = text
	message_label.tooltip_text = text  # the bar can clip long messages
	message_label.add_theme_color_override("font_color", Style.GOOD if ok else Style.BAD)
	return "" if ok else text


func _on_card_clicked(uid: String) -> void:
	if mode == "workshop":
		focus_part(uid)
	else:
		equip_part(uid)


## A double-click also fires `clicked` first, which already equips in build
## mode, so only workshop mode equips here (one equip per double-click).
func _on_card_double_clicked(uid: String) -> void:
	if mode == "workshop":
		equip_part(uid)


func _on_card_right_clicked(uid: String) -> void:
	if mode != "workshop":
		set_mode("workshop")
	if float(GameState.get_instance(uid).get("condition", 1.0)) < 0.999:
		workshop_panel.call("show_tab", "repair")
	focus_part(uid)


func _on_filter_changed(f: String) -> void:
	if selected_slot != "" and f != String(PartDB.SLOT_TYPES.get(selected_slot, "")):
		selected_slot = ""
		_refresh_selection()


func _on_workshop_action(message: String, ok: bool) -> void:
	_msg(message, ok)
	refresh_all()


## Next (dir 1) or previous (dir -1) unlocked map in data/maps.json order.
func _on_cycle_map(dir: int = 1) -> void:
	var ids := MapDB.map_ids()
	var cur := GameState.current_deploy_map()
	var i := ids.find(cur)
	var d := 1 if dir >= 0 else -1
	for step in range(1, ids.size() + 1):
		var nid := String(ids[posmod(i + step * d, ids.size())])
		if GameState.map_unlocked(nid):
			GameState.set_deploy_map(nid)
			break
	var m := MapDB.get_map(GameState.current_deploy_map())
	_msg("Deploying to %s. %s" % [String(m.get("name", "")), String(m.get("blurb", ""))], true)
	_refresh_map_button()


func _refresh_map_button() -> void:
	if map_button == null:
		return
	var mid := GameState.current_deploy_map()
	var m := MapDB.get_map(mid)
	map_button.text = "MAP: %s  ▸" % String(m.get("name", mid))
	var lines: Array[String] = []
	for id in MapDB.map_ids():
		var mm := MapDB.get_map(String(id))
		var need := int(mm.get("unlock_extracts", 0))
		var state := "unlocked" if GameState.map_unlocked(String(id)) else "locked: %d/%d extractions" % [mini(GameState.extracts, need), need]
		lines.append("%s%s (%s)" % ["> " if id == mid else "  ", String(mm.get("name", id)), state])
	map_button.tooltip_text = "Click to pick the deployment map.\n" + "\n".join(lines)
	deploy_button.text = "LINK IN: Deploy to %s" % String(m.get("name", mid))
	if map_card != null:
		map_card.call("show_map", mid)


func _on_deploy() -> void:
	var s := Logic.current_stats()
	if (s["errors"] as Array).size() > 0 or not GameState.loadout_fits_inventory(GameState.loadout):
		_msg("Build can't deploy yet. Fix the red items in the BUILD panel.", false)
		return
	GameState.deploy(false)


func _on_reset() -> void:
	if not _reset_armed:
		_reset_armed = true
		reset_button.text = "Confirm reset?"
		reset_button.add_theme_color_override("font_color", Style.BAD)
		_msg("Click 'Confirm reset?' to wipe your save and start as a new pilot.", false)
		get_tree().create_timer(4.0).timeout.connect(func() -> void:
			if is_instance_valid(reset_button) and _reset_armed:
				_reset_armed = false
				reset_button.text = "Reset save"
				reset_button.remove_theme_color_override("font_color"))
		return
	_reset_armed = false
	reset_button.text = "Reset save"
	reset_button.remove_theme_color_override("font_color")
	# A new pilot starts clean everywhere: raid save, hub wallet/contracts, loot vault.
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	Customize.forget_part_uids()
	selected_slot = ""
	focus_part("")
	_msg("Save reset. Starter parts restored.", true)
	refresh_all()


## Opens the stash grid inventory over the bay. Returns the screen.
func open_inventory() -> InventoryScreen:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	var screen := InventoryScreen.new().setup_garage()
	screen.closed.connect(func() -> void:
		layer.queue_free()
		refresh_all())
	layer.add_child(screen)
	return screen


func _open_salvage_bay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	var salvage := SalvageBay.new()
	salvage.closed.connect(func() -> void:
		layer.queue_free()
		refresh_all())
	layer.add_child(salvage)
