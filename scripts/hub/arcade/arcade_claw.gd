extends Node3D
## Claw-O-Matic: a glass box full of plush prizes with a real claw on a
## gantry (front faces local +Z). Insert 10 Credits at the coin slot (click
## or Enter), steer the claw with arrows / WASD, Space drops it. The claw
## descends onto the nearest plush, closes, and the machine rolls the
## printed odds (ArcadeLogic.claw_roll): a win carries the plush to the chute
## and out of the prize door; a loss lifts it a little and lets it slip.
## Skill never changes the odds and the glass says so.
##
## States: idle -> ready -> drop -> close -> lift -> (carry -> release) -> return -> idle
## phase_log records the states of the current try (tests).

signal grab_done(won: bool, plush: String)

const ArcadeLogic := preload("res://scripts/hub/arcade/arcade_logic.gd")
const ArcadeArt := preload("res://scripts/hub/arcade/arcade_art.gd")

const HEAD_TOP := 2.12
const FLOOR_Y := 1.08
const LIMIT := 0.5
const CHUTE := Vector2(-0.45, 0.45)
const MOVE_SPEED := 0.42
const DROP_SPEED := 0.55
const LIFT_SPEED := 0.45
const READY_TIME := 20.0
const OPEN_ANGLE := 0.75
const SHUT_ANGLE := 0.12
const PANEL := Vector3(0.25, 1.08, 0.86)
const COIN_POS := Vector3(0.5, 1.12, 0.86)
const MOVE_KEYS := [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_A, KEY_D, KEY_W, KEY_S]

var hub: Hub
var rng := RandomNumberGenerator.new()
var state: String = "idle"
var phase_log: Array[String] = []
var last_won: bool = false
var last_plush: String = ""
var focused: bool = false
var coin_click: HubClickable
var drop_click: HubClickable
var plushes: Array[Node3D] = []
var claw_pos := Vector3(CHUTE.x, HEAD_TOP, CHUTE.y)   # head position, local
var hold_move: Vector2 = Vector2.ZERO                  # tests

var _keys: Dictionary = {}
var _t: float = 0.0
var _st: float = 0.0
var _ready_left: float = 0.0
var _grip: float = OPEN_ANGLE
var _target: Node3D
var _target_xz: Vector2
var _target_y: float = FLOOR_Y
var _held: Node3D
var _won: bool = false
var _slip_at: float = 0.0
var _falling: Array = []          # [{node, vy, floor}]
var _btn: MeshInstance3D
var _btn_t: float = 0.0
var _stick: Node3D
var _bridge: Node3D
var _carriage: Node3D
var _cable: MeshInstance3D
var _head: Node3D
var _prongs: Array[Node3D] = []
var _timer_lbl: Label3D
var _status_lbl: Label3D
var _slot_mat: StandardMaterial3D
var _slot_flash: float = 0.0
var _refill_t: float = 0.0
var _plush_seq: int = 0
var _flap: Node3D
var _bulb_mats: Array[StandardMaterial3D] = []


