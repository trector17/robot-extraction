extends RefCounted
## Lucky Bolt Casino tests: blackjack, roulette and slot logic with seeded
## RNGs; the in-world slot machines, cashier window and bar driven through
## their 3D clickables; session tracking; table panels.


static func _c(rank: int, suit: int = 0) -> int:
	return CasinoBlackjack.card(rank, suit)


static func _syms(a: int, b: int, c: int) -> Array[int]:
	var out: Array[int] = [a, b, c]
	return out


static func _cards(ranks: Array) -> Array[int]:
	var out: Array[int] = []
	for r in ranks:
		out.append(_c(int(r)))
	return out


## Rank shorthand: 0 = A, 1 = 2 ... 8 = 9, 9 = 10, 12 = K.
static func run(t: Node, hub: Hub) -> void:
	_test_blackjack_values(t)
	_test_blackjack_rounds(t)
	_test_roulette(t)
	_test_slots(t)
	await _test_module(t, hub)


static func _test_blackjack_values(t: Node) -> void:
	var v := CasinoBlackjack.hand_value(_cards([0, 5]))  # A 6
	t.check(int(v["total"]) == 17 and bool(v["soft"]), "A+6 is soft 17")
	v = CasinoBlackjack.hand_value(_cards([0, 5, 9]))  # A 6 10
	t.check(int(v["total"]) == 17 and not bool(v["soft"]), "A+6+10 is hard 17")
	v = CasinoBlackjack.hand_value(_cards([0, 0]))
	t.check(int(v["total"]) == 12 and bool(v["soft"]), "A+A is soft 12")
	v = CasinoBlackjack.hand_value(_cards([0, 0, 8]))  # A A 9
	t.check(int(v["total"]) == 21 and bool(v["soft"]), "A+A+9 is soft 21")
	v = CasinoBlackjack.hand_value(_cards([0, 0, 0, 0, 9, 4]))  # 4 aces + 10 + 5
	t.check(int(v["total"]) == 19 and not bool(v["soft"]), "four aces + 10 + 5 is hard 19")
	t.check(CasinoBlackjack.total_of(_cards([12, 11, 1])) == 22, "K+Q+2 is 22 (bust)")
	t.check(CasinoBlackjack.is_blackjack(_cards([0, 12])), "A+K is blackjack")
	t.check(CasinoBlackjack.is_blackjack(_cards([10, 0])), "J+A is blackjack")
	t.check(not CasinoBlackjack.is_blackjack(_cards([0, 4, 4])), "A+5+5 (21 in three) is not blackjack")
	t.check(CasinoBlackjack.card_points(_c(9)) == 10 and CasinoBlackjack.card_points(_c(12)) == 10 and CasinoBlackjack.card_points(_c(0)) == 11, "card points: 10/K = 10, A = 11")
	t.check(CasinoBlackjack.is_red(_c(0, 1)) and CasinoBlackjack.is_red(_c(0, 2)) and not CasinoBlackjack.is_red(_c(0, 0)) and not CasinoBlackjack.is_red(_c(0, 3)), "hearts/diamonds red, spades/clubs black")
	# Dealer S17
	t.check(not CasinoBlackjack.dealer_should_hit(_cards([0, 5])), "dealer stands on soft 17")
	t.check(not CasinoBlackjack.dealer_should_hit(_cards([9, 6])), "dealer stands on hard 17")
	t.check(CasinoBlackjack.dealer_should_hit(_cards([9, 5])), "dealer hits 16")
	t.check(CasinoBlackjack.dealer_should_hit(_cards([0, 4])), "dealer hits soft 16")
	# Settlement
	var r := CasinoBlackjack.settle_hand(_cards([0, 12]), 10, _cards([9, 7]))
	t.check(String(r["outcome"]) == "blackjack" and int(r["payout"]) == 25, "blackjack pays 3:2 (10 -> 25 back)")
	r = CasinoBlackjack.settle_hand(_cards([0, 12]), 100, _cards([9, 7]))
	t.check(int(r["payout"]) == 250, "blackjack on 100 returns 250")
	r = CasinoBlackjack.settle_hand(_cards([0, 12]), 25, _cards([12, 0]))
	t.check(String(r["outcome"]) == "push" and int(r["payout"]) == 25, "blackjack vs dealer blackjack pushes")
	r = CasinoBlackjack.settle_hand(_cards([9, 7]), 50, _cards([9, 7]))
	t.check(String(r["outcome"]) == "push" and int(r["payout"]) == 50, "18 vs 18 pushes, stake returned")
	r = CasinoBlackjack.settle_hand(_cards([9, 8]), 50, _cards([9, 7]))
	t.check(String(r["outcome"]) == "win" and int(r["payout"]) == 100, "19 beats 18, pays 1:1")
	r = CasinoBlackjack.settle_hand(_cards([9, 5, 9]), 50, _cards([9, 5, 9]))
	t.check(String(r["outcome"]) == "bust" and int(r["payout"]) == 0, "player bust loses even if dealer busts")
	r = CasinoBlackjack.settle_hand(_cards([9, 6]), 50, _cards([9, 5, 9]))
	t.check(String(r["outcome"]) == "win", "dealer bust: standing player wins")
	r = CasinoBlackjack.settle_hand(_cards([9, 8, 1]), 50, _cards([0, 12]))
	t.check(String(r["outcome"]) == "lose", "dealer blackjack beats three-card 21")
	r = CasinoBlackjack.settle_hand(_cards([0, 12]), 20, _cards([9, 7]), true)
	t.check(String(r["outcome"]) == "win" and int(r["payout"]) == 40, "A+K after a split is 21, pays 1:1 not 3:2")


