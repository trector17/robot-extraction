class_name PilotScreen
extends Control
## The Pilot screen: level, XP bar and perk points (header), the Neural Link
## perk tree (centre), the selected perk, your tracked jobs and respec
## (right). Opened from the Base's pilot terminal (hub module
## scripts/hub/modules/pilot_terminal.gd) and the mech bay's PILOT button.
##
## Hub: hub.open_panel(PilotScreen.new()) (uses the close_requested user
## signal like HubUI windows). Mech bay: PilotScreen.open_over(garage).

signal closed

const PilotStyle := preload("res://scripts/progression/pilot_style.gd")

var tree_view: PerkTreeView
var selected: String = ""
var level_label: Label
var xp_label: Label
var xp_fill: Control
var points_label: Label
var callsign_label: Label
var detail_box: VBoxContainer
var challenge_box: VBoxContainer
var respec_button: Button
var buy_button: Button
var message_label: Label
var stats_label: Label
var unlock_box: VBoxContainer
var fame_label: Label
var fame_fill: Control
var milestones_button: Button
var milestones_page: MilestonesPage
var sync_badge: SyncBadge  # C91: post-Lv30 Link Sync rank


## Opens the screen on a CanvasLayer over `host` (the mech bay). Calls
## host.refresh_all() when it closes, if the host has it.
## In the mech bay (a host with tab_screen) it is the PILOT tab instead.
static func open_over(host: Node) -> PilotScreen:
	if host.has_method("tab_screen"):
		host.call("set_mode", "pilot")
		return host.call("tab_screen") as PilotScreen
	var layer := CanvasLayer.new()
	layer.layer = 10
	host.add_child(layer)
	var s := PilotScreen.new()
	s.closed.connect(func() -> void:
		layer.queue_free()
		if is_instance_valid(host) and host.has_method("refresh_all"):
			host.call("refresh_all"))
	layer.add_child(s)
	return s


## The PILOT button for the mech bay's top bar.
static func bay_button(host: Node) -> Button:
	var b := Button.new()
	b.name = "PilotButton"
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 15)
	b.custom_minimum_size = Vector2(130, 34)
	b.tooltip_text = "Pilot level, Neural Link perks and tracked jobs."
	b.text = button_text()
	b.pressed.connect(func() -> void: open_over(host))
	var upd := func(_a: Variant = null) -> void:
		if is_instance_valid(b):
			b.text = button_text()
	Progression.events.perks_changed.connect(upd)
	Progression.events.xp_changed.connect(upd)
	b.tree_exiting.connect(func() -> void:
		if Progression.events.perks_changed.is_connected(upd):
			Progression.events.perks_changed.disconnect(upd)
		if Progression.events.xp_changed.is_connected(upd):
			Progression.events.xp_changed.disconnect(upd))
	return b


static func button_text() -> String:
	var pts := Progression.points_available()
	var sync := ("  S%d" % LinkSync.rank()) if LinkSync.rank() > 0 else ""
	return "PILOT  LV %d%s%s" % [Progression.level(), sync, ("  +%d" % pts) if pts > 0 else ""]


## Set before adding: shown as a mech-bay tab under the top bar (no dim).
var embedded: bool = false


func _init() -> void:
	add_user_signal("close_requested")


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = PilotStyle.theme()
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.025, 0.03, 0.88)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.visible = not embedded
	add_child(dim)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 0 if embedded else 40
	root.offset_right = 0 if embedded else -40
	root.offset_top = 0 if embedded else 28
	root.offset_bottom = 0 if embedded else -28
	root.add_theme_constant_override("separation", 10)
	add_child(root)
	root.add_child(_build_header())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	root.add_child(body)
	var tp := PilotStyle.panel(PilotStyle.PANEL, 8)
	tp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tp.size_flags_stretch_ratio = 2.4
	body.add_child(tp)
	tree_view = PerkTreeView.new()
	tree_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree_view.perk_selected.connect(select_perk)
	tree_view.perk_activated.connect(func(id: String) -> void:
		select_perk(id)
		buy(id))
	tp.add_child(tree_view)
	var side := _build_side()
	if embedded:
		# As a bay tab the screen is shorter than the window: the side
		# column scrolls instead of pushing past the bottom edge.
		var sc := ScrollContainer.new()
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.custom_minimum_size = Vector2(side.custom_minimum_size.x + 14, 0)
		side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		side.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sc.add_child(side)
		body.add_child(sc)
	else:
		body.add_child(side)
	Progression.events.perks_changed.connect(refresh)
	Progression.events.xp_changed.connect(_on_xp)
	var first := ""
	for d in Progression.perk_defs():
		if Progression.can_buy(String(d["id"])) == "":
			first = String(d["id"])
			break
	select_perk(first if first != "" else String(Progression.perk_defs()[0]["id"]))
	refresh()


