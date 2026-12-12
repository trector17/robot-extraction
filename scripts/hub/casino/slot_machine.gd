class_name CasinoSlotMachine
extends Node3D
## One Bolt Bandit cabinet, fully in the world: three 3D reels that spin and
## stop one by one with a little overshoot, a pull lever, BET -/+ and SPIN
## buttons on the deck, LED bet/win displays, a payline that lights on a
## win, a chip tray that fills with a real chip stack, and chasing bulbs.
## Outcomes come from CasinoSlots (the tested logic). Built facing +Z with
## its origin on the floor; the casino rotates it into place.
##
## Player flow: begin(hub) pans the camera to the machine face. Click SPIN
## (or the lever, or press Space), Up/Down or the wheel change the bet.
## Wins drop into the tray; click it to collect (auto-collects on leaving).

signal settled(machine: CasinoSlotMachine, bet: int, payout: int, by_player: bool)

const STRIP: Array[int] = [
	CasinoSlots.GEAR, CasinoSlots.BOLT, CasinoSlots.SKULL, CasinoSlots.CHIP, CasinoSlots.GEAR,
	CasinoSlots.SEVEN, CasinoSlots.BOLT, CasinoSlots.SKULL, CasinoSlots.CORE, CasinoSlots.CHIP,
]
const FACES := 10
const REEL_R := 0.19
const REEL_W := 0.165
const REEL_X: Array[float] = [-0.2, 0.0, 0.2]
const REEL_Y := 1.42
const FRONT_Z := 0.205
const SPIN_SPEED := 15.0
const SPIN_UP := 0.25
const FIRST_STOP := 0.9
const STOP_GAP := 0.45
const OVERSHOOT := 0.16
const SETTLE_T := 0.16
const TRAY_POS := Vector3(0, 0.8, 0.43)
const BIG_WIN_MULT := 10

enum { IDLE, SPIN, DECEL, SETTLE }

const CAB := Color(0.42, 0.04, 0.09)
const CAB_DARK := Color(0.16, 0.02, 0.05)
const CHROME := Color(0.78, 0.8, 0.85)
const GOLD := Color(0.95, 0.75, 0.3)
const LED := Color(1.0, 0.3, 0.15)

var hub: Hub
var logic: CasinoSlots
var number: int = 1
var bet_index: int = 1
var forced: Array[int] = []          # next result (tests / demos), consumed by one spin
var spinning: bool = false
var by_player: bool = false
var player_using: bool = false
var result: Array[int] = [CasinoSlots.GEAR, CasinoSlots.BOLT, CasinoSlots.CHIP]
var spin_bet: int = 0
var last_payout: int = 0
var tray_amount: int = 0
var time_scale: float = 1.0

# clickables (exposed for tests)
var spin_button: HubClickable
var bet_down_button: HubClickable
var bet_up_button: HubClickable
var lever_click: HubClickable
var tray_click: HubClickable

var _reels: Array[Node3D] = []
var _faces: Array = []               # per reel: Array[Node3D]
var _angle: Array[float] = [0.0, 0.0, 0.0]
var _state: Array[int] = [IDLE, IDLE, IDLE]
var _phase_t: Array[float] = [0.0, 0.0, 0.0]
var _from: Array[float] = [0.0, 0.0, 0.0]
var _to: Array[float] = [0.0, 0.0, 0.0]
var _dur: Array[float] = [0.3, 0.3, 0.3]
var _t_spin: float = 0.0
var _t: float = 0.0
var _win_t: float = 0.0
var _win_big: bool = false

var _bet_label: Label3D
var _win_label: Label3D
var _status_label: Label3D
var _chips_label: Label3D
var _payline: MeshInstance3D
var _bulbs: Array[MeshInstance3D] = []
var _topper: MeshInstance3D
var _deck: Node3D
var _btn_meshes: Dictionary = {}     # name -> MeshInstance3D
var _lever_pivot: Node3D
var _tray_root: Node3D
var _tray_stack: Node3D

static var _mesh_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}


static func make(p_hub: Hub, p_number: int, seed_value: int = -1) -> CasinoSlotMachine:
	var m := CasinoSlotMachine.new()
	m.hub = p_hub
	m.number = p_number
	m.logic = CasinoSlots.new(seed_value)
	return m


func _ready() -> void:
	if logic == null:
		logic = CasinoSlots.new()
	_build()
	for i in 3:
		var k := STRIP.find(result[i])
		_angle[i] = k * TAU / FACES
		_apply_reel(i)
	_update_displays()
	if not HubState.wallet_changed.is_connected(_update_displays):
		HubState.wallet_changed.connect(_update_displays)


func bet() -> int:
	return CasinoSlots.BETS[bet_index]