static func _test_blackjack_rounds(t: Node) -> void:
	var bj := CasinoBlackjack.new(12345)
	t.check(bj.shoe.size() == 312, "6-deck shoe has 312 cards")
	var counts := {}
	for c in bj.shoe:
		counts[c] = int(counts.get(c, 0)) + 1
	var all_six := counts.size() == 52
	for k in counts:
		if int(counts[k]) != 6:
			all_six = false
	t.check(all_six, "shoe holds each of the 52 cards six times")
	var bj2 := CasinoBlackjack.new(12345)
	t.check(bj.shoe == bj2.shoe, "same seed shuffles the same shoe")

	# Natural blackjack: player A K, dealer 9 7. Deal order P D P D.
	bj.forced = _cards([0, 8, 12, 7])
	bj.start_round(10)
	t.check(bj.phase == CasinoBlackjack.Phase.DONE and String(bj.results[0]["outcome"]) == "blackjack" and bj.total_payout() == 25, "dealt blackjack settles at once, pays 25 on 10")

	# Double: player 6 5, dealer 10 7; double draws a 10 -> 21 beats 17.
	bj.forced = _cards([5, 9, 4, 6, 9])
	bj.start_round(25)
	t.check(bj.can_double() and bj.needs_stake() == 25, "can double on first two cards for another 25")
	bj.double_down()
	t.check(bj.phase == CasinoBlackjack.Phase.DONE and int(bj.hands[0]["bet"]) == 50 and (bj.hands[0]["cards"] as Array).size() == 3, "double takes exactly one card and doubles the bet")
	t.check(String(bj.results[0]["outcome"]) == "win" and bj.total_payout() == 100 and bj.total_stake() == 50, "doubled 21 vs 17 returns 100 on 50")

	# Dealer draws to S17: player 10 8 stands; dealer 6 then hole 5 -> 11, draws A -> soft... (A+6+5 = 12) then 5 -> 17.
	bj.forced = _cards([9, 5, 7, 4, 0, 4])
	bj.start_round(10)
	bj.stand()
	t.check(CasinoBlackjack.total_of(bj.dealer) == 17 and bj.dealer.size() == 4, "dealer draws until 17 (6+5+A+5)")
	t.check(String(bj.results[0]["outcome"]) == "win", "18 beats dealer 17")

	# Dealer stands on soft 17 immediately: dealer A 6.
	bj.forced = _cards([9, 0, 5, 5])
	bj.start_round(10)
	bj.stand()
	t.check(bj.dealer.size() == 2, "dealer with soft 17 (A+6) takes no card")
	t.check(String(bj.results[0]["outcome"]) == "lose", "16 loses to dealer soft 17")

	# Hit to bust ends the round without the dealer drawing.
	bj.forced = _cards([9, 9, 5, 5, 9])
	bj.start_round(10)
	bj.hit()
	t.check(bj.phase == CasinoBlackjack.Phase.DONE and String(bj.results[0]["outcome"]) == "bust" and bj.dealer.size() == 2, "player bust ends the round, dealer does not draw")

	# Split: 8 8 vs dealer 10 7. Hands get 3 (11) and 10 (18).
	bj.forced = _cards([7, 9, 7, 6, 2, 9])
	bj.start_round(20)
	t.check(bj.can_split() and bj.needs_stake() == 20, "pair of 8s can split for another 20")
	bj.split()
	t.check(bj.hands.size() == 2 and bj.active == 0, "split makes two hands")
	t.check(not bj.can_split(), "cannot split again")
	# Hand 1: 8 3 -> hit 10 -> 21 (auto-advance), hand 2: 8 10 = 18 stand.
	bj.forced.append(_c(9))
	bj.hit()
	t.check(bj.active == 1, "21 on first split hand moves to the second")
	bj.stand()
	t.check(bj.phase == CasinoBlackjack.Phase.DONE and bj.results.size() == 2, "both split hands settled")
	t.check(String(bj.results[0]["outcome"]) == "win" and String(bj.results[1]["outcome"]) == "win" and bj.total_payout() == 80 and bj.total_stake() == 40, "split hands 21 and 18 vs 17 both win (80 back on 40)")

	# Split aces: one card each, no further play.
	bj.forced = _cards([0, 9, 0, 6, 12, 3])
	bj.start_round(10)
	bj.split()
	t.check(bj.phase == CasinoBlackjack.Phase.DONE, "split aces get one card each and stand")
	t.check(String(bj.results[0]["outcome"]) == "win" and int(bj.results[0]["payout"]) == 20, "split A+K counts as 21, pays 1:1")
	t.check(String(bj.results[1]["outcome"]) == "lose", "split A+4 (soft 15) loses to 17")

	# No split on unequal ranks (10 and K both worth 10).
	bj.forced = _cards([9, 9, 12, 6])
	bj.start_round(10)
	t.check(not bj.can_split(), "10 and K are not a pair for splitting")
	bj.stand()

	# Penetration: the shoe reshuffles at ~75%.
	var sh := CasinoBlackjack.new(99)
	var start_resh := sh.reshuffles
	var rounds := 0
	var max_pos := 0
	while sh.reshuffles == start_resh and rounds < 500:
		max_pos = maxi(max_pos, sh.shoe_pos)
		sh.start_round(10)
		while sh.phase == CasinoBlackjack.Phase.PLAYER:
			if CasinoBlackjack.total_of(sh.current_cards()) < 15:
				sh.hit()
			else:
				sh.stand()
		rounds += 1
	t.check(sh.reshuffles == start_resh + 1 and max_pos >= 234 and max_pos < 260, "shoe reshuffled at 75%% penetration (last pos %d)" % max_pos)

	# Seeded simulation sanity: basic play loses a little, no money from nowhere.
	var sim := CasinoBlackjack.new(7)
	var staked := 0
	var back := 0
	for i in 3000:
		sim.start_round(10)
		while sim.phase == CasinoBlackjack.Phase.PLAYER:
			var tot := CasinoBlackjack.total_of(sim.current_cards())
			if sim.can_split() and CasinoBlackjack.rank_of(sim.current_cards()[0]) in [0, 7]:
				sim.split()
			elif sim.can_double() and (tot == 10 or tot == 11):
				sim.double_down()
			elif tot < 17:
				sim.hit()
			else:
				sim.stand()
		staked += sim.total_stake()
		back += sim.total_payout()
	var rtp := float(back) / float(staked)
	t.check(rtp > 0.85 and rtp < 1.08, "blackjack 3000-round simulation return is sane (%.3f)" % rtp)


