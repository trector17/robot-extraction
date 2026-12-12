extends Node3D
## Vendor Row: six open-fronted stalls on the east side of the plaza, all
## facing west toward it. North to south:
##   Gearhead's Salvage (parts broker), Scrap Exchange, Contract Board,
##   Threadbare Tailor (pilot cosmetics), Rust Ramen (food stall),
##   Quartermaster (Red Yard supplies: Recall Tags, tools, sealed crates).
## Rules live in scripts/hub/vendors/vendor_logic.gd and cosmetics.gd;
## this file builds the storefronts, shopkeepers, ambience and panels.

const FRONT_X := 31.0      # open shop fronts (west face)
const BACK_X := 40.0       # back wall
const COUNTER_X := 32.3
const KEEPER_X := 33.4
const USE_X := 30.4        # where the pilot stands to interact
const STALL_W := 4.0
const STALL_H := 4.4
const Z0 := -30.0
const SHOPS := [
	{"key": "broker", "name": "GEARHEAD'S SALVAGE", "color": Color(1.0, 0.6, 0.15), "awning": Color(0.75, 0.35, 0.1)},
	{"key": "exchange", "name": "SCRAP EXCHANGE", "color": Color(0.45, 1.0, 0.55), "awning": Color(0.2, 0.5, 0.3)},
	{"key": "board", "name": "CONTRACT BOARD", "color": Color(0.4, 0.95, 1.0), "awning": Color(0.15, 0.35, 0.5)},
	{"key": "tailor", "name": "THREADBARE TAILOR", "color": Color(1.0, 0.45, 0.85), "awning": Color(0.55, 0.2, 0.5)},
	{"key": "ramen", "name": "RUST RAMEN", "color": Color(1.0, 0.3, 0.25), "awning": Color(0.6, 0.12, 0.1)},
	{"key": "quartermaster", "name": "QUARTERMASTER", "color": Color(0.75, 0.9, 0.35), "awning": Color(0.3, 0.38, 0.18)},
]

var hub: Hub
var interactables: Dictionary = {}   # shop key -> HubInteractable
var keepers: Array = []              # [{"parts": Dictionary, "phase": float}]
var neon: Array[Label3D] = []
var tags: Array[MeshInstance3D] = []
var steam: Array[MeshInstance3D] = []
var blades: Array[Node3D] = []
var drone: Node3D
var drone_rotors: Array[Node3D] = []
var board_notes: Array[Label3D] = []
var broker_tags: Array[Label3D] = []
var t: float = 0.0
var _drone_from: Vector3
var _drone_to: Vector3
var _drone_leg: float = 0.0
var _drone_stop: int = 0
var _board_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

# Panel state
var broker_tab: String = "sell"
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
	_refresh_board_3d()
	_refresh_broker_tags()


static func stall_z(i: int) -> float:
	return Z0 + STALL_W * (i + 0.5)


