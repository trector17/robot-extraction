extends Node3D
## Hub module (C102, overworld B7): the PIPE NETWORK. Glass capsule stops at
## each district so a pilot can fast-travel round the hub instead of running
## 60-140 m down the streets (C-HUB2 district map, Hub.ZONES):
##   PLAZA (the commons, east side), MARKET (Vendor Row / arcade forecourt,
##   end of Market Street), THE RING (Ring forecourt, end of Ring Road),
##   LUCKY BOLT (casino forecourt, end of the Neon Strip) and PILOT BAY (in
##   the lane outside the roller door), plus HOME for pilots who own a lot
##   (you come down in the Base's own pipe capsule).
## Everything is in the world:
##   - each stop is a capsule like the home pipe's (glass tube, chrome hoops,
##     diamond-plate pad, sliding hatch, a riser up to the pipe run), with
##     the stop's name on a lit board over the opening;
##   - beside it stands a DESTINATION BOARD: a route map of the network
##     (stops in their real places, the pipe runs, YOU ARE HERE pulsing) and
##     one plate per destination. E at the stop pans the camera onto the
##     board; click a plate to ride.
##   - the pipe runs connect the stops above every sign (NET_Y) and join
##     the home pipe's roof run (HomePipe.ROOF_Y) over the Pilot Bay lane.
## Rules (unlock, fare, ride time) live in data/hub/pipe_network.json.

const DATA_PATH := "res://data/hub/pipe_network.json"
const R := 0.95                 # capsule radius (same as the home pipe)
const H := 3.0                  # glass height
const NET_Y := 14.0             # plaza pipe runs: above the Ring sign (11.3) and every plaza sign
const BOARD_OFFSET := 2.4       # board centre from the capsule centre, sideways
const BOARD_W := 1.9
const BOARD_H := 1.45
const BOARD_CY := 1.6           # board centre height
const MAP_SIZE := 0.8           # route map square on the board
const MAP_CENTER := Vector2(0.0, -25.5)  # world x, z at the middle of the route map
const MAP_SCALE := 0.0052       # board metres per world metre (the stops span ~135 x 106 m)
const HOME_ID := "home"
const BOARD_PAN := 0.8          # focus_view's default pan onto the destination board
## Where each stop's name sits on the route map, from its dot (clear of the runs).
const MAP_LABEL := {"ring": Vector2(0.11, 0.03), "vendors": Vector2(-0.04, 0.045), "plaza": Vector2(0.08, 0.035), "casino": Vector2(0.04, 0.045), "bay": Vector2(0.05, -0.04)}

## One entry per stop. face: the way the capsule opening and the board look.
## board_side: +1 puts the board to the viewer's right of the capsule, -1 left.
## pipe_y: height the riser climbs to (the Pilot Bay stop joins the home roof run).
const STOPS: Array[Dictionary] = [
	{"id": "plaza", "name": "PLAZA", "what": "commons, events, home pipe", "pos": Vector3(12, 0, -12.5), "face": Vector3(-1, 0, 0), "board_side": 1, "color": Color(0.35, 0.9, 1.0), "pipe_y": NET_Y},
	{"id": "vendors", "name": "VENDOR ROW", "what": "shops, arcade, job board", "pos": Vector3(66, 0, -12.5), "face": Vector3(-1, 0, 0), "board_side": 1, "color": Color(1.0, 0.66, 0.16), "pipe_y": NET_Y},
	{"id": "ring", "name": "THE RING", "what": "ranked fights, betting", "pos": Vector3(-5.5, 0, -78.5), "face": Vector3(0.4, 0, 0.9), "board_side": -1, "color": Color(1.0, 0.3, 0.24), "pipe_y": NET_Y},
	{"id": "casino", "name": "LUCKY BOLT", "what": "chips, cards, roulette", "pos": Vector3(-66.5, 0, -8.0), "face": Vector3(1, 0, 0), "board_side": -1, "color": Color(1.0, 0.32, 0.78), "pipe_y": NET_Y},
	{"id": "bay", "name": "PILOT BAY", "what": "link pods, crate counter", "pos": Vector3(18.6, 0, 27.5), "face": Vector3(-1, 0, 0), "board_side": 1, "color": Color(0.5, 1.0, 0.6), "pipe_y": HomePipe.ROOF_Y},
]
## The pipe runs (world x, z polylines at the given height). They follow
## the streets, high over their middles: the main line runs from the drop
## by the Base facade up the Plaza and out along Market Street; the west
## line along the Neon Strip; the Ring line up Ring Road. The bay branch and
## the drop join the home pipe's roof run (x 9..30.5 at z 12, y HomePipe.ROOF_Y).
const MAIN_RUN: Array[Vector2] = [Vector2(12, 12), Vector2(12, -12.5), Vector2(66, -12.5)]
const WEST_RUN: Array[Vector2] = [Vector2(12, -12.5), Vector2(-66.5, -12.5), Vector2(-66.5, -8.0)]
const RING_RUN: Array[Vector2] = [Vector2(-5.5, -12.5), Vector2(-5.5, -78.5)]
const BAY_RUN: Array[Vector2] = [Vector2(18.6, 27.5), Vector2(18.6, 12)]

