extends Node
## C124 Gearhead's sell mat: fitted / locked / junk copies get their own
## page(s) at the back, part tags show affix / wear / stored-build marks,
## the keeper's offer names stars, refine, affixes and wear (SELL-13), and a
## single sale that breaks a complete collection set (SELL-7) or takes a part
## from a build saved in a Robot Storage bay (SELL-12) asks twice.
##
## Run headless:  godot --headless --path . res://tests/sell_mat_test.tscn
## Uses its own save files, so your real saves are untouched.

const HubScript := preload("res://scripts/hub/hub.gd")
const BrokerCounter := preload("res://scripts/hub/vendors/broker_counter.gd")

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


func _run() -> void:
	print("== C124 sell mat test ==")
	GameState.save_path = "user://sellmat_test_game.json"
	LootVault.save_path = "user://sellmat_test_loot.json"
	HubState.save_path = "user://sellmat_test_hub.json"
	Customize.save_path = "user://sellmat_test_custom.json"
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.flags.erase("vendor_buyback")
	GameState.inventory = []
	for slot in GameState.equipped:
		GameState.equipped[slot] = ""
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	# Seven sellable hulls (more than one page), plus fitted, locked and junk.
	var u := {}
	u["plain"] = GameState.add_part("brawler_hull", 1.0)
	u["worn"] = GameState.add_part("brawler_hull", 0.2)
	u["afx"] = GameState.add_part("brawler_hull", 1.0)
	GameState.get_instance(u["afx"])["affixes"] = [{"id": "reinforced", "value": 0.1}]
	u["star"] = GameState.add_part("brawler_hull", 1.0)
	GameState.get_instance(u["star"])["stars"] = 1
	u["ref"] = GameState.add_part("brawler_hull", 1.0)
	GameState.get_instance(u["ref"])["refine"] = 1
	u["stored"] = GameState.add_part("brawler_hull", 1.0)
	u["extra"] = GameState.add_part("brawler_hull", 0.9)
	u["fit"] = GameState.add_part("light_frame")
	GameState.equip("chassis", u["fit"])
	u["locked"] = GameState.add_part("scrap_rifle")
	GameState.toggle_lock(u["locked"])
	u["junk"] = GameState.add_part("junk_frame")
	Customize.loadouts[1] = {"name": "spare bot", "equipped": {"chassis": String(u["stored"])}}

	# ---------------------------------------------------------------- pages
	var pages := BrokerCounter.mat_pages()
	var held_pages := pages.filter(func(p: Dictionary) -> bool: return bool(p["held"]))
	check(pages.size() == 3 and held_pages.size() == 1 and bool(pages[2]["held"]), "7 sellable copies fill 2 pages, red tags get page 3 of 3")
	var held_ok := true
	for p in pages:
		for e in p["entries"]:
			if (BrokerCounter.entry_block(e) != "") != bool(p["held"]):
				held_ok = false
	check(held_ok, "no page mixes sellable stock with fitted / locked / junk copies")
	check((held_pages[0]["entries"] as Array).size() == 3, "the kept page holds the fitted, locked and junk copies")

	# ---------------------------------------------------------------- marks
	check(BrokerCounter.part_marks(GameState.get_instance(u["worn"])) == "20%", "worn copy's tag mark: 20%")
	check(BrokerCounter.part_marks(GameState.get_instance(u["afx"])) == "A1", "affixed copy's tag mark: A1")
	check(BrokerCounter.part_marks(GameState.get_instance(u["plain"])) == "", "a pristine plain copy has no marks")
	check(BrokerCounter.part_marks(GameState.get_instance(u["stored"])) == "BAY 2", "stored-build copy's tag mark: BAY 2")

	# ---------------------------------------------------------- offer lines
	var l_worn := BrokerCounter.part_offer_line(GameState.get_instance(u["worn"]), 36)
	check(l_worn.contains("worn to 20%") and l_worn.contains("36 Credits"), "offer line names the wear: %s" % l_worn)
	var l_star := BrokerCounter.part_offer_line(GameState.get_instance(u["star"]), 120)
	check(l_star.contains("1-star") and l_star.contains("x2"), "offer line names the stars: %s" % l_star)
	check(BrokerCounter.part_offer_line(GameState.get_instance(u["ref"]), 160).contains("+1 refine, so it counts as Refined"), "offer line names the refine")
	check(BrokerCounter.part_offer_line(GameState.get_instance(u["afx"]), 69).contains("1 affix on it, +15%"), "offer line names the affix bonus")
	check(BrokerCounter.part_offer_line(GameState.get_instance(u["plain"]), 60).contains("pristine and plain"), "plain copy: pristine and plain")

	# ------------------------------------------------------------- warnings
	var stored_e := {"kind": "part", "id": "brawler_hull", "uid": String(u["stored"]), "n": 1}
	check(BrokerCounter.sale_warning(stored_e).contains("bay 2"), "a stored-build part warns")
	check(BrokerCounter.sale_warning({"kind": "part", "id": "brawler_hull", "uid": String(u["plain"]), "n": 1}) == "", "a plain spare doesn't warn")
	var cinema: Array = Loot.section("collection_sets")["cinema"]["items"]
	for id in cinema:
		LootVault.add_item(String(id))
	var poster := String(cinema[0])
	check(BrokerCounter.sale_warning({"kind": "item", "id": poster, "n": 1}).contains("collector's bonus"), "the last copy of a piece from a complete set warns")
	LootVault.add_item(poster)
	check(BrokerCounter.sale_warning({"kind": "item", "id": poster, "n": 1}) == "", "a duplicate piece doesn't break the set: no warning")
	LootVault.items[poster] = 1

	# ------------------------------------------------------------ hub scene
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var m: Node3D = hub.module("vendors")
	var br: Node3D = m.broker
	(m.interactables["broker"] as HubInteractable).trigger()
	await frames(4)
	HubState.credits = 1000
	var worn_n: Dictionary = br.page_to(String(u["worn"]))
	check(String((worn_n["tag"] as Label3D).text).contains("20%"), "the worn copy's mat tag shows 20%% (%s)" % String((worn_n["tag"] as Label3D).text).replace("\n", " "))
	var fit_n: Dictionary = br.page_to(String(u["fit"]))
	check(String(br.page_label.text).contains("KEPT") and br.sell_page == br.mat_pages().size() - 1, "the fitted copy sits on the last, KEPT page (%s)" % br.page_label.text)
	check(not fit_n.is_empty() and String((fit_n["tag"] as Label3D).text).contains("EQUIPPED"), "fitted copy still wears its EQUIPPED tag")
	# Stored build: first press asks, second sells.
	br.page_to(String(u["stored"]))
	br.offer_sell(String(u["stored"]))
	check(String(m.keeper_by_key["broker"]["last_line"]).contains("bay 2") and String(br.register_label.text).begins_with("SURE"), "offering a stored-build part: the keeper warns, the register says SURE?")
	var cr := HubState.credits
	check(not br.confirm_sell() and br.sell_armed and not GameState.get_instance(String(u["stored"])).is_empty(), "first register press only asks")
	check(br.confirm_sell() and HubState.credits == cr + 60 and GameState.get_instance(String(u["stored"])).is_empty(), "second press sells it (+60 Cr)")
	# A plain spare still sells in one press.
	br.page_to(String(u["plain"]))
	br.offer_sell(String(u["plain"]))
	check(String(m.keeper_by_key["broker"]["last_line"]).contains("pristine and plain"), "the keeper's offer describes the copy")
	cr = HubState.credits
	check(br.confirm_sell() and HubState.credits == cr + 60, "a plain spare sells in one press")
	# Set-breaking collectible.
	var p_n: Dictionary = br.page_to("item:" + poster)
	check(not p_n.is_empty(), "the poster is on the mat")
	br.offer_sell("item:" + poster)
	check(String(m.keeper_by_key["broker"]["last_line"]).contains("complete"), "offering one piece of a complete set: the keeper warns")
	check(not br.confirm_sell() and LootVault.item_count(poster) == 1, "first press keeps the set intact")
	br._return_sell()
	check(not br.sell_armed and br.picked_sell == "", "putting it back clears the warning")
	# A shelf part picked after arming a bulk bundle: the register must not
	# sell the bundle while the purchase quote shows.
	br.bulk_key("extras")
	var armed: Array = br.bundle.duplicate()
	check(not armed.is_empty(), "SELL EXTRAS arms a bundle (%d)" % armed.size())
	var sk := -1
	for i in br.stock_nodes.size():
		if br.stock_nodes[i]["model"] != null:
			sk = i
			break
	br.pick_stock(sk)
	check(sk >= 0 and br.picked_buy == sk and br.bundle.is_empty(), "picking a shelf part clears the armed bundle")
	cr = HubState.credits
	br.confirm_sell()
	var kept := armed.all(func(x: Variant) -> bool: return not GameState.get_instance(String(x)).is_empty())
	check(kept and HubState.credits == cr, "the register doesn't sell the bundle while a shelf part is on the counter")
	br.bundle = armed.duplicate()
	check(not br.confirm_bulk() and HubState.credits == cr, "confirm_bulk refuses while a shelf part is on the counter")
	br.bundle.clear()
	br._return_buy()
	br.bulk_key("pick")
	hub.end_focus(0.0)
	await frames(2)

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
