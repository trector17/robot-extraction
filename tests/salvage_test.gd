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

	# 2. Sell a spare part (starter owns 2 scrap_rifle, 1 equipped)
	var rifles := GameState.owned("scrap_rifle")
	var expect := Loot.instance_sell_value({"id": "scrap_rifle", "condition": 1.0})
	var r := LootVault.sell_part("scrap_rifle")
	check(r["ok"] and LootVault.credits() == cr0 + expect and expect > 0, "sell spare scrap_rifle gives %d credits (%s)" % [expect, r["msg"]])
	check(GameState.owned("scrap_rifle") == rifles - 1, "sold part removed from stash")
	r = LootVault.sell_part("scrap_rifle")
	check(not r["ok"] and GameState.owned("scrap_rifle") == 1, "cannot sell the last (equipped) scrap_rifle")
	r = LootVault.sell_part("light_frame")
	check(not r["ok"] and GameState.owned("light_frame") == 1, "cannot sell equipped-only light_frame")
	r = LootVault.sell_part("junk_frame")
	check(not r["ok"], "cannot sell junk parts")

	# 3. Break down
	var scrap0 := GameState.scrap
	var sv := Loot.instance_scrap_value({"id": "brawler_hull", "condition": 1.0})
	r = LootVault.break_down_part("brawler_hull")
	check(r["ok"] and GameState.scrap == scrap0 + sv and sv > 0, "break down brawler_hull gives %d scrap" % sv)
	check(GameState.owned("brawler_hull") == 0, "broken-down part removed from stash")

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

	# 9. UI
	LootVault.change("credits", 500, "test")
	LootVault.add_crate(1)
	LootVault.add_crate(3)
	LootVault.add_item("gold_contacts", 2)
	var bay := SalvageBay.new()
	bay.instant_reveal = true
	var closed_flag := [false]
	bay.closed.connect(func() -> void: closed_flag[0] = true)
	add_child(bay)
	await get_tree().process_frame
	bay.refresh()
	check(bay.tabs.get_tab_count() == 5, "Salvage Bay has 5 tabs (stash, valuables, collection, vault, tools)")
	check(bay.credits_label.text.begins_with(str(LootVault.credits())), "header shows credits")
	check(bay.vault_box.get_child_count() >= 2, "vault tab built")
	check(_find_button(bay.vault_box, "Need Cipher Spike") != null, "tier-3 crate shows 'Need Cipher Spike'")
	check(_find_button(bay.stash_box, "Sell") != null, "stash tab lists parts with Sell buttons")
	check(_find_button(bay.valuables_box, "Sell 1") != null, "valuables tab lists items")
	check(_find_button(bay.tools_box, "Craft") != null and _find_button(bay.tools_box, "Buy") != null, "tools tab has Craft and Buy")
	var pry := LootVault.tool_charges("pry_bar")
	var ur := bay.open_crate(0)
	await get_tree().process_frame
	check(ur["ok"] and LootVault.tool_charges("pry_bar") == pry - 1 and bay.reveal_layer.visible, "UI opens crate and shows reveal")
	bay._end_reveal()
	check(not bay.reveal_layer.visible, "reveal dismissed")
	bay._do(LootVault.sell_all_valuables)
	check(bay.status_label.text.begins_with("Sold"), "status line shows result")
	bay.instant_reveal = false
	LootVault.add_crate(1)
	await get_tree().process_frame
	bay.open_crate(LootVault.vault.size() - 1)
	await get_tree().create_timer(0.3).timeout
	bay.close_bay()
	await get_tree().process_frame
	check(closed_flag[0] and not is_instance_valid(bay), "close emits closed and frees mid-reveal")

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


func _find_button(n: Node, prefix: String) -> Button:
	for c in n.get_children():
		if c is Button and (c as Button).text.begins_with(prefix):
			return c
		var b := _find_button(c, prefix)
		if b:
			return b
	return null
