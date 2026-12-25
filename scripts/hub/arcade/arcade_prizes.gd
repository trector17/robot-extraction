extends Node3D
## The prize counter: a counter, a clerk, and a back-wall shelf where every
## prize in ArcadeLogic.PRIZES stands as a 3D item with a ticket-price tag.
## Walk up (E) and the camera looks at the shelf; click an item to redeem.
## The clerk walks over, takes it off the shelf, says something and the
## item flies to you. Built in arcade-local world coordinates (the module
## sits at the origin); the shelf faces -X.

const ArcadeLogic := preload("res://scripts/hub/arcade/arcade_logic.gd")
const ArcadeArt := preload("res://scripts/hub/arcade/arcade_art.gd")

const COUNTER := Vector3(42.6, 0, 2.2)
const SHELF_X := 45.35
const ITEM_X := 45.08
const ITEM_SCALE := 1.5
const CLERK_HOME := Vector3(44.45, 0, 4.5)
const LAYOUT := {
	"duck": Vector3(0, 1.0, 0.5), "keychain": Vector3(0, 1.0, 2.2), "credits": Vector3(0, 1.0, 3.9),
	"plush": Vector3(0, 1.8, 0.5), "lamp": Vector3(0, 1.8, 2.2), "fame": Vector3(0, 1.8, 3.9),
	"trophy": Vector3(0, 2.6, 2.2),
}

var hub: Hub
var clickables: Dictionary = {}     # prize id -> HubClickable
var items: Dictionary = {}          # prize id -> Node3D (model on the shelf)
var clerk: Node3D
var clerk_parts: Dictionary = {}
var tickets_sign: Label3D
var eater_led: Label3D
var last_result: Dictionary = {}
var _t: float = 0.0
var _clerk_busy: float = 0.0
var _clerk_tween: Tween
var _hand_copy: Node3D   # prize model in flight; freed if a new redeem interrupts
var _spinners: Array[Node3D] = []


func build(p_hub: Hub) -> HubInteractable:
	hub = p_hub
	# Counter: lacquered front with inset panels, chrome kick and edge,
	# glossy top. The player stands on its -X side.
	var root := Node3D.new()
	root.position = COUNTER
	add_child(root)
	ArcadeArt.collider(root, Vector3(0.9, 1.05, 5.6), Vector3(0, 0.525, 0))
	ArcadeArt.bbox(root, Vector3(0.9, 1.05, 5.6), Vector3(0, 0.525, 0), ArcadeArt.gloss(Color(0.12, 0.08, 0.2), 0.3), 0.02)
	for k in 7:
		var z := -2.4 + k * 0.8
		ArcadeArt.bbox(root, Vector3(0.02, 0.62, 0.66), Vector3(-0.455, 0.52, z), ArcadeArt.gloss(Color(0.2, 0.12, 0.32), 0.2), 0.008)
		ArcadeArt.mi(root, ArcadeArt.sphere(0.03, 12), ArcadeArt.glow(Color.from_hsv(fmod(0.8 + k * 0.11, 1.0), 0.6, 1.0), 2.0), Vector3(-0.47, 0.52, z))
	ArcadeArt.bbox(root, Vector3(0.04, 0.1, 5.62), Vector3(-0.44, 0.05, 0), ArcadeArt.brushed(Color(0.5, 0.5, 0.54)), 0.008)
	ArcadeArt.bbox(root, Vector3(1.0, 0.06, 5.7), Vector3(0, 1.08, 0), ArcadeArt.gloss(Color(0.18, 0.16, 0.24), 0.12), 0.015)
	ArcadeArt.mi(root, ArcadeArt.cyl(0.03, 0.03, 5.7, 12), ArcadeArt.chrome(), Vector3(-0.5, 1.08, 0), Vector3(PI / 2, 0, 0))
	RobotBuilder.add_box(root, Vector3(0.04, 0.06, 5.6), Vector3(-0.47, 0.9, 0), HubUI.ACCENT, true)
	_build_case(root)
	_build_ticket_eater(root, Vector3(0, 1.11, 1.6))
	_build_bell(root, Vector3(-0.25, 1.11, 0.55))
	var s1 := hub.add_sign("PRIZES", Vector3(-0.2, 3.6, 0), HubUI.ACCENT, 90, root)
	s1.rotation.y = -PI / 2
	var s2 := hub.add_sign("tickets for treasure", Vector3(-0.2, 3.05, 0), Color(1, 0.9, 0.7), 32, root)
	s2.rotation.y = -PI / 2
	var it := HubInteractable.make("Prize counter (swap tickets)", Callable(), 1.8)
	it.position = Vector3(-1.1, 1.0, 0)
	root.add_child(it)
	_build_shelf()
	clerk = Node3D.new()
	clerk.name = "Clerk"
	clerk.position = CLERK_HOME
	clerk.rotation.y = PI / 2
	add_child(clerk)
	var look := PilotModel.random_look(300)
	look["figure"] = "pip"   # their own model; a dressed pilot is the fallback
	clerk_parts = PilotModel.build(clerk, look)
	refresh()
	return it


