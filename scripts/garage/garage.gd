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
const IDLE_MESSAGE := "Click a build slot, then a stash part to fit it. Drag parts onto slots, or onto the other arm to swap."
## Pre-deploy checklist entries (C3): [key, label, slot to select on click].
const CHECKS := [["chassis", "Chassis", "chassis"], ["legs", "Locomotion", "legs"], ["core", "Core", "core"], ["weapon", "Weapon", "weapon_l"], ["power", "Power", "core"], ["condition", "Condition", ""], ["owned", "Parts owned", ""]]
## Below this condition a fitted part makes the checklist warn (NEWBIE-1).
const WORN_WARN := 0.5
const JUNK_TOOLTIP := "Free weak loadout (junk parts can't be lost, sold or stripped). Anything you salvage is kept if you extract.\nZero risk, so it earns half XP and half raid Fame, and never gets the Red Yard XP bonus."
## Pre-deploy checklist note for the free bot (C41).
const JUNK_NOTE := "Junkyard bot: half XP"

var mode: String = "build"
var selected_slot: String = ""

var ui: Control
var bay: SubViewportContainer
var inspection: Control
var inspect_button: Button
var workbench: VBoxContainer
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
var missions_button: Button
## Tabs that show a full screen in the body under the top bar instead of
## the bay (they used to open as full-window overlays).
const TAB_MODES := ["inventory", "salvage", "gadgets", "pilot"]
var body: HBoxContainer   # build / workshop / paint content
var tab_host: Control     # holds the embedded screen of a TAB_MODES tab
var _tab_screen: Control
var scrap_label: Label
var credits_tag: HBoxContainer   # Credits readout next to Scrap (C26)
var record_label: Label
var message_label: Label
var _jury_offer: String = ""   # uid whose next click fits it jury-rigged
var build_hint: Label
var build_more: Button  # "▼ Budgets & stats below" cue on a clipped Build column (TAGBJ-12)
var build_scroll: ScrollContainer
var deploy_button: Button
var check_row: HBoxContainer
var check_pills: Dictionary = {}   # key -> Button
var deploy_reason: Label
var recall_pill: Label
var bag_pill: Button  # C84: pre-run loadout bag on the checklist (opens LoadoutBagPanel)
var streak_pill: Label  # C58: extract streak and the next extract's bonus
var stake_label: Label  # C29: "At stake: N Cr fitted in the Red Yard" beside LINK IN
var swap_button: Button
var junk_button: Button
var map_button: MapButton   # hover = the map card (no permanent card under the stash)
var _last_scrap: int = -1
var _shown_loadout: Dictionary = {}
var _shown_paint: Dictionary = {}


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_ui()
	# C34: D-pad / stick focus over the slot rows, stash cards and buttons
	# while a gamepad is in use (A press, X workshop on a card, B back).
	PadFocus.attach(ui, func() -> Control: return slot_rows.get(selected_slot if selected_slot != "" else "chassis") as Control)
	refresh_all()
	add_child(TrainingCoach.new())  # training: foreman comms card (scripts/garage/training_coach.gd)
	RunDebrief.show_if_pending(self)  # progression: end-of-run XP breakdown
	LinkSequence.wake_in_garage(self)  # C60: the pilot wakes in the pod; the haul cart rolls in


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
	workbench = root
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 8
	root.offset_top = 8
	root.offset_right = -8
	root.offset_bottom = -8
	root.add_theme_constant_override("separation", 8)
	ui.add_child(root)

	root.add_child(_build_top_bar())

	body = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	root.add_child(body)
	tab_host = Control.new()
	tab_host.name = "TabHost"
	tab_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tab_host.visible = false
	root.add_child(tab_host)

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
	# Flows onto a second row when the window (or UI scale) leaves too little
	# width, instead of pushing the Scrap counter off screen (C1).
	var hb := HFlowContainer.new()
	hb.add_theme_constant_override("h_separation", 12)
	hb.add_theme_constant_override("v_separation", 6)
	p.add_child(hb)
	var title := Style.label("SCRAPLINE", 24, Style.ACCENT)
	title.add_theme_font_override("font", Style.HEADLINE)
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
		b.custom_minimum_size = Vector2(112, 34)
		b.button_pressed = m[0] == mode
		b.pressed.connect(set_mode.bind(String(m[0])))
		hb.add_child(b)
		mode_buttons[m[0]] = b
	# Tab screens: same ButtonGroup, each shows its screen under the top bar.
	var inv_btn := Style.button("INVENTORY", 15)  # scripts/inventory/inventory_screen.gd
	inv_btn.custom_minimum_size = Vector2(124, 34)
	inv_btn.tooltip_text = "Stash grid: equip parts and mount or remove attachments."
	inv_btn.pressed.connect(set_mode.bind("inventory"))
	var salvage_btn := Style.button("SALVAGE BAY", 15)  # Loot: scripts/loot/salvage_bay.gd
	salvage_btn.custom_minimum_size = Vector2(136, 34)
	salvage_btn.tooltip_text = "Remote fence: sell from home for 60% of hub prices, view your crate vault and craft cracking tools. Gearhead's on Vendor Row pays full price; crack crates at the Pilot Bay crate counter or your Workbench."
	salvage_btn.pressed.connect(set_mode.bind("salvage"))
	var tab_btns := {
		"inventory": inv_btn,
		"salvage": salvage_btn,
		"gadgets": GadgetBeltPanel.make_button(self),  # its press routes to set_mode("gadgets")
		"pilot": PilotScreen.bay_button(self),  # its press routes to set_mode("pilot")
	}
	for k: String in tab_btns:
		var tb := tab_btns[k] as Button
		tb.toggle_mode = true
		tb.button_group = group
		tb.button_pressed = k == mode
		hb.add_child(tb)
		mode_buttons[k] = tb
	missions_button = MissionsScreen.bay_button(self)  # missions: story chains, an overlay (scripts/missions/missions_screen.gd), not a bay tab
	hb.add_child(missions_button)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(fill)
	record_label = Style.label("", 13, Style.TEXT_DIM)
	record_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(record_label)
	var sp := PanelContainer.new()
	sp.add_theme_stylebox_override("panel", Style.box(Color(0.16, 0.13, 0.06), Style.SCRAP.darkened(0.4), 1, 5, 10))
	# Both wallets the bay deals in, named like the hub names them, each with
	# its icon and a tooltip saying where it comes from and goes (C26).
	var wallet := HBoxContainer.new()
	wallet.add_theme_constant_override("separation", 10)
	sp.add_child(wallet)
	credits_tag = Currency.tag("credits", "0 Cr", 18)
	wallet.add_child(credits_tag)
	var scrap_tag := Currency.tag("scrap", "0 Scrap", 18, Style.SCRAP)
	scrap_label = Currency.amount_label(scrap_tag)
	wallet.add_child(scrap_tag)
	hb.add_child(sp)
	return p


