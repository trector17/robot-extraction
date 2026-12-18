extends RefCounted
## Vendor Row tests: part pricing, selling rules, daily stock, Scrap
## Exchange, ramen, cosmetics unlocks and the Job Board.


const ArcadeLogic := preload("res://scripts/hub/arcade/arcade_logic.gd")
const BrokerCounter := preload("res://scripts/hub/vendors/broker_counter.gd")
const PartModels := preload("res://scripts/hub/vendors/part_models.gd")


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
	# ---- C10: tier-weighted stock and markups
	t.check(VendorLogic.buy_price("siege_body") == 480, "Refined buys at 3x (480 Cr)")
	var mystic := ""
	var legend := ""
	for id in PartDB.parts:
		if PartDB.tier_name(String(id)) == "Mystic" and mystic == "" and VendorLogic.sell_price(String(id)) > 0:
			mystic = String(id)
		if PartDB.tier_name(String(id)) == "Legendary" and legend == "" and VendorLogic.sell_price(String(id)) > 0:
			legend = String(id)
	t.check(mystic == "" or VendorLogic.buy_price(mystic) == 5000, "Mystic buys at 5x (5,000 Cr)")
	t.check(legend == "" or VendorLogic.buy_price(legend) == 1600, "Legendary buys at 4x (1,600 Cr)")
	var days_mystic := 0
	var days_low := 0
	var n_days := 60
	for d in n_days:
		var day := "2027-01-%02d-%d" % [(d % 28) + 1, d]
		var st := VendorLogic.daily_stock(day)
		t.check(st.size() == int(VendorLogic.data().get("daily_stock_size", 6)) or d > 0, "daily stock still fills its slots")
		var has_m := false
		var low := 0
		for e in st:
			var tn := PartDB.tier_name(String(e["id"]))
			has_m = has_m or tn == "Mystic"
			if tn == "Scrap" or tn == "Standard":
				low += 1
		days_mystic += 1 if has_m else 0
		days_low += low
	t.check(days_mystic * 100 / n_days <= 25, "Mystic on the shelf %d%% of days (was most days)" % (days_mystic * 100 / n_days))
	t.check(days_low > n_days * 2, "most shelf slots are Scrap/Standard parts (%.1f a day)" % (float(days_low) / n_days))
	t.check(JSON.stringify(VendorLogic.daily_stock("2027-02-02")) == JSON.stringify(VendorLogic.daily_stock("2027-02-02")), "daily stock is stable for a date")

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
	var crown_rank := int(VendorCosmetics.cost("headset", 3).get("rank", 0))
	t.check(crown_rank > 0 and not VendorCosmetics.buy("headset", 3), "Crown needs a Fame rank")
	HubState.fame = FameRank.threshold(crown_rank)
	var cr_before := HubState.credits
	t.check(VendorCosmetics.buy("headset", 3) and HubState.fame == FameRank.threshold(crown_rank) and HubState.credits == cr_before, "rank unlock is free and keeps your Fame")
	t.check(not VendorCosmetics.apply("jacket", 7), "cannot wear a locked jacket")
	t.check(VendorCosmetics.apply("headset", 3) and int(HubState.profile["headset"]) == 3, "apply merges into profile")
	t.check(String(HubState.profile["callsign"]) == String(prof0["callsign"]), "apply keeps the rest of the profile")

	# ---- Job Board stat jobs (C44: the old contracts)
	var d1 := "2031-05-05"
	JobBoard.today_override = d1
	HubState.flags["jobs"] = {"date": d1, "offers": ["sell_3", "runs_2", "arena_win"], "taken": {}, "claimed": []}
	t.check(JobBoard.status("sell_3") == "offered" and JobBoard.progress("sell_3") == 0, "job starts offered, no progress before taking it")
	HubState.bump_stat("parts_sold", 5)  # done before taking: must not count
	t.check(JobBoard.take("sell_3"), "take a job")
	t.check(not JobBoard.take("sell_3"), "cannot take twice")
	t.check(JobBoard.status("sell_3") == "active" and JobBoard.progress("sell_3") == 0, "progress counts from when it was taken")
	HubState.bump_stat("parts_sold", 2)
	t.check(JobBoard.progress("sell_3") == 2, "progress follows the counter")
	t.check(not JobBoard.claim("sell_3"), "cannot claim an unfinished job")
	HubState.bump_stat("parts_sold", 4)
	t.check(JobBoard.progress("sell_3") == 3 and JobBoard.status("sell_3") == "ready", "progress caps at target and is ready")
	var crc := HubState.credits
	t.check(JobBoard.claim("sell_3"), "claim finished job")
	t.check(HubState.credits == crc + int(JobBoard.def("sell_3")["credits"]), "claim pays Credits")
	t.check(not JobBoard.claim("sell_3") and JobBoard.status("sell_3") == "claimed", "cannot claim twice")
	JobBoard.take("runs_2")
	GameState.runs += 2
	t.check(JobBoard.status("runs_2") == "ready", "runs job tracks GameState.runs")
	JobBoard.take("arena_win")
	HubState.bump_stat("arena_wins")
	var fm := HubState.fame
	t.check(JobBoard.claim("arena_win") and HubState.fame == fm + int(JobBoard.def("arena_win")["fame"]), "Ring job pays Fame")
	JobBoard.claim("runs_2")
	t.check(VendorLogic.counter("extracts") == GameState.extracts, "counters read GameState")
	# "Bank N Scrap" tracks Scrap banked from runs, not the balance.
	var sb0 := GameState.scrap_banked
	GameState.scrap = 0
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

	# ---- world
	t.check(m.get("interactables").size() == 6, "six vendor interactables")
	var r: Rect2 = Hub.ZONES["vendors"]
	var inside := true
	for key in m.interactables:
		var it: HubInteractable = m.interactables[key]
		if not r.has_point(Vector2(it.global_position.x, it.global_position.z)):
			inside = false
	t.check(inside, "interactables are inside the vendors zone")
	# Six freestanding storefronts facing one street, with alleys between.
	t.check(m.shop_roots.size() == 6, "six separate storefront buildings")
	var fps: Array[Rect2] = []
	var faces_street := true
	for i in m.SHOPS.size():
		fps.append(m.footprint(i))
		var key := String(m.SHOPS[i]["key"])
		var root: Node3D = m.shop_roots[key]
		var inward: Vector3 = root.global_basis.x
		var front: Vector3 = root.global_transform * Vector3(m.FRONT_X, 0, 0)
		# The shop runs away from the street centre line.
		if signf(inward.z) != signf(front.z - m.STREET_Z) or absf(front.z - m.STREET_Z) < m.STREET_HALF - 0.01:
			faces_street = false
	t.check(faces_street, "every storefront faces the street")
	var min_gap := INF
	for a in fps.size():
		for b in range(a + 1, fps.size()):
			var ra: Rect2 = fps[a]
			var rb: Rect2 = fps[b]
			var gx := maxf(rb.position.x - ra.end.x, ra.position.x - rb.end.x)
			var gz := maxf(rb.position.y - ra.end.y, ra.position.y - rb.end.y)
			min_gap = minf(min_gap, maxf(gx, gz))
	t.check(min_gap >= 1.5, "buildings stand apart (smallest gap %.1f m)" % min_gap)
	var street := Rect2(m.STREET_X0, m.STREET_Z - m.STREET_HALF, m.STREET_X1 - m.STREET_X0, m.STREET_HALF * 2)
	var clear := true
	for fp in fps:
		if fp.intersects(street.grow(-0.01)):
			clear = false
	t.check(clear and street.position.x <= Hub.ZONES["plaza"].end.x + 2.0, "the street is clear of buildings and opens onto the plaza")
	var fits := 0
	for sg in m.signs:
		var l: Label3D = sg["label"]
		var sz := VendorArt.text_size(l)
		var box: Vector2 = sg["box"]
		if sz.x <= box.x + 0.001 and sz.y <= box.y + 0.001:
			fits += 1
	t.check(m.signs.size() >= 12 and fits == m.signs.size(), "sign text fits its board (%d / %d)" % [fits, m.signs.size()])
	# C82: today's rotating mods sit in a tray on the Quartermaster counter.
	var tray: Node3D = m.get("mod_tray")
	var shown := 0
	if tray:
		for e in Quartermaster.mod_lines():
			if tray.get_node_or_null("Mod_" + String(e["id"])) != null and tray.get_node_or_null("ModTag_" + String(e["id"])) != null:
				shown += 1
	t.check(tray != null and shown == Quartermaster.mod_lines().size() and shown > 0, "quartermaster: today's %d shelf mods sit in the counter tray with price cards" % shown)
	for key in ["quartermaster"]:
		(m.interactables[key] as HubInteractable).trigger()
		await t.frames(2)
		t.check(hub.is_panel_open(), "%s keeps its menu" % key)
		hub.close_panel()
		await t.frames(1)

	# ---- Gearhead's Salvage, in-world
	var br: Node3D = m.broker
	_set_stash({"light_frame": 1, "brawler_hull": 2, "junk_frame": 1, "scout_wheels": 1},
		{"chassis": "light_frame", "legs": "scout_wheels"})
	br.date = "2030-01-01"
	br.restock()
	# E now opens the trader screen (_test_trader); the in-world counter
	# still works when opened directly.
	br.call("open")
	await t.frames(3)
	t.check(hub.is_focused() and hub.focus_owner == br, "broker: in-world counter focuses the camera")
	await t.frames(70)
	var cam_local: Vector3 = br.to_local(hub.focus_cam.global_position)
	t.check(absf(cam_local.z) < 1.0 and cam_local.x < m.COUNTER_X and cam_local.x > m.FRONT_X - 1.5, "broker: camera settles in front of Gearhead's counter")
	var look: Vector3 = br.global_basis.inverse() * (-hub.focus_cam.global_basis.z)
	t.check(look.x > 0.7, "broker: camera looks into the shop")
	t.check(br.stock_nodes.size() == 6, "broker: today's six parts sit on the shelves")
	var with_model := 0
	for n in br.stock_nodes:
		if n["model"] != null:
			with_model += 1
	t.check(with_model == 6, "broker: each stock slot shows a 3D part model")
	t.check(String((br.stock_nodes[0]["click"] as HubClickable).tooltip).contains("Credits"), "broker: hover tooltip shows price and stats")
	var bk := 0
	for k in br.stock.size():
		if int(br.stock[k]["qty"]) >= 2:
			bk = k
	var bid2 := String(br.stock[bk]["id"])
	HubState.credits = 100000
	var own2 := GameState.owned(bid2)
	var left2 := VendorLogic.stock_left(bid2, br.date)
	(br.stock_nodes[bk]["click"] as HubClickable).click()
	t.check(br.picked_buy == bk, "broker: clicking a shelf part puts it on the counter")
	t.check(String(m.keeper_by_key["broker"]["last_line"]).contains(str(VendorLogic.buy_price(bid2))), "broker: keeper quotes the price")
	br.bell_click.click()
	t.check(HubState.credits == 100000 - VendorLogic.buy_price(bid2), "broker: ringing the BUY bell pays Credits")
	t.check(GameState.owned(bid2) == own2 + 1, "broker: bought part lands in your stash")
	t.check(VendorLogic.stock_left(bid2, br.date) == left2 - 1, "broker: stock decrements")
	t.check(br.picked_buy == -1, "broker: counter is clear after buying")
	t.check(String(br.crate_label.text).contains(str(GameState.inventory.size())), "broker: YOUR STASH crate counts your parts")
	# Selling via the mat.
	# The mat pages (one spot per copy, valuables first), so flip to each.
	var junk: Dictionary = br.page_to("junk_frame")
	t.check(not junk.is_empty(), "broker: junk laid out on the sell mat")
	if not junk.is_empty():
		t.check(String(junk["why"]) != "" and String((junk["tag"] as Label3D).text).contains("JUNK"), "broker: junk wears a red JUNK tag")
		(junk["click"] as HubClickable).click()
		t.check(br.picked_sell == "", "broker: junk can't be offered")
	var fitted: Dictionary = br.page_to("light_frame")
	t.check(not fitted.is_empty(), "broker: fitted part laid out on the sell mat")
	if not fitted.is_empty():
		t.check(String((fitted["tag"] as Label3D).text).contains("EQUIPPED"), "broker: equipped part wears an EQUIPPED tag")
		(fitted["click"] as HubClickable).click()
		t.check(br.picked_sell == "" and GameState.owned("light_frame") == 1, "broker: equipped part can't be sold")
	var hull: Dictionary = br.page_to("brawler_hull")
	t.check(not hull.is_empty(), "broker: spares laid out on the sell mat")
	var c4 := HubState.credits
	(hull["click"] as HubClickable).click()
	t.check(br.picked_sell == String(hull["uid"]) and String(hull["kind"]) == "part", "broker: clicking a spare copy hands it to the keeper")
	t.check(String(m.keeper_by_key["broker"]["last_line"]).contains("60"), "broker: keeper makes an offer")
	br.register_click.click()
	t.check(HubState.credits == c4 + 60 and GameState.owned("brawler_hull") == 1, "broker: the register accepts the offer (+60 Cr, one hull gone)")
	br.handle_key(KEY_ENTER)
	t.check(HubState.credits == c4 + 60, "broker: Enter with nothing picked does nothing")
	# Gearhead's is the full-price buyer for valuables and copies (D2).
	LootVault.add_item("copper_coil", 3)
	var star_uid := GameState.add_part("brawler_hull", 1.0)
	GameState.get_instance(star_uid)["stars"] = 1
	br.sell_page = 0
	br.refresh_mat()
	var coil: Dictionary = br.page_to("item:copper_coil")
	t.check(not coil.is_empty() and BrokerCounter.entry_price(coil) == 24, "broker: valuables stack on the mat at full price (24 Cr)")
	var cr_coil := HubState.credits
	(coil["click"] as HubClickable).click()
	br.register_click.click()
	t.check(HubState.credits == cr_coil + 24 and LootVault.item_count("copper_coil") == 0, "broker: selling the stack pays 24 Cr")
	var keys: Array = []
	for e in BrokerCounter.mat_entries():
		if String(e["kind"]) == "part" and String(e["id"]) == "brawler_hull":
			keys.append(String(e["uid"]))
	t.check(keys.size() >= 2 and keys[0] == star_uid, "broker: each hull copy gets its own mat spot, starred first")
	var star_n: Dictionary = br.page_to(star_uid)
	var hulls0 := GameState.owned("brawler_hull")
	var cr_star := HubState.credits
	if not star_n.is_empty():
		(star_n["click"] as HubClickable).click()
		br.register_click.click()
	t.check(HubState.credits == cr_star + 120 and GameState.get_instance(star_uid).is_empty() and GameState.owned("brawler_hull") == hulls0 - 1, "broker: sells exactly the starred copy picked (120 Cr)")
	br.sell_page = 0
	br.refresh_mat()
	var pk := -1
	for i in br.stock_nodes.size():
		if br.stock_nodes[i]["model"] != null:
			pk = i
			break
	t.check(pk >= 0, "broker: a stocked shelf slot is available for the Esc test")
	if pk >= 0:
		(br.stock_nodes[pk]["click"] as HubClickable).click()
		t.check(br.picked_buy == pk, "broker: clicking a stocked part picks it")
	hub.end_focus(0.0)
	await t.frames(2)
	t.check(not hub.is_focused() and br.picked_buy == -1, "broker: Esc puts the part back and leaves")

	# ---- Scrap Exchange scale
	var ex: Node3D = m.exchange
	GameState.scrap = 120
	HubState.credits = 1000
	(m.interactables["exchange"] as HubInteractable).trigger()
	await t.frames(2)
	t.check(hub.focus_owner == ex, "exchange: focuses on the scale")
	ex.weight_clicks[0].click()
	ex.weight_clicks[1].click()
	t.check(ex.on_scale == 60 and String(ex.readout.text).contains("60"), "exchange: 10 + 50 weights load 60 Scrap, readout updates")
	ex.lever_click.click()
	t.check(GameState.scrap == 60 and HubState.credits == 1000 + 60 * VendorLogic.scrap_rate(), "exchange: lever converts Scrap to Credits")
	ex.weight_clicks[3].click()
	t.check(ex.on_scale == 60, "exchange: ALL loads the rest")
	ex.pan_clicks[0].click()
	t.check(ex.on_scale == 0, "exchange: clicking a pan clears it")
	ex.mode_click.click()
	t.check(ex.mode == "buy", "exchange: flip sign switches to buying")
	var c5 := HubState.credits
	ex.weight_clicks[0].click()
	ex.lever_click.click()
	t.check(GameState.scrap == 70 and HubState.credits == c5 - 10 * VendorLogic.scrap_buy_rate(), "exchange: buying Scrap back via the lever")
	ex.mode_click.click()
	hub.end_focus(0.0)
	await t.frames(2)

	# ---- Job Board notes (C44)
	var bd: Node3D = m.board
	JobBoard.today_override = "2032-02-02"
	HubState.flags["jobs"] = {"date": "2032-02-02", "offers": ["sell_3", "runs_2", "arena_win", "casino_5"], "taken": {}, "claimed": []}
	bd.rebuild()
	(m.interactables["board"] as HubInteractable).trigger()
	await t.frames(2)
	t.check(hub.focus_owner == bd and bd.notes.size() == 4, "board: four notes pinned")
	var note0: Dictionary = bd.note("sell_3")
	(note0["click"] as HubClickable).click()
	t.check(JobBoard.status("sell_3") == "active" and (note0["stamp"] as Node3D).visible, "board: clicking a note tracks it with a TRACKED stamp")
	HubState.bump_stat("parts_sold", 1)
	bd.refresh()
	t.check(String((note0["status"] as Label3D).text).contains("1 / 3"), "board: progress written on the note")
	HubState.bump_stat("parts_sold", 2)
	bd.refresh()
	t.check((note0["mat"] as StandardMaterial3D).emission_enabled, "board: finished note glows")
	var c6 := HubState.credits
	(note0["click"] as HubClickable).click()
	t.check(HubState.credits == c6 + int(JobBoard.def("sell_3")["credits"]) and JobBoard.status("sell_3") == "claimed", "board: clicking a glowing note tears it off and pays")
	bd.handle_key(KEY_2)
	t.check(JobBoard.status("runs_2") == "active", "board: number keys track notes too")
	bd.handle_key(KEY_3)
	bd.handle_key(KEY_4)
	t.check(JobBoard.status("arena_win") == "active" and JobBoard.status("casino_5") == "offered" and JobBoard.tracked().size() == 2, "board: a third job can't be tracked while 2 are")
	bd.refresh()
	t.check(String((bd.note("casino_5")["status"] as Label3D).text).contains("2/2"), "board: untracked notes say the tracker is full")
	bd.handle_key(KEY_2)
	bd.handle_key(KEY_2)
	t.check(JobBoard.status("runs_2") == "offered" and JobBoard.tracked().size() == 1, "board: clicking a tracked note twice drops it")
	hub.end_focus(0.0)
	await t.frames(2)
	JobBoard.today_override = ""
	HubState.flags.erase("jobs")
	bd.rebuild()

	# ---- Rust Ramen
	var rb: Node3D = m.ramen
	HubState.credits = 30
	var bowls2 := int(HubState.stats.get("ramen_bowls", 0))
	(m.interactables["ramen"] as HubInteractable).trigger()
	await t.frames(2)
	t.check(hub.focus_owner == rb, "ramen: sits you at the bar")
	rb.time_scale = 30.0
	rb.bell_click.click()
	t.check(HubState.credits == 30 - VendorLogic.ramen_price() and rb.phase != "", "ramen: ringing the bell pays and starts cooking")
	t.check(not rb.order() and HubState.credits == 30 - VendorLogic.ramen_price(), "ramen: can't double-order mid-bowl")
	var saw := {}
	for i in 240:
		saw[rb.phase] = true
		if rb.phase == "":
			break
		await t.frames(1)
	t.check(saw.has("ladle") and saw.has("slide") and saw.has("eat"), "ramen: ladle, slide over and eat phases play")
	t.check(rb.phase == "" and rb.bites == 3, "ramen: pilot eats it in three bites")
	t.check(int(HubState.stats.get("ramen_bowls", 0)) == bowls2 + 1, "ramen: bowl counted")
	t.check(String(m.keeper_by_key["ramen"]["last_line"]) == rb.last_line and rb.last_line != "", "ramen: cook says a line")
	HubState.credits = 2
	t.check(not rb.order() and HubState.credits == 2, "ramen: no bowl when broke")
	HubState.credits = 100
	m.order_ramen()
	hub.end_focus(0.0)
	await t.frames(2)
	t.check(rb.phase == "" and HubState.credits == 100 - VendorLogic.ramen_price(), "ramen: Esc mid-bowl leaves cleanly, charged once")
	rb.time_scale = 1.0

	# ---- keepers greet by callsign
	m.keeper_by_key["exchange"]["near"] = false
	hub.pilot.global_position = m.use_point("exchange", 0.5) + Vector3(0, 0.1, 0)
	m.check_greetings()
	t.check(String(m.keeper_by_key["exchange"]["last_line"]).contains(String(HubState.profile["callsign"])), "keeper greets you by callsign")
	hub.pilot.global_position = Vector3(0, 0.1, 0)
	m.check_greetings()
	t.check(not bool(m.keeper_by_key["exchange"]["near"]), "keeper forgets you once you walk off")

	await t.frames(30)
	var dpos: Vector3 = m.drone.position
	await t.frames(20)
	t.check(m.drone.position.distance_to(dpos) > 0.001, "delivery drone moves")

	await _test_trader(t, m, hub)
	_test_lock_buyback(t, m)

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