## Glass display case on the counter: chrome edges, two glass shelves, an
## LED strip under the lid, bouncy balls, candy, mini ducks and rings.
func _build_case(root: Node3D) -> void:
	var c := Vector3(0, 1.36, -1.4)
	var sz := Vector3(0.7, 0.5, 2.0)
	var glass := ArcadeArt.glass(Color(0.7, 0.9, 1.0, 0.08))
	var gb := BoxMesh.new()
	gb.size = sz
	ArcadeArt.mi(root, gb, glass, c)
	var h := sz * 0.5
	var ch := ArcadeArt.chrome()
	for sy in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			ArcadeArt.mi(root, ArcadeArt.cyl(0.012, 0.012, sz.z, 10), ch, c + Vector3(sx * h.x, sy * h.y, 0), Vector3(PI / 2, 0, 0))
		for sz2 in [-1.0, 1.0]:
			ArcadeArt.mi(root, ArcadeArt.cyl(0.012, 0.012, sz.x, 10), ch, c + Vector3(0, sy * h.y, sz2 * h.z), Vector3(0, 0, PI / 2))
	for sx in [-1.0, 1.0]:
		for sz2 in [-1.0, 1.0]:
			ArcadeArt.mi(root, ArcadeArt.cyl(0.012, 0.012, sz.y, 10), ch, c + Vector3(sx * h.x, 0, sz2 * h.z))
	for lx in [-0.3, 0.3]:
		ArcadeArt.bbox(root, Vector3(0.025, 0.012, 1.94), c + Vector3(lx, h.y - 0.015, 0), ArcadeArt.glow(Color(1, 0.95, 0.85), 1.8), 0.003)
	ArcadeArt.bbox(root, Vector3(0.66, 0.02, 1.96), c + Vector3(0, -h.y + 0.01, 0), ArcadeArt.gloss(Color(0.1, 0.03, 0.12), 0.6), 0.004)
	ArcadeArt.bbox(root, Vector3(0.6, 0.008, 1.9), c + Vector3(0.0, 0.03, 0), ArcadeArt.glass(Color(0.8, 0.95, 1.0, 0.2)), 0.002)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	# Lower deck: bouncing balls (animated) and candy.
	for i in 4:
		var col := Color.from_hsv(i * 0.22 + 0.05, 0.7, 1.0)
		var bm := StandardMaterial3D.new()
		bm.albedo_color = col
		bm.roughness = 0.15
		bm.clearcoat_enabled = true
		bm.emission_enabled = true
		bm.emission = col
		bm.emission_energy_multiplier = 0.4
		var s := ArcadeArt.mi(root, ArcadeArt.sphere(0.055, 16), bm, Vector3(-0.08, 1.2, -2.1 + i * 0.47))
		ArcadeArt.mi(s, ArcadeArt.torus(0.053, 0.058, 20, 4), ArcadeArt.gloss(Color(1, 1, 1), 0.2), Vector3.ZERO, Vector3(0.6, 0, 0.4))
		s.set_meta("base_y", 1.2)
		_spinners.append(s)
	var cap := CapsuleMesh.new()
	cap.radius = 0.014
	cap.height = 0.06
	for i in 22:
		var cc := Color.from_hsv(rng.randf(), 0.75, 1.0)
		ArcadeArt.mi(root, cap, ArcadeArt.gloss(cc, 0.15), Vector3(rng.randf_range(0.02, 0.25), 1.135, rng.randf_range(-2.3, -0.5)), Vector3(PI / 2, rng.randf() * TAU, 0))
	# Upper glass shelf: mini ducks, rings with gems, spinning tops.
	for i in 5:
		var d := make_prize_model("duck")
		d.scale = Vector3.ONE * 0.35
		d.position = Vector3(-0.15, 1.395, -2.2 + i * 0.4)
		root.add_child(d)
		var rz := -2.0 + i * 0.4
		ArcadeArt.mi(root, ArcadeArt.torus(0.014, 0.02, 16, 6), ArcadeArt.metal(Color(1, 0.8, 0.35)), Vector3(0.12, 1.41, rz), Vector3(0, 0, PI / 2 - 0.3))
		ArcadeArt.mi(root, ArcadeArt.sphere(0.011, 10), ArcadeArt.glow(Color.from_hsv(i * 0.2, 0.7, 1.0), 1.2), Vector3(0.12, 1.432, rz))