var hub: Hub
var debug_fast: bool = false    # tests: rides finish instantly
var riding: bool = false
var rides: int = 0
var stops: Dictionary = {}      # id -> {node, def, hatch, glow, board, plates {dest -> HubClickable}, status, here}
var interactables: Dictionary = {}   # id -> HubInteractable
var runs: Node3D
var _fade: ColorRect
var _ride_tw: Tween
var _t: float = 0.0
static var _cfg: Dictionary = {}


static func cfg() -> Dictionary:
	if _cfg.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_cfg = d if typeof(d) == TYPE_DICTIONARY else {}
		if _cfg.is_empty():
			push_error("PipeNetwork: cannot read %s" % DATA_PATH)
			_cfg = {"unlock_rank": 1, "home_lot_unlocks": true, "fare": 0, "home_owner_free": true, "ride_time": 1.6}
	return _cfg


## "" when the pilot may ride the network, otherwise why not.
static func unlock_reason() -> String:
	var c := cfg()
	if bool(c.get("home_lot_unlocks", true)) and HomeBase.is_unlocked():
		return ""
	var need := int(c.get("unlock_rank", 1))
	if FameRank.rank() >= need:
		return ""
	var info := FameRank.info(need)
	return "Pipe network opens at %s rank (%d Fame) or with a home lot" % [String(info.get("name", "?")), int(info.get("fame", 0))]


## Credits one ride costs this pilot.
static func fare() -> int:
	var c := cfg()
	if bool(c.get("home_owner_free", true)) and HomeBase.is_unlocked():
		return 0
	return int(c.get("fare", 0))


## Seconds a whole animated trip takes, from pressing E at a stop to walking
## off at the far end: the pan onto the board, the launch, the fades and
## the hand back (see ride()). The district streets are laid out so that
## running between any two stops takes longer than this (tests/hub/test_districts.gd).
static func trip_seconds() -> float:
	var ride_t := float(cfg().get("ride_time", 1.6))
	return BOARD_PAN + 0.5 + 0.35 + ride_t * 0.3 + ride_t * 0.22 + 0.3 + 0.4


static func stop_def(id: String) -> Dictionary:
	for s in STOPS:
		if String(s["id"]) == id:
			return s
	return {}


func setup(p_hub: Hub) -> void:
	hub = p_hub
	name = "PipeNetwork"
	for s in STOPS:
		_build_stop(s)
	runs = Node3D.new()
	runs.name = "PipeRuns"
	add_child(runs)
	_build_runs()
	refresh()
	HomeBase.events.changed.connect(refresh)
	HubState.wallet_changed.connect(refresh)
	_register_obstacles.call_deferred()


func _exit_tree() -> void:
	if HomeBase.events.changed.is_connected(refresh):
		HomeBase.events.changed.disconnect(refresh)
	if HubState.wallet_changed.is_connected(refresh):
		HubState.wallet_changed.disconnect(refresh)


## The plaza crowd is built by a later module (and the street crowds by
## districts.gd); walkers steer round the stops.
func _register_obstacles() -> void:
	var crowds: Array = []
	var pl := hub.module("plaza_life") if hub else null
	if pl and pl.get("crowd") != null:
		crowds.append(pl.get("crowd"))
	var dist := hub.module("districts") if hub else null
	if dist and dist.get("crowds") != null:
		crowds.append_array(dist.get("crowds"))
	for crowd in crowds:
		for id in stops:
			var st: Dictionary = stops[id]
			crowd.add_obstacle((st["node"] as Node3D).global_position, R + 0.6)
			crowd.add_obstacle((st["board"] as Node3D).global_position, 1.1)


# ------------------------------------------------------------------ stops
func _yaw(face: Vector3) -> float:
	return atan2(face.x, face.z)


