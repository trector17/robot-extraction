extends Node
## C86 perk keystones, extra ranks and per-bay perk loadouts:
## - one keystone per branch at the foot of the tree (row 4), with a drawback,
##   locked behind the branch capstone + branch points, only one at a time;
## - its bonus AND drawback reach Perks (e.g. Bulwark Core slows the dash);
## - the extra ranks in data/progression.json are buyable;
## - Progression.apply_perk_set re-links a saved set (dropping what no longer
##   fits), Customize loadouts / Robot Storage bays remember their perk set
##   and MAKE ACTIVE / Load re-link it; an empty set leaves the link alone;
## - the Neural Link tree lays out 5 rows with no overlapping nodes.
## Uses separate save files.
##
## Run headless:  godot --headless --path . res://tests/perk_keystone_test.tscn

const LoadoutPanelScript := preload("res://scripts/garage/loadout_panel.gd")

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


func _level(lv: int) -> void:
	Progression.xp = Progression.xp_for_level(lv)


## Buys `id` (and nothing else) until it reaches `r`.
func _buy_to(id: String, r: int) -> void:
	while Progression.rank(id) < r:
		var err := Progression.buy_perk(id)
		if err != "":
			printerr("    could not buy %s: %s" % [id, err])
			return


func _max_branch(branch: String) -> void:
	var progress := true
	while progress:
		progress = false
		for d in Progression.perk_defs():
			var id := String(d["id"])
			if String(d["branch"]) == branch and not Progression.is_keystone(id) and Progression.can_buy(id) == "":
				Progression.buy_perk(id)
				progress = true


func _run() -> void:
	print("== C86 perk keystone / bay perk test ==")
	GameState.save_path = "user://c86_test_save.json"
	HubState.save_path = "user://c86_test_hub.json"
	LootVault.save_path = "user://c86_test_loot.json"
	var cust_path0 := Customize.save_path
	Customize.save_path = "user://c86_test_custom.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	Progression.toasts_enabled = false
	Progression.reset()

	_test_data()
	_test_keystone_rules()
	_test_perk_sets()
	_test_bays()
	await _test_loadout_panel()
	await _test_tree_layout()

	Progression.reset()
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	for p in ["user://c86_test_save.json", "user://c86_test_hub.json", "user://c86_test_loot.json", "user://c86_test_custom.json"]:
		SafeSave.remove_all(p)
	Customize.save_path = cust_path0
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_data() -> void:
	print("-- data: keystones and extra ranks")
	var ks := {}
	for d in Progression.perk_defs():
		if bool(d.get("keystone", false)):
			ks[String(d["branch"])] = String(d["id"])
			check(int((d["pos"] as Array)[1]) == 4 and int(d.get("ranks", 0)) == 1, "%s sits on row 4 with one rank" % d["id"])
			check(String(d.get("drawback", "")) != "", "%s lists its drawback" % d["id"])
			var plus := false
			var minus := false
			for k in (d["effects"] as Dictionary):
				var v := float(d["effects"][k])
				# Lower is better for damage taken / heat / cooldown / time / noise keys.
				var lower_better := String(k) in ["part_damage_taken", "heat_generation", "overheat_shutdown", "dash_cooldown", "extract_time", "loot_noise", "vent_exposure", "wear", "gate_scan"]
				if (v < 0.0) == lower_better:
					plus = true
				else:
					minus = true
			check(plus and minus, "%s has both a bonus and a drawback effect" % d["id"])
	check(ks.size() == 3, "one keystone per branch (%s)" % str(ks))
	var total := 0
	for d in Progression.perk_defs():
		total += int(d.get("ranks", 1))
	check(total >= 49, "the tree holds %d ranks (was 37 before C86)" % total)
	check(int(Progression.perk_def("overclocked_trigger")["ranks"]) == 4 and int(Progression.perk_def("quick_hands")["ranks"]) == 4, "Overclocked Trigger and Quick Hands go to rank 4")
	check(Progression.perk_effect_text("overclocked_trigger", 4) == "Weapons deal 16% more damage.", "rank 4 text: %s" % Progression.perk_effect_text("overclocked_trigger", 4))


