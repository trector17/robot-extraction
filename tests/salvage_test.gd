extends Node
## Salvage Bay economy test: selling and breaking down spare parts, fencing
## valuables, cracking vault crates with tools, crafting/buying tools,
## vault slots, and a headless pass over the SalvageBay UI.
##
## Run headless:  godot --headless --path . res://tests/salvage_test.tscn
## Uses separate save files, so your real save is untouched.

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


func _run() -> void:
	print("== Salvage Bay test ==")
	GameState.save_path = "user://salvage_test_save.json"
	LootVault.save_path = "user://salvage_test_loot.json"
	var hub_state := get_node_or_null("/root/HubState")
	if hub_state:  # credits live in HubState when the hub is present
		hub_state.set("save_path", "user://salvage_test_hub.json")
		hub_state.call("new_game")
	GameState.new_game()
	LootVault.new_game()

	# 1. Starter tools
	check(LootVault.tool_charges("pry_bar") == 5, "starter has a Pry Bar with 5 charges")
	var cr0 := LootVault.credits()
	check(cr0 >= 0, "credits readable (%d at start)" % cr0)

	# 2. Remote fence: sells the exact copy you pick, at fence_rate of
	# Gearhead's price (design D2, playtest M-22).
	var rate := LootVault.fence_rate()
	check(absf(rate - 0.6) < 0.001, "fence pays 60%% of hub prices (%.2f)" % rate)
	var rifles := GameState.owned("scrap_rifle")
	var spare_rifle := ""
	var fitted_rifle := ""
	for inst in GameState.instances_of("scrap_rifle"):
		if GameState.is_equipped(String(inst["uid"])):
			fitted_rifle = String(inst["uid"])
		else:
			spare_rifle = String(inst["uid"])
	var full := VendorLogic.instance_price(GameState.get_instance(spare_rifle))
	var expect := int(floor(full * rate))
	check(LootVault.fence_part_value(spare_rifle) == expect and expect > 0 and expect < full, "fence offers %d for a spare rifle Gearhead's buys for %d" % [expect, full])
	var r := LootVault.fence_part(spare_rifle)
	check(r["ok"] and LootVault.credits() == cr0 + expect, "fence a spare scrap_rifle for %d credits (%s)" % [expect, r["msg"]])
	check(GameState.owned("scrap_rifle") == rifles - 1 and GameState.get_instance(spare_rifle).is_empty(), "exactly that copy left the stash")
	r = LootVault.fence_part(fitted_rifle)
	check(not r["ok"] and GameState.owned("scrap_rifle") == 1, "cannot fence the fitted scrap_rifle")
	r = LootVault.fence_part("no_such_uid")
	check(not r["ok"], "cannot fence a part you don't own")
	var junk_uid := GameState.add_part("junk_frame", 1.0)
	check(not LootVault.fence_part(junk_uid)["ok"], "cannot fence junk parts")
	GameState.remove_part(junk_uid)

	# 2b. The fence sells the copy you picked, not the cheapest or best one.
	var plain := GameState.add_part("brawler_hull", 1.0)
	var starred := GameState.add_part("brawler_hull", 1.0)
	GameState.get_instance(starred)["stars"] = 1
	var star_v := VendorLogic.instance_price(GameState.get_instance(starred))
	check(star_v == 2 * VendorLogic.instance_price(GameState.get_instance(plain)), "a 1-star copy is worth double at Gearhead's (%d)" % star_v)
	var c1 := LootVault.credits()
	LootVault.fence_part(plain)
	check(GameState.get_instance(plain).is_empty() and not GameState.get_instance(starred).is_empty(), "fencing the plain copy keeps the starred one")
	check(LootVault.credits() == c1 + int(floor(60 * rate)), "plain Standard copy fences for 60% of 60")

	# 3. One break-down price everywhere (playtest M-22): the Workshop quote
	# equals Loot.instance_scrap_value for the same copy, worn and starred.
	GameState.get_instance(starred)["condition"] = 0.5
	var sv := Loot.instance_scrap_value(GameState.get_instance(starred))
	check(Workshop.breakdown_value(starred) == sv and sv > 0, "Workshop break-down matches the shared price (%d)" % sv)
	check(not LootVault.has_method("break_down_part"), "Salvage Bay no longer breaks parts down")
	var refined := GameState.add_part("brawler_hull", 1.0)
	GameState.get_instance(refined)["refine"] = 1
	check(Loot.instance_scrap_value(GameState.get_instance(refined)) == int(Loot.tier_info(3).get("scrap", 0)), "a refined Standard part breaks down like a Refined one")
	check(VendorLogic.instance_price(GameState.get_instance(refined)) == VendorLogic.sell_price("siege_body"), "and sells like a Refined one")
	GameState.remove_part(refined)
	GameState.remove_part(starred)

	# 4. Valuables
	LootVault.add_item("copper_coil", 3)
	LootVault.add_item("data_shard", 1)
	LootVault.add_item("cipher_core", 1)
	var c0 := LootVault.credits()
	r = LootVault.sell_item("copper_coil", 1)
	check(r["ok"] and LootVault.credits() == c0 + 8 and LootVault.item_count("copper_coil") == 2, "sell one copper coil for 8")
	check(not LootVault.sell_item("cipher_core", 1)["ok"], "components can't be sold")
	c0 = LootVault.credits()
	r = LootVault.sell_all_valuables()
	check(r["ok"] and LootVault.credits() == c0 + 2 * 8 + 75, "sell all valuables (%s)" % r["msg"])
	check(LootVault.item_count("copper_coil") == 0 and LootVault.item_count("data_shard") == 0, "valuables gone after sell all")
	check(LootVault.item_count("cipher_core") == 1, "sell all keeps components")
	check(not LootVault.sell_all_valuables()["ok"], "sell all with nothing fails")
	LootVault.add_item("data_shard", 1)
	c0 = LootVault.credits()
	r = LootVault.fence_item("data_shard", 1)
	check(r["ok"] and LootVault.credits() == c0 + int(floor(75 * rate)), "fence a data shard for 60%% (%s)" % r["msg"])

	# 5. Open a tier-1 crate with the Pry Bar
	LootVault.add_crate(1)
	var parts_before := _total_parts()
	c0 = LootVault.credits()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	r = LootVault.open_crate(0, rng)
	check(r["ok"], "open tier-1 crate (%s)" % r["msg"])
	check(r.get("tool", "") == "pry_bar" and LootVault.tool_charges("pry_bar") == 4, "Pry Bar used one charge")
	var best := 0
	var nparts := 0
	for d in r.get("drops", []):
		if d["kind"] == "part":
			nparts += 1
			best = maxi(best, Loot.part_tier(String(d["instance"]["id"])))
	check(best >= 2, "crate gave a part of tier >= 2 (best %d)" % best)
	check(_total_parts() == parts_before + nparts, "crate parts landed in the stash (+%d)" % nparts)
	var cr: Array = Loot.crate_info(1)["credits"]
	var won := LootVault.credits() - c0
	check(won >= int(cr[0]) and won <= int(cr[1]) and won == int(r["credits"]), "crate credits %d in range %s" % [won, cr])
	check(LootVault.vault.is_empty(), "opened crate removed from vault")

	# floor holds across many seeds (tier 1..4)
	var floor_ok := true
	for t in range(1, Loot.crate_tier_max() + 1):
		var fl := int(Loot.crate_info(t)["floor"])
		for s in 40:
			var rr := RandomNumberGenerator.new()
			rr.seed = 1000 + s * 7 + t
			var drops := Loot.roll(String(Loot.crate_info(t)["table"]), rr, "", "", Loot.tier_count() - 1)
			var ok := false
			for d in drops:
				if d["kind"] == "part" and Loot.part_tier(String(d["instance"]["id"])) >= fl:
					ok = true
			# tier 4/5 parts may not exist yet: pick_part falls back, so only
			# require floor up to the best tier the part data actually has
			if not ok and fl <= _max_part_tier():
				floor_ok = false
	check(floor_ok, "crate floors hold over 160 rolls")

	# 6. Tier-2 crate without Arc Cutter
	LootVault.add_crate(2)
	r = LootVault.open_crate(0)
	check(not r["ok"] and "Arc Cutter" in String(r["msg"]), "tier-2 crate without Arc Cutter fails (%s)" % r["msg"])
	check(LootVault.vault.size() == 1, "failed open keeps the crate")

	# 7. Craft Arc Cutter
	check(not LootVault.craft_tool("arc_cutter")["ok"], "can't craft Arc Cutter while broke")
	LootVault.change("scrap", 200 - GameState.scrap, "test")
	LootVault.change("credits", 1000, "test")
	var s0 := GameState.scrap
	c0 = LootVault.credits()
	r = LootVault.craft_tool("arc_cutter")
	check(r["ok"] and GameState.scrap == s0 - 120 and LootVault.credits() == c0 - 150, "craft Arc Cutter costs 120 scrap + 150 credits")
	check(LootVault.tool_charges("arc_cutter") == 3, "Arc Cutter has 3 charges")
	r = LootVault.open_crate(0)
	check(r["ok"] and r["tool"] == "arc_cutter" and LootVault.tool_charges("arc_cutter") == 2, "tier-2 crate opens with Arc Cutter")
	check(not LootVault.craft_tool("cipher_spike")["ok"] or LootVault.item_count("cipher_core") >= 1, "cipher spike recipe checks resources")
	check(not LootVault.craft_tool("null_key")["ok"], "Null Key can't be crafted")
	check(not LootVault.buy_tool("pry_bar")["ok"], "Pry Bar isn't for sale")
	c0 = LootVault.credits()
	r = LootVault.buy_tool("arc_cutter")
	check(r["ok"] and LootVault.credits() == c0 - 400 and LootVault.tool_charges("arc_cutter") == 5, "buy Arc Cutter for 400")

	# 8. Vault slot
	var slots := LootVault.vault_slots
	var cost := LootVault.next_slot_cost()
	c0 = LootVault.credits()
	r = LootVault.buy_vault_slot()
	check(r["ok"] and LootVault.vault_slots == slots + 1 and LootVault.credits() == c0 - cost and cost == 200, "buy vault slot for 200")
	LootVault.change("credits", -LootVault.credits(), "test drain")
	check(not LootVault.buy_vault_slot()["ok"], "can't buy slot while broke")

	# ledger and save round-trip
	check(LootVault.ledger.size() > 5, "ledger recorded transactions")
	var credits_now := LootVault.credits()
	LootVault.load_game()
	check(LootVault.vault_slots == slots + 1 and LootVault.credits() == credits_now, "vault state survives save/load")

	# 9. UI: remote fence + read-only vault
	LootVault.change("credits", 500, "test")
	LootVault.add_crate(1)
	LootVault.add_crate(3)
	LootVault.add_item("gold_contacts", 2)
	GameState.add_part("brawler_hull", 0.8)
	var bay := SalvageBay.new()
	var closed_flag := [false]
	bay.closed.connect(func() -> void: closed_flag[0] = true)
	add_child(bay)
	await get_tree().process_frame
	bay.refresh()
	check(bay.tabs.get_tab_count() == 5, "Salvage Bay has 5 tabs (stash, valuables, collection, vault, tools)")
	check(bay.credits_label.text.begins_with(str(LootVault.credits())), "header shows credits")
	check(bay.vault_box.get_child_count() >= 2, "vault tab built")
	check(_find_button(bay.vault_box, "OPEN") == null, "vault is view-only: no OPEN buttons")
	check(_find_label(bay.vault_box, "Pilot Bay crate counter") != null, "vault says where to crack crates")
	# C114 / SELL-3: no home base yet, so no line may send you to a Workbench,
	# and a T4 card names its counter price instead of "home bench only".
	if not HomeBase.is_built("workbench"):
		check(not bay.status_label.text.contains("Workbench") and bay.status_label.text.contains("Pilot Bay crate counter"), "status line names only the counter without a Workbench")
	LootVault.add_crate(4)
	bay.refresh()
	check(_find_label(bay.vault_box, "Pilot Bay counter: %d Cr" % BayData.crate_fee(4)) != null or _find_label(bay.vault_box, "Pilot Bay counter: %d Cr with your" % BayData.own_tool_fee(4)) != null, "T4 vault card shows the counter price")
	LootVault.vault.pop_back()
	bay.refresh()
	check(_find_button(bay.stash_box, "Fence") != null, "stash tab lists copies with Fence buttons")
	check(_find_button(bay.stash_box, "Break down") == null, "no break-down in the Salvage Bay")
	check(_find_button(bay.valuables_box, "Fence 1") != null, "valuables tab fences items")
	check(_find_button(bay.tools_box, "Craft") != null and _find_button(bay.tools_box, "Buy") != null, "tools tab has Craft and Buy")
	var v0 := LootVault.vault.size()
	bay._do(LootVault.sell_all_valuables.bind(LootVault.fence_rate()))
	check(bay.status_label.text.begins_with("Sold") and LootVault.vault.size() == v0, "status line shows result; crates untouched")

	# 10. Full vault (C36): crates park in overflow, never deleted; claim later.
	LootVault.overflow.clear()
	while LootVault.vault.size() < LootVault.vault_slots:
		LootVault.add_crate(1)
	check(LootVault.vault_full() and not LootVault.add_crate(2), "vault is full")
	LootVault.run_reset()
	check(LootVault.lift_would_overflow() and LootVault.lift_warning().begins_with("Vault full: %d/%d" % [LootVault.vault_slots, LootVault.vault_slots]), "lifting a crate warns: %s" % LootVault.lift_warning())
	LootVault.run_add_crate(2)
	var rep := LootVault.bank_run(true)
	check(LootVault.overflow.size() == 1 and int(LootVault.overflow[0]["tier"]) == 2 and "overflow" in rep, "extracted crate waits in overflow: %s" % rep)
	var saved: Variant = SafeSave.read_dict(LootVault.save_path, "salvage_test overflow")
	check(saved is Dictionary and (saved as Dictionary).get("overflow", []).size() == 1, "overflow key written through SafeSave")
	LootVault.load_game()
	check(LootVault.overflow.size() == 1, "overflow survives save/load")
	check(not LootVault.claim_overflow()["ok"] and LootVault.overflow.size() == 1, "can't claim while the vault is full")
	bay.refresh()
	check(_find_label(bay.vault_box, "OVERFLOW: 1") != null and _find_button(bay.vault_box, "CLAIM ALL") != null and _find_button(bay.vault_box, "CLAIM ALL").disabled, "vault tab lists overflow, claim disabled while full")
	LootVault.vault.pop_back()
	LootVault.changed.emit()
	bay.refresh()
	var claim := _find_button(bay.vault_box, "CLAIM ALL")
	check(claim != null and not claim.disabled, "claim enabled once a slot frees")
	claim.pressed.emit()
	check(LootVault.overflow.is_empty() and LootVault.vault_full() and int(LootVault.vault[-1]["tier"]) == 2, "claimed crate moved into the vault")
	# Pilot Bay crate counter: overflow crates sit on the top shelf, click to claim.
	LootVault.park_crate(1)
	var counter := BayCounter.new()
	add_child(counter)
	counter._build()
	counter.refresh_shelf()
	check(counter.overflow_root.visible and counter.vault_label.text.contains("OVERFLOW 1") and counter.vault_label.text.contains("vault full"), "counter shows the overflow row (vault full)")
	LootVault.vault.pop_back()
	counter.refresh_shelf()
	check(counter.vault_label.text.contains("click one to claim"), "counter offers the claim once a slot frees")
	check(bool(counter.claim_overflow(0)["ok"]) and LootVault.overflow.is_empty() and not counter.overflow_root.visible, "clicking an overflow crate at the counter claims it")
	counter.queue_free()
	LootVault.park_crate(3)
	LootVault.park_crate(4)
	LootVault.vault.pop_back()
	var cl := LootVault.claim_overflow(1)
	check(cl["ok"] and int(LootVault.vault[-1]["tier"]) == 4 and LootVault.overflow.size() == 1 and int(LootVault.overflow[0]["tier"]) == 3, "claim a single overflow crate by index")
	LootVault.overflow.clear()
	LootVault.save_game()

	bay.close_bay()
	await get_tree().process_frame
	check(closed_flag[0] and not is_instance_valid(bay), "close emits closed and frees")

	for p in ["user://salvage_test_save.json", "user://salvage_test_loot.json", "user://salvage_test_hub.json"]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func _total_parts() -> int:
	var n := 0
	for id in LootVault.stash_part_ids():
		n += GameState.owned(String(id))
	return n


func _max_part_tier() -> int:
	var m := 0
	for id in PartDB.parts:
		m = maxi(m, int(PartDB.parts[id].get("tier", 0)))
	return m


func _find_label(n: Node, needle: String) -> Label:
	for c in n.get_children():
		if c is Label and (c as Label).text.contains(needle):
			return c
		var l := _find_label(c, needle)
		if l:
			return l
	return null


func _find_button(n: Node, prefix: String) -> Button:
	for c in n.get_children():
		if c is Button and (c as Button).text.begins_with(prefix):
			return c
		var b := _find_button(c, prefix)
		if b:
			return b
	return null