func _exit_tree() -> void:
	if Progression.events.perks_changed.is_connected(refresh):
		Progression.events.perks_changed.disconnect(refresh)
	if Progression.events.xp_changed.is_connected(_on_xp):
		Progression.events.xp_changed.disconnect(_on_xp)


func _on_xp(_v: int) -> void:
	refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and is_visible_in_tree():
		close()
		get_viewport().set_input_as_handled()


func close() -> void:
	closed.emit()
	emit_signal("close_requested")


# ------------------------------------------------------------------ header
func _build_header() -> Control:
	var p := PilotStyle.panel(PilotStyle.PANEL, 12)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 18)
	p.add_child(hb)
	var badge := PanelContainer.new()
	badge.add_theme_stylebox_override("panel", PilotStyle.box(Color(0.16, 0.1, 0.04), PilotStyle.ACCENT, 2, 6, 10))
	badge.custom_minimum_size = Vector2(96, 0)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", -4)
	badge.add_child(bv)
	var lvt := PilotStyle.label("LEVEL", 11, PilotStyle.ACCENT_DIM.lightened(0.3))
	lvt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(lvt)
	level_label = PilotStyle.label("1", 38, PilotStyle.ACCENT)
	level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(level_label)
	hb.add_child(badge)
	sync_badge = SyncBadge.new()
	sync_badge.name = "SyncBadge"
	sync_badge.visible = false
	hb.add_child(sync_badge)
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 6)
	hb.add_child(mid)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	mid.add_child(top)
	top.add_child(PilotStyle.label("NEURAL LINK", 24, PilotStyle.ACCENT))
	callsign_label = PilotStyle.label("", 15, PilotStyle.TEXT_DIM)
	callsign_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	callsign_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(callsign_label)
	xp_label = PilotStyle.label("", 14, PilotStyle.TEXT)
	xp_label.size_flags_vertical = Control.SIZE_SHRINK_END
	top.add_child(xp_label)
	var bar := PilotStyle.bar(14)
	xp_fill = bar["fill"]
	mid.add_child(bar["root"])
	# Fame rank progress (C122): "FAME RANK  REGULAR 32/75" over a thin bar
	# in the rank's colour (ranks gate Gearhead's, the Quartermaster, Ring).
	var fr := HBoxContainer.new()
	fr.add_theme_constant_override("separation", 10)
	mid.add_child(fr)
	fr.add_child(PilotStyle.label("FAME RANK", 11, PilotStyle.TEXT_DIM))
	fame_label = PilotStyle.label("", 13, PilotStyle.TEXT)
	fame_label.custom_minimum_size = Vector2(170, 0)
	fr.add_child(fame_label)
	var fcol := FameRank.color(FameRank.rank())
	var fbar := PilotStyle.bar(8, fcol)
	fame_fill = fbar["fill"]
	(fbar["root"] as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(fbar["root"] as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fr.add_child(fbar["root"])
	var pp := PanelContainer.new()
	pp.add_theme_stylebox_override("panel", PilotStyle.box(Color(0.1, 0.11, 0.13), PilotStyle.BORDER, 1, 5, 12))
	pp.custom_minimum_size = Vector2(170, 0)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", -2)
	pp.add_child(pv)
	var ptt := PilotStyle.label("PERK POINTS", 11, PilotStyle.TEXT_DIM)
	ptt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(ptt)
	points_label = PilotStyle.label("0", 30, PilotStyle.TEXT)
	points_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(points_label)
	hb.add_child(pp)
	# C89: lifetime milestones and titles.
	milestones_button = PilotStyle.button("", 14)
	milestones_button.name = "MilestonesButton"
	milestones_button.custom_minimum_size = Vector2(170, 0)
	milestones_button.tooltip_text = "Lifetime milestones: reach a tier to earn a pilot title."
	milestones_button.pressed.connect(open_milestones)
	hb.add_child(milestones_button)
	var close_b := PilotStyle.button("CLOSE  [Esc]", 14)
	close_b.custom_minimum_size = Vector2(130, 0)
	close_b.pressed.connect(close)
	hb.add_child(close_b)
	return p


# -------------------------------------------------------------------- side
func _build_side() -> Control:
	var side := VBoxContainer.new()
	side.custom_minimum_size = Vector2(400, 0)
	side.add_theme_constant_override("separation", 10)
	var dp := PilotStyle.panel(PilotStyle.PANEL, 12)
	side.add_child(dp)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 6)
	dp.add_child(dv)
	detail_box = VBoxContainer.new()
	detail_box.add_theme_constant_override("separation", 4)
	detail_box.custom_minimum_size = Vector2(0, 150)
	dv.add_child(detail_box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	dv.add_child(row)
	buy_button = PilotStyle.accent_button("UNLOCK RANK", 15)
	buy_button.custom_minimum_size = Vector2(0, 40)
	buy_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_button.pressed.connect(func() -> void: buy(selected))
	row.add_child(buy_button)
	respec_button = PilotStyle.button("Respec", 13)
	respec_button.custom_minimum_size = Vector2(150, 40)
	respec_button.pressed.connect(func() -> void: respec())
	row.add_child(respec_button)
	message_label = PilotStyle.label("", 13, PilotStyle.TEXT_DIM)
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(message_label)

	var cp := PilotStyle.panel(PilotStyle.PANEL, 12)
	cp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(cp)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 8)
	cp.add_child(cv)
	var ch := HBoxContainer.new()
	cv.add_child(ch)
	ch.add_child(PilotStyle.header("Tracked jobs"))
	var reset := PilotStyle.label("Job Board, Vendor Row", 12, PilotStyle.TEXT_FAINT)
	reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ch.add_child(reset)
	challenge_box = VBoxContainer.new()
	challenge_box.add_theme_constant_override("separation", 8)
	cv.add_child(challenge_box)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cv.add_child(gap)
	# C43: what the next levels bring.
	cv.add_child(PilotStyle.header("Next unlocks"))
	unlock_box = VBoxContainer.new()
	unlock_box.name = "UnlockBox"
	unlock_box.add_theme_constant_override("separation", 2)
	cv.add_child(unlock_box)
	var gap1 := Control.new()
	gap1.custom_minimum_size = Vector2(0, 6)
	cv.add_child(gap1)
	cv.add_child(PilotStyle.header("How you earn XP"))
	var src := PilotStyle.label(xp_sources_text(), 13, PilotStyle.TEXT_DIM)
	src.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cv.add_child(src)
	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 6)
	cv.add_child(gap2)
	cv.add_child(PilotStyle.header("Service record"))
	stats_label = PilotStyle.label("", 13, PilotStyle.TEXT_DIM)
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cv.add_child(stats_label)
	return side