# ================================================================ cached geometry
static func mat(c: Color, glow: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f" % [c.to_html(), glow]
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.3
		m.clearcoat_enabled = true
		m.clearcoat = 0.5
		m.clearcoat_roughness = 0.15
		if glow > 0.0:
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = glow
		_mat_cache[key] = m
	return _mat_cache[key]


static func _box_mesh(size: Vector3) -> BoxMesh:
	var key := "b%s" % size
	if not _mesh_cache.has(key):
		var bm := BoxMesh.new()
		bm.size = size
		_mesh_cache[key] = bm
	return _mesh_cache[key]


static func _cyl_mesh(r: float, h: float, seg: int = 20) -> CylinderMesh:
	var key := "c%.4f|%.4f|%d" % [r, h, seg]
	if not _mesh_cache.has(key):
		var cm := CylinderMesh.new()
		cm.top_radius = r
		cm.bottom_radius = r
		cm.height = h
		cm.radial_segments = seg
		cm.rings = 1
		_mesh_cache[key] = cm
	return _mesh_cache[key]


static func bx(parent: Node3D, size: Vector3, pos: Vector3, c: Color, glow: float = 0.0, vis_range: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _box_mesh(size)
	mi.material_override = mat(c, glow)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if vis_range > 0.0:
		mi.visibility_range_end = vis_range
	parent.add_child(mi)
	return mi


## Cylinder whose axis points along +Z (a disc facing the viewer).
static func disc(parent: Node3D, r: float, h: float, pos: Vector3, c: Color, glow: float = 0.0, seg: int = 20, vis_range: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _cyl_mesh(r, h, seg)
	mi.material_override = mat(c, glow)
	mi.position = pos
	mi.rotation.x = PI / 2
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if vis_range > 0.0:
		mi.visibility_range_end = vis_range
	parent.add_child(mi)
	return mi


static func cyl(parent: Node3D, r: float, h: float, pos: Vector3, c: Color, glow: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _cyl_mesh(r, h, 16)
	mi.material_override = mat(c, glow)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func label(parent: Node3D, text: String, pos: Vector3, c: Color, size: int = 48, pixel: float = 0.0015) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = pixel
	l.modulate = c
	l.outline_size = 8
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.position = pos
	l.double_sided = false
	parent.add_child(l)
	return l


## A reel symbol drawn from primitives in the local XY plane, facing +Z.
## `s` is the symbol's overall size in metres.
static func build_symbol(parent: Node3D, sym: int, s: float) -> void:
	var vr := 16.0
	match sym:
		CasinoSlots.GEAR:
			var c := Color(0.5, 0.55, 0.62)
			disc(parent, 0.3 * s, 0.08 * s, Vector3.ZERO, c, 0.0, 12, vr)
			for k in 6:
				var a := k * TAU / 6.0
				var t := bx(parent, Vector3(0.16 * s, 0.16 * s, 0.07 * s), Vector3(cos(a), sin(a), 0) * 0.34 * s, c, 0.0, vr)
				t.rotation.z = a
			disc(parent, 0.1 * s, 0.1 * s, Vector3(0, 0, 0.005), Color(0.15, 0.15, 0.18), 0.0, 10, vr)
		CasinoSlots.BOLT:
			var c := Color(0.95, 0.72, 0.12)
			var head := disc(parent, 0.27 * s, 0.1 * s, Vector3(0, 0.22 * s, 0), c, 0.0, 6, vr)
			head.rotation.y = PI / 6
			bx(parent, Vector3(0.17 * s, 0.5 * s, 0.07 * s), Vector3(0, -0.12 * s, 0), c.darkened(0.15), 0.0, vr)
			for k in 3:
				bx(parent, Vector3(0.19 * s, 0.025 * s, 0.075 * s), Vector3(0, (-0.02 - k * 0.11) * s, 0.002), c.darkened(0.5), 0.0, vr)
		CasinoSlots.SKULL:
			var c := Color(0.86, 0.85, 0.8)
			bx(parent, Vector3(0.5 * s, 0.42 * s, 0.06 * s), Vector3(0, 0.08 * s, 0), c, 0.0, vr)
			bx(parent, Vector3(0.32 * s, 0.16 * s, 0.06 * s), Vector3(0, -0.2 * s, 0), c, 0.0, vr)
			for ex in [-0.12, 0.12]:
				bx(parent, Vector3(0.13 * s, 0.13 * s, 0.07 * s), Vector3(ex * s, 0.1 * s, 0.004), Color(0.1, 0.05, 0.08), 0.0, vr)
			bx(parent, Vector3(0.06 * s, 0.07 * s, 0.07 * s), Vector3(0, -0.04 * s, 0.004), Color(0.1, 0.05, 0.08), 0.0, vr)
		CasinoSlots.CHIP:
			var c := Color(0.1, 0.65, 0.85)
			disc(parent, 0.36 * s, 0.06 * s, Vector3.ZERO, c, 0.0, 18, vr)
			disc(parent, 0.22 * s, 0.07 * s, Vector3.ZERO, Color(0.95, 0.95, 0.92), 0.0, 18, vr)
			for k in 4:
				var a := k * TAU / 4.0 + PI / 4
				var n := bx(parent, Vector3(0.1 * s, 0.07 * s, 0.07 * s), Vector3(cos(a), sin(a), 0) * 0.3 * s, Color(0.95, 0.95, 0.92), 0.0, vr)
				n.rotation.z = a
		CasinoSlots.CORE:
			var c := Color(0.7, 0.3, 1.0)
			var sp := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.24 * s
			sm.height = 0.48 * s
			sm.radial_segments = 12
			sm.rings = 6
			sp.mesh = sm
			sp.material_override = mat(c, 1.6)
			sp.visibility_range_end = vr
			parent.add_child(sp)
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.3 * s
			tm.outer_radius = 0.36 * s
			tm.rings = 16
			tm.ring_segments = 6
			ring.mesh = tm
			ring.material_override = mat(Color(0.95, 0.75, 1.0), 0.8)
			ring.rotation = Vector3(1.1, 0, 0.5)
			ring.visibility_range_end = vr
			parent.add_child(ring)
		CasinoSlots.SEVEN:
			var l := Label3D.new()
			l.text = "7"
			l.font_size = 96
			l.pixel_size = s * 0.0095
			l.modulate = Color(1.0, 0.18, 0.12)
			l.outline_size = 18
			l.outline_modulate = Color(0.95, 0.75, 0.2)
			l.position = Vector3(0, 0, 0.01)
			l.double_sided = false
			l.visibility_range_end = vr
			parent.add_child(l)


# ================================================================ building
func _build() -> void:
	var lacquer := CasinoArt.plastic(CAB, 0.22)
	var lacquer_dark := CasinoArt.plastic(CAB_DARK, 0.3)
	var chrome := CasinoArt.chrome()
	# Plinth with a chrome kick strip, lower cabinet with a lit belly glass.
	CasinoArt.bbox(self, Vector3(0.82, 0.08, 0.74), Vector3(0, 0.04, 0), CasinoArt.plastic(Color(0.05, 0.04, 0.05), 0.35), 0.01)
	CasinoArt.bbox(self, Vector3(0.8, 0.018, 0.006), Vector3(0, 0.05, 0.371), chrome, 0.003)
	CasinoArt.bbox(self, Vector3(0.78, 0.9, 0.7), Vector3(0, 0.5, 0), lacquer, 0.025)
	var belly := CasinoArt.add(self, _quad_mesh(Vector2(0.62, 0.34)), _belly_mat(), Vector3(0, 0.43, 0.352))
	belly.name = "Belly"
	CasinoArt.add(self, _trim_mesh(Vector2(0.64, 0.36), 0.03, 0.014), chrome, Vector3(0, 0.43, 0.356), Vector3(PI / 2, 0, 0))
	var logo := label(self, "BOLT BANDIT", Vector3(0, 0.5, 0.362), GOLD, 64, 0.0018)
	logo.outline_size = 10
	# Side art panels on the lower cabinet.
	for sx in [-1.0, 1.0]:
		var side := CasinoArt.add(self, _quad_mesh(Vector2(0.6, 0.76)), _side_mat(), Vector3(sx * 0.392, 0.5, 0), Vector3(0, sx * PI / 2, 0))
		side.name = "SideArt"
		CasinoArt.add(self, CasinoArt.cyl_mesh(0.01, 0.01, 0.86, 10), chrome, Vector3(sx * 0.392, 0.5, 0.352))
		CasinoArt.add(self, CasinoArt.cyl_mesh(0.01, 0.01, 0.9, 10), chrome, Vector3(sx * 0.392, 1.45, 0.212))
	# Head: back box, side cheeks, top cap, front bezels around the reel window.
	CasinoArt.bbox(self, Vector3(0.78, 0.9, 0.3), Vector3(0, 1.45, -0.2), CasinoArt.plastic(Color(0.03, 0.02, 0.03), 0.4), 0.02)
	for sx in [-0.37, 0.37]:
		CasinoArt.bbox(self, Vector3(0.04, 0.9, 0.42), Vector3(sx, 1.45, 0.0), lacquer, 0.012)
	CasinoArt.bbox(self, Vector3(0.78, 0.04, 0.42), Vector3(0, 1.9, 0.0), lacquer_dark, 0.012)
	CasinoArt.bbox(self, Vector3(0.78, 0.31, 0.04), Vector3(0, 1.745, FRONT_Z), lacquer, 0.012)          # top bezel
	CasinoArt.bbox(self, Vector3(0.78, 0.25, 0.04), Vector3(0, 1.125, FRONT_Z), lacquer, 0.012)          # bottom bezel
	for sx in [-0.35, 0.35]:
		CasinoArt.bbox(self, Vector3(0.08, 0.34, 0.04), Vector3(sx, REEL_Y, FRONT_Z), lacquer, 0.01)     # side bezels
	# Chrome window trim (a rounded tube), reel dividers and the glass.
	CasinoArt.add(self, _trim_mesh(Vector2(0.64, 0.36), 0.025, 0.016), chrome, Vector3(0, REEL_Y, FRONT_Z + 0.022), Vector3(PI / 2, 0, 0))
	for sx in [-0.1, 0.1]:
		CasinoArt.bbox(self, Vector3(0.022, 0.34, 0.02), Vector3(sx, REEL_Y, REEL_R + 0.012), CasinoArt.plastic(Color(0.06, 0.06, 0.07), 0.3), 0.006)
	CasinoArt.add(self, _quad_mesh(Vector2(0.63, 0.35)), CasinoArt.glass(Color(0.75, 0.85, 1.0, 0.08)), Vector3(0, REEL_Y, FRONT_Z + 0.012))
	var glint := StandardMaterial3D.new()
	glint.albedo_color = Color(1, 1, 1, 0.1)
	glint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for g in [[-0.12, 0.05], [-0.03, 0.022], [0.2, 0.03]]:
		var gl := CasinoArt.add(self, _quad_mesh(Vector2(float(g[1]), 0.42)), glint, Vector3(float(g[0]), REEL_Y, FRONT_Z + 0.013), Vector3(0, 0, -0.5))
		gl.name = "Glint"
	# Payline: a thin line across the middle plus arrows on the side bezels.
	_payline = bx(self, Vector3(0.62, 0.005, 0.004), Vector3(0, REEL_Y, REEL_R + 0.016), Color(0.9, 0.15, 0.1), 0.6)
	for sx in [-1.0, 1.0]:
		var ar := bx(self, Vector3(0.035, 0.035, 0.01), Vector3(sx * 0.335, REEL_Y, FRONT_Z + 0.024), Color(1.0, 0.25, 0.1), 1.5)
		ar.rotation.z = PI / 4
	# Reels.
	for i in 3:
		_build_reel(i)
	# LED displays on the top bezel, behind smoked glass in a chrome frame.
	CasinoArt.bbox(self, Vector3(0.64, 0.17, 0.008), Vector3(0, 1.725, FRONT_Z + 0.022), CasinoArt.plastic(Color(0.02, 0.015, 0.015), 0.1), 0.003)
	CasinoArt.add(self, _trim_mesh(Vector2(0.65, 0.18), 0.015, 0.01), chrome, Vector3(0, 1.725, FRONT_Z + 0.025), Vector3(PI / 2, 0, 0))
	_bet_label = label(self, "BET 5", Vector3(-0.17, 1.755, FRONT_Z + 0.028), LED, 56, 0.0014)
	_win_label = label(self, "WIN 0", Vector3(0.17, 1.755, FRONT_Z + 0.028), Color(0.4, 1.0, 0.4), 56, 0.0014)
	_status_label = label(self, "PULL TO PLAY", Vector3(0, 1.675, FRONT_Z + 0.028), Color(1.0, 0.85, 0.4), 34, 0.0012)
	_chips_label = label(self, "", Vector3(0, 1.855, FRONT_Z + 0.024), Color(0.5, 0.95, 1.0), 30, 0.0011)
	# Pay table on the bottom bezel: two rows of triples, one line of pairs.
	CasinoArt.bbox(self, Vector3(0.66, 0.15, 0.006), Vector3(0, 1.17, FRONT_Z + 0.021), CasinoArt.plastic(Color(0.06, 0.02, 0.04), 0.2), 0.003)
	var rows := CasinoSlots.pay_table()
	for k in 6:
		var col := k % 3
		var row := k / 3
		var txt := "%s  x%d" % [String(rows[k][0]), int(rows[k][1])]
		var l := label(self, txt, Vector3(-0.21 + col * 0.21, 1.205 - row * 0.042, FRONT_Z + 0.025), Color(1.0, 0.9, 0.65), 24, 0.0011)
		l.outline_size = 4
	var pairs := label(self, "PAIRS:  7 7  x%d    CORE CORE  x%d    BOLT BOLT  x%d" % [CasinoSlots.PAIR_SEVEN, CasinoSlots.PAIR_CORE, CasinoSlots.PAIR_BOLT], Vector3(0, 1.123, FRONT_Z + 0.025), Color(0.75, 0.95, 1.0), 20, 0.0011)
	pairs.outline_size = 4
	# Chasing bulbs in chrome sockets down both edges and across the top.
	var bulb := CasinoArt.sphere_mesh(0.017, 10)
	var socket := CasinoArt.torus_mesh(0.014, 0.022, 14, 6)
	var bulb_pos: Array[Vector3] = []
	for k in 8:
		for sx in [-0.385, 0.385]:
			bulb_pos.append(Vector3(sx, 1.08 + k * 0.11, FRONT_Z + 0.03))
	for k in 7:
		bulb_pos.append(Vector3(-0.3 + k * 0.1, 1.885, FRONT_Z + 0.03))
	for p in bulb_pos:
		CasinoArt.add(self, socket, chrome, p + Vector3(0, 0, -0.008), Vector3(PI / 2, 0, 0))
		var b := MeshInstance3D.new()
		b.mesh = bulb
		b.material_override = mat(Color(1.0, 0.8, 0.35), 0.4)
		b.position = p
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(b)
		_bulbs.append(b)
	# Topper in a chrome frame, with a two-tier candle light on top.
	CasinoArt.bbox(self, Vector3(0.74, 0.05, 0.3), Vector3(0, 1.945, -0.02), CasinoArt.brass(), 0.012)
	_topper = CasinoArt.bbox(self, Vector3(0.68, 0.3, 0.16), Vector3(0, 2.12, -0.02), mat(Color(1.0, 0.35, 0.8), 1.0), 0.02)
	CasinoArt.add(self, _trim_mesh(Vector2(0.7, 0.32), 0.03, 0.018), chrome, Vector3(0, 2.12, 0.062), Vector3(PI / 2, 0, 0))
	var tl := label(self, "BOLT BANDIT", Vector3(0, 2.15, 0.072), Color(1.0, 0.95, 0.6), 72, 0.0016)
	tl.outline_size = 14
	tl.outline_modulate = Color(0.35, 0.0, 0.2)
	label(self, "machine %d" % number, Vector3(0, 2.035, 0.072), Color(1.0, 1.0, 1.0), 32, 0.0012)
	_build_candle(Vector3(0, 2.27, -0.02))
	_build_deck()
	_build_lever()
	_build_tray()


## Candle (tower) light: chrome base, red and white glass tiers, chrome cap.
func _build_candle(p: Vector3) -> void:
	CasinoArt.add(self, CasinoArt.lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.05, 0), Vector2(0.05, 0.012), Vector2(0.032, 0.02), Vector2(0.032, 0.03), Vector2(0, 0.03)]), 20, "candle_base"), CasinoArt.chrome(), p)
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.03, 0.03, 0.08, 16), CasinoArt.glow(Color(1.0, 0.18, 0.15), 1.8), p + Vector3(0, 0.07, 0))
	CasinoArt.add(self, CasinoArt.torus_mesh(0.028, 0.036, 16, 6), CasinoArt.chrome(), p + Vector3(0, 0.111, 0), Vector3.ZERO, Vector3(1, 0.6, 1))
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.03, 0.03, 0.06, 16), CasinoArt.glow(Color(1.0, 0.95, 0.85), 1.5), p + Vector3(0, 0.143, 0))
	CasinoArt.add(self, CasinoArt.lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.034, 0), Vector2(0.034, 0.01), Vector2(0.02, 0.02), Vector2(0.006, 0.024), Vector2(0, 0.024)]), 16, "candle_cap"), CasinoArt.chrome(), p + Vector3(0, 0.173, 0))


