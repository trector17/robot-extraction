extends "res://scripts/hub/vendors/counter_base.gd"
## The Contract Board, in the world: today's jobs are paper notes pinned to
## a cork board. Click a note to accept it (an ACCEPTED stamp thumps onto
## the paper), progress is written on the note, finished notes glow, and
## clicking a glowing note tears it off and pays out.

const BX := 34.0
const NOTE_Z: Array[float] = [-1.3, 0.0, 1.3]
const NOTE_Y := 2.0
const PAPER := Color(0.93, 0.89, 0.76)

var date: String = ""      # "" = today (tests may pin a date)
var notes: Array = []      # [{cid, root, paper, mat, text, bar, fill, stamp, click, torn, busy}]
var _offers_key: String = ""
var _t: float = 0.0


func build() -> void:
	Hub.solid_box(self, Vector3(0.2, 2.6, 4.0), Vector3(BX, 2.1, 0), Color(0.25, 0.18, 0.12))
	HubFX.box(self, Vector3(0.02, 2.4, 3.8), Vector3(BX - 0.11, 2.1, 0), Color(0.55, 0.4, 0.25))   # cork
	for s in [-2.05, 2.05]:
		Hub.solid_box(self, Vector3(0.18, 3.4, 0.18), Vector3(BX, 1.7, s), Color(0.2, 0.2, 0.22))
	HubFX.box(self, Vector3(0.05, 0.06, 4.0), Vector3(BX - 0.13, 3.43, 0), HubUI.CYAN, 2.0)
	var title := label(self, "DAILY CONTRACTS", Vector3(BX - 0.14, 3.15, 0), HubUI.CYAN, 40, 0.01)
	title.outline_size = 12
	label(self, "Accept a job, do the work, come back and tear it off for your pay. New jobs every day.", Vector3(BX - 0.13, 0.98, 0), Color(0.9, 0.85, 0.7), 24, 0.004)
	# Old drawing pins and paper scraps for texture.
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	for i in 7:
		var p := Vector3(BX - 0.12, rng.randf_range(1.0, 3.0), rng.randf_range(-1.85, 1.85))
		if absf(p.z - NOTE_Z[0]) > 0.7 and absf(p.z - NOTE_Z[1]) > 0.7 and absf(p.z - NOTE_Z[2]) > 0.7 or p.y < 1.15 or p.y > 2.85:
			var scrap := HubFX.box(self, Vector3(0.005, rng.randf_range(0.08, 0.2), rng.randf_range(0.08, 0.2)), p, PAPER.darkened(0.25))
			scrap.rotation.x = rng.randf_range(-0.6, 0.6)
	rebuild()


## (Re)pins today's notes. Called on build and whenever the day changes.
func rebuild() -> void:
	for n in notes:
		(n["root"] as Node3D).queue_free()
	notes.clear()
	var st := VendorLogic.contracts_state(date)
	var offers: Array = st["offers"]
	_offers_key = str(offers)
	for k in mini(offers.size(), NOTE_Z.size()):
		notes.append(_make_note(String(offers[k]), NOTE_Z[k], k))
	refresh()


