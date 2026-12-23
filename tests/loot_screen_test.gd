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
	await _test_tap_opens(yard, player)
	await _test_search(yard, player)
	await _test_drop_and_stash(yard, player)
	await _test_container(yard, player)
	await _test_wreck(yard, player)
	SafeSave.remove_all(GameState.save_path)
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
	var glow_part := "battery_core" if PartModels.has_model("battery_core") else "scout_wheels"   # the models carry their own glows
	var pv := RobotBuilder.build_part_preview(root, glow_part, 1.0, "player", 5)
	var glows: Array = []
	for m in pv.find_children("*", "MeshInstance3D", true, false):
		var gm := (m as MeshInstance3D).material_override as StandardMaterial3D
		# Code-built previews carry TierStyle glow trim; the GLB models carry their own glows.
		if (m.has_meta("tier_style") or String(m.get_meta("paint_role", "")) == "glow") and gm != null and gm.emission_enabled:
			glows.append([m, gm.emission_energy_multiplier])
	RobotBuilder.tint_pivot(pv, 0.5)
	RobotBuilder.tint_pivot(pv, 0.5)
	RobotBuilder.tint_pivot(pv, 0.0)
	var off := 0
	for g in glows:
		var mat := (g[0] as MeshInstance3D).material_override as StandardMaterial3D
		if absf(mat.emission_energy_multiplier - float(g[1])) > 0.001:
			off += 1
	check(glows.size() > (0 if PartModels.has_model(glow_part) else 3) and off == 0, "mystic glow trim recovers fully after damage dimming (%d of %d off)" % [off, glows.size()])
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
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)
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
	var coils0 := int(LootVault.run_items.get("copper_coil", 0))
	ls.take(coil)
	ls.refresh()
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)
	check(int(LootVault.run_items.get("copper_coil", 0)) == coils0 + 3, "valuables move into the bag")
	# Put the rifle back
	check(ls.put_back(rk) == "", "put the rifle back in the container")
	ls.refresh()
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)
	check(box.contents.size() == 2 and player.cargo_parts.size() == parts0, "container holds it again, bag doesn't")
	_check_hold_to_source(ls, player, "container")
	ls.refresh()
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)
	# Take all
	var n := ls.take_all()
	check(n == 2 and box.contents.is_empty(), "take all empties the container")
	check(not box.has_loot(), "an emptied container stops offering loot")
	# Two stacks of the same thing both come out with take all
	box.keep_leftovers([{"kind": "item", "id": "brass_fittings", "amount": 1}, {"kind": "item", "id": "brass_fittings", "amount": 2}])
	ls.refresh()
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)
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
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)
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
		ls.reveal_all()  # skip the item-by-item search here (see _test_search)
		var lk := String(ls.source_entries()[0]["key"])
		check(ls.take(lk, bf_cell) == "" and int(LootVault.run_items.get("brass_fittings", 0)) == have_bf + 1, "dropping an item on its own stack merges it")
	# Double-click a container item: straight into the bag, no timer.
	box.keep_leftovers([{"kind": "item", "id": "copper_coil", "amount": 1}])
	ls.refresh()
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)
	await _frames(1)
	var cc0 := int(LootVault.run_items.get("copper_coil", 0))
	var ck := String(ls.source_entries()[0]["key"])
	_double_click(ls.loot_grid, ls.loot_grid.bag.rect_of(ck).position)
	check(box.contents.is_empty() and int(LootVault.run_items.get("copper_coil", 0)) == cc0 + 1 and ls.held.is_empty(), "double-clicking a container item puts it in the bag at once")
	# A plain click on loot doesn't pick it up (press and drag to move)
	box.keep_leftovers([{"kind": "item", "id": "copper_coil", "amount": 1}])
	ls.refresh()
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)
	await _frames(1)
	var pk := String(ls.source_entries()[0]["key"])
	var pcell: Vector2i = ls.loot_grid.bag.rect_of(pk).position
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = (Vector2(pcell) + Vector2(0.5, 0.5)) * ls.loot_grid.cell_px
	ls.loot_grid._gui_input(press)
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.position = press.position
	ls.loot_grid._gui_input(rel)
	check(ls.held.is_empty() and box.contents.size() == 1, "a plain click on loot doesn't pick it up")
	ls.take_all()
	# Bag full: things stay behind
	box.keep_leftovers([{"kind": "part", "instance": Loot.make_instance("kiln_hull", rng)}])
	var k := 0
	while player.cargo_bag().fits(InvItems.part_size("kiln_hull")) and k < 30:
		player.add_cargo("light_frame")
		k += 1
	ls.refresh()
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)
	ls.take_all()
	check(box.contents.size() == 1, "loot that doesn't fit stays in the container")
	await _frames(1)
	_double_click(ls.loot_grid, ls.loot_grid.bag.rect_of(String(ls.source_entries()[0]["key"])).position)
	check(box.contents.size() == 1 and ls.message_label.text.begins_with("No room"), "double-click with a full bag leaves it and says no room (%s)" % ls.message_label.text)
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