## Full-width message bar above the bay: every equip / lock / workshop
## message lands here in full (C2). It used to be squeezed into the top bar
## and cut to one word ("Fit", "Re", "Tie").
func _build_message_bar() -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Style.box(Color(0.07, 0.075, 0.09, 0.96), Style.BORDER, 1, 5, 6))
	message_label = Style.label(IDLE_MESSAGE, 15, Style.TEXT_FAINT)
	message_label.name = "MessageBar"
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message_label.max_lines_visible = 2
	message_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message_label.custom_minimum_size = Vector2(0, 22)
	p.add_child(message_label)
	return p


func _build_left() -> Control:
	var p := Style.panel(Style.PANEL, 10)
	p.custom_minimum_size = Vector2(320, 0)
	p.size_flags_horizontal = Control.SIZE_FILL
	p.size_flags_stretch_ratio = 0.9
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true  # C34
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
		row.connect("recall_toggled", toggle_recall)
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
	# At 16:9 the Budgets bars and stats sit below the fold and the thin
	# scrollbar only shows on hover (playtest 2 TAGBJ-12): a small pill at the
	# bottom edge says there is more and scrolls to it.
	build_scroll = sc
	build_more = Style.button("▼ Budgets & stats below", 13)
	build_more.name = "BuildMore"
	build_more.focus_mode = Control.FOCUS_NONE
	build_more.size_flags_vertical = Control.SIZE_SHRINK_END
	build_more.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	build_more.tooltip_text = "Scroll the Build column to the weight / power budgets and build stats."
	build_more.pressed.connect(func() -> void: sc.scroll_vertical = int(sc.get_v_scroll_bar().max_value))
	p.add_child(build_more)
	sc.get_v_scroll_bar().changed.connect(_update_build_more)
	sc.get_v_scroll_bar().value_changed.connect(func(_v: float) -> void: _update_build_more())
	_update_build_more.call_deferred()
	return p


## Shows the "more below" pill while the Build column hides content under
## its bottom edge.
func _update_build_more() -> void:
	if build_more == null or build_scroll == null:
		return
	var bar := build_scroll.get_v_scroll_bar()
	build_more.visible = bar.max_value - bar.page - bar.value > 24.0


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


## Reuse the live rig, including paint and camera pose, in inspection.
func set_inspection(open: bool) -> void:
	if open == (inspection != null):
		return
	if open:
		inspection = Control.new()
		ui.add_child(inspection)
		inspection.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bay.reparent(inspection, false)
		bay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bay.call("set_highlight", "")
		workbench.hide()
		var close := Style.button("BACK TO BAY", 20)
		close.pressed.connect(set_inspection.bind(false))
		inspection.add_child(close)
		close.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		close.offset_left = -188
		close.offset_right = -32
		close.offset_top = 32
		close.offset_bottom = 80
		close.focus_mode = Control.FOCUS_ALL
		close.grab_focus()
		var part_name := PartDB.part_name(String(GameState.loadout.get("chassis", "")))
		var plate := Style.label(part_name.to_upper(), 46, Style.TEXT)
		plate.add_theme_font_override("font", Style.HEADLINE)
		plate.add_theme_constant_override("outline_size", 6)
		plate.position = Vector2(32, 24)
		inspection.add_child(plate)
	else:
		bay.reparent(center_stack, false)
		center_stack.move_child(bay, 0)
		bay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bay.call("set_highlight", selected_slot if mode != "paint" else "")
		inspection.queue_free()
		inspection = null
		workbench.show()
		if inspect_button.focus_mode != Control.FOCUS_NONE:
			inspect_button.grab_focus()


func _input(event: InputEvent) -> void:
	if inspection and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		set_inspection(false)


