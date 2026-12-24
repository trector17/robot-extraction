extends Node3D
## Vendor Row: a short pedestrian street running east from the Plaza, lined
## with six freestanding storefronts, three on each side, all facing the
## street. North side (west to east): Gearhead's Salvage (parts broker),
## Scrap Exchange, Job Board. South side: Rust Ramen, Threadbare
## Tailor (pilot cosmetics), Quartermaster (Red Yard supplies).
## Each shop is its own building (walls, roof shape, facade with sign,
## display windows and an open shop front) with 2 m alleys between them,
## fenced off at the back. A gateway, pavers, kerbs, planters with lamps
## and benches, and a billboard wall at the far end make up the street.
## Rules live in scripts/hub/vendors/vendor_logic.gd and cosmetics.gd.
## The broker, exchange, job board, ramen bar and tailor are in-world: walk
## up, press E and the camera settles on the counter (scripts/hub/vendors/
## broker_counter.gd, scrap_scale.gd, contract_wall.gd, ramen_bar.gd,
## fitting_room.gd). The quartermaster keeps its menu. Art comes from
## vendor_art.gd.
##
## Every shop is built in its own "shop space" (the node in shop_roots):
## +X runs from the street (facade at FRONT_X) into the shop (back wall at
## BACK_X), Z runs across the shop front (centre z = 0). The counter scripts
## use the same space, so they don't care where or which way a shop stands.

const Furniture := preload("res://scripts/hub/districts/street_furniture.gd")
const BrokerCounter := preload("res://scripts/hub/vendors/broker_counter.gd")
const ScrapScale := preload("res://scripts/hub/vendors/scrap_scale.gd")
const ContractWall := preload("res://scripts/hub/vendors/contract_wall.gd")
const RamenBar := preload("res://scripts/hub/vendors/ramen_bar.gd")
const FittingRoom := preload("res://scripts/hub/vendors/fitting_room.gd")
const A := preload("res://scripts/hub/vendors/vendor_art.gd")
const Services := preload("res://scripts/hub/vendors/stall_services.gd")
const PartModels := preload("res://scripts/hub/vendors/part_models.gd")

# Shop space (see above).
const FRONT_X := 31.0      # street face of the facade
const BACK_X := 40.0       # back wall
const COUNTER_X := 32.3
const KEEPER_X := 33.4
const USE_X := 30.4        # where the pilot stands to interact
const STALL_W := 4.0       # working width of the counters and shelves
const FACADE_T := 0.25     # facade wall thickness
const OPEN_H := 3.7        # top of the shop opening
const SILL_H := 0.75       # display window sill / top
const WIN_TOP := 2.9
## Awning hinge height: low enough that, from the street, an awning never
## hides the bottom of the shop sign above it.
const AWNING_Y := 3.0
const BULB_ENERGY := 0.74
# The street (module space; see shop_xform).
const STREET_Z := -18.0
const STREET_HALF := 3.0   # facades stand 3 m either side of the centre line
const STREET_X0 := 19.4
const STREET_X1 := 45.9
const WALK_HALF := 1.8     # roadway half-width; sidewalks run from here to the facades
const GREET_R := 4.5
## side: -1 = north row (facing south), 1 = south row (facing north).
## x: centre of the frontage, w: width, h: wall height, set: setback from
## the street line, open: width of the shop opening.
const SHOPS := [
	{"key": "broker", "name": "GEARHEAD'S SALVAGE", "color": Color(1.0, 0.6, 0.15), "awning": Color(0.75, 0.35, 0.1),
		"side": -1, "x": 24.3, "w": 6.6, "h": 4.8, "set": 0.0, "open": 3.4, "roof": "gable", "wall": "corrugated",
		"wall_col": Color(0.66, 0.42, 0.26), "trim": Color(0.13, 0.12, 0.12), "front": "canopy", "blade": "PARTS"},
	{"key": "exchange", "name": "SCRAP EXCHANGE", "color": Color(0.45, 1.0, 0.55), "awning": Color(0.2, 0.5, 0.3),
		"side": -1, "x": 32.7, "w": 6.2, "h": 4.6, "set": 0.35, "open": 3.4, "roof": "barrel", "wall": "plate",
		"wall_col": Color(0.42, 0.56, 0.46), "trim": Color(0.8, 0.8, 0.74), "front": "canvas", "blade": "SCRAP"},
	{"key": "board", "name": "JOB BOARD", "color": Color(0.4, 0.95, 1.0), "awning": Color(0.15, 0.35, 0.5),
		"side": -1, "x": 41.3, "w": 7.0, "h": 5.0, "set": 0.0, "open": 4.0, "roof": "false_front", "wall": "brick",
		"wall_col": Color(0.55, 0.6, 0.72), "trim": Color(0.88, 0.85, 0.76), "front": "hood", "blade": "JOBS"},
	{"key": "tailor", "name": "THREADBARE TAILOR", "color": Color(1.0, 0.45, 0.85), "awning": Color(0.55, 0.2, 0.5),
		"side": 1, "x": 32.4, "w": 6.4, "h": 4.9, "set": 0.0, "open": 3.4, "roof": "mansard", "wall": "stucco",
		"wall_col": Color(0.92, 0.68, 0.78), "trim": Color(0.96, 0.94, 0.9), "front": "canvas", "blade": "STYLE"},
	{"key": "ramen", "name": "RUST RAMEN", "color": Color(1.0, 0.3, 0.25), "awning": Color(0.6, 0.12, 0.1),
		"side": 1, "x": 24.1, "w": 6.2, "h": 4.6, "set": 0.3, "open": 3.6, "roof": "hip", "wall": "siding",
		"wall_col": Color(0.72, 0.2, 0.15), "trim": Color(0.16, 0.1, 0.07), "front": "eave", "blade": "EAT"},
	{"key": "quartermaster", "name": "QUARTERMASTER", "color": Color(0.75, 0.9, 0.35), "awning": Color(0.3, 0.38, 0.18),
		"side": 1, "x": 40.9, "w": 6.6, "h": 4.6, "set": 0.45, "open": 3.4, "roof": "flat", "wall": "plate",
		"wall_col": Color(0.46, 0.5, 0.32), "trim": Color(0.22, 0.24, 0.16), "front": "canvas", "blade": "SUPPLY"},
]
const KEEPER_NAMES := {"broker": "Gearhead", "exchange": "Tally", "tailor": "Bobbin", "ramen": "Kenji", "quartermaster": "Sarge"}
const GREETINGS := {
	"broker": ["%s! Got spares? I've got Credits.", "Oi, %s. Fresh salvage on the shelf.", "Back again, %s? Come have a look."],
	"exchange": ["Scrap in, Credits out, %s.", "%s! The scale's calibrated. Mostly.", "Heavy pockets, %s? Bring 'em here."],
	"tailor": ["%s, darling, that jacket is a cry for help.", "Looking sharp, %s. Could look sharper.", "Ooh, %s. New visors in."],
	"ramen": ["%s! Broth's hot.", "Hungry, %s? Sit, sit.", "Evening, %s. Usual?"],
	"quartermaster": ["%s. Red Yard supplies, no haggling.", "Pack spares, %s. Smart pilots do.", "Callsign %s. What do you need?"],
}

var hub: Hub
var interactables: Dictionary = {}   # shop key -> HubInteractable
var shop_roots: Dictionary = {}      # shop key -> Node3D (shop space, see top)
var keepers: Array = []              # [{key, root, parts, phase, action, action_t, idle, near, last_line}]
var keeper_by_key: Dictionary = {}
var broker: Node3D                   # in-world counters (see preloads)
var exchange: Node3D
var board: Node3D
var ramen: Node3D
var tailor: Node3D                   # fitting room (C93)
var neon: Array[Label3D] = []        # shop name signs first, in SHOPS order
var signs: Array = []                # [{label, box}] every sign board, for the fit test
var tags: Array[StandardMaterial3D] = []  # pulsing festoon bulbs
var blades: Array[Node3D] = []
var drone: Node3D
var drone_rotors: Array[Node3D] = []
var t: float = 0.0
var _cur: Node3D                     # shop being built
var _beacon: StandardMaterial3D
var _drone_from: Vector3
var _drone_to: Vector3
var _drone_leg: float = 0.0
var _drone_stop: int = 0
var _greet_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

# Panel state (quartermaster menu)
var _panel_body: VBoxContainer
var rank_board: Node3D               # Sarge's Fame rank list (Quartermaster)
var _panel_fill: Callable


func setup(p_hub: Hub) -> void:
	hub = p_hub
	_rng.seed = 4242
	var t := Time.get_ticks_usec()
	for i in SHOPS.size():
		_build_stall(i)
		hub._tick("vendors:stall_" + String(SHOPS[i]["key"]), t); t = Time.get_ticks_usec()
	_build_street()
	hub._tick("vendors:street", t); t = Time.get_ticks_usec()
	_build_drone()
	hub._tick("vendors:drone", t)


static func shop_index(key: String) -> int:
	for i in SHOPS.size():
		if String(SHOPS[i]["key"]) == key:
			return i
	return -1


## Transform of shop i's shop space in the module's own space (the old,
## compact layout; the module node is moved down Market Street by
## Hub.MODULE_SHIFT, so world = to_global() of this).
static func shop_xform(i: int) -> Transform3D:
	var s: Dictionary = SHOPS[i]
	var side := float(s["side"])
	var fz := STREET_Z + side * (STREET_HALF + float(s["set"]))
	var yaw := PI / 2 if side < 0.0 else -PI / 2
	return Transform3D(Basis(Vector3.UP, yaw), Vector3(float(s["x"]), 0, fz)) * Transform3D(Basis(), Vector3(-FRONT_X, 0, 0))


## Module-space footprint (x/z rectangle) of shop i's walls.
static func footprint(i: int) -> Rect2:
	var xf := shop_xform(i)
	var hw := float(SHOPS[i]["w"]) / 2
	var a := xf * Vector3(FRONT_X, 0, -hw)
	var b := xf * Vector3(BACK_X, 0, hw)
	return Rect2(Vector2(minf(a.x, b.x), minf(a.z, b.z)), Vector2(absf(a.x - b.x), absf(a.z - b.z)))


## Where the pilot stands to use a shop (world), `out` metres further out.
func use_point(key: String, out: float = 0.0) -> Vector3:
	var p := shop_xform(shop_index(key)) * Vector3(USE_X - out, 0, 0)
	return to_global(p) if is_inside_tree() else p + position


## Kept for old callers: the z of shop i's use point.
func stall_z(i: int) -> float:
	return use_point(String(SHOPS[i]["key"])).z


# ================================================================ building
## Label in shop space, readable from the street.
func _sign(text: String, pos: Vector3, color: Color, size: int, parent: Node3D = null) -> Label3D:
	var l := hub.add_sign(text, pos, color, size, parent if parent else _cur)
	l.rotation.y = -PI / 2
	return l


## Box with collision in the current shop, drawn with `mat`.
func _solid(size: Vector3, pos: Vector3, mat: Material, bevel: float = 0.0, parent: Node3D = null) -> StaticBody3D:
	var body := Hub.solid_box(parent if parent else _cur, size, pos, Color.WHITE)
	var mi := body.get_child(body.get_child_count() - 1) as MeshInstance3D
	if mi:
		if bevel > 0.0:
			mi.mesh = MeshKit.bevel_box(size, bevel)
		mi.material_override = mat
	return body