func _build_stop(s: Dictionary) -> void:
	var id := String(s["id"])
	var col: Color = s["color"]
	var face: Vector3 = (s["face"] as Vector3).normalized()
	var node := Node3D.new()
	node.name = "Stop_" + id
	node.position = s["pos"]
	node.rotation.y = _yaw(face)
	add_child(node)
	if id == "plaza":
		# The transparent east tube has no movement collider. Catch the
		# camera outside the metal rings while leaving the ride path open.
		var shell := CylinderShape3D.new()
		shell.radius = R + 0.13
		shell.height = H + 0.52
		HubPilot.guard_camera(node, shell, Vector3.UP * (shell.height / 2))
	var glow := BayKit.glow_own(col, 1.6)
	var steel := BayKit.steel(Color(0.5, 0.53, 0.57), 0.3)
	var dark := BayKit.painted(Color(0.11, 0.12, 0.14), 0.5)
	# Pad: diamond plate on a dark plinth, hazard band, glowing ring.
	BayKit.mi(node, BayKit.cyl(R + 0.4, R + 0.5, 0.12, 32), Vector3(0, 0.06, 0), dark)
	BayKit.mi(node, BayKit.cyl(R + 0.36, R + 0.36, 0.02, 32), Vector3(0, 0.13, 0), BayKit.hazard())
	BayKit.mi(node, BayKit.cyl(R + 0.12, R + 0.12, 0.03, 32), Vector3(0, 0.14, 0), BayKit.diamond_plate())
	BayKit.mi(node, BayKit.torus(R - 0.05, R + 0.05), Vector3(0, 0.16, 0), glow)
	# Glass tube, chrome hoops, rubber gasket, steel struts.
	var tube := CylinderMesh.new()
	tube.top_radius = R
	tube.bottom_radius = R
	tube.height = H
	tube.radial_segments = 40
	tube.cap_top = false
	tube.cap_bottom = false
	BayKit.mi(node, tube, Vector3(0, 0.16 + H / 2, 0), BayKit.glass(Color(0.6, 0.85, 1.0, 0.16)))
	BayKit.mi(node, BayKit.torus(R - 0.03, R + 0.06), Vector3(0, 0.18, 0), BayKit.rubber())
	for y in [1.1, 2.0, H + 0.12]:
		BayKit.mi(node, BayKit.torus(R - 0.02, R + 0.07), Vector3(0, y, 0), BayKit.chrome())
	BayKit.mi(node, BayKit.torus(R + 0.02, R + 0.08), Vector3(0, 1.55, 0), glow)
	for a in [PI * 0.25, PI * 0.75, PI * 1.25, PI * 1.75]:
		BayKit.mi(node, BayKit.cyl(0.05, 0.05, H, 10), Vector3(cos(a) * (R + 0.06), 0.16 + H / 2, sin(a) * (R + 0.06)), steel)
	# Cap, riser to the pipe run, clamp collars on the riser.
	BayKit.mi(node, BayKit.cyl(R * 0.55, R + 0.12, 0.35, 32), Vector3(0, H + 0.34, 0), steel)
	var top := float(s["pipe_y"])
	var rise := top - (H + 0.5)
	BayKit.mi(node, BayKit.cyl(0.45, 0.45, rise, 20), Vector3(0, H + 0.5 + rise / 2, 0), BayKit.brushed())
	var y := H + 2.0
	while y < top - 0.8:
		BayKit.mi(node, BayKit.torus(0.44, 0.58), Vector3(0, y, 0), dark)
		y += 2.6
	BayKit.mi(node, BayKit.sphere(0.58), Vector3(0, top, 0), steel)
	# Sliding hatch (front = local +Z), tucked round the back while open.
	var hatch := Node3D.new()
	hatch.name = "Hatch"
	node.add_child(hatch)
	var panel := CylinderMesh.new()
	panel.top_radius = R + 0.04
	panel.bottom_radius = R + 0.04
	panel.height = H - 0.1
	panel.radial_segments = 40
	panel.cap_top = false
	panel.cap_bottom = false
	BayKit.mi(hatch, panel, Vector3(0, 0.2 + H / 2, 0), BayKit.glass(Color(0.4, 0.75, 0.95, 0.28)))
	hatch.rotation.y = PI * 0.9
	# Name board over the opening.
	var sp := Vector3(0, H + 0.82, R + 0.16)
	BayKit.bb(node, Vector3(1.7, 0.42, 0.08), sp, dark, Vector3.ZERO, 0.02)
	BayKit.bx(node, Vector3(1.72, 0.03, 0.09), sp + Vector3(0, 0.22, 0), glow)
	BayKit.bx(node, Vector3(1.72, 0.03, 0.09), sp + Vector3(0, -0.22, 0), glow)
	BayKit.bx(node, Vector3(0.08, 0.3, 0.2), sp + Vector3(0, -0.2, -0.12), steel)    # bracket onto the cap
	var nm := SignKit.on_board(node, Transform3D(Basis(), sp), Vector2(1.6, 0.36), 0.08, String(s["name"]),
		{"font_size": 64, "pixel": 0.004, "color": col.lerp(Color.WHITE, 0.25), "outline": 8, "name": "StopName"})
	nm.set_meta("stop_id", id)
	Hub.light(node, Vector3(0, 0.6, 0), col, 0.8, 3.0)
	# Destination board beside the capsule, and the E spot in front of it.
	var side := float(s["board_side"])
	var board := _build_board(node, s, Vector3(BOARD_OFFSET * side, 0, 0.25))
	var it := HubInteractable.make("Pipe stop: choose a destination", func() -> void: open_board(id), 1.9)
	it.position = Vector3(BOARD_OFFSET * side * 0.6, 1.0, 1.2)
	node.add_child(it)
	interactables[id] = it
	stops[id]["node"] = node
	stops[id]["def"] = s
	stops[id]["hatch"] = hatch
	stops[id]["glow"] = glow
	stops[id]["board"] = board