## C40: a locked copy can't be sold, fenced, broken down or fused away;
## Gearhead's sells back what you sold today for what you got.
static func _test_lock_buyback(t: Node, m: Node3D) -> void:
	_set_stash({"brawler_hull": 3, "light_frame": 1, "scout_wheels": 1}, {"chassis": "light_frame", "legs": "scout_wheels"})
	HubState.flags.erase("vendor_buyback")
	var hulls := GameState.instances_of("brawler_hull")
	var keep := String(hulls[0]["uid"])
	hulls[0]["stars"] = 1
	t.check(GameState.toggle_lock(keep) and GameState.is_locked(keep), "lock: a copy can be locked")
	t.check(VendorLogic.sell_block_reason_uid(keep) == "Locked" and VendorLogic.sell_uid(keep) == 0, "lock: Gearhead's won't buy a locked copy")
	t.check(not bool(LootVault.fence_part(keep)["ok"]) and GameState.is_locked(keep), "lock: the Salvage Bay fence refuses it")
	t.check(Workshop.breakdown(keep) != "" and not GameState.get_instance(keep).is_empty(), "lock: break down refuses it")
	t.check(not Workshop.fuse_partners(String(hulls[1]["uid"])).has(keep), "lock: it's never used up as fusion fodder")
	t.check(VendorLogic.cheapest_spare("brawler_hull") != keep, "lock: 'sell one' picks an unlocked copy")
	t.check(PartModels.block_tag("Locked").begins_with("LOCKED"), "lock: the mat shows a LOCKED tag")
	t.check(not HomeRecycler.candidates().any(func(d: Dictionary) -> bool: return String(d["uid"]) == keep), "lock: the recycler belt leaves locked copies off (Codex P2)")
	t.check(not GameState.toggle_lock(keep) and VendorLogic.sell_block_reason_uid(keep) == "", "lock: unlocking makes it sellable again")
	# buyback
	HubState.credits = 1000
	var sold_inst: Dictionary = GameState.get_instance(keep).duplicate(true)
	var price := VendorLogic.sell_uid(keep)
	t.check(price > 0 and GameState.get_instance(keep).is_empty(), "buyback: (setup) sold the 1-star hull for %d" % price)
	var list := VendorLogic.buyback_list()
	t.check(list.size() == 1 and int(list[0]["price"]) == price, "buyback: Gearhead's keeps today's sale at the price paid")
	var br: Node3D = m.broker
	br.refresh_buyback()
	t.check(br.buyback_nodes.size() == 1 and String((br.buyback_nodes[0]["click"] as HubClickable).tooltip).contains("buy it back"), "buyback: the sold part sits on the SOLD TODAY shelf")
	var cr := HubState.credits
	var sold_n := int(HubState.stats.get("parts_sold", 0))
	t.check(br.buy_back(0), "buyback: clicking it buys it back")
	t.check(int(HubState.stats.get("parts_sold", 0)) == maxi(0, sold_n - 1), "buyback: the sale no longer counts toward sell contracts (Codex P2)")
	var back := GameState.instances_of("brawler_hull").filter(func(i: Dictionary) -> bool: return int(i["stars"]) == 1)
	t.check(back.size() == 1 and HubState.credits == cr - price, "buyback: the same copy (1 star) returns for the same price")
	t.check(VendorLogic.buyback_list().is_empty() and br.buyback_nodes.is_empty(), "buyback: the shelf empties")
	for i in VendorLogic.BUYBACK_MAX + 2:
		VendorLogic.record_sale({"id": "brawler_hull", "uid": "x%d" % i, "condition": 1.0, "stars": 0, "refine": 0, "affixes": []}, 10 + i)
	t.check(VendorLogic.buyback_list().size() == VendorLogic.BUYBACK_MAX and int(VendorLogic.buyback_list()[0]["price"]) == 12, "buyback: only the last %d sales are kept" % VendorLogic.BUYBACK_MAX)
	HubState.flags["vendor_buyback"]["date"] = "2000-01-01"
	t.check(VendorLogic.buyback_list().is_empty(), "buyback: a new day clears the shelf")
	HubState.flags.erase("vendor_buyback")
	br.refresh_buyback()


