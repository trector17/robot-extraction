class_name CasinoBlackjackTable
extends Node3D
## In-world blackjack table. A half-moon table with felt, five seats with
## betting circles, a dealer, a card shoe, a discard tray and a chip float.
## Rounds play out with real 3D cards (CasinoCard3D) and physical chips
## (HubChips). The player walks up, sits (camera pans to a first-person seat
## view via Hub.focus_view) and bets by clicking their betting circle;
## actions are clickable felt plaques (plus H/S/D/P/Space). 1-3 NPC players
## sit at the other seats and play basic strategy, and rounds keep going
## whenever the pilot is nearby.
##
## Rules come from CasinoBlackjack (6-deck shoe, S17, 3:2, double, split
## once): the player's hands are the CasinoBlackjack's hands; NPC hands draw
## from the same shoe and settle with CasinoBlackjack.settle_hand against the
## same dealer.
##
## Local frame: the dealer stands on -Z behind the straight edge, players sit
## around the +Z arc. The circle centre O sits on the straight edge.

enum St { IDLE, BETTING, DEALING, PLAYER, NPC, DEALER, PAYOUT, CLEANUP }

const SEATS := 5
const PLAYER_SEAT := 2
const O := Vector3(0, 0, -0.6)
const R := 1.6
const FELT_Y := 0.925
const CIRCLE_R := 1.12
const SPOT_R := 0.86
const BANK_R := 1.44
const CHIP_SCALE := 2.0
const BET_WINDOW := 15.0
const AMBIENT_WINDOW := 2.5
const MAX_BET := 500
const RACK: Array[int] = [10, 25, 50, 100]
const NEAR_DIST := 15.0
const NPC_ARM := 0.5
const NPC_ELBOW := 1.1    # with NPC_ARM: hands resting on the padded rail
const GOLD := Color(0.95, 0.75, 0.3)
const FELT := Color(0.04, 0.34, 0.2)
const WOOD := Color(0.3, 0.15, 0.06)
const LEATHER := Color(0.16, 0.05, 0.06)
const GOOD := Color(0.4, 1.0, 0.5)
const BAD := Color(1.0, 0.4, 0.35)
const NPC_NAMES: Array[String] = ["Rivet", "Mags", "Dutch", "Sprocket", "Lark", "Nix", "Bram", "Juno", "Coil", "Tess"]
const NPC_WIN_LINES: Array[String] = ["Ha! Pay me.", "Nice.", "That's how it's done.", "Lucky bolt!", "Keep 'em coming."]
const NPC_LOSE_LINES: Array[String] = ["Ugh.", "Next one.", "Rigged, I tell you.", "Of course.", "Hm."]

var hub: Hub
var casino: Node
var bj: CasinoBlackjack
var table_no: int = 1
var rng := RandomNumberGenerator.new()
var time_scale: float = 1.0          # tests: debug_fast() -> instant
var hold_bets: bool = false          # tests: the betting window never runs out while seated
var st: St = St.IDLE
var seated: bool = false
var selected: int = 25

# round state
var _bet_timer: float = 0.0
var _player_bet_chips: Array[int] = []
var _player_in: bool = false         # the player has hands this round
var _player_settled: bool = false    # record_play done for this round
var _player_paid: bool = false       # payout credited (or nothing owed)
var _dealer: Array[int] = []         # dealer hand when the player sits out
var _turn: int = -1
var _round_no: int = 0
var _discards: int = 0

# seats: {npc: bool, name, root, parts, bankroll, bet, bet_at, hands: Array, stacks: Array, results: Array}
var seats: Array[Dictionary] = []
var seat_cards: Array = []           # [seat] -> Array (per hand) of Array[CasinoCard3D]
var dealer_cards_3d: Array[CasinoCard3D] = []

# scene parts
var dealer_root: Node3D
var dealer_parts: Dictionary = {}
var dealer_voice: Node3D              # where the dealer's speech bubble floats (in front of the chest)
var circle_clicks: Array[HubClickable] = []
var plaques: Dictionary = {}         # name -> {root, click}
var rack_clicks: Array[HubClickable] = []
var rack_stacks: Array[Node3D] = []
var collect_click: HubClickable
var status_label: Label3D
var bank_label: Label3D
var _bank_stack: Node3D
var _discard_pile: MeshInstance3D
var _totals: Array[Label3D] = []
var _q: Array = []
var _wait: float = 0.0
var _t: float = 0.0
var _faces_ready: bool = false   # card face textures pre-drawn a few per frame


# ================================================================ setup
func setup(p_hub: Hub, p_casino: Node, p_bj: CasinoBlackjack, p_table_no: int, npc_count: int = -1) -> void:
	hub = p_hub
	casino = p_casino
	bj = p_bj
	table_no = p_table_no
	rng.seed = 7700 + p_table_no * 131
	_build_table()
	_build_dealer()
	_build_player_spot()
	for s in SEATS:
		seats.append({"npc": false, "hands": [], "stacks": [], "results": [], "bet": 0, "bankroll": 0})
		seat_cards.append([])
	var n := npc_count if npc_count >= 0 else rng.randi_range(1, 3)
	set_npcs(n)
	if hub:
		hub.focus_wheel.connect(_on_wheel)


static func seat_dir(s: int) -> Vector3:
	var a := PI / 2 + (s - 2) * 0.5
	return Vector3(cos(a), 0, sin(a))


## Seat occupant's right-hand direction (along the arc).
static func seat_side(s: int) -> Vector3:
	var d := seat_dir(s)
	return Vector3(d.z, 0, -d.x)


static func seat_yaw(s: int) -> float:
	var d := seat_dir(s)
	return atan2(d.x, d.z)


func circle_pos(s: int) -> Vector3:
	return O + seat_dir(s) * CIRCLE_R + Vector3(0, FELT_Y, 0)


func _float_pos() -> Vector3:
	return O + Vector3(0, FELT_Y + 0.02, 0.12)


func _tray_pos() -> Vector3:
	return O + Vector3(-0.66, FELT_Y + 0.03, 0.16)


func _shoe_mouth() -> Vector3:
	return O + Vector3(0.6, FELT_Y + 0.06, 0.26)