## Ticket counter: you feed strips in, the drum counts them.
func _build_ticket_eater(root: Node3D, base: Vector3) -> void:
	ArcadeArt.bbox(root, Vector3(0.42, 0.5, 0.42), base + Vector3(0, 0.25, 0), ArcadeArt.brushed(Color(0.56, 0.57, 0.62)), 0.03)
	ArcadeArt.bbox(root, Vector3(0.44, 0.04, 0.44), base + Vector3(0, 0.52, 0), ArcadeArt.gloss(Color(0.9, 0.2, 0.55), 0.2), 0.012)
	# Display.
	ArcadeArt.bbox(root, Vector3(0.02, 0.13, 0.32), base + Vector3(-0.215, 0.39, 0), ArcadeArt.gloss(Color(0.05, 0.0, 0.0), 0.08), 0.004)
	eater_led = HubFX.text(root, base + Vector3(-0.228, 0.4, 0), "0", Color(1, 0.25, 0.15), 64, 0.0016)
	eater_led.rotation.y = -PI / 2
	eater_led.outline_size = 0
	var lt := HubFX.text(root, base + Vector3(-0.228, 0.345, 0), "TICKETS", Color(1, 0.75, 0.6), 18, 0.0014)
	lt.rotation.y = -PI / 2
	lt.outline_size = 0
	# Feed mouth with rollers and a green "ready" light.
	ArcadeArt.bbox(root, Vector3(0.04, 0.08, 0.3), base + Vector3(-0.22, 0.2, 0), ArcadeArt.gloss(Color(0.03, 0.03, 0.04), 0.3), 0.01)
	for y in [0.215, 0.185]:
		ArcadeArt.mi(root, ArcadeArt.cyl(0.01, 0.01, 0.26, 12), ArcadeArt.chrome(), base + Vector3(-0.235, y, 0), Vector3(PI / 2, 0, 0))
	ArcadeArt.mi(root, ArcadeArt.sphere(0.014, 10), ArcadeArt.glow(Color(0.3, 1.0, 0.4), 2.5), base + Vector3(-0.225, 0.27, 0.12))
	var ins := HubFX.text(root, base + Vector3(-0.228, 0.12, 0), "INSERT TICKETS", Color(1, 0.9, 0.6), 18, 0.0013)
	ins.rotation.y = -PI / 2
	ins.outline_size = 2
	# A fan-folded stack of tickets waiting on top.
	for k in 6:
		var tm := StandardMaterial3D.new()
		tm.albedo_color = Color(1.0, 0.6 - (k % 2) * 0.05, 0.25)
		tm.roughness = 0.9
		ArcadeArt.bbox(root, Vector3(0.12, 0.008, 0.06), base + Vector3(0.05, 0.545 + k * 0.009, 0.08), tm, 0.001)


## Brass service bell. Click it and the clerk perks up.
func _build_bell(root: Node3D, base: Vector3) -> void:
	var brass := ArcadeArt.metal(Color(1.0, 0.78, 0.35), 0.18)
	ArcadeArt.mi(root, ArcadeArt.cyl(0.065, 0.07, 0.02, 24), ArcadeArt.gloss(Color(0.05, 0.03, 0.02), 0.2), base + Vector3(0, 0.01, 0))
	var dome := ArcadeArt.mi(root, ArcadeArt.sphere(0.06, 24, true), ArcadeArt.chrome(), base + Vector3(0, 0.02, 0))
	ArcadeArt.mi(root, ArcadeArt.cyl(0.006, 0.006, 0.03, 8), brass, base + Vector3(0, 0.09, 0))
	ArcadeArt.mi(root, ArcadeArt.sphere(0.013, 12), brass, base + Vector3(0, 0.108, 0))
	var c := HubClickable.make(root, Vector3(0.16, 0.14, 0.16), base + Vector3(0, 0.06, 0), "Service bell", func(_b: int, _p: Vector3) -> void: ring_bell())
	c.highlight = dome


func ring_bell() -> void:
	say("Ding! Be right with you.", 2.0)
	if clerk_parts.has("head"):
		(clerk_parts["head"] as Node3D).rotation.y = 0.0
	_clerk_busy = maxf(_clerk_busy, 1.0)