func _build_center() -> Control:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_stretch_ratio = 1.6
	v.add_theme_constant_override("separation", 8)
	v.add_child(_build_message_bar())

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

	# Overlays on the bay: controls hint (bottom). The last run report lives on the base Run Board.
	bay_overlay = Control.new()
	bay_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	bay_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_stack.add_child(bay_overlay)
	var hint := Style.label("Drag to rotate    /    Scroll to zoom", 15, Color.WHITE)
	hint.add_theme_constant_override("outline_size", 6)
	hint.add_theme_color_override("font_outline_color", Color("060a0dcc"))
	hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -33
	hint.offset_bottom = -10
	hint.offset_left = 16
	hint.offset_right = -16
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bay_overlay.add_child(hint)
	inspect_button = Style.button("INSPECT", 19)
	inspect_button.pressed.connect(set_inspection.bind(true))
	bay_overlay.add_child(inspect_button)
	inspect_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	inspect_button.offset_left = -116
	inspect_button.offset_right = -12
	inspect_button.offset_top = 12
	inspect_button.offset_bottom = 51

	workshop_panel = WorkshopPanel.new()
	workshop_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	workshop_panel.visible = false
	workshop_panel.connect("action_done", _on_workshop_action)
	workshop_panel.connect("part_focused", func(u: String) -> void: stash_panel.call("set_focus", u))
	center_stack.add_child(workshop_panel)

	# Deploy bar.
	var dp := Style.panel(Style.PANEL, 8)
	v.add_child(dp)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 6)
	dp.add_child(dv)
	dv.add_child(_build_checklist())
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	dv.add_child(hb)
	deploy_button = Style.accent_button("LINK IN: Deploy to %s" % String(MapDB.get_map(GameState.current_deploy_map()).get("name", "the yard")), 19)
	deploy_button.custom_minimum_size = Vector2(0, 56)
	deploy_button.clip_text = true
	deploy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deploy_button.size_flags_stretch_ratio = 1.8
	deploy_button.pressed.connect(_on_deploy)
	# A disabled Button never emits pressed, so catch the click here and point
	# at what blocks it (playtest 2 SCREEN-7).
	deploy_button.gui_input.connect(_on_deploy_gui_input)
	hb.add_child(deploy_button)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 4)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(side)
	map_button = MapButton.new()  # loot: map picker (cycles unlocked maps)
	map_button.text = "MAP: Rustfield"
	map_button.add_theme_font_size_override("font_size", UiFont.size(14))
	map_button.focus_mode = Control.FOCUS_NONE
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
	# Starters have no Base: they come back to the public Pilot Bay (Hub.spawn_point).
	var unplug := Style.button("Unplug: back to your Base" if HomeBase.is_unlocked() else "Unplug: back to the Pilot Bay", 13)
	unplug.tooltip_text = "Take off the headset and walk the hub (Plaza, Vendor Row, the Ring, casino, arcade)."
	unplug.clip_text = true
	unplug.pressed.connect(func() -> void: GameState.request_scene("hub"))
	side.add_child(unplug)
	# Reset save lives in Settings > Gameplay > Save now (Tyler 12/18).
	return v


## Pre-deploy checklist strip right above LINK IN (C3). Each pill is green
## when that requirement is met and red when it blocks the deploy; clicking
## a red pill selects the slot that fixes it. When anything is red, the
## first reason is spelled out at the end of the strip and on the button.
func _build_checklist() -> Control:
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 2)
	check_row = HBoxContainer.new()
	wrap.add_child(check_row)
	check_row.name = "DeployChecklist"
	check_row.add_theme_constant_override("separation", 6)
	var head := Style.label("PRE-DEPLOY", 12, Style.TEXT_FAINT)
	head.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	check_row.add_child(head)
	for c in CHECKS:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", UiFont.MIN_SIZE)  # C125
		b.custom_minimum_size = Vector2(0, 24)
		var slot := String(c[2])
		var key := String(c[0])
		b.pressed.connect(func() -> void:
			if key == "condition":
				set_mode("workshop")
				workshop_panel.call("show_tab", "repair")
			elif key == "power" and mode == "build":
				on_power_pill()
			elif slot != "" and mode == "build":
				select_slot(slot))
		check_row.add_child(b)
		check_pills[String(c[0])] = b
	recall_pill = Label.new()
	recall_pill.name = "RecallPill"
	recall_pill.add_theme_font_size_override("font_size", UiFont.MIN_SIZE)  # C125
	recall_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	recall_pill.mouse_filter = Control.MOUSE_FILTER_STOP
	check_row.add_child(recall_pill)
	bag_pill = Button.new()
	bag_pill.name = "BagPill"
	bag_pill.focus_mode = Control.FOCUS_NONE
	bag_pill.add_theme_font_size_override("font_size", UiFont.MIN_SIZE)  # C125
	bag_pill.custom_minimum_size = Vector2(0, 24)
	bag_pill.pressed.connect(open_loadout_bag)
	stake_label = Style.label("", 12, Currency.color("credits"))
	stake_label.name = "StakeLabel"
	stake_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stake_label.mouse_filter = Control.MOUSE_FILTER_STOP
	deploy_reason = Style.label("", 13, Style.BAD)
	deploy_reason.name = "DeployReason"
	# Own full-width line so it isn't cut off at 720p, and it takes the mouse
	# so its tooltip (every reason in full) shows (playtest 2 SCREEN-2).
	deploy_reason.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deploy_reason.mouse_filter = Control.MOUSE_FILTER_STOP
	deploy_reason.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	deploy_reason.clip_text = true
	# The reason line shares its row with the junk bot note (C41).
	var reason_row := HBoxContainer.new()
	reason_row.add_theme_constant_override("separation", 10)
	wrap.add_child(reason_row)
	reason_row.add_child(deploy_reason)
	# The stake sits on the reason line, so the pill strip stays inside the
	# fitted bay now that the pills use the 13 px text floor (C125).
	# C84: the loadout bag pill sits with the stake it adds to (the pill
	# strip above has no room left inside the fitted bay).
	reason_row.add_child(bag_pill)
	reason_row.add_child(stake_label)
	# C58: compact streak pill on the reason line beside the stake, so the
	# pill strip doesn't widen the bay; the full rules are in its tooltip.
	streak_pill = Label.new()
	streak_pill.name = "StreakPill"
	streak_pill.add_theme_font_size_override("font_size", UiFont.MIN_SIZE)  # C125
	streak_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	streak_pill.mouse_filter = Control.MOUSE_FILTER_STOP
	reason_row.add_child(streak_pill)
	var junk_note := Label.new()
	junk_note.name = "JunkNote"
	junk_note.text = JUNK_NOTE
	junk_note.add_theme_font_size_override("font_size", UiFont.MIN_SIZE)  # C125
	junk_note.add_theme_color_override("font_color", Style.TEXT_FAINT)
	junk_note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	junk_note.mouse_filter = Control.MOUSE_FILTER_STOP
	junk_note.tooltip_text = "The free Junkyard Bot risks nothing: half XP and half raid Fame, no Red Yard XP bonus, no extract streak (it neither builds nor breaks one), and its junk parts are never lost."
	reason_row.add_child(junk_note)
	return wrap


