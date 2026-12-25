class_name RouletteTable
extends Node3D
## In-world European single-zero roulette table for the Lucky Bolt casino.
## The table runs rounds on its own (BETTING -> SPINNING -> PAYOUT) whether
## or not the player is seated. The player sits down through the casino's
## HubInteractable (sit()), the camera pans to a seat view over the felt and
## bets are placed by clicking the layout cells: physical chips drop onto
## the felt. When betting closes the camera pans to the wheel, the ball is
## launched, decelerates and drops exactly into the pocket the seeded RNG
## picked, then the camera pans back, a marker sits on the winning number,
## the croupier sweeps losing stacks and pushes payouts next to winners.
## Bets stay in play if the player walks away and are paid out with a toast.
##
## Logic (colours, payouts, wheel order) comes from CasinoRoulette.
## Tests: force_result(n), step(dt), time_scale, place_bet/remove_bet.

enum Phase { BETTING, SPINNING, PAYOUT }

const BET_TIME := 20.0
const LAUNCH_DELAY := 0.8
const BALL_TIME := 6.5
const SETTLE_HOLD := 1.4
const SPIN_TIME := LAUNCH_DELAY + BALL_TIME + SETTLE_HOLD
const PAYOUT_TIME := 7.0
const LAST_CALL := 5.0
const SAY_H := 1.9   # croupier speech bubble height (stays in the seat view)

const DENOMS: Array[int] = [1, 5, 25, 100, 500]
const CHIP_SCALE := 2.0

# Layout geometry (table-local metres). Numbers run along +X; the row of
# column-1 numbers (1, 4, 7 ...) is nearest the player (+Z side).
const FELT_Y := 0.92
const CELL_W := 0.22
const CELL_D := 0.30
const X_GRID0 := -0.75
const Z_ROW0 := 0.05
const Z_DOZEN := 0.31
const Z_EVEN := 0.53
const OUT_D := 0.22

# Wheel geometry (relative to the wheel root, which sits on the felt).
const WHEEL_POS := Vector3(-1.78, FELT_Y, -0.05)
const R_TRACK := 0.56
const R_DEFLECT := 0.47
const R_POCKET := 0.375
const R_NUMBERS := 0.455
const Y_TRACK := 0.168
const Y_POCKET := 0.145
const BALL_R := 0.016

const GOLD := Color(0.95, 0.75, 0.3)
const FELT := Color(0.05, 0.36, 0.18)
const LINE := Color(0.88, 0.86, 0.78)
const WOOD := Color(0.3, 0.15, 0.06)
const PLAYER_RING := Color(0.3, 0.95, 1.0)

const NPC_NAMES: Array[String] = ["Vex", "Dot Mallory", "Grease"]
const NPC_SEATS: Array[Vector3] = [Vector3(-0.95, 0, 1.73), Vector3(1.85, 0, 1.73), Vector3(3.0, 0, -0.1)]
const NPC_ROTS: Array[float] = [0.15, -0.2, PI / 2]
const NPC_OFFSETS: Array[Vector3] = [Vector3(-0.055, 0, -0.085), Vector3(0.055, 0, -0.085), Vector3(0.0, 0, 0.095)]

var hub: Hub
var casino: Node
var logic: CasinoRoulette
var time_scale: float = 1.0
var debug_fast: bool = false   # tests: skip camera pans

var phase: int = Phase.BETTING
var phase_time: float = 0.0
var round_no: int = 0
var result: int = -1
var forced_result: int = -1
var history: Array[int] = []
var seated: bool = false
var selected_denom: int = 5

## Player bets: key "type:arg" -> Array[int] of chip denominations (in order placed).
var player_chips: Dictionary = {}
var last_round_chips: Dictionary = {}
## NPC bets this round: [{npc, type, arg, amount, node}]
var npc_bets: Array[Dictionary] = []
## Result of the last settled round, for UI and tests.
var last_payout: int = 0
var last_stake: int = 0
var last_message: String = ""

var cells: Dictionary = {}           # key -> HubClickable
var cell_info: Dictionary = {}       # key -> {type, arg, pos, size, mesh}
var rack: Dictionary = {}            # denom -> {node, click, ring}
var _pstacks: Dictionary = {}        # key -> stack Node3D (player)
var _npc_plan: Array[Dictionary] = []   # [{npc, at, type, arg, amount}]
var _npc_rng := RandomNumberGenerator.new()
var _settle_fx: Array[Dictionary] = []  # [{node, win, owner, payout, key}]
var _fx_step: int = 0
var _marker: Node3D
var _win_glows: Array[Node3D] = []

# Wheel
var _wheel_root: Node3D
var _rotor: Node3D
var _ball: MeshInstance3D
var _rotor_speed: float = 0.35
var _ball_phi0: float = 0.0
var _ball_w: float = 0.0
var _landed: bool = true
var _ball_rest_index: int = 0

# People and props
var croupier: Node3D
var _croupier_parts: Dictionary = {}
var npcs: Array[Node3D] = []
var _npc_parts: Array[Dictionary] = []
var _npc_colors: Array[Color] = []
var _npc_reach: Array[float] = [0.0, 0.0, 0.0]
var _npc_mood: Array[float] = [0.0, 0.0, 0.0]
var _sweep_t: float = 0.0
var _t: float = 0.0
var _display_title: Label3D
var _display_count: Label3D
var _history_labels: Array[Label3D] = []
var _info_label: Label3D
var _info_text: String = ""


func setup(p_hub: Hub, p_casino: Node, p_logic: CasinoRoulette = null) -> void:
	hub = p_hub
	casino = p_casino
	logic = p_logic if p_logic != null else CasinoRoulette.new()
	_npc_rng.seed = 90210
	_build_table()
	_build_layout()
	_build_wheel()
	_build_rack_and_plaques()
	_build_displays()
	_build_people()
	if hub:
		hub.focus_wheel.connect(_on_focus_wheel)
	_start_betting()


# =============================================================== building
func _build_table() -> void:
	# Body (collision) in lacquered wood, a brass band and an amber under-glow.
	var body := Hub.solid_box(self, Vector3(5.0, FELT_Y - 0.04, 2.5), Vector3(0.05, (FELT_Y - 0.04) / 2, 0), WOOD)
	for c in body.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).material_override = CasinoArt.wood(WOOD)
	var trim := CasinoArt.wood(WOOD.darkened(0.3))
	CasinoArt.bbox(self, Vector3(5.08, 0.05, 2.58), Vector3(0.05, FELT_Y - 0.06, 0), trim, 0.015)
	CasinoArt.add(self, CasinoArt.sweep(CasinoArt.rrect_path(Vector3(0.05, FELT_Y - 0.085, 0), Vector2(5.1, 2.6), 0.03, 2), 0.016, 0.014, true, 6), CasinoArt.brass())
	CasinoArt.add(self, CasinoArt.sweep(CasinoArt.rrect_path(Vector3(0.05, 0.12, 0), Vector2(4.9, 2.4), 0.03, 2), 0.012, 0.012, true, 6), CasinoArt.glow(Color(1.0, 0.55, 0.2), 2.5))
	var felt := CasinoArt.bbox(self, Vector3(4.86, 0.03, 2.36), Vector3(0.05, FELT_Y - 0.015, 0), CasinoArt.felt(FELT), 0.004)
	felt.name = "Felt"
	# Padded leather rail with stitching, on a lacquered wood cap.
	CasinoArt.add(self, CasinoArt.sweep(CasinoArt.rrect_path(Vector3(0.05, FELT_Y - 0.005, 0), Vector2(4.88, 2.38), 0.1, 5), 0.2, 0.05, true, 8, 4.0, 0.8), trim)
	CasinoArt.add(self, CasinoArt.sweep(CasinoArt.rrect_path(Vector3(0.05, FELT_Y + 0.035, 0), Vector2(4.86, 2.36), 0.12, 6), 0.16, 0.07, true, 14, 8.0, 0.25), CasinoArt.leather_stitched(Color(0.24, 0.07, 0.05)))
	# Plinth, and raised panels with brass beading along the long sides.
	CasinoArt.bbox(self, Vector3(4.6, 0.06, 2.2), Vector3(0.05, 0.03, 0), CasinoArt.plastic(Color(0.05, 0.04, 0.04), 0.4), 0.01)
	var panel := CasinoArt.wood(WOOD.lightened(0.12))
	for sz in [-1.0, 1.0]:
		for k in 4:
			var px := 0.05 - 1.8 + k * 1.2
			CasinoArt.bbox(self, Vector3(1.0, 0.5, 0.03), Vector3(px, 0.46, sz * 1.255), panel, 0.015)
			CasinoArt.bbox(self, Vector3(0.9, 0.008, 0.008), Vector3(px, 0.25, sz * 1.272), CasinoArt.brass(), 0.002)
			CasinoArt.bbox(self, Vector3(0.9, 0.008, 0.008), Vector3(px, 0.67, sz * 1.272), CasinoArt.brass(), 0.002)
	# Stools on the player side.
	for sx in [-0.95, 0.5, 1.85]:
		CasinoArt.stool(self, Vector3(sx, 0, 1.75), 0.72, Color(0.55, 0.05, 0.09), 0.24)
	# Croupier's chip bank: a lacquered tray with brass dividers.
	CasinoArt.bbox(self, Vector3(0.66, 0.03, 0.22), Vector3(-0.55, FELT_Y + 0.015, -0.98), trim, 0.008)
	for k in 6:
		CasinoArt.bbox(self, Vector3(0.006, 0.03, 0.2), Vector3(-0.85 + k * 0.12, FELT_Y + 0.035, -0.98), CasinoArt.brass(), 0.002)
	for k in 5:
		var d: int = DENOMS[k]
		var st := Node3D.new()
		st.position = Vector3(-0.79 + k * 0.12, FELT_Y + 0.03, -0.98)
		st.scale = Vector3.ONE * CHIP_SCALE
		add_child(st)
		for j in 8 + (k * 3) % 5:
			var c := HubChips.make_chip(d)
			c.position.y = j * HubChips.THICK
			st.add_child(c)


