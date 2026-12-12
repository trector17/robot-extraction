class_name CasinoCashier
extends Node3D
## The cashier window of the Lucky Bolt, in the world. Walk up and the
## camera settles on the counter: bill stacks (50/100/500/1000 Credits) on
## the left buy Chips, your own chip stacks on the right cash them out. The
## cashier behind the glass slides chips (or a Credits slip) through the pass
## slot and talks in a speech bubble. A small lit sign shows how many Chips
## you can still buy today. Wallet changes go through HubState.buy_chips /
## cash_out_chips, so the daily cap and 10% fee are the tested rules.
##
## Local frame: origin on the floor under the pass slot, +Z = player side.

const BUY_PRESETS: Array[int] = [50, 100, 500, 1000]
const CASHOUT_PRESETS: Array[int] = [50, 100, 500, -1]   # -1 = all
const TOP_Y := 1.165
const PICKUP := Vector3(0.0, TOP_Y, 0.22)
const TELLER := Vector3(0.0, TOP_Y, -0.62)
const AUTO_COLLECT := 2.6
const GOLD := Color(0.95, 0.75, 0.3)
const BILL := Color(0.35, 0.62, 0.38)
const EYE := Vector3(0.0, 2.0, 1.95)
const LOOK := Vector3(0.0, 1.3, 0.05)

var hub: Hub
var teller: Node3D                      # the cashier NPC (speech bubbles)
var buy_buttons: Dictionary = {}        # amount -> HubClickable
var cash_buttons: Dictionary = {}       # amount (-1 = all) -> HubClickable
var pending: Array[Node3D] = []         # chip stacks / slips waiting on your side
var using: bool = false
var last_line: String = ""

var _plaques: Dictionary = {}           # amount -> Node3D
var _your_root: Node3D
var _cap_label: Label3D
var _wallet_label: Label3D
var _cap_glow: MeshInstance3D


static func make(p_hub: Hub, p_teller: Node3D) -> CasinoCashier:
	var c := CasinoCashier.new()
	c.hub = p_hub
	c.teller = p_teller
	return c


func _ready() -> void:
	_build()
	refresh()
	if not HubState.wallet_changed.is_connected(refresh):
		HubState.wallet_changed.connect(refresh)


