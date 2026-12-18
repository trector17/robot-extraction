extends Node
## C85: grid Sort (value / tier / size / type), Auto-pack and "best value
## that fits". GridSort maths on its own, then the mid-run inventory, the
## garage stash, the loot window (container and wreck) and the pad buttons.
##
## Run headless:  godot --headless --path . res://tests/grid_sort_test.tscn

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
	print("== Grid sort test ==")
	GameState.save_path = "user://grid_sort_test_save.json"
	LootVault.save_path = "user://grid_sort_test_loot.json"
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	GameState.deploying_junk = false
	_test_model()
	_test_pad()
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
	var player: PlayerRobot = yard.player
	await _test_run_inventory(player)
	await _test_loot_best(yard, player)
	await _test_loot_repack(yard, player)
	await _test_loot_big_first(yard, player)
	await _test_loot_partial_stack(yard, player)
	await _test_wreck_best(player)
	await _test_stash()
	SafeSave.remove_all(GameState.save_path)
	SafeSave.remove_all(LootVault.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _part(id: String, seed_n: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_n
	var inst := Loot.make_instance(id, rng)
	return {"key": String(inst["uid"]), "kind": "part", "id": id, "size": InvItems.part_size(id), "ref": inst}


func _top_left(bag: GridBag) -> String:
	return bag.key_at(Vector2i(0, 0))


# ------------------------------------------------------------------ model
func _test_model() -> void:
	var ids := ["light_frame", "scrap_rifle", "scout_wheels", "longsight_rifle", "kiln_hull"]
	var entries: Array = []
	for i in ids.size():
		entries.append(_part(String(ids[i]), 11 + i))
	entries.append({"key": "item:golden_gear:0", "kind": "item", "id": "golden_gear", "size": Vector2i.ONE, "ref": "golden_gear", "count": 2})
	entries.append(InvItems.attachment_entries([Attachments.make("drum_feeder")])[0])
	var best_v := -1
	var best_t := -1
	var best_a := -1
	for e in entries:
		best_v = maxi(best_v, GridSort.value_of(e))
		best_t = maxi(best_t, InvItems.tier_of(e))
		best_a = maxi(best_a, GridSort.area_of(e))
	var firsts := {}
	for m in GridSort.modes():
		var s := GridSort.sorted(entries, String(m))
		firsts[m] = s[0]
		var res := GridSort.sort_layout(10, 8, entries, String(m))
		var bag := GridBag.build(10, 8, entries, res["layout"])
		check(not bool(res["packed"]) and bag.overflow.is_empty() and _top_left(bag) == String(s[0]["key"]), "sort by %s puts %s top-left" % [m, InvItems.display_name(s[0])])
	check(GridSort.value_of(firsts["value"]) == best_v, "value sort leads with the most Credits (%d)" % best_v)
	check(InvItems.tier_of(firsts["tier"]) == best_t, "tier sort leads with the highest tier")
	check(GridSort.area_of(firsts["size"]) == best_a, "size sort leads with the biggest footprint")
	check(String(PartDB.get_part(String(firsts["type"]["id"])).get("slot", "")) == "chassis", "type sort leads with a chassis")
	var by_type := GridSort.sorted(entries, "type")
	check(String(by_type[-1]["kind"]) == "item" and String(by_type[-2]["kind"]) == "attachment", "type sort: parts, then mods, then valuables")
	check(GridSort.next_mode("value") == "tier" and GridSort.next_mode("type") == "value", "the sort button cycles value > tier > size > type")

	# Auto-pack: four 1x1s in the corners of a 4x4 leave no 4x3 space.
	var ones: Array = []
	for i in 4:
		ones.append({"key": "o%d" % i, "size": Vector2i.ONE})
	var corners := {"o0": [0, 0, false], "o1": [3, 0, false], "o2": [0, 3, false], "o3": [3, 3, false]}
	var cb := GridBag.build(4, 4, ones, corners)
	var free0 := GridSort.largest_free_rect(cb)
	var p := GridSort.auto_pack(4, 4, ones, corners)
	check(bool(p["changed"]) and int(p["free"]) == 12 and free0 == 8, "auto-pack frees one big block (%d -> %d cells)" % [free0, int(p["free"])])
	var again := GridSort.auto_pack(4, 4, ones, p["layout"])
	check(not bool(again["changed"]), "packing a packed bag changes nothing")
	# A 2x2 that can't fit until the bag is packed.
	var rif: Array = []
	for i in 3:
		rif.append({"key": "r%d" % i, "size": Vector2i(1, 2)})
	var spread := {"r0": [1, 0, false], "r1": [3, 0, false], "r2": [5, 0, false]}
	var sb := GridBag.build(6, 2, rif, spread)
	check(not sb.fits(Vector2i(2, 2)), "spread-out guns leave no 2x2 hole")
	var sp := GridSort.auto_pack(6, 2, rif, spread)
	check(GridBag.build(6, 2, rif, sp["layout"]).fits(Vector2i(2, 2)), "after auto-pack a 2x2 fits")
	# Too tight to sort: falls back to a pack that keeps everything.
	var tight: Array = [{"key": "a", "size": Vector2i(1, 1)}, {"key": "b", "size": Vector2i(1, 1)}, {"key": "c", "size": Vector2i(2, 2)}]
	var ts := GridSort.sort_layout(3, 2, tight, "type")
	check(GridBag.build(3, 2, tight, ts["layout"]).overflow.is_empty() and (ts["layout"] as Dictionary).size() == 3, "a full bag still keeps every item when sorted")
	# Best value takes the part of a valuable stack that fits, not nothing.
	var per := InvItems.stack_size("golden_gear")
	var one_free := GridBag.build(2, 1, [{"key": "x", "size": Vector2i.ONE}], {"x": [0, 0, false]})
	var big_stack := {"key": "item:golden_gear:9", "kind": "item", "id": "golden_gear", "size": Vector2i.ONE, "ref": "golden_gear", "count": per * 2}
	var bf := GridSort.best_fit(one_free, [{"key": "x", "size": Vector2i.ONE}], [big_stack])
	check((bf["keys"] as Array).has("item:golden_gear:9") and int(bf["counts"]["item:golden_gear:9"]) == per and int(bf["value"]) == GridSort.value_of(big_stack) / 2, "best value takes the %d of %d gears that fit (%s)" % [per, per * 2, bf])
	check((bf["skipped"] as Array).has("item:golden_gear:9"), "a stack taken in part still counts as left behind")


func _test_pad() -> void:
	var nav := PadGridNav.new()
	var hits := {"sort": 0, "pack": 0}
	nav.grids_fn = func() -> Array: return []
	nav.on_sort = func() -> void: hits["sort"] += 1
	nav.on_pack = func() -> void: hits["pack"] += 1
	var r3 := InputEventJoypadButton.new()
	r3.button_index = JOY_BUTTON_RIGHT_STICK
	r3.pressed = true
	var l3 := InputEventJoypadButton.new()
	l3.button_index = JOY_BUTTON_LEFT_STICK
	l3.pressed = true
	check(nav.handle(r3) and nav.handle(l3) and hits["sort"] == 1 and hits["pack"] == 1, "pad R3 sorts and L3 packs")


func _clear_bag(player: PlayerRobot, capacity: int) -> void:
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	player.cargo_attachments.clear()
	player.cargo_layout.clear()
	LootVault.run_items.clear()
	player.cargo_capacity = capacity


func _cargo_key(player: PlayerRobot, id: String, skip: Array = []) -> String:
	for e in player.cargo_entries():
		if String(e["id"]) == id and not skip.has(String(e["key"])):
			return String(e["key"])
	return ""


# ------------------------------------------------------------------ inventory
func _test_run_inventory(player: PlayerRobot) -> void:
	_clear_bag(player, 12)
	for i in 3:
		player.add_cargo("scrap_rifle", Loot.make_instance("scrap_rifle", RandomNumberGenerator.new()))
	player.add_cargo("light_frame", _part("light_frame", 5)["ref"])
	player.add_cargo("longsight_rifle", _part("longsight_rifle", 6)["ref"])
	LootVault.run_add_item("golden_gear", 1)
	var scr := InventoryScreen.new().setup_run(player)
	add_child(scr)
	await _frames(2)
	check(scr.sort_btn != null and scr.sort_btn.text.begins_with("SORT: VALUE") and scr.pack_btn != null, "the bag has Sort and Auto-pack buttons")
	var used := scr.sort_grid()
	var bag := player.cargo_bag()
	var best := ""
	var bv := -1
	for e in player.cargo_entries():
		if GridSort.value_of(e) > bv:
			bv = GridSort.value_of(e)
			best = String(e["key"])
	check(used == "value" and _top_left(bag) == best, "Sort puts the most valuable thing top-left")
	check(scr.sort_btn.text.begins_with("SORT: TIER") and scr.message_label.text.begins_with("Sorted by value"), "the button moves on to tier (%s)" % scr.message_label.text)
	scr.sort_grid()
	scr.sort_grid()
	var tsort := scr.sort_grid()
	check(tsort == "type" and String(PartDB.get_part(String(CargoOps.entry(player, _top_left(player.cargo_bag()))["id"])).get("slot", "")) == "chassis", "type sort puts the chassis first")
	# Scatter the guns, then pack.
	var guns: Array = []
	for e in player.cargo_entries():
		if String(e["id"]) == "scrap_rifle":
			guns.append(String(e["key"]))
	var lay := {}
	var cols := [1, 3, 5]
	for i in guns.size():
		lay[guns[i]] = [cols[i], 2, false]
	for e in player.cargo_entries():
		if not guns.has(String(e["key"])):
			lay.erase(String(e["key"]))
	player.cargo_layout = lay
	scr.refresh()
	var before := GridSort.largest_free_rect(player.cargo_bag())
	check(scr.auto_pack(), "Auto-pack moves things")
	var after := GridSort.largest_free_rect(player.cargo_bag())
	check(after > before and player.cargo_bag().overflow.is_empty(), "Auto-pack leaves a bigger free space (%d -> %d)" % [before, after])
	check(not scr.auto_pack() and scr.message_label.text.contains("Already"), "a packed bag says so")
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_T
	ev.pressed = true
	var mode0 := scr.sort_mode
	scr._unhandled_input(ev)
	check(scr.sort_mode == GridSort.next_mode(mode0), "T sorts from the keyboard")
	scr.queue_free()
	await _frames(1)


# ------------------------------------------------------------------ loot
func _box(yard: Node3D, player: PlayerRobot, contents: Array) -> LootContainer:
	var box := LootContainer.create("crate")
	box.prefill(contents)
	yard.add_child(box)
	box.global_position = player.global_position + Vector3(1.5, 0, 0)
	player.loot_interact.open_container(box)
	return box


## A 6x2 bag with a 2x2 hole: best value picks the worth-most of a frame,
## wheels or two guns (Take All would grab the biggest first).
func _test_loot_best(yard: Node3D, player: PlayerRobot) -> void:
	_clear_bag(player, 6)
	check(player.cargo_grid_dims() == Vector2i(6, 2), "test bag is 6 x 2")
	for i in 4:
		player.add_cargo("scrap_rifle")
	var frame := _part("light_frame", 21)
	var wheels := _part("scout_wheels", 22)
	var g1 := _part("longsight_rifle", 23)
	var g2 := _part("longsight_rifle", 24)
	check(InvItems.part_size("longsight_rifle") == Vector2i(1, 2), "test guns are 1x2")
	var vf := GridSort.value_of(frame)
	var vw := GridSort.value_of(wheels)
	var vg := GridSort.value_of(g1) + GridSort.value_of(g2)
	var want := maxi(vf, maxi(vw, vg))
	var box := _box(yard, player, [
		{"kind": "part", "instance": frame["ref"]}, {"kind": "part", "instance": wheels["ref"]},
		{"kind": "part", "instance": g1["ref"]}, {"kind": "part", "instance": g2["ref"]},
		{"kind": "part", "instance": LootInteract.plain_instance("junk_wheels")}])
	var ls := LootScreen.new().setup(player, box)
	add_child(ls)
	await _frames(2)
	ls.reveal_all()  # items start unidentified; skip the search here
	check(ls.best_btn != null and not ls.best_btn.disabled and ls.pack_btn != null, "the loot window has Best value and Pack buttons")
	var v0 := _bag_value(player)
	var n := ls.take_best()
	var gained := _bag_value(player) - v0
	check(n >= 1 and gained == want, "best value took the most Credits that fit (%d, best of frame %d / wheels %d / guns %d)" % [gained, vf, vw, vg])
	check(ls.message_label.text.begins_with("Took the best"), "it says what it took (%s)" % ls.message_label.text)
	check(box.contents.size() >= 2, "the rest stays in the container")
	ls.close()
	ls.queue_free()
	await _frames(1)


func _bag_value(player: PlayerRobot) -> int:
	var v := 0
	for e in player.cargo_entries():
		v += GridSort.value_of(e)
	return v


## Guns spread so no 2x2 hole is left: best value repacks the bag first.
func _test_loot_repack(yard: Node3D, player: PlayerRobot) -> void:
	_clear_bag(player, 6)
	var keys: Array = []
	for c in [1, 3, 5]:
		player.add_cargo("scrap_rifle")
		var k := _cargo_key(player, "scrap_rifle", keys)
		keys.append(k)
		CargoOps.move(player, k, Vector2i(c, 0), false)
	check(not player.cargo_bag().fits(Vector2i(2, 2)), "spread guns block a 2x2")
	var frame := _part("light_frame", 31)
	var box := _box(yard, player, [{"kind": "part", "instance": frame["ref"]}])
	var ls := LootScreen.new().setup(player, box)
	add_child(ls)
	await _frames(2)
	ls.reveal_all()  # items start unidentified; skip the search here
	check(ls.take_best() == 1 and player.cargo_parts.has("light_frame"), "best value repacks the bag to fit the frame")
	check(ls.message_label.text.contains("Repacked"), "and says it repacked (%s)" % ls.message_label.text)
	# Pack button on its own
	_clear_bag(player, 6)
	keys.clear()
	for c in [1, 3, 5]:
		player.add_cargo("scrap_rifle")
		var k2 := _cargo_key(player, "scrap_rifle", keys)
		keys.append(k2)
		CargoOps.move(player, k2, Vector2i(c, 0), false)
	ls.refresh()
	check(ls.pack_bag() and player.cargo_bag().fits(Vector2i(2, 2)), "Pack in the loot window frees a 2x2")
	ls.close()
	ls.queue_free()
	await _frames(1)


## A valuable 1x1 must not land in the only 2x2 hole and lock out a part
## that also fits: the pick is checked and taken biggest first.
func _test_loot_big_first(yard: Node3D, player: PlayerRobot) -> void:
	_clear_bag(player, 9)
	check(player.cargo_grid_dims() == Vector2i(6, 3), "test bag is 6 x 3")
	var spots := [[0, 0, false], [1, 0, false], [2, 0, false], [3, 0, false], [1, 2, true], [3, 2, true]]
	var keys: Array = []
	for sp in spots:
		player.add_cargo("scrap_rifle")
		var k := _cargo_key(player, "scrap_rifle", keys)
		keys.append(k)
		CargoOps.move(player, k, Vector2i(int(sp[0]), int(sp[1])), bool(sp[2]))
	var b := player.cargo_bag()
	check(b.used_cells() == 12 and b.can_place(Vector2i(2, 2), 4, 0, false), "only one 2x2 hole is left")
	var hull := _part("kiln_hull", 51)
	var box := _box(yard, player, [{"kind": "item", "id": "golden_gear", "amount": 1}, {"kind": "part", "instance": hull["ref"]}])
	var ls := LootScreen.new().setup(player, box)
	add_child(ls)
	await _frames(2)
	ls.reveal_all()  # items start unidentified; skip the search here
	ls.take_best()
	check(box.contents.is_empty() and player.cargo_parts.has("kiln_hull") and int(LootVault.run_items.get("golden_gear", 0)) == 1, "best value fits both the gear and the hull (%s)" % ls.message_label.text)
	ls.close()
	ls.queue_free()
	await _frames(1)


## Only part of a valuable stack fits: best value takes that much (as Take
## does) instead of leaving the whole stack behind.
func _test_loot_partial_stack(yard: Node3D, player: PlayerRobot) -> void:
	_clear_bag(player, 6)
	var dims := player.cargo_grid_dims()
	var cells := dims.x * dims.y
	# 1x2 guns, then one-cell stacks, until a single cell is left.
	while player.cargo_bag().used_cells() < cells - 2 and player.can_stow_part("scrap_rifle"):
		player.add_cargo("scrap_rifle")
	while player.cargo_bag().used_cells() < cells - 1:
		LootVault.run_add_item("copper_coil", InvItems.stack_size("copper_coil"))
	check(player.cargo_bag().used_cells() == cells - 1, "the bag has one cell left (%d of %d used)" % [player.cargo_bag().used_cells(), cells])
	var per := InvItems.stack_size("golden_gear")
	var box := _box(yard, player, [{"kind": "item", "id": "golden_gear", "amount": per * 2}])
	var ls := LootScreen.new().setup(player, box)
	add_child(ls)
	await _frames(2)
	ls.reveal_all()  # items start unidentified; skip the search here
	var n := ls.take_best()
	var left := int(box.contents[0].get("amount", 0)) if box.contents.size() == 1 else -1
	check(n == 1 and int(LootVault.run_items.get("golden_gear", 0)) == per and left == per, "best value takes the %d gears that fit and leaves %d (%s)" % [per, left, ls.message_label.text])
	ls.close()
	ls.queue_free()
	await _frames(1)


func _test_wreck_best(player: PlayerRobot) -> void:
	var enemy: Robot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		enemy = e as Robot
		break
	check(enemy != null, "an enemy to wreck")
	if enemy == null:
		return
	enemy.global_position = player.global_position + Vector3(0, 0, -2.0)
	enemy.die()
	_clear_bag(player, 6)
	for i in 4:
		player.add_cargo("scrap_rifle")
	var g := _part("longsight_rifle", 41)
	enemy.salvage = [{"slot": "chassis", "id": "light_frame", "instance": _part("light_frame", 42)["ref"]},
		{"slot": "right_arm", "id": "longsight_rifle", "instance": g["ref"]},
		{"slot": "left_arm", "id": "longsight_rifle", "instance": _part("longsight_rifle", 43)["ref"]}]
	var ls := LootScreen.new().setup(player, enemy)
	add_child(ls)
	await _frames(2)
	ls.reveal_all()  # items start unidentified; skip the search here
	var q := ls.take_best()
	# Parts come off a wreck at once (no strip timer, Tyler 12/16).
	check(q >= 1 and ls.strip_job.is_empty(), "best value on a wreck strips the best parts at once (%d)" % q)
	var guard := 0
	while not ls.strip_job.is_empty() and guard < 10:
		ls.strip_job["t"] = 999.0
		await _frames(2)
		guard += 1
	check(player.cargo_parts.size() == 4 + q and ls._strip_queue.is_empty(), "the chosen parts were stripped into the bag")
	ls.close()
	ls.queue_free()
	await _frames(1)


# ------------------------------------------------------------------ stash
func _test_stash() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for id in ["light_frame", "scrap_rifle", "longsight_rifle", "scout_wheels", "kiln_hull"]:
		GameState.add_part(id)
	var scr := InventoryScreen.new().setup_garage()
	add_child(scr)
	await _frames(2)
	var entries := InvItems.stash_entries()
	check(entries.size() >= 3, "stash has things to sort (%d)" % entries.size())
	scr.sort_grid("value")
	var bag := InvItems.stash_bag(InvItems.stash_entries(), GameState.stash_layout)
	var bv := -1
	for e in InvItems.stash_entries():
		bv = maxi(bv, GridSort.value_of(e))
	var tl := ""
	for e in InvItems.stash_entries():
		if String(e["key"]) == _top_left(bag):
			tl = String(e["key"])
			check(GridSort.value_of(e) == bv, "stash sorted by value: top-left is worth the most (%d)" % bv)
	check(tl != "" and bag.overflow.is_empty(), "every stash item is still placed")
	scr.auto_pack()
	bag = InvItems.stash_bag(InvItems.stash_entries(), GameState.stash_layout)
	check(bag.overflow.is_empty() and bag.items.size() == InvItems.stash_entries().size(), "stash auto-pack keeps every item")
	scr.queue_free()
	await _frames(1)
