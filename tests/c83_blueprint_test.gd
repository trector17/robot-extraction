extends Node
## C83 (H27): teardown blueprints and boss-component recipes. Breaking a
## part down may teach its blueprint (chance by tier, data/blueprints.json);
## known blueprints fabricate fresh copies; bosses always drop a component
## and three build that boss's signature part in the Fabricate tab.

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


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	print("== C83 teardown blueprints + boss recipes ==")
	GameState.save_path = "user://c83_test_save.json"
	HubState.save_path = "user://c83_test_hub.json"
	LootVault.save_path = "user://c83_test_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	_test_learnable()
	_test_teardown()
	_test_fabricate_and_save()
	_test_boss_drops()
	_test_boss_build()
	await _test_panel()
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


## A Standard (tier 2) part with no fabricator recipe and no boss tag.
func _plain_part(tier: int) -> String:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p: Dictionary = PartDB.parts[id]
		if int(p.get("tier", 0)) == tier and int(p.get("fab_cost", 0)) <= 0 and not PartDB.is_boss_only(String(id)) \
				and not bool(p.get("junk", false)) and String(p.get("slot", "")) != "chip":
			return String(id)
	return ""


func _test_learnable() -> void:
	print("-- which parts can teach a blueprint")
	var std := _plain_part(2)
	check(std != "", "found a plain Standard part (%s)" % std)
	check(Blueprints.can_learn(std), "a Standard part with no recipe can be learned")
	check(not Blueprints.can_learn("scrap_kings_scepter"), "boss parts never teach a blueprint")
	check(not Blueprints.can_learn("coolant_logic"), "a part you can already fabricate is not learnable")
	var junk := ""
	for id in PartDB.parts:
		if bool(PartDB.parts[id].get("junk", false)):
			junk = String(id)
			break
	if junk != "":
		check(not Blueprints.can_learn(junk), "junk parts never teach a blueprint")
	var inst := GameState.make_instance(std)
	check(is_equal_approx(Blueprints.learn_chance(inst), 0.12), "Standard chance is 12%% (%.2f)" % Blueprints.learn_chance(inst))
	inst["stars"] = 2
	check(is_equal_approx(Blueprints.learn_chance(inst), 0.16), "each star adds 2%% (%.2f)" % Blueprints.learn_chance(inst))


func _test_teardown() -> void:
	print("-- breaking parts down rolls the blueprint")
	var std := _plain_part(2)
	var tab: Dictionary = Blueprints.data()["learn_chance"]
	var keep := float(tab["Standard"])
	tab["Standard"] = 0.0
	var u := GameState.add_part(std)
	check(Workshop.breakdown(u) == "", "breakdown works")
	check(not Blueprints.is_known(std), "0% chance: no blueprint")
	tab["Standard"] = 1.0
	Blueprints.take_pending()
	u = GameState.add_part(std)
	var scrap0 := GameState.scrap
	check(Workshop.breakdown(u) == "", "breakdown works again")
	check(GameState.scrap > scrap0, "still pays its Scrap")
	check(Blueprints.is_known(std) and Blueprints.last_learned == std, "100% chance: blueprint learned")
	check(Array(Blueprints.take_pending()) == [std], "learned blueprint is queued for the UI message")
	check(Blueprints.learn_chance(GameState.make_instance(std)) == 0.0, "a known blueprint can't be learned twice")
	tab["Standard"] = keep
	# Seeded run at the real 12%: roughly one in eight copies teaches it.
	var other := ""
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		if String(id) != std and Blueprints.can_learn(String(id)) and int(PartDB.parts[id].get("tier", 0)) == 2:
			other = String(id)
			break
	var rng := RandomNumberGenerator.new()
	rng.seed = 83
	var tries := 0
	while not Blueprints.is_known(other) and tries < 200:
		tries += 1
		Blueprints.roll_teardown(GameState.make_instance(other), rng)
	check(Blueprints.is_known(other) and tries > 1, "seeded 12%% roll learns %s after %d teardowns" % [other, tries])
	GameState.blueprints.erase(other)