func _build_board(node: Node3D, s: Dictionary, pos: Vector3) -> Node3D:
	var id := String(s["id"])
	var col: Color = s["color"]
	var b := Node3D.new()
	b.name = "DestinationBoard"
	b.position = pos
	node.add_child(b)
	stops[id] = {"plates": {}}
	var frame := BayKit.steel(Color(0.36, 0.38, 0.42), 0.34)
	# Two posts on foot plates, a solid back panel, steel frame, hood light.
	for x in [-BOARD_W / 2 + 0.12, BOARD_W / 2 - 0.12]:
		BayKit.bb(b, Vector3(0.1, BOARD_CY - BOARD_H / 2, 0.1), Vector3(x, (BOARD_CY - BOARD_H / 2) / 2, -0.04), frame, Vector3.ZERO, 0.015)
		BayKit.bx(b, Vector3(0.3, 0.03, 0.3), Vector3(x, 0.015, -0.04), BayKit.diamond_plate())
	BayKit.solid(b, Vector3(BOARD_W, BOARD_H, 0.1), Vector3(0, BOARD_CY, -0.05), BayKit.painted(Color(0.06, 0.08, 0.11), 0.7), 0.02)
	for yy in [BOARD_CY - BOARD_H / 2 - 0.04, BOARD_CY + BOARD_H / 2 + 0.04]:
		BayKit.bb(b, Vector3(BOARD_W + 0.12, 0.08, 0.14), Vector3(0, yy, 0.0), frame, Vector3.ZERO, 0.015)
	for xx in [-BOARD_W / 2 - 0.02, BOARD_W / 2 + 0.02]:
		BayKit.bb(b, Vector3(0.08, BOARD_H + 0.16, 0.14), Vector3(xx, BOARD_CY, 0.0), frame, Vector3.ZERO, 0.015)
	var corners: Array = []
	for xx in [-BOARD_W / 2 - 0.02, BOARD_W / 2 + 0.02]:
		for yy in [BOARD_CY - BOARD_H / 2 - 0.04, BOARD_CY + BOARD_H / 2 + 0.04]:
			corners.append(Vector3(xx, yy, 0.075))
	BayKit.rivets(b, corners, 0.025, BayKit.chrome(), Vector3.BACK)
	BayKit.bb(b, Vector3(BOARD_W + 0.3, 0.06, 0.4), Vector3(0, BOARD_CY + BOARD_H / 2 + 0.16, 0.16), BayKit.painted(Color(0.2, 0.23, 0.28)), Vector3(-0.12, 0, 0), 0.02)
	BayKit.bx(b, Vector3(BOARD_W - 0.2, 0.025, 0.03), Vector3(0, BOARD_CY + BOARD_H / 2 + 0.11, 0.3), BayKit.glow(Color(1.0, 0.92, 0.75), 2.2))
	Hub.light(b, Vector3(0, BOARD_CY + 0.3, 0.9), Color(1.0, 0.94, 0.85), 0.9, 3.5)
	var top := BOARD_CY + BOARD_H / 2
	_board_text(b, "PIPE NETWORK", Vector3(0, top - 0.12, 0), Vector2(BOARD_W - 0.2, 0.16), Color(1, 1, 1), 64, "NetTitle")
	BayKit.bx(b, Vector3(BOARD_W - 0.2, 0.015, 0.01), Vector3(0, top - 0.215, 0.005), BayKit.glow(HubUI.CYAN, 1.8))
	_board_text(b, "YOU ARE AT: " + String(s["name"]), Vector3(0, top - 0.29, 0), Vector2(BOARD_W - 0.2, 0.1), col.lerp(Color.WHITE, 0.2), 40, "NetHere")
	# Route map (left): dark inset, runs, stop dots, names.
	var mc := Vector3(-BOARD_W / 2 + 0.1 + MAP_SIZE / 2, BOARD_CY - 0.12, 0)
	BayKit.bx(b, Vector3(MAP_SIZE, MAP_SIZE, 0.01), mc + Vector3(0, 0, 0.005), BayKit.painted(Color(0.02, 0.04, 0.06), 0.9))
	var line_m := BayKit.glow(HubUI.CYAN.darkened(0.25), 1.2)
	# The home pipe's roof run (bay branch -> drop -> Base capsule) completes the map.
	var home_pts: Array[Vector2] = [BAY_RUN[BAY_RUN.size() - 1], Vector2(0, 12), Vector2(0, HomePipe.HOME_POS.z)]
	for poly: Array[Vector2] in [MAIN_RUN, WEST_RUN, RING_RUN, BAY_RUN, home_pts]:
		for i in poly.size() - 1:
			var a := mc + _map(poly[i])
			var c := mc + _map(poly[i + 1])
			var d := c - a
			BayKit.bx(b, Vector3(absf(d.x) + 0.012, absf(d.y) + 0.012, 0.004), (a + c) / 2 + Vector3(0, 0, 0.012), line_m)
	for t in STOPS:
		var p := mc + _map(Vector2((t["pos"] as Vector3).x, (t["pos"] as Vector3).z))
		var here := String(t["id"]) == id
		var dot := BayKit.mi(b, BayKit.cyl(0.026 if here else 0.018, 0.026 if here else 0.018, 0.01, 14), p + Vector3(0, 0, 0.018),
			BayKit.glow_own(t["color"], 2.4) if here else BayKit.glow(t["color"], 1.6), Vector3(PI / 2, 0, 0))
		if here:
			stops[id]["here"] = dot
		_board_text(b, String(t["name"]), p + _v3(MAP_LABEL.get(String(t["id"]), Vector2(0, 0.045))), Vector2(0.2, 0.04), (t["color"] as Color).lerp(Color.WHITE, 0.3), 24, "Map" + String(t["id"]))
	var hp := mc + _map(Vector2(HomePipe.HOME_POS.x, HomePipe.HOME_POS.z))
	BayKit.mi(b, BayKit.cyl(0.016, 0.016, 0.01, 12), hp + Vector3(0, 0, 0.018), BayKit.glow(Color(0.75, 0.85, 1.0), 1.4), Vector3(PI / 2, 0, 0))
	_board_text(b, "HOME", hp + Vector3(0, -0.045, 0), Vector2(0.12, 0.04), Color(0.75, 0.85, 1.0), 24, "MapHome")
	# Destination plates (right): one per other stop, then HOME.
	var px := BOARD_W / 2 - 0.1 - 0.42
	var py := top - 0.44
	for t in STOPS:
		if String(t["id"]) == id:
			continue
		_plate(b, id, String(t["id"]), String(t["name"]), String(t["what"]), t["color"], Vector3(px, py, 0))
		py -= 0.19
	_plate(b, id, HOME_ID, "HOME", "your Base (lot owners)", Color(0.75, 0.85, 1.0), Vector3(px, py, 0))
	py -= 0.19
	stops[id]["status"] = _board_text(b, "", Vector3(px, py + 0.04, 0), Vector2(0.84, 0.1), HubUI.ACCENT, 28, "NetStatus")
	return b