static func _test_roulette(t: Node) -> void:
	t.check(CasinoRoulette.WHEEL.size() == 37, "wheel has 37 pockets")
	var seen := {}
	for n in CasinoRoulette.WHEEL:
		seen[n] = true
	t.check(seen.size() == 37 and seen.has(0) and seen.has(36), "wheel holds 0..36 once each")
	t.check(CasinoRoulette.WHEEL[1] == 32 and CasinoRoulette.WHEEL[36] == 26, "European order: 0, 32 ... 26")
	var reds := 0
	var alternates := true
	for i in range(1, 37):
		if CasinoRoulette.color_of(CasinoRoulette.WHEEL[i]) == "red":
			reds += 1
		if CasinoRoulette.color_of(CasinoRoulette.WHEEL[i]) == CasinoRoulette.color_of(CasinoRoulette.WHEEL[(i % 36) + 1]):
			alternates = false
	t.check(reds == 18 and CasinoRoulette.color_of(0) == "green", "18 red, 18 black, 0 green")
	t.check(alternates, "red and black alternate around the wheel")
	t.check(CasinoRoulette.color_of(32) == "red" and CasinoRoulette.color_of(15) == "black" and CasinoRoulette.color_of(26) == "black", "32 red, 15 black, 26 black")

	# Every bet type over every number: returns and expected value.
	var bad := 0
	var amount := 10
	var bet_list: Array = []
	for n in 37:
		bet_list.append({"type": "straight", "arg": n, "amount": amount})
	for ty in ["red", "black", "odd", "even", "low", "high"]:
		bet_list.append({"type": ty, "arg": 0, "amount": amount})
	for a in 3:
		bet_list.append({"type": "dozen", "arg": a, "amount": amount})
		bet_list.append({"type": "column", "arg": a, "amount": amount})
	for b in bet_list:
		var ty := String(b["type"])
		var arg := int(b["arg"])
		var total_back := 0
		var wins := 0
		for n in 37:
			var expect := false
			match ty:
				"straight": expect = n == arg
				"red": expect = CasinoRoulette.REDS.has(n)
				"black": expect = n != 0 and not CasinoRoulette.REDS.has(n)
				"odd": expect = n != 0 and n % 2 == 1
				"even": expect = n != 0 and n % 2 == 0
				"low": expect = n >= 1 and n <= 18
				"high": expect = n >= 19
				"dozen": expect = n >= 1 + arg * 12 and n <= 12 + arg * 12
				"column": expect = n != 0 and ((n % 3 == 1 and arg == 0) or (n % 3 == 2 and arg == 1) or (n % 3 == 0 and arg == 2))
			var got := CasinoRoulette.bet_return(b, n)
			var want := amount * (CasinoRoulette.ratio(ty) + 1) if expect else 0
			if got != want or CasinoRoulette.wins(ty, arg, n) != expect:
				bad += 1
			total_back += got
			if expect:
				wins += 1
		# Every bet type: return over 37 numbers is 36 units -> house edge 1/37.
		if total_back != amount * 36:
			bad += 1
	t.check(bad == 0, "every bet type pays correctly on all 37 numbers (35:1, 2:1, 1:1) with 1/37 house edge")
	t.check(CasinoRoulette.ratio("straight") == 35 and CasinoRoulette.ratio("dozen") == 2 and CasinoRoulette.ratio("column") == 2 and CasinoRoulette.ratio("red") == 1, "payout ratios")
	t.check(CasinoRoulette.wins("column", 0, 34) and CasinoRoulette.wins("column", 1, 35) and CasinoRoulette.wins("column", 2, 36), "34/35/36 are in columns 1/2/3")
	var multi := [{"type": "red", "arg": 0, "amount": 10}, {"type": "straight", "arg": 7, "amount": 5}]
	t.check(CasinoRoulette.total_return(multi, 7) == 20 + 180 and CasinoRoulette.total_return(multi, 0) == 0 and CasinoRoulette.total_stake(multi) == 15, "combined bets resolve together")
	var rl := CasinoRoulette.new(2024)
	var hist := {}
	for i in 37000:
		var n := rl.spin()
		hist[n] = int(hist.get(n, 0)) + 1
	var fair := hist.size() == 37
	for k in hist:
		if int(hist[k]) < 800 or int(hist[k]) > 1200:
			fair = false
	t.check(fair, "seeded spins hit every pocket roughly evenly")


