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
		m.roughness = 0.5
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
	# Lower cabinet + base plinth.
	bx(self, Vector3(0.82, 0.08, 0.74), Vector3(0, 0.04, 0), Color(0.08, 0.06, 0.07))
	bx(self, Vector3(0.78, 0.9, 0.7), Vector3(0, 0.5, 0), CAB)
	bx(self, Vector3(0.7, 0.03, 0.01), Vector3(0, 0.3, 0.352), GOLD, 1.2)
	bx(self, Vector3(0.7, 0.03, 0.01), Vector3(0, 0.55, 0.352), GOLD, 1.2)
	var logo := label(self, "BOLT BANDIT", Vector3(0, 0.425, 0.356), GOLD, 64, 0.0018)
	logo.outline_size = 10
	# Head: back box, side cheeks, top cap, front bezels around the reel window.
	bx(self, Vector3(0.78, 0.9, 0.3), Vector3(0, 1.45, -0.2), Color(0.03, 0.02, 0.03))
	for sx in [-0.37, 0.37]:
		bx(self, Vector3(0.04, 0.9, 0.42), Vector3(sx, 1.45, 0.0), CAB)
	bx(self, Vector3(0.78, 0.04, 0.42), Vector3(0, 1.9, 0.0), CAB_DARK)
	bx(self, Vector3(0.78, 0.31, 0.04), Vector3(0, 1.745, FRONT_Z), CAB)          # top bezel
	bx(self, Vector3(0.78, 0.25, 0.04), Vector3(0, 1.125, FRONT_Z), CAB)          # bottom bezel
	for sx in [-0.35, 0.35]:
		bx(self, Vector3(0.08, 0.34, 0.04), Vector3(sx, REEL_Y, FRONT_Z), CAB)     # side bezels
	# Chrome window trim and reel dividers.
	bx(self, Vector3(0.64, 0.012, 0.012), Vector3(0, REEL_Y + 0.176, FRONT_Z + 0.022), CHROME)
	bx(self, Vector3(0.64, 0.012, 0.012), Vector3(0, REEL_Y - 0.176, FRONT_Z + 0.022), CHROME)
	for sx in [-0.316, 0.316]:
		bx(self, Vector3(0.012, 0.36, 0.012), Vector3(sx, REEL_Y, FRONT_Z + 0.022), CHROME)
	for sx in [-0.1, 0.1]:
		bx(self, Vector3(0.022, 0.34, 0.02), Vector3(sx, REEL_Y, REEL_R + 0.012), Color(0.1, 0.1, 0.12))
	# Payline: a thin line across the middle plus arrows on the side bezels.
	_payline = bx(self, Vector3(0.62, 0.005, 0.004), Vector3(0, REEL_Y, REEL_R + 0.016), Color(0.9, 0.15, 0.1), 0.6)
	for sx in [-1.0, 1.0]:
		var ar := bx(self, Vector3(0.035, 0.035, 0.01), Vector3(sx * 0.335, REEL_Y, FRONT_Z + 0.024), Color(1.0, 0.25, 0.1), 1.5)
		ar.rotation.z = PI / 4
	# Reels.
	for i in 3:
		_build_reel(i)
	# LED displays on the top bezel.
	bx(self, Vector3(0.64, 0.17, 0.008), Vector3(0, 1.725, FRONT_Z + 0.022), Color(0.03, 0.02, 0.02))
	_bet_label = label(self, "BET 5", Vector3(-0.17, 1.755, FRONT_Z + 0.028), LED, 56, 0.0014)
	_win_label = label(self, "WIN 0", Vector3(0.17, 1.755, FRONT_Z + 0.028), Color(0.4, 1.0, 0.4), 56, 0.0014)
	_status_label = label(self, "PULL TO PLAY", Vector3(0, 1.675, FRONT_Z + 0.028), Color(1.0, 0.85, 0.4), 34, 0.0012)
	_chips_label = label(self, "", Vector3(0, 1.855, FRONT_Z + 0.024), Color(0.5, 0.95, 1.0), 30, 0.0011)
	# Pay table on the bottom bezel: two rows of triples, one line of pairs.
	var rows := CasinoSlots.pay_table()
	for k in 6:
		var col := k % 3
		var row := k / 3
		var txt := "%s  x%d" % [String(rows[k][0]), int(rows[k][1])]
		var l := label(self, txt, Vector3(-0.21 + col * 0.21, 1.205 - row * 0.042, FRONT_Z + 0.024), Color(1.0, 0.9, 0.65), 24, 0.0011)
		l.outline_size = 4
	var pairs := label(self, "PAIRS:  7 7  x%d    CORE CORE  x%d    BOLT BOLT  x%d" % [CasinoSlots.PAIR_SEVEN, CasinoSlots.PAIR_CORE, CasinoSlots.PAIR_BOLT], Vector3(0, 1.123, FRONT_Z + 0.024), Color(0.75, 0.95, 1.0), 20, 0.0011)
	pairs.outline_size = 4
	# Chasing bulbs down both edges of the head and across the top.
	for k in 8:
		for sx in [-0.385, 0.385]:
			_bulbs.append(bx(self, Vector3(0.03, 0.03, 0.03), Vector3(sx, 1.08 + k * 0.11, FRONT_Z + 0.03), Color(1.0, 0.8, 0.35), 0.4))
	for k in 7:
		_bulbs.append(bx(self, Vector3(0.03, 0.03, 0.03), Vector3(-0.3 + k * 0.1, 1.885, FRONT_Z + 0.03), Color(1.0, 0.8, 0.35), 0.4))
	# Topper.
	bx(self, Vector3(0.74, 0.05, 0.3), Vector3(0, 1.945, -0.02), GOLD)
	_topper = bx(self, Vector3(0.68, 0.3, 0.16), Vector3(0, 2.12, -0.02), Color(1.0, 0.35, 0.8), 1.0)
	var tl := label(self, "BOLT BANDIT", Vector3(0, 2.15, 0.065), Color(1.0, 0.95, 0.6), 72, 0.0016)
	tl.outline_size = 14
	tl.outline_modulate = Color(0.35, 0.0, 0.2)
	label(self, "machine %d" % number, Vector3(0, 2.035, 0.065), Color(1.0, 1.0, 1.0), 32, 0.0012)
	_build_deck()
	_build_lever()
	_build_tray()