static func _quad_mesh(size: Vector2) -> QuadMesh:
	var key := "q%s" % size
	if not _mesh_cache.has(key):
		var q := QuadMesh.new()
		q.size = size
		_mesh_cache[key] = q
	return _mesh_cache[key]


## Chrome tube frame (a rounded rectangle) built flat in XZ; callers stand
## it up with a +90 degree X rotation so it frames a panel facing +Z.
static func _trim_mesh(size: Vector2, r: float, thick: float) -> ArrayMesh:
	var key := "trim%s%.3f%.3f" % [size, r, thick]
	if not _mesh_cache.has(key):
		_mesh_cache[key] = CasinoArt.sweep(CasinoArt.rrect_path(Vector3.ZERO, size, r, 4), thick, thick, true, 8)
	return _mesh_cache[key]


## Belly glass: lit art behind the lower front (rays, a bolt, sparkles).
static func _belly_mat() -> StandardMaterial3D:
	if _mat_cache.has("belly"):
		return _mat_cache["belly"]
	var w := 256
	var h := 140
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var c := Vector2(w / 2.0, h * 0.62)
	for y in h:
		for x in w:
			var d := Vector2(x, y) - c
			var a := atan2(d.y, d.x)
			var ray := 0.5 + 0.5 * sin(a * 14.0)
			var fall := clampf(1.0 - d.length() / 190.0, 0.0, 1.0)
			var col := Color(0.35, 0.02, 0.2).lerp(Color(1.0, 0.35, 0.65), ray * 0.45 * fall + fall * 0.25)
			img.set_pixel(x, y, col)
	var bolt := PackedVector2Array([Vector2(c.x + 10, 10), Vector2(c.x - 26, c.y + 6), Vector2(c.x - 4, c.y + 6), Vector2(c.x - 16, h - 8), Vector2(c.x + 28, c.y - 14), Vector2(c.x + 6, c.y - 14), Vector2(c.x + 22, 10)])
	CasinoArt.fill_poly(img, bolt, Color(1.0, 0.82, 0.25))
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for k in 26:
		CasinoArt.fill_circle(img, Vector2(rng.randf_range(8, w - 8), rng.randf_range(8, h - 8)), rng.randf_range(0.8, 2.2), Color(1, 0.95, 0.8, 0.9))
	for x in w:
		for y in [0, 1, 2, h - 3, h - 2, h - 1]:
			img.set_pixel(x, y, Color(1.0, 0.8, 0.3))
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	var m := StandardMaterial3D.new()
	m.albedo_texture = t
	m.emission_enabled = true
	m.emission_texture = t
	m.emission_energy_multiplier = 1.1
	m.roughness = 0.08
	m.clearcoat_enabled = true
	m.clearcoat = 1.0
	_mat_cache["belly"] = m
	return m