# ----------------------------------------------------------------- actions
## Opens the Milestones page over the Neural Link (C89).
func open_milestones() -> MilestonesPage:
	if is_instance_valid(milestones_page):
		return milestones_page
	milestones_page = MilestonesPage.new()
	milestones_page.closed.connect(refresh)
	add_child(milestones_page)
	return milestones_page


func select_perk(id: String) -> void:
	selected = id
	if tree_view:
		tree_view.select(id)
	_refresh_detail()


## Buys the next rank of a perk. Returns "" or the reason it failed.
func buy(id: String) -> String:
	var err := Progression.buy_perk(id)
	if err == "":
		_msg("%s is now rank %d." % [Progression.perk_def(id).get("name", id), Progression.rank(id)], true)
		if tree_view and tree_view.nodes.has(id):
			var n: Control = tree_view.nodes[id]
			n.pivot_offset = n.size * 0.5
			n.scale = Vector2(1.12, 1.12)
			create_tween().tween_property(n, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)
	else:
		_msg(err, false)
	refresh()
	return err


func respec() -> String:
	var cost := Progression.respec_cost()
	var err := Progression.respec()
	if err == "":
		_msg("Neural Link reset for %d Credits. All points refunded." % cost, true)
	else:
		_msg(err, false)
	refresh()
	return err