## Tyler 12/23: things inside a chassis hold in the bag go straight into a
## container or wreck (drag from the hold column, or hold_to_source).
func _check_hold_to_source(ls: LootScreen, player: PlayerRobot, label: String) -> void:
	player.add_cargo("siege_body")
	var ck := ""
	for e in player.cargo_entries():
		if String(e["id"]) == "siege_body":
			ck = String(e["key"])
	ls.refresh()
	check(ck != "" and ls.open_hold(ck) == "", "%s: a chassis in the bag opens its hold" % label)
	ls.refresh()
	var hold: Dictionary = ls.hold_inst
	var rifle := LootInteract.plain_instance("scrap_rifle")
	var put_err := Holds.put(hold, {"kind": "part", "id": "scrap_rifle", "ref": rifle, "size": InvItems.part_size("scrap_rifle")})
	check(put_err == "", "%s: a part sits inside the hold (%s)" % [label, put_err])
	ls.refresh()
	var hk := ""
	for e in Holds.entries(hold):
		if String(e["id"]) == "scrap_rifle":
			hk = String(e["key"])
	var deposit: Array = ls._deposit_list()
	var n0 := deposit.size()
	var bag_parts := player.cargo_parts.size()
	check(ls.pick_up("hold", hk), "%s: pick the part up in the hold" % label)
	var spot: Dictionary = ls._loot_bag.find_spot(InvItems.part_size("scrap_rifle"))
	var at := Vector2i(int(spot.get("x", 0)), int(spot.get("y", 0)))
	var place_err := ls.place_held("loot", at)
	check(place_err == "", "%s: dropping it on the loot grid works (%s)" % [label, place_err])
	check(Holds.is_empty(hold) and player.cargo_parts.size() == bag_parts and ls._deposit_list().size() == n0 + 1, "%s: it left the hold and never touched the bag" % label)
	var d: Dictionary = ls._deposit_list()[-1]
	check(String(d.get("kind", "")) == "part" and d["instance"] == rifle, "%s: the same part instance is now in there" % label)
	ls.refresh()
	# And back out again through the bag.
	var back := ls.source_entries().filter(func(x: Dictionary) -> bool: return String(x["id"]) == "scrap_rifle")
	check(not back.is_empty() and ls.take(String(back[-1]["key"])) == "" and player.cargo_parts.size() == bag_parts + 1, "%s: it can be taken back out into the bag" % label)
	# Hold items that don't fit the loot grid stay put.
	check(ls.hold_to_source("nope") != "", "%s: an unknown hold key is refused" % label)
	ls.close_hold()
	ls.refresh()
	var ci := -1
	for i in player.cargo_parts.size():
		if player.cargo_parts[i] == "siege_body":
			ci = i
	if ci >= 0:
		player.cargo_parts.remove_at(ci)
		player.cargo_instances.remove_at(ci)
	player.cargo_layout.erase(ck)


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
	check(ls.hidden_keys().size() >= salvage0 - 1, "a wreck's parts start out unidentified too (%d of %d hidden)" % [ls.hidden_keys().size(), salvage0])
	ls.reveal_all()
	check(ls.source_entries().size() == salvage0, "loot grid lists the wreck's parts")
	var first: Dictionary = ls.source_entries()[0]
	var parts_before := player.cargo_parts.size()
	ls.take(String(first["key"]))
	check(ls.strip_job.is_empty() and enemy.salvage.size() == salvage0 - 1 and player.cargo_parts.size() == parts_before + 1 and player.cargo_parts.has(String(first["id"])), "a wreck part goes straight into the bag (no strip timer)")
	# Double-click a wreck part on the loot grid: instant, no hold.
	ls.refresh()
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)
	await _frames(1)
	if not ls.source_entries().is_empty():
		var nxt: Dictionary = ls.source_entries()[0]
		var dcell: Vector2i = ls.loot_grid.bag.rect_of(String(nxt["key"])).position
		var n0 := enemy.salvage.size()
		var p0 := player.cargo_parts.size()
		_double_click(ls.loot_grid, dcell)
		check(enemy.salvage.size() == n0 - 1 and player.cargo_parts.size() == p0 + 1 and ls.held.is_empty(), "double-clicking a wreck part stows it in the bag at once")
	# Tyler 12/18: you can stash things in a wreck and take them back out.
	var sp0 := player.cargo_parts.size()
	check(ls.put_back(String(player.cargo_entries()[0]["key"])) == "" and enemy.stash.size() == 1 and player.cargo_parts.size() == sp0 - 1, "you can stash things in a wreck")
	ls.refresh()
	var stashed: Array = ls.source_entries().filter(func(x: Dictionary) -> bool: return bool(x.get("stash", false)))
	check(stashed.size() == 1 and ls.take(String(stashed[0]["key"])) == "" and enemy.stash.is_empty() and player.cargo_parts.size() == sp0, "and take them back out")
	ls.refresh()
	_check_hold_to_source(ls, player, "wreck")
	await _test_wreck_take_all_skips(ls, enemy, player)
	await _test_wreck_take_all_after_drag(ls, enemy, player)
	# Full bag stops the strip queue instead of hanging
	var k := 0
	while player.cargo_bag().fits(Vector2i(1, 1)) and k < 60:
		player.add_cargo("scrap_rifle") if player.cargo_bag().fits(InvItems.part_size("scrap_rifle")) else LootVault.run_add_item("golden_gear", 5)
		k += 1
	ls.refresh()
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)
	ls.take_all()
	await _frames(3)
	check(ls.strip_job.is_empty() and ls._strip_queue.is_empty(), "a full bag ends the strip queue")
	var left := ls.source_entries()
	if not left.is_empty():
		var r := ls.take(String(left[0]["key"]))
		check(r.begins_with("No room") and ls.strip_job.is_empty(), "a full bag says no room (%s)" % r)
		ls.refresh()
		ls.reveal_all()  # skip the item-by-item search here (see _test_search)
		await _frames(1)
		var fk2 := String(ls.source_entries()[0]["key"])
		var n1 := enemy.salvage.size()
		_double_click(ls.loot_grid, ls.loot_grid.bag.rect_of(fk2).position)
		check(enemy.salvage.size() == n1 and ls.message_label.text.begins_with("No room"), "double-click with a full bag leaves it and says no room (%s)" % ls.message_label.text)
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
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)
	var queued := ls.take_all()
	check(queued >= 1 and ls.strip_job.is_empty(), "take all on a wreck strips what fits at once (%d queued)" % queued)
	var guard := 0
	while not ls.strip_job.is_empty() and guard < 10:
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
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)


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
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)
	var gk := ""
	for e in ls.source_entries():
		if String(e["id"]) == gun:
			gk = String(e["key"])
	# Drag the wreck's gun to column 3: cols 0-1 and 4-5 stay free for two
	# frames. Auto-placed (column 0) it would leave room for only one.
	check(ls.take(gk, Vector2i(3, 0), false) == "" and ls.strip_job.is_empty(), "dragging the gun to a cell takes it at once")
	var queued := ls.take_all()
	check(queued == 2 and ls._ta_left.is_empty(), "take all counts the dragged strip's cell, so both frames are queued (%d queued, left %s)" % [queued, ls._ta_left.values()])
	var guard := 0
	while not ls.strip_job.is_empty() and guard < 10:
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
	ls.reveal_all()  # skip the item-by-item search here (see _test_search)


