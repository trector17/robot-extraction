extends Node3D
## Hall of Fame (C88 / H32): a stone monument east of the Brass Tusk statue
## in the Plaza, facing it. Two engraved boards under a gold-neon arch:
##   FAME  - you against every Ring rival and every nemesis pilot (rivals
##           keep no Fame ledger, so theirs is derived: Trophies.rival_fame /
##           nemesis_fame, tuned in data/hub/trophies.json "hall");
##   RING  - the Ranked Ring ladder (arena.leaderboard(): rating + record).
## The top three plaques are gold, silver and bronze; your plaque glows cyan
## and, if you are below the cut, takes the last line with your place. A
## gold cup crowns the centre pillar and a plate under the boards lists your
## own records. Press E to step in. Rules: Trophies (scripts/progression).

const POS := Vector3(9.6, 0, -7.0)
const ROT := -PI / 2               # local +Z faces -X (toward the statue)
const BOARD := Vector2(1.9, 2.3)
const BOARD_Y := 1.55
const ROW_H := 0.21
const ANGLE := 0.2                 # boards turn in a little, like an open book
const GOLD := Color(1.0, 0.8, 0.3)
const NEMESIS_TINT := Color(1.0, 0.55, 0.45)

var hub: Hub
var interactable: HubInteractable
var boards: Dictionary = {}       # "fame" / "ring" -> {root, rows: [{plate, place, name, value, glow}]}
var records: Label3D
var _poll := 0.0
var _sig := ""
var fame_top: Array = []          # last Trophies.top() of each board
var ring_top: Array = []


func setup(p_hub: Hub) -> void:
	hub = p_hub
	name = "HallOfFame"
	position = POS
	rotation.y = ROT
	_build()
	interactable = HubInteractable.make("Hall of Fame", focus, 2.4)
	interactable.position = Vector3(0, 1.0, 1.8)
	add_child(interactable)
	_add_crowd_obstacles.call_deferred()
	refresh.call_deferred()


func _add_crowd_obstacles() -> void:
	var pl := hub.module("plaza_life") if hub else null
	var crowd: Variant = pl.get("crowd") if pl else null
	if crowd == null:
		return
	for x in [-1.6, 0.0, 1.6]:
		crowd.call("add_obstacle", to_global(Vector3(x, 0, 0.2)), 1.0)


func view() -> Transform3D:
	return Hub.view(to_global(Vector3(0, 1.9, 4.3)), to_global(Vector3(0, 1.75, 0)))


func focus() -> void:
	refresh(true)
	hub.focus_view(self, view(), _hint(), Callable(), 0.8)


func _hint() -> String:
	var fp := _your_place(fame_top)
	var rp := _your_place(ring_top)
	return "Fame: you are #%d.  Ring: #%d.   Esc: leave" % [fp, rp]


func _your_place(top: Array) -> int:
	for r in top:
		if bool(r.get("you", false)):
			return int(r["place"])
	return 0


func _process(delta: float) -> void:
	_poll -= delta
	if _poll <= 0.0:
		_poll = 3.0
		refresh()


func _arena() -> Node:
	return hub.module("arena") if hub else null


func fame_rows() -> Array:
	var a := _arena()
	var pool: Array = a.get("pool") if a else []
	return Trophies.fame_rows(pool, String(HubState.profile.get("callsign", "You")), HubState.fame, NemesisRoster.pilots)


func ring_rows() -> Array:
	var a := _arena()
	if a and a.has_method("leaderboard"):
		return Trophies.ring_rows(a.call("leaderboard"))
	return [{"name": String(HubState.profile.get("callsign", "You")), "elo": ArenaRivals.START_ELO, "record": "0-0", "you": true}]


func refresh(force: bool = false) -> void:
	if boards.is_empty():
		return
	var n := Trophies.hall_rows_max()
	fame_top = Trophies.top(fame_rows(), n)
	ring_top = Trophies.top(ring_rows(), n)
	var sig := JSON.stringify([fame_top, ring_top, _records_text()])
	if sig == _sig and not force:
		return
	_sig = sig
	_fill("fame", fame_top, func(r: Dictionary) -> String: return "%d" % int(r["fame"]))
	_fill("ring", ring_top, func(r: Dictionary) -> String: return "%d  %s" % [int(r["elo"]), String(r.get("record", ""))])
	records.text = _records_text()


func _records_text() -> String:
	var lt := Progression.lifetime
	return "YOUR RECORDS   BEST RUN %d XP   EXTRACTS %d   RED YARD %d   BOSSES %d   TROPHIES %d / %d" % [
		int(lt.get("best_run", 0)), int(lt.get("extracts", GameState.extracts)), Trophies.stat("red_extracts"),
		Trophies.stat("boss_kills"), Trophies.earned_count(), Trophies.list().size()]