func _build_shelf() -> void:
	var shelf := Node3D.new()
	shelf.position = Vector3(SHELF_X, 0, 2.2)
	add_child(shelf)
	ArcadeArt.bbox(shelf, Vector3(0.5, 3.9, 6.0), Vector3(0.05, 1.95, 0), ArcadeArt.gloss(Color(0.06, 0.05, 0.09), 0.3), 0.03)
	var peg := StandardMaterial3D.new()
	peg.albedo_texture = ArcadeArt.pegboard_tex()
	peg.uv1_scale = Vector3(18, 9, 1)
	peg.roughness = 0.8
	peg.emission_enabled = true
	peg.emission_texture = ArcadeArt.pegboard_tex()
	peg.emission_energy_multiplier = 0.35
	ArcadeArt.mi(shelf, ArcadeArt.quad(Vector2(5.8, 2.9)), peg, Vector3(-0.201, 2.15, 0), Vector3(0, -PI / 2, 0))
	for sz in [-2.95, 2.95]:
		ArcadeArt.bbox(shelf, Vector3(0.6, 3.0, 0.06), Vector3(-0.05, 2.15, sz), ArcadeArt.wood(), 0.01)
	for lvl in 3:
		var y := 1.0 + lvl * 0.8
		var nc := [Color(1.0, 0.2, 0.75), Color(0.2, 0.9, 1.0), Color(0.6, 0.3, 1.0)][lvl] as Color
		ArcadeArt.bbox(shelf, Vector3(0.55, 0.05, 5.9), Vector3(-0.05, y, 0), ArcadeArt.wood(), 0.01)
		ArcadeArt.mi(shelf, ArcadeArt.cyl(0.018, 0.018, 5.9, 10), ArcadeArt.chrome(), Vector3(-0.33, y + 0.005, 0), Vector3(PI / 2, 0, 0))
		RobotBuilder.add_box(shelf, Vector3(0.03, 0.03, 5.9), Vector3(-0.33, y + 0.03, 0), nc, true)
		ArcadeArt.bbox(shelf, Vector3(0.4, 0.008, 5.8), Vector3(-0.05, y - 0.029, 0), ArcadeArt.glow(nc.lerp(Color(1, 1, 1), 0.6), 1.2), 0.002)
		for k in 7:
			ArcadeArt.bbox(shelf, Vector3(0.3, 0.06, 0.03), Vector3(0.0, y - 0.055, -2.7 + k * 0.9), ArcadeArt.chrome(), 0.008)
	tickets_sign = HubFX.text(self, Vector3(SHELF_X - 0.27, 3.62, 2.2), "", HubUI.ACCENT, 64, 0.0045)
	tickets_sign.rotation.y = -PI / 2
	var top := HubFX.text(self, Vector3(SHELF_X - 0.3, 3.0, 3.25), "<  TOP PRIZE", Color(1, 0.85, 0.3), 36, 0.004)
	top.rotation.y = -PI / 2
	for p in ArcadeLogic.PRIZES:
		var pid := String(p["id"])
		var off: Vector3 = LAYOUT.get(pid, Vector3(0, 1.0, 0))
		var base := Vector3(ITEM_X, off.y + 0.025, off.z)
		# Spotlight puck above each prize and a little turntable under it.
		ArcadeArt.mi(self, ArcadeArt.cyl(0.05, 0.06, 0.03, 16), ArcadeArt.chrome(), Vector3(ITEM_X + 0.05, off.y + 0.74, off.z))
		ArcadeArt.mi(self, ArcadeArt.cyl(0.04, 0.04, 0.005, 16), ArcadeArt.glow(Color(1, 0.95, 0.85), 3.0), Vector3(ITEM_X + 0.05, off.y + 0.723, off.z))
		ArcadeArt.mi(self, ArcadeArt.cyl(0.2, 0.21, 0.02, 32), ArcadeArt.gloss(Color(0.05, 0.05, 0.07), 0.15), base + Vector3(0, -0.012, 0))
		ArcadeArt.mi(self, ArcadeArt.torus(0.2, 0.215, 32, 6), ArcadeArt.glow(Color(1, 0.85, 0.4), 1.0), base + Vector3(0, -0.012, 0))
		var model := make_prize_model(pid)
		model.position = base
		model.scale = Vector3.ONE * ITEM_SCALE
		model.name = "Prize_" + pid
		add_child(model)
		items[pid] = model
		# Price tag hanging from the shelf lip.
		var tag := Node3D.new()
		tag.position = Vector3(SHELF_X - 0.335, off.y - 0.085, off.z)
		add_child(tag)
		ArcadeArt.bbox(tag, Vector3(0.012, 0.13, 0.62), Vector3.ZERO, ArcadeArt.gloss(Color(0.96, 0.94, 0.86), 0.4), 0.004)
		ArcadeArt.bbox(tag, Vector3(0.014, 0.022, 0.62), Vector3(0, 0.054, 0), ArcadeArt.gloss(Color(0.85, 0.15, 0.2), 0.3), 0.003)
		var price := HubFX.text(tag, Vector3(-0.008, 0.02, 0), "%d TICKETS" % int(p["cost"]), Color(0.75, 0.1, 0.1), 40, 0.0019)
		price.rotation.y = -PI / 2
		price.outline_size = 0
		var nm := HubFX.text(tag, Vector3(-0.008, -0.038, 0), String(p["name"]), Color(0.15, 0.15, 0.2), 26, 0.0016)
		nm.rotation.y = -PI / 2
		nm.outline_size = 0
		var c := HubClickable.make(self, Vector3(0.5, 0.8, 0.95), base + Vector3(0, 0.36, 0), "%s  -  %d tickets  (click to redeem)" % [String(p["name"]), int(p["cost"])], func(_b: int, _p: Vector3) -> void: redeem(pid))
		c.payload = pid
		var hl := model.get_meta("main") as MeshInstance3D
		if hl:
			c.highlight = hl
		clickables[pid] = c


