extends "res://scripts/hub/vendors/counter_base.gd"
## The Job Board (C44), in the world: today's jobs (JobBoard, one pool for
## the old challenges and contracts, rolled for your level and maps) are
## paper notes pinned to a cork board. Click a note to track it (a TRACKED
## stamp thumps onto the paper; up to 2 at once, shown on the in-run HUD),
## progress is written on the note, click a tracked note twice to drop it,
## finished notes glow, and clicking a glowing note tears it off and pays.
## A torn-off note frees its spot. The cork holds MAX_NOTES at a time; when a
## board has more (old saves can migrate 6+), a paper flip tab pinned top
## right pages through them.
## C122: notes that pay Fame carry a violet FAME tab (the board always pins at
## least one), and a Real economy pilot's one-off STARTER note sits first,
## already stamped, on a mustard card that can't be dropped.

const A := preload("res://scripts/hub/vendors/vendor_art.gd")
const BX := 34.0
const NOTE_Y := 2.0
const SPAN := 3.64          # cork width the notes share
const MAX_NOTES := 5          # notes per page (the daily board pins 4, plus a Real economy starter; more stay readable via the flip tab)
const DROP_WINDOW := 3.0    # seconds to click a tracked note again to drop it
const PAPER := Color(0.93, 0.89, 0.76)

var notes: Array = []      # [{cid, root, paper, mat, text, bar, fill, stamp, click, torn, busy}]
var _drop_armed: Dictionary = {}   # cid -> seconds left to confirm a drop
var _offers_key: String = ""
var page: int = 0
var page_tab: Dictionary = {}   # {root, label, click} while the board has more than one page
var _t: float = 0.0
var _refresh_t: float = 0.0   # live 1 s refresh (progress, DONE glow, new day)


func build() -> void:
	var frame_m := A.wood(Color(0.42, 0.26, 0.15), 0.6, 1.5)
	Hub.solid_box(self, Vector3(0.2, 2.6, 4.0), Vector3(BX + 0.02, 2.1, 0), Color(0.18, 0.12, 0.08))
	A.mi(self, A.box_mesh(Vector3(0.02, 2.4, 3.8)), Vector3(BX - 0.09, 2.1, 0), A.cork())
	# Moulded frame: four bevelled rails with a darker inner lip.
	for y: float in [0.85, 3.35]:
		A.bbox(self, Vector3(0.1, 0.12, 4.04), Vector3(BX - 0.1, y, 0), frame_m, 0.025)
		A.mi(self, A.box_mesh(Vector3(0.02, 0.03, 3.82)), Vector3(BX - 0.11, y + (0.06 if y < 2.0 else -0.06), 0), A.wood(Color(0.25, 0.15, 0.08), 0.5))
	for z: float in [-1.96, 1.96]:
		A.bbox(self, Vector3(0.1, 2.62, 0.12), Vector3(BX - 0.1, 2.1, z), frame_m, 0.025)
	for s2: float in [-2.1, 2.1]:
		Hub.solid_box(self, Vector3(0.16, 3.6, 0.16), Vector3(BX + 0.02, 1.8, s2), Color(0.2, 0.2, 0.22))
		A.bbox(self, Vector3(0.3, 0.05, 0.3), Vector3(BX + 0.02, 0.05, s2), A.painted(Color(0.15, 0.15, 0.17), 0.5), 0.01)
	# Header plank with the title and a little hooded lamp strip.
	A.bbox(self, Vector3(0.08, 0.36, 3.2), Vector3(BX - 0.12, 3.62, 0), A.painted(Color(0.08, 0.1, 0.13), 0.4), 0.02)
	var title := label(self, "JOB BOARD", Vector3(BX - 0.17, 3.62, 0), HubUI.CYAN, 40, 0.0075)
	title.outline_size = 12
	A.bbox(self, Vector3(0.18, 0.04, 3.6), Vector3(BX - 0.2, 3.42, 0), A.metal(Color(0.3, 0.3, 0.32), 0.4), 0.01)
	A.mi(self, A.box_mesh(Vector3(0.03, 0.015, 3.5)), Vector3(BX - 0.24, 3.395, 0), A.glow(Color("a9ced7"), 0.62))
	label(self, "Track up to %d jobs: they show on your HUD in a run. Tear off finished notes for pay. New jobs daily." % JobBoard.max_tracked(), Vector3(BX - 0.112, 1.02, 0), Color(0.12, 0.08, 0.05), 24, 0.0028).outline_size = 0
	A.bbox(self, Vector3(0.01, 0.14, 3.66), Vector3(BX - 0.105, 1.02, 0), A.paper(), 0.002)
	# Old pins, torn corners and flyers for texture.
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var paper_m := A.paper()
	paper_m.albedo_color = Color(0.85, 0.82, 0.75)
	for i in 14:
		var p := Vector3(BX - 0.1, rng.randf_range(1.2, 3.1), rng.randf_range(-1.85, 1.85))
		if p.y < 1.22 or p.y > 2.8:
			var scrap := A.mi(self, A.box_mesh(Vector3(0.004, rng.randf_range(0.06, 0.18), rng.randf_range(0.06, 0.16))), p, paper_m)
			scrap.rotation.x = rng.randf_range(-0.6, 0.6)
			_pin(self, p + Vector3(-0.01, rng.randf_range(0.0, 0.04), 0), [Color(0.85, 0.15, 0.1), Color(0.15, 0.4, 0.85), Color(0.95, 0.75, 0.15), Color(0.2, 0.7, 0.3)][i % 4])
	_build_missions_plaque()  # missions: opens the Missions screen
	rebuild()


