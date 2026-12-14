class_name HomeTrophyWall
extends Node3D
## The trophy wall on the north wall of your Base (C88 / H32), between the
## travel pipe and the Fabricator bay. A felt-backed wall cabinet:
##   - top of the back panel: the Vault Warden's head on a shield (boss
##     kills), your Ring belts on the left (C94 save), framed WANTED posters
##     of nemeses you retired on the right;
##   - the shelf: the Rival Cup, Nemesis Tags, Red Yard Beacon and a First
##     Extract beacon per map;
##   - the cabinet top: three glass-domed pedestals for the first Refined,
##     Legendary and Mystic part you brought home (the real part on show).
## Locked trophies stand as dark shadows with "???" plates; the metal
## (bronze, silver, gold) and the ornaments climb with each tier. Walk up
## and press E to step in; the hint names your next goal.
## Rules: Trophies (scripts/progression/trophies.gd). Local +Z faces the room.

const POS := Vector3(4.4, 0, 12.2)
const W := 4.3
const H := 3.25
const SHELF_Y := 1.62
const TOP_Y := 0.86            # cabinet top (pedestals)
const HANG_Y := 2.45           # belts / posters / boss head
const FELT := Color(0.13, 0.19, 0.2)
const GOLD := Color(1.0, 0.8, 0.3)

var hub: Hub
var interactable: HubInteractable
var _items: Node3D
var _count_sign: Label3D
var _sig := ""
var _poll := 0.0
var rows: Array = []             # last Trophies.list()


func setup(p_hub: Hub, _room: Node3D) -> void:
	hub = p_hub
	position = POS
	_build_shell()
	_items = Node3D.new()
	_items.name = "Items"
	add_child(_items)
	interactable = HubInteractable.make("Trophy wall", focus, 2.2)
	interactable.position = Vector3(0, 1.0, 1.3)
	add_child(interactable)
	refresh()


func view() -> Transform3D:
	return Hub.view(to_global(Vector3(0, 1.75, 3.9)), to_global(Vector3(0, 1.75, 0)))


func focus() -> void:
	refresh()
	hub.focus_view(self, view(), _hint(), Callable(), 0.8)


func _hint() -> String:
	return "Trophies %d / %d.  %s   Esc: leave" % [Trophies.earned_count(rows), rows.size(), Trophies.next_goal(rows)]


func _process(delta: float) -> void:
	_poll -= delta
	if _poll <= 0.0:
		_poll = 2.0
		refresh()


## Rebuilds the trophies when anything they show changed.
func refresh(force: bool = false) -> void:
	var sig := Trophies.signature()
	if sig == _sig and not force:
		return
	_sig = sig
	rows = Trophies.list()
	for c in _items.get_children():
		c.free()
	_count_sign.text = "%d / %d" % [Trophies.earned_count(rows), rows.size()]
	var shelf: Array = []
	var peds: Array = []
	for e in rows:
		match String(e["kind"]):
			"pedestal":
				peds.append(e)
			"boss_head":
				_place(e, Vector3(0, HANG_Y - 0.15, 0.06), false)
			_:
				shelf.append(e)
	_row(shelf, SHELF_Y + 0.03, 0.36, true)
	_row(peds, TOP_Y, 0.38, true)
	_hang_belts()
	_hang_posters()


func _row(list: Array, y: float, z: float, plate: bool) -> void:
	var n := list.size()
	if n == 0:
		return
	var span := W - 0.7
	for i in n:
		var x := 0.0 if n == 1 else lerpf(-span / 2, span / 2, float(i) / float(n - 1))
		_place(list[i], Vector3(x, y, z), plate)


func _place(e: Dictionary, pos: Vector3, plate: bool) -> void:
	var holder := Node3D.new()
	holder.position = pos
	holder.set_meta("trophy", String(e["id"]))
	holder.set_meta("metal", int(e["metal"]))
	_items.add_child(holder)
	TrophyModels.build(holder, e)
	var earned := int(e["metal"]) >= 0
	var text := String(e["label"]) if earned else "???\n" + String(e["goal"]).to_upper()
	if earned and String(e["kind"]) != "pedestal":
		text += "\n%s  x%d" % [Trophies.metal_name(int(e["metal"])).to_upper(), int(e["value"])]
	var pw := 0.6
	var ph := 0.13
	var py := -0.08
	var pz := 0.17 if plate else 0.08
	if String(e["kind"]) == "boss_head":
		py = 0.0
		pz = 0.075
	# a dark steel plate with the name engraved in gold (dim grey when locked)
	var pm := RobotBuilder.add_plate(holder, Vector3(pw, ph, 0.012), Vector3(0, py, pz), Color(0.08, 0.08, 0.09), "none")
	pm.material_override = RobotBuilder.make_mat(Color(0.08, 0.08, 0.09), false, 2.0, "steel")
	RobotBuilder.add_plate(holder, Vector3(pw + 0.02, 0.01, 0.014), Vector3(0, py + ph / 2, pz), Trophies.metal_color(int(e["metal"])) if earned else Color(0.2, 0.2, 0.22), "none")
	SignKit.on_board(holder, Transform3D(Basis(), Vector3(0, py, pz)), Vector2(pw, ph), 0.012, text,
		{"font_size": 44, "pixel": 0.0011, "color": GOLD if earned else Color(0.55, 0.6, 0.65), "outline": 2, "name": "Plate"})


