extends "res://scripts/hub/vendors/counter_base.gd"
## Rust Ramen, in the world. Sit at the bar (E) and the camera settles over
## the counter. Ring the little brass ORDER bell (or Enter): Kenji takes a
## bowl off the stack, ladles broth from the big pot, drops in noodles and
## toppings, slides it over with a line, and your pilot eats it with
## chopsticks in first person (three slurps) before the empty bowl goes back.
## Payment happens when you order (VendorLogic.buy_ramen), so leaving with
## Esc mid-bowl never charges twice.

const A := preload("res://scripts/hub/vendors/vendor_art.gd")
const TOP_Y := 1.11
const POT := Vector3(32.55, TOP_Y, -0.95)
const STACK := Vector3(32.55, TOP_Y, 0.75)
const PREP := Vector3(32.42, TOP_Y, 0.1)
const SEAT := Vector3(31.98, TOP_Y, -0.08)
const BELL := Vector3(31.95, TOP_Y, -0.62)
const STICKS_REST := Vector3(31.84, TOP_Y + 0.016, 0.2)
const MOUTH := Vector3(31.15, 1.62, 0.02)
## Seconds per phase; scaled by time_scale (tests run it fast).
const PHASES := {"fetch": 0.5, "ladle": 1.6, "top": 0.9, "slide": 0.8, "eat": 4.5, "done": 1.3}
const ORDER := ["fetch", "ladle", "top", "slide", "eat", "done"]

var time_scale: float = 1.0
var phase: String = ""       # "" = idle, otherwise one of ORDER
var pt: float = 0.0          # time into the phase
var bites: int = 0
var bowls_served: int = 0
var last_line: String = ""
var bell_click: HubClickable
var _bell: Node3D
var _ladle: Node3D
var _ladle_home: Transform3D
var _bowl: Node3D            # the bowl being served (null when idle)
var _broth: MeshInstance3D
var _food: Node3D
var _sticks: Node3D
var _noodle_bite: Node3D
var _stack_root: Node3D
var _pot_steam: Array[MeshInstance3D] = []
var _bowl_steam: Array[MeshInstance3D] = []
var _noren: Array[Node3D] = []
var _lanterns: Array[StandardMaterial3D] = []
var _t: float = 0.0


func build() -> void:
	bubble_h = 1.95
	_build_kitchen()
	_build_front()
	_build_bell()
	_sticks = _make_chopsticks()
	_sticks.position = STICKS_REST
	add_child(_sticks)


# ---------------------------------------------------------------- building
static func ceramic(c: Color = Color(0.95, 0.93, 0.88)) -> StandardMaterial3D:
	var m := A.plain(c, 0.18)
	m.clearcoat_enabled = true
	m.clearcoat = 0.6
	return m


## A ramen bowl: glazed ceramic with a red band, foot ring and dark inside.
static func make_bowl(parent: Node3D) -> Node3D:
	var b := Node3D.new()
	parent.add_child(b)
	var glaze := ceramic()
	var inner := glaze.duplicate() as StandardMaterial3D
	inner.cull_mode = BaseMaterial3D.CULL_DISABLED
	A.mi(b, A.open_cyl_mesh(0.115, 0.065, 0.08, 24), Vector3(0, 0.048, 0), inner)
	A.mi(b, A.cyl_mesh(0.064, 0.064, 0.004, 24), Vector3(0, 0.01, 0), ceramic(Color(0.85, 0.83, 0.78)))
	A.mi(b, A.torus_mesh(0.106, 0.118), Vector3(0, 0.086, 0), ceramic(Color(0.75, 0.12, 0.1)))
	A.mi(b, A.cyl_mesh(0.05, 0.05, 0.012, 16), Vector3(0, 0.006, 0), ceramic(Color(0.8, 0.78, 0.72)))
	A.mi(b, A.torus_mesh(0.083, 0.088), Vector3(0, 0.072, 0), ceramic(Color(0.15, 0.2, 0.45)))
	return b


