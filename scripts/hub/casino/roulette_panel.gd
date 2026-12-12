extends HBoxContainer
## Roulette table UI: drawn wheel with an animated spin plus a betting board.

const CHIP_SIZES: Array[int] = [5, 10, 25, 50]
const SPIN_TIME := 4.5
const MAX_TABLE_BET := 1000

var roulette: CasinoRoulette
var casino: Node
var wheel: CasinoWheelView
var bets: Dictionary = {}        # "type:arg" -> amount
var bet_buttons: Dictionary = {} # "type:arg" -> Button
var chip_size: int = 10
var chip_buttons: Array[Button] = []
var msg_label: Label
var stake_label: Label
var history_box: HBoxContainer
var spin_btn: Button
var clear_btn: Button

var spinning: bool = false
var spin_t: float = 0.0
var result: int = -1
var spin_bets: Array = []
var spin_stake: int = 0
var w0: float = 0.0
var w1: float = 0.0
var b0: float = 0.0
var b1: float = 0.0


func _init(p_roulette: CasinoRoulette, p_casino: Node) -> void:
	roulette = p_roulette
	casino = p_casino
	add_theme_constant_override("separation", 16)
	size_flags_vertical = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	var left := HubUI.vbox(8)
	add_child(left)
	wheel = CasinoWheelView.new(330)
	left.add_child(wheel)
	left.add_child(HubUI.label("Last numbers:", 14, HubUI.DIM))
	history_box = HubUI.hbox(4)
	left.add_child(history_box)
	_refresh_history()

	var right := HubUI.vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(right)
	right.add_child(HubUI.wrap_label("Single zero. Straight up pays 35:1, dozens and columns 2:1, red/black, odd/even and 1-18/19-36 pay 1:1. Click the board to place Chips.", 14, HubUI.DIM))

	var grid_row := HubUI.hbox(3)
	right.add_child(grid_row)
	var zero := _bet_button("straight", 0, Vector2(46, 3 * 42 + 6))
	grid_row.add_child(zero)
	var grid := GridContainer.new()
	grid.columns = 13
	grid.add_theme_constant_override("h_separation", 3)
	grid.add_theme_constant_override("v_separation", 3)
	grid_row.add_child(grid)
	for row in 3:
		var top := 3 - row  # 3, 2, 1
		for col in 12:
			grid.add_child(_bet_button("straight", col * 3 + top, Vector2(46, 42)))
		grid.add_child(_bet_button("column", top - 1, Vector2(56, 42)))
	var dz := HubUI.hbox(3)
	var pad := Control.new()
	pad.custom_minimum_size = Vector2(49, 0)
	dz.add_child(pad)
	for d in 3:
		dz.add_child(_bet_button("dozen", d, Vector2(4 * 46 + 9, 38)))
	right.add_child(dz)
	var ev := HubUI.hbox(3)
	var pad2 := Control.new()
	pad2.custom_minimum_size = Vector2(49, 0)
	ev.add_child(pad2)
	for t in ["low", "even", "red", "black", "odd", "high"]:
		ev.add_child(_bet_button(t, 0, Vector2(2 * 46 + 3, 38)))
	right.add_child(ev)

	var chips_row := HubUI.hbox(6)
	chips_row.add_child(HubUI.label("Chip:", 16))
	for cs in CHIP_SIZES:
		var b := HubUI.button(str(cs), _set_chip.bind(cs), 56)
		b.toggle_mode = true
		chip_buttons.append(b)
		chips_row.add_child(b)
	clear_btn = HubUI.button("Clear bets", _clear, 110)
	chips_row.add_child(clear_btn)
	spin_btn = HubUI.button("SPIN", _spin, 130, 20)
	chips_row.add_child(spin_btn)
	right.add_child(chips_row)
	stake_label = HubUI.label("", 16, HubUI.CYAN)
	right.add_child(stake_label)
	msg_label = HubUI.label("Place your bets.", 22, HubUI.ACCENT)
	right.add_child(msg_label)
	_set_chip(chip_size)
	_refresh()


func _bet_button(type: String, arg: int, sz: Vector2) -> Button:
	var b := Button.new()
	b.custom_minimum_size = sz
	b.add_theme_font_size_override("font_size", 15)
	var bg := Color(0.05, 0.32, 0.17)
	if type == "straight":
		bg = CasinoWheelView.pocket_color(arg)
	elif type == "red":
		bg = CasinoWheelView.pocket_color(1)
	elif type == "black":
		bg = CasinoWheelView.pocket_color(2)
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb := HubUI.style_box(bg.lightened(0.15) if st == "hover" else bg, Color(0.85, 0.7, 0.3), 1, 3)
		sb.content_margin_left = 2
		sb.content_margin_right = 2
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.pressed.connect(_place.bind(type, arg))
	bet_buttons["%s:%d" % [type, arg]] = b
	b.set_meta("base_text", CasinoRoulette.bet_label(type, arg))
	b.text = String(b.get_meta("base_text"))
	return b


func _set_chip(cs: int) -> void:
	chip_size = cs
	for i in chip_buttons.size():
		chip_buttons[i].button_pressed = CHIP_SIZES[i] == cs