func _v3(v: Vector2) -> Vector3:
	return Vector3(v.x, v.y, 0)


## World (x, z) to a point on the route map (north up).
func _map(w: Vector2) -> Vector3:
	return Vector3((w.x - MAP_CENTER.x) * MAP_SCALE, -(w.y - MAP_CENTER.y) * MAP_SCALE, 0)


func _plate(b: Node3D, from_id: String, to_id: String, title: String, what: String, col: Color, pos: Vector3) -> void:
	var mat := BayKit.painted(col.darkened(0.72), 0.4)
	var plate := BayKit.bb(b, Vector3(0.84, 0.16, 0.04), pos + Vector3(0, 0, 0.02), mat, Vector3.ZERO, 0.012)
	BayKit.bx(b, Vector3(0.04, 0.16, 0.045), pos + Vector3(-0.4, 0, 0.022), BayKit.glow(col, 1.8))
	_board_text(b, title, pos + Vector3(0.02, 0.03, 0.04), Vector2(0.76, 0.07), col.lerp(Color.WHITE, 0.3), 36, "Plate" + to_id)
	_board_text(b, what, pos + Vector3(0.02, -0.04, 0.04), Vector2(0.76, 0.05), Color(0.8, 0.85, 0.9), 22, "PlateWhat" + to_id)
	var c := HubClickable.make(b, Vector3(0.84, 0.16, 0.08), pos + Vector3(0, 0, 0.04), "Ride to " + title,
		func(_btn: int, _p: Vector3) -> void: ride(from_id, to_id))
	c.highlight = plate
	c.payload = to_id
	(stops[from_id]["plates"] as Dictionary)[to_id] = c


