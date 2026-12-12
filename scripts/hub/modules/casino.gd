extends Node3D
## Lucky Bolt Casino: the west building of the plaza. Cashier cage (Credits
## <-> Chips), two blackjack tables, a roulette table with a spinning 3D
## wheel, four Bolt Bandit slot machines and a bar. All play uses in-game
## Chips only. Player protection: a session HUD (time + net Chips) while
## inside, a summary toast on leaving and a reality check every 30 minutes.
##
## Everything is in the world: the slot machines (CasinoSlotMachine) and the
## cashier window (CasinoCashier) pan the camera onto real 3D objects you
## click; the bartender slides a glass down the bar.

const BlackjackPanel := preload("res://scripts/hub/casino/blackjack_panel.gd")
const RoulettePanel := preload("res://scripts/hub/casino/roulette_panel.gd")

const X0 := -45.6
const X1 := -20.2
const Z0 := -29.6
const Z1 := 3.6
const WALL_H := 5.5
const DOOR_Z := -12.0
const DOOR_W := 4.0
const REALITY_CHECK_SECS := 1800.0
const DRINK_PRICE := 10
const NPC_SLOT_EVERY := Vector2(4.0, 9.0)     # seconds between ambient NPC spins
const DRINK_LINES: Array[String] = [
	"You order a Coolant Sour. It tastes like a radiator's opinion of you.",
	"The bartender slides over a Rusty Nail. It is, legally, a beverage.",
	"An Overclock Fizz! Your visor fogs up and you briefly see in 8K.",
	"\"One Hydraulic Mule, shaken not stirred.\" It is mostly stirred.",
	"You sip a Scrap Spritz. Somewhere a robot weeps with envy.",
	"The house special: Double Bolt Espresso. Your hair stands on end.",
	"A Neon Negroni. It glows faintly. You decide not to ask.",
	"\"On the house? No. Ten Credits.\" Still, it's a good mocktail.",
]

const GOLD := Color(0.95, 0.75, 0.3)
const FELT := Color(0.05, 0.36, 0.18)
const CARPET := Color(0.32, 0.05, 0.1)
const WALL := Color(0.2, 0.07, 0.14)

var hub: Hub
var bj_tables: Array[CasinoBlackjack] = []
var roulette: CasinoRoulette
var slot_machines: Array[CasinoSlots] = []   # logic of each machine (machines[i].logic)
var machines: Array[CasinoSlotMachine] = []
var cashier: CasinoCashier
var bartender: Node3D
var drinks: Array[Node3D] = []           # glasses on the bar
var roulette_history: Array = []
var interactables: Dictionary = {}       # key -> HubInteractable

# session (player protection)
var in_session: bool = false
var session_time: float = 0.0
var session_net: int = 0
var session_hands: int = 0
var _next_check: float = REALITY_CHECK_SECS
var hud_label: Label

# animation
var _t: float = 0.0
var _npcs: Array = []                    # [{parts, root, kind, phase}]
var _walkers: Array = []                 # [{root, parts, path, s, speed}]
var _wheel_pivot: Node3D
var _wheel_speed: float = 0.6
var _bulbs: Array[MeshInstance3D] = []
var _bulb_on: StandardMaterial3D
var _bulb_off: StandardMaterial3D
var _pulse_signs: Array[Label3D] = []
var _chandelier_bulbs: Array[MeshInstance3D] = []
var _slot_npcs: Dictionary = {}          # machine index -> {root, home, aside}
var _npc_slot_t: float = 3.0
var _slot_light: OmniLight3D
var _slot_light_base: float = 2.2
var _flash_t: float = 0.0
var _hud_panel: PanelContainer

func setup(p_hub: Hub) -> void:
	hub = p_hub
	for i in 2:
		bj_tables.append(CasinoBlackjack.new())
	roulette = CasinoRoulette.new()
	_build_shell()
	_build_cashier()
	_build_bar()
	_build_roulette()
	for i in 2:
		_build_blackjack(i, Vector3(-37, 0, -22.0 + i * 20.0))
	_build_slots()
	_build_walkers()
	_build_hud()