## A prize model (facing -X). Meta "main" = the mesh that glows on hover.
static func make_prize_model(pid: String) -> Node3D:
	var n := Node3D.new()
	var main: MeshInstance3D
	var eye := ArcadeArt.gloss(Color(0.02, 0.02, 0.03), 0.05)
	match pid:
		"duck":
			var rub := ArcadeArt.gloss(Color(1, 0.84, 0.12), 0.18)
			main = ArcadeArt.mi(n, ArcadeArt.sphere(0.11, 20), rub, Vector3(0.01, 0.1, 0), Vector3.ZERO, Vector3(1.15, 0.85, 0.95))
			ArcadeArt.mi(n, ArcadeArt.sphere(0.05, 12), rub, Vector3(0.11, 0.15, 0), Vector3(0, 0, -0.6), Vector3(1.0, 0.6, 0.7))
			for sz in [-1.0, 1.0]:
				ArcadeArt.mi(n, ArcadeArt.sphere(0.05, 12), ArcadeArt.gloss(Color(1, 0.78, 0.1), 0.2), Vector3(0.02, 0.11, sz * 0.085), Vector3(0, 0, 0.3), Vector3(1.2, 0.6, 0.35))
			ArcadeArt.mi(n, ArcadeArt.sphere(0.07, 18), rub, Vector3(-0.055, 0.235, 0))
			var beak := ArcadeArt.gloss(Color(1, 0.45, 0.08), 0.2)
			ArcadeArt.mi(n, ArcadeArt.sphere(0.035, 12), beak, Vector3(-0.12, 0.225, 0), Vector3.ZERO, Vector3(1.3, 0.35, 0.9))
			ArcadeArt.mi(n, ArcadeArt.sphere(0.03, 12), beak, Vector3(-0.115, 0.207, 0), Vector3.ZERO, Vector3(1.1, 0.3, 0.8))
			for sz in [-0.032, 0.032]:
				ArcadeArt.mi(n, ArcadeArt.sphere(0.013, 10), eye, Vector3(-0.1, 0.262, sz))
				ArcadeArt.mi(n, ArcadeArt.sphere(0.004, 6), ArcadeArt.glow(Color(1, 1, 1), 1.5), Vector3(-0.112, 0.267, sz))
			# The rivet on its head (it is a Rivet Duck).
			ArcadeArt.mi(n, ArcadeArt.cyl(0.02, 0.024, 0.016, 16), ArcadeArt.chrome(), Vector3(-0.05, 0.305, 0))
			ArcadeArt.mi(n, ArcadeArt.sphere(0.02, 12, true), ArcadeArt.chrome(), Vector3(-0.05, 0.313, 0))
		"keychain":
			var ring := ArcadeArt.mi(n, ArcadeArt.torus(0.035, 0.045, 28, 8), ArcadeArt.chrome(), Vector3(0, 0.46, 0), Vector3(0, 0, PI / 2))
			ring.name = "Ring"
			for k in 3:
				ArcadeArt.mi(n, ArcadeArt.torus(0.009, 0.015, 12, 6), ArcadeArt.chrome(), Vector3(0, 0.405 - k * 0.025, 0), Vector3(0, (k % 2) * PI / 2, PI / 2))
			var gear := StandardMaterial3D.new()
			gear.albedo_color = Color(0.2, 0.9, 1.0)
			gear.roughness = 0.1
			gear.clearcoat_enabled = true
			gear.emission_enabled = true
			gear.emission = Color(0.2, 0.9, 1.0)
			gear.emission_energy_multiplier = 1.1
			main = ArcadeArt.mi(n, ArcadeArt.cyl(0.1, 0.1, 0.03, 32), gear, Vector3(0, 0.2, 0), Vector3(0, 0, PI / 2))
			for k in 10:
				var a := k * TAU / 10.0
				ArcadeArt.bbox(n, Vector3(0.03, 0.04, 0.035), Vector3(0, 0.2 + sin(a) * 0.11, cos(a) * 0.11), gear, 0.006, Vector3(-a, 0, 0))
			ArcadeArt.mi(n, ArcadeArt.cyl(0.04, 0.04, 0.036, 20), ArcadeArt.gloss(Color(0.03, 0.08, 0.1), 0.2), Vector3(0, 0.2, 0), Vector3(0, 0, PI / 2))
			ArcadeArt.mi(n, ArcadeArt.torus(0.04, 0.05, 24, 6), ArcadeArt.chrome(), Vector3(-0.017, 0.2, 0), Vector3(0, 0, PI / 2))
			for k in 4:
				var a2 := k * TAU / 4.0 + PI / 4
				ArcadeArt.mi(n, ArcadeArt.cyl(0.012, 0.012, 0.034, 10), ArcadeArt.gloss(Color(0.03, 0.08, 0.1)), Vector3(-0.001, 0.2 + sin(a2) * 0.07, cos(a2) * 0.07), Vector3(0, 0, PI / 2))
		"credits":
			var gold := ArcadeArt.metal(Color(1, 0.78, 0.3), 0.2)
			for k in 7:
				var coin := ArcadeArt.mi(n, ArcadeArt.cyl(0.07, 0.07, 0.02, 32), gold, Vector3(0.0, 0.012 + k * 0.022, (k % 3) * 0.004 - 0.004))
				ArcadeArt.mi(coin, ArcadeArt.torus(0.064, 0.072, 32, 4), ArcadeArt.metal(Color(0.9, 0.65, 0.2), 0.3), Vector3.ZERO)
				if k == 6:
					main = coin
			ArcadeArt.mi(n, ArcadeArt.cyl(0.05, 0.05, 0.003, 24), ArcadeArt.metal(Color(0.85, 0.6, 0.18), 0.35), Vector3(0, 0.155, -0.004))
			var sack := StandardMaterial3D.new()
			sack.albedo_color = Color(0.5, 0.35, 0.2)
			sack.albedo_texture = (ArcadeArt.fabric() as Array)[0]
			sack.normal_enabled = true
			sack.normal_texture = (ArcadeArt.fabric() as Array)[1]
			sack.roughness = 1.0
			sack.uv1_scale = Vector3(3, 3, 3)
			ArcadeArt.mi(n, ArcadeArt.sphere(0.1, 18), sack, Vector3(0.05, 0.1, 0.17), Vector3.ZERO, Vector3(1, 1.05, 1))
			ArcadeArt.mi(n, ArcadeArt.sphere(0.045, 12), sack, Vector3(0.05, 0.215, 0.17), Vector3.ZERO, Vector3(1, 0.7, 1))
			ArcadeArt.mi(n, ArcadeArt.torus(0.032, 0.042, 16, 6), ArcadeArt.gloss(Color(0.85, 0.15, 0.2), 0.4), Vector3(0.05, 0.195, 0.17))
			var lbl := HubFX.text(n, Vector3(-0.052, 0.1, 0.17), "10 Cr", Color(1, 0.85, 0.3), 30, 0.0016)
			lbl.rotation.y = -PI / 2
		"fame":
			var frame := ArcadeArt.metal(Color(0.95, 0.72, 0.25), 0.25)
			main = ArcadeArt.bbox(n, Vector3(0.03, 0.42, 0.32), Vector3(0.05, 0.24, 0), ArcadeArt.gloss(Color(0.12, 0.05, 0.2)), 0.004)
			ArcadeArt.bbox(n, Vector3(0.04, 0.03, 0.36), Vector3(0.045, 0.465, 0), frame, 0.008)
			ArcadeArt.bbox(n, Vector3(0.04, 0.03, 0.36), Vector3(0.045, 0.015, 0), frame, 0.008)
			ArcadeArt.bbox(n, Vector3(0.04, 0.42, 0.03), Vector3(0.045, 0.24, 0.165), frame, 0.008)
			ArcadeArt.bbox(n, Vector3(0.04, 0.42, 0.03), Vector3(0.045, 0.24, -0.165), frame, 0.008)
			ArcadeArt.mi(n, ArcadeArt.quad(Vector2(0.28, 0.4)), ArcadeArt.print_mat(ArcadeArt.poster_tex(3), 0.3, 0.3), Vector3(0.033, 0.24, 0), Vector3(0, -PI / 2, 0), Vector3(1, 0.96, 1))
			var star := HubFX.text(n, Vector3(0.028, 0.39, 0), "FAME", Color(1, 0.9, 0.4), 40, 0.0016)
			star.rotation.y = -PI / 2
			var sig := HubFX.text(n, Vector3(0.028, 0.1, 0.02), "~ signed ~", Color(1, 1, 1), 22, 0.0014)
			sig.rotation.y = -PI / 2
			# Easel leg.
			ArcadeArt.bbox(n, Vector3(0.12, 0.3, 0.02), Vector3(0.11, 0.14, 0), frame, 0.004, Vector3(0, 0, 0.35))
		"plush":
			var body := Color(0.3, 0.6, 1.0)
			var fab := ArcadeArt.plush(body)
			var dk := ArcadeArt.plush(body.darkened(0.3))
			var seam := ArcadeArt.plush(body.darkened(0.6))
			main = ArcadeArt.bbox(n, Vector3(0.16, 0.18, 0.2), Vector3(0, 0.15, 0), fab, 0.05)
			ArcadeArt.mi(n, ArcadeArt.torus(0.1, 0.106, 24, 4), seam, Vector3(0, 0.15, 0), Vector3(0, 0, PI / 2), Vector3(0.85, 0.95, 1.05))
			ArcadeArt.bbox(n, Vector3(0.13, 0.12, 0.14), Vector3(0, 0.31, 0), ArcadeArt.plush(body.lightened(0.2)), 0.04)
			var visor := StandardMaterial3D.new()
			visor.albedo_color = Color(1, 0.9, 0.3)
			visor.emission_enabled = true
			visor.emission = Color(1, 0.85, 0.3)
			visor.emission_energy_multiplier = 1.4
			visor.roughness = 0.1
			ArcadeArt.bbox(n, Vector3(0.02, 0.04, 0.1), Vector3(-0.066, 0.32, 0), visor, 0.008)
			ArcadeArt.bbox(n, Vector3(0.012, 0.07, 0.09), Vector3(-0.081, 0.13, 0), ArcadeArt.plush(Color(1, 0.6, 0.2)), 0.01)
			for sz in [-0.13, 0.13]:
				ArcadeArt.bbox(n, Vector3(0.07, 0.14, 0.06), Vector3(0, 0.15, sz), dk, 0.025)
				ArcadeArt.bbox(n, Vector3(0.08, 0.07, 0.07), Vector3(0, 0.03, sz * 0.5), ArcadeArt.plush(body.darkened(0.45)), 0.025)
				ArcadeArt.mi(n, ArcadeArt.sphere(0.022, 10), ArcadeArt.plush(Color(0.85, 0.85, 0.9)), Vector3(0, 0.075, sz))
			ArcadeArt.mi(n, ArcadeArt.cyl(0.006, 0.006, 0.1, 8), ArcadeArt.chrome(), Vector3(0, 0.42, 0.04))
			ArcadeArt.mi(n, ArcadeArt.sphere(0.016, 10), ArcadeArt.glow(Color(1, 0.3, 0.3), 2.0), Vector3(0, 0.475, 0.04))
		"lamp":
			var ch := ArcadeArt.chrome()
			ArcadeArt.mi(n, ArcadeArt.cyl(0.055, 0.085, 0.08, 24), ch, Vector3(0, 0.04, 0))
			ArcadeArt.mi(n, ArcadeArt.torus(0.075, 0.088, 24, 6), ch, Vector3(0, 0.005, 0))
			var lm := StandardMaterial3D.new()
			lm.albedo_color = Color(1, 0.5, 0.15, 0.45)
			lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			lm.emission_enabled = true
			lm.emission = Color(1, 0.35, 0.05)
			lm.emission_energy_multiplier = 1.2
			lm.roughness = 0.05
			lm.rim_enabled = true
			lm.rim = 0.6
			main = ArcadeArt.mi(n, ArcadeArt.cyl(0.035, 0.062, 0.26, 24), lm, Vector3(0, 0.21, 0))
			var blob := ArcadeArt.glow(Color(1, 0.75, 0.2), 2.2)
			ArcadeArt.mi(n, ArcadeArt.sphere(0.035, 14), blob, Vector3(0, 0.12, 0.005), Vector3.ZERO, Vector3(1, 0.8, 1))
			ArcadeArt.mi(n, ArcadeArt.sphere(0.024, 12), blob, Vector3(0.008, 0.21, -0.008), Vector3.ZERO, Vector3(1, 1.4, 1))
			ArcadeArt.mi(n, ArcadeArt.sphere(0.018, 12), blob, Vector3(-0.006, 0.29, 0.004))
			ArcadeArt.mi(n, ArcadeArt.cyl(0.02, 0.036, 0.07, 24), ch, Vector3(0, 0.375, 0))
			ArcadeArt.mi(n, ArcadeArt.sphere(0.02, 12, true), ch, Vector3(0, 0.41, 0))
		"trophy":
			var gold2 := ArcadeArt.metal(Color(1, 0.78, 0.22), 0.16)
			ArcadeArt.bbox(n, Vector3(0.22, 0.08, 0.22), Vector3(0, 0.04, 0), ArcadeArt.wood(), 0.012)
			ArcadeArt.bbox(n, Vector3(0.17, 0.05, 0.17), Vector3(0, 0.105, 0), ArcadeArt.gloss(Color(0.05, 0.03, 0.02), 0.15), 0.01)
			ArcadeArt.bbox(n, Vector3(0.006, 0.035, 0.12), Vector3(-0.112, 0.04, 0), gold2, 0.002)
			ArcadeArt.mi(n, ArcadeArt.cyl(0.04, 0.05, 0.02, 24), gold2, Vector3(0, 0.14, 0))
			ArcadeArt.mi(n, ArcadeArt.cyl(0.018, 0.026, 0.1, 16), gold2, Vector3(0, 0.2, 0))
			ArcadeArt.mi(n, ArcadeArt.sphere(0.03, 16), gold2, Vector3(0, 0.25, 0), Vector3.ZERO, Vector3(1, 0.6, 1))
			main = ArcadeArt.mi(n, ArcadeArt.cyl(0.13, 0.045, 0.17, 28), gold2, Vector3(0, 0.34, 0))
			ArcadeArt.mi(n, ArcadeArt.torus(0.122, 0.138, 32, 6), gold2, Vector3(0, 0.425, 0))
			for sz in [-0.14, 0.14]:
				ArcadeArt.mi(n, ArcadeArt.torus(0.03, 0.042, 20, 8), gold2, Vector3(0, 0.34, sz), Vector3(PI / 2, 0, 0))
			# A wrench on top.
			var w := Node3D.new()
			w.position = Vector3(0, 0.52, 0)
			w.rotation.x = 0.4
			n.add_child(w)
			ArcadeArt.bbox(w, Vector3(0.026, 0.18, 0.032), Vector3.ZERO, gold2, 0.008)
			ArcadeArt.mi(w, ArcadeArt.torus(0.016, 0.032, 16, 6), gold2, Vector3(0, 0.1, 0), Vector3(0, 0, PI / 2))
			ArcadeArt.bbox(w, Vector3(0.026, 0.04, 0.07), Vector3(0, -0.1, 0.0), gold2, 0.006)
			ArcadeArt.bbox(w, Vector3(0.027, 0.03, 0.02), Vector3(0, -0.112, 0.0), ArcadeArt.gloss(Color(0.05, 0.03, 0.02)), 0.0)
		_:
			main = RobotBuilder.add_sphere(n, 0.1, Vector3(0, 0.1, 0), Color(0.8, 0.8, 0.8), true)
	n.set_meta("main", main)
	return n


