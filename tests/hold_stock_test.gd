extends Node
## Playtest feedback 12/19 on chassis holds (HoldStock):
##   - extracting unpacks every carried hold, nested ones too, into the stash;
##     nothing is lost or doubled, and a hold stowed at home stays as it was
##   - quick-take tops up part-filled stacks in holds before using bag cells,
##     also with a full bag, and never past the stack size
##   - keys stowed in a hold open rooms; tools stowed in one reach the rack
## Run headless:  godot --headless --path . res://tests/hold_stock_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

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
	print("== Hold stock test ==")
	GameState.save_path = "user://hold_stock_test_save.json"
	LootVault.save_path = "user://hold_stock_test_loot.json"
	HubState.save_path = "user://hold_stock_test_hub.json"
	Customize.save_path = "user://hold_stock_test_custom.json"
	await _test_extract()
	await _test_sever()
	await _test_quick_take()
	await _test_keys()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _world() -> DeployWorld:
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	return w


func _close(w: Node) -> void:
	w.queue_free()
	await _frames(5)


func _item(id: String, n: int) -> Dictionary:
	return {"kind": "item", "id": id, "count": n, "size": Vector2i.ONE}


func _part(id: String, inst: Dictionary = {}) -> Dictionary:
	return {"kind": "part", "id": id, "ref": inst if not inst.is_empty() else LootInteract.plain_instance(id), "size": InvItems.part_size(id)}


func _add(counts: Dictionary, id: String, n: int) -> void:
	counts[id] = int(counts.get(id, 0)) + n


## {id: how many} for parts, mods (loose and mounted) and items in `insts`
## and everything inside their holds.
func _tally(insts: Array, items: Dictionary, atts: Array) -> Dictionary:
	var out := {}
	for id in items:
		_add(out, String(id), int(items[id]))
	for a in atts:
		_add(out, String(a["id"]), 1)
	for inst in insts:
		_add(out, String(inst["id"]), 1)
		for m in Attachments.mods_of(inst).values():
			_add(out, String(m["id"]), 1)
		if not Holds.is_empty(inst):
			var hd := Holds.data_of(inst)
			var inner := _tally(hd["parts"], hd["items"], hd["atts"])
			for id in inner:
				_add(out, id, inner[id])
	return out


func _home() -> Dictionary:
	var out := _tally(GameState.inventory, LootVault.items, GameState.attachments)
	for t in LootVault.tools:
		_add(out, String(t), (LootVault.tools[t] as Array).size())
	return out


func _test_extract() -> void:
	print("-- extract unpacks every hold")
	var w := await _world()
	var p := w.player
	# At home: a chassis the player filled on purpose.
	var stowed := GameState.get_instance(GameState.add_part("siege_body"))
	Holds.put(stowed, _item("data_shard", 2))
	Holds.put(stowed, _part("buzz_saw"))
	LootVault.add_item("golden_gear", 4)
	# In the bag: a found hull holding loot, with a filled frame inside it
	# (holds refuse a chassis today, so it is put there by hand).
	p.add_cargo("brawler_hull")
	var hull: Dictionary = p.cargo_instances[-1]
	Holds.put(hull, _item("golden_gear", 4))
	Holds.put(hull, _item("rust_key", 1))
	Holds.put(hull, _item("pry_bar", 1))
	var lens := Attachments.make("ranging_lens")
	lens["found"] = true
	Holds.put(hull, {"kind": "attachment", "id": "ranging_lens", "ref": lens, "size": Vector2i.ONE})
	var rifle := GameState.make_instance("scrap_rifle", 0.8)
	rifle["uid"] = Loot.new_uid()
	rifle["mods"] = {"muzzle": {"uid": "x1", "id": "flash_baffle", "found": true}}
	Holds.put(hull, _part("scrap_rifle", rifle))
	var inner := LootInteract.plain_instance("light_frame")
	Holds.put(inner, _item("golden_gear", 2))
	Holds.put(inner, _part("buzz_saw"))
	(Holds.data_of(hull)["parts"] as Array).append(inner)
	LootVault.run_add_item("golden_gear", 1)
	# The player's own gun, swapped off mid-run and stowed in the hull too.
	var own_uid := String(GameState.equipped["weapon_r"])
	var own_id := String(GameState.get_instance(own_uid)["id"])
	p.add_cargo("scrap_rifle")
	check(FieldSwap.wear(p, String(p.cargo_instances[-1]["uid"]), "weapon_r") == "", "swap your own gun off in the field")
	for i in p.cargo_instances.size():
		if String(p.cargo_instances[i]["uid"]) == own_uid:
			(Holds.data_of(hull)["parts"] as Array).append(p.cargo_instances[i])
			p.cargo_parts.remove_at(i)
			p.cargo_instances.remove_at(i)
			break

	var before := _home()
	var carried := _tally(p.cargo_instances, LootVault.run_items, p.cargo_attachments)
	_add(carried, "scrap_rifle", 1)  # the found gun being worn
	_add(carried, own_id, -1)        # already counted at home
	var tracker := RunTracker.new()
	tracker.player = p
	var tiers: Array = tracker.counts(true)["parts"]
	tracker.free()
	check(tiers.size() >= 3, "run XP sees the parts in the hull before it is unpacked (%d)" % tiers.size())

	w.end_run(true)
	var want := before.duplicate()
	for id in carried:
		_add(want, id, carried[id])
	var after := _home()
	for id in want.keys() + after.keys():
		if int(want.get(id, 0)) != int(after.get(id, 0)):
			check(false, "%s: %d expected at home, %d there" % [id, int(want.get(id, 0)), int(after.get(id, 0))])
	check(want.size() > 0 and after.values().reduce(func(a: int, b: int) -> int: return a + b) == want.values().reduce(func(a: int, b: int) -> int: return a + b), "everything carried is home exactly once")
	check(HoldStock.home_containers() == [stowed] and Holds.count(stowed) == 2, "only the chassis filled at home still holds something, untouched")
	check(LootVault.item_count("golden_gear") == 11, "gears from the bag, both holds and the Vault are one pile (%d)" % LootVault.item_count("golden_gear"))
	check(LootVault.item_count("rust_key") == 1 and LootVault.tool_charges("pry_bar") > 0, "the key is in the stash, the tool on the rack")
	check(GameState.inventory.filter(func(i: Dictionary) -> bool: return String(i["uid"]) == own_uid).size() == 1, "your own gun is still one record")
	var uids := {}
	for i in GameState.inventory:
		uids[String(i["uid"])] = true
	check(uids.size() == GameState.inventory.size(), "every part has its own uid")
	check(not GameState.inventory.any(func(i: Dictionary) -> bool: return i.has("plain")) and not JSON.stringify(GameState.inventory).contains("\"found\""), "parts and mods are secured")
	var rep := GameState.last_report
	check(rep.count("Brawler Hull") == 1 and rep.count("Light Frame") == 1 and rep.contains("7x Golden Gear") and not rep.contains("[holding"), "the report lists each thing once: %s" % rep)
	GameState.save_game()
	LootVault.save_game()
	GameState.load_game()
	LootVault.load_game()
	check(_home() == after, "the same things are there after a save and load")
	await _close(w)