# ================================================================ building
func _build_shell() -> void:
	var cx := (X0 + X1) / 2
	var cz := (Z0 + Z1) / 2
	var w := X1 - X0
	var d := Z1 - Z0
	# Floor: carpet with a gold lattice.
	RobotBuilder.add_box(self, Vector3(w, 0.04, d), Vector3(cx, 0.02, cz), CARPET)
	for i in range(1, 8):
		RobotBuilder.add_box(self, Vector3(0.06, 0.045, d - 0.6), Vector3(X0 + i * w / 8.0, 0.025, cz), CARPET.lightened(0.2))
	for i in range(1, 10):
		RobotBuilder.add_box(self, Vector3(w - 0.6, 0.045, 0.06), Vector3(cx, 0.025, Z0 + i * d / 10.0), CARPET.lightened(0.2))
	RobotBuilder.add_box(self, Vector3(3.0, 0.05, DOOR_W), Vector3(X1 - 1.6, 0.03, DOOR_Z), Color(0.12, 0.1, 0.1))  # entrance mat

	# Walls (collision). East wall has a 4 m door gap centred on DOOR_Z.
	Hub.solid_box(self, Vector3(w + 0.4, WALL_H, 0.4), Vector3(cx, WALL_H / 2, Z0), WALL)
	Hub.solid_box(self, Vector3(w + 0.4, WALL_H, 0.4), Vector3(cx, WALL_H / 2, Z1), WALL)
	Hub.solid_box(self, Vector3(0.4, WALL_H, d), Vector3(X0, WALL_H / 2, cz), WALL)
	var n_len := (DOOR_Z - DOOR_W / 2) - Z0
	var s_len := Z1 - (DOOR_Z + DOOR_W / 2)
	Hub.solid_box(self, Vector3(0.4, WALL_H, n_len), Vector3(X1, WALL_H / 2, Z0 + n_len / 2), WALL)
	Hub.solid_box(self, Vector3(0.4, WALL_H, s_len), Vector3(X1, WALL_H / 2, Z1 - s_len / 2), WALL)
	Hub.solid_box(self, Vector3(0.4, WALL_H - 3.6, DOOR_W), Vector3(X1, 3.6 + (WALL_H - 3.6) / 2, DOOR_Z), WALL)
	# Roof (visual only so the camera spring arm never snags on it).
	RobotBuilder.add_box(self, Vector3(w + 0.4, 0.3, d + 0.4), Vector3(cx, 6.05, cz), Color(0.09, 0.05, 0.08))
	RobotBuilder.add_box(self, Vector3(w + 0.4, 0.5, 0.4), Vector3(cx, WALL_H + 0.25, Z0), WALL.darkened(0.3))
	RobotBuilder.add_box(self, Vector3(w + 0.4, 0.5, 0.4), Vector3(cx, WALL_H + 0.25, Z1), WALL.darkened(0.3))
	RobotBuilder.add_box(self, Vector3(0.4, 0.5, d), Vector3(X0, WALL_H + 0.25, cz), WALL.darkened(0.3))
	RobotBuilder.add_box(self, Vector3(0.4, 0.5, d), Vector3(X1, WALL_H + 0.25, cz), WALL.darkened(0.3))

	# Gold trim inside: dado rail and crown moulding.
	for y in [1.0, 5.2]:
		RobotBuilder.add_box(self, Vector3(w - 0.4, 0.08, 0.06), Vector3(cx, y, Z0 + 0.23), GOLD)
		RobotBuilder.add_box(self, Vector3(w - 0.4, 0.08, 0.06), Vector3(cx, y, Z1 - 0.23), GOLD)
		RobotBuilder.add_box(self, Vector3(0.06, 0.08, d - 0.4), Vector3(X0 + 0.23, y, cz), GOLD)
	# Ceiling light panels.
	for gx in [-41.0, -33.0, -25.0]:
		for gz in [-24.0, -12.0, 0.0]:
			RobotBuilder.add_box(self, Vector3(3.0, 0.06, 1.2), Vector3(gx, 5.85, gz), Color(1.0, 0.9, 0.7), true)

	# Facade: a taller east front with the big neon sign over the door.
	var fx := X1 + 0.25
	RobotBuilder.add_box(self, Vector3(0.12, 2.6, 16.0), Vector3(fx, WALL_H + 1.3, DOOR_Z), Color(0.08, 0.03, 0.07))
	var sign := hub.add_sign("LUCKY BOLT CASINO", Vector3(fx + 0.1, 6.9, DOOR_Z), Color(1.0, 0.25, 0.6), 150, self)
	sign.rotation.y = PI / 2
	_pulse_signs.append(sign)
	var sub := hub.add_sign("CHIPS  -  BLACKJACK  -  ROULETTE  -  SLOTS  -  BAR", Vector3(fx + 0.1, 5.85, DOOR_Z), GOLD, 44, self)
	sub.rotation.y = PI / 2
	# Chasing marquee bulbs around the sign.
	_bulb_on = RobotBuilder.make_mat(Color(1.0, 0.85, 0.4), true, 4.0)
	_bulb_off = RobotBuilder.make_mat(Color(0.35, 0.25, 0.12))
	for row_y in [5.3, 7.75]:
		for k in 27:
			var b := RobotBuilder.add_box(self, Vector3(0.12, 0.14, 0.14), Vector3(fx + 0.1, row_y, DOOR_Z - 7.8 + k * 0.6), Color.WHITE)
			_bulbs.append(b)
	# Door frame neon.
	for dz in [-DOOR_W / 2 - 0.1, DOOR_W / 2 + 0.1]:
		RobotBuilder.add_box(self, Vector3(0.1, 3.6, 0.1), Vector3(fx, 1.8, DOOR_Z + dz), Color(1.0, 0.3, 0.7), true)
	RobotBuilder.add_box(self, Vector3(0.1, 0.1, DOOR_W + 0.3), Vector3(fx, 3.62, DOOR_Z), Color(1.0, 0.3, 0.7), true)
	# Neon stripes along the facade.
	for dz in [-12.0, -7.0, 7.0, 12.0]:
		RobotBuilder.add_box(self, Vector3(0.08, 4.6, 0.12), Vector3(fx, 2.6, DOOR_Z + dz), Color(0.4, 0.9, 1.0), true)
	Hub.light(self, Vector3(X1 + 1.6, 4.4, DOOR_Z), Color(1.0, 0.35, 0.7), 2.5, 11)

	# Interior welcome sign above the inside of the door.
	var inner := hub.add_sign("GOOD LUCK, PILOT", Vector3(X1 - 0.3, 4.4, DOOR_Z), GOLD, 56, self)
	inner.rotation.y = -PI / 2
	# Velvet rope posts leading in.
	for pz in [DOOR_Z - 2.4, DOOR_Z + 2.4]:
		for px in [-22.0, -24.0]:
			RobotBuilder.add_cylinder(self, 0.06, 1.0, Vector3(px, 0.5, pz), Vector3.ZERO, GOLD)
		RobotBuilder.add_cylinder(self, 0.035, 2.0, Vector3(-23.0, 0.85, pz), Vector3(0, 0, PI / 2), Color(0.7, 0.05, 0.12))
	# Potted neon palms by the walls.
	for p in [Vector3(-44.4, 0, -28.4), Vector3(-44.4, 0, 2.4), Vector3(-29.0, 0, -28.4)]:
		_palm(p)