func _build_kitchen() -> void:
	# Burner with a glowing ring under the big stock pot.
	A.cyl(self, 0.24, 0.06, POT + Vector3(0, 0.03, 0), A.painted(Color(0.12, 0.12, 0.13), 0.5), Vector3.ZERO, 20)
	var flame := A.glow(Color(0.35, 0.55, 1.0), 3.0)
	A.mi(self, A.torus_mesh(0.12, 0.14), POT + Vector3(0, 0.065, 0), flame)
	var pot_m := A.metal(Color(0.85, 0.85, 0.88), 0.3, 0.55)
	A.cyl(self, 0.3, 0.42, POT + Vector3(0, 0.29, 0), pot_m, Vector3.ZERO, 28)
	A.mi(self, A.torus_mesh(0.29, 0.315), POT + Vector3(0, 0.5, 0), pot_m)
	for s: float in [-1.0, 1.0]:
		var h := A.mi(self, A.torus_mesh(0.035, 0.05), POT + Vector3(0, 0.42, s * 0.32), A.metal(Color(0.3, 0.3, 0.32), 0.4))
		h.rotation.x = PI / 2
	A.cyl(self, 0.3, 0.012, POT + Vector3(0, 0.47, 0), A.glow(Color(0.85, 0.5, 0.2), 0.6), Vector3.ZERO, 28)
	# Floating bits in the stock.
	for k in 6:
		var a := float(k) * 1.1
		A.sphere(self, 0.025, POT + Vector3(cos(a) * 0.15, 0.475, sin(a) * 0.15), A.plain(Color(0.9, 0.75, 0.4), 0.5))
	# Ladle resting in the pot.
	_ladle = Node3D.new()
	add_child(_ladle)
	A.rod(_ladle, Vector3.ZERO, Vector3(0, 0.34, 0), 0.008, A.chrome())
	A.rod(_ladle, Vector3(0, 0.34, 0), Vector3(0.03, 0.37, 0), 0.008, A.chrome())
	A.cyl(_ladle, 0.011, 0.08, Vector3(0, 0.28, 0), A.wood(Color(0.25, 0.12, 0.06), 0.6), Vector3.ZERO, 8)
	var cup := A.sphere(_ladle, 0.05, Vector3(0, -0.02, 0), A.chrome())
	cup.scale = Vector3(1, 0.55, 1)
	_ladle.position = POT + Vector3(-0.05, 0.42, 0.1)
	_ladle.rotation = Vector3(0.75, 0, 0.35)
	_ladle_home = _ladle.transform
	for k in 8:
		_pot_steam.append(_puff(POT + Vector3(0, 0.55, 0), float(k) / 8.0))

	# Stack of clean bowls, chopstick cup, condiments.
	_stack_root = Node3D.new()
	_stack_root.position = STACK
	add_child(_stack_root)
	for k in 3:
		make_bowl(_stack_root).position.y = k * 0.05
	var cup2 := A.cyl(self, 0.04, 0.12, Vector3(31.92, TOP_Y + 0.06, 0.62), A.wood(Color(0.35, 0.18, 0.1), 0.6), Vector3.ZERO, 12)
	for k in 7:
		var a := float(k) * 0.9
		A.rod(self, Vector3(31.92 + cos(a) * 0.02, TOP_Y + 0.02, 0.62 + sin(a) * 0.02), Vector3(31.92 + cos(a) * 0.05, TOP_Y + 0.26, 0.62 + sin(a) * 0.05), 0.004, A.wood(Color(0.8, 0.6, 0.35), 0.4))
	cup2.name = "ChopstickCup"
	# Soy bottle and chilli jar.
	A.cyl(self, 0.03, 0.14, Vector3(31.96, TOP_Y + 0.07, 0.42), A.glass(Color(0.15, 0.05, 0.02, 0.85)), Vector3.ZERO, 12)
	A.mi(self, A.cyl_mesh(0.012, 0.03, 0.05, 12), Vector3(31.96, TOP_Y + 0.165, 0.42), A.plain(Color(0.8, 0.1, 0.1), 0.4))
	A.cyl(self, 0.035, 0.08, Vector3(31.96, TOP_Y + 0.04, 0.32), A.glass(Color(0.9, 0.2, 0.05, 0.8)), Vector3.ZERO, 12)
	A.cyl(self, 0.037, 0.02, Vector3(31.96, TOP_Y + 0.09, 0.32), A.metal(Color(0.8, 0.8, 0.8), 0.3), Vector3.ZERO, 12)
	# Chopstick rest at the seat.
	A.bbox(self, Vector3(0.03, 0.012, 0.05), STICKS_REST + Vector3(0.05, -0.01, 0), ceramic(Color(0.2, 0.3, 0.6)), 0.004)
	# Menu board on the back wall with a wooden frame.
	var bw := 40.0 - 0.22
	var mz := -1.05
	A.bbox(self, Vector3(0.06, 1.0, 1.6), Vector3(bw, 2.45, mz), A.wood(Color(0.35, 0.2, 0.12), 0.5), 0.02)
	A.mi(self, A.box_mesh(Vector3(0.02, 0.88, 1.46)), Vector3(bw - 0.03, 2.45, mz), A.plain(Color(0.06, 0.05, 0.04), 0.9))
	label(self, "MENU\nRUST RAMEN .... %d\nGEAR GYOZA ... SOLD OUT\nOIL TEA ...... ASK" % VendorLogic.ramen_price(), Vector3(bw - 0.045, 2.45, mz), Color(1.0, 0.85, 0.65), 22, 0.0055)


