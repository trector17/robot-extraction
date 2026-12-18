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
var _wallet_icons: Array = []   # Sprite3D per wallet line (C26)
var _cap_glow: MeshInstance3D
var all_armed_until: int = 0   # msec: a second ALL within this confirms (playtest 1, VENUES-10)
const ALL_CONFIRM_MS := 4000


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
static var _note_cache: Dictionary = {}


static func _note_mesh() -> QuadMesh:
	if not _note_cache.has("mesh"):
		var q := QuadMesh.new()
		q.size = Vector2(0.168, 0.083)
		q.orientation = PlaneMesh.FACE_Y
		_note_cache["mesh"] = q
	return _note_cache["mesh"]


## A printed Credits note: cream border, green guilloche field, the value
## in two corners and a bolt seal in a ring.
static func _note_mat(value: int) -> StandardMaterial3D:
	var key := "note%d" % value
	if _note_cache.has(key):
		return _note_cache[key]
	var w := 256
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var ink := Color(0.12, 0.32, 0.18)
	for y in h:
		for x in w:
			var m := mini(mini(x, w - 1 - x), mini(y, h - 1 - y))
			var c := Color(0.9, 0.93, 0.82)
			if m >= 6:
				var wave := sin(x * 0.22 + sin(y * 0.15) * 2.0) * sin(y * 0.3 + sin(x * 0.07) * 2.5)
				c = Color(0.55, 0.75, 0.55).lerp(Color(0.75, 0.88, 0.7), 0.5 + wave * 0.5)
			if m == 9 or m == 10:
				c = ink
			img.set_pixel(x, y, c)
	CasinoArt.fill_circle(img, Vector2(w * 0.5, h * 0.5), 34, ink)
	CasinoArt.fill_circle(img, Vector2(w * 0.5, h * 0.5), 30, Color(0.88, 0.92, 0.8))
	var cx := w * 0.5
	var cy := h * 0.5
	CasinoArt.fill_poly(img, PackedVector2Array([Vector2(cx + 6, cy - 24), Vector2(cx - 12, cy + 3), Vector2(cx - 1, cy + 3), Vector2(cx - 8, cy + 24), Vector2(cx + 13, cy - 5), Vector2(cx + 2, cy - 5), Vector2(cx + 10, cy - 24)]), Color(0.75, 0.55, 0.15))
	var txt := str(value)
	CasinoArt.draw_text(img, txt, Vector2(18 + CasinoArt.text_width(txt, 22) / 2, 28), 22, ink, 0.16)
	CasinoArt.draw_text(img, txt, Vector2(w - 18 - CasinoArt.text_width(txt, 22) / 2, h - 28), 22, ink, 0.16)
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.roughness = 0.8
	_note_cache[key] = m
	return m