## Status of each pre-deploy check: key -> {ok, text, why}.
static func deploy_checks(s: Dictionary, owned_ok: bool) -> Dictionary:
	var lo: Dictionary = GameState.loadout
	var out := {}
	var empty := func(slot: String) -> bool: return String(lo.get(slot, "")) == ""
	out["chassis"] = {"ok": not empty.call("chassis"), "short": "fit a chassis", "why": "No chassis fitted. Click CHASSIS and pick one from the stash."}
	out["legs"] = {"ok": not empty.call("legs"), "short": "fit locomotion", "why": "No locomotion fitted. Click LOCOMOTION and pick one from the stash."}
	out["core"] = {"ok": not empty.call("core"), "short": "fit a core", "why": "No core fitted. Click CORE and pick one from the stash."}
	out["weapon"] = {"ok": not (empty.call("weapon_l") and empty.call("weapon_r")), "short": "fit a weapon", "why": "No weapon fitted. Fit at least one arm weapon."}
	var draw := int(s.get("power_draw", 0))
	var output := int(s.get("power_output", 0))
	# With no core the core pill already covers it (playtest 2 SCREEN-3).
	out["power"] = {"ok": draw <= output or empty.call("core"), "text": "Power %d/%d" % [draw, output], "short": "power over budget", "why": "Power over budget (%d / %d). Swap a part or fit a bigger core." % [draw, output]}
	# Worn parts warn but never block (playtest 2 NEWBIE-1).
	var worn := 0
	var lowest := 1.0
	for inst in GameState.equipped_instances().values():
		if not Workshop.is_upgradable(inst):
			continue
		var cond := float(inst["condition"])
		lowest = minf(lowest, cond)
		if cond < WORN_WARN:
			worn += 1
	var fix := "Repair in WORKSHOP (%s)." % Workshop.cost_text(Workshop.equipped_repair_total(), Workshop.equipped_repair_credits())
	if Workshop.field_patch_block() == "":
		fix += " Short on Scrap: the FREE FIELD PATCH there lifts them to %d%%." % int(Workshop.FIELD_PATCH_LEVEL * 100.0)
	out["condition"] = {"ok": true, "warn": worn > 0, "worn": worn, "lowest": lowest,
		"text": "Condition %d%%" % int(floor(lowest * 100.0 + 0.001)),
		"short": "%d worn part%s (lowest %d%%)" % [worn, "" if worn == 1 else "s", int(floor(lowest * 100.0 + 0.001))],
		"why": "%d fitted part%s below %d%%: less health and damage. %s Click to open repairs." % [worn, "" if worn == 1 else "s", int(WORN_WARN * 100.0), fix]}
	out["owned"] = {"ok": owned_ok, "short": "loadout uses parts you don't own", "why": "This loadout uses parts you no longer own. Fit replacements from the stash."}
	return out


