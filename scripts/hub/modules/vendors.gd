extends Node3D
## Vendor Row: six open-fronted stalls on the east side of the plaza, all
## facing west toward it. North to south:
##   Gearhead's Salvage (parts broker), Scrap Exchange, Contract Board,
##   Threadbare Tailor (pilot cosmetics), Rust Ramen (food stall),
##   Quartermaster (Red Yard supplies: Recall Tags, tools, sealed crates).
## Rules live in scripts/hub/vendors/vendor_logic.gd and cosmetics.gd.
## The broker, exchange, contract board and ramen bar are in-world: walk up,
## press E and the camera settles on the counter (scripts/hub/vendors/
## broker_counter.gd, scrap_scale.gd, contract_wall.gd, ramen_bar.gd). The
## tailor and quartermaster keep their menus. Art (procedural textures,
## corrugated roofs, canvas awnings) comes from vendor_art.gd.

const BrokerCounter := preload("res://scripts/hub/vendors/broker_counter.gd")
const ScrapScale := preload("res://scripts/hub/vendors/scrap_scale.gd")
const ContractWall := preload("res://scripts/hub/vendors/contract_wall.gd")
const RamenBar := preload("res://scripts/hub/vendors/ramen_bar.gd")
const A := preload("res://scripts/hub/vendors/vendor_art.gd")