## A left double-click on a grid cell, as Godot sends it (press with double_click).
func _double_click(g: Control, cell: Vector2i) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = (Vector2(cell) + Vector2(0.5, 0.5)) * g.cell_px
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	g._gui_input(ev)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = ev.position
	g._gui_input(up)
	ev.double_click = true
	g._gui_input(ev)
	up.position = ev.position
	g._gui_input(up)


# ------------------------------------------------------------------ search
## One tap of Interact searches a container (no hold, no search bar).
func _test_tap_opens(yard: Node3D, player: PlayerRobot) -> void:
	var box := LootContainer.create("locker")
	box.prefill([{"kind": "scrap", "amount": 5}])
	yard.add_child(box)
	box.global_position = player.global_position + Vector3(0.9, 0, 0)
	await _frames(2)
	check(player.loot_interact.world_target(null, null) == box, "the test locker is the interact target")
	check(box.search_time > 0.5, "the locker has a search time in the data (%.1f s), which a tap now skips" % box.search_time)
	var scrap0 := player.cargo_scrap
	Input.action_press("interact")
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release("interact")
	await _frames(1)
	check(box.is_searched and player.cargo_scrap == scrap0 + 5, "one tap of E opens a container right away (no hold)")
	box.queue_free()
	await _frames(1)