func build(p_hub: Hub) -> void:
	hub = p_hub
	rng.randomize()
	var pink := Color(0.78, 0.14, 0.5)
	ArcadeArt.collider(self, Vector3(1.4, 1.0, 1.4), Vector3(0, 0.5, 0))
	# Lacquered base with printed candy art on three sides, kick plate,
	# chrome edge rail.
	ArcadeArt.bbox(self, Vector3(1.4, 1.0, 1.4), Vector3(0, 0.5, 0), ArcadeArt.gloss(pink, 0.25), 0.03)
	var art := ArcadeArt.print_mat(ArcadeArt.claw_side_art(), 0.25, 0.3)
	ArcadeArt.mi(self, ArcadeArt.quad(Vector2(1.3, 0.72)), art, Vector3(0, 0.56, 0.701))
	for sx in [-1.0, 1.0]:
		ArcadeArt.mi(self, ArcadeArt.quad(Vector2(1.3, 0.72)), art, Vector3(sx * 0.701, 0.56, 0), Vector3(0, sx * PI / 2, 0))
	ArcadeArt.bbox(self, Vector3(1.42, 0.12, 1.42), Vector3(0, 0.06, 0), ArcadeArt.brushed(Color(0.35, 0.35, 0.38)), 0.01)
	ArcadeArt.bbox(self, Vector3(1.36, 0.012, 0.012), Vector3(0, 0.006, 0.712), ArcadeArt.glow(Color(1, 0.4, 0.8), 3.0), 0.002)
	for z in [-0.705, 0.705]:
		ArcadeArt.mi(self, ArcadeArt.cyl(0.022, 0.022, 1.44, 12), ArcadeArt.chrome(), Vector3(0, 1.0, z), Vector3(0, 0, PI / 2))
	for x in [-0.705, 0.705]:
		ArcadeArt.mi(self, ArcadeArt.cyl(0.022, 0.022, 1.44, 12), ArcadeArt.chrome(), Vector3(x, 1.0, 0), Vector3(PI / 2, 0, 0))
	ArcadeArt.bbox(self, Vector3(1.38, 0.025, 1.38), Vector3(0, 1.035, 0), ArcadeArt.glow(Color(1, 0.4, 0.8), 1.4), 0.004)
	var floor_m := StandardMaterial3D.new()
	floor_m.albedo_color = Color(0.25, 0.08, 0.22)
	floor_m.roughness = 0.9
	ArcadeArt.bbox(self, Vector3(1.3, 0.04, 1.3), Vector3(0, 1.04, 0), floor_m, 0.005)
	# Glass: four panes in a brushed frame with chrome corner posts.
	var gm := StandardMaterial3D.new()
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = Color(0.75, 0.9, 1.0, 0.06)
	gm.roughness = 0.02
	gm.metallic_specular = 1.0
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	for p in [[Vector3(1.36, 1.25, 0.01), Vector3(0, 1.66, 0.68)], [Vector3(1.36, 1.25, 0.01), Vector3(0, 1.66, -0.68)],
			[Vector3(0.01, 1.25, 1.36), Vector3(0.68, 1.66, 0)], [Vector3(0.01, 1.25, 1.36), Vector3(-0.68, 1.66, 0)]]:
		var g := MeshInstance3D.new()
		var gb := BoxMesh.new()
		gb.size = p[0]
		g.mesh = gb
		g.position = p[1]
		g.material_override = gm
		add_child(g)
	var frame := ArcadeArt.brushed(Color(0.75, 0.76, 0.8))
	for y in [1.06, 2.27]:
		for z in [-0.69, 0.69]:
			ArcadeArt.bbox(self, Vector3(1.4, 0.035, 0.035), Vector3(0, y, z), frame, 0.006)
		for x in [-0.69, 0.69]:
			ArcadeArt.bbox(self, Vector3(0.035, 0.035, 1.4), Vector3(x, y, 0), frame, 0.006)
	for cx in [-0.69, 0.69]:
		for cz in [-0.69, 0.69]:
			ArcadeArt.mi(self, ArcadeArt.cyl(0.028, 0.028, 1.3, 16), ArcadeArt.chrome(), Vector3(cx, 1.66, cz))
			for y2 in [1.04, 2.29]:
				ArcadeArt.mi(self, ArcadeArt.sphere(0.036, 12), ArcadeArt.chrome(), Vector3(cx, y2, cz))
	# Header: lacquered roof box, backlit art, chase bulbs, inner light strips.
	ArcadeArt.bbox(self, Vector3(1.45, 0.35, 1.45), Vector3(0, 2.46, 0), ArcadeArt.gloss(pink.darkened(0.1), 0.2), 0.04)
	var head_art := ArcadeArt.backlit(ArcadeArt.claw_header_art(), 1.4)
	ArcadeArt.mi(self, ArcadeArt.quad(Vector2(1.28, 0.24)), head_art, Vector3(0, 2.46, 0.727))
	ArcadeArt.mi(self, ArcadeArt.quad(Vector2(1.28, 0.24)), head_art, Vector3(0, 2.46, -0.727), Vector3(0, PI, 0))
	for k in 2:
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color(1, 0.95, 0.8)
		bm.emission_enabled = true
		bm.emission = Color(1, 0.9, 0.6)
		bm.emission_energy_multiplier = 2.0
		bm.roughness = 0.1
		_bulb_mats.append(bm)
	var nb := 16
	for i in nb:
		var x := -0.66 + i * 1.32 / float(nb - 1)
		for y3 in [2.315, 2.605]:
			ArcadeArt.mi(self, ArcadeArt.sphere(0.014, 10), _bulb_mats[(i + (1 if y3 > 2.4 else 0)) % 2], Vector3(x, y3, 0.728))
			ArcadeArt.mi(self, ArcadeArt.cyl(0.012, 0.012, 0.01, 10), ArcadeArt.chrome(), Vector3(x, y3, 0.722), Vector3(PI / 2, 0, 0))
	RobotBuilder.add_box(self, Vector3(1.2, 0.02, 0.06), Vector3(0, 2.27, 0.55), Color(1, 0.95, 0.9), true)
	RobotBuilder.add_box(self, Vector3(1.2, 0.02, 0.06), Vector3(0, 2.27, -0.55), Color(1, 0.95, 0.9), true)
	SignKit.on_board(self, Transform3D(Basis(), Vector3(0, 2.46, 0.727)), Vector2(1.28, 0.24), 0.0, "CLAW-O-MATIC",
		{"font_size": 96, "pixel": 0.002, "outline": 14, "outline_color": Color(0.5, 0, 0.3), "name": "HeaderTitle"})
	# Odds plate printed on the front glass (fair odds, always visible).
	var odds := HubFX.text(self, Vector3(0.18, 2.12, 0.69), "%d Cr A TRY\nWIN 1 IN %d  (%d%%)\nWIN PAYS %d Cr + PLUSH\nSAME ODDS EVERY GRAB" % [
		ArcadeLogic.CLAW_COST, int(round(1.0 / ArcadeLogic.CLAW_WIN_CHANCE)), int(round(ArcadeLogic.CLAW_WIN_CHANCE * 100)), ArcadeLogic.CLAW_PAYOUT],
		Color(1, 0.95, 0.6), 30, 0.0019)
	odds.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	odds.position.x = 0.62
	odds.outline_size = 6
	_build_gantry()
	_build_chute()
	_build_panel()
	_build_pile()