func _build_front() -> void:
	# Noren: four cloth panels hanging inside the stall front.
	var cloth := A.noren(Color(0.12, 0.16, 0.38))
	for k in 4:
		var n := Node3D.new()
		n.position = Vector3(31.15, 3.55, -1.4 + k * 0.93)
		add_child(n)
		var q := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.86, 0.8)
		q.mesh = qm
		q.material_override = cloth
		q.position = Vector3(0, -0.4, 0)
		q.rotation.y = -PI / 2
		n.add_child(q)
		_noren.append(n)
	A.cyl(self, 0.02, 3.8, Vector3(31.15, 3.56, 0), A.wood(Color(0.45, 0.3, 0.2), 0.5), Vector3(PI / 2, 0, 0), 8)
	label(self, "RUST  RAMEN", Vector3(31.12, 3.2, 0.0), Color(0.95, 0.92, 0.85), 40, 0.005).outline_size = 0
	# Ribbed paper lanterns either side of the name (never in front of it).
	for k in 2:
		var lz := -1.62 + k * 3.24
		var lp := Vector3(30.9, 3.0, lz)
		A.rod(self, lp + Vector3(0, 0.2, 0), lp + Vector3(0, 0.5, 0), 0.004, A.rubber())
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(1.0, 0.35, 0.2)
		m.emission_enabled = true
		m.emission = Color(1.0, 0.4, 0.2)
		m.emission_energy_multiplier = 1.8
		var lan := A.sphere(self, 0.2, lp, m)
		lan.scale = Vector3(1, 0.85, 1)
		for r in 4:
			var y := -0.1 + r * 0.07
			var rr := sqrt(maxf(0.0, 0.04 - y * y / 0.72)) + 0.002
			A.mi(self, A.torus_mesh(rr - 0.006, rr + 0.002), lp + Vector3(0, y, 0), A.plain(Color(0.1, 0.05, 0.03), 0.6))
		for cap: float in [-0.17, 0.17]:
			A.cyl(self, 0.07, 0.03, lp + Vector3(0, cap, 0), A.plain(Color(0.08, 0.06, 0.05), 0.5), Vector3.ZERO, 12)
		_lanterns.append(m)
	# Stools out front: chrome post, foot ring, red vinyl seat.
	for k in 3:
		var sp := Vector3(31.35, 0, -1.0 + k * 0.95)
		A.cyl(self, 0.18, 0.03, sp + Vector3(0, 0.015, 0), A.chrome(), Vector3.ZERO, 20)
		A.cyl(self, 0.03, 0.68, sp + Vector3(0, 0.36, 0), A.chrome(), Vector3.ZERO, 10)
		A.mi(self, A.torus_mesh(0.13, 0.15), sp + Vector3(0, 0.28, 0), A.chrome())
		var seat := A.plain(Color(0.65, 0.08, 0.06), 0.35)
		seat.clearcoat_enabled = true
		A.cyl(self, 0.19, 0.08, sp + Vector3(0, 0.73, 0), seat, Vector3.ZERO, 20)
		A.mi(self, A.torus_mesh(0.17, 0.2), sp + Vector3(0, 0.73, 0), seat)