## The loot window search: grey tiles, one at a time, data-driven timing,
## taking mid-search, Take All skipping hidden items, close and reopen.
func _test_search(yard: Node3D, player: PlayerRobot) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var box := LootContainer.create("crate")
	box.prefill([
		{"kind": "item", "id": "copper_coil", "amount": 1},
		{"kind": "attachment", "instance": Attachments.make("drum_feeder")},
		{"kind": "item", "id": "brass_fittings", "amount": 1},
		{"kind": "part", "instance": Loot.make_instance("scrap_rifle", rng)},
	])
	yard.add_child(box)
	box.global_position = player.global_position + Vector3(1.5, 0, 0)
	player.loot_interact.open_container(box)
	var ls := LootScreen.new().setup(player, box)
	add_child(ls)
	await _frames(1)
	ls.set_process(false)  # drive the search clock by hand
	var all := ls.source_entries()
	var order := ls.hidden_keys()
	check(all.size() == 4 and order.size() == 4, "everything in the container starts unidentified (%d of %d)" % [order.size(), all.size()])
	check(ls.loot_grid.unknown.size() == 4, "the loot grid draws them as grey unknown tiles")
	var ok_order := true
	for i in range(1, order.size()):
		var a: Vector2i = ls.loot_grid.bag.rect_of(String(order[i - 1])).position
		var b: Vector2i = ls.loot_grid.bag.rect_of(String(order[i])).position
		if a.y > b.y or (a.y == b.y and a.x > b.x):
			ok_order = false
	check(ok_order, "search order is top-left first")
	var k0 := String(order[0])
	var k1 := String(order[1])
	var k2 := String(order[2])
	var k3 := String(order[3])
	# Hidden items can't be taken in any way.
	var n0 := box.contents.size()
	check(ls.take(k0) == LootScreen.STILL_SEARCHING and box.contents.size() == n0, "a hidden item can't be taken")
	check(not ls.pick_up("loot", k0) and ls.held.is_empty(), "a hidden item can't be picked up / dragged")
	check(ls.quick_take(k0) != "" and box.contents.size() == n0, "double-clicking a hidden item does nothing but say it's still searching")
	check(ls.take_all() == 0 and box.contents.size() == n0, "take all skips hidden items")
	# Data-driven timing: base + per_tier x tier.
	var cfg := LootScreen.reveal_cfg()
	var e0 := ls.entry_of("loot", k0)
	var want := float(cfg["base"]) + float(cfg["per_tier"]) * InvItems.tier_of(e0)
	var need0 := ls.reveal_time(e0)
	check(not cfg.is_empty() and is_equal_approx(need0, want / maxf(0.05, Perks.mult("search_speed"))), "reveal time comes from data/loot.json reveal (%.2f s)" % need0)
	ls._tick_reveal(need0 * 0.5)
	check(ls.is_hidden(k0) and ls._search_key == k0 and ls.loot_grid.searching_key == k0, "halfway: the first item is still being searched")
	check(not ls._find_src(k1).has("_search_t") and ls.hidden_keys().size() == 4, "one at a time: nothing else is being searched yet")
	ls._tick_reveal(need0 * 0.5 + 0.0001)
	check(not ls.is_hidden(k0) and ls.is_hidden(k1) and ls.hidden_keys().size() == 3, "after its time the first item is revealed, the rest still hidden")
	# Revealed: lootable right away while the next keeps searching.
	var need1 := ls.reveal_time(ls.entry_of("loot", k1))
	ls._tick_reveal(need1 * 0.5)
	var t1 := float(ls._find_src(k1).get("_search_t", 0.0))
	check(t1 > 0.0 and ls.is_hidden(k1), "the second item is mid-search")
	check(ls.quick_take(k0) == "" and box.contents.size() == n0 - 1, "a revealed item can be taken (double-click) while the search goes on")
	check(ls.is_hidden(k1) and is_equal_approx(float(ls._find_src(k1).get("_search_t", 0.0)), t1), "taking an item doesn't pause or reset the search")
	ls._tick_reveal(need1 * 0.5 + 0.0001)
	check(not ls.is_hidden(k1) and ls.is_hidden(k2), "the next item finishes on its own time")
	# Take all now takes only what's revealed.
	var c_before := box.contents.size()
	var took := ls.take_all()
	check(took == 1 and box.contents.size() == c_before - 1 and ls.is_hidden(k2) and ls.is_hidden(k3), "take all takes the revealed item and leaves hidden ones")
	# Close mid-search, reopen: progress is kept.
	var need2 := ls.reveal_time(ls.entry_of("loot", k2))
	ls._tick_reveal(need2 * 0.4)
	var t2 := float(ls._find_src(k2).get("_search_t", 0.0))
	ls.close()
	ls.queue_free()
	await _frames(3)
	var ls2 := LootScreen.new().setup(player, box)
	add_child(ls2)
	await _frames(1)
	ls2.set_process(false)
	check(ls2.is_hidden(k2) and ls2.is_hidden(k3) and ls2.hidden_keys().size() == 2, "reopening: revealed items stay revealed, hidden ones stay hidden")
	check(float(ls2._find_src(k2).get("_search_t", 0.0)) >= t2 - 0.0001, "reopening: the search resumes where it stopped (%.2f s in)" % t2)
	ls2._tick_reveal(need2 * 0.6 + 0.0001)
	check(not ls2.is_hidden(k2) and ls2.is_hidden(k3), "it finishes the interrupted item first, then moves on")
	# Real time: _process reveals the rest while the window is open.
	ls2.set_process(true)
	var guard := 0
	while not ls2.hidden_keys().is_empty() and guard < 300:
		await get_tree().process_frame
		guard += 1
	check(ls2.hidden_keys().is_empty(), "left open, the window reveals everything by itself")
	ls2.close()
	ls2.queue_free()
	box.queue_free()
	await _frames(2)