func _palm(p: Vector3) -> void:
	RobotBuilder.add_cylinder(self, 0.35, 0.6, p + Vector3(0, 0.3, 0), Vector3.ZERO, GOLD.darkened(0.3))
	RobotBuilder.add_cylinder(self, 0.07, 2.2, p + Vector3(0, 1.6, 0), Vector3.ZERO, Color(0.35, 0.22, 0.1))
	for k in 5:
		var a := k * TAU / 5.0
		RobotBuilder.add_box(self, Vector3(1.1, 0.04, 0.22), p + Vector3(cos(a) * 0.5, 2.65, sin(a) * 0.5), Color(0.2, 1.0, 0.5), true).rotation = Vector3(0, -a, -0.35)


func _npc(pos: Vector3, rot_y: float, seed_value: int, kind: String, look_override: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = rot_y
	add_child(root)
	var look := PilotModel.random_look(seed_value)
	for k in look_override:
		look[k] = look_override[k]
	var parts := PilotModel.build(root, look)
	_npcs.append({"parts": parts, "root": root, "kind": kind, "phase": float(seed_value % 17) * 0.7})
	return root


func _staff_look() -> Dictionary:
	return {"jacket": Color(0.08, 0.08, 0.1), "pants": Color(0.06, 0.06, 0.08), "headset": 0, "visor": GOLD}


func _add_it(key: String, prompt: String, cb: Callable, pos: Vector3, radius: float = 2.0) -> HubInteractable:
	var it := HubInteractable.make(prompt, cb, radius)
	it.position = pos
	add_child(it)
	interactables[key] = it
	return it


func _build_cashier() -> void:
	var cz := -25.0
	var xa := -27.4
	# Cage side wall and counter.
	Hub.solid_box(self, Vector3(0.3, 3.2, absf(cz - Z0)), Vector3(xa, 1.6, (cz + Z0) / 2), Color(0.18, 0.12, 0.08))
	Hub.solid_box(self, Vector3(X1 - xa - 0.2, 1.1, 0.7), Vector3((xa + X1) / 2 - 0.1, 0.55, cz), Color(0.3, 0.18, 0.08))
	RobotBuilder.add_box(self, Vector3(X1 - xa - 0.2, 0.06, 0.8), Vector3((xa + X1) / 2 - 0.1, 1.13, cz), GOLD)
	# Brass bars, leaving the glass teller window (x -24.95 .. -23.05) open.
	var bx := xa + 0.3
	while bx < X1 - 0.3:
		if bx < -25.0 or bx > -23.0:
			RobotBuilder.add_cylinder(self, 0.025, 2.0, Vector3(bx, 2.15, cz - 0.15), Vector3.ZERO, GOLD)
		bx += 0.28
	RobotBuilder.add_box(self, Vector3(X1 - xa - 0.2, 0.1, 0.1), Vector3((xa + X1) / 2 - 0.1, 3.15, cz - 0.15), GOLD)
	# Chip racks behind the counter.
	for k in 6:
		var col := [Color(0.9, 0.1, 0.1), Color(0.1, 0.4, 1.0), Color(0.1, 0.8, 0.3), Color(0.1, 0.1, 0.1), Color(0.9, 0.8, 0.2), Color(0.7, 0.2, 0.9)][k] as Color
		RobotBuilder.add_cylinder(self, 0.12, 0.5, Vector3(-26.6 + k * 0.35, 1.45, -28.9), Vector3.ZERO, col)
	RobotBuilder.add_box(self, Vector3(4.0, 1.0, 0.5), Vector3(-24.5, 0.5, -28.9), Color(0.25, 0.15, 0.08))
	var sign := hub.add_sign("CASHIER", Vector3(-24.0, 3.7, cz - 0.1), Color(0.3, 1.0, 0.6), 80, self)
	_pulse_signs.append(sign)
	hub.add_sign("Chips for Credits  -  cash out (10% fee)", Vector3(-24.0, 3.3, cz - 0.1), Color(0.8, 1.0, 0.9), 26, self)
	var teller := _npc(Vector3(-24.0, 0, -25.95), PI, 4101, "teller", {"jacket": Color(0.1, 0.32, 0.22), "pants": Color(0.06, 0.06, 0.08), "headset": 0, "visor": GOLD})
	cashier = CasinoCashier.make(hub, teller)
	cashier.position = Vector3(-24.0, 0, cz)
	add_child(cashier)
	Hub.light(self, Vector3(-24.0, 4.2, -24.0), Color(1.0, 0.92, 0.78), 1.8, 9)
	_add_it("cashier", "Cashier: buy or cash out Chips", open_cashier, Vector3(-24.0, 0, -23.8), 2.2)


func _build_bar() -> void:
	var bz := 0.8
	Hub.solid_box(self, Vector3(7.0, 1.1, 0.7), Vector3(-25.5, 0.55, bz), Color(0.25, 0.12, 0.06))
	RobotBuilder.add_box(self, Vector3(7.2, 0.07, 0.9), Vector3(-25.5, 1.13, bz), Color(0.1, 0.1, 0.12))
	RobotBuilder.add_box(self, Vector3(7.0, 0.05, 0.05), Vector3(-25.5, 0.25, bz - 0.38), Color(0.3, 0.8, 1.0), true)
	# Back shelves with glowing bottles.
	for sy in [1.4, 2.0, 2.6]:
		RobotBuilder.add_box(self, Vector3(6.4, 0.05, 0.35), Vector3(-25.5, sy, 3.2), Color(0.3, 0.2, 0.1))
		for k in 12:
			var c := Color.from_hsv(fmod(k * 0.13 + sy, 1.0), 0.7, 1.0)
			RobotBuilder.add_cylinder(self, 0.06, 0.3, Vector3(-28.4 + k * 0.52, sy + 0.18, 3.2), Vector3.ZERO, c).material_override = RobotBuilder.make_mat(c, true, 1.2)
	RobotBuilder.add_box(self, Vector3(6.6, 1.8, 0.06), Vector3(-25.5, 2.1, 3.37), Color(0.4, 0.45, 0.55))  # mirror
	for k in 5:
		var sx := -28.4 + k * 1.45
		RobotBuilder.add_cylinder(self, 0.05, 0.75, Vector3(sx, 0.38, bz - 0.9), Vector3.ZERO, GOLD)
		RobotBuilder.add_cylinder(self, 0.24, 0.08, Vector3(sx, 0.78, bz - 0.9), Vector3.ZERO, Color(0.6, 0.05, 0.1))
	var sign := hub.add_sign("BOLT BAR", Vector3(-25.5, 3.7, 3.3), Color(0.3, 0.8, 1.0), 80, self)
	sign.rotation.y = PI
	_pulse_signs.append(sign)
	bartender = _npc(Vector3(-25.5, 0, 2.2), 0.0, 4202, "bartender", {"jacket": Color(0.9, 0.9, 0.85), "headset": 1})
	_npc(Vector3(-27.0, 0, -0.5), PI, 4203, "patron")
	Hub.light(self, Vector3(-25.5, 3.6, 0.5), Color(0.5, 0.75, 1.0), 1.8, 9)
	_add_it("bar", "Bartender: buy a drink (%d Cr)" % DRINK_PRICE, buy_drink, Vector3(-24.6, 0, -0.3), 2.0)


func _build_roulette() -> void:
	var c := Vector3(-31.0, 0, -12.0)
	Hub.solid_box(self, Vector3(5.0, 0.85, 2.4), c + Vector3(0, 0.425, 0), Color(0.3, 0.15, 0.06))
	RobotBuilder.add_box(self, Vector3(5.1, 0.06, 2.5), c + Vector3(0, 0.88, 0), GOLD)
	RobotBuilder.add_box(self, Vector3(4.9, 0.04, 2.3), c + Vector3(0, 0.92, 0), FELT)
	# Betting layout on the felt: 12 x 3 grid of red/black squares.
	for col in 12:
		for row in 3:
			var n := col * 3 + (3 - row)
			var sq := RobotBuilder.add_box(self, Vector3(0.24, 0.01, 0.42), c + Vector3(-0.9 + col * 0.27, 0.945, -0.6 + row * 0.45), CasinoWheelView.pocket_color(n))
			sq.set_meta("n", n)
	RobotBuilder.add_box(self, Vector3(0.24, 0.01, 1.32), c + Vector3(-1.2, 0.945, -0.15), CasinoWheelView.pocket_color(0))
	# 3D wheel at the west end.
	var bowl := c + Vector3(-1.9, 0.95, 0)
	RobotBuilder.add_cylinder(self, 0.78, 0.18, bowl, Vector3.ZERO, Color(0.35, 0.2, 0.08))
	_wheel_pivot = Node3D.new()
	_wheel_pivot.position = bowl + Vector3(0, 0.1, 0)
	add_child(_wheel_pivot)
	RobotBuilder.add_cylinder(_wheel_pivot, 0.62, 0.04, Vector3.ZERO, Vector3.ZERO, Color(0.15, 0.1, 0.05))
	var step := TAU / CasinoRoulette.WHEEL.size()
	for i in CasinoRoulette.WHEEL.size():
		var a := i * step
		var p := RobotBuilder.add_box(_wheel_pivot, Vector3(0.09, 0.03, 0.2), Vector3(sin(a) * 0.5, 0.03, -cos(a) * 0.5), CasinoWheelView.pocket_color(CasinoRoulette.WHEEL[i]))
		p.rotation.y = -a
	RobotBuilder.add_cylinder(_wheel_pivot, 0.3, 0.08, Vector3(0, 0.04, 0), Vector3.ZERO, Color(0.45, 0.28, 0.1))
	RobotBuilder.add_cylinder(_wheel_pivot, 0.04, 0.25, Vector3(0, 0.15, 0), Vector3.ZERO, GOLD)
	for k in 4:
		RobotBuilder.add_box(_wheel_pivot, Vector3(0.5, 0.03, 0.04), Vector3(0, 0.2, 0), GOLD).rotation.y = k * PI / 4
	# Croupier on the north side, gamblers on the south side.
	_npc(c + Vector3(-0.6, 0, -1.7), PI, 4301, "staff", _staff_look())
	_npc(c + Vector3(-1.4, 0, 1.75), 0.0, 4302, "gambler")
	_npc(c + Vector3(1.6, 0, 1.8), 0.15, 4303, "gambler")
	_npc(c + Vector3(2.9, 0, 0.4), PI / 2 + 0.2, 4304, "gambler")
	var sign := hub.add_sign("ROULETTE", Vector3(c.x, 3.7, c.z), Color(1.0, 0.3, 0.3), 70, self, true)
	_pulse_signs.append(sign)
	_chandelier(c + Vector3(0, 5.3, 0))
	Hub.light(self, c + Vector3(0, 4.6, 0), Color(1.0, 0.8, 0.55), 2.4, 10)
	_add_it("roulette", "Play roulette", open_roulette, c + Vector3(0.0, 0, 1.75), 2.2)


func _chandelier(p: Vector3) -> void:
	RobotBuilder.add_cylinder(self, 0.02, 0.7, p + Vector3(0, 0.35, 0), Vector3.ZERO, GOLD)
	RobotBuilder.add_cylinder(self, 0.8, 0.08, p, Vector3.ZERO, GOLD)
	for k in 8:
		var a := k * TAU / 8.0
		var b := RobotBuilder.add_box(self, Vector3(0.12, 0.22, 0.12), p + Vector3(cos(a) * 0.8, -0.15, sin(a) * 0.8), Color(1.0, 0.9, 0.7), true)
		_chandelier_bulbs.append(b)


func _build_blackjack(i: int, c: Vector3) -> void:
	# Half-round table: dealer on the west, players around the east arc.
	var body := StaticBody3D.new()
	body.position = c
	add_child(body)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 1.7
	cyl.height = 0.9
	cs.shape = cyl
	cs.position = Vector3(0, 0.45, 0)
	body.add_child(cs)
	RobotBuilder.add_cylinder(body, 1.75, 0.08, Vector3(0, 0.86, 0), Vector3.ZERO, GOLD)
	RobotBuilder.add_cylinder(body, 1.62, 0.06, Vector3(0, 0.9, 0), Vector3.ZERO, FELT)
	RobotBuilder.add_cylinder(body, 1.2, 0.82, Vector3(0, 0.41, 0), Vector3.ZERO, Color(0.28, 0.14, 0.06))
	RobotBuilder.add_box(body, Vector3(0.6, 0.12, 0.4), Vector3(-1.2, 0.98, 0), Color(0.1, 0.1, 0.12))  # shoe
	for k in 5:
		var a := -PI / 2.6 + k * (PI / 2.6) / 2.0
		var sp := Vector3(cos(a) * 1.05, 0.935, sin(a) * 1.05)
		RobotBuilder.add_box(body, Vector3(0.22, 0.01, 0.3), sp, Color(0.9, 0.85, 0.6)).rotation.y = -a
		# Stools along the arc.
		var st := Vector3(cos(a) * 2.25, 0, sin(a) * 2.25)
		RobotBuilder.add_cylinder(self, 0.05, 0.7, c + st + Vector3(0, 0.35, 0), Vector3.ZERO, GOLD)
		RobotBuilder.add_cylinder(self, 0.24, 0.08, c + st + Vector3(0, 0.72, 0), Vector3.ZERO, Color(0.6, 0.05, 0.1))
	_npc(c + Vector3(-2.0, 0, 0), -PI / 2, 4400 + i * 10, "dealer", _staff_look())
	_npc(c + Vector3(cos(-0.9) * 2.3, 0, sin(-0.9) * 2.3), PI / 2 + 0.9, 4401 + i * 10, "gambler")
	_npc(c + Vector3(cos(0.9) * 2.3, 0, sin(0.9) * 2.3), PI / 2 - 0.9, 4402 + i * 10, "gambler")
	var sign := hub.add_sign("BLACKJACK %d" % (i + 1), Vector3(c.x, 3.9, c.z), Color(1.0, 0.85, 0.3), 80, self, true)
	_pulse_signs.append(sign)
	hub.add_sign("pays 3 to 2", Vector3(c.x, 3.35, c.z), Color(1.0, 0.95, 0.8), 36, self, true)
	_chandelier(c + Vector3(0, 5.3, 0))
	Hub.light(self, c + Vector3(0, 4.4, 0), Color(1.0, 0.85, 0.55), 2.2, 10)
	_add_it("blackjack_%d" % (i + 1), "Play blackjack (table %d)" % (i + 1), open_blackjack.bind(i), c + Vector3(2.3, 0, 0), 2.2)


func _build_slots() -> void:
	for i in 4:
		var z := -15.6 + i * 2.4
		var mx := X0 + 0.62
		var m := CasinoSlotMachine.make(hub, i + 1)
		m.position = Vector3(mx, 0, z)
		m.rotation.y = PI / 2            # face +X, into the room
		add_child(m)
		machines.append(m)
		slot_machines.append(m.logic)
		m.settled.connect(_on_slot_settled.bind(i))
		# Collision so the pilot can't walk through the cabinet.
		var body := StaticBody3D.new()
		body.position = Vector3(mx - 0.02, 1.0, z)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(0.78, 2.0, 0.84)
		cs.shape = bs
		body.add_child(cs)
		add_child(body)
		# Stool in front of each machine.
		RobotBuilder.add_cylinder(self, 0.05, 0.62, Vector3(mx + 1.0, 0.31, z), Vector3.ZERO, GOLD)
		RobotBuilder.add_cylinder(self, 0.2, 0.08, Vector3(mx + 1.0, 0.64, z), Vector3.ZERO, Color(0.6, 0.05, 0.1))
		_add_it("slots_%d" % (i + 1), "Play Bolt Bandit #%d" % (i + 1), open_slots.bind(i), Vector3(mx + 1.3, 0, z), 1.3)
	var sign := hub.add_sign("BOLT BANDIT", Vector3(X0 + 0.3, 4.0, -12.0), Color(1.0, 0.35, 1.0), 100, self)
	sign.rotation.y = PI / 2
	_pulse_signs.append(sign)
	hub.add_sign("SLOTS", Vector3(X0 + 0.3, 3.3, -12.0), Color(1.0, 0.85, 0.3), 56, self).rotation.y = PI / 2
	# Two regulars at machines 1 and 4. They pull now and then (no Chips
	# change hands) and step aside when the pilot wants that machine.
	for idx in [0, 3]:
		var m := machines[idx]
		var home := m.position + Vector3(0.95, 0, 0)
		var root := _npc(home, PI / 2 + (0.15 if idx == 0 else -0.15), 4501 + idx, "slotter")
		_slot_npcs[idx] = {"root": root, "home": home, "aside": home + Vector3(0.8, 0, (-1.3 if idx == 0 else 1.3))}
	_slot_light = Hub.light(self, Vector3(-42.5, 3.6, -12.0), Color(0.9, 0.4, 1.0), _slot_light_base, 10)


func _build_walkers() -> void:
	var paths := [
		[Vector3(-22.5, 0, -12), Vector3(-27, 0, -17), Vector3(-41, 0, -17), Vector3(-41, 0, -7), Vector3(-27, 0, -7)],
		[Vector3(-33, 0, -6), Vector3(-27.5, 0, -6), Vector3(-26.5, 0, -17), Vector3(-33, 0, -26), Vector3(-41, 0, -26), Vector3(-41, 0, -18), Vector3(-35, 0, -15), Vector3(-35, 0, -8)],
	]
	for k in paths.size():
		var root := Node3D.new()
		add_child(root)
		var parts := PilotModel.build(root, PilotModel.random_look(4600 + k))
		var path: Array[Vector3] = []
		for p in paths[k]:
			path.append(p)
		_walkers.append({"root": root, "parts": parts, "path": path, "s": float(k) * 7.0, "speed": 1.1 + k * 0.25})


func _build_hud() -> void:
	# A small, quiet plaque in the bottom-right corner while inside.
	_hud_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.02, 0.05, 0.62)
	sb.border_color = Color(GOLD, 0.55)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	_hud_panel.add_theme_stylebox_override("panel", sb)
	_hud_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_hud_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_hud_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hud_panel.offset_left = -16
	_hud_panel.offset_right = -16
	_hud_panel.offset_top = -40
	_hud_panel.offset_bottom = -40
	_hud_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_panel.visible = false
	hud_label = HubUI.label("", 13, Color(1.0, 0.85, 0.5))
	hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hud_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_panel.add_child(hud_label)
	hub.hud_root.add_child(_hud_panel)