func _test_fabricate_and_save() -> void:
	print("-- fabricating from a blueprint, and saving it")
	var std := _plain_part(2)
	var legend := _plain_part(PartDB.TIER_LEGENDARY)
	check(Blueprints.fab_scrap(std) == 90 and Blueprints.fab_credits(std) == 0, "Standard blueprint costs 90 Scrap")
	check(Blueprints.fab_scrap(legend) == 320 and Blueprints.fab_credits(legend) == 200, "Legendary blueprint costs 320 Scrap + 200 Cr")
	check(Blueprints.fabricate(legend) != "", "unknown blueprint can't be fabricated")
	GameState.scrap = 50
	var n0 := GameState.owned(std)
	var err := Blueprints.fabricate(std)
	check(err.contains("short"), "short on Scrap says so (%s)" % err)
	GameState.scrap = 200
	check(Blueprints.fabricate(std) == "", "fabricates with enough Scrap")
	check(GameState.owned(std) == n0 + 1 and GameState.scrap == 110, "one new copy, 90 Scrap spent")
	var copy := GameState.instances_of(std).back() as Dictionary
	check(is_equal_approx(float(copy["condition"]), 1.0), "the copy is in perfect condition")
	GameState.save_game()
	GameState.blueprints = []
	GameState.load_game()
	check(Blueprints.is_known(std), "known blueprints survive save + load")


func _test_boss_drops() -> void:
	print("-- bosses drop their component")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for pair in [["b_scrap_king", "kings_cog"], ["b_vault_warden", "warden_lockplate"], ["b_slag_titan", "titan_piston"]]:
		var got := false
		for d in Loot.roll(String(pair[0]), rng, "", "outer", 5):
			if String(d.get("kind", "")) == "item" and String(d.get("id", "")) == String(pair[1]):
				got = true
		check(got, "%s always drops %s" % pair)
		check(String(Loot.item_info(String(pair[1])).get("type", "")) == "component", "%s is a component" % pair[1])


func _test_boss_build() -> void:
	print("-- boss recipes")
	check(Blueprints.boss_recipes().size() == 3, "three boss recipes")
	var id := "scrap_kings_scepter"
	GameState.scrap = 1000
	HubState.change("credits", 1000 - HubState.balance("credits"), "test")
	check(Blueprints.boss_block(id).contains("Bosses drop"), "no components: blocked (%s)" % Blueprints.boss_block(id))
	check(Blueprints.build_boss(id) != "", "can't build without components")
	LootVault.add_item("kings_cog", 3)
	check(Blueprints.boss_block(id) == "", "three cogs + Scrap + Credits: ready")
	var n0 := GameState.owned(id)
	check(Blueprints.build_boss(id) == "", "builds the Scrap King's Scepter")
	check(GameState.owned(id) == n0 + 1, "the scepter is in the stash")
	check(LootVault.item_count("kings_cog") == 0, "the cogs are spent")
	check(GameState.scrap == 850 and HubState.balance("credits") == 880, "150 Scrap + 120 Cr spent")
	var inst := GameState.instances_of(id).back() as Dictionary
	check(is_equal_approx(float(inst["condition"]), 1.0), "built at full condition")
	check((inst.get("affixes", []) as Array).size() == int(Loot.tier_info(3).get("affixes", 0)), "rolls affixes like a boss drop")


func _test_panel() -> void:
	print("-- Workshop Fabricate tab")
	var panel: TabContainer = WorkshopPanel.new()
	panel.size = Vector2(900, 700)
	add_child(panel)
	var msgs: Array = []
	panel.connect("action_done", func(m: String, _ok: bool) -> void: msgs.append(m))
	panel.call("show_tab", "fabricate")
	await _frames(2)
	var texts := _texts(panel)
	check(texts.has("Boss recipes"), "Boss recipes section is listed")
	check(texts.any(func(t: String) -> bool: return t.begins_with("Blueprints (")), "Blueprints section is listed")
	check(texts.has("Part recipes"), "regular recipes keep their own header")
	var std := _plain_part(2)
	check(texts.has(PartDB.part_name(std)), "the learned blueprint has a row")
	GameState.scrap = 500
	var n0 := GameState.owned(std)
	check(String(panel.call("fabricate_blueprint", std)) == "" and GameState.owned(std) == n0 + 1, "the panel fabricates from a blueprint")
	# Break-down confirm names the chance; the done message names a new blueprint.
	var tab: Dictionary = Blueprints.data()["learn_chance"]
	var keep := float(tab["Refined"])
	tab["Refined"] = 1.0
	var r3 := _plain_part(3)
	var u := GameState.add_part(r3)
	panel.call("show_tab", "breakdown")
	panel.call("breakdown_part", u)
	check(String(msgs.back()).contains("100% blueprint chance"), "confirm shows the blueprint chance (%s)" % msgs.back())
	panel.call("breakdown_part", u)
	check(String(msgs.back()).contains("Blueprint learned: " + PartDB.part_name(r3)), "done message names the blueprint (%s)" % msgs.back())
	tab["Refined"] = keep
	panel.queue_free()


func _texts(n: Node) -> Array:
	var out: Array = []
	if n is Label:
		out.append((n as Label).text)
	for c in n.get_children():
		out.append_array(_texts(c))
	return out
