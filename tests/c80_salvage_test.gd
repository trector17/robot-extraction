extends Node
## C80 typed salvage: break-down yields by family/tier/stars, Workshop break
## down and the home Recycler pay salvage on top of Scrap, salvage recipes
## spend it to build a family part, the Workshop Salvage tab lists it, the
## stash grid has a model for it and it can't be sold.
##
## Run headless:  godot --headless --path . res://tests/c80_salvage_test.tscn
## Uses its own save files, so your real saves are untouched.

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


func _run() -> void:
	print("== C80 typed salvage test ==")
	GameState.save_path = "user://c80_test_game.json"
	GameState.new_game()
	HubState.save_path = "user://c80_test_hub.json"
	HubState.new_game()
	HubState.profile["created"] = true
	LootVault.save_path = "user://c80_test_loot.json"
	LootVault.new_game()
	Customize.save_path = "user://c80_test_custom.json"
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	GameState.inventory = []
	for slot in GameState.equipped:
		GameState.equipped[slot] = ""

	# ------------------------------------------------------------------ data
	var fm := Salvage.family_map()
	check(fm.size() == 8, "one salvage type per family (8): %s" % [fm.values()])
	for fam in fm:
		check(PartDB.families.has(fam), "salvage family '%s' exists in PartDB" % fam)
	check(Salvage.type_for_part("ion_laser") == "ion_coil" and Salvage.type_for_part("brawler_hull") == "piston_rods", "Ion parts give Ion Coils, Hydraulic parts give Piston Rods")
	check(Salvage.recipes().size() >= 8, "a salvage recipe for every family")
	for r in Salvage.recipes():
		var sv: Dictionary = r["salvage"]
		for sid in sv:
			check(Salvage.is_salvage(String(sid)) and Salvage.recipe_family(r) == String(Loot.item_info(String(sid))["family"]), "recipe %s uses its own family's salvage" % r["id"])

	# ---------------------------------------------------------------- yields
	var hull := GameState.add_part("brawler_hull")      # Standard, Hydraulic
	check(Salvage.yield_for_uid(hull) == {"piston_rods": 2}, "Standard Hydraulic hull yields 2 Piston Rods")
	GameState.get_instance(hull)["stars"] = 1
	GameState.get_instance(hull)["refine"] = 1
	check(Salvage.yield_for_uid(hull) == {"piston_rods": 4}, "+1 refine (Refined: 3) and 1 star (+1) yields 4")
	var plain := GameState.add_part("light_frame")      # no family
	check(Salvage.yield_for_uid(plain).is_empty(), "a part with no family yields no salvage")
	var junk := GameState.add_part("junk_frame")
	check(Salvage.yield_for_uid(junk).is_empty(), "junk yields no salvage")

	# ----------------------------------------------------- workshop breakdown
	var s0 := GameState.scrap
	var v := Workshop.breakdown_value(hull)
	check(Workshop.breakdown(hull) == "", "Workshop breaks the hull down")
	check(GameState.scrap == s0 + v, "Scrap paid as before (+%d)" % v)
	check(Salvage.count("piston_rods") == 4 and Workshop.last_salvage == {"piston_rods": 4}, "and +4 Piston Rods on top")
	s0 = GameState.scrap
	check(Workshop.breakdown(plain) == "" and Salvage.count("piston_rods") == 4, "no-family break down adds no salvage")

	# --------------------------------------------------------------- recycler
	HomeBase.debug_unlock_all()
	var laser := GameState.add_part("ion_laser")
	var rr := HomeRecycler.recycle(laser)
	check(bool(rr["ok"]) and Salvage.count("ion_coil") == 2, "Recycler pays 2 Ion Coils for a Standard Ion Laser")
	check(String(rr["msg"]).contains("Ion Coil"), "recycler message names the salvage: %s" % rr["msg"])
	var l2 := GameState.add_part("ion_laser")
	var l3 := GameState.add_part("ion_laser")
	var many := HomeRecycler.recycle_many([l2, l3])
	check(int(many["n"]) == 2 and (many["salvage"] as Dictionary) == {"ion_coil": 4} and Salvage.count("ion_coil") == 6, "bulk recycle sums salvage (+4 Ion Coil)")

	# ---------------------------------------------------------------- recipes
	var rid := "sr_brawler_hull"
	GameState.scrap = 0
	check(Salvage.craft_block(rid).contains("short"), "can't build with 4/5 Piston Rods and no Scrap: %s" % Salvage.craft_block(rid))
	check(Salvage.craft(rid) != "" and GameState.owned("brawler_hull") == 0, "failed craft builds nothing")
	LootVault.add_item("piston_rods", 1)
	GameState.scrap = 100
	check(Salvage.craft_block(rid) == "", "5 Piston Rods + 100 Scrap: buildable")
	check(Salvage.craft(rid) == "", "craft succeeds")
	check(GameState.owned("brawler_hull") == 1 and Salvage.count("piston_rods") == 0 and GameState.scrap == 40, "craft adds a Brawler Hull, spends 5 rods and 60 Scrap")
	check(not LootVault.items.has("piston_rods"), "spent salvage leaves no zero entry")

	# ----------------------------------------------------------- can't sell
	check(not bool(LootVault.sell_item("ion_coil", 1)["ok"]) and Salvage.count("ion_coil") == 6, "salvage can't be sold for Credits")

	# --------------------------------------------------------- workshop UI
	var ws: TabContainer = WorkshopPanel.new()
	add_child(ws)
	await frames(2)
	ws.show_tab("salvage")
	await frames(2)
	var chips := ws.find_children("Salvage_*", "", true, false)
	check(chips.size() == 8, "Salvage tab shows a chip per salvage type (%d)" % chips.size())
	var rows := ws.find_children("Recipe_*", "", true, false)
	check(rows.size() == Salvage.recipes().size(), "Salvage tab lists every recipe (%d)" % rows.size())
	LootVault.add_item("ion_coil", 2)
	GameState.scrap = 500
	ws.refresh()
	check(ws.get_tab_title(ws.current_tab).contains("(1)"), "tab title counts buildable recipes: %s" % ws.get_tab_title(ws.current_tab))
	var got := [false, ""]
	ws.action_done.connect(func(m: String, ok: bool) -> void: got[0] = ok; got[1] = m)
	check(ws.craft_salvage("sr_ion_lattice") == "" and GameState.owned("ion_lattice") == 1 and Salvage.count("ion_coil") == 0, "Build from the tab: Ion Lattice from 8 Ion Coils")
	check(bool(got[0]) and String(got[1]).contains("Ion Lattice"), "tab reports the build: %s" % got[1])
	var spare := GameState.add_part("ion_laser")
	ws.show_tab("breakdown")
	await frames(1)
	var found := false
	for l in ws.find_children("*", "Label", true, false):
		if (l as Label).text.contains("+2 Ion Coil"):
			found = true
	check(found, "Break down row shows the salvage it pays (+2 Ion Coil)")
	ws.breakdown_part(spare, true)
	check(String(got[1]).contains("Ion Coil"), "break-down message names the salvage: %s" % got[1])
	ws.queue_free()

	# ------------------------------------------------------------ 3D models
	var root := Node3D.new()
	add_child(root)
	for sid in Salvage.ids():
		var holder := ItemModels.build(root, "item", sid, 0.9)
		check(holder.find_children("*", "MeshInstance3D", true, false).size() >= 4, "%s has its own detailed stash model" % sid)
	root.queue_free()
	check(InvItems.stack_size("ion_coil") == 10, "salvage stacks 10 per stash cell")

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
