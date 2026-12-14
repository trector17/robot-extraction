extends "res://scripts/hub/vendors/counter_base.gd"
## The Scrap Exchange, in the world: a big brass balance on the counter.
## Click the 10 / 50 / 100 / ALL weights to pile Scrap onto the scale (each
## weight hops onto the other pan and the beam settles), watch the readout,
## then pull the lever to convert. Flip the sign to buy Scrap back instead.
## Click a pan to take everything off.

const A := preload("res://scripts/hub/vendors/vendor_art.gd")
const TOP_Y := 1.11
const PIVOT := Vector3(32.38, TOP_Y + 0.62, -0.15)
const ARM := 0.42
const PILE := Vector3(32.2, TOP_Y + 0.01, -1.35)
const WEIGHT_X := 31.98
const WEIGHT_Z: Array[float] = [0.5, 0.74, 0.98, 1.22]
const AMOUNTS: Array[int] = [10, 50, 100, -1]   # -1 = all
const LEVER := Vector3(32.4, TOP_Y, 1.62)

var mode: String = "sell"     # "sell" your Scrap, or "buy" it back
var on_scale: int = 0
var weight_clicks: Array[HubClickable] = []
var lever_click: HubClickable
var mode_click: HubClickable
var pan_clicks: Array[HubClickable] = []
var readout: Label3D
var pile_label: Label3D
var mode_label: Label3D
var _beam: Node3D
var _pans: Array[Node3D] = []
var _pile_root: Node3D
var _pan_scrap: Node3D
var _pan_weights: Node3D
var _lever_arm: Node3D
var _mode_card: Node3D
var _tilt: float = 0.0
var _tilt_v: float = 0.0
var _weights_on: Array[int] = []
var _brass := Color(0.78, 0.62, 0.28)
var _scrap_mats: Array[StandardMaterial3D] = [A.painted(Color(0.5, 0.33, 0.2), 0.7), A.metal(Color(0.55, 0.55, 0.58), 0.45), A.painted(Color(0.35, 0.3, 0.26), 0.6), A.metal(Color(0.7, 0.5, 0.3), 0.4), A.painted(Color(0.3, 0.4, 0.45), 0.5)]


## SELL-14: Tally's bubble sits above and to the right of the LED readout
## board (which stands between her and the counter camera), and draws on top.
func say(text: String, seconds: float = 3.5) -> void:
	bubble_h = 2.45
	super.say(text, seconds)
	if keeper.is_empty():
		return
	var l := (keeper["root"] as Node3D).get_node_or_null("SpeechBubble") as Label3D
	if l:
		l.global_position += global_transform.basis * Vector3(0, 0, 0.3)   # counter +z is screen right
		l.no_depth_test = true
		l.render_priority = 10


