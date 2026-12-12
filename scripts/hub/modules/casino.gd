extends Node3D
## Lucky Bolt Casino: the west building of the plaza. Cashier cage (Credits
## <-> Chips), two blackjack tables, a roulette table with a spinning 3D
## wheel, four Bolt Bandit slot machines and a bar. All play uses in-game
## Chips only. Player protection: a session HUD (time + net Chips) while
## inside, a summary toast on leaving and a reality check every 30 minutes.

const BlackjackPanel := preload("res://scripts/hub/casino/blackjack_panel.gd")
const RoulettePanel := preload("res://scripts/hub/casino/roulette_panel.gd")
const SlotsPanel := preload("res://scripts/hub/casino/slots_panel.gd")

const X0 := -45.6
const X1 := -20.2
const Z0 := -29.6
const Z1 := 3.6
const WALL_H := 5.5
const DOOR_Z := -12.0
const DOOR_W := 4.0
const REALITY_CHECK_SECS := 1800.0
const BUY_PRESETS: Array[int] = [50, 100, 500, 1000]
const CASHOUT_PRESETS: Array[int] = [50, 100, 500]
const DRINK_PRICE := 10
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
var slot_machines: Array[CasinoSlots] = []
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
var _slot_tops: Array[MeshInstance3D] = []
var _slot_flash: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _pulse_signs: Array[Label3D] = []
var _cashier_panel: Dictionary = {}


func setup(p_hub: Hub) -> void:
	hub = p_hub
	for i in 2:
		bj_tables.append(CasinoBlackjack.new())
	roulette = CasinoRoulette.new()
	for i in 4:
		slot_machines.append(CasinoSlots.new())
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
	# Brass bars.
	var bx := xa + 0.3
	while bx < X1 - 0.3:
		RobotBuilder.add_cylinder(self, 0.025, 2.0, Vector3(bx, 2.15, cz - 0.15), Vector3.ZERO, GOLD)
		bx += 0.28
	RobotBuilder.add_box(self, Vector3(X1 - xa - 0.2, 0.1, 0.1), Vector3((xa + X1) / 2 - 0.1, 3.15, cz - 0.15), GOLD)
	RobotBuilder.add_box(self, Vector3(1.4, 0.4, 0.1), Vector3(-24.0, 1.3, cz - 0.15), Color(0.1, 0.1, 0.1))  # window slot
	# Chip racks behind the counter.
	for k in 6:
		var col := [Color(0.9, 0.1, 0.1), Color(0.1, 0.4, 1.0), Color(0.1, 0.8, 0.3), Color(0.1, 0.1, 0.1), Color(0.9, 0.8, 0.2), Color(0.7, 0.2, 0.9)][k] as Color
		RobotBuilder.add_cylinder(self, 0.12, 0.5, Vector3(-26.6 + k * 0.35, 1.45, -28.9), Vector3.ZERO, col)
	RobotBuilder.add_box(self, Vector3(4.0, 1.0, 0.5), Vector3(-24.5, 0.5, -28.9), Color(0.25, 0.15, 0.08))
	var sign := hub.add_sign("CASHIER", Vector3(-24.0, 3.7, cz - 0.1), Color(0.3, 1.0, 0.6), 80, self)
	_pulse_signs.append(sign)
	hub.add_sign("Chips for Credits  -  cash out (10% fee)", Vector3(-24.0, 3.3, cz - 0.1), Color(0.8, 1.0, 0.9), 26, self)
	_npc(Vector3(-24.0, 0, -26.4), PI, 4101, "staff", _staff_look())
	Hub.light(self, Vector3(-24.0, 4.2, -24.0), Color(0.4, 1.0, 0.7), 1.8, 9)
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
	_npc(Vector3(-25.5, 0, 2.2), 0.0, 4202, "bartender", {"jacket": Color(0.9, 0.9, 0.85), "headset": 1})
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
		RobotBuilder.add_box(self, Vector3(0.12, 0.22, 0.12), p + Vector3(cos(a) * 0.8, -0.15, sin(a) * 0.8), Color(1.0, 0.9, 0.7), true)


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
		var mx := X0 + 0.75
		var cab := Hub.solid_box(self, Vector3(0.9, 1.9, 1.1), Vector3(mx, 0.95, z), Color(0.5, 0.06, 0.1))
		RobotBuilder.add_box(cab, Vector3(0.05, 0.6, 0.85), Vector3(0.46, 0.35, 0), Color(0.3, 0.9, 1.0), true)  # screen
		for r in 3:
			RobotBuilder.add_box(cab, Vector3(0.06, 0.45, 0.22), Vector3(0.48, 0.35, -0.27 + r * 0.27), Color(0.95, 0.93, 0.86), true)
		RobotBuilder.add_box(cab, Vector3(0.4, 0.08, 1.0), Vector3(0.55, -0.15, 0), Color(0.15, 0.1, 0.1))  # button deck
		RobotBuilder.add_box(cab, Vector3(0.08, 0.08, 0.08), Vector3(0.7, -0.08, 0.2), Color(1.0, 0.3, 0.2), true)
		RobotBuilder.add_box(cab, Vector3(0.95, 0.12, 1.15), Vector3(0, 0.98, 0), GOLD)
		RobotBuilder.add_cylinder(cab, 0.03, 0.6, Vector3(0.1, 0.3, 0.62), Vector3.ZERO, Color(0.7, 0.7, 0.75))
		RobotBuilder.add_box(cab, Vector3(0.12, 0.12, 0.12), Vector3(0.1, 0.62, 0.62), Color(1.0, 0.2, 0.2), true)
		var top := RobotBuilder.add_box(cab, Vector3(0.5, 0.35, 0.5), Vector3(0, 1.25, 0), Color(1.0, 0.85, 0.2), true)
		_slot_tops.append(top)
		_add_it("slots_%d" % (i + 1), "Play Bolt Bandit #%d" % (i + 1), open_slots.bind(i), Vector3(mx + 1.3, 0, z), 1.3)
	var sign := hub.add_sign("BOLT BANDIT", Vector3(X0 + 0.3, 4.0, -12.0), Color(1.0, 0.35, 1.0), 100, self)
	sign.rotation.y = PI / 2
	_pulse_signs.append(sign)
	hub.add_sign("SLOTS", Vector3(X0 + 0.3, 3.3, -12.0), Color(1.0, 0.85, 0.3), 56, self).rotation.y = PI / 2
	_npc(Vector3(-43.0, 0, -18.2), PI / 2 + 0.4, 4501, "gambler")
	_npc(Vector3(-43.2, 0, -5.8), PI / 2 - 0.5, 4502, "gambler")
	Hub.light(self, Vector3(-42.5, 3.6, -12.0), Color(0.9, 0.4, 1.0), 2.2, 10)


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
	hud_label = HubUI.label("", 16, Color(1.0, 0.85, 0.5))
	hud_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hud_label.offset_left = -520
	hud_label.offset_right = -16
	hud_label.offset_top = -64
	hud_label.offset_bottom = -36
	hud_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_label.visible = false
	hub.hud_root.add_child(hud_label)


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
	if i >= 0 and i < _slot_flash.size():
		_slot_flash[i] = 2.0


