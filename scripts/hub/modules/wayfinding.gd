extends Node3D
## Hub module (C23 wayfinding): helps a new pilot find their way out of the
## Pilot Bay. Everything is in the world, no popups:
##   - the PLAZA DIRECTORY board on the Base's east wall, facing the lane
##     outside the Pilot Bay roller door. One row per venue, each with a
##     colour swatch that matches its floor line, plus the home pipe.
##   - coloured FLOOR GUIDE LINES painted from the roller door, past the
##     board and up the east side of the Plaza, then out along each venue's
##     street to its entrance (C-HUB2 district map): Ring Road to the Ring,
##     the Neon Strip to the casino, Market Street to Vendor Row and the
##     Arcade. Lines never cross: the one that turns west sits furthest
##     west, and so on. Chevrons point the way.
## Positions follow Hub.ZONES / Hub.MODULE_SHIFT and the streets in districts.gd.

const BOARD_POS := Vector3(14.2, 0, 17.4)    # outer face of the Base east wall (x 14 + 0.2)
const BOARD_SIZE := Vector2(3.6, 2.6)
const LINE_Y := 0.034                        # clear of every paving piece (tops at 0.02 to 0.03)
const LINE_W := 0.13
const DOOR_X := 20.0                         # Pilot Bay roller door (west wall)

const RING := Color(1.0, 0.3, 0.24)
const CASINO := Color(1.0, 0.32, 0.78)
const VENDORS := Color(1.0, 0.66, 0.16)
const ARCADE := Color(0.42, 1.0, 0.52)

## One entry per venue: board text and the floor route (x, z points).
## Ordered west to east along the lane so the lines run side by side.
const ROUTES: Array[Dictionary] = [
	{"id": "casino", "name": "LUCKY BOLT CASINO", "what": "Neon Strip, west", "line": "pink", "color": CASINO,
		"pts": [Vector2(20.0, 19.3), Vector2(14.65, 19.3), Vector2(14.65, 0.5), Vector2(-15.0, 0.5), Vector2(-15.0, -12.0), Vector2(-73.4, -12.0)]},
	{"id": "ring", "name": "THE RING", "what": "Ring Road, north", "line": "red", "color": RING,
		"pts": [Vector2(20.0, 19.0), Vector2(15.0, 19.0), Vector2(15.0, -20.2), Vector2(1.2, -20.2), Vector2(1.2, -83.2)]},
	{"id": "vendors", "name": "VENDOR ROW", "what": "Market Street, east", "line": "amber", "color": VENDORS,
		"pts": [Vector2(20.0, 18.7), Vector2(15.35, 18.7), Vector2(15.35, -8.0), Vector2(62.5, -8.0), Vector2(62.5, -18.0), Vector2(73.6, -18.0)]},
	{"id": "arcade", "name": "NEON NOOK ARCADE", "what": "Market Street, east", "line": "green", "color": ARCADE,
		"pts": [Vector2(20.0, 18.4), Vector2(15.7, 18.4), Vector2(15.7, -5.0), Vector2(69.0, -5.0), Vector2(69.0, 2.0), Vector2(73.6, 2.0)]},
]

var hub: Hub
var board: Node3D
var rows: Array[Label3D] = []
var lines: Dictionary = {}    # route id -> Node3D holding its strips


func setup(p_hub: Hub) -> void:
	hub = p_hub
	name = "Wayfinding"
	_build_board()
	for r in ROUTES:
		_build_line(r)