## Invisible collision box (benches, bins: the visible parts are detailed).
func _blocker(size: Vector3, pos: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	add_child(body)
	return body


## A sign board sized to its text: the text is first shrunk to fit `max_box`
## (width, height in metres), then the board is built around it with a
## frame, a bolt at each corner and an optional neon underline.
## `face` is the board's outward normal in its parent's space.
func _board_sign(parent: Node3D, text: String, center: Vector3, face: Vector3, max_box: Vector2, col: Color,
		board_mat: Material, frame_mat: Material, size: int = 64, neon_line: bool = true) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.01
	l.modulate = col
	l.outline_size = 10
	l.outline_modulate = Color(0, 0, 0, 0.75)
	A.fit(l, max_box - Vector2(0.24, 0.14))
	var ts := A.text_size(l)
	var bw := ts.x + 0.24
	var bh := ts.y + 0.14
	var root := Node3D.new()
	root.position = center
	parent.add_child(root)
	# Root's -Z faces `face` (labels read from -Z... we rotate so text faces out).
	root.basis = Basis(Vector3.UP, atan2(face.x, face.z))
	A.bbox(root, Vector3(bw + 0.08, bh + 0.08, 0.06), Vector3(0, 0, -0.01), frame_mat, 0.02)
	A.bbox(root, Vector3(bw, bh, 0.06), Vector3(0, 0, 0.015), board_mat, 0.012)
	var bolts: Array[Vector3] = []
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			bolts.append(Vector3(sx * (bw / 2 - 0.05), sy * (bh / 2 - 0.05), 0.047))
	A.rivets(root, bolts, Vector3.BACK, 0.012)
	if neon_line:
		A.cyl(root, 0.012, bw - 0.16, Vector3(0, -bh / 2 + 0.035, 0.06), A.glow(col, 2.4), Vector3(0, 0, PI / 2), 8)
	l.position = Vector3(0, 0.0, 0.05)
	root.add_child(l)
	signs.append({"label": l, "box": Vector2(bw, bh)})
	return l


func _wall_mat(shop: Dictionary) -> StandardMaterial3D:
	var c: Color = shop["wall_col"]
	match String(shop["wall"]):
		"brick":
			return A.brick(c)
		"stucco":
			return A.stucco(c)
		"siding":
			return A.siding(c)
	return A.plate(c)


func _build_stall(i: int) -> void:
	var shop: Dictionary = SHOPS[i]
	var key: String = shop["key"]
	var col: Color = shop["color"]
	_cur = Node3D.new()
	_cur.name = "Shop_" + key
	_cur.transform = shop_xform(i)
	add_child(_cur)
	shop_roots[key] = _cur

	_build_shell(shop)
	Services.build(_cur, shop, FRONT_X, BACK_X)
	_build_facade(shop)
	_build_roof(shop)
	match String(shop["front"]):
		"canvas":
			_build_awning(float(shop["open"]) + 0.3, shop["awning"])
			_build_bulbs(float(shop["open"]) + 0.3, col)
		"canopy":
			_build_canopy(shop)
			_build_bulbs(float(shop["open"]) + 0.3, col)
		"eave":
			_build_eave(shop)
		"hood":
			_build_hood(shop)
	_build_blade(shop)
	for s: float in [-1.0, 1.0]:
		_build_window(shop, s)
	if key == "broker" or key == "ramen":
		_build_side_ad(shop)

	var tint := col.lerp(Color.WHITE, 0.5 if key == "ramen" else 0.35)
	var lamp := Hub.light(_cur, Vector3(FRONT_X + 1.6, OPEN_H - 0.3, 0), tint, 2.4 if key == "ramen" else 1.8, 7.5)
	lamp.shadow_enabled = false
	lamp.light_specular = 0.11
	if key == "board":
		# Keep the cyan fascia but light the ink and cork in neutral white.
		lamp.light_color = Color("ffecd6")
		lamp.light_energy = 1.25
		lamp.light_specular = 0.08

	var prompt := ""
	var counter := Node3D.new()
	match key:
		"broker":
			_build_counter(col)
			_build_keeper(key, 101, col, "tap")
			_build_back_shelves()
			counter.set_script(BrokerCounter)
			broker = counter
			prompt = "Buy parts; sell parts, valuables & sets at Gearhead's"
		"exchange":
			_build_counter(col)
			_build_keeper(key, 202, col, "wipe")
			_build_exchange_goods()
			counter.set_script(ScrapScale)
			exchange = counter
			prompt = "Trade Scrap at the Scrap Exchange"
		"board":
			_build_board_office()
			counter.set_script(ContractWall)
			board = counter
			prompt = "Check the Job Board (take up to 2 jobs)"
		"tailor":
			_build_counter(col)
			_build_keeper(key, 303, col, "wipe")
			_build_tailor_goods()
			counter.set_script(FittingRoom)
			tailor = counter
			prompt = "Try things on at the Threadbare Tailor"
		"ramen":
			_build_counter(col, true)
			_build_keeper(key, 404, col, "stir")
			counter.set_script(RamenBar)
			ramen = counter
			prompt = "Order at Rust Ramen (%d Cr)" % VendorLogic.ramen_price()
		"quartermaster":
			_build_counter(col)
			_build_keeper(key, 505, col, "tap")
			_build_quartermaster_goods()
			prompt = "Requisition at the Quartermaster"
	if counter.get_script() != null:
		counter.name = key.capitalize() + "Counter"
		_cur.add_child(counter)
		counter.call("init", self, keeper_by_key.get(key, {}))
		counter.call("build")
	else:
		counter.free()
	var it := HubInteractable.make(prompt, Callable(self, "open_" + key), 2.2)
	it.position = Vector3(USE_X, 0, 0)
	_cur.add_child(it)
	interactables[key] = it


## Floor, side and back walls, ceiling, a plinth course and corner trims.
func _build_shell(shop: Dictionary) -> void:
	var w := float(shop["w"])
	var h := float(shop["h"])
	var hw := w / 2
	var depth := BACK_X - FRONT_X
	var xc := (FRONT_X + BACK_X) / 2
	var col: Color = shop["color"]
	var wm := _wall_mat(shop)
	var trim := A.painted(shop["trim"], 0.45)
	var kind := String(shop["wall"])
	# Floor: steel tread in the workshops, planks in the tailor and ramen bar.
	var floor_m: Material = A.tread(Color(0.32, 0.31, 0.32).lerp(col, 0.04))
	if kind == "stucco" or kind == "siding":
		floor_m = A.wood(Color(0.42, 0.3, 0.2) if kind == "siding" else Color(0.55, 0.42, 0.34), 0.5, 1.2)
	elif kind == "brick":
		floor_m = A.pavers(Color(0.5, 0.48, 0.46), 1.6)
	A.mi(_cur, A.box_mesh(Vector3(depth, 0.04, w - 0.1)), Vector3(xc, 0.03, 0), floor_m)
	# Walls (collision) and the ceiling.
	_solid(Vector3(0.25, h, w), Vector3(BACK_X - 0.125, h / 2, 0), wm)
	for s: float in [-1.0, 1.0]:
		_solid(Vector3(depth, h, 0.25), Vector3(xc, h / 2, s * (hw - 0.125)), wm)
		# Plinth course along the outside of the side wall, corner trims.
		A.bbox(_cur, Vector3(depth, 0.35, 0.05), Vector3(xc, 0.175, s * (hw + 0.02)), trim, 0.01)
		A.bbox(_cur, Vector3(0.18, h, 0.18), Vector3(BACK_X - 0.05, h / 2, s * (hw - 0.05)), trim, 0.02)
	A.bbox(_cur, Vector3(0.05, 0.35, w), Vector3(BACK_X + 0.02, 0.175, 0), trim, 0.01)
	A.mi(_cur, A.box_mesh(Vector3(depth, 0.08, w)), Vector3(xc, h - 0.04, 0), A.painted(Color(0.09, 0.09, 0.1), 0.6))
	# Ceiling beams inside.
	for k in 4:
		A.bbox(_cur, Vector3(0.14, 0.2, w - 0.5), Vector3(FRONT_X + 1.2 + k * 2.2, h - 0.18, 0), A.painted(Color(0.16, 0.15, 0.15), 0.5), 0.02)
	if kind == "corrugated" or kind == "plate":
		# Corrugated lining inside, and (for the salvage yard) sheets outside.
		var lining := A.corrugated(Color(0.42, 0.42, 0.46).lerp(col, 0.12))
		var back := A.mi(_cur, A.corrugated_mesh(Vector2(w - 0.6, h - 0.2), int(w * 4), 0.03), Vector3(BACK_X - 0.27, h / 2, 0), lining)
		back.basis = Basis(Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0))
		for s: float in [-1.0, 1.0]:
			A.slab(_cur, A.corrugated_mesh(Vector2(depth - 0.6, h - 0.2), 30, 0.025), Vector3(xc + 0.2, h / 2, s * (hw - 0.27)), Vector3.RIGHT, Vector3(0, s, 0), lining)
	if kind == "siding":
		# Warm pale timber lining the side walls of the ramen bar (the back
		# wall keeps its menu board).
		var lin := A.wood(Color(0.8, 0.62, 0.42), 0.5, 1.0)
		for s: float in [-1.0, 1.0]:
			A.bbox(_cur, Vector3(depth - 0.6, h - 0.3, 0.03), Vector3(xc + 0.2, h / 2, s * (hw - 0.27)), lin, 0.005)
	if kind == "corrugated":
		var sheet := A.corrugated(shop["wall_col"])
		for s: float in [-1.0, 1.0]:
			A.slab(_cur, A.corrugated_mesh(Vector2(depth - 0.3, h - 0.45), 34, 0.035), Vector3(xc - 0.05, h / 2 + 0.17, s * (hw + 0.035)), Vector3.RIGHT, Vector3(0, -s, 0), sheet)
		var bs := A.mi(_cur, A.corrugated_mesh(Vector2(w - 0.3, h - 0.45), int(w * 5), 0.035), Vector3(BACK_X + 0.035, h / 2 + 0.17, 0), sheet)
		bs.basis = Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))
	# A drain pipe down one back corner.
	var pipe_m := A.metal(Color(0.45, 0.45, 0.47), 0.4)
	A.cyl(_cur, 0.05, h, Vector3(BACK_X - 0.3, h / 2, hw + 0.08), pipe_m, Vector3.ZERO, 10)
	for k in 3:
		A.cyl(_cur, 0.065, 0.04, Vector3(BACK_X - 0.3, 0.8 + k * 1.4, hw + 0.08), A.painted(Color(0.12, 0.12, 0.13), 0.5), Vector3.ZERO, 10)


## The street face: corner pilasters, piers either side of the opening,
## display windows with sills and frames, a header with the shop's sign,
## a string course and a cornice.
func _build_facade(shop: Dictionary) -> void:
	var w := float(shop["w"])
	var h := float(shop["h"])
	var o := float(shop["open"])
	var hw := w / 2
	var col: Color = shop["color"]
	var wm := _wall_mat(shop)
	var trim_c: Color = shop["trim"]
	var trim := A.painted(trim_c, 0.4)
	var fx := FRONT_X + FACADE_T / 2
	# Header over the opening.
	_solid(Vector3(FACADE_T, h - OPEN_H, o + 0.02), Vector3(fx, (h + OPEN_H) / 2, 0), wm)
	for s: float in [-1.0, 1.0]:
		# Pier beside the opening, corner pilaster.
		_solid(Vector3(FACADE_T, h, 0.25), Vector3(fx, h / 2, s * (o / 2 + 0.125)), wm)
		_solid(Vector3(FACADE_T + 0.1, h + 0.05, 0.3), Vector3(fx - 0.05, (h + 0.05) / 2, s * (hw - 0.15)), trim, 0.025)
		A.bbox(_cur, Vector3(FACADE_T + 0.16, 0.4, 0.36), Vector3(fx - 0.06, 0.2, s * (hw - 0.15)), trim, 0.02)
		# Window bay: sill wall, glass, lintel wall.
		var z0 := o / 2 + 0.25
		var z1 := hw - 0.3
		var ww := z1 - z0
		var zc := s * (z0 + z1) / 2
		_solid(Vector3(FACADE_T, SILL_H, ww), Vector3(fx, SILL_H / 2, zc), wm)
		_solid(Vector3(FACADE_T, h - WIN_TOP, ww), Vector3(fx, (h + WIN_TOP) / 2, zc), wm)
		_solid(Vector3(0.03, WIN_TOP - SILL_H, ww), Vector3(fx, (WIN_TOP + SILL_H) / 2, zc), A.display_glass())
		# Frame, projecting sill, transom bar and (wide windows) a mullion.
		A.bbox(_cur, Vector3(0.16, 0.06, ww + 0.16), Vector3(FRONT_X - 0.04, SILL_H - 0.02, zc), trim, 0.015)
		A.bbox(_cur, Vector3(0.08, 0.07, ww + 0.1), Vector3(FRONT_X + 0.0, WIN_TOP + 0.02, zc), trim, 0.012)
		for e: float in [-1.0, 1.0]:
			A.bbox(_cur, Vector3(0.08, WIN_TOP - SILL_H, 0.06), Vector3(FRONT_X + 0.0, (WIN_TOP + SILL_H) / 2, zc + e * (ww / 2 - 0.01)), trim, 0.012)
		A.bbox(_cur, Vector3(0.06, 0.04, ww), Vector3(FRONT_X + 0.08, 2.4, zc), trim, 0.01)
		if ww > 0.9:
			# The Quartermaster's original divider is hidden with the
			# imported rack. Elsewhere divide only the upper transom.
			var low := SILL_H if shop.key == "quartermaster" else 2.4
			var high := 2.4 if shop.key == "quartermaster" else WIN_TOP
			A.bbox(_cur, Vector3(0.06, high - low, 0.04), Vector3(FRONT_X + 0.08, (high + low) / 2, zc), trim, 0.01)
		# Trim around the opening.
		A.bbox(_cur, Vector3(0.06, OPEN_H, 0.08), Vector3(FRONT_X - 0.02, OPEN_H / 2, s * (o / 2 + 0.03)), trim, 0.012)
	A.bbox(_cur, Vector3(0.06, 0.08, o + 0.14), Vector3(FRONT_X - 0.02, OPEN_H - 0.03, 0), trim, 0.012)
	# Threshold step.
	A.bbox(_cur, Vector3(0.4, 0.06, o), Vector3(FRONT_X + 0.1, 0.03, 0), A.metal(Color(0.5, 0.48, 0.44), 0.45), 0.01)
	# String course under the sign band and a cornice on top.
	A.bbox(_cur, Vector3(0.12, 0.08, w + 0.04), Vector3(FRONT_X - 0.04, OPEN_H + 0.04, 0), trim, 0.015)
	A.bbox(_cur, Vector3(0.36, 0.16, w + 0.24), Vector3(FRONT_X - 0.06, h - 0.02, 0), trim, 0.03)
	A.bbox(_cur, Vector3(0.24, 0.07, w + 0.1), Vector3(FRONT_X - 0.0, h - 0.14, 0), trim, 0.015)
	# Name sign on the header, sized to its text.
	# Kept below the cornice and stood proud of the wall, so the cornice
	# never hides the top of the letters from the street below.
	var band := Vector2(minf(w - 0.9, o + 1.6), h - OPEN_H - 0.4)
	var board_m := A.painted(Color(0.07, 0.07, 0.08), 0.45)
	var name := String(shop["name"])
	var key := String(shop["key"])
	if key == "board":
		name = "JOBS POSTED DAILY"   # the big name goes on the false front
	elif key == "tailor":
		board_m = A.painted(Color(0.2, 0.08, 0.16), 0.35)
	elif key == "ramen":
		board_m = A.wood(Color(0.35, 0.08, 0.05), 0.85, 1.0)
	var l := _board_sign(_cur, name, Vector3(FRONT_X - 0.2, OPEN_H + 0.12 + band.y / 2, 0), Vector3.LEFT, band, col, board_m, trim, 64)
	for s2: float in [-1.0, 1.0]:
		A.bbox(_cur, Vector3(0.18, 0.06, 0.06), Vector3(FRONT_X - 0.1, OPEN_H + 0.12 + band.y / 2, s2 * minf(band.x / 2 - 0.3, 1.2)), A.painted(Color(0.1, 0.1, 0.1), 0.5), 0.01)
	if key != "board":
		neon.append(l)