const FRONT_X := 31.0      # open shop fronts (west face)
const BACK_X := 40.0       # back wall
const COUNTER_X := 32.3
const KEEPER_X := 33.4
const USE_X := 30.4        # where the pilot stands to interact
const STALL_W := 4.0
const STALL_H := 4.4
const Z0 := -30.0
const GREET_R := 4.5
const SHOPS := [
	{"key": "broker", "name": "GEARHEAD'S SALVAGE", "color": Color(1.0, 0.6, 0.15), "awning": Color(0.75, 0.35, 0.1)},
	{"key": "exchange", "name": "SCRAP EXCHANGE", "color": Color(0.45, 1.0, 0.55), "awning": Color(0.2, 0.5, 0.3)},
	{"key": "board", "name": "CONTRACT BOARD", "color": Color(0.4, 0.95, 1.0), "awning": Color(0.15, 0.35, 0.5)},
	{"key": "tailor", "name": "THREADBARE TAILOR", "color": Color(1.0, 0.45, 0.85), "awning": Color(0.55, 0.2, 0.5)},
	{"key": "ramen", "name": "RUST RAMEN", "color": Color(1.0, 0.3, 0.25), "awning": Color(0.6, 0.12, 0.1)},
	{"key": "quartermaster", "name": "QUARTERMASTER", "color": Color(0.75, 0.9, 0.35), "awning": Color(0.3, 0.38, 0.18)},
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
var keepers: Array = []              # [{key, root, parts, phase, action, action_t, idle, near, last_line}]
var keeper_by_key: Dictionary = {}
var broker: Node3D                   # in-world counters (see preloads)
var exchange: Node3D
var board: Node3D
var ramen: Node3D
var neon: Array[Label3D] = []
var tags: Array = []                 # pulsing emissive materials
var blades: Array[Node3D] = []
var drone: Node3D
var drone_rotors: Array[Node3D] = []
var t: float = 0.0
var _drone_from: Vector3
var _drone_to: Vector3
var _drone_leg: float = 0.0
var _drone_stop: int = 0
var _greet_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

# Panel state (tailor + quartermaster menus)
var tailor_kind: String = "headset"
var _panel_body: VBoxContainer
var _panel_fill: Callable


func setup(p_hub: Hub) -> void:
	hub = p_hub
	_rng.seed = 4242
	for i in SHOPS.size():
		_build_stall(i)
	_build_street()
	_build_drone()


static func stall_z(i: int) -> float:
	return Z0 + STALL_W * (i + 0.5)


# ================================================================ building
func _sign(text: String, pos: Vector3, color: Color, size: int, parent: Node3D = null) -> Label3D:
	var l := hub.add_sign(text, pos, color, size, parent if parent else self)
	l.rotation.y = -PI / 2   # readable from the plaza (west)
	return l


## Box with collision, drawn with `mat` instead of a flat colour.
func _solid(size: Vector3, pos: Vector3, mat: Material, bevel: float = 0.0) -> StaticBody3D:
	var body := Hub.solid_box(self, size, pos, Color.WHITE)
	var mi := body.get_child(body.get_child_count() - 1) as MeshInstance3D
	if mi:
		if bevel > 0.0:
			mi.mesh = MeshKit.bevel_box(size, bevel)
		mi.material_override = mat
	return body


func _build_stall(i: int) -> void:
	var shop: Dictionary = SHOPS[i]
	var key: String = shop["key"]
	var col: Color = shop["color"]
	var awn_col: Color = shop["awning"]
	var zc := stall_z(i)
	var z_n := zc - STALL_W / 2
	var depth := BACK_X - FRONT_X
	var xc := (FRONT_X + BACK_X) / 2
	var steel := A.painted(Color(0.2, 0.2, 0.23).lerp(col, 0.05), 0.55)
	var dark_steel := A.painted(Color(0.11, 0.11, 0.13), 0.5)

	# Shell: diamond-plate floor, corrugated back/side walls, framed posts.
	A.mi(self, A.box_mesh(Vector3(depth, 0.04, STALL_W)), Vector3(xc, 0.03, zc), A.tread(Color(0.32, 0.31, 0.32).lerp(col, 0.04)))
	_solid(Vector3(0.3, STALL_H, STALL_W), Vector3(BACK_X, STALL_H / 2, zc), steel)
	var wall_sheet := A.corrugated(Color(0.42, 0.42, 0.46).lerp(col, 0.12))
	var back := A.mi(self, A.corrugated_mesh(Vector2(STALL_W - 0.1, STALL_H - 0.1), 18, 0.03), Vector3(BACK_X - 0.17, STALL_H / 2, zc), wall_sheet)
	back.basis = Basis(Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0))
	_solid(Vector3(0.3, 0.7, STALL_W), Vector3(BACK_X, STALL_H + 0.35, zc), steel)
	_solid(Vector3(depth, STALL_H, 0.25), Vector3(xc, STALL_H / 2, z_n), dark_steel)
	if i == SHOPS.size() - 1:
		_solid(Vector3(depth, STALL_H, 0.25), Vector3(xc, STALL_H / 2, z_n + STALL_W), dark_steel)
	for s: float in [-1.0, 1.0]:
		var side := A.mi(self, A.corrugated_mesh(Vector2(depth - 0.3, STALL_H - 0.1), 30, 0.025), Vector3(xc + 0.1, STALL_H / 2, zc + s * (STALL_W / 2 - 0.14)), wall_sheet)
		side.basis = Basis(Vector3(1, 0, 0), Vector3(0, 0, -s), Vector3(0, s, 0))
		# Front post (I-beam look) with a base plate and bolts.
		var pz := zc + s * (STALL_W / 2 - 0.08)
		A.bbox(self, Vector3(0.16, STALL_H, 0.16), Vector3(FRONT_X + 0.05, STALL_H / 2, pz), dark_steel, 0.02)
		A.bbox(self, Vector3(0.05, STALL_H - 0.2, 0.18), Vector3(FRONT_X - 0.05, STALL_H / 2, pz), A.metal(Color(0.3, 0.3, 0.32), 0.4), 0.01)
		A.bbox(self, Vector3(0.3, 0.04, 0.3), Vector3(FRONT_X + 0.05, 0.07, pz), dark_steel, 0.01)
		var bolts: Array[Vector3] = []
		for bx: float in [-0.11, 0.11]:
			for bz: float in [-0.11, 0.11]:
				bolts.append(Vector3(FRONT_X + 0.05 + bx, 0.09, pz + bz))
		A.rivets(self, bolts, Vector3.UP, 0.014)

	# Corrugated roof sloping toward the plaza, on a riveted fascia beam.
	var roof := A.mi(self, A.corrugated_mesh(Vector2(STALL_W + 0.2, depth + 0.9), 16, 0.035), Vector3(xc - 0.45, STALL_H + 0.42, zc), A.corrugated(Color(0.85, 0.82, 0.8)))
	roof.rotation = Vector3(0, PI / 2, 0)
	roof.rotate_object_local(Vector3.RIGHT, -0.03)
	var fascia := A.bbox(self, Vector3(0.3, 0.9, STALL_W), Vector3(FRONT_X, STALL_H - 0.3, zc), A.painted(Color(0.09, 0.09, 0.11), 0.45), 0.03)
	fascia.name = "Fascia"
	var rv: Array[Vector3] = []
	for k in 13:
		var rz := z_n + 0.15 + k * (STALL_W - 0.3) / 12.0
		rv.append(Vector3(FRONT_X - 0.155, STALL_H + 0.1, rz))
		rv.append(Vector3(FRONT_X - 0.155, STALL_H - 0.7, rz))
	A.rivets(self, rv, Vector3.LEFT, 0.012)
	# Neon tube on brackets + sign text.
	A.cyl(self, 0.025, STALL_W - 0.6, Vector3(FRONT_X - 0.2, STALL_H - 0.75, zc), A.glow(col, 2.6), Vector3(PI / 2, 0, 0), 8)
	for k in 4:
		A.mi(self, A.box_mesh(Vector3(0.06, 0.02, 0.02)), Vector3(FRONT_X - 0.17, STALL_H - 0.75, z_n + 0.5 + k * (STALL_W - 1.0) / 3.0), A.chrome())
	neon.append(_sign(String(shop["name"]), Vector3(FRONT_X - 0.17, STALL_H - 0.3, zc), col, 40))

	_build_awning(zc, awn_col)
	_build_bulbs(zc, col)

	# Hanging blade sign on chains, swinging gently.
	var blade := Node3D.new()
	blade.name = "Blade"
	blade.position = Vector3(FRONT_X - 2.0, STALL_H - 1.25, zc + STALL_W / 2 - 0.5)
	add_child(blade)
	var chain_m := A.metal(Color(0.5, 0.5, 0.52), 0.35)
	for cz: float in [-0.3, 0.3]:
		for k in 4:
			var link := A.mi(blade, A.torus_mesh(0.012, 0.03), Vector3(0, -0.04 - k * 0.075, cz), chain_m)
			link.rotation = Vector3(0, PI / 2 * (k % 2), PI / 2)
	A.bbox(blade, Vector3(0.08, 0.5, 0.86), Vector3(0, -0.55, 0), A.metal(Color(0.35, 0.33, 0.3), 0.4), 0.02)
	A.bbox(blade, Vector3(0.09, 0.42, 0.78), Vector3(0, -0.55, 0), A.painted(Color(0.07, 0.07, 0.09), 0.5), 0.01)
	var icon: String = {"broker": "PARTS", "exchange": "$ <> Sc", "board": "JOBS", "tailor": "STYLE", "ramen": "EAT", "quartermaster": "SUPPLY"}[key]
	var bl := hub.add_sign(icon, Vector3(-0.05, -0.55, 0), col, 36, blade)
	bl.rotation.y = -PI / 2
	blades.append(blade)

	Hub.light(self, Vector3(FRONT_X + 1.6, STALL_H - 0.6, zc), col.lerp(Color.WHITE, 0.35), 1.8, 7.5).shadow_enabled = false

	var prompt := ""
	var counter := Node3D.new()
	counter.position = Vector3(0, 0, zc)
	match key:
		"broker":
			_build_counter(zc, col)
			_build_keeper(key, zc, 101, col, "tap")
			_build_back_shelves(zc)
			counter.set_script(BrokerCounter)
			broker = counter
			prompt = "Trade parts at Gearhead's Salvage"
		"exchange":
			_build_counter(zc, col)
			_build_keeper(key, zc, 202, col, "wipe")
			_build_exchange_goods(zc)
			counter.set_script(ScrapScale)
			exchange = counter
			prompt = "Trade Scrap at the Scrap Exchange"
		"board":
			counter.set_script(ContractWall)
			board = counter
			prompt = "Check the Contract Board"
		"tailor":
			_build_counter(zc, col)
			_build_keeper(key, zc, 303, col, "wipe")
			_build_tailor_goods(zc)
			prompt = "Browse the Threadbare Tailor"
		"ramen":
			_build_counter(zc, col, true)
			_build_keeper(key, zc, 404, col, "stir")
			counter.set_script(RamenBar)
			ramen = counter
			prompt = "Order at Rust Ramen (%d Cr)" % VendorLogic.ramen_price()
		"quartermaster":
			_build_counter(zc, col)
			_build_keeper(key, zc, 505, col, "tap")
			_build_quartermaster_goods(zc)
			prompt = "Requisition at the Quartermaster"
	if counter.get_script() != null:
		counter.name = key.capitalize() + "Counter"
		add_child(counter)
		counter.call("init", self, keeper_by_key.get(key, {}))
		counter.call("build")
	else:
		counter.free()
	var it := HubInteractable.make(prompt, Callable(self, "open_" + key), 2.2)
	it.position = Vector3(USE_X, 0, zc)
	add_child(it)
	interactables[key] = it