func build() -> void:
	var brass := A.brass()
	var dark_brass := A.metal(Color(0.55, 0.4, 0.2), 0.35)
	# Stepped wooden plinth, fluted brass column, pivot cap.
	A.bbox(self, Vector3(0.4, 0.04, 0.56), Vector3(PIVOT.x, TOP_Y + 0.02, PIVOT.z), A.wood(Color(0.3, 0.16, 0.1), 0.85), 0.01)
	A.bbox(self, Vector3(0.28, 0.04, 0.4), Vector3(PIVOT.x, TOP_Y + 0.06, PIVOT.z), A.wood(Color(0.3, 0.16, 0.1), 0.85), 0.01)
	A.cyl(self, 0.06, 0.03, Vector3(PIVOT.x, TOP_Y + 0.095, PIVOT.z), brass, Vector3.ZERO, 20)
	A.cyl(self, 0.03, 0.5, Vector3(PIVOT.x, TOP_Y + 0.35, PIVOT.z), brass, Vector3.ZERO, 16)
	for k in 6:
		var a := float(k) / 6.0 * TAU
		A.cyl(self, 0.006, 0.46, Vector3(PIVOT.x + cos(a) * 0.03, TOP_Y + 0.35, PIVOT.z + sin(a) * 0.03), dark_brass, Vector3.ZERO, 6)
	A.mi(self, A.torus_mesh(0.03, 0.045), Vector3(PIVOT.x, TOP_Y + 0.58, PIVOT.z), brass)
	A.sphere(self, 0.045, PIVOT, brass)
	A.sphere(self, 0.02, PIVOT + Vector3(0, 0.06, 0), brass)
	_beam = Node3D.new()
	_beam.position = PIVOT
	add_child(_beam)
	A.bbox(_beam, Vector3(0.035, 0.05, ARM * 2 + 0.02), Vector3.ZERO, brass, 0.01)
	for side: float in [-1.0, 1.0]:
		A.sphere(_beam, 0.028, Vector3(0, 0, side * (ARM + 0.02)), brass)
		A.mi(_beam, A.torus_mesh(0.012, 0.02), Vector3(0, -0.03, side * ARM), dark_brass).rotation.x = PI / 2
	var needle := A.mi(_beam, A.box_mesh(Vector3(0.008, 0.2, 0.012)), Vector3(-0.03, 0.12, 0), A.plain(Color(0.85, 0.15, 0.1), 0.3))
	needle.name = "Needle"
	# Dial face behind the needle, toward the plaza.
	var dial := MeshInstance3D.new()
	var dq := QuadMesh.new()
	dq.size = Vector2(0.3, 0.3)
	dial.mesh = dq
	dial.material_override = A.dial()
	dial.position = PIVOT + Vector3(-0.02, 0.15, 0)
	dial.rotation.y = -PI / 2
	add_child(dial)
	A.mi(self, A.torus_mesh(0.145, 0.16), PIVOT + Vector3(-0.015, 0.15, 0), brass).rotation.z = PI / 2
	A.cyl(self, 0.15, 0.01, PIVOT + Vector3(-0.01, 0.15, 0), A.painted(Color(0.1, 0.1, 0.1), 0.5), Vector3(0, 0, PI / 2), 24)
	var chain := A.metal(Color(0.6, 0.55, 0.45), 0.3)
	for side in [-1, 1]:
		var pan := Node3D.new()
		add_child(pan)
		A.mi(pan, A.cyl_mesh(0.2, 0.15, 0.035, 28), Vector3(0, 0.0, 0), brass)
		A.mi(pan, A.torus_mesh(0.19, 0.205), Vector3(0, 0.017, 0), brass)
		for a in 3:
			var ang := float(a) / 3.0 * TAU
			A.rod(pan, Vector3(cos(ang) * 0.18, 0.015, sin(ang) * 0.18), Vector3(0, 0.36, 0), 0.003, chain)
		A.sphere(pan, 0.015, Vector3(0, 0.36, 0), brass)
		_pans.append(pan)
		var pc := HubClickable.make(pan, Vector3(0.42, 0.2, 0.42), Vector3(0, 0.08, 0), "Take everything off the scale  [Backspace]", func(_b: int, _p: Vector3) -> void: clear_scale())
		pan_clicks.append(pc)
	_pan_scrap = Node3D.new()
	_pans[0].add_child(_pan_scrap)
	_pan_weights = Node3D.new()
	_pans[1].add_child(_pan_weights)
	_place_pans()

	# Your pile on a galvanised tray with a stencilled tag.
	A.bbox(self, Vector3(0.62, 0.025, 0.72), PILE, A.metal(Color(0.55, 0.56, 0.58), 0.45), 0.006)
	for sd: float in [-1.0, 1.0]:
		A.bbox(self, Vector3(0.62, 0.05, 0.015), PILE + Vector3(0, 0.03, sd * 0.355), A.metal(Color(0.6, 0.6, 0.62), 0.4), 0.004)
		A.bbox(self, Vector3(0.015, 0.05, 0.72), PILE + Vector3(sd * 0.305, 0.03, 0), A.metal(Color(0.6, 0.6, 0.62), 0.4), 0.004)
	_pile_root = Node3D.new()
	_pile_root.position = PILE + Vector3(0, 0.015, 0)
	add_child(_pile_root)
	pile_label = label(self, "", PILE + Vector3(-0.33, 0.08, 0), HubUI.GOOD, 22)

	# Weights on a felt-lined wooden rack along the front edge.
	A.bbox(self, Vector3(0.2, 0.02, 0.98), Vector3(WEIGHT_X, TOP_Y + 0.01, 0.86), A.wood(Color(0.32, 0.17, 0.1), 0.8), 0.006)
	A.mi(self, A.box_mesh(Vector3(0.17, 0.004, 0.94)), Vector3(WEIGHT_X, TOP_Y + 0.021, 0.86), A.plain(Color(0.35, 0.05, 0.08), 1.0))
	var sizes: Array[float] = [0.035, 0.05, 0.065, 0.08]
	for i in AMOUNTS.size():
		var amt := AMOUNTS[i]
		var p := Vector3(WEIGHT_X, TOP_Y + 0.023, WEIGHT_Z[i])
		var r := sizes[i]
		var body := A.cyl(self, r, r * 1.5, p + Vector3(0, r * 0.75, 0), brass, Vector3.ZERO, 20)
		A.mi(self, A.torus_mesh(r * 0.92, r * 1.02), p + Vector3(0, r * 1.5, 0), dark_brass)
		A.cyl(self, r * 0.32, r * 0.5, p + Vector3(0, r * 1.75, 0), dark_brass, Vector3.ZERO, 12)
		A.sphere(self, r * 0.42, p + Vector3(0, r * 2.05, 0), brass)
		var wl := label(self, ("ALL" if amt < 0 else str(amt)), p + Vector3(-r - 0.004, r * 0.75, 0), Color(1.0, 0.93, 0.7), 30, 0.0016 + r * 0.012)
		wl.outline_size = 6
		var c := HubClickable.make(self, Vector3(0.2, 0.25, 0.22), p + Vector3(0, 0.1, 0), "", _on_weight.bind(amt))
		c.highlight = body
		weight_clicks.append(c)
	var wlab := label(self, "WEIGHTS", Vector3(WEIGHT_X - 0.105, TOP_Y + 0.03, 0.86), Color(0.95, 0.85, 0.6), 18)
	wlab.rotation = Vector3(-PI / 2, -PI / 2, 0)

	# Lever in a riveted housing with a slot.
	A.bbox(self, Vector3(0.2, 0.14, 0.18), LEVER + Vector3(0, 0.07, 0), A.painted(Color(0.22, 0.24, 0.26), 0.45), 0.015)
	A.mi(self, A.box_mesh(Vector3(0.14, 0.004, 0.03)), LEVER + Vector3(0, 0.142, 0), A.plain(Color(0.02, 0.02, 0.02), 0.9))
	var lr: Array[Vector3] = []
	for sx: float in [-0.085, 0.085]:
		for sz: float in [-0.075, 0.075]:
			lr.append(LEVER + Vector3(sx, 0.141, sz))
	A.rivets(self, lr, Vector3.UP, 0.008)
	_lever_arm = Node3D.new()
	_lever_arm.position = LEVER + Vector3(0, 0.12, 0)
	add_child(_lever_arm)
	A.cyl(_lever_arm, 0.014, 0.42, Vector3(0, 0.21, 0), A.chrome(), Vector3.ZERO, 10)
	A.cyl(_lever_arm, 0.03, 0.04, Vector3(0, 0.0, 0), A.metal(Color(0.4, 0.4, 0.42), 0.3), Vector3(PI / 2, 0, 0), 14)
	var knob_m := A.plain(Color(0.85, 0.12, 0.08), 0.2)
	knob_m.clearcoat_enabled = true
	var knob := A.sphere(_lever_arm, 0.05, Vector3(0, 0.44, 0), knob_m)
	label(self, "PULL", LEVER + Vector3(-0.105, 0.075, 0), HubUI.ACCENT, 24)
	lever_click = HubClickable.make(_lever_arm, Vector3(0.14, 0.5, 0.14), Vector3(0, 0.28, 0), "Pull the lever to trade  [Enter]", func(_b: int, _p: Vector3) -> void: pull_lever())
	lever_click.highlight = knob

	# LED readout in a bezel, on posts, and the flip sign that changes direction.
	A.bbox(self, Vector3(0.06, 0.48, 1.02), Vector3(32.8, TOP_Y + 1.05, -0.15), A.painted(Color(0.12, 0.12, 0.13), 0.4), 0.02)
	A.mi(self, A.box_mesh(Vector3(0.01, 0.4, 0.94)), Vector3(32.765, TOP_Y + 1.05, -0.15), A.plain(Color(0.01, 0.04, 0.02), 0.1))
	for z: float in [-0.55, 0.25]:
		A.rod(self, Vector3(32.8, TOP_Y + 0.8, z), Vector3(32.8, TOP_Y, z), 0.012, A.metal(Color(0.4, 0.4, 0.42), 0.35))
	readout = label(self, "", Vector3(32.755, TOP_Y + 1.05, -0.15), HubUI.GOOD, 34)
	_mode_card = Node3D.new()
	_mode_card.position = Vector3(32.62, TOP_Y + 0.42, -1.35)
	add_child(_mode_card)
	var card := A.bbox(_mode_card, Vector3(0.025, 0.3, 0.62), Vector3.ZERO, A.plain(Color(0.92, 0.9, 0.82), 0.7), 0.006)
	A.mi(_mode_card, A.box_mesh(Vector3(0.027, 0.27, 0.59)), Vector3.ZERO, A.plain(Color(0.2, 0.45, 0.25), 0.7)).scale = Vector3(1, 1, 1)
	A.mi(_mode_card, A.box_mesh(Vector3(0.029, 0.25, 0.57)), Vector3.ZERO, A.plain(Color(0.92, 0.9, 0.82), 0.7))
	mode_label = label(_mode_card, "", Vector3(-0.016, 0, 0), Color(0.1, 0.1, 0.1), 26)
	mode_label.outline_size = 0
	A.rod(self, Vector3(32.62, TOP_Y, -1.35), Vector3(32.62, TOP_Y + 0.27, -1.35), 0.01, A.metal(Color(0.4, 0.4, 0.42), 0.35))
	A.cyl(self, 0.05, 0.012, Vector3(32.62, TOP_Y + 0.006, -1.35), A.metal(Color(0.4, 0.4, 0.42), 0.35))
	mode_click = HubClickable.make(_mode_card, Vector3(0.1, 0.34, 0.66), Vector3.ZERO, "Flip the sign: sell Scrap / buy Scrap  [Tab]", func(_b: int, _p: Vector3) -> void: flip_mode())
	mode_click.highlight = card
	refresh()


