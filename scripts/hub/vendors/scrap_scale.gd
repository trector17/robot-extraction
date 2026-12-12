extends "res://scripts/hub/vendors/counter_base.gd"
## The Scrap Exchange, in the world: a big brass balance on the counter.
## Click the 10 / 50 / 100 / ALL weights to pile Scrap onto the scale (each
## weight hops onto the other pan and the beam settles), watch the readout,
## then pull the lever to convert. Flip the sign to buy Scrap back instead.
## Click a pan to take everything off.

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


func build() -> void:
	# Base and post.
	HubFX.box(self, Vector3(0.36, 0.05, 0.5), Vector3(PIVOT.x, TOP_Y + 0.025, PIVOT.z), Color(0.2, 0.16, 0.1))
	RobotBuilder.add_cylinder(self, 0.03, 0.6, Vector3(PIVOT.x, TOP_Y + 0.33, PIVOT.z), Vector3.ZERO, _brass)
	RobotBuilder.add_sphere(self, 0.045, PIVOT, _brass.lightened(0.2))
	_beam = Node3D.new()
	_beam.position = PIVOT
	add_child(_beam)
	HubFX.box(_beam, Vector3(0.04, 0.04, ARM * 2 + 0.06), Vector3.ZERO, _brass)
	var needle := HubFX.box(_beam, Vector3(0.012, 0.22, 0.012), Vector3(0, 0.12, 0), Color(0.9, 0.2, 0.15))
	needle.name = "Needle"
	HubFX.box(self, Vector3(0.01, 0.12, 0.2), PIVOT + Vector3(0.03, 0.28, 0), Color(0.9, 0.88, 0.8))
	for side in [-1, 1]:
		var pan := Node3D.new()
		add_child(pan)
		RobotBuilder.add_cylinder(pan, 0.2, 0.03, Vector3.ZERO, Vector3.ZERO, _brass.darkened(0.1))
		for a in 3:
			var ang := float(a) / 3.0 * TAU
			RobotBuilder.add_strut(pan, Vector3(cos(ang) * 0.17, 0.0, sin(ang) * 0.17), Vector3(0, 0.36, 0), 0.006, Color(0.3, 0.3, 0.3))
		_pans.append(pan)
		var pc := HubClickable.make(pan, Vector3(0.42, 0.2, 0.42), Vector3(0, 0.08, 0), "Take everything off the scale  [Backspace]", func(_b: int, _p: Vector3) -> void: clear_scale())
		pan_clicks.append(pc)
	_pan_scrap = Node3D.new()
	_pans[0].add_child(_pan_scrap)
	_pan_weights = Node3D.new()
	_pans[1].add_child(_pan_weights)
	_place_pans()

	# Your pile on a tray.
	HubFX.box(self, Vector3(0.6, 0.03, 0.7), PILE + Vector3(0, 0.0, 0), Color(0.25, 0.22, 0.2))
	_pile_root = Node3D.new()
	_pile_root.position = PILE + Vector3(0, 0.015, 0)
	add_child(_pile_root)
	pile_label = label(self, "", PILE + Vector3(-0.33, 0.06, 0), HubUI.GOOD, 22)

	# Weights row along the front edge.
	var sizes: Array[float] = [0.035, 0.05, 0.065, 0.08]
	for i in AMOUNTS.size():
		var amt := AMOUNTS[i]
		var p := Vector3(WEIGHT_X, TOP_Y, WEIGHT_Z[i])
		var r := sizes[i]
		var body := RobotBuilder.add_cylinder(self, r, r * 1.6, p + Vector3(0, r * 0.8, 0), Vector3.ZERO, _brass)
		RobotBuilder.add_cylinder(self, r * 0.35, r * 0.6, p + Vector3(0, r * 1.6 + r * 0.3, 0), Vector3.ZERO, _brass.darkened(0.2))
		label(self, ("ALL" if amt < 0 else str(amt)), p + Vector3(-r - 0.005, r * 0.8, 0), Color(0.15, 0.08, 0.02), 26).outline_size = 0
		var c := HubClickable.make(self, Vector3(0.2, 0.25, 0.2), p + Vector3(0, 0.1, 0), "", _on_weight.bind(amt))
		c.highlight = body
		weight_clicks.append(c)
	label(self, "WEIGHTS", Vector3(WEIGHT_X - 0.1, TOP_Y + 0.02, 0.86), HubUI.DIM, 18).rotation.x = -PI / 2.4

	# Lever.
	HubFX.box(self, Vector3(0.2, 0.12, 0.16), LEVER + Vector3(0, 0.06, 0), Color(0.25, 0.25, 0.28))
	_lever_arm = Node3D.new()
	_lever_arm.position = LEVER + Vector3(0, 0.1, 0)
	add_child(_lever_arm)
	HubFX.box(_lever_arm, Vector3(0.03, 0.42, 0.03), Vector3(0, 0.21, 0), Color(0.6, 0.6, 0.62))
	var knob := RobotBuilder.add_sphere(_lever_arm, 0.05, Vector3(0, 0.44, 0), Color(0.85, 0.15, 0.1))
	label(self, "PULL", LEVER + Vector3(-0.11, 0.08, 0), HubUI.ACCENT, 24)
	lever_click = HubClickable.make(_lever_arm, Vector3(0.14, 0.5, 0.14), Vector3(0, 0.28, 0), "Pull the lever to trade  [Enter]", func(_b: int, _p: Vector3) -> void: pull_lever())
	lever_click.highlight = knob

	# Readout board and the flip sign that changes direction.
	HubFX.box(self, Vector3(0.04, 0.42, 0.95), Vector3(32.78, TOP_Y + 1.05, -0.15), Color(0.03, 0.06, 0.04))
	readout = label(self, "", Vector3(32.75, TOP_Y + 1.05, -0.15), HubUI.GOOD, 34)
	_mode_card = Node3D.new()
	_mode_card.position = Vector3(32.62, TOP_Y + 0.42, -1.35)
	add_child(_mode_card)
	var card := HubFX.box(_mode_card, Vector3(0.03, 0.3, 0.62), Vector3.ZERO, Color(0.9, 0.88, 0.8))
	mode_label = label(_mode_card, "", Vector3(-0.02, 0, 0), Color.BLACK, 26)
	mode_label.outline_size = 0
	HubFX.box(self, Vector3(0.03, 0.27, 0.03), Vector3(32.62, TOP_Y + 0.135, -1.35), Color(0.3, 0.3, 0.3))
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
		var b := HubFX.box(root, Vector3(s, s * 0.6, s * 1.3), Vector3(cos(a) * d, h, sin(a) * d), Color.from_hsv(0.07, rng.randf_range(0.2, 0.5), rng.randf_range(0.35, 0.7)))
		b.rotation = Vector3(i * 0.7, i * 1.3, i * 0.4)


func _fill_weights() -> void:
	for c in _pan_weights.get_children():
		c.queue_free()
	var y := 0.015
	for i in mini(_weights_on.size(), 8):
		var amt := _weights_on[i]
		var r := 0.03 if amt == 10 else (0.045 if amt == 50 else (0.06 if amt == 100 else 0.07))
		RobotBuilder.add_cylinder(_pan_weights, r, 0.03, Vector3(0, y + 0.015, 0), Vector3.ZERO, _brass.lightened(0.05 * i))
		y += 0.03


func _hop_weight(amt: int) -> void:
	var i := AMOUNTS.find(amt)
	if i < 0:
		return
	var ghost := RobotBuilder.add_cylinder(self, 0.04, 0.05, Vector3(WEIGHT_X, TOP_Y + 0.1, WEIGHT_Z[i]), Vector3.ZERO, _brass)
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
	focus(Hub.view(Vector3(30.85, 1.95, -0.1), Vector3(32.45, 1.3, -0.1)), _hint())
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