func _board_text(b: Node3D, t: String, pos: Vector3, size: Vector2, col: Color, fsize: int, nm: String) -> Label3D:
	return SignKit.on_board(b, Transform3D(Basis(), pos), size, 0.0, t,
		{"font_size": fsize, "pixel": 0.0025, "color": col, "outline": 4, "name": nm})


# ------------------------------------------------------------------- runs
func _build_runs() -> void:
	var g := BayKit.glow(HubUI.CYAN, 1.2)
	_poly(MAIN_RUN, NET_Y, g)
	_poly(WEST_RUN, NET_Y, g)
	_poly(RING_RUN, NET_Y, g)
	_poly(BAY_RUN, HomePipe.ROOF_Y, g)
	# Drop from the main line onto the home pipe's roof run, by the Base facade.
	var top := Vector3(MAIN_RUN[0].x, NET_Y, MAIN_RUN[0].y)
	var bot := Vector3(MAIN_RUN[0].x, HomePipe.ROOF_Y, MAIN_RUN[0].y)
	BayKit.mi(runs, BayKit.cyl(0.45, 0.45, NET_Y - HomePipe.ROOF_Y, 20), (top + bot) / 2, BayKit.brushed())
	BayKit.mi(runs, BayKit.sphere(0.58), bot, BayKit.steel(Color(0.5, 0.53, 0.57), 0.3))
	BayKit.mi(runs, BayKit.torus(0.44, 0.58), (top + bot) / 2, BayKit.painted(Color(0.11, 0.12, 0.14), 0.5))
	BayKit.mi(runs, BayKit.sphere(0.58), Vector3(BAY_RUN[BAY_RUN.size() - 1].x, HomePipe.ROOF_Y, BAY_RUN[BAY_RUN.size() - 1].y), BayKit.steel(Color(0.5, 0.53, 0.57), 0.3))


func _poly(pts: Array[Vector2], y: float, glow: Material) -> void:
	var dark := BayKit.painted(Color(0.11, 0.12, 0.14), 0.5)
	for i in pts.size() - 1:
		var a := Vector3(pts[i].x, y, pts[i].y)
		var b := Vector3(pts[i + 1].x, y, pts[i + 1].y)
		var d := b - a
		var len := d.length()
		var along_x := absf(d.x) > absf(d.z)
		var m := BayKit.mi(runs, BayKit.cyl(0.45, 0.45, len, 20), (a + b) / 2, BayKit.brushed(), Vector3(0, 0, PI / 2) if along_x else Vector3(PI / 2, 0, 0))
		m.name = "Run%d" % runs.get_child_count()
		BayKit.bx(runs, Vector3(absf(d.x) + 0.06, 0.04, absf(d.z) + 0.06), (a + b) / 2 + Vector3(0, -0.47, 0), glow)
		var n := int(len / 5.0)
		for k in range(1, n + 1):
			var p := a.lerp(b, float(k) / (n + 1))
			BayKit.mi(runs, BayKit.torus(0.44, 0.58), p, dark, Vector3(0, 0, PI / 2) if along_x else Vector3(PI / 2, 0, 0))
		BayKit.mi(runs, BayKit.sphere(0.56), b, BayKit.steel(Color(0.5, 0.53, 0.57), 0.3))
	BayKit.mi(runs, BayKit.sphere(0.56), Vector3(pts[0].x, y, pts[0].y), BayKit.steel(Color(0.5, 0.53, 0.57), 0.3))


