extends Node
## Grid inventory + attachments test: the GridBag model, footprints,
## attachment sockets and stats, stash save/load, the robot's cargo grid in
## a real yard (stacking, overflow, drops, mounting mods mid-run, run end
## banking and loss), and both inventory screens (mid-run and garage).
##
## Run headless:  godot --headless --path . res://tests/inventory_test.tscn
## Uses separate save files, so your real saves are untouched.

const YardScript := preload("res://scripts/yard/yard.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")
const InputSetup := preload("res://scripts/input/input_setup.gd")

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
		await get_tree().physics_frame


func _run() -> void:
	print("== Inventory test ==")
	GameState.save_path = "user://inventory_test_save.json"
	LootVault.save_path = "user://inventory_test_loot.json"
	GameState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	_test_grid_bag()
	_test_footprints()
	_test_attachments()
	_test_stash_saves()
	_test_loot_hooks()
	_test_input()
	await _test_run()
	await _test_garage_screen()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------------ model
func _test_grid_bag() -> void:
	var bag := GridBag.new(4, 3)
	check(bag.add("a", Vector2i(2, 2)), "2x2 item auto-placed")
	check(bag.rect_of("a") == Rect2i(0, 0, 2, 2), "placed at the top-left")
	check(not bag.can_place(Vector2i(1, 1), 1, 1, false), "occupied cell is blocked")
	check(not bag.can_place(Vector2i(1, 2), 3, 2, false), "out of bounds is blocked")
	check(bag.can_place(Vector2i(1, 2), 2, 2, true), "rotated 1x2 fits along the bottom row")
	check(bag.add("b", Vector2i(1, 3)), "1x3 item placed (column 2)")
	check(bag.key_at(Vector2i(2, 2)) == "b", "key_at finds the item covering a cell")
	check(bag.place("a", 0, 1, false) and bag.rect_of("a").position == Vector2i(0, 1), "an item can move onto its own old cells")
	check(not bag.place("a", 1, 1, false), "move into another item is refused")
	bag.remove("b")
	check(bag.key_at(Vector2i(2, 0)) == "", "removed item frees its cells")
	var saved := {"x": [3, 0, false]}
	var built := GridBag.build(4, 2, [{"key": "x", "size": Vector2i(1, 2)}, {"key": "y", "size": Vector2i(2, 2)}, {"key": "z", "size": Vector2i(2, 2)}, {"key": "w", "size": Vector2i(2, 2)}], saved)
	check(built.rect_of("x").position == Vector2i(3, 0), "build keeps saved positions")
	check(built.overflow.size() == 2, "build lists items that don't fit as overflow (%s)" % [built.overflow])
	var r := GridBag.new(3, 1)
	var spot := r.find_spot(Vector2i(1, 3))
	check(not spot.is_empty() and bool(spot["rot"]), "find_spot rotates a 1x3 to fit a 3x1 bag")
	check(r.layout_dict().is_empty() and r.total_cells() == 3, "layout dict + cell count")


func _test_footprints() -> void:
	check(InvItems.part_size("light_frame") == Vector2i(2, 2), "chassis is 2x2")
	check(InvItems.part_size("scrap_rifle") == Vector2i(1, 2), "light weapon is 1x2")
	var heavy := ""
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		if String(p.get("slot", "")) == "weapon" and float(p.get("weight", 0)) >= 15:
			heavy = String(id)
			break
	check(heavy != "" and InvItems.part_size(heavy) == Vector2i(2, 2), "heavy weapon (%s) is 2x2" % heavy)
	check(InvItems.part_size("battery_core") == Vector2i(2, 1), "core is 2x1")
	check(InvItems.attachment_size("flash_baffle") == Vector2i.ONE and InvItems.attachment_size("cargo_rack") == Vector2i(2, 1), "attachments are 1x1 (cargo rack 2x1)")
	check(InvItems.cargo_dims(6) == Vector2i(6, 2), "cargo 6 -> 6x2 grid")
	check(InvItems.cargo_dims(8) == Vector2i(6, 3), "cargo 8 -> 6x3 grid")
	check(InvItems.cargo_dims(16) == Vector2i(6, 6), "cargo 16 -> 6x6 grid")
	var stacks := InvItems.item_entries({"copper_coil": 7, "data_shard": 1})
	check(stacks.size() == 3 and int(stacks[0]["count"]) == 5 and int(stacks[1]["count"]) == 2, "valuables stack 5 per cell (%d entries)" % stacks.size())
	check(InvItems.item_cells_needed("copper_coil", 4, 1) == 0 and InvItems.item_cells_needed("copper_coil", 5, 1) == 1, "stack fills before a new cell is used")


