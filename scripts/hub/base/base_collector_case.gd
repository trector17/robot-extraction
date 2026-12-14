class_name HubBaseCollectorCase
extends Node3D
## The Collector's Case (C87 / H31): a walnut-and-glass display cabinet on
## the north wall of your Base, east of the Fabricator bay (the span between
## the travel pipe and the Fabricator holds the C88 trophy wall). One shelf per collection set (treasure.json
## collection_sets), one velvet plinth per piece. A slotted piece stands on
## its plinth as its real model (ItemModels, so rarity shows); a missing
## piece is a faint hologram of itself, and one you own but haven't slotted
## pulses amber. Each shelf's brass label plate names the set, counts the
## pieces and lists the reward; a finished shelf lights its strip gold and
## its plate reads COMPLETE. The crest on top carries your callsign and the
## title you wear; a brass ledger plate under the glass lists your perks.
##
## Walk up and press E: the camera eases in. Click a glowing plinth to slot
## that piece (it leaves your stash for good), or press the brass SLOT ALL
## button on the cabinet. Rules: CollectorCase (scripts/loot/collector_case.gd).
## Local frame: the cabinet's back is against the wall (-Z); you stand at +Z.

const POS := Vector3(10.9, 0, 12.45)
const W := 2.5
const D := 0.42
const ROW_H := 0.33
const FLOOR0 := 0.68           # floor of the lowest shelf
const LABEL_X := -0.88         # centre of the label column
const SLOT_X0 := -0.36         # first plinth
const SLOT_DX := 0.36
const GOLD := Color(1.0, 0.78, 0.3)
const AMBER := Color(1.0, 0.62, 0.18)
const GHOST := Color(0.45, 0.75, 1.0)

var hub: Hub
var interactable: HubInteractable
var rows: Dictionary = {}           # set id -> {node, strip_mat, plate}
var plinths: Dictionary = {}        # item id -> HubClickable
var ready_mats: Array[StandardMaterial3D] = []   # amber "you own this" ghosts (pulse)
var crest_label: Label3D
var ledger_label: Label3D
var slot_all_button: HubClickable
var focused := false
var _sig := ""
var _t := 0.0


func setup(p_hub: Hub, _room: Node3D) -> void:
	hub = p_hub
	position = POS
	_build_cabinet()
	interactable = HubInteractable.make("Collector's Case: slot your collectibles", focus, 2.2)
	interactable.position = Vector3(0, 0, 1.0)
	add_child(interactable)
	LootVault.changed.connect(refresh)
	var hs := get_node_or_null("/root/HubState")
	if hs:
		hs.connect("wallet_changed", refresh)
		hs.connect("profile_changed", refresh)
	refresh()


func _exit_tree() -> void:
	if LootVault.changed.is_connected(refresh):
		LootVault.changed.disconnect(refresh)


func row_count() -> int:
	return CollectorCase.set_ids().size()


func top_y() -> float:
	return FLOOR0 + row_count() * ROW_H


func row_floor(i: int) -> float:
	return FLOOR0 + (row_count() - 1 - i) * ROW_H


# ================================================================ focus
func view() -> Transform3D:
	var mid := (FLOOR0 + top_y()) / 2.0 + 0.1
	return Hub.view(to_global(Vector3(0.05, mid + 0.3, 2.75)), to_global(Vector3(0.05, mid + 0.12, 0)))


func focus() -> void:
	if hub.is_focused():
		return
	focused = true
	refresh()
	hub.focus_view(self, view(), _hint(), _on_exit, 0.8)


func _on_exit() -> void:
	focused = false


func _hint() -> String:
	var n := CollectorCase.slottable_count()
	var lead := "Click a glowing plinth to slot that piece (%d ready)" % n if n > 0 else "Nothing new to slot: collectibles come from registers, safes and couriers"
	return "%s   SLOT ALL button: every piece you own   Esc  back" % lead