## Shop-specific roof.
func _build_roof(shop: Dictionary) -> void:
	var w := float(shop["w"])
	var h := float(shop["h"])
	var hw := w / 2
	var depth := BACK_X - FRONT_X
	var xc := (FRONT_X + BACK_X) / 2
	var wm := _wall_mat(shop)
	var trim := A.painted(shop["trim"], 0.4)
	match String(shop["roof"]):
		"gable":
			# Corrugated gable roof, gable end to the street with a round vent.
			var r := 1.5
			var ov := 0.3
			var run := hw + ov
			var drop := r * ov / hw
			var slope_len := Vector2(run, r + drop).length()
			var roof_m := A.corrugated(Color(0.85, 0.8, 0.75))
			for s: float in [-1.0, 1.0]:
				var d := Vector3(0, -(r + drop), s * run).normalized()
				A.slab(_cur, A.corrugated_mesh(Vector2(depth + 0.6, slope_len), 30, 0.035), Vector3(xc, h + r - (r + drop) / 2 + 0.04, s * run / 2), Vector3.RIGHT, d, roof_m)
				# Barge boards along the gable edge.
				var bb := A.slab(_cur, A.box_mesh(Vector3(0.06, 0.18, slope_len)), Vector3(FRONT_X - 0.31, h + r - (r + drop) / 2 - 0.05, s * run / 2), Vector3.RIGHT, d, trim)
				bb.name = "Barge"
			A.cyl(_cur, 0.07, depth + 0.7, Vector3(xc, h + r + 0.05, 0), A.metal(Color(0.5, 0.48, 0.45), 0.4), Vector3(0, 0, PI / 2), 10)
			for fxp: float in [FRONT_X + 0.125, BACK_X - 0.125]:
				var pm := PrismMesh.new()
				pm.size = Vector3(w, r, 0.25)
				A.mi(_cur, pm, Vector3(fxp, h + r / 2, 0), wm, Vector3(0, PI / 2, 0))
			# Round louvred vent in the front gable.
			A.cyl(_cur, 0.38, 0.06, Vector3(FRONT_X - 0.02, h + 0.55, 0), trim, Vector3(0, 0, PI / 2), 24)
			A.cyl(_cur, 0.31, 0.07, Vector3(FRONT_X - 0.03, h + 0.55, 0), A.painted(Color(0.05, 0.05, 0.05), 0.6), Vector3(0, 0, PI / 2), 24)
			for k in 5:
				A.bbox(_cur, Vector3(0.03, 0.035, 0.56 - absf(k - 2) * 0.1), Vector3(FRONT_X - 0.06, h + 0.31 + k * 0.12, 0), A.metal(Color(0.4, 0.4, 0.4), 0.4), 0.005)
		"barrel":
			# Quonset-style arched roof with a fan window in the front end.
			var r := 1.35
			var roof_m := A.corrugated(Color(0.78, 0.82, 0.8))
			A.mi(_cur, A.arch_mesh(w + 0.4, r, depth + 0.6, int(w * 6), 0.03), Vector3(xc, h, 0), roof_m)
			var cap_m := wm
			for fxp: float in [FRONT_X + 0.02, BACK_X - 0.02]:
				A.mi(_cur, A.arch_cap_mesh(w, r - 0.03, 28), Vector3(fxp, h, 0), cap_m)
			var glass := A.mi(_cur, A.arch_cap_mesh(w * 0.55, r * 0.6, 20), Vector3(FRONT_X - 0.01, h + 0.08, 0), A.glow(Color(0.9, 0.95, 0.75), 0.6))
			glass.name = "FanWindow"
			for k in 7:
				var a := PI * float(k) / 6.0
				A.rod(_cur, Vector3(FRONT_X - 0.03, h + 0.08, 0), Vector3(FRONT_X - 0.03, h + 0.08 + sin(a) * r * 0.6, -cos(a) * w * 0.275), 0.018, trim)
			A.cyl(_cur, 0.03, w * 0.55, Vector3(FRONT_X - 0.03, h + 0.08, 0), trim, Vector3(PI / 2, 0, 0), 8)
			# Roof vent turbine.
			A.cyl(_cur, 0.18, 0.3, Vector3(xc + 2.0, h + r + 0.1, 0), A.metal(Color(0.7, 0.7, 0.72), 0.3), Vector3.ZERO, 16)
			A.sphere(_cur, 0.2, Vector3(xc + 2.0, h + r + 0.3, 0), A.metal(Color(0.75, 0.75, 0.78), 0.3))
		"false_front":
			# Flat roof behind a tall stepped false front carrying the name.
			A.mi(_cur, A.box_mesh(Vector3(depth + 0.2, 0.15, w + 0.2)), Vector3(xc, h + 0.07, 0), A.painted(Color(0.2, 0.2, 0.22), 0.8))
			var pf := 1.5
			_solid(Vector3(0.3, pf, w + 0.1), Vector3(FRONT_X + 0.15, h + pf / 2, 0), wm)
			_solid(Vector3(0.3, 0.55, w * 0.46), Vector3(FRONT_X + 0.15, h + pf + 0.275, 0), wm)
			A.bbox(_cur, Vector3(0.42, 0.14, w + 0.3), Vector3(FRONT_X + 0.12, h + pf + 0.02, 0), trim, 0.03)
			A.bbox(_cur, Vector3(0.42, 0.14, w * 0.46 + 0.2), Vector3(FRONT_X + 0.12, h + pf + 0.57, 0), trim, 0.03)
			for s: float in [-1.0, 1.0]:
				A.bbox(_cur, Vector3(depth - 0.4, 0.45, 0.22), Vector3(xc + 0.2, h + 0.22, s * (hw - 0.1)), wm, 0.02)
				# Little brackets under the step.
				A.bbox(_cur, Vector3(0.2, 0.35, 0.1), Vector3(FRONT_X - 0.05, h + pf + 0.25, s * (w * 0.23 + 0.05)), trim, 0.02)
			# Rooftop AC box and vent pipes.
			A.bbox(_cur, Vector3(1.2, 0.8, 1.0), Vector3(BACK_X - 1.4, h + 0.55, -1.2), A.metal(Color(0.6, 0.62, 0.62), 0.45), 0.04)
			A.cyl(_cur, 0.33, 0.05, Vector3(BACK_X - 1.4, h + 0.97, -1.2), A.painted(Color(0.1, 0.1, 0.1), 0.6), Vector3.ZERO, 16)
			A.cyl(_cur, 0.08, 1.0, Vector3(BACK_X - 2.6, h + 0.6, 1.6), A.metal(Color(0.5, 0.5, 0.5), 0.4), Vector3.ZERO, 10)
			# The big name on the false front.
			var col: Color = shop["color"]
			var l := _board_sign(_cur, String(shop["name"]), Vector3(FRONT_X - 0.06, h + 0.78, 0), Vector3.LEFT, Vector2(w - 0.8, pf - 0.35), col,
				A.painted(Color(0.08, 0.12, 0.18), 0.4), trim, 72)
			neon.append(l)
		"hip":
			# Two-tier tiled hip roof with flared eaves and a finial.
			var tiles := A.shingles(Color(0.28, 0.24, 0.24))
			A.bbox(_cur, Vector3(depth + 0.7, 0.14, w + 0.7), Vector3(xc, h + 0.05, 0), A.wood(Color(0.2, 0.1, 0.06), 0.6), 0.03)
			var low := MeshInstance3D.new()
			low.mesh = A.cyl_mesh(0.62, 1.0, 1.0, 4)
			low.material_override = tiles
			low.basis = Basis.from_scale(Vector3((depth + 1.0) / 1.414, 1.0, (w + 1.0) / 1.414)) * Basis(Vector3.UP, PI / 4)
			low.position = Vector3(xc, h + 0.62, 0)
			_cur.add_child(low)
			A.bbox(_cur, Vector3((depth + 1.0) * 0.6, 0.5, (w + 1.0) * 0.6), Vector3(xc, h + 1.3, 0), A.siding(shop["wall_col"]), 0.02)
			var top := MeshInstance3D.new()
			top.mesh = A.cyl_mesh(0.0, 1.0, 1.0, 4)
			top.material_override = tiles
			top.basis = Basis.from_scale(Vector3((depth + 1.0) * 0.75 / 1.414, 0.9, (w + 1.0) * 0.75 / 1.414)) * Basis(Vector3.UP, PI / 4)
			top.position = Vector3(xc, h + 2.0, 0)
			_cur.add_child(top)
			A.sphere(_cur, 0.12, Vector3(xc, h + 2.5, 0), A.brass())
			A.cyl(_cur, 0.03, 0.3, Vector3(xc, h + 2.62, 0), A.brass(), Vector3.ZERO, 8)
			# Upturned eave tips at the corners.
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					var tip := A.mi(_cur, A.cyl_mesh(0.0, 0.08, 0.35, 8), Vector3(xc + sx * (depth + 1.0) / 2, h + 0.25, sz * (w + 1.0) / 2), A.wood(Color(0.2, 0.1, 0.06), 0.6))
					tip.rotation = Vector3(sz * 0.6, 0, -sx * 0.6)
		"mansard":
			# Slate mansard with two dormer windows and an iron cresting.
			var slate := A.shingles(Color(0.32, 0.3, 0.38))
			var rf := MeshInstance3D.new()
			rf.mesh = A.cyl_mesh(0.72, 1.0, 1.6, 4)
			rf.material_override = slate
			rf.basis = Basis.from_scale(Vector3((depth + 0.4) / 1.414, 1.0, (w + 0.4) / 1.414)) * Basis(Vector3.UP, PI / 4)
			rf.position = Vector3(xc, h + 0.8, 0)
			_cur.add_child(rf)
			A.mi(_cur, A.box_mesh(Vector3((depth + 0.4) * 0.72, 0.06, (w + 0.4) * 0.72)), Vector3(xc, h + 1.62, 0), A.painted(Color(0.2, 0.2, 0.24), 0.7))
			var iron := A.painted(Color(0.08, 0.08, 0.09), 0.4)
			var top_x0 := xc - (depth + 0.4) * 0.36
			A.cyl(_cur, 0.015, (w + 0.4) * 0.72, Vector3(top_x0, h + 1.9, 0), iron, Vector3(PI / 2, 0, 0), 6)
			for k in 13:
				var cz := -(w + 0.4) * 0.36 + k * (w + 0.4) * 0.72 / 12.0
				A.rod(_cur, Vector3(top_x0, h + 1.64, cz), Vector3(top_x0, h + 1.96, cz), 0.01, iron)
				A.sphere(_cur, 0.025, Vector3(top_x0, h + 1.98, cz), iron)
			for s: float in [-1.0, 1.0]:
				var dz := s * w * 0.25
				A.bbox(_cur, Vector3(0.9, 0.95, 0.85), Vector3(FRONT_X + 0.55, h + 0.6, dz), A.stucco(shop["wall_col"]), 0.02)
				var pm := PrismMesh.new()
				pm.size = Vector3(1.0, 0.4, 1.0)
				A.mi(_cur, pm, Vector3(FRONT_X + 0.55, h + 1.27, dz), slate, Vector3(0, PI / 2, 0))
				A.bbox(_cur, Vector3(0.05, 0.62, 0.58), Vector3(FRONT_X + 0.08, h + 0.58, dz), trim, 0.01)
				A.mi(_cur, A.box_mesh(Vector3(0.02, 0.52, 0.48)), Vector3(FRONT_X + 0.06, h + 0.58, dz), A.glow(Color(1.0, 0.82, 0.6), 0.9))
				A.mi(_cur, A.box_mesh(Vector3(0.03, 0.52, 0.03)), Vector3(FRONT_X + 0.045, h + 0.58, dz), trim)
		_:
			# "flat": parapet all round, sandbags, water tank, radio mast.
			var cap := A.painted(shop["trim"], 0.5)
			A.mi(_cur, A.box_mesh(Vector3(depth, 0.12, w)), Vector3(xc, h + 0.06, 0), A.painted(Color(0.18, 0.18, 0.18), 0.85))
			for s: float in [-1.0, 1.0]:
				A.bbox(_cur, Vector3(depth, 0.6, 0.22), Vector3(xc, h + 0.3, s * (hw - 0.11)), wm, 0.02)
				A.bbox(_cur, Vector3(depth + 0.1, 0.08, 0.3), Vector3(xc, h + 0.62, s * (hw - 0.11)), cap, 0.02)
			A.bbox(_cur, Vector3(0.22, 0.6, w), Vector3(BACK_X - 0.11, h + 0.3, 0), wm, 0.02)
			A.bbox(_cur, Vector3(0.25, 0.6, w), Vector3(FRONT_X + 0.12, h + 0.3, 0), wm, 0.02)
			A.bbox(_cur, Vector3(0.32, 0.08, w + 0.1), Vector3(FRONT_X + 0.12, h + 0.62, 0), cap, 0.02)
			var bag := A.awning(Color(0.55, 0.5, 0.36), Color(0.5, 0.45, 0.32), 2)
			var cm := CapsuleMesh.new()
			cm.radius = 0.16
			cm.height = 0.62
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = cm
			var n := int((w - 0.6) / 0.55)
			mm.instance_count = n * 2 - 1
			var idx := 0
			for row in 2:
				for k in n - row:
					var z := -(w - 0.6) / 2 + 0.3 + (k + row * 0.5) * 0.55
					var b := Basis(Vector3.RIGHT, PI / 2) * Basis.from_scale(Vector3(1.0, 1.0, 0.55))
					mm.set_instance_transform(idx, Transform3D(Basis(Vector3.UP, PI / 2) * b, Vector3(FRONT_X + 0.15, h + 0.75 + row * 0.16, z)))
					idx += 1
			mm.instance_count = idx
			var bags := MultiMeshInstance3D.new()
			bags.multimesh = mm
			bags.material_override = bag
			_cur.add_child(bags)
			# Water tank on legs.
			var tank := Vector3(BACK_X - 1.6, h, 1.3)
			var tank_m := A.metal(Color(0.5, 0.52, 0.44), 0.5)
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					A.rod(_cur, tank + Vector3(sx * 0.5, 0, sz * 0.5), tank + Vector3(sx * 0.42, 0.9, sz * 0.42), 0.035, A.painted(Color(0.15, 0.15, 0.15), 0.5))
			A.cyl(_cur, 0.7, 1.2, tank + Vector3(0, 1.5, 0), tank_m, Vector3.ZERO, 20)
			A.mi(_cur, A.cyl_mesh(0.0, 0.74, 0.35, 20), tank + Vector3(0, 2.27, 0), tank_m)
			for k in 3:
				A.mi(_cur, A.torus_mesh(0.69, 0.73), tank + Vector3(0, 1.05 + k * 0.45, 0), A.painted(Color(0.2, 0.2, 0.18), 0.5))
			# Radio mast with a blinking beacon.
			A.cyl(_cur, 0.035, 2.6, Vector3(BACK_X - 1.0, h + 1.3, -2.2), A.metal(Color(0.6, 0.6, 0.6), 0.35), Vector3.ZERO, 8)
			_beacon = A.glow(Color(1.0, 0.15, 0.1), 3.0).duplicate() as StandardMaterial3D
			A.sphere(_cur, 0.07, Vector3(BACK_X - 1.0, h + 2.65, -2.2), _beacon)
			for k in 3:
				A.rod(_cur, Vector3(BACK_X - 1.0, h + 0.6 + k * 0.6, -2.2), Vector3(BACK_X - 1.0 + 0.35, h + 0.6 + k * 0.6, -2.2), 0.012, A.metal(Color(0.6, 0.6, 0.6), 0.35))


