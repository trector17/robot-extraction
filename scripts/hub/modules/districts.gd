extends Node3D
## Hub module (C-HUB2, playtest 12-18 "make it a community hub"): the
## district map round the Plaza commons. Three streets run out from the
## Plaza to the venues, which now stand at their far ends (Hub.ZONES /
## Hub.MODULE_SHIFT), far enough that the pipe network is the quick way
## across (each district has a pipe stop, pipe_network.gd):
##   RING ROAD (north, 60 m): Screen Square halfway (Ring TV on a stage,
##     bench rows, food stalls, string lights), the Ring forecourt at the top
##   NEON STRIP (west, 55 m): a night market (stalls, benches, neon hoops)
##     to the Lucky Bolt forecourt (VIP rope, Happy Hour board)
##   MARKET STREET (east, 55 m): the tinker yard (picnic tables, workbench,
##     a food truck) to the Vendor Row / arcade forecourt
##   the COMMONS NOTICE WALL on the Plaza's north side (community notices
##     and the Plaza Events board, event_board.gd), out of the walkways
## City blocks line every street (solid, so the streets are the way
## round), with ground-floor shopfronts, lit windows and roof clutter.
## Each street has its own small crowd (PlazaCrowd with its own waypoints).
##
## Performance: repeated pieces (windows, lamps, benches, planters, bins,
## roof units, string-light bulbs) are MultiMeshes, one per material;
## materials are BayKit's shared cache; a real light on every street lamp.
## Interactions are in the world: sit on the front bench in Screen Square
## to watch Ring TV, or read the notice wall (camera pans; Esc leaves).

const Furniture := preload("res://scripts/hub/districts/street_furniture.gd")
const PublicWorks := preload("res://scripts/hub/districts/public_works.gd")
const Services := preload("res://scripts/hub/districts/street_services.gd")
const LiveFeed := preload("res://scripts/hub/districts/ring_tv.gd")

const Finish := preload("res://scripts/hub/visual/hub_finish.gd")
const Facade := preload("res://scripts/hub/districts/street_facade.gd")
const WindowRoom := preload("res://scripts/visual/window_room.gd")
const ShopWindows := preload("res://scripts/hub/districts/shop_windows.gd")

