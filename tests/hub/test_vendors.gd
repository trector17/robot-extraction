extends RefCounted
## Vendor Row tests: part pricing, selling rules, daily stock, Scrap
## Exchange, ramen, cosmetics unlocks and the contract board.


const ArcadeLogic := preload("res://scripts/hub/arcade/arcade_logic.gd")


static func run(t: Node, hub: Hub) -> void:
	var m: Node3D = hub.module("vendors")
	t.check(m != null, "vendors module loaded")
	if m == null:
		return

	# Snapshot state we mutate.
	var inv0: Array = GameState.inventory.duplicate(true)
	var eq0: Dictionary = GameState.equipped.duplicate(true)
	var lo0: Dictionary = GameState.loadout.duplicate(true)
	var scrap0 := GameState.scrap
	var runs0 := GameState.runs
	var ext0 := GameState.extracts
	var cr0 := HubState.credits
	var fame0 := HubState.fame
	var flags0: Dictionary = HubState.flags.duplicate(true)
	var stats0: Dictionary = HubState.stats.duplicate(true)
	var prof0: Dictionary = HubState.profile.duplicate(true)

	# ---- pricing by tier
	t.check(VendorLogic.sell_price("light_frame") == 20, "Scrap-tier part sells for 20 Cr")
	t.check(VendorLogic.sell_price("brawler_hull") == 60, "Standard-tier part sells for 60 Cr")
	t.check(VendorLogic.sell_price("siege_body") == 160, "Refined-tier part sells for 160 Cr")
	t.check(VendorLogic.sell_price("junk_frame") == 0, "junk part is worth 0")
	t.check(VendorLogic.buy_price("brawler_hull") == 150, "buy price is 2.5x sell (150 Cr)")
	var prices: Dictionary = VendorLogic.data()["tier_sell_price"]
	t.check(int(prices["Legendary"]) == 400 and int(prices["Mystic"]) == 1000, "Legendary/Mystic prices in data")

	# ---- selling rules
	_set_stash({"light_frame": 1, "brawler_hull": 2, "junk_frame": 3, "scrap_rifle": 2, "buzz_saw": 1, "scout_wheels": 1, "battery_core": 1},
		{"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "scrap_rifle", "weapon_r": "scrap_rifle", "core": "battery_core"})
	t.check(VendorLogic.free_count("scrap_rifle") == 0, "two equipped rifles leave 0 free")
	t.check(VendorLogic.free_count("brawler_hull") == 2, "unequipped hulls are free")
	t.check(not VendorLogic.sell_part("junk_frame") and GameState.owned("junk_frame") == 3, "cannot sell junk parts")
	t.check(not VendorLogic.sell_part("light_frame") and GameState.owned("light_frame") == 1, "cannot sell the equipped copy")
	t.check(not VendorLogic.sell_part("scrap_rifle"), "cannot sell equipped duplicates")
	t.check(VendorLogic.sell_block_reason("junk_frame") != "" and VendorLogic.sell_block_reason("brawler_hull") == "", "sell block reasons")
	var cr := HubState.credits
	var sold0 := int(HubState.stats.get("parts_sold", 0))
	t.check(VendorLogic.sell_part("brawler_hull"), "sell a free Standard part")
	t.check(HubState.credits == cr + 60 and GameState.owned("brawler_hull") == 1, "selling pays 60 Cr and removes one copy")
	t.check(int(HubState.stats.get("parts_sold", 0)) == sold0 + 1, "parts_sold stat bumped")
	t.check(HubState.ledger_total("credits", "sell_part") >= 60, "sale logged as sell_part")
	VendorLogic.sell_part("brawler_hull")
	t.check(GameState.owned("brawler_hull") == 0, "selling the last copy clears it from the stash")
	t.check(not VendorLogic.sell_part("brawler_hull"), "cannot sell what you don't own")

	# ---- daily stock
	var s1 := VendorLogic.daily_stock("2030-01-01")
	var s1b := VendorLogic.daily_stock("2030-01-01")
	var s2 := VendorLogic.daily_stock("2030-01-02")
	t.check(s1.size() == 6, "daily stock has 6 parts")
	t.check(str(s1) == str(s1b), "daily stock deterministic for the same date")
	var differs := false
	for d in ["2030-01-02", "2030-01-03", "2030-01-04"]:
		if str(VendorLogic.daily_stock(d)) != str(s1):
			differs = true
	t.check(differs and s2.size() == 6, "stock rotates on other dates")
	var all_ok := true
	var uniq := {}
	for e in s1:
		var sid := String(e["id"])
		uniq[sid] = true
		if PartDB.is_junk(sid) or int(e["price"]) != VendorLogic.buy_price(sid) or int(e["qty"]) < 1:
			all_ok = false
	t.check(all_ok and uniq.size() == 6, "stock is unique, non-junk, priced at buy price with quantity")

	# ---- buying
	var date := "2030-01-01"
	var pick: Dictionary = s1[0]
	for e in s1:
		if int(e["qty"]) >= 2:
			pick = e
	var bid := String(pick["id"])
	HubState.credits = 100000
	var own_before := GameState.owned(bid)
	var left_before := VendorLogic.stock_left(bid, date)
	t.check(left_before == int(pick["qty"]), "fresh day stock quantity is full")
	t.check(VendorLogic.buy_part(bid, date), "buy a stock part")
	t.check(HubState.credits == 100000 - VendorLogic.buy_price(bid), "buying deducts Credits")
	t.check(GameState.owned(bid) == own_before + 1, "bought part lands in the stash")
	t.check(VendorLogic.stock_left(bid, date) == left_before - 1, "stock quantity decreases")
	while VendorLogic.stock_left(bid, date) > 0:
		VendorLogic.buy_part(bid, date)
	t.check(not VendorLogic.buy_part(bid, date) and VendorLogic.buy_block_reason(bid, date) == "Sold out", "cannot buy past the limit")
	t.check(VendorLogic.stock_left("junk_frame", date) == 0, "parts not in stock cannot be bought")
	var other := String(s1[1]["id"]) if String(s1[0]["id"]) == bid else String(s1[0]["id"])
	HubState.credits = 1
	t.check(not VendorLogic.buy_part(other, date) and HubState.credits == 1, "cannot buy without enough Credits")
	var full := true
	for e in VendorLogic.daily_stock("2030-01-05"):
		if VendorLogic.stock_left(String(e["id"]), "2030-01-05") != int(e["qty"]):
			full = false
	t.check(full, "stock quantities reset on a new date")

	# ---- scrap exchange
	HubState.credits = 1000
	GameState.scrap = 100
	t.check(VendorLogic.sell_scrap(50) == 50 * VendorLogic.scrap_rate() and GameState.scrap == 50, "sell 50 Scrap")
	t.check(HubState.credits == 1000 + 50 * VendorLogic.scrap_rate(), "Scrap sale pays Credits at rate")
	t.check(VendorLogic.sell_scrap(500) == 0 and GameState.scrap == 50, "cannot sell more Scrap than you have")
	var c2 := HubState.credits
	t.check(VendorLogic.buy_scrap(10) == 10 and GameState.scrap == 60, "buy 10 Scrap")
	t.check(HubState.credits == c2 - 10 * VendorLogic.scrap_buy_rate(), "buying Scrap costs Credits")
	t.check(VendorLogic.scrap_buy_rate() > VendorLogic.scrap_rate(), "buy-back rate is worse than sell rate")
	HubState.credits = 0
	t.check(VendorLogic.buy_scrap(10) == 0 and GameState.scrap == 60, "cannot buy Scrap when broke")

	# ---- ramen
	HubState.credits = 20
	var bowls := int(HubState.stats.get("ramen_bowls", 0))
	t.check(VendorLogic.buy_ramen() != "" and HubState.credits == 8, "ramen costs 12 Cr")
	t.check(int(HubState.stats["ramen_bowls"]) == bowls + 1, "ramen stat bumped")
	t.check(VendorLogic.buy_ramen() == "" and HubState.credits == 8, "no ramen when broke")

	# ---- cosmetics
	HubState.flags.erase("cosmetics_unlocked")
	t.check(VendorCosmetics.is_unlocked("headset", 0) and VendorCosmetics.is_unlocked("headset", 1), "first 2 headsets unlocked")
	t.check(not VendorCosmetics.is_unlocked("headset", 2) and not VendorCosmetics.is_unlocked("headset", 3), "headsets 3-4 locked")
	t.check(VendorCosmetics.is_unlocked("visor", 3) and not VendorCosmetics.is_unlocked("visor", 4), "first 4 visor colours unlocked")
	t.check(VendorCosmetics.is_unlocked("jacket", 3) and not VendorCosmetics.is_unlocked("jacket", 7), "first 4 jackets unlocked")
	t.check(VendorCosmetics.is_unlocked("body", 2) and VendorCosmetics.is_unlocked("skin", 5), "all bodies and skins unlocked")
	t.check(not VendorCosmetics.is_unlocked("visor", 99), "out-of-range index is not unlocked")
	VendorCosmetics.unlock("visor", 5)
	t.check(VendorCosmetics.is_unlocked("visor", 5), "unlock() unlocks")
	var stored: Dictionary = HubState.flags["cosmetics_unlocked"]
	t.check((stored["visor"] as Array).has(5) and (stored["headset"] as Array).size() == 2, "unlocks stored in HubState.flags")
	HubState.credits = 10
	t.check(not VendorCosmetics.buy("headset", 2) and not VendorCosmetics.is_unlocked("headset", 2), "cannot unlock without Credits")
	HubState.credits = 1000
	var hc := int(VendorCosmetics.cost("headset", 2).get("credits", 0))
	t.check(VendorCosmetics.buy("headset", 2) and HubState.credits == 1000 - hc, "buy headset with Credits")
	HubState.fame = 0
	t.check(not VendorCosmetics.buy("headset", 3), "Crown needs Fame")
	HubState.fame = 100
	var fc := int(VendorCosmetics.cost("headset", 3).get("fame", 0))
	t.check(fc > 0 and VendorCosmetics.buy("headset", 3) and HubState.fame == 100 - fc, "unlock with Fame")
	t.check(not VendorCosmetics.apply("jacket", 7), "cannot wear a locked jacket")
	t.check(VendorCosmetics.apply("headset", 3) and int(HubState.profile["headset"]) == 3, "apply merges into profile")
	t.check(String(HubState.profile["callsign"]) == String(prof0["callsign"]), "apply keeps the rest of the profile")

	# ---- contracts
	HubState.flags.erase("contracts")
	var d1 := "2031-05-05"
	var ids := VendorLogic.daily_contract_ids(d1)
	var per_day := int(VendorLogic.data().get("contracts_per_day", 3))
	t.check(ids.size() == per_day and str(ids) == str(VendorLogic.daily_contract_ids(d1)), "%d deterministic daily contracts" % per_day)
	var cst := VendorLogic.contracts_state(d1)
	t.check(str(cst["offers"]) == str(ids), "board offers today's contracts")
	# Force a known contract onto the board to test progress.
	cst["offers"] = ["sell_3", "runs_3", "arena_win"]
	t.check(VendorLogic.contract_status("sell_3", d1) == "offered", "contract starts offered")
	t.check(VendorLogic.contract_progress("sell_3", d1) == 0, "no progress before accepting")
	HubState.bump_stat("parts_sold", 5)  # done before accepting: must not count
	t.check(VendorLogic.accept_contract("sell_3", d1), "accept contract")
	t.check(not VendorLogic.accept_contract("sell_3", d1), "cannot accept twice")
	t.check(VendorLogic.contract_status("sell_3", d1) == "active" and VendorLogic.contract_progress("sell_3", d1) == 0, "progress counts from accept time")
	HubState.bump_stat("parts_sold", 2)
	t.check(VendorLogic.contract_progress("sell_3", d1) == 2, "progress follows the counter")
	t.check(not VendorLogic.claim_contract("sell_3", d1), "cannot claim unfinished contract")
	HubState.bump_stat("parts_sold", 4)
	t.check(VendorLogic.contract_progress("sell_3", d1) == 3 and VendorLogic.contract_status("sell_3", d1) == "ready", "progress caps at target and is ready")
	var crc := HubState.credits
	t.check(VendorLogic.claim_contract("sell_3", d1), "claim finished contract")
	t.check(HubState.credits == crc + int(VendorLogic.contract_def("sell_3")["credits"]), "claim pays Credits")
	t.check(not VendorLogic.claim_contract("sell_3", d1) and VendorLogic.contract_status("sell_3", d1) == "claimed", "cannot claim twice")
	VendorLogic.accept_contract("runs_3", d1)
	GameState.runs += 3
	t.check(VendorLogic.contract_status("runs_3", d1) == "ready", "runs contract tracks GameState.runs")
	VendorLogic.accept_contract("arena_win", d1)
	HubState.bump_stat("arena_wins")
	var fm := HubState.fame
	t.check(VendorLogic.claim_contract("arena_win", d1) and HubState.fame == fm + int(VendorLogic.contract_def("arena_win")["fame"]), "arena contract pays Fame")
	t.check(VendorLogic.contract_status("extract_2", d1) == "" or (cst["offers"] as Array).has("extract_2"), "contracts not on the board have no status")
	var nst := VendorLogic.contracts_state("2031-05-06")
	t.check(String(nst["date"]) == "2031-05-06" and (nst["active"] as Dictionary).is_empty() and (nst["claimed"] as Array).is_empty(), "board refreshes on a new day")
	t.check(str(nst["offers"]) == str(VendorLogic.daily_contract_ids("2031-05-06")), "new day has its own offers")
	t.check(VendorLogic.counter("extracts") == GameState.extracts, "counters read GameState")
	# "Bank N Scrap" tracks Scrap banked from runs, not the balance.
	var sb0 := GameState.scrap_banked
	GameState.scrap = 0
	VendorLogic.accept_contract("bank_120", d1)
	HubState.credits = 100000
	VendorLogic.buy_scrap(120)
	t.check(VendorLogic.counter("scrap") == sb0, "buying Scrap does not count as banking it")
	GameState.finish_run(true, [], 50, false)
	t.check(VendorLogic.counter("scrap") == sb0 + 50, "extracting with Scrap bumps scrap_banked")
	VendorLogic.sell_scrap(100)
	t.check(VendorLogic.counter("scrap") == sb0 + 50, "selling Scrap does not undo banked progress")
	GameState.scrap_banked = sb0
	# Arcade score feeds the "Score N points" contracts.
	var ap0 := int(HubState.stats.get("arcade_points", 0))
	ArcadeLogic.record_result("stacker", 12)
	t.check(int(HubState.stats.get("arcade_points", 0)) == ap0 + 12, "arcade score bumps arcade_points")

	# ---- world + panels
	t.check(m.get("interactables").size() == 6, "six vendor interactables")
	var r: Rect2 = Hub.ZONES["vendors"]
	var inside := true
	for key in m.interactables:
		var it: HubInteractable = m.interactables[key]
		if not r.has_point(Vector2(it.global_position.x, it.global_position.z)):
			inside = false
	t.check(inside, "interactables are inside the vendors zone")
	HubState.credits = 1000
	GameState.inventory = inv0.duplicate(true)
	GameState.equipped = eq0.duplicate(true)
	GameState.loadout = lo0.duplicate(true)
	for key in ["broker", "exchange", "board", "tailor", "ramen", "quartermaster"]:
		var it2: HubInteractable = m.interactables[key]
		it2.trigger()
		await t.frames(2)
		t.check(hub.is_panel_open(), "%s interactable opens a panel" % key)
		hub.close_panel()
		await t.frames(1)
	m.broker_tab = "buy"
	m.open_broker()
	await t.frames(1)
	t.check(hub.is_panel_open(), "broker BUY tab renders")
	m.broker_tab = "sell"
	m._rerender()
	await t.frames(1)
	t.check(hub.is_panel_open(), "broker re-renders in place")
	var c3 := HubState.credits
	m.order_ramen()
	t.check(HubState.credits == c3 - VendorLogic.ramen_price(), "ordering ramen from the stall charges Credits")
	hub.close_panel()
	await t.frames(30)
	var dpos: Vector3 = m.drone.position
	await t.frames(20)
	t.check(m.drone.position.distance_to(dpos) > 0.001, "delivery drone moves")

	# ---- restore
	GameState.inventory = inv0
	GameState.equipped = eq0
	GameState.loadout = lo0
	GameState.scrap = scrap0
	GameState.runs = runs0
	GameState.extracts = ext0
	GameState.last_report = ""
	GameState.save_game()
	HubState.credits = cr0
	HubState.fame = fame0
	HubState.flags = flags0
	HubState.stats = stats0
	HubState.set_profile(prof0)
	HubState.wallet_changed.emit()


## Rebuilds the stash as part instances (Robot Builder's model) and fits a loadout.
static func _set_stash(counts: Dictionary, lo: Dictionary) -> void:
	GameState.inventory = []
	for slot in GameState.equipped:
		GameState.equipped[slot] = ""
	for id in counts:
		for i in int(counts[id]):
			GameState.add_part(String(id))
	for slot in PartDB.SLOTS:
		GameState.equip_id(slot, String(lo.get(slot, "")))