## Display window contents: a lit plinth with shop goods and a window card.
func _build_window(shop: Dictionary, s: float) -> void:
	var key := String(shop["key"])
	var w := float(shop["w"])
	var o := float(shop["open"])
	var col: Color = shop["color"]
	var z0 := o / 2 + 0.25
	var z1 := w / 2 - 0.3
	var zc := s * (z0 + z1) / 2
	var ww := z1 - z0
	var px := FRONT_X + 0.62
	var top := SILL_H
	# Plinth with a cloth top, and a light strip under the lintel.
	A.bbox(_cur, Vector3(0.7, top, ww), Vector3(px, top / 2, zc), A.wood(Color(0.3, 0.2, 0.14), 0.6), 0.015)
	A.mi(_cur, A.box_mesh(Vector3(0.68, 0.012, ww - 0.04)), Vector3(px, top + 0.006, zc), A.plain(col.darkened(0.55), 0.95))
	A.mi(_cur, A.box_mesh(Vector3(0.04, 0.02, ww - 0.1)), Vector3(FRONT_X + 0.32, WIN_TOP - 0.05, zc), A.glow(Color(1.0, 0.9, 0.75), 0.72))
	# Back panel so the window reads as a vitrine.
	A.bbox(_cur, Vector3(0.04, WIN_TOP - top, ww), Vector3(FRONT_X + 1.0, (WIN_TOP + top) / 2, zc), A.painted(col.darkened(0.7), 0.6), 0.01)
	var y := top + 0.012
	var card := ""
	match key:
		"broker":
			var ids := ["scout_wheels", "scrap_rifle", "light_frame", "battery_core"]
			var m := PartModels.build(_cur, String(ids[(1 if s > 0 else 0) * 2]), 0.42)
			m.position = Vector3(px, y, zc - 0.15 * s)
			m.rotation.y = -PI / 2 + 0.5 * s
			var m2 := PartModels.build(_cur, String(ids[(1 if s > 0 else 0) * 2 + 1]), 0.3)
			m2.position = Vector3(px - 0.1, y, zc + 0.25 * s)
			m2.rotation.y = -PI / 2 - 0.4 * s
			card = "FRESH\nSALVAGE" if s < 0 else "WE BUY\nPARTS"
		"exchange":
			var ingot := A.metal(Color(0.72, 0.6, 0.45), 0.35, 0.8)
			for row in 3:
				for k in 3 - row:
					var b := A.bbox(_cur, Vector3(0.18, 0.08, 0.32), Vector3(px - 0.05, y + 0.04 + row * 0.08, zc + (k - (2 - row) / 2.0) * 0.2), ingot, 0.015)
					b.rotation.y = 0.05 * (k - 1)
			A.cyl(_cur, 0.1, 0.16, Vector3(px + 0.15, y + 0.08, zc + 0.3 * s), A.metal(Color(0.3, 0.3, 0.32), 0.3), Vector3.ZERO, 16)
			card = "WE BUY\nSCRAP" if s < 0 else "FAIR\nWEIGHT"
		"board":
			for k in 3:
				var p := A.mi(_cur, A.box_mesh(Vector3(0.01, 0.55, 0.38)), Vector3(FRONT_X + 0.96, 1.6 + (k % 2) * 0.2, zc + (k - 1) * 0.28), A.paper())
				p.rotation.x = (k - 1) * 0.08
			A.bbox(_cur, Vector3(0.3, 0.12, 0.4), Vector3(px, y + 0.06, zc), A.paper(), 0.005)
			card = "PILOTS\nWANTED" if s < 0 else "CASH\nJOBS"
		"tailor":
			# Dress form wearing a jacket, a hat stand with a headset.
			var jc: Color = HubState.JACKET_COLORS[5 if s < 0 else 6]
			A.cyl(_cur, 0.02, 0.9, Vector3(px, y + 0.45, zc), A.chrome(), Vector3.ZERO, 8)
			A.cyl(_cur, 0.15, 0.03, Vector3(px, y + 0.015, zc), A.chrome(), Vector3.ZERO, 16)
			var torso := A.mi(_cur, A.cyl_mesh(0.17, 0.13, 0.5, 16), Vector3(px, y + 1.1, zc), A.plain(jc, 0.7))
			torso.scale = Vector3(0.8, 1, 1)
			A.sphere(_cur, 0.06, Vector3(px, y + 1.4, zc), A.plain(Color(0.85, 0.82, 0.78), 0.5))
			card = "NEW\nSEASON" if s < 0 else "MADE\nTO FIT"
		"ramen":
			for k in 2:
				var b := RamenBar.make_bowl(_cur)
				b.position = Vector3(px - 0.05, y, zc + (k - 0.5) * 0.3)
				A.mi(b, A.cyl_mesh(0.1, 0.1, 0.01, 20), Vector3(0, 0.07, 0), A.plain(Color(0.75, 0.45, 0.2), 0.3))
				A.sphere(b, 0.03, Vector3(0.03, 0.085, 0.02), A.plain(Color(0.95, 0.9, 0.7), 0.4))
			card = "HOT\nBROTH" if s < 0 else "OPEN\nLATE"
		_:
			var olive := A.painted(Color(0.3, 0.36, 0.2), 0.55)
			A.bbox(_cur, Vector3(0.3, 0.22, 0.45), Vector3(px, y + 0.11, zc - 0.1 * s), olive, 0.02)
			var helm := A.sphere(_cur, 0.17, Vector3(px, y + 0.22, zc + 0.25 * s), olive)
			helm.scale = Vector3(1, 0.7, 1)
			var stock_tag := A.tag(_cur, Vector3(FRONT_X + 0.8, 1.9, zc), Vector2(0.12, 0.18), Color(0.85, 0.75, 0.3), 0.06)
			stock_tag.name = "StockTagL" if s < 0 else "StockTagR"
			card = "RED YARD\nREADY" if s < 0 else "NO\nHAGGLING"
	# Hanging window card (sized to its text), seen through the glass.
	var c := Node3D.new()
	c.name = "WindowCardL" if s < 0 else "WindowCardR"
	# Suspend the card from the lintel, behind the pane and slightly
	# outboard of the festoon. Leave the rack's dotted prices exposed.
	c.position = Vector3(FRONT_X + 0.253, 2.105, zc + s * minf(0.062, 0.034 * ww))
	_cur.add_child(c)
	A.rod(c, Vector3(0, 0.15, -0.12), Vector3(0, 0.782, -0.12), 0.004, A.rubber())
	A.rod(c, Vector3(0, 0.15, 0.12), Vector3(0, 0.782, 0.12), 0.004, A.rubber())
	_board_sign(c, card, Vector3(0.02, 0, 0), Vector3.LEFT, Vector2(minf(ww - 0.2, 0.7), 0.36), col.lerp(Color.WHITE, 0.3),
		A.plain(Color(0.06, 0.06, 0.07), 0.6), A.plain(col.darkened(0.3), 0.5), 40, false)


## Hanging blade sign at the plaza-side corner, readable along the street.
func _build_blade(shop: Dictionary) -> void:
	var w := float(shop["w"])
	var col: Color = shop["color"]
	var pz := float(shop["side"]) * (w / 2 - 0.15)
	var iron := A.painted(Color(0.1, 0.1, 0.11), 0.45)
	# Wall plate and a scrolled bracket arm.
	A.bbox(_cur, Vector3(0.05, 0.5, 0.2), Vector3(FRONT_X - 0.08, 3.15, pz), iron, 0.01)
	A.rod(_cur, Vector3(FRONT_X - 0.1, 3.35, pz), Vector3(FRONT_X - 1.25, 3.35, pz), 0.022, iron)
	A.rod(_cur, Vector3(FRONT_X - 0.1, 2.95, pz), Vector3(FRONT_X - 0.8, 3.35, pz), 0.016, iron)
	A.mi(_cur, A.torus_mesh(0.06, 0.08), Vector3(FRONT_X - 0.5, 3.24, pz), iron, Vector3(PI / 2, 0, 0))
	A.sphere(_cur, 0.035, Vector3(FRONT_X - 1.25, 3.35, pz), A.brass())
	var blade := Node3D.new()
	blade.name = "Blade"
	blade.position = Vector3(FRONT_X - 0.68, 3.33, pz)
	_cur.add_child(blade)
	var chain_m := A.metal(Color(0.5, 0.5, 0.52), 0.35)
	for cx: float in [-0.36, 0.36]:
		for k in 2:
			var link := A.mi(blade, A.torus_mesh(0.01, 0.025), Vector3(cx, -0.04 - k * 0.06, 0), chain_m)
			link.rotation = Vector3(PI / 2 * (k % 2), 0, PI / 2)
	A.bbox(blade, Vector3(0.92, 0.5, 0.07), Vector3(0, -0.4, 0), A.metal(Color(0.35, 0.33, 0.3), 0.4), 0.02)
	A.bbox(blade, Vector3(0.84, 0.42, 0.08), Vector3(0, -0.4, 0), A.painted(Color(0.07, 0.07, 0.09), 0.5), 0.01)
	for f: float in [-1.0, 1.0]:
		var l := Label3D.new()
		l.text = String(shop["blade"])
		l.font_size = 48
		l.pixel_size = 0.01
		l.modulate = col
		l.outline_size = 8
		l.outline_modulate = Color(0, 0, 0, 0.8)
		A.fit(l, Vector2(0.74, 0.34))
		l.position = Vector3(0, -0.4, f * 0.045)
		l.rotation.y = 0.0 if f > 0 else PI
		blade.add_child(l)
		signs.append({"label": l, "box": Vector2(0.84, 0.42)})
	blades.append(blade)


## Striped canvas awning on a tube frame over the shop opening, with a
## scalloped valance along the front.
func _build_awning(aw: float, c: Color) -> void:
	var awn := Node3D.new()
	awn.position = Vector3(FRONT_X - 0.95, AWNING_Y, 0)
	awn.rotation.z = deg_to_rad(18)   # slopes down toward the street
	_cur.add_child(awn)
	var cream := Color(0.9, 0.86, 0.76)
	var sheet := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(aw - 0.1, 1.95)
	sheet.mesh = pm
	sheet.material_override = A.awning(c, cream, 8)
	sheet.rotation.y = PI / 2
	awn.add_child(sheet)
	A.cyl(awn, 0.025, aw - 0.1, Vector3(-0.975, 0, 0), A.awning(c.darkened(0.2), c.darkened(0.2), 2), Vector3(PI / 2, 0, 0), 10)
	var val := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(aw - 0.1, 0.3)
	val.mesh = qm
	val.material_override = A.valance(c, cream, 8)
	val.position = awn.transform * Vector3(-0.985, 0, 0) + Vector3(0, -0.14, 0)
	val.rotation = Vector3(0, -PI / 2, 0)
	_cur.add_child(val)
	var tube := A.metal(Color(0.55, 0.55, 0.58), 0.3)
	for s: float in [-1.0, 1.0]:
		A.rod(awn, Vector3(0.98, -0.03, s * (aw / 2 - 0.08)), Vector3(-0.98, -0.03, s * (aw / 2 - 0.08)), 0.015, tube)
		# Diagonal stay back to the facade.
		A.rod(_cur, Vector3(FRONT_X - 0.02, AWNING_Y - 0.7, s * (aw / 2 - 0.08)), awn.transform * Vector3(-0.5, -0.03, s * (aw / 2 - 0.08)), 0.012, tube)
	A.cyl(awn, 0.015, aw - 0.1, Vector3(-0.96, -0.035, 0), tube, Vector3(PI / 2, 0, 0), 8)


## Salvage-yard canopy: a corrugated sheet on steel brackets.
func _build_canopy(shop: Dictionary) -> void:
	var aw := float(shop["open"]) + 0.3
	var steel := A.painted(Color(0.12, 0.12, 0.13), 0.45)
	var cn := Node3D.new()
	cn.position = Vector3(FRONT_X - 0.95, AWNING_Y + 0.1, 0)
	cn.rotation.z = deg_to_rad(12)
	_cur.add_child(cn)
	var sheet := A.mi(cn, A.corrugated_mesh(Vector2(aw, 2.0), int(aw * 5), 0.03), Vector3.ZERO, A.corrugated(Color(0.8, 0.62, 0.45)))
	sheet.rotation.y = PI / 2
	A.bbox(cn, Vector3(0.06, 0.16, aw + 0.04), Vector3(-1.0, -0.05, 0), steel, 0.01)
	for s: float in [-1.0, 1.0]:
		var z := s * (aw / 2 - 0.1)
		A.bbox(cn, Vector3(2.0, 0.08, 0.06), Vector3(0, -0.06, z), steel, 0.01)
		A.rod(_cur, Vector3(FRONT_X - 0.02, AWNING_Y - 0.75, z), cn.transform * Vector3(-0.7, -0.08, z), 0.02, steel)
	A.mi(_cur, A.box_mesh(Vector3(0.03, 0.02, aw - 0.3)), cn.transform * Vector3(-0.98, -0.14, 0), A.glow(shop["color"], 2.0))