func _add_cell(type: String, arg: int, pos: Vector3, size: Vector2, color: Color, text: String, text_color: Color = Color.WHITE, font: int = 64) -> void:
	var key := bet_key(type, arg)
	var mesh := CasinoArt.bbox(self, Vector3(size.x - 0.012, 0.006, size.y - 0.012), Vector3(pos.x, FELT_Y + 0.004, pos.z), CasinoArt.felt(color), 0.0015)
	if text != "":
		var l := HubFX.text(self, Vector3(pos.x, FELT_Y + 0.0085, pos.z), text, text_color, font, 0.0011)
		l.rotation = Vector3(-PI / 2, 0, 0)
		l.outline_size = 4
		if type == "straight" or type == "column":
			l.rotation = Vector3(-PI / 2, 0, 0)
	var click := HubClickable.make(self, Vector3(size.x, 0.05, size.y), Vector3(pos.x, FELT_Y + 0.025, pos.z), "", _on_cell_clicked.bind(key))
	click.highlight = mesh
	click.payload = key
	cells[key] = click
	cell_info[key] = {"type": type, "arg": arg, "pos": Vector3(pos.x, FELT_Y + 0.008, pos.z), "size": size, "mesh": mesh}
	_refresh_tooltip(key)


static func pocket_color(n: int) -> Color:
	match CasinoRoulette.color_of(n):
		"green": return Color(0.05, 0.55, 0.2)
		"red": return Color(0.78, 0.08, 0.1)
	return Color(0.08, 0.08, 0.1)


func _build_layout() -> void:
	# A cream base under the layout; cells are inset so it reads as lines.
	var x_end := X_GRID0 + 12 * CELL_W + CELL_W
	var x_start := X_GRID0 - CELL_W
	var z_top := Z_ROW0 - 2 * CELL_D - CELL_D / 2
	var z_bot := Z_EVEN + OUT_D / 2
	CasinoArt.bbox(self, Vector3(x_end - x_start + 0.012, 0.004, z_bot - z_top + 0.012), Vector3((x_end + x_start) / 2, FELT_Y + 0.002, (z_top + z_bot) / 2), CasinoArt.felt(LINE), 0.001)
	# Zero spans the three rows.
	_add_cell("straight", 0, Vector3(X_GRID0 - CELL_W / 2, 0, Z_ROW0 - CELL_D), Vector2(CELL_W, CELL_D * 3), pocket_color(0), "0", Color.WHITE, 90)
	for n in range(1, 37):
		var col := (n - 1) / 3
		var row := (n - 1) % 3
		var p := Vector3(X_GRID0 + CELL_W * (col + 0.5), 0, Z_ROW0 - row * CELL_D)
		_add_cell("straight", n, p, Vector2(CELL_W, CELL_D), pocket_color(n), str(n), Color.WHITE, 80)
	# Columns ("2 to 1") at the far end of each row.
	for row in 3:
		_add_cell("column", row, Vector3(X_GRID0 + 12 * CELL_W + CELL_W / 2, 0, Z_ROW0 - row * CELL_D), Vector2(CELL_W, CELL_D), FELT.lightened(0.06), "2:1", Color(1, 0.95, 0.8), 54)
	# Dozens.
	for k in 3:
		_add_cell("dozen", k, Vector3(X_GRID0 + CELL_W * (4 * k + 2), 0, Z_DOZEN), Vector2(CELL_W * 4, OUT_D), FELT.lightened(0.06), ["1st 12", "2nd 12", "3rd 12"][k], Color(1, 0.95, 0.8), 70)
	# Even-money row.
	var evens := [["low", "1-18"], ["even", "EVEN"], ["red", "RED"], ["black", "BLACK"], ["odd", "ODD"], ["high", "19-36"]]
	for k in 6:
		var typ: String = evens[k][0]
		var col: Color = FELT.lightened(0.06)
		if typ == "red":
			col = pocket_color(1)
		elif typ == "black":
			col = pocket_color(2)
		_add_cell(typ, 0, Vector3(X_GRID0 + CELL_W * (2 * k + 1), 0, Z_EVEN), Vector2(CELL_W * 2, OUT_D), col, String(evens[k][1]), Color(1, 0.95, 0.8), 64)
	# Table name printed on the felt.
	var name_l := HubFX.text(self, Vector3(0.6, FELT_Y + 0.006, -0.93), "LUCKY BOLT  -  SINGLE ZERO", Color(0.95, 0.8, 0.4, 0.8), 64, 0.0013)
	name_l.rotation = Vector3(-PI / 2, 0, 0)
	var lim := HubFX.text(self, Vector3(0.6, FELT_Y + 0.006, -0.83), "straight 35:1   dozens / columns 2:1   even chances 1:1", Color(0.9, 0.9, 0.8, 0.7), 40, 0.0011)
	lim.rotation = Vector3(-PI / 2, 0, 0)