# ================================================================== games
## Called by every game after a hand/spin settles.
func record_play(game: String, stake: int, payout: int) -> void:
	var net := payout - stake
	HubState.bump_stat("casino_hands")
	HubState.bump_stat("casino_%s_hands" % game)
	var best := int(HubState.stats.get("casino_biggest_win", 0))
	if net > best:
		HubState.bump_stat("casino_biggest_win", net - best)
	session_net += net
	session_hands += 1
	_update_hud()


func kick_wheel() -> void:
	_wheel_speed = 14.0


func kick_slot(i: int) -> void:
	if i >= 0 and i < machines.size():
		machines[i].npc_spin()


## Walk up to the cashier window: the camera settles on the counter.
func open_cashier() -> void:
	cashier.begin(hub)


## Buys Chips at the cashier (same path as clicking a bill stack).
func _cashier_buy(amt: int) -> int:
	return cashier.buy(amt)


## Cashes out Chips at the cashier (-1 = all). Returns Credits received.
func _cashier_out(amt: int) -> int:
	return cashier.cash_out(amt)


func open_blackjack(i: int) -> void:
	var w := HubUI.window("BLACKJACK  -  TABLE %d" % (i + 1), Vector2(1040, 720), Color(1.0, 0.85, 0.3))
	(w["body"] as VBoxContainer).add_child(BlackjackPanel.new(bj_tables[i], self, i + 1))
	hub.open_panel(w["root"])