## Canvas awning on a tube frame, with a scalloped valance along the front.
func _build_awning(zc: float, c: Color) -> void:
	var awn := Node3D.new()
	awn.position = Vector3(FRONT_X - 0.95, STALL_H - 1.05, zc)
	awn.rotation.z = deg_to_rad(-18)
	add_child(awn)
	var cream := Color(0.9, 0.86, 0.76)
	var sheet := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(STALL_W - 0.1, 1.95)
	sheet.mesh = pm
	sheet.material_override = A.awning(c, cream, 8)
	sheet.rotation.y = PI / 2
	awn.add_child(sheet)
	# Rolled hem bar + valance.
	A.cyl(awn, 0.025, STALL_W - 0.1, Vector3(-0.975, 0, 0), A.awning(c.darkened(0.2), c.darkened(0.2), 2), Vector3(PI / 2, 0, 0), 10)
	var val := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(STALL_W - 0.1, 0.3)
	val.mesh = qm
	val.material_override = A.valance(c, cream, 8)
	val.position = awn.transform * Vector3(-0.985, 0, 0) + Vector3(0, -0.14, 0)
	val.rotation = Vector3(0, -PI / 2, 0)
	add_child(val)
	# Frame: side arms and a front tube.
	var tube := A.metal(Color(0.55, 0.55, 0.58), 0.3)
	for s: float in [-1.0, 1.0]:
		A.rod(awn, Vector3(0.98, -0.03, s * (STALL_W / 2 - 0.08)), Vector3(-0.98, -0.03, s * (STALL_W / 2 - 0.08)), 0.015, tube)
	A.cyl(awn, 0.015, STALL_W - 0.1, Vector3(-0.96, -0.035, 0), tube, Vector3(PI / 2, 0, 0), 8)