func _build_wheel() -> void:
	_wheel_root = Node3D.new()
	_wheel_root.position = WHEEL_POS
	add_child(_wheel_root)
	# Bowl: one turned wooden piece (outer wall, rim, sloped ball track) with
	# a brass rim, a polished track and chrome diamond deflectors.
	var bowl := CasinoArt.lathe(PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(0.72, 0.0), Vector2(0.75, 0.02), Vector2(0.76, 0.05), Vector2(0.76, 0.18),
		Vector2(0.75, 0.205), Vector2(0.7, 0.212), Vector2(0.665, 0.2), Vector2(0.64, 0.17), Vector2(0.625, 0.16)]), 64, "rw_bowl")
	CasinoArt.add(_wheel_root, bowl, CasinoArt.wood(Color(0.32, 0.16, 0.06)))
	CasinoArt.add(_wheel_root, CasinoArt.torus_mesh(0.745, 0.768, 64, 8), CasinoArt.brass(), Vector3(0, 0.2, 0))
	CasinoArt.add(_wheel_root, CasinoArt.torus_mesh(0.755, 0.772, 64, 6), CasinoArt.brass(0.6), Vector3(0, 0.03, 0))
	var track := CasinoArt.lathe(PackedVector2Array([Vector2(0.627, 0.16), Vector2(0.56, 0.151), Vector2(0.49, 0.147), Vector2(0.49, 0.118)]), 64, "rw_track")
	CasinoArt.add(_wheel_root, track, CasinoArt.plastic(Color(0.74, 0.58, 0.38), 0.22))
	var diamond := CasinoArt.lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.018, 0.006), Vector2(0, 0.013)]), 4, "rw_diamond")
	for k in 8:
		var a := k * TAU / 8.0 + 0.2
		var dfl := CasinoArt.add(_wheel_root, diamond, CasinoArt.chrome(), Vector3(sin(a) * 0.53, 0.149, -cos(a) * 0.53))
		dfl.rotation.y = -a + (PI / 4 if k % 2 == 0 else 0.0)
		dfl.scale = Vector3(0.7, 1.0, 1.6) if k % 2 == 0 else Vector3(1.0, 1.0, 1.0)

	_rotor = Node3D.new()
	_rotor.position = Vector3.ZERO
	_wheel_root.add_child(_rotor)
	CasinoArt.add(_rotor, CasinoArt.cyl_mesh(0.488, 0.488, 0.02, 48), CasinoArt.wood(Color(0.2, 0.1, 0.04)), Vector3(0, 0.115, 0))
	# Number band and pocket floors as coloured sector rings (one mesh per
	# colour), chrome frets between pockets and chrome separator rings.
	var step := TAU / 37.0
	for colname in ["red", "black", "green"]:
		var idx: Array[int] = []
		for i in 37:
			if CasinoRoulette.color_of(CasinoRoulette.WHEEL[i]) == colname:
				idx.append(i)
		var col := pocket_color(CasinoRoulette.WHEEL[idx[0]])
		CasinoArt.add(_rotor, _sector_mesh(idx, 0.418, 0.488, 0.134, 0.14), CasinoArt.plastic(col, 0.22))
		CasinoArt.add(_rotor, _sector_mesh(idx, 0.338, 0.414, 0.12, 0.127), CasinoArt.plastic(col.darkened(0.25), 0.35))
	var fret_mesh := MeshKit.bevel_box(Vector3(0.005, 0.022, 0.082), 0.002)
	for i in 37:
		var n: int = CasinoRoulette.WHEEL[i]
		var a := i * step
		var l := Label3D.new()
		l.text = str(n)
		l.font_size = 40
		l.pixel_size = 0.0011
		l.outline_size = 0
		l.modulate = Color(1, 0.97, 0.88)
		l.position = Vector3(sin(a) * R_NUMBERS, 0.1415, -cos(a) * R_NUMBERS)
		l.rotation = Vector3(-PI / 2, -a, 0)
		_rotor.add_child(l)
		var fa := a + step / 2
		var fret := CasinoArt.add(_rotor, fret_mesh, CasinoArt.chrome(), Vector3(sin(fa) * R_POCKET, 0.137, -cos(fa) * R_POCKET))
		fret.rotation.y = -fa
	CasinoArt.add(_rotor, CasinoArt.torus_mesh(0.411, 0.42, 64, 6), CasinoArt.chrome(), Vector3(0, 0.141, 0), Vector3.ZERO, Vector3(1, 0.7, 1))
	CasinoArt.add(_rotor, CasinoArt.torus_mesh(0.484, 0.494, 64, 6), CasinoArt.brass(), Vector3(0, 0.141, 0), Vector3.ZERO, Vector3(1, 0.6, 1))
	# Cone in lacquered wood with brass rings; chrome turret and cross arms.
	var cone := CasinoArt.lathe(PackedVector2Array([Vector2(0.342, 0.12), Vector2(0.338, 0.135), Vector2(0.3, 0.143), Vector2(0.13, 0.198), Vector2(0.07, 0.21), Vector2(0.0, 0.212)]), 48, "rw_cone")
	CasinoArt.add(_rotor, cone, CasinoArt.wood(Color(0.42, 0.24, 0.09), true, 4.0))
	CasinoArt.add(_rotor, CasinoArt.torus_mesh(0.33, 0.345, 48, 6), CasinoArt.brass(), Vector3(0, 0.138, 0), Vector3.ZERO, Vector3(1, 0.6, 1))
	CasinoArt.add(_rotor, CasinoArt.torus_mesh(0.125, 0.14, 40, 6), CasinoArt.brass(), Vector3(0, 0.199, 0), Vector3.ZERO, Vector3(1, 0.6, 1))
	var turret := CasinoArt.lathe(PackedVector2Array([
		Vector2(0.0, 0.205), Vector2(0.06, 0.205), Vector2(0.06, 0.215), Vector2(0.045, 0.228), Vector2(0.022, 0.236),
		Vector2(0.018, 0.27), Vector2(0.03, 0.278), Vector2(0.03, 0.302), Vector2(0.016, 0.31), Vector2(0.012, 0.34),
		Vector2(0.022, 0.352), Vector2(0.018, 0.366), Vector2(0.0, 0.372)]), 24, "rw_turret")
	CasinoArt.add(_rotor, turret, CasinoArt.chrome())
	var knob_mesh := CasinoArt.lathe(PackedVector2Array([Vector2(0, -0.02), Vector2(0.012, -0.016), Vector2(0.02, 0.0), Vector2(0.014, 0.016), Vector2(0, 0.022)]), 16, "rw_knob")
	for k in 2:
		var arm := CasinoArt.add(_rotor, CasinoArt.cyl_mesh(0.009, 0.009, 0.34, 12), CasinoArt.chrome(), Vector3(0, 0.29, 0), Vector3(0, k * PI / 2, PI / 2))
		arm.name = "Arm"
		for sgn in [-1.0, 1.0]:
			var knob := CasinoArt.add(_rotor, knob_mesh, CasinoArt.chrome(), Vector3(cos(k * PI / 2) * 0.18 * sgn, 0.29, -sin(k * PI / 2) * 0.18 * sgn), Vector3(0, -k * PI / 2, PI / 2 * sgn))
			knob.name = "Knob"

	_ball = MeshInstance3D.new()
	_ball.mesh = CasinoArt.sphere_mesh(BALL_R, 20)
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.97, 0.96, 0.92)
	bm.roughness = 0.08
	bm.metallic_specular = 1.0
	bm.clearcoat_enabled = true
	bm.clearcoat = 1.0
	bm.clearcoat_roughness = 0.02
	bm.emission_enabled = true
	bm.emission = Color(1, 1, 0.95)
	bm.emission_energy_multiplier = 0.2
	_ball.material_override = bm
	_wheel_root.add_child(_ball)
	_ball_rest_index = 0
	_place_ball_in_pocket(_ball_rest_index)