func _test_attachments() -> void:
	Attachments.reload()
	check(Attachments.all_ids().size() >= 15, "attachment catalog loaded (%d)" % Attachments.all_ids().size())
	var bad: Array = []
	var sockets_all: Array = []
	for k in Attachments.data()["sockets"]:
		sockets_all.append_array(Attachments.data()["sockets"][k])
	for id in Attachments.all_ids():
		var info := Attachments.info(String(id))
		if not sockets_all.has(String(info.get("socket", ""))) or Attachments.describe(String(id)) == "":
			bad.append(id)
	check(bad.is_empty(), "every attachment has a real socket and stats %s" % [bad])
	check(Attachments.sockets_for("scrap_rifle") == ["muzzle", "optic", "feed"], "ranged weapon sockets")
	check(Attachments.sockets_for("buzz_saw") == ["edge", "grip"], "melee weapon sockets")
	check(Attachments.sockets_for("light_frame") == ["plating"], "chassis socket")
	var chip_id := ""
	for id in PartDB.parts:
		if String(PartDB.parts[id].get("slot", "")) == "chip":
			chip_id = String(id)
			break
	check(Attachments.sockets_for(chip_id).is_empty(), "AI chips take no mods")
	check(Attachments.fit_error("flash_baffle", "scrap_rifle", "muzzle") == "", "muzzle mod fits a gun's muzzle")
	check(Attachments.fit_error("flash_baffle", "buzz_saw", "muzzle") != "", "muzzle mod doesn't fit a saw")
	check(Attachments.fit_error("flash_baffle", "scrap_rifle", "optic") != "", "muzzle mod doesn't fit the optic socket")

	var inst := GameState.make_instance("scrap_rifle")
	var base := BuildStats.effective_part("scrap_rifle", inst)
	check(Attachments.mount(inst, "muzzle", Attachments.make("flash_baffle")) == "", "mount works")
	check(Attachments.mount(inst, "muzzle", Attachments.make("choke_collar")) != "", "a taken socket refuses a second mod")
	var modded := BuildStats.effective_part("scrap_rifle", inst)
	check(is_equal_approx(float(modded["spread"]), float(base["spread"]) * 0.8), "Flash Baffle: -20%% spread (%.2f -> %.2f)" % [float(base["spread"]), float(modded["spread"])])
	check(float(modded["heat"]) < float(base["heat"]), "Flash Baffle: less heat")
	check(String(Attachments.unmount(inst, "muzzle").get("id", "")) == "flash_baffle" and Attachments.mods_of(inst).is_empty(), "unmount returns the mod")

	var hull := GameState.make_instance("light_frame")
	Attachments.mount(hull, "plating", Attachments.make("cargo_rack"))
	var lo := {"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "scrap_rifle", "core": "battery_core"}
	var s0 := BuildStats.compute(lo, {})
	var s1 := BuildStats.compute(lo, {"chassis": hull})
	check(int(s1["cargo"]) == int(s0["cargo"]) + 2, "Cargo Rack: +2 cargo (%d -> %d)" % [int(s0["cargo"]), int(s1["cargo"])])
	check(float(s1["weight"]) == float(s0["weight"]) + 3.0, "Cargo Rack: +3 weight")


func _test_stash_saves() -> void:
	GameState.new_game()
	check(GameState.attachments.size() == 2, "new pilot gets 2 starter attachments")
	var baffle := ""
	var liner := ""
	for a in GameState.attachments:
		if String(a["id"]) == "flash_baffle":
			baffle = String(a["uid"])
		if String(a["id"]) == "spall_liner":
			liner = String(a["uid"])
	check(baffle.begins_with("a_") and liner.begins_with("a_"), "stash attachments get a_N uids")
	var rifle := String(GameState.equipped["weapon_l"])
	check(GameState.attach_mod(rifle, "optic", baffle) != "", "attach to the wrong socket is refused")
	check(GameState.attach_mod(rifle, "muzzle", baffle) == "", "attach Flash Baffle to the equipped rifle")
	check(GameState.attachments.size() == 1, "mounted mod left the loose stash")
	var spread0 := float(PartDB.get_part("scrap_rifle")["spread"])
	var st := GameState.compute_stats(GameState.loadout, GameState.equipped_instances())
	check(float(st["part_data"]["weapon_l"]["spread"]) < spread0, "build stats include the mounted mod")
	check(GameState.attach_mod(String(GameState.equipped["chassis"]), "plating", liner) == "", "attach Spall Liner to the chassis")

	# Save and load round trip
	GameState.save_game()
	GameState.load_game()
	var rinst := GameState.get_instance(rifle)
	check(String(Attachments.mods_of(rinst).get("muzzle", {}).get("id", "")) == "flash_baffle", "mounted mod survives save/load")
	check(GameState.attachments.is_empty(), "loose stash survives save/load (empty)")
	check(GameState.detach_mod(rifle, "muzzle") == "" and GameState.attachments.size() == 1, "detach puts it back in the stash")
	check(GameState.detach_mod(rifle, "muzzle") != "", "detach from an empty socket is refused")

	# remove_part returns mods unless the part is lost with them
	var spare := GameState.add_part("scrap_rifle")
	var a1 := GameState.add_attachment("steady_gyro")
	GameState.attach_mod(spare, "optic", a1)
	GameState.remove_part(spare)
	check(not GameState.get_attachment(a1).is_empty(), "selling / scrapping a part returns its mods to the stash")
	var spare2 := GameState.add_part("scrap_rifle")
	GameState.attach_mod(spare2, "optic", a1)
	var gone := GameState.remove_part(spare2, false)
	check(GameState.get_attachment(a1).is_empty() and not Attachments.mods_of(gone).is_empty(), "a lost part takes its mods with it")
	var scrap0 := GameState.scrap
	var a2 := GameState.add_attachment("fin_array")
	check(GameState.break_down_attachment(a2) == Attachments.scrap_value("fin_array") and GameState.scrap > scrap0, "scrap a spare attachment for Scrap")

	# Unsecured (found) mods are never written to the save file
	var eq_rifle := GameState.get_instance(String(GameState.equipped["weapon_l"]))
	Attachments.mount(eq_rifle, "feed", {"uid": "a_r_found", "id": "drum_feeder", "found": true})
	GameState.save_game()
	var fs := FileAccess.open(GameState.save_path, FileAccess.READ)
	var saved_txt := fs.get_as_text()
	fs.close()
	check(not saved_txt.contains("a_r_found") and Attachments.mods_of(eq_rifle).has("feed"), "a mid-run save skips unsecured mods (still mounted in memory)")
	Attachments.unmount(eq_rifle, "feed")

	# Red Yard fallback copy: its mods go back to the stash
	GameState.equip("weapon_l", "")
	var copy0: Dictionary = GameState.instances_of("scrap_rifle")[0]
	var a3 := GameState.add_attachment("ranging_lens")
	GameState.attach_mod(String(copy0["uid"]), "optic", a3)
	GameState.finish_run(false, [], 0, false, [{"slot": "weapon_l", "id": "scrap_rifle"}], "Red Yard")
	check(GameState.get_instance(String(copy0["uid"])).is_empty() and not GameState.get_attachment(a3).is_empty(), "Red Yard fallback copy is lost but its mods return to the stash")
	GameState.new_game()

	# Saves from before attachments existed get the starters
	var f := FileAccess.open(GameState.save_path, FileAccess.READ)
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	data.erase("attachments")
	data.erase("next_att_uid")
	var w := FileAccess.open(GameState.save_path, FileAccess.WRITE)
	w.store_string(JSON.stringify(data))
	w.close()
	GameState.load_game()
	var ids: Array = GameState.attachments.map(func(a: Dictionary) -> String: return String(a["id"]))
	check(ids.has("flash_baffle") and ids.has("spall_liner"), "older saves are granted the starter attachments")
	var uids := {}
	var dup := false
	for inst in GameState.inventory:
		for a in Attachments.mods_of(inst).values():
			dup = dup or uids.has(a["uid"])
			uids[a["uid"]] = true
	for a in GameState.attachments:
		dup = dup or uids.has(a["uid"])
		uids[a["uid"]] = true
	check(not dup, "attachment uids stay unique after migration")
	GameState.new_game()


func _test_loot_hooks() -> void:
	var with_att := 0
	var same_table := true
	for s in 60:
		var c := LootContainer.create("toolbox", "rustfield", "outer", 1000 + s)
		var drops := c.roll_contents()
		var rng := RandomNumberGenerator.new()
		rng.seed = 1000 + s
		var table := Loot.roll(c.table_id, rng, "rustfield", "outer")
		# The bonus attachment (if any) is appended after the table's own
		# drops; tables may also list mods themselves (data/loot/62_mods.json).
		var n_att := drops.size() - table.size()
		same_table = same_table and (n_att == 0 or n_att == 1)
		for i in mini(table.size(), drops.size()):
			same_table = same_table and String(drops[i]["kind"]) == String(table[i]["kind"])
		for i in range(table.size(), drops.size()):
			same_table = same_table and String(drops[i]["kind"]) == "attachment" and Attachments.exists(String(drops[i]["instance"]["id"]))
		with_att += 1 if n_att > 0 else 0
		c.free()
	check(with_att > 5 and with_att < 50, "toolboxes sometimes hold an attachment (%d / 60)" % with_att)
	check(same_table, "attachment rolls come after the loot table (table results unchanged)")
	var d := {"kind": "attachment", "instance": Attachments.make("hunter_optic")}
	check(Loot.describe_drop(d).contains("Hunter Optic"), "Loot.describe_drop names attachments")
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 7
	var tiers_red := 0
	var tiers_outer := 0
	for i in 300:
		tiers_red += Attachments.tier(Attachments.roll_id(rng2, "red"))
		tiers_outer += Attachments.tier(Attachments.roll_id(rng2, "outer"))
	check(tiers_red > tiers_outer, "Red Yard rolls better attachments than the Outer Yard")


func _test_input() -> void:
	check(InputMap.has_action("inventory"), "inventory action registered")
	check(InputSetup.has_gamepad_event("inventory"), "inventory has a gamepad button")


# ------------------------------------------------------------------ run
func _test_run() -> void:
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -60, 0)
	var player: PlayerRobot = yard.player
	check(player.cargo_grid_dims() == InvItems.cargo_dims(player.cargo_capacity), "cargo grid sized from the cargo stat (%s)" % [player.cargo_grid_dims()])

	# Parts fill the grid by footprint
	check(player.add_cargo("light_frame"), "a 2x2 chassis fits in the bag")
	var n := 1
	while not player.cargo_full() and n < 40:
		player.add_cargo("scrap_rifle")
		n += 1
	var bag := player.cargo_bag()
	check(n < 40 and player.cargo_full(), "bag fills up (%d items, %s)" % [n, player.cargo_cells_text()])
	check(bag.overflow.is_empty() and bag.items.size() == player.cargo_parts.size(), "every carried part has a grid spot")
	check(not player.add_cargo("scrap_rifle"), "add_cargo refuses when nothing fits")
	check(player.stowable_items("copper_coil", 3) == 0, "no room for valuables when the bag is full")

	# Overflow valuables stay in the container
	var box := LootContainer.create("box")
	box.prefill([{"kind": "item", "id": "copper_coil", "amount": 2}, {"kind": "attachment", "instance": Attachments.make("ranging_lens")}])
	yard.add_child(box)
	box.global_position = player.global_position + Vector3(2, 0, 0)
	player.loot_interact.take_from(box)
	check(box.contents.size() == 2 and LootVault.run_items.is_empty(), "valuables and mods that don't fit stay in the container")

	# Drop a rifle: it lands as a pickup, freeing cells
	var pick0 := get_tree().get_nodes_in_group("pickups").size()
	var rifle_key := ""
	for e in player.cargo_entries():
		if String(e["id"]) == "scrap_rifle":
			rifle_key = String(e["key"])
	check(CargoOps.drop(player, rifle_key) != "", "drop a rifle from the bag")
	await _frames(1)
	check(get_tree().get_nodes_in_group("pickups").size() == pick0 + 1, "dropped part is a ground pickup")
	player.loot_interact.take_from(box)
	check(int(LootVault.run_items.get("copper_coil", 0)) == 2, "freed cell takes the 2 coils as one stack")
	check(player.cargo_attachments.size() == 1 and bool(player.cargo_attachments[0].get("found", false)), "Ranging Lens stowed, marked found this run")
	check(not box.has_loot(), "container emptied once there was room")
	box.queue_free()

	# Move inside the grid
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	player.cargo_layout.clear()
	player.add_cargo("scrap_rifle")
	var key := String(player.cargo_entries()[0]["key"])
	var dims := player.cargo_grid_dims()
	check(CargoOps.move(player, key, Vector2i(dims.x - 2, dims.y - 1), true) == "", "move + rotate an item")
	check(player.cargo_bag().rect_of(key) == Rect2i(dims.x - 2, dims.y - 1, 2, 1), "saved spot and rotation are kept")
	check(CargoOps.move(player, key, Vector2i(dims.x - 1, dims.y - 1), true) != "", "moving off the edge is refused")

	# Mount the found Ranging Lens on the equipped rifle mid-run
	var lens_key := String(player.cargo_attachments[0]["uid"])
	var eq := GameState.equipped_instances()
	var range0 := float(player.weapon_data("weapon_l")["range"])
	check(CargoOps.mount_from_bag(player, lens_key, eq["weapon_l"], "optic", true) == "", "mount a bag mod on the equipped rifle")
	check(float(player.weapon_data("weapon_l")["range"]) > range0, "live weapon stats update (range %.0f -> %.0f)" % [range0, float(player.weapon_data("weapon_l")["range"])])
	check(player.cargo_attachments.is_empty(), "mod left the bag")
	# Starter Flash Baffle from the stash: mount in the garage before the run would be normal;
	# here mount a secured one directly to test the sever rule.
	var baffle := ""
	for a in GameState.attachments:
		if String(a["id"]) == "flash_baffle":
			baffle = String(a["uid"])
	GameState.attach_mod(String(GameState.equipped["weapon_l"]), "muzzle", baffle)
	# Unmount the secured baffle into the bag, then back on
	check(CargoOps.unmount_to_bag(player, eq["weapon_l"], "muzzle", true) == "", "take a mod off into the bag")
	check(player.cargo_attachments.size() == 1 and bool(player.cargo_attachments[0]["found"]), "taken-off mod is loose cargo now (lost on a sever)")
	CargoOps.mount_from_bag(player, String(player.cargo_attachments[0]["uid"]), eq["weapon_l"], "muzzle", true)

	# Cargo Lattice perk: unmounting checks the same (perk-boosted) capacity
	# as the live bag, so a bag filled into the perk's extra rows still works.
	var perks0: Dictionary = Progression.perks.duplicate()
	Progression.perks = {"cargo_lattice": 2}
	player.refresh_build_stats()
	check(Perks.cargo_bonus() > 0 and player.cargo_capacity == int(player.stats["cargo"]) + Perks.cargo_bonus(), "Cargo Lattice grows the live bag (%d cargo)" % player.cargo_capacity)
	var keep_parts := player.cargo_parts.duplicate()
	var keep_insts := player.cargo_instances.duplicate(true)
	var keep_layout := player.cargo_layout.duplicate(true)
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	player.cargo_layout.clear()
	var fill := 0
	while player.add_cargo("scrap_rifle") and fill < 60:
		fill += 1
	var last_key := String(player.cargo_entries()[player.cargo_entries().size() - 1]["key"])
	CargoOps.drop(player, last_key)  # one 2x1 hole for the 1-cell baffle
	await _frames(1)
	check(CargoOps.unmount_to_bag(player, eq["weapon_l"], "muzzle", true) == "", "unmounting into a bag filled into the perk's extra room is allowed")
	if not player.cargo_attachments.is_empty():
		CargoOps.mount_from_bag(player, String(player.cargo_attachments[0]["uid"]), eq["weapon_l"], "muzzle", true)
	player.cargo_parts = keep_parts
	player.cargo_instances = keep_insts
	player.cargo_layout = keep_layout
	Progression.perks = perks0
	player.refresh_build_stats()

	# Cargo Rack mid-run grows the bag; removing it needs the room
	var rack := Attachments.make("cargo_rack")
	player.cargo_attachments.append(rack)
	rack["found"] = true
	var h0 := player.cargo_grid_dims().y
	check(CargoOps.mount_from_bag(player, String(rack["uid"]), eq["chassis"], "plating", true) == "", "mount a Cargo Rack mid-run")
	check(player.cargo_grid_dims().y > h0, "the bag grows (%d -> %d rows)" % [h0, player.cargo_grid_dims().y])
	var fins := Attachments.make("fin_array")
	player.cargo_attachments.append(fins)
	CargoOps.mount_from_bag(player, String(fins["uid"]), eq["core"], "regulator", true)
	check(is_equal_approx(float(player.get_meta("base_cooling", 0.0)), float(player.stats["cooling"])) and float(player.stats["cooling"]) > float(PartDB.get_part(String(eq["core"]["id"])).get("cooling", 0)), "cooling mod updates base_cooling for weather")

	# The run-screen UI
	var hud: Hud = yard.hud
	check(hud.open_inventory(), "Tab opens the inventory screen")
	await _frames(2)
	var scr := hud.inventory_screen
	check(scr != null and scr.is_run() and not player.controls_enabled, "screen is open and the robot is stopped")
	check(scr.bag().items.size() == player.cargo_entries().size(), "screen shows everything in the bag")
	check(scr.pick_up(key) and scr.held_key == key, "click picks an item up")
	scr.rotate_held()
	var free := scr.bag().find_spot(Vector2i(1, 2), false, key)
	var free_cell := Vector2i(int(free["x"]), int(free["y"]))
	check(not bool(free["rot"]) and scr.place_held(free_cell) == "", "click a cell puts it down")
	check(player.cargo_bag().rect_of(key) == Rect2i(free_cell, Vector2i(1, 2)), "move through the UI updates the bag (rotated back upright)")
	player.cargo_attachments.append({"uid": "a_r_test", "id": "coolant_jacket", "found": true})
	scr.refresh()
	scr.pick_up("a_r_test")
	check(scr.socket_clicked(eq["weapon_l"], "feed", true) == "", "click a socket mounts the held mod")
	check(String(Attachments.mods_of(eq["weapon_l"]).get("feed", {}).get("id", "")) == "coolant_jacket", "Coolant Jacket is on the rifle")
	check(scr.socket_clicked(eq["weapon_l"], "feed", true) == "" and player.cargo_attachments.size() == 1, "click a filled socket takes the mod off")
	check(scr.quick_mount("a_r_test") == "", "right-click quick mount finds the free socket")
	await _test_raid_compare(scr, player)
	await _test_slots_visible(scr, "raid")
	await _test_hold_window(scr, player)
	hud.close_inventory()
	await _frames(1)
	check(hud.inventory_screen == null and player.controls_enabled, "closing gives control back")

	# Severed: found mods on equipped parts are lost, secured ones stay
	var stash_before := GameState.attachments.size()
	CargoOps.on_run_end(player, false)
	var mods_after := Attachments.mods_of(GameState.equipped_instances()["weapon_l"])
	check(not mods_after.has("optic") and not mods_after.has("feed"), "sever: unsecured mods on the rifle are lost")
	check(not mods_after.has("muzzle") , "sever: the baffle that went through the bag is lost too")
	check(not Attachments.mods_of(GameState.equipped_instances()["chassis"]).has("plating"), "sever: run-found Cargo Rack is lost")
	check(GameState.attachments.size() == stash_before, "sever: nothing banked")
	yard.queue_free()
	await _frames(3)

	# Extracted: bag mods bank, found mods get secured
	GameState.new_game()
	LootVault.run_reset()
	var yard2: Node3D = YardScript.new()
	add_child(yard2)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -60, 0)
	var p2: PlayerRobot = yard2.player
	p2.add_cargo_attachment(Attachments.make("steady_gyro"))
	p2.add_cargo_attachment(Attachments.make("drum_feeder"))
	var gyro_key := String(p2.cargo_attachments[0]["uid"])
	CargoOps.mount_from_bag(p2, gyro_key, GameState.equipped_instances()["weapon_l"], "optic", true)
	p2.add_cargo("scrap_rifle")
	var carried_key := ""
	for e in p2.cargo_entries():
		if String(e["kind"]) == "part":
			carried_key = String(e["key"])
	var carried: Dictionary = CargoOps.entry(p2, carried_key)["ref"]
	p2.add_cargo_attachment(Attachments.make("long_bore"))
	var bore_key := String(p2.cargo_attachments[p2.cargo_attachments.size() - 1]["uid"])
	check(CargoOps.mount_from_bag(p2, bore_key, carried, "muzzle", false) == "", "mount a mod on a carried (stripped) part")
	check(not carried.has("plain"), "a modded salvage part keeps its own record")
	var stash0 := GameState.attachments.size()
	CargoOps.on_run_end(p2, true)
	GameState.finish_run(true, LootInteract.haul_for_finish(p2), 0, false)
	var gyro: Dictionary = Attachments.mods_of(GameState.equipped_instances()["weapon_l"]).get("optic", {})
	check(not gyro.is_empty() and not gyro.has("found") and String(gyro["uid"]).begins_with("a_") and GameState._att_uid_num(String(gyro["uid"])) > 0, "extract: mounted gyro secured with a stash uid")
	check(GameState.attachments.size() == stash0 + 1, "extract: the Drum Feeder in the bag joined the stash")
	var banked_bore := false
	for inst in GameState.instances_of("scrap_rifle"):
		var m: Dictionary = Attachments.mods_of(inst).get("muzzle", {})
		if String(m.get("id", "")) == "long_bore" and not m.has("found"):
			banked_bore = true
	check(banked_bore, "extract: the carried rifle came home with its Long Bore")
	yard2.queue_free()
	await _frames(3)