# ------------------------------------------------------------------ logic
func _on_weight(_b: int, _p: Vector3, amt: int) -> void:
	add_weight(amt)


## Room left to add in the current direction.
func room() -> int:
	if mode == "sell":
		return maxi(0, GameState.scrap - on_scale)
	return maxi(0, HubState.credits / VendorLogic.scrap_buy_rate() - on_scale)


## Puts `amt` Scrap (-1 = all you can) on the scale. Returns the amount added.
func add_weight(amt: int) -> int:
	var r := room()
	if r <= 0:
		if mode == "sell":
			say("Your pile's empty, %s. Go scrap something." % callsign(), 3.0)
		else:
			say("You can't afford any more than that, %s." % callsign(), 3.0)
		return 0
	var add := r if amt < 0 else mini(amt, r)
	if amt > 0 and amt > r:
		say("You've only got room for %d more." % r, 2.5)
	on_scale += add
	_weights_on.append(amt)
	_kick(-0.35)
	_hop_weight(amt)
	refresh()
	return add


func clear_scale() -> void:
	if on_scale == 0:
		return
	on_scale = 0
	_weights_on.clear()
	_kick(0.2)
	refresh()


func flip_mode() -> void:
	clear_scale()
	mode = "buy" if mode == "sell" else "sell"
	var tw := _mode_card.create_tween()
	tw.tween_property(_mode_card, "rotation:x", PI / 2, 0.12)
	tw.tween_callback(refresh)
	tw.tween_property(_mode_card, "rotation:x", 0.0, 0.12)
	say("Buying back? It's %d Credits a piece. The spread keeps the lights on." % VendorLogic.scrap_buy_rate() if mode == "buy" else "Selling it is. %d Credits a piece." % VendorLogic.scrap_rate(), 3.5)
	if is_mine():
		hub.set_hint(_hint())