func _refresh_checklist(s: Dictionary, owned_ok: bool) -> void:
	if check_row == null:
		return
	var checks := deploy_checks(s, owned_ok)
	var reasons: Array[String] = []
	var shorts: Array[String] = []
	var warns: Array[String] = []
	for c in CHECKS:
		var key := String(c[0])
		var st: Dictionary = checks[key]
		var ok := bool(st["ok"])
		var warn := bool(st.get("warn", false))
		var b: Button = check_pills[key]
		b.text = "%s %s" % ["!" if warn else ("✓" if ok else "✗"), String(st.get("text", c[1]))]
		b.tooltip_text = String(st["why"]) if warn or not ok else "Ready."
		var col: Color = Style.WARN if warn else (Style.GOOD if ok else Style.BAD)
		if warn:
			warns.append(String(st["short"]))
		b.add_theme_color_override("font_color", col)
		b.add_theme_color_override("font_hover_color", col.lightened(0.2))
		b.add_theme_stylebox_override("normal", Style.box(col.darkened(0.82), col.darkened(0.45), 1, 10, 4))
		b.add_theme_stylebox_override("hover", Style.box(col.darkened(0.74), col.darkened(0.3), 1, 10, 4))
		b.add_theme_stylebox_override("pressed", Style.box(col.darkened(0.74), col.darkened(0.3), 1, 10, 4))
		# The "parts owned" pill only shows when it's the problem.
		if key == "owned":
			b.visible = not ok
		if not ok:
			reasons.append(String(st["why"]))
			shorts.append(String(st["short"]))
	# Any other error from the stats (future rules) still blocks and shows.
	for e in s.get("errors", []):
		var known := false
		for k in ["chassis", "locomotion", "core", "weapon", "power"]:
			if String(e).containsn(k):
				known = true
		if not known:
			reasons.append(String(e))
			shorts.append(String(e).trim_suffix("."))
	var fee_why := MapAccess.fee_block(GameState.current_deploy_map())  # C42
	if fee_why != "":
		reasons.append(fee_why)
		shorts.append("entry fee %d Cr" % MapAccess.entry_fee(GameState.current_deploy_map()))
	_refresh_recall_pill()
	_refresh_bag_pill()
	_refresh_streak_pill()
	if reasons.is_empty() and not warns.is_empty():
		deploy_reason.text = "Ready, but %s: repair before you link in (click Condition)." % ", ".join(warns)
		deploy_reason.add_theme_color_override("font_color", Style.WARN)
		deploy_reason.tooltip_text = String(checks["condition"]["why"])
	elif reasons.is_empty():
		deploy_reason.text = "Ready to link in."
		deploy_reason.add_theme_color_override("font_color", Style.GOOD)
		deploy_reason.tooltip_text = ""
	else:
		deploy_reason.text = "Can't link in: " + ", ".join(shorts)
		deploy_reason.add_theme_color_override("font_color", Style.BAD)
		deploy_reason.tooltip_text = "\n".join(reasons)
		deploy_button.text = "LINK IN blocked: fix %d item%s" % [reasons.size(), "" if reasons.size() == 1 else "s"]
		deploy_button.tooltip_text = "\n".join(reasons)


## C84: "BAG 2: ~340 Cr" when spares are packed (amber: they are at risk),
## "BAG: empty" otherwise. Click opens the loadout bag.
func _refresh_bag_pill() -> void:
	if bag_pill == null:
		return
	var st := LoadoutBag.pill()
	bag_pill.text = String(st[0])
	bag_pill.tooltip_text = String(st[1])
	var col: Color = Style.WARN if bool(st[2]) else Style.TEXT_FAINT
	bag_pill.add_theme_color_override("font_color", col)
	bag_pill.add_theme_color_override("font_hover_color", col.lightened(0.2))
	bag_pill.add_theme_stylebox_override("normal", Style.box(col.darkened(0.82), col.darkened(0.45), 1, 10, 4))
	bag_pill.add_theme_stylebox_override("hover", Style.box(col.darkened(0.74), col.darkened(0.3), 1, 10, 4))
	bag_pill.add_theme_stylebox_override("pressed", Style.box(col.darkened(0.74), col.darkened(0.3), 1, 10, 4))


## Opens the pre-run loadout bag over the bay (C84). Returns the panel.
func open_loadout_bag() -> Control:
	return LoadoutBagPanel.open(self)


## C58: streak pill beside the stake. Gold once the streak pays, faint at 0.
func _refresh_streak_pill() -> void:
	if streak_pill == null:
		return
	var n := ExtractStreak.current()
	streak_pill.text = " %s " % ExtractStreak.short_text()
	streak_pill.tooltip_text = "%s\n%s" % [ExtractStreak.status_text(), ExtractStreak.tooltip()]
	var col: Color = Style.TEXT_FAINT if n <= 0 else Color(1.0, 0.78, 0.3)
	streak_pill.add_theme_color_override("font_color", col)
	streak_pill.add_theme_stylebox_override("normal", Style.box(col.darkened(0.85), col.darkened(0.5), 1, 10, 4))


func _refresh_recall_pill() -> void:
	var cap := GameState.recall_capacity()
	var picked := GameState.active_recall_slots()
	var names: Array = []
	for sl in picked.slice(0, cap):
		names.append(String(PartDB.SLOT_LABELS.get(sl, sl)))
	var col := Color(0.4, 1.0, 0.55)
	if cap <= 0:
		recall_pill.text = " RECALL: none "
		col = Style.TEXT_FAINT
	elif names.is_empty():
		recall_pill.text = " RECALL %d: best part%s " % [cap, "" if cap == 1 else "s"]
		col = Style.WARN
	else:
		recall_pill.text = " RECALL %d/%d: %s " % [mini(names.size(), cap), cap, ", ".join(names)]
	recall_pill.add_theme_color_override("font_color", col)
	recall_pill.add_theme_stylebox_override("normal", Style.box(col.darkened(0.82), col.darkened(0.45), 1, 10, 4))
	recall_pill.tooltip_text = ("Recall Tags for a Red Yard death on this map: %d (free tags + spares, max 2 spares).\n" % cap
		+ "Click TAG on a build slot to choose which parts they keep. Untagged ones keep your best parts.")
	if bay:
		bay.call("set_recall_tags", picked.slice(0, cap))


func _build_right() -> Control:
	var p := Style.panel(Style.PANEL, 10)
	p.custom_minimum_size = Vector2(360, 0)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = 0.55
	stash_panel = StashPanel.new()
	stash_panel.set("selected_slot_getter", func() -> String: return selected_slot if mode == "build" else "")
	stash_panel.set("show_fitted_getter", func() -> bool: return mode == "workshop")
	stash_panel.connect("card_clicked", _on_card_clicked)
	stash_panel.connect("card_double_clicked", _on_card_double_clicked)
	stash_panel.connect("card_right_clicked", _on_card_right_clicked)
	stash_panel.connect("filter_changed", _on_filter_changed)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	p.add_child(col)
	stash_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stash_panel.custom_minimum_size = Vector2(0, 240)   # reviewer 12/19: the 6-map ladder squeezed the stash to 0 px at 900p
	col.add_child(stash_panel)
	return p