# ------------------------------------------------------------------ board
## Updates every board's plates and status line (lock, fare, home lot).
func refresh() -> void:
	var why := unlock_reason()
	var cost := fare()
	for id in stops:
		var st: Dictionary = stops[id]
		for to_id in st["plates"]:
			var c := st["plates"][to_id] as HubClickable
			var r := _ride_block(String(id), String(to_id), why, cost)
			c.enabled = r == ""
			c.tooltip = ("Ride to %s" % _dest_name(String(to_id)) + ("  (%d Cr)" % cost if cost > 0 else "")) if r == "" else r
		var status := st["status"] as Label3D
		if why != "":
			status.text = "LOCKED - " + why
			status.modulate = HubUI.BAD
		else:
			status.text = "OPEN  -  " + ("FREE RIDES" if cost == 0 else "%d Cr A RIDE" % cost)
			status.modulate = HubUI.GOOD
		status.font_size = SignKit.fit_size(status.text, 0.84 * SignKit.MARGIN, 0.1 * SignKit.MARGIN, 28, 0.0025)


func _ride_block(from_id: String, to_id: String, why: String = "?", cost: int = -1) -> String:
	if why == "?":
		why = unlock_reason()
	if cost < 0:
		cost = fare()
	if why != "":
		return why
	if from_id == to_id:
		return "You are here"
	if to_id == HOME_ID:
		if not HomeBase.is_unlocked():
			return "HOME: buy a home lot at the kiosk by the Plaza capsule"
		if _home_pipe() == null:
			return "Home pipe is offline"
	elif not stops.has(to_id):
		return "No such stop"
	if cost > 0 and not HubState.can_afford("credits", cost):
		return "Fare: %d Credits" % cost
	return ""


func _dest_name(id: String) -> String:
	return "HOME" if id == HOME_ID else String(stop_def(id).get("name", id))


func board_view(id: String) -> Transform3D:
	var b := stops[id]["board"] as Node3D
	var c := b.to_global(Vector3(0, BOARD_CY, 0))
	var f := b.global_transform.basis.z.normalized()
	return Hub.view(c + f * 1.75 + Vector3(0, 0.05, 0), c)


func open_board(id: String) -> void:
	if hub == null or riding:
		return
	refresh()
	var why := unlock_reason()
	hub.focus_view(self, board_view(id), ("Click a destination plate   Esc: leave" if why == "" else why + "   Esc: leave"))


## The stop the pilot is standing at (nearest within 6 m), or "".
func stop_near(p: Vector3) -> String:
	var best := ""
	var bd := 6.0
	for id in stops:
		var d := (stops[id]["node"] as Node3D).global_position.distance_to(Vector3(p.x, 0, p.z))
		if d < bd:
			bd = d
			best = String(id)
	return best


# ------------------------------------------------------------------- ride
func _home_pipe() -> HomePipe:
	var room := hub.get_node_or_null("BaseRoom") if hub else null
	return room.get("pipe") as HomePipe if room else null


## Capsule centre (global), the way out, and the name for a destination.
func _dest(id: String) -> Dictionary:
	if id == HOME_ID:
		var hp := _home_pipe()
		return {"pos": hp.to_global(HomePipe.HOME_POS), "face": Vector3(0, 0, 1), "name": "YOUR BASE", "color": HubUI.CYAN}
	var s := stop_def(id)
	return {"pos": (stops[id]["node"] as Node3D).global_position, "face": (s["face"] as Vector3).normalized(), "name": String(s["name"]), "color": s["color"]}