func _test_sever() -> void:
	print("-- sever still loses the hold")
	var w := await _world()
	w.player.add_cargo("brawler_hull")
	Holds.put(w.player.cargo_instances[-1], _item("rust_key", 2))
	var parts0 := GameState.inventory.size()
	w.end_run(false)
	check(GameState.inventory.size() <= parts0 and LootVault.item_count("rust_key") == 0, "a severed link loses the chassis and the keys in it")
	await _close(w)
	check(Keyring.count("rust_key") == 0, "back home the lost keys don't count")


func _gears(inst: Dictionary) -> int:
	return HoldStock.count([inst], "golden_gear")


## A loot window on a box with the given drops, everything revealed.
func _loot(w: DeployWorld, drops: Array) -> LootScreen:
	var box := LootContainer.create("crate")
	box.prefill(drops)
	w.add_child(box)
	box.global_position = w.player.global_position + Vector3(1.5, 0, 0)
	w.player.loot_interact.open_container(box)
	var ls := LootScreen.new().setup(w.player, box)
	add_child(ls)
	await _frames(2)
	ls.reveal_all()
	return ls


func _key(ls: LootScreen, id: String) -> String:
	ls.refresh()
	for e in ls.source_entries():
		if String(e["id"]) == id:
			return String(e["key"])
	return ""