func _build_gantry() -> void:
	var steel := ArcadeArt.brushed(Color(0.62, 0.63, 0.67))
	var dark := ArcadeArt.gloss(Color(0.08, 0.08, 0.1), 0.3)
	for x in [-0.62, 0.62]:
		# C-channel rail: web plus two lips.
		ArcadeArt.bbox(self, Vector3(0.012, 0.04, 1.3), Vector3(x + signf(x) * 0.015, 2.22, 0), steel, 0.003)
		for y in [2.202, 2.238]:
			ArcadeArt.bbox(self, Vector3(0.03, 0.006, 1.3), Vector3(x, y, 0), steel, 0.002)
	_bridge = Node3D.new()
	add_child(_bridge)
	ArcadeArt.bbox(_bridge, Vector3(1.22, 0.03, 0.05), Vector3(0, 2.2, 0), steel, 0.006)
	ArcadeArt.bbox(_bridge, Vector3(1.22, 0.008, 0.012), Vector3(0, 2.218, 0.022), ArcadeArt.chrome(), 0.002)
	for x2 in [-0.6, 0.6]:
		ArcadeArt.bbox(_bridge, Vector3(0.05, 0.05, 0.09), Vector3(x2, 2.215, 0), dark, 0.008)
		for z2 in [-0.03, 0.03]:
			ArcadeArt.mi(_bridge, ArcadeArt.cyl(0.012, 0.012, 0.012, 12), ArcadeArt.chrome(), Vector3(x2 + signf(x2) * 0.025, 2.22, z2), Vector3(0, 0, PI / 2))
	_carriage = Node3D.new()
	add_child(_carriage)
	ArcadeArt.bbox(_carriage, Vector3(0.11, 0.06, 0.11), Vector3.ZERO, dark, 0.01)
	ArcadeArt.mi(_carriage, ArcadeArt.cyl(0.026, 0.026, 0.08, 16), steel, Vector3(0.0, 0.035, -0.02), Vector3(0, 0, PI / 2))
	ArcadeArt.mi(_carriage, ArcadeArt.cyl(0.02, 0.02, 0.03, 16), ArcadeArt.chrome(), Vector3(0, -0.035, 0))
	ArcadeArt.mi(_carriage, ArcadeArt.sphere(0.006, 8), ArcadeArt.glow(Color(0.3, 1, 0.5), 3.0), Vector3(0.045, 0.0, 0.056))
	for sx in [-0.05, 0.05]:
		ArcadeArt.mi(_carriage, ArcadeArt.cyl(0.01, 0.01, 0.012, 10), ArcadeArt.chrome(), Vector3(sx, 0.01, 0.055), Vector3(PI / 2, 0, 0))
	_cable = ArcadeArt.mi(self, ArcadeArt.cyl(0.005, 0.005, 1.0, 8), ArcadeArt.chrome(), Vector3.ZERO)
	_head = Node3D.new()
	_head.scale = Vector3.ONE * 1.7
	add_child(_head)
	var ch := ArcadeArt.chrome()
	ArcadeArt.mi(_head, ArcadeArt.cyl(0.012, 0.042, 0.03, 20), ch, Vector3(0, 0.065, 0))
	ArcadeArt.mi(_head, ArcadeArt.cyl(0.045, 0.045, 0.05, 24), ArcadeArt.gloss(Color(0.85, 0.15, 0.5), 0.15), Vector3(0, 0.025, 0))
	ArcadeArt.mi(_head, ArcadeArt.torus(0.04, 0.05, 24, 8), ch, Vector3(0, 0.05, 0))
	ArcadeArt.mi(_head, ArcadeArt.torus(0.04, 0.05, 24, 8), ch, Vector3(0, 0.0, 0))
	ArcadeArt.mi(_head, ArcadeArt.sphere(0.02, 12), ArcadeArt.glow(Color(1, 0.3, 0.7), 2.5), Vector3(0, -0.015, 0))
	var rubber := ArcadeArt.gloss(Color(0.05, 0.05, 0.06), 0.6)
	for k in 3:
		var pivot := Node3D.new()
		pivot.rotation.y = k * TAU / 3.0
		_head.add_child(pivot)
		var hinge := Node3D.new()
		hinge.position = Vector3(0, -0.01, 0.04)
		pivot.add_child(hinge)
		ArcadeArt.mi(hinge, ArcadeArt.cyl(0.007, 0.007, 0.026, 10), ch, Vector3.ZERO, Vector3(0, 0, PI / 2))
		ArcadeArt.bbox(hinge, Vector3(0.016, 0.11, 0.011), Vector3(0, -0.055, 0), ch, 0.003)
		ArcadeArt.mi(hinge, ArcadeArt.sphere(0.011, 10), ArcadeArt.brushed(), Vector3(0, -0.11, 0))
		var finger := Node3D.new()
		finger.position = Vector3(0, -0.11, 0)
		finger.rotation.x = -0.6
		hinge.add_child(finger)
		ArcadeArt.bbox(finger, Vector3(0.014, 0.055, 0.01), Vector3(0, -0.028, 0), ch, 0.003)
		ArcadeArt.mi(finger, ArcadeArt.sphere(0.009, 10), rubber, Vector3(0, -0.058, -0.002))
		_prongs.append(hinge)


func _build_chute() -> void:
	var c := Vector3(CHUTE.x, 1.06, CHUTE.y)
	var acrylic := StandardMaterial3D.new()
	acrylic.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	acrylic.albedo_color = Color(0.9, 0.95, 1.0, 0.22)
	acrylic.roughness = 0.05
	acrylic.metallic_specular = 1.0
	acrylic.rim_enabled = true
	acrylic.rim = 0.5
	acrylic.cull_mode = BaseMaterial3D.CULL_DISABLED
	ArcadeArt.bbox(self, Vector3(0.3, 0.2, 0.012), c + Vector3(0, 0.1, -0.15), acrylic, 0.003)
	ArcadeArt.bbox(self, Vector3(0.012, 0.2, 0.3), c + Vector3(0.15, 0.1, 0), acrylic, 0.003)
	ArcadeArt.bbox(self, Vector3(0.26, 0.01, 0.26), c, ArcadeArt.gloss(Color(0.01, 0.01, 0.015)), 0.0)
	var edge := ArcadeArt.glow(Color(1, 0.85, 0.2), 2.2)
	ArcadeArt.mi(self, ArcadeArt.cyl(0.008, 0.008, 0.3, 8), edge, c + Vector3(0, 0.2, -0.15), Vector3(0, 0, PI / 2))
	ArcadeArt.mi(self, ArcadeArt.cyl(0.008, 0.008, 0.3, 8), edge, c + Vector3(0.15, 0.2, 0), Vector3(PI / 2, 0, 0))
	ArcadeArt.mi(self, ArcadeArt.cyl(0.008, 0.008, 0.2, 8), edge, c + Vector3(0.15, 0.1, -0.15))
	# Funnel lip into the hole.
	ArcadeArt.mi(self, ArcadeArt.torus(0.11, 0.13, 4, 6), ArcadeArt.chrome(), c + Vector3(0, 0.006, 0), Vector3(0, PI / 4, 0))
	# Prize door on the front: chrome frame, smoked flap on a hinge.
	ArcadeArt.bbox(self, Vector3(0.34, 0.28, 0.02), Vector3(CHUTE.x, 0.32, 0.705), ArcadeArt.chrome(), 0.008)
	ArcadeArt.bbox(self, Vector3(0.3, 0.24, 0.02), Vector3(CHUTE.x, 0.32, 0.71), ArcadeArt.gloss(Color(0.02, 0.01, 0.02)), 0.004)
	_flap = Node3D.new()
	_flap.position = Vector3(CHUTE.x, 0.44, 0.722)
	add_child(_flap)
	var smoke := StandardMaterial3D.new()
	smoke.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke.albedo_color = Color(0.2, 0.05, 0.15, 0.75)
	smoke.roughness = 0.08
	smoke.metallic_specular = 1.0
	ArcadeArt.bbox(_flap, Vector3(0.28, 0.22, 0.008), Vector3(0, -0.115, 0), smoke, 0.003)
	ArcadeArt.mi(_flap, ArcadeArt.cyl(0.007, 0.007, 0.3, 10), ArcadeArt.chrome(), Vector3.ZERO, Vector3(0, 0, PI / 2))
	var push := HubFX.text(_flap, Vector3(0, -0.12, 0.006), "PUSH", Color(1, 0.8, 0.9), 22, 0.0016)
	push.outline_size = 0
	ArcadeArt.bbox(self, Vector3(0.3, 0.02, 0.02), Vector3(CHUTE.x, 0.485, 0.715), ArcadeArt.glow(Color(1, 0.85, 0.2), 2.0), 0.004)
	HubFX.text(self, Vector3(CHUTE.x, 0.535, 0.715), "PRIZE", Color(1, 0.9, 0.5), 24, 0.0018)


