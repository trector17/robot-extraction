extends Node
## C29 haul value and stakes: the in-run "Haul ~N Cr" (HUD + loot window),
## "At stake" on LINK IN and the Red Yard gate (prompt + sign), and the
## loot window's value per cell and better/worse-than-fitted marks. Every
## figure must be VendorLogic.instance_price / Loot.item_sell_value.
##
## Run headless:  godot --headless --path . res://tests/haul_value_test.tscn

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
	GameState.save_path = "user://haul_value_test_save.json"
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	_test_format()
	_test_stakes()
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
	var player: PlayerRobot = yard.player
	await _test_haul(player)
	_test_holds(player)
	_test_compare(player)
	await _test_loot_window(yard, player)
	await _test_gate_sign(player)
	SafeSave.remove_all(GameState.save_path)
	print("\n%d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_format() -> void:
	check(HaulValue.cr(0) == "0" and HaulValue.cr(999) == "999" and HaulValue.cr(1234) == "1,234" and HaulValue.cr(1234567) == "1,234,567", "Credits format with thousands commas")


func _inst(id: String, cond: float = 1.0, refine: int = 0) -> Dictionary:
	return {"uid": Loot.new_uid(), "id": id, "condition": cond, "stars": 0, "refine": refine, "affixes": []}


func _test_stakes() -> void:
	var mid := MapDB.default_map()
	# Fitted at stake = exactly the parts RunGuard's death rule would take, at Gearhead's price.
	var rules: Dictionary = MapDB.death_rules(mid, "red").duplicate()
	rules["recall_tags"] = int(rules.get("recall_tags", 0)) + RunGuard.spare_tags()
	var insts := GameState.equipped_instances()
	var expect := 0
	for c in MapDB.equipped_losses(rules, GameState.loadout, GameState.active_recall_slots()):
		expect += VendorLogic.instance_price(insts[String(c["slot"])])
	var f := HaulValue.fitted_at_stake(mid, "red")
	check(f == expect and f > 0, "Red Yard fitted at stake = lost parts at Gearhead's prices (%d)" % f)
	check(HaulValue.fitted_at_stake(mid, "outer") == 0, "Outer Yard death never costs fitted parts")
	var line := HaulValue.link_in_line(mid)
	check(String(line[0]) == "At stake: %s Cr fitted in the Red Yard" % HaulValue.cr(f), "LINK IN line: %s" % line[0])
	check(String(line[1]).contains("Outer Yard") and String(line[1]).contains("Recall"), "LINK IN tooltip explains both zones")


func _test_haul(player: PlayerRobot) -> void:
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	LootVault.run_items.clear()
	check(HaulValue.haul(player) == 0, "empty bag: haul 0")
	var a := _inst("ion_laser", 0.8)
	var b := _inst("slug_cannon", 1.0)
	player.add_cargo("ion_laser", a)
	player.add_cargo("slug_cannon", b)
	LootVault.run_items["data_shard"] = 2
	var expect := VendorLogic.instance_price(a) + VendorLogic.instance_price(b) + 2 * Loot.item_sell_value("data_shard")
	check(HaulValue.haul(player) == expect, "haul = parts at Gearhead's + valuables (%d = %d)" % [HaulValue.haul(player), expect])
	check(HaulValue.haul_text(player) == "Haul ~%s Cr" % HaulValue.cr(expect), "haul text: %s" % HaulValue.haul_text(player))
	# Your own part carried after a field swap isn't haul.
	player.field_owned[String(a["uid"])] = true
	check(HaulValue.haul(player) == expect - VendorLogic.instance_price(a), "your own field-swapped part isn't counted as haul")
	player.field_owned.clear()
	# A plain stripped part is priced at mid salvage condition.
	var plain := LootInteract.plain_instance("buzz_saw")
	var mid_c := (GameState.SALVAGE_CONDITION.x + GameState.SALVAGE_CONDITION.y) * 0.5
	var pi := _inst("buzz_saw", mid_c)
	check(HaulValue.part_value(plain) == VendorLogic.instance_price(pi), "plain stripped part priced at mid salvage condition")
	# HUD cargo line.
	var hud := get_tree().get_first_node_in_group("hud")
	if hud == null:
		for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
			if n.get("cargo_label") != null:
				hud = n
	if hud != null:
		await get_tree().process_frame
		var t := String((hud.get("cargo_label") as Label).text)
		check(t.contains("Haul ~%s Cr" % HaulValue.cr(expect)), "HUD cargo block shows the haul: %s" % t)
	# Per cell.
	var e := {"kind": "part", "id": "slug_cannon", "size": InvItems.part_size("slug_cannon"), "ref": b}
	var sz: Vector2i = e["size"]
	check(HaulValue.per_cell(e) == int(round(float(VendorLogic.instance_price(b)) / (sz.x * sz.y))), "value per cell = price / cells (%d)" % HaulValue.per_cell(e))
	var ie := {"kind": "item", "id": "data_shard", "size": Vector2i.ONE, "count": 2}
	check(HaulValue.per_cell(ie) == 2 * Loot.item_sell_value("data_shard"), "valuable stack per cell")
	var gate := HaulValue.gate_line(MapDB.default_map(), player, false)
	var f := HaulValue.fitted_at_stake(MapDB.default_map(), "red")
	check(gate == "At stake: ~%s Cr (haul ~%s + fitted %s)" % [HaulValue.cr(expect + f), HaulValue.cr(expect), HaulValue.cr(f)], "gate line: %s" % gate)
	check(HaulValue.gate_line(MapDB.default_map(), player, true) == "At stake: ~%s Cr (haul only: junk parts are safe)" % HaulValue.cr(expect), "junk bot risks no fitted parts")


func _test_holds(player: PlayerRobot) -> void:
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	player.field_owned.clear()
	LootVault.run_items.clear()
	# (a) Stripping into a carried chassis hold refreshes the cached HUD line.
	var frame := _inst("brawler_hull")
	player.add_cargo("brawler_hull", frame)
	var base := HaulValue.haul(player)
	check(HaulValue.haul_text(player) == "Haul ~%s Cr" % HaulValue.cr(base), "haul text before stripping into a hold")
	var saw := _inst("buzz_saw")
	check(Holds.put(frame, {"kind": "part", "id": "buzz_saw", "ref": saw, "size": InvItems.part_size("buzz_saw")}) == "", "strip a part into the carried hull's hold")
	var with_saw := base + VendorLogic.instance_price(saw)
	check(HaulValue.haul_text(player) == "Haul ~%s Cr" % HaulValue.cr(with_saw), "HUD haul updates when a hold fills: %s" % HaulValue.haul_text(player))
	check(Holds.put(frame, {"kind": "item", "id": "data_shard", "count": 1, "size": Vector2i.ONE}) == "", "valuable into the hold")
	var with_shard := with_saw + Loot.item_sell_value("data_shard")
	check(HaulValue.haul_text(player) == "Haul ~%s Cr" % HaulValue.cr(with_shard), "HUD haul updates when a valuable goes into a hold")
	# (b) Your own (field-swapped) chassis still carries found loot.
	player.field_owned[String(frame["uid"])] = true
	var own_frame := Loot.item_sell_value("data_shard") + VendorLogic.instance_price(saw)
	check(HaulValue.haul(player) == own_frame, "own chassis isn't haul, but what was found inside it is (%d = %d)" % [HaulValue.haul(player), own_frame])
	check(HaulValue.haul_text(player) == "Haul ~%s Cr" % HaulValue.cr(own_frame), "HUD haul follows the owned chassis")
	# ... and your own part inside a found chassis isn't haul.
	player.field_owned.clear()
	player.field_owned[String(saw["uid"])] = true
	var found_frame := VendorLogic.instance_price(frame) + Loot.item_sell_value("data_shard")
	check(HaulValue.haul(player) == found_frame, "own part inside a found chassis isn't haul (%d = %d)" % [HaulValue.haul(player), found_frame])
	player.field_owned.clear()
	player.cargo_parts.clear()
	player.cargo_instances.clear()


func _test_compare(player: PlayerRobot) -> void:
	var fitted := {"weapon_l": _inst("scrap_rifle"), "weapon_r": _inst("buzz_saw"), "chassis": _inst("light_frame")}
	var ent := func(inst: Dictionary) -> Dictionary: return {"kind": "part", "id": String(inst["id"]), "ref": inst}
	check(HaulValue.compare(ent.call(_inst("slug_cannon")), fitted) == 1, "higher-tier weapon: better than the weaker arm")
	check(HaulValue.compare(ent.call(_inst("scrap_rifle", 0.3)), fitted) == -1, "same weapon, worn: worse")
	check(HaulValue.compare(ent.call(_inst("scrap_rifle")), fitted) == 0, "same weapon, same shape: level")
	check(HaulValue.compare(ent.call(_inst("buzz_saw")), fitted) == 1, "beats the weaker arm (scrap rifle) on DPS")
	check(HaulValue.compare(ent.call(_inst("scout_wheels")), fitted) == 1, "nothing fitted in that slot: better")
	check(HaulValue.compare({"kind": "item", "id": "data_shard", "count": 1}, fitted) == 0, "valuables get no compare mark")
	check(HaulValue.compare(ent.call(_inst("rivet_gun")), fitted) == 0, "junk parts get no compare mark")
	var dl := HaulValue.detail_line(ent.call(_inst("slug_cannon")), fitted)
	check(dl.begins_with("Worth ") and dl.contains("Cr/cell") and dl.contains("BETTER than your fitted Scrap Rifle / Buzz Saw"), "details line: %s" % dl)


func _test_loot_window(yard: Node3D, player: PlayerRobot) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var box := LootContainer.create("crate")
	box.prefill([
		{"kind": "part", "instance": Loot.make_instance("slug_cannon", rng)},
		{"kind": "item", "id": "gold_contacts", "amount": 2},
	])
	yard.add_child(box)
	box.global_position = player.global_position + Vector3(1.5, 0, 0)
	player.loot_interact.open_container(box)
	var ls := LootScreen.new().setup(player, box)
	add_child(ls)
	await _frames(2)
	ls.reveal_all()  # items start unidentified; skip the search here
	check((ls.loot_grid.get("value_marks") as Callable).is_valid() and (ls.bag_grid.get("value_marks") as Callable).is_valid(), "loot and bag grids draw value marks")
	var pe := {}
	for e in ls.source_entries():
		if String(e["kind"]) == "part":
			pe = e
	var m: Dictionary = ls._value_mark(pe)
	check(int(m["per_cell"]) == HaulValue.per_cell(pe) and int(m["per_cell"]) > 0, "loot tile per-cell value %d" % int(m["per_cell"]))
	check(int(m["cmp"]) == HaulValue.compare(pe, player.part_instances), "loot tile compares with the bot's fitted part (%d)" % int(m["cmp"]))
	ls.hover_side = "loot"
	ls.hover_key = String(pe["key"])
	ls._refresh_details()
	check(ls.details.text.contains("Worth ") and ls.details.text.contains("Cr/cell"), "details panel names the value")
	check(ls.capacity_label.text.contains("Haul ~"), "loot window header shows the haul: %s" % ls.capacity_label.text)
	ls.queue_free()
	await _frames(1)


func _test_gate_sign(player: PlayerRobot) -> void:
	var g := RedGate.new()
	g.risk_text = RunGuard.risk_line(MapDB.default_map(), "red")
	g.stake_text = HaulValue.gate_line(MapDB.default_map(), null, false)
	g.setup(0.0, -400.0, 10.0, 1.5, 8.0)
	add_child(g)
	await _frames(1)
	var labels := g.find_children("*", "Label3D", true, false)
	var sign: Label3D = null
	for l in labels:
		if String((l as Label3D).text).begins_with("POINT OF NO RETURN"):
			sign = l
	check(sign != null and sign.text.contains("AT STAKE: ~"), "gate sign letters what's at stake")
	var line := HaulValue.gate_line(MapDB.default_map(), player, false)
	g.set_stake(line)
	check(sign != null and sign.text.contains(line.to_upper().replace(" (", "\n(")), "sign re-letters as the haul grows")
	g.queue_free()