func _build_bell() -> void:
	# Little brass hand bell on a wooden block, with an ORDER card.
	A.bbox(self, Vector3(0.14, 0.03, 0.14), BELL + Vector3(0, 0.015, 0), A.wood(Color(0.4, 0.22, 0.12), 0.7), 0.006)
	_bell = Node3D.new()
	_bell.position = BELL + Vector3(0, 0.03, 0)
	add_child(_bell)
	var dome := A.mi(_bell, A.cyl_mesh(0.025, 0.055, 0.07, 18), Vector3(0, 0.035, 0), A.brass())
	A.sphere(_bell, 0.012, Vector3(0, 0.075, 0), A.brass())
	A.cyl(_bell, 0.008, 0.06, Vector3(0, 0.1, 0), A.wood(Color(0.2, 0.1, 0.06), 0.6), Vector3.ZERO, 8)
	A.sphere(_bell, 0.016, Vector3(0, 0.135, 0), A.wood(Color(0.2, 0.1, 0.06), 0.6))
	var card := A.tag(self, BELL + Vector3(0.03, 0.32, 0.12), Vector2(0.2, 0.11), Color(0.95, 0.9, 0.78), 0.02)
	card.name = "OrderCard"
	label(self, "ORDER\n%d CR" % VendorLogic.ramen_price(), BELL + Vector3(0.025, 0.252, 0.12), Color(0.5, 0.08, 0.05), 20, 0.0016).outline_size = 0
	bell_click = HubClickable.make(self, Vector3(0.18, 0.2, 0.18), BELL + Vector3(0, 0.08, 0), "", func(_b: int, _p: Vector3) -> void: order())
	bell_click.highlight = dome
	_refresh_tip()


func _refresh_tip() -> void:
	if bell_click:
		bell_click.tooltip = "Ring for a bowl of Rust Ramen: %d Credits  [Enter]\nBowls eaten so far: %d" % [VendorLogic.ramen_price(), int(HubState.stats.get("ramen_bowls", 0))]


func _make_chopsticks() -> Node3D:
	var s := Node3D.new()
	var m := A.wood(Color(0.85, 0.65, 0.4), 0.5)
	A.rod(s, Vector3(0, 0, -0.012), Vector3(0.24, 0.0, -0.004), 0.0045, m)
	A.rod(s, Vector3(0, 0, 0.012), Vector3(0.24, 0.0, 0.004), 0.0045, m)
	A.rod(s, Vector3(0.0, 0, -0.012), Vector3(0.05, 0, -0.01), 0.0055, A.plain(Color(0.7, 0.1, 0.08), 0.4))
	A.rod(s, Vector3(0.0, 0, 0.012), Vector3(0.05, 0, 0.01), 0.0055, A.plain(Color(0.7, 0.1, 0.08), 0.4))
	# Rests pointing into the stall, tips toward the cook.
	return s


## Points the chopsticks at `tip`, held by a hand down and to the right.
func _aim_sticks(tip: Vector3) -> void:
	var hand := tip + Vector3(-0.16, -0.02, 0.15)
	var dir := (tip - hand).normalized()
	var up := Vector3.UP
	var z := dir.cross(up).normalized()
	_sticks.basis = Basis(dir, z.cross(dir), z)
	_sticks.position = tip - dir * 0.24


static func _soft_tex() -> Texture2D:
	return A._img_tex("steam", func() -> Image:
		var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 64:
				var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
				var a := clampf(1.0 - d, 0.0, 1.0)
				img.set_pixel(x, y, Color(1, 1, 1, a * a))
		return img)