# ------------------------------------------------------------------ garage
func _test_garage_screen() -> void:
	GameState.new_game()
	LootVault.new_game()
	LootVault.add_item("data_shard", 2)
	var garage: Node = GarageScript.new()
	add_child(garage)
	await _frames(3)
	var scr: InventoryScreen = garage.open_inventory()
	await _frames(2)
	check(scr != null and not scr.is_run(), "garage INVENTORY opens the stash screen")
	var stash_n := GameState.inventory.size() - GameState.equipped_instances().size()
	var parts_n := 0
	var items_n := 0
	var att_key := ""
	for e in scr._entries:
		match String(e["kind"]):
			"part": parts_n += 1
			"item": items_n += 1
			"attachment":
				if String(e["id"]) == "spall_liner":
					att_key = String(e["key"])
	check(parts_n == stash_n and items_n == 1 and att_key != "", "stash grid shows spare parts, Vault valuables and loose mods")
	check(scr.bag().overflow.is_empty(), "stash grid fits everything")
	# Equip straight from the stash grid
	var hull_uid := String(GameState.instances_of("brawler_hull")[0]["uid"])
	check(scr.equip_key(hull_uid) == "" and String(GameState.equipped["chassis"]) == hull_uid, "Equip from the stash grid")
	# Mount via quick action, then via socket click
	check(scr.quick_mount(att_key) == "", "quick mount the Spall Liner")
	var hull := GameState.get_instance(hull_uid)
	check(String(Attachments.mods_of(hull).get("plating", {}).get("id", "")) == "spall_liner", "Spall Liner is on the equipped hull")
	check(scr.socket_clicked(hull, "plating", true) == "" and not GameState.get_attachment(att_key).is_empty(), "socket click takes it back off to the stash")
	# Mount on a stash part (not equipped)
	var light: Dictionary = GameState.instances_of("light_frame")[0]
	scr.pick_up(String(light["uid"]))
	scr.cancel_hold()
	scr.pick_up(att_key)
	check(scr.selected_key == String(light["uid"]) and scr.socket_box.get_child_count() > 0, "holding a mod keeps the selected stash part's sockets on screen")
	check(scr.socket_clicked(light, "plating", false) == "", "mount on a stash part")
	check(scr.unequip_slot("chassis") != "" and String(GameState.equipped["chassis"]) == hull_uid, "required slots can't be unequipped")
	check(scr.unequip_slot("weapon_r") == "" and String(GameState.equipped["weapon_r"]) == "", "Unequip moves a part to the stash")
	# Move in the stash grid persists
	var k := String(scr.bag().items.keys()[0])
	scr.pick_up(k)
	var bw := scr.bag().width
	var target := Vector2i(bw - 2, scr.bag().height - 2)
	check(scr.place_held(target) == "", "move an item in the stash grid")
	check(GameState.stash_layout.has(k) and int(GameState.stash_layout[k][0]) == target.x, "stash layout saved")
	await _test_drag(scr)
	await _test_hover_layout(scr)
	await _test_slots_visible(scr, "garage")
	# Scrap a spare mod
	var spare := GameState.add_attachment("fin_array")
	scr.refresh()
	check(scr.scrap_attachment(spare) > 0, "scrap a spare mod from the stash screen")
	scr.close()
	await _frames(2)
	garage.queue_free()
	await _frames(2)