## Side art: gold lightning chevrons and pinstripes on the cabinet red.
static func _side_mat() -> StandardMaterial3D:
	if _mat_cache.has("side"):
		return _mat_cache["side"]
	var w := 128
	var h := 160
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var col := CAB.lerp(CAB_DARK, float(y) / h * 0.6)
			var zig := fposmod(y + absf(fposmod(x, 32.0) - 16.0) * 1.2, 40.0)
			if zig < 4.0:
				col = col.lerp(GOLD, 0.8)
			if x < 6 or x > w - 7:
				col = GOLD.darkened(0.2) if (x == 3 or x == w - 4) else col.darkened(0.3)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.roughness = 0.25
	m.clearcoat_enabled = true
	m.clearcoat = 0.7
	_mat_cache["side"] = m
	return m


## The reel strip texture: the 10 STRIP symbols printed top to bottom on
## cream, shared by every reel of every machine.
static func _reel_mat() -> StandardMaterial3D:
	if _mat_cache.has("reel"):
		return _mat_cache["reel"]
	var cs := 160
	var strip := Image.create(cs, cs * FACES, false, Image.FORMAT_RGBA8)
	var cells: Dictionary = {}
	for k in FACES:
		var sym: int = STRIP[k]
		if not cells.has(sym):
			cells[sym] = _draw_symbol(sym, cs)
		strip.blit_rect(cells[sym], Rect2i(0, 0, cs, cs), Vector2i(0, k * cs))
	strip.generate_mipmaps()
	var t := ImageTexture.create_from_image(strip)
	var m := StandardMaterial3D.new()
	m.albedo_texture = t
	m.emission_enabled = true
	m.emission_texture = t
	m.emission_energy_multiplier = 0.45
	m.roughness = 0.35
	_mat_cache["reel"] = m
	return m