func _test_keystone_rules() -> void:
	print("-- keystone rules")
	Progression.reset()
	_level(30)
	var dash0 := Perks.mult("dash_cooldown")
	check(Progression.can_buy("bulwark_core").begins_with("Needs"), "keystone locked before the capstone: %s" % Progression.can_buy("bulwark_core"))
	_buy_to("reinforced_frame", 1)
	_buy_to("quick_thrusters", 1)
	_buy_to("extract_protocol", 1)
	_buy_to("field_patch", 3)
	_buy_to("last_stand", 1)
	check(Progression.branch_points("frame") == 7 and Progression.can_buy("bulwark_core").contains("10 points"), "capstone alone isn't enough: %s" % Progression.can_buy("bulwark_core"))
	_buy_to("wear_guard", 3)
	dash0 = Perks.mult("dash_cooldown")
	var dmg0 := Perks.mult("part_damage_taken")
	check(Progression.buy_perk("bulwark_core") == "" and Progression.rank("bulwark_core") == 1, "Bulwark Core links with the capstone and 10 branch points")
	check(Array(Progression.keystones_linked()) == ["bulwark_core"], "keystones_linked lists it")
	check(Perks.mult("dash_cooldown") > dash0 * 1.5, "drawback reaches Perks: dash cooldown x%.2f -> x%.2f" % [dash0, Perks.mult("dash_cooldown")])
	check(Perks.mult("part_damage_taken") < dmg0 - 0.14, "bonus reaches Perks: damage taken x%.2f -> x%.2f" % [dmg0, Perks.mult("part_damage_taken")])
	_max_branch("weapons")
	check(Progression.missing_requirements("overdrive_link") == "", "Overdrive Link's requirements are met")
	var err := Progression.can_buy("overdrive_link")
	check(err.contains("Only 1 keystone") and err.contains("Bulwark Core"), "a second keystone is refused: %s" % err)
	check(Progression.buy_perk("overdrive_link") != "" and Progression.rank("overdrive_link") == 0, "buy_perk refuses it too")
	HubState.credits = 100000
	check(Progression.respec() == "", "respec")
	_max_branch("weapons")
	check(Progression.buy_perk("overdrive_link") == "", "after a respec another keystone can link")
	var heat := Perks.mult("heat_generation")
	check(heat > 1.0, "Overdrive Link's heat drawback outweighs Thermal Baffles (heat x%.2f)" % heat)
	Progression.reset()


func _test_perk_sets() -> void:
	print("-- perk sets")
	Progression.reset()
	_level(20)
	_max_branch("scav")
	var a := Progression.perk_snapshot()
	check(not a.is_empty() and Progression.same_perk_set(a, Progression.perks), "snapshot equals the live link")
	check(Progression.perk_set_summary(a).begins_with("%d perk pts" % Progression.points_spent()), "summary: %s" % Progression.perk_set_summary(a))
	HubState.credits = 100000
	Progression.respec()
	_buy_to("heat_sinks", 3)
	var b := Progression.perk_snapshot()
	var r := Progression.apply_perk_set(a)
	check(bool(r["ok"]) and bool(r["changed"]) and Progression.same_perk_set(a, Progression.perks), "apply_perk_set re-links a saved set exactly")
	check((r["dropped"] as Array).is_empty() and int(r["cost"]) == 0, "nothing dropped, free re-link by default")
	var r2 := Progression.apply_perk_set(a)
	check(bool(r2["ok"]) and not bool(r2["changed"]), "re-linking the same set is a no-op")
	Progression.apply_perk_set(b)
	check(Progression.same_perk_set(b, Progression.perks), "and back again")
	# A set saved at a higher level: ranks that no longer fit are dropped.
	_level(5)
	var r3 := Progression.apply_perk_set(a)
	check(Progression.points_spent() == 4 and (r3["dropped"] as Array).size() > 0 and String(r3["msg"]).contains("Couldn't fit"), "a lower-level pilot keeps what fits (%d pts) and is told the rest: %s" % [Progression.points_spent(), r3["msg"]])
	check(Progression.missing_requirements("cargo_lattice") == "" or Progression.rank("cargo_lattice") == 0, "re-linked ranks still follow prerequisites")
	# Unknown perks in an old set are ignored.
	_level(20)
	var r4 := Progression.apply_perk_set({"nope": 3, "heat_sinks": 1})
	check(Progression.rank("heat_sinks") == 1 and not Progression.perks.has("nope") and (r4["dropped"] as Array).is_empty(), "unknown perks are ignored")
	Progression.reset()