## missions: a steel plaque under the cork, "MISSIONS [M]", with a teal
## lamp strip. Clicking it (or M at the board) opens the full Missions
## screen (scripts/missions/missions_screen.gd): the story chains per map,
## separate from these daily notes.
func _build_missions_plaque() -> void:
	A.bbox(self, Vector3(0.06, 0.34, 1.5), Vector3(BX - 0.1, 0.5, 0), A.metal(Color(0.22, 0.25, 0.27), 0.45), 0.015)
	A.bbox(self, Vector3(0.02, 0.04, 1.36), Vector3(BX - 0.135, 0.36, 0), A.glow(Color(0.45, 1.0, 0.85), 1.6), 0.005)
	for z: float in [-0.68, 0.68]:
		A.cyl(self, 0.02, 0.02, Vector3(BX - 0.135, 0.6, z), A.brass(), Vector3(0, 0, PI / 2), 8)
	label(self, "MISSIONS  [M]", Vector3(BX - 0.135, 0.52, 0), Color(0.45, 1.0, 0.85), 40, 0.0042)
	var click := HubClickable.make(self, Vector3(0.1, 0.36, 1.5), Vector3(BX - 0.1, 0.5, 0), "Story missions on every map  [M]", func(_b: int, _p: Vector3) -> void: open_missions())
	click.highlight_color = HubUI.CYAN


## missions: the full-screen Missions UI as a hub panel.
func open_missions() -> Control:
	if hub == null:
		return null
	var s := MissionsScreen.new()
	hub.open_panel(s)
	return s


## A push pin: glossy plastic head on a steel needle, pushed into the cork.
static func _pin(parent: Node3D, pos: Vector3, c: Color) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	parent.add_child(root)
	var m := A.plain(c, 0.15)
	m.clearcoat_enabled = true
	A.cyl(root, 0.016, 0.02, Vector3(-0.022, 0, 0), m, Vector3(0, 0, PI / 2), 12)
	A.cyl(root, 0.026, 0.008, Vector3(-0.034, 0, 0), m, Vector3(0, 0, PI / 2), 14)
	A.cyl(root, 0.004, 0.02, Vector3(-0.006, 0, 0), A.chrome(), Vector3(0, 0, PI / 2), 6)
	return root


## Notes still on the cork: today's offers minus the ones already torn off.
static func pinned() -> Array:
	return JobBoard.offers().filter(func(id: Variant) -> bool: return JobBoard.status(String(id)) != "claimed")


func page_count() -> int:
	return maxi(1, ceili(float(pinned().size()) / float(MAX_NOTES)))