# ------------------------------------------------------------------ drag
func _mouse_button(g: Control, cell: Vector2i, pressed: bool, local: Variant = null) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = local if local != null else (Vector2(cell) + Vector2(0.5, 0.5)) * g.cell_px
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	g._gui_input(ev)


func _mouse_move(g: Control, local: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = local
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	g._gui_input(ev)


## Press + drag + release from `k`'s first cell to `to` (local cell or a
## local point when `to_local` is given).
func _drag(g: Control, k: String, to: Vector2i, to_local: Variant = null) -> void:
	var from: Vector2i = g.bag.rect_of(k).position
	_mouse_button(g, from, true)
	var dest: Vector2 = to_local if to_local != null else (Vector2(to) + Vector2(0.5, 0.5)) * g.cell_px
	_mouse_move(g, (Vector2(from) + Vector2(0.5, 0.5)) * g.cell_px + Vector2(DRAG_STEP, 0))
	_mouse_move(g, dest)
	_mouse_button(g, to, false, dest)

const DRAG_STEP := 10.0


func _test_drag(scr: InventoryScreen) -> void:
	scr.cancel_hold()
	await _frames(1)
	var g: Control = scr.grid
	var bag := scr.bag()
	# A non-chassis item to move, and another non-chassis item to block it.
	var k := ""
	var blocker := ""
	for key in bag.items:
		var e := scr.entry(String(key))
		if Holds.is_container(e.get("ref")):
			continue
		if k == "":
			k = String(key)
		elif blocker == "":
			blocker = String(key)
	check(k != "" and blocker != "", "drag test has two items to work with")
	var start := bag.rect_of(k)
	# 1. Plain click: selects, doesn't hold or move.
	_mouse_button(g, start.position, true)
	_mouse_button(g, start.position, false)
	check(scr.selected_key == k and scr.held_key == "" and bag.rect_of(k) == start, "plain click selects the item without picking it up")
	# A tiny wobble under the threshold is still a click.
	var p0: Vector2 = (Vector2(start.position) + Vector2(0.5, 0.5)) * g.cell_px
	_mouse_button(g, start.position, true)
	_mouse_move(g, p0 + Vector2(3, 2))
	check(scr.held_key == "", "moving less than the drag threshold doesn't pick it up")
	_mouse_button(g, start.position, false, p0 + Vector2(3, 2))
	check(bag.rect_of(k) == start and scr.held_key == "", "release under the threshold leaves it in place")
	# 2. Press, move past the threshold: the item lifts (follows the cursor).
	_mouse_button(g, start.position, true)
	_mouse_move(g, p0 + Vector2(12, 0))
	check(scr.held_key == k and g.is_dragging(), "dragging past the threshold picks the item up")
	# Esc-style cancel mid-drag, then release: nothing moves.
	scr.cancel_hold()
	_mouse_button(g, start.position, false, p0 + Vector2(12, 0))
	check(scr.held_key == "" and bag.rect_of(k) == start, "cancel mid-drag leaves it where it was")
	# 3. Drag to a free spot: it moves there.
	var dest := Vector2i(-1, -1)
	for y in bag.height:
		for x in bag.width:
			if Vector2i(x, y) != start.position and bag.can_place(start.size, x, y, false, k) and not Rect2i(x, y, start.size.x, start.size.y).intersects(start):
				dest = Vector2i(x, y)
				break
		if dest != Vector2i(-1, -1):
			break
	check(dest != Vector2i(-1, -1), "found a free spot to drag to (%s)" % [dest])
	var cursor := dest + (start.size - Vector2i.ONE) / 2
	_drag(g, k, cursor)
	check(scr.held_key == "" and bag.rect_of(k).position == dest, "press-drag-release onto a free cell moves the item (%s -> %s)" % [start.position, bag.rect_of(k).position])
	check(GameState.stash_layout.has(k) and int(GameState.stash_layout[k][0]) == dest.x, "drag move is saved")
	# 4. Drag onto another item: blocked, it stays where it was.
	bag = scr.bag()
	var here := bag.rect_of(k)
	_drag(g, k, bag.rect_of(blocker).position)
	bag = scr.bag()
	check(scr.held_key == "" and bag.rect_of(k) == here, "release on a blocked spot leaves the item where it was")
	check(scr.last_message.contains("fit"), "blocked drop says it doesn't fit (%s)" % scr.last_message)
	# 5. Release outside the grid: stays put.
	_drag(g, k, Vector2i(-1, -1), Vector2(-200, -200))
	bag = scr.bag()
	check(scr.held_key == "" and bag.rect_of(k) == here, "release outside the grid leaves the item where it was")
	# 6. Socket drop: drop_held_at on a socket button mounts the held mod.
	var mod := GameState.add_attachment("spall_liner")
	scr.refresh()
	var hull := GameState.equipped_instances()["chassis"] as Dictionary
	var sock_btn: Button = null
	for b in scr.slots_box.find_children("*", "Button", true, false):
		if b.has_meta("socket_target") and String(b.get_meta("socket_target")[1]) == "plating" and is_same(b.get_meta("socket_target")[0], hull):
			sock_btn = b
	if sock_btn != null and Attachments.mods_of(hull).has("plating"):
		scr.unmount(hull, "plating", true)
		scr.refresh()
		sock_btn = null
		for b in scr.slots_box.find_children("*", "Button", true, false):
			if b.has_meta("socket_target") and String(b.get_meta("socket_target")[1]) == "plating":
				sock_btn = b
	check(sock_btn != null, "equipped chassis shows a plating socket button")
	if sock_btn != null:
		scr.pick_up(mod)
		await _frames(2)   # the socket buttons are rebuilt on pick-up; let them lay out
		var at := Vector2.ZERO
		for b in scr.slots_box.find_children("*", "Button", true, false):
			if b.has_meta("socket_target") and String(b.get_meta("socket_target")[1]) == "plating" and (b as Control).is_visible_in_tree():
				at = (b as Control).get_global_rect().get_center()
		var err := scr.drop_held_at(at)
		check(err == "" and String(Attachments.mods_of(GameState.equipped_instances()["chassis"]).get("plating", {}).get("id", "")) == "spall_liner", "dragging a mod onto a socket mounts it (%s)" % err)
	scr.cancel_hold()


## Hover / select must never reflow the screen (the details box used to
## grow and shrink, moving the grid under the cursor: hover flicker).
func _test_hover_layout(scr: InventoryScreen) -> void:
	scr.cancel_hold()
	scr.select_key("")
	await _frames(2)
	var g: Control = scr.grid
	var r0: Rect2 = g.get_global_rect()
	var part := ""
	var empty_cell := Vector2i(-1, -1)
	for y in g.bag.height:
		for x in g.bag.width:
			var k: String = g.bag.key_at(Vector2i(x, y))
			if k == "" and empty_cell == Vector2i(-1, -1):
				empty_cell = Vector2i(x, y)
			elif k != "" and part == "" and String(scr.entry(k).get("kind", "")) == "part" and not Attachments.sockets_for(String(scr.entry(k)["id"])).is_empty():
				part = k
	check(part != "" and empty_cell != Vector2i(-1, -1), "hover test has a part with sockets and an empty cell")
	var stable := true
	var steps := []
	# Hover the part (details text appears), select it (sockets + buttons),
	# hover empty space (details change again), deselect.
	g._set_hover(g.bag.rect_of(part).position)
	await _frames(2)
	steps.append(g.get_global_rect())
	scr.select_key(part)
	await _frames(2)
	steps.append(g.get_global_rect())
	g._set_hover(empty_cell)
	await _frames(2)
	steps.append(g.get_global_rect())
	g._set_hover(Vector2i(-1, -1))
	scr.select_key("")
	await _frames(2)
	steps.append(g.get_global_rect())
	for r in steps:
		if not (r as Rect2).is_equal_approx(r0):
			stable = false
	check(stable, "hovering / selecting items never moves or resizes the grid (%s vs %s)" % [r0, steps])
	var fired := [0]
	var cb := func(_k: String) -> void: fired[0] += 1
	g.hover_changed.connect(cb)
	g._set_hover(empty_cell)
	g._set_hover(empty_cell)
	g._set_hover(empty_cell)
	check(fired[0] <= 1, "hover_changed doesn't repeat while the mouse sits still (%d)" % fired[0])
	g.hover_changed.disconnect(cb)
	g._set_hover(Vector2i(-1, -1))


# ------------------------------------------------------------------ compare
## Clicking a bag part mid-raid shows it against the fitted part(s).
func _test_raid_compare(scr: InventoryScreen, player: PlayerRobot) -> void:
	scr.select_key("")
	check(scr.compare_label != null and scr.compare_label.text.contains("Click a part"), "raid inventory has a 'vs fitted' panel (hint when nothing is clicked)")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var inst := Loot.make_instance("ion_laser", rng)
	var before := player.cargo_entries().size()
	player.add_cargo("ion_laser", inst)
	scr.refresh()
	var wk := ""
	for e in player.cargo_entries():
		if String(e["id"]) == "ion_laser":
			wk = String(e["key"])
	check(wk != "" and player.cargo_entries().size() == before + 1, "a looted weapon is in the bag")
	var r0: Rect2 = scr.grid.get_global_rect()
	scr.select_key(wk)
	await _frames(2)
	var t := scr.compare_label.text
	check(t.contains("VS FITTED") and t.contains("L ARM") and t.contains("R ARM"), "clicking a bag weapon compares it with both arms")
	check(scr.grid.get_global_rect().is_equal_approx(r0), "the comparison doesn't move the grid (fixed-size panel)")
	# Deltas match the effective stats (BuildStats.effective_part) of each arm.
	var eff := BuildStats.effective_part("ion_laser", inst)
	var dl := RaidCompare.deltas(player, "ion_laser", inst)
	var ok := true
	for arm in ["weapon_l", "weapon_r"]:
		var fid := String(player.loadout.get(arm, ""))
		if fid == "":
			continue
		var feff := BuildStats.effective_part(fid, player.part_instances.get(arm, {}))
		var want_dps := float(eff["damage"]) * float(eff["fire_rate"]) * float(eff.get("pellets", 1)) - float(feff["damage"]) * float(feff["fire_rate"]) * float(feff.get("pellets", 1))
		ok = ok and is_equal_approx(float(dl[arm]["dps"]), want_dps) and is_equal_approx(float(dl[arm]["range"]), float(eff.get("range", 0)) - float(feff.get("range", 0)))
	check(ok, "DPS / range deltas match the effective stats of each fitted arm (%s)" % [dl])
	# Live HP of the fitted part.
	var lp: Dictionary = player.parts["weapon_l"]
	var hp0 := float(lp["hp"])
	lp["hp"] = float(lp["max_hp"]) * 0.5
	scr.select_key(wk)
	check(scr.compare_label.text.contains("HP %d / %d" % [int(round(float(lp["max_hp"]) * 0.5)), int(round(float(lp["max_hp"])))]), "a damaged fitted arm shows its live HP")
	lp["destroyed"] = true
	scr.select_key(wk)
	check(scr.compare_label.text.contains("DESTROYED"), "a destroyed fitted arm says DESTROYED")
	lp["destroyed"] = false
	lp["hp"] = hp0
	check(scr.compare_label.text.contains("IF WORN IN"), "it shows the build effect of wearing it")
	# A chip compares against the fitted chip slot.
	var chip_id := ""
	for id in PartDB.parts:
		if String(PartDB.get_part(String(id)).get("slot", "")) == "chip":
			chip_id = String(id)
			break
	if chip_id != "":
		var ct := RaidCompare.text(player, chip_id, {})
		check(ct.contains("VS FITTED") and ct.contains(RaidCompare.slot_tag("chip")), "AI chips compare against the chip slot")
	# Junkyard-bot run: still compares (no crash, no stash lookups).
	var junk0 := GameState.deploying_junk
	GameState.deploying_junk = true
	check(RaidCompare.text(player, "ion_laser", inst).contains("VS FITTED"), "comparison works on a junkyard-bot run")
	GameState.deploying_junk = junk0
	# Non-parts show the hint, not a comparison.
	scr.select_key("a_r_test")
	check(not scr.compare_label.text.contains("VS FITTED"), "mods and valuables don't show a part comparison")
	scr.select_key("")


# ------------------------------------------------------------------ layout
## Every equipped slot row (the AI chip included) is fully on screen without
## scrolling, at common window sizes.
func _test_slots_visible(scr: InventoryScreen, what: String) -> void:
	var win := get_tree().root
	var size0: Vector2i = win.size
	for sz in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]:
		win.size = sz
		await _frames(3)
		scr._refresh_slots()
		await _frames(3)
		var bad: Array = []
		for slot in PartDB.SLOTS:
			var row: Control = scr._slot_rows.get(slot)
			if row == null:
				bad.append("%s missing" % slot)
				continue
			var r := row.get_global_rect()
			var clip := Rect2(Vector2.ZERO, scr.get_viewport_rect().size)
			var p := row.get_parent()
			while p != null:
				if p is ScrollContainer:
					clip = (p as Control).get_global_rect()
					break
				p = p.get_parent()
			if not clip.grow(0.5).encloses(r):
				bad.append("%s %s outside %s" % [slot, r, clip])
		var last: Control = scr._slot_rows.get(PartDB.SLOTS[PartDB.SLOTS.size() - 1])
		var sc := last.get_parent().get_parent() as Control if last != null else null
		var gap := (sc.get_global_rect().end.y - last.get_global_rect().end.y) if sc != null else 0.0
		check(bad.is_empty(), "%s inventory at %dx%d: every slot row (AI chip included) is visible without scrolling (%d px to spare) %s" % [what, sz.x, sz.y, int(gap), bad])
	win.size = size0
	await _frames(2)