## Converts what's on the scale. Returns Credits (sell) or Scrap (buy) moved.
func pull_lever() -> int:
	var tw := _lever_arm.create_tween()
	tw.tween_property(_lever_arm, "rotation:z", 0.9, 0.15).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(_lever_arm, "rotation:z", 0.0, 0.4).set_trans(Tween.TRANS_ELASTIC)
	if on_scale <= 0:
		say("Scale's empty. Put a weight on, %s." % callsign(), 2.5)
		return 0
	var n := on_scale
	var result := 0
	if mode == "sell":
		result = VendorLogic.sell_scrap(n)
		if result > 0:
			HubFX.float_text(self, PIVOT + Vector3(-0.1, 0.35, 0), "+%d CR" % result, HubUI.ACCENT, 70, 0.5, 2.0)
			say(String(["Weighed and paid. %d Scrap, %d Credits." , "Lovely heavy stuff. %d Scrap for %d Credits.", "%d Scrap in, %d Credits out. Next!"][randi() % 3]) % [n, result], 3.5)
			_dump_pan(Vector3(33.4, TOP_Y + 0.2, -0.5))
	else:
		result = VendorLogic.buy_scrap(n)
		if result > 0:
			HubFX.float_text(self, PIVOT + Vector3(-0.1, 0.35, 0), "-%d CR" % (n * VendorLogic.scrap_buy_rate()), HubUI.BAD, 64, 0.5, 2.0)
			HubFX.float_text(self, PILE + Vector3(0, 0.3, 0), "+%d SCRAP" % n, HubUI.GOOD, 56, 0.4, 2.0)
			say("%d Scrap, all yours. Mind the sharp bits." % n, 3.0)
			_dump_pan(PILE + Vector3(0, 0.1, 0))
	if result <= 0:
		say("That doesn't add up any more. Let's start over.", 2.5)
	on_scale = 0
	_weights_on.clear()
	keeper_act("nod", 0.8)
	refresh()
	return result


