extends VBoxContainer
## Blackjack table UI. Uses a CasinoBlackjack (kept by the casino module so
## each table keeps its shoe) and pays through HubState Chips.

var bj: CasinoBlackjack
var casino: Node
var table_no: int = 1
var bet: int = 25

var info_label: Label
var dealer_label: Label
var dealer_row: HBoxContainer
var hands_box: VBoxContainer
var msg_label: Label
var chips_label: Label
var bet_buttons: Array[Button] = []
var deal_btn: Button
var hit_btn: Button
var stand_btn: Button
var double_btn: Button
var split_btn: Button
var _prev_counts: Dictionary = {}


func _init(p_bj: CasinoBlackjack, p_casino: Node, p_table: int) -> void:
	bj = p_bj
	casino = p_casino
	table_no = p_table
	add_theme_constant_override("separation", 10)
	size_flags_vertical = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	info_label = HubUI.label("", 14, HubUI.DIM)
	add_child(info_label)

	var felt := PanelContainer.new()
	felt.add_theme_stylebox_override("panel", HubUI.style_box(Color(0.05, 0.3, 0.16), Color(0.85, 0.68, 0.25), 3, 14))
	felt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(felt)
	var fv := HubUI.vbox(8)
	felt.add_child(fv)
	dealer_label = HubUI.label("DEALER", 18, Color(1.0, 0.9, 0.6))
	fv.add_child(dealer_label)
	dealer_row = HubUI.hbox(8)
	dealer_row.custom_minimum_size = Vector2(0, CasinoCardView.H)
	fv.add_child(dealer_row)
	var mid := HubUI.label("BLACKJACK PAYS 3 TO 2   -   DEALER STANDS ON SOFT 17", 14, Color(0.95, 0.85, 0.5, 0.7))
	mid.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fv.add_child(mid)
	hands_box = HubUI.vbox(6)
	fv.add_child(hands_box)

	msg_label = HubUI.label("Choose a bet and press DEAL.", 22, HubUI.ACCENT)
	msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(msg_label)

	var row := HubUI.hbox(8)
	row.add_child(HubUI.label("Bet:", 18))
	for b in CasinoBlackjack.BETS:
		var btn := HubUI.button(str(b), _set_bet.bind(b), 64)
		btn.toggle_mode = true
		bet_buttons.append(btn)
		row.add_child(btn)
	deal_btn = HubUI.button("DEAL", _deal, 120, 18)
	row.add_child(deal_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	hit_btn = HubUI.button("HIT", _hit, 90, 18)
	stand_btn = HubUI.button("STAND", _stand, 90, 18)
	double_btn = HubUI.button("DOUBLE", _double, 100, 18)
	split_btn = HubUI.button("SPLIT", _split, 90, 18)
	for b in [hit_btn, stand_btn, double_btn, split_btn]:
		row.add_child(b)
	add_child(row)
	chips_label = HubUI.label("", 16, HubUI.CYAN)
	add_child(chips_label)
	_set_bet(bet)
	_refresh()


func _set_bet(b: int) -> void:
	if bj.phase == CasinoBlackjack.Phase.PLAYER:
		return
	bet = b
	for i in bet_buttons.size():
		bet_buttons[i].button_pressed = CasinoBlackjack.BETS[i] == bet
	_refresh()


func _deal() -> void:
	if bj.phase == CasinoBlackjack.Phase.PLAYER:
		return
	if not HubState.change("chips", -bet, "casino_blackjack_bet"):
		msg_label.text = "Not enough Chips. Visit the cashier cage."
		return
	_prev_counts.clear()
	var reshuffled := bj.needs_reshuffle()
	bj.set_meta("settled", false)
	bj.start_round(bet)
	msg_label.text = "Shoe reshuffled. Your move." if reshuffled else "Your move."
	_after_action()


func _hit() -> void:
	bj.hit()
	_after_action()


func _stand() -> void:
	bj.stand()
	_after_action()


func _double() -> void:
	if not bj.can_double():
		return
	if not HubState.change("chips", -bj.needs_stake(), "casino_blackjack_bet"):
		msg_label.text = "Not enough Chips to double."
		return
	bj.double_down()
	_after_action()


func _split() -> void:
	if not bj.can_split():
		return
	if not HubState.change("chips", -bj.needs_stake(), "casino_blackjack_bet"):
		msg_label.text = "Not enough Chips to split."
		return
	bj.split()
	_after_action()


func _after_action() -> void:
	if bj.phase == CasinoBlackjack.Phase.DONE and not bj.results.is_empty() and not bool(bj.get_meta("settled", false)):
		_settle()
	_refresh()


func _settle() -> void:
	bj.set_meta("settled", true)
	var payout := bj.total_payout()
	if payout > 0:
		HubState.change("chips", payout, "casino_blackjack_win")
	var parts: Array[String] = []
	for r in bj.results:
		if is_instance_valid(casino):
			casino.record_play("blackjack", int(r["stake"]), int(r["payout"]))
		var o := String(r["outcome"])
		var net := int(r["payout"]) - int(r["stake"])
		match o:
			"blackjack": parts.append("BLACKJACK! +%d" % net)
			"win": parts.append("You win +%d" % net)
			"push": parts.append("Push")
			"bust": parts.append("Bust -%d" % int(r["stake"]))
			_: parts.append("Dealer wins -%d" % int(r["stake"]))
	msg_label.text = "   |   ".join(parts)
	var total_net := payout - bj.total_stake()
	msg_label.add_theme_color_override("font_color", HubUI.GOOD if total_net > 0 else (HubUI.BAD if total_net < 0 else HubUI.ACCENT))


func _refresh() -> void:
	if dealer_row == null:
		return
	var playing := bj.phase == CasinoBlackjack.Phase.PLAYER
	if playing:
		msg_label.add_theme_color_override("font_color", HubUI.ACCENT)
	info_label.text = "Table %d   -   6-deck shoe: %d cards left (reshuffle at 75%%)   -   Double on any two cards, split once" % [table_no, bj.cards_left()]
	# Dealer
	_fill_row(dealer_row, bj.dealer, "dealer", playing)
	if bj.dealer.is_empty():
		dealer_label.text = "DEALER"
	elif playing:
		dealer_label.text = "DEALER shows %d" % CasinoBlackjack.card_points(bj.dealer[0])
	else:
		dealer_label.text = "DEALER  %s" % _value_text(bj.dealer)
	# Player hands
	for c in hands_box.get_children():
		c.queue_free()
	for i in bj.hands.size():
		var h: Dictionary = bj.hands[i]
		var cards: Array[int] = h["cards"]
		var row := HubUI.hbox(8)
		var is_active := playing and i == bj.active
		var lbl := HubUI.label("%s%s  %s  (bet %d%s)" % [
			"> " if is_active else "", "HAND %d" % (i + 1) if bj.hands.size() > 1 else "YOU",
			_value_text(cards), int(h["bet"]), ", doubled" if bool(h["doubled"]) else ""], 18,
			Color(1.0, 0.95, 0.6) if is_active else Color.WHITE)
		lbl.custom_minimum_size = Vector2(250, 0)
		row.add_child(lbl)
		var cards_row := HubUI.hbox(8)
		cards_row.custom_minimum_size = Vector2(0, CasinoCardView.H)
		row.add_child(cards_row)
		_fill_row(cards_row, cards, "hand%d" % i, false)
		hands_box.add_child(row)
	# Buttons
	deal_btn.disabled = playing
	for b in bet_buttons:
		b.disabled = playing
	hit_btn.disabled = not playing
	stand_btn.disabled = not playing
	double_btn.disabled = not bj.can_double() or HubState.chips < bj.needs_stake()
	split_btn.disabled = not bj.can_split() or HubState.chips < bj.needs_stake()
	chips_label.text = "Your Chips: %s" % HubUI.money(HubState.chips, "chips")


func _fill_row(row: HBoxContainer, cards: Array[int], key: String, hide_hole: bool) -> void:
	for c in row.get_children():
		c.queue_free()
	var prev := int(_prev_counts.get(key, 0))
	for i in cards.size():
		var v := CasinoCardView.new(cards[i], hide_hole and i == 1)
		row.add_child(v)
		if i >= prev:
			v.modulate.a = 0.0
			var tw := v.create_tween()
			tw.tween_property(v, "modulate:a", 1.0, 0.2).set_delay(0.12 * (i - prev))
	_prev_counts[key] = cards.size()


static func _value_text(cards: Array[int]) -> String:
	if cards.is_empty():
		return ""
	var v := CasinoBlackjack.hand_value(cards)
	if CasinoBlackjack.is_blackjack(cards):
		return "Blackjack"
	var t := int(v["total"])
	if t > 21:
		return "%d bust" % t
	return ("soft %d" % t) if bool(v["soft"]) else str(t)


func _exit_tree() -> void:
	# Leaving mid-hand stands every remaining hand so the bet is settled fairly.
	if bj and bj.phase == CasinoBlackjack.Phase.PLAYER:
		while bj.phase == CasinoBlackjack.Phase.PLAYER:
			bj.stand()
		_settle()