func _build() -> void:
	var bx := CasinoSlotMachine.bx
	# Player-side ledge (extends the gold counter top toward you).
	var wood := CasinoArt.wood(Color(0.32, 0.17, 0.08))
	var leather := CasinoArt.leather(Color(0.08, 0.22, 0.14))
	CasinoArt.bbox(self, Vector3(2.4, 0.06, 0.5), Vector3(0, TOP_Y - 0.03, 0.6), wood, 0.012)
	CasinoArt.bbox(self, Vector3(2.3, 0.012, 0.42), Vector3(0, TOP_Y - 0.002, 0.6), leather, 0.004)   # green leather inlay
	for sz in [0.385, 0.815]:
		CasinoArt.bbox(self, Vector3(2.3, 0.004, 0.006), Vector3(0, TOP_Y + 0.004, sz), CasinoArt.brass(), 0.0015)
	CasinoArt.add(self, CasinoArt.cyl_mesh(0.014, 0.014, 2.4, 14), CasinoArt.brass(), Vector3(0, TOP_Y - 0.02, 0.86), Vector3(0, 0, PI / 2))
	# Cashier's work surface behind the pass slot.
	CasinoArt.bbox(self, Vector3(1.8, TOP_Y, 0.7), Vector3(0, TOP_Y / 2, -0.7), wood, 0.012)
	CasinoArt.bbox(self, Vector3(1.7, 0.012, 0.6), Vector3(0, TOP_Y, -0.7), leather, 0.004)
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
	# Faint diagonal glints so the glass reads as glass.
	var glint := StandardMaterial3D.new()
	glint.albedo_color = Color(1, 1, 1, 0.07)
	glint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for g in [[-0.45, 0.12], [-0.25, 0.05], [0.5, 0.08]]:
		var gq := QuadMesh.new()
		gq.size = Vector2(float(g[1]), 1.5)
		var gl := CasinoArt.add(self, gq, glint, Vector3(float(g[0]), 2.18, -0.138), Vector3(0, 0, -0.45))
		gl.name = "Glint"
	var brass := CasinoArt.brass()
	CasinoArt.bbox(self, Vector3(1.8, 0.05, 0.06), Vector3(0, 1.46, -0.15), brass, 0.012)
	CasinoArt.bbox(self, Vector3(1.8, 0.05, 0.06), Vector3(0, 2.9, -0.15), brass, 0.012)
	for sx in [-0.88, 0.88]:
		CasinoArt.bbox(self, Vector3(0.05, 1.5, 0.06), Vector3(sx, 2.18, -0.15), brass, 0.012)
		for sy in [1.46, 2.9]:
			CasinoArt.add(self, CasinoArt.sphere_mesh(0.035, 14), brass, Vector3(sx, sy, -0.15))
	# Speaking grille in the glass: a brass ring with a perforated disc.
	CasinoArt.add(self, CasinoArt.torus_mesh(0.07, 0.085, 28, 6), brass, Vector3(0, 1.75, -0.135), Vector3(PI / 2, 0, 0))
	for k in 12:
		var a := k * TAU / 12.0
		CasinoArt.add(self, CasinoArt.cyl_mesh(0.007, 0.007, 0.006, 8), CasinoArt.plastic(Color(0.05, 0.05, 0.06)), Vector3(cos(a) * 0.04, 1.75 + sin(a) * 0.04, -0.137), Vector3(PI / 2, 0, 0))
	# Pass slot: a brass-rimmed recessed tray.
	CasinoArt.bbox(self, Vector3(0.84, 0.014, 0.32), Vector3(0, TOP_Y + 0.0005, -0.15), brass, 0.004)
	bx.call(self, Vector3(0.8, 0.012, 0.3), Vector3(0, TOP_Y + 0.003, -0.15), Color(0.05, 0.05, 0.06))  # pass slot tray
	var plate := CasinoSlotMachine.label(self, "CHIPS  1 Cr each      CASH OUT  90%", Vector3(0, 1.395, -0.11), Color(1.0, 0.9, 0.6), 34, 0.0014)
	plate.outline_size = 4
	Currency.pin_to_label(Currency.sprite3d(plate, "chips", Vector3.ZERO, 0.0012), plate, "")  # C26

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
		# The top note is printed (border, guilloche, value, bolt seal).
		var note := CasinoArt.add(node, _note_mesh(), _note_mat(amt), top_mesh.position + Vector3(0, 0.0058, 0))
		note.name = "Note"
		bx.call(node, Vector3(0.03, 0.012 * layers + 0.004, 0.088), Vector3(0, 0.006 * layers + 0.004, 0), Color(0.95, 0.92, 0.8))  # paper band
		var tent := bx.call(node, Vector3(0.17, 0.08, 0.008), Vector3(0, 0.07, -0.08), Color(0.08, 0.06, 0.05)) as MeshInstance3D
		tent.rotation.x = -0.35
		# C26: the coin icon stands in for "Cr" after the price.
		var l3 := CasinoSlotMachine.label(node, "%d" % amt, Vector3(-0.012, 0.072, -0.074), Color(0.6, 1.0, 0.65), 44, 0.0012)
		l3.rotation.x = -0.35
		Currency.pin_to_label(Currency.sprite3d(l3, "credits", Vector3.ZERO, 0.0011), l3, str(amt))
		var c := HubClickable.make(node, Vector3(0.2, 0.12, 0.2), Vector3(0, 0.05, -0.02), "Buy %d Chips for %d Credits  [%d]\n%s" % [amt, amt, k + 1, Currency.tip("chips")], func(_b: int, _p: Vector3) -> void: buy(amt))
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
	CasinoArt.bbox(sign, Vector3(0.44, 0.02, 0.06), Vector3(0, 0.01, 0), CasinoArt.brass(), 0.006)
	_cap_glow = bx.call(sign, Vector3(0.42, 0.13, 0.02), Vector3(0, 0.085, 0), Color(0.05, 0.2, 0.12), 0.6)
	var cap_title := CasinoSlotMachine.label(sign, "TODAY'S CHIP LIMIT", Vector3(0, 0.125, 0.012), Color(0.7, 1.0, 0.8), 24, 0.0011)
	cap_title.outline_size = 2
	_cap_label = CasinoSlotMachine.label(sign, "", Vector3(0, 0.07, 0.012), Color(0.5, 1.0, 0.6), 40, 0.0012)
	var wp := Node3D.new()
	wp.position = Vector3(-0.64, TOP_Y, 0.02)
	add_child(wp)
	CasinoArt.bbox(wp, Vector3(0.44, 0.13, 0.02), Vector3(0, 0.085, 0), CasinoArt.brass(0.4), 0.005)
	CasinoArt.bbox(wp, Vector3(0.4, 0.1, 0.006), Vector3(0, 0.085, 0.009), CasinoArt.plastic(Color(0.06, 0.04, 0.03), 0.3), 0.002)
	_wallet_label = CasinoSlotMachine.label(wp, "", Vector3(0.01, 0.085, 0.012), Color(1.0, 0.92, 0.7), 28, 0.0011)
	_wallet_icons = [Currency.sprite3d(_wallet_label, "credits", Vector3.ZERO, 0.0007), Currency.sprite3d(_wallet_label, "chips", Vector3.ZERO, 0.0007)]  # C26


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
		var recv := payout_for(n)
		var txt := ("ALL %d" % n if amt < 0 else "%d" % n) + ("\n-> %d Cr" % recv if have else "\n(not enough)")
		if amt < 0 and n <= 0:
			txt = "ALL\n(no chips)"
		var l := CasinoSlotMachine.label(slot, txt, Vector3(0, 0.03, 0.09), Color(1.0, 0.88, 0.5) if have else Color(0.55, 0.55, 0.55), 30, 0.0011)
		l.rotation.x = -1.0
		var tip := ("Cash out %d Chips for %d Credits (10%% fee)  [%d]" % [n, recv, k + 5]) if have else "You don't have %s Chips" % ("any" if amt < 0 else str(n))
		tip += "\n" + Currency.tip("credits")
		if have:
			Currency.pin_to_label(Currency.sprite3d(l, "credits", Vector3.ZERO, 0.0008), l, "", 1)  # C26: the "-> N Cr" line
		var c := HubClickable.make(slot, Vector3(0.18, 0.16, 0.18), Vector3(0, 0.06, 0), tip, func(_b: int, _p: Vector3) -> void: cash_out(amt))
		cash_buttons[amt] = c
	var left := HubState.chips_left_today()
	_cap_label.text = "%d / %d left" % [left, HubState.DAILY_CHIP_CAP]
	_cap_label.modulate = Color(0.5, 1.0, 0.6) if left > 0 else Color(1.0, 0.35, 0.3)
	_cap_glow.material_override = CasinoSlotMachine.mat(Color(0.05, 0.2, 0.12) if left > 0 else Color(0.25, 0.04, 0.04), 0.6)
	_wallet_label.text = "CREDITS  %d\nCHIPS  %d" % [HubState.credits, HubState.chips]
	for i in _wallet_icons.size():
		Currency.pin_to_label(_wallet_icons[i], _wallet_label, "", i)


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
	# C101 Happy Hour: bonus Chips on top (outside the daily cap).
	var bonus := HubEvents.chip_bonus(got)
	if bonus > 0:
		HubState.change("chips", bonus, "happy_hour_bonus")
	var stack := CasinoSlotMachine.build_tray_pile(self, got + bonus, TELLER)
	stack.visible = false
	_send_to_player(stack, "Collect %d Chips" % (got + bonus), 0.45)
	var line := "Here's %d Chips. Good luck out there!" % got
	if got < amt:
		line = "I can only do %d Chips today. Here you go." % got
	if bonus > 0:
		line += " Happy Hour: %d on the house!" % bonus
	_say(line)
	refresh()
	return got