## Annulus sectors for the given pocket indices (same angle convention as
## the ball: x = sin, z = -cos), top at y1 with sides down to y0.
static func _sector_mesh(indices: Array[int], r_in: float, r_out: float, y0: float, y1: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := TAU / 37.0
	var z := Vector2.ZERO
	for i in indices:
		for k in 3:
			var a0 := (i - 0.5) * step + step * k / 3.0
			var a1 := a0 + step / 3.0
			var p := func(a: float, r: float, y: float) -> Vector3: return Vector3(sin(a) * r, y, -cos(a) * r)
			var up := Vector3.UP
			CasinoArt._tri_n(st, p.call(a0, r_in, y1), p.call(a0, r_out, y1), p.call(a1, r_out, y1), up, up, up, z, z, z)
			CasinoArt._tri_n(st, p.call(a0, r_in, y1), p.call(a1, r_out, y1), p.call(a1, r_in, y1), up, up, up, z, z, z)
			var out := Vector3(sin((a0 + a1) / 2), 0, -cos((a0 + a1) / 2))
			CasinoArt._tri_n(st, p.call(a0, r_out, y0), p.call(a1, r_out, y0), p.call(a1, r_out, y1), out, out, out, z, z, z)
			CasinoArt._tri_n(st, p.call(a0, r_out, y0), p.call(a1, r_out, y1), p.call(a0, r_out, y1), out, out, out, z, z, z)
	return st.commit()


func _build_rack_and_plaques() -> void:
	# Chip rack in front of the player's seat.
	CasinoArt.bbox(self, Vector3(0.7, 0.025, 0.16), Vector3(0.5, FELT_Y + 0.0125, 0.86), CasinoArt.wood(WOOD.darkened(0.3)), 0.008)
	CasinoArt.bbox(self, Vector3(0.71, 0.006, 0.006), Vector3(0.5, FELT_Y + 0.004, 0.94), CasinoArt.brass(), 0.002)
	for k in DENOMS.size():
		var d: int = DENOMS[k]
		var p := Vector3(0.24 + k * 0.13, FELT_Y + 0.025, 0.86)
		var st := Node3D.new()
		st.position = p
		st.scale = Vector3.ONE * CHIP_SCALE
		add_child(st)
		for j in 6:
			var c := HubChips.make_chip(d)
			c.position.y = j * HubChips.THICK
			st.add_child(c)
		var ring := RobotBuilder.add_cylinder(self, 0.056, 0.004, Vector3(p.x, FELT_Y + 0.027, p.z), Vector3.ZERO, Color(1, 0.9, 0.4))
		ring.material_override = RobotBuilder.make_mat(Color(1, 0.9, 0.4), true, 2.5)
		var lbl := HubFX.text(self, Vector3(p.x, FELT_Y + 0.03, p.z + 0.065), str(d), Color(1, 0.95, 0.8), 40, 0.0012)
		lbl.rotation = Vector3(-PI / 2, 0, 0)
		var click := HubClickable.make(self, Vector3(0.11, 0.12, 0.12), Vector3(p.x, FELT_Y + 0.06, p.z), "%d-Chip" % d, _on_rack_clicked.bind(d))
		rack[d] = {"node": st, "click": click, "ring": ring}
	# Clear / Rebet plaques on the felt by the rail.
	_plaque("CLEAR  [C]", Vector3(1.35, FELT_Y, 0.88), "Clear all your bets (refunded)", func(_b: int, _p: Vector3) -> void: clear_bets())
	_plaque("REBET  [R]", Vector3(1.72, FELT_Y, 0.88), "Repeat your last round's bets", func(_b: int, _p: Vector3) -> void: rebet())
	# Info plaque: your bet + your chips.
	_info_label = HubFX.text(self, Vector3(-0.35, FELT_Y + 0.008, 0.86), "", Color(1, 0.92, 0.6), 54, 0.0012)
	_info_label.rotation = Vector3(-PI / 2, 0, 0)
	_select(selected_denom)


func _plaque(text: String, p: Vector3, tip: String, cb: Callable) -> void:
	CasinoArt.bbox(self, Vector3(0.335, 0.012, 0.135), p + Vector3(0, 0.006, 0), CasinoArt.wood(WOOD.darkened(0.3)), 0.004)
	var m := CasinoArt.bbox(self, Vector3(0.32, 0.02, 0.12), p + Vector3(0, 0.01, 0), CasinoArt.brass(0.7), 0.005)
	var l := HubFX.text(self, p + Vector3(0, 0.0215, 0), text, Color(0.1, 0.06, 0.02), 50, 0.0011)
	l.outline_size = 0
	l.rotation = Vector3(-PI / 2, 0, 0)
	var c := HubClickable.make(self, Vector3(0.32, 0.06, 0.12), p + Vector3(0, 0.03, 0), tip, cb)
	c.highlight = m


func _build_displays() -> void:
	# Small countdown display on a chrome stand at the far edge of the table.
	var dp := Vector3(1.3, FELT_Y, -1.0)
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.045, 0.055, 0.012, 20), CasinoArt.brass(), dp + Vector3(0, 0.006, 0))
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.014, 0.014, 0.18, 12), CasinoArt.chrome(), dp + Vector3(0, 0.09, 0))
	var screen := CasinoArt.bbox(self, Vector3(0.62, 0.26, 0.03), dp + Vector3(0, 0.3, 0), CasinoArt.plastic(Color(0.02, 0.02, 0.03), 0.15), 0.006)
	screen.rotation.x = -0.35
	var frame := CasinoArt.bbox(self, Vector3(0.66, 0.3, 0.02), dp + Vector3(0, 0.3, -0.012), CasinoArt.brass(), 0.006)
	frame.rotation.x = -0.35
	var face := dp + Vector3(0, 0.3, 0)
	var tilt := Basis(Vector3.RIGHT, -0.35)
	_display_title = HubFX.text(self, face + tilt * Vector3(0, 0.07, 0.02), "PLACE YOUR BETS", HubUI.GOOD, 44, 0.0016)
	_display_title.rotation.x = -0.35
	_display_title.outline_size = 0
	_display_count = HubFX.text(self, face + tilt * Vector3(0, -0.035, 0.02), "20", Color(1, 0.9, 0.4), 90, 0.0016)
	_display_count.rotation.x = -0.35
	_display_count.outline_size = 0

	# Lit history board at the end of the table (recent numbers): a brass
	# frame with a lacquered moulding, black glass and marquee bulbs.
	var hb := Vector3(2.75, 0, -1.45)
	var pole := CasinoArt.lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.18, 0), Vector2(0.18, 0.015), Vector2(0.12, 0.04), Vector2(0.04, 0.07), Vector2(0.035, 0.85), Vector2(0.05, 0.86), Vector2(0.05, 0.9), Vector2(0, 0.9)]), 24, "hist_pole")
	CasinoArt.add(self, pole, CasinoArt.chrome(), hb)
	var board := Node3D.new()
	board.position = hb + Vector3(0, 1.5, 0)
	board.rotation.y = -0.55
	add_child(board)
	CasinoArt.bbox(board, Vector3(0.6, 1.32, 0.08), Vector3.ZERO, CasinoArt.plastic(Color(0.015, 0.015, 0.02), 0.08), 0.01)
	CasinoArt.bbox(board, Vector3(0.68, 1.4, 0.06), Vector3(0, 0, -0.02), CasinoArt.wood(WOOD.darkened(0.3)), 0.02)
	CasinoArt.bbox(board, Vector3(0.72, 1.44, 0.04), Vector3(0, 0, -0.035), CasinoArt.brass(), 0.015)
	CasinoArt.bbox(board, Vector3(0.5, 0.004, 0.004), Vector3(0, 0.5, 0.042), CasinoArt.brass(), 0.001)
	var bulb := CasinoArt.sphere_mesh(0.011, 8)
	var bulb_mat := CasinoArt.glow(Color(1.0, 0.85, 0.5), 3.0)
	for k in 14:
		CasinoArt.add(board, bulb, bulb_mat, Vector3(-0.33, -0.65 + k * 0.1, 0.0))
		CasinoArt.add(board, bulb, bulb_mat, Vector3(0.33, -0.65 + k * 0.1, 0.0))
	for k in 6:
		CasinoArt.add(board, bulb, bulb_mat, Vector3(-0.25 + k * 0.1, 0.69, 0.0))
		CasinoArt.add(board, bulb, bulb_mat, Vector3(-0.25 + k * 0.1, -0.69, 0.0))
	var head := HubFX.text(board, Vector3(0, 0.58, 0.05), "LAST NUMBERS", Color(1, 0.85, 0.4), 40, 0.0022)
	head.outline_size = 0
	for i in 10:
		var l := HubFX.text(board, Vector3(0, 0.44 - i * 0.11, 0.05), "", Color.WHITE, 60, 0.0022)
		l.outline_size = 0
		_history_labels.append(l)
	_refresh_history()


func _build_people() -> void:
	croupier = Node3D.new()
	croupier.position = Vector3(-0.95, 0, -1.55)
	croupier.rotation.y = PI
	add_child(croupier)
	_croupier_parts = PilotModel.build(croupier, {"body": 1, "skin": Color(0.62, 0.45, 0.32), "jacket": Color(0.08, 0.08, 0.1), "pants": Color(0.06, 0.06, 0.08), "headset": 0, "visor": GOLD, "accent": Color(0.6, 0.06, 0.1)})
	# Bow tie and rake.
	RobotBuilder.add_box(croupier, Vector3(0.12, 0.05, 0.03), Vector3(0, 1.45, -0.16), Color(0.8, 0.1, 0.15))
	var rake := Node3D.new()
	rake.name = "Rake"
	rake.position = Vector3(0, -PilotModel.HAND_REACH, -0.02)
	rake.rotation.x = -0.86   # level while the arm rests on the rail
	(_croupier_parts["elbow_r"] as Node3D).add_child(rake)
	RobotBuilder.add_box(rake, Vector3(0.015, 0.015, 0.75), Vector3(0, 0, -0.3), Color(0.35, 0.2, 0.08))
	RobotBuilder.add_box(rake, Vector3(0.16, 0.03, 0.015), Vector3(0, 0, -0.68), Color(0.35, 0.2, 0.08))
	for i in NPC_SEATS.size():
		var root := Node3D.new()
		root.position = NPC_SEATS[i]
		root.rotation.y = NPC_ROTS[i]
		add_child(root)
		var look := PilotModel.random_look(7310 + i * 13)
		var parts := PilotModel.build(root, look)
		if i < 2:   # the third stands at the end of the table
			PilotModel.sit(parts, 0.72)
		for side in ["elbow_l", "elbow_r"]:
			(parts[side] as Node3D).rotation.x = 0.8
		npcs.append(root)
		_npc_parts.append(parts)
		# Chip colours stay far apart: work jackets are too alike to tell bets by.
		_npc_colors.append(Color.from_hsv(fposmod(0.08 + i * 0.29, 1.0), 0.75, 1.0))


