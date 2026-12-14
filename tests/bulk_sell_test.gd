extends Node
## C81 bulk sell / recycle: BulkPick rules (extras, up-to-tier, protected
## copies, warnings), Gearhead's BULK keys + register, the home Recycler's
## FEED ALL JUNK / FEED EXTRAS keys and the Workshop's "break down extras".
##
## Run headless:  godot --headless --path . res://tests/bulk_sell_test.tscn
## Uses its own save files, so your real saves are untouched.

const HubScript := preload("res://scripts/hub/hub.gd")
const WorkshopPanel := preload("res://scripts/garage/workshop_panel.gd")

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


## Stash: 3 hulls (one starred, one locked), 2 light frames (one fitted),
## 2 junk frames, 1 Siege Body (Refined, the only copy), fitted wheels.
## Returns named uids.
func _stash() -> Dictionary:
	GameState.inventory = []
	for slot in GameState.equipped:
		GameState.equipped[slot] = ""
	var u := {}
	u["lf_fit"] = GameState.add_part("light_frame")
	u["lf_spare"] = GameState.add_part("light_frame")
	u["hull_star"] = GameState.add_part("brawler_hull")
	GameState.get_instance(u["hull_star"])["stars"] = 1
	u["hull_plain"] = GameState.add_part("brawler_hull")
	u["hull_locked"] = GameState.add_part("brawler_hull")
	GameState.toggle_lock(u["hull_locked"])
	u["junk1"] = GameState.add_part("junk_frame")
	u["junk2"] = GameState.add_part("junk_frame")
	u["siege"] = GameState.add_part("siege_body")
	u["wheels"] = GameState.add_part("scout_wheels")
	GameState.equip("chassis", u["lf_fit"])
	GameState.equip("legs", u["wheels"])
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	return u