# ------------------------------------------------------------------ board
func _build_board() -> void:
	board = Node3D.new()
	board.name = "PlazaDirectory"
	board.position = BOARD_POS
	board.rotation.y = PI / 2    # local +Z (the face) looks east, down the lane; local +X is north
	add_child(board)
	var w := BOARD_SIZE.x
	var h := BOARD_SIZE.y
	var cy := 0.5 + h / 2
	# Backing panel (solid, so the pilot can't walk into the lettering), steel frame, bolts.
	BayKit.solid(board, Vector3(w, h, 0.12), Vector3(0, cy, 0.06), BayKit.painted(Color(0.07, 0.09, 0.13), 0.7), 0.02)
	var frame_m := BayKit.steel(Color(0.36, 0.38, 0.42), 0.34)
	for y in [cy - h / 2 - 0.05, cy + h / 2 + 0.05]:
		BayKit.bb(board, Vector3(w + 0.2, 0.1, 0.18), Vector3(0, y, 0.09), frame_m, Vector3.ZERO, 0.02)
	for x in [-w / 2 - 0.05, w / 2 + 0.05]:
		BayKit.bb(board, Vector3(0.1, h + 0.2, 0.18), Vector3(x, cy, 0.09), frame_m, Vector3.ZERO, 0.02)
	var pts: Array = []
	for x in [-w / 2 - 0.05, w / 2 + 0.05]:
		for y in [cy - h / 2 - 0.05, cy + h / 2 + 0.05]:
			pts.append(Vector3(x, y, 0.185))
	BayKit.rivets(board, pts, 0.03, BayKit.chrome(), Vector3.BACK)
	# Hood with a light strip, and a cyan trim under the header.
	BayKit.bb(board, Vector3(w + 0.4, 0.07, 0.5), Vector3(0, cy + h / 2 + 0.2, 0.26), BayKit.painted(Color(0.2, 0.23, 0.28)), Vector3(-0.12, 0, 0), 0.02)
	BayKit.bx(board, Vector3(w - 0.2, 0.03, 0.04), Vector3(0, cy + h / 2 + 0.14, 0.42), BayKit.glow(Color(1.0, 0.92, 0.75), 2.2))
	BayKit.bx(board, Vector3(w - 0.3, 0.025, 0.02), Vector3(0, 2.6, 0.13), BayKit.glow(HubUI.CYAN, 2.0))
	Hub.light(board, Vector3(0, cy + 0.4, 1.1), Color(1.0, 0.92, 0.8), 1.1, 4.5)
	# Lettering.
	var tw := w - 0.3
	_text("PLAZA DIRECTORY", Vector3(0, 2.84, 0), Vector2(tw, 0.34), Color(1, 1, 1), 96, "DirTitle")
	_text("YOU ARE HERE: PILOT BAY LANE   -   follow your colour", Vector3(0.12, 2.43, 0), Vector2(tw - 0.3, 0.2), HubUI.ACCENT, 48, "DirHere")
	BayKit.mi(board, BayKit.cyl(0.06, 0.06, 0.02, 14), Vector3(-tw / 2 + 0.06, 2.43, 0.13), BayKit.glow(RING, 3.0), Vector3(PI / 2, 0, 0))
	var y := 2.14
	for r in ROUTES:
		_row(String(r["name"]), String(r["what"]), String(r["line"]), r["color"], y, tw)
		y -= 0.29
	_row("PILOT BAY", "link pods, crate counter", "cyan arrows", HubUI.CYAN, y, tw)
	y -= 0.29
	_row("HOME PIPE", "home lots from pilot Lv 5", "", Color(0.75, 0.85, 1.0), y, tw)


func _row(title: String, what: String, line: String, col: Color, y: float, tw: float) -> void:
	# Swatch in the line's colour, then "NAME  -  what  -  LINE".
	BayKit.bx(board, Vector3(0.2, 0.16, 0.025), Vector3(-tw / 2 + 0.1, y, 0.13), BayKit.glow(col, 0.9))
	var txt := "%s  -  %s" % [title, what]
	if line != "":
		txt += "  (%s)" % line
	rows.append(_text(txt, Vector3(0.14, y, 0), Vector2(tw - 0.3, 0.22), col.lerp(Color.WHITE, 0.15), 44, "Dir" + title.replace(" ", "").replace("'", "")))


func _text(t: String, pos: Vector3, size: Vector2, col: Color, fsize: int, nm: String) -> Label3D:
	return SignKit.on_board(board, Transform3D(Basis(), pos), size, 0.24, t,
		{"font_size": fsize, "pixel": 0.004, "color": col, "outline": 6, "name": nm})


# ------------------------------------------------------------ floor lines
func _build_line(r: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "GuideLine_%s" % String(r["id"])
	add_child(root)
	lines[String(r["id"])] = root
	var m := BayKit.floor_paint(r["color"])
	var pts: Array = r["pts"]
	_chev = []
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var d := b - a
		var len := d.length()
		var mid := (a + b) / 2
		var yaw := atan2(-d.y, d.x)    # strip's long side along X, turned to the segment
		BayKit.bx(root, Vector3(len + LINE_W, 0.004, LINE_W), Vector3(mid.x, LINE_Y, mid.y), m, Vector3(0, yaw, 0))
		# Chevrons every 5 m, pointing the way to the venue.
		var n := int(len / 5.0)
		for k in n:
			var p := a + d * ((k + 0.5) / float(n))
			_chevron(root, p, d.normalized(), m)
	# Arrow head at the entrance.
	var last: Vector2 = pts[pts.size() - 1]
	var prev: Vector2 = pts[pts.size() - 2]
	_chevron(root, last - (last - prev).normalized() * 0.3, (last - prev).normalized(), m, 1.6)
	# All of a line's chevron arms are one MultiMesh (the long street lines
	# have dozens of them).
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var arm_mesh := BoxMesh.new()
	arm_mesh.size = Vector3(0.36, 0.004, 0.09)
	mm.mesh = arm_mesh
	mm.instance_count = _chev.size()
	for i in _chev.size():
		mm.set_instance_transform(i, _chev[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Chevrons"
	mmi.multimesh = mm
	mmi.material_override = m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mmi)


var _chev: Array[Transform3D] = []


func _chevron(_root: Node3D, p: Vector2, dir: Vector2, _m: Material, s: float = 1.0) -> void:
	# Two short strips meeting at a point ahead of p (a ">" along dir).
	var side := Vector2(-dir.y, dir.x)
	for sgn: float in [-1.0, 1.0]:
		var arm := (dir - side * sgn).normalized()     # 45 degrees back from the tip
		var tip := p + dir * 0.18 * s
		var c := tip - arm * 0.17 * s
		var yaw := atan2(-arm.y, arm.x)
		_chev.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, 1.0, s)), Vector3(c.x, LINE_Y + 0.001, c.y)))