func _msg(text: String, ok: bool) -> void:
	if message_label:
		message_label.text = text
		message_label.add_theme_color_override("font_color", PilotStyle.GOOD if ok else PilotStyle.BAD)


# ----------------------------------------------------------------- refresh
func refresh() -> void:
	if level_label == null:
		return
	var lp := Progression.level_progress()
	level_label.text = str(lp["level"])
	var ttl := Progression.title()
	callsign_label.text = "Pilot %s%s" % [_callsign(), ("  ·  " + ttl) if ttl != "" else ""]
	if int(lp["need"]) > 0:
		xp_label.text = "%s / %s XP to level %d" % [_num(int(lp["into"])), _num(int(lp["need"])), int(lp["level"]) + 1]
	else:
		# C91: past the cap the bar fills toward the next Link Sync rank.
		var sp := LinkSync.progress()
		lp["ratio"] = sp["ratio"]
		if int(sp["need"]) > 0:
			xp_label.text = "LINK SYNC %d  ·  %s / %s XP to Sync %d" % [int(sp["rank"]), _num(int(sp["into"])), _num(int(sp["need"])), int(sp["rank"]) + 1]
		else:
			xp_label.text = "LINK SYNC %d (MAX)  ·  %s XP" % [int(sp["rank"]), _num(Progression.xp)]
	sync_badge.visible = LinkSync.active()
	if sync_badge.visible:
		sync_badge.set_rank(LinkSync.rank())
	PilotStyle.set_bar(xp_fill, float(lp["ratio"]))
	var fb := FameRank.bar()
	fame_label.text = FameRank.bar_text()
	fame_label.add_theme_color_override("font_color", FameRank.color(int(fb["rank"])).lightened(0.3))
	fame_label.tooltip_text = FameRank.progress_text()
	PilotStyle.set_bar(fame_fill, float(fb["ratio"]))
	var pts := Progression.points_available()
	points_label.text = str(pts)
	points_label.add_theme_color_override("font_color", PilotStyle.ACCENT if pts > 0 else PilotStyle.TEXT_DIM)
	if tree_view:
		tree_view.refresh()
	respec_button.text = "Respec  %d Cr" % Progression.respec_cost()
	respec_button.disabled = Progression.points_spent() == 0
	_refresh_detail()
	_refresh_challenges()
	_refresh_unlocks()
	if milestones_button:
		var fresh := Milestones.unseen.size()
		milestones_button.text = "MILESTONES  %d/%d%s" % [Milestones.earned_count(), Milestones.total_count(), ("  +%d" % fresh) if fresh > 0 else ""]
	var lt := Progression.lifetime
	stats_label.text = "Runs %d  ·  Extracts %d  ·  Kills %d\nLifetime XP %s  ·  Best run %s XP  ·  Jobs %d" % [
		int(lt.get("runs", 0)), int(lt.get("extracts", 0)), int(lt.get("kills", 0)),
		_num(Progression.xp), _num(int(lt.get("best_run", 0))), int(lt.get("challenges_done", 0))]
	if LinkSync.active():
		stats_label.text += "\nLink Sync %d (%s)  ·  Sync perk points %d / %d" % [LinkSync.rank(),
			String(LinkSync.tier().get("name", "")), LinkSync.bonus_points(), LinkSync.max_perk_points()]


