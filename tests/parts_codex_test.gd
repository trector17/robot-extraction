extends Node
## C92 (improvements H36): parts codex at the Intel Table. Discovery is
## recorded when a part is first looted (cargo) or owned (stash), "found"
## counts field pickups once per copy, the codex survives save/load (old
## saves seed it from the stash), the drop sources come from the data, and
## the holo display beside the Intel Table shows real models for found
## parts and silhouettes for the rest.
## Run headless:  godot --headless --path . res://tests/parts_codex_test.tscn

const HubScript := preload("res://scripts/hub/hub.gd")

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


func _src_text(id: String, kind: String) -> String:
	for s in PartCodex.sources(id):
		if String(s["kind"]) == kind:
			return String(s["text"])
	return ""


func _first(pred: Callable) -> String:
	for id in PartCodex.catalog():
		if pred.call(id):
			return id
	return ""


func _run() -> void:
	print("== Parts codex test (C92) ==")
	GameState.save_path = "user://parts_codex_test_save.json"
	HubState.save_path = "user://parts_codex_test_hub.json"
	LootVault.save_path = "user://parts_codex_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()

	# 1. Catalog + starters.
	var all := PartCodex.catalog()
	var companion := 0
	for id in PartDB.parts:
		if bool((PartDB.parts[id] as Dictionary).get("companion_only", false)):
			companion += 1
	check(all.size() == PartDB.parts.size() - companion and all.size() > 100, "the codex lists every fittable part (%d, companion-only left out)" % all.size())
	var starter := String(PartDB.starter_loadout["chassis"])
	check(PartCodex.is_discovered(starter) and not PartCodex.is_new(starter), "a new pilot's starter parts are discovered, without a NEW badge")
	var pr := PartCodex.progress()
	check(pr.y == all.size() and pr.x >= 5 and pr.x < pr.y, "progress counts discovered / total (%d / %d)" % [pr.x, pr.y])

	# 2. Looting in the field.
	var leg := _first(func(id: String) -> bool: return not PartCodex.is_discovered(id) and Loot.part_tier(id) == PartDB.TIER_LEGENDARY)
	check(leg != "", "found an undiscovered Legendary part to loot (%s)" % leg)
	var player := PlayerRobot.new()
	player.setup(PartDB.starter_loadout, "player")
	add_child(player)
	player.set_physics_process(false)
	player.controls_enabled = false
	var inst := LootInteract.plain_instance(leg)
	check(player.add_cargo(leg, inst), "the part goes into the cargo bag")
	check(PartCodex.is_discovered(leg) and PartCodex.times_found(leg) == 1 and PartCodex.is_new(leg), "first pickup discovers it, counts 1 and marks it NEW")
	PartCodex.note_looted(leg, String(inst["uid"]))
	check(PartCodex.times_found(leg) == 1, "the same copy (same loot uid) doesn't count twice")
	player.add_cargo(leg, LootInteract.plain_instance(leg))
	check(PartCodex.times_found(leg) == 2, "a second copy counts again (found 2)")
	GameState.add_part(leg)
	check(PartCodex.times_found(leg) == 2, "banking it in the stash doesn't add to the found count")
	await _test_holds_and_drops(player)
	player.queue_free()

	# 3. Owning a part (vendor / fabricator / crate) discovers it.
	var bought := _first(func(id: String) -> bool: return not PartCodex.is_discovered(id) and Loot.part_tier(id) == 2)
	GameState.add_part(bought)
	check(PartCodex.is_discovered(bought) and PartCodex.times_found(bought) == 1 and PartCodex.is_new(bought), "adding a part to the stash discovers it (%s)" % bought)

	# 4. Save / load, and old saves.
	GameState.save_game()
	PartCodex.reset()
	GameState.load_game()
	check(PartCodex.times_found(leg) == 2 and PartCodex.is_new(leg) and PartCodex.is_discovered(bought), "the codex survives save + load (counts and NEW flags)")
	var f := FileAccess.open(GameState.save_path, FileAccess.READ)
	var d: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	d.erase("codex")
	var w := FileAccess.open(GameState.save_path, FileAccess.WRITE)
	w.store_string(JSON.stringify(d))
	w.close()
	GameState.load_game()
	check(PartCodex.is_discovered(leg) and PartCodex.is_discovered(bought) and PartCodex.is_discovered(starter), "an old save (no codex) counts every stash part as discovered")
	check(not PartCodex.is_new(leg), "seeded parts get no NEW badge")
	GameState.new_game()
	check(not PartCodex.is_discovered(leg), "a new pilot starts with a fresh codex")

	# 5. Where it drops (from the data).
	var boss_part := _first(func(id: String) -> bool: return String(PartDB.get_part(id).get("boss_drop", "")) == "slag_titan")
	check(_src_text(boss_part, "boss").contains("Slag Titan") and _src_text(boss_part, "loot") == "", "a boss signature part names its boss and isn't yard loot (%s)" % boss_part)
	check(_src_text("scrap_rifle", "enemy").contains("Scav"), "a part on an enemy loadout says who to strip it from")
	var t4 := _first(func(id: String) -> bool: return PartCodex.lootable(id) and Loot.part_tier(id) == PartDB.TIER_LEGENDARY)
	var lt := _src_text(t4, "loot")
	check(lt.contains("Crucible") and not lt.contains("Rustfield"), "a Legendary drops only where the loot cap reaches tier 5: %s" % lt)
	var t2 := _first(func(id: String) -> bool: return PartCodex.lootable(id) and Loot.part_tier(id) == 2)
	check(_src_text(t2, "loot").contains("Rustfield: Outer Yard + Red Yard"), "a Standard part drops in both Rustfield zones")
	var t5 := _first(func(id: String) -> bool: return PartCodex.lootable(id) and Loot.part_tier(id) == PartDB.TIER_MYSTIC)
	check(t5 == "" or _src_text(t5, "crate").contains("Null Crate"), "a Mystic part names the locked crates that roll it")
	var fab := _first(func(id: String) -> bool: return int(PartDB.get_part(id).get("fab_cost", 0)) > 0)
	check(_src_text(fab, "fab").contains("Fabricator"), "fabricable parts list the Fabricator")
	check(_src_text(String(PartDB.junkyard_loadout["chassis"]), "starter").contains("Junkyard"), "junk parts come from the junkyard rig")

	# 6. The holo codex at the Intel Table.
	HomeBase.debug_unlock_all()
	var found_w := PartCodex.catalog("weapon")
	PartCodex.note_looted(found_w[0])
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(20)
	var tables := hub.find_children("*", "HomeIntelTable", true, false)
	check(tables.size() == 1, "the hub has the Intel Table")
	if tables.is_empty():
		_finish()
		return
	var t: HomeIntelTable = tables[0]
	var c := t.codex
	check(c != null and c.is_inside_tree() and c.find_children("*", "HubInteractable", true, false).size() == 1, "the parts codex projector stands at the Intel Table with its own E prompt")
	check(c.global_position.distance_to(t.global_position) < 3.0, "it stands next to the table")
	c.set_tab("weapon")
	await _frames(2)
	check(c.page_count() == ceili(found_w.size() / 15.0) and c.tiles.size() == mini(15, found_w.size()), "weapons tab: %d tiles on page 1 of %d" % [c.tiles.size(), c.page_count()])
	var known_tile: Dictionary = c.tiles[0]
	var unknown_tile: Dictionary = {}
	for tl in c.tiles:
		if not PartCodex.is_discovered(String(tl["id"])):
			unknown_tile = tl
			break
	check(not unknown_tile.is_empty(), "the page has an undiscovered part")
	var sil := func(root: Node) -> bool:
		var meshes := root.find_children("*", "MeshInstance3D", true, false).filter(func(m: Node) -> bool: return m.get_parent() != root and not m.is_queued_for_deletion())
		return not meshes.is_empty() and meshes.all(func(m: MeshInstance3D) -> bool: return m.material_override == c._sil_mat)
	check(not sil.call(known_tile["root"]), "a discovered tile shows the real 3D model")
	check(sil.call(unknown_tile["root"]), "an undiscovered tile shows a silhouette")
	var ulabels: Array = (unknown_tile["root"] as Node).find_children("*", "Label3D", true, false).map(func(l: Label3D) -> String: return l.text)
	check(ulabels.has("? ? ?") and not ulabels.has(PartDB.part_name(String(unknown_tile["id"])).to_upper()), "an undiscovered tile hides the name")
	check((known_tile["root"] as Node).get_node_or_null("NewBadge") != null, "a newly found part's tile has a NEW badge")
	(known_tile["click"] as HubClickable).click()
	var nb := (known_tile["root"] as Node).get_node_or_null("NewBadge")
	check(nb == null or nb.is_queued_for_deletion(), "clicking it takes the NEW badge off")
	check(c.selector.visible and c.selector.position.is_equal_approx((known_tile["root"] as Node3D).position), "the selection outline moves to the clicked tile")
	await _frames(2)
	var txt := c.detail_text()
	check(txt.contains(PartDB.part_name(found_w[0]).to_upper()) and txt.contains("FOUND 1 TIME") and txt.contains("WHERE IT DROPS") and txt.contains("DMG"), "clicking a found part shows name, found count, stats and drops")
	check(not PartCodex.is_new(found_w[0]), "viewing a NEW part clears its badge")
	(unknown_tile["click"] as HubClickable).click()
	await _frames(2)
	txt = c.detail_text()
	check(txt.contains("UNKNOWN PART") and txt.contains("NOT FOUND YET") and not txt.contains(PartDB.part_name(String(unknown_tile["id"])).to_upper()) and txt.contains("WHERE IT DROPS"),
		"an undiscovered part hides its name and stats but still says where it drops")
	check(c.hero != null and sil.call(c.hero), "the detail model of an undiscovered part is a silhouette too")
	var first_id := String(c.tiles[0]["id"])
	c.next_click.click()
	await _frames(2)
	check(c.page == 1 and String(c.tiles[0]["id"]) != first_id, "the page arrow turns the page")
	(c.tab_clicks["chip"] as HubClickable).click()
	await _frames(2)
	check(c.tab == "chip" and c.page == 0 and PartDB.get_part(String(c.tiles[0]["id"])).get("slot") == "chip", "clicking a tab switches the part type")
	c.start()
	await _frames(2)
	check(hub.is_focused() and hub.focus_owner == c, "E at the codex focuses the camera on the holo panel")
	hub.end_focus(0.0)
	_finish()