## (Re)pins the current page of notes. Called on build, whenever the pinned
## set changes (new day, a note torn off) and when the flip tab is pulled.
func rebuild() -> void:
	for n in notes:
		(n["root"] as Node3D).queue_free()
	notes.clear()
	var ids: Array = pinned()
	_offers_key = str(ids)
	var pages := page_count()
	page = clampi(page, 0, pages - 1)
	var first := page * MAX_NOTES
	var n := mini(ids.size() - first, MAX_NOTES)
	var pitch := SPAN / maxf(1.0, float(n))
	for k in n:
		notes.append(_make_note(String(ids[first + k]), -SPAN * 0.5 + pitch * (k + 0.5), k, minf(1.1, pitch - 0.1)))
	_build_page_tab(pages)
	refresh()


## Flips to the next page of notes (wraps). Returns false if there's only one.
func flip_page() -> bool:
	if page_count() <= 1:
		return false
	page = (page + 1) % page_count()
	_drop_armed.clear()
	rebuild()
	return true


## A dog-eared index card pinned above the notes: "MORE NOTES 1/2". Clicking
## it flips the board to the next page. Only there when a page overflows.
func _build_page_tab(pages: int) -> void:
	if not page_tab.is_empty():
		(page_tab["root"] as Node3D).queue_free()
		page_tab = {}
	if pages <= 1:
		return
	var root := Node3D.new()
	root.name = "PageTab"
	root.position = Vector3(BX - 0.13, 3.1, 1.38)
	add_child(root)
	var card_m := A.paper()
	card_m.albedo_color = Color(0.98, 0.86, 0.45)
	var card := A.mi(root, A.box_mesh(Vector3(0.008, 0.3, 0.74)), Vector3.ZERO, card_m)
	card.rotation.x = -0.05
	var edge := A.mi(root, A.box_mesh(Vector3(0.006, 0.04, 0.74)), Vector3(-0.006, -0.13, 0), A.plain(Color(0.85, 0.35, 0.12), 0.8))
	edge.rotation.x = -0.05
	var ear := A.mi(root, A.box_mesh(Vector3(0.006, 0.09, 0.09)), Vector3(-0.01, 0.12, 0.34), A.paper())
	ear.rotation.x = 0.785
	_pin(root, Vector3(-0.01, 0.1, -0.32), Color(0.2, 0.7, 0.3))
	var l := label(root, "", Vector3(-0.012, -0.02, 0.02), Color(0.12, 0.08, 0.05), 26, 0.0024)
	l.outline_size = 0
	var click := HubClickable.make(root, Vector3(0.08, 0.3, 0.74), Vector3.ZERO, "", func(_b: int, _p: Vector3) -> void: flip_page())
	click.highlight = card
	click.highlight_color = HubUI.CYAN
	l.text = "MORE NOTES  %d/%d  >" % [page + 1, pages]
	click.tooltip = "Flip to the next page of notes (%d/%d)  [Tab]" % [page + 1, pages]
	page_tab = {"root": root, "label": l, "click": click}