func open_cashier() -> void:
	var w := HubUI.window("LUCKY BOLT CASHIER", Vector2(820, 600), Color(0.3, 1.0, 0.6))
	_cashier_panel = w
	_fill_cashier(w["body"], "")
	hub.open_panel(w["root"])


func _fill_cashier(body: VBoxContainer, msg: String) -> void:
	for c in body.get_children():
		c.queue_free()
	body.add_child(HubUI.label("Credits: %s        Chips: %s" % [HubUI.money(HubState.credits, "credits"), HubUI.money(HubState.chips, "chips")], 22, HubUI.CYAN))
	body.add_child(HubUI.label("Chips you can still buy today: %s  (daily limit %s)" % [HubUI.money(HubState.chips_left_today(), "chips"), HubUI.money(HubState.DAILY_CHIP_CAP, "chips")], 17, Color(1.0, 0.9, 0.6)))
	body.add_child(HSeparator.new())
	body.add_child(HubUI.label("BUY CHIPS  (1 Credit = 1 Chip)", 18, HubUI.ACCENT))
	var buy_row := HubUI.hbox(10)
	for amt in BUY_PRESETS:
		var b := HubUI.button("Buy %d" % amt, _cashier_buy.bind(amt), 150, 18)
		b.disabled = HubState.chips_left_today() <= 0 or HubState.credits <= 0
		buy_row.add_child(b)
	body.add_child(buy_row)
	body.add_child(HSeparator.new())
	body.add_child(HubUI.label("CASH OUT  (10% fee: you keep 90%)", 18, HubUI.ACCENT))
	var out_row := HubUI.hbox(10)
	for amt in CASHOUT_PRESETS:
		var recv := int(floor(amt * HubState.CHIP_PRICE * (1.0 - HubState.CASHOUT_FEE)))
		var b := HubUI.button("%d Chips -> %d Cr" % [amt, recv], _cashier_out.bind(amt), 170, 16)
		b.disabled = HubState.chips < amt
		out_row.add_child(b)
	var all_get := int(floor(HubState.chips * HubState.CHIP_PRICE * (1.0 - HubState.CASHOUT_FEE)))
	var ball := HubUI.button("All %d -> %d Cr" % [HubState.chips, all_get], _cashier_out.bind(-1), 190, 16)
	ball.disabled = HubState.chips <= 0
	out_row.add_child(ball)
	body.add_child(out_row)
	body.add_child(HSeparator.new())
	var m := HubUI.wrap_label(msg if msg != "" else "Chips are for fun on the casino floor. Set yourself a limit before you play.", 17, HubUI.GOOD if msg != "" else HubUI.DIM)
	body.add_child(m)
	var played := int(HubState.stats.get("casino_hands", 0))
	body.add_child(HubUI.label("Lifetime: %d hands played, biggest win %s.   This visit: %s net." % [played, HubUI.money(int(HubState.stats.get("casino_biggest_win", 0)), "chips"), _signed(session_net)], 14, HubUI.DIM))