## One printed reel symbol (cs x cs) on a cream cell with soft shading.
static func _draw_symbol(sym: int, cs: int) -> Image:
	var img := Image.create(cs, cs, false, Image.FORMAT_RGBA8)
	var c := Vector2(cs / 2.0, cs / 2.0)
	for y in cs:
		var shade := 1.0 - pow(absf(y - cs / 2.0) / (cs / 2.0), 2.0) * 0.22
		for x in cs:
			img.set_pixel(x, y, Color(0.99 * shade, 0.96 * shade, 0.88 * shade))
	for x in cs:
		img.set_pixel(x, 0, Color(0.7, 0.62, 0.5))
		img.set_pixel(x, cs - 1, Color(0.7, 0.62, 0.5))
	var s := float(cs)
	match sym:
		CasinoSlots.GEAR:
			var g := Color(0.46, 0.5, 0.58)
			for k in 8:
				var a := k * TAU / 8.0
				var dir := Vector2(cos(a), sin(a))
				var side := Vector2(-dir.y, dir.x)
				CasinoArt.fill_poly(img, PackedVector2Array([c + dir * s * 0.24 - side * s * 0.07, c + dir * s * 0.42 - side * s * 0.05, c + dir * s * 0.42 + side * s * 0.05, c + dir * s * 0.24 + side * s * 0.07]), g)
			CasinoArt.fill_circle(img, c, s * 0.31, g)
			CasinoArt.fill_circle(img, c, s * 0.24, g.lightened(0.25))
			CasinoArt.fill_circle(img, c, s * 0.2, g)
			CasinoArt.fill_circle(img, c, s * 0.1, Color(0.15, 0.15, 0.18))
		CasinoSlots.BOLT:
			var gd := Color(0.95, 0.72, 0.12)
			var hex := PackedVector2Array()
			for k in 6:
				var a := k * TAU / 6.0
				hex.append(Vector2(c.x + cos(a) * s * 0.24, s * 0.3 + sin(a) * s * 0.2))
			CasinoArt.fill_poly(img, PackedVector2Array([Vector2(c.x - s * 0.08, s * 0.4), Vector2(c.x + s * 0.08, s * 0.4), Vector2(c.x + s * 0.08, s * 0.86), Vector2(c.x - s * 0.08, s * 0.86)]), gd.darkened(0.15))
			for k in 5:
				var yy := s * (0.48 + k * 0.08)
				CasinoArt.fill_poly(img, PackedVector2Array([Vector2(c.x - s * 0.09, yy), Vector2(c.x + s * 0.09, yy - s * 0.03), Vector2(c.x + s * 0.09, yy - s * 0.01), Vector2(c.x - s * 0.09, yy + s * 0.02)]), gd.darkened(0.5))
			CasinoArt.fill_poly(img, hex, gd)
			CasinoArt.fill_poly(img, PackedVector2Array([hex[3], hex[4], hex[5], hex[0]]), gd.lightened(0.25))
		CasinoSlots.SKULL:
			var bone := Color(0.9, 0.88, 0.82)
			var dark := Color(0.12, 0.06, 0.1)
			CasinoArt.fill_circle(img, Vector2(c.x, s * 0.42), s * 0.29, bone)
			CasinoArt.fill_poly(img, PackedVector2Array([Vector2(c.x - s * 0.17, s * 0.6), Vector2(c.x + s * 0.17, s * 0.6), Vector2(c.x + s * 0.15, s * 0.82), Vector2(c.x - s * 0.15, s * 0.82)]), bone)
			CasinoArt.fill_circle(img, Vector2(c.x - s * 0.11, s * 0.44), s * 0.08, dark)
			CasinoArt.fill_circle(img, Vector2(c.x + s * 0.11, s * 0.44), s * 0.08, dark)
			CasinoArt.fill_poly(img, PackedVector2Array([Vector2(c.x, s * 0.53), Vector2(c.x - s * 0.04, s * 0.62), Vector2(c.x + s * 0.04, s * 0.62)]), dark)
			for k in 4:
				var tx := c.x - s * 0.09 + k * s * 0.06
				CasinoArt.fill_poly(img, PackedVector2Array([Vector2(tx - 1, s * 0.7), Vector2(tx + 1, s * 0.7), Vector2(tx + 1, s * 0.8), Vector2(tx - 1, s * 0.8)]), dark)
		CasinoSlots.CHIP:
			var cy := Color(0.1, 0.62, 0.85)
			CasinoArt.fill_circle(img, c, s * 0.38, cy.darkened(0.3))
			CasinoArt.fill_circle(img, c, s * 0.36, cy)
			for k in 8:
				var a0 := (k + 0.3) * TAU / 8.0
				var a1 := (k + 0.7) * TAU / 8.0
				CasinoArt.fill_poly(img, PackedVector2Array([c + Vector2(cos(a0), sin(a0)) * s * 0.26, c + Vector2(cos(a0), sin(a0)) * s * 0.36, c + Vector2(cos(a1), sin(a1)) * s * 0.36, c + Vector2(cos(a1), sin(a1)) * s * 0.26]), Color(0.97, 0.96, 0.92))
			CasinoArt.fill_circle(img, c, s * 0.21, Color(0.97, 0.96, 0.92))
			CasinoArt.fill_poly(img, PackedVector2Array([Vector2(c.x + s * 0.03, c.y - s * 0.15), Vector2(c.x - s * 0.08, c.y + s * 0.02), Vector2(c.x - s * 0.01, c.y + s * 0.02), Vector2(c.x - s * 0.04, c.y + s * 0.15), Vector2(c.x + s * 0.08, c.y - s * 0.03), Vector2(c.x + s * 0.01, c.y - s * 0.03), Vector2(c.x + s * 0.06, c.y - s * 0.15)]), cy.darkened(0.2))
		CasinoSlots.CORE:
			for y in cs:
				for x in cs:
					var d := Vector2(x, y).distance_to(c) / (s * 0.3)
					if d < 1.25:
						var old := img.get_pixel(x, y)
						var core := Color(0.95, 0.75, 1.0).lerp(Color(0.55, 0.15, 0.9), clampf(d, 0.0, 1.0))
						var k := clampf((1.25 - d) * 4.0, 0.0, 1.0) if d > 1.0 else 1.0
						img.set_pixel(x, y, old.lerp(core, k))
			var ring: Array[Vector4] = []
			for k in 32:
				var a0 := k * TAU / 32.0
				var a1 := (k + 1) * TAU / 32.0
				var p0 := c + Vector2(cos(a0) * s * 0.42, sin(a0) * s * 0.14).rotated(-0.45)
				var p1 := c + Vector2(cos(a1) * s * 0.42, sin(a1) * s * 0.14).rotated(-0.45)
				ring.append(Vector4(p0.x, p0.y, p1.x, p1.y))
			CasinoArt._draw_segments(img, ring, s * 0.035, Color(0.85, 0.6, 1.0))
		CasinoSlots.SEVEN:
			CasinoArt.draw_text(img, "7", c, s * 0.7, Color(0.95, 0.72, 0.2), 0.3)
			CasinoArt.draw_text(img, "7", c, s * 0.7, Color(0.9, 0.1, 0.08), 0.17)
	return img


