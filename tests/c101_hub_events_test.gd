extends Node
## C101 scheduled hub events: the hub-clock schedule (deterministic per hub
## day), Fight Night purses / house cut / packed stands, Gearhead's and
## Quartermaster flash sales, Lucky Bolt happy hour bonus Chips, the plaza
## events board, venue sandwich boards and PA calls.

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	print("== C101 scheduled hub events ==")
	GameState.save_path = "user://c101_test_save.json"
	HubState.save_path = "user://c101_test_hub.json"
	LootVault.save_path = "user://c101_test_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	HubEvents.enabled = true
	_test_schedule()
	_test_fight_night()
	_test_sales()
	_test_happy_hour()
	_test_text()
	await _test_world()
	HubEvents.now_override = -1.0
	print("== C101: %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


## First hub day at or after d0 that runs event id.
func _day_with(id: String, d0: int = 20000) -> int:
	for d in range(d0, d0 + 400):
		for ev in HubEvents.schedule(d):
			if String(ev["id"]) == id:
				return d
	return -1


func _ev(d: int, id: String) -> Dictionary:
	for ev in HubEvents.schedule(d):
		if String(ev["id"]) == id:
			return ev
	return {}


## Pins the clock to the middle of event id on hub day d (or before it).
func _pin(d: int, id: String, before: bool = false) -> Dictionary:
	var ev := _ev(d, id)
	var m := float(ev["start"]) - 30.0 if before else (float(ev["start"]) + float(ev["end"])) / 2.0
	HubEvents.now_override = HubEvents.at(d, m)
	return ev


func _test_schedule() -> void:
	var a := JSON.stringify(HubEvents.schedule(20001))
	HubEvents.schedule(20002)
	check(JSON.stringify(HubEvents.schedule(20001)) == a, "schedule is deterministic per hub day")
	var differs := false
	var counts := {}
	var ok := true
	for d in range(20000, 20200):
		if JSON.stringify(HubEvents.schedule(d)) != a:
			differs = true
		for ev in HubEvents.schedule(d):
			var id := String(ev["id"])
			counts[id] = int(counts.get(id, 0)) + 1
			var sh: Array = HubEvents.def(id)["start_hours"]
			if int(ev["start"]) < int(sh[0]) * 60 or int(ev["start"]) > int(sh[1]) * 60 or int(ev["end"]) <= int(ev["start"]) or int(ev["end"]) > 1440:
				ok = false
	check(differs, "the lineup changes from day to day")
	check(ok, "every window opens in its start_hours and ends by midnight")
	check(int(counts.get("happy_hour", 0)) == 200 and int(counts.get("gearhead_sale", 0)) == 200, "happy hour and Gearhead's sale run every hub day")
	var fn := int(counts.get("fight_night", 0))
	check(fn > 110 and fn < 190, "Fight Night runs on about 75%% of days (%d/200)" % fn)
	check(HubEvents.clock_text(HubEvents.at(20001, 19 * 60 + 30)) == "19:30", "hub clock reads 19:30 at hub minute 1170")
	check(is_equal_approx(HubEvents.day_seconds(), 3600.0), "one hub day per real hour by default")
	check(HubEvents.day_index(HubEvents.at(20001, 1439.0)) == 20001 and HubEvents.day_index(HubEvents.at(20002, 0.5)) == 20002, "hub days roll over at midnight")


func _test_fight_night() -> void:
	var d := _day_with("fight_night")
	check(d >= 0, "found a Fight Night day")
	var ev := _pin(d, "fight_night", true)
	check(not HubEvents.is_live("fight_night") and HubEvents.purse_mult() == 1.0 and is_equal_approx(ArenaBetting.live_fee(), ArenaBetting.HOUSE_FEE), "before Fight Night: base purse and 7% cut")
	check(HubEvents.status(ev).begins_with("in "), "status counts down to the start (%s)" % HubEvents.status(ev))
	_pin(d, "fight_night")
	check(HubEvents.is_live("fight_night"), "Fight Night is live mid-window")
	check(is_equal_approx(HubEvents.purse_mult(), 1.5) and is_equal_approx(ArenaBetting.live_fee(), 0.0), "Fight Night: purses x1.5, no house cut")
	check(ArenaBetting.payout(100, 0, [1000, 500], 0, ArenaBetting.live_fee()) == 150, "Fight Night pool payout has no fee (150 for 100)")
	check(HubEvents.extra_crowd() == 30, "Fight Night packs 30 more fans")
	check(HubEvents.status(_ev(d, "fight_night")).begins_with("NOW"), "status reads NOW while it runs")
	HubEvents.enabled = false
	check(not HubEvents.is_live("fight_night") and HubEvents.purse_mult() == 1.0, "events off: nothing is live")
	HubEvents.enabled = true


func _test_sales() -> void:
	var d := _day_with("gearhead_sale")
	_pin(d, "gearhead_sale", true)
	var items := HubEvents.gearhead_items(d)
	check(items.size() == 1, "Gearhead's puts one part on sale")
	var stock := VendorLogic.daily_stock()
	var best := 0
	var in_stock := false
	for e in stock:
		best = maxi(best, int(PartDB.get_part(String(e["id"])).get("tier", 0)))
		if String(e["id"]) == String(items[0]):
			in_stock = true
	var pid := String(items[0])
	check(in_stock and int(PartDB.get_part(pid).get("tier", 0)) == best, "the sale part is the best tier on today's shelf (%s)" % pid)
	check(VendorLogic.shelf_price(pid) == VendorLogic.buy_price(pid), "no discount before the sale opens")
	_pin(d, "gearhead_sale")
	var sale := int(round(VendorLogic.buy_price(pid) * 0.7))
	check(VendorLogic.shelf_price(pid) == sale, "flash sale: 30%% off (%d -> %d)" % [VendorLogic.buy_price(pid), sale])
	var other := ""
	for e in stock:
		if String(e["id"]) != pid:
			other = String(e["id"])
	check(other == "" or VendorLogic.shelf_price(other) == VendorLogic.buy_price(other), "other shelf parts keep their price")
	HubState.credits = 100000
	HubState.fame = 1000
	var c0 := HubState.credits
	var why := VendorLogic.buy_block_reason(pid)
	if why == "":
		check(VendorLogic.buy_part(pid) and HubState.credits == c0 - sale, "buying the sale part charges the sale price")
	else:
		print("  (skip buy: %s)" % why)
	# Quartermaster
	var dq := _day_with("qm_sale")
	_pin(dq, "qm_sale")
	var q := HubEvents.qm_items(dq)
	check(q.size() == 2 and q[0] != q[1], "Quartermaster discounts two lines (%s)" % [q])
	var no_rank := true
	for id in q:
		if Quartermaster.entry(String(id)).has("rank"):
			no_rank = false
	check(no_rank, "only lines every rank can buy go on sale")
	var qid := String(q[0])
	var list := int(Quartermaster.entry(qid)["price"])
	check(Quartermaster.price(qid) == int(round(list * 0.75)), "supply sale: 25%% off %s (%d -> %d)" % [qid, list, Quartermaster.price(qid)])
	var c1 := HubState.credits
	var r := Quartermaster.buy(qid)
	check(bool(r["ok"]) and HubState.credits == c1 - Quartermaster.price(qid), "Quartermaster charges the sale price (%s)" % r["msg"])
	_pin(dq, "qm_sale", true)
	check(Quartermaster.price(qid) == list, "list price outside the sale")


func _test_happy_hour() -> void:
	var d := _day_with("happy_hour")
	_pin(d, "happy_hour", true)
	check(HubEvents.chip_bonus(100) == 0, "no bonus Chips outside happy hour")
	_pin(d, "happy_hour")
	check(HubEvents.chip_bonus(100) == 10, "happy hour: +10 Chips per 100")
	var n := HubState.DAILY_CHIP_CAP
	check(int(floor((n + HubEvents.chip_bonus(n)) * HubState.CHIP_PRICE * (1.0 - HubState.CASHOUT_FEE))) <= n * HubState.CHIP_PRICE, "buying and cashing out in happy hour never makes Credits")


func _test_text() -> void:
	var d := _day_with("fight_night")
	_pin(d, "fight_night")
	var h := HubEvents.headlines()
	var now_line := false
	for e in h:
		if String(e["text"]).begins_with("FIGHT NIGHT NOW") and String(e["kind"]) == "event":
			now_line = true
	check(now_line, "headlines() leads with the running Fight Night (for the ticker / paper)")
	check(h.size() >= 2, "headlines() also lists what is coming up (%d)" % h.size())
	check(HubEvents.today_lines().size() == HubEvents.schedule(d).size(), "today_lines() lists the whole lineup")
	var gs := _ev(_day_with("gearhead_sale"), "gearhead_sale")
	check(HubEvents.blurb(gs).begins_with("30% off "), "sale blurb names the deal (%s)" % HubEvents.blurb(gs))


## A fight locked in Fight Night keeps its 0% cut when it settles after the
## window, also when the game was closed mid-fight and it settles on boot.
func _test_locked_fee(arena: Node, d: int, ev: Dictionary) -> void:
	HubEvents.now_override = HubEvents.at(d, float(ev["start"]) + 60.0)
	var cf: Dictionary = (arena.call("card") as Array)[0]
	var idx := int(cf["index"])
	var winner := int((arena.call("_card_payload", cf)["result"] as Dictionary)["winner"])
	HubState.chips = 5000
	var why: String = arena.call("place_bet", 0, winner, 200, idx)
	check(why == "", "bet placed on the card fight (%s)" % why)
	arena.call("start_card_fight", "ambient")
	check(cf.has("fee") and is_equal_approx(float(cf["fee"]), 0.0), "bets lock in Fight Night: the 0%% cut is stored on the fight (%s)" % cf.get("fee"))
	# Quit mid-fight: drop the playback, save, then reboot after Fight Night.
	var pb: Node = arena.get("playback")
	pb.set("on_done", Callable())
	pb.queue_free()
	arena.set("_live_card_index", -1)
	await _frames(1)
	HubState.save_game()
	HubEvents.now_override = HubEvents.at(d, float(ev["end"]) + 60.0)
	check(is_equal_approx(ArenaBetting.live_fee(), ArenaBetting.HOUSE_FEE), "Fight Night over: the live cut is back to 7%")
	HubState.load_game()
	var saved: Dictionary = {}
	for c in arena.call("card"):
		if int(c["index"]) == idx:
			saved = c
	check(not saved.is_empty() and is_equal_approx(float(saved.get("fee", -1.0)), 0.0), "the locked fee survives a save and load")
	var pools: Array = saved["pools"]
	var no_fee := ArenaBetting.payout(200, winner, pools, winner, 0.0)
	var with_fee := ArenaBetting.payout(200, winner, pools, winner, ArenaBetting.HOUSE_FEE)
	var chips0 := HubState.chips
	arena.call("_load_state")
	check(HubState.chips - chips0 == no_fee and no_fee > with_fee, "settled on the next boot after Fight Night: paid with the locked 0%% cut (%d, not %d)" % [HubState.chips - chips0, with_fee])


func _qm_button(body: Node, qid: String) -> Button:
	var nm := Quartermaster.display_name(Quartermaster.entry(qid))
	var stack: Array = [body]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is HBoxContainer and n.get_child_count() > 0 and n.get_child(0) is Label and (n.get_child(0) as Label).text == nm and n.get_child(-1) is Button:
			return n.get_child(-1)
		stack.append_array(n.get_children())
	return null


## An open Quartermaster menu re-prices when a supply sale starts or ends,
## and buy() won't charge a price the player wasn't shown.
func _test_qm_menu(hub: Node, eb: Node) -> void:
	var dq := _day_with("qm_sale")
	var qid := String(HubEvents.qm_items(dq)[1])
	var list := int(Quartermaster.entry(qid)["price"])
	_pin(dq, "qm_sale")
	var sale := Quartermaster.price(qid)
	_pin(dq, "qm_sale", true)
	eb.call("refresh")
	HubState.credits = sale
	var vend: Node = hub.module("vendors")
	vend.call("open_quartermaster_list")  # the list menu (Quartermaster itself opens the trader screen now)
	var body: Node = vend.get("_panel_body")
	var b := _qm_button(body, qid)
	check(b != null and b.disabled and b.text == "Buy  " + HubUI.money(list), "before the sale: list price, can't afford it (%s)" % (b.text if b else "no button"))
	_pin(dq, "qm_sale")
	eb.call("refresh")
	b = _qm_button(body, qid)
	check(b != null and not b.disabled and b.text == "Buy  " + HubUI.money(sale), "sale starts: the open menu shows the sale price and enables Buy (%s)" % (b.text if b else "no button"))
	HubEvents.now_override = HubEvents.at(dq, float(_ev(dq, "qm_sale")["end"]) + 5.0)
	eb.call("refresh")
	b = _qm_button(body, qid)
	check(b != null and b.disabled and b.text == "Buy  " + HubUI.money(list), "sale ends: the open menu goes back to list price (%s)" % (b.text if b else "no button"))
	HubState.credits = 100000
	var c0 := HubState.credits
	var r := Quartermaster.buy(qid, "", sale)
	check(not bool(r["ok"]) and bool(r.get("changed", false)) and HubState.credits == c0, "buying at a stale sale price charges nothing (%s)" % r["msg"])
	hub.call("close_panel")


func _test_world() -> void:
	var d := _day_with("fight_night")
	var ev := _pin(d, "fight_night", true)
	HubState.flags.erase("vendor_stock")   # restock the shelf bought from above
	var hub: Hub = load("res://scripts/hub/hub.gd").new()
	add_child(hub)
	await _frames(5)
	var eb: Node = hub.module("event_board")
	check(eb != null, "event board module loaded")
	if eb == null:
		hub.queue_free()
		return
	eb.call("refresh")
	var clock: Label3D = eb.get("clock_label")
	check(clock.text == "HUB " + HubEvents.clock_text(), "board clock shows hub time (%s)" % clock.text)
	var rows: Array = eb.get("rows")
	var row_text := ""
	for r in rows:
		row_text += (r["label"] as Label3D).text + "\n"
	check(row_text.contains("FIGHT NIGHT") and row_text.contains(HubEvents.window_text(ev)), "board lists Fight Night with its window")
	var stands: Dictionary = eb.get("stands")
	var st: Dictionary = stands["fight_night"]
	check((st["root"] as Node3D).visible and (st["label"] as Label3D).text.contains("OPENS IN"), "Ring sandwich board counts down to Fight Night")
	var arena: Node = hub.module("arena")
	var base_crowd: int = (arena.get("crowd") as Array).size()
	var base_purse: int = arena.call("bout_purse", 0)
	# The PA calls the start.
	_pin(d, "fight_night")
	HubEvents.now_override = HubEvents.at(d, float(ev["start"]) + 1.0)
	eb.call("refresh")
	var said: Array = eb.get("said")
	check(not said.is_empty() and String(said[-1]).contains("Fight Night is ON at the Ring"), "PA calls Fight Night open (%s)" % ("" if said.is_empty() else said[-1]))
	check((arena.get("crowd") as Array).size() >= base_crowd + 25, "the stands pack up (%d -> %d)" % [base_crowd, (arena.get("crowd") as Array).size()])
	var fn_purse: int = arena.call("bout_purse", 0)
	check(fn_purse > base_purse, "ranked purse is boosted (%d -> %d)" % [base_purse, fn_purse])
	check((st["label"] as Label3D).text.begins_with("ON NOW"), "Ring sandwich board says ON NOW")
	var n_said := said.size()
	eb.call("refresh")
	check((eb.get("said") as Array).size() == n_said, "PA calls each opening once")
	# Fight Night over: crowd goes home.
	HubEvents.now_override = HubEvents.at(d, float(ev["end"]) + 5.0)
	eb.call("refresh")
	check((arena.get("crowd") as Array).size() == base_crowd, "the extra fans leave after Fight Night")
	# Gearhead's tags.
	var dg := _day_with("gearhead_sale")
	_pin(dg, "gearhead_sale")
	eb.call("refresh")
	var broker: Node = hub.module("vendors").get("broker")
	var pid := String(HubEvents.gearhead_items(dg)[0])
	var tag_text := ""
	for n in broker.get("stock_nodes"):
		if String(n["id"]) == pid:
			tag_text = (n["tag"] as Label3D).text
	check(tag_text.contains("SALE -30%") or tag_text.contains("RANK"), "Gearhead's shelf tag shows the sale (%s)" % tag_text.replace("\n", " | "))
	# Happy hour at the cage.
	var dh := _day_with("happy_hour")
	_pin(dh, "happy_hour")
	var cashier: Node = hub.module("casino").get("cashier")
	HubState.credits = 5000
	HubState.chips_bought_today = 0
	var chips0 := HubState.chips
	var got: int = cashier.call("buy", 100)
	check(got == 100 and HubState.chips == chips0 + 110, "happy hour: 100 Chips bought, 110 in hand")
	check(HubState.chips_left_today() == HubState.DAILY_CHIP_CAP - 100, "bonus Chips don't count toward the daily cap")
	await _test_locked_fee(arena, d, ev)
	_test_qm_menu(hub, eb)
	# Events off: board and stands hide.
	HubEvents.enabled = false
	eb.call("refresh")
	check(not (eb.get("board") as Node3D).visible and not (st["root"] as Node3D).visible, "events off: board and stands hide")
	HubEvents.enabled = true
	hub.queue_free()
	await _frames(2)