func _hang_belts() -> void:
	var belts := Trophies.belts()
	var x0 := -W / 2 + 0.55
	var hdr := Node3D.new()
	hdr.position = Vector3(x0 + 0.15, HANG_Y + 0.42, 0.04)
	_items.add_child(hdr)
	SignKit.on_board(hdr, Transform3D(), Vector2(0.8, 0.09), 0.01, "RING BELTS" if not belts.is_empty() else "RING BELTS: WIN A TITLE",
		{"font_size": 34, "pixel": 0.0012, "color": GOLD, "outline": 3, "name": "BeltSign"})
	for i in belts.size():
		var b: Dictionary = belts[belts.size() - 1 - i]
		var h := Node3D.new()
		h.set_meta("belt", true)
		h.position = Vector3(x0 + (i % 2) * 0.55 - 0.1, HANG_Y + 0.22 - (i / 2) * 0.32, 0.04)
		_items.add_child(h)
		TrophyModels.mini_belt(h, String(b.get("div", "")), bool(b.get("lost", false)))
		SignKit.on_board(h, Transform3D(Basis(), Vector3(0, -0.11, 0.0)), Vector2(0.5, 0.07), 0.01,
			"%s  S%d" % [String(b.get("div", "")).replace(" League", "").to_upper(), int(b.get("season", 1))],
			{"font_size": 28, "pixel": 0.0011, "color": Color(0.95, 0.9, 0.75), "outline": 3, "name": "BeltPlate"})


func _hang_posters() -> void:
	var ps := Trophies.posters()
	var x0 := W / 2 - 0.55
	var hdr := Node3D.new()
	hdr.position = Vector3(x0 - 0.15, HANG_Y + 0.42, 0.04)
	_items.add_child(hdr)
	SignKit.on_board(hdr, Transform3D(), Vector2(0.8, 0.09), 0.01, "RETIRED NEMESES" if not ps.is_empty() else "NEMESES: RETIRE ONE (3 WINS)",
		{"font_size": 34, "pixel": 0.0012, "color": Color(1.0, 0.45, 0.35), "outline": 3, "name": "PosterSign"})
	for i in ps.size():
		var p: Dictionary = ps[ps.size() - 1 - i]
		var h := Node3D.new()
		h.set_meta("poster", true)
		h.position = Vector3(x0 + 0.3 - i * 0.36, HANG_Y + 0.08, 0.04)
		_items.add_child(h)
		TrophyModels.poster(h, p)
		SignKit.on_board(h, Transform3D(Basis(), Vector3(0, 0.13, 0.03)), Vector2(0.24, 0.05), 0.002, "WANTED",
			{"font_size": 30, "pixel": 0.0009, "color": Color(0.25, 0.1, 0.05), "outline": 0, "name": "Wanted"})
		SignKit.on_board(h, Transform3D(Basis(), Vector3(0, -0.11, 0.03)), Vector2(0.24, 0.08), 0.002,
			"%s\n%s" % [String(p["callsign"]).to_upper(), String(p["title"]).to_upper()],
			{"font_size": 28, "pixel": 0.0008, "color": Color(0.15, 0.08, 0.04), "outline": 0, "name": "Callsign"})