func _puff(base: Vector3, off: float) -> MeshInstance3D:
	var p := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.3, 0.3)
	p.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_texture = _soft_tex()
	m.albedo_color = Color(1, 1, 1, 0.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.no_depth_test = false
	p.material_override = m
	p.position = base
	p.set_meta("base", base)
	p.set_meta("off", off)
	add_child(p)
	return p


# ------------------------------------------------------------------ flow
## Rings the bell and orders a bowl. Returns true if paid and cooking.
func order() -> bool:
	_ring()
	if phase != "":
		say("One at a time, %s! It's coming." % callsign(), 2.0)
		return false
	var line := VendorLogic.buy_ramen()
	if line == "":
		say("%d Credits a bowl, %s. Come back with Credits." % [VendorLogic.ramen_price(), callsign()], 3.0)
		return false
	last_line = line
	bites = 0
	HubFX.float_text(self, BELL + Vector3(0, 0.3, 0), "-%d CR" % VendorLogic.ramen_price(), HubUI.ACCENT, 56)
	say(String(["One Rust Ramen, coming up!", "Hai! Extra rust for %s." % callsign(), "Sit tight, %s." % callsign()][bowls_served % 3]), 2.0)
	_bowl = make_bowl(self)
	_bowl.scale = Vector3.ONE * 1.2
	_bowl.position = STACK + Vector3(0, 0.1, 0)
	_broth = null
	_food = null
	_set_phase("fetch")
	_refresh_tip()
	if is_mine():
		hub.set_hint(_hint())
	return true


func _ring() -> void:
	if _bell == null:
		return
	var tw := _bell.create_tween()
	tw.tween_property(_bell, "rotation:x", 0.35, 0.05)
	tw.tween_property(_bell, "rotation:x", -0.3, 0.08)
	tw.tween_property(_bell, "rotation:x", 0.0, 0.25).set_trans(Tween.TRANS_ELASTIC)
	HubFX.float_text(self, BELL + Vector3(0, 0.25, 0), "ding!", Color(1, 0.9, 0.5), 36, 0.15, 0.7)


func _set_phase(p: String) -> void:
	phase = p
	pt = 0.0
	match p:
		"ladle":
			keeper_act("ladle", PHASES["ladle"] / time_scale)
		"slide":
			say(last_line, 6.0)
			keeper_act("nod", 0.8)
		"eat":
			pass
		"done":
			HubFX.float_text(self, SEAT + Vector3(0, 0.3, 0), "ahh...", Color(1, 0.95, 0.8), 48)
		"":
			bowls_served += 1
			if is_mine():
				hub.set_hint(_hint())


func _next_phase() -> void:
	var i := ORDER.find(phase)
	if i < 0 or i == ORDER.size() - 1:
		_finish()
		return
	_set_phase(ORDER[i + 1])


## Clears the served bowl and returns to idle.
func _finish() -> void:
	if _bowl and is_instance_valid(_bowl):
		_bowl.queue_free()
	_bowl = null
	_broth = null
	_food = null
	if _noodle_bite and is_instance_valid(_noodle_bite):
		_noodle_bite.queue_free()
	_noodle_bite = null
	_sticks.position = STICKS_REST
	_sticks.rotation = Vector3.ZERO
	_ladle.transform = _ladle_home
	_set_phase("")
	_refresh_tip()


func _add_broth() -> void:
	var bm := A.plain(Color(0.95, 0.62, 0.28), 0.1).duplicate() as StandardMaterial3D
	bm.emission_enabled = true
	bm.emission = Color(0.6, 0.3, 0.08)
	bm.emission_energy_multiplier = 1.2
	_broth = A.mi(_bowl, A.cyl_mesh(0.1, 0.1, 0.004, 24), Vector3(0, 0.07, 0), bm)
	_broth.scale = Vector3(0.6, 1, 0.6)


func _add_food() -> void:
	_food = Node3D.new()
	_food.position.y = 0.074
	_bowl.add_child(_food)
	var noodle := A.plain(Color(0.98, 0.85, 0.45), 0.5)
	for k in 9:
		var r := 0.015 + k * 0.007
		var tor := A.mi(_food, A.torus_mesh(r, r + 0.006), Vector3(0.012 * sin(k * 1.7), 0.012 - k * 0.001, 0.012 * cos(k * 1.3)), noodle)
		tor.rotation = Vector3(0.25 * sin(k), k * 0.7, 0.2 * cos(k))
		tor.scale = Vector3(1, 0.6, 0.75)
	# Toppings: half egg, chashu slice, gear-shaped fishcake, nori, scallions.
	var egg := A.sphere(_food, 0.03, Vector3(0.04, 0.008, 0.045), A.plain(Color(0.98, 0.97, 0.94), 0.3))
	egg.scale = Vector3(1, 0.45, 1.25)
	A.sphere(_food, 0.016, Vector3(0.036, 0.018, 0.045), A.plain(Color(1.0, 0.62, 0.1), 0.3)).scale = Vector3(1, 0.4, 1.2)
	var pork := A.mi(_food, A.cyl_mesh(0.035, 0.035, 0.008, 16), Vector3(-0.04, 0.008, 0.035), A.plain(Color(0.72, 0.42, 0.32), 0.5))
	pork.rotation.z = 0.15
	A.mi(_food, A.torus_mesh(0.03, 0.036), Vector3(-0.04, 0.012, 0.035), A.plain(Color(0.45, 0.22, 0.15), 0.5)).scale = Vector3(1, 0.3, 1)
	var cake := A.mi(_food, A.cyl_mesh(0.025, 0.025, 0.008, 10), Vector3(0.0, 0.01, -0.05), A.plain(Color(0.98, 0.96, 0.95), 0.4))
	cake.name = "GearCake"
	A.mi(_food, A.torus_mesh(0.008, 0.013), Vector3(0.0, 0.015, -0.05), A.plain(Color(0.95, 0.35, 0.55), 0.4)).scale = Vector3(1, 0.3, 1)
	var nori := A.mi(_food, A.box_mesh(Vector3(0.004, 0.07, 0.06)), Vector3(0.075, 0.02, -0.03), A.plain(Color(0.08, 0.12, 0.08), 0.5))
	nori.rotation.z = 0.35
	for k in 9:
		var a := float(k) * 2.4
		A.mi(_food, A.cyl_mesh(0.005, 0.005, 0.004, 6), Vector3(cos(a) * 0.05, 0.016, sin(a) * 0.05), A.plain(Color(0.35, 0.75, 0.25), 0.5))
	_food.scale = Vector3.ONE * 0.01
	_food.create_tween().tween_property(_food, "scale", Vector3.ONE, 0.25 / time_scale).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	_t += delta
	_animate_ambient(delta)
	if phase == "":
		return
	pt += delta * time_scale
	var dur: float = PHASES[phase]
	var u := clampf(pt / dur, 0.0, 1.0)
	match phase:
		"fetch":
			_bowl.position = (STACK + Vector3(0, 0.1, 0)).lerp(PREP, u) + Vector3(0, sin(u * PI) * 0.12, 0)
		"ladle":
			_animate_ladle(u)
			if u > 0.8 and _broth == null:
				_add_broth()
			if _broth:
				_broth.scale = Vector3.ONE * lerpf(0.6, 1.0, clampf((u - 0.8) / 0.2, 0.0, 1.0))
		"top":
			if _food == null:
				_ladle.transform = _ladle_home
				_add_food()
		"slide":
			var e := ease(u, -2.0)
			_bowl.position = PREP.lerp(SEAT, e)
		"eat":
			_animate_eating(u)
		"done":
			if u > 0.5:
				_bowl.position = SEAT.lerp(PREP, ease((u - 0.5) * 2.0, -2.0)) + Vector3(0, sin((u - 0.5) * 2.0 * PI) * 0.06, 0)
	if pt >= dur:
		_next_phase()


func _animate_ladle(u: float) -> void:
	# pot -> dip -> over the bowl -> tip.
	var above_pot := POT + Vector3(0, 0.62, 0)
	var dip := POT + Vector3(0, 0.5, 0)
	var above_bowl := PREP + Vector3(0, 0.25, 0)
	var p: Vector3
	var tilt := 0.0
	if u < 0.25:
		p = above_pot.lerp(dip, u / 0.25)
	elif u < 0.4:
		p = dip.lerp(above_pot, (u - 0.25) / 0.15)
	elif u < 0.75:
		var v := (u - 0.4) / 0.35
		p = above_pot.lerp(above_bowl, v) + Vector3(0, sin(v * PI) * 0.1, 0)
	else:
		p = above_bowl
		tilt = clampf((u - 0.75) / 0.1, 0.0, 1.0) * 1.2
	_ladle.position = p + Vector3(0, 0.02, 0)
	_ladle.rotation = Vector3(tilt, 0, 0.15)


func _animate_eating(u: float) -> void:
	# Three bites: sticks dip, grab, lift toward the camera (the pilot's mouth).
	var per := 1.0 / 3.0
	var bite := mini(int(u / per), 2)
	var v := (u - bite * per) / per
	var in_bowl := SEAT + Vector3(0.02, 0.085, 0)
	var p: Vector3
	if v < 0.3:
		p = (STICKS_REST + Vector3(0.2, 0.05, 0) if bite == 0 else MOUTH).lerp(in_bowl, ease(v / 0.3, -2.0))
	elif v < 0.45:
		p = in_bowl + Vector3(0, -0.01 * sin((v - 0.3) / 0.15 * PI), 0)
	else:
		p = in_bowl.lerp(MOUTH, ease((v - 0.45) / 0.55, -2.0))
	_aim_sticks(p)
	if v >= 0.3 and v < 0.95:
		if _noodle_bite == null:
			_noodle_bite = Node3D.new()
			add_child(_noodle_bite)
			for k in 4:
				A.rod(_noodle_bite, Vector3(0, 0, -0.006 + k * 0.004), Vector3(0.01 * sin(k), -0.08 - k * 0.01, 0.004 * k), 0.003, A.plain(Color(0.98, 0.85, 0.45), 0.5))
		_noodle_bite.position = p
	elif _noodle_bite != null:
		_noodle_bite.queue_free()
		_noodle_bite = null
		if bite >= bites:
			bites = bite + 1
			HubFX.float_text(self, MOUTH + Vector3(0.4, -0.15, 0), ["slurp", "SLURRP", "mmm"][bite % 3], Color(1, 0.95, 0.8), 44, 0.2, 0.9)
			if _food:
				_food.scale = Vector3.ONE * (1.0 - 0.28 * bites)
			if _broth:
				_broth.position.y = 0.07 - 0.014 * bites
				_broth.scale = Vector3.ONE * (1.0 - 0.1 * bites)
	if u >= 0.999 and bites < 3:
		bites = 3


func _animate_ambient(_delta: float) -> void:
	var serving := _bowl != null and _broth != null
	for p in _pot_steam:
		_steam_puff(p, 1.0, POT + Vector3(0, 0.55, 0))
	for i in _bowl_steam.size():
		_steam_puff(_bowl_steam[i], 0.8 if serving else 0.0, (_bowl.global_position - global_position + Vector3(0, 0.1, 0)) if serving else Vector3.ZERO)
	if serving and _bowl_steam.is_empty():
		for k in 5:
			_bowl_steam.append(_puff(SEAT, float(k) / 5.0))
	for n in _noren.size():
		_noren[n].rotation.z = sin(_t * 1.3 + n * 0.8) * 0.05
	for i in _lanterns.size():
		_lanterns[i].emission_energy_multiplier = 1.7 + 0.3 * sin(_t * 2.0 + i * 1.7)


func _steam_puff(p: MeshInstance3D, strength: float, base: Vector3) -> void:
	var m := p.material_override as StandardMaterial3D
	if strength <= 0.0:
		m.albedo_color.a = 0.0
		return
	var off: float = p.get_meta("off")
	var u := fmod(_t * 0.4 + off, 1.0)
	p.position = base + Vector3(sin(u * 6.0 + off * 9.0) * 0.06, u * 0.9, cos(u * 5.0 + off * 7.0) * 0.06)
	p.scale = Vector3.ONE * (0.5 + u * 1.8)
	m.albedo_color.a = 0.42 * strength * (1.0 - u) * minf(1.0, u * 5.0)


# --------------------------------------------------------------- session
func open() -> void:
	_refresh_tip()
	focus(Hub.view(Vector3(30.75, 1.8, -0.02), Vector3(32.35, 1.27, -0.1)), _hint())
	if phase == "":
		say(String(["Irasshai, %s! Sit, sit.", "%s! Hungry? Ring the bell.", "Broth's been going since dawn, %s."][randi() % 3]) % callsign(), 3.5)


func _hint() -> String:
	if phase != "":
		return "Enjoy your bowl...    [Esc] leave"
	return "Click the brass bell to order a bowl (%d Cr)  [Enter]    [Esc] leave" % VendorLogic.ramen_price()


func handle_key(k: int) -> bool:
	if is_confirm(k):
		order()
		return true
	return false


func on_leave() -> void:
	# Already paid: you wolf it down on the way out.
	if phase != "":
		_finish()