## Replaces the NPC players: n of the four non-player seats get someone.
func set_npcs(n: int) -> void:
	for s in SEATS:
		var seat: Dictionary = seats[s]
		if seat.get("root") != null and is_instance_valid(seat["root"]):
			(seat["root"] as Node3D).queue_free()
		if seat.get("bank_node") != null and is_instance_valid(seat["bank_node"]):
			(seat["bank_node"] as Node3D).queue_free()
		seat["npc"] = false
		seat["root"] = null
		seat["parts"] = null
		if s != PLAYER_SEAT:
			for sd in seat.get("stacks", []):
				if sd["node"] != null and is_instance_valid(sd["node"]):
					(sd["node"] as Node3D).queue_free()
			seat["stacks"] = []
			seat["bet"] = 0
	var free_seats: Array[int] = [0, 1, 3, 4]
	for k in range(free_seats.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var tmp := free_seats[k]
		free_seats[k] = free_seats[j]
		free_seats[j] = tmp
	for k in mini(n, 4):
		_spawn_npc(free_seats[k])


func _spawn_npc(s: int) -> void:
	var seat: Dictionary = seats[s]
	var d := seat_dir(s)
	var root := Node3D.new()
	root.name = "Player%d" % s
	root.position = O + d * 2.0
	root.rotation.y = seat_yaw(s)
	add_child(root)
	var parts := PilotModel.build(root, PilotModel.random_look(4400 + table_no * 17 + s * 5 + _round_no))
	PilotModel.sit(parts, 0.66)
	(parts["elbow_l"] as Node3D).rotation.x = NPC_ELBOW
	(parts["elbow_r"] as Node3D).rotation.x = NPC_ELBOW
	(parts["arm_l"] as Node3D).rotation.x = NPC_ARM
	(parts["arm_r"] as Node3D).rotation.x = NPC_ARM
	seat["npc"] = true
	seat["root"] = root
	seat["parts"] = parts
	seat["name"] = NPC_NAMES[rng.randi_range(0, NPC_NAMES.size() - 1)]
	seat["bankroll"] = rng.randi_range(4, 30) * 25
	seat["style"] = rng.randi_range(0, 2)   # 0 cautious, 1 steady, 2 high roller
	seat["phase"] = rng.randf() * TAU
	_refresh_npc_bank(s)


# ============================================================== building
func _build_table() -> void:
	# Pedestal and apron in lacquered wood with brass bands and an under-glow.
	var wood := CasinoArt.wood(WOOD)
	var wood_dark := CasinoArt.wood(WOOD.darkened(0.35))
	_mesh_m(_arc_prism(0.0, 0.8, 0.0, 0.05, 0.0, PI, 24), wood)
	_mesh_m(CasinoArt.sweep(CasinoArt.arc_path(O + Vector3(0, 0.05, 0), 0.8, 0.0, PI, 24), 0.02, 0.016), CasinoArt.brass())
	_mesh_m(_arc_prism(0.0, 0.42, 0.05, 0.74, 0.0, PI, 16), wood)
	for yy in [0.07, 0.72]:
		_mesh_m(CasinoArt.sweep(CasinoArt.arc_path(O + Vector3(0, yy, 0), 0.425, 0.0, PI, 16), 0.022, 0.03), CasinoArt.brass())
	_mesh_m(_arc_prism(0.0, R - 0.05, 0.74, 0.78, 0.0, PI, 32), wood_dark)
	_mesh_m(_arc_prism(0.0, R + 0.02, 0.78, FELT_Y - 0.005, 0.0, PI, 48), wood)
	_mesh_m(CasinoArt.sweep(CasinoArt.arc_path(O + Vector3(0, 0.79, 0), R + 0.025, 0.0, PI, 48), 0.014, 0.02), CasinoArt.brass())
	_mesh_m(CasinoArt.sweep(CasinoArt.arc_path(O + Vector3(0, 0.765, 0), R - 0.07, 0.04, PI - 0.04, 48), 0.012, 0.012), CasinoArt.glow(Color(1.0, 0.55, 0.2), 2.5))
	var felt := _mesh_m(_arc_prism(0.0, R - 0.04, FELT_Y - 0.01, FELT_Y, 0.0, PI, 48), CasinoArt.felt(FELT))
	felt.name = "Felt"
	# Padded leather armrest with stitching, sitting on a lacquered rail.
	_mesh_m(_arc_prism(R - 0.05, R + 0.16, FELT_Y - 0.03, FELT_Y + 0.01, 0.0, PI, 48), wood)
	_mesh_m(CasinoArt.sweep(CasinoArt.arc_path(O + Vector3(0, FELT_Y + 0.035, 0), R + 0.055, 0.0, PI, 64), 0.2, 0.075, false, 14, 8.0, 0.25), CasinoArt.leather_stitched(LEATHER))
	_mesh_m(CasinoArt.sweep(CasinoArt.arc_path(O + Vector3(0, FELT_Y - 0.035, 0), R + 0.165, 0.0, PI, 64), 0.014, 0.03), CasinoArt.brass())
	# Dealer's straight edge: lacquered wood with a brass strip and end caps.
	CasinoArt.bbox(self, Vector3(2 * R + 0.34, 0.07, 0.16), O + Vector3(0, FELT_Y + 0.02, -0.06), wood_dark, 0.012)
	CasinoArt.bbox(self, Vector3(2 * R + 0.3, 0.012, 0.02), O + Vector3(0, FELT_Y + 0.05, 0.015), CasinoArt.brass(), 0.004)
	for sx in [-1.0, 1.0]:
		CasinoArt.add(self, CasinoArt.cyl_mesh(0.045, 0.045, 0.08, 20), CasinoArt.brass(), O + Vector3(sx * (R + 0.17), FELT_Y + 0.02, -0.06))
	# Printed felt: gold arc lines and the rule text. (No insurance band: the
	# table does not offer insurance, so the felt must not promise it.)
	var ink := StandardMaterial3D.new()
	ink.albedo_color = GOLD.darkened(0.1)
	ink.metallic = 0.5
	ink.roughness = 0.45
	_mesh_m(_arc_prism(0.62, 0.635, FELT_Y, FELT_Y + 0.001, 0.25, PI - 0.25, 36), ink)
	_mesh_m(_arc_prism(0.6, 0.605, FELT_Y, FELT_Y + 0.001, 0.27, PI - 0.27, 36), ink)
	_mesh_m(_arc_prism(1.3, 1.31, FELT_Y, FELT_Y + 0.001, 0.32, PI - 0.32, 40), ink)
	_felt_text("BLACKJACK PAYS 3 TO 2", O + Vector3(0, FELT_Y + 0.002, 0.45), 54, GOLD)
	_felt_text("DEALER STANDS ON SOFT 17", O + Vector3(0, FELT_Y + 0.002, 0.52), 34, Color(0.95, 0.9, 0.7, 0.85))
	_felt_text("LUCKY BOLT", O + Vector3(0, FELT_Y + 0.002, 0.585), 26, Color(0.8, 0.95, 0.85, 0.5))
	# Betting circles, card spot outlines, cup holders and stools.
	var ring_mat := RobotBuilder.make_mat(Color(0.95, 0.88, 0.6), true, 0.4)
	for s in SEATS:
		var d := seat_dir(s)
		var ring := MeshInstance3D.new()
		ring.mesh = CasinoArt.torus_mesh(0.072, 0.086, 32, 6)
		ring.scale = Vector3(1, 0.08, 1)
		ring.position = circle_pos(s) + Vector3(0, 0.001, 0)
		ring.material_override = ring_mat
		add_child(ring)
		CasinoArt.add(self, CasinoArt.torus_mesh(0.058, 0.061, 32, 4), ink, circle_pos(s) + Vector3(0, 0.001, 0), Vector3.ZERO, Vector3(1, 0.05, 1))
		var click := HubClickable.make(self, Vector3(0.2, 0.06, 0.2), circle_pos(s) + Vector3(0, 0.03, 0), "", _on_circle_click.bind(s))
		click.highlight = ring
		click.enabled = s == PLAYER_SEAT
		circle_clicks.append(click)
		# Card spot: a thin printed rounded rectangle.
		var spot := O + d * SPOT_R + Vector3(0, FELT_Y + 0.0012, 0)
		var sp := CasinoArt.add(self, CasinoArt.sweep(CasinoArt.rrect_path(Vector3.ZERO, Vector2(0.15, 0.2), 0.02, 3), 0.004, 0.001, true, 4), ink, spot)
		sp.rotation.y = seat_yaw(s)
		CasinoArt.stool(self, O + d * 2.02, 0.66, Color(0.5, 0.05, 0.09))
		# Cup holder set into the rail between seats.
		if s < SEATS - 1:
			var dm := (seat_dir(s) + seat_dir(s + 1)).normalized()
			var cp := O + dm * (R + 0.22) + Vector3(0, FELT_Y - 0.02, 0)
			CasinoArt.add(self, CasinoArt.torus_mesh(0.038, 0.048, 24, 8), CasinoArt.chrome(), cp, Vector3.ZERO, Vector3(1, 0.6, 1))
			CasinoArt.add(self, CasinoArt.cyl_mesh(0.04, 0.034, 0.07, 16), CasinoArt.plastic(Color(0.04, 0.04, 0.05), 0.6), cp + Vector3(0, -0.035, 0))
	# Shoe: smoked acrylic body on a black base, a chrome face plate and a
	# visible block of card backs inside.
	var shoe := Node3D.new()
	shoe.name = "Shoe"
	shoe.position = O + Vector3(0.66, FELT_Y, 0.14)
	shoe.rotation.y = -0.35
	add_child(shoe)
	CasinoArt.bbox(shoe, Vector3(0.17, 0.02, 0.28), Vector3(0, 0.01, 0), CasinoArt.plastic(Color(0.03, 0.03, 0.035), 0.25), 0.006)
	var deck := CasinoArt.add(shoe, BoxMesh.new(), CasinoCard3D.back_material(), Vector3(0, 0.055, -0.03), Vector3(-0.35, 0, 0))
	(deck.mesh as BoxMesh).size = Vector3(0.13, 0.07, 0.18)
	CasinoArt.bbox(shoe, Vector3(0.16, 0.1, 0.26), Vector3(0, 0.06, 0), CasinoArt.glass(Color(0.1, 0.08, 0.12, 0.45)), 0.01)
	CasinoArt.bbox(shoe, Vector3(0.172, 0.022, 0.03), Vector3(0, 0.03, 0.14), CasinoArt.brass(), 0.005)
	CasinoArt.bbox(shoe, Vector3(0.12, 0.05, 0.008), Vector3(0, 0.07, 0.135), CasinoArt.chrome(), 0.003, Vector3(-0.4, 0, 0))
	CasinoArt.add(shoe, CasinoArt.cyl_mesh(0.012, 0.012, 0.11, 12), CasinoArt.plastic(Color(0.08, 0.08, 0.09), 0.5), Vector3(0, 0.035, 0.12), Vector3(0, 0, PI / 2))
	# Discard holder: clear acrylic walls on a brass-trimmed black base.
	var tray := Node3D.new()
	tray.position = O + Vector3(-0.66, FELT_Y, 0.14)
	tray.rotation.y = 0.35
	add_child(tray)
	CasinoArt.bbox(tray, Vector3(0.19, 0.014, 0.23), Vector3(0, 0.007, 0), CasinoArt.plastic(Color(0.03, 0.03, 0.035), 0.25), 0.005)
	CasinoArt.bbox(tray, Vector3(0.195, 0.006, 0.235), Vector3(0, 0.012, 0), CasinoArt.brass(), 0.002)
	for sx in [-0.088, 0.088]:
		CasinoArt.bbox(tray, Vector3(0.008, 0.08, 0.22), Vector3(sx, 0.054, 0), CasinoArt.glass(), 0.002)
	CasinoArt.bbox(tray, Vector3(0.18, 0.08, 0.008), Vector3(0, 0.054, -0.11), CasinoArt.glass(), 0.002)
	_discard_pile = RobotBuilder.add_box(tray, Vector3(0.1, 0.01, 0.14), Vector3(0, 0.012, 0), Color(0.06, 0.25, 0.32))
	_discard_pile.material_override = CasinoCard3D.back_material()
	_discard_pile.visible = false
	# Chip float: a lacquered tray with brass dividers; colour-sorted columns
	# lie in its slots.
	var cols: Array[int] = [1000, 500, 100, 100, 25, 25, 5, 5, 1]
	CasinoArt.bbox(self, Vector3(0.66, 0.03, 0.14), O + Vector3(0, FELT_Y + 0.008, 0.1), wood_dark, 0.008)
	CasinoArt.bbox(self, Vector3(0.62, 0.008, 0.11), O + Vector3(0, FELT_Y + 0.02, 0.1), CasinoArt.felt(Color(0.08, 0.06, 0.05)), 0.002)
	for k in cols.size() + 1:
		CasinoArt.bbox(self, Vector3(0.004, 0.026, 0.12), O + Vector3(-0.3 + k * 0.067, FELT_Y + 0.03, 0.1), CasinoArt.brass(), 0.0015)
	for k in cols.size():
		var stack := Node3D.new()
		stack.position = O + Vector3(-0.27 + k * 0.067, FELT_Y + 0.015, 0.1)
		stack.rotation.x = PI / 2
		add_child(stack)
		for j in 7:
			var chip := HubChips.make_chip(cols[k], 1.4)
			chip.position = Vector3(0, j * HubChips.THICK * 1.4 - 0.025, 0)
			chip.rotation.y = randf() * TAU
			stack.add_child(chip)
	# Dealer pit details: a tip box and a brass chip paddle.
	CasinoArt.bbox(self, Vector3(0.09, 0.06, 0.06), O + Vector3(0.42, FELT_Y + 0.03, -0.03), CasinoArt.glass(Color(0.85, 0.9, 1.0, 0.25)), 0.004)
	CasinoArt.bbox(self, Vector3(0.05, 0.003, 0.012), O + Vector3(0.42, FELT_Y + 0.061, -0.03), CasinoArt.plastic(Color(0.02, 0.02, 0.02)), 0.001)
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.004, 0.004, 0.28, 8), CasinoArt.brass(), O + Vector3(-0.28, FELT_Y + 0.006, 0.0), Vector3(0, 0.2, PI / 2))
	CasinoArt.bbox(self, Vector3(0.012, 0.01, 0.06), O + Vector3(-0.14, FELT_Y + 0.006, 0.03), CasinoArt.brass(), 0.003, Vector3(0, 0.2, 0))
	# Placard and status sign on the dealer side.
	var plac := HubFX.text(self, O + Vector3(-0.42, FELT_Y + 0.13, -0.035), "MIN 10  -  MAX %d" % MAX_BET, Color(1, 0.95, 0.8), 32, 0.0012)
	plac.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	plac.outline_size = 0
	CasinoArt.bbox(self, Vector3(0.26, 0.07, 0.012), O + Vector3(-0.42, FELT_Y + 0.13, -0.045), CasinoArt.plastic(Color(0.05, 0.04, 0.04), 0.3), 0.003)
	CasinoArt.bbox(self, Vector3(0.275, 0.085, 0.008), O + Vector3(-0.42, FELT_Y + 0.13, -0.052), CasinoArt.brass(), 0.003)
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.006, 0.006, 0.09, 10), CasinoArt.brass(), O + Vector3(-0.42, FELT_Y + 0.045, -0.05))
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.025, 0.03, 0.01, 16), CasinoArt.brass(), O + Vector3(-0.42, FELT_Y + 0.005, -0.05))
	status_label = HubFX.text(self, O + Vector3(0, FELT_Y + 0.22, 0.02), "", GOLD, 44, 0.0016)
	status_label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	# Collision: the half disc (pilot can't walk through the table).
	var body := StaticBody3D.new()
	add_child(body)
	var cs := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	var pts := PackedVector3Array()
	for k in 13:
		var a := PI * k / 12.0
		for y in [0.0, 1.0]:
			pts.append(O + Vector3(cos(a) * (R + 0.15), y, sin(a) * (R + 0.15)))
	pts.append(O + Vector3(R + 0.15, 0, -0.15))
	pts.append(O + Vector3(-R - 0.15, 0, -0.15))
	pts.append(O + Vector3(R + 0.15, 1, -0.15))
	pts.append(O + Vector3(-R - 0.15, 1, -0.15))
	shape.points = pts
	cs.shape = shape
	body.add_child(cs)