# ------------------------------------------------------------------ drop
## Dropping your own bag items from the loot window (button, G, drag out),
## stashing them in the container, and a fixed-size layout on hover. None
## of it may touch the container's hidden items or their search.
func _test_drop_and_stash(yard: Node3D, player: PlayerRobot) -> void:
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	player.cargo_layout.clear()
	var box := LootContainer.create("crate")
	box.prefill([
		{"kind": "item", "id": "copper_coil", "amount": 1},
		{"kind": "item", "id": "brass_fittings", "amount": 1},
	])
	yard.add_child(box)
	box.global_position = player.global_position + Vector3(1.5, 0, 0)
	player.loot_interact.open_container(box)
	var ls := LootScreen.new().setup(player, box)
	add_child(ls)
	await _frames(2)
	ls.set_process(false)
	var first := String(ls.hidden_keys()[0])
	ls._tick_reveal(0.2)
	var t0 := float(ls._find_src(first).get("_search_t", 0.0))
	var hidden0 := ls.hidden_keys().size()
	check(hidden0 == 2 and t0 > 0.0, "drop test: both container items hidden, the first mid-search")
	var pickups0 := get_tree().get_nodes_in_group("pickups").size()
	# 1. Drop button on a selected bag part.
	player.add_cargo("scrap_rifle")
	ls.refresh()
	var rk := ""
	for e in player.cargo_entries():
		if String(e["id"]) == "scrap_rifle":
			rk = String(e["key"])
	check(ls.drop_btn.disabled, "Drop is greyed out with nothing selected")
	ls._on_item_pressed(player.cargo_bag().rect_of(rk).position, rk, "bag")
	check(ls.sel_key == rk and not ls.drop_btn.disabled, "clicking a bag item selects it and enables Drop")
	ls.drop_btn.pressed.emit()
	await _frames(1)
	check(not player.cargo_parts.has("scrap_rifle") and get_tree().get_nodes_in_group("pickups").size() == pickups0 + 1, "Drop puts the part on the ground beside you")
	check(ls.hidden_keys().size() == hidden0 and is_equal_approx(float(ls._find_src(first).get("_search_t", 0.0)), t0) and box.contents.size() == 2, "dropping doesn't touch the container's hidden items or the search")
	# 2. G drops the selected item (a valuable: left behind).
	LootVault.run_add_item("golden_gear", 1)
	ls.refresh()
	var gk := ""
	for e in player.cargo_entries():
		if String(e["id"]) == "golden_gear":
			gk = String(e["key"])
	ls._on_item_pressed(Vector2i.ZERO, gk, "bag")
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_G
	ev.keycode = KEY_G
	ev.pressed = true
	ls._unhandled_input(ev)
	check(int(LootVault.run_items.get("golden_gear", 0)) == 0, "G drops the selected bag item")
	# 3. Drag a bag item off every grid: dropped.
	player.add_cargo("scrap_rifle")
	ls.refresh()
	await _frames(1)
	for e in player.cargo_entries():
		if String(e["id"]) == "scrap_rifle":
			rk = String(e["key"])
	var bg: Control = ls.bag_grid
	var from: Vector2i = bg.bag.rect_of(rk).position
	var p0: Vector2 = (Vector2(from) + Vector2(0.5, 0.5)) * bg.cell_px
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = p0
	bg._gui_input(press)
	var mv := InputEventMouseMotion.new()
	mv.position = p0 + Vector2(20, 0)
	mv.button_mask = MOUSE_BUTTON_MASK_LEFT
	bg._gui_input(mv)
	check(ls.held.get("key", "") == rk, "dragging a bag item lifts it")
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.position = Vector2(-5000, -5000)
	bg._gui_input(rel)
	await _frames(1)
	check(ls.held.is_empty() and not player.cargo_parts.has("scrap_rifle") and get_tree().get_nodes_in_group("pickups").size() == pickups0 + 2, "dragging a bag item out of the window drops it")
	# 4. Drag a bag item onto the container's grid: stashed inside.
	LootVault.run_add_item("golden_gear", 1)
	ls.refresh()
	await _frames(1)
	for e in player.cargo_entries():
		if String(e["id"]) == "golden_gear":
			gk = String(e["key"])
	var lg: Control = ls.loot_grid
	var spot := Vector2i(-1, -1)
	for y in lg.bag.height:
		for x in lg.bag.width:
			if spot == Vector2i(-1, -1) and lg.bag.can_place(Vector2i.ONE, x, y, false):
				spot = Vector2i(x, y)
	ls.pick_up("bag", gk)
	var gpos: Vector2 = lg.get_global_transform_with_canvas() * ((Vector2(spot) + Vector2(0.5, 0.5)) * lg.cell_px)
	check(ls.drop_held_at(gpos) == "" and box.contents.size() == 3 and int(LootVault.run_items.get("golden_gear", 0)) == 0, "dragging a bag item onto the container's grid stashes it inside")
	check(ls.hidden_keys().size() == hidden0 and is_equal_approx(float(ls._find_src(first).get("_search_t", 0.0)), t0), "stashing doesn't reveal or reset the hidden items (and your own item isn't hidden)")
	# 4b. "vs fitted" comparison: a revealed loot part, a hidden one.
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	box.keep_leftovers(box.contents + [{"kind": "part", "instance": Loot.make_instance("ion_laser", rng)}])
	ls.refresh()
	var pk := ""
	for e in ls.source_entries():
		if String(e["id"]) == "ion_laser":
			pk = String(e["key"])
	ls._on_item_pressed(Vector2i.ZERO, pk, "loot")
	check(ls.is_hidden(pk) and ls.compare_label.text.contains("Still searching"), "a hidden loot part shows no comparison yet")
	ls._find_src(pk)["_seen"] = true
	ls._on_item_pressed(Vector2i.ZERO, pk, "loot")
	check(ls.compare_label.text.contains("VS FITTED") and ls.compare_label.text.contains("L ARM"), "clicking a revealed loot weapon compares it with your arms")
	# 5. Hover never reflows the layout.
	var r_loot: Rect2 = lg.get_global_rect()
	var r_bag: Rect2 = bg.get_global_rect()
	var moved := false
	lg._set_hover(lg.bag.rect_of(first).position)
	await _frames(2)
	moved = moved or not lg.get_global_rect().is_equal_approx(r_loot) or not bg.get_global_rect().is_equal_approx(r_bag)
	ls.reveal_all()
	lg._set_hover(Vector2i(-1, -1))
	lg._set_hover(lg.bag.rect_of(first).position)
	await _frames(2)
	moved = moved or not lg.get_global_rect().is_equal_approx(r_loot) or not bg.get_global_rect().is_equal_approx(r_bag)
	lg._set_hover(Vector2i(-1, -1))
	await _frames(2)
	moved = moved or not lg.get_global_rect().is_equal_approx(r_loot) or not bg.get_global_rect().is_equal_approx(r_bag)
	check(not moved, "hovering items in the loot window never moves the grids")
	ls.close()
	ls.queue_free()
	box.queue_free()
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	player.cargo_layout.clear()
	await _frames(2)