func _make_note(cid: String, z: float, k: int) -> Dictionary:
	var root := Node3D.new()
	root.position = Vector3(BX - 0.13, NOTE_Y, z)
	add_child(root)
	var tilt := Node3D.new()      # the paper (tears off as one piece)
	tilt.rotation.x = [0.04, -0.03, 0.05][k % 3]
	root.add_child(tilt)
	var paper := HubFX.box(tilt, Vector3(0.012, 1.45, 1.1), Vector3.ZERO, PAPER)
	var m := paper.material_override as StandardMaterial3D
	var text := label(tilt, "", Vector3(-0.012, 0.18, 0), Color(0.12, 0.1, 0.1), 34, 0.0028)
	text.outline_size = 0
	text.width = 340
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var status := label(tilt, "", Vector3(-0.012, -0.5, 0), Color(0.12, 0.1, 0.1), 30, 0.0028)
	status.outline_size = 0
	var bar := HubFX.box(tilt, Vector3(0.005, 0.07, 0.8), Vector3(-0.009, -0.36, 0), Color(0.25, 0.22, 0.2))
	var fill := HubFX.box(tilt, Vector3(0.006, 0.07, 0.8), Vector3(-0.011, -0.36, 0), HubUI.GOOD, 1.2)
	var stamp := Node3D.new()
	stamp.position = Vector3(-0.016, -0.12, 0.1)
	stamp.rotation.x = -0.35
	tilt.add_child(stamp)
	var frame := HubFX.box(stamp, Vector3(0.002, 0.2, 0.62), Vector3.ZERO, Color(0.8, 0.12, 0.1, 1.0))
	frame.material_override = mat(Color(0.8, 0.12, 0.1))
	HubFX.box(stamp, Vector3(0.002, 0.16, 0.58), Vector3(-0.001, 0, 0), PAPER)
	var stamp_l := label(stamp, "ACCEPTED", Vector3(-0.003, 0, 0), Color(0.8, 0.12, 0.1), 48, 0.0025)
	stamp_l.outline_size = 0
	stamp.visible = false
	var pin := RobotBuilder.add_sphere(root, 0.035, Vector3(-0.02, 0.66, 0), [Color(0.85, 0.15, 0.1), Color(0.15, 0.4, 0.85), Color(0.95, 0.75, 0.15)][k % 3])
	pin.name = "Pin"
	var torn := HubFX.box(root, Vector3(0.008, 0.12, 0.3), Vector3(0, 0.62, 0.02), PAPER.darkened(0.1))
	torn.rotation.x = 0.3
	torn.visible = false
	var paid := label(root, "PAID", Vector3(-0.02, 0.1, 0), Color(0.9, 0.9, 0.85, 0.85), 60, 0.004)
	paid.visible = false
	var click := HubClickable.make(root, Vector3(0.08, 1.45, 1.1), Vector3.ZERO, "", _on_note.bind(cid))
	click.highlight = paper
	click.highlight_color = HubUI.CYAN
	return {"cid": cid, "root": root, "tilt": tilt, "paper": paper, "mat": m, "text": text, "status": status,
		"bar": bar, "fill": fill, "stamp": stamp, "click": click, "torn": torn, "paid": paid, "busy": false}


func note(cid: String) -> Dictionary:
	for n in notes:
		if String(n["cid"]) == cid:
			return n
	return {}


func _on_note(_b: int, _p: Vector3, cid: String) -> void:
	press(cid)


## Clicking a note: accept it, nudge about progress, or claim the pay.
func press(cid: String) -> void:
	var n := note(cid)
	if n.is_empty() or bool(n["busy"]):
		return
	var def := VendorLogic.contract_def(cid)
	match VendorLogic.contract_status(cid, date):
		"offered":
			if VendorLogic.accept_contract(cid, date):
				_thump_stamp(n)
				HubFX.float_text(self, (n["root"] as Node3D).position + Vector3(-0.3, 0.3, 0), "ACCEPTED", Color(1, 0.3, 0.25), 70)
		"active":
			var tilt := n["tilt"] as Node3D
			var tw := tilt.create_tween()
			tw.tween_property(tilt, "rotation:z", 0.05, 0.08)
			tw.tween_property(tilt, "rotation:z", 0.0, 0.3).set_trans(Tween.TRANS_ELASTIC)
			HubFX.float_text(self, (n["root"] as Node3D).position + Vector3(-0.3, 0.2, 0), "%d / %d  keep at it" % [VendorLogic.contract_progress(cid, date), int(def["target"])], HubUI.CYAN, 50)
		"ready":
			if VendorLogic.claim_contract(cid, date):
				_tear_off(n)
				HubFX.float_text(self, (n["root"] as Node3D).position + Vector3(-0.4, 0.2, 0), "+" + VendorLogic.reward_text(def), HubUI.ACCENT, 80, 0.6, 2.2)
	refresh()