## Ramen bar: a short tiled pent roof over the opening (the noren and
## lanterns come from ramen_bar.gd).
func _build_eave(shop: Dictionary) -> void:
	var aw := float(shop["open"]) + 0.8
	var tiles := A.shingles(Color(0.3, 0.26, 0.26))
	var e := Node3D.new()
	e.position = Vector3(FRONT_X - 0.55, OPEN_H - 0.33, 0)
	e.rotation.z = deg_to_rad(28)
	_cur.add_child(e)
	A.mi(e, A.box_mesh(Vector3(1.2, 0.05, aw)), Vector3.ZERO, tiles)
	A.bbox(e, Vector3(0.08, 0.12, aw + 0.04), Vector3(-0.6, -0.05, 0), A.wood(Color(0.2, 0.1, 0.06), 0.6), 0.015)
	for s: float in [-1.0, 1.0]:
		A.bbox(_cur, Vector3(0.7, 0.1, 0.1), Vector3(FRONT_X - 0.35, OPEN_H - 0.15, s * (aw / 2 - 0.2)), A.wood(Color(0.2, 0.1, 0.06), 0.6), 0.015)


## Contract Board: a slim steel hood with two gooseneck lamps over the door.
func _build_hood(shop: Dictionary) -> void:
	var o := float(shop["open"])
	var steel := A.painted(Color(0.12, 0.14, 0.18), 0.4)
	A.bbox(_cur, Vector3(0.7, 0.1, o + 0.5), Vector3(FRONT_X - 0.35, OPEN_H + 0.02, 0), steel, 0.02)
	A.mi(_cur, A.box_mesh(Vector3(0.03, 0.02, o)), Vector3(FRONT_X - 0.68, OPEN_H - 0.04, 0), A.glow(shop["color"], 2.0))
	for s: float in [-1.0, 1.0]:
		var z := s * (o / 2 + 0.8)
		A.rod(_cur, Vector3(FRONT_X - 0.02, 3.3, z), Vector3(FRONT_X - 0.4, 3.5, z), 0.015, steel)
		A.rod(_cur, Vector3(FRONT_X - 0.4, 3.5, z), Vector3(FRONT_X - 0.55, 3.38, z), 0.015, steel)
		var shade := A.mi(_cur, A.cyl_mesh(0.05, 0.12, 0.12, 14), Vector3(FRONT_X - 0.58, 3.32, z), steel)
		shade.rotation.z = 0.5
		A.mi(_cur, A.cyl_mesh(0.1, 0.1, 0.01, 14), Vector3(FRONT_X - 0.6, 3.26, z), A.glow(Color(1.0, 0.9, 0.7), 2.5)).rotation.z = 0.5


## Painted advert on the plaza-facing side wall of the first shop on each row.
func _build_side_ad(shop: Dictionary) -> void:
	var key := String(shop["key"])
	var side := float(shop["side"])
	var w := float(shop["w"])
	var h := float(shop["h"])
	var col: Color = shop["color"]
	var text := "GEARHEAD'S SALVAGE\nPARTS BOUGHT & SOLD" if key == "broker" else "RUST RAMEN\nHOT BROTH  %d CR" % VendorLogic.ramen_price()
	var face := Vector3(0, 0, side)
	# Placed to stay clear of the plaza's lamp posts as seen from the plaza.
	var c := Vector3(FRONT_X + (6.2 if key == "broker" else 3.5), h * 0.6, side * (w / 2 + 0.16))
	_board_sign(_cur, text, c, face, Vector2(4.0, 1.3), col, A.painted(Color(0.07, 0.07, 0.08), 0.5), A.painted(shop["trim"], 0.4), 64)
	# Arrow pointing round the corner to the shop front.
	var arrow := Label3D.new()
	arrow.text = "<<<"
	arrow.font_size = 64
	arrow.pixel_size = 0.008
	arrow.modulate = col
	arrow.outline_size = 8
	arrow.position = c + Vector3(0, -1.05, side * 0.02)
	arrow.rotation.y = atan2(face.x, face.z)
	_cur.add_child(arrow)
	A.fit(arrow, Vector2(1.2, 0.4))
	signs.append({"label": arrow, "box": Vector2(1.3, 0.5)})


## Wooden counter: plank front on a riveted kick plate, a lacquered top with
## a brass rail, an under-lip glow strip and a few bits of clutter.
func _build_counter(col: Color, bar: bool = false) -> void:
	var len := STALL_W - 1.0
	var body := _solid(Vector3(0.8, 1.05, len), Vector3(COUNTER_X, 0.525, 0), A.wood(Color(0.55, 0.38, 0.25) if not bar else Color(0.45, 0.2, 0.14), 0.25, 1.4), 0.02)
	body.name = "Counter"
	for k in 3:
		var pz := -len / 2 + (k + 0.5) * len / 3.0
		A.bbox(_cur, Vector3(0.03, 0.52, len / 3.0 - 0.18), Vector3(COUNTER_X - 0.405, 0.6, pz), A.wood(Color(0.42, 0.28, 0.18), 0.35, 1.4), 0.008)
	var kick := A.bbox(_cur, Vector3(0.84, 0.18, len + 0.04), Vector3(COUNTER_X, 0.09, 0), A.metal(Color(0.45, 0.45, 0.47), 0.45), 0.01)
	kick.name = "KickPlate"
	var rv: Array[Vector3] = []
	for k in 16:
		rv.append(Vector3(COUNTER_X - 0.425, 0.09, -len / 2 + 0.08 + k * (len - 0.16) / 15.0))
	A.rivets(_cur, rv, Vector3.LEFT, 0.01)
	var top := A.bbox(_cur, Vector3(1.0, 0.07, len + 0.12), Vector3(COUNTER_X, 1.075, 0), A.wood(Color(0.4, 0.22, 0.12), 0.9, 2.0), 0.02)
	top.name = "CounterTop"
	A.cyl(_cur, 0.018, len + 0.05, Vector3(COUNTER_X - 0.56, 1.0, 0), A.brass(), Vector3(PI / 2, 0, 0), 10)
	for k in 5:
		A.rod(_cur, Vector3(COUNTER_X - 0.5, 1.0, -len / 2 + k * len / 4.0), Vector3(COUNTER_X - 0.56, 1.0, -len / 2 + k * len / 4.0), 0.01, A.brass())
	var strip := A.mi(_cur, A.box_mesh(Vector3(0.015, 0.015, len)), Vector3(COUNTER_X - 0.44, 1.03, 0), A.glow(col, 1.0))
	strip.name = "UnderGlow"
	var scuff := StandardMaterial3D.new()
	scuff.albedo_color = Color(0.1, 0.06, 0.03, 0.35)
	scuff.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	scuff.albedo_texture = SurfaceMats.grime_tex()
	A.mi(_cur, A.box_mesh(Vector3(0.35, 0.002, 0.9)), Vector3(COUNTER_X - 0.25, 1.111, 0.35), scuff)
	# Side screens close the gap between the counter ends and the piers.
	for s: float in [-1.0, 1.0]:
		A.bbox(_cur, Vector3(0.7, 1.05, 0.06), Vector3(COUNTER_X - 0.05, 0.525, s * (len / 2 + 0.2)), A.wood(Color(0.42, 0.28, 0.18), 0.35, 1.4), 0.01)


## Floor-to-ceiling steel shelving on the back wall, with brackets and boxes.
func _build_back_shelves() -> void:
	var steel := A.metal(Color(0.4, 0.4, 0.42), 0.4)
	var wood_m := A.wood(Color(0.5, 0.38, 0.26), 0.2, 1.5)
	for lvl in 3:
		var y := 0.7 + lvl * 0.9
		A.bbox(_cur, Vector3(0.7, 0.05, STALL_W - 0.6), Vector3(BACK_X - 0.6, y, 0), wood_m, 0.01)
		for k in 4:
			var bz := -(STALL_W / 2 - 0.4) + k * (STALL_W - 0.8) / 3.0
			A.rod(_cur, Vector3(BACK_X - 0.3, y - 0.3, bz), Vector3(BACK_X - 0.85, y - 0.03, bz), 0.012, steel)
			A.mi(_cur, A.box_mesh(Vector3(0.03, 0.35, 0.04)), Vector3(BACK_X - 0.29, y - 0.15, bz), steel)
		for k in 5:
			var gz := -(STALL_W / 2 - 0.45) + k * (STALL_W - 0.9) / 4.0
			var gy := y + 0.03
			if (k + lvl) % 2 == 0:
				A.crate(_cur, Vector3(BACK_X - 0.6, gy, gz), Vector3(0.35, 0.28, 0.4), Color.from_hsv(0.08, 0.35, 0.75 + _rng.randf() * 0.2), ["", "BOLTS", "GEARS", "M8"][(k + lvl) % 4], 0.0)
			else:
				var c := A.cyl(_cur, 0.14, 0.3, Vector3(BACK_X - 0.6, gy + 0.15, gz), A.painted(Color.from_hsv(_rng.randf(), 0.4, 0.5), 0.5))
				A.cyl(_cur, 0.145, 0.03, Vector3(0, 0.13, 0), A.metal(Color(0.6, 0.6, 0.62), 0.35)).reparent(c, false)
	A.crate(_cur, Vector3(36.5, 0, STALL_W / 2 - 0.7), Vector3(0.8, 0.8, 0.8), Color(0.8, 0.62, 0.42), "SALVAGE\nTHIS SIDE UP", 0.1)
	A.crate(_cur, Vector3(36.5, 0.8, STALL_W / 2 - 0.75), Vector3(0.5, 0.45, 0.5), Color(0.75, 0.6, 0.4), "FRAGILE", -0.2)


func _build_exchange_goods() -> void:
	var rust := A.painted(Color(0.45, 0.3, 0.2), 0.7)
	var grey := A.painted(Color(0.42, 0.42, 0.44), 0.55)
	for k in 22:
		var p := Vector3(_rng.randf_range(36.0, 39.0), _rng.randf_range(0.05, 0.7), _rng.randf_range(-1.6, 1.6))
		var s := Vector3(_rng.randf_range(0.2, 0.6), _rng.randf_range(0.1, 0.4), _rng.randf_range(0.2, 0.6))
		var b := A.bbox(_cur, s, p, rust if k % 3 else grey, 0.02)
		b.rotation = Vector3(_rng.randf(), _rng.randf(), _rng.randf())
	for k in 3:
		A.cyl(_cur, 0.25, 0.08, Vector3(37 + k * 0.5, 0.75 + k * 0.05, 0.6 - k * 0.5), grey, Vector3(_rng.randf(), 0, _rng.randf()), 20)
	# Rate ticker on the back wall, text sized to the screen.
	A.bbox(_cur, Vector3(0.08, 0.85, 2.7), Vector3(BACK_X - 0.32, 2.6, 0), A.painted(Color(0.12, 0.12, 0.13), 0.4), 0.02)
	A.mi(_cur, A.box_mesh(Vector3(0.02, 0.72, 2.56)), Vector3(BACK_X - 0.37, 2.6, 0), A.plain(Color(0.02, 0.05, 0.03), 0.2))
	var rate := _sign("SCRAP %d -> %d CR\nCR %d -> 1 SCRAP" % [1, VendorLogic.scrap_rate(), VendorLogic.scrap_buy_rate()], Vector3(BACK_X - 0.39, 2.6, 0), HubUI.GOOD, 34)
	A.fit(rate, Vector2(2.4, 0.62))
	signs.append({"label": rate, "box": Vector2(2.56, 0.72)})
	A.crate(_cur, Vector3(FRONT_X + 0.9, 0, STALL_W / 2 - 0.35), Vector3(0.6, 0.55, 0.6), Color(0.75, 0.62, 0.42), "SCRAP\nWEIGHED", 0.15)


## Contract Board office: filing cabinets, a desk lamp and a clock.
func _build_board_office() -> void:
	var cab := A.metal(Color(0.45, 0.5, 0.55), 0.45)
	for s: float in [-1.0, 1.0]:
		for k in 2:
			var z := s * (2.65 - k * 0.55)
			A.bbox(_cur, Vector3(0.6, 1.3, 0.5), Vector3(33.4, 0.65, z), cab, 0.02)
			for d in 3:
				A.mi(_cur, A.box_mesh(Vector3(0.02, 0.025, 0.16)), Vector3(33.09, 0.3 + d * 0.4, z), A.chrome())
	# Wall clock above the board.
	A.cyl(_cur, 0.3, 0.06, Vector3(BACK_X - 0.3, 3.9, 0), A.painted(Color(0.9, 0.88, 0.8), 0.4), Vector3(0, 0, PI / 2), 28)


func _build_quartermaster_goods() -> void:
	var olive := A.painted(Color(0.3, 0.36, 0.2), 0.55)
	for k in 4:
		var can := A.bbox(_cur, Vector3(0.5, 0.35, 0.3), Vector3(36.0 + (k % 2) * 0.6, 0.18 + (k / 2) * 0.36, -1.2 + k * 0.15), olive, 0.02)
		A.mi(can, A.box_mesh(Vector3(0.2, 0.03, 0.04)), Vector3(0, 0.19, 0), A.metal(Color(0.5, 0.5, 0.5), 0.4))
	A.crate(_cur, Vector3(38.6, 0, 1.0), Vector3(0.8, 0.8, 0.8), Color(0.85, 0.65, 0.45), "RED YARD\nSUPPLY", 0.0)
	A.crate(_cur, Vector3(38.6, 0.8, 1.0), Vector3(0.6, 0.6, 0.6), Color(0.6, 0.65, 0.7), "SEALED", 0.3)
	for k in 6:
		A.tag(_cur, Vector3(BACK_X - 0.3, 2.35, -1.0 + k * 0.32), Vector2(0.1, 0.16), Color(0.85, 0.75, 0.3), 0.06)
	var l := _sign("RECALL TAGS\nSEALED CRATES\nCUTTERS", Vector3(BACK_X - 0.35, 3.1, 0), Color(0.75, 0.9, 0.35), 26)
	A.fit(l, Vector2(2.6, 0.9))
	_price_tag(Vector3(COUNTER_X - 0.42, 1.25, -0.8), "TAGS\n%d CR" % int(Quartermaster.entry("recall_tag").get("price", 0)), Color(0.75, 0.9, 0.35))
	_build_mod_tray()
	_build_rank_board()


## C82: today's rotating mods laid out in a felt-lined steel tray on the
## Quartermaster counter, each with its price card, under a "MOD SHELF" card.
var mod_tray: Node3D