func _make_note(cid: String, z: float, k: int, w: float = 1.1) -> Dictionary:
	var root := Node3D.new()
	root.position = Vector3(BX - 0.13, NOTE_Y, z)
	var f := w / 1.1  # narrower paper when more notes share the cork
	add_child(root)
	var tilt := Node3D.new()      # the paper (tears off as one piece)
	tilt.rotation.x = [0.04, -0.03, 0.05][k % 3]
	root.add_child(tilt)
	var m := A.paper()
	m.albedo_color = PAPER
	m.metallic_specular = 0.08
	var paper := A.mi(tilt, A.box_mesh(Vector3(0.008, 1.45, w)), Vector3.ZERO, m)
	# Folded/curled bottom corner and a strip of tape on some notes.
	var curl := A.mi(tilt, A.box_mesh(Vector3(0.006, 0.12, 0.12)), Vector3(-0.012, -0.66, 0.49 * f), m)
	curl.rotation = Vector3(0.785, 0, 0)
	curl.rotation.y = -0.5
	if k % 2 == 1:
		var tape := A.mi(tilt, A.box_mesh(Vector3(0.004, 0.06, 0.2)), Vector3(-0.008, -0.7, -0.45 * f), A.glass(Color(0.95, 0.92, 0.75, 0.55)))
		tape.rotation.x = 0.6
	var narrow := f < 0.7   # five notes share the cork (a Real economy starter is up)
	var px := 0.0022 if narrow else 0.0028
	var text := label(tilt, "", Vector3(-0.012, 0.24, 0), Color(0.12, 0.1, 0.1), 30 if f < 0.9 else 34, px)
	text.outline_size = 0
	text.width = (w - 0.1) / px
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if narrow:
		# Smaller type hung from the top so long jobs stay on the paper.
		text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		text.position.y = 0.54
	var status := label(tilt, "", Vector3(-0.012, -0.56, 0), Color(0.12, 0.1, 0.1), 26 if f < 0.9 else 30, 0.0024)
	status.outline_size = 0
	var bar := A.mi(tilt, A.box_mesh(Vector3(0.004, 0.07, 0.8 * f)), Vector3(-0.007, -0.42, 0), A.plain(Color(0.72, 0.7, 0.64), 0.9))
	var fill := HubFX.box(tilt, Vector3(0.005, 0.06, 0.8 * f), Vector3(-0.0095, -0.42, 0), HubUI.GOOD, 1.2)
	var stamp := Node3D.new()
	stamp.position = Vector3(-0.016, -0.25, 0.08 * f)
	stamp.rotation.x = -0.35
	stamp.scale = Vector3.ONE * minf(1.0, f + 0.05)
	tilt.add_child(stamp)
	# Rubber-stamp ink: a double outline box around the word, slightly faded.
	var ink := A.plain(Color(0.78, 0.1, 0.08, 0.85), 0.9).duplicate() as StandardMaterial3D
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for d: float in [0.0, 0.018]:
		for y: float in [-1.0, 1.0]:
			A.mi(stamp, A.box_mesh(Vector3(0.002, 0.012, 0.62 - d * 2.0)), Vector3(0, y * (0.1 - d), 0), ink)
		for sz: float in [-1.0, 1.0]:
			A.mi(stamp, A.box_mesh(Vector3(0.002, 0.2 - d * 2.0, 0.012)), Vector3(0, 0, sz * (0.31 - d)), ink)
	var stamp_l := label(stamp, "TRACKED", Vector3(-0.003, 0, 0), Color(0.78, 0.1, 0.08, 0.9), 48, 0.0025)
	stamp_l.outline_size = 0
	stamp.visible = false
	var pin := _pin(root, Vector3(-0.01, 0.62, 0), [Color(0.85, 0.15, 0.1), Color(0.15, 0.4, 0.85), Color(0.95, 0.75, 0.15)][k % 3])
	pin.name = "Pin"
	var jd := JobBoard.def(cid)
	if JobBoard.is_starter(cid):
		m.albedo_color = Color(0.98, 0.84, 0.5)   # mustard index card: the one-off starter
		var band := A.mi(tilt, A.box_mesh(Vector3(0.004, 0.05, w)), Vector3(-0.007, -0.68, 0), A.plain(Color(0.85, 0.35, 0.12), 0.8))
		band.name = "StarterBand"
	if int(jd.get("fame", 0)) > 0:
		# Violet tab clipped to the top corner: this note feeds your Fame rank.
		var tab := Node3D.new()
		tab.name = "FameTab"
		tab.position = Vector3(-0.012, 0.69, -0.3 * f)
		tab.rotation.x = 0.12
		tilt.add_child(tab)
		var vio := A.plain(Color(0.55, 0.3, 0.78), 0.55)
		var tw := 0.4 * maxf(f, 0.75)
		A.mi(tab, A.box_mesh(Vector3(0.004, 0.11, tw)), Vector3.ZERO, vio)
		A.mi(tab, A.box_mesh(Vector3(0.003, 0.018, tw)), Vector3(-0.002, -0.046, 0), A.plain(Color(0.85, 0.7, 1.0), 0.4))
		var fl := label(tab, "+%d FAME" % int(jd["fame"]), Vector3(-0.004, 0.006, 0), Color(1, 0.95, 1), 26, 0.002)
		fl.outline_size = 4
	var torn := A.mi(root, A.box_mesh(Vector3(0.006, 0.1, 0.3)), Vector3(0, 0.6, 0.02), A.paper())
	torn.rotation.x = 0.3
	torn.visible = false
	var paid := label(root, "PAID", Vector3(-0.02, 0.1, 0), Color(0.9, 0.9, 0.85, 0.85), 60, 0.004)
	paid.visible = false
	var click := HubClickable.make(root, Vector3(0.08, 1.45, w), Vector3.ZERO, "", _on_note.bind(cid))
	click.highlight = paper
	click.highlight_color = HubUI.CYAN
	return {"cid": cid, "w": f, "root": root, "tilt": tilt, "paper": paper, "mat": m, "text": text, "status": status,
		"bar": bar, "fill": fill, "stamp": stamp, "click": click, "torn": torn, "paid": paid, "busy": false}