## Cashes out a stack of your chips (-1 = all). Returns Credits received.
func cash_out(amt: int) -> int:
	var n := HubState.chips if amt < 0 else amt
	if n <= 0 or HubState.chips < n:
		_say("You'll need %s Chips on the counter first." % ("some" if amt < 0 else str(n)))
		return 0
	# Playtest 1 (VENUES-10): a stack worth 0 Credits after the fee used to
	# vanish without a word; ALL now asks once before it cashes everything.
	var worth := payout_for(n)
	if worth <= 0:
		_say("%d Chip%s is worth nothing after the 10%% fee. Bring at least %d." % [n, "" if n == 1 else "s", min_cashout()])
		return 0
	if amt < 0 and Time.get_ticks_msec() > all_armed_until:
		all_armed_until = Time.get_ticks_msec() + ALL_CONFIRM_MS
		_say("All %d Chips for %d Credits? Click ALL again to confirm." % [n, worth])
		return 0
	all_armed_until = 0
	var from := Vector3(0.27 + CASHOUT_PRESETS.find(amt) * 0.25, TOP_Y + 0.004, 0.62)
	var got := HubState.cash_out_chips(n)
	if got <= 0:
		return 0
	var fee := n - got
	# Your stack slides across to the cashier...
	SoundKit.cue_at("register", self, -6.0, 14.0, 0.3)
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


## Credits paid for n Chips after the house fee (same maths as HubState).
static func payout_for(n: int) -> int:
	return int(floor(n * HubState.CHIP_PRICE * (1.0 - HubState.CASHOUT_FEE)))


## The smallest stack that pays at least 1 Credit.
static func min_cashout() -> int:
	var n := 1
	while payout_for(n) <= 0 and n < 1000:
		n += 1
	return n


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