# ------------------------------------------------------------------ hold window
## A chassis hold opened mid-raid stays clear of the equipped slots, can be
## dragged by its title bar (clamped on screen), and a head can be worn
## straight from it onto the head slot.
func _test_hold_window(scr: InventoryScreen, player: PlayerRobot) -> void:
	InventoryScreen.hold_pos_memory = Vector2(-1, -1)
	scr.cancel_hold()
	# Make room in the bag, then carry a Brawler Hull with a head inside.
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	player.cargo_layout.clear()
	var hull := GameState.make_instance("brawler_hull")
	var head_id := ""
	for id in PartDB.parts:
		if String(PartDB.get_part(String(id)).get("slot", "")) == "head" and String(id) != String(player.loadout.get("head", "")) and not bool(PartDB.get_part(String(id)).get("junk", false)) and not HomeBase.is_tier_locked(int(PartDB.get_part(String(id)).get("tier", 0))):
			head_id = String(id)
			break
	check(head_id != "", "a head part to wear from the hold (%s)" % head_id)
	var put := Holds.put(hull, {"kind": "part", "id": head_id, "ref": LootInteract.plain_instance(head_id), "size": InvItems.part_size(head_id)})
	check(put == "", "the head goes inside the hull's hold (%s)" % put)
	player.add_cargo("brawler_hull", hull)
	scr.refresh()
	var hk := ""
	for e in player.cargo_entries():
		if String(e["id"]) == "brawler_hull":
			hk = String(e["key"])
	check(scr.open_hold(hk) == "" and scr.hold_panel.visible, "the hull's hold opens in a window")
	var win := get_tree().root
	var size0: Vector2i = win.size
	for sz in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]:
		win.size = sz
		await _frames(3)
		scr.refresh()
		await _frames(3)
		var hr := scr._frame_rect(scr.hold_panel)
		var sr := scr._frame_rect(scr.slots_box.get_parent() as Control)
		var gr := scr._frame_rect(scr.grid.get_parent() as Control)
		var fr := Rect2(Vector2.ZERO, scr.ui_frame.size)
		check(not hr.intersects(sr) and not hr.intersects(gr) and fr.grow(0.5).encloses(hr), "at %dx%d the hold window opens clear of the equipped slots and the bag (%s vs slots %s, bag %s)" % [sz.x, sz.y, hr, sr, gr])
	win.size = size0
	await _frames(3)
	scr.refresh()
	await _frames(3)
	# Drag by the title bar.
	var bar := scr.hold_bar
	var p0: Vector2 = scr.hold_panel.position
	var g0: Vector2 = bar.get_global_rect().get_center()
	var k: float = scr.ui_frame.get_global_transform().get_scale().x
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.global_position = g0
	scr._on_hold_bar_input(press)
	var mv := InputEventMouseMotion.new()
	mv.button_mask = MOUSE_BUTTON_MASK_LEFT
	mv.global_position = g0 + Vector2(-60, 40) * k
	scr._on_hold_bar_input(mv)
	check(scr.hold_panel.position.is_equal_approx(scr._clamp_hold(p0 + Vector2(-60, 40))), "dragging the title bar moves the hold window (%s -> %s)" % [p0, scr.hold_panel.position])
	mv.global_position = g0 + Vector2(9000, 9000)
	scr._on_hold_bar_input(mv)
	var fr2 := Rect2(Vector2.ZERO, scr.ui_frame.size)
	check(fr2.grow(0.5).encloses(Rect2(scr.hold_panel.position, scr.hold_panel.size)), "it stays on screen when dragged too far")
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.global_position = mv.global_position
	scr._on_hold_bar_input(rel)
	check(scr.held_key == "" and InventoryScreen.hold_pos_memory == scr.hold_panel.position, "a title-bar drag doesn't lift an item, and the spot is remembered")
	scr.move_hold_window(Vector2(20, 20))
	scr.refresh()
	await _frames(2)
	check(scr.hold_panel.position.is_equal_approx(scr._clamp_hold(Vector2(20, 20))), "the moved spot is kept when the window refreshes")
	InventoryScreen.hold_pos_memory = Vector2(-1, -1)
	scr.refresh()
	await _frames(2)
	# Wear the head straight from the hold onto the head slot.
	var hold_head := ""
	for e in Holds.entries(hull):
		if String(e["id"]) == head_id:
			hold_head = String(e["key"])
	check(scr.pick_up(hold_head) and scr.held_src == "hold", "pick up the head in the hold")
	await _frames(2)   # slot rows are rebuilt (drop highlights) on pick-up
	var row: Control = scr._slot_rows["head"]
	check(scr.slot_row_at(row.get_global_rect().get_center()) == "head" and scr.part_fits_slot(scr.entry(scr.held_key), "head"), "the head slot lights up as a target for a part held from the hold")
	var err := scr.drop_held_at(row.get_global_rect().get_center())
	check(err == "" and String(player.loadout.get("head", "")) == head_id, "dropping it on the head slot wears it straight from the hold (%s)" % err)
	check(Holds.entries(hull).filter(func(e: Dictionary) -> bool: return String(e["id"]) == head_id).is_empty(), "the head left the hold")
	scr.close_hold()