func _fill(board: String, top: Array, value_of: Callable) -> void:
	var b: Dictionary = boards[board]
	var rws: Array = b["rows"]
	for i in rws.size():
		var row: Dictionary = rws[i]
		var has := i < top.size()
		(row["root"] as Node3D).visible = has
		if not has:
			continue
		var r: Dictionary = top[i]
		var place := int(r["place"])
		var you := bool(r.get("you", false))
		row["place"].text = "#%d" % place
		row["name"].text = String(r["name"]).to_upper()
		row["value"].text = String(value_of.call(r))
		var tag := String(r.get("tag", ""))
		var c := HubUI.CYAN if you else (NEMESIS_TINT if tag == "YARD" or tag == "RETIRED" else Color(0.95, 0.92, 0.85))
		for k in ["place", "name", "value"]:
			(row[k] as Label3D).modulate = c
		_fit(row["place"], 0.22)
		_fit(row["name"], 0.95)
		_fit(row["value"], 0.48)
		# top three plaques are gold / silver / bronze, the rest dark steel
		var metal := 3 - place if place <= 3 else -1
		var mat: StandardMaterial3D
		if metal >= 0:
			mat = TrophyModels.metal_mat(metal)
			mat.emission_enabled = false
			mat.albedo_color = mat.albedo_color.darkened(0.35)
		else:
			mat = RobotBuilder.make_mat(Color(0.05, 0.16, 0.2) if you else Color(0.12, 0.12, 0.14), false, 2.0, "steel")
		(row["plate"] as MeshInstance3D).material_override = mat
		(row["glow"] as Node3D).visible = you


func _fit(l: Label3D, w: float) -> void:
	l.font_size = SignKit.fit_size(l.text, w * SignKit.MARGIN, ROW_H * 0.8 * SignKit.MARGIN, 40, l.pixel_size)


# =============================================================== building
func _build() -> void:
	var stone := RobotBuilder.make_mat(Color(0.3, 0.29, 0.28), false, 2.0, "concrete")
	var dark_stone := RobotBuilder.make_mat(Color(0.14, 0.14, 0.15), false, 2.0, "rock")
	var steel := Color(0.2, 0.21, 0.24)
	# stepped stone platform with a brass edge
	var base := Hub.solid_box(self, Vector3(5.1, 0.22, 1.3), Vector3(0, 0.11, 0.1), Color(0.3, 0.29, 0.28))
	for c in base.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).material_override = stone
	var step := MeshInstance3D.new()
	step.mesh = MeshKit.bevel_box(Vector3(4.4, 0.12, 0.4), 0.02)
	step.material_override = dark_stone
	step.position = Vector3(0, 0.06, 0.95)
	add_child(step)
	RobotBuilder.add_plate(self, Vector3(5.12, 0.03, 1.32), Vector3(0, 0.235, 0.1), TrophyModels.BRASS, "none")
	# the two boards, turned in a little
	_board("fame", Vector3(-1.2, 0, 0), ANGLE, "FAME")
	_board("ring", Vector3(1.2, 0, 0), -ANGLE, "RING RATING")
	# centre pillar with a gold cup on top
	var pil := Hub.solid_box(self, Vector3(0.36, 2.6, 0.36), Vector3(0, 1.52, 0.0), Color(0.14, 0.14, 0.15))
	for c in pil.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).material_override = dark_stone
	for y in [0.4, 2.7]:
		RobotBuilder.add_plate(self, Vector3(0.44, 0.08, 0.44), Vector3(0, y, 0.0), TrophyModels.BRASS, "none")
	var cup := Node3D.new()
	cup.name = "CrownCup"
	cup.position = Vector3(0, 2.74, 0.0)
	cup.scale = Vector3.ONE * 1.5
	add_child(cup)
	TrophyModels.cup(cup, 2)
	# arch over both boards: dark steel beam with gold neon and the title
	var beam_y := BOARD_Y + BOARD.y / 2 + 0.55
	var beam := RobotBuilder.add_plate(self, Vector3(4.9, 0.42, 0.12), Vector3(0, beam_y, -0.15), Color(0.07, 0.07, 0.09), "none")
	beam.material_override = RobotBuilder.make_mat(Color(0.07, 0.07, 0.09), false, 2.0, "paint")
	for y in [beam_y - 0.23, beam_y + 0.23]:
		RobotBuilder.add_glow(self, Vector3(4.9, 0.025, 0.025), Vector3(0, y, -0.08), GOLD, 2.5)
	for sx in [-2.42, 2.42]:
		RobotBuilder.add_rod(self, 0.05, beam_y + 0.2, Vector3(sx, (beam_y + 0.2) / 2, -0.15), Vector3.ZERO, steel)
	SignKit.on_board(self, Transform3D(Basis(), Vector3(-1.3, beam_y, -0.15)), Vector2(1.9, 0.36), 0.12, "HALL OF FAME",
		{"font_size": 96, "pixel": 0.004, "color": GOLD, "outline": 8, "name": "Title", "back": true})
	SignKit.on_board(self, Transform3D(Basis(), Vector3(1.35, beam_y, -0.15)), Vector2(1.7, 0.28), 0.12, "SCRAPLINE'S FINEST",
		{"font_size": 48, "pixel": 0.003, "color": Color(0.95, 0.9, 0.8), "outline": 5, "name": "Sub"})
	var l := Hub.light(self, Vector3(0, beam_y - 0.4, 1.6), Color(1.0, 0.85, 0.6), 1.6, 6)
	l.name = "HallLight"
	# your records plate under the boards, on the platform front
	RobotBuilder.add_plate(self, Vector3(4.3, 0.3, 0.24), Vector3(0, 0.37, 0.62), Color(0.14, 0.14, 0.15), "none")
	var rp := RobotBuilder.add_plate(self, Vector3(4.2, 0.2, 0.02), Vector3(0, 0.4, 0.75), Color(0.07, 0.07, 0.08), "none")
	rp.material_override = RobotBuilder.make_mat(Color(0.07, 0.07, 0.08), false, 2.0, "steel")
	RobotBuilder.add_plate(self, Vector3(4.24, 0.012, 0.025), Vector3(0, 0.505, 0.75), TrophyModels.BRASS, "none")
	records = SignKit.on_board(self, Transform3D(Basis(), Vector3(0, 0.4, 0.75)), Vector2(4.1, 0.18), 0.02, "YOUR RECORDS",
		{"font_size": 44, "pixel": 0.0016, "color": GOLD, "outline": 3, "name": "Records"})