# ================================================================ shell
func _build_shell() -> void:
	var steel := Color(0.22, 0.23, 0.26)
	var wood := RobotBuilder.make_mat(TrophyModels.WOOD, false, 2.0, "wood")
	# back panel: felt in a steel frame
	var felt := RobotBuilder.add_box(self, Vector3(W, H - 0.9, 0.04), Vector3(0, 0.9 + (H - 0.9) / 2, 0.02), FELT)
	felt.material_override = RobotBuilder.make_mat(FELT, false, 2.0, "cloth")
	for sx in [-1.0, 1.0]:
		RobotBuilder.add_plate(self, Vector3(0.08, H, 0.1), Vector3(sx * (W / 2 + 0.04), H / 2, 0.05), steel, "none")
	RobotBuilder.add_plate(self, Vector3(W + 0.16, 0.1, 0.12), Vector3(0, H + 0.05, 0.06), steel, "none")
	for sx in [-1.0, 1.0]:
		for y in [0.06, H + 0.05]:
			RobotBuilder.add_sphere(self, 0.035, Vector3(sx * (W / 2 + 0.04), y, 0.11), TrophyModels.BRASS)
	# low cabinet: wooden doors with brass pulls, a stone top
	var cab := Hub.solid_box(self, Vector3(W, TOP_Y - 0.04, 0.5), Vector3(0, (TOP_Y - 0.04) / 2, 0.25), Color(0.1, 0.07, 0.05))
	cab.name = "Cabinet"
	var doors := 4
	for i in doors:
		var x := lerpf(-W / 2 + W / doors / 2, W / 2 - W / doors / 2, float(i) / float(doors - 1))
		var d := MeshInstance3D.new()
		d.mesh = MeshKit.bevel_box(Vector3(W / doors - 0.06, TOP_Y - 0.18, 0.03), 0.012)
		d.material_override = wood
		d.position = Vector3(x, (TOP_Y - 0.04) / 2, 0.51)
		add_child(d)
		RobotBuilder.add_rod(self, 0.012, 0.16, Vector3(x + (0.38 if i % 2 == 0 else -0.38) * 0.6, (TOP_Y - 0.04) / 2, 0.54), Vector3.ZERO, TrophyModels.BRASS)
	var top := MeshInstance3D.new()
	top.mesh = MeshKit.bevel_box(Vector3(W + 0.06, 0.05, 0.56), 0.012)
	top.material_override = RobotBuilder.make_mat(Color(0.16, 0.16, 0.18), false, 2.0, "rock")
	top.position = Vector3(0, TOP_Y - 0.025, 0.27)
	add_child(top)
	# shelf on two brackets with an LED strip under its lip
	var sh := MeshInstance3D.new()
	sh.mesh = MeshKit.bevel_box(Vector3(W - 0.1, 0.05, 0.42), 0.01)
	sh.material_override = wood
	sh.position = Vector3(0, SHELF_Y, 0.25)
	add_child(sh)
	for sx in [-1.0, 0.0, 1.0]:
		RobotBuilder.add_strut(self, Vector3(sx * (W / 2 - 0.3), SHELF_Y - 0.3, 0.04), Vector3(sx * (W / 2 - 0.3), SHELF_Y - 0.02, 0.4), 0.03, steel)
	RobotBuilder.add_glow(self, Vector3(W - 0.2, 0.012, 0.012), Vector3(0, SHELF_Y - 0.032, 0.45), Color(1.0, 0.85, 0.6), 1.5)
	RobotBuilder.add_glow(self, Vector3(W - 0.2, 0.012, 0.012), Vector3(0, H - 0.04, 0.09), Color(1.0, 0.85, 0.6), 1.5)
	# header: a riveted steel sign over the frame
	var hdr := RobotBuilder.add_plate(self, Vector3(1.9, 0.28, 0.05), Vector3(0, H + 0.3, 0.07), Color(0.07, 0.07, 0.09), "none")
	hdr.material_override = RobotBuilder.make_mat(Color(0.07, 0.07, 0.09), false, 2.0, "paint")
	for sx in [-0.88, 0.88]:
		RobotBuilder.add_sphere(self, 0.018, Vector3(sx, H + 0.3, 0.1), Color(0.6, 0.55, 0.45))
	SignKit.on_board(self, Transform3D(Basis(), Vector3(-0.2, H + 0.3, 0.07)), Vector2(1.3, 0.24), 0.05, "TROPHY WALL",
		{"font_size": 64, "pixel": 0.003, "color": GOLD, "outline": 6, "name": "Header"})
	_count_sign = SignKit.on_board(self, Transform3D(Basis(), Vector3(0.72, H + 0.3, 0.07)), Vector2(0.4, 0.2), 0.05, "0 / 0",
		{"font_size": 48, "pixel": 0.0026, "color": HubUI.CYAN, "outline": 4, "name": "Count"})
	var fill := OmniLight3D.new()
	fill.name = "Fill"
	fill.position = Vector3(0, 1.6, 1.6)
	fill.light_color = Color(1.0, 0.92, 0.8)
	fill.light_energy = 1.1
	fill.omni_range = 3.6
	add_child(fill)
	# two warm picture lights on arms
	for x in [-1.2, 1.2]:
		RobotBuilder.add_rod(self, 0.012, 0.35, Vector3(x, H - 0.05, 0.22), Vector3(PI / 2, 0, 0), steel)
		RobotBuilder.add_cone(self, 0.06, 0.03, 0.08, Vector3(x, H - 0.08, 0.4), Vector3(0, 0, 0), Color(0.12, 0.12, 0.14))
		var l := SpotLight3D.new()
		l.position = Vector3(x, H - 0.1, 0.42)
		l.rotation = Vector3(-1.2, 0, 0)
		l.light_color = Color(1.0, 0.88, 0.7)
		l.light_energy = 2.0
		l.spot_range = 4.0
		l.spot_angle = 50.0
		add_child(l)