## Review fixes: loot that skips the bag (straight into a chassis hold) is
## still recorded, and dropping a plain part then picking it up again isn't a
## new find.
func _test_holds_and_drops(player: PlayerRobot) -> void:
	var undiscovered := func(tier: int) -> String:
		return _first(func(id: String) -> bool: return not PartCodex.is_discovered(id) and Loot.part_tier(id) == tier \
			and not (String(PartDB.get_part(id).get("slot", "")) in ["chassis", "legs"]) and InvItems.part_size(id) == Vector2i.ONE)
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	player.cargo_layout.clear()
	check(player.add_cargo("siege_body"), "a chassis with a hold in the bag")
	var body: Dictionary = player.cargo_instances[-1]
	# Container -> hold (take_into).
	var a: String = undiscovered.call(2)
	var box := LootContainer.create("crate")
	box.prefill([{"kind": "part", "instance": LootInteract.plain_instance(a)}])
	add_child(box)
	box.global_position = player.global_position
	box.is_searched = true
	var ls := LootScreen.new().setup(player, box)
	add_child(ls)
	await _frames(2)
	ls.reveal_all()  # items start unidentified; skip the search here
	var key := String(ls.source_entries()[0]["key"])
	check(ls.take_into(key, body) == "" and Holds.count(body) == 1, "a container part goes straight into the chassis hold (%s)" % a)
	check(PartCodex.is_discovered(a) and PartCodex.times_found(a) == 1, "looting straight into a hold discovers it")
	ls.close()
	ls.queue_free()
	box.queue_free()
	# Hold -> bag (hold_to_bag) doesn't count the same copy again.
	var hk := String(Holds.entries(body)[0]["key"])
	check(CargoOps.hold_to_bag(player, body, hk) == "" and PartCodex.times_found(a) == 1, "moving it from the hold to the bag doesn't count it twice")
	# A part already inside a looted chassis's hold counts when taken out.
	var b: String = undiscovered.call(3)
	Holds.put(body, {"kind": "part", "id": b, "ref": LootInteract.plain_instance(b), "size": InvItems.part_size(b)})
	check(CargoOps.hold_to_bag(player, body, String(Holds.entries(body)[0]["key"])) == "" and PartCodex.times_found(b) == 1, "a part carried out of a looted chassis's hold is discovered (%s)" % b)
	# Wreck strip -> hold (_finish_strip).
	var c: String = undiscovered.call(1)
	var wreck := Robot.new()
	wreck.setup(PartDB.starter_loadout, "enemy")
	add_child(wreck)
	wreck.global_position = player.global_position
	wreck.set_physics_process(false)
	wreck.salvage = [{"slot": String(PartDB.get_part(c).get("slot", "")), "id": c}]
	var wl := LootScreen.new().setup(player, wreck)
	add_child(wl)
	await _frames(2)
	wl.reveal_all()  # items start unidentified; skip the search here
	# Parts come off a wreck at once (no strip timer, Tyler 12/16).
	check(wl.take_into(String(wl.source_entries()[0]["key"]), body) == "", "stripping a wreck part into the hold works")
	await _frames(3)
	check(wreck.salvage.is_empty() and PartCodex.is_discovered(c) and PartCodex.times_found(c) == 1, "a part stripped straight into a hold is discovered (%s)" % c)
	wl.close()
	wl.queue_free()
	wreck.queue_free()
	# Drop a plain part and pick it up again: still found once.
	var spawned: Array = []
	var gs := GDScript.new()
	gs.source_code = "extends Node\nvar run_over := false\nvar got: Array = []\nfunc spawn_part_pickup(id: String, _pos: Vector3, inst: Dictionary = {}) -> void:\n\tgot.append([id, inst])\n"
	gs.reload()
	var yard := Node.new()
	yard.set_script(gs)
	add_child(yard)
	yard.add_to_group("yard")
	var d: String = undiscovered.call(2)
	player.add_cargo(d)
	check(PartCodex.times_found(d) == 1, "a plain part found once (%s)" % d)
	var dk := ""
	for e in player.cargo_entries():
		if String(e["id"]) == d:
			dk = String(e["key"])
	CargoOps.drop(player, dk)
	spawned = yard.get("got")
	check(spawned.size() == 1, "dropping it leaves a pickup")
	if spawned.size() == 1:
		player.add_cargo(d, spawned[0][1])
		check(PartCodex.times_found(d) == 1, "picking the dropped plain part up again doesn't count a new find")
		var hi: int = player.cargo_instances.size() - 1
		check(bool((player.cargo_instances[hi] as Dictionary).get("plain", false)), "the re-picked part is still plain (stash rolls its condition)")
	yard.queue_free()
	await _frames(1)


func _finish() -> void:
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