func _build_mod_tray() -> void:
	mod_tray = Node3D.new()
	mod_tray.name = "ModTray"
	mod_tray.position = Vector3(COUNTER_X - 0.05, 1.11, 1.05)
	_cur.add_child(mod_tray)
	var lines := Quartermaster.mod_lines()
	var n := maxi(1, lines.size())
	var pitch := 0.36
	var w := pitch * n + 0.06
	A.bbox(mod_tray, Vector3(0.42, 0.05, w), Vector3(0, 0.025, 0), A.metal(Color(0.32, 0.34, 0.36), 0.35), 0.012)
	A.mi(mod_tray, A.box_mesh(Vector3(0.36, 0.012, w - 0.06)), Vector3(0, 0.052, 0), A.painted(Color(0.12, 0.24, 0.16), 0.95))
	var brass := A.metal(Color(0.72, 0.58, 0.3), 0.3)
	for k in n + 1:
		A.mi(mod_tray, A.box_mesh(Vector3(0.36, 0.035, 0.012)), Vector3(0, 0.065, -w / 2.0 + 0.03 + k * pitch), brass)
	# Back card on a little easel: the shelf's name.
	var card := Transform3D(Basis(Vector3.UP, -PI / 2) * Basis(Vector3.RIGHT, -0.25), Vector3(0.24, 0.2, 0))
	A.mi(mod_tray, A.box_mesh(Vector3(w - 0.04, 0.16, 0.01)), Vector3.ZERO, A.painted(Color(0.9, 0.86, 0.72), 0.8)).transform = card
	SignKit.on_board(mod_tray, card, Vector2(w - 0.08, 0.13), 0.01, "SARGE'S MOD SHELF - NEW EACH DAY",
		{"font_size": 64, "pixel": 0.002, "color": Color(0.2, 0.14, 0.08), "outline": 0, "name": "ModShelfHead"})
	for k in lines.size():
		var e: Dictionary = lines[k]
		var id := String(e["id"])
		var z := -w / 2.0 + 0.03 + pitch * (k + 0.5)
		var holder := Node3D.new()
		holder.name = "Mod_" + id
		holder.position = Vector3(0.02, 0.13, z)
		holder.rotation = Vector3(0, -PI / 2 + 0.4, 0.15)
		mod_tray.add_child(holder)
		ItemModels.build(holder, "attachment", id, 0.22)
		var tag := Transform3D(Basis(Vector3.UP, -PI / 2) * Basis(Vector3.RIGHT, -1.1), Vector3(-0.15, 0.07, z))
		A.mi(mod_tray, A.box_mesh(Vector3(pitch - 0.04, 0.09, 0.006)), Vector3.ZERO, A.painted(Loot.tier_color(Attachments.tier(id)).lerp(Color.WHITE, 0.6), 0.8)).transform = tag
		SignKit.on_board(mod_tray, tag, Vector2(pitch - 0.07, 0.075), 0.006, "%s\n%d CR" % [Attachments.att_name(id).to_upper(), int(e.get("price", 0))],
			{"font_size": 48, "pixel": 0.0015, "color": Color(0.1, 0.08, 0.06), "outline": 0, "name": "ModTag_" + id})


func _build_tailor_goods() -> void:
	# One display pilot in the back corner (the fitting room has the rest).
	var shows := [[6, 3, 4]]
	for k in shows.size():
		var m := Node3D.new()
		m.position = Vector3(38.7, 0.1, 2.15)
		m.rotation.y = PI / 2
		_cur.add_child(m)
		A.cyl(m, 0.3, 0.08, Vector3(0, -0.05, 0), A.chrome(), Vector3.ZERO, 24)
		var s: Array = shows[k]
		PilotModel.build(m, {"body": 1, "skin": Color(0.85, 0.85, 0.88), "jacket": HubState.JACKET_COLORS[s[0]],
			"pants": Color(0.2, 0.2, 0.24), "headset": s[1], "visor": HubState.VISOR_COLORS[s[2]]})
	for k in 4:
		A.cyl(_cur, 0.14, 1.2, Vector3(BACK_X - 0.5, 0.6, -1.8 + k * 0.4), A.awning(Color.from_hsv(float(k) / 4.0, 0.6, 0.8), Color.from_hsv(float(k) / 4.0, 0.5, 0.6), 12))
	_price_tag(Vector3(COUNTER_X - 0.42, 1.25, -1.0), "NEW\nVISORS", Color(1.0, 0.45, 0.85))
	_price_tag(Vector3(COUNTER_X - 0.42, 1.25, 0.3), "CROWN RIG\n%s RANK" % VendorCosmetics.cost_text("headset", 3).trim_suffix(" rank").to_upper(), Color(1.0, 0.8, 0.2))


## A card tag on a string hanging off the counter edge, with a label above.
func _price_tag(pos: Vector3, text: String, col: Color) -> Label3D:
	A.tag(_cur, pos + Vector3(0, 0.12, 0), Vector2(0.3, 0.13), col.lerp(Color.WHITE, 0.55), 0.04)
	var l := _sign(text, pos + Vector3(-0.03, 0.2, 0), col.lerp(Color.WHITE, 0.4), 15)
	l.outline_size = 6
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	return l


func _build_keeper(key: String, seed_value: int, col: Color, idle: String) -> void:
	var root := Node3D.new()
	root.name = "Keeper_" + key
	root.position = Vector3(KEEPER_X, 0, 0.3)
	root.rotation.y = PI / 2   # face the street
	_cur.add_child(root)
	var look := PilotModel.random_look(seed_value)
	look["headset"] = seed_value % 4
	look["visor"] = col
	var parts := PilotModel.build(root, look)
	var rag := A.mi(parts["arm_r"] as Node3D, A.box_mesh(Vector3(0.12, 0.03, 0.14)), Vector3(0, -0.66, -0.03), A.awning(Color(0.85, 0.82, 0.7), Color(0.6, 0.2, 0.15), 6))
	rag.visible = idle == "wipe"
	if key == "ramen":
		A.mi(parts["torso"] as Node3D, A.box_mesh(Vector3(0.4, 0.5, 0.02)), Vector3(0, 0.15, -0.14), A.plain(Color(0.92, 0.9, 0.85), 0.9))
		A.mi(parts["head"] as Node3D, A.box_mesh(Vector3(0.3, 0.06, 0.3)), Vector3(0, 0.26, 0), A.awning(Color(0.92, 0.9, 0.85), Color(0.75, 0.12, 0.1), 4))
	var k := {"key": key, "root": root, "parts": parts, "phase": float(seed_value) * 0.37, "action": "", "action_t": 0.0,
		"idle": idle, "near": false, "last_line": "", "rag": rag, "home": root.position}
	keepers.append(k)
	keeper_by_key[key] = k