## Cable strung along the fascia with warm bulbs (MultiMesh, one draw call).
func _build_bulbs(zc: float, col: Color) -> void:
	# Strung along the awning's front edge so they glow over the walkway.
	var edge := Vector3(FRONT_X - 0.95, STALL_H - 1.05, 0) + Basis(Vector3.BACK, deg_to_rad(-18)) * Vector3(-0.9, 0, 0) + Vector3(0, -0.3, 0)
	var a := Vector3(edge.x, edge.y, zc - STALL_W / 2 + 0.1)
	var b := Vector3(edge.x, edge.y, zc + STALL_W / 2 - 0.1)
	var pts := A.cable(self, a, b, 0.16, 0.008, A.rubber(), 8)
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
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(1.0, 0.85, 0.55).lerp(col, 0.2)
	bm.emission_enabled = true
	bm.emission = bm.albedo_color
	bm.emission_energy_multiplier = 2.5
	bulbs.material_override = bm
	add_child(bulbs)
	tags.append(bm)
	var sk := MultiMeshInstance3D.new()
	sk.multimesh = sockets
	sk.material_override = A.rubber()
	add_child(sk)


## Wooden counter: plank front on a riveted kick plate, a lacquered top with
## a brass rail, an under-lip glow strip and a few bits of clutter.
func _build_counter(zc: float, col: Color, bar: bool = false) -> void:
	var len := STALL_W - 1.0
	var body := _solid(Vector3(0.8, 1.05, len), Vector3(COUNTER_X, 0.525, zc), A.wood(Color(0.55, 0.38, 0.25) if not bar else Color(0.45, 0.2, 0.14), 0.25, 1.4), 0.02)
	body.name = "Counter"
	# Inset front panels.
	for k in 3:
		var pz := zc - len / 2 + (k + 0.5) * len / 3.0
		A.bbox(self, Vector3(0.03, 0.52, len / 3.0 - 0.18), Vector3(COUNTER_X - 0.405, 0.6, pz), A.wood(Color(0.42, 0.28, 0.18), 0.35, 1.4), 0.008)
	var kick := A.bbox(self, Vector3(0.84, 0.18, len + 0.04), Vector3(COUNTER_X, 0.09, zc), A.metal(Color(0.45, 0.45, 0.47), 0.45), 0.01)
	kick.name = "KickPlate"
	var rv: Array[Vector3] = []
	for k in 16:
		rv.append(Vector3(COUNTER_X - 0.425, 0.09, zc - len / 2 + 0.08 + k * (len - 0.16) / 15.0))
	A.rivets(self, rv, Vector3.LEFT, 0.01)
	var top := A.bbox(self, Vector3(1.0, 0.07, len + 0.12), Vector3(COUNTER_X, 1.075, zc), A.wood(Color(0.4, 0.22, 0.12), 0.9, 2.0), 0.02)
	top.name = "CounterTop"
	# Brass rail along the customer edge on little posts.
	A.cyl(self, 0.018, len + 0.05, Vector3(COUNTER_X - 0.56, 1.0, zc), A.brass(), Vector3(PI / 2, 0, 0), 10)
	for k in 5:
		A.rod(self, Vector3(COUNTER_X - 0.5, 1.0, zc - len / 2 + k * len / 4.0), Vector3(COUNTER_X - 0.56, 1.0, zc - len / 2 + k * len / 4.0), 0.01, A.brass())
	var strip := A.mi(self, A.box_mesh(Vector3(0.015, 0.015, len)), Vector3(COUNTER_X - 0.44, 1.03, zc), A.glow(col, 1.0))
	strip.name = "UnderGlow"
	# Wear: a darker scuffed patch where elbows rest.
	var scuff := StandardMaterial3D.new()
	scuff.albedo_color = Color(0.1, 0.06, 0.03, 0.35)
	scuff.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	scuff.albedo_texture = SurfaceMats.grime_tex()
	A.mi(self, A.box_mesh(Vector3(0.35, 0.002, 0.9)), Vector3(COUNTER_X - 0.25, 1.111, zc + 0.35), scuff)