func open_roulette() -> void:
	var w := HubUI.window("ROULETTE  -  SINGLE ZERO", Vector2(1140, 640), Color(1.0, 0.35, 0.35))
	(w["body"] as VBoxContainer).add_child(RoulettePanel.new(roulette, self))
	hub.open_panel(w["root"])


## Sit down at Bolt Bandit #i+1: the camera pans to the machine face. A
## regular playing it steps aside first.
func open_slots(i: int) -> void:
	var m := machines[i]
	if _slot_npcs.has(i):
		var npc: Dictionary = _slot_npcs[i]
		var root := npc["root"] as Node3D
		root.create_tween().tween_property(root, "position", npc["aside"] as Vector3, 0.6).set_trans(Tween.TRANS_SINE)
		HubFX.say(root, ["All yours, pilot. She's warm.", "Go on, I'll watch.", "Careful, that one bites."][i % 3], 2.5)
	m.begin(hub)
	if not hub.focus_changed.is_connected(_on_focus_changed):
		hub.focus_changed.connect(_on_focus_changed)


func _on_focus_changed(focused: bool) -> void:
	if focused:
		return
	# Regulars drift back to their machines once the pilot leaves.
	for idx in _slot_npcs:
		var npc: Dictionary = _slot_npcs[idx]
		var root := npc["root"] as Node3D
		if root.position.distance_to(npc["home"] as Vector3) > 0.05 and not machines[idx].player_using:
			root.create_tween().tween_property(root, "position", npc["home"] as Vector3, 0.9).set_delay(0.8).set_trans(Tween.TRANS_SINE)