# ================================================================ building
func _mat(c: Color, emissive: bool = false, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c.r, c.g, c.b, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 2.0
	return m


func _box(parent: Node3D, size: Vector3, pos: Vector3, c: Color, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = _mat(c, emissive)
	parent.add_child(mi)
	return mi


func _sign(text: String, pos: Vector3, color: Color, size: int, parent: Node3D = null) -> Label3D:
	var l := hub.add_sign(text, pos, color, size, parent if parent else self)
	l.rotation.y = -PI / 2   # readable from the plaza (west)
	return l


func _build_stall(i: int) -> void:
	var shop: Dictionary = SHOPS[i]
	var key: String = shop["key"]
	var col: Color = shop["color"]
	var zc := stall_z(i)
	var z_n := zc - STALL_W / 2
	var depth := BACK_X - FRONT_X
	var xc := (FRONT_X + BACK_X) / 2
	var wall := Color(0.16, 0.16, 0.19).lerp(col, 0.06)

	# Shell: floor, back wall, side walls (shared), roof, front fascia.
	_box(self, Vector3(depth, 0.04, STALL_W), Vector3(xc, 0.03, zc), Color(0.2, 0.19, 0.2).lerp(col, 0.05))
	Hub.solid_box(self, Vector3(0.3, STALL_H, STALL_W), Vector3(BACK_X, STALL_H / 2, zc), wall)
	Hub.solid_box(self, Vector3(depth, STALL_H, 0.25), Vector3(xc, STALL_H / 2, z_n), Color(0.13, 0.13, 0.15))
	if i == SHOPS.size() - 1:
		Hub.solid_box(self, Vector3(depth, STALL_H, 0.25), Vector3(xc, STALL_H / 2, z_n + STALL_W), Color(0.13, 0.13, 0.15))
	_box(self, Vector3(depth + 0.4, 0.25, STALL_W + 0.1), Vector3(xc - 0.2, STALL_H + 0.12, zc), Color(0.1, 0.1, 0.12))
	_box(self, Vector3(0.3, 0.9, STALL_W), Vector3(FRONT_X, STALL_H - 0.3, zc), Color(0.08, 0.08, 0.1))
	# Neon sign bar + text.
	_box(self, Vector3(0.06, 0.06, STALL_W - 0.6), Vector3(FRONT_X - 0.18, STALL_H - 0.75, zc), col, true)
	neon.append(_sign(String(shop["name"]), Vector3(FRONT_X - 0.2, STALL_H - 0.3, zc), col, 40))
	# Striped awning sloping toward the plaza.
	var awn := Node3D.new()
	awn.position = Vector3(FRONT_X - 0.95, STALL_H - 1.05, zc)
	awn.rotation.z = deg_to_rad(-18)
	add_child(awn)
	var stripes := 6
	for s in stripes:
		var sc: Color = shop["awning"] if s % 2 == 0 else Color(0.85, 0.82, 0.75)
		_box(awn, Vector3(1.9, 0.05, STALL_W / stripes), Vector3(0, 0, -STALL_W / 2 + (s + 0.5) * STALL_W / stripes), sc)
	for s in stripes:  # scalloped edge
		_box(awn, Vector3(0.05, 0.22, STALL_W / stripes * 0.8), Vector3(-0.95, -0.1, -STALL_W / 2 + (s + 0.5) * STALL_W / stripes), shop["awning"])
	# Hanging blade sign on chains, swinging gently.
	var blade := Node3D.new()
	blade.name = "Blade"
	blade.position = Vector3(FRONT_X - 2.0, STALL_H - 1.25, zc + STALL_W / 2 - 0.5)
	add_child(blade)
	_box(blade, Vector3(0.02, 0.35, 0.02), Vector3(0, -0.17, -0.3), Color(0.3, 0.3, 0.3))
	_box(blade, Vector3(0.02, 0.35, 0.02), Vector3(0, -0.17, 0.3), Color(0.3, 0.3, 0.3))
	_box(blade, Vector3(0.06, 0.45, 0.8), Vector3(0, -0.55, 0), Color(0.08, 0.08, 0.1))
	var icon: String = {"broker": "PARTS", "exchange": "$ <> Sc", "board": "JOBS", "tailor": "STYLE", "ramen": "EAT", "quartermaster": "SUPPLY"}[key]
	var bl := hub.add_sign(icon, Vector3(-0.04, -0.55, 0), col, 36, blade)
	bl.rotation.y = -PI / 2
	blades.append(blade)

	Hub.light(self, Vector3(FRONT_X + 1.6, STALL_H - 0.6, zc), col.lerp(Color.WHITE, 0.35), 1.8, 7.5).shadow_enabled = false

	var prompt := ""
	match key:
		"broker":
			_build_counter(zc, col)
			_build_keeper(zc, 101, col)
			_build_broker_goods(zc)
			prompt = "Trade parts at Gearhead's Salvage"
		"exchange":
			_build_counter(zc, col)
			_build_keeper(zc, 202, col)
			_build_exchange_goods(zc)
			prompt = "Trade Scrap at the Scrap Exchange"
		"board":
			_build_board(zc)
			prompt = "Check the Contract Board"
		"tailor":
			_build_counter(zc, col)
			_build_keeper(zc, 303, col)
			_build_tailor_goods(zc)
			prompt = "Browse the Threadbare Tailor"
		"ramen":
			_build_counter(zc, col)
			_build_keeper(zc, 404, col)
			_build_ramen_goods(zc)
			prompt = "Order at Rust Ramen (%d Cr)" % VendorLogic.ramen_price()
		"quartermaster":
			_build_counter(zc, col)
			_build_keeper(zc, 505, col)
			_build_quartermaster_goods(zc)
			prompt = "Requisition at the Quartermaster"
	var it := HubInteractable.make(prompt, Callable(self, "open_" + key), 2.2)
	it.position = Vector3(USE_X, 0, zc)
	add_child(it)
	interactables[key] = it



func _build_counter(zc: float, col: Color) -> void:
	Hub.solid_box(self, Vector3(0.8, 1.05, STALL_W - 1.0), Vector3(COUNTER_X, 0.525, zc), Color(0.22, 0.2, 0.2))
	_box(self, Vector3(0.95, 0.06, STALL_W - 0.9), Vector3(COUNTER_X, 1.08, zc), Color(0.35, 0.33, 0.32))
	_box(self, Vector3(0.04, 0.05, STALL_W - 1.0), Vector3(COUNTER_X - 0.42, 0.85, zc), col, true)  # glow strip


func _build_keeper(zc: float, seed_value: int, col: Color) -> void:
	var root := Node3D.new()
	root.position = Vector3(KEEPER_X, 0, zc + 0.3)
	root.rotation.y = PI / 2   # face west
	add_child(root)
	var look := PilotModel.random_look(seed_value)
	look["headset"] = seed_value % 4
	look["visor"] = col
	var parts := PilotModel.build(root, look)
	keepers.append({"parts": parts, "phase": float(seed_value) * 0.37})


func _price_tag(pos: Vector3, text: String, col: Color) -> Label3D:
	var tag := _box(self, Vector3(0.03, 0.14, 0.32), pos, col, true)
	tags.append(tag)
	var l := _sign(text, pos + Vector3(-0.03, 0.2, 0), col.lerp(Color.WHITE, 0.4), 15)
	l.outline_size = 6
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	return l


func _crate(pos: Vector3, s: float, c: Color) -> void:
	_box(self, Vector3(s, s, s), pos + Vector3(0, s / 2, 0), c)
	_box(self, Vector3(s + 0.02, 0.06, s + 0.02), pos + Vector3(0, s * 0.8, 0), c.darkened(0.4))


func _build_broker_goods(zc: float) -> void:
	# Shelving along the back wall stacked with salvaged parts.
	for lvl in 3:
		_box(self, Vector3(0.7, 0.06, STALL_W - 0.6), Vector3(BACK_X - 0.5, 0.7 + lvl * 0.9, zc), Color(0.3, 0.28, 0.25))
		for k in 5:
			var gz := zc - (STALL_W / 2 - 0.45) + k * (STALL_W - 0.9) / 4.0
			var gy := 0.73 + lvl * 0.9
			if (k + lvl) % 2 == 0:
				_box(self, Vector3(0.35, 0.3, 0.4), Vector3(BACK_X - 0.5, gy + 0.15, gz), Color.from_hsv(_rng.randf(), 0.3, 0.5))
			else:
				RobotBuilder.add_cylinder(self, 0.16, 0.3, Vector3(BACK_X - 0.5, gy + 0.15, gz), Vector3.ZERO, Color(0.45, 0.45, 0.5))
	_crate(Vector3(FRONT_X + 0.4, 0, zc - STALL_W / 2 + 0.6), 0.7, Color(0.45, 0.33, 0.2))
	_crate(Vector3(FRONT_X + 0.4, 0.7, zc - STALL_W / 2 + 0.6), 0.45, Color(0.5, 0.38, 0.22))
	_crate(Vector3(36.5, 0, zc + STALL_W / 2 - 0.6), 0.8, Color(0.4, 0.3, 0.2))
	# Price tags for today's stock (refreshed by _refresh_broker_tags).
	for k in 3:
		broker_tags.append(_price_tag(Vector3(COUNTER_X - 0.42, 1.25, zc - 1.2 + k * 1.2), "", HubUI.ACCENT))


func _build_exchange_goods(zc: float) -> void:
	# Scrap heap and a big scale.
	for k in 14:
		var p := Vector3(_rng.randf_range(35.5, 39.0), _rng.randf_range(0.05, 0.6), zc + _rng.randf_range(-1.8, 1.8))
		var b := _box(self, Vector3(_rng.randf_range(0.2, 0.6), _rng.randf_range(0.1, 0.4), _rng.randf_range(0.2, 0.6)), p, Color.from_hsv(0.08, 0.3, _rng.randf_range(0.3, 0.6)))
		b.rotation = Vector3(_rng.randf(), _rng.randf(), _rng.randf())
	RobotBuilder.add_cylinder(self, 0.06, 0.5, Vector3(COUNTER_X, 1.35, zc + 1.2), Vector3.ZERO, Color(0.6, 0.55, 0.3))
	_box(self, Vector3(0.05, 0.05, 0.9), Vector3(COUNTER_X, 1.6, zc + 1.2), Color(0.6, 0.55, 0.3))
	for s in [-0.45, 0.45]:
		RobotBuilder.add_cylinder(self, 0.18, 0.04, Vector3(COUNTER_X, 1.35, zc + 1.2 + s), Vector3.ZERO, Color(0.7, 0.65, 0.35))
	_price_tag(Vector3(COUNTER_X - 0.42, 1.25, zc - 1.0), "WE BUY\n1 SC = %d CR" % VendorLogic.scrap_rate(), HubUI.GOOD)
	_price_tag(Vector3(COUNTER_X - 0.42, 1.25, zc + 0.2), "WE SELL\n1 SC = %d CR" % VendorLogic.scrap_buy_rate(), HubUI.ACCENT)
	# Rate ticker screen on the back wall.
	_box(self, Vector3(0.05, 0.8, 2.6), Vector3(BACK_X - 0.2, 2.6, zc), Color(0.03, 0.06, 0.04))
	_sign("SCRAP %d -> %d CR\nCR %d -> 1 SCRAP" % [1, VendorLogic.scrap_rate(), VendorLogic.scrap_buy_rate()], Vector3(BACK_X - 0.25, 2.6, zc), HubUI.GOOD, 34)


func _build_quartermaster_goods(zc: float) -> void:
	# Olive-drab ammo cans, a stack of sealed crates and a tag rack.
	for k in 4:
		_box(self, Vector3(0.5, 0.35, 0.3), Vector3(36.0 + (k % 2) * 0.6, 0.18 + (k / 2) * 0.36, zc - 1.2 + k * 0.15), Color(0.3, 0.36, 0.2))
	_crate(Vector3(38.6, 0, zc + 1.0), 0.8, Color(0.55, 0.4, 0.25))
	_crate(Vector3(38.6, 0.8, zc + 1.0), 0.6, Color(0.45, 0.5, 0.55))
	for k in 6:
		_box(self, Vector3(0.03, 0.18, 0.1), Vector3(BACK_X - 0.2, 2.2, zc - 1.0 + k * 0.32), Color(0.85, 0.75, 0.3), true)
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
		RobotBuilder.add_cylinder(m, 0.3, 0.1, Vector3(0, -0.05, 0), Vector3.ZERO, Color(0.25, 0.25, 0.28))
		var s: Array = shows[k]
		PilotModel.build(m, {"body": 1, "skin": Color(0.85, 0.85, 0.88), "jacket": HubState.JACKET_COLORS[s[0]],
			"pants": Color(0.2, 0.2, 0.24), "headset": s[1], "visor": HubState.VISOR_COLORS[s[2]]})
	# Fabric rolls.
	for k in 4:
		RobotBuilder.add_cylinder(self, 0.14, 1.2, Vector3(BACK_X - 0.4, 0.6, zc - 1.8 + k * 0.4), Vector3.ZERO, Color.from_hsv(float(k) / 4.0, 0.6, 0.8))
	_price_tag(Vector3(COUNTER_X - 0.42, 1.25, zc - 1.0), "NEW\nVISORS", Color(1.0, 0.45, 0.85))
	_price_tag(Vector3(COUNTER_X - 0.42, 1.25, zc + 0.3), "CROWN RIG\n30 FAME", Color(1.0, 0.8, 0.2))


func _build_ramen_goods(zc: float) -> void:
	# Big pot on a burner, with rising steam puffs.
	var pot := Vector3(COUNTER_X + 0.05, 1.11, zc - 1.0)
	RobotBuilder.add_cylinder(self, 0.32, 0.45, pot + Vector3(0, 0.22, 0), Vector3.ZERO, Color(0.55, 0.55, 0.58))
	var broth := RobotBuilder.add_cylinder(self, 0.28, 0.02, pot + Vector3(0, 0.45, 0), Vector3.ZERO, Color(0.9, 0.6, 0.3))
	broth.material_override = _mat(Color(0.9, 0.6, 0.3), true)
	for k in 10:
		var puff := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.12
		sm.height = 0.24
		puff.mesh = sm
		var pm := _mat(Color(0.95, 0.95, 1.0), false, 0.25)
		pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		puff.material_override = pm
		puff.position = pot + Vector3(0, 0.5 + k * 0.12, 0)
		puff.set_meta("base", pot + Vector3(0, 0.5, 0))
		puff.set_meta("off", fmod(float(k) * 0.37, 1.0))
		add_child(puff)
		steam.append(puff)
	# Bowls on the counter, paper lanterns, stools out front.
	for k in 3:
		RobotBuilder.add_cylinder(self, 0.12, 0.08, Vector3(COUNTER_X - 0.15, 1.15, zc + 0.2 + k * 0.45), Vector3.ZERO, Color(0.9, 0.9, 0.85))
	for k in 3:
		var lz := zc - 1.6 + k * 1.6
		_box(self, Vector3(0.01, 0.5, 0.01), Vector3(FRONT_X - 0.1, STALL_H - 1.2, lz), Color(0.2, 0.2, 0.2))
		var lan := MeshInstance3D.new()
		var sm2 := SphereMesh.new()
		sm2.radius = 0.2
		sm2.height = 0.35
		lan.mesh = sm2
		lan.material_override = _mat(Color(1.0, 0.35, 0.2), true)
		lan.position = Vector3(FRONT_X - 0.1, STALL_H - 1.55, lz)
		add_child(lan)
		tags.append(lan)
	for k in 2:
		RobotBuilder.add_cylinder(self, 0.2, 0.55, Vector3(FRONT_X + 0.35, 0.28, zc + 0.4 + k * 0.9), Vector3.ZERO, Color(0.5, 0.15, 0.1))
	_price_tag(Vector3(COUNTER_X - 0.42, 1.25, zc + 1.6), "BOWL\n%d CR" % VendorLogic.ramen_price(), Color(1.0, 0.5, 0.3))
	_box(self, Vector3(0.05, 0.9, 1.6), Vector3(BACK_X - 0.2, 2.3, zc + 0.6), Color(0.08, 0.04, 0.03))
	_sign("MENU\nRUST RAMEN .... %d\nGEAR GYOZA ... SOLD OUT\nOIL TEA ...... ASK" % VendorLogic.ramen_price(), Vector3(BACK_X - 0.25, 2.3, zc + 0.6), Color(1.0, 0.8, 0.6), 22)


func _build_board(zc: float) -> void:
	var bx := 34.0
	Hub.solid_box(self, Vector3(0.2, 2.6, 3.6), Vector3(bx, 2.1, zc), Color(0.25, 0.18, 0.12))
	for s in [-1.85, 1.85]:
		Hub.solid_box(self, Vector3(0.18, 3.4, 0.18), Vector3(bx, 1.7, zc + s), Color(0.2, 0.2, 0.22))
	_box(self, Vector3(0.05, 0.06, 3.6), Vector3(bx - 0.13, 3.43, zc), HubUI.CYAN, true)
	_sign("DAILY CONTRACTS", Vector3(bx - 0.14, 3.15, zc), HubUI.CYAN, 40)
	for k in 4:
		var nz := zc - 1.35 + k * 0.9
		_box(self, Vector3(0.03, 1.5, 0.82), Vector3(bx - 0.12, 2.0, nz), Color(0.9, 0.86, 0.72))
		var note := _sign("", Vector3(bx - 0.15, 2.0, nz), Color(0.1, 0.1, 0.12), 13)
		note.outline_size = 0
		note.width = 74
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		board_notes.append(note)
	_sign("Refreshes daily", Vector3(bx - 0.14, 1.0, zc), HubUI.DIM, 22)


func _build_street() -> void:
	# Kerb strip, crates and a bench along the walkway in front of the row.
	_box(self, Vector3(0.3, 0.12, 24), Vector3(21.0, 0.06, -18), Color(0.3, 0.3, 0.33))
	_box(self, Vector3(9.6, 0.02, 24), Vector3(26.0, 0.015, -18), Color(0.17, 0.17, 0.2))
	for z in [-27.5, -17.0, -11.5]:
		_crate(Vector3(22.0, 0, z), 0.6, Color(0.35, 0.3, 0.22))
	Hub.solid_box(self, Vector3(0.6, 0.45, 2.0), Vector3(22.0, 0.225, -21.5), Color(0.3, 0.22, 0.15))
	# Overhead cable strung across the row with little bulbs.
	for k in 12:
		var z := -29.0 + k * 2.0
		var b := _box(self, Vector3(0.1, 0.1, 0.1), Vector3(25.5, 5.2 - sin(float(k) / 11.0 * PI) * 0.4, z), Color.from_hsv(float(k) / 12.0, 0.7, 1.0), true)
		tags.append(b)
	# Gantry over the walkway carrying the row's big neon name.
	for z in [-24.0, -12.0]:
		Hub.solid_box(self, Vector3(0.25, 6.4, 0.25), Vector3(21.2, 3.2, z), Color(0.18, 0.18, 0.2))
	_box(self, Vector3(0.3, 0.3, 12.6), Vector3(21.2, 6.3, -18.0), Color(0.18, 0.18, 0.2))
	_box(self, Vector3(0.05, 0.06, 7.0), Vector3(21.0, 5.25, -18.0), HubUI.ACCENT, true)
	neon.append(_sign("VENDOR ROW", Vector3(21.0, 5.75, -18.0), HubUI.ACCENT, 90))
	Hub.light(self, Vector3(24.0, 4.5, -18.0), Color(0.9, 0.7, 1.0), 1.2, 9.0).shadow_enabled = false


func _build_drone() -> void:
	drone = Node3D.new()
	drone.name = "DeliveryDrone"
	add_child(drone)
	_box(drone, Vector3(0.6, 0.18, 0.6), Vector3.ZERO, Color(0.3, 0.32, 0.36))
	_box(drone, Vector3(0.62, 0.04, 0.1), Vector3(0, 0.05, -0.3), HubUI.CYAN, true)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_box(drone, Vector3(0.05, 0.05, 0.4), Vector3(sx * 0.32, 0.05, sz * 0.32), Color(0.2, 0.2, 0.22)).rotation.y = PI / 4 * sx * sz
			var rotor := Node3D.new()
			rotor.position = Vector3(sx * 0.45, 0.12, sz * 0.45)
			drone.add_child(rotor)
			_box(rotor, Vector3(0.4, 0.015, 0.05), Vector3.ZERO, Color(0.7, 0.7, 0.75))
			drone_rotors.append(rotor)
	_box(drone, Vector3(0.02, 0.25, 0.02), Vector3(0, -0.2, 0), Color(0.2, 0.2, 0.2))
	_box(drone, Vector3(0.35, 0.3, 0.35), Vector3(0, -0.48, 0), Color(0.6, 0.45, 0.25))  # parcel
	drone.position = _drone_point(0)
	_drone_from = drone.position
	_drone_to = _drone_point(1)
	_drone_stop = 1


func _drone_point(i: int) -> Vector3:
	return Vector3(FRONT_X - 1.4, 5.0, stall_z(i % SHOPS.size()))


# ================================================================ animation
func _process(delta: float) -> void:
	t += delta
	for k in keepers:
		var parts: Dictionary = k["parts"]
		var ph: float = k["phase"]
		(parts["head"] as Node3D).rotation.y = sin(t * 0.6 + ph) * 0.5
		(parts["head"] as Node3D).rotation.x = sin(t * 1.3 + ph) * 0.06
		(parts["arm_r"] as Node3D).rotation.x = -0.4 + sin(t * 2.1 + ph) * 0.35
		(parts["arm_l"] as Node3D).rotation.z = sin(t * 0.9 + ph) * 0.1
		(parts["torso"] as Node3D).rotation.y = sin(t * 0.5 + ph) * 0.08
	for i in neon.size():
		var flick := 1.0
		if i == 1 and fmod(t, 7.0) < 0.25:   # the Exchange sign has a dodgy tube
			flick = 0.25 if fmod(t * 20.0, 2.0) < 1.0 else 1.0
		neon[i].modulate.a = flick * (0.9 + 0.1 * sin(t * 3.0 + i))
	for i in tags.size():
		var m := tags[i].material_override as StandardMaterial3D
		if m:
			m.emission_energy_multiplier = 1.5 + 0.8 * sin(t * 2.5 + i * 0.7)
	for b in blades:
		b.rotation.x = sin(t * 1.1 + b.position.z) * 0.08
	for p in steam:
		var base: Vector3 = p.get_meta("base")
		var u := fmod(t * 0.35 + float(p.get_meta("off")), 1.0)
		p.position = base + Vector3(sin(u * 6.0 + base.z) * 0.12, u * 1.6, cos(u * 5.0) * 0.1)
		p.scale = Vector3.ONE * (0.6 + u * 1.6)
		(p.material_override as StandardMaterial3D).albedo_color.a = 0.22 * (1.0 - u) * minf(1.0, u * 6.0)
	_update_drone(delta)
	_board_timer -= delta
	if _board_timer <= 0.0:
		_board_timer = 1.0
		_refresh_board_3d()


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
		_drone_from = _drone_to
		var next := _rng.randi_range(0, SHOPS.size() - 1)
		if next == _drone_stop:
			next = (next + 2) % SHOPS.size()
		_drone_stop = next
		_drone_to = _drone_point(next)


func _refresh_board_3d() -> void:
	if board_notes.is_empty():
		return
	var st := VendorLogic.contracts_state()
	var offers: Array = st["offers"]
	for k in board_notes.size():
		if k >= offers.size():
			board_notes[k].text = ""
			continue
		var cid := String(offers[k])
		var def := VendorLogic.contract_def(cid)
		var status := VendorLogic.contract_status(cid)
		var line := ""
		match status:
			"offered": line = "OPEN"
			"active": line = "%d / %d" % [VendorLogic.contract_progress(cid), int(def["target"])]
			"ready": line = "DONE! CLAIM"
			"claimed": line = "PAID"
		board_notes[k].text = "%s\n\n%s\n\n%s" % [String(def["text"]).to_upper(), VendorLogic.reward_text(def), line]


func _refresh_broker_tags() -> void:
	var stock := VendorLogic.daily_stock()
	for k in broker_tags.size():
		if k < stock.size():
			var e: Dictionary = stock[k]
			broker_tags[k].text = "%s\n%d CR" % [PartDB.part_name(String(e["id"])).to_upper(), int(e["price"])]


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


# --------------------------------------------------------------- broker
func open_broker() -> void:
	_open("Gearhead's Salvage", Vector2(860, 580), SHOPS[0]["color"], _fill_broker)


func _fill_broker(body: VBoxContainer) -> void:
	var tabs := HubUI.hbox()
	tabs.add_child(_tab_button("SELL", broker_tab == "sell", func() -> void:
		broker_tab = "sell"
		_rerender()))
	tabs.add_child(_tab_button("BUY  (today's stock)", broker_tab == "buy", func() -> void:
		broker_tab = "buy"
		_rerender()))
	var bal := HubUI.label("You have " + HubUI.money(HubState.credits), 18, HubUI.ACCENT)
	bal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bal.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tabs.add_child(bal)
	body.add_child(tabs)
	if broker_tab == "sell":
		body.add_child(HubUI.wrap_label("\"I'll take anything that isn't bolted to your bot. And nothing junk-grade, I have standards.\"", 14, HubUI.DIM))
		var list := _scroll(body)
		var ids := VendorLogic.stash_ids()
		if ids.is_empty():
			list.add_child(HubUI.label("Your stash is empty.", 16, HubUI.DIM))
		for id in ids:
			var row := HubUI.hbox()
			row.add_child(_row_label(PartDB.part_name(id), 220))
			row.add_child(_row_label(PartDB.tier_name(id), 100, HubUI.DIM))
			row.add_child(_row_label("owned %d  free %d" % [GameState.owned(id), VendorLogic.free_count(id)], 170, HubUI.DIM))
			row.add_child(_row_label(HubUI.money(VendorLogic.sell_price(id)), 100, HubUI.ACCENT))
			var why := VendorLogic.sell_block_reason(id)
			var pid := id
			var b := HubUI.button("Sell 1" if why == "" else why, func() -> void: _do_sell(pid), 160)
			b.disabled = why != ""
			row.add_child(b)
			list.add_child(row)
	else:
		body.add_child(HubUI.wrap_label("Fresh off the salvage barges. Stock rotates daily (%s)." % VendorLogic.today(), 14, HubUI.DIM))
		var list := _scroll(body)
		for e in VendorLogic.daily_stock():
			var id := String(e["id"])
			var row := HubUI.hbox()
			row.add_child(_row_label(PartDB.part_name(id), 220))
			row.add_child(_row_label(PartDB.tier_name(id), 100, HubUI.DIM))
			row.add_child(_row_label("%d left  (own %d)" % [VendorLogic.stock_left(id), GameState.owned(id)], 170, HubUI.DIM))
			row.add_child(_row_label(HubUI.money(int(e["price"])), 100, HubUI.ACCENT))
			var why := VendorLogic.buy_block_reason(id)
			var b := HubUI.button("Buy 1" if why == "" else why, func() -> void: _do_buy(id), 160)
			b.disabled = why != ""
			row.add_child(b)
			list.add_child(row)
	var desc := HubUI.wrap_label("Equipped copies can't be sold: swap them out at the link rig first.", 13, HubUI.DIM)
	body.add_child(desc)


func _do_sell(id: String) -> void:
	var price := VendorLogic.sell_price(id)
	if VendorLogic.sell_part(id):
		hub.toast("Sold %s for %s." % [PartDB.part_name(id), HubUI.money(price)])
	_rerender()


func _do_buy(id: String) -> void:
	if VendorLogic.buy_part(id):
		hub.toast("Bought %s. It's in your stash." % PartDB.part_name(id))
	_rerender()


# ------------------------------------------------------------- exchange
func open_exchange() -> void:
	_open("Scrap Exchange", Vector2(640, 440), SHOPS[1]["color"], _fill_exchange)


func _fill_exchange(body: VBoxContainer) -> void:
	body.add_child(HubUI.label("Scrap: %d      Credits: %s" % [GameState.scrap, HubUI.money(HubState.credits)], 20, HubUI.GOOD))
	body.add_child(HubUI.wrap_label("We buy Scrap at %d Cr each and sell it back at %d Cr each. The spread keeps the lights on." % [VendorLogic.scrap_rate(), VendorLogic.scrap_buy_rate()], 15, HubUI.DIM))
	body.add_child(HubUI.label("SELL SCRAP", 18, HubUI.ACCENT))
	var sell_row := HubUI.hbox()
	for amt in [10, 50, 100]:
		var a: int = amt
		var b := HubUI.button("%d  (+%d Cr)" % [a, a * VendorLogic.scrap_rate()], func() -> void: _do_sell_scrap(a), 150)
		b.disabled = GameState.scrap < a
		sell_row.add_child(b)
	var all_b := HubUI.button("All (%d)" % GameState.scrap, func() -> void: _do_sell_scrap(GameState.scrap), 120)
	all_b.disabled = GameState.scrap <= 0
	sell_row.add_child(all_b)
	body.add_child(sell_row)
	body.add_child(HubUI.label("BUY SCRAP", 18, HubUI.ACCENT))
	var buy_row := HubUI.hbox()
	for amt in [10, 50, 100]:
		var a: int = amt
		var b := HubUI.button("%d  (-%d Cr)" % [a, a * VendorLogic.scrap_buy_rate()], func() -> void: _do_buy_scrap(a), 150)
		b.disabled = not HubState.can_afford("credits", a * VendorLogic.scrap_buy_rate())
		buy_row.add_child(b)
	body.add_child(buy_row)


func _do_sell_scrap(a: int) -> void:
	var got := VendorLogic.sell_scrap(a)
	if got > 0:
		hub.toast("Sold %d Scrap for %s." % [a, HubUI.money(got)])
	_rerender()


func _do_buy_scrap(a: int) -> void:
	if VendorLogic.buy_scrap(a) > 0:
		hub.toast("Bought %d Scrap." % a)
	_rerender()


# --------------------------------------------------------------- board
func open_board() -> void:
	_open("Contract Board", Vector2(800, 480), SHOPS[2]["color"], _fill_board)


func _fill_board(body: VBoxContainer) -> void:
	var st := VendorLogic.contracts_state()
	body.add_child(HubUI.wrap_label("%d fresh jobs every day (%s). Accept a contract, then do the work: progress counts from the moment you accept." % [(st["offers"] as Array).size(), String(st["date"])], 15, HubUI.DIM))
	for cid in st["offers"]:
		var c := String(cid)
		var def := VendorLogic.contract_def(c)
		var status := VendorLogic.contract_status(c)
		var row := HubUI.hbox()
		row.add_child(_row_label(String(def.get("text", c)), 300))
		row.add_child(_row_label(VendorLogic.reward_text(def), 170, HubUI.ACCENT))
		var prog := "-"
		if status == "active" or status == "ready":
			prog = "%d / %d" % [VendorLogic.contract_progress(c), int(def["target"])]
		elif status == "claimed":
			prog = "paid"
		row.add_child(_row_label(prog, 100, HubUI.GOOD if status == "ready" else HubUI.DIM))
		var b: Button
		match status:
			"offered":
				b = HubUI.button("Accept", func() -> void:
					VendorLogic.accept_contract(c)
					hub.toast("Contract accepted: " + String(def["text"]))
					_refresh_board_3d()
					_rerender(), 130)
			"ready":
				b = HubUI.button("Claim", func() -> void:
					if VendorLogic.claim_contract(c):
						hub.toast("Contract paid: " + VendorLogic.reward_text(def))
					_refresh_board_3d()
					_rerender(), 130)
			"active":
				b = HubUI.button("In progress", Callable(), 130)
				b.disabled = true
			_:
				b = HubUI.button("Done", Callable(), 130)
				b.disabled = true
		row.add_child(b)
		body.add_child(row)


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


# ---------------------------------------------------------------- ramen
func open_ramen() -> void:
	_open("Rust Ramen", Vector2(560, 300), SHOPS[4]["color"], _fill_ramen)


func _fill_ramen(body: VBoxContainer) -> void:
	body.add_child(HubUI.wrap_label("Old Kenji ladles something steaming and faintly metallic. \"One bowl, %d Credits. No refunds, no questions.\"" % VendorLogic.ramen_price(), 16))
	body.add_child(HubUI.label("Bowls eaten: %d" % int(HubState.stats.get("ramen_bowls", 0)), 15, HubUI.DIM))
	var b := HubUI.button("Order a bowl  (%s)" % HubUI.money(VendorLogic.ramen_price()), order_ramen, 260)
	b.disabled = not HubState.can_afford("credits", VendorLogic.ramen_price())
	body.add_child(b)


func order_ramen() -> void:
	var line := VendorLogic.buy_ramen()
	hub.toast(line if line != "" else "Kenji shakes his ladle at you. Come back with Credits.")
	_rerender()