## Smoked glass keeps the lit core distinct even under the street lamps.
func _bulb_material(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col.darkened(0.65)
	m.roughness = 0.74
	m.metallic_specular = 0.06
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = BULB_ENERGY
	tags.append(m)
	return m


## Cable strung along the awning's street edge with warm bulbs (MultiMesh).
func _build_bulbs(aw: float, col: Color) -> void:
	var edge := Vector3(FRONT_X - 0.95, AWNING_Y, 0) + Basis(Vector3.BACK, deg_to_rad(18)) * Vector3(-0.9, 0, 0) + Vector3(0, -0.3, 0)
	var a := Vector3(edge.x, edge.y, -aw / 2 + 0.1)
	var b := Vector3(edge.x, edge.y, aw / 2 - 0.1)
	var pts := A.cable(_cur, a, b, 0.046, 0.008, A.rubber(), 8)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = A.sphere_mesh(0.045, 10)
	mm.instance_count = pts.size() - 2
	var sockets := MultiMesh.new()
	sockets.transform_format = MultiMesh.TRANSFORM_3D
	sockets.mesh = A.cyl_mesh(0.02, 0.022, 0.05, 8)
	sockets.instance_count = pts.size() - 2
	for i in range(1, pts.size() - 1):
		mm.set_instance_transform(i - 1, Transform3D(Basis(), pts[i] + Vector3(0, -0.1, 0)))
		sockets.set_instance_transform(i - 1, Transform3D(Basis(), pts[i] + Vector3(0, -0.04, 0)))
	var bulbs := MultiMeshInstance3D.new()
	bulbs.multimesh = mm
	bulbs.material_override = _bulb_material(Color("e9a85e").lerp(col, 0.16))
	_cur.add_child(bulbs)
	var sk := MultiMeshInstance3D.new()
	sk.multimesh = sockets
	sk.material_override = A.rubber()
	_cur.add_child(sk)


# ================================================================== street
func _build_street() -> void:
	var len := STREET_X1 - STREET_X0
	var xc := (STREET_X0 + STREET_X1) / 2
	# Roadway pavers, raised sidewalks with granite kerbs, drain grates.
	A.mi(self, A.box_mesh(Vector3(len, 0.03, WALK_HALF * 2)), Vector3(xc, 0.015, STREET_Z), A.pavers(Color(0.42, 0.4, 0.4), 0.7))
	var kerb := A.plain(Color(0.38, 0.38, 0.4), 0.75)
	for s: float in [-1.0, 1.0]:
		var w := STREET_HALF + 0.6 - WALK_HALF
		A.mi(self, A.box_mesh(Vector3(len, 0.05, w)), Vector3(xc, 0.025, STREET_Z + s * (WALK_HALF + w / 2)), A.pavers(Color(0.55, 0.52, 0.5), 1.4))
		A.bbox(self, Vector3(len, 0.08, 0.16), Vector3(xc, 0.04, STREET_Z + s * (WALK_HALF + 0.08)), kerb, 0.02)
		for k in 4:
			var gx := STREET_X0 + 3.0 + k * 7.0
			A.mi(self, A.box_mesh(Vector3(0.7, 0.01, 0.3)), Vector3(gx, 0.033, STREET_Z + s * (WALK_HALF - 0.2)), A.metal(Color(0.15, 0.15, 0.16), 0.5))
			for b in 5:
				A.mi(self, A.box_mesh(Vector3(0.03, 0.012, 0.24)), Vector3(gx - 0.24 + b * 0.12, 0.036, STREET_Z + s * (WALK_HALF - 0.2)), A.plain(Color(0.02, 0.02, 0.02), 0.9))
	# Islands on the centre line, opposite the alleys: planter, lamp, benches, bins.
	var islands: Array[float] = [28.5, 36.7]
	for ix in islands:
		_build_island(Vector3(ix, 0, STREET_Z))
	_build_gateway()
	_build_end_wall()
	_build_alleys()
	# Festoon of coloured bulbs down the street: gate -> lamps -> end wall.
	var anchors: Array[Vector3] = [Vector3(STREET_X0 + 0.6, 5.5, STREET_Z), Vector3(islands[0], 4.75, STREET_Z), Vector3(islands[1], 4.75, STREET_Z), Vector3(STREET_X1 - 0.1, 4.6, STREET_Z)]
	var k := 0
	for a in anchors.size() - 1:
		var pts := A.cable(self, anchors[a], anchors[a + 1], 0.45, 0.008, A.rubber(), 10)
		for j in range(1, pts.size() - 1):
			var m := _bulb_material(Color.from_hsv(float(k % 7) / 7.0, 0.7, 1.0))
			A.mi(self, A.sphere_mesh(0.06), pts[j] + Vector3(0, -0.1, 0), m)
			k += 1


## A brick planter with shrubs, a double-arm street lamp and benches on
## both long sides (facing the shops), litter bins at the ends.
func _build_island(c: Vector3) -> void:
	var brick := A.brick(Color(0.6, 0.5, 0.45), 1.2)
	_solid(Vector3(2.2, 0.5, 0.7), c + Vector3(0, 0.25, 0), brick, 0.02, self)
	A.bbox(self, Vector3(2.3, 0.06, 0.8), c + Vector3(0, 0.52, 0), A.plain(Color(0.5, 0.5, 0.5), 0.7), 0.02)
	A.mi(self, A.box_mesh(Vector3(2.05, 0.02, 0.55)), c + Vector3(0, 0.54, 0), A.plain(Color(0.12, 0.08, 0.05), 1.0))
	var garden := MeshInstance3D.new()
	garden.name = "IslandGarden"
	garden.mesh = Furniture.island()
	garden.position = c
	garden.set_meta("no_auto_surface", true)
	garden.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(garden)
	# Lamp: cast base, fluted pole, two arms reaching over the lanes.
	var iron := A.painted(Color(0.1, 0.11, 0.12), 0.4)
	A.cyl(self, 0.14, 0.4, c + Vector3(0, 0.75, 0), iron, Vector3.ZERO, 12)
	A.cyl(self, 0.06, 4.1, c + Vector3(0, 2.9, 0), iron, Vector3.ZERO, 10)
	A.sphere(self, 0.09, c + Vector3(0, 4.97, 0), iron)
	for s: float in [-1.0, 1.0]:
		var tip := c + Vector3(0, 4.7, s * 0.95)
		A.rod(self, c + Vector3(0, 4.5, 0), tip + Vector3(0, 0.05, 0), 0.03, iron)
		A.rod(self, c + Vector3(0, 4.1, 0), tip + Vector3(0, 0.0, -s * 0.35), 0.018, iron)
		A.mi(self, A.cyl_mesh(0.06, 0.2, 0.18, 14), tip, iron)
		A.mi(self, A.cyl_mesh(0.17, 0.17, 0.02, 14), tip + Vector3(0, -0.09, 0), A.glow(Color(1.0, 0.85, 0.6), 2.6))
	Hub.light(self, c + Vector3(0, 4.3, 0), Color(1.0, 0.82, 0.6), 1.1, 9.0).shadow_enabled = false
	# Benches: slatted seat and back on cast legs, facing out.
	var slat := A.wood(Color(0.55, 0.36, 0.22), 0.5, 1.0)
	for s: float in [-1.0, 1.0]:
		var bc := c + Vector3(0, 0, s * 0.62)
		_blocker(Vector3(1.7, 0.45, 0.42), bc + Vector3(0, 0.225, 0))
		for k in 3:
			A.bbox(self, Vector3(1.7, 0.035, 0.1), bc + Vector3(0, 0.44, s * (0.13 - k * 0.13)), slat, 0.01)
		for k in 2:
			var bb := A.bbox(self, Vector3(1.7, 0.09, 0.03), bc + Vector3(0, 0.62 + k * 0.13, -s * 0.2), slat, 0.008)
			bb.rotation.x = -s * 0.12
		for lx: float in [-0.7, 0.7]:
			A.bbox(self, Vector3(0.06, 0.42, 0.4), bc + Vector3(lx, 0.21, 0), iron, 0.01)
			A.bbox(self, Vector3(0.06, 0.4, 0.05), bc + Vector3(lx, 0.6, -s * 0.21), iron, 0.01)
	# Litter bins at both ends.
	for e: float in [-1.0, 1.0]:
		var bp := c + Vector3(e * 1.4, 0, 0)
		_blocker(Vector3(0.44, 0.9, 0.44), bp + Vector3(0, 0.45, 0))
		A.mi(self, A.open_cyl_mesh(0.22, 0.19, 0.85, 18), bp + Vector3(0, 0.425, 0), A.metal(Color(0.25, 0.38, 0.3), 0.45))
		A.mi(self, A.torus_mesh(0.2, 0.235), bp + Vector3(0, 0.86, 0), A.metal(Color(0.6, 0.6, 0.6), 0.35))
		A.mi(self, A.cyl_mesh(0.2, 0.2, 0.02, 18), bp + Vector3(0, 0.7, 0), A.plain(Color(0.05, 0.05, 0.05), 0.9))


## Gateway over the street mouth: two brick pillars and a lit beam with the
## row's name (to the plaza) and a "back to the plaza" board (to the street).
func _build_gateway() -> void:
	var gx := STREET_X0 + 0.6
	var brick := A.brick(Color(0.5, 0.42, 0.42), 0.9)
	var steel := A.painted(Color(0.13, 0.13, 0.15), 0.45)
	var pz := STREET_HALF + 0.9
	for s: float in [-1.0, 1.0]:
		var p := Vector3(gx, 0, STREET_Z + s * pz)
		_solid(Vector3(0.55, 6.0, 0.55), p + Vector3(0, 3.0, 0), brick, 0.02, self)
		A.bbox(self, Vector3(0.7, 0.4, 0.7), p + Vector3(0, 0.2, 0), A.plain(Color(0.4, 0.4, 0.42), 0.7), 0.03)
		A.bbox(self, Vector3(0.7, 0.18, 0.7), p + Vector3(0, 6.05, 0), A.plain(Color(0.4, 0.4, 0.42), 0.7), 0.03)
		A.mi(self, A.cyl_mesh(0.0, 0.22, 0.4, 4), p + Vector3(0, 6.34, 0), steel, Vector3(0, PI / 4, 0))
	A.bbox(self, Vector3(0.3, 0.35, pz * 2), Vector3(gx, 5.55, STREET_Z), steel, 0.03)
	A.bbox(self, Vector3(0.2, 0.12, pz * 2), Vector3(gx, 4.6, STREET_Z), steel, 0.02)
	for k in 9:
		var z := STREET_Z - pz + 0.4 + k * (pz * 2 - 0.8) / 8.0
		A.rod(self, Vector3(gx, 4.66, z), Vector3(gx, 5.38, z + (0.3 if k % 2 == 0 else -0.3)), 0.015, steel)
	var name_l := _board_sign(self, "VENDOR ROW", Vector3(gx - 0.2, 5.0, STREET_Z), Vector3.LEFT, Vector2(5.2, 1.1), HubUI.ACCENT,
		A.painted(Color(0.06, 0.05, 0.08), 0.4), A.painted(Color(0.3, 0.3, 0.33), 0.35), 90)
	neon.append(name_l)
	# Off-centre, so the island lamps on the centre line never hide it.
	_board_sign(self, "<  SCRAPLINE PLAZA", Vector3(gx + 0.2, 5.0, STREET_Z - 1.9), Vector3.RIGHT, Vector2(2.6, 0.5), Color(0.9, 0.9, 0.85),
		A.painted(Color(0.06, 0.05, 0.08), 0.4), A.painted(Color(0.3, 0.3, 0.33), 0.35), 48)


## Closes the street's east end: a brick wall with a lit billboard, a
## vending machine and a few crates.
func _build_end_wall() -> void:
	var wx := STREET_X1 + 0.2
	_solid(Vector3(0.4, 5.0, 26.0), Vector3(wx, 2.5, STREET_Z), A.brick(Color(0.45, 0.4, 0.4), 0.8), 0.0, self)
	A.bbox(self, Vector3(0.1, 0.25, 26.0), Vector3(wx - 0.2, 5.0, STREET_Z), A.plain(Color(0.35, 0.35, 0.37), 0.7), 0.02)
	var steel := A.painted(Color(0.12, 0.12, 0.14), 0.45)
	# Off the centre line, so the island lamps never stand in front of it.
	var bz := STREET_Z - 1.0   # clear of the corner shop (its wall hid the left end), still off the lamps
	var l := _board_sign(self, "SCRAPLINE MARKET\nOPEN LATE  -  NO REFUNDS", Vector3(wx - 0.3, 3.3, bz), Vector3.LEFT, Vector2(3.6, 1.4), Color(1.0, 0.75, 0.35),
		A.painted(Color(0.1, 0.06, 0.08), 0.4), steel, 72)
	neon.append(l)
	for s: float in [-1.0, 1.0]:
		A.rod(self, Vector3(wx - 0.2, 4.45, bz + s * 1.2), Vector3(wx - 0.9, 4.65, bz + s * 1.2), 0.02, steel)
		A.mi(self, A.cyl_mesh(0.05, 0.11, 0.16, 12), Vector3(wx - 0.92, 4.6, bz + s * 1.2), steel, Vector3(0, 0, -0.9))
		A.mi(self, A.cyl_mesh(0.09, 0.09, 0.01, 12), Vector3(wx - 0.98, 4.55, bz + s * 1.2), A.glow(Color(1.0, 0.9, 0.7), 2.5), Vector3(0, 0, -0.9))
	# Vending machine: glowing front with rows of cans, a slot and a tray.
	var vp := Vector3(wx - 0.6, 0, STREET_Z + 2.1)
	_solid(Vector3(0.75, 1.9, 0.95), vp + Vector3(0, 0.95, 0), A.painted(Color(0.6, 0.1, 0.12), 0.35), 0.03, self)
	A.mi(self, A.box_mesh(Vector3(0.02, 1.1, 0.6)), vp + Vector3(-0.38, 1.25, -0.1), A.glow(Color(0.64, 0.76, 0.82), 0.48))
	for r in 4:
		for k in 4:
			A.cyl(self, 0.045, 0.14, vp + Vector3(-0.36, 0.85 + r * 0.26, -0.32 + k * 0.15), A.plain(Color.from_hsv(float(r * 4 + k) / 16.0, 0.7, 0.9), 0.3), Vector3.ZERO, 10)
	A.mi(self, A.box_mesh(Vector3(0.03, 0.15, 0.5)), vp + Vector3(-0.38, 0.4, -0.1), A.plain(Color(0.03, 0.03, 0.03), 0.8))
	var vl := _sign("FIZZ", vp + Vector3(-0.39, 1.75, -0.1), Color(1, 0.95, 0.9), 40, self)
	A.fit(vl, Vector2(0.55, 0.16))
	A.crate(self, Vector3(wx - 0.6, 0, STREET_Z - 0.9), Vector3(0.7, 0.7, 0.7), Color(0.75, 0.6, 0.42), "FRAGILE", 0.2)
	Services.transit_case(self, Vector3(wx - 0.6, 0.7, STREET_Z - 0.9), 0.101, Color("486e71"))


## Alleys between neighbouring shops: a plank fence across each, a few
## steps back from the street, with a bin and crates in front of it.
func _build_alleys() -> void:
	for side: int in [-1, 1]:
		var rects: Array[Rect2] = []
		for i in SHOPS.size():
			if int(SHOPS[i]["side"]) == side:
				rects.append(footprint(i))
		rects.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.x < b.position.x)
		for k in rects.size() - 1:
			var x0 := rects[k].end.x
			var x1 := rects[k + 1].position.x
			var gw := x1 - x0
			var fz := STREET_Z + side * (STREET_HALF + 3.4)
			var cx := (x0 + x1) / 2
			_solid(Vector3(gw, 2.0, 0.08), Vector3(cx, 1.0, fz), A.wood(Color(0.45, 0.34, 0.24), 0.2, 1.0), 0.0, self)
			for e: float in [-1.0, 1.0]:
				A.bbox(self, Vector3(0.1, 2.1, 0.1), Vector3(cx + e * (gw / 2 - 0.05), 1.05, fz), A.wood(Color(0.32, 0.24, 0.17), 0.2, 1.0), 0.01)
			for y: float in [0.4, 1.6]:
				A.bbox(self, Vector3(gw, 0.1, 0.05), Vector3(cx, y, fz - side * 0.06), A.wood(Color(0.32, 0.24, 0.17), 0.2, 1.0), 0.01)
			# Wheelie bin against one wall, crates against the other.
			var bin_m := A.plain(Color(0.15, 0.3, 0.45), 0.5)
			var bp := Vector3(x0 + 0.4, 0, fz - side * 0.45)
			_solid(Vector3(0.55, 1.0, 0.6), bp + Vector3(0, 0.5, 0), bin_m, 0.04, self)
			A.bbox(self, Vector3(0.6, 0.06, 0.66), bp + Vector3(0, 1.03, 0), A.plain(Color(0.1, 0.22, 0.32), 0.5), 0.02)
			var delivery := Vector3(x1 - 0.35, 0, fz - side * 0.5)
			if (side < 0) == (k == 0):
				Services.transit_case(self, delivery, -side * PI / 2, Color("8a4a32") if k else Color("577650"))
			else:
				A.crate(self, delivery, Vector3(0.5, 0.5, 0.5), Color(0.72, 0.6, 0.42), "", 0.15 * side)


func _build_drone() -> void:
	drone = Node3D.new()
	drone.name = "DeliveryDrone"
	add_child(drone)
	var body_m := A.painted(Color(0.3, 0.32, 0.36), 0.4)
	A.bbox(drone, Vector3(0.6, 0.18, 0.6), Vector3.ZERO, body_m, 0.04)
	A.mi(drone, A.box_mesh(Vector3(0.62, 0.04, 0.1)), Vector3(0, 0.05, -0.3), A.glow(HubUI.CYAN, 2.0))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			A.rod(drone, Vector3.ZERO, Vector3(sx * 0.45, 0.08, sz * 0.45), 0.02, A.metal(Color(0.25, 0.25, 0.27), 0.4))
			var rotor := Node3D.new()
			rotor.position = Vector3(sx * 0.45, 0.12, sz * 0.45)
			drone.add_child(rotor)
			A.mi(rotor, A.box_mesh(Vector3(0.4, 0.015, 0.05)), Vector3.ZERO, A.metal(Color(0.7, 0.7, 0.75), 0.3))
			A.mi(drone, A.torus_mesh(0.2, 0.22), rotor.position, A.plain(Color(0.15, 0.15, 0.17), 0.5))
			drone_rotors.append(rotor)
	A.rod(drone, Vector3(0, -0.05, 0), Vector3(0, -0.32, 0), 0.01, A.rubber())
	A.crate(drone, Vector3(0, -0.62, 0), Vector3(0.35, 0.3, 0.35), Color(0.8, 0.62, 0.4), "", 0.0)
	drone.position = _drone_point(0)
	_drone_from = drone.position
	_drone_to = _drone_point(1)
	_drone_stop = 1


func _drone_point(i: int) -> Vector3:
	return shop_xform(i % SHOPS.size()) * Vector3(FRONT_X - 1.4, 5.0, 0)


## Called by the broker after a purchase: the drone heads for Gearhead's.
func drone_deliver() -> void:
	_drone_from = drone.position
	_drone_to = _drone_point(0) + Vector3(0, -0.6, 0)
	_drone_stop = 0
	_drone_leg = 0.0


# ================================================================ animation
func _process(delta: float) -> void:
	t += delta
	for k in keepers:
		_animate_keeper(k, delta)
	for i in neon.size():
		var flick := 1.0
		if i == 1 and fmod(t, 7.0) < 0.25:   # the Exchange sign has a dodgy tube
			flick = 0.25 if fmod(t * 20.0, 2.0) < 1.0 else 1.0
		neon[i].modulate.a = flick * (0.9 + 0.1 * sin(t * 3.0 + i))
	for i in tags.size():
		tags[i].emission_energy_multiplier = BULB_ENERGY + 0.16 * sin(t * 2.5 + i * 0.7)
	for b in blades:
		b.rotation.x = sin(t * 1.1 + b.global_position.x) * 0.08
	if _beacon:
		_beacon.emission_energy_multiplier = 4.0 if fmod(t, 1.6) < 0.2 else 0.2
	_update_drone(delta)
	_greet_timer -= delta
	if _greet_timer <= 0.0:
		_greet_timer = 0.25
		check_greetings()


## Keepers say hello (by callsign) when the pilot wanders up to their stall.
func check_greetings() -> void:
	if hub == null or hub.pilot == null:
		return
	var pp := hub.pilot.global_position
	var focused := hub.is_focused()
	# Only the nearest keeper greets: GREET_R is wider than a stall, so the
	# neighbours would otherwise wave too.
	var nearest: Dictionary = {}
	var best := INF
	for k in keepers:
		var it: HubInteractable = interactables.get(String(k["key"]))
		if it == null:
			continue
		var d := Vector2(pp.x - it.global_position.x, pp.z - it.global_position.z).length()
		k["dist"] = d
		if d < best:
			best = d
			nearest = k
		if bool(k["near"]) and d > GREET_R + 2.5:
			k["near"] = false
	if not nearest.is_empty() and best < GREET_R and not focused and not bool(nearest["near"]):
		nearest["near"] = true
		greet(String(nearest["key"]))


func greet(key: String) -> void:
	var k: Dictionary = keeper_by_key.get(key, {})
	if k.is_empty():
		return
	var lines: Array = GREETINGS.get(key, ["Hey, %s."])
	var line := String(lines[_rng.randi() % lines.size()]) % String(HubState.profile.get("callsign", "pilot"))
	var bubble := HubFX.say(k["root"] as Node3D, line, 3.0, 2.2 if key == "ramen" else 1.986)
	if bubble and key != "ramen":
		# Centre the greeting under the awning, clear of the price card.
		bubble.position.x = 0.3
	k["last_line"] = line
	k["action"] = "wave"
	k["action_t"] = 1.0