## A FACES-sided drum: face k is centred at angle k * TAU / FACES (the same
## frame the old per-face nodes used) and maps strip cell k upright.
static func _reel_mesh() -> ArrayMesh:
	if _mesh_cache.has("reel_drum"):
		return _mesh_cache["reel_drum"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := PI / FACES
	var rc := REEL_R / cos(half)
	var hw := REEL_W / 2.0
	for k in FACES:
		var a := k * TAU / FACES
		var n := Vector3(0, sin(a), cos(a))
		var top := Vector3(0, rc * sin(a + half), rc * cos(a + half))
		var bot := Vector3(0, rc * sin(a - half), rc * cos(a - half))
		var v0 := float(k) / FACES
		var v1 := float(k + 1) / FACES
		var A := top + Vector3(-hw, 0, 0)
		var B := top + Vector3(hw, 0, 0)
		var C := bot + Vector3(hw, 0, 0)
		var D := bot + Vector3(-hw, 0, 0)
		CasinoArt._tri_n(st, A, B, C, n, n, n, Vector2(0, v0), Vector2(1, v0), Vector2(1, v1))
		CasinoArt._tri_n(st, A, C, D, n, n, n, Vector2(0, v0), Vector2(1, v1), Vector2(0, v1))
	var m := st.commit()
	_mesh_cache["reel_drum"] = m
	return m


func _build_reel(i: int) -> void:
	var pivot := Node3D.new()
	pivot.position = Vector3(REEL_X[i], REEL_Y, 0)
	add_child(pivot)
	_reels.append(pivot)
	# Dark drum core, the printed strip on a 10-sided drum, chrome hub caps.
	var core := MeshInstance3D.new()
	core.mesh = _cyl_mesh(REEL_R - 0.012, REEL_W - 0.01, 20)
	core.material_override = mat(Color(0.08, 0.06, 0.06))
	core.rotation.z = PI / 2
	pivot.add_child(core)
	var drum := MeshInstance3D.new()
	drum.name = "Strip"
	drum.mesh = _reel_mesh()
	drum.material_override = _reel_mat()
	drum.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(drum)
	for sx in [-1.0, 1.0]:
		CasinoArt.add(pivot, CasinoArt.cyl_mesh(REEL_R + 0.004, REEL_R + 0.004, 0.006, 24), CasinoArt.chrome(), Vector3(sx * (REEL_W / 2 + 0.003), 0, 0), Vector3(0, 0, PI / 2))
	_faces.append([])


func _build_deck() -> void:
	_deck = Node3D.new()
	_deck.position = Vector3(0, 0.985, 0.33)
	_deck.rotation.x = 0.28
	add_child(_deck)
	CasinoArt.bbox(_deck, Vector3(0.78, 0.05, 0.26), Vector3.ZERO, CasinoArt.plastic(Color(0.08, 0.05, 0.06), 0.25), 0.012)
	CasinoArt.add(_deck, CasinoArt.cyl_mesh(0.012, 0.012, 0.78, 12), CasinoArt.chrome(), Vector3(0, 0.012, 0.13), Vector3(0, 0, PI / 2))
	var top := 0.025
	# Chrome bezels under each button.
	for b in [[-0.27, Vector3(0.118, 0.012, 0.098)], [-0.14, Vector3(0.118, 0.012, 0.098)], [0.14, Vector3(0.24, 0.012, 0.13)]]:
		CasinoArt.bbox(_deck, b[1], Vector3(float(b[0]), top + 0.002, 0.01 if float(b[0]) < 0.0 else 0.0), CasinoArt.chrome(), 0.004)
	_btn_meshes["bet_down"] = _button(Vector3(0.1, 0.03, 0.08), Vector3(-0.27, top + 0.012, 0.01), Color(0.95, 0.75, 0.2), 0.5)
	_btn_meshes["bet_up"] = _button(Vector3(0.1, 0.03, 0.08), Vector3(-0.14, top + 0.012, 0.01), Color(0.95, 0.75, 0.2), 0.5)
	_btn_meshes["spin"] = _button(Vector3(0.22, 0.035, 0.11), Vector3(0.14, top + 0.014, 0.0), Color(1.0, 0.15, 0.1), 0.9)
	# A card/ticket slot and a little bolt badge fill the deck's left end.
	CasinoArt.bbox(_deck, Vector3(0.09, 0.012, 0.05), Vector3(0.33, top + 0.002, -0.05), CasinoArt.chrome(), 0.004)
	CasinoArt.bbox(_deck, Vector3(0.06, 0.004, 0.008), Vector3(0.33, top + 0.009, -0.05), CasinoArt.plastic(Color(0.02, 0.02, 0.02)), 0.001)
	CasinoArt.add(_deck, CasinoArt.cyl_mesh(0.022, 0.022, 0.008, 20), CasinoArt.brass(), Vector3(0.33, top + 0.002, 0.05))
	var specs := [["bet_down", "BET -", -0.27, 0.1], ["bet_up", "BET +", -0.14, 0.1], ["spin", "SPIN", 0.14, 0.22]]
	for s in specs:
		var l := label(_deck, String(s[1]), Vector3(float(s[2]), top + 0.034, 0.01), Color(0.1, 0.05, 0.02) if String(s[0]) != "spin" else Color(1, 1, 1), 40 if String(s[0]) != "spin" else 64, 0.0011)
		l.rotation.x = -PI / 2
		l.outline_size = 0 if String(s[0]) != "spin" else 8
	bet_down_button = HubClickable.make(_deck, Vector3(0.11, 0.06, 0.1), Vector3(-0.27, top + 0.02, 0.01), "Lower bet  [Down]", func(_b: int, _p: Vector3) -> void: _press("bet_down"); change_bet(-1))
	bet_down_button.highlight = _btn_meshes["bet_down"]
	bet_up_button = HubClickable.make(_deck, Vector3(0.11, 0.06, 0.1), Vector3(-0.14, top + 0.02, 0.01), "Raise bet  [Up]", func(_b: int, _p: Vector3) -> void: _press("bet_up"); change_bet(1))
	bet_up_button.highlight = _btn_meshes["bet_up"]
	spin_button = HubClickable.make(_deck, Vector3(0.24, 0.07, 0.13), Vector3(0.14, top + 0.02, 0.0), "SPIN  [Space]", func(_b: int, _p: Vector3) -> void: player_spin())
	spin_button.highlight = _btn_meshes["spin"]
	spin_button.highlight_color = Color(1.0, 0.6, 0.3)


## A glossy, softly lit push button (bevelled), on the deck.
func _button(size: Vector3, pos: Vector3, c: Color, glow: float) -> MeshInstance3D:
	var m := CasinoArt.bbox(_deck, size, pos, mat(c, glow), minf(size.y, size.z) * 0.3)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


func _build_lever() -> void:
	var housing := CasinoArt.lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.07, 0), Vector2(0.07, 0.01), Vector2(0.055, 0.03), Vector2(0.04, 0.05), Vector2(0, 0.05)]), 24, "lever_housing")
	CasinoArt.add(self, housing, CasinoArt.chrome(), Vector3(0.39, 1.25, 0.0), Vector3(0, 0, -PI / 2))
	_lever_pivot = Node3D.new()
	_lever_pivot.position = Vector3(0.46, 1.25, 0.0)
	add_child(_lever_pivot)
	CasinoArt.add(_lever_pivot, CasinoArt.cyl_mesh(0.025, 0.025, 0.04, 16), CasinoArt.chrome(), Vector3.ZERO, Vector3(0, 0, PI / 2))
	var arm := MeshInstance3D.new()
	arm.mesh = _cyl_mesh(0.014, 0.42, 16)
	arm.material_override = CasinoArt.chrome()
	arm.position = Vector3(0, 0.21, 0)
	arm.name = "Arm"
	_lever_pivot.add_child(arm)
	var ball := MeshInstance3D.new()
	ball.mesh = CasinoArt.sphere_mesh(0.045, 20)
	ball.material_override = CasinoArt.plastic(Color(0.9, 0.08, 0.06), 0.12)
	ball.position = Vector3(0, 0.44, 0)
	_lever_pivot.add_child(ball)
	CasinoArt.add(_lever_pivot, CasinoArt.torus_mesh(0.012, 0.022, 16, 6), CasinoArt.chrome(), Vector3(0, 0.402, 0))
	lever_click = HubClickable.make(_lever_pivot, Vector3(0.12, 0.5, 0.12), Vector3(0, 0.26, 0), "Pull the lever  [Space]", func(_b: int, _p: Vector3) -> void: player_spin())
	lever_click.highlight = ball