func refresh() -> void:
	var rate := VendorLogic.scrap_rate() if mode == "sell" else VendorLogic.scrap_buy_rate()
	if mode == "sell":
		readout.text = "ON SCALE  %d SC\nYOU GET  %d CR" % [on_scale, on_scale * rate]
		mode_label.text = "WE BUY SCRAP\n1 SC = %d CR" % rate
	else:
		readout.text = "ON SCALE  %d SC\nCOST  %d CR" % [on_scale, on_scale * rate]
		mode_label.text = "WE SELL SCRAP\n1 SC = %d CR" % rate
	readout.modulate = HubUI.GOOD if mode == "sell" else HubUI.ACCENT
	var mine := GameState.scrap - (on_scale if mode == "sell" else 0)
	pile_label.text = "YOUR SCRAP  %d" % mine
	for i in weight_clicks.size():
		var amt := AMOUNTS[i]
		var a := room() if amt < 0 else amt
		var verb := "Put %d of your Scrap on the scale (+%d CR)" if mode == "sell" else "Put %d of the Exchange's Scrap on the scale (-%d CR)"
		weight_clicks[i].tooltip = (verb % [a, a * rate]) + "  [%d]" % (i + 1)
	_fill(_pile_root, int(ceil(mine / 8.0)), 0.26, 77)
	_fill(_pan_scrap, int(ceil(on_scale / 8.0)), 0.14, 91)
	_fill_weights()