## Tarkov-style trader screen (Tyler 12/16): goods grid, stash grid, BUY /
## SELL / BUYBACK tabs and a deal total.
static func _test_trader(t: Node, m: Node3D, hub: Hub) -> void:
	_set_stash({"brawler_hull": 2, "light_frame": 1, "junk_frame": 1, "scout_wheels": 1},
		{"chassis": "light_frame", "legs": "scout_wheels"})
	HubState.credits = 50000
	(m.interactables["broker"] as HubInteractable).trigger()
	await t.frames(2)
	t.check(hub.is_panel_open() and hub.current_panel == m.trader_screen and not hub.is_focused(), "trader: E at Gearhead's opens the trader screen")
	hub.close_panel()
	await t.frames(1)
	var s: Control = m.open_trader("broker", "2030-01-01")
	await t.frames(2)
	t.check(s.goods.size() == 6 and s.goods_grid.bag.items.size() == 6, "trader: today's six parts sit in the goods grid")
	t.check(s.stash_grid.bag.items.size() == s.stash.size() and s.stash.size() >= 3, "trader: your stash grid sits beside it")
	var key := ""
	for k in s.goods:
		if String(s.goods[k]["why"]) == "":
			key = String(k)
			break
	t.check(key != "" and s.goods_grid.tags.has(key), "trader: goods tiles carry a price tag")
	if key != "":
		var id := key.substr(6)
		var price := int(s.goods[key]["price"])
		var owned0 := GameState.owned(id)
		s._on_tile_clicked(key, MOUSE_BUTTON_LEFT, s.goods_grid)
		t.check(int(s.cart.get(key, 0)) == 1 and s.deal_total() == price and s.goods_grid.badges.has(key), "trader: clicking a good puts it in the deal at its price")
		s._on_tile_clicked(key, MOUSE_BUTTON_RIGHT, s.goods_grid)
		t.check(s.cart.is_empty() and s.deal_total() == 0, "trader: right-click takes it back out")
		s.add_to_cart(key)
		var cr := HubState.credits
		var paid: int = s.deal()
		t.check(paid == price and HubState.credits == cr - price and GameState.owned(id) == owned0 + 1 and s.cart.is_empty(), "trader: DEAL pays the total and the part lands in your stash")
		HubState.credits = 0
		s.refresh()
		for k in s.goods:
			if String(s.goods[k]["why"]) == "" and s.add_to_cart(String(k)) == "":
				break
		s.refresh()
		t.check(s.deal_button.disabled and s.deal() == 0 and HubState.credits == 0, "trader: can't make a deal you can't afford")
		s.clear_deal()
		HubState.credits = 50000
	s.set_tab("sell")
	var hull := ""
	var junk := ""
	for k in s.stash:
		var e: Dictionary = s.stash[k]
		if String(e["kind"]) == "part" and String(e["id"]) == "brawler_hull" and hull == "":
			hull = String(k)
		if String(e["kind"]) == "part" and String(e["id"]) == "junk_frame":
			junk = String(k)
	t.check(hull != "" and s.stash_grid.tags.has(hull), "trader: SELL tab tags each stash item with the offer")
	t.check(junk != "" and s.stash_grid.blocked.has(junk) and s.offer(junk) != "", "trader: junk is marked and refused")
	if hull != "":
		var offer: int = s.sell_price(hull)
		s._on_tile_clicked(hull, MOUSE_BUTTON_LEFT, s.stash_grid)
		t.check(s.goods_grid.bag.has(hull) and not s.stash_grid.bag.has(hull) and s.deal_total() == offer, "trader: clicking a stash item moves it to the sell window")
		s._on_tile_clicked(hull, MOUSE_BUTTON_LEFT, s.goods_grid)
		t.check(s.sell_keys.is_empty() and s.stash_grid.bag.has(hull), "trader: clicking it again takes it back")
		s.offer(hull)
		var cr2 := HubState.credits
		var got: int = s.deal()
		t.check(got == offer and HubState.credits == cr2 + offer and GameState.get_instance(hull).is_empty(), "trader: DEAL sells it for the offer")
		s.set_tab("buyback")
		var bk := "bb:%d" % (VendorLogic.buyback_list().size() - 1)
		t.check(s.goods.has(bk), "trader: BUYBACK tab lists what you just sold")
		s.add_to_cart(bk)
		var cr3 := HubState.credits
		s.deal()
		t.check(HubState.credits == cr3 - offer and GameState.owned("brawler_hull") >= 1, "trader: buyback returns it for the same price")
	# Sell stash valuables (Tyler 12/17): one button, valuables only.
	var val := ""
	var comp := ""
	for iid in Loot.section("items"):
		var ty := String(Loot.item_info(String(iid)).get("type", ""))
		if ty == "valuable" and val == "" and Loot.item_sell_value(String(iid)) > 0:
			val = String(iid)
		if ty == "component" and comp == "":
			comp = String(iid)
	LootVault.add_item(val, 3)
	if comp != "":
		LootVault.add_item(comp, 1)
	s.set_tab("buy")
	var parts0 := GameState.inventory.size()
	var vcount: int = s.valuables_count()
	var vvalue: int = s.valuables_value()
	var cr4 := HubState.credits
	t.check(vcount >= 3 and s.sets_row.get_node_or_null("SellValuables") != null, "trader: Sell stash valuables button shows at Gearhead's")
	var vgot: int = s.sell_valuables()
	t.check(vgot == vvalue and HubState.credits == cr4 + vvalue and LootVault.item_count(val) == 0, "trader: Sell stash valuables sells every valuable at full price")
	t.check(GameState.inventory.size() == parts0 and (comp == "" or LootVault.item_count(comp) >= 1), "trader: it never sells parts or components")
	t.check(s.valuables_count() == 0 and s.sell_valuables() == 0, "trader: nothing left to sell afterwards")
	hub.close_panel()
	await t.frames(1)
	var q: Control = m.open_trader("quartermaster", "2030-01-01")
	await t.frames(2)
	t.check(q.goods.size() == Quartermaster.stock().size(), "trader: the Quartermaster's supplies fill his goods grid")
	t.check(q.tab_buttons.size() == 1, "trader: Sarge only sells (BUY tab only)")
	var tags0 := int(LootVault.item_count("recall_tag"))
	q.add_to_cart("qm:recall_tag")
	q.deal()
	t.check(int(LootVault.item_count("recall_tag")) == tags0 + 1, "trader: buying a Recall Tag from Sarge delivers it")
	hub.close_panel()
	await t.frames(1)
