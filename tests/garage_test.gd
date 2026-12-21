extends Node
## Mech bay UI test: builds the real garage, then drives it through the
## same functions its buttons and cards call. Checks slot rows, equipping,
## stash filters/sort/search, workshop actions (Scrap changes), research,
## the companion tab and deploy gating.
##
## Run headless:  godot --headless --path . res://tests/garage_test.tscn
## Uses its own save file, so your real save is untouched.

const GarageScript := preload("res://scripts/garage/garage.gd")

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


func _first_spare(part_type: String) -> String:
	for inst in GameState.inventory:
		var u := String(inst["uid"])
		if not GameState.is_equipped(u) and String(PartDB.get_part(String(inst["id"])).get("slot", "")) == part_type:
			return u
	return ""


func _run() -> void:
	print("== Garage UI test ==")
	GameState.save_path = "user://garage_test_save.json"
	# C76: repair/refine/fuse spend hub Credits, so keep the hub save throwaway too.
	HubState.save_path = "user://garage_test_hub.json"
	HubState.new_game()
	GameState.new_game()
	# Give the pilot one of every part so the UI is tested at full catalog size.
	for id in PartDB.parts:
		GameState.add_part(String(id), 0.6)
	GameState.scrap = 5000

	var garage: Node = GarageScript.new()
	add_child(garage)
	await _frames(5)

	# 1. Slot rows
	var rig: Control = garage.bay
	garage.inspect_button.pressed.emit()
	check(rig.get_parent() == garage.inspection and not garage.workbench.visible, "inspection expands the live build")
	garage.set_inspection(false)
	check(rig.get_parent() == garage.center_stack and garage.workbench.visible, "inspection restores the garage")
	var rows: Dictionary = garage.slot_rows
	check(rows.size() == PartDB.SLOTS.size(), "one slot row per slot (%d)" % rows.size())
	for slot in PartDB.SLOTS:
		check(rows.has(slot) and (rows[slot] as Control).is_visible_in_tree(), "slot row '%s' is shown" % slot)

	# 2. Stash shows everything and scales to the full catalog
	var stash: Node = garage.stash_panel
	var all_uids: Array = stash.call("visible_uids")
	var fitted := GameState.equipped_instances().size()
	check(fitted > 0 and all_uids.size() == GameState.inventory.size() - fitted, "stash lists every spare part (%d)" % all_uids.size())
	check(not all_uids.any(func(u: String) -> bool: return GameState.is_equipped(u)), "fitted parts are not in the stash list")
	check(String(stash.title_l.text).begins_with("STASH  %d PARTS" % all_uids.size()), "the stash title counts what is listed (%s)" % stash.title_l.text)

	# 3. Selecting a slot filters the stash to parts that fit it
	garage.select_slot("core")
	await _frames(1)
	check(stash.get("filter") == "core", "selecting the Core slot filters the stash to cores")
	var only_cores := true
	for u in stash.call("visible_uids"):
		if String(PartDB.get_part(String(GameState.get_instance(String(u))["id"])).get("slot", "")) != "core":
			only_cores = false
	check(only_cores and (stash.call("visible_uids") as Array).size() > 0, "filtered stash shows only cores")

	# 4. Equipping through the UI changes GameState.equipped
	var spare_core := _first_spare("core")
	check(spare_core != "", "found a spare core")
	var err: String = garage.equip_part(spare_core)
	check(err == "" and String(GameState.equipped["core"]) == spare_core, "equip_part fitted the core into the selected slot")

	# Weapons go into the selected arm
	garage.select_slot("weapon_r")
	var spare_gun := _first_spare("weapon")
	garage.equip_part(spare_gun)
	check(String(GameState.equipped["weapon_r"]) == spare_gun, "weapon fitted to the selected right arm")
	# Unequip an optional slot, then auto-target the empty arm with no slot selected
	garage.unequip_slot("weapon_l")
	check(String(GameState.equipped["weapon_l"]) == "", "unequip button empties the left arm")
	garage.select_slot("weapon_r")  # second click clears the selection
	check(garage.selected_slot == "", "clicking the selected slot again clears it")
	var gun2 := _first_spare("weapon")
	garage.equip_part(gun2)
	check(String(GameState.equipped["weapon_l"]) == gun2, "with no slot selected a weapon goes to the empty arm")
	# Review fix: a double-click (clicked then double_clicked) must not move an equipped weapon.
	var right_gun := String(GameState.equipped["weapon_r"])
	garage._on_card_clicked(right_gun)
	garage._on_card_double_clicked(right_gun)
	check(String(GameState.equipped["weapon_r"]) == right_gun and String(GameState.equipped["weapon_l"]) == gun2, "clicking an equipped weapon leaves both arms as they were")
	# Swap arms: the button trades the two weapons, nothing goes to the stash.
	var left_gun := String(GameState.equipped["weapon_l"])
	check(garage.swap_arms() == "" and String(GameState.equipped["weapon_l"]) == right_gun and String(GameState.equipped["weapon_r"]) == left_gun, "Swap arms trades the left and right weapons")
	check(GameState.loadout["weapon_l"] == GameState.get_instance(right_gun)["id"], "swap keeps the loadout ids in sync")
	# The hover preview for the other arm's weapon models the swap (same stats, nothing lost)
	var GLogic := preload("res://scripts/garage/garage_logic.gd")
	var now_stats: Dictionary = GLogic.current_stats()
	var swap_prev: Dictionary = GLogic.preview_stats("weapon_l", left_gun)
	check(is_equal_approx(float(swap_prev["dps"]), float(now_stats["dps"])) and is_equal_approx(float(swap_prev["weight"]), float(now_stats["weight"])) and is_equal_approx(float(swap_prev["power_draw"]), float(now_stats["power_draw"])), "preview of an arm swap keeps both weapons' stats")
	# Sending the right-arm weapon to the (occupied) left arm swaps too
	garage.select_slot("weapon_l")
	garage.equip_part(left_gun)
	check(String(GameState.equipped["weapon_l"]) == left_gun and String(GameState.equipped["weapon_r"]) == right_gun, "fitting the other arm's weapon swaps instead of emptying an arm")
	# Dragging one arm row onto the other swaps (same path as a drop)
	var lrow: Control = garage.slot_rows["weapon_l"]
	var rrow: Control = garage.slot_rows["weapon_r"]
	var drag: Variant = lrow.call("_get_drag_data", Vector2.ZERO)
	check(drag is Dictionary and rrow.call("_can_drop_data", Vector2.ZERO, drag), "an arm row can be dragged onto the other arm")
	rrow.call("_drop_data", Vector2.ZERO, drag)
	check(String(GameState.equipped["weapon_r"]) == left_gun and String(GameState.equipped["weapon_l"]) == right_gun, "dropping an arm onto the other arm swaps them")
	check((garage.slot_rows["core"] as Control).call("_get_drag_data", Vector2.ZERO) == null, "non-arm rows aren't draggable")
	garage.select_slot("weapon_l")  # clear selection
	garage.unequip_slot("weapon_r")
	check(garage.swap_arms() == "" and String(GameState.equipped["weapon_r"]) == right_gun and String(GameState.equipped["weapon_l"]) == "", "swap works with one arm empty")
	garage.unequip_slot("weapon_r")
	check(garage.swap_button.disabled, "Swap arms button is disabled with both arms empty")
	check(garage.swap_arms() != "", "swapping two empty arms reports an error")
	garage.equip_part(right_gun, "weapon_l")
	garage.equip_part(left_gun, "weapon_r")
	check(not garage.swap_button.disabled, "Swap arms button enables once a weapon is fitted")
	check(garage.unequip_slot("chassis") != "", "required slots can't be emptied")
	var stats := BuildStats.compute(GameState.loadout, GameState.equipped_instances())
	check(((stats["errors"] as Array).size() > 0) == garage.deploy_button.disabled, "deploy button disabled exactly when the build has errors")

	# 5. Filters and sort
	stash.call("set_type_filter", "weapon")
	var weapons: Array = stash.call("visible_uids")
	var ok := weapons.size() > 0
	for u in weapons:
		ok = ok and String(PartDB.get_part(String(GameState.get_instance(String(u))["id"])).get("slot", "")) == "weapon"
	check(ok, "Weapon filter shows only weapons (%d)" % weapons.size())
	stash.call("set_type_filter", "all")
	check((stash.call("visible_uids") as Array).size() == GameState.inventory.size() - GameState.equipped_instances().size(), "All filter shows everything again")
	stash.call("set_sort", "name")
	var names: Array[String] = []
	for u in stash.call("visible_uids"):
		if not GameState.is_equipped(String(u)):
			names.append(PartDB.part_name(String(GameState.get_instance(String(u))["id"])))
	var sorted := names.duplicate()
	sorted.sort()
	check(names == sorted, "name sort orders spare parts alphabetically")
	stash.call("set_sort", "tier")
	var first_name := PartDB.part_name(String(PartDB.parts.keys()[0]))
	stash.call("set_search", first_name)
	var found: Array = stash.call("visible_uids")
	check(found.size() > 0 and found.size() < GameState.inventory.size(), "search narrows the stash ('%s' -> %d)" % [first_name, found.size()])
	stash.call("set_search", "")

	# C21 (playtest M-8 / BUILDER-7): fitting a part from the stash keeps the card order.
	# The fitted part leaves the list and the part it replaced joins it.
	if garage.selected_slot != "":
		garage.select_slot(garage.selected_slot)  # clear any selection
	stash.call("set_type_filter", "all")
	await _frames(1)
	var order0: Array = stash.call("visible_uids")
	var pick := ""
	var old_legs := String(GameState.equipped["legs"])
	for u in order0:
		var pt := String(PartDB.get_part(String(GameState.get_instance(String(u))["id"])).get("slot", ""))
		if pt == "legs" and not GameState.is_equipped(String(u)) and garage.equip_part(String(u)) == "":
			pick = String(u)
			break
	check(pick != "" and GameState.is_equipped(pick), "fitted spare legs from the stash")
	var order1: Array = stash.call("visible_uids")
	check(not order1.has(pick) and order1.has(old_legs) and order1.size() == order0.size(), "the fitted legs leave the stash, the old ones come back to it")
	var rest0 := order0.filter(func(u: String) -> bool: return u != pick)
	var rest1 := order1.filter(func(u: String) -> bool: return u != old_legs)
	check(rest1 == rest0, "every other card keeps its place")
	# A double-click's second press lands on whatever card slid into the spot: it must not fit that too.
	var slid := String(order1[mini(order0.find(pick), order1.size() - 1)])
	var lo_before: Dictionary = GameState.equipped.duplicate()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.double_click = true
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	(stash.cards[slid] as Control)._gui_input(press)
	(stash.cards[slid] as Control)._gui_input(release)
	check(GameState.equipped == lo_before, "the second half of a double-click doesn't fit the part that slid in")
	stash.call("set_search", String(PartDB.part_name(String(GameState.get_instance(pick)["id"]))))
	stash.call("set_search", "")
	check((stash.call("visible_uids") as Array) == order1, "search keeps the pinned order")
	stash.call("set_sort", "name")
	stash.call("set_sort", "tier")
	var resorted: Array = stash.call("visible_uids")
	check(resorted.size() == order1.size() and not resorted.has(pick), "re-sorting doesn't bring the fitted part back")
	GameState.add_part(String(PartDB.parts.keys()[0]), 1.0)
	garage.refresh_all()
	check((stash.call("visible_uids") as Array).size() == resorted.size() + 1, "a new part joins the pinned list")

	# 6. Workshop actions through the UI update Scrap
	garage.set_mode("workshop")
	await _frames(1)
	var ws: Node = garage.workshop_panel
	check((ws as Control).is_visible_in_tree(), "workshop mode shows the workshop tabs")
	check((stash.call("visible_uids") as Array).has(pick), "workshop mode lists fitted parts too, so they can be repaired and upgraded")
	ws.call("show_tab", "repair")
	var damaged := ""
	for inst in GameState.inventory:
		if float(inst["condition"]) < 0.99 and Workshop.repair_cost(String(inst["uid"])) > 0:
			damaged = String(inst["uid"])
			break
	var scrap0 := GameState.scrap
	var cost := Workshop.repair_cost(damaged)
	err = ws.call("repair_part", damaged)
	check(err == "" and GameState.scrap == scrap0 - cost and cost > 0, "Repair tab: repaired a part for %d Scrap" % cost)
	check(garage.scrap_label.text.begins_with(str(GameState.scrap)), "Scrap label shows the new balance")
	# C26: the header shows Credits next to Scrap, each with an icon + tooltip.
	var ct: HBoxContainer = garage.credits_tag
	check(ct != null and Currency.amount_label(ct).text == HubUI.money(LootVault.credits(), "credits"), "header shows Credits like the hub does (%s)" % (Currency.amount_label(ct).text if ct else "none"))
	check(ct != null and (ct.get_node("Icon") as TextureRect).texture != null and ct.tooltip_text.contains("Gearhead"), "Credits readout has an icon and a where-from/where-to tooltip")
	var st := garage.scrap_label.get_parent() as Control
	check(st.tooltip_text == Currency.tip("scrap") and st.tooltip_text.contains("repairs"), "Scrap readout explains Scrap")
	for cur in Currency.ORDER:
		var tex := Currency.icon(cur)
		check(tex.get_width() == Currency.ICON_PX and tex.get_image().get_pixel(16, 16).a > 0.5 or cur == "scrap", "%s icon is drawn" % cur)
		check(Currency.tip(cur).length() > 40 and not Currency.tip(cur).contains("\n"), "%s tooltip is one line" % cur)

	ws.call("show_tab", "breakdown")
	var spare := ""
	for inst in GameState.inventory:
		if not GameState.is_equipped(String(inst["uid"])) and not PartDB.is_junk(String(inst["id"])):
			spare = String(inst["uid"])
			break
	var value := Workshop.breakdown_value(spare)
	scrap0 = GameState.scrap
	var n0 := GameState.inventory.size()
	check(ws.call("breakdown_part", spare) == "confirm" and GameState.inventory.size() == n0, "Break down asks for confirmation first")
	ws.call("breakdown_part", spare)
	check(GameState.inventory.size() == n0 - 1 and GameState.scrap == scrap0 + value, "Break down: second click scraps the part for %d" % value)

	ws.call("show_tab", "fabricate")
	var recipe := ""
	for id in Workshop.recipes(false):
		recipe = id
		break
	if recipe != "":
		scrap0 = GameState.scrap
		var owned0 := GameState.owned(recipe)
		ws.call("fabricate_part", recipe)
		check(GameState.owned(recipe) == owned0 + 1 and GameState.scrap == scrap0 - Workshop.fab_cost(recipe), "Fabricate: built a %s" % PartDB.part_name(recipe))

	ws.call("show_tab", "research")
	for rid in PartDB.research_order:
		if Workshop.research_state(rid) == "available":
			scrap0 = GameState.scrap
			ws.call("research_project", rid)
			check(GameState.research_done.has(rid) and GameState.scrap < scrap0, "Research: completed %s" % rid)
			break

	# Fuse: make three identical spares and fuse through the tab.
	var fid := ""
	for id in PartDB.parts:
		if not PartDB.is_junk(String(id)):
			fid = String(id)
			break
	var target := GameState.add_part(fid)
	GameState.add_part(fid)
	GameState.add_part(fid)
	garage.refresh_all()
	ws.call("show_tab", "fuse")
	scrap0 = GameState.scrap
	ws.call("set_focus", target)
	err = ws.call("fuse_part", target)
	check(err == "" and int(GameState.get_instance(target)["stars"]) == 1 and GameState.scrap < scrap0, "Fuse: target gained a star")

	ws.call("show_tab", "refine")
	var ref_uid := ""
	for inst in GameState.inventory:
		if Workshop.can_refine(String(inst["uid"])) and float(inst["condition"]) >= 0.5:
			ref_uid = String(inst["uid"])
			break
	if ref_uid != "":
		err = ws.call("refine_part", ref_uid)
		check(err == "" and int(GameState.get_instance(ref_uid)["refine"]) == 1, "Refine: part refined to +1")

	ws.call("show_tab", "companion")
	await _frames(1)
	check((ws as TabContainer).get_tab_count() == 9, "workshop has 9 tabs including Affixes, Salvage and Companion")

	# Every tab renders without errors.
	for key in ["repair", "fuse", "refine", "affixes", "breakdown", "fabricate", "salvage", "research"]:
		ws.call("show_tab", key)
		await _frames(1)
	garage.set_mode("build")
	await _frames(2)
	check(garage.bay.is_visible_in_tree(), "build mode shows the 3D bay again")

	# Tooltips build for every card without crashing.
	var tip := preload("res://scripts/garage/part_tooltip.gd")
	var all_ok := true
	for inst in GameState.inventory:
		var t: String = tip.build_text(String(inst["uid"]), "weapon_l" if String(PartDB.get_part(String(inst["id"]))["slot"]) == "weapon" else "")
		all_ok = all_ok and t.length() > 10
	check(all_ok, "tooltips build for every stash part")

	# Tyler 12/21: no permanent map card under the stash; hovering the MAP button shows it.
	check(garage.get("map_card") == null, "no map card in the right column")
	var mc: MapCard = garage.map_button.make_card()
	check(mc.title_label.text == String(MapDB.get_map(GameState.current_deploy_map()).get("name", "")).to_upper(), "MAP button's hover card names the selected map")
	check(mc.info.text.contains("loot"), "hover card lists what each zone can drop")
	mc.free()
	GameState.extracts = 99
	var before := GameState.current_deploy_map()
	garage.map_button.pressed.emit()
	await _frames(1)
	var after := GameState.current_deploy_map()
	check(after != before, "MAP button switches the deploy map")
	var mc2: MapCard = garage.map_button.make_card()
	check(mc2.title_label.text == String(MapDB.get_map(after).get("name", "")).to_upper(), "hover card redraws for the new map")
	check(garage.map_button.text.contains(String(MapDB.get_map(after).get("name", ""))), "MAP button names the new map")
	mc2.free()
	garage.map_button.pressed.emit()
	await _frames(1)
	if GameState.current_deploy_map() != before:
		garage.map_button.pressed.emit()
		await _frames(1)
	check(GameState.current_deploy_map() == before, "cycling comes back around to the first map")
	var inv: InventoryScreen = garage.open_inventory()
	await _frames(2)
	check(inv.find_children("*", "MapCard", true, false).is_empty(), "the inventory screen has no deploy map")
	var grid_h := (inv.grid.get_parent() as Control).size.y
	check(grid_h > inv.size.y * 0.5, "the stash grid gets the freed height (%d of %d px)" % [grid_h, inv.size.y])
	var listed := inv._entries.filter(func(e: Dictionary) -> bool: return String(e["kind"]) == "part").size()
	check(inv.capacity_label.text.begins_with("%d parts" % listed), "the parts count matches the grid (%s)" % inv.capacity_label.text)
	check(not inv._entries.any(func(e: Dictionary) -> bool: return GameState.is_in_use(String(e["key"]))), "fitted parts are not in the grid")
	inv.close()
	await _frames(2)

	garage.queue_free()
	await _frames(3)
	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