func _on_slot_settled(_m: CasinoSlotMachine, bet: int, payout: int, by_player: bool, i: int) -> void:
	if by_player:
		record_play("slots", bet, payout)
	if payout <= 0:
		return
	var big := payout >= bet * CasinoSlotMachine.BIG_WIN_MULT
	if big or by_player:
		_flash_t = 2.5 if big else 1.0
	if _slot_npcs.has(i) and not by_player:
		var root := _slot_npcs[i]["root"] as Node3D
		HubFX.say(root, ["YES! Come on!", "Ha! Told you she was due.", "Ding ding ding!", "Drinks are on... no, never mind."][randi() % 4], 2.5)
		_cheer(root)
	if big:
		# The whole slot row reacts.
		for idx in _slot_npcs:
			if idx != i:
				var r := _slot_npcs[idx]["root"] as Node3D
				HubFX.say(r, ["Whoa, machine %d is hot!" % (i + 1), "Look at that payout!", "Lucky bolt strikes!"][randi() % 3], 2.5)
				_cheer(r)
		if by_player:
			hub.announce("BIG WIN!  +%d Chips" % payout, 2.5, Color(1.0, 0.85, 0.3))


func _cheer(root: Node3D) -> void:
	for n in _npcs:
		if n["root"] == root:
			n["cheer"] = 1.6