# ================================================================== logic
static func bet_key(type: String, arg: int) -> String:
	return "%s:%d" % [type, arg]


static func bet_name(type: String, arg: int) -> String:
	match type:
		"straight": return "Straight %d" % arg
		"red": return "Red"
		"black": return "Black"
		"odd": return "Odd"
		"even": return "Even"
		"low": return "Low 1-18"
		"high": return "High 19-36"
		"dozen": return ["1st dozen (1-12)", "2nd dozen (13-24)", "3rd dozen (25-36)"][clampi(arg, 0, 2)]
		"column": return "Column %d" % (arg + 1)
	return type


func force_result(n: int) -> void:
	forced_result = clampi(n, 0, 36)


func player_bet_amount(key: String) -> int:
	var t := 0
	for d in player_chips.get(key, []):
		t += int(d)
	return t


func player_total() -> int:
	var t := 0
	for k in player_chips:
		t += player_bet_amount(k)
	return t


## Player bets as CasinoRoulette bet dictionaries.
func player_bet_list() -> Array:
	var out: Array = []
	for k in player_chips:
		var amt := player_bet_amount(k)
		if amt > 0:
			out.append({"type": String(cell_info[k]["type"]), "arg": int(cell_info[k]["arg"]), "amount": amt})
	return out


func can_bet() -> bool:
	return phase == Phase.BETTING


func select_chip(denom: int) -> void:
	if DENOMS.has(denom):
		_select(denom)


func _select(denom: int) -> void:
	selected_denom = denom
	for d in rack:
		var r: Dictionary = rack[d]
		var sel: bool = int(d) == denom
		(r["node"] as Node3D).position.y = FELT_Y + (0.045 if sel else 0.025)
		(r["ring"] as Node3D).visible = sel
		(r["click"] as HubClickable).tooltip = "%d-Chip%s" % [d, "  (selected)" if sel else "  - click to select"]
	_update_info()


## Places one chip of the selected denomination (or `denom`) on a bet.
func place_bet(type: String, arg: int, denom: int = -1) -> bool:
	var key := bet_key(type, arg)
	if not cell_info.has(key):
		return false
	var d := selected_denom if denom <= 0 else denom
	if not can_bet():
		_say_player("No more bets - wait for the next round.")
		return false
	if not HubState.change("chips", -d, "roulette_bet"):
		_say_player("Not enough Chips for a %d-Chip. Visit the cashier." % d)
		return false
	if not player_chips.has(key):
		player_chips[key] = []
	(player_chips[key] as Array).append(d)
	_rebuild_player_stack(key, true)
	_refresh_tooltip(key)
	_update_info()
	return true


## Removes the last chip placed on a bet (refunded) during betting.
func remove_bet(type: String, arg: int) -> bool:
	var key := bet_key(type, arg)
	if not can_bet() or not player_chips.has(key):
		return false
	var arr: Array = player_chips[key]
	if arr.is_empty():
		return false
	var d := int(arr.pop_back())
	HubState.change("chips", d, "roulette_refund")
	if arr.is_empty():
		player_chips.erase(key)
	_rebuild_player_stack(key, false)
	_refresh_tooltip(key)
	_update_info()
	return true


## Hub freed mid-round (scene change, quit): settle the player's chips so
## nothing on the felt is lost. Before the ball is rolled they are refunded;
## once it is spinning the known result is paid out.
func _exit_tree() -> void:
	var total := player_total()
	if total <= 0:
		return
	if phase == Phase.SPINNING and result >= 0:
		var bets := player_bet_list()
		var ret := CasinoRoulette.total_return(bets, result)
		if ret > 0:
			HubState.change("chips", ret, "roulette_win")
		if casino and is_instance_valid(casino) and casino.has_method("record_play"):
			casino.record_play("roulette", total, ret)
	else:
		HubState.change("chips", total, "roulette_refund")
	player_chips.clear()


func clear_bets() -> void:
	if not can_bet():
		_say_player("Bets are locked until the ball lands.")
		return
	var total := player_total()
	if total > 0:
		HubState.change("chips", total, "roulette_refund")
	for k in player_chips.keys():
		player_chips.erase(k)
		_rebuild_player_stack(k, false)
		_refresh_tooltip(k)
	_update_info()


func rebet() -> bool:
	if not can_bet() or last_round_chips.is_empty():
		if last_round_chips.is_empty():
			_say_player("No previous bets to repeat.")
		return false
	var need := 0
	for k in last_round_chips:
		for d in last_round_chips[k]:
			need += int(d)
	if need > HubState.chips:
		_say_player("Rebet needs %d Chips - you have %d." % [need, HubState.chips])
		return false
	for k in last_round_chips:
		var info: Dictionary = cell_info[k]
		for d in last_round_chips[k]:
			place_bet(String(info["type"]), int(info["arg"]), int(d))
	return true


func _say_player(text: String) -> void:
	if hub and (_player_here() or seated):
		hub.toast(text, 2.5)


func _rebuild_player_stack(key: String, drop_top: bool) -> void:
	var old: Node3D = _pstacks.get(key)
	if old and is_instance_valid(old):
		old.queue_free()
	_pstacks.erase(key)
	var arr: Array = player_chips.get(key, [])
	if arr.is_empty():
		return
	var st := _make_stack(arr, Vector3(cell_info[key]["pos"]), PLAYER_RING, drop_top)
	_pstacks[key] = st


## A stack of specific chips (in placing order) with an owner ring under it.
func _make_stack(denoms: Array, pos: Vector3, ring_color: Color, drop_top: bool) -> Node3D:
	var st := Node3D.new()
	st.position = pos
	st.scale = Vector3.ONE * CHIP_SCALE
	add_child(st)
	var ring := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = HubChips.RADIUS * 1.18
	cm.bottom_radius = HubChips.RADIUS * 1.18
	cm.height = 0.0015
	cm.radial_segments = 16
	ring.mesh = cm
	ring.material_override = RobotBuilder.make_mat(ring_color, true, 1.2)
	ring.position.y = 0.00075
	st.add_child(ring)
	for i in denoms.size():
		var c := HubChips.make_chip(int(denoms[i]))
		var target := Vector3(randf_range(-0.0012, 0.0012), 0.0015 + i * HubChips.THICK, randf_range(-0.0012, 0.0012))
		c.position = target
		c.rotation.y = randf() * TAU
		st.add_child(c)
		if drop_top and i == denoms.size() - 1:
			c.position = target + Vector3(0, 0.06, 0)
			var tw := c.create_tween()
			tw.tween_property(c, "position", target, 0.22).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	st.set_meta("amount", _sum(denoms))
	return st


static func _sum(arr: Array) -> int:
	var t := 0
	for d in arr:
		t += int(d)
	return t


func _refresh_tooltip(key: String) -> void:
	var c: HubClickable = cells.get(key)
	if c == null:
		return
	var info: Dictionary = cell_info[key]
	var typ := String(info["type"])
	var tip := "%s pays %d:1" % [bet_name(typ, int(info["arg"])), CasinoRoulette.ratio(typ)]
	var mine := player_bet_amount(key)
	if mine > 0:
		tip += "\nYour bet: %d  (wins %d)" % [mine, mine * CasinoRoulette.ratio(typ)]
	c.tooltip = tip


func _update_info() -> void:
	if _info_label == null:
		return
	var s := "BET %d    CHIPS %d" % [player_total(), HubState.chips]
	if s != _info_text:
		_info_text = s
		_info_label.text = s


# ================================================================ rounds
func _process(delta: float) -> void:
	step(delta * time_scale)