## A mound of little scrap bits (capped) under `root`.
func _fill(root: Node3D, count: int, radius: float, seed_v: int) -> void:
	count = clampi(count, 0, 48)
	while root.get_child_count() > count:
		var c := root.get_child(root.get_child_count() - 1)
		root.remove_child(c)
		c.queue_free()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	for i in root.get_child_count():
		rng.randf()
		rng.randf()
		rng.randf()
		rng.randf()
	for i in range(root.get_child_count(), count):
		var a := rng.randf() * TAU
		var d := sqrt(rng.randf()) * radius
		var h := (1.0 - d / radius) * minf(0.16, 0.02 + count * 0.003) + 0.02
		var s := rng.randf_range(0.03, 0.06)
		var b := A.bbox(root, Vector3(s, s * 0.6, s * 1.3), Vector3(cos(a) * d, h, sin(a) * d), _scrap_mats[i % _scrap_mats.size()], 0.006)
		b.rotation = Vector3(i * 0.7, i * 1.3, i * 0.4)


func _fill_weights() -> void:
	for c in _pan_weights.get_children():
		c.queue_free()
	var y := 0.015
	for i in mini(_weights_on.size(), 8):
		var amt := _weights_on[i]
		var r := 0.03 if amt == 10 else (0.045 if amt == 50 else (0.06 if amt == 100 else 0.07))
		A.cyl(_pan_weights, r, 0.03, Vector3(0, y + 0.015, 0), A.brass(), Vector3.ZERO, 16)
		y += 0.03


func _hop_weight(amt: int) -> void:
	var i := AMOUNTS.find(amt)
	if i < 0:
		return
	var ghost := A.cyl(self, 0.04, 0.05, Vector3(WEIGHT_X, TOP_Y + 0.1, WEIGHT_Z[i]), A.brass(), Vector3.ZERO, 16)
	var tw := hop(ghost, _pans[1].position + Vector3(0, 0.05, 0), 0.35, 0.3)
	tw.tween_callback(ghost.queue_free)


func _dump_pan(to: Vector3) -> void:
	for c in _pan_scrap.get_children():
		var n := c as Node3D
		var gp := n.global_position
		n.reparent(self)
		n.global_position = gp
		var tw := hop(n, to + Vector3(randf_range(-0.1, 0.1), 0, randf_range(-0.1, 0.1)), randf_range(0.3, 0.5), 0.25)
		tw.tween_callback(n.queue_free)


func _kick(amount: float) -> void:
	_tilt_v += amount * 6.0


func _place_pans() -> void:
	var b := Basis(Vector3.RIGHT, _tilt)
	_beam.rotation.x = _tilt
	for i in _pans.size():
		var side := -1.0 if i == 0 else 1.0
		_pans[i].position = PIVOT + b * Vector3(0, 0, side * ARM) - Vector3(0, 0.36, 0)


func _process(delta: float) -> void:
	# Damped spring back to level after each weight lands.
	_tilt_v += -_tilt * 40.0 * delta - _tilt_v * 5.0 * delta
	_tilt = clampf(_tilt + _tilt_v * delta, -0.35, 0.35)
	if _beam:
		_place_pans()


# --------------------------------------------------------------- session
func open() -> void:
	on_scale = 0
	_weights_on.clear()
	refresh()
	focus(Hub.view(Vector3(30.25, 2.1, 0.05), Vector3(32.5, 1.42, 0.1)), _hint())
	say("Scrap in, Credits out, %s. Pile it on the scale." % callsign(), 3.5)


func _hint() -> String:
	return "Click a weight [1-4] to load the scale    PULL the lever [Enter]    click a pan to clear [Backspace]    flip the sign to buy/sell [Tab]    [Esc] leave"


func handle_key(k: int) -> bool:
	if k >= KEY_1 and k <= KEY_4:
		add_weight(AMOUNTS[k - KEY_1])
		return true
	if is_confirm(k):
		pull_lever()
		return true
	if k == KEY_BACKSPACE:
		clear_scale()
		return true
	if k == KEY_TAB:
		flip_mode()
		return true
	return false


func on_leave() -> void:
	on_scale = 0
	_weights_on.clear()
	refresh()