# ------------------------------------------------------------ public API
func set_mode(m: String) -> void:
	if not Onboarding.tab_unlocked(m):   # a new pilot's bay opens tab by tab (Onboarding)
		_msg("%s unlocks %s." % [String({"salvage": "SALVAGE BAY"}.get(m, m.to_upper())), Onboarding.unlock_note(m)], false)
		m = "build"
	var was := mode
	mode = m
	# set_pressed_no_signal skips the ButtonGroup, so light only this one
	for k in mode_buttons:
		(mode_buttons[k] as Button).set_pressed_no_signal(k == m)
	if was != m and was in TAB_MODES:
		_close_tab_screen(was)
	var tab := m in TAB_MODES
	body.visible = not tab
	tab_host.visible = tab
	if tab:
		if tab_screen() == null:
			_open_tab_screen(m)
		elif _tab_screen.has_method("refresh"):
			_tab_screen.call("refresh")
		refresh_all()
		return
	var ws := m == "workshop"
	workshop_panel.visible = ws
	bay.visible = not ws
	bay_overlay.visible = not ws
	left_column.visible = not ws and m != "paint"
	paint_panel.visible = m == "paint"
	if was != m:   # C106: the new mode's panels fade in
		for c: Control in [workshop_panel if ws else bay_overlay, paint_panel if m == "paint" else left_column]:
			UiMotion.reveal(c)
	refresh_all()


## Selects a slot in the BUILD panel and filters the stash to parts that fit.
## Selecting the selected slot again clears the selection.
## Clips / unclips a Recall Tag on a slot (C7). Returns "" or the error.
func toggle_recall(slot: String) -> String:
	var had := GameState.recall_slots.has(slot)
	var err := GameState.toggle_recall(slot)
	if err != "":
		return _msg(err, false)
	var label := String(PartDB.SLOT_LABELS.get(slot, slot))
	var used := GameState.recall_slots.size()
	var cap := GameState.recall_capacity()
	if had:
		_msg("Unclipped the Recall Tag from %s. %d of %d tag%s clipped on." % [label, used, cap, "" if cap == 1 else "s"], true)
	else:
		_msg("Recall Tag clipped to %s: a Red Yard death keeps this part. %d of %d tag%s clipped on." % [label, used, cap, "" if cap == 1 else "s"], true)
	refresh_all()
	return ""


## Red Power pill: show the cores when one in the stash covers the draw,
## otherwise select the hungriest fitted part and say to swap it
## (playtest 2 SCREEN-5). Returns the slot it selected.
func on_power_pill() -> String:
	var fix := Logic.power_fix()
	var slot := String(fix["slot"])
	if selected_slot == slot:
		selected_slot = ""  # re-clicking the pill keeps the slot selected
	select_slot(slot)
	if fix.has("name"):
		_msg("No core in your stash covers this build's power draw. Swap %s (draws %d power) for a lighter part, or find a bigger core." % [fix["name"], int(fix["power"])], false)
	return slot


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
	if Holds.is_held(uid):
		# C37: a part stored in a stashed chassis's hold comes out first.
		var holder := Holds.holder_name(uid)
		var u := _unhold(uid)
		var err := equip_part(u, slot)
		message_label.text = "Took %s out of %s's hold. %s" % [_name(u), holder, message_label.text]
		message_label.tooltip_text = message_label.text
		refresh_all()
		return err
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
	var before := GameState.equipped.duplicate()
	var err := GameState.equip(slot, uid, jury)
	if err != "":
		# Offer the jury-rig only for the tier-lock error itself; any other
		# failure (wrong slot, etc.) shows its real message.
		if not jury and err == HomeBase.tier_block_reason(tier) and HomeBase.can_jury_rig(tier) and GameState.equipped_slot(uid) == "":
			_jury_offer = uid
			_msg("%s. Click it again to jury-rig it (%s): affixes off, condition capped at %d%%." % [HomeBase.tier_lock_label(tier), HomeBase.jury_cost_text(tier), int(HomeBase.JURY_CONDITION_CAP * 100.0)], false)
			return err
		_jury_offer = ""
		_msg(err, false)
		return err
	_jury_offer = ""
	# Tyler 12/18: the part this one bumped goes to the stash without its mods.
	var moved := GameState.strip_removed_mods(before)
	GameState.save_game()
	SoundKit.cue("part_fit", -6.0, 1.0, 0.1)
	var bumped := String(before.get(slot, ""))
	var mods_note := " Unequipped %s; %s." % [_name(bumped), GameState.mods_moved_text(moved)] if moved > 0 and bumped != "" and bumped != uid else ""
	if GameState.is_jury_rigged(uid):
		var paid := HomeBase.jury_cost(tier)
		_msg("Jury-rigged %s to %s%s: affixes off, condition max %d%% until Assembly %s." % [_name(uid), PartDB.SLOT_LABELS[slot],
			" (-%s)" % HomeBase.cost_text(paid) if not paid.is_empty() else "", int(HomeBase.JURY_CONDITION_CAP * 100.0), HomeBase.tier_lock_badge(tier)] + mods_note, true)
	else:
		_msg("Fitted %s to %s.%s" % [_name(uid), PartDB.SLOT_LABELS[slot], mods_note], true)
	refresh_all()
	return ""