func _cashier_buy(amt: int) -> void:
	var got := HubState.buy_chips(amt)
	var msg := "Bought %d Chips." % got if got > 0 else "Can't buy more Chips: daily limit reached or not enough Credits."
	if got > 0 and got < amt:
		msg += " (capped by your Credits or today's limit)"
	_refresh_cashier(msg)


func _cashier_out(amt: int) -> void:
	var n := HubState.chips if amt < 0 else amt
	var got := HubState.cash_out_chips(n)
	_refresh_cashier("Cashed out %d Chips for %d Credits." % [n, got] if got > 0 else "Nothing to cash out.")


func _refresh_cashier(msg: String) -> void:
	if _cashier_panel.is_empty() or not is_instance_valid(_cashier_panel["body"]):
		return
	_fill_cashier(_cashier_panel["body"], msg)


func open_blackjack(i: int) -> void:
	var w := HubUI.window("BLACKJACK  -  TABLE %d" % (i + 1), Vector2(1040, 720), Color(1.0, 0.85, 0.3))
	(w["body"] as VBoxContainer).add_child(BlackjackPanel.new(bj_tables[i], self, i + 1))
	hub.open_panel(w["root"])


func open_roulette() -> void:
	var w := HubUI.window("ROULETTE  -  SINGLE ZERO", Vector2(1140, 640), Color(1.0, 0.35, 0.35))
	(w["body"] as VBoxContainer).add_child(RoulettePanel.new(roulette, self))
	hub.open_panel(w["root"])


func open_slots(i: int) -> void:
	var w := HubUI.window("BOLT BANDIT #%d" % (i + 1), Vector2(860, 520), Color(1.0, 0.35, 1.0))
	(w["body"] as VBoxContainer).add_child(SlotsPanel.new(slot_machines[i], self, i + 1))
	hub.open_panel(w["root"])


func buy_drink() -> bool:
	if not HubState.change("credits", -DRINK_PRICE, "casino_bar_drink"):
		hub.toast("The bartender eyes your empty wallet. \"Water's free, pal.\"")
		return false
	HubState.bump_stat("casino_drinks")
	hub.toast(DRINK_LINES[randi() % DRINK_LINES.size()], 5.0)
	return true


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
	_update_hud()


func end_session() -> void:
	if not in_session:
		return
	in_session = false
	if hud_label:
		hud_label.visible = false
	if session_hands > 0:
		hub.toast("Casino visit: %s, %d plays, net %s." % [format_time(session_time), session_hands, _signed(session_net)], 6.0)
	else:
		hub.toast("Come back soon to the Lucky Bolt!", 3.0)


func _update_hud() -> void:
	if hud_label == null or not in_session:
		return
	hud_label.text = "LUCKY BOLT   session %s   plays %d   net %s" % [format_time(session_time), session_hands, _signed(session_net)]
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
	# Slot top lights
	for k in _slot_tops.size():
		_slot_flash[k] = maxf(0.0, _slot_flash[k] - delta)
		if _slot_flash[k] > 0.0:
			_slot_tops[k].visible = int(_t * 14.0) % 2 == 0
		else:
			_slot_tops[k].visible = fmod(_t + k * 0.37, 3.0) > 0.4
	# Staff and gamblers
	for n in _npcs:
		var parts: Dictionary = n["parts"]
		var ph: float = n["phase"]
		var head_n := parts["head"] as Node3D
		var arm_r := parts["arm_r"] as Node3D
		var arm_l := parts["arm_l"] as Node3D
		var torso := parts["torso"] as Node3D
		match String(n["kind"]):
			"dealer":
				arm_r.rotation.x = -0.6 - 0.5 * maxf(0.0, sin(_t * 2.4 + ph))
				arm_l.rotation.x = -0.3
				head_n.rotation.y = 0.4 * sin(_t * 0.7 + ph)
			"staff":
				arm_r.rotation.x = -0.3 - 0.25 * sin(_t * 1.5 + ph)
				head_n.rotation.y = 0.35 * sin(_t * 0.5 + ph)
			"bartender":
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