const PAVE_Y := 0.012
## Every road is the same asphalt and every square the same granite pavers, so
## no two paving pieces clash where they meet.
const ROAD := Color(0.27, 0.275, 0.30)
const PAVERS := Color(0.41, 0.42, 0.445)
const WOOD := Color(0.52, 0.35, 0.21)
## Walkable streets and forecourts (non-overlapping), with their paving colour
## and surface (SurfaceMats.FAMILIES).
const STREETS := [
	{"id": "ring_road_s", "rect": Rect2(-7, -44, 14, 22), "col": ROAD, "surface": "asphalt"},
	{"id": "screen_square", "rect": Rect2(-16, -62, 32, 18), "col": PAVERS, "surface": "pavement"},
	{"id": "ring_road_n", "rect": Rect2(-7, -74, 14, 12), "col": ROAD, "surface": "asphalt"},
	{"id": "ring_forecourt", "rect": Rect2(-18, -84, 36, 10), "col": PAVERS, "surface": "pavement"},
	{"id": "neon_strip", "rect": Rect2(-62, -19, 44, 14), "col": ROAD, "surface": "asphalt"},
	{"id": "casino_forecourt", "rect": Rect2(-74, -30, 12, 34), "col": PAVERS, "surface": "pavement"},
	{"id": "market_street", "rect": Rect2(18, -15, 44, 14), "col": ROAD, "surface": "asphalt"},
	{"id": "market_forecourt", "rect": Rect2(62, -24, 12, 32), "col": PAVERS, "surface": "pavement"},
	{"id": "bay_yard", "rect": Rect2(18, -1, 8, 13), "col": Hub.SLAB, "surface": "concrete"},   # Market Street down to the Pilot Bay's north wall and lane
]
## The main walking lanes. Nothing solid may stand in them (decor keeps to
## the sidewalks); tests/hub/test_districts.gd checks it. capsule_apron is
## the walk out of the home pipe capsule, where the events board used to stand.
const WALKWAYS := {
	"capsule_apron": Rect2(-4, 1, 8, 6.6),
	"ring_mouth": Rect2(-5, -24, 10, 10),
	"ring_road": Rect2(-3, -83.4, 6, 61.4),
	"neon_strip": Rect2(-74, -14, 56, 4),
	"market_street": Rect2(18, -8, 56, 3.6),
	"bay_lane": Rect2(14.6, 8, 4.2, 10),
}
## City blocks: wall skin (metal cladding or sealed concrete), footprint
## (x, z, w, d), height, wall colour, neon of the roof trim and light strips.
## They close every street edge, so the only ways round are the streets.
const BLOCKS := [
	{"id": "W0", "skin": "panel", "rect": Rect2(-26, -86, 8, 14), "h": 9.0, "col": Color(0.27, 0.28, 0.33), "neon": Color(1.0, 0.3, 0.24)},
	{"id": "W1", "skin": "concrete", "rect": Rect2(-18, -74, 11, 12), "h": 11.0, "col": Color(0.35, 0.35, 0.38), "neon": Color(1.0, 0.3, 0.24)},
	{"id": "W2", "skin": "panel", "rect": Rect2(-24, -62, 8, 18), "h": 8.5, "col": Color(0.24, 0.28, 0.34), "neon": HubUI.CYAN},
	{"id": "W3", "skin": "panel", "rect": Rect2(-18, -44, 11, 22), "h": 10.0, "col": Color(0.36, 0.37, 0.40), "neon": Color(1.0, 0.75, 0.3)},
	{"id": "E0", "skin": "panel", "rect": Rect2(18, -86, 8, 14), "h": 9.0, "col": Color(0.27, 0.28, 0.33), "neon": Color(1.0, 0.3, 0.24)},
	{"id": "E1", "skin": "panel", "rect": Rect2(7, -74, 11, 12), "h": 11.5, "col": Color(0.29, 0.33, 0.35), "neon": Color(1.0, 0.3, 0.24)},
	{"id": "E2", "skin": "concrete", "rect": Rect2(16, -62, 8, 18), "h": 9.0, "col": Color(0.24, 0.25, 0.31), "neon": HubUI.CYAN},
	{"id": "E3", "skin": "panel", "rect": Rect2(7, -44, 11, 22), "h": 10.5, "col": Color(0.39, 0.40, 0.43), "neon": Color(1.0, 0.75, 0.3)},
	{"id": "N1", "skin": "panel", "rect": Rect2(-62, -30, 44, 11), "h": 9.0, "col": Color(0.31, 0.28, 0.35), "neon": Color(1.0, 0.32, 0.78)},
	{"id": "N2", "skin": "concrete", "rect": Rect2(-76, -38, 14, 8.2), "h": 8.0, "col": Color(0.26, 0.24, 0.31), "neon": Color(1.0, 0.32, 0.78)},
	{"id": "S1", "skin": "concrete", "rect": Rect2(-62, -5, 44, 17), "h": 8.0, "col": Color(0.28, 0.28, 0.36), "neon": Color(0.6, 0.3, 1.0)},
	{"id": "S2", "skin": "panel", "rect": Rect2(-76, 3.8, 14, 8.2), "h": 7.0, "col": Color(0.26, 0.24, 0.31), "neon": Color(1.0, 0.32, 0.78)},
	{"id": "M1", "skin": "panel", "rect": Rect2(18, -26, 44, 11), "h": 9.5, "col": Color(0.37, 0.37, 0.38), "neon": Color(1.0, 0.66, 0.16)},
	{"id": "M2", "skin": "concrete", "rect": Rect2(62, -40, 12.8, 16), "h": 8.0, "col": Color(0.32, 0.33, 0.35), "neon": Color(1.0, 0.66, 0.16)},
	{"id": "M3", "skin": "concrete", "rect": Rect2(26, -1, 36, 13), "h": 7.5, "col": Color(0.33, 0.36, 0.36), "neon": Color(0.42, 1.0, 0.52)},
	{"id": "M4", "skin": "panel", "rect": Rect2(62, 8, 11.8, 8), "h": 7.0, "col": Color(0.32, 0.33, 0.35), "neon": Color(0.42, 1.0, 0.52)},
]
## Ground-floor shopfronts: block, face ("n"/"s"/"e"/"w" = the side it is
## on), position along the face (world x or z), name, colour.
const SHOPFRONTS := [
	{"block": "W3", "face": "e", "at": -33.0, "name": "PIT STOP DINER", "col": Color(1.0, 0.45, 0.25)},
	{"block": "E3", "face": "w", "at": -33.0, "name": "IRONSIDE GYM", "col": Color(0.4, 0.8, 1.0)},
	{"block": "W1", "face": "e", "at": -68.0, "name": "RING MERCH", "col": Color(1.0, 0.3, 0.35)},
	{"block": "E1", "face": "w", "at": -68.0, "name": "BOLT & BANDAGE CLINIC", "col": Color(0.45, 1.0, 0.6)},
	{"block": "W2", "face": "e", "at": -46.4, "name": "SQUARE CAFE", "col": Color(1.0, 0.8, 0.4)},
	{"block": "N1", "face": "s", "at": -52.0, "name": "NOODLE HOUSE", "col": Color(1.0, 0.35, 0.3)},
	{"block": "N1", "face": "s", "at": -28.0, "name": "PILOT HOSTEL", "col": Color(0.5, 0.75, 1.0)},
	{"block": "S1", "face": "n", "at": -56.0, "name": "LAUNDRO-BOT", "col": Color(0.4, 0.95, 1.0)},
	{"block": "S1", "face": "n", "at": -40.0, "name": "KARAOKE BOX", "col": Color(1.0, 0.4, 0.9)},
	{"block": "S1", "face": "n", "at": -24.0, "name": "PAWN & SPARES", "col": Color(1.0, 0.8, 0.3)},
	{"block": "M1", "face": "s", "at": 26.0, "name": "TOOL LIBRARY", "col": Color(0.55, 1.0, 0.5)},
	{"block": "M1", "face": "s", "at": 52.0, "name": "SWAP MEET", "col": Color(1.0, 0.66, 0.2)},
	{"block": "M3", "face": "n", "at": 30.0, "name": "SCRAPLINE RADIO", "col": Color(1.0, 0.4, 0.3)},
	{"block": "M3", "face": "n", "at": 46.0, "name": "OIL & BREAD BAKERY", "col": Color(1.0, 0.85, 0.55)},
]
## Street lamps (x, z), all on sidewalks; the ones flagged true carry a real light.
const LAMPS := [
	[Vector2(-5.8, -26.0), true], [Vector2(5.8, -40.0), true], [Vector2(-5.8, -40.0), true], [Vector2(5.8, -26.0), true],
	[Vector2(-5.8, -64.5), true], [Vector2(5.8, -72.0), true], [Vector2(-15.0, -45.0), true], [Vector2(-15.0, -61.0), true],
	[Vector2(-16.0, -76.0), true], [Vector2(16.0, -76.0), true],
	[Vector2(-60.5, -6.0), true], [Vector2(-36.0, -6.0), true], [Vector2(-48.0, -18.0), true], [Vector2(-32.0, -18.0), true],
	[Vector2(-63.0, -26.0), true], [Vector2(-63.0, 2.5), true],
	[Vector2(21.5, -14.0), true], [Vector2(33.0, -14.0), true], [Vector2(46.0, -14.0), true], [Vector2(58.0, -14.0), true],
	[Vector2(26.3, -2.0), true], [Vector2(59.5, -2.0), true],
	[Vector2(63.0, -22.5), true], [Vector2(63.0, 6.5), true],
]
## Benches: (x, z), yaw (the way a seated pilot looks: 0 = north / -Z).
const BENCHES := [
	# Screen Square: three rows facing the Ring TV stage on the east side.
	[Vector2(-14.0, -57.5), -PI / 2], [Vector2(-14.0, -54.5), -PI / 2], [Vector2(-14.0, -51.5), -PI / 2], [Vector2(-14.0, -48.5), -PI / 2],
	[Vector2(-11.0, -57.5), -PI / 2], [Vector2(-11.0, -54.5), -PI / 2], [Vector2(-11.0, -51.5), -PI / 2], [Vector2(-11.0, -48.5), -PI / 2],
	[Vector2(-8.0, -54.5), -PI / 2], [Vector2(-8.0, -51.5), -PI / 2],
	# Ring forecourt, either side of the gate.
	[Vector2(-13.0, -82.6), PI], [Vector2(13.0, -82.6), PI],
	# Neon Strip (south side, facing the stalls) and Market Street.
	[Vector2(-48.0, -6.3), 0.0], [Vector2(-32.0, -6.3), 0.0],
	[Vector2(24.0, -2.2), 0.0], [Vector2(54.0, -2.2), 0.0],
	[Vector2(-64.0, -16.5), -PI / 2],
]
const PLANTERS := [
	Vector2(-5.6, -29.0), Vector2(5.6, -29.0), Vector2(-5.6, -37.0), Vector2(5.6, -37.0),
	Vector2(-5.6, -72.6), Vector2(5.6, -64.5),
	Vector2(-14.5, -63.2 + 1.4), Vector2(-9.0, -45.4),
	Vector2(-12.0, -76.0), Vector2(12.0, -76.0),
	Vector2(-50.6, -6.4), Vector2(-45.4, -6.4), Vector2(-34.6, -6.4), Vector2(-29.4, -6.4),
	Vector2(-63.4, -20.0), Vector2(-63.4, -8.6),
	Vector2(21.0, -2.2), Vector2(57.0, -2.2), Vector2(31.0, -14.2),
	Vector2(63.4, 1.0), Vector2(66.5, -23.0),
]
const BINS := [
	Vector2(6.2, -45.0), Vector2(-6.2, -61.0), Vector2(-43.3, -6.0), Vector2(-21.5, -18.2),
	Vector2(33.2, -1.6), Vector2(49.0, -14.3), Vector2(-15.8, -83.2), Vector2(15.8, -83.2),
]
## Food stalls: position, yaw (local +Z = the serving side), sign, colour.
const STALLS := [
	{"pos": Vector3(9.6, 0, -60.4), "yaw": 0.0, "name": "SKEWER STAND", "col": Color(1.0, 0.45, 0.2)},
	{"pos": Vector3(9.6, 0, -45.6), "yaw": PI, "name": "BOLT COLA", "col": Color(1.0, 0.25, 0.3)},
	{"pos": Vector3(-44.0, 0, -17.5), "yaw": 0.0, "name": "SPARK SKEWERS", "col": Color(1.0, 0.55, 0.15)},
	{"pos": Vector3(-38.0, 0, -17.5), "yaw": 0.0, "name": "DUMPLINGS", "col": Color(1.0, 0.9, 0.5)},
	{"pos": Vector3(-59.5, 0, -17.5), "yaw": 0.0, "name": "HOT OIL TEA", "col": Color(0.5, 1.0, 0.7)},
]
## Ring TV on its stage on the east side of Screen Square (faces west).
const TV_POS := Vector3(15.2, 0, -53.0)
const TV_SIZE := Vector2(8.4, 4.7)
const TV_Y := 2.45          # bottom edge of the screen
## The commons notice wall: posters on the south face of block E3 (z -22),
## west of the Plaza Events board (event_board.gd BOARD_POS).
const NOTICE_POS := Vector3(9.55, 0, -22.0)
const NOTICE_W := 3.9