## Floor-to-ceiling steel shelving on the back wall, with brackets and boxes.
func _build_back_shelves(zc: float) -> void:
	var steel := A.metal(Color(0.4, 0.4, 0.42), 0.4)
	var wood_m := A.wood(Color(0.5, 0.38, 0.26), 0.2, 1.5)
	for lvl in 3:
		var y := 0.7 + lvl * 0.9
		A.bbox(self, Vector3(0.7, 0.05, STALL_W - 0.6), Vector3(BACK_X - 0.5, y, zc), wood_m, 0.01)
		for k in 4:
			var bz := zc - (STALL_W / 2 - 0.4) + k * (STALL_W - 0.8) / 3.0
			# L bracket: a strut under the shelf into the wall.
			A.rod(self, Vector3(BACK_X - 0.2, y - 0.3, bz), Vector3(BACK_X - 0.75, y - 0.03, bz), 0.012, steel)
			A.mi(self, A.box_mesh(Vector3(0.03, 0.35, 0.04)), Vector3(BACK_X - 0.19, y - 0.15, bz), steel)
		for k in 5:
			var gz := zc - (STALL_W / 2 - 0.45) + k * (STALL_W - 0.9) / 4.0
			var gy := y + 0.03
			if (k + lvl) % 2 == 0:
				A.crate(self, Vector3(BACK_X - 0.5, gy, gz), Vector3(0.35, 0.28, 0.4), Color.from_hsv(0.08, 0.35, 0.75 + _rng.randf() * 0.2), ["", "BOLTS", "GEARS", "M8"][(k + lvl) % 4], 0.0)
			else:
				var c := A.cyl(self, 0.14, 0.3, Vector3(BACK_X - 0.5, gy + 0.15, gz), A.painted(Color.from_hsv(_rng.randf(), 0.4, 0.5), 0.5))
				A.cyl(self, 0.145, 0.03, Vector3(0, 0.13, 0), A.metal(Color(0.6, 0.6, 0.62), 0.35)).reparent(c, false)
	A.crate(self, Vector3(36.5, 0, zc + STALL_W / 2 - 0.7), Vector3(0.8, 0.8, 0.8), Color(0.8, 0.62, 0.42), "SALVAGE\nTHIS SIDE UP", 0.1)
	A.crate(self, Vector3(36.5, 0.8, zc + STALL_W / 2 - 0.75), Vector3(0.5, 0.45, 0.5), Color(0.75, 0.6, 0.4), "FRAGILE", -0.2)


func _build_exchange_goods(zc: float) -> void:
	# Scrap heap at the back and a rate ticker.
	var rust := A.painted(Color(0.45, 0.3, 0.2), 0.7)
	var grey := A.painted(Color(0.42, 0.42, 0.44), 0.55)
	for k in 22:
		var p := Vector3(_rng.randf_range(36.0, 39.2), _rng.randf_range(0.05, 0.7), zc + _rng.randf_range(-1.6, 1.6))
		var s := Vector3(_rng.randf_range(0.2, 0.6), _rng.randf_range(0.1, 0.4), _rng.randf_range(0.2, 0.6))
		var b := A.bbox(self, s, p, rust if k % 3 else grey, 0.02)
		b.rotation = Vector3(_rng.randf(), _rng.randf(), _rng.randf())
	for k in 3:
		A.cyl(self, 0.25, 0.08, Vector3(37 + k * 0.5, 0.75 + k * 0.05, zc + 0.6 - k * 0.5), grey, Vector3(_rng.randf(), 0, _rng.randf()), 20)
	A.bbox(self, Vector3(0.08, 0.85, 2.7), Vector3(BACK_X - 0.22, 2.6, zc), A.painted(Color(0.12, 0.12, 0.13), 0.4), 0.02)
	A.mi(self, A.box_mesh(Vector3(0.02, 0.72, 2.56)), Vector3(BACK_X - 0.27, 2.6, zc), A.plain(Color(0.02, 0.05, 0.03), 0.2))
	_sign("SCRAP %d -> %d CR\nCR %d -> 1 SCRAP" % [1, VendorLogic.scrap_rate(), VendorLogic.scrap_buy_rate()], Vector3(BACK_X - 0.29, 2.6, zc), HubUI.GOOD, 34)
	A.crate(self, Vector3(FRONT_X + 0.5, 0, zc + STALL_W / 2 - 0.55), Vector3(0.6, 0.55, 0.6), Color(0.75, 0.62, 0.42), "SCRAP\nWEIGHED", 0.15)