## Trades the left- and right-arm weapons. Returns an error message or "".
func swap_arms() -> String:
	var err := GameState.swap_arms()
	if err != "":
		return _msg(err, false)
	GameState.save_game()
	SoundKit.cue("part_fit", -6.0, 0.9, 0.1)
	var l := String(GameState.equipped.get("weapon_l", ""))
	var r := String(GameState.equipped.get("weapon_r", ""))
	_msg("Swapped arms: %s on the left, %s on the right." % [_name(l) if l != "" else "nothing", _name(r) if r != "" else "nothing"], true)
	refresh_all()
	return ""


func unequip_slot(slot: String) -> String:
	if not PartDB.OPTIONAL_SLOTS.has(slot):
		return _msg("The %s can't be left empty." % PartDB.SLOT_LABELS[slot], false)
	var uid := String(GameState.equipped.get(slot, ""))
	var before := GameState.equipped.duplicate()
	var err := GameState.equip(slot, "")
	if err == "":
		var moved := GameState.strip_removed_mods(before)  # Tyler 12/18: mods come off too
		GameState.save_game()
		SoundKit.cue("part_remove", -6.0, 1.0, 0.1)
		if uid != "":
			# The clip stays on the slot (TAGBJ-4): say so, so the TAG left on
			# the empty row isn't a surprise.
			var clip := " Its Recall Tag clip stays on the slot for the next part." if GameState.recall_slots.has(slot) else ""
			var mods := GameState.mods_moved_text(moved)
			_msg("Unequipped %s from %s%s.%s" % [_name(uid), PartDB.SLOT_LABELS[slot], "; " + mods if mods != "" else "", clip], true)
	refresh_all()
	return err


func focus_part(uid: String) -> void:
	stash_panel.call("set_focus", uid)
	workshop_panel.call("set_focus", uid)


## A new career pilot's bay opens tab by tab (Onboarding): hides the tabs and
## panels that are not unlocked yet.
func apply_onboarding() -> void:
	for k in mode_buttons:
		(mode_buttons[k] as Button).visible = Onboarding.tab_unlocked(String(k))
	if missions_button:
		missions_button.visible = Onboarding.tab_unlocked("missions")
	if loadout_panel:
		loadout_panel.visible = Onboarding.panel_unlocked("loadouts")
	if map_button:
		map_button.visible = Onboarding.panel_unlocked("deploy_map")
	var pills := Onboarding.panel_unlocked("pills")
	for pill in [bag_pill, streak_pill, recall_pill, find_child("JunkNote", true, false)]:
		if pill is Control:
			(pill as Control).visible = pills
	if stats_panel:
		stats_panel.call("set_lean", not Onboarding.panel_unlocked("stats"))


func refresh_all() -> void:
	apply_onboarding()
	for slot in slot_rows:
		(slot_rows[slot] as Control).call("refresh")
	if swap_button:
		swap_button.disabled = String(GameState.equipped.get("weapon_l", "")) == "" and String(GameState.equipped.get("weapon_r", "")) == ""
	var s := Logic.current_stats()
	var extra: Array = []
	if not GameState.loadout_fits_inventory(GameState.loadout):
		extra.append("Loadout uses parts you don't own.")
	stats_panel.call("refresh", s, extra)
	deploy_button.disabled = (s["errors"] as Array).size() + extra.size() > 0 \
		or MapAccess.fee_block(GameState.current_deploy_map()) != ""  # C42 entry fee
	_refresh_map_button()
	deploy_button.tooltip_text = "Fix the red items in the BUILD panel first." if deploy_button.disabled else "Deploy this build. Equipped parts wear down; a severed link loses your haul."
	_refresh_checklist(s, extra.is_empty())
	stash_panel.call("refresh")
	if workshop_panel.visible:
		workshop_panel.call("refresh")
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
	scrap_label.text = "%d Scrap" % GameState.scrap
	Currency.amount_label(credits_tag).text = HubUI.money(LootVault.credits(), "credits")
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
	message_label.tooltip_text = text  # in case a very long message still clips
	message_label.add_theme_color_override("font_color", Style.GOOD if ok else Style.BAD)
	return "" if ok else text


## Takes a part out of a stashed chassis's hold into the stash (C37).
## Returns its stash uid (the same uid unless it clashed).
func _unhold(uid: String) -> String:
	if not Holds.is_held(uid):
		return uid
	var u := Holds.take_out_part(uid)
	GameState.save_game()
	return u if u != "" else uid


func _on_card_clicked(uid: String) -> void:
	if mode == "workshop":
		if Holds.is_held(uid):
			var holder := Holds.holder_name(uid)
			uid = _unhold(uid)
			_msg("Took %s out of %s's hold." % [_name(uid), holder], true)
			refresh_all()
		focus_part(uid)
	else:
		equip_part(uid)


## A double-click also fires `clicked` first, which already equips in build
## mode, so only workshop mode equips here (one equip per double-click).
func _on_card_double_clicked(uid: String) -> void:
	if mode == "workshop":
		equip_part(uid)


func _on_card_right_clicked(uid: String) -> void:
	if Holds.is_held(uid):
		var holder := Holds.holder_name(uid)
		uid = _unhold(uid)
		_msg("Took %s out of %s's hold." % [_name(uid), holder], true)
		refresh_all()
	if mode != "workshop":
		set_mode("workshop")
	if float(GameState.get_instance(uid).get("condition", 1.0)) < 0.999:
		workshop_panel.call("show_tab", "repair")
	focus_part(uid)