## The bartender slides a glass down the bar to you. 10 Credits.
func buy_drink() -> bool:
	if not HubState.change("credits", -DRINK_PRICE, "casino_bar_drink"):
		if bartender:
			HubFX.say(bartender, "Your wallet's dry, pal. Water's free.", 3.0)
		else:
			hub.toast("The bartender eyes your empty wallet. \"Water's free, pal.\"")
		return false
	HubState.bump_stat("casino_drinks")
	var line := DRINK_LINES[randi() % DRINK_LINES.size()]
	if bartender:
		HubFX.say(bartender, line, 4.5)
		for n in _npcs:
			if n["root"] == bartender:
				n["pour"] = 1.0
	else:
		hub.toast(line, 5.0)
	_slide_glass()
	return true


func _slide_glass() -> void:
	var bar_y := 1.17
	# Stops just beside the pilot (not hidden behind their head).
	var px := clampf((hub.pilot.global_position.x if hub and hub.pilot else -24.6) - 0.45, -28.6, -22.4)
	var glass := Node3D.new()
	glass.position = Vector3(-27.6, bar_y, 0.85)
	add_child(glass)
	var hue := randf()
	var drink_c := Color.from_hsv(hue, 0.75, 1.0)
	var cup := RobotBuilder.add_cylinder(glass, 0.06, 0.18, Vector3(0, 0.09, 0), Vector3.ZERO, Color(0.8, 0.9, 1.0))
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.8, 0.9, 1.0, 0.3)
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cup.material_override = gm
	RobotBuilder.add_cylinder(glass, 0.052, 0.13, Vector3(0, 0.07, 0), Vector3.ZERO, drink_c).material_override = RobotBuilder.make_mat(drink_c, true, 2.2)
	RobotBuilder.add_box(glass, Vector3(0.01, 0.2, 0.01), Vector3(0.025, 0.17, 0), Color(1.0, 0.3, 0.6)).rotation.z = -0.3   # straw
	RobotBuilder.add_box(glass, Vector3(0.03, 0.03, 0.006), Vector3(-0.045, 0.18, 0), Color(1.0, 0.85, 0.2), true).rotation.z = 0.785   # citrus wedge
	drinks.append(glass)
	var tw := glass.create_tween()
	tw.tween_interval(0.5)
	tw.tween_property(glass, "position", Vector3(px, bar_y, 0.55), 0.9).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_property(glass, "rotation:y", 0.4, 0.15)
	tw.tween_interval(6.0)
	tw.tween_property(glass, "scale", Vector3.ONE * 0.01, 0.4)
	tw.tween_callback(func() -> void:
		drinks.erase(glass)
		glass.queue_free())
	while drinks.size() > 4:
		var old: Node3D = drinks.pop_front()
		if is_instance_valid(old):
			old.queue_free()


# ================================================================ session
static func _signed(n: int) -> String:
	return ("+" if n > 0 else "") + HubUI.money(n, "chips")


static func format_time(secs: float) -> String:
	var s := int(secs)
	if s >= 3600:
		return "%d:%02d:%02d" % [s / 3600, (s / 60) % 60, s % 60]
	return "%d:%02d" % [s / 60, s % 60]


func start_session() -> void:
	in_session = true
	session_time = 0.0
	session_net = 0
	session_hands = 0
	_next_check = REALITY_CHECK_SECS
	if hud_label:
		hud_label.visible = true
		_hud_panel.visible = true
	_update_hud()


func end_session() -> void:
	if not in_session:
		return
	in_session = false
	if hud_label:
		hud_label.visible = false
		_hud_panel.visible = false
	for m in machines:
		m.collect_tray()
	if session_hands > 0:
		hub.toast("Casino visit: %s, %d plays, net %s." % [format_time(session_time), session_hands, _signed(session_net)], 6.0)
	else:
		hub.toast("Come back soon to the Lucky Bolt!", 3.0)


func _update_hud() -> void:
	if hud_label == null or not in_session:
		return
	hud_label.text = "LUCKY BOLT  ·  %s  ·  %d plays  ·  net %s" % [format_time(session_time), session_hands, _signed(session_net)]
	hud_label.add_theme_color_override("font_color", HubUI.GOOD if session_net > 0 else (HubUI.BAD if session_net < 0 else Color(1.0, 0.85, 0.5)))