func _board(id: String, pos: Vector3, yaw: float, title: String) -> void:
	var root := Node3D.new()
	root.name = "Board_" + id
	root.position = pos
	root.rotation.y = yaw
	add_child(root)
	var steel := Color(0.2, 0.21, 0.24)
	# frame: two posts, a slab of dark granite and a steel border
	var slab := Hub.solid_box(root, Vector3(BOARD.x, BOARD.y, 0.14), Vector3(0, BOARD_Y, 0), Color(0.08, 0.08, 0.09))
	for c in slab.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).material_override = RobotBuilder.make_mat(Color(0.08, 0.08, 0.09), false, 2.0, "rock")
	for sx in [-1.0, 1.0]:
		RobotBuilder.add_plate(root, Vector3(0.06, BOARD.y + 0.1, 0.18), Vector3(sx * (BOARD.x / 2 + 0.03), BOARD_Y, 0), steel, "none")
	RobotBuilder.add_plate(root, Vector3(BOARD.x + 0.12, 0.06, 0.18), Vector3(0, BOARD_Y + BOARD.y / 2 + 0.03, 0), steel, "none")
	RobotBuilder.add_plate(root, Vector3(BOARD.x + 0.12, 0.06, 0.18), Vector3(0, BOARD_Y - BOARD.y / 2 - 0.03, 0), steel, "none")
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			RobotBuilder.add_sphere(root, 0.025, Vector3(sx * (BOARD.x / 2 + 0.03), BOARD_Y + sy * (BOARD.y / 2 + 0.03), 0.09), TrophyModels.BRASS)
	# header strip
	var top := BOARD_Y + BOARD.y / 2
	var hp := RobotBuilder.add_plate(root, Vector3(BOARD.x - 0.2, 0.22, 0.02), Vector3(0, top - 0.18, 0.08), Color(0.5, 0.38, 0.18), "none")
	hp.material_override = RobotBuilder.make_mat(Color(0.55, 0.42, 0.2), false, 2.0, "steel")
	SignKit.on_board(root, Transform3D(Basis(), Vector3(0, top - 0.18, 0.08)), Vector2(BOARD.x - 0.2, 0.22), 0.02, title,
		{"font_size": 64, "pixel": 0.0025, "color": Color(0.12, 0.08, 0.03), "outline": 0, "name": "Header"})
	var rows: Array = []
	for i in Trophies.hall_rows_max():
		var y := top - 0.42 - i * (ROW_H + 0.025)
		var rr := Node3D.new()
		rr.name = "Row%d" % i
		rr.position = Vector3(0, y, 0.075)
		root.add_child(rr)
		var plate := RobotBuilder.add_plate(rr, Vector3(BOARD.x - 0.18, ROW_H, 0.015), Vector3(0, 0, 0.0), Color(0.12, 0.12, 0.14), "none")
		var glow := RobotBuilder.add_glow(rr, Vector3(BOARD.x - 0.08, ROW_H + 0.05, 0.005), Vector3(0, 0, -0.006), HubUI.CYAN, 2.2)
		glow.visible = false
		var opts := {"font_size": 40, "pixel": 0.0018, "color": Color.WHITE, "outline": 4}
		var pl := SignKit.on_board(rr, Transform3D(Basis(), Vector3(-0.72, 0, 0)), Vector2(0.22, ROW_H * 0.8), 0.015, "#1", opts.merged({"name": "Place"}))
		var nm := SignKit.on_board(rr, Transform3D(Basis(), Vector3(-0.08, 0, 0)), Vector2(0.95, ROW_H * 0.8), 0.015, "-", opts.merged({"name": "Name"}))
		var va := SignKit.on_board(rr, Transform3D(Basis(), Vector3(0.6, 0, 0)), Vector2(0.48, ROW_H * 0.8), 0.015, "0", opts.merged({"name": "Value"}))
		rows.append({"root": rr, "plate": plate, "place": pl, "name": nm, "value": va, "glow": glow})
	boards[id] = {"root": root, "rows": rows}