func _refresh_detail() -> void:
	if detail_box == null:
		return
	for c in detail_box.get_children():
		c.queue_free()
	var d := Progression.perk_def(selected)
	if d.is_empty():
		return
	var r := Progression.rank(selected)
	var mx := int(d.get("ranks", 1))
	var col := PerkTreeView._branch_color(String(d.get("branch", "")))
	var head := HBoxContainer.new()
	detail_box.add_child(head)
	var nm := PilotStyle.label(String(d.get("name", "")), 22, col)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(nm)
	head.add_child(PilotStyle.label("RANK %d / %d" % [r, mx], 13, PilotStyle.TEXT_DIM))
	var bname := ""
	for b in Progression.branches():
		if String(b["id"]) == String(d.get("branch", "")):
			bname = String(b["name"])
	var ks := Progression.is_keystone(selected)
	detail_box.add_child(PilotStyle.label(bname.to_upper() + ("  ·  KEYSTONE (one at a time)" if ks else ""), 11, Color(1, 0.9, 0.55) if ks else PilotStyle.TEXT_FAINT))
	if r > 0:
		_detail_line("NOW", Progression.perk_effect_text(selected, r), PilotStyle.TEXT)
	if r < mx:
		_detail_line("NEXT" if r > 0 else "RANK 1", Progression.perk_effect_text(selected, r + 1), PilotStyle.GOOD if Progression.can_buy(selected) == "" else PilotStyle.TEXT_DIM)
	var dt := Progression.perk_drawback_text(selected)
	if dt != "":
		_detail_line("COST", dt, PilotStyle.BAD.lightened(0.15))  # C86: keystone drawback
	var miss := Progression.missing_requirements(selected)
	if miss != "":
		_detail_line("LOCKED", miss, PilotStyle.BAD)
	var err := Progression.can_buy(selected)
	buy_button.disabled = err != ""
	buy_button.text = "MAXED" if r >= mx else ("UNLOCK RANK %d  ·  1 point" % (r + 1))


func _detail_line(tag: String, text: String, color: Color) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var t := PilotStyle.label(tag, 11, PilotStyle.TEXT_FAINT)
	t.custom_minimum_size = Vector2(52, 0)
	h.add_child(t)
	var l := PilotStyle.label(text, 14, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	detail_box.add_child(h)


## Tracked jobs (C44): read-only here; jobs are taken, dropped and paid at
## the Job Board on Vendor Row.
func _refresh_challenges() -> void:
	for c in challenge_box.get_children():
		c.queue_free()
	if JobBoard.tracked().is_empty():
		var none := PilotStyle.label("No jobs tracked. Take up to %d at the Job Board on Vendor Row: they show on your HUD in a run." % JobBoard.max_tracked(), 13, PilotStyle.TEXT_DIM)
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		challenge_box.add_child(none)
		return
	for id in JobBoard.tracked():
		var def := JobBoard.def(String(id))
		var done := JobBoard.status(String(id)) == "ready"
		var prog := JobBoard.progress(String(id))
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", PilotStyle.box(Color(0.07, 0.11, 0.08) if done else PilotStyle.PANEL_LIGHT, PilotStyle.GOOD.darkened(0.4) if done else PilotStyle.BORDER, 1, 5, 10))
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 4)
		card.add_child(v)
		var top := HBoxContainer.new()
		v.add_child(top)
		var nm := PilotStyle.label(String(def.get("text", id)), 14, PilotStyle.GOOD if done else PilotStyle.TEXT)
		nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(nm)
		var target := JobBoard.target(String(id))
		top.add_child(PilotStyle.label("DONE" if done else "%d / %d" % [prog, target], 13, PilotStyle.GOOD if done else PilotStyle.TEXT_DIM))
		var bar := PilotStyle.bar(6, PilotStyle.GOOD if done else PilotStyle.ACCENT)
		v.add_child(bar["root"])
		PilotStyle.set_bar(bar["fill"], float(prog) / maxf(1.0, target))
		var foot := HBoxContainer.new()
		v.add_child(foot)
		var scope := "collect at the Job Board" if done else ("starter job (one-off)" if JobBoard.is_starter(String(id)) else ("one run" if String(def.get("scope", "")) == "run" else ("hub job" if String(def.get("kind", "run")) == "hub" else "over your runs")))
		var sc := PilotStyle.label(scope.to_upper(), 11, PilotStyle.TEXT_FAINT)
		sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot.add_child(sc)
		if int(def.get("xp", 0)) > 0:
			foot.add_child(PilotStyle.label("+%d XP" % int(def.get("xp", 0)), 12, PilotStyle.XP))
		foot.add_child(PilotStyle.label("+%d Cr" % int(def.get("credits", 0)), 12, PilotStyle.CREDITS))
		if int(def.get("fame", 0)) > 0:
			foot.add_child(PilotStyle.label("+%d Fame" % int(def["fame"]), 12, Color("#d9a6ff")))
		challenge_box.add_child(card)