var hub: Hub
var crowds: Array = []                 # PlazaCrowd per street (pipe_network / event_board add obstacles)
var blocks: Dictionary = {}            # id -> StaticBody3D
var signs: Array[Label3D] = []         # every street sign this module puts up
var tv: Node3D                         # Ring TV (LiveFeed)
var tv_it: HubInteractable
var notice_it: HubInteractable
var notice: Node3D
var lights: Array[OmniLight3D] = []
var stall_cooks: Array = []            # [{node, parts, phase}]
var _props_body: StaticBody3D
var _mm: Dictionary = {}               # name -> {mesh, mat, xforms}
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func setup(p_hub: Hub) -> void:
	hub = p_hub
	name = "Districts"
	_rng.seed = 1218
	_props_body = StaticBody3D.new()
	_props_body.name = "StreetProps"
	add_child(_props_body)
	_build_paving()
	PublicWorks.sidewalks(self)
	for b in BLOCKS:
		_build_block(b)
	for s in SHOPFRONTS:
		_build_shopfront(s)
	for l in LAMPS:
		_lamp(l[0], bool(l[1]))
	for b in BENCHES:
		_bench(b[0], float(b[1]))
	for p in PLANTERS:
		_planter(p)
	for p in BINS:
		_bin(p)
	for s in STALLS:
		_stall(s)
	_build_arches()
	_build_strip_hoops()
	_build_string_lights()
	_build_tinker_yard()
	_build_food_truck()
	Services.market(self)
	Services.neon(self)
	_build_ring_tv()
	_build_notice_wall()
	_flush_multimeshes()
	_build_crowds()
	_register_obstacles.call_deferred()


# ------------------------------------------------------------- helpers
## Collects one instance of a repeated piece; _flush_multimeshes() turns
## every list into a single MultiMeshInstance3D.
func _inst(key: String, mesh: Mesh, mat: Material, xf: Transform3D) -> void:
	if not _mm.has(key):
		_mm[key] = {"mesh": mesh, "mat": mat, "xforms": []}
	(_mm[key]["xforms"] as Array).append(xf)


func _flush_multimeshes() -> void:
	for key in _mm:
		var d: Dictionary = _mm[key]
		var xs: Array = d["xforms"]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = d["mesh"]
		mm.instance_count = xs.size()
		for i in xs.size():
			mm.set_instance_transform(i, xs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MM_" + String(key)
		mmi.multimesh = mm
		mmi.material_override = d["mat"]
		if d["mat"] == null:
			# Baked seating, planter and bin parts carry their own materials.
			mmi.set_meta("no_auto_surface", true)
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if String(key).begins_with("win") or String(key).begins_with("bulb"):
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
	_mm.clear()


func _box_mesh(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


func _cyl_mesh(r_top: float, r_bot: float, h: float, seg: int = 12) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = r_top
	m.bottom_radius = r_bot
	m.height = h
	m.radial_segments = seg
	m.rings = 1
	return m


## A collision box in world space on the shared street-props body.
func _collide(size: Vector3, pos: Vector3, yaw: float = 0.0) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = pos
	cs.rotation.y = yaw
	_props_body.add_child(cs)


static func in_streets(p: Vector2, margin: float = 0.0) -> bool:
	if (Hub.ZONES["plaza"] as Rect2).grow(margin).has_point(p):
		return true
	for s in STREETS:
		if (s["rect"] as Rect2).grow(margin).has_point(p):
			return true
	return false


static func block_rect(id: String) -> Rect2:
	for b in BLOCKS:
		if String(b["id"]) == id:
			return b["rect"]
	return Rect2()


## Outward normal and tangent of a block face.
static func _face_dirs(face: String) -> Array:
	match face:
		"n": return [Vector3(0, 0, -1), Vector3(1, 0, 0)]
		"s": return [Vector3(0, 0, 1), Vector3(-1, 0, 0)]
		"e": return [Vector3(1, 0, 0), Vector3(0, 0, 1)]
		_: return [Vector3(-1, 0, 0), Vector3(0, 0, -1)]


## A point on a block face at ground level: `at` is the world x (n / s
## faces) or z (e / w faces) along the face.
static func face_point(id: String, face: String, at: float) -> Vector3:
	var r := block_rect(id)
	match face:
		"n": return Vector3(at, 0, r.position.y)
		"s": return Vector3(at, 0, r.end.y)
		"e": return Vector3(r.end.x, 0, at)
		_: return Vector3(r.position.x, 0, at)


func _sign(parent: Node3D, xf: Transform3D, size: Vector2, depth: float, text: String, col: Color, fsize: int, nm: String, pixel: float = 0.006) -> Label3D:
	var l := SignKit.on_board(parent, xf, size, depth, text, {"font_size": fsize, "pixel": pixel, "color": col, "outline": 10, "name": nm})
	signs.append(l)
	return l


# ------------------------------------------------------------- paving
func _build_paving() -> void:
	for s in STREETS:
		var r: Rect2 = s["rect"]
		var m := BayKit.skin(s["surface"], s["col"], 0.68)
		var mi := MeshInstance3D.new()
		mi.name = "Paving_" + String(s["id"])
		mi.mesh = _box_mesh(Vector3(r.size.x, 0.02, r.size.y))
		mi.material_override = m
		mi.position = Vector3(r.get_center().x, PAVE_Y, r.get_center().y)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	# Kerb bands along the blocks' street faces (paint, not a step).
	var kerb := BayKit.painted(Color(0.42, 0.4, 0.37), 0.8)
	for b in BLOCKS:
		var r: Rect2 = b["rect"]
		for face in ["n", "s", "e", "w"]:
			var d: Array = _face_dirs(face)
			var n: Vector3 = d[0]
			var along_x := absf(n.z) > 0.5
			var length := r.size.x if along_x else r.size.y
			var c := face_point(String(b["id"]), face, r.get_center().x if along_x else r.get_center().y)
			if not in_streets(Vector2(c.x + n.x * 1.5, c.z + n.z * 1.5)):
				continue
			var size := Vector3(length, 0.02, 0.35) if along_x else Vector3(0.35, 0.02, length)
			_inst("kerb", _box_mesh(Vector3.ONE), kerb, Transform3D(Basis().scaled(size), c + n * 0.175 + Vector3(0, PAVE_Y + 0.008, 0)))


# ------------------------------------------------------------- blocks
func _build_block(b: Dictionary) -> void:
	var r: Rect2 = b["rect"]
	var h := float(b["h"])
	var id := String(b["id"])
	var c := Vector3(r.get_center().x, h / 2, r.get_center().y)
	var mat := BayKit.skin(b["skin"], b["col"], 0.85)
	var body := Hub.solid_box(self, Vector3(r.size.x, h, r.size.y), c, b["col"])
	body.name = "Block_" + id
	(body.get_child(1) as MeshInstance3D).material_override = mat
	blocks[id] = body
	# Plinth band and a parapet cap.
	var plinth := BayKit.painted((b["col"] as Color).darkened(0.35), 0.9)
	_inst("plinth", _box_mesh(Vector3.ONE), plinth, Transform3D(Basis().scaled(Vector3(r.size.x + 0.12, 0.7, r.size.y + 0.12)), Vector3(c.x, 0.35, c.z)))
	_inst("cap", _box_mesh(Vector3.ONE), BayKit.painted(Color(0.16, 0.16, 0.18), 0.6), Transform3D(Basis().scaled(Vector3(r.size.x + 0.3, 0.35, r.size.y + 0.3)), Vector3(c.x, h + 0.17, c.z)))
	var neon := BayKit.glow(b["neon"], 1.6)
	var room := WindowRoom.material()   # null on low: plain lit panes below
	var warm := BayKit.glow(Color("dbaa76"), 0.34)
	var cool := BayKit.glow(Color("72a6ce"), 0.36)
	var dark := BayKit.painted(Color(0.05, 0.06, 0.08), 0.15)
	var frame := BayKit.painted(Color("626878"), 0.64)
	var unit := _box_mesh(Vector3.ONE)
	for face in ["n", "s", "e", "w"]:
		var d: Array = _face_dirs(face)
		var n: Vector3 = d[0]
		var t: Vector3 = d[1]
		var along_x := absf(n.z) > 0.5
		var length := r.size.x if along_x else r.size.y
		var mid := face_point(id, face, r.get_center().x if along_x else r.get_center().y)
		var yaw := atan2(n.x, n.z)
		var basis := Basis(Vector3.UP, yaw)
		# Neon trim under the parapet, only where a street sees it.
		if in_streets(Vector2(mid.x + n.x * 2.0, mid.z + n.z * 2.0)):
			var offsets: Array[float] = []
			for shop in SHOPFRONTS:
				if shop.block == id and shop.face == face:
					offsets.append(basis.x.dot(face_point(id, face, shop.at) - mid))
			# The south face of E3 is the live notices and events wall. Keep
			# projecting shutters and jambs off its flush-mounted posters.
			if id != "E3" or face != "s":
				var workbench: bool = id == "M1" and face == "s"
				Facade.build(body, mid, n, length, h, b, offsets, workbench)
			_inst("trim_" + id, _box_mesh(Vector3.ONE), neon, Transform3D(basis.scaled(Vector3(1, 1, 1)) * Basis().scaled(Vector3(length - 0.4, 0.08, 0.08)), mid + n * 0.08 + Vector3(0, h - 0.35, 0)))
		# Windows from the first floor up, every 2.6 m, where a street sees them.
		var k := 0
		var off := -length / 2 + 1.5
		while off <= length / 2 - 1.5:
			var p := mid + t * off
			if in_streets(Vector2(p.x + n.x * 2.0, p.z + n.z * 2.0)):
				var y := 5.3
				while y + 0.8 < h - 0.7:
					var roll := _rng.randf()
					var key := "win_warm" if roll < 0.45 else ("win_cool" if roll < 0.7 else "win_dark")
					var wm: Material = warm if roll < 0.45 else (cool if roll < 0.7 else dark)
					if room != null:
						key = "win_room"
						wm = room
					var pattern := (k + floori(y) + id.unicode_at(1)) % 5
					var xf := Transform3D(basis, p + Vector3(0, y, 0))
					_window(xf, unit, pattern, key, wm, frame)
					y += 2.9
			off += 2.6
			k += 1
	# Roof clutter: AC units and a water tank or two.
	var ac := _box_mesh(Vector3(1.4, 0.9, 1.1))
	var tank := _cyl_mesh(0.9, 0.9, 1.8, 14)
	var units := maxi(1, int(r.size.x * r.size.y / 90.0))
	for i in mini(units, 6):
		var p := Vector3(_rng.randf_range(r.position.x + 1.5, r.end.x - 1.5), h + 0.45 + 0.17, _rng.randf_range(r.position.y + 1.5, r.end.y - 1.5))
		_inst("roof_ac", ac, BayKit.steel(Color(0.45, 0.46, 0.48), 0.5), Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), p))
	if r.size.x * r.size.y > 140.0:
		var tp := Vector3(r.get_center().x + r.size.x * 0.2, h + 0.35 + 0.9 + 1.2, r.get_center().y - r.size.y * 0.15)
		_inst("roof_tank", tank, BayKit.painted(Color(0.35, 0.3, 0.26), 0.8), Transform3D(Basis(), tp))
		for lx in [-0.6, 0.6]:
			for lz in [-0.6, 0.6]:
				_inst("roof_leg", _box_mesh(Vector3(0.12, 1.2, 0.12)), BayKit.steel(), Transform3D(Basis(), Vector3(tp.x + lx, h + 0.35 + 0.6, tp.z + lz)))