func _run() -> void:
	print("== C81 bulk sell / recycle test ==")
	GameState.save_path = "user://bulk_test_game.json"
	GameState.new_game()
	HubState.save_path = "user://bulk_test_hub.json"
	HubState.new_game()
	HubState.profile["created"] = true
	Customize.save_path = "user://bulk_test_custom.json"
	HubState.flags.erase("vendor_buyback")

	# ---------------------------------------------------------------- rules
	var u := _stash()
	var ex := BulkPick.extras(VendorLogic.bulk_ok)
	ex.sort()
	var want: Array[String] = [String(u["lf_spare"]), String(u["hull_plain"])]
	want.sort()
	check(ex == want, "extras: the plain hull and the spare light frame (best hull, locked hull, fitted frame, junk and only copies stay) %s" % [ex])
	check(BulkPick.at_or_below(1, VendorLogic.bulk_ok) == [String(u["lf_spare"])], "up to Scrap: only the spare Scrap-tier frame (junk is worthless, fitted stays)")
	var up3 := BulkPick.at_or_below(3, VendorLogic.bulk_ok)
	check(up3.size() == 4 and not up3.has(String(u["hull_locked"])) and up3.has(String(u["siege"])), "up to Refined: 4 copies, never the locked one")
	check(BulkPick.protect_reason(String(u["lf_fit"])) == "Equipped" and BulkPick.protect_reason(String(u["hull_locked"])) == "Locked", "protect reasons: equipped, locked")
	Customize.loadouts[1] = {"name": "test", "equipped": {"chassis": String(u["hull_plain"])}}
	check(BulkPick.protect_reason(String(u["hull_plain"])) == "Stored build 2", "a part in a stored build (bay 2) is protected")
	check(not BulkPick.extras(VendorLogic.bulk_ok).has(String(u["hull_plain"])) and not BulkPick.at_or_below(5, VendorLogic.bulk_ok).has(String(u["hull_plain"])), "rules never pick a stored-build part")
	var w := BulkPick.warnings([String(u["hull_plain"]), String(u["siege"])])
	check(w.size() == 2 and String(w[0]).contains("bay 2") and String(w[1]).contains("last Siege Body"), "warnings name the stored build and the last Refined copy: %s" % [w])
	check(BulkPick.warnings([String(u["lf_spare"])]).is_empty(), "no warning for a spare Scrap copy")
	Customize.loadouts[1] = {}
	var walker := GameState.add_part("walker_legs")
	check(BulkPick.warnings([walker]).is_empty(), "no last-copy warning for a plain Standard copy")
	GameState.get_instance(walker)["refine"] = 1
	var ww := BulkPick.warnings([walker])
	check(ww.size() == 1 and String(ww[0]).contains("last Walker Legs"), "last-copy warning uses the refined (effective) tier: %s" % [ww])
	GameState.remove_part(walker)
	check(BulkPick.total(want, VendorLogic.instance_price) == 80, "bundle total: 20 + 60 = 80 Cr")

	# ----------------------------------------------------------- hub scene
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	HomeBase.debug_unlock_all()
	await frames(4)
	var m: Node3D = hub.module("vendors")
	var br: Node3D = m.broker
	check(br != null and br.bulk_keys.size() == 4, "Gearhead's has the four BULK keys")
	u = _stash()
	(m.interactables["broker"] as HubInteractable).trigger()
	await frames(4)
	HubState.credits = 1000
	br.bulk_key("extras")
	check(br.pick_mode and br.bundle.size() == 2, "SELL EXTRAS ticks the two extra copies")
	check(String(br.register_label.text) == "+80" and String(br.page_label.text).contains("2 picked"), "the register shows the total before you confirm (%s)" % br.register_label.text.replace("\n", " "))
	check(String(m.keeper_by_key["broker"]["last_line"]).contains("80 Credits"), "the keeper quotes the bundle")
	var picked_tag := false
	for sn in br.sell_nodes:
		if br.bundle.has(String(sn.get("uid", ""))) and String((sn["tag"] as Label3D).text).begins_with("PICKED"):
			picked_tag = true
	check(picked_tag, "ticked copies wear a PICKED tag on the mat")
	var sold0 := int(HubState.stats.get("parts_sold", 0))
	check(br.confirm_sell(), "the register sells the bundle")
	check(HubState.credits == 1080 and GameState.get_instance(String(u["hull_plain"])).is_empty() and GameState.get_instance(String(u["lf_spare"])).is_empty(), "+80 Cr and both copies gone")
	check(not GameState.get_instance(String(u["hull_star"])).is_empty() and not GameState.get_instance(String(u["hull_locked"])).is_empty() and GameState.is_equipped(String(u["lf_fit"])), "best, locked and fitted copies stay")
	check(int(HubState.stats.get("parts_sold", 0)) == sold0 + 2 and VendorLogic.buyback_list().size() == 2, "each copy counts as a sale and lands on the buyback shelf")
	check(br.bundle.is_empty() and br.register_label.text == "", "bundle and register clear after the sale")
	# Hand-picking: equipped refused, last Refined copy warns first.
	var fit_node: Dictionary = br.page_to(String(u["lf_fit"]))
	br.offer_sell(String(fit_node["key"]))
	check(br.bundle.is_empty(), "an equipped copy can't be ticked")
	br.page_to(String(u["siege"]))
	br.offer_sell(String(u["siege"]))
	check(br.bundle == [String(u["siege"])] and br.picked_sell == "", "in pick mode a click ticks the copy instead of handing it over")
	var cr := HubState.credits
	check(not br.confirm_sell() and br.bulk_armed and not GameState.get_instance(String(u["siege"])).is_empty(), "last Refined copy: first register press only warns")
	check(String(m.keeper_by_key["broker"]["last_line"]).contains("last Siege Body") and String(br.register_label.text).begins_with("SURE"), "the keeper names the warning, the register asks SURE?")
	check(br.confirm_sell() and HubState.credits == cr + 160, "second press sells it (+160 Cr)")
	br.bulk_key("tier")
	check(br.tier_cap_i == 0 and br.bundle.is_empty(), "UP TO SCRAP finds nothing left to sell")
	br.bulk_key("tier")
	check(br.tier_cap_i == 1 and br.bundle == [String(u["hull_star"])], "UP TO STANDARD ticks the unlocked hull (the locked one stays)")
	# A shelf part on the counter goes back when a mat copy is ticked.
	br.offer_sell(String(u["hull_star"]))
	check(br.bundle.is_empty(), "clicking a ticked copy unticks it")
	var sk := -1
	for i in br.stock_nodes.size():
		if br.stock_nodes[i]["model"] != null:
			sk = i
			break
	br.pick_stock(sk)
	check(sk >= 0 and br.picked_buy == sk, "a shelf part can be picked in PICK mode")
	br.offer_sell(String(u["hull_star"]))
	check(br.picked_buy < 0 and br.bundle == [String(u["hull_star"])] and String(br.register_label.text).begins_with("+"), "ticking a mat copy puts the shelf part back; the register shows the sale (%s)" % br.register_label.text)
	br.bulk_key("pick")
	check(not br.pick_mode and br.bundle.is_empty(), "PICK again returns to one-at-a-time")
	hub.end_focus(0.0)
	await frames(2)

	# ------------------------------------------------------------- recycler
	u = _stash()
	var room := hub.get_node_or_null("BaseRoom") as HubBaseRoom
	var rec: HomeRecycler = null
	if room and room.hangar:
		var s := room.hangar.slot("recycler")
		if s.level <= 0:
			s.try_build()
		for c in s.content.get_children():
			if c is HomeRecycler and not c.is_queued_for_deletion():
				rec = c
	check(rec != null and rec.bulk_keys.size() == 2, "the Recycler has FEED ALL JUNK and FEED EXTRAS keys")
	if rec:
		rec.debug_fast = true
		var s0 := GameState.scrap
		var jv := HomeRecycler.scrap_for(GameState.get_instance(String(u["junk1"]))) * 2
		var r := rec.bulk_feed("junk")
		check(bool(r.get("armed", false)) and int(r["n"]) == 2 and int(r["scrap"]) == jv and GameState.scrap == s0, "first press quotes 2 junk parts for %d Scrap" % jv)
		check(String((rec.bulk_keys["junk"]["label"] as Label3D).text).contains("PRESS AGAIN"), "the key itself shows the quote")
		r = rec.bulk_feed("junk")
		check(bool(r["ok"]) and int(r["n"]) == 2 and GameState.scrap == s0 + jv and GameState.instances_of("junk_frame").is_empty(), "second press recycles both junk frames")
		Customize.loadouts[0] = {"name": "t", "equipped": {"chassis": String(u["hull_plain"])}}
		var ex2 := HomeRecycler.bulk_uids("extras")
		check(ex2 == [String(u["lf_spare"])], "FEED EXTRAS skips the stored-build hull, the locked one and your best")
		rec.bulk_feed("extras")
		r = rec.bulk_feed("extras")
		check(bool(r["ok"]) and int(r["n"]) == 1 and not GameState.get_instance(String(u["hull_plain"])).is_empty(), "extras recycled, stored-build hull kept")
		Customize.loadouts[0] = {}
		await frames(2)

	# ------------------------------------------------------------- workshop
	u = _stash()
	var ws: TabContainer = WorkshopPanel.new()
	add_child(ws)
	await frames(2)
	ws.show_tab("breakdown")
	var s1 := GameState.scrap
	var expect := Workshop.breakdown_value(String(u["lf_spare"])) + Workshop.breakdown_value(String(u["hull_plain"]))
	check(ws.breakdown_extras() == 0 and GameState.scrap == s1, "Workshop: first press only arms 'break down extras'")
	check(ws.breakdown_extras() == expect and GameState.scrap == s1 + expect, "Workshop: second press breaks down the 2 extras (+%d Scrap)" % expect)
	check(not GameState.get_instance(String(u["hull_star"])).is_empty() and not GameState.get_instance(String(u["hull_locked"])).is_empty(), "Workshop: best and locked hulls stay")
	ws.queue_free()

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