static func _test_slots(t: Node) -> void:
	t.check(CasinoSlots.total_weight() == 32, "each reel has 32 stops")
	var theo := CasinoSlots.theoretical_rtp()
	t.check(theo > 0.92 and theo < 0.95, "theoretical slot RTP %.4f (house edge 5-8%%)" % theo)
	var r1: Array[int] = [CasinoSlots.SEVEN, CasinoSlots.SEVEN, CasinoSlots.SEVEN]
	var r2: Array[int] = [CasinoSlots.SEVEN, CasinoSlots.GEAR, CasinoSlots.SEVEN]
	var r3: Array[int] = [CasinoSlots.CORE, CasinoSlots.CORE, CasinoSlots.SKULL]
	var r4: Array[int] = [CasinoSlots.BOLT, CasinoSlots.GEAR, CasinoSlots.BOLT]
	var r5: Array[int] = [CasinoSlots.GEAR, CasinoSlots.CHIP, CasinoSlots.SKULL]
	var r6: Array[int] = [CasinoSlots.SKULL, CasinoSlots.SKULL, CasinoSlots.SKULL]
	t.check(CasinoSlots.payout(r1, 10) == 1500, "7-7-7 pays x150")
	t.check(CasinoSlots.payout(r2, 10) == 80, "two 7s pay x8")
	t.check(CasinoSlots.payout(r3, 10) == 50, "two cores pay x5")
	t.check(CasinoSlots.payout(r4, 10) == 20, "two bolts pay x2")
	t.check(CasinoSlots.payout(r5, 10) == 0, "mixed symbols lose")
	t.check(CasinoSlots.payout(r6, 10) == 50, "three skulls pay x5")
	var sl := CasinoSlots.new(777)
	var spent := 0
	var won := 0
	for i in 200000:
		spent += 1
		won += CasinoSlots.payout(sl.spin(), 1)
	var rtp := float(won) / float(spent)
	t.check(rtp >= 0.90 and rtp <= 0.97, "200k seeded slot spins RTP %.4f in 0.90..0.97" % rtp)