func _test_quick_take() -> void:
	print("-- quick-take tops up stacks in holds")
	var w := await _world()
	var p := w.player
	var per := InvItems.stack_size("golden_gear")
	p.add_cargo("brawler_hull")
	var hull: Dictionary = p.cargo_instances[-1]
	Holds.put(hull, _item("golden_gear", 2))
	var ls := await _loot(w, [{"kind": "item", "id": "golden_gear", "amount": 1}])
	check(ls.quick_take(_key(ls, "golden_gear")) == "" and _gears(hull) == 3 and not LootVault.run_items.has("golden_gear"), "a gear joins the stack in the carried chassis, not the bag")
	check(String(ls.message_label.text).contains("Brawler Hull"), "the window says where it went (%s)" % ls.message_label.text)
	# More than the stack has room for: the rest takes a bag cell.
	(ls.source as LootContainer).keep_leftovers([{"kind": "item", "id": "golden_gear", "amount": 4}])
	ls.refresh()  # reveal_all reads the window's grid
	ls.reveal_all()
	check(ls.quick_take(_key(ls, "golden_gear")) == "" and _gears(hull) == per and int(LootVault.run_items["golden_gear"]) == 3 + 4 - per, "the stack stops at %d, the rest goes in the bag" % per)
	# Dragging to a bag cell is the player's choice: it stays in the bag.
	Holds.take(hull, Holds.KEY_PREFIX + "item:golden_gear:0")
	Holds.put(hull, _item("golden_gear", 1))
	LootVault.run_items.erase("golden_gear")
	(ls.source as LootContainer).keep_leftovers([{"kind": "item", "id": "golden_gear", "amount": 1}])
	ls.refresh()  # reveal_all reads the window's grid
	ls.reveal_all()
	var spot := p.cargo_bag().find_spot(Vector2i.ONE)
	check(ls.take(_key(ls, "golden_gear"), Vector2i(int(spot["x"]), int(spot["y"]))) == "" and int(LootVault.run_items.get("golden_gear", 0)) == 1 and _gears(hull) == 1, "a gear dragged to a bag cell stays in the bag")
	LootVault.run_items.erase("golden_gear")
	# Deeper nesting (by hand: holds refuse a chassis today) and a full bag.
	var inner := LootInteract.plain_instance("light_frame")
	Holds.put(inner, _item("golden_gear", 3))
	(Holds.data_of(hull)["parts"] as Array).append(inner)
	(Holds.data_of(hull)["items"] as Dictionary).erase("golden_gear")
	var guard := 0
	while p.stowable_items("copper_coil", 1) > 0 and guard < 400:
		LootVault.run_add_item("copper_coil", 1)
		guard += 1
	check(p.cargo_bag().find_spot(Vector2i.ONE).is_empty(), "the bag has no free cell")
	for how in ["double-click", "take all", "best value"]:
		Holds.data_of(inner)["items"]["golden_gear"] = 3
		(ls.source as LootContainer).keep_leftovers([{"kind": "item", "id": "golden_gear", "amount": 5}])
		ls.refresh()  # reveal_all reads the window's grid
		ls.reveal_all()
		var key := _key(ls, "golden_gear")
		match how:
			"double-click":
				ls.quick_take(key)
			"take all":
				ls.take_all()
			"best value":
				ls.take_best()
		var left := 0
		for d in (ls.source as LootContainer).contents:
			left += int(d["amount"])
		check(_gears(inner) == per and left == 3 + 5 - per and not LootVault.run_items.has("golden_gear"), "%s with a full bag fills the nested stack and leaves the rest (%d in, %d left)" % [how, _gears(inner), left])
	# The same rule without the window (dig sites, supply drops).
	Holds.data_of(inner)["items"]["golden_gear"] = 3
	var rest := LootInteract.give_drops(p, [{"kind": "item", "id": "golden_gear", "amount": 3}], null)
	check(_gears(inner) == per and int(rest[0]["amount"]) == 3 + 3 - per, "drops handed over directly top it up too")
	(ls.source as LootContainer).keep_leftovers([{"kind": "item", "id": "golden_gear", "amount": 1}])
	ls.refresh()  # reveal_all reads the window's grid
	ls.reveal_all()
	check(ls.quick_take(_key(ls, "golden_gear")) != "" and _gears(inner) == per, "with every stack full and no cell it is refused")
	ls.close()
	ls.queue_free()
	await _close(w)


func _test_keys() -> void:
	print("-- keys in holds")
	var w := await _world()
	var p := w.player
	var home := GameState.get_instance(GameState.add_part("siege_body"))
	check(Keyring.key_for_tier(2) == "", "no key yet")
	Holds.put(home, _item("brass_key", 1))
	check(Keyring.key_for_tier(2) == "brass_key", "a key in a stashed chassis counts like the keyring at home")
	LootVault.add_item("brass_key", 1)
	p.add_cargo("brawler_hull")
	var hull: Dictionary = p.cargo_instances[-1]
	var inner := LootInteract.plain_instance("light_frame")
	Holds.put(inner, _item("brass_key", 1))
	(Holds.data_of(hull)["parts"] as Array).append(inner)
	LootVault.run_add_item("brass_key", 1)
	check(Keyring.count("brass_key") == 4, "bag, nested hold, Vault and stashed chassis are all counted (%d)" % Keyring.count("brass_key"))
	var room: LockedRoom = null
	for r in get_tree().get_nodes_in_group(LockedRoom.GROUP):
		if not (r as LockedRoom).is_quest() and (r as LockedRoom).tier == 2 and not (r as LockedRoom).is_open:
			room = r
			break
	LootVault.run_items.erase("brass_key")
	if room != null:
		check(room.unlock(p) and Holds.is_empty(inner), "a locked room opens with the key in the nested hold")
	else:
		check(Keyring.consume("brass_key") and Holds.is_empty(inner), "the key in the nested hold is spent first")
	check(LootVault.item_count("brass_key") == 1 and Keyring.count("brass_key") == 2, "the keys at home are left alone")
	check(Keyring.consume("brass_key") and LootVault.item_count("brass_key") == 0 and Keyring.count("brass_key") == 1, "then the Vault key")
	check(Keyring.consume("brass_key") and Holds.is_empty(home) and not Keyring.consume("brass_key"), "then the one in the stashed chassis, and then none is left")
	Holds.put(home, _item("brass_key", 2))
	GameState.save_game()
	GameState.load_game()
	check(Keyring.count("brass_key") == 2, "stowed keys survive a save and load")
	await _close(w)