func refresh() -> void:
	if tickets_sign:
		tickets_sign.text = "YOUR TICKETS: %d" % ArcadeLogic.tickets()
	if eater_led:
		eater_led.text = str(ArcadeLogic.tickets())
	for pid in clickables:
		var c: HubClickable = clickables[pid]
		var cost := int(ArcadeLogic.prize(String(pid))["cost"])
		var open := ArcadeLogic.tickets() >= cost and (String(pid) != "fame" or FameRank.arcade_fame_left() > 0)
		c.highlight_color = HubUI.GOOD if open else HubUI.BAD


func view() -> Transform3D:
	return Hub.view(to_global(Vector3(41.9, 2.3, 2.3)), to_global(Vector3(45.2, 2.15, 2.3)))  # arcade module space (Hub.MODULE_SHIFT)


## Click on a shelf item. Returns the ArcadeLogic.redeem result.
func redeem(pid: String) -> Dictionary:
	var p := ArcadeLogic.prize(pid)
	var r := ArcadeLogic.redeem(pid)
	last_result = r
	if not bool(r["ok"]) and bool(r.get("sold_out", false)):
		say("Last signed poster went this morning. Fame's earned out in the yard, friend.", 3.0)
		if hub:
			hub.announce("Sold out today", 2.0, HubUI.BAD)
		refresh()
		return r
	if not bool(r["ok"]):
		var need := int(p.get("cost", 0))
		say("That one's %d tickets, friend. You have %d." % [need, ArcadeLogic.tickets()], 2.5)
		if hub:
			hub.announce("Need %d more tickets" % maxi(0, need - ArcadeLogic.tickets()), 2.0, HubUI.BAD)
		refresh()
		return r
	refresh()
	_hand_over(pid, String(p["name"]))
	if hub:
		hub.announce("Redeemed: %s" % String(p["name"]), 2.5, HubUI.GOOD)
		hub.toast(String(r["msg"]))
	return r