## Advances the table by dt seconds (rounds, wheel, ball, NPCs).
func step(dt: float) -> void:
	if dt <= 0.0:
		return
	_t += dt
	phase_time += dt
	match phase:
		Phase.BETTING:
			_step_betting(dt)
		Phase.SPINNING:
			_step_spin(dt)
		Phase.PAYOUT:
			_step_payout(dt)
	_animate_wheel(dt)
	_animate_people(dt)
	_update_display()
	if Engine.get_process_frames() % 6 == 0:
		_update_info()


## Steps in small increments for `seconds` (tests).
func advance(seconds: float, dt: float = 0.05) -> void:
	var left := seconds
	while left > 0.0:
		var s := minf(dt, left)
		step(s)
		left -= s


func time_left() -> float:
	match phase:
		Phase.BETTING: return maxf(0.0, BET_TIME - phase_time)
		Phase.SPINNING: return maxf(0.0, SPIN_TIME - phase_time)
	return maxf(0.0, PAYOUT_TIME - phase_time)


func _start_betting() -> void:
	phase = Phase.BETTING
	phase_time = 0.0
	round_no += 1
	_last_call_done = false
	if _marker and is_instance_valid(_marker):
		_marker.queue_free()
	_marker = null
	for g in _win_glows:
		if is_instance_valid(g):
			g.queue_free()
	_win_glows.clear()
	for c in cells.values():
		(c as HubClickable).enabled = true
	HubFX.say(croupier, "Place your bets!", 2.5, SAY_H)
	if _player_here():
		hub.announce("Place your bets", 2.0, HubUI.GOOD)
	# Plan NPC bets for this round.
	_npc_plan.clear()
	var keys := cell_info.keys()
	for i in npcs.size():
		var n := _npc_rng.randi_range(1, 3)
		for j in n:
			var key: String = keys[_npc_rng.randi_range(0, keys.size() - 1)]
			if _npc_rng.randf() < 0.45:
				key = ["red:0", "black:0", "odd:0", "even:0", "low:0", "high:0", "dozen:1", "column:0"][_npc_rng.randi_range(0, 7)]
			var amt: int = [5, 5, 10, 25, 25, 50, 100][_npc_rng.randi_range(0, 6)]
			_npc_plan.append({"npc": i, "at": _npc_rng.randf_range(1.5, BET_TIME - 2.5), "key": key, "amount": amt})


var _last_call_done: bool = false


func _step_betting(_dt: float) -> void:
	# NPCs reach over and place their chips.
	for p in _npc_plan.duplicate():
		if phase_time >= float(p["at"]):
			_npc_plan.erase(p)
			_npc_place(int(p["npc"]), String(p["key"]), int(p["amount"]))
	if not _last_call_done and phase_time >= BET_TIME - LAST_CALL:
		_last_call_done = true
		HubFX.say(croupier, "Last bets!", 1.8, SAY_H)
		if _player_here():
			hub.announce("Last bets...", 1.5, HubUI.ACCENT)
	if phase_time >= BET_TIME:
		_start_spin()


func _npc_place(i: int, key: String, amount: int) -> void:
	if not cell_info.has(key):
		return
	var info: Dictionary = cell_info[key]
	# Merge with that NPC's existing bet on the same spot.
	for b in npc_bets:
		if int(b["npc"]) == i and bet_key(String(b["type"]), int(b["arg"])) == key:
			b["amount"] = int(b["amount"]) + amount
			var old: Node3D = b["node"]
			if is_instance_valid(old):
				old.queue_free()
			b["node"] = _make_stack(HubChips.breakdown(int(b["amount"])), Vector3(info["pos"]) + NPC_OFFSETS[i], _npc_colors[i], true)
			_npc_reach[i] = 0.7
			return
	var node := _make_stack(HubChips.breakdown(amount), Vector3(info["pos"]) + NPC_OFFSETS[i], _npc_colors[i], true)
	npc_bets.append({"npc": i, "type": String(info["type"]), "arg": int(info["arg"]), "amount": amount, "node": node})
	_npc_reach[i] = 0.7


func _start_spin() -> void:
	phase = Phase.SPINNING
	phase_time = 0.0
	for c in cells.values():
		(c as HubClickable).enabled = false
	result = forced_result if forced_result >= 0 else logic.spin()
	forced_result = -1
	_landed = false
	HubFX.say(croupier, "No more bets.", 2.0, SAY_H)
	if _player_here():
		hub.announce("No more bets", 1.8, HubUI.BAD)
	if _is_seated_now():
		hub.move_focus(wheel_view(), 0.0 if debug_fast else 1.1, 52.0)
	_rotor_speed = 2.4
	_sweep_t = 0.0


func _step_spin(_dt: float) -> void:
	if phase_time >= LAUNCH_DELAY and _ball_w == 0.0 and not _landed:
		_launch_ball()
	if not _landed and _ball_w != 0.0 and phase_time >= LAUNCH_DELAY + BALL_TIME:
		_landed = true
		_ball_w = 0.0
		_ball_rest_index = CasinoRoulette.pocket_index(result)
		SoundKit.cue_at("roulette_drop", _ball, -4.0, 16.0)
		HubFX.say(croupier, "%d %s." % [result, CasinoRoulette.color_of(result)], 2.5, SAY_H)
	if phase_time >= SPIN_TIME:
		_start_payout()


func _launch_ball() -> void:
	var idx := CasinoRoulette.pocket_index(result)
	_ball_phi0 = idx * TAU / 37.0
	# Relative turns the ball travels against the rotor before it rests.
	_ball_w = TAU * 7.0 + randf_range(0.0, TAU)
	_croupier_flick = 0.6
	if not debug_fast:
		SoundKit.cue_at("roulette_ball", _ball, -4.0, 16.0, 1.0)


var _croupier_flick: float = 0.0


func _start_payout() -> void:
	phase = Phase.PAYOUT
	phase_time = 0.0
	_fx_step = 0
	_ball_rest_index = CasinoRoulette.pocket_index(result)
	history.push_front(result)
	if history.size() > 10:
		history.pop_back()
	if casino and "roulette_history" in casino:
		var h: Array = casino.roulette_history
		h.push_front(result)
		if h.size() > 12:
			h.pop_back()
	_refresh_history()
	if _is_seated_now():
		hub.move_focus(seat_view(), 0.0 if debug_fast else 1.0, 60.0)
	_settle()


## The player's half of the result line, always in NET Chips (like blackjack):
## a round that paid back less than was staked is a loss, not a win.
static func player_result_text(stake: int, payout: int) -> String:
	var net := payout - stake
	if net > 0:
		return "You won %d Chips!" % net
	if payout <= 0:
		return "You lost %d Chips" % stake
	if net == 0:
		return "Break even (%d back)" % payout
	return "You lost %d Chips (%d back)" % [-net, payout]


## Banner colour for the player's result: green only for a real (net) win.
static func player_result_color(stake: int, payout: int, neutral: Color) -> Color:
	var net := payout - stake
	if net > 0:
		return HubUI.GOOD
	if net < 0:
		return HubUI.BAD
	return neutral