## Deep box sash with a projecting drip edge, varied transoms,
## partial roller blinds and unlit rooms. Share all frames across districts.
func _window(xf: Transform3D, unit: BoxMesh, pattern: int, key: String, pane: Material, frame: Material) -> void:
	var span := 1.58 if pattern == 0 or pattern == 2 else (0.85 if pattern == 4 else 1.13)
	var h := 1.04 if pattern == 1 else 1.31
	_inst(key, unit, pane, xf.translated_local(Vector3(0, 0, 0.034)).scaled_local(Vector3(span, h, 0.06)))
	for side in [-1, 1]:
		_inst("win_frame", unit, frame, xf.translated_local(Vector3((span * 0.5 + 0.055) * side, 0, 0.1)).scaled_local(Vector3(0.11, h, 0.22)))
		_inst("win_frame", unit, frame, xf.translated_local(Vector3(0, (h * 0.5 + 0.055) * side, 0.132)).scaled_local(Vector3(span + 0.24, 0.11, 0.29)))
	if span > 1.4:
		_inst("win_frame", unit, frame, xf.translated_local(Vector3(0, 0, 0.098)).scaled_local(Vector3(0.074, h, 0.11)))
	if pattern == 1 or pattern == 2:
		for j in 3:
			_inst("win_frame", unit, frame, xf.translated_local(Vector3(0, h * 0.5 - 0.054 - j * 0.117, 0.16)).rotated_local(Vector3.RIGHT, 0.3).scaled_local(Vector3(span, 0.087, 0.1)))
	else:
		_inst("win_frame", unit, frame, xf.translated_local(Vector3(0, h * 0.22, 0.118)).scaled_local(Vector3(span, 0.053, 0.09)))


## A ground-floor shopfront on a block face: lit window, door, awning and
## a fascia sign above it (nothing stands in front of the sign).
func _build_shopfront(s: Dictionary) -> void:
	var face := String(s["face"])
	var d: Array = _face_dirs(face)
	var n: Vector3 = d[0]
	var p := face_point(String(s["block"]), face, float(s["at"]))
	var root := Node3D.new()
	root.name = "Shop_" + String(s["name"]).replace(" ", "").replace("&", "").replace("-", "")
	root.position = p
	root.rotation.y = atan2(n.x, n.z)     # local +Z = out of the wall
	add_child(root)
	var col: Color = s["col"]
	ShopWindows.build(root, s.name, col)
	# Fascia sign: dark board, glowing rim, lettering.
	BayKit.bx(root, Vector3(4.4, 0.7, 0.1), Vector3(0, 3.75, 0.05), BayKit.painted(Color(0.06, 0.06, 0.08), 0.6))
	BayKit.bx(root, Vector3(4.5, 0.04, 0.12), Vector3(0, 4.12, 0.06), BayKit.glow(col, 0.92))
	BayKit.bx(root, Vector3(4.5, 0.04, 0.12), Vector3(0, 3.38, 0.06), BayKit.glow(col, 0.92))
	_sign(root, Transform3D(Basis(), Vector3(0, 3.75, 0.05)), Vector2(4.2, 0.6), 0.1, String(s["name"]), col.lerp(Color.WHITE, 0.25), 96, "ShopSign")


# ------------------------------------------------------- street furniture
func _lamp(p: Vector2, lit: bool) -> void:
	var steel := BayKit.steel(Color(0.22, 0.22, 0.25), 0.45)
	_inst("lamp_pole", _cyl_mesh(0.07, 0.1, 4.6, 10), steel, Transform3D(Basis(), Vector3(p.x, 2.3, p.y)))
	_inst("lamp_base", _cyl_mesh(0.18, 0.22, 0.3, 12), steel, Transform3D(Basis(), Vector3(p.x, 0.15, p.y)))
	# A narrower diffuser at the Radio and Skewers counters keeps the
	# two close lamps out of the glass while preserving their warm pools.
	var shaded := p == Vector2(26.3, -2) or p == Vector2(-48, -18)
	var head := BayKit.glow(Color("dfb286"), 0.31) if shaded else BayKit.glow(Color("f1c48c"), 0.69)
	_inst("lamp_head_shaded" if shaded else "lamp_head", _box_mesh(Vector3(0.5, 0.075 if shaded else 0.14, 0.5)),
		head, Transform3D(Basis(), Vector3(p.x, 4.652 if shaded else 4.62, p.y)))
	_inst("lamp_hood", _box_mesh(Vector3(0.6, 0.08, 0.6)), steel, Transform3D(Basis(), Vector3(p.x, 4.72, p.y)))
	_collide(Vector3(0.3, 2.0, 0.3), Vector3(p.x, 1.0, p.y))
	if lit:
		var l := Hub.light(self, Vector3(p.x, 4.3, p.y), Color(1.0, 0.8, 0.55), 2.4, 14.0)
		l.shadow_enabled = false
		l.light_specular = 0.028 if shaded else 0.15
		if shaded:
			l.light_energy *= 0.73
		if p.x > 18.0:
			# Limit glare on the wet pedestrian band at the market.
			l.light_energy *= 0.84
		lights.append(l)


func _bench(p: Vector2, yaw: float) -> void:
	# Local +Z is behind the sitter; the sitter faces -Z (yaw as Node3D rotation.y).
	var b := Basis(Vector3.UP, yaw)
	var o := Vector3(p.x, 0, p.y)
	_inst("bench", _mm.bench.mesh if _mm.has("bench") else Furniture.bench(), null, Transform3D(b, o))
	_collide(Vector3(1.9, 0.9, 0.6), o + Vector3(0, 0.45, 0), yaw)