## The next few level rewards: "Lv 18  STATION  Repair Dock Mk II" rows
## with the reward's one-line effect as a tooltip.
func _refresh_unlocks() -> void:
	if unlock_box == null:
		return
	for c in unlock_box.get_children():
		c.queue_free()
	var lv := Progression.level()
	var list := LevelRewards.upcoming(lv, 4)
	# C91: once the level track runs out, the Link Sync track fills the list.
	if list.size() < 4:
		list.append_array(LinkSync.upcoming(LinkSync.rank() if LinkSync.active() else 0, 4 - list.size()))
	if list.is_empty():
		unlock_box.add_child(PilotStyle.label("Every pilot unlock is yours.", 13, PilotStyle.TEXT_DIM))
		return
	for r in list:
		var is_sync: bool = (r as Dictionary).has("sync")
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.tooltip_text = String(r.get("desc", ""))
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		unlock_box.add_child(row)
		var lvl := PilotStyle.label(("Sync %d" % int(r["sync"])) if is_sync else ("Lv %d" % int(r["level"])), 13,
			LinkSync.tier_color(int(r["sync"])) if is_sync else PilotStyle.ACCENT)
		lvl.custom_minimum_size = Vector2(62 if is_sync else 44, 0)
		row.add_child(lvl)
		var tg := PilotStyle.label(LinkSync.tag(r) if is_sync else LevelRewards.tag(r), 10, PilotStyle.TEXT_FAINT)
		tg.custom_minimum_size = Vector2(58, 0)
		tg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(tg)
		var nm := PilotStyle.label(String(r["name"]), 13, PilotStyle.TEXT)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nm.clip_text = true
		row.add_child(nm)


static func _callsign() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	var hs := tree.root.get_node_or_null("HubState") if tree else null
	if hs:
		return String((hs.get("profile") as Dictionary).get("callsign", "Rookie"))
	return "Rookie"


static func _num(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## Short summary of the XP rules from data/progression.json.
static func xp_sources_text() -> String:
	var c := Progression.xp_cfg()
	var k: Dictionary = c.get("kill", {})
	var cont: Dictionary = c.get("container", {})
	var lo := 9999
	var hi := 0
	for key in cont:
		lo = mini(lo, int(cont[key]))
		hi = maxi(hi, int(cont[key]))
	var maps: Array[String] = []
	var mm: Dictionary = c.get("map_mult", {})
	for m in mm:
		if float(mm[m]) > 1.0:
			maps.append("%s x%.2f" % [String(MapDB.get_map(String(m)).get("name", m)), float(mm[m])])
	var extra := ""
	if not maps.is_empty() or float(c.get("boss_mult_per_kill", 0.0)) > 0.0:
		extra = "\n%s%sboss kill +%d%% run XP" % [" · ".join(maps), " · " if not maps.is_empty() else "", int(round(float(c.get("boss_mult_per_kill", 0.0)) * 100.0))]
	return "Kills: bot %d · elite %d · rival %d · boss %d\nSearch %d-%d · salvaged part %d+ · crate %d/tier\nExtract +%d · Red Yard x%.1f · severed link keeps %d%%" % [
		int(k.get("normal", 0)), int(k.get("elite", 0)), int(k.get("rival", 0)), int(k.get("boss", 0)),
		lo, hi, int(c.get("part_base", 0)), int(c.get("crate_extracted_per_tier", 0)),
		int(c.get("extract_bonus", 0)), float(c.get("red_yard_mult", 1.0)), int(round(float(c.get("death_fraction", 0.35)) * 100.0))] + extra