static func _test_module(t: Node, hub: Hub) -> void:
	var casino := hub.module("casino")
	t.check(casino != null, "casino module loaded")
	if casino == null:
		return
	var keys := ["cashier", "bar", "roulette", "blackjack_1", "blackjack_2", "slots_1", "slots_2", "slots_3", "slots_4"]
	var all_found := true
	for k in keys:
		var it: HubInteractable = casino.interactables.get(k)
		if it == null or not it.is_in_group("hub_interactable"):
			all_found = false
			continue
		var p := it.global_position
		if hub.zone_at(p) != "casino":
			all_found = false
	t.check(all_found, "all 9 casino interactables exist inside the casino zone")
	var omni := 0
	for n in casino.find_children("*", "OmniLight3D", true, false):
		omni += 1
	t.check(omni <= 8, "casino uses at most 8 omni lights (%d)" % omni)

	# Save wallet to restore later.
	var save_credits := HubState.credits
	var save_chips := HubState.chips
	var save_bought := HubState.chips_bought_today
	var save_stats := HubState.stats.duplicate()

	await _test_cashier(t, hub, casino)
	await _test_slot_machines(t, hub, casino)
	await _test_tables(t, hub, casino)
	await _test_bar(t, hub, casino)
	await _test_session(t, hub, casino)

	# Restore wallet.
	HubState.credits = save_credits
	HubState.chips = save_chips
	HubState.chips_bought_today = save_bought
	HubState.stats = save_stats
	HubState.save_game()
	HubState.wallet_changed.emit()