func _test_bays() -> void:
	print("-- Robot Storage bays remember perk sets")
	Progression.reset()
	_level(20)
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	HomeBase.state()["unlocked"] = true
	(HomeBase.state()["stations"] as Dictionary)["storage"] = 1
	check(HomeStorage.bay_count() >= 2, "storage has %d bays" % HomeStorage.bay_count())
	# Bay 0: stored before any perk was bought -> empty set.
	check(bool(HomeStorage.store(0)["ok"]), "store bay 1")
	_max_branch("frame")
	Progression.buy_perk("bulwark_core")
	var frame_set := Progression.perk_snapshot()
	check(bool(HomeStorage.store(1)["ok"]) and Progression.same_perk_set(Customize.get_loadout(1).get("perks", {}), frame_set), "bay 2 stores the frame set with its keystone")
	check(Progression.perk_set_summary(Customize.get_loadout(1)["perks"]).contains("KEYSTONE Bulwark Core"), "bay summary names the keystone")
	# Storing bay 2 moved the shared parts out of bay 1 (a part belongs to one
	# stored robot, Tyler 12/17): give bay 1 back a perk-less copy of the build.
	var plain := (Customize.get_loadout(1) as Dictionary).duplicate(true)
	plain.erase("perks")
	Customize.loadouts[0] = plain
	HubState.credits = 100000
	Progression.respec()
	_max_branch("weapons")
	var weap_set := Progression.perk_snapshot()
	var r := HomeStorage.activate(1)
	check(bool(r["ok"]) and Progression.same_perk_set(Progression.perks, frame_set), "MAKE ACTIVE on bay 2 re-links its frame perks")
	check(String(r["msg"]).contains("Neural Link re-linked") and String(r["msg"]).contains("Bulwark Core"), "and says so: %s" % r["msg"])
	var r0 := HomeStorage.activate(0)
	check(bool(r0["ok"]) and Progression.same_perk_set(Progression.perks, frame_set) and not String(r0["msg"]).contains("re-linked"), "a bay stored with no perks leaves the link alone")
	# Paths that skip perks.
	Progression.apply_perk_set(weap_set)
	Customize.apply_loadout(1, true, false, false)
	check(Progression.same_perk_set(Progression.perks, weap_set), "apply_loadout(with_perks = false) keeps the link")
	# Saves keep the set.
	Customize.save_custom()
	Customize.loadouts = []
	Customize.load_custom()
	check(Progression.same_perk_set(Customize.get_loadout(1).get("perks", {}), frame_set), "the bay's perk set survives a save/load")
	Progression.reset()


func _test_loadout_panel() -> void:
	print("-- garage loadout panel")
	Progression.reset()
	_level(20)
	_max_branch("scav")
	Progression.buy_perk("pack_rat")
	var scav := Progression.perk_snapshot()
	var panel: Node = LoadoutPanelScript.new()
	add_child(panel)
	await _frames(2)
	panel.save_slot(2)
	check(String(panel._summary(Customize.get_loadout(2))).contains("Perks: ") and String(panel._summary(Customize.get_loadout(2))).contains("Pack Rat"), "slot tooltip lists the perk set")
	HubState.credits = 100000
	Progression.respec()
	var msgs: Array = []
	panel.applied.connect(func(m: String, _ok: bool) -> void: msgs.append(m))
	panel.load_slot(2)
	check(Progression.same_perk_set(Progression.perks, scav) and msgs.size() == 1 and String(msgs[0]).contains("re-linked"), "Load re-links the slot's perks: %s" % str(msgs))
	panel.queue_free()
	await _frames(2)
	Progression.reset()


func _test_tree_layout() -> void:
	print("-- Neural Link tree layout")
	Progression.reset()
	_level(30)
	_max_branch("frame")
	Progression.buy_perk("bulwark_core")
	check(PerkTreeView.rows() == 5, "tree has 5 rows")
	var tv := PerkTreeView.new()
	tv.size = Vector2(1100, 640)
	add_child(tv)
	await _frames(3)
	var bad: Array = []
	var ids: Array = tv.nodes.keys()
	for i in ids.size():
		var ra: Rect2 = tv.node_rect(String(ids[i]))
		if ra.position.y < PerkTreeView.HEADER_H - 1 or ra.end.y > tv.size.y + 0.5 or ra.position.x < 0 or ra.end.x > tv.size.x:
			bad.append(ids[i])
		for j in range(i + 1, ids.size()):
			if ra.intersects(tv.node_rect(String(ids[j]))):
				bad.append("%s/%s" % [ids[i], ids[j]])
	check(bad.is_empty(), "every node inside the tree with no overlaps (%s)" % str(bad))
	var kn: Variant = tv.nodes.get("bulwark_core")
	check(kn != null and (kn as PerkTreeView.PerkNode).keystone and (kn as PerkTreeView.PerkNode).state == "maxed" and String((kn as Button).text).begins_with("KEYSTONE"), "Bulwark Core node reads KEYSTONE and shows linked")
	check(String((tv.nodes["overdrive_link"] as Control).tooltip_text).contains("Drawback:"), "keystone tooltip lists the drawback")
	tv.queue_free()
	await _frames(2)
	Progression.reset()