func _build_tray() -> void:
	_tray_root = Node3D.new()
	add_child(_tray_root)
	var chrome := CasinoArt.chrome()
	CasinoArt.bbox(_tray_root, Vector3(0.5, 0.2, 0.01), Vector3(0, TRAY_POS.y + 0.09, 0.352), CasinoArt.plastic(Color(0.03, 0.025, 0.03), 0.3), 0.003)
	CasinoArt.bbox(_tray_root, Vector3(0.5, 0.015, 0.17), Vector3(0, TRAY_POS.y - 0.008, TRAY_POS.z), chrome, 0.004)
	CasinoArt.bbox(_tray_root, Vector3(0.5, 0.06, 0.012), Vector3(0, TRAY_POS.y + 0.02, TRAY_POS.z + 0.085), chrome, 0.004)
	CasinoArt.add(_tray_root, CasinoArt.cyl_mesh(0.009, 0.009, 0.5, 12), chrome, Vector3(0, TRAY_POS.y + 0.05, TRAY_POS.z + 0.087), Vector3(0, 0, PI / 2))
	for sx in [-0.25, 0.25]:
		CasinoArt.bbox(_tray_root, Vector3(0.012, 0.06, 0.17), Vector3(sx, TRAY_POS.y + 0.02, TRAY_POS.z), chrome, 0.004)
	bx(_tray_root, Vector3(0.46, 0.012, 0.01), Vector3(0, TRAY_POS.y + 0.18, 0.358), Color(0.4, 0.9, 1.0), 1.2)
	label(_tray_root, "WIN TRAY", Vector3(0, TRAY_POS.y + 0.13, 0.36), Color(0.6, 0.95, 1.0), 30, 0.0011)
	tray_click = HubClickable.make(_tray_root, Vector3(0.5, 0.16, 0.2), TRAY_POS + Vector3(0, 0.05, 0), "Win tray (empty)", func(_b: int, _p: Vector3) -> void: collect_tray())


# ================================================================ play
## Player pressed SPIN / pulled the lever. Returns true if a spin started.
func player_spin() -> bool:
	if spinning:
		return false
	if HubState.chips < bet():
		_status("INSERT CHIPS AT CASHIER", Color(1.0, 0.4, 0.3))
		if hub:
			hub.announce("Not enough Chips. Buy some at the cashier.", 2.0, HubUI.BAD)
		return false
	if not HubState.change("chips", -bet(), "casino_slots_bet"):
		return false
	_press("spin")
	_start_spin(true)
	return true


## An NPC plays this machine (ambient life). No Chips change hands.
func npc_spin() -> bool:
	if spinning or player_using:
		return false
	_start_spin(false)
	return true


func change_bet(d: int) -> void:
	if spinning:
		return
	bet_index = clampi(bet_index + d, 0, CasinoSlots.BETS.size() - 1)
	_update_displays()


func _start_spin(p_player: bool) -> void:
	by_player = p_player
	spin_bet = bet()
	if forced.size() == 3:
		result = forced.duplicate()
		forced.clear()
	else:
		result = logic.spin()
	spinning = true
	_t_spin = 0.0
	last_payout = 0
	_win_t = 0.0
	_payline.material_override = mat(Color(0.9, 0.15, 0.1), 0.6)
	for i in 3:
		_state[i] = SPIN
		_phase_t[i] = 0.0
	_pull_lever()
	_status("GOOD LUCK!" if p_player else "", Color(1.0, 0.85, 0.4))
	_win_label.text = "WIN -"
	_update_displays()


## Runs the spin to the end at once (tests).
func finish_now() -> void:
	var guard := 0
	while spinning and guard < 2000:
		step(1.0 / 30.0)
		guard += 1


func _process(delta: float) -> void:
	step(delta * time_scale)


func step(dt: float) -> void:
	_t += dt
	if spinning:
		_t_spin += dt
		for i in 3:
			match _state[i]:
				SPIN:
					var local_t := _t_spin - i * 0.07
					var v := lerpf(-3.0, SPIN_SPEED, clampf(local_t / SPIN_UP, 0.0, 1.0)) if local_t > 0.0 else 0.0
					_angle[i] += v * dt
					if _t_spin >= FIRST_STOP + i * STOP_GAP:
						_begin_stop(i)
				DECEL:
					_phase_t[i] += dt
					var u := clampf(_phase_t[i] / _dur[i], 0.0, 1.0)
					_angle[i] = lerpf(_from[i], _to[i] + OVERSHOOT, 1.0 - pow(1.0 - u, 3.0))
					if u >= 1.0:
						_state[i] = SETTLE
						_phase_t[i] = 0.0
				SETTLE:
					_phase_t[i] += dt
					var u2 := clampf(_phase_t[i] / SETTLE_T, 0.0, 1.0)
					_angle[i] = lerpf(_to[i] + OVERSHOOT, _to[i], smoothstep(0.0, 1.0, u2))
					if u2 >= 1.0:
						_angle[i] = _to[i]
						_state[i] = IDLE
						if i == 2:
							_settle()
			_apply_reel(i)
	_animate_lights(dt)


func _begin_stop(i: int) -> void:
	var options: Array[int] = []
	for k in FACES:
		if STRIP[k] == result[i]:
			options.append(k)
	var k: int = options[logic.rng.randi_range(0, options.size() - 1)] if options.size() > 1 else options[0]
	var target_a := k * TAU / FACES
	var min_d := SPIN_SPEED * 0.3 / 3.0
	var to := _angle[i] + min_d
	to += fposmod(target_a - to, TAU)
	_from[i] = _angle[i]
	_to[i] = to
	_dur[i] = 3.0 * (to + OVERSHOOT - _angle[i]) / SPIN_SPEED
	_phase_t[i] = 0.0
	_state[i] = DECEL


func _apply_reel(i: int) -> void:
	_reels[i].rotation.x = _angle[i]
	# Hide faces turned away from the window (cheap culling).
	var list: Array = _faces[i]
	for k in list.size():
		var a := k * TAU / FACES - _angle[i]
		(list[k] as Node3D).visible = cos(a) > -0.2


## Symbol showing on the payline of reel i (from the reel's actual angle).
func shown_symbol(i: int) -> int:
	var k := int(round(fposmod(_angle[i], TAU) / (TAU / FACES))) % FACES
	return STRIP[k]


func _settle() -> void:
	spinning = false
	last_payout = CasinoSlots.payout(result, spin_bet)
	var mult := CasinoSlots.multiplier(result)
	if last_payout > 0:
		_win_t = 3.0 if mult >= BIG_WIN_MULT else 1.8
		_win_big = mult >= BIG_WIN_MULT
		_payline.material_override = mat(Color(1.0, 0.85, 0.2), 4.0)
		_status(CasinoSlots.describe(result).to_upper(), Color(1.0, 0.95, 0.4))
		_win_label.text = "WIN %d" % last_payout
		if not (by_player and _win_big):   # big player wins get the hub's announce instead
			var ft := HubFX.float_text(self, TRAY_POS + Vector3(0, 0.12, 0.12), "+%d" % last_payout, Color(1.0, 0.9, 0.3), 44, 0.3, 1.8)
			ft.pixel_size = 0.0016
		if by_player:
			add_to_tray(last_payout)
	else:
		_status("NO WIN  -  TRY AGAIN" if by_player else "", Color(0.8, 0.8, 0.8))
		_win_label.text = "WIN 0"
	_update_displays()
	settled.emit(self, spin_bet, last_payout, by_player)
	# Player walked away mid-spin: winnings go straight to their Chips.
	if by_player and not player_using and tray_amount > 0:
		collect_tray()