## Dealer's speech bubble, low enough to read from the seat view.
func _say(text: String, seconds: float = 2.0, color: Color = Color.WHITE) -> void:
	HubFX.say(dealer_voice, text, seconds, 0.0, color)


func _felt_text(s: String, pos: Vector3, size: int, col: Color) -> Label3D:
	var l := HubFX.text(self, pos, s, col, size, 0.0016)
	l.rotation.x = -PI / 2
	l.outline_size = 0
	l.double_sided = false
	return l


func _mesh_m(m: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	add_child(mi)
	return mi


## Annulus sector (r_in = 0: a pie slice) around O from angle a0 to a1,
## extruded from y0 to y1. Includes the straight caps.
static func _arc_prism(r_in: float, r_out: float, y0: float, y1: float, a0: float, a1: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var p := func(r: float, a: float, y: float) -> Vector3:
		return O + Vector3(cos(a) * r, y, sin(a) * r)
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
		CasinoArt._tri_n(st, a, b, c, n, n, n, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
		CasinoArt._tri_n(st, a, c, d, n, n, n, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	for k in segs:
		var aa := lerpf(a0, a1, float(k) / segs)
		var ab := lerpf(a0, a1, float(k + 1) / segs)
		var mid := (aa + ab) / 2
		var out_n := Vector3(cos(mid), 0, sin(mid))
		quad.call(p.call(r_in, aa, y1), p.call(r_out, aa, y1), p.call(r_out, ab, y1), p.call(r_in, ab, y1), Vector3.UP)
		quad.call(p.call(r_in, aa, y0), p.call(r_in, ab, y0), p.call(r_out, ab, y0), p.call(r_out, aa, y0), Vector3.DOWN)
		quad.call(p.call(r_out, aa, y0), p.call(r_out, ab, y0), p.call(r_out, ab, y1), p.call(r_out, aa, y1), out_n)
		if r_in > 0.0:
			quad.call(p.call(r_in, aa, y0), p.call(r_in, aa, y1), p.call(r_in, ab, y1), p.call(r_in, ab, y0), -out_n)
	for a in [a0, a1]:
		var n := Vector3(sin(a), 0, -cos(a)) * (1.0 if a == a0 else -1.0)
		quad.call(p.call(r_in, a, y0), p.call(r_out, a, y0), p.call(r_out, a, y1), p.call(r_in, a, y1), n)
	return st.commit()


func _build_dealer() -> void:
	dealer_root = Node3D.new()
	dealer_root.name = "Dealer"
	dealer_root.position = O + Vector3(0, 0, -0.5)
	dealer_root.rotation.y = PI
	add_child(dealer_root)
	dealer_parts = PilotModel.build(dealer_root, {"body": 1, "jacket": Color(0.08, 0.08, 0.1), "pants": Color(0.06, 0.06, 0.08), "headset": 0, "visor": GOLD, "accent": Color(0.6, 0.06, 0.1), "skin": Color(0.72, 0.52, 0.4)})
	# House uniform: black with red trim (a waistcoat on the older figure)
	# and a gold bow tie.
	var torso := dealer_parts["torso"] as Node3D
	if NpcPilot.of(dealer_parts) == null:
		RobotBuilder.add_box(torso, Vector3(0.24, 0.4, 0.02), Vector3(0, 0.34, -0.135), Color(0.55, 0.05, 0.1))
	RobotBuilder.add_box(torso, Vector3(0.1, 0.04, 0.03), Vector3(0, 0.55, -0.15), GOLD)
	(dealer_parts["arm_l"] as Node3D).rotation.x = 0.7
	(dealer_parts["arm_r"] as Node3D).rotation.x = 0.7
	dealer_voice = Node3D.new()
	dealer_voice.name = "DealerVoice"
	dealer_voice.position = O + Vector3(0, 1.36, -0.12)
	dealer_voice.scale = Vector3.ONE * 0.5
	add_child(dealer_voice)
	var tag := HubFX.text(dealer_root, Vector3(0, 2.05, 0), "DEALER", GOLD, 28, 0.003)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.modulate.a = 0.75


func _build_player_spot() -> void:
	var s := PLAYER_SEAT
	var d := seat_dir(s)
	var side := seat_side(s)
	var yaw := seat_yaw(s)
	# Action plaques: flat felt tiles in front of your circle.
	var defs := [
		["deal", "DEAL", Color(0.85, 0.65, 0.2), "Deal (Space)"],
		["hit", "HIT", Color(0.15, 0.55, 0.25), "Hit (H)"],
		["stand", "STAND", Color(0.65, 0.15, 0.15), "Stand (S)"],
		["double", "DOUBLE", Color(0.15, 0.3, 0.7), "Double down (D)"],
		["split", "SPLIT", Color(0.5, 0.2, 0.65), "Split (P)"],
	]
	for def in defs:
		var root := Node3D.new()
		root.rotation.y = yaw
		add_child(root)
		var col: Color = def[2]
		var tile := CasinoArt.bbox(root, Vector3(0.15, 0.012, 0.062), Vector3(0, 0.007, 0), CasinoArt.plastic(col, 0.25), 0.004)
		CasinoArt.bbox(root, Vector3(0.162, 0.008, 0.074), Vector3(0, 0.004, 0), CasinoArt.brass(), 0.003)
		var l := HubFX.text(root, Vector3(0, 0.0135, 0), String(def[1]), Color(1, 0.97, 0.88), 34, 0.0011)
		l.rotation.x = -PI / 2
		l.outline_size = 4
		var click := HubClickable.make(root, Vector3(0.16, 0.04, 0.075), Vector3(0, 0.015, 0), String(def[3]), _on_plaque.bind(String(def[0])))
		click.highlight = tile
		root.visible = false
		plaques[String(def[0])] = {"root": root, "click": click}
	# Chip rack on the rail to your right: four clickable denominations.
	var rack_base := O + d * (BANK_R + 0.02) + side * 0.25 + Vector3(0, FELT_Y, 0)
	var rack := CasinoArt.bbox(self, Vector3(0.36, 0.018, 0.1), rack_base + Vector3(0, 0.009, 0), CasinoArt.wood(WOOD.darkened(0.35)), 0.006)
	rack.rotation.y = yaw
	for k in RACK.size() + 1:
		var groove := CasinoArt.bbox(self, Vector3(0.006, 0.006, 0.09), rack_base + side * (-0.16 + k * 0.08) + Vector3(0, 0.019, 0), CasinoArt.brass(), 0.002)
		groove.rotation.y = yaw
	for k in RACK.size():
		var pos := rack_base + side * (-0.12 + k * 0.08) + Vector3(0, 0.018, 0)
		var stack := HubChips.build_stack(self, RACK[k], pos, 1.6)
		rack_stacks.append(stack)
		# Playtest 1 (VENUES-13): the 10 and 50 stacks are built from 5s and 25s
		# (HubChips has no 10/50 chip), so the label names the bet, not a chip.
		var lbl := HubFX.text(self, pos + Vector3(0, 0.055, 0), "+%d" % RACK[k], Color(1, 0.95, 0.8), 30, 0.0008)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.set_meta("rack_label", true)
		var click := HubClickable.make(self, Vector3(0.075, 0.08, 0.09), pos + Vector3(0, 0.03, 0), "Pick +%d: each click on your circle adds %d Chips (wheel / %d)" % [RACK[k], RACK[k], k + 1], _on_rack.bind(k))
		rack_clicks.append(click)
	# Your chips (bank) to the left, with a counter.
	# Right-aligned at the stack's outer edge so a long count ("100075 chips")
	# grows away from the HIT plaque instead of over it (playtest 2 TAGBJ-7).
	bank_label = HubFX.text(self, O + d * BANK_R - side * 0.255 + Vector3(0, FELT_Y + 0.1, 0), "", Color(0.7, 1.0, 0.9), 30, 0.001)
	bank_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bank_label.no_depth_test = true
	bank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# Clickable area over your circle for collecting a payout.
	collect_click = HubClickable.make(self, Vector3(0.36, 0.1, 0.36), circle_pos(s) + Vector3(0, 0.05, 0.0), "Collect your winnings", func(_b: int, _p: Vector3) -> void: collect_winnings())
	collect_click.enabled = false
	_set_player_props(false)


func _set_player_props(on: bool) -> void:
	for st_node in rack_stacks:
		st_node.visible = true
	for c in rack_clicks:
		c.enabled = on
	for n in get_children():
		if n is Label3D and n.has_meta("rack_label"):
			(n as Label3D).visible = on
	bank_label.visible = on
	if _bank_stack and is_instance_valid(_bank_stack):
		_bank_stack.visible = on
	_refresh_rack()
	_refresh_bank()


# ================================================================== play
## Walk-up: sit down and pan to the seat view.
func sit() -> void:
	if hub == null or seated:
		return
	seated = true
	_set_player_props(true)
	hub.focus_view(self, seat_view(), _hint(), _on_leave)
	_say("Welcome to table %d. Bets are 10 to %d chips." % [table_no, MAX_BET], 3.0)
	if st == St.IDLE:
		_start_betting()
	elif st == St.BETTING:
		_bet_timer = maxf(_bet_timer, BET_WINDOW)
		# NPCs still deciding take their time over the longer window.
		for s in SEATS:
			if bool(seats[s]["npc"]) and int(seats[s]["bet"]) == 0:
				seats[s]["bet_at"] = _bet_timer - rng.randf_range(1.0, 6.0)
	else:
		hub.set_hint("Hand in progress - you're in on the next deal.   |   Esc: leave")


func seat_view() -> Transform3D:
	var d := seat_dir(PLAYER_SEAT)
	var eye := O + d * 2.0 + Vector3(0, 1.6, 0)
	var look := O + d * 0.5 + Vector3(0, FELT_Y - 0.04, 0)
	return Hub.view(to_global(eye), to_global(look))


func _hint() -> String:
	return "Click your circle to bet (right-click removes)  |  Wheel / 1-4: chip  |  Space: deal  |  H hit  S stand  D double  P split  |  Esc: leave"


## Tests: animations snap, queued steps run at once and the betting window
## waits for deal_now() while seated.
func debug_fast() -> void:
	time_scale = 1000.0
	hold_bets = true


func _d(secs: float) -> float:
	return 0.0 if time_scale > 20.0 else secs / time_scale


func player_bet() -> int:
	var t := 0
	for c in _player_bet_chips:
		t += c
	return t


func dealer_cards() -> Array[int]:
	return bj.dealer if _player_in else _dealer


func hands_of(s: int) -> Array:
	if s == PLAYER_SEAT:
		return bj.hands if _player_in else []
	return seats[s]["hands"]


func is_busy() -> bool:
	return not _q.is_empty()


func _then(fn: Callable, wait: float = 0.0) -> void:
	_q.append({"fn": fn, "wait": wait})


func _process(delta: float) -> void:
	if not _faces_ready:
		_faces_ready = CasinoCard3D.prewarm_faces(2)
	step(delta)


func step(dt: float) -> void:
	var sdt := dt * time_scale
	_t += dt
	match st:
		St.IDLE:
			if seated or _pilot_near():
				_start_betting()
		St.BETTING:
			_bet_step(sdt)
	_run_queue(sdt)
	_animate(dt)


func _run_queue(sdt: float) -> void:
	if _q.is_empty():
		_wait = 0.0
		return
	_wait -= sdt
	var guard := 0
	while _wait <= 0.0 and not _q.is_empty() and guard < 200:
		var it: Dictionary = _q.pop_front()
		_wait += float(it["wait"])
		(it["fn"] as Callable).call()
		guard += 1


func _pilot_near() -> bool:
	if hub == null or hub.pilot == null:
		return false
	return hub.pilot.global_position.distance_to(global_position) < NEAR_DIST


# --------------------------------------------------------------- betting
func _start_betting() -> void:
	st = St.BETTING
	_round_no += 1
	_bet_timer = BET_WINDOW if seated else AMBIENT_WINDOW
	for s in SEATS:
		var seat: Dictionary = seats[s]
		seat["hands"] = []
		seat["results"] = []
		seat["bet"] = 0
		seat["stacks"] = []
		seat_cards[s] = []
		if bool(seat["npc"]):
			var window := (_bet_timer - 0.6) if not seated else 4.5
			seat["bet_at"] = _bet_timer - rng.randf_range(0.3, maxf(0.4, window))
			seat["sit_out"] = rng.randf() < 0.1
	if seated:
		_say("Place your bets.", 2.5)
	_update_ui()


func _bet_step(sdt: float) -> void:
	if not (hold_bets and seated):
		_bet_timer -= sdt
	for s in SEATS:
		var seat: Dictionary = seats[s]
		if bool(seat["npc"]) and int(seat["bet"]) == 0 and not bool(seat.get("sit_out", false)) and _bet_timer <= float(seat.get("bet_at", 0.0)):
			_npc_place_bet(s)
	if seated:
		status_label.text = "PLACE YOUR BETS  %d" % maxi(0, ceili(_bet_timer))
	if _bet_timer <= 0.0:
		_deal()


func _npc_place_bet(s: int) -> void:
	var seat: Dictionary = seats[s]
	var bank := int(seat["bankroll"])
	if bank < 10:
		seat["bankroll"] = bank + 500
		bank += 500
		HubFX.say(seat["root"], "Another stack, please.", 2.0)
	var style := int(seat.get("style", 1))
	var choices: Array = [[10, 10, 25], [10, 25, 25, 50], [25, 50, 100, 100]][style]
	var amt := mini(int(choices[rng.randi_range(0, choices.size() - 1)]), bank)
	seat["bankroll"] = bank - amt
	seat["bet"] = amt
	var stack := HubChips.build_stack(self, amt, circle_pos(s), CHIP_SCALE)
	HubChips.drop_in(stack, 0.12)
	seat["stacks"] = [{"node": stack, "hand": 0, "kind": "bet", "amount": amt}]
	_gesture(seat["parts"], "tap")
	_refresh_npc_bank(s)


func _on_circle_click(button: int, _pos: Vector3, s: int) -> void:
	if s != PLAYER_SEAT or not seated:
		return
	if st != St.BETTING:
		hub.set_hint("Wait for the next round to bet.   |   Esc: leave")
		return
	if button == MOUSE_BUTTON_RIGHT:
		remove_chip()
	else:
		add_chip(selected)


func add_chip(amount: int) -> bool:
	if st != St.BETTING or not seated:
		return false
	if player_bet() + amount > MAX_BET:
		_say("Table max is %d." % MAX_BET, 2.0)
		return false
	if not HubState.change("chips", -amount, "blackjack_bet"):
		_say("You're short on chips. The cashier's by the door.", 2.5)
		return false
	_player_bet_chips.append(amount)
	_rebuild_player_bet(true)
	_update_ui()
	return true


func remove_chip() -> bool:
	if st != St.BETTING or _player_bet_chips.is_empty():
		return false
	var amt: int = _player_bet_chips.pop_back()
	HubState.change("chips", amt, "blackjack_bet")
	_rebuild_player_bet(false)
	_update_ui()
	return true


func _rebuild_player_bet(drop: bool) -> void:
	var seat: Dictionary = seats[PLAYER_SEAT]
	for sd in seat["stacks"]:
		if is_instance_valid(sd["node"]):
			(sd["node"] as Node3D).queue_free()
	seat["stacks"] = []
	var amt := player_bet()
	if amt > 0:
		var stack := _chip_pile(_player_bet_chips, circle_pos(PLAYER_SEAT))
		if drop:
			# Only the newest chip drops onto the pile.
			var top := stack.get_child(stack.get_child_count() - 1) as Node3D
			var y := top.position.y
			top.position.y = y + 0.05
			top.create_tween().tween_property(top, "position:y", y, 0.18).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		seat["stacks"] = [{"node": stack, "hand": 0, "kind": "bet", "amount": amt}]
	_refresh_bank()


## The chips you actually placed, in the order you placed them (one column),
## so a 25 on a 50 reads as two chips rather than a single 75 breakdown.
func _chip_pile(chips: Array[int], pos: Vector3) -> Node3D:
	var stack := Node3D.new()
	stack.position = pos
	var total := 0
	for i in chips.size():
		var c := HubChips.make_chip(chips[i], 1.0)
		c.position = Vector3(randf_range(-0.0012, 0.0012), i * HubChips.THICK, randf_range(-0.0012, 0.0012))
		c.rotation.y = randf() * TAU
		stack.add_child(c)
		total += chips[i]
	stack.set_meta("amount", total)
	stack.scale = Vector3.ONE * CHIP_SCALE
	add_child(stack)
	return stack


func select_chip(k: int) -> void:
	selected = RACK[clampi(k, 0, RACK.size() - 1)]
	_refresh_rack()


func _on_rack(_button: int, _pos: Vector3, k: int) -> void:
	select_chip(k)


func _on_wheel(step_dir: int) -> void:
	if hub == null or hub.focus_owner != self:
		return
	var k := RACK.find(selected)
	select_chip(clampi(k + step_dir, 0, RACK.size() - 1))


func _refresh_rack() -> void:
	for k in rack_stacks.size():
		var on := RACK[k] == selected and seated
		var base_y := FELT_Y + 0.018
		rack_stacks[k].position.y = base_y + (0.03 if on else 0.0)
		rack_clicks[k].highlight_color = GOLD


# ------------------------------------------------------------------ deal
## Deals the round (Space / DEAL plaque, or when the betting window ends).
func deal_now() -> bool:
	if st != St.BETTING or not seated or player_bet() <= 0:
		return false
	_deal()
	return true


func _deal() -> void:
	# NPCs who hadn't decided yet bet now.
	for s in SEATS:
		var seat: Dictionary = seats[s]
		if bool(seat["npc"]) and int(seat["bet"]) == 0 and not bool(seat.get("sit_out", false)):
			_npc_place_bet(s)
	_player_in = seated and player_bet() > 0
	var any_npc := false
	for s in SEATS:
		if bool(seats[s]["npc"]) and int(seats[s]["bet"]) > 0:
			any_npc = true
	if not _player_in and not any_npc:
		st = St.IDLE
		status_label.text = ""
		return
	st = St.DEALING
	status_label.text = ""
	if seated:
		_say("No more bets.", 1.5)
	var fresh := bj.needs_reshuffle()
	if fresh:
		bj.shuffle()
		_discards = 0
		_discard_pile.visible = false
		if seated:
			_say("Fresh shoe, shuffled up.", 2.0)
	_player_settled = false
	_player_paid = not _player_in
	if _player_in:
		_player_bet_chips.clear()
		bj.start_round(int(seats[PLAYER_SEAT]["stacks"][0]["amount"]))
		bj.set_meta("settled", false)
	else:
		_dealer = []
		_dealer.append(bj.draw())
		_dealer.append(bj.draw())
	for s in SEATS:
		var seat: Dictionary = seats[s]
		if bool(seat["npc"]) and int(seat["bet"]) > 0:
			var cards: Array[int] = [_npc_draw(), _npc_draw()]
			seat["hands"] = [{"cards": cards, "bet": int(seat["bet"]), "doubled": false, "done": CasinoBlackjack.total_of(cards) >= 21, "split": false}]
	# Deal order: each seat's first card, dealer up, second cards, hole card.
	for k in 2:
		for s in SEATS:
			if hands_of(s).is_empty():
				continue
			_then(_deal_visual.bind(s, 0, k), 0.3)
		_then(_deal_dealer_visual.bind(k), 0.32)
	_then(_after_deal, 0.25)
	_update_ui()


## Draws for an NPC without consuming the test hook bj.forced.
func _npc_draw() -> int:
	if bj.forced.is_empty():
		return bj.draw()
	var saved: Array[int] = bj.forced.duplicate()
	bj.forced.clear()
	var c := bj.draw()
	bj.forced = saved
	return c


func card_pos(s: int, h: int, n_hands: int, k: int) -> Vector3:
	var d := seat_dir(s)
	var side := seat_side(s)
	var base := O + d * SPOT_R + side * ((h - (n_hands - 1) / 2.0) * 0.17)
	return base + side * (k * 0.03) - d * (k * 0.038) + Vector3(0, FELT_Y + 0.001 + k * 0.0012, 0)


func _deal_visual(s: int, h: int, k: int) -> void:
	var hands := hands_of(s)
	if h >= hands.size():
		return
	var cards: Array[int] = hands[h]["cards"]
	if k >= cards.size():
		return
	var per_seat: Array = seat_cards[s]
	while per_seat.size() <= h:
		per_seat.append([])
	var arr: Array = per_seat[h]
	if arr.size() > k:
		return
	var c := CasinoCard3D.make(cards[k], false)
	add_child(c)
	var yaw := seat_yaw(s)
	if bool(hands[h].get("doubled", false)) and k == 2:
		yaw += PI / 2
	c.deal(_shoe_mouth(), card_pos(s, h, hands.size(), k), yaw, true, _d(0.36))
	arr.append(c)
	_gesture(dealer_parts, "deal")
	_refresh_totals()


func _dealer_card_pos(k: int) -> Vector3:
	return O + Vector3(-0.17 + k * 0.1, FELT_Y + 0.001 + k * 0.0012, 0.27)


func _deal_dealer_visual(k: int) -> void:
	var dc := dealer_cards()
	if k >= dc.size() or dealer_cards_3d.size() > k:
		return
	var up := k != 1 or _hole_revealed()
	var c := CasinoCard3D.make(dc[k], false)
	add_child(c)
	c.deal(_shoe_mouth(), _dealer_card_pos(k), 0.0, up, _d(0.36))
	dealer_cards_3d.append(c)
	_gesture(dealer_parts, "deal")
	_refresh_totals()


func _hole_revealed() -> bool:
	return st == St.DEALER or st == St.PAYOUT or st == St.CLEANUP


func _after_deal() -> void:
	var dc := dealer_cards()
	var up := dc[0]
	var up_txt := "an ace" if CasinoBlackjack.rank_of(up) == 0 else str(CasinoBlackjack.card_points(up))
	if CasinoBlackjack.card_points(up) >= 10:
		if CasinoBlackjack.is_blackjack(dc):
			_say("Dealer checks... Blackjack.", 2.5)
			if seated:
				hub.announce("Dealer has Blackjack", 2.0, BAD)
			st = St.DEALER
			_then(_reveal_hole, 0.6)
			_then(_payout, 0.6)
			return
		_say("Dealer shows %s. No blackjack." % up_txt, 2.2)
	else:
		_say("Dealer shows %s." % up_txt, 2.0)
	if _player_in and CasinoBlackjack.is_blackjack(bj.hands[0]["cards"]):
		hub.announce("Blackjack!", 2.0, GOOD)
		_say("Blackjack!", 2.0)
	_turn = -1
	_next_turn()


func _next_turn() -> void:
	_turn += 1
	while _turn < SEATS:
		if _turn == PLAYER_SEAT:
			if _player_in and bj.phase == CasinoBlackjack.Phase.PLAYER and seated:
				st = St.PLAYER
				_say("Your move.", 1.5)
				_update_ui()
				return
		elif bool(seats[_turn]["npc"]) and _first_open_hand(_turn) >= 0:
			st = St.NPC
			_then(_npc_act.bind(_turn), 0.75)
			_update_ui()
			return
		_turn += 1
	_dealer_turn()


func _first_open_hand(s: int) -> int:
	var hands: Array = seats[s]["hands"]
	for h in hands.size():
		if not bool(hands[h]["done"]):
			return h
	return -1


# ----------------------------------------------------------- NPC players
## Basic strategy (simplified): "hit", "stand", "double" or "split".
static func basic_action(cards: Array[int], up_points: int, can_double: bool, can_split: bool) -> String:
	var v := CasinoBlackjack.hand_value(cards)
	var tot := int(v["total"])
	var soft := bool(v["soft"])
	if can_split and cards.size() == 2 and CasinoBlackjack.rank_of(cards[0]) == CasinoBlackjack.rank_of(cards[1]):
		var r := CasinoBlackjack.rank_of(cards[0])
		if r == 0 or r == 7:
			return "split"
		if (r == 1 or r == 2 or r == 6) and up_points <= 7:
			return "split"
		if r == 8 and up_points != 7 and up_points < 10:
			return "split"
	if soft:
		if tot >= 19:
			return "stand"
		if tot == 18:
			if can_double and up_points >= 3 and up_points <= 6:
				return "double"
			return "stand" if up_points <= 8 else "hit"
		if can_double and up_points >= 5 and up_points <= 6:
			return "double"
		return "hit"
	if tot >= 17:
		return "stand"
	if tot >= 13:
		return "stand" if up_points <= 6 else "hit"
	if tot == 12:
		return "stand" if up_points >= 4 and up_points <= 6 else "hit"
	if tot == 11 and can_double:
		return "double"
	if tot == 10 and can_double and up_points <= 9:
		return "double"
	if tot == 9 and can_double and up_points >= 3 and up_points <= 6:
		return "double"
	return "hit"


func _npc_act(s: int) -> void:
	var seat: Dictionary = seats[s]
	var hands: Array = seat["hands"]
	var h := _first_open_hand(s)
	if h < 0:
		_then(_next_turn, 0.2)
		return
	var hand: Dictionary = hands[h]
	var cards: Array[int] = hand["cards"]
	var up := CasinoBlackjack.card_points(dealer_cards()[0])
	var bet := int(hand["bet"])
	var bank := int(seat["bankroll"])
	var split_ok := hands.size() == 1 and cards.size() == 2 and bank >= bet
	var dbl_ok := cards.size() == 2 and bank >= bet and not (bool(hand["split"]) and CasinoBlackjack.rank_of(cards[0]) == 0)
	var act := basic_action(cards, up, dbl_ok, split_ok)
	var root: Node3D = seat["root"]
	match act:
		"split":
			seat["bankroll"] = bank - bet
			var a: Array[int] = [cards[0]]
			var b: Array[int] = [cards[1]]
			hands.clear()
			hands.append({"cards": a, "bet": bet, "doubled": false, "done": false, "split": true})
			hands.append({"cards": b, "bet": bet, "doubled": false, "done": false, "split": true})
			HubFX.say(root, "Split 'em.", 1.6)
			_split_visual(s)
			a.append(_npc_draw())
			b.append(_npc_draw())
			_then(_deal_visual.bind(s, 0, 1), 0.3)
			_then(_deal_visual.bind(s, 1, 1), 0.3)
			if CasinoBlackjack.rank_of(a[0]) == 0:
				hands[0]["done"] = true
				hands[1]["done"] = true
			for hh in hands:
				if CasinoBlackjack.total_of(hh["cards"]) >= 21:
					hh["done"] = true
			_refresh_npc_bank(s)
		"double":
			seat["bankroll"] = bank - bet
			hand["bet"] = bet * 2
			hand["doubled"] = true
			cards.append(_npc_draw())
			hand["done"] = true
			HubFX.say(root, "Double.", 1.4)
			_add_double_stack(s, h, bet)
			_then(_deal_visual.bind(s, h, 2), 0.45)
			_refresh_npc_bank(s)
		"hit":
			cards.append(_npc_draw())
			HubFX.say(root, "Hit." if rng.randf() < 0.7 else "Card.", 1.0)
			_gesture(seat["parts"], "tap")
			_then(_deal_visual.bind(s, h, cards.size() - 1), 0.45)
			if CasinoBlackjack.total_of(cards) >= 21:
				hand["done"] = true
				if CasinoBlackjack.total_of(cards) > 21:
					_then(func() -> void: HubFX.say(root, "Bust!", 1.4), 0.3)
		_:
			hand["done"] = true
			HubFX.say(root, "Stand.", 1.0)
			_gesture(seat["parts"], "wave")
	if _first_open_hand(s) >= 0:
		_then(_npc_act.bind(s), 0.6)
	else:
		_then(_next_turn, 0.35)


# -------------------------------------------------------- player actions
func _on_plaque(_button: int, _pos: Vector3, which: String) -> void:
	match which:
		"deal": deal_now()
		"hit": player_hit()
		"stand": player_stand()
		"double": player_double()
		"split": player_split()


func _player_turn() -> bool:
	return st == St.PLAYER and seated and _q.is_empty() and bj.phase == CasinoBlackjack.Phase.PLAYER


func player_hit() -> bool:
	if not _player_turn():
		return false
	var h := bj.active
	bj.hit()
	_sync_player_cards(h)
	_after_player_action()
	return true


func player_stand() -> bool:
	if not _player_turn():
		return false
	bj.stand()
	_after_player_action()
	return true


func player_double() -> bool:
	if not _player_turn() or not bj.can_double():
		return false
	var stake := bj.needs_stake()
	if not HubState.change("chips", -stake, "blackjack_bet"):
		_say("Not enough chips to double.", 2.0)
		return false
	var h := bj.active
	_add_double_stack(PLAYER_SEAT, h, stake)
	bj.double_down()
	_sync_player_cards(h)
	_say("Doubling down. One card.", 1.6)
	_after_player_action()
	return true


func player_split() -> bool:
	if not _player_turn() or not bj.can_split():
		return false
	var stake := bj.needs_stake()
	if not HubState.change("chips", -stake, "blackjack_bet"):
		_say("Not enough chips to split.", 2.0)
		return false
	bj.split()
	_split_visual(PLAYER_SEAT)
	# Second stake beside the first, in front of the second hand.
	var stack := HubChips.build_stack(self, stake, _hand_stack_pos(PLAYER_SEAT, 1, 2), CHIP_SCALE)
	HubChips.drop_in(stack, 0.1)
	(seats[PLAYER_SEAT]["stacks"] as Array).append({"node": stack, "hand": 1, "kind": "bet", "amount": stake})
	_then(_deal_visual.bind(PLAYER_SEAT, 0, 1), 0.35)
	_then(_deal_visual.bind(PLAYER_SEAT, 1, 1), 0.35)
	_say("Splitting.", 1.4)
	_refresh_bank()
	_after_player_action()
	return true


func _sync_player_cards(h: int) -> void:
	var cards: Array[int] = bj.hands[h]["cards"]
	var have := 0
	if h < (seat_cards[PLAYER_SEAT] as Array).size():
		have = (seat_cards[PLAYER_SEAT][h] as Array).size()
	for k in range(have, cards.size()):
		_then(_deal_visual.bind(PLAYER_SEAT, h, k), 0.4)


func _after_player_action() -> void:
	_update_ui()
	_then(_player_check, 0.05)


func _player_check() -> void:
	_refresh_totals()
	if bj.phase == CasinoBlackjack.Phase.PLAYER:
		_update_ui()
		return
	var any_bust := false
	for h in bj.hands:
		if CasinoBlackjack.total_of(h["cards"]) > 21:
			any_bust = true
	if any_bust:
		_say("Too many." if bj.hands.size() == 1 else "One's over.", 1.5)
	st = St.NPC
	_update_ui()
	_then(_next_turn, 0.45)


## Splits the first hand's two card nodes into two hands (they slide apart).
func _split_visual(s: int) -> void:
	var per_seat: Array = seat_cards[s]
	if per_seat.is_empty():
		return
	var first: Array = per_seat[0]
	var a: Array = []
	var b: Array = []
	if first.size() > 0:
		a.append(first[0])
	if first.size() > 1:
		b.append(first[1])
	seat_cards[s] = [a, b]
	if a.size() > 0:
		(a[0] as CasinoCard3D).slide_to(card_pos(s, 0, 2, 0), _d(0.3))
	if b.size() > 0:
		(b[0] as CasinoCard3D).slide_to(card_pos(s, 1, 2, 0), _d(0.3))
	# The original bet stack moves in front of hand one.
	for sd in seats[s]["stacks"]:
		if int(sd["hand"]) == 0 and is_instance_valid(sd["node"]):
			HubChips.slide(sd["node"], _hand_stack_pos(s, 0, 2), _d(0.3) + 0.01)
	if s != PLAYER_SEAT:
		var stack := HubChips.build_stack(self, int(seats[s]["hands"][1]["bet"]), _hand_stack_pos(s, 1, 2), CHIP_SCALE)
		HubChips.drop_in(stack, 0.1)
		(seats[s]["stacks"] as Array).append({"node": stack, "hand": 1, "kind": "bet", "amount": int(seats[s]["hands"][1]["bet"])})
	_refresh_totals()


func _hand_stack_pos(s: int, h: int, n: int) -> Vector3:
	if n <= 1:
		return circle_pos(s)
	return circle_pos(s) + seat_side(s) * ((h - (n - 1) / 2.0) * 0.1)


func _add_double_stack(s: int, h: int, amount: int) -> void:
	var n := maxi(1, hands_of(s).size())
	var pos := _hand_stack_pos(s, h, n) - seat_dir(s) * 0.095
	var stack := HubChips.build_stack(self, amount, pos, CHIP_SCALE)
	HubChips.drop_in(stack, 0.1)
	(seats[s]["stacks"] as Array).append({"node": stack, "hand": h, "kind": "double", "amount": amount})
	if s == PLAYER_SEAT:
		_refresh_bank()


# ---------------------------------------------------------------- dealer
func _need_dealer_play() -> bool:
	var dc := dealer_cards()
	if CasinoBlackjack.is_blackjack(dc):
		return false
	for s in SEATS:
		for hand in hands_of(s):
			var cards: Array[int] = hand["cards"]
			var natural := CasinoBlackjack.is_blackjack(cards) and not bool(hand["split"])
			if CasinoBlackjack.total_of(cards) <= 21 and not natural:
				return true
	return false


func _dealer_turn() -> void:
	st = St.DEALER
	_update_ui()
	_then(_reveal_hole, 0.5)
	_then(_dealer_draw_step, 0.6)


func _reveal_hole() -> void:
	st = St.DEALER if st != St.PAYOUT else st
	if dealer_cards_3d.size() > 1:
		dealer_cards_3d[1].flip(true, _d(0.32))
	_gesture(dealer_parts, "deal")
	_refresh_totals()


func _dealer_draw_step() -> void:
	var dc := dealer_cards()
	if dealer_cards_3d.size() < dc.size():
		_deal_dealer_visual(dealer_cards_3d.size())
		_then(_dealer_draw_step, 0.6)
		return
	if _need_dealer_play() and CasinoBlackjack.dealer_should_hit(dc):
		dc.append(bj.draw())
		_deal_dealer_visual(dc.size() - 1)
		_then(_dealer_draw_step, 0.6)
		return
	var tot := CasinoBlackjack.total_of(dc)
	if tot > 21:
		_say("Dealer busts!", 2.2, GOOD)
	else:
		_say("Dealer has %d." % tot, 2.0)
	_then(_payout, 0.6)


# ---------------------------------------------------------------- payout
func _payout() -> void:
	st = St.PAYOUT
	_refresh_totals()
	var dc := dealer_cards()
	var player_net := 0
	var player_lines: Array[String] = []
	for s in SEATS:
		var hands := hands_of(s)
		if hands.is_empty():
			continue
		var results: Array = []
		if s == PLAYER_SEAT:
			results = bj.results
			if not _player_settled:
				_record_player()
		else:
			for hand in hands:
				results.append(CasinoBlackjack.settle_hand(hand["cards"], int(hand["bet"]), dc, bool(hand["split"])))
			seats[s]["results"] = results
		for h in results.size():
			var r: Dictionary = results[h]
			if s == PLAYER_SEAT:
				var net := int(r["payout"]) - int(r["stake"])
				player_net += net
				player_lines.append(_outcome_text(String(r["outcome"]), net))
				if _player_paid:
					continue
			_then(_settle_visual.bind(s, h, r), 0.4)
	if _player_in and seated:
		var col := GOOD if player_net > 0 else (BAD if player_net < 0 else GOLD)
		var head := "You win %d!" % player_net if player_net > 0 else ("Dealer wins %d" % -player_net if player_net < 0 else "Push")
		var detail := ("   (%s)" % "  |  ".join(player_lines)) if player_lines.size() > 1 else ""
		if player_lines.size() == 1 and String(bj.results[0]["outcome"]) == "blackjack":
			head = "Blackjack! You win %d" % player_net
		hub.announce(head + detail, 3.5, col)
		SoundKit.gamble_result(player_net, player_lines.size() == 1 and String(bj.results[0]["outcome"]) == "blackjack")
	var wait := 2.4 if (_player_in and not _player_paid and bj.total_payout() > 0) else 1.4
	_then(_collect_all, wait)
	_then(_cleanup, 1.0)
	_update_ui()


static func _outcome_text(o: String, net: int) -> String:
	match o:
		"blackjack": return "Blackjack +%d" % net
		"win": return "Win +%d" % net
		"push": return "Push"
		"bust": return "Bust -%d" % -net
	return "Lose -%d" % -net


func _record_player() -> void:
	_player_settled = true
	for r in bj.results:
		if casino and is_instance_valid(casino) and casino.has_method("record_play"):
			casino.record_play("blackjack", int(r["stake"]), int(r["payout"]))
		else:
			HubState.bump_stat("casino_hands")


func _settle_visual(s: int, h: int, r: Dictionary) -> void:
	var outcome := String(r["outcome"])
	var stake := int(r["stake"])
	var payout := int(r["payout"])
	var n := hands_of(s).size()
	var label_pos := _hand_stack_pos(s, h, n) + seat_side(s) * 0.17 + Vector3(0, 0.08, 0)
	var stacks: Array = seats[s]["stacks"]
	if outcome == "win" or outcome == "blackjack":
		var win := payout - stake
		var stack := HubChips.build_stack(self, win, _float_pos(), CHIP_SCALE)
		HubChips.slide(stack, _hand_stack_pos(s, h, n) + seat_dir(s) * 0.1 + seat_side(s) * 0.02, _d(0.5) + 0.01)
		stacks.append({"node": stack, "hand": h, "kind": "win", "amount": win})
		HubFX.float_text(self, label_pos, ("BLACKJACK +%d" if outcome == "blackjack" else "+%d") % win, GOOD, 20 if s == PLAYER_SEAT else 15, 0.15)
		_gesture(dealer_parts, "push")
		if s != PLAYER_SEAT:
			# Neighbours of a seated player just throw their head back (no arm in your face).
			_gesture(seats[s]["parts"], "nod" if seated and absi(s - PLAYER_SEAT) == 1 else "cheer")
			if rng.randf() < 0.5:
				HubFX.say(seats[s]["root"], NPC_WIN_LINES[rng.randi_range(0, NPC_WIN_LINES.size() - 1)], 1.8)
		else:
			collect_click.enabled = not _player_paid
	elif outcome == "push":
		HubFX.float_text(self, label_pos, "PUSH", GOLD, 18 if s == PLAYER_SEAT else 14, 0.15)
	else:
		for sd in stacks:
			if int(sd["hand"]) == h and is_instance_valid(sd["node"]):
				HubChips.slide(sd["node"], _float_pos(), _d(0.45) + 0.01, true)
				sd["node"] = null
		HubFX.float_text(self, label_pos, ("BUST -%d" if outcome == "bust" else "-%d") % stake, BAD, 18 if s == PLAYER_SEAT else 14, 0.15)
		_gesture(dealer_parts, "sweep")
		if s != PLAYER_SEAT:
			_gesture(seats[s]["parts"], "slump")
			if rng.randf() < 0.4:
				HubFX.say(seats[s]["root"], NPC_LOSE_LINES[rng.randi_range(0, NPC_LOSE_LINES.size() - 1)], 1.6)


## Slides your winnings (and returned bets) to you and credits them.
func collect_winnings() -> int:
	if _player_paid or not _player_in or bj.phase != CasinoBlackjack.Phase.DONE:
		return 0
	_player_paid = true
	collect_click.enabled = false
	var pay := bj.total_payout()
	if pay > 0:
		HubState.change("chips", pay, "blackjack_payout")
	var to := O + seat_dir(PLAYER_SEAT) * BANK_R - seat_side(PLAYER_SEAT) * 0.3 + Vector3(0, FELT_Y, 0)
	for sd in seats[PLAYER_SEAT]["stacks"]:
		if sd["node"] != null and is_instance_valid(sd["node"]):
			HubChips.slide(sd["node"], to, _d(0.45) + 0.01, true)
			sd["node"] = null
	var net := pay - bj.total_stake()
	if pay > 0:
		HubFX.float_text(self, circle_pos(PLAYER_SEAT) + seat_dir(PLAYER_SEAT) * 0.2 + Vector3(0, 0.15, 0), ("+%d" % net) if net > 0 else ("%d back" % pay), GOOD if net > 0 else GOLD, 24, 0.2)
	_refresh_bank()
	return pay


func _collect_all() -> void:
	for s in SEATS:
		if s == PLAYER_SEAT or not bool(seats[s]["npc"]):
			continue
		var pay := 0
		for r in seats[s]["results"]:
			pay += int(r["payout"])
		var to := O + seat_dir(s) * BANK_R + Vector3(0, FELT_Y, 0)
		for sd in seats[s]["stacks"]:
			if sd["node"] != null and is_instance_valid(sd["node"]):
				HubChips.slide(sd["node"], to, _d(0.45) + 0.01, true)
				sd["node"] = null
		seats[s]["bankroll"] = int(seats[s]["bankroll"]) + pay
		_refresh_npc_bank(s)
	if _player_in:
		collect_winnings()


func _cleanup() -> void:
	st = St.CLEANUP
	var count := 0
	var tray := _tray_pos()
	for per_seat in seat_cards:
		for arr in per_seat:
			for c in arr:
				if is_instance_valid(c):
					(c as CasinoCard3D).flip(false, _d(0.15))
					(c as CasinoCard3D).slide_to(tray + Vector3(0, count * 0.001, 0), _d(0.45) + 0.01, true)
					count += 1
	for c in dealer_cards_3d:
		if is_instance_valid(c):
			c.flip(false, _d(0.15))
			c.slide_to(tray, _d(0.45) + 0.01, true)
			count += 1
	dealer_cards_3d.clear()
	for s in SEATS:
		seat_cards[s] = []
		for sd in seats[s]["stacks"]:
			if sd["node"] != null and is_instance_valid(sd["node"]):
				(sd["node"] as Node3D).queue_free()
		seats[s]["stacks"] = []
		seats[s]["hands"] = []
		seats[s]["bet"] = 0
	_discards += count
	_discard_pile.visible = _discards > 0
	var hgt := clampf(_discards * 0.0006, 0.004, 0.06)
	_discard_pile.scale.y = hgt / 0.01
	_discard_pile.position.y = 0.012 + hgt / 2
	_player_in = false
	_dealer = []
	collect_click.enabled = false
	_gesture(dealer_parts, "sweep")
	_refresh_totals()
	_then(func() -> void:
		st = St.IDLE
		if seated or _pilot_near():
			_start_betting(), 0.6)


## Hub freed mid-round (scene change, quit): refund an unplaced bet, or stand
## every remaining hand and pay what is owed, like leaving the seat does.
func _exit_tree() -> void:
	if st == St.BETTING and not _player_bet_chips.is_empty():
		var refund := 0
		for c in _player_bet_chips:
			refund += int(c)
		_player_bet_chips.clear()
		if refund > 0:
			HubState.change("chips", refund, "blackjack_bet")
	elif _player_in and not _player_paid and bj:
		while bj.phase == CasinoBlackjack.Phase.PLAYER:
			bj.stand()
		if not _player_settled:
			_record_player()
		_player_paid = true
		var pay := bj.total_payout()
		if pay > 0:
			HubState.change("chips", pay, "blackjack_payout")


# ------------------------------------------------------------------ leave
func _on_leave() -> void:
	seated = false
	if st == St.BETTING:
		while remove_chip():
			pass
	elif _player_in and not _player_paid:
		while bj.phase == CasinoBlackjack.Phase.PLAYER:
			bj.stand()
		if not _player_settled:
			_record_player()
		var pay := bj.total_payout()
		_player_paid = true
		if pay > 0:
			HubState.change("chips", pay, "blackjack_payout")
		if hub:
			hub.toast("You stood and left the table: %s." % ("%d Chips back" % pay if pay > 0 else "hand lost"), 4.0)
		for sd in seats[PLAYER_SEAT]["stacks"]:
			if sd["node"] != null and is_instance_valid(sd["node"]):
				(sd["node"] as Node3D).queue_free()
			sd["node"] = null
		collect_click.enabled = false
		if st == St.PLAYER:
			st = St.NPC
			_then(_next_turn, 0.3)
	status_label.text = ""
	_set_player_props(false)
	_update_ui()


# ---------------------------------------------------------------- input
func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self:
		return
	if not (event is InputEventKey) or not event.pressed or event.is_echo():
		return
	var handled := true
	match (event as InputEventKey).keycode:
		KEY_H: player_hit()
		KEY_S: player_stand()
		KEY_D: player_double()
		KEY_P: player_split()
		KEY_SPACE, KEY_ENTER: deal_now()
		KEY_1: select_chip(0)
		KEY_2: select_chip(1)
		KEY_3: select_chip(2)
		KEY_4: select_chip(3)
		KEY_BACKSPACE: remove_chip()
		_: handled = false
	if handled:
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------- UI
func _update_ui() -> void:
	var show := {
		"deal": seated and st == St.BETTING and player_bet() > 0,
		"hit": _player_turn(),
		"stand": _player_turn(),
		"double": _player_turn() and bj.can_double() and HubState.chips >= bj.needs_stake(),
		"split": _player_turn() and bj.can_split() and HubState.chips >= bj.needs_stake(),
	}
	var order: Array[String] = ["deal", "hit", "stand", "double", "split"]
	var vis: Array[String] = []
	for k in order:
		var on: bool = show[k]
		var p: Dictionary = plaques[k]
		(p["root"] as Node3D).visible = on
		(p["click"] as HubClickable).enabled = on
		if on:
			vis.append(k)
	var d := seat_dir(PLAYER_SEAT)
	var side := seat_side(PLAYER_SEAT)
	for i in vis.size():
		var off := (i - (vis.size() - 1) / 2.0) * 0.185
		(plaques[vis[i]]["root"] as Node3D).position = O + d * 1.32 + side * off + Vector3(0, FELT_Y, 0)
	(circle_clicks[PLAYER_SEAT] as HubClickable).tooltip = "Bet %d (left)  |  remove (right)   -   on the circle: %d" % [selected, player_bet()] if st == St.BETTING else "Your circle"
	if seated and hub and hub.focus_owner == self:
		if st == St.BETTING:
			hub.set_hint(_hint())
		elif st == St.PLAYER:
			var keys: Array[String] = ["H hit", "S stand"]
			if bool(show["double"]):
				keys.append("D double")
			if bool(show["split"]):
				keys.append("P split")
			hub.set_hint("Your move: click a plaque or  %s   |  Esc: stand and leave" % "   ".join(keys))
		elif _player_in and bj.phase == CasinoBlackjack.Phase.PLAYER:
			# Cards still coming (or NPCs before you): the plaques appear on
			# your move, so say so instead of leaving clicks unanswered (TAGBJ-8).
			hub.set_hint("Dealing: your HIT / STAND plaques appear when it's your move   |  Esc: stand and leave")
		elif st != St.IDLE:
			hub.set_hint("Esc: leave the table")
	_refresh_totals()


func _refresh_bank() -> void:
	if _bank_stack and is_instance_valid(_bank_stack):
		_bank_stack.queue_free()
	_bank_stack = null
	if not seated:
		return
	var amt := mini(HubState.chips, 5000)
	var pos := O + seat_dir(PLAYER_SEAT) * BANK_R - seat_side(PLAYER_SEAT) * 0.3 + Vector3(0, FELT_Y, 0)
	if amt > 0:
		_bank_stack = HubChips.build_stack(self, amt, pos, 1.6)
	bank_label.text = "%d chips" % HubState.chips


func _refresh_npc_bank(s: int) -> void:
	var seat: Dictionary = seats[s]
	if seat.get("bank_node") != null and is_instance_valid(seat["bank_node"]):
		(seat["bank_node"] as Node3D).queue_free()
	seat["bank_node"] = null
	if not bool(seat["npc"]):
		return
	var amt := mini(int(seat["bankroll"]), 3000)
	if amt > 0:
		seat["bank_node"] = HubChips.build_stack(self, amt, O + seat_dir(s) * BANK_R + Vector3(0, FELT_Y, 0), 1.6)


func _refresh_totals() -> void:
	for l in _totals:
		if is_instance_valid(l):
			l.queue_free()
	_totals.clear()
	for s in SEATS:
		var hands := hands_of(s)
		var per_seat: Array = seat_cards[s]
		for h in hands.size():
			if h >= per_seat.size() or (per_seat[h] as Array).is_empty():
				continue
			var shown: Array[int] = []
			var cards: Array[int] = hands[h]["cards"]
			for k in mini((per_seat[h] as Array).size(), cards.size()):
				shown.append(cards[k])
			var active := s == PLAYER_SEAT and st == St.PLAYER and bj.active == h and hands.size() > 1
			var col := Color(1, 0.95, 0.5) if active else Color(1, 1, 1)
			if CasinoBlackjack.total_of(shown) > 21:
				col = BAD
			var pos := card_pos(s, h, hands.size(), 0) - seat_side(s) * 0.1 + seat_dir(s) * 0.03 + Vector3(0, 0.03, 0)
			_total_label(pos, value_text(shown) + (" <" if active else ""), col, s == PLAYER_SEAT)
	var dc := dealer_cards()
	if not dealer_cards_3d.is_empty() and not dc.is_empty():
		var shown: Array[int] = []
		for k in mini(dealer_cards_3d.size(), dc.size()):
			if k == 1 and not dealer_cards_3d[1].face_up:
				continue
			shown.append(dc[k])
		_total_label(O + Vector3(-0.31, FELT_Y + 0.08, 0.27), value_text(shown), Color(1, 0.9, 0.6), true)


func _total_label(pos: Vector3, text: String, col: Color, big: bool) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 40 if big else 30
	l.pixel_size = 0.0022
	l.modulate = col
	l.outline_size = 10
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.position = pos
	add_child(l)
	_totals.append(l)


static func value_text(cards: Array[int]) -> String:
	if cards.is_empty():
		return ""
	if CasinoBlackjack.is_blackjack(cards):
		return "BJ"
	var v := CasinoBlackjack.hand_value(cards)
	var t := int(v["total"])
	if t > 21:
		return "%d BUST" % t
	return ("%d/%d" % [t - 10, t]) if bool(v["soft"]) and t < 21 else str(t)


# ------------------------------------------------------------- animation
func _gesture(parts: Variant, kind: String) -> void:
	if parts == null or not (parts is Dictionary) or (parts as Dictionary).is_empty():
		return
	var p: Dictionary = parts
	var arm_r := p["arm_r"] as Node3D
	var arm_l := p["arm_l"] as Node3D
	var head := p["head"] as Node3D
	if not is_instance_valid(arm_r):
		return
	var dur := maxf(_d(0.14), 0.0)
	if dur <= 0.0:
		return
	var tw := arm_r.create_tween()
	match kind:
		"deal":
			tw.tween_property(arm_r, "rotation", Vector3(1.2, 0, -0.3), dur)
			tw.tween_property(arm_r, "rotation", Vector3(0.7, 0, 0), dur)
		"push":
			tw.tween_property(arm_l, "rotation", Vector3(1.4, 0, 0.2), dur * 1.5)
			tw.tween_property(arm_l, "rotation", Vector3(0.7, 0, 0), dur * 1.5)
		"sweep":
			tw.tween_property(arm_r, "rotation", Vector3(1.3, 0, 0.5), dur * 1.5)
			tw.tween_property(arm_r, "rotation", Vector3(0.7, 0, 0), dur * 1.5)
		"tap":
			tw.tween_property(arm_r, "rotation:x", NPC_ARM + 0.4, dur)
			tw.tween_property(arm_r, "rotation:x", NPC_ARM, dur)
			tw.tween_property(arm_r, "rotation:x", NPC_ARM + 0.4, dur)
			tw.tween_property(arm_r, "rotation:x", NPC_ARM, dur)
		"wave":
			tw.tween_property(arm_r, "rotation", Vector3(1.2, 0, 0.5), dur)
			tw.tween_property(arm_r, "rotation", Vector3(1.2, 0, -0.4), dur * 1.4)
			tw.tween_property(arm_r, "rotation", Vector3(NPC_ARM, 0, 0), dur)
		"cheer":
			# Fist pump with the right arm, head thrown back.
			tw.tween_property(arm_r, "rotation", Vector3(1.5, 0, -0.5), dur)
			tw.tween_property(arm_r, "rotation", Vector3(1.0, 0, -0.5), dur)
			tw.tween_property(arm_r, "rotation", Vector3(1.5, 0, -0.5), dur)
			tw.tween_property(arm_r, "rotation", Vector3(NPC_ARM, 0, 0), dur * 2)
			var t2 := head.create_tween()
			t2.tween_property(head, "rotation:x", -0.3, dur * 1.5)
			t2.tween_interval(dur * 2)
			t2.tween_property(head, "rotation:x", 0.0, dur * 2)
		"nod":
			var t4 := head.create_tween()
			t4.tween_property(head, "rotation:x", -0.35, dur * 1.5)
			t4.tween_interval(dur * 2)
			t4.tween_property(head, "rotation:x", 0.0, dur * 2)
			tw.kill()
		"slump":
			var t3 := head.create_tween()
			t3.tween_property(head, "rotation:x", 0.45, dur * 2)
			t3.tween_interval(dur * 4)
			t3.tween_property(head, "rotation:x", 0.0, dur * 2)
			tw.kill()


func _animate(_dt: float) -> void:
	if not _pilot_near() and not seated:
		return
	# Idle life: NPCs breathe and glance around; the dealer looks along the table.
	for s in SEATS:
		var seat: Dictionary = seats[s]
		if not bool(seat["npc"]) or seat.get("parts") == null:
			continue
		var parts: Dictionary = seat["parts"]
		var ph := float(seat.get("phase", 0.0))
		var torso := parts["torso"] as Node3D
		torso.rotation.x = 0.06 + 0.03 * sin(_t * 1.3 + ph)
		var head := parts["head"] as Node3D
		head.rotation.y = 0.35 * sin(_t * 0.4 + ph * 2.0)
	var dh := dealer_parts.get("head") as Node3D
	if dh:
		var target := 0.0
		if _turn >= 0 and _turn < SEATS and (st == St.NPC or st == St.PLAYER):
			var d := seat_dir(_turn)
			target = clampf(-atan2(d.x, d.z), -1.0, 1.0)
		else:
			target = 0.4 * sin(_t * 0.5)
		dh.rotation.y = lerpf(dh.rotation.y, target, 0.08)
