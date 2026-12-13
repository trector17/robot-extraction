extends Node
## Loot window test: a searched container beside the cargo bag (take, put
## back, drop at a chosen cell, take all, bag full), a wreck's parts stripped
## on a timer, item models for every item / mod, and the grid's drag helpers.
##
## Run headless:  godot --headless --path . res://tests/loot_screen_test.tscn

const YardScript := preload("res://scripts/yard/yard.gd")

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
	GameState.save_path = "user://loot_screen_test_save.json"
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	_test_models()
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
	var player: PlayerRobot = yard.player
	await _test_container(yard, player)
	await _test_wreck(yard, player)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	print("\n%d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_models() -> void:
	var root := Node3D.new()
	add_child(root)
	var bad: Array = []
	for id in Loot.section("items").keys():
		var h := ItemModels.build(root, "item", String(id), 1.0)
		if h.find_children("*", "MeshInstance3D", true, false).size() < 2:
			bad.append(id)
	for id in Attachments.all_ids():
		var h2 := ItemModels.build(root, "attachment", String(id), 1.0)
		if h2.find_children("*", "MeshInstance3D", true, false).size() < 3:
			bad.append(id)
	check(bad.is_empty(), "every item and mod has a detailed model (%s)" % [bad])
	check(ItemIcons.icon("item", "golden_gear", Vector2i.ONE) == null, "headless runs never render icons")
	# Mystic glow trim: damage dimming then repair restores every glow
	# (shared materials used to compound the dimming mesh by mesh).
	var pv := RobotBuilder.build_part_preview(root, "scout_wheels", 1.0, "player", 5)
	var glows: Array = []
	for m in pv.find_children("*", "MeshInstance3D", true, false):
		var gm := (m as MeshInstance3D).material_override as StandardMaterial3D
		if m.has_meta("tier_style") and gm != null and gm.emission_enabled:
			glows.append([m, gm.emission_energy_multiplier])
	RobotBuilder.tint_pivot(pv, 0.5)
	RobotBuilder.tint_pivot(pv, 0.5)
	RobotBuilder.tint_pivot(pv, 0.0)
	var off := 0
	for g in glows:
		var mat := (g[0] as MeshInstance3D).material_override as StandardMaterial3D
		if absf(mat.emission_energy_multiplier - float(g[1])) > 0.001:
			off += 1
	check(glows.size() > 3 and off == 0, "mystic glow trim recovers fully after damage dimming (%d of %d off)" % [off, glows.size()])
	root.queue_free()


func _test_container(yard: Node3D, player: PlayerRobot) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var box := LootContainer.create("crate")
	box.prefill([
		{"kind": "part", "instance": Loot.make_instance("longsight_rifle", rng)},
		{"kind": "item", "id": "copper_coil", "amount": 3},
		{"kind": "attachment", "instance": Attachments.make("drum_feeder")},
		{"kind": "scrap", "amount": 11},
	])
	yard.add_child(box)
	box.global_position = player.global_position + Vector3(1.5, 0, 0)
	var scrap0 := player.cargo_scrap
	player.loot_interact.open_container(box)
	check(box.is_searched and player.cargo_scrap == scrap0 + 11, "opening hands over scrap straight away")
	check(box.contents.size() == 3, "parts, valuables and mods wait in the container (%d)" % box.contents.size())

	var ls := LootScreen.new().setup(player, box)
	add_child(ls)
	await _frames(2)
	check(ls.source_entries().size() == 3 and ls.loot_grid.bag.items.size() == 3, "loot grid shows the container's contents")
	var rifle := ""
	var coil := ""
	for e in ls.source_entries():
		if String(e["id"]) == "longsight_rifle":
			rifle = String(e["key"])
		elif String(e["id"]) == "copper_coil":
			coil = String(e["key"])
	# Drag the rifle onto a chosen bag cell
	var parts0 := player.cargo_parts.size()
	var target := Vector2i(5, 0)
	check(ls.pick_up("loot", rifle), "pick up the rifle in the loot grid")
	check(ls.place_held("bag", target) == "", "drop it on the bag")
	check(player.cargo_parts.size() == parts0 + 1 and box.contents.size() == 2, "rifle moved from container to bag")
	var rk := ""
	for e in player.cargo_entries():
		if String(e["id"]) == "longsight_rifle":
			rk = String(e["key"])
	check(rk != "" and player.cargo_bag().rect_of(rk).position == target, "it landed on the cell it was dropped on")
	# Right-click quick transfer of the coils
	ls.take(coil)
	ls.refresh()
	check(int(LootVault.run_items.get("copper_coil", 0)) == 3, "valuables move into the bag")
	# Put the rifle back
	check(ls.put_back(rk) == "", "put the rifle back in the container")
	ls.refresh()
	check(box.contents.size() == 2 and player.cargo_parts.size() == parts0, "container holds it again, bag doesn't")
	# Take all
	var n := ls.take_all()
	check(n == 2 and box.contents.is_empty(), "take all empties the container")
	check(not box.has_loot(), "an emptied container stops offering loot")
	# Two stacks of the same thing both come out with take all
	box.keep_leftovers([{"kind": "item", "id": "brass_fittings", "amount": 1}, {"kind": "item", "id": "brass_fittings", "amount": 2}])
	ls.refresh()
	ls.take_all()
	check(box.contents.is_empty() and int(LootVault.run_items.get("brass_fittings", 0)) == 3, "take all gets both same-item stacks")
	# A put-back item is flagged so taking it again isn't a new find
	var bf := ""
	for e in player.cargo_entries():
		if String(e["id"]) == "brass_fittings":
			bf = String(e["key"])
	ls.put_back(bf)
	check(box.contents.size() == 1 and bool(box.contents[0].get("returned", false)), "put-back items are marked as returned")
	ls.refresh()
	ls.take_all()
	# Dropping onto the bag's own stack of the same item tops it up
	var have_bf := int(LootVault.run_items.get("brass_fittings", 0))
	var bf_cell := Vector2i(-1, -1)
	for e in player.cargo_entries():
		if String(e["id"]) == "brass_fittings":
			bf_cell = player.cargo_bag().rect_of(String(e["key"])).position
	if InvItems.item_cells_needed("brass_fittings", have_bf, 1) == 0 and bf_cell != Vector2i(-1, -1):
		box.keep_leftovers([{"kind": "item", "id": "brass_fittings", "amount": 1}])
		ls.refresh()
		var lk := String(ls.source_entries()[0]["key"])
		check(ls.take(lk, bf_cell) == "" and int(LootVault.run_items.get("brass_fittings", 0)) == have_bf + 1, "dropping an item on its own stack merges it")
	# Bag full: things stay behind
	box.keep_leftovers([{"kind": "part", "instance": Loot.make_instance("kiln_hull", rng)}])
	var k := 0
	while player.cargo_bag().fits(InvItems.part_size("kiln_hull")) and k < 30:
		player.add_cargo("light_frame")
		k += 1
	ls.refresh()
	ls.take_all()
	check(box.contents.size() == 1, "loot that doesn't fit stays in the container")
	# Grid helpers
	var gv: Control = ls.bag_grid
	gv.fit_into(Vector2(600, 400))
	check(gv.cell_px >= gv.min_cell and gv.cell_px <= gv.max_cell, "cells fit the panel within limits (%d px)" % gv.cell_px)
	ls.close()
	ls.queue_free()
	# Clear the bag for the wreck test
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	player.cargo_layout.clear()
	await _frames(1)


func _test_wreck(_yard: Node3D, player: PlayerRobot) -> void:
	var enemy: Robot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		enemy = e as Robot
		break
	check(enemy != null, "an enemy to wreck")
	if enemy == null:
		return
	enemy.global_position = player.global_position + Vector3(0, 0, -2.0)
	enemy.die()
	var salvage0 := enemy.salvage.size()
	check(salvage0 > 0, "the wreck has salvage (%d)" % salvage0)
	var ls := LootScreen.new().setup(player, enemy)
	add_child(ls)
	await _frames(2)
	check(ls.source_entries().size() == salvage0, "loot grid lists the wreck's parts")
	var first: Dictionary = ls.source_entries()[0]
	ls.take(String(first["key"]))
	check(not ls.strip_job.is_empty() and enemy.salvage.size() == salvage0, "moving a wreck part starts a strip timer, not an instant take")
	ls.strip_job["t"] = 999.0
	await _frames(2)
	check(enemy.salvage.size() == salvage0 - 1 and player.cargo_parts.has(String(first["id"])), "after the timer the part is in the bag")
	check(ls.put_back(String(player.cargo_entries()[0]["key"])) != "", "you can't stash things in a wreck")
	await _test_wreck_take_all_skips(ls, enemy, player)
	await _test_wreck_take_all_after_drag(ls, enemy, player)
	# Full bag stops the strip queue instead of hanging
	var k := 0
	while player.cargo_bag().fits(Vector2i(1, 1)) and k < 60:
		player.add_cargo("scrap_rifle") if player.cargo_bag().fits(InvItems.part_size("scrap_rifle")) else LootVault.run_add_item("golden_gear", 5)
		k += 1
	ls.refresh()
	ls.take_all()
	await _frames(3)
	check(ls.strip_job.is_empty() and ls._strip_queue.is_empty(), "a full bag ends the strip queue")
	var left := ls.source_entries()
	if not left.is_empty():
		var r := ls.take(String(left[0]["key"]))
		check(r.begins_with("No room") and ls.strip_job.is_empty(), "a full bag says no room before any strip timer (%s)" % r)
	ls.close()
	ls.queue_free()


## C38 / RUST-4: a wreck's Take All skips parts that don't fit and strips the
## smaller ones that do (like a container's), then says what was left behind.
func _test_wreck_take_all_skips(ls: LootScreen, enemy: Robot, player: PlayerRobot) -> void:
	var saved_salvage := enemy.salvage.duplicate(true)
	var saved_parts := player.cargo_parts.duplicate()
	var saved_inst := player.cargo_instances.duplicate(true)
	var saved_lay := player.cargo_layout.duplicate(true)
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	player.cargo_layout.clear()
	var big := "light_frame"
	var small := "scrap_rifle"
	var big_size := InvItems.part_size(big)
	var small_size := InvItems.part_size(small)
	check(big_size.x * big_size.y > small_size.x * small_size.y, "test parts: %s %s is bigger than %s %s" % [big, big_size, small, small_size])
	# Pack small parts until the big one has no gap left, keeping room for a small one.
	var k := 0
	while player.cargo_bag().fits(big_size) and k < 80:
		player.add_cargo(small)
		k += 1
	if not player.cargo_bag().fits(small_size):
		player.cargo_instances.pop_back()
		player.cargo_parts.pop_back()
		player.cargo_layout.clear()
	check(player.can_stow_part(small) and not player.can_stow_part(big), "bag has room for a %s but not a %s" % [small, big])
	var parts0 := player.cargo_parts.size()
	enemy.salvage = [{"slot": "chassis", "id": big}, {"slot": "legs", "id": big}, {"slot": "right_arm", "id": small}]
	ls.refresh()
	var queued := ls.take_all()
	check(queued >= 1 and not ls.strip_job.is_empty(), "take all on a wreck still starts stripping what fits (%d queued)" % queued)
	check(ls.message_label.text.contains("2 parts didn't fit"), "it says up front what won't fit (%s)" % ls.message_label.text)
	var guard := 0
	while not ls.strip_job.is_empty() and guard < 10:
		ls.strip_job["t"] = 999.0
		await _frames(2)
		guard += 1
	check(player.cargo_parts.size() > parts0 and player.cargo_parts.count(small) > 0, "the smaller part was stripped into the bag")
	check(enemy.salvage.filter(func(s: Dictionary) -> bool: return String(s["id"]) == big).size() == 2, "both big parts stay on the wreck")
	var txt := ls.message_label.text
	check(txt.begins_with("Stripped") and txt.contains("2 parts didn't fit") and txt.contains(PartDB.part_name(big)), "the end message names what was left behind (%s)" % txt)
	check(ls._strip_queue.is_empty() and not ls._ta_active, "the batch is finished")
	# Restore for the rest of the wreck test.
	enemy.salvage = saved_salvage
	player.cargo_parts.assign(saved_parts)
	player.cargo_instances.assign(saved_inst)
	player.cargo_layout = saved_lay
	ls.refresh()


## C38 (Codex P2): Take All on a wreck counts a strip you dragged onto a cell
## as landing on that cell, so a part that only fits around it is accepted.
func _test_wreck_take_all_after_drag(ls: LootScreen, enemy: Robot, player: PlayerRobot) -> void:
	var saved_salvage := enemy.salvage.duplicate(true)
	var saved_parts := player.cargo_parts.duplicate()
	var saved_inst := player.cargo_instances.duplicate(true)
	var saved_lay := player.cargo_layout.duplicate(true)
	var saved_cap := player.cargo_capacity
	var saved_atts := player.cargo_attachments.duplicate()
	var saved_items := LootVault.run_items.duplicate()
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	player.cargo_attachments.clear()
	LootVault.run_items.clear()
	player.cargo_layout.clear()
	player.cargo_capacity = 6
	var gun := "scrap_rifle"
	var big := "light_frame"
	check(player.cargo_grid_dims() == Vector2i(6, 2) and InvItems.part_size(gun) == Vector2i(1, 2) and InvItems.part_size(big) == Vector2i(2, 2), "test layout: 6x2 bag, 1x2 gun, 2x2 frame")
	# A gun in column 2 leaves cols 0-1 and 3-5 free.
	var before := ls._bag_keys()
	player.add_cargo(gun)
	var fk := ls._new_key(before)
	var mv := CargoOps.move(player, fk, Vector2i(2, 0), false)
	check(mv == "" and player.cargo_entries().size() == 1, "filler gun sits in column 2 (%s, %d entries)" % [mv, player.cargo_entries().size()])
	enemy.salvage = [{"slot": "right_arm", "id": gun}, {"slot": "chassis", "id": big}, {"slot": "legs", "id": big}]
	ls.refresh()
	var gk := ""
	for e in ls.source_entries():
		if String(e["id"]) == gun:
			gk = String(e["key"])
	# Drag the wreck's gun to column 3: cols 0-1 and 4-5 stay free for two
	# frames. Auto-placed (column 0) it would leave room for only one.
	check(ls.take(gk, Vector2i(3, 0), false) == "" and not ls.strip_job.is_empty(), "dragging the gun to a cell starts its strip")
	var queued := ls.take_all()
	check(queued == 2 and ls._ta_left.is_empty(), "take all counts the dragged strip's cell, so both frames are queued (%d queued, left %s)" % [queued, ls._ta_left.values()])
	var guard := 0
	while not ls.strip_job.is_empty() and guard < 10:
		ls.strip_job["t"] = 999.0
		await _frames(2)
		guard += 1
	check(enemy.salvage.is_empty() and player.cargo_parts.count(big) == 2 and player.cargo_parts.count(gun) == 2, "the gun and both frames end up in the bag")
	var gun_at := false
	var bag := player.cargo_bag()
	var k2 := bag.key_at(Vector2i(3, 0))
	for e in player.cargo_entries():
		if String(e["key"]) == k2 and String(e["id"]) == gun:
			gun_at = true
	check(gun_at, "the dragged gun landed on its chosen cell")
	enemy.salvage = saved_salvage
	player.cargo_capacity = saved_cap
	player.cargo_attachments.assign(saved_atts)
	LootVault.run_items.merge(saved_items)
	player.cargo_parts.assign(saved_parts)
	player.cargo_instances.assign(saved_inst)
	player.cargo_layout = saved_lay
	ls.refresh()