func _on_filter_changed(f: String) -> void:
	if selected_slot != "" and f != String(PartDB.SLOT_TYPES.get(selected_slot, "")):
		selected_slot = ""
		_refresh_selection()
		stash_panel.call("refresh")  # playtest 1 (BUILDER-6): drop the stale "Fitting:" header and IF FITTED compares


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
	refresh_all()  # the entry fee can block or unblock LINK IN (C42)


func _refresh_map_button() -> void:
	if map_button == null:
		return
	var mid := GameState.current_deploy_map()
	var m := MapDB.get_map(mid)
	map_button.text = "MAP: %s  ▸" % String(m.get("name", mid))
	var lines: Array[String] = []
	for id in MapDB.map_ids():
		var mm := MapDB.get_map(String(id))
		var state := MapAccess.lock_text(String(id))
		if state == "":
			var fee := MapAccess.entry_fee(String(id))
			state = "rec. rating %d%s" % [MapAccess.recommended_rating(String(id)), ", entry %d Cr" % fee if fee > 0 else ", free"]
		lines.append("%s%s (%s)" % ["> " if id == mid else "  ", String(mm.get("name", id)), state])
	map_button.map_id = mid
	map_button.tooltip_text = "Click to pick the deployment map.\n" + "\n".join(lines)  # custom tooltip shows the card; this is the text fallback
	var mfee := MapAccess.entry_fee(mid)
	deploy_button.text = "LINK IN: Deploy to %s%s" % [String(m.get("name", mid)), "  (%d Cr)" % mfee if mfee > 0 else ""]
	if stake_label != null:
		var st := HaulValue.link_in_line(mid)
		stake_label.text = String(st[0])
		stake_label.tooltip_text = String(st[1])


func _on_deploy_gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and deploy_button.disabled:
		flash_blocked()


## A click on a blocked LINK IN: the red checklist pills (and the reason line)
## flash, and the message bar says what to fix. Returns the pills it flashed.
func flash_blocked() -> Array[Button]:
	var red: Array[Button] = []
	for key in check_pills:
		var b: Button = check_pills[key]
		if b.visible and b.text.begins_with("✗"):
			red.append(b)
	var targets: Array[Control] = []
	targets.assign(red)
	if deploy_reason and deploy_reason.text != "":
		targets.append(deploy_reason)
	for c in targets:
		if c.has_meta("_flash_tw"):
			var old: Tween = c.get_meta("_flash_tw")
			if old and old.is_valid():
				old.kill()
		c.modulate = Color.WHITE
		c.scale = Vector2.ONE
		c.pivot_offset = c.size * 0.5
		var tw := c.create_tween()
		for i in 3:
			tw.tween_property(c, "modulate", Color(2.6, 1.5, 1.5), 0.09)
			if c is Button:  # pills pop; the wide reason line only brightens
				tw.parallel().tween_property(c, "scale", Vector2(1.12, 1.12), 0.09)
			tw.tween_property(c, "modulate", Color.WHITE, 0.15)
			if c is Button:
				tw.parallel().tween_property(c, "scale", Vector2.ONE, 0.15)
		c.set_meta("_flash_tw", tw)
	var why := deploy_reason.text.trim_prefix("Can't link in: ") if deploy_reason else ""
	_msg("Build can't deploy yet: %s. Click a red item above to fix it." % (why if why != "" else "fix the red items"), false)
	return red


func _on_deploy() -> void:
	var s := Logic.current_stats()
	if (s["errors"] as Array).size() > 0 or not GameState.loadout_fits_inventory(GameState.loadout):
		_msg("Build can't deploy yet: " + String(deploy_button.tooltip_text).replace("\n", " "), false)
		return
	var fee_err := MapAccess.charge_entry_fee(GameState.current_deploy_map())  # C42
	if fee_err != "":
		_msg(fee_err, false)
		refresh_all()
		return
	GameState.deploy(false)


## Switches to the INVENTORY tab (stash grid). Returns the screen.
func open_inventory() -> InventoryScreen:
	set_mode("inventory")
	return tab_screen() as InventoryScreen


## Switches to the SALVAGE BAY tab (remote fence).
func _open_salvage_bay() -> void:
	set_mode("salvage")


## The screen shown by the current INVENTORY / SALVAGE BAY / GADGETS /
## PILOT tab, or null in BUILD / WORKSHOP / PAINT.
func tab_screen() -> Control:
	if _tab_screen != null and is_instance_valid(_tab_screen) and not _tab_screen.is_queued_for_deletion():
		return _tab_screen
	return null


func _open_tab_screen(m: String) -> void:
	var s: Control
	match m:
		"inventory":
			s = InventoryScreen.new().setup_garage()
		"salvage":
			s = SalvageBay.new()
		"gadgets":
			var gp := GadgetBeltPanel.new()
			gp._garage = self
			s = gp
		"pilot":
			s = PilotScreen.new()
	s.set("embedded", true)  # no full-screen dim; fits the body rect
	s.connect("closed", _on_tab_closed.bind(s))
	tab_host.add_child(s)
	_tab_screen = s
	UiMotion.reveal(s)  # C106


## A tab screen's own close button / Esc goes back to BUILD.
func _on_tab_closed(s: Control) -> void:
	if s == _tab_screen and mode in TAB_MODES:
		set_mode("build")


func _close_tab_screen(was: String) -> void:
	var s := _tab_screen
	_tab_screen = null
	if s != null and is_instance_valid(s):
		if was == "gadgets":
			GameState.save_game()  # the belt panel saved on close; keep that
		s.queue_free()
	if was == "gadgets":
		GadgetBeltPanel.refresh_button(mode_buttons.get("gadgets") as Button)