# ================================================================ building
func _build() -> void:
	var bx := CasinoSlotMachine.bx
	# Player-side ledge (extends the gold counter top toward you).
	bx.call(self, Vector3(2.4, 0.06, 0.5), Vector3(0, TOP_Y - 0.03, 0.6), Color(0.28, 0.16, 0.08))
	bx.call(self, Vector3(2.4, 0.012, 0.5), Vector3(0, TOP_Y - 0.002, 0.6), Color(0.09, 0.22, 0.14))   # green leather
	bx.call(self, Vector3(2.4, 0.02, 0.02), Vector3(0, TOP_Y, 0.85), GOLD)
	# Cashier's work surface behind the pass slot.
	bx.call(self, Vector3(1.8, TOP_Y, 0.7), Vector3(0, TOP_Y / 2, -0.7), Color(0.28, 0.16, 0.08))
	bx.call(self, Vector3(1.8, 0.012, 0.7), Vector3(0, TOP_Y, -0.7), Color(0.09, 0.22, 0.14))
	# Glass window with a brass frame and the pass slot underneath.
	var glass := MeshInstance3D.new()
	var gm := BoxMesh.new()
	gm.size = Vector3(1.7, 1.4, 0.02)
	glass.mesh = gm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.6, 0.85, 0.9, 0.12)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.05
	mat.metallic_specular = 1.0
	glass.material_override = mat
	glass.position = Vector3(0, 2.18, -0.15)
	add_child(glass)
	bx.call(self, Vector3(1.8, 0.05, 0.06), Vector3(0, 1.46, -0.15), GOLD)
	bx.call(self, Vector3(1.8, 0.05, 0.06), Vector3(0, 2.9, -0.15), GOLD)
	for sx in [-0.88, 0.88]:
		bx.call(self, Vector3(0.05, 1.5, 0.06), Vector3(sx, 2.18, -0.15), GOLD)
	bx.call(self, Vector3(0.8, 0.012, 0.3), Vector3(0, TOP_Y + 0.001, -0.15), Color(0.05, 0.05, 0.06))  # pass slot tray
	var plate := CasinoSlotMachine.label(self, "CHIPS  1 Cr each      CASH OUT  90%", Vector3(0, 1.395, -0.11), Color(1.0, 0.9, 0.6), 34, 0.0014)
	plate.outline_size = 4

	# Bill stacks (buy Chips): a tent card with the price behind each.
	for k in BUY_PRESETS.size():
		var amt := BUY_PRESETS[k]
		var p := Vector3(-1.02 + k * 0.25, TOP_Y, 0.62)
		var node := Node3D.new()
		node.position = p
		add_child(node)
		_plaques[amt] = node
		var layers := [1, 2, 4, 6][k] as int
		var top_mesh: MeshInstance3D
		for l in layers:
			top_mesh = bx.call(node, Vector3(0.17, 0.011, 0.085), Vector3(randf_range(-0.004, 0.004), 0.006 + l * 0.012, randf_range(-0.003, 0.003)), BILL.lightened(0.06 * (l % 2)))
		bx.call(node, Vector3(0.03, 0.012 * layers + 0.004, 0.088), Vector3(0, 0.006 * layers + 0.002, 0), Color(0.95, 0.92, 0.8))  # paper band
		var tent := bx.call(node, Vector3(0.17, 0.08, 0.008), Vector3(0, 0.07, -0.08), Color(0.08, 0.06, 0.05)) as MeshInstance3D
		tent.rotation.x = -0.35
		var l3 := CasinoSlotMachine.label(node, "%d Cr" % amt, Vector3(0, 0.072, -0.074), Color(0.6, 1.0, 0.65), 44, 0.0012)
		l3.rotation.x = -0.35
		var c := HubClickable.make(node, Vector3(0.2, 0.12, 0.2), Vector3(0, 0.05, -0.02), "Buy %d Chips for %d Credits  [%d]" % [amt, amt, k + 1], func(_b: int, _p: Vector3) -> void: buy(amt))
		c.highlight = top_mesh
		buy_buttons[amt] = c
	var buy_lbl := CasinoSlotMachine.label(self, "BUY CHIPS", Vector3(-0.645, TOP_Y + 0.005, 0.79), Color(0.6, 1.0, 0.65), 36, 0.0013)
	buy_lbl.rotation.x = -PI / 2
	var out_lbl := CasinoSlotMachine.label(self, "CASH OUT  (your chips)", Vector3(0.645, TOP_Y + 0.005, 0.79), Color(1.0, 0.85, 0.4), 36, 0.0013)
	out_lbl.rotation.x = -PI / 2

	# Your chips (cash out), rebuilt on every wallet change.
	_your_root = Node3D.new()
	add_child(_your_root)

	# Lit daily-cap sign and a brass wallet plate on the back of the counter.
	var sign := Node3D.new()
	sign.position = Vector3(0.64, TOP_Y, 0.02)
	add_child(sign)
	bx.call(sign, Vector3(0.44, 0.02, 0.06), Vector3(0, 0.01, 0), GOLD)
	_cap_glow = bx.call(sign, Vector3(0.42, 0.13, 0.02), Vector3(0, 0.085, 0), Color(0.05, 0.2, 0.12), 0.6)
	var cap_title := CasinoSlotMachine.label(sign, "TODAY'S CHIP LIMIT", Vector3(0, 0.125, 0.012), Color(0.7, 1.0, 0.8), 24, 0.0011)
	cap_title.outline_size = 2
	_cap_label = CasinoSlotMachine.label(sign, "", Vector3(0, 0.07, 0.012), Color(0.5, 1.0, 0.6), 40, 0.0012)
	var wp := Node3D.new()
	wp.position = Vector3(-0.64, TOP_Y, 0.02)
	add_child(wp)
	bx.call(wp, Vector3(0.44, 0.13, 0.02), Vector3(0, 0.085, 0), Color(0.35, 0.25, 0.1))
	_wallet_label = CasinoSlotMachine.label(wp, "", Vector3(0, 0.085, 0.012), Color(1.0, 0.92, 0.7), 28, 0.0011)