## The clerk fetches a copy of the item and the item flies to the player.
func _hand_over(pid: String, prize_name: String) -> void:
	var shelf_item: Node3D = items.get(pid)
	var dst_z := shelf_item.position.z if shelf_item else CLERK_HOME.z
	if _clerk_tween and _clerk_tween.is_valid():
		_clerk_tween.kill()
	if _hand_copy and is_instance_valid(_hand_copy):
		_hand_copy.queue_free()
	_clerk_busy = 2.6
	var copy := make_prize_model(pid)
	_hand_copy = copy
	copy.scale = Vector3.ONE * ITEM_SCALE
	copy.position = shelf_item.position if shelf_item else clerk.position + Vector3(0, 1.4, 0)
	copy.visible = false
	add_child(copy)
	say(_line(prize_name), 3.0)
	_clerk_tween = create_tween()
	_clerk_tween.tween_property(clerk, "rotation:y", 0.0 if dst_z < clerk.position.z else PI, 0.15)
	_clerk_tween.tween_property(clerk, "position", Vector3(CLERK_HOME.x, 0, clampf(dst_z, -0.4, 4.6)), 0.45).set_trans(Tween.TRANS_SINE)
	_clerk_tween.tween_property(clerk, "rotation:y", -PI / 2, 0.15)
	_clerk_tween.tween_callback(func() -> void:
		copy.visible = true
		(clerk_parts["arm_r"] as Node3D).rotation.x = 2.3)
	_clerk_tween.tween_property(copy, "position", Vector3(CLERK_HOME.x - 0.15, 1.35, clampf(dst_z, -0.4, 4.6)), 0.35)
	_clerk_tween.tween_property(clerk, "rotation:y", PI / 2, 0.25)
	_clerk_tween.tween_callback(func() -> void: (clerk_parts["arm_r"] as Node3D).rotation.x = 1.4)
	_clerk_tween.parallel().tween_property(copy, "position", Vector3(CLERK_HOME.x - 0.6, 1.3, clampf(dst_z, -0.4, 4.6)), 0.25)
	_clerk_tween.tween_method(func(u: float) -> void:
		if hub == null or not is_instance_valid(copy):
			return
		var tgt: Vector3 = hub.focus_cam.global_position + Vector3(0, -0.25, 0) if hub.is_focused() else hub.pilot.global_position + Vector3(0, 1.2, 0)
		var from := Vector3(CLERK_HOME.x - 0.6, 1.3, clampf(dst_z, -0.4, 4.6))
		copy.position = from.lerp(to_local(tgt), ease(u, 2.0)) + Vector3(0, sin(u * PI) * 0.35, 0)
		copy.rotation.y = u * TAU
		copy.scale = Vector3.ONE * ITEM_SCALE * (1.0 - u * 0.5), 0.0, 1.0, 0.65)
	_clerk_tween.tween_callback(copy.queue_free)
	_clerk_tween.tween_property(clerk, "position", CLERK_HOME, 0.5).set_trans(Tween.TRANS_SINE)