# ============================================================== animation
func _process(delta: float) -> void:
	_t += delta
	if hub and hub.pilot:
		var inside := hub.zone_at(hub.pilot.global_position) == "casino"
		if inside and not in_session:
			start_session()
		elif not inside and in_session:
			end_session()
	if in_session:
		session_time += delta
		if session_time >= _next_check:
			_next_check += REALITY_CHECK_SECS
			hub.toast("Reality check: you've been in the casino for %s (net %s). Maybe take a break?" % [format_time(session_time), _signed(session_net)], 8.0)
		if Engine.get_process_frames() % 10 == 0:
			_update_hud()

	# Marquee chase
	var head := int(_t * 12.0)
	for k in _bulbs.size():
		_bulbs[k].material_override = _bulb_on if (k + head) % 4 != 0 else _bulb_off
	# Signs pulse
	for k in _pulse_signs.size():
		var s := _pulse_signs[k]
		s.modulate.a = 0.82 + 0.18 * sin(_t * 3.0 + k * 1.3)
	# Roulette wheel
	if _wheel_pivot:
		_wheel_speed = lerpf(_wheel_speed, 0.6, clampf(delta * 0.35, 0.0, 1.0))
		_wheel_pivot.rotation.y += _wheel_speed * delta
	# Chandeliers twinkle: a bulb or two dims for a beat now and then.
	for k in _chandelier_bulbs.size():
		var tw := sin(_t * 1.7 + k * 2.39) + sin(_t * 3.1 + k * 0.77)
		_chandelier_bulbs[k].visible = tw > -1.75
	# Slot row light cue on wins.
	if _slot_light:
		_flash_t = maxf(0.0, _flash_t - delta)
		if _flash_t > 0.0:
			_slot_light.light_energy = _slot_light_base * (1.0 + 1.6 * absf(sin(_t * 14.0)))
			_slot_light.light_color = Color(1.0, 0.85, 0.35) if int(_t * 7.0) % 2 == 0 else Color(1.0, 0.4, 0.9)
		else:
			_slot_light.light_energy = _slot_light_base
			_slot_light.light_color = Color(0.9, 0.4, 1.0)
	# Regulars pull their machines every few seconds.
	_npc_slot_t -= delta
	if _npc_slot_t <= 0.0 and not _slot_npcs.is_empty():
		_npc_slot_t = randf_range(NPC_SLOT_EVERY.x, NPC_SLOT_EVERY.y)
		var keys := _slot_npcs.keys()
		var idx: int = keys[randi() % keys.size()]
		var npc_root := _slot_npcs[idx]["root"] as Node3D
		if npc_root.position.distance_to(_slot_npcs[idx]["home"] as Vector3) < 0.1 and machines[idx].npc_spin():
			for n in _npcs:
				if n["root"] == npc_root:
					n["pull"] = 0.6
	# Staff and gamblers
	for n in _npcs:
		var parts: Dictionary = n["parts"]
		var ph: float = n["phase"]
		var head_n := parts["head"] as Node3D
		var arm_r := parts["arm_r"] as Node3D
		var arm_l := parts["arm_l"] as Node3D
		var torso := parts["torso"] as Node3D
		var cheer_t: float = float(n.get("cheer", 0.0))
		if cheer_t > 0.0:
			n["cheer"] = cheer_t - delta
			var up := minf(1.0, cheer_t * 3.0)
			arm_r.rotation.x = -2.8 * up
			arm_l.rotation.x = -2.6 * up
			torso.rotation.x = -0.08 * up
			(n["root"] as Node3D).position.y = absf(sin(cheer_t * 9.0)) * 0.06 * up
			continue
		(n["root"] as Node3D).position.y = 0.0
		match String(n["kind"]):
			"slotter":
				var pull_t: float = float(n.get("pull", 0.0))
				if pull_t > 0.0:
					n["pull"] = pull_t - delta
					arm_r.rotation.x = -1.5 + 0.9 * sin((0.6 - pull_t) / 0.6 * PI)
				else:
					arm_r.rotation.x = -0.9 + 0.05 * sin(_t * 1.3 + ph)
				arm_l.rotation.x = -0.25
				head_n.rotation.x = 0.12 + 0.05 * sin(_t * 0.8 + ph)
				head_n.rotation.y = 0.15 * sin(_t * 0.3 + ph)
			"teller":
				var busy := cashier != null and cashier.using
				arm_r.rotation.x = (-0.9 - 0.2 * sin(_t * 4.0)) if busy else (-0.3 - 0.2 * sin(_t * 1.2 + ph))
				arm_l.rotation.x = -0.7 if busy else -0.2
				head_n.rotation.y = 0.0 if busy else 0.4 * sin(_t * 0.4 + ph)
			"dealer":
				arm_r.rotation.x = -0.6 - 0.5 * maxf(0.0, sin(_t * 2.4 + ph))
				arm_l.rotation.x = -0.3
				head_n.rotation.y = 0.4 * sin(_t * 0.7 + ph)
			"staff":
				arm_r.rotation.x = -0.3 - 0.25 * sin(_t * 1.5 + ph)
				head_n.rotation.y = 0.35 * sin(_t * 0.5 + ph)
			"bartender":
				var pour_t: float = float(n.get("pour", 0.0))
				if pour_t > 0.0:
					n["pour"] = pour_t - delta
					arm_r.rotation.x = -1.4
					arm_r.rotation.z = -0.6 * (1.0 - pour_t)
				else:
					arm_r.rotation.x = -0.9
					arm_r.rotation.z = 0.3 * sin(_t * 3.0)
				head_n.rotation.y = 0.5 * sin(_t * 0.4 + ph)
			_:
				var cheer := maxf(0.0, sin(_t * 0.6 + ph) - 0.93) * 14.0
				arm_r.rotation.x = -0.4 * sin(_t * 1.1 + ph) - cheer * 2.2
				arm_l.rotation.x = -cheer * 2.0
				torso.rotation.x = 0.04 * sin(_t * 1.3 + ph)
				head_n.rotation.x = 0.1 * sin(_t * 0.9 + ph)
				head_n.rotation.y = 0.3 * sin(_t * 0.35 + ph * 2.0)
	# Strollers walk their loops
	for wk in _walkers:
		var path: Array[Vector3] = wk["path"]
		var s: float = wk["s"] + delta * float(wk["speed"])
		wk["s"] = s
		var total := 0.0
		for k in path.size():
			total += path[k].distance_to(path[(k + 1) % path.size()])
		var d := fmod(s, total)
		var root := wk["root"] as Node3D
		for k in path.size():
			var a := path[k]
			var b := path[(k + 1) % path.size()]
			var seg := a.distance_to(b)
			if d <= seg:
				root.position = a.lerp(b, d / seg)
				var dir := b - a
				root.rotation.y = lerp_angle(root.rotation.y, atan2(-dir.x, -dir.z), clampf(delta * 6.0, 0.0, 1.0))
				break
			d -= seg
		PilotModel.animate(wk["parts"], s * 1.6, 0.8)