## Click handler for a plinth: slots the piece if you own it.
func click_piece(item_id: String) -> Dictionary:
	var r := CollectorCase.slot(item_id)
	var c: HubClickable = plinths.get(item_id)
	var at := to_local(c.global_position) + Vector3(0, 0.3, 0.1) if c else Vector3(0, top_y(), 0.3)
	if bool(r["ok"]):
		var done := String(r["completed"])
		HubFX.float_text(self, at, "COMPLETE!" if done != "" else "SLOTTED", GOLD if done != "" else AMBER, 40, 0.3, 1.4)
		if done != "":
			HubBaseKit.sparks(self, Vector3(0, row_floor(CollectorCase.set_ids().find(done)) + 0.2, 0.25), GOLD, 40)
	if hub:
		hub.toast(String(r["msg"]))
		if focused:
			hub.set_hint(_hint())
	return r


func click_slot_all() -> Dictionary:
	var r := CollectorCase.slot_all()
	if hub:
		var msg := String(r["msg"])
		for sid in r["completed"]:
			msg += "  %s complete: %s." % [String(CollectorCase.set_def(String(sid)).get("name", sid)), CollectorCase.reward_text(String(sid))]
		hub.toast(msg, 5.0)
		if focused:
			hub.set_hint(_hint())
	for sid in r["completed"]:
		HubBaseKit.sparks(self, Vector3(0, row_floor(CollectorCase.set_ids().find(String(sid))) + 0.2, 0.25), GOLD, 40)
	return r


# ============================================================== refresh
func signature() -> String:
	var bits: Array[String] = [CollectorCase.current_title(), String(HubState.profile.get("callsign", ""))]
	for sid in CollectorCase.set_ids():
		bits.append("%s:%s" % [sid, ",".join(PackedStringArray(CollectorCase.slotted(sid)))])
		for id in CollectorCase.pieces(sid):
			bits.append("1" if LootVault.item_count(String(id)) > 0 else "0")
	return "|".join(bits)


func refresh() -> void:
	var sig := signature()
	if sig == _sig:
		return
	_sig = sig
	ready_mats.clear()
	plinths.clear()
	for sid in rows:
		(rows[sid]["node"] as Node).queue_free()
	rows.clear()
	var ids := CollectorCase.set_ids()
	for i in ids.size():
		_build_row(i, ids[i])
	var callsign := String(HubState.profile.get("callsign", "Pilot")).to_upper()
	var title := CollectorCase.current_title()
	crest_label.text = "%s\n%s" % [callsign, title.to_upper() if title != "" else "COLLECTOR"]
	crest_label.font_size = SignKit.fit_size(crest_label.text, 1.0 * SignKit.MARGIN, 0.22 * SignKit.MARGIN, 40, crest_label.pixel_size)
	var done := CollectorCase.completed_sets().size()
	var perks := CollectorCase.perks_line()
	ledger_label.text = "SETS %d / %d    %s" % [done, ids.size(), perks if perks != "" else "FINISH A SET FOR A PERK"]
	ledger_label.font_size = SignKit.fit_size(ledger_label.text, 1.6 * SignKit.MARGIN, 0.1 * SignKit.MARGIN, 34, ledger_label.pixel_size)
	if slot_all_button:
		slot_all_button.tooltip = "SLOT ALL: put every piece you own into the case (%d ready). Slotted pieces can't be sold." % CollectorCase.slottable_count()


func _process(delta: float) -> void:
	_t += delta
	var e := 0.9 + 0.7 * (0.5 + 0.5 * sin(_t * 3.0))
	for m in ready_mats:
		m.emission_energy_multiplier = e