## Clerk speech bubble, sized for the close shelf camera.
func say(text: String, seconds: float = 3.0) -> void:
	var l := HubFX.say(clerk, text, seconds, 2.0)
	if l:
		l.pixel_size = 0.0026
		l.width = 600


func _line(prize_name: String) -> String:
	var lines: Array[String] = ["Great pick! One %s.", "Here you go: %s!", "Enjoy your %s!", "%s, coming right up!"]
	return lines[int(_t * 7.0) % lines.size()] % prize_name


func step(dt: float) -> void:
	_t += dt
	_clerk_busy = maxf(0.0, _clerk_busy - dt)
	if _clerk_busy <= 0.0 and clerk_parts.has("head"):
		(clerk_parts["head"] as Node3D).rotation.y = sin(_t * 0.6) * 0.6
		(clerk_parts["arm_r"] as Node3D).rotation.x = maxf(0.0, sin(_t * 0.9)) * 0.9
	for s in _spinners:
		s.position.y = float(s.get_meta("base_y")) + sin(_t * 1.6 + s.position.z) * 0.02
	for pid in items:
		var it: Node3D = items[pid]
		var c: HubClickable = clickables.get(pid)
		var spin := 1.4 if c and c.hovered else 0.25
		it.rotation.y += dt * spin * (1.0 if c and c.hovered else sin(_t * 0.5 + it.position.z) * 0.6)