## Rebuilds your chip stacks and the signs from HubState.
func refresh() -> void:
	if _your_root == null:
		return
	for c in _your_root.get_children():
		c.queue_free()
	cash_buttons.clear()
	for k in CASHOUT_PRESETS.size():
		var amt := CASHOUT_PRESETS[k]
		var n := HubState.chips if amt < 0 else amt
		var p := Vector3(0.27 + k * 0.25, TOP_Y, 0.62)
		var slot := Node3D.new()
		slot.position = p
		_your_root.add_child(slot)
		var have := HubState.chips >= n and n > 0
		var felt := CasinoSlotMachine.disc(slot, 0.06, 0.004, Vector3(0, 0.003, 0), Color(0.12, 0.3, 0.2) if have else Color(0.1, 0.12, 0.11))
		felt.rotation.x = 0.0
		if have:
			HubChips.build_stack(slot, n, Vector3(0, 0.004, 0), 2.0)
		var recv := int(floor(n * HubState.CHIP_PRICE * (1.0 - HubState.CASHOUT_FEE)))
		var txt := ("ALL %d" % n if amt < 0 else "%d" % n) + ("\n-> %d Cr" % recv if have else "\n(not enough)")
		if amt < 0 and n <= 0:
			txt = "ALL\n(no chips)"
		var l := CasinoSlotMachine.label(slot, txt, Vector3(0, 0.03, 0.09), Color(1.0, 0.88, 0.5) if have else Color(0.55, 0.55, 0.55), 30, 0.0011)
		l.rotation.x = -1.0
		var tip := ("Cash out %d Chips for %d Credits (10%% fee)  [%d]" % [n, recv, k + 5]) if have else "You don't have %s Chips" % ("any" if amt < 0 else str(n))
		var c := HubClickable.make(slot, Vector3(0.18, 0.16, 0.18), Vector3(0, 0.06, 0), tip, func(_b: int, _p: Vector3) -> void: cash_out(amt))
		cash_buttons[amt] = c
	var left := HubState.chips_left_today()
	_cap_label.text = "%d / %d left" % [left, HubState.DAILY_CHIP_CAP]
	_cap_label.modulate = Color(0.5, 1.0, 0.6) if left > 0 else Color(1.0, 0.35, 0.3)
	_cap_glow.material_override = CasinoSlotMachine.mat(Color(0.05, 0.2, 0.12) if left > 0 else Color(0.25, 0.04, 0.04), 0.6)
	_wallet_label.text = "CREDITS  %d\nCHIPS  %d" % [HubState.credits, HubState.chips]