# ============================================================== building
func _build_cabinet() -> void:
	var walnut := HomeKit.wood("walnut")
	var oak := HomeKit.wood("oak")
	var brass := HomeKit.metal("brass")
	var ty := top_y()
	HomeKit.collider(self, Vector3(W, ty + 0.5, D), Vector3(0, (ty + 0.5) / 2, 0))
	# Base cabinet: walnut carcass, rubber kick plate, two drawers with brass pulls.
	HomeKit.box(self, Vector3(W, 0.06, D), Vector3(0, 0.03, 0), HomeKit.rubber())
	HomeKit.box(self, Vector3(W, FLOOR0 - 0.08, D), Vector3(0, 0.06 + (FLOOR0 - 0.08) / 2, 0), walnut)
	for sx in [-1, 1]:
		var dx: float = sx * W / 4
		HomeKit.box(self, Vector3(W / 2 - 0.08, 0.36, 0.03), Vector3(dx, 0.33, D / 2 + 0.01), oak)
		HomeKit.box(self, Vector3(0.22, 0.03, 0.03), Vector3(dx, 0.4, D / 2 + 0.035), brass)
		HomeKit.box(self, Vector3(0.12, 0.05, 0.005), Vector3(dx, 0.24, D / 2 + 0.028), HomeKit.metal("dark"))  # label frame
	HomeKit.box(self, Vector3(W + 0.06, 0.04, D + 0.04), Vector3(0, FLOOR0 - 0.02, 0.01), oak)
	# Back panel: deep green velvet behind the shelves.
	HomeKit.box(self, Vector3(W - 0.08, ty - FLOOR0, 0.03), Vector3(0, (FLOOR0 + ty) / 2, -D / 2 + 0.03), HomeKit.fabric(Color(0.07, 0.2, 0.15)))
	# Side walls, top, front posts.
	for sx in [-1, 1]:
		HomeKit.box(self, Vector3(0.05, ty - FLOOR0 + 0.04, D), Vector3(sx * (W / 2 - 0.025), (FLOOR0 + ty) / 2, 0), walnut)
		HomeKit.box(self, Vector3(0.06, ty - FLOOR0, 0.06), Vector3(sx * (W / 2 - 0.03), (FLOOR0 + ty) / 2, D / 2 - 0.02), walnut)
		HomeKit.box(self, Vector3(0.015, ty - FLOOR0, 0.015), Vector3(sx * (W / 2 - 0.065), (FLOOR0 + ty) / 2, D / 2 + 0.01), brass)
	HomeKit.box(self, Vector3(W + 0.08, 0.06, D + 0.06), Vector3(0, ty + 0.03, 0.01), walnut)
	HomeKit.box(self, Vector3(W + 0.1, 0.02, D + 0.08), Vector3(0, ty + 0.07, 0.01), brass)
	# Divider between the label column and the plinths.
	HomeKit.box(self, Vector3(0.03, ty - FLOOR0, D - 0.08), Vector3(LABEL_X + 0.34, (FLOOR0 + ty) / 2, -0.02), walnut)
	# Glass front (clickables live on their own physics layer, so it never blocks a click).
	var pane := HomeKit.box(self, Vector3(W - 0.14, ty - FLOOR0 - 0.02, 0.012), Vector3(0, (FLOOR0 + ty) / 2, D / 2 + 0.005), HomeKit.glass(Color(0.75, 0.88, 1.0, 0.08)), Vector3.ZERO, 0.0)
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Glass door hinges and a little brass lock.
	for y in [FLOOR0 + 0.2, ty - 0.2]:
		HomeKit.cyl(self, 0.012, 0.08, Vector3(-W / 2 + 0.07, y, D / 2 + 0.02), brass)
	HomeKit.box(self, Vector3(0.05, 0.08, 0.02), Vector3(W / 2 - 0.1, (FLOOR0 + ty) / 2, D / 2 + 0.02), brass)
	HomeKit.cyl(self, 0.008, 0.01, Vector3(W / 2 - 0.1, (FLOOR0 + ty) / 2, D / 2 + 0.032), HomeKit.metal("dark"), Vector3(PI / 2, 0, 0))
	# Crest on top: carved walnut board with your callsign and title.
	var cy := ty + 0.32
	HomeKit.box(self, Vector3(1.2, 0.34, 0.06), Vector3(0, cy, -0.05), walnut)
	HomeKit.box(self, Vector3(1.08, 0.26, 0.012), Vector3(0, cy, -0.015), HomeKit.metal("brass"))
	for sx in [-1, 1]:
		HomeKit.sphere(self, 0.05, Vector3(sx * 0.66, cy, -0.05), brass)
		HomeKit.box(self, Vector3(0.04, 0.22, 0.04), Vector3(sx * 0.5, ty + 0.12, -0.05), walnut)
	SignKit.on_board(self, Transform3D(Basis(), Vector3(0, cy + 0.27, -0.05)), Vector2(1.6, 0.16), 0.02, "COLLECTOR'S CASE",
		{"font_size": 56, "pixel": 0.0035, "color": GOLD, "outline": 8, "name": "CaseSign"})
	crest_label = SignKit.on_board(self, Transform3D(Basis(), Vector3(0, cy, -0.015)), Vector2(1.0, 0.22), 0.012, "PILOT\nCOLLECTOR",
		{"font_size": 40, "pixel": 0.0018, "color": Color(0.16, 0.1, 0.04), "outline": 0, "name": "CrestPlate"})
	# Brass ledger plate on the cabinet's top rail: sets done and perks.
	HomeKit.box(self, Vector3(1.64, 0.12, 0.01), Vector3(0.2, FLOOR0 - 0.08, D / 2 + 0.016), brass)
	HomeKit.box(self, Vector3(1.6, 0.1, 0.012), Vector3(0.2, FLOOR0 - 0.08, D / 2 + 0.02), HomeKit.metal("dark"))
	ledger_label = SignKit.on_board(self, Transform3D(Basis(), Vector3(0.2, FLOOR0 - 0.08, D / 2 + 0.02)), Vector2(1.6, 0.1), 0.012, "SETS 0 / 5",
		{"font_size": 34, "pixel": 0.0014, "color": GOLD, "outline": 3, "name": "LedgerPlate"})
	# SLOT ALL: a brass push button on a little plate.
	var bp := Vector3(-0.95, FLOOR0 - 0.08, D / 2 + 0.02)
	HomeKit.box(self, Vector3(0.3, 0.1, 0.02), bp, HomeKit.metal("dark"))
	HomeKit.cyl(self, 0.03, 0.03, bp + Vector3(-0.09, 0, 0.02), HomeKit.own_glow(AMBER, 1.2), Vector3(PI / 2, 0, 0))
	HomeKit.label(self, bp + Vector3(0.04, 0, 0.012), "SLOT ALL", Color(0.95, 0.85, 0.6), 22, 0.0014).double_sided = false
	slot_all_button = HubClickable.make(self, Vector3(0.32, 0.12, 0.08), bp + Vector3(0, 0, 0.03), "SLOT ALL", func(_b: int, _p: Vector3) -> void: click_slot_all())
	# A warm light inside the case.
	var l := Hub.light(self, Vector3(0, ty - 0.1, 0.35), Color(1.0, 0.86, 0.66), 0.8, 2.6)
	l.shadow_enabled = false