func _build_panel() -> void:
	ArcadeArt.bbox(self, Vector3(1.2, 0.1, 0.3), Vector3(0.1, 1.03, 0.84), ArcadeArt.gloss(Color(0.22, 0.05, 0.18), 0.25), 0.015)
	ArcadeArt.mi(self, ArcadeArt.quad(Vector2(1.17, 0.27)), ArcadeArt.print_mat(ArcadeArt.claw_panel_art(), 0.2, 0.2), Vector3(0.1, 1.0805, 0.84), Vector3(-PI / 2, 0, 0))
	RobotBuilder.add_box(self, Vector3(1.2, 0.02, 0.02), Vector3(0.1, 0.98, 0.995), Color(1, 0.4, 0.8), true)
	for sx in [-0.47, 0.67]:
		for sz in [0.72, 0.96]:
			ArcadeArt.mi(self, ArcadeArt.cyl(0.006, 0.006, 0.004, 8), ArcadeArt.chrome(), Vector3(sx, 1.081, sz))
	# Stick: plate, dust boot, chrome shaft, glossy yellow ball.
	var sp := PANEL + Vector3(-0.2, 0, 0)
	ArcadeArt.bbox(self, Vector3(0.1, 0.006, 0.1), sp + Vector3(0, 0.003, 0), ArcadeArt.brushed(Color(0.45, 0.45, 0.5)), 0.003)
	ArcadeArt.mi(self, ArcadeArt.torus(0.022, 0.034, 24, 8), ArcadeArt.gloss(Color(0.02, 0.02, 0.025), 0.5), sp + Vector3(0, 0.008, 0))
	_stick = Node3D.new()
	_stick.position = sp
	add_child(_stick)
	var boot := ArcadeArt.gloss(Color(0.03, 0.03, 0.035), 0.6)
	ArcadeArt.mi(_stick, ArcadeArt.cyl(0.011, 0.025, 0.03, 16), boot, Vector3(0, 0.02, 0))
	ArcadeArt.mi(_stick, ArcadeArt.cyl(0.0085, 0.0085, 0.11, 14), ArcadeArt.chrome(), Vector3(0, 0.07, 0))
	var ball := StandardMaterial3D.new()
	ball.albedo_color = Color(1, 0.82, 0.15)
	ball.roughness = 0.08
	ball.clearcoat_enabled = true
	ball.clearcoat = 1.0
	ball.emission_enabled = true
	ball.emission = Color(1, 0.8, 0.2)
	ball.emission_energy_multiplier = 0.3
	ArcadeArt.mi(_stick, ArcadeArt.sphere(0.034, 24), ball, Vector3(0, 0.13, 0))
	ArcadeArt.mi(_stick, ArcadeArt.torus(0.0085, 0.014, 16, 6), ArcadeArt.chrome(), Vector3(0, 0.1, 0))
	# Big concave drop button in a chrome bezel.
	var bp := PANEL + Vector3(0.05, 0, 0)
	ArcadeArt.mi(self, ArcadeArt.cyl(0.06, 0.062, 0.015, 28), ArcadeArt.gloss(Color(0.03, 0.03, 0.035), 0.3), bp + Vector3(0, 0.005, 0))
	ArcadeArt.mi(self, ArcadeArt.torus(0.05, 0.063, 32, 8), ArcadeArt.chrome(), bp + Vector3(0, 0.013, 0))
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(1, 0.2, 0.3)
	bm.roughness = 0.12
	bm.clearcoat_enabled = true
	bm.clearcoat = 1.0
	bm.emission_enabled = true
	bm.emission = Color(1, 0.2, 0.3)
	bm.emission_energy_multiplier = 0.7
	_btn = ArcadeArt.mi(self, ArcadeArt.cyl(0.047, 0.048, 0.035, 28), bm, bp + Vector3(0, 0.022, 0))
	var dish := bm.duplicate() as StandardMaterial3D
	dish.albedo_color = Color(0.7, 0.1, 0.18)
	dish.emission = Color(0.7, 0.1, 0.18)
	ArcadeArt.mi(_btn, ArcadeArt.cyl(0.037, 0.034, 0.004, 28), dish, Vector3(0, 0.0175, 0))
	var lip := bm.duplicate() as StandardMaterial3D
	lip.albedo_color = Color(1, 0.55, 0.6)
	ArcadeArt.mi(_btn, ArcadeArt.torus(0.037, 0.045, 28, 6), lip, Vector3(0, 0.0175, 0))
	var dl := HubFX.text(self, PANEL + Vector3(0.05, 0.002, 0.1), "DROP", Color(1, 1, 1), 20, 0.0016)
	dl.rotation.x = -PI / 2
	dl.position.y = PANEL.y + 0.003
	drop_click = HubClickable.make(self, Vector3(0.14, 0.08, 0.14), PANEL + Vector3(0.05, 0.03, 0), "Drop the claw  (Space)", func(_b: int, _p: Vector3) -> void: drop())
	drop_click.highlight = _btn
	# Countdown display in a chrome bezel.
	ArcadeArt.bbox(self, Vector3(0.19, 0.095, 0.012), Vector3(-0.45, 1.15, 0.99), ArcadeArt.chrome(), 0.004)
	ArcadeArt.bbox(self, Vector3(0.16, 0.07, 0.012), Vector3(-0.45, 1.15, 0.995), ArcadeArt.gloss(Color(0.05, 0.0, 0.0), 0.08), 0.002)
	_timer_lbl = HubFX.text(self, Vector3(-0.45, 1.15, 1.002), "--", Color(1, 0.25, 0.15), 40, 0.0014)
	_timer_lbl.outline_size = 0
	_status_lbl = HubFX.text(self, Vector3(0.0, 1.21, 0.7), "INSERT %d Cr" % ArcadeLogic.CLAW_COST, Color(0.7, 1.0, 1.0), 28, 0.0018)
	# Coin acceptor.
	ArcadeArt.bbox(self, Vector3(0.12, 0.14, 0.1), COIN_POS, ArcadeArt.brushed(Color(0.62, 0.62, 0.66)), 0.012)
	ArcadeArt.bbox(self, Vector3(0.095, 0.11, 0.006), COIN_POS + Vector3(0, 0, 0.051), ArcadeArt.gloss(Color(0.04, 0.04, 0.05), 0.2), 0.003)
	ArcadeArt.bbox(self, Vector3(0.03, 0.07, 0.004), COIN_POS + Vector3(0, 0.01, 0.054), ArcadeArt.chrome(), 0.0015)
	var slot := RobotBuilder.add_box(self, Vector3(0.012, 0.055, 0.008), COIN_POS + Vector3(0, 0.01, 0.055), Color(1, 0.55, 0.1), true)
	_slot_mat = slot.material_override as StandardMaterial3D
	ArcadeArt.mi(self, ArcadeArt.cyl(0.008, 0.008, 0.008, 14), ArcadeArt.chrome(), COIN_POS + Vector3(0.03, -0.035, 0.055), Vector3(PI / 2, 0, 0))
	HubFX.text(self, COIN_POS + Vector3(0, 0.1, 0.03), "%d Cr" % ArcadeLogic.CLAW_COST, HubUI.ACCENT, 26, 0.0016).outline_size = 4
	coin_click = HubClickable.make(self, Vector3(0.16, 0.18, 0.14), COIN_POS, "Coin slot: %d Credits a try  (Enter)" % ArcadeLogic.CLAW_COST, func(_b: int, _p: Vector3) -> void: insert_coin())
	coin_click.highlight = slot