## Cashier window: buy and cash out by clicking 3D bill stacks / chip stacks.
static func _test_cashier(t: Node, hub: Hub, casino: Node) -> void:
	var cash: CasinoCashier = casino.cashier
	t.check(cash != null and cash.buy_buttons.size() == 4, "cashier counter has 4 clickable bill stacks")
	HubState.change("credits", 2000, "test_casino")
	HubState.chips_bought_today = 0
	casino.interactables["cashier"].trigger()
	await t.frames(2)
	t.check(hub.is_focused() and hub.focus_owner == cash and not hub.is_panel_open(), "cashier focuses the camera on the counter (no popup)")
	var left := HubState.chips_left_today()
	var chips0 := HubState.chips
	var cr0 := HubState.credits
	(cash.buy_buttons[100] as HubClickable).click()
	t.check(HubState.chips == chips0 + 100 and HubState.credits == cr0 - 100 and HubState.chips_left_today() == left - 100, "clicking the 100 bills buys 100 Chips against today's cap")
	t.check(cash.pending.size() == 1, "cashier slides a chip stack to your side")
	var c_lbl: String = cash._cap_label.text
	t.check(c_lbl.begins_with(str(left - 100)), "lit cap sign shows Chips left today (%s)" % c_lbl)
	cash.collect_pending()
	t.check(cash.pending.is_empty(), "collecting takes the stack off the counter")
	await t.frames(1)
	cr0 = HubState.credits
	t.check(cash.cash_buttons.has(100), "your chip stacks are clickable for cash-out")
	(cash.cash_buttons[100] as HubClickable).click()
	t.check(HubState.chips == chips0 and HubState.credits == cr0 + 90, "clicking your 100-chip stack cashes out 90 Credits (10% fee)")
	t.check(cash.last_line.contains("90") and cash.last_line.contains("10%"), "cashier says the Credits amount and fee")
	await t.frames(1)
	HubState.chips_bought_today = HubState.DAILY_CHIP_CAP
	var before := HubState.chips
	var got: int = cash.buy(50)
	t.check(got == 0 and HubState.chips == before and cash.last_line.contains("limit"), "daily cap blocks further purchases (cashier says so)")
	HubState.chips_bought_today = 0
	cash.refresh()
	HubState.buy_chips(40)
	var all_n := HubState.chips
	cr0 = HubState.credits
	(cash.cash_buttons[-1] as HubClickable).click()
	t.check(HubState.chips == 0 and HubState.credits == cr0 + int(floor(all_n * 0.9)), "ALL stack cashes out every Chip")
	hub.end_focus(0.0)
	await t.frames(2)
	t.check(not hub.is_focused() and cash.pending.is_empty() and not cash.using, "Esc/leave collects anything left on the counter")
	# Module helpers go through the same path.
	HubState.chips_bought_today = 0
	chips0 = HubState.chips
	casino._cashier_buy(100)
	t.check(HubState.chips == chips0 + 100, "casino._cashier_buy uses the counter")
	cash.collect_pending()