func _build_reel(i: int) -> void:
	var pivot := Node3D.new()
	pivot.position = Vector3(REEL_X[i], REEL_Y, 0)
	add_child(pivot)
	_reels.append(pivot)
	# Dark drum core so the gaps between faces read as a solid wheel.
	var core := MeshInstance3D.new()
	core.mesh = _cyl_mesh(REEL_R - 0.012, REEL_W - 0.01, 20)
	core.material_override = mat(Color(0.08, 0.06, 0.06))
	core.rotation.z = PI / 2
	pivot.add_child(core)
	var face_h := 2.0 * REEL_R * tan(PI / FACES)
	var list: Array[Node3D] = []
	for k in FACES:
		var a := k * TAU / FACES
		var f := Node3D.new()
		f.position = Vector3(0, REEL_R * sin(a), REEL_R * cos(a))
		f.rotation.x = -a
		pivot.add_child(f)
		bx(f, Vector3(REEL_W, face_h * 0.97, 0.008), Vector3.ZERO, Color(1.0, 0.97, 0.9), 0.75)
		var sym := Node3D.new()
		sym.position = Vector3(0, 0, 0.006)
		f.add_child(sym)
		build_symbol(sym, STRIP[k], face_h * 0.82)
		list.append(f)
	_faces.append(list)


func _build_deck() -> void:
	_deck = Node3D.new()
	_deck.position = Vector3(0, 0.985, 0.33)
	_deck.rotation.x = 0.28
	add_child(_deck)
	bx(_deck, Vector3(0.78, 0.05, 0.26), Vector3.ZERO, Color(0.12, 0.08, 0.09))
	bx(_deck, Vector3(0.78, 0.012, 0.02), Vector3(0, 0.02, 0.125), GOLD)
	var top := 0.025
	_btn_meshes["bet_down"] = bx(_deck, Vector3(0.1, 0.03, 0.08), Vector3(-0.27, top + 0.012, 0.01), Color(0.95, 0.75, 0.2), 0.5)
	_btn_meshes["bet_up"] = bx(_deck, Vector3(0.1, 0.03, 0.08), Vector3(-0.14, top + 0.012, 0.01), Color(0.95, 0.75, 0.2), 0.5)
	_btn_meshes["spin"] = bx(_deck, Vector3(0.22, 0.035, 0.11), Vector3(0.14, top + 0.014, 0.0), Color(1.0, 0.15, 0.1), 0.9)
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


func _build_lever() -> void:
	bx(self, Vector3(0.05, 0.14, 0.14), Vector3(0.415, 1.25, 0.0), CHROME)
	_lever_pivot = Node3D.new()
	_lever_pivot.position = Vector3(0.46, 1.25, 0.0)
	add_child(_lever_pivot)
	var arm := cyl(_lever_pivot, 0.014, 0.42, Vector3(0, 0.21, 0), CHROME)
	arm.name = "Arm"
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.045
	sm.height = 0.09
	ball.mesh = sm
	ball.material_override = mat(Color(1.0, 0.12, 0.1), 0.6)
	ball.position = Vector3(0, 0.44, 0)
	_lever_pivot.add_child(ball)
	lever_click = HubClickable.make(_lever_pivot, Vector3(0.12, 0.5, 0.12), Vector3(0, 0.26, 0), "Pull the lever  [Space]", func(_b: int, _p: Vector3) -> void: player_spin())
	lever_click.highlight = ball


func _build_tray() -> void:
	_tray_root = Node3D.new()
	add_child(_tray_root)
	bx(_tray_root, Vector3(0.5, 0.2, 0.01), Vector3(0, TRAY_POS.y + 0.09, 0.352), Color(0.05, 0.04, 0.05))
	bx(_tray_root, Vector3(0.5, 0.015, 0.17), Vector3(0, TRAY_POS.y - 0.008, TRAY_POS.z), CHROME)
	bx(_tray_root, Vector3(0.5, 0.06, 0.012), Vector3(0, TRAY_POS.y + 0.02, TRAY_POS.z + 0.085), CHROME)
	for sx in [-0.25, 0.25]:
		bx(_tray_root, Vector3(0.012, 0.06, 0.17), Vector3(sx, TRAY_POS.y + 0.02, TRAY_POS.z), CHROME)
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


## Hub freed mid-spin or with chips still in the tray (scene change, quit):
## settle straight into the player's Chips so nothing is lost.
func _exit_tree() -> void:
	var owed := tray_amount
	tray_amount = 0
	if spinning and by_player:
		spinning = false
		last_payout = CasinoSlots.payout(result, spin_bet)
		owed += last_payout
	if owed > 0:
		HubState.change("chips", owed, "casino_slots_win")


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