func note(cid: String) -> Dictionary:
	for n in notes:
		if String(n["cid"]) == cid:
			return n
	return {}


func _on_note(_b: int, _p: Vector3, cid: String) -> void:
	press(cid)


## Clicking a note: track it, nudge about progress (a second click within
## DROP_WINDOW drops it), or claim the pay.
func press(cid: String) -> void:
	var n := note(cid)
	if n.is_empty() or bool(n["busy"]):
		return
	var def := JobBoard.def(cid)
	var at := (n["root"] as Node3D).position
	match JobBoard.status(cid):
		"offered":
			var why := JobBoard.take_block(cid)
			if why != "":
				_wiggle(n)
				HubFX.float_text(self, at + Vector3(-0.3, 0.3, 0), "%d/%d TRACKED" % [JobBoard.tracked_count(), JobBoard.max_tracked()], Color(1, 0.6, 0.2), 60)
				say(why)
			elif JobBoard.take(cid):
				_thump_stamp(n)
				HubFX.float_text(self, at + Vector3(-0.3, 0.3, 0), "TRACKED", Color(1, 0.3, 0.25), 70)
		"active":
			if JobBoard.is_starter(cid):
				_wiggle(n)
				HubFX.float_text(self, at + Vector3(-0.3, 0.2, 0), "%d / %d  starter job\n(stays pinned until done)" % [JobBoard.progress(cid), JobBoard.target(cid)], HubUI.CYAN, 50)
			elif float(_drop_armed.get(cid, 0.0)) > 0.0:
				_drop_armed.erase(cid)
				if JobBoard.drop(cid):
					(n["stamp"] as Node3D).visible = false
					HubFX.float_text(self, at + Vector3(-0.3, 0.2, 0), "DROPPED", HubUI.CYAN, 60)
			else:
				_drop_armed[cid] = DROP_WINDOW
				_wiggle(n)
				HubFX.float_text(self, at + Vector3(-0.3, 0.2, 0), "%d / %d  keep at it\n(click again to drop it)" % [JobBoard.progress(cid), JobBoard.target(cid)], HubUI.CYAN, 50)
		"ready":
			if JobBoard.claim(cid):
				_tear_off(n)
				HubFX.float_text(self, at + Vector3(-0.4, 0.2, 0), "+" + JobBoard.reward_text(def), HubUI.ACCENT, 80, 0.6, 2.2)
	refresh()


func _wiggle(n: Dictionary) -> void:
	var tilt := n["tilt"] as Node3D
	var tw := tilt.create_tween()
	tw.tween_property(tilt, "rotation:z", 0.05, 0.08)
	tw.tween_property(tilt, "rotation:z", 0.0, 0.3).set_trans(Tween.TRANS_ELASTIC)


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