## Bolt Bandit cabinets: clickable SPIN, real reels, tray payout.
static func _test_slot_machines(t: Node, hub: Hub, casino: Node) -> void:
	t.check(casino.machines.size() == 4, "4 Bolt Bandit cabinets in the world")
	var m: CasinoSlotMachine = casino.machines[1]
	HubState.chips_bought_today = 0
	HubState.buy_chips(500)
	casino.interactables["slots_2"].trigger()
	await t.frames(2)
	t.check(hub.is_focused() and hub.focus_owner == m and m.player_using and not hub.is_panel_open(), "walking up to a machine focuses on its face (no popup)")
	# Bet limits through the BET buttons.
	for i in 6:
		m.bet_down_button.click()
	t.check(m.bet() == CasinoSlots.BETS[0] and not m.bet_down_button.enabled, "BET - stops at the minimum bet")
	for i in 6:
		m.bet_up_button.click()
	t.check(m.bet() == CasinoSlots.BETS[CasinoSlots.BETS.size() - 1] and not m.bet_up_button.enabled, "BET + stops at the maximum bet")
	m.bet_down_button.click()
	m.bet_down_button.click()
	var bet := m.bet()
	t.check(bet == 5, "bet set to 5 with the buttons")
	# Losing spin.
	var hands0 := int(HubState.stats.get("casino_hands", 0))
	var chips0 := HubState.chips
	m.forced = _syms(CasinoSlots.GEAR, CasinoSlots.CHIP, CasinoSlots.SKULL)
	m.spin_button.click()
	t.check(m.spinning and HubState.chips == chips0 - bet, "clicking SPIN takes the bet and spins the reels")
	t.check(not m.bet_up_button.enabled, "bet is locked while the reels spin")
	m.spin_button.click()
	t.check(HubState.chips == chips0 - bet, "a second SPIN click mid-spin does nothing")
	m.step(1.0)
	var r0_stopped := m._state[0] != CasinoSlotMachine.SPIN and m._state[2] == CasinoSlotMachine.SPIN
	t.check(r0_stopped, "reels stop one by one (reel 1 stopping while reel 3 spins)")
	m.finish_now()
	var shown_ok := m.shown_symbol(0) == CasinoSlots.GEAR and m.shown_symbol(1) == CasinoSlots.CHIP and m.shown_symbol(2) == CasinoSlots.SKULL
	t.check(not m.spinning and shown_ok, "reels come to rest on the logic's symbols")
	t.check(m.tray_amount == 0 and HubState.chips == chips0 - bet, "a losing spin leaves the tray empty")
	t.check(int(HubState.stats.get("casino_hands", 0)) == hands0 + 1, "slot spin counts in casino_hands")
	# Winning spin: CORE CORE CORE pays x40 into the tray.
	chips0 = HubState.chips
	m.forced = _syms(CasinoSlots.CORE, CasinoSlots.CORE, CasinoSlots.CORE)
	t.check(m.player_spin(), "Space/lever path spins too")
	m.finish_now()
	var want := CasinoSlots.payout(_syms(CasinoSlots.CORE, CasinoSlots.CORE, CasinoSlots.CORE), bet)
	t.check(m.last_payout == want and m.tray_amount == want, "triple CORE drops %d Chips into the tray" % want)
	t.check(m.shown_symbol(1) == CasinoSlots.CORE, "middle reel shows CORE")
	t.check(HubState.chips == chips0 - bet, "winnings wait in the tray until collected")
	t.check(int(HubState.stats.get("casino_biggest_win", 0)) >= want - bet, "biggest win stat tracked")
	m.tray_click.click()
	t.check(m.tray_amount == 0 and HubState.chips == chips0 - bet + want, "clicking the tray collects into Chips")
	# Another win, then leave: auto-collect.
	chips0 = HubState.chips
	m.forced = _syms(CasinoSlots.BOLT, CasinoSlots.GEAR, CasinoSlots.BOLT)
	m.player_spin()
	m.finish_now()
	t.check(m.tray_amount == bet * CasinoSlots.PAIR_BOLT, "two bolts pay x2 into the tray")
	hub.end_focus(0.0)
	await t.frames(2)
	t.check(not m.player_using and m.tray_amount == 0 and HubState.chips == chips0 - bet + bet * CasinoSlots.PAIR_BOLT, "leaving the machine auto-collects the tray")
	# Leaving mid-spin pays the win when the reels stop.
	casino.open_slots(1)
	await t.frames(1)
	chips0 = HubState.chips
	m.forced = _syms(CasinoSlots.SEVEN, CasinoSlots.SEVEN, CasinoSlots.GEAR)
	m.player_spin()
	hub.end_focus(0.0)
	m.finish_now()
	t.check(m.tray_amount == 0 and HubState.chips == chips0 - bet + bet * CasinoSlots.PAIR_SEVEN, "walking away mid-spin still pays the win")
	# Not enough chips.
	var save_chips := HubState.chips
	HubState.chips = 0
	casino.open_slots(1)
	await t.frames(1)
	t.check(not m.player_spin() and not m.spinning, "no spin without enough Chips")
	hub.end_focus(0.0)
	HubState.chips = save_chips
	await t.frames(1)
	# Regulars play machines 1 and 4 (no Chips change hands).
	var npc_m: CasinoSlotMachine = casino.machines[0]
	chips0 = HubState.chips
	casino.kick_slot(0)
	t.check(npc_m.spinning and not npc_m.by_player, "a regular spins machine 1")
	npc_m.finish_now()
	t.check(HubState.chips == chips0 and npc_m.tray_amount == 0, "NPC spins don't touch the pilot's Chips")
	# Regular steps aside when the pilot takes machine 1.
	casino.open_slots(0)
	await t.frames(40)
	var regular: Node3D = casino._slot_npcs[0]["root"]
	t.check(regular.position.distance_to(casino._slot_npcs[0]["aside"]) < 0.2, "the regular steps aside for the pilot")
	hub.end_focus(0.0)
	await t.frames(2)