## Rides from stop from_id to to_id (a stop id or HOME_ID). Returns "" or why not.
func ride(from_id: String, to_id: String) -> String:
	if riding or hub == null:
		return "busy"
	var why := _ride_block(from_id, to_id)
	if why != "":
		hub.announce(why, 2.5, HubUI.BAD)
		return why
	var cost := fare()
	if cost > 0 and not HubState.change("credits", -cost, "pipe_fare"):
		return "Fare: %d Credits" % cost
	riding = true
	rides += 1
	HubState.bump_stat("pipe_rides")
	var src := _dest(from_id)
	var dst := _dest(to_id)
	var sf: Vector3 = src["face"]
	var df: Vector3 = dst["face"]
	var spos: Vector3 = src["pos"]
	var dpos: Vector3 = dst["pos"]
	var arrive := dpos + df * 1.6
	if debug_fast:
		_set_hatch(from_id, false)
		_land(arrive, df)
		riding = false
		if hub.focus_owner == self:
			hub.end_focus(0.0)
		hub.announce(String(dst["name"]), 1.8, dst["color"])
		return ""
	var ride_t := float(cfg().get("ride_time", 1.6))
	# Leaving focus mid-ride (Esc) stops the ride tween, so its move_focus
	# calls can't kill end_focus's return pan, and drops you at the
	# destination (the fare is paid).
	var abort := func() -> void:
		if not riding:
			return
		if _ride_tw and _ride_tw.is_valid():
			_ride_tw.kill()
		_set_fade(0.0)
		_glow_boost(from_id, 1.6)
		_set_hatch(from_id, false, true)
		_set_hatch(to_id, false, true)
		_land(arrive, df)
		riding = false
	hub.focus_view(self, Hub.view(spos + sf * 2.6 + Vector3(0, 1.7, 0), spos + Vector3(0, 1.4, 0)), "", abort, 0.45)
	hub.pilot.global_position = spos + Vector3(0, 0.1, 0)
	hub.pilot.velocity = Vector3.ZERO
	_set_hatch(from_id, true)
	var tw := create_tween()
	_ride_tw = tw
	tw.tween_interval(0.5)
	tw.tween_callback(func() -> void:
		hub.move_focus(Hub.view(spos + Vector3(0, 1.6, 0) + sf * 0.01, spos + Vector3(0, 6.0, 0) + sf * 0.4), 0.35))
	tw.tween_interval(0.35)
	tw.tween_callback(func() -> void:
		_glow_boost(from_id, 5.0)
		hub.move_focus(Hub.view(spos + Vector3(0, 6.4, 0) + sf * 0.01, spos + Vector3(0, 12, 0) + sf * 0.4), ride_t * 0.35, 75.0))
	tw.tween_method(_set_fade, 0.0, 1.0, ride_t * 0.3)
	tw.tween_callback(func() -> void:
		_glow_boost(from_id, 1.6)
		_set_hatch(from_id, false)
		_set_hatch(to_id, true, true)
		hub.pilot.global_position = dpos + Vector3(0, 0.1, 0)
		hub.pilot.velocity = Vector3.ZERO
		hub.move_focus(Hub.view(dpos + Vector3(0, 6.4, 0) + df * 0.01, dpos + df * 0.4), 0.0, 75.0)
		hub.move_focus(Hub.view(dpos + Vector3(0, 1.6, 0) + df * 0.01, dpos + Vector3(0, 1.5, 0) + df * 3.0), ride_t * 0.35, 62.0))
	tw.tween_method(_set_fade, 1.0, 0.0, ride_t * 0.22)
	tw.tween_callback(func() -> void: _set_hatch(to_id, false))
	tw.tween_interval(0.3)
	tw.tween_callback(func() -> void:
		_land(arrive, df)
		riding = false
		if hub.focus_owner == self:
			hub.end_focus(0.4)
		hub.announce(String(dst["name"]), 1.8, dst["color"]))
	return ""


## Puts the pilot just outside a capsule, looking out of it.
func _land(p: Vector3, face: Vector3) -> void:
	hub.pilot.global_position = p
	hub.pilot.velocity = Vector3.ZERO
	var yaw := atan2(-face.x, -face.z)
	hub.pilot.yaw = yaw
	if hub.pilot.model_root:
		hub.pilot.model_root.rotation.y = yaw


func _set_hatch(id: String, closed: bool, instant: bool = false) -> void:
	if not stops.has(id):
		return
	var h := stops[id]["hatch"] as Node3D
	var target := 0.0 if closed else PI * 0.9
	if debug_fast or instant:
		h.rotation.y = target
		return
	h.create_tween().tween_property(h, "rotation:y", target, 0.35).set_trans(Tween.TRANS_SINE)


func hatch_closed(id: String) -> bool:
	return stops.has(id) and absf((stops[id]["hatch"] as Node3D).rotation.y) < 0.05


func _glow_boost(id: String, e: float) -> void:
	if stops.has(id):
		(stops[id]["glow"] as StandardMaterial3D).emission_energy_multiplier = e


func _set_fade(a: float) -> void:
	if _fade == null and hub and hub.ui_layer:
		_fade = ColorRect.new()
		_fade.color = Color(0.75, 0.95, 1.0, 0.0)
		_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
		hub.ui_layer.add_child(_fade)
	if _fade:
		_fade.color.a = a


func _process(delta: float) -> void:
	_t += delta
	var i := 0
	for id in stops:
		var st: Dictionary = stops[id]
		if not riding:
			(st["glow"] as StandardMaterial3D).emission_energy_multiplier = 1.4 + 0.4 * sin(_t * 2.5 + i * 1.3)
		var here := st.get("here") as MeshInstance3D
		if here:
			(here.material_override as StandardMaterial3D).emission_energy_multiplier = 1.5 + 1.5 * absf(sin(_t * 3.0))
		i += 1