## Updates every note from the board state (progress, glow, stamps).
func refresh() -> void:
	# Wait for a tear-off to finish flying before the notes slide together.
	if str(pinned()) != _offers_key and not notes.any(func(x: Dictionary) -> bool: return bool(x["busy"])):
		rebuild()
		return
	var full := JobBoard.tracked_count() >= JobBoard.max_tracked()
	for n in notes:
		var cid := String(n["cid"])
		var def := JobBoard.def(cid)
		var status := JobBoard.status(cid)
		var text := n["text"] as Label3D
		var stat_l := n["status"] as Label3D
		var click := n["click"] as HubClickable
		var kind := String({"hub": "HUB JOB", "starter": "STARTER JOB"}.get(String(def.get("kind", "run")), "RUN JOB"))
		text.text = "%s\n\n%s\n\nREWARD\n%s" % [kind, String(def.get("text", cid)).trim_prefix("Starter: ").to_upper(), JobBoard.reward_text(def)]
		var target := JobBoard.target(cid)
		var prog := JobBoard.progress(cid)
		(n["stamp"] as Node3D).visible = status in ["active", "ready"]
		(n["bar"] as Node3D).visible = status in ["active", "ready"]
		var fill := n["fill"] as Node3D
		fill.visible = (n["bar"] as Node3D).visible and prog > 0
		var u := clampf(float(prog) / float(maxi(1, target)), 0.0, 1.0)
		var f := float(n.get("w", 1.0))
		fill.scale = Vector3(1, 1, maxf(u, 0.001))
		fill.position.z = (-0.4 + 0.4 * u) * f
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
		var key := notes.find(n) + 1
		match status:
			"offered":
				stat_l.text = "%d/%d TRACKED" % [JobBoard.tracked_count(), JobBoard.max_tracked()] if full else "CLICK TO TRACK"
				click.tooltip = "%s\nReward: %s\n%s  [%d]" % [def.get("text", cid), JobBoard.reward_text(def), "Drop a tracked job first" if full else "Click to track it (shows on your HUD in a run)", key]
			"active":
				stat_l.text = "%d / %d" % [prog, target]
				if JobBoard.is_starter(cid):
					click.tooltip = "%s\nProgress %d / %d\nOne-off starter job for a new pilot: already tracked, free slot, pays %s  [%d]" % [def.get("text", cid), prog, target, JobBoard.reward_text(def), key]
				else:
					click.tooltip = "%s\nProgress %d / %d (counts from when you took it)\nClick twice to drop it  [%d]" % [def.get("text", cid), prog, target, key]
			"ready":
				stat_l.text = "DONE!  TEAR OFF TO CLAIM"
				click.tooltip = "Finished! Click to tear it off and collect %s  [%d]" % [JobBoard.reward_text(def), key]
			_:
				stat_l.text = ""
				click.tooltip = ""


func _process(delta: float) -> void:
	_t += delta
	_refresh_t += delta
	for cid in _drop_armed.keys():
		_drop_armed[cid] = float(_drop_armed[cid]) - delta
		if float(_drop_armed[cid]) <= 0.0:
			_drop_armed.erase(cid)
	if _refresh_t >= 1.0:
		_refresh_t = 0.0
		refresh()
	for n in notes:
		var m := n["mat"] as StandardMaterial3D
		if m.emission_enabled:
			m.emission_energy_multiplier = 0.8 + 0.4 * sin(_t * 4.0)


# --------------------------------------------------------------- session
func open() -> void:
	refresh()
	focus(Hub.view(Vector3(30.95, 2.25, 0.0), Vector3(34.0, 2.2, 0.0)), _hint())


func _hint() -> String:
	var more := "    [Tab] more notes" if page_count() > 1 else ""
	return "[1-%d] track a job (max %d)    twice on a tracked note: drop it    glowing note: tear off for pay%s    [M] missions    [Esc] leave" % [notes.size(), JobBoard.max_tracked(), more]


func handle_key(k: int) -> bool:
	if k >= KEY_1 and k <= KEY_5:
		var i := k - KEY_1
		if i < notes.size():
			press(String(notes[i]["cid"]))
		return true
	if k == KEY_TAB:
		return flip_page()
	if k == KEY_M:  # missions: story chains screen
		return open_missions() != null
	return false