func _build_row(i: int, sid: String) -> void:
	var y := row_floor(i)
	var row := Node3D.new()
	row.name = "Row_" + sid
	add_child(row)
	var complete := CollectorCase.is_complete(sid)
	var have := CollectorCase.slotted_count(sid)
	var items := CollectorCase.pieces(sid)
	# Shelf plank with a brass nosing and a light strip on its front.
	HomeKit.box(row, Vector3(W - 0.1, 0.025, D - 0.06), Vector3(0, y, -0.01), HomeKit.wood("oak"))
	HomeKit.box(row, Vector3(W - 0.1, 0.012, 0.012), Vector3(0, y + 0.006, D / 2 - 0.04), HomeKit.metal("brass"))
	var strip_mat := HomeKit.own_glow(GOLD if complete else Color(0.25, 0.4, 0.5), 2.6 if complete else 0.35)
	HomeKit.box(row, Vector3(W - 0.5, 0.008, 0.01), Vector3(0.2, y + ROW_H - 0.02, D / 2 - 0.05), strip_mat, Vector3.ZERO, 0.0)
	if complete:
		var gl := Hub.light(row, Vector3(0.2, y + ROW_H - 0.06, 0.1), GOLD, 0.5, 0.8)
		gl.shadow_enabled = false
	# Label plate: brass for a finished set, darkened steel while you collect.
	var plate_pos := Vector3(LABEL_X, y + ROW_H / 2, 0.05)
	if complete:  # a brass frame round the finished set's plate
		HomeKit.box(row, Vector3(0.64, 0.3, 0.016), plate_pos - Vector3(0, 0, 0.006), HomeKit.metal("brass"))
	HomeKit.box(row, Vector3(0.6, 0.27, 0.02), plate_pos, HomeKit.paint(Color(0.1, 0.06, 0.04), 0.4) if complete else HomeKit.metal("dark"))
	var def := CollectorCase.set_def(sid)
	var set_name := String(def.get("name", sid)).to_upper()
	var status := "COMPLETE" if complete else "%d / %d" % [have, items.size()]
	var rw := CollectorCase.reward(sid)
	var line2 := "+%d Fame" % int(rw.get("fame", 0))
	if String(rw.get("title", "")) != "":
		line2 += "  ·  %s" % String(rw["title"])
	var txt := "%s\n%s\n%s\n%s" % [set_name, status, line2, CollectorCase.perk_text(sid)]
	var plate := SignKit.on_board(row, Transform3D(Basis(), plate_pos), Vector2(0.6, 0.27), 0.02, txt.strip_edges(),
		{"font_size": 36, "pixel": 0.0011, "color": GOLD if complete else Color(0.85, 0.9, 0.95), "outline": 3, "name": "SetPlate"})
	if complete:  # a little medallion on the finished plate
		HomeKit.cyl(row, 0.022, 0.01, plate_pos + Vector3(0.315, 0.135, 0.012), HomeKit.own_glow(GOLD, 1.2), Vector3(PI / 2, 0, 0))
	# Plinths, one per piece.
	for k in items.size():
		var id := String(items[k])
		var px := SLOT_X0 + k * SLOT_DX
		var base := Vector3(px, y + 0.0125, 0.0)
		HomeKit.box(row, Vector3(0.24, 0.035, 0.22), base + Vector3(0, 0.0175, 0), HomeKit.wood("walnut"))
		HomeKit.box(row, Vector3(0.2, 0.012, 0.18), base + Vector3(0, 0.041, 0), HomeKit.fabric(Color(0.42, 0.05, 0.1)))
		var tag := HomeKit.box(row, Vector3(0.12, 0.022, 0.004), base + Vector3(0, 0.018, 0.112), HomeKit.metal("brass"))
		tag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var holder := Node3D.new()
		holder.position = base + Vector3(0, 0.05 + 0.12, 0)
		row.add_child(holder)
		var in_case := CollectorCase.slotted(sid).has(id)
		var owned := LootVault.item_count(id) > 0
		var model := ItemModels.build(holder, "item", id, 0.22)
		if not in_case:
			_ghost(model, AMBER if owned else GHOST, owned)
		else:
			holder.rotation.y = -0.25 + 0.12 * k
		var tip := ""
		var nm := Loot.item_name(id)
		if in_case:
			tip = "%s: in the case" % nm
		elif owned:
			tip = "%s: click to slot it (you have %d; Gearhead's pays %d Cr). Slotted pieces stay in the case." % [nm, LootVault.item_count(id), Loot.item_sell_value(id)]
		else:
			tip = "%s: not found yet" % nm
		var c := HubClickable.make(row, Vector3(0.3, 0.3, 0.26), base + Vector3(0, 0.15, 0.02), tip, func(_b: int, _p: Vector3) -> void: click_piece(id))
		c.payload = id
		c.enabled = owned and not in_case
		plinths[id] = c
	rows[sid] = {"node": row, "strip_mat": strip_mat, "plate": plate}


## Turns a model into a hologram of itself: a faint blue outline for a
## missing piece, a pulsing amber one for a piece you own but haven't slotted.
func _ghost(model: Node3D, col: Color, pulse: bool) -> void:
	var m := HomeKit.holo(col, 0.28 if pulse else 0.14)
	if pulse:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = 1.2
		ready_mats.append(m)
	for n in model.find_children("*", "", true, false):
		if n is MeshInstance3D:
			(n as MeshInstance3D).material_override = m
			(n as MeshInstance3D).material_overlay = null
			(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif n is GPUParticles3D or n is CPUParticles3D or n is Light3D:
			(n as Node3D).visible = false