# ------------------------------------------------------------- plush
func _build_pile() -> void:
	var prng := RandomNumberGenerator.new()
	prng.seed = 77
	_build_filler(prng)
	var spots: Array[Vector3] = []
	for gx in 5:
		for gz in 4:
			var p := Vector3(-0.44 + gx * 0.22, FLOOR_Y + 0.08, -0.44 + gz * 0.24)
			if p.x < -0.25 and p.z > 0.2:
				continue
			p += Vector3(prng.randf_range(-0.04, 0.04), prng.randf_range(0.0, 0.05), prng.randf_range(-0.04, 0.04))
			spots.append(p)
	for p in spots:
		_spawn_plush(p, prng.randi())


## A bed of small soft balls under the prizes (one MultiMesh, decorative).
func _build_filler(prng: RandomNumberGenerator) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = ArcadeArt.sphere(0.05, 12)
	var xs: Array[Transform3D] = []
	var cs: Array[Color] = []
	for i in 170:
		var p := Vector3(prng.randf_range(-0.6, 0.6), FLOOR_Y + prng.randf_range(-0.01, 0.03), prng.randf_range(-0.6, 0.6))
		if p.x < -0.27 and p.z > 0.27:
			continue
		var s := prng.randf_range(0.7, 1.15)
		xs.append(Transform3D(Basis.from_euler(Vector3(prng.randf() * TAU, prng.randf() * TAU, 0)).scaled(Vector3(s, s * 0.8, s)), p))
		cs.append(Color.from_hsv(prng.randf(), prng.randf_range(0.35, 0.6), prng.randf_range(0.8, 1.0)))
	mm.instance_count = xs.size()
	for i in xs.size():
		mm.set_instance_transform(i, xs[i])
		mm.set_instance_color(i, cs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var m := (ArcadeArt.plush(Color(1, 1, 1)).duplicate()) as StandardMaterial3D
	m.vertex_color_use_as_albedo = true
	mmi.material_override = m
	mmi.name = "PlushFiller"
	add_child(mmi)


func _spawn_plush(p: Vector3, seed_value: int) -> Node3D:
	var kind := absi(seed_value) % ArcadeLogic.CLAW_PLUSHES.size()
	var n := make_plush(kind, Color.from_hsv(fmod(float(absi(seed_value) % 1000) / 1000.0, 1.0), 0.55, 1.0))
	n.position = p
	n.rotation.y = float(absi(seed_value) % 628) / 100.0
	n.name = "Plush%d" % _plush_seq
	_plush_seq += 1
	add_child(n)
	plushes.append(n)
	return n


## A stitched plush toy. kind: 0 bunny, 1 bear, 2 octo, 3 cat. Fabric
## material with fuzz rim light, seams, glossy button eyes, muzzle, paws.
static func make_plush(kind: int, col: Color) -> Node3D:
	var n := Node3D.new()
	n.set_meta("plush", ArcadeLogic.CLAW_PLUSHES[kind % ArcadeLogic.CLAW_PLUSHES.size()])
	var fab := ArcadeArt.plush(col)
	var light := ArcadeArt.plush(col.lightened(0.5))
	var dark := ArcadeArt.plush(col.darkened(0.3))
	var thread := ArcadeArt.plush(col.darkened(0.55))
	var eye := ArcadeArt.gloss(Color(0.02, 0.02, 0.03), 0.05)
	var k4 := kind % 4
	# Body (squashed), belly patch, centre seam.
	ArcadeArt.mi(n, ArcadeArt.sphere(0.075, 16), fab, Vector3.ZERO, Vector3.ZERO, Vector3(1.0, 0.92, 0.95))
	ArcadeArt.mi(n, ArcadeArt.sphere(0.05, 12), light, Vector3(0, -0.008, 0.042), Vector3.ZERO, Vector3(1.0, 1.05, 0.5))
	ArcadeArt.mi(n, ArcadeArt.torus(0.0705, 0.0745, 24, 4), thread, Vector3.ZERO, Vector3(0, 0, PI / 2), Vector3(1.0, 0.92, 0.95))
	# Head with seam, muzzle, nose, button eyes with highlights.
	var hy := 0.1
	ArcadeArt.mi(n, ArcadeArt.sphere(0.058, 16), fab, Vector3(0, hy, 0.005))
	ArcadeArt.mi(n, ArcadeArt.torus(0.055, 0.0585, 24, 4), thread, Vector3(0, hy, 0.005), Vector3(0, 0, PI / 2))
	if k4 != 2:
		ArcadeArt.mi(n, ArcadeArt.sphere(0.024, 12), light, Vector3(0, hy - 0.016, 0.05), Vector3.ZERO, Vector3(1.3, 0.85, 0.75))
		ArcadeArt.mi(n, ArcadeArt.sphere(0.008, 8), eye, Vector3(0, hy - 0.008, 0.068), Vector3.ZERO, Vector3(1.3, 0.9, 0.8))
	for sx in [-0.022, 0.022]:
		ArcadeArt.mi(n, ArcadeArt.sphere(0.0105, 10), eye, Vector3(sx, hy + 0.012, 0.05))
		ArcadeArt.mi(n, ArcadeArt.sphere(0.0032, 6), ArcadeArt.glow(Color(1, 1, 1), 1.5), Vector3(sx + 0.003, hy + 0.017, 0.059))
	# Paws (not on the octo).
	if k4 != 2:
		for sx in [-1.0, 1.0]:
			ArcadeArt.mi(n, ArcadeArt.sphere(0.026, 10), fab, Vector3(sx * 0.068, 0.0, 0.02), Vector3(0, 0, sx * 0.5), Vector3(0.8, 1.35, 0.8))
			ArcadeArt.mi(n, ArcadeArt.sphere(0.028, 10), dark, Vector3(sx * 0.036, -0.062, 0.03), Vector3.ZERO, Vector3(1.0, 0.7, 1.3))
			ArcadeArt.mi(n, ArcadeArt.sphere(0.016, 8), light, Vector3(sx * 0.036, -0.066, 0.064), Vector3.ZERO, Vector3(1.0, 0.8, 0.4))
	match k4:
		0:
			var cap := CapsuleMesh.new()
			cap.radius = 0.017
			cap.height = 0.11
			cap.radial_segments = 12
			cap.rings = 4
			for sx in [-1.0, 1.0]:
				var ear := ArcadeArt.mi(n, cap, fab, Vector3(sx * 0.024, hy + 0.09, -0.005), Vector3(0, 0, -sx * 0.22), Vector3(1.0, 1.0, 0.55))
				ArcadeArt.mi(ear, cap, ArcadeArt.plush(Color(1, 0.7, 0.8)), Vector3(0, 0.005, 0.008), Vector3.ZERO, Vector3(0.55, 0.8, 0.5))
		1:
			for sx in [-0.042, 0.042]:
				ArcadeArt.mi(n, ArcadeArt.sphere(0.023, 12), dark, Vector3(sx, hy + 0.04, -0.005), Vector3.ZERO, Vector3(1, 1, 0.6))
				ArcadeArt.mi(n, ArcadeArt.sphere(0.013, 10), light, Vector3(sx, hy + 0.04, 0.006), Vector3.ZERO, Vector3(1, 1, 0.4))
			# Little tank-tread belt.
			ArcadeArt.mi(n, ArcadeArt.torus(0.071, 0.079, 24, 4), ArcadeArt.plush(Color(0.25, 0.25, 0.28)), Vector3(0, -0.02, 0), Vector3.ZERO, Vector3(1.0, 1.0, 0.95))
		2:
			var cap2 := CapsuleMesh.new()
			cap2.radius = 0.016
			cap2.height = 0.09
			cap2.radial_segments = 10
			cap2.rings = 3
			for k in 6:
				var a := k * TAU / 6.0 + 0.3
				ArcadeArt.mi(n, cap2, dark if k % 2 == 0 else fab, Vector3(cos(a) * 0.058, -0.06, sin(a) * 0.058), Vector3(sin(a) * 0.9, 0, -cos(a) * 0.9))
			ArcadeArt.mi(n, ArcadeArt.cyl(0.003, 0.003, 0.05, 6), ArcadeArt.chrome(), Vector3(0, hy + 0.075, 0))
			ArcadeArt.mi(n, ArcadeArt.sphere(0.013, 10), ArcadeArt.glow(Color(0.4, 1, 1), 2.5), Vector3(0, hy + 0.105, 0))
		_:
			for sx in [-1.0, 1.0]:
				var e := MeshInstance3D.new()
				var pm := PrismMesh.new()
				pm.size = Vector3(0.04, 0.045, 0.018)
				e.mesh = pm
				e.position = Vector3(sx * 0.03, hy + 0.055, 0)
				e.rotation.z = -sx * 0.25
				e.material_override = fab
				n.add_child(e)
				var ei := MeshInstance3D.new()
				var pm2 := PrismMesh.new()
				pm2.size = Vector3(0.022, 0.026, 0.01)
				ei.mesh = pm2
				ei.position = Vector3(0, -0.006, 0.006)
				ei.material_override = ArcadeArt.plush(Color(1, 0.7, 0.8))
				e.add_child(ei)
			# Curled tail and sleepy stitched eyelids.
			ArcadeArt.mi(n, ArcadeArt.torus(0.03, 0.045, 16, 6), dark, Vector3(0, -0.02, -0.075), Vector3(0, PI / 2, 0.4), Vector3(1, 1, 0.5))
			for sx in [-0.022, 0.022]:
				ArcadeArt.mi(n, ArcadeArt.sphere(0.012, 8, true), fab, Vector3(sx, hy + 0.013, 0.051), Vector3(0.3, 0, 0))
	return n


func _nearest_plush(xz: Vector2) -> Node3D:
	var best: Node3D = null
	var bd := INF
	for p in plushes:
		if not is_instance_valid(p):
			continue
		var d := Vector2(p.position.x, p.position.z).distance_to(xz)
		if d < bd:
			bd = d
			best = p
	return best


# ------------------------------------------------------------ actions
func insert_coin() -> bool:
	if state != "idle":
		_status("ONE TRY AT A TIME")
		return false
	if not ArcadeLogic.claw_charge():
		_slot_flash = 0.8
		_status("NOT ENOUGH CREDITS")
		if hub:
			hub.announce("Not enough Credits  (%d Cr a try)" % ArcadeLogic.CLAW_COST, 2.0, HubUI.BAD)
		return false
	phase_log.clear()
	_set_state("ready")
	_ready_left = READY_TIME
	_status("MOVE THE CLAW  -  SPACE TO DROP")
	_drop_coin()
	return true


func drop() -> bool:
	_btn_t = 0.15
	if state != "ready":
		if state == "idle":
			_status("INSERT %d Cr" % ArcadeLogic.CLAW_COST)
		return false
	_target = _nearest_plush(Vector2(claw_pos.x, claw_pos.z))
	if _target:
		_target_xz = Vector2(_target.position.x, _target.position.z)
		_target_y = _target.position.y + 0.23
	else:
		_target_xz = Vector2(claw_pos.x, claw_pos.z)
		_target_y = FLOOR_Y + 0.23
	_set_state("drop")
	_status("")
	_timer_lbl.text = "--"
	return true


func key(keycode: int, pressed: bool) -> bool:
	if keycode in MOVE_KEYS:
		_keys[keycode] = pressed
		return true
	if not pressed:
		return keycode == KEY_SPACE or keycode == KEY_ENTER or keycode == KEY_KP_ENTER
	if keycode == KEY_SPACE:
		drop()
		return true
	if keycode == KEY_ENTER or keycode == KEY_KP_ENTER:
		insert_coin()
		return true
	return false


func set_focused(f: bool) -> void:
	focused = f
	_keys.clear()
	hold_move = Vector2.ZERO
	# Walking away with a paid try: the claw drops where it is.
	if not f and state == "ready":
		drop()


func view() -> Transform3D:
	return Hub.view(to_global(Vector3(0.05, 1.92, 2.15)), to_global(Vector3(0.05, 1.5, 0.0)))


func move_input() -> Vector2:
	var v := hold_move
	if _keys.get(KEY_LEFT, false) or _keys.get(KEY_A, false):
		v.x -= 1
	if _keys.get(KEY_RIGHT, false) or _keys.get(KEY_D, false):
		v.x += 1
	if _keys.get(KEY_UP, false) or _keys.get(KEY_W, false):
		v.y -= 1
	if _keys.get(KEY_DOWN, false) or _keys.get(KEY_S, false):
		v.y += 1
	return v.limit_length(1.0)


func _status(s: String) -> void:
	if _status_lbl:
		_status_lbl.text = s


func _set_state(s: String) -> void:
	state = s
	_st = 0.0
	if s != "idle":
		phase_log.append(s)


func _drop_coin() -> void:
	var c := RobotBuilder.add_cylinder(self, 0.016, 0.004, COIN_POS + Vector3(0, 0.18, 0.07), Vector3(PI / 2, 0, 0), Color(1, 0.8, 0.3))
	var tw := c.create_tween()
	tw.tween_property(c, "position", COIN_POS + Vector3(0, 0.01, 0.06), 0.3).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(c.queue_free)


# ----------------------------------------------------------- per frame
func step(dt: float) -> void:
	_t += dt
	_st += dt
	var mv := Vector2.ZERO
	match state:
		"idle":
			if not focused:
				# Attract: the claw drifts lazily around the box.
				var want := Vector3(sin(_t * 0.5) * 0.35, HEAD_TOP, cos(_t * 0.37) * 0.35)
				claw_pos = claw_pos.lerp(want, minf(1.0, dt * 0.8))
			_timer_lbl.text = "--"
		"ready":
			mv = move_input()
			claw_pos.x = clampf(claw_pos.x + mv.x * MOVE_SPEED * dt, -LIMIT, LIMIT)
			claw_pos.z = clampf(claw_pos.z + mv.y * MOVE_SPEED * dt, -LIMIT, LIMIT)
			_ready_left -= dt
			_timer_lbl.text = "%02d" % int(ceil(maxf(0.0, _ready_left)))
			if _ready_left <= 0.0:
				drop()
		"drop":
			var xz := Vector2(claw_pos.x, claw_pos.z).move_toward(_target_xz, 0.25 * dt)
			claw_pos.x = xz.x
			claw_pos.z = xz.y
			claw_pos.y = maxf(_target_y, claw_pos.y - DROP_SPEED * dt)
			if claw_pos.y <= _target_y + 0.0001 and xz.distance_to(_target_xz) < 0.005:
				_set_state("close")
		"close":
			_grip = lerpf(OPEN_ANGLE, SHUT_ANGLE, clampf(_st / 0.5, 0.0, 1.0))
			if _st >= 0.55:
				_won = ArcadeLogic.claw_roll(rng)
				_held = _target
				if _held:
					plushes.erase(_held)
				if _won:
					# The Credits were paid by the roll; grant the plush now too, so
					# leaving (or the hub closing) mid-carry can't lose it.
					_grant_plush()
				_slip_at = HEAD_TOP if _won else claw_pos.y + rng.randf_range(0.18, 0.4)
				_set_state("lift")
		"lift":
			claw_pos.y = minf(HEAD_TOP, claw_pos.y + LIFT_SPEED * dt)
			if not _won and _held and claw_pos.y >= _slip_at:
				_slip()
			if claw_pos.y >= HEAD_TOP - 0.0005:
				if _won:
					_set_state("carry")
				else:
					if _held:
						_slip()
					_set_state("return")
		"carry":
			var xz2 := Vector2(claw_pos.x, claw_pos.z).move_toward(CHUTE, MOVE_SPEED * dt)
			claw_pos.x = xz2.x
			claw_pos.z = xz2.y
			if xz2.distance_to(CHUTE) < 0.002:
				_set_state("release")
		"release":
			_grip = lerpf(SHUT_ANGLE, OPEN_ANGLE, clampf(_st / 0.35, 0.0, 1.0))
			if _st >= 0.4:
				_release_prize()
				_finish_try(true)
		"return":
			_grip = lerpf(_grip, OPEN_ANGLE, minf(1.0, dt * 6.0))
			var xz3 := Vector2(claw_pos.x, claw_pos.z).move_toward(CHUTE, MOVE_SPEED * dt)
			claw_pos.x = xz3.x
			claw_pos.z = xz3.y
			if xz3.distance_to(CHUTE) < 0.002:
				_finish_try(false)
	if state != "close" and state != "release" and state != "return":
		_grip = lerpf(_grip, SHUT_ANGLE if (state == "lift" or state == "carry") and _held else OPEN_ANGLE, minf(1.0, dt * 8.0))
	_update_rig(mv, dt)
	_step_falling(dt)
	if _bulb_mats.size() == 2:
		var on := int(_t * (6.0 if state != "idle" else 2.5)) % 2
		_bulb_mats[on].emission_energy_multiplier = 3.0
		_bulb_mats[1 - on].emission_energy_multiplier = 0.4
	_btn_t = maxf(0.0, _btn_t - dt)
	if _btn:
		_btn.position.y = PANEL.y + 0.022 - (0.012 if _btn_t > 0.0 else 0.0)
	if _slot_mat:
		_slot_flash = maxf(0.0, _slot_flash - dt)
		_slot_mat.emission = Color(1, 0.1, 0.1) if _slot_flash > 0.0 and fmod(_slot_flash, 0.2) > 0.1 else Color(1, 0.55, 0.1)
	# Keep the box stocked.
	if plushes.size() < 14:
		_refill_t += dt
		if _refill_t > 8.0 and state == "idle":
			_refill_t = 0.0
			var p := _spawn_plush(Vector3(rng.randf_range(0.0, 0.45), FLOOR_Y + 0.5, rng.randf_range(-0.45, 0.1)), rng.randi())
			_falling.append({"node": p, "vy": 0.0, "floor": FLOOR_Y + 0.08 + rng.randf_range(0.0, 0.05)})


func _update_rig(mv: Vector2, dt: float) -> void:
	_bridge.position.z = claw_pos.z
	_carriage.position = Vector3(claw_pos.x, 2.18, claw_pos.z)
	var top := 2.15
	var len := maxf(0.02, top - (claw_pos.y + 0.05))
	_cable.scale = Vector3(1, len, 1)
	_cable.position = Vector3(claw_pos.x, top - len / 2.0, claw_pos.z)
	_head.position = claw_pos
	# A little sway while moving.
	_head.rotation.x = lerpf(_head.rotation.x, mv.y * 0.12, minf(1.0, dt * 4.0))
	_head.rotation.z = lerpf(_head.rotation.z, -mv.x * 0.12, minf(1.0, dt * 4.0))
	for h in _prongs:
		h.rotation.x = _grip
	if _held and (state == "lift" or state == "carry" or state == "release" and _st < 0.2):
		_held.position = claw_pos + Vector3(0, -0.23, 0)
	if _stick:
		_stick.rotation = _stick.rotation.lerp(Vector3(mv.y * 0.38, 0, -mv.x * 0.38), minf(1.0, dt * 18.0))


func _slip() -> void:
	if _held == null:
		return
	plushes.append(_held)
	_falling.append({"node": _held, "vy": 0.0, "floor": _target_y - 0.23})
	_held = null
	_status("SO CLOSE...")
	if hub and focused:
		hub.announce("It slipped!  (%d%% each grab)" % int(round(ArcadeLogic.CLAW_WIN_CHANCE * 100)), 2.0, Color(1, 0.6, 0.8))


func _step_falling(dt: float) -> void:
	for f in _falling.duplicate():
		var d: Dictionary = f
		var n: Node3D = d["node"]
		if not is_instance_valid(n):
			_falling.erase(f)
			continue
		d["vy"] = float(d["vy"]) - 6.0 * dt
		n.position.y += float(d["vy"]) * dt
		n.rotation.z += dt * 3.0
		if n.position.y <= float(d["floor"]):
			n.position.y = float(d["floor"])
			n.rotation.z = 0.0
			_falling.erase(f)


var _granted_plush: String = ""


## Adds the held plush to the player's items (once per win).
func _grant_plush(fallback: String = "Mystery Plush") -> void:
	var plush_name := fallback
	if _held:
		plush_name = String(_held.get_meta("plush", plush_name))
	_granted_plush = plush_name
	ArcadeLogic.owned_items().append(plush_name)
	HubState.save_game()


func _release_prize() -> void:
	var plush_name := "Mystery Plush"
	if _held:
		plush_name = String(_held.get_meta("plush", plush_name))
		var n := _held
		_held = null
		# Down the chute, out of the prize door, into your hands.
		var tw := n.create_tween()
		tw.tween_property(n, "position", Vector3(CHUTE.x, 0.95, CHUTE.y), 0.35).set_ease(Tween.EASE_IN)
		tw.tween_callback(func() -> void:
			n.position = Vector3(CHUTE.x, 0.3, 0.72)
			if _flap:
				var ft := _flap.create_tween()
				ft.tween_property(_flap, "rotation:x", -1.0, 0.15)
				ft.tween_property(_flap, "rotation:x", 0.0, 0.45).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT))
		tw.tween_interval(0.35)
		tw.tween_method(func(u: float) -> void:
			if hub == null or not is_instance_valid(n):
				return
			var tgt: Vector3 = hub.focus_cam.global_position if hub.is_focused() else hub.pilot.global_position + Vector3(0, 1.2, 0)
			n.position = Vector3(CHUTE.x, 0.3, 0.72).lerp(to_local(tgt), ease(u, 2.0)) + Vector3(0, sin(u * PI) * 0.4, 0)
			n.scale = Vector3.ONE * (1.0 - u * 0.6), 0.0, 1.0, 0.7)
		tw.tween_callback(n.queue_free)
	if _granted_plush == "":
		_grant_plush(plush_name)
	plush_name = _granted_plush
	_granted_plush = ""
	last_plush = plush_name
	_status("WINNER!")
	if hub:
		hub.announce("GOT ONE!  %s  +%d Credits" % [plush_name, ArcadeLogic.CLAW_PAYOUT], 3.0, HubUI.GOOD)
		HubFX.float_text(self, Vector3(CHUTE.x, 1.5, 0.75), "+%d Cr" % ArcadeLogic.CLAW_PAYOUT, HubUI.ACCENT, 56)


func _finish_try(won: bool) -> void:
	last_won = won
	if not won:
		last_plush = ""
		_status("INSERT %d Cr TO TRY AGAIN" % ArcadeLogic.CLAW_COST)
	_set_state("idle")
	phase_log.append("done")
	grab_done.emit(won, last_plush)