func _animate_keeper(k: Dictionary, delta: float) -> void:
	var parts: Dictionary = k["parts"]
	var ph: float = k["phase"]
	var head := parts["head"] as Node3D
	var arm_r := parts["arm_r"] as Node3D
	var arm_l := parts["arm_l"] as Node3D
	var torso := parts["torso"] as Node3D
	var tt := t + ph
	var at: float = k["action_t"]
	var action := String(k["action"]) if at > 0.0 else ""
	if at > 0.0:
		k["action_t"] = at - delta
	(k["rag"] as Node3D).visible = String(k["idle"]) == "wipe" and action == ""
	# Defaults: breathing, glancing around.
	var hr := Vector3(sin(tt * 1.3) * 0.06, sin(tt * 0.6) * 0.5, 0)
	var ar := Vector3(0, 0, 0)
	var al := Vector3(0, 0, sin(tt * 0.9) * 0.1)
	var tr := Vector3(0, sin(tt * 0.5) * 0.08, 0)
	match action:
		"wave":
			ar = Vector3(0.3, 0, -2.6 + sin(tt * 14.0) * 0.35)
			hr = Vector3(0, 0, 0)
		"reach":
			ar = Vector3(1.4, 0, 0)
			al = Vector3(1.2, 0, 0)
			hr = Vector3(0.35, 0, 0)
			tr = Vector3(0.15, 0, 0)
		"inspect":
			ar = Vector3(1.1 + sin(tt * 3.0) * 0.1, 0, 0.25)
			al = Vector3(1.1 - sin(tt * 3.0) * 0.1, 0, -0.25)
			hr = Vector3(0.3, sin(tt * 1.5) * 0.25, 0)
		"nod":
			hr = Vector3(0.25 * absf(sin(tt * 9.0)), 0, 0)
			ar = Vector3(0.2, 0, 0)
		"ladle":
			ar = Vector3(1.0 + sin(tt * 6.0) * 0.25, 0, 0.3 + cos(tt * 6.0) * 0.2)
			hr = Vector3(0.35, 0, 0)
		"pull":
			ar = Vector3(0.9, 0, 0)
			hr = Vector3(0.2, 0, 0)
		_:
			match String(k["idle"]):
				"wipe":   # rag circles over the counter top
					ar = Vector3(0.95 + sin(tt * 2.4) * 0.12, 0, 0.15 + cos(tt * 2.4) * 0.3)
					hr.x = 0.25
				"tap":    # drums fingers on the register
					ar = Vector3(0.75 + absf(sin(tt * 7.0)) * 0.12, 0, 0.1)
				"stir":   # stirs the big pot
					ar = Vector3(0.85 + sin(tt * 2.0) * 0.1, 0, -0.35 + cos(tt * 2.0) * 0.15)
					hr.x = 0.2
	var s := minf(1.0, delta * 10.0)
	head.rotation = head.rotation.lerp(hr, s)
	arm_r.rotation = arm_r.rotation.lerp(ar, s)
	arm_l.rotation = arm_l.rotation.lerp(al, s)
	torso.rotation = torso.rotation.lerp(tr, s)


func _update_drone(delta: float) -> void:
	if drone == null:
		return
	for r in drone_rotors:
		r.rotation.y += delta * 40.0
	_drone_leg += delta
	var travel := 3.0
	var hover := 2.0
	if _drone_leg < travel:
		var u := smoothstep(0.0, 1.0, _drone_leg / travel)
		drone.position = _drone_from.lerp(_drone_to, u) + Vector3(0, sin(u * PI) * 0.8, 0)
		drone.rotation.z = (_drone_to.z - _drone_from.z) * 0.03 * sin(u * PI)
	elif _drone_leg < travel + hover:
		var h := (_drone_leg - travel) / hover
		drone.position = _drone_to + Vector3(0, -sin(h * PI) * 0.6 + sin(t * 3.0) * 0.05, 0)
		drone.rotation.z = 0.0
	else:
		_drone_leg = 0.0
		_drone_from = drone.position
		var next := _rng.randi_range(0, SHOPS.size() - 1)
		if next == _drone_stop:
			next = (next + 2) % SHOPS.size()
		_drone_stop = next
		_drone_to = _drone_point(next)


# ============================================================ in-world shops
## Gearhead's opens the trader screen (Tyler 12/16: Tarkov-style trading:
## goods grid, your stash grid, buy / sell / buyback tabs, deal totals).
## The in-world counter (broker.open()) is still built as the shop's set
## dressing and keeps working if called directly.
func open_broker() -> void:
	open_trader("broker")


const TraderScreen := preload("res://scripts/hub/vendors/trader_screen.gd")
var trader_screen: Control = null


## Opens the trader screen for "broker" or "quartermaster" and returns it.
func open_trader(kind: String, date: String = "") -> Control:
	var s: Control = TraderScreen.new()
	s.call("setup", kind, hub, date)
	trader_screen = s
	hub.open_panel(s)
	s.tree_exited.connect(_after_trade, CONNECT_ONE_SHOT)
	return s


## The shelves, mat and buyback shelf in Gearhead's shop follow the trade.
func _after_trade() -> void:
	if not is_inside_tree() or broker == null or not is_instance_valid(broker) or not broker.is_inside_tree():
		return
	for k in (broker.get("stock_nodes") as Array).size():
		broker.call("_refresh_stock_tag", k)
	broker.call("refresh_mat")
	broker.call("refresh_buyback")
	broker.call("_refresh_crate")


func open_exchange() -> void:
	exchange.call("open")


func open_board() -> void:
	board.call("open")


func open_ramen() -> void:
	ramen.call("open")


## Orders a bowl at the ramen bar (same as clicking its bell).
func order_ramen() -> bool:
	return bool(ramen.call("order"))


# ================================================================== panels
func _open(title: String, size: Vector2, accent: Color, fill: Callable) -> void:
	var w := HubUI.window(title, size, accent)
	_panel_body = w["body"]
	_panel_fill = fill
	fill.call(_panel_body)
	hub.open_panel(w["root"])


func _rerender() -> void:
	if _panel_body == null or not is_instance_valid(_panel_body):
		return
	for c in _panel_body.get_children():
		_panel_body.remove_child(c)
		c.queue_free()
	_panel_fill.call(_panel_body)


func _scroll(body: VBoxContainer) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(sc)
	var list := HubUI.vbox(6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	return list


func _row_label(text: String, w: float, color: Color = Color.WHITE, size: int = 16) -> Label:
	var l := HubUI.label(text, size, color)
	l.custom_minimum_size = Vector2(w, 0)
	l.clip_text = true
	return l


func _tab_button(text: String, active: bool, cb: Callable) -> Button:
	var b := HubUI.button(text, cb, 180)
	b.disabled = active
	return b


# --------------------------------------------------------------- tailor
## The fitting room at the back of the Threadbare Tailor (fitting_room.gd).
func open_tailor() -> void:
	tailor.call("open")


# ------------------------------------------------------- fame rank board
const RANK_BOARD_POS := Vector3(BACK_X - 0.32, 1.5, -0.6)
const RANK_BOARD_SIZE := Vector2(2.3, 1.2)


## Sarge's chalkboard on the Quartermaster's back wall: every Fame rank
## and what it adds to his shelf, with your rank lit and ticked (D6).
func _build_rank_board() -> void:
	rank_board = Node3D.new()
	rank_board.name = "RankBoard"
	rank_board.position = RANK_BOARD_POS
	rank_board.rotation.y = -PI / 2   # faces the street (-X)
	_cur.add_child(rank_board)
	A.bbox(rank_board, Vector3(RANK_BOARD_SIZE.x + 0.1, RANK_BOARD_SIZE.y + 0.1, 0.05), Vector3(0, 0, -0.03), A.painted(Color(0.32, 0.22, 0.12), 0.7), 0.01)
	A.mi(rank_board, A.box_mesh(Vector3(RANK_BOARD_SIZE.x, RANK_BOARD_SIZE.y, 0.02)), Vector3(0, 0, 0.0), A.painted(Color(0.1, 0.14, 0.11), 0.95))
	refresh_rank_board()
	if not HubState.fame_rank_up.is_connected(_on_fame_rank_up):
		HubState.fame_rank_up.connect(_on_fame_rank_up)


func _on_fame_rank_up(_rank: int) -> void:
	refresh_rank_board()


## What reaching rank r adds at the Quartermaster, e.g. "Steel Crate".
static func rank_board_line(r: int) -> String:
	var bits: Array[String] = []
	for e in Quartermaster.stock():
		if FameRank.line_rank(e) == r and r > 0:
			bits.append(Quartermaster.display_name(e) + "s")
		var extra: Dictionary = e.get("rank_daily", {})
		if extra.has(str(r)):
			bits.append("+%d %s a day" % [int(extra[str(r)]), Quartermaster.display_name(e)])
	if r == 0:
		return "Standard Red Yard supplies"
	return ", ".join(bits) if bits.size() > 0 else "Sarge nods at you"


func refresh_rank_board() -> void:
	if rank_board == null or not is_instance_valid(rank_board):
		return
	for c in rank_board.get_children():
		if c is Label3D:
			rank_board.remove_child(c)
			c.queue_free()
	var mine := FameRank.rank()
	var n := FameRank.count()
	var rows: Array = []
	var row_h := RANK_BOARD_SIZE.y / float(n + 1)
	var top := RANK_BOARD_SIZE.y / 2.0 - row_h / 2.0
	SignKit.on_board(rank_board, Transform3D(Basis(), Vector3(0, top, 0.012)), Vector2(RANK_BOARD_SIZE.x * 0.96, row_h * 0.9), 0.0,
		"SARGE'S LIST  -  FAME RANK", {"font_size": 72, "pixel": 0.003, "color": Color(0.95, 0.92, 0.8), "outline": 0, "name": "RankHead"})
	for r in n:
		var reached := r <= mine
		var mark := ">" if r == mine else ("+" if reached else " ")
		var txt := "%s %s (%d)  %s" % [mark, FameRank.rank_name(r).to_upper(), FameRank.threshold(r), rank_board_line(r)]
		var col := FameRank.color(r).lerp(Color.WHITE, 0.3) if reached else Color(0.55, 0.58, 0.55)
		rows.append(SignKit.on_board(rank_board, Transform3D(Basis(), Vector3(0, top - row_h * (r + 1), 0.012)), Vector2(RANK_BOARD_SIZE.x * 0.96, row_h * 0.85), 0.0,
			txt, {"font_size": 56, "pixel": 0.003, "color": col, "outline": 0, "name": "Rank%d" % r}))
	# One letter size for every row (the longest row sets it).
	var fs := 56
	for l in rows:
		fs = mini(fs, (l as Label3D).font_size)
	for l in rows:
		(l as Label3D).font_size = fs


# --------------------------------------------------------- quartermaster
func open_quartermaster() -> void:
	open_trader("quartermaster")


## The old list menu (kept for reference / tests that call it directly).
func open_quartermaster_list() -> void:
	_open("Quartermaster", Vector2(820, 520), SHOPS[5]["color"], _fill_quartermaster)


## C101: a supply sale started or ended. An open Quartermaster menu shows
## stale prices (and stale affordability), so draw it again.
func on_qm_sale_changed() -> void:
	if _panel_fill == _fill_quartermaster:
		_rerender()
	# The trader screen (Tyler 12/16) is how Quartermaster opens now: re-price it too.
	if trader_screen != null and is_instance_valid(trader_screen) and trader_screen.is_inside_tree() and String(trader_screen.get("trader")) == "quartermaster":
		trader_screen.call("refresh")


func _fill_quartermaster(body: VBoxContainer) -> void:
	body.add_child(HubUI.wrap_label("\"Red Yard runs? Smart pilots pack spares. Daily limits, no haggling.\"", 14, HubUI.DIM))
	body.add_child(HubUI.label("Fame rank: %s" % FameRank.progress_text(), 14, FameRank.color()))
	var top := HubUI.hbox()
	var bal := HubUI.label("You have " + HubUI.money(HubState.credits), 18, HubUI.ACCENT)
	bal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bal.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top.add_child(bal)
	body.add_child(top)
	var list := _scroll(body)
	var mod_head := false
	for e in Quartermaster.shelf():
		var id := String(e["id"])
		if bool(e.get("rotating", false)) and not mod_head:
			mod_head = true
			list.add_child(HubUI.label("MOD SHELF  ·  new mods every day", 15, HubUI.ACCENT))
		var row := HubUI.hbox()
		var nm := _row_label(Quartermaster.display_name(e), 170)
		if String(e.get("kind", "")) == "attachment":
			nm.modulate = Loot.tier_color(Attachments.tier(id)).lerp(Color.WHITE, 0.25)
		row.add_child(nm)
		var d := _row_label(String(e.get("desc", "")), 330, HubUI.DIM, 13)
		row.add_child(d)
		var left := Quartermaster.left_today(id)
		var lock := Quartermaster.rank_lock(id)
		if lock != "":
			d.text = "Fame rank %s needed.  %s" % [lock.trim_suffix(" rank"), d.text]
			d.modulate = HubUI.BAD
		row.add_child(_row_label("%d left" % left if lock == "" else "LOCKED", 70, HubUI.GOOD if left > 0 else HubUI.BAD, 14))
		var qp := Quartermaster.price(id)
		var off := HubEvents.qm_off(id)
		if off > 0.0:  # C101 supply sale
			d.text = "SALE -%d%% (was %d).  %s" % [int(round(off * 100.0)), int(e.get("price", 0)), d.text]
			d.modulate = HubEvents.color("qm_sale")
		var b := HubUI.button("Buy  " + HubUI.money(qp), func() -> void:
			var r := Quartermaster.buy(id, "", qp)
			hub.toast(String(r["msg"]))
			_rerender(), 150)
		b.disabled = left <= 0 or not HubState.can_afford("credits", qp)
		row.add_child(b)
		list.add_child(row)
	var lv := get_node_or_null("/root/LootVault")
	if lv:
		body.add_child(HubUI.label("Spare Recall Tags: %d  ·  Vault: %d / %d crates" % [int(lv.call("item_count", "recall_tag")), (lv.get("vault") as Array).size(), int(lv.get("vault_slots"))], 14, HubUI.DIM))