func current_bets() -> Array:
	var out: Array = []
	for k in bets:
		var parts := String(k).split(":")
		out.append({"type": parts[0], "arg": int(parts[1]), "amount": int(bets[k])})
	return out


func _place(type: String, arg: int) -> void:
	if spinning:
		return
	var stake := CasinoRoulette.total_stake(current_bets())
	if stake + chip_size > HubState.chips:
		msg_label.text = "Not enough Chips for that bet."
		return
	if stake + chip_size > MAX_TABLE_BET:
		msg_label.text = "Table limit is %d Chips per spin." % MAX_TABLE_BET
		return
	var key := "%s:%d" % [type, arg]
	bets[key] = int(bets.get(key, 0)) + chip_size
	msg_label.text = "Bet %d on %s." % [chip_size, CasinoRoulette.bet_label(type, arg)]
	_refresh()


func _clear() -> void:
	if spinning:
		return
	bets.clear()
	_refresh()


func _spin() -> void:
	if spinning:
		return
	var list := current_bets()
	var stake := CasinoRoulette.total_stake(list)
	if stake <= 0:
		msg_label.text = "Place a bet first."
		return
	if not HubState.change("chips", -stake, "casino_roulette_bet"):
		msg_label.text = "Not enough Chips. Clear some bets or visit the cashier."
		return
	spin_bets = list
	spin_stake = stake
	result = roulette.spin()
	spinning = true
	spin_t = 0.0
	wheel.highlight = -1
	wheel.show_ball = true
	var step := TAU / CasinoRoulette.WHEEL.size()
	w0 = fposmod(wheel.wheel_angle, TAU)
	w1 = w0 + TAU * 2.0 + randf() * TAU
	b0 = randf() * TAU
	var target := w1 + CasinoRoulette.pocket_index(result) * step
	b1 = target - TAU * ceil((target - (b0 - TAU * 4.0)) / TAU)
	msg_label.text = "No more bets..."
	if is_instance_valid(casino) and casino.has_method("kick_wheel"):
		casino.kick_wheel()
	_refresh()


func _process(delta: float) -> void:
	if not spinning:
		return
	spin_t += delta
	var p := clampf(spin_t / SPIN_TIME, 0.0, 1.0)
	var e := 1.0 - pow(1.0 - p, 3.0)
	wheel.wheel_angle = lerpf(w0, w1, e)
	wheel.ball_angle = lerpf(b0, b1, e)
	wheel.ball_r = lerpf(1.08, 0.86, clampf((p - 0.55) / 0.35, 0.0, 1.0))
	wheel.queue_redraw()
	if p >= 1.0:
		_finish_spin()


func _finish_spin() -> void:
	if not spinning:
		return
	spinning = false
	var payout := CasinoRoulette.total_return(spin_bets, result)
	if payout > 0:
		HubState.change("chips", payout, "casino_roulette_win")
	if is_instance_valid(casino):
		casino.record_play("roulette", spin_stake, payout)
		casino.roulette_history.push_front(result)
		if casino.roulette_history.size() > 12:
			casino.roulette_history.pop_back()
	if wheel:
		wheel.highlight = result
		wheel.queue_redraw()
	var colname := CasinoRoulette.color_of(result).to_upper()
	var net := payout - spin_stake
	if msg_label:
		if net > 0:
			msg_label.text = "%d %s!  You win %d Chips." % [result, colname, net]
		elif payout > 0:
			msg_label.text = "%d %s.  Returned %d of %d." % [result, colname, payout, spin_stake]
		else:
			msg_label.text = "%d %s.  House takes %d." % [result, colname, spin_stake]
		msg_label.add_theme_color_override("font_color", HubUI.GOOD if net > 0 else HubUI.BAD if net < 0 else HubUI.ACCENT)
		_refresh_history()
		_refresh()


func _refresh_history() -> void:
	if history_box == null or not is_instance_valid(casino):
		return
	for c in history_box.get_children():
		c.queue_free()
	for n in casino.roulette_history:
		var pc := PanelContainer.new()
		var sb := HubUI.style_box(CasinoWheelView.pocket_color(int(n)), Color(0.85, 0.7, 0.3), 1, 4)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		pc.add_theme_stylebox_override("panel", sb)
		pc.add_child(HubUI.label(str(n), 15))
		history_box.add_child(pc)


func _refresh() -> void:
	if stake_label == null:
		return
	for k in bet_buttons:
		var b: Button = bet_buttons[k]
		var amt := int(bets.get(k, 0))
		var base := String(b.get_meta("base_text"))
		b.text = base if amt == 0 else "%s\n[%d]" % [base, amt]
		b.add_theme_color_override("font_color", Color(1.0, 0.9, 0.4) if amt > 0 else Color.WHITE)
		b.disabled = spinning
	spin_btn.disabled = spinning
	clear_btn.disabled = spinning
	stake_label.text = "On the table: %d Chips      Your Chips: %s" % [CasinoRoulette.total_stake(current_bets()), HubUI.money(HubState.chips, "chips")]


func _exit_tree() -> void:
	if spinning:
		_finish_spin()