func add_to_tray(amount: int) -> void:
	tray_amount += amount
	if _tray_stack and is_instance_valid(_tray_stack):
		_tray_stack.queue_free()
	_tray_stack = build_tray_pile(_tray_root, tray_amount, TRAY_POS)
	HubChips.drop_in(_tray_stack, 0.12)
	tray_click.tooltip = "Collect %d Chips  [C]" % tray_amount


## A spill of chips across the tray: small denominations so even a modest
## win looks like a handful, laid out in short stacks side by side.
static func build_tray_pile(parent: Node3D, amount: int, pos: Vector3) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.set_meta("amount", amount)
	parent.add_child(root)
	var chips := _pile_chips(amount, [25, 5, 1])
	if chips.size() > 48:
		chips = _pile_chips(amount, [100, 25, 5, 1])
	if chips.size() > 48:
		chips = HubChips.breakdown(amount)
	var sc := 2.2
	var per := 5
	var cols := int(ceil(chips.size() / float(per)))
	var pitch := HubChips.RADIUS * 2.15 * sc
	var max_cols := 4
	for i in chips.size():
		var col := (i / per) % max_cols
		var layer := i / (per * max_cols)
		var row := i % per + layer * per
		var shown_cols := mini(cols, max_cols)
		var c := HubChips.make_chip(chips[i], sc)
		var jitter := Vector3(sin(i * 12.9898) * 0.003, 0, cos(i * 78.233) * 0.004)
		c.position = Vector3((col - (shown_cols - 1) / 2.0) * pitch, row * HubChips.THICK * sc, (0.012 if col % 2 == 0 else -0.012)) + jitter
		c.rotation.y = i * 0.7
		root.add_child(c)
	return root


static func _pile_chips(amount: int, denoms: Array) -> Array[int]:
	var out: Array[int] = []
	var left := amount
	for d in denoms:
		while left >= int(d):
			out.append(int(d))
			left -= int(d)
	return out


## Moves the tray's chips into the player's Chips. Returns the amount.
func collect_tray() -> int:
	if tray_amount <= 0:
		return 0
	var amt := tray_amount
	tray_amount = 0
	HubState.change("chips", amt, "casino_slots_win")
	tray_click.tooltip = "Win tray (empty)"
	if _tray_stack and is_instance_valid(_tray_stack):
		var st := _tray_stack
		_tray_stack = null
		var tw := st.create_tween()
		tw.set_parallel(true)
		tw.tween_property(st, "position", st.position + Vector3(0, 0.25, 0.4), 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(st, "scale", Vector3.ONE * 0.4, 0.35)
		tw.chain().tween_callback(st.queue_free)
	var ft := HubFX.float_text(self, TRAY_POS + Vector3(0, 0.15, 0.1), "+%d Chips" % amt, Color(0.5, 1.0, 0.6), 40, 0.25, 1.4)
	ft.pixel_size = 0.0016
	_update_displays()
	return amt


# ================================================================ focus
const EYE := Vector3(0.0, 1.5, 1.72)
const LOOK := Vector3(0.0, 1.36, 0.0)


func begin(p_hub: Hub = null) -> void:
	if p_hub:
		hub = p_hub
	if hub == null:
		return
	player_using = true
	hub.focus_view(self, Hub.view(to_global(EYE), to_global(LOOK)), "Click SPIN or the lever  -  Space spin   Up/Down or wheel bet   C collect tray   Esc leave", _on_exit)
	if not hub.focus_wheel.is_connected(_on_wheel):
		hub.focus_wheel.connect(_on_wheel)
	_status("PULL TO PLAY", Color(1.0, 0.85, 0.4))
	_update_displays()


func _on_exit() -> void:
	player_using = false
	if hub and hub.focus_wheel.is_connected(_on_wheel):
		hub.focus_wheel.disconnect(_on_wheel)
	if not spinning:
		collect_tray()


func _on_wheel(step_dir: int) -> void:
	if hub and hub.focus_owner == self:
		change_bet(step_dir)


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self:
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match (event as InputEventKey).keycode:
		KEY_SPACE:
			player_spin()
		KEY_UP, KEY_W:
			_press("bet_up")
			change_bet(1)
		KEY_DOWN, KEY_S:
			_press("bet_down")
			change_bet(-1)
		KEY_C:
			collect_tray()
		_:
			return
	get_viewport().set_input_as_handled()


# ================================================================ visuals
func _status(text: String, c: Color) -> void:
	if _status_label:
		_status_label.text = text
		_status_label.modulate = c


func _update_displays() -> void:
	if _bet_label == null:
		return
	_bet_label.text = "BET %d" % bet()
	bet_down_button.enabled = not spinning and bet_index > 0
	bet_up_button.enabled = not spinning and bet_index < CasinoSlots.BETS.size() - 1
	_chips_label.text = "YOUR CHIPS  %d" % HubState.chips if player_using else ""


func _press(btn: String) -> void:
	var mi: MeshInstance3D = _btn_meshes.get(btn)
	if mi == null:
		return
	var base_y: float = mi.get_meta("base_y", mi.position.y)
	mi.set_meta("base_y", base_y)
	var tw := mi.create_tween()
	tw.tween_property(mi, "position:y", base_y - 0.012, 0.05)
	tw.tween_property(mi, "position:y", base_y, 0.12)


func _pull_lever() -> void:
	if _lever_pivot == null:
		return
	var tw := _lever_pivot.create_tween()
	tw.tween_property(_lever_pivot, "rotation:x", 1.15, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(_lever_pivot, "rotation:x", 0.0, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _animate_lights(dt: float) -> void:
	var on := mat(Color(1.0, 0.85, 0.4), 3.5)
	var off := mat(Color(1.0, 0.8, 0.35), 0.4)
	if _win_t > 0.0:
		_win_t = maxf(0.0, _win_t - dt)
		var fast := int(_t * (18.0 if _win_big else 12.0))
		for k in _bulbs.size():
			_bulbs[k].material_override = on if (k + fast) % 2 == 0 else off
		_topper.material_override = mat(Color(1.0, 0.72, 0.15), 1.6) if fast % 2 == 0 else mat(Color(1.0, 0.35, 0.8), 1.0)
		if _win_t <= 0.0:
			_payline.material_override = mat(Color(0.9, 0.15, 0.1), 0.6)
	else:
		var head := int(_t * (9.0 if spinning else 3.0))
		for k in _bulbs.size():
			_bulbs[k].material_override = on if (k + head) % 5 == 0 else off
		_topper.material_override = mat(Color(1.0, 0.35, 0.8), 1.0 + 0.35 * sin(_t * 2.0 + number))