func _planter(p: Vector2) -> void:
	var o := Vector3(p.x, 0, p.y)
	var kind := posmod(PLANTERS.find(p), 3)
	var key := "shrub%d" % kind
	_inst("planter", _mm.planter.mesh if _mm.has("planter") else Furniture.planter(), null, Transform3D(Basis(), o))
	_inst(key, _mm[key].mesh if _mm.has(key) else Furniture.plants(kind), null,
		Transform3D(Basis(Vector3.UP, p.x * 0.72 + p.y), o))
	_inst("planter_glow", _box_mesh(Vector3(1.22, 0.03, 1.22)), BayKit.glow(Color(0.35, 1.0, 0.55), 1.2), Transform3D(Basis(), o + Vector3(0, 0.08, 0)))
	_collide(Vector3(1.2, 1.0, 1.2), o + Vector3(0, 0.5, 0))


func _sphere_mesh(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2
	m.radial_segments = 12
	m.rings = 6
	return m


func _bin(p: Vector2) -> void:
	var o := Vector3(p.x, 0, p.y)
	_inst("bin", _mm.bin.mesh if _mm.has("bin") else Furniture.bin(), null, Transform3D(Basis(), o))
	_collide(Vector3(0.5, 0.9, 0.5), o + Vector3(0, 0.45, 0))


## A food stall: counter, canopy on four posts, a lit fascia sign and a cook.
func _stall(s: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "Stall_" + String(s["name"]).replace(" ", "")
	root.position = s["pos"]
	root.rotation.y = float(s["yaw"])
	add_child(root)
	var col: Color = s["col"]
	var wood := BayKit.skin("wood", WOOD, 0.75)
	var steel := BayKit.steel(Color(0.3, 0.31, 0.34), 0.4)
	BayKit.bb(root, Vector3(2.8, 1.0, 0.7), Vector3(0, 0.5, 0.55), wood, Vector3.ZERO, 0.03)
	BayKit.bx(root, Vector3(2.9, 0.06, 0.8), Vector3(0, 1.03, 0.55), BayKit.steel(Color(0.6, 0.6, 0.62), 0.3))
	BayKit.bx(root, Vector3(2.8, 0.14, 0.02), Vector3(0, 0.85, 0.91), BayKit.glow(col, 1.4))
	BayKit.bb(root, Vector3(2.8, 1.6, 0.5), Vector3(0, 0.8, -0.85), BayKit.painted(Color(0.18, 0.18, 0.2), 0.7), Vector3.ZERO, 0.02)
	for x in [-1.42, 1.42]:
		for z in [-1.08, 0.98]:
			BayKit.bx(root, Vector3(0.08, 2.55, 0.08), Vector3(x, 1.27, z), steel)
	BayKit.bx(root, Vector3(3.3, 0.07, 2.6), Vector3(0, 2.6, -0.05), BayKit.painted(col.darkened(0.35), 0.7), Vector3(-0.08, 0, 0))
	# Fascia sign across the front, between (not behind) the front posts.
	BayKit.bx(root, Vector3(2.76, 0.46, 0.06), Vector3(0, 2.3, 1.06), BayKit.painted(Color(0.07, 0.07, 0.09), 0.6))
	_sign(root, Transform3D(Basis(), Vector3(0, 2.3, 1.06)), Vector2(2.7, 0.4), 0.06, String(s["name"]), col.lerp(Color.WHITE, 0.3), 72, "StallSign", 0.004)
	# Goods: pots, bottles, a heat lamp.
	for i in 4:
		BayKit.mi(root, _cyl_mesh(0.12, 0.12, 0.2, 10), Vector3(-1.0 + i * 0.66, 1.16, 0.45), BayKit.steel(Color(0.55, 0.55, 0.58), 0.3))
	BayKit.bx(root, Vector3(1.6, 0.05, 0.05), Vector3(0, 2.2, 0.2), BayKit.glow(Color(1.0, 0.55, 0.25), 2.2))
	# One collision box for the whole stall footprint.
	_collide(Vector3(3.0, 2.0, 2.4), (s["pos"] as Vector3) + Basis(Vector3.UP, float(s["yaw"])) * Vector3(0, 1.0, -0.05), float(s["yaw"]))
	# The cook, behind the counter, facing the street.
	var cook := Node3D.new()
	cook.name = "Cook"
	cook.position = Vector3(0, 0, -0.15)
	cook.rotation.y = PI      # PilotModel looks down -Z; turn to face +Z
	root.add_child(cook)
	var parts := PilotModel.build(cook, PilotModel.random_look(9100 + stall_cooks.size() * 31))
	stall_cooks.append({"node": cook, "parts": parts, "phase": _rng.randf() * TAU})


# ------------------------------------------------------- arches and lights
## Arches over the three street mouths: the street's name facing the
## Plaza, "SCRAPLINE PLAZA" on the back. Posts stand on the sidewalks.
func _build_arches() -> void:
	_arch(Vector3(0, 0, -22.6), Vector3(1, 0, 0), 13.4, Vector3(0, 0, 1), "RING ROAD", "THE RING  -  60 m", Color(1.0, 0.3, 0.24))
	_arch(Vector3(-19.2, 0, -12.0), Vector3(0, 0, 1), 13.4, Vector3(1, 0, 0), "NEON STRIP", "LUCKY BOLT CASINO  -  55 m", Color(1.0, 0.32, 0.78))
	_arch(Vector3(19.2, 0, -8.0), Vector3(0, 0, 1), 13.4, Vector3(-1, 0, 0), "MARKET STREET", "VENDOR ROW  -  ARCADE  -  50 m", Color(1.0, 0.66, 0.16))


func _arch(c: Vector3, across: Vector3, width: float, face: Vector3, title: String, sub: String, col: Color) -> void:
	var root := Node3D.new()
	root.name = "Arch_" + title.replace(" ", "")
	root.position = c
	root.rotation.y = atan2(face.x, face.z)    # local +Z = face, local +X = across
	add_child(root)
	var steel := BayKit.steel(Color(0.24, 0.25, 0.28), 0.4)
	var glow := BayKit.glow(col, 2.2)
	for sx in [-1.0, 1.0]:
		BayKit.bb(root, Vector3(0.45, 6.8, 0.45), Vector3(sx * width / 2, 3.4, 0), steel, Vector3.ZERO, 0.03)
		BayKit.bx(root, Vector3(0.06, 6.2, 0.06), Vector3(sx * (width / 2 - 0.25), 3.3, 0.24), glow)
		BayKit.bx(root, Vector3(0.06, 6.2, 0.06), Vector3(sx * (width / 2 - 0.25), 3.3, -0.24), glow)
	BayKit.bb(root, Vector3(width + 0.5, 1.5, 0.4), Vector3(0, 6.65, 0), BayKit.painted(Color(0.07, 0.07, 0.09), 0.6), Vector3.ZERO, 0.03)
	for y in [5.88, 7.42]:
		BayKit.bx(root, Vector3(width + 0.5, 0.06, 0.46), Vector3(0, y, 0), glow)
	_sign(root, Transform3D(Basis(), Vector3(0, 6.85, 0)), Vector2(width - 1.0, 0.85), 0.4, title, col.lerp(Color.WHITE, 0.3), 140, "ArchTitle")
	_sign(root, Transform3D(Basis(), Vector3(0, 6.2, 0)), Vector2(width - 1.6, 0.4), 0.4, sub, Color(0.95, 0.95, 0.9), 64, "ArchSub")
	_sign(root, Transform3D(Basis(Vector3.UP, PI), Vector3(0, 6.65, 0)), Vector2(width - 1.0, 0.85), 0.4, "SCRAPLINE PLAZA", HubUI.CYAN.lerp(Color.WHITE, 0.3), 120, "ArchBack")
	for sx: float in [-1.0, 1.0]:
		var p := c + across * sx * width / 2
		_collide(Vector3(0.5, 3.0, 0.5), Vector3(p.x, 1.5, p.z))


## Neon hoops over the night market (no signs, so nothing to block).
func _build_strip_hoops() -> void:
	var cols := [Color(1.0, 0.32, 0.78), Color(0.3, 0.8, 1.0), Color(0.75, 0.4, 1.0)]
	var i := 0
	for x in [-33.8, -46.5]:
		var glow := BayKit.glow(cols[i % cols.size()], 2.4)
		for z in [-18.7, -5.3]:
			_inst("hoop_post", _cyl_mesh(0.1, 0.12, 6.0, 10), BayKit.steel(Color(0.22, 0.22, 0.25), 0.4), Transform3D(Basis(), Vector3(x, 3.0, z)))
			_collide(Vector3(0.3, 3.0, 0.3), Vector3(x, 1.5, z))
		# Arc: short glowing segments from post to post.
		var segs := 12
		for k in segs:
			var a0 := PI * float(k) / segs
			var a1 := PI * float(k + 1) / segs
			var p0 := Vector3(x, 6.0 + sin(a0) * 2.2, -12.0 - cos(a0) * 6.7)
			var p1 := Vector3(x, 6.0 + sin(a1) * 2.2, -12.0 - cos(a1) * 6.7)
			var mid := (p0 + p1) / 2
			var d := p1 - p0
			var b := Basis.looking_at(d.normalized(), Vector3.RIGHT if absf(d.normalized().dot(Vector3.UP)) > 0.95 else Vector3.UP)
			_inst("hoop_%d" % i, _box_mesh(Vector3(0.12, 0.12, 1.0)), glow, Transform3D(b.scaled(Vector3(1, 1, d.length())), mid))
		i += 1


## Strings of bulbs across Screen Square, hung from the blocks at 5.5 m.
func _build_string_lights() -> void:
	var bulb := _sphere_mesh(0.07)
	var cols := [Color(1.0, 0.85, 0.5), Color(1.0, 0.5, 0.4), Color(0.6, 0.85, 1.0)]
	var n := 0
	# North-south, from the blocks on the square's north side (z -62) to
	# those on its south side (z -44); none crosses the Ring TV screen.
	for x in [-13.5, -9.5, 8.6, 10.4]:
		var a := Vector3(x, 5.6, -62.0)
		var b := Vector3(x, 5.6, -44.0)
		var count := 18
		for k in count + 1:
			var u := float(k) / count
			var p := a.lerp(b, u) + Vector3(0, -sin(u * PI) * 1.1, 0)
			_inst("bulb_%d" % (n % 3), bulb, BayKit.glow(cols[n % 3], 2.6), Transform3D(Basis(), p))
			n += 1
		BayKit.cable(self, a, b, 1.1, 0.01, BayKit.rubber(), 8)
		for e in [a + Vector3(0, 0, -0.12), b + Vector3(0, 0, 0.12)]:
			BayKit.bx(self, Vector3(0.2, 0.2, 0.25), e, BayKit.steel())


# ---------------------------------------------------------- tinker yard
## Market Street's gathering spot: two picnic tables and a shared workbench
## (north side, off the walkway), with a SWAP & FIX chalkboard.
func _build_tinker_yard() -> void:
	var wood := BayKit.skin("wood", WOOD, 0.75)
	var steel := BayKit.steel(Color(0.25, 0.26, 0.28), 0.4)
	for x in [35.0, 44.0]:
		var o := Vector3(x, 0, -12.0)
		_picnic_table(o)
		_collide(Vector3(2.3, 0.9, 2.1), o + Vector3(0, 0.45, 0))
		# Something on each table: a cup, a part, a little bot head.
		BayKit.mi(self, _cyl_mesh(0.05, 0.04, 0.1), o + Vector3(-0.5, 0.85, 0.1), BayKit.painted(Color(0.85, 0.3, 0.2), 0.5))
		BayKit.bb(self, Vector3(0.3, 0.2, 0.25), o + Vector3(0.4, 0.9, -0.1), BayKit.steel(Color(0.5, 0.52, 0.55), 0.3), Vector3(0, 0.4, 0), 0.02)
	# Workbench with a vice, a tool rack and a lamp, against M1 between the shops.
	var wb := Vector3(39.5, 0, -14.3)
	var top := Finish.new()
	for i in 4:
		top.box(Vector3(3.0, 0.1, 0.217), wb + Vector3(0, 0.92, (i - 1.5) * 0.225), WOOD.darkened(0.06 * (i % 2)), Vector3.ZERO, "wood")
	top.build(self, "WorkbenchTop")
	for sx in [-1.35, 1.35]:
		BayKit.bx(self, Vector3(0.1, 0.92, 0.8), wb + Vector3(sx, 0.46, 0), steel)
	BayKit.bx(self, Vector3(2.8, 0.06, 0.7), wb + Vector3(0, 0.3, 0), steel)
	BayKit.bb(self, Vector3(0.25, 0.2, 0.3), wb + Vector3(1.1, 1.07, 0.1), BayKit.painted(Color(0.2, 0.35, 0.6), 0.5), Vector3.ZERO, 0.02)
	BayKit.bx(self, Vector3(2.6, 1.0, 0.05), wb + Vector3(0, 1.75, -0.38), BayKit.painted(Color(0.18, 0.2, 0.17), 0.8))
	for i in 7:
		BayKit.bx(self, Vector3(0.05, 0.35, 0.04), wb + Vector3(-1.0 + i * 0.33, 1.75, -0.33), BayKit.steel(Color(0.6, 0.6, 0.62), 0.3))
	_collide(Vector3(3.1, 1.1, 1.0), wb + Vector3(0, 0.55, 0))
	# Chalkboard over the bench, facing the street.
	var cb := Node3D.new()
	cb.name = "SwapBoard"
	cb.position = Vector3(39.5, 0, -14.95)
	add_child(cb)
	BayKit.bx(cb, Vector3(2.4, 0.8, 0.05), Vector3(0, 2.75, 0.03), BayKit.painted(Color(0.08, 0.11, 0.09), 0.95))
	BayKit.bx(cb, Vector3(2.5, 0.06, 0.08), Vector3(0, 3.17, 0.04), wood)
	_sign(cb, Transform3D(Basis(), Vector3(0, 2.75, 0.03)), Vector2(2.3, 0.7), 0.05, "SWAP & FIX\nBRING A PART, TAKE A PART", Color(0.92, 0.92, 0.85), 64, "SwapText", 0.003)


## Five boards on a welded tube frame, two boards a seat. Every board has its
## own grain, running along it.
func _picnic_table(o: Vector3) -> void:
	var f := Finish.new()
	var iron := Color(0.19, 0.2, 0.22)
	for i in 5:
		f.box(Vector3(2.2, 0.045, 0.168), o + Vector3(0, 0.777, (i - 2) * 0.181), WOOD.darkened(0.05 * ((i * 2) % 5) / 2.0), Vector3.ZERO, "wood")
	for sz in [-1, 1]:
		for i in 2:
			f.box(Vector3(2.2, 0.045, 0.165), o + Vector3(0, 0.457, sz * 0.85 + (i - 0.5) * 0.178), WOOD.darkened(0.04 + 0.05 * i), Vector3.ZERO, "wood")
	for sx in [-0.78, 0.78]:
		for sz in [-1, 1]:
			f.beam(o + Vector3(sx, 0.02, sz * 0.72), o + Vector3(sx, 0.75, sz * 0.27), 0.055, iron, "paint")
			f.box(Vector3(0.075, 0.022, 0.15), o + Vector3(sx, 0.011, sz * 0.73), iron)
		f.box(Vector3(0.055, 0.05, 2.04), o + Vector3(sx, 0.41, 0), iron)
		f.box(Vector3(0.055, 0.05, 0.86), o + Vector3(sx, 0.73, 0), iron)
		for z in [-0.94, -0.76, -0.36, -0.18, 0.0, 0.18, 0.36, 0.76, 0.94]:
			f.cyl(0.013, 0.008, o + Vector3(sx, 0.482 if absf(z) > 0.5 else 0.802, z), Color(0.6, 0.62, 0.65))
	f.beam(o + Vector3(-0.78, 0.4, 0), o + Vector3(0.78, 0.4, 0), 0.045, iron, "paint")
	f.build(self, "PicnicTable").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


## A food truck parked on Market Street's south side, hatch to the street.
func _build_food_truck() -> void:
	var root := Node3D.new()
	root.name = "FoodTruck"
	root.position = Vector3(38.0, 0, -2.9)
	add_child(root)
	var body_m := BayKit.painted(Color(0.85, 0.55, 0.15), 0.45)
	BayKit.bb(root, Vector3(4.2, 2.3, 2.1), Vector3(-0.4, 1.55, 0), body_m, Vector3.ZERO, 0.08)
	BayKit.bb(root, Vector3(1.3, 1.6, 2.0), Vector3(2.35, 1.2, 0), body_m, Vector3.ZERO, 0.08)
	BayKit.bx(root, Vector3(0.05, 0.8, 1.7), Vector3(3.0, 1.55, 0), BayKit.glass(Color(0.4, 0.6, 0.8, 0.5)))
	for wx in [-1.8, 1.0, 2.3]:
		for wz in [-1.0, 1.0]:
			BayKit.mi(root, _cyl_mesh(0.4, 0.4, 0.25, 14), Vector3(wx, 0.4, wz), BayKit.rubber(), Vector3(PI / 2, 0, 0))
	# Serving hatch on the street side (-Z), lit, with a flap awning.
	BayKit.bx(root, Vector3(2.4, 1.0, 0.04), Vector3(-0.5, 1.75, -1.06), BayKit.glow(Color(1.0, 0.85, 0.6), 0.9))
	BayKit.bx(root, Vector3(2.6, 0.05, 0.9), Vector3(-0.5, 2.55, -1.45), body_m, Vector3(-0.35, 0, 0))
	BayKit.bx(root, Vector3(2.6, 0.06, 0.4), Vector3(-0.5, 1.22, -1.25), BayKit.steel(Color(0.6, 0.6, 0.62), 0.3))
	BayKit.bx(root, Vector3(3.2, 0.5, 0.04), Vector3(-0.4, 0.75, -1.07), BayKit.painted(Color(0.08, 0.08, 0.1), 0.6))
	var b := Transform3D(Basis(Vector3.UP, PI), Vector3(-0.4, 0.75, -1.07))
	_sign(root, b, Vector2(3.1, 0.42), 0.04, "GREASE TRUCK  -  HOT BOLTS", Color(1.0, 0.85, 0.4), 72, "TruckSign", 0.004)
	_collide(Vector3(5.6, 2.6, 2.2), Vector3(38.0 + 0.2, 1.3, -2.9))


# ---------------------------------------------------------------- Ring TV
## A big screen on a stage on the east side of Screen Square, showing a live
## feed from the Ring (LiveFeed renders a small camera view a few times a
## second, only while a pilot is close enough to watch) and the Ring's
## big-screen headline underneath. The front bench lets you sit and watch.
func _build_ring_tv() -> void:
	var root := Node3D.new()
	root.name = "RingTV"
	root.position = TV_POS
	root.rotation.y = -PI / 2        # local +Z (the screen face) looks west, over the benches
	add_child(root)
	var dark := BayKit.painted(Color(0.07, 0.07, 0.09), 0.5)
	var steel := BayKit.steel(Color(0.25, 0.26, 0.29), 0.4)
	# Stage: a low deck in front of the screen with a hazard edge.
	var stage := BayKit.solid(root, Vector3(10.0, 0.6, 3.6), Vector3(0, 0.3, 1.7), BayKit.painted(Color(0.16, 0.15, 0.17), 0.8), 0.03)
	stage.name = "Stage"
	PublicWorks.square(self, root)
	Services.ring(self, root)
	BayKit.bx(root, Vector3(10.0, 0.08, 0.06), Vector3(0, 0.62, 3.5), BayKit.hazard())
	for sx in [-1.0, 1.0]:
		BayKit.bb(root, Vector3(0.5, TV_Y + TV_SIZE.y + 1.4, 0.5), Vector3(sx * (TV_SIZE.x / 2 + 0.45), (TV_Y + TV_SIZE.y + 1.4) / 2, -0.35), steel, Vector3.ZERO, 0.03)
		# Speaker stacks on the stage corners.
		BayKit.bb(root, Vector3(0.8, 1.4, 0.7), Vector3(sx * 4.3, 1.3, 2.6), dark, Vector3.ZERO, 0.03)
		BayKit.mi(root, _cyl_mesh(0.25, 0.25, 0.04, 16), Vector3(sx * 4.3, 1.5, 2.97), BayKit.rubber(), Vector3(PI / 2, 0, 0))
	BayKit.bb(root, Vector3(TV_SIZE.x + 0.4, TV_SIZE.y + 0.4, 0.3), Vector3(0, TV_Y + TV_SIZE.y / 2, -0.2), dark, Vector3.ZERO, 0.03)
	var rim := BayKit.glow(Color(1.0, 0.3, 0.24), 2.0)
	for y in [TV_Y - 0.17, TV_Y + TV_SIZE.y + 0.17]:
		BayKit.bx(root, Vector3(TV_SIZE.x + 0.4, 0.05, 0.05), Vector3(0, y, -0.03), rim)
	tv = LiveFeed.new()
	tv.name = "Feed"
	root.add_child(tv)
	tv.call("build", hub, TV_SIZE, Vector3(0, TV_Y + TV_SIZE.y / 2, -0.04))
	# Header over the screen and the headline ticker under it.
	BayKit.bx(root, Vector3(TV_SIZE.x, 0.8, 0.12), Vector3(0, TV_Y + TV_SIZE.y + 0.75, -0.1), dark)
	_sign(root, Transform3D(Basis(), Vector3(0, TV_Y + TV_SIZE.y + 0.75, -0.1)), Vector2(TV_SIZE.x - 0.2, 0.7), 0.12, "RING TV  -  LIVE FROM THE RING", Color(1.0, 0.85, 0.8), 120, "TvTitle")
	BayKit.bx(root, Vector3(TV_SIZE.x, 0.62, 0.1), Vector3(0, TV_Y - 0.62, -0.1), BayKit.painted(Color(0.03, 0.03, 0.05), 0.3))
	var ticker := _sign(root, Transform3D(Basis(), Vector3(0, TV_Y - 0.62, -0.1)), Vector2(TV_SIZE.x - 0.3, 0.5), 0.1, "THE RING  -  RANKED FIGHTS NIGHTLY", Color(1.0, 0.9, 0.4), 72, "TvTicker")
	tv.set("ticker", ticker)
	var l := Hub.light(root, Vector3(0, TV_Y + 1.5, 3.0), Color(0.75, 0.8, 1.0), 1.2, 9.0)
	l.shadow_enabled = false
	lights.append(l)
	# Sit on the front-row bench to watch (camera settles on the screen).
	tv_it = HubInteractable.make("Sit and watch Ring TV", watch_tv, 1.6)
	tv_it.position = Vector3(-6.7, 1.0, -53.0)    # by the front row, off the Ring Road walkway
	add_child(tv_it)


func tv_view() -> Transform3D:
	var root := tv.get_parent() as Node3D
	return Hub.view(root.to_global(Vector3(0, TV_Y + TV_SIZE.y / 2 - 0.3, 10.5)), root.to_global(Vector3(0, TV_Y + TV_SIZE.y / 2, 0)))


func watch_tv() -> void:
	if hub == null:
		return
	tv.set("watching", true)
	hub.focus_view(self, tv_view(), "Watching Ring TV     Esc: get up", func() -> void: tv.set("watching", false), 1.0)


# ------------------------------------------------------------ notice wall
## The commons notice wall: a cork board of community notices on the south
## face of block E3, beside the Plaza Events board. Out of every walkway;
## E reads it (camera pans onto the posters).
const NOTICES := [
	["LOST: one (1) spanner bot.\nAnswers to CLANK.\nAsk at the Tool Library.", Color(0.95, 0.9, 0.7)],
	["CHOIR NIGHT\nKaraoke Box, every 3rd shift.\nNo welding during songs.", Color(0.75, 0.9, 1.0)],
	["SPARE ROOMS\nPilot Hostel, Neon Strip.\nClean bunks, loud neighbours.", Color(1.0, 0.8, 0.85)],
	["RING TV\nWatch the fights live in\nScreen Square, Ring Road.", Color(1.0, 0.75, 0.65)],
	["SWAP & FIX\nMarket Street tinker yard.\nBring a part, take a part.", Color(0.8, 1.0, 0.75)],
	["PIPES ARE FASTER\nCapsule stops in every\ndistrict. Ride, don't run.", Color(0.7, 1.0, 1.0)],
]


func _build_notice_wall() -> void:
	notice = Node3D.new()
	notice.name = "NoticeWall"
	notice.position = NOTICE_POS
	add_child(notice)      # yaw 0: local +Z (the face) looks south over the Plaza
	var cork := BayKit.painted(Color(0.5, 0.36, 0.22), 0.95)
	var wood := BayKit.skin("wood", WOOD.darkened(0.3), 0.7)
	BayKit.bx(notice, Vector3(NOTICE_W, 1.7, 0.06), Vector3(0, 1.75, 0.03), cork)
	for y in [0.88, 2.62]:
		BayKit.bx(notice, Vector3(NOTICE_W + 0.12, 0.08, 0.1), Vector3(0, y, 0.05), wood)
	for x in [-NOTICE_W / 2 - 0.02, NOTICE_W / 2 + 0.02]:
		BayKit.bx(notice, Vector3(0.08, 1.82, 0.1), Vector3(x, 1.75, 0.05), wood)
	BayKit.bx(notice, Vector3(NOTICE_W + 0.1, 0.5, 0.08), Vector3(0, 3.0, 0.04), BayKit.painted(Color(0.08, 0.09, 0.12), 0.6))
	_sign(notice, Transform3D(Basis(), Vector3(0, 3.0, 0.04)), Vector2(NOTICE_W - 0.1, 0.44), 0.08, "COMMUNITY NOTICES", Color(1.0, 0.92, 0.75), 96, "NoticeTitle", 0.004)
	BayKit.bx(notice, Vector3(NOTICE_W - 0.2, 0.03, 0.04), Vector3(0, 3.3, 0.1), BayKit.glow(Color(1.0, 0.9, 0.7), 2.0))
	var cols := 3
	for i in NOTICES.size():
		var cx := -NOTICE_W / 2 + 0.66 + (i % cols) * 1.29
		var cy := 2.15 - (i / cols) * 0.8
		var paper := BayKit.painted(NOTICES[i][1], 0.95)
		var tilt := _rng.randf_range(-0.05, 0.05)
		BayKit.bx(notice, Vector3(1.15, 0.68, 0.006), Vector3(cx, cy, 0.064), paper, Vector3(0, 0, tilt))
		BayKit.mi(notice, _sphere_mesh(0.022), Vector3(cx, cy + 0.3, 0.07), BayKit.glow(Color(1.0, 0.3, 0.25), 0.8))
		var l := SignKit.on_board(notice, Transform3D(Basis(Vector3.BACK, tilt), Vector3(cx, cy - 0.02, 0.066)), Vector2(1.08, 0.56), 0.002, String(NOTICES[i][0]),
			{"font_size": 40, "pixel": 0.0018, "color": Color(0.12, 0.1, 0.08), "outline": 0, "name": "Notice%d" % i})
		l.set_meta("notice", true)
	notice_it = HubInteractable.make("Read the community notices", read_notices, 1.8)
	notice_it.position = Vector3(0, 1.0, 1.1)
	notice.add_child(notice_it)


func notice_view() -> Transform3D:
	return Hub.view(notice.to_global(Vector3(0, 1.85, 2.6)), notice.to_global(Vector3(0, 1.8, 0)))


func read_notices() -> void:
	if hub:
		hub.focus_view(self, notice_view(), "Community notices     Esc: leave", Callable(), 0.9)


# ----------------------------------------------------------------- crowds
## A small crowd per street, walking its lanes (separate from the Plaza
## crowd so each keeps to its own convex patch and never cuts a corner
## through a block).
const CROWDS := [
	{"id": "ring_road", "bounds": Rect2(-6.3, -83.0, 12.6, 60.0), "walkers": 3, "seed": 5200,
		"pts": [Vector2(-4.2, -25), Vector2(4.2, -30), Vector2(-4.0, -38), Vector2(4.4, -43), Vector2(-4.0, -66), Vector2(4.2, -70), Vector2(-1.0, -76), Vector2(4.5, -80.5), Vector2(1.5, -82.0)],
		"groups": []},
	{"id": "screen_square", "bounds": Rect2(-15.0, -61.0, 22.5, 16.0), "walkers": 2, "seed": 5300,
		"pts": [Vector2(-6.0, -46.0), Vector2(5.0, -47.0), Vector2(-6.2, -60.0), Vector2(5.5, -58.0), Vector2(-5.0, -53.0), Vector2(0.0, -53.0), Vector2(6.5, -50.0)],
		"groups": [Vector2(-12.5, -45.6), Vector2(5.2, -53.0)]},
	{"id": "neon_strip", "bounds": Rect2(-61.0, -15.8, 42.0, 8.8), "walkers": 4, "seed": 5400,
		"pts": [Vector2(-22, -12), Vector2(-28, -15), Vector2(-35, -14.8), Vector2(-41, -15), Vector2(-47, -14.8), Vector2(-56, -15), Vector2(-60, -11), Vector2(-50, -8.5), Vector2(-36, -8.6), Vector2(-26, -8.4)],
		"groups": [Vector2(-41.0, -8.4)]},
	{"id": "market_street", "bounds": Rect2(19.0, -14.0, 42.0, 9.8), "walkers": 3, "seed": 5500,
		"pts": [Vector2(22, -6), Vector2(28, -11), Vector2(33, -6), Vector2(40, -9.8), Vector2(47, -6), Vector2(52, -11.5), Vector2(58, -6), Vector2(60, -11)],
		"groups": [Vector2(27.5, -11.6)]},
]


func _build_crowds() -> void:
	for c in CROWDS:
		var crowd := PlazaCrowd.new()
		crowd.name = "Crowd_" + String(c["id"])
		crowd.hub = hub
		var wps: Array[Vector3] = []
		for p: Vector2 in c["pts"]:
			wps.append(Vector3(p.x, 0, p.y))
		crowd.waypoints = wps
		crowd.bounds = c["bounds"]
		crowd.keep_out = Rect2()
		add_child(crowd)
		crowds.append(crowd)
		var centers: Array[Vector3] = []
		for g: Vector2 in c["groups"]:
			centers.append(Vector3(g.x, 0, g.y))
		# Obstacles first, so walkers spawn clear of them.
		for b in BENCHES:
			crowd.add_obstacle(Vector3((b[0] as Vector2).x, 0, (b[0] as Vector2).y), 1.1)
		for p: Vector2 in PLANTERS:
			crowd.add_obstacle(Vector3(p.x, 0, p.y), 0.9)
		for p: Vector2 in BINS:
			crowd.add_obstacle(Vector3(p.x, 0, p.y), 0.4)
		for l in LAMPS:
			crowd.add_obstacle(Vector3((l[0] as Vector2).x, 0, (l[0] as Vector2).y), 0.3)
		for s in STALLS:
			crowd.add_obstacle(s["pos"], 1.8)
		crowd.add_obstacle(Vector3(35.0, 0, -12.0), 1.4)
		crowd.add_obstacle(Vector3(44.0, 0, -12.0), 1.4)
		crowd.spawn(int(c["walkers"]), centers, int(c["seed"]))


func npc_count() -> int:
	var n := stall_cooks.size()
	for c in crowds:
		n += (c as PlazaCrowd).npc_count()
	return n


## The VIP lounge (fame_hub, built earlier) stands in the casino forecourt.
func _register_obstacles() -> void:
	var fh := hub.module("fame_hub") if hub else null
	var lounge: Variant = fh.get("lounge") if fh else null
	if lounge != null:
		for c in crowds:
			lounge.call("add_obstacles", c)


# ---------------------------------------------------------------- animate
func _process(delta: float) -> void:
	_t += delta
	for ck in stall_cooks:
		var parts: Dictionary = ck["parts"]
		var ph := float(ck["phase"])
		var arm := parts.get("arm_r") as Node3D
		if arm:
			arm.rotation.x = -0.7 + sin(_t * 5.0 + ph) * 0.35
		var head := parts.get("head") as Node3D
		if head:
			head.rotation.y = sin(_t * 0.5 + ph) * 0.5