func _build_quartermaster_goods(zc: float) -> void:
	# Olive-drab ammo cans, a stack of sealed crates and a tag rack.
	var olive := A.painted(Color(0.3, 0.36, 0.2), 0.55)
	for k in 4:
		var can := A.bbox(self, Vector3(0.5, 0.35, 0.3), Vector3(36.0 + (k % 2) * 0.6, 0.18 + (k / 2) * 0.36, zc - 1.2 + k * 0.15), olive, 0.02)
		A.mi(can, A.box_mesh(Vector3(0.2, 0.03, 0.04)), Vector3(0, 0.19, 0), A.metal(Color(0.5, 0.5, 0.5), 0.4))
	A.crate(self, Vector3(38.6, 0, zc + 1.0), Vector3(0.8, 0.8, 0.8), Color(0.85, 0.65, 0.45), "RED YARD\nSUPPLY", 0.0)
	A.crate(self, Vector3(38.6, 0.8, zc + 1.0), Vector3(0.6, 0.6, 0.6), Color(0.6, 0.65, 0.7), "SEALED", 0.3)
	for k in 6:
		A.tag(self, Vector3(BACK_X - 0.2, 2.35, zc - 1.0 + k * 0.32), Vector2(0.1, 0.16), Color(0.85, 0.75, 0.3), 0.06)
	_sign("RECALL TAGS\nSEALED CRATES\nCUTTERS", Vector3(BACK_X - 0.25, 2.9, zc), Color(0.75, 0.9, 0.35), 26)
	_price_tag(Vector3(COUNTER_X - 0.42, 1.25, zc - 0.8), "TAGS\n%d CR" % int(Quartermaster.entry("recall_tag").get("price", 0)), Color(0.75, 0.9, 0.35))


func _build_tailor_goods(zc: float) -> void:
	# Mannequins showing off the locked styles.
	var shows := [[4, 2, 6], [6, 3, 4], [7, 2, 7]]
	for k in shows.size():
		var m := Node3D.new()
		m.position = Vector3(36.5 + (k % 2) * 1.6, 0.1, zc - 1.5 + k * 1.5)
		m.rotation.y = PI / 2
		add_child(m)
		A.cyl(m, 0.3, 0.08, Vector3(0, -0.05, 0), A.chrome(), Vector3.ZERO, 24)
		var s: Array = shows[k]
		PilotModel.build(m, {"body": 1, "skin": Color(0.85, 0.85, 0.88), "jacket": HubState.JACKET_COLORS[s[0]],
			"pants": Color(0.2, 0.2, 0.24), "headset": s[1], "visor": HubState.VISOR_COLORS[s[2]]})
	# Fabric rolls on a rack.
	for k in 4:
		A.cyl(self, 0.14, 1.2, Vector3(BACK_X - 0.4, 0.6, zc - 1.8 + k * 0.4), A.awning(Color.from_hsv(float(k) / 4.0, 0.6, 0.8), Color.from_hsv(float(k) / 4.0, 0.5, 0.6), 12))
	_price_tag(Vector3(COUNTER_X - 0.42, 1.25, zc - 1.0), "NEW\nVISORS", Color(1.0, 0.45, 0.85))
	_price_tag(Vector3(COUNTER_X - 0.42, 1.25, zc + 0.3), "CROWN RIG\n30 FAME", Color(1.0, 0.8, 0.2))


## A card tag on a string hanging off the counter edge, with a label above.
func _price_tag(pos: Vector3, text: String, col: Color) -> Label3D:
	A.tag(self, pos + Vector3(0, 0.12, 0), Vector2(0.3, 0.13), col.lerp(Color.WHITE, 0.55), 0.04)
	var l := _sign(text, pos + Vector3(-0.03, 0.2, 0), col.lerp(Color.WHITE, 0.4), 15)
	l.outline_size = 6
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	return l


