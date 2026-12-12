extends HBoxContainer
## Bolt Bandit slot machine UI: three animated reels, bet selector, pay table.

const STOP_TIMES: Array[float] = [0.9, 1.4, 1.9]

var slots: CasinoSlots
var casino: Node
var machine_no: int = 1
var bet: int = 5
var reels: Array[CasinoSymbolView] = []
var bet_buttons: Array[Button] = []
var spin_btn: Button
var msg_label: Label
var chips_label: Label

var spinning: bool = false
var spin_t: float = 0.0
var tick: float = 0.0
var result: Array[int] = [0, 1, 2]
var spin_bet: int = 0
var flash_t: float = 0.0


func _init(p_slots: CasinoSlots, p_casino: Node, p_machine: int) -> void:
	slots = p_slots
	casino = p_casino
	machine_no = p_machine
	add_theme_constant_override("separation", 20)
	size_flags_vertical = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	var left := HubUI.vbox(12)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(left)
	var cab := PanelContainer.new()
	cab.add_theme_stylebox_override("panel", HubUI.style_box(Color(0.18, 0.05, 0.08), Color(1.0, 0.8, 0.25), 4, 16))
	left.add_child(cab)
	var reel_row := HubUI.hbox(12)
	reel_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cab.add_child(reel_row)
	for i in 3:
		var v := CasinoSymbolView.new(Vector2(140, 150))
		v.set_symbol(slots.roll_symbol())
		reels.append(v)
		reel_row.add_child(v)
	msg_label = HubUI.label("Pull the lever!", 26, HubUI.ACCENT)
	msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(msg_label)
	var row := HubUI.hbox(8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(HubUI.label("Bet:", 18))
	for b in CasinoSlots.BETS:
		var btn := HubUI.button(str(b), _set_bet.bind(b), 60)
		btn.toggle_mode = true
		bet_buttons.append(btn)
		row.add_child(btn)
	spin_btn = HubUI.button("SPIN", _spin, 150, 22)
	row.add_child(spin_btn)
	left.add_child(row)
	chips_label = HubUI.label("", 16, HubUI.CYAN)
	chips_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(chips_label)

	var pt := HubUI.vbox(4)
	pt.custom_minimum_size = Vector2(250, 0)
	add_child(pt)
	pt.add_child(HubUI.label("PAY TABLE (x bet)", 18, HubUI.ACCENT))
	for r in CasinoSlots.pay_table():
		var h := HubUI.hbox(6)
		var l := HubUI.label(String(r[0]), 16)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		h.add_child(HubUI.label("x%d" % int(r[1]), 16, Color(1.0, 0.9, 0.4)))
		pt.add_child(h)
	pt.add_child(HubUI.wrap_label("Machine return to player about %d%%. The house always keeps a little." % roundi(CasinoSlots.theoretical_rtp() * 100.0), 13, HubUI.DIM))
	_set_bet(bet)


func _set_bet(b: int) -> void:
	if spinning:
		return
	bet = b
	for i in bet_buttons.size():
		bet_buttons[i].button_pressed = CasinoSlots.BETS[i] == b
	_refresh()


func _spin() -> void:
	if spinning:
		return
	if not HubState.change("chips", -bet, "casino_slots_bet"):
		msg_label.text = "Not enough Chips. Visit the cashier cage."
		return
	spin_bet = bet
	result = slots.spin()
	spinning = true
	spin_t = 0.0
	flash_t = 0.0
	msg_label.text = "Spinning..."
	msg_label.add_theme_color_override("font_color", HubUI.ACCENT)
	if is_instance_valid(casino) and casino.has_method("kick_slot"):
		casino.kick_slot(machine_no - 1)
	_refresh()


func _process(delta: float) -> void:
	if flash_t > 0.0:
		flash_t = maxf(0.0, flash_t - delta)
		for r in reels:
			r.flash = absf(sin(flash_t * 12.0)) * minf(1.0, flash_t)
			r.queue_redraw()
	if not spinning:
		return
	spin_t += delta
	tick += delta
	var change := tick > 0.06
	if change:
		tick = 0.0
	for i in 3:
		if spin_t < STOP_TIMES[i]:
			if change:
				reels[i].set_symbol(slots.rng.randi_range(0, 5), true)
		elif reels[i].blur or reels[i].symbol != result[i]:
			reels[i].set_symbol(result[i], false)
	if spin_t >= STOP_TIMES[2]:
		_finish()


func _finish() -> void:
	if not spinning:
		return
	spinning = false
	for i in 3:
		if i < reels.size():
			reels[i].set_symbol(result[i], false)
	var payout := CasinoSlots.payout(result, spin_bet)
	if payout > 0:
		HubState.change("chips", payout, "casino_slots_win")
		flash_t = 1.5
	if is_instance_valid(casino):
		casino.record_play("slots", spin_bet, payout)
	if msg_label:
		if payout > 0:
			msg_label.text = "%s!  Pays %d Chips (net %+d)" % [CasinoSlots.describe(result), payout, payout - spin_bet]
			msg_label.add_theme_color_override("font_color", HubUI.GOOD)
		else:
			msg_label.text = "No luck. Spin again?"
			msg_label.add_theme_color_override("font_color", HubUI.DIM)
	_refresh()


func _refresh() -> void:
	if chips_label == null:
		return
	spin_btn.disabled = spinning
	for b in bet_buttons:
		b.disabled = spinning
	chips_label.text = "Bolt Bandit #%d      Your Chips: %s" % [machine_no, HubUI.money(HubState.chips, "chips")]


func _exit_tree() -> void:
	if spinning:
		_finish()