## Settles every bet on the table against `result` and queues the visuals.
func _settle() -> void:
	var col := CasinoRoulette.color_of(result)
	var head := "%d %s" % [result, col.to_upper()]
	# Player
	var bets := player_bet_list()
	last_stake = CasinoRoulette.total_stake(bets)
	last_payout = CasinoRoulette.total_return(bets, result)
	if last_stake > 0:
		last_round_chips = player_chips.duplicate(true)
		if last_payout > 0:
			HubState.change("chips", last_payout, "roulette_win")
		if casino and casino.has_method("record_play"):
			casino.record_play("roulette", last_stake, last_payout)
		else:
			HubState.bump_stat("casino_hands")
	_settle_fx.clear()
	for k in _pstacks:
		var info: Dictionary = cell_info[k]
		var amt := player_bet_amount(k)
		var ret := CasinoRoulette.bet_return({"type": info["type"], "arg": info["arg"], "amount": amt}, result)
		_settle_fx.append({"node": _pstacks[k], "win": ret > 0, "owner": -1, "payout": ret - amt if ret > 0 else 0})
	player_chips.clear()
	_pstacks.clear()
	for k in cells:
		_refresh_tooltip(k)
	# NPCs
	var npc_wins: Dictionary = {}
	for b in npc_bets:
		var ret := CasinoRoulette.bet_return(b, result)
		var i := int(b["npc"])
		if ret > 0:
			npc_wins[i] = int(npc_wins.get(i, 0)) + ret - int(b["amount"])
		_settle_fx.append({"node": b["node"], "win": ret > 0, "owner": i, "payout": ret - int(b["amount"]) if ret > 0 else 0})
	npc_bets.clear()
	for i in npcs.size():
		_npc_mood[i] = 1.0 if npc_wins.has(i) else (-1.0 if _npc_had_bet(i) else 0.0)
	# Message
	var msg := head
	if last_stake > 0:
		msg += " - " + player_result_text(last_stake, last_payout)
	var names: Array[String] = []
	for i in npc_wins:
		names.append("%s +%d" % [NPC_NAMES[int(i)], int(npc_wins[i])])
	if not names.is_empty():
		msg += "    " + ", ".join(names)
	last_message = msg
	var mcol := pocket_color(result).lightened(0.35)
	if last_stake > 0:
		mcol = player_result_color(last_stake, last_payout, mcol)
	if _player_here() or seated:
		hub.announce(msg, 4.5, mcol)
	elif last_stake > 0 and hub:
		if last_payout > 0:
			hub.toast("Roulette: %s - %s (paid to your Chips)." % [head, player_result_text(last_stake, last_payout)], 5.0)
		else:
			hub.toast("Roulette: %s - your bets lost." % head, 4.0)
	# Marker + glow on the winning number and the winning outside cells.
	var wkey := bet_key("straight", result)
	var top := 0.002
	for f in _settle_fx:
		var fn: Node3D = f["node"]
		if bool(f["win"]) and is_instance_valid(fn) and fn.position.distance_to(Vector3(cell_info[wkey]["pos"])) < 0.12:
			top = maxf(top, (fn.get_child_count() - 1) * HubChips.THICK * CHIP_SCALE + 0.004)
	_marker = _make_dolly(Vector3(cell_info[wkey]["pos"]) + Vector3(0, top, 0))
	var tag := HubFX.text(_marker, Vector3(0, 0.2, 0), str(result), pocket_color(result).lightened(0.5), 96, 0.002)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.outline_size = 10
	for k in cell_info:
		var info: Dictionary = cell_info[k]
		if CasinoRoulette.wins(String(info["type"]), int(info["arg"]), result):
			var sz: Vector2 = info["size"]
			var g := HubFX.box(self, Vector3(sz.x - 0.01, 0.002, sz.y - 0.01), Vector3(info["pos"]) + Vector3(0, 0.0005, 0), Color(1, 0.9, 0.4), 1.5)
			(g.material_override as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			(g.material_override as StandardMaterial3D).albedo_color.a = 0.45
			_win_glows.append(g)


## The win marker ("dolly"): a faceted crystal on a polished brass base,
## bobbing gently over the winning number.
func _make_dolly(pos: Vector3) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	add_child(root)
	var piece := Node3D.new()
	root.add_child(piece)
	var base := CasinoArt.lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.034, 0), Vector2(0.036, 0.006), Vector2(0.03, 0.012), Vector2(0.018, 0.016), Vector2(0.016, 0.022), Vector2(0, 0.022)]), 24, "dolly_base")
	CasinoArt.add(piece, base, CasinoArt.brass())
	var crystal := CasinoArt.lathe(PackedVector2Array([Vector2(0, 0.02), Vector2(0.022, 0.03), Vector2(0.026, 0.05), Vector2(0.018, 0.075), Vector2(0, 0.088)]), 8, "dolly_crystal")
	var cm := StandardMaterial3D.new()
	cm.albedo_color = Color(0.85, 0.95, 1.0, 0.55)
	cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cm.roughness = 0.02
	cm.metallic_specular = 1.0
	cm.rim_enabled = true
	cm.rim = 1.0
	cm.rim_tint = 0.2
	cm.emission_enabled = true
	cm.emission = Color(1.0, 0.92, 0.6)
	cm.emission_energy_multiplier = 0.6
	CasinoArt.add(piece, crystal, cm)
	CasinoArt.add(piece, CasinoArt.sphere_mesh(0.008, 10), CasinoArt.glow(Color(1.0, 0.85, 0.4), 3.0), Vector3(0, 0.05, 0))
	var tw := root.create_tween().set_loops()
	tw.tween_property(piece, "position:y", 0.03, 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_property(piece, "position:y", 0.0, 0.6).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(piece, "rotation:y", TAU, 1.2).from(0.0)
	return root


func _npc_had_bet(i: int) -> bool:
	for f in _settle_fx:
		if int(f["owner"]) == i:
			return true
	return false


func _step_payout(_dt: float) -> void:
	# Blink the winning cells.
	for g in _win_glows:
		if is_instance_valid(g):
			g.visible = fmod(phase_time, 0.6) < 0.4
	if _fx_step == 0 and phase_time >= 0.9:
		_fx_step = 1
		_sweep_t = 0.9
		var pot := Vector3(-0.55, FELT_Y + 0.03, -0.98)
		for f in _settle_fx:
			if not bool(f["win"]) and is_instance_valid(f["node"]):
				HubChips.slide(f["node"], pot + Vector3(randf_range(-0.2, 0.2), 0, 0), 0.6, true)
	if _fx_step == 1 and phase_time >= 1.9:
		_fx_step = 2
		for f in _settle_fx:
			if bool(f["win"]) and is_instance_valid(f["node"]):
				var st: Node3D = f["node"]
				var pay := HubChips.build_stack(self, int(f["payout"]), Vector3(-0.55, FELT_Y + 0.03, -0.98), CHIP_SCALE)
				var dest := st.position + Vector3(0.0, 0, 0.0) + Vector3(HubChips.RADIUS * CHIP_SCALE * 2.2, 0, 0)
				HubChips.slide(pay, dest, 0.55)
				f["pay"] = pay
				var who := "+%d" % int(f["payout"])
				var col := PLAYER_RING if int(f["owner"]) < 0 else _npc_colors[int(f["owner"])]
				HubFX.float_text(self, dest + Vector3(0, 0.1, 0), who, col, 28 if int(f["owner"]) < 0 else 20, 0.22, 2.2)
	if _fx_step == 2 and phase_time >= 4.8:
		_fx_step = 3
		for f in _settle_fx:
			if not bool(f["win"]):
				continue
			var dest := Vector3(0.5, FELT_Y + 0.05, 1.12)
			if int(f["owner"]) >= 0:
				var seat: Vector3 = NPC_SEATS[int(f["owner"])]
				dest = Vector3(seat.x, FELT_Y + 0.05, clampf(seat.z, -1.1, 1.1))
				if int(f["owner"]) == 2:
					dest = Vector3(2.35, FELT_Y + 0.05, -0.1)
			for nk in ["node", "pay"]:
				if f.has(nk) and is_instance_valid(f[nk]):
					HubChips.slide(f[nk], dest, 0.6, true)
		_settle_fx.clear()
		if _marker and is_instance_valid(_marker):
			_marker.create_tween().tween_property(_marker, "position:y", FELT_Y + 0.01, 0.6).set_delay(0.4)
	if phase_time >= PAYOUT_TIME:
		_start_betting()


# ============================================================ animation
func _ball_local(phi: float, r: float, y: float) -> Vector3:
	return Vector3(sin(phi) * r, y, -cos(phi) * r)


func _place_ball_in_pocket(idx: int) -> void:
	_ball.position = _rotor.transform * _ball_local(idx * TAU / 37.0, R_POCKET, Y_POCKET)


## Index (into CasinoRoulette.WHEEL) of the pocket the ball is in now.
func ball_pocket_index() -> int:
	var lp := _rotor.transform.affine_inverse() * _ball.position
	var phi := fposmod(atan2(lp.x, -lp.z), TAU)
	return int(round(phi / (TAU / 37.0))) % 37


func ball_landed() -> bool:
	return _landed


func _animate_wheel(dt: float) -> void:
	_rotor_speed = lerpf(_rotor_speed, 0.35, clampf(dt * 0.16, 0.0, 1.0))
	_rotor.rotation.y = fposmod(_rotor.rotation.y + _rotor_speed * dt, TAU)
	if phase == Phase.SPINNING and _ball_w != 0.0 and not _landed:
		var s := clampf((phase_time - LAUNCH_DELAY) / BALL_TIME, 0.0, 1.0)
		var u := 1.0 - s
		var phi := _ball_phi0 - _ball_w * u * u * u
		var r := R_TRACK
		var y := Y_TRACK
		if s > 0.62:
			var k := smoothstep(0.62, 0.82, s)
			r = lerpf(R_TRACK, R_DEFLECT, k)
			y = lerpf(Y_TRACK, Y_TRACK - 0.008, k)
		if s > 0.82:
			var q := (s - 0.82) / 0.18
			r = lerpf(R_DEFLECT, R_POCKET, smoothstep(0.0, 1.0, q))
			y = lerpf(Y_TRACK - 0.008, Y_POCKET, q) + absf(sin(q * PI * 3.0)) * 0.035 * (1.0 - q)
			phi += 0.1 * sin(q * 22.0) * (1.0 - q)
		_ball.position = _rotor.transform * _ball_local(phi, r, y)
	else:
		_place_ball_in_pocket(_ball_rest_index)


func _animate_people(dt: float) -> void:
	# Croupier: launch flick, sweeping rake, otherwise idle.
	var arm_r := _croupier_parts["arm_r"] as Node3D
	var arm_l := _croupier_parts["arm_l"] as Node3D
	var head := _croupier_parts["head"] as Node3D
	_croupier_flick = maxf(0.0, _croupier_flick - dt)
	_sweep_t = maxf(0.0, _sweep_t - dt)
	if _croupier_flick > 0.0:
		arm_l.rotation.x = 1.2 * sin(_croupier_flick / 0.6 * PI)
		arm_l.rotation.z = -0.4
	else:
		arm_l.rotation.x = lerpf(arm_l.rotation.x, 0.15, clampf(dt * 4.0, 0.0, 1.0))
		arm_l.rotation.z = 0.0
	if _sweep_t > 0.0:
		arm_r.rotation.x = 0.9 + 0.25 * sin(_sweep_t * 9.0)
		arm_r.rotation.y = 0.5 * sin(_sweep_t * 5.0)
	else:
		arm_r.rotation.x = lerpf(arm_r.rotation.x, 0.55, clampf(dt * 3.0, 0.0, 1.0))
		arm_r.rotation.y = lerpf(arm_r.rotation.y, 0.0, clampf(dt * 3.0, 0.0, 1.0))
	if phase == Phase.SPINNING:
		head.rotation.y = lerpf(head.rotation.y, -0.6, clampf(dt * 3.0, 0.0, 1.0))
		head.rotation.x = -0.35
	else:
		head.rotation.y = 0.35 * sin(_t * 0.5)
		head.rotation.x = -0.15
	# Gamblers: reach to place chips, cheer on a win, slump on a loss.
	for i in npcs.size():
		var parts := _npc_parts[i]
		var ar := parts["arm_r"] as Node3D
		var al := parts["arm_l"] as Node3D
		var hd := parts["head"] as Node3D
		var ph := float(i) * 1.7
		_npc_reach[i] = maxf(0.0, _npc_reach[i] - dt)
		var mood := _npc_mood[i] if phase == Phase.PAYOUT else 0.0
		if _npc_reach[i] > 0.0:
			ar.rotation.x = 1.25 * sin(_npc_reach[i] / 0.7 * PI)
			al.rotation.x = 0.2
		elif mood > 0.5:
			var w := 2.6 + 0.25 * sin(_t * 9.0 + ph)
			ar.rotation.x = w
			al.rotation.x = w
		else:
			ar.rotation.x = lerpf(ar.rotation.x, 0.35 + 0.05 * sin(_t + ph), clampf(dt * 4.0, 0.0, 1.0))
			al.rotation.x = lerpf(al.rotation.x, 0.3, clampf(dt * 4.0, 0.0, 1.0))
		if mood < -0.5:
			hd.rotation.x = -0.4
		elif phase == Phase.SPINNING:
			hd.rotation.x = -0.3
			hd.rotation.y = 0.5 if i != 2 else 0.0
		else:
			hd.rotation.x = -0.25 + 0.08 * sin(_t * 0.9 + ph)
			hd.rotation.y = 0.3 * sin(_t * 0.4 + ph)


func _update_display() -> void:
	match phase:
		Phase.BETTING:
			var left := int(ceil(BET_TIME - phase_time))
			_display_title.text = "PLACE YOUR BETS"
			_display_title.modulate = HubUI.GOOD
			_display_count.text = str(maxi(0, left))
			_display_count.modulate = Color(1, 0.4, 0.3) if left <= int(LAST_CALL) else Color(1, 0.9, 0.4)
		Phase.SPINNING:
			_display_title.text = "NO MORE BETS"
			_display_title.modulate = HubUI.BAD
			_display_count.text = "%d %s" % [result, CasinoRoulette.color_of(result).to_upper()] if _landed else "- - -"
			_display_count.modulate = pocket_color(result).lightened(0.4) if _landed else Color(0.8, 0.8, 0.8)
		Phase.PAYOUT:
			_display_title.text = "WINNING NUMBER"
			_display_title.modulate = Color(1, 0.85, 0.4)
			_display_count.text = "%d %s" % [result, CasinoRoulette.color_of(result).to_upper()]
			_display_count.modulate = pocket_color(result).lightened(0.4)


func _refresh_history() -> void:
	for i in _history_labels.size():
		var l := _history_labels[i]
		if i < history.size():
			var n := history[i]
			l.text = str(n)
			var c := CasinoRoulette.color_of(n)
			l.modulate = Color(1, 0.3, 0.3) if c == "red" else (Color(0.3, 1, 0.5) if c == "green" else Color(0.92, 0.92, 0.95))
			l.position.x = 0.16 if c == "red" else (0.0 if c == "green" else -0.16)
			l.font_size = 72 if i == 0 else 56
		else:
			l.text = ""


# ================================================================ seating
func seat_view() -> Transform3D:
	return Hub.view(to_global(Vector3(0.6, 1.95, 1.9)), to_global(Vector3(0.6, FELT_Y, -0.42)))


func wheel_view() -> Transform3D:
	return Hub.view(to_global(WHEEL_POS + Vector3(0.3, 1.3, 0.95)), to_global(WHEEL_POS + Vector3(0, 0.05, 0.05)))


const HINT := "Click felt: place chip   Right-click: remove   Wheel / 1-5: chip size   C: clear   R: rebet   Esc: leave"


## Sit down at the table (the casino's "Play roulette" interactable).
func sit() -> void:
	if hub == null:
		return
	seated = true
	var view := wheel_view() if phase == Phase.SPINNING else seat_view()
	hub.focus_view(self, view, HINT, _on_leave, 0.0 if debug_fast else 0.9)
	if phase == Phase.BETTING:
		HubFX.say(croupier, "Welcome! %d seconds to bet." % int(time_left()), 2.5, SAY_H)
	_update_info()


func leave() -> void:
	if hub and hub.focus_owner == self:
		hub.end_focus(0.0 if debug_fast else 0.6)
	seated = false


func _on_leave() -> void:
	seated = false
	if player_total() > 0 and phase != Phase.PAYOUT:
		hub.toast("Your roulette bets (%d Chips) stay on the table. Winnings are paid automatically." % player_total(), 4.0)


func _is_seated_now() -> bool:
	return seated and hub != null and hub.focus_owner == self


func _player_here() -> bool:
	if hub == null or hub.pilot == null:
		return false
	if _is_seated_now():
		return true
	return hub.pilot.global_position.distance_to(global_position) < 8.0


func _on_cell_clicked(button: int, _pos: Vector3, key: String) -> void:
	var info: Dictionary = cell_info[key]
	if button == MOUSE_BUTTON_RIGHT:
		remove_bet(String(info["type"]), int(info["arg"]))
	elif button == MOUSE_BUTTON_LEFT:
		place_bet(String(info["type"]), int(info["arg"]))


func _on_rack_clicked(button: int, _pos: Vector3, denom: int) -> void:
	if button == MOUSE_BUTTON_LEFT:
		_select(denom)


func _on_focus_wheel(dir: int) -> void:
	if hub.focus_owner != self:
		return
	var i := DENOMS.find(selected_denom)
	_select(DENOMS[clampi(i + dir, 0, DENOMS.size() - 1)])


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		match k:
			KEY_C:
				clear_bets()
			KEY_R:
				rebet()
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
				_select(DENOMS[k - KEY_1])
			_:
				return
		get_viewport().set_input_as_handled()