func _build_keeper(key: String, zc: float, seed_value: int, col: Color, idle: String) -> void:
	var root := Node3D.new()
	root.name = "Keeper_" + key
	root.position = Vector3(KEEPER_X, 0, zc + 0.3)
	root.rotation.y = PI / 2   # face west
	add_child(root)
	var look := PilotModel.random_look(seed_value)
	look["headset"] = seed_value % 4
	look["visor"] = col
	var parts := PilotModel.build(root, look)
	# A rag in the right hand for wiping, a little apron for the cook.
	var rag := A.mi(parts["arm_r"] as Node3D, A.box_mesh(Vector3(0.12, 0.03, 0.14)), Vector3(0, -0.66, -0.03), A.awning(Color(0.85, 0.82, 0.7), Color(0.6, 0.2, 0.15), 6))
	rag.visible = idle == "wipe"
	if key == "ramen":
		A.mi(parts["torso"] as Node3D, A.box_mesh(Vector3(0.4, 0.5, 0.02)), Vector3(0, 0.15, -0.14), A.plain(Color(0.92, 0.9, 0.85), 0.9))
		A.mi(parts["head"] as Node3D, A.box_mesh(Vector3(0.3, 0.06, 0.3)), Vector3(0, 0.26, 0), A.awning(Color(0.92, 0.9, 0.85), Color(0.75, 0.12, 0.1), 4))
	var k := {"key": key, "root": root, "parts": parts, "phase": float(seed_value) * 0.37, "action": "", "action_t": 0.0,
		"idle": idle, "near": false, "last_line": "", "rag": rag, "home": root.position}
	keepers.append(k)
	keeper_by_key[key] = k


func _build_street() -> void:
	# Kerb strip, crates and a bench along the walkway in front of the row.
	A.bbox(self, Vector3(0.3, 0.12, 24), Vector3(21.0, 0.06, -18), A.painted(Color(0.3, 0.3, 0.33), 0.8), 0.02)
	A.mi(self, A.box_mesh(Vector3(9.6, 0.02, 24)), Vector3(26.0, 0.015, -18), A.plain(Color(0.17, 0.17, 0.2), 0.7))
	var stencils := ["PARTS", "HANDLE WITH CARE", "NOODLES"]
	var zs := [-27.5, -17.0, -11.5]
	for k in 3:
		A.crate(self, Vector3(22.0, 0, zs[k]), Vector3(0.6, 0.6, 0.6), Color(0.72, 0.6, 0.42), stencils[k], 0.2 * k)
	_solid(Vector3(0.6, 0.45, 2.0), Vector3(22.0, 0.225, -21.5), A.wood(Color(0.5, 0.36, 0.24), 0.3), 0.03)
	# Overhead cable strung across the row with little bulbs.
	var cable_pts := A.cable(self, Vector3(25.5, 5.25, -29.5), Vector3(25.5, 5.25, -6.5), 0.5, 0.01, A.rubber(), 12)
	for k in range(1, cable_pts.size() - 1):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color.from_hsv(float(k) / 12.0, 0.7, 1.0)
		m.emission_enabled = true
		m.emission = m.albedo_color
		m.emission_energy_multiplier = 2.0
		A.mi(self, A.sphere_mesh(0.06), cable_pts[k] + Vector3(0, -0.1, 0), m)
		tags.append(m)
	# Gantry over the walkway carrying the row's big neon name.
	var gm := A.painted(Color(0.18, 0.18, 0.2), 0.5)
	for z: float in [-24.0, -12.0]:
		_solid(Vector3(0.25, 6.4, 0.25), Vector3(21.2, 3.2, z), gm, 0.03)
	A.bbox(self, Vector3(0.3, 0.3, 12.6), Vector3(21.2, 6.3, -18.0), gm, 0.03)
	A.mi(self, A.box_mesh(Vector3(0.05, 0.06, 7.0)), Vector3(21.0, 5.25, -18.0), A.glow(HubUI.ACCENT, 2.0))
	neon.append(_sign("VENDOR ROW", Vector3(21.0, 5.75, -18.0), HubUI.ACCENT, 90))
	Hub.light(self, Vector3(24.0, 4.5, -18.0), Color(0.9, 0.7, 1.0), 1.2, 9.0).shadow_enabled = false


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
	return Vector3(FRONT_X - 1.4, 5.0, stall_z(i % SHOPS.size()))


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
		(tags[i] as StandardMaterial3D).emission_energy_multiplier = 2.0 + 0.6 * sin(t * 2.5 + i * 0.7)
	for b in blades:
		b.rotation.x = sin(t * 1.1 + b.position.z) * 0.08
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
	HubFX.say(k["root"] as Node3D, line, 3.0, 2.2)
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
func open_broker() -> void:
	broker.call("open")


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
func open_tailor() -> void:
	_open("Threadbare Tailor", Vector2(760, 560), SHOPS[3]["color"], _fill_tailor)