# ================================================================ actions
## Buys Chips with a bill stack. Returns the Chips bought.
func buy(amt: int) -> int:
	var got := HubState.buy_chips(amt)
	if got <= 0:
		if HubState.chips_left_today() <= 0:
			_say("That's today's chip limit, friend. The cage reopens for you tomorrow.")
		else:
			_say("Those bills look a little... imaginary. You'll need Credits.")
		return 0
	var plaque: Node3D = _plaques.get(amt)
	if plaque:
		# A copy of the bills slides through the slot to the cashier.
		var bills := Node3D.new()
		bills.position = plaque.position
		add_child(bills)
		CasinoSlotMachine.bx(bills, Vector3(0.17, 0.03, 0.085), Vector3(0, 0.015, 0), BILL)
		var tw := bills.create_tween()
		tw.tween_property(bills, "position", Vector3(plaque.position.x * 0.3, TOP_Y, -0.15), 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(bills, "position", TELLER + Vector3(-0.3, 0, 0), 0.25)
		tw.tween_callback(bills.queue_free)
	var stack := CasinoSlotMachine.build_tray_pile(self, got, TELLER)
	stack.visible = false
	_send_to_player(stack, "Collect %d Chips" % got, 0.45)
	var line := "Here's %d Chips. Good luck out there!" % got
	if got < amt:
		line = "I can only do %d Chips today. Here you go." % got
	_say(line)
	refresh()
	return got


## Cashes out a stack of your chips (-1 = all). Returns Credits received.
func cash_out(amt: int) -> int:
	var n := HubState.chips if amt < 0 else amt
	if n <= 0 or HubState.chips < n:
		_say("You'll need %s Chips on the counter first." % ("some" if amt < 0 else str(n)))
		return 0
	var from := Vector3(0.27 + CASHOUT_PRESETS.find(amt) * 0.25, TOP_Y + 0.004, 0.62)
	var got := HubState.cash_out_chips(n)
	if got <= 0:
		return 0
	var fee := n - got
	# Your stack slides across to the cashier...
	var stack := HubChips.build_stack(self, n, from, 2.0)
	var tw := HubChips.slide(stack, Vector3(0.15, TOP_Y, -0.15), 0.35)
	tw.tween_property(stack, "position", TELLER + Vector3(0.25, 0, 0), 0.3)
	tw.tween_callback(stack.queue_free)
	# ...and a Credits slip comes back.
	var slip := Node3D.new()
	slip.position = TELLER
	add_child(slip)
	CasinoSlotMachine.bx(slip, Vector3(0.24, 0.012, 0.13), Vector3(0, 0.006, 0), Color(0.95, 0.93, 0.85))
	CasinoSlotMachine.bx(slip, Vector3(0.22, 0.013, 0.012), Vector3(0, 0.0065, -0.045), Color(0.2, 0.55, 0.3))
	var sl := CasinoSlotMachine.label(slip, "%d Cr" % got, Vector3(0, 0.014, 0.01), Color(0.1, 0.3, 0.12), 56, 0.0016)
	sl.rotation.x = -PI / 2
	sl.outline_size = 0
	slip.visible = false
	_send_to_player(slip, "Take your %d Credits" % got, 0.7)
	_say("%d Chips... that's %d Credits after the 10%% house fee (%d). Come back soon!" % [n, got, fee])
	refresh()
	return got


## Slides a stack/slip from the cashier side to your pickup spot. Click it
## to take it, or it comes to you after a moment.
func _send_to_player(node: Node3D, tip: String, delay: float) -> void:
	pending.append(node)
	var dest := PICKUP + Vector3(randf_range(-0.12, 0.12), 0, randf_range(-0.04, 0.04))
	var tw := node.create_tween()
	tw.tween_interval(delay)
	tw.tween_callback(func() -> void: node.visible = true)
	tw.tween_property(node, "position", Vector3(dest.x, TOP_Y, -0.15), 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(node, "position", dest, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var c := HubClickable.make(node, Vector3(0.3, 0.12, 0.16), Vector3(0, 0.04, 0), tip, func(_b: int, _p: Vector3) -> void: _take(node))
	c.set_meta("pending", true)
	var id := node.get_instance_id()
	get_tree().create_timer(delay + 0.6 + AUTO_COLLECT).timeout.connect(func() -> void: _take_id(id))


func _take_id(id: int) -> void:
	var n := instance_from_id(id) as Node3D
	if n != null:
		_take(n)


func _take(node: Node3D) -> void:
	if not is_instance_valid(node) or not pending.has(node):
		return
	pending.erase(node)
	var tw := node.create_tween().set_parallel(true)
	tw.tween_property(node, "position", node.position + Vector3(0, 0.15, 0.6), 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(node, "scale", node.scale * 0.3, 0.3)
	tw.chain().tween_callback(node.queue_free)


## Takes everything waiting on the counter (tests, leaving).
func collect_pending() -> void:
	for n in pending.duplicate():
		_take(n)


func _say(text: String) -> void:
	last_line = text
	if teller and is_instance_valid(teller):
		var b := HubFX.say(teller, text, 4.0, 1.98)
		if b:
			b.pixel_size = 0.0021   # the camera is close: a smaller bubble


# ================================================================ focus
func begin(p_hub: Hub = null) -> void:
	if p_hub:
		hub = p_hub
	if hub == null:
		return
	using = true
	refresh()
	hub.focus_view(self, Hub.view(to_global(EYE), to_global(LOOK)), "Click bills to buy Chips  -  click your chips to cash out   [1-4] buy   [5-8] cash out   Esc leave", _on_exit)
	var callsign := String(HubState.profile.get("callsign", "pilot"))
	_say("Evening, %s. Buying or cashing out?" % callsign)


func _on_exit() -> void:
	using = false
	collect_pending()


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self:
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var kc := (event as InputEventKey).keycode
	if kc >= KEY_1 and kc <= KEY_4:
		buy(BUY_PRESETS[kc - KEY_1])
	elif kc >= KEY_5 and kc <= KEY_8:
		cash_out(CASHOUT_PRESETS[kc - KEY_5])
	else:
		return
	get_viewport().set_input_as_handled()