## Roulette / blackjack (other modules replace these with in-world tables).
static func _test_tables(t: Node, hub: Hub, casino: Node) -> void:
	var chips_before := 0
	HubState.chips_bought_today = 0
	HubState.buy_chips(500)
	for k in ["roulette", "blackjack_1", "blackjack_2"]:
		var it: HubInteractable = casino.interactables.get(k)
		if it == null:
			continue
		it.trigger()
		await t.frames(2)
		t.check(hub.is_panel_open() or hub.is_focused(), "%s opens its table" % k)
		hub.close_panel()
		hub.end_focus(0.0)
		await t.frames(1)

	casino.open_roulette()
	await t.frames(2)
	var rp: Node = (hub.current_panel.find_children("*", "HBoxContainer", true, false) as Array).filter(func(n: Node) -> bool: return n.has_method("_place"))[0]
	rp._place("red", 0)
	rp._place("straight", 17)
	chips_before = HubState.chips
	rp._spin()
	t.check(HubState.chips == chips_before - 20 and rp.spinning, "roulette spin takes 20 Chips and animates")
	await t.frames(5)
	rp._finish_spin()
	t.check(HubState.chips == chips_before - 20 + CasinoRoulette.total_return(rp.spin_bets, rp.result), "roulette pays the right amount")
	t.check(casino.roulette_history.size() >= 1 and int(casino.roulette_history[0]) == rp.result, "roulette history records the number")
	hub.close_panel()
	await t.frames(1)

	casino.open_blackjack(0)
	await t.frames(2)
	var bp: Node = (hub.current_panel.find_children("*", "VBoxContainer", true, false) as Array).filter(func(n: Node) -> bool: return n.has_method("_deal"))[0]
	var table: CasinoBlackjack = casino.bj_tables[0]
	table.forced = _cards([9, 9, 8, 7])  # 19 vs 18
	chips_before = HubState.chips
	bp._set_bet(50)
	bp._deal()
	t.check(HubState.chips == chips_before - 50 and table.phase == CasinoBlackjack.Phase.PLAYER, "blackjack deal takes the bet")
	var hands1 := int(HubState.stats.get("casino_hands", 0))
	bp._stand()
	t.check(HubState.chips == chips_before + 50, "blackjack 19 vs 18 pays 1:1 through the panel")
	t.check(int(HubState.stats.get("casino_hands", 0)) == hands1 + 1, "blackjack hand counts in casino_hands")
	t.check(int(HubState.stats.get("casino_biggest_win", 0)) >= 50, "biggest win stat tracked")
	# Closing mid-hand settles it.
	table.forced = _cards([9, 9, 8, 7])
	bp._deal()
	hub.close_panel()
	await t.frames(2)
	t.check(table.phase == CasinoBlackjack.Phase.DONE and HubState.chips == chips_before + 100, "closing the table mid-hand stands and settles")



## Bar: the bartender slides a glass down the bar.
static func _test_bar(t: Node, hub: Hub, casino: Node) -> void:
	var cr1 := HubState.credits
	var n0: int = casino.drinks.size()
	casino.interactables["bar"].trigger()
	t.check(HubState.credits == cr1 - casino.DRINK_PRICE, "bar drink costs %d Credits" % casino.DRINK_PRICE)
	t.check(casino.drinks.size() == n0 + 1, "bartender slides a glass along the bar")
	var bub: Node = casino.bartender.get_node_or_null("SpeechBubble")
	t.check(bub != null, "bartender says a line in a speech bubble")
	var save := HubState.credits
	HubState.credits = 3
	t.check(not casino.buy_drink() and HubState.credits == 3, "no drink without 10 Credits")
	HubState.credits = save


## Session HUD: entering starts it, plays and net tracked, leaving ends it.
static func _test_session(t: Node, hub: Hub, casino: Node) -> void:
	var home := hub.pilot.global_position
	hub.pilot.global_position = Vector3(-30, 0.1, -20)
	# The casino checks the pilot's zone in _process. On a slow CI runner
	# several physics frames can pass inside one idle frame, so wait for
	# idle (process) frames, not physics frames.
	for i in 3:
		await t.get_tree().process_frame
	t.check(casino.in_session and casino.hud_label.is_visible_in_tree(), "entering the casino starts a session and shows the HUD")
	casino.record_play("slots", 10, 30)
	t.check(casino.session_net == 20 and casino.session_hands == 1, "session tracks net Chips and plays")
	t.check(casino.hud_label.text.contains("+20"), "HUD shows session net")
	t.check(casino.format_time(75.0) == "1:15" and casino.format_time(3725.0) == "1:02:05", "session timer formatting")
	hub.pilot.global_position = home
	for i in 3:
		await t.get_tree().process_frame
	t.check(not casino.in_session and not casino.hud_label.is_visible_in_tree(), "leaving the casino ends the session and hides the HUD")