func _fill_tailor(body: VBoxContainer) -> void:
	var tabs := HubUI.hbox()
	for k in VendorCosmetics.KINDS:
		var kind: String = k
		var lbl: String = {"headset": "HEADSETS", "visor": "VISOR COLOURS", "jacket": "JACKETS"}[kind]
		tabs.add_child(_tab_button(lbl, tailor_kind == kind, func() -> void:
			tailor_kind = kind
			_rerender()))
	body.add_child(tabs)
	body.add_child(HubUI.label("You have %s    %s" % [HubUI.money(HubState.credits), HubUI.money(HubState.fame, "fame")], 16, HubUI.ACCENT))
	var list := _scroll(body)
	var worn := int(HubState.profile.get(tailor_kind, 0))
	for i in VendorCosmetics.option_count(tailor_kind):
		var idx: int = i
		var row := HubUI.hbox()
		var sw := ColorRect.new()
		sw.color = VendorCosmetics.option_color(tailor_kind, idx)
		sw.custom_minimum_size = Vector2(36, 28)
		row.add_child(sw)
		row.add_child(_row_label(VendorCosmetics.option_name(tailor_kind, idx), 200))
		var unlocked := VendorCosmetics.is_unlocked(tailor_kind, idx)
		if idx == worn:
			row.add_child(_row_label("Wearing", 150, HubUI.GOOD))
		elif unlocked:
			row.add_child(_row_label("Owned", 150, HubUI.DIM))
		else:
			row.add_child(_row_label(VendorCosmetics.cost_text(tailor_kind, idx), 150, HubUI.ACCENT))
		var b: Button
		if unlocked:
			b = HubUI.button("Wear", func() -> void:
				VendorCosmetics.apply(tailor_kind, idx)
				_rerender(), 120)
			b.disabled = idx == worn
		else:
			b = HubUI.button("Unlock", func() -> void:
				if VendorCosmetics.buy(tailor_kind, idx):
					hub.toast("Unlocked %s." % VendorCosmetics.option_name(tailor_kind, idx))
				else:
					hub.toast("You can't afford that yet.")
				_rerender(), 120)
		row.add_child(b)
		list.add_child(row)


# --------------------------------------------------------- quartermaster
func open_quartermaster() -> void:
	_open("Quartermaster", Vector2(820, 520), SHOPS[5]["color"], _fill_quartermaster)


func _fill_quartermaster(body: VBoxContainer) -> void:
	body.add_child(HubUI.wrap_label("\"Red Yard runs? Smart pilots pack spares. Daily limits, no haggling.\"", 14, HubUI.DIM))
	var top := HubUI.hbox()
	var bal := HubUI.label("You have " + HubUI.money(HubState.credits), 18, HubUI.ACCENT)
	bal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bal.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top.add_child(bal)
	body.add_child(top)
	var list := _scroll(body)
	for e in Quartermaster.stock():
		var id := String(e["id"])
		var row := HubUI.hbox()
		row.add_child(_row_label(Quartermaster.display_name(e), 170))
		var d := _row_label(String(e.get("desc", "")), 330, HubUI.DIM, 13)
		row.add_child(d)
		var left := Quartermaster.left_today(id)
		row.add_child(_row_label("%d left" % left, 70, HubUI.GOOD if left > 0 else HubUI.BAD, 14))
		var b := HubUI.button("Buy  " + HubUI.money(int(e.get("price", 0))), func() -> void:
			var r := Quartermaster.buy(id)
			hub.toast(String(r["msg"]))
			_rerender(), 150)
		b.disabled = left <= 0 or not HubState.can_afford("credits", int(e.get("price", 0)))
		row.add_child(b)
		list.add_child(row)
	var lv := get_node_or_null("/root/LootVault")
	if lv:
		body.add_child(HubUI.label("Spare Recall Tags: %d  ·  Vault: %d / %d crates" % [int(lv.call("item_count", "recall_tag")), (lv.get("vault") as Array).size(), int(lv.get("vault_slots"))], 14, HubUI.DIM))