func _thump_stamp(n: Dictionary) -> void:
	var s := n["stamp"] as Node3D
	s.visible = true
	s.scale = Vector3.ONE * 2.2
	var tw := s.create_tween()
	tw.tween_property(s, "scale", Vector3.ONE, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(s, "scale", Vector3.ONE * 1.06, 0.05)
	tw.tween_property(s, "scale", Vector3.ONE, 0.08)
	var root := n["root"] as Node3D
	var tw2 := root.create_tween()
	tw2.tween_interval(0.16)
	tw2.tween_property(root, "position:x", root.position.x + 0.02, 0.04)
	tw2.tween_property(root, "position:x", root.position.x, 0.12)


func _tear_off(n: Dictionary) -> void:
	n["busy"] = true
	var tilt := n["tilt"] as Node3D
	(n["torn"] as Node3D).visible = true
	var tw := tilt.create_tween()
	tw.tween_property(tilt, "rotation:x", 0.5, 0.12)
	tw.tween_property(tilt, "rotation:x", -0.15, 0.08)
	tw.set_parallel(true)
	tw.chain().tween_property(tilt, "position", Vector3(-0.9, -1.6, 0.4), 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(tilt, "rotation", Vector3(1.4, 0.8, 0.6), 0.8)
	tw.tween_property(tilt, "scale", Vector3.ONE * 0.7, 0.8)
	tw.chain().tween_callback(func() -> void:
		tilt.visible = false
		n["busy"] = false
		refresh())


## Updates every note from the contract state (progress, glow, stamps).
func refresh() -> void:
	var st := VendorLogic.contracts_state(date)
	if str(st["offers"]) != _offers_key:
		rebuild()
		return
	for n in notes:
		var cid := String(n["cid"])
		var def := VendorLogic.contract_def(cid)
		var status := VendorLogic.contract_status(cid, date)
		var text := n["text"] as Label3D
		var stat_l := n["status"] as Label3D
		var click := n["click"] as HubClickable
		text.text = "%s\n\nREWARD\n%s" % [String(def.get("text", cid)).to_upper(), VendorLogic.reward_text(def)]
		var target := int(def.get("target", 1))
		var prog := VendorLogic.contract_progress(cid, date)
		(n["stamp"] as Node3D).visible = status != "offered" and (n["stamp"] as Node3D).visible or status in ["active", "ready"]
		(n["bar"] as Node3D).visible = status in ["active", "ready"]
		var fill := n["fill"] as Node3D
		fill.visible = (n["bar"] as Node3D).visible and prog > 0
		var u := clampf(float(prog) / float(maxi(1, target)), 0.0, 1.0)
		fill.scale = Vector3(1, 1, maxf(u, 0.001))
		fill.position.z = -0.4 + 0.4 * u
		var m := n["mat"] as StandardMaterial3D
		m.emission_enabled = status == "ready"
		if status == "ready":
			m.emission = Color(1.0, 0.85, 0.35)
		var claimed := status == "claimed"
		if claimed and not bool(n["busy"]):
			(n["tilt"] as Node3D).visible = false
			(n["torn"] as Node3D).visible = true
		(n["paid"] as Node3D).visible = claimed and not bool(n["busy"])
		click.enabled = not claimed
		match status:
			"offered":
				stat_l.text = "CLICK TO ACCEPT"
				click.tooltip = "%s\nReward: %s\nClick to accept  [%d]" % [def.get("text", cid), VendorLogic.reward_text(def), notes.find(n) + 1]
			"active":
				stat_l.text = "%d / %d" % [prog, target]
				click.tooltip = "%s\nProgress %d / %d (counts from when you accepted)" % [def.get("text", cid), prog, target]
			"ready":
				stat_l.text = "DONE!  TEAR OFF TO CLAIM"
				click.tooltip = "Finished! Click to tear it off and collect %s  [%d]" % [VendorLogic.reward_text(def), notes.find(n) + 1]
			_:
				stat_l.text = ""
				click.tooltip = ""


func _process(delta: float) -> void:
	_t += delta
	for n in notes:
		var m := n["mat"] as StandardMaterial3D
		if m.emission_enabled:
			m.emission_energy_multiplier = 0.35 + 0.25 * sin(_t * 4.0)


# --------------------------------------------------------------- session
func open() -> void:
	refresh()
	focus(Hub.view(Vector3(31.55, 2.1, 0.0), Vector3(34.0, 2.05, 0.0)), _hint())


func _hint() -> String:
	return "Click a note [1-3] to accept it    glowing notes are done: click to tear off and get paid    [Esc] leave"


func handle_key(k: int) -> bool:
	if k >= KEY_1 and k <= KEY_3:
		var i := k - KEY_1
		if i < notes.size():
			press(String(notes[i]["cid"]))
		return true
	return false
