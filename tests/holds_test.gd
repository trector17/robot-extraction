extends Node
## Chassis holds test (Tarkov-style nested storage): every chassis gives a
## different cargo bag when worn and a hold of its own when carried; loot
## goes inside a carried chassis, moves in and out on the inventory screen
## (double-click opens it), travels with the chassis (drop, extract, sever)
## and empties into the stash when the chassis is equipped or sold.
##
## Run headless:  godot --headless --path . res://tests/holds_test.tscn
## Uses separate save files, so your real saves are untouched.

const YardScript := preload("res://scripts/yard/yard.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")
const PartTooltipScript := preload("res://scripts/garage/part_tooltip.gd")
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
		await get_tree().physics_frame


func _run() -> void:
	print("== Chassis holds test ==")
	GameState.save_path = "user://holds_test_save.json"
	LootVault.save_path = "user://holds_test_loot.json"
	GameState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	_test_sizes()
	_test_model()
	await _test_run()
	await _test_extract_and_sever()
	await _test_loot_window()
	await _test_garage()
	await _test_stash_view()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------------ sizes
func _test_sizes() -> void:
	var small := InvItems.cargo_dims(int(PartDB.get_part("junk_frame")["cargo"]))
	var big := InvItems.cargo_dims(int(PartDB.get_part("hollow_monolith")["cargo"]))
	check(small.x * small.y < big.x * big.y, "worn: a Junk Frame bag (%s) is smaller than a Hollow Monolith bag (%s)" % [small, big])
	var seen := {}
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		if String(p.get("slot", "")) == "chassis" and not bool(p.get("companion_only", false)):
			var d := Holds.dims_for_id(String(id))
			seen[d.x * d.y] = true
			check(Holds.is_container_id(String(id)) and d.x >= 2 and d.y >= 2, "%s is a container (hold %s)" % [id, d])
	check(seen.size() >= 3, "holds come in several sizes (%s cells)" % [seen.keys()])
	check(Holds.dims_for_id("junk_frame").x * Holds.dims_for_id("junk_frame").y < Holds.dims_for_id("hollow_monolith").x * Holds.dims_for_id("hollow_monolith").y, "a small chassis has a small hold, a big one a big hold")
	check(not Holds.is_container_id("scrap_rifle"), "a weapon is not a container")
	check(not Holds.is_container_id("comp_shell_tinker"), "companion shells (cargo 0) are not containers")
	var text := InvItems.describe({"kind": "part", "id": "brawler_hull", "ref": GameState.make_instance("brawler_hull")})
	check(text.contains("cargo bag when worn") and text.contains("Hold "), "tooltip shows worn bag size and carried hold size")


# ------------------------------------------------------------------ model
func _test_model() -> void:
	var hull := LootInteract.plain_instance("brawler_hull")
	var d := Holds.dims(hull)
	check(Holds.is_empty(hull) and Holds.count(hull) == 0, "a fresh chassis is empty")
	check(Holds.put(hull, {"kind": "item", "id": "copper_coil", "count": 3, "size": Vector2i.ONE}) == "", "put valuables inside")
	check(int(hull["hold"]["items"]["copper_coil"]) == 3 and Holds.count(hull) == 1, "3 coils make one stack inside")
	var rifle := LootInteract.plain_instance("scrap_rifle")
	check(Holds.put(hull, {"kind": "part", "id": "scrap_rifle", "ref": rifle, "size": InvItems.part_size("scrap_rifle")}, Vector2i(d.x - 1, 0), false) == "", "put a rifle at an exact cell")
	check(Holds.bag(hull).rect_of(Holds.KEY_PREFIX + String(rifle["uid"])).position == Vector2i(d.x - 1, 0), "it sits where it was dropped")
	var lens := Attachments.make("ranging_lens")
	check(Holds.put(hull, {"kind": "attachment", "id": "ranging_lens", "ref": lens, "size": Vector2i.ONE}) == "", "put a mod inside")
	check(Holds.put(hull, {"kind": "part", "id": "light_frame", "ref": LootInteract.plain_instance("light_frame"), "size": Vector2i(2, 2)}) != "", "no chassis inside a chassis")
	check(Holds.put(hull, {"kind": "part", "id": "brawler_hull", "ref": hull, "size": Vector2i(2, 2)}) != "", "a chassis can't go inside itself")
	for small in ["rust_key", "pry_bar"]:
		check(Holds.put(hull, {"kind": "item", "id": small, "count": 1, "size": Vector2i.ONE}) == "" and not Holds.take(hull, Holds.KEY_PREFIX + "item:%s:0" % small).is_empty(), "%s goes in and out of a hold" % small)
	check(Holds.put(hull, {"kind": "part", "id": "scrap_rifle", "ref": LootInteract.plain_instance("scrap_rifle"), "size": InvItems.part_size("scrap_rifle")}, Vector2i(d.x - 1, 0), false) != "", "occupied cell is refused")
	# Fill it up: a refused put leaves the hold unchanged
	var n := 0
	while Holds.put(hull, {"kind": "part", "id": "scrap_rifle", "ref": LootInteract.plain_instance("scrap_rifle"), "size": InvItems.part_size("scrap_rifle")}) == "" and n < 30:
		n += 1
	var before := Holds.count(hull)
	check(n < 30 and Holds.bag(hull).overflow.is_empty(), "the hold fills up (%d rifles, %d/%d cells)" % [n + 1, Holds.used_cells(hull), Holds.total_cells(hull)])
	check(Holds.put(hull, {"kind": "part", "id": "scrap_rifle", "ref": LootInteract.plain_instance("scrap_rifle"), "size": InvItems.part_size("scrap_rifle")}) != "" and Holds.count(hull) == before, "full hold refuses and stays unchanged")
	var got := Holds.take(hull, Holds.KEY_PREFIX + String(rifle["uid"]))
	check(not got.is_empty() and got["ref"] == rifle and Holds.count(hull) == before - 1, "take a part back out")
	var coil_key := ""
	for e in Holds.entries(hull):
		if String(e["kind"]) == "item":
			coil_key = String(e["key"])
	check(coil_key.begins_with(Holds.KEY_PREFIX) and not Holds.take(hull, coil_key).is_empty() and not (hull["hold"]["items"] as Dictionary).has("copper_coil"), "take the coil stack out")
	# Survives a JSON round trip (saves)
	var copy: Dictionary = JSON.parse_string(JSON.stringify(hull))
	check(Holds.count(copy) == Holds.count(hull) and Holds.bag(copy).overflow.is_empty(), "hold survives a save/load round trip")


# ------------------------------------------------------------------ run
func _yard() -> Node3D:
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -60, 0)
	return yard


func _key_of(p: PlayerRobot, id: String) -> String:
	for e in p.cargo_entries():
		if String(e["id"]) == id:
			return String(e["key"])
	return ""


func _test_run() -> void:
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	var yard: Node3D = await _yard()
	var player: PlayerRobot = yard.player
	check(player.add_cargo("siege_body"), "loot a Siege Body into the bag")
	player.add_cargo("scrap_rifle")
	LootVault.run_add_item("copper_coil", 4)
	player.add_cargo_attachment(Attachments.make("steady_gyro"))
	var hud: Node = yard.hud
	check(hud.open_inventory(), "open the bag mid-run")
	await _frames(2)
	var scr: InventoryScreen = hud.inventory_screen
	var body_key := _key_of(player, "siege_body")
	var rifle_key := _key_of(player, "scrap_rifle")
	scr._on_cell_double_clicked(Vector2i.ZERO, body_key)
	await _frames(1)
	check(scr.is_hold_open() and scr.hold_panel.visible and scr._hold_bag.total_cells() == Holds.total_cells(scr.hold_inst), "double-click the chassis opens its hold window")
	# Bag -> hold at a cell
	var cells0 := player.cargo_bag().used_cells()
	scr.pick_up(rifle_key)
	check(scr.place_held(Vector2i(0, 0), "hold") == "", "move the rifle from the bag into the hold")
	var body: Dictionary = CargoOps.entry(player, body_key)["ref"]
	check(not player.cargo_parts.has("scrap_rifle") and Holds.count(body) == 1, "rifle left the bag and sits in the chassis")
	check(player.cargo_bag().used_cells() == cells0 - 2, "bag cells freed (%d -> %d)" % [cells0, player.cargo_bag().used_cells()])
	# Drop onto the chassis tile in the main grid stores it inside
	var coil_key := ""
	for e in player.cargo_entries():
		if String(e["kind"]) == "item":
			coil_key = String(e["key"])
	scr.pick_up(coil_key)
	var body_cell: Vector2i = player.cargo_bag().rect_of(body_key).position
	check(scr.place_held(body_cell, "main", body_cell) == "" and LootVault.run_items.is_empty() and int(body["hold"]["items"]["copper_coil"]) == 4, "drop coils onto the chassis tile: stored inside")
	# Hold -> bag via right-click, and hold -> bag at a cell
	var hold_coil := ""
	for e in scr._hold_entries:
		if String(e["kind"]) == "item":
			hold_coil = String(e["key"])
	scr._on_hold_cell_right_clicked(Vector2i.ZERO, hold_coil)
	check(int(LootVault.run_items.get("copper_coil", 0)) == 4 and not (body["hold"]["items"] as Dictionary).has("copper_coil"), "right-click in the hold moves coils back to the bag")
	var hold_rifle := String(scr._hold_entries[0]["key"])
	scr.pick_up(hold_rifle)
	var free := player.cargo_bag().find_spot(Vector2i(1, 2))
	check(scr.place_held(Vector2i(int(free["x"]), int(free["y"])), "main") == "" and player.cargo_parts.has("scrap_rifle"), "drag the rifle from the hold back into the bag")
	# Put it back in, then the mod; mods in the hold can't be mounted until taken out
	scr.pick_up(_key_of(player, "scrap_rifle"))
	scr.place_held(Vector2i(0, 0), "hold")
	scr.pick_up(String(player.cargo_attachments[0]["uid"]))
	check(scr.place_held(Vector2i(2, 0), "hold") == "", "move the gyro into the hold")
	var gyro_key := ""
	for e in scr._hold_entries:
		if String(e["kind"]) == "attachment":
			gyro_key = String(e["key"])
	scr.pick_up(gyro_key)
	check(scr.socket_clicked(GameState.equipped_instances()["weapon_l"], "optic", true) != "", "a mod in a hold must come out before mounting")
	scr.cancel_hold()
	# Full bag: taking the first of two same-item stacks out fails and leaves
	# the hold exactly as it was (stacks renumber, so no re-put rollback).
	LootVault.run_items.erase("copper_coil")
	var hi: Dictionary = scr.hold_inst
	Holds.put(hi, {"kind": "item", "id": "copper_coil", "count": 6, "size": Vector2i.ONE})
	var lay_before: Dictionary = (hi["hold"]["layout"] as Dictionary).duplicate(true)
	var count_before := Holds.count(hi)
	var filler := 0
	while player.add_cargo("scrap_rifle") and filler < 40:
		filler += 1
	while player.stowable_items("golden_gear", 1) > 0 and filler < 80:
		LootVault.run_add_item("golden_gear", 1)
		filler += 1
	scr.refresh()
	scr.pick_up(Holds.KEY_PREFIX + "item:copper_coil:0")
	check(scr.place_held(Vector2i(0, 0), "main") != "", "full bag refuses a stack from the hold")
	check(int(hi["hold"]["items"]["copper_coil"]) == 6 and Holds.count(hi) == count_before and hi["hold"]["layout"] == lay_before, "the hold is left exactly as it was (6 coils, same spots)")
	scr.cancel_hold()
	scr._on_hold_cell_right_clicked(Vector2i.ZERO, Holds.KEY_PREFIX + "item:copper_coil:0")
	check(int(hi["hold"]["items"]["copper_coil"]) == 6, "right-click with a full bag also keeps the coils")
	while player.cargo_parts.has("scrap_rifle"):
		var ri := player.cargo_parts.find("scrap_rifle")
		player.cargo_parts.remove_at(ri)
		player.cargo_instances.remove_at(ri)
	LootVault.run_items.erase("golden_gear")
	LootVault.run_items["copper_coil"] = 4
	Holds.take(hi, Holds.KEY_PREFIX + "item:copper_coil:1")
	Holds.take(hi, Holds.KEY_PREFIX + "item:copper_coil:0")
	scr.refresh()
	# Fast click-click on a normal item (arrives as a double-click) puts it down
	var gk := String(player.cargo_attachments[0]["uid"]) if not player.cargo_attachments.is_empty() else ""
	if gk == "":
		player.add_cargo_attachment(Attachments.make("flash_baffle"))
		scr.refresh()
		gk = String(player.cargo_attachments[0]["uid"])
	var gc: Vector2i = player.cargo_bag().rect_of(gk).position
	scr._on_cell_clicked(gc, gk)
	scr._on_cell_double_clicked(gc, gk)
	check(scr.held_key == "" and player.cargo_bag().rect_of(gk).position == gc, "inventory: double-clicking a non-chassis item doesn't leave it held")
	# Can't put a chassis inside itself / another chassis
	player.add_cargo("light_frame")
	scr.refresh()
	scr.pick_up(_key_of(player, "light_frame"))
	check(scr.place_held(Vector2i(0, 2), "hold") != "" and player.cargo_parts.has("light_frame"), "a chassis can't go in a hold (stays in the bag)")
	scr.cancel_hold()
	# Esc closes the hold window first, then the screen
	var esc := InputEventAction.new()
	esc.action = "release_mouse"
	esc.pressed = true
	scr._unhandled_input(esc)
	check(not scr.is_hold_open() and hud.inventory_screen != null, "Esc closes the hold window first")
	# Dropping the chassis drops its contents with it
	scr.selected_key = body_key
	var msg := scr.drop_selected()
	check(msg.contains("inside"), "drop the chassis: message mentions what's inside (%s)" % msg)
	await _frames(1)
	var pickup: Node = null
	for pk in get_tree().get_nodes_in_group("pickups"):
		if String(pk.get("part_id")) == "siege_body":
			pickup = pk
	var pinst: Dictionary = pickup.get("instance") if pickup != null and pickup.get("instance") is Dictionary else {}
	check(Holds.count(pinst) == 2, "the ground pickup still holds the rifle and gyro (%d)" % Holds.count(pinst))
	check(player.add_cargo("siege_body", pinst) and Holds.count(CargoOps.entry(player, _key_of(player, "siege_body"))["ref"]) == 2, "picking it up again brings the contents back")
	hud.close_inventory()
	yard.queue_free()
	await _frames(3)


func _test_extract_and_sever() -> void:
	# Extract: a stripped (plain) chassis with loot inside banks whole
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	var yard: Node3D = await _yard()
	var p: PlayerRobot = yard.player
	p.add_cargo("brawler_hull")
	var hull: Dictionary = CargoOps.entry(p, _key_of(p, "brawler_hull"))["ref"]
	check(bool(hull.get("plain", false)), "stripped chassis starts as a plain salvage record")
	var found_lens := Attachments.make("ranging_lens")
	found_lens["found"] = true
	Holds.put(hull, {"kind": "attachment", "id": "ranging_lens", "ref": found_lens, "size": Vector2i.ONE})
	Holds.put(hull, {"kind": "part", "id": "scrap_rifle", "ref": LootInteract.plain_instance("scrap_rifle"), "size": InvItems.part_size("scrap_rifle")})
	Holds.put(hull, {"kind": "item", "id": "copper_coil", "count": 2, "size": Vector2i.ONE})
	var hulls0 := GameState.instances_of("brawler_hull").size()
	var tracker := RunTracker.new()
	tracker.player = p
	var tiers: Array = tracker.counts(true)["parts"]
	check(tiers.size() == 2, "run XP counts the rifle inside the chassis as salvage (%d parts)" % tiers.size())
	tracker.free()
	CargoOps.on_run_end(p, true)
	GameState.finish_run(true, LootInteract.haul_for_finish(p), 0, false)
	var hulls := GameState.instances_of("brawler_hull")
	check(hulls.size() == hulls0 + 1 and hulls.all(func(i: Dictionary) -> bool: return Holds.is_empty(i)), "extract: the chassis comes home empty")
	check(LootVault.item_count("copper_coil") == 2, "extract: the coils inside are in the Vault")
	check(GameState.last_report.contains("Scrap Rifle") and GameState.last_report.contains("2x Copper Coil") and not GameState.last_report.contains("[holding"), "extract report lists what was inside as haul (%s)" % GameState.last_report)
	var att: Dictionary = {}
	for a in GameState.attachments:
		if String(a["id"]) == "ranging_lens":
			att = a
	check(not att.is_empty() and not att.has("found") and GameState._att_uid_num(String(att.get("uid", ""))) > 0, "extract: the mod inside is secured with a stash uid")
	var rif: Dictionary = GameState.inventory[-1]
	check(String(rif["id"]) == "scrap_rifle" and not rif.has("plain") and float(rif["condition"]) < 1.0, "extract: the rifle inside rolled its salvage condition")
	yard.queue_free()
	await _frames(3)
	# Sever: a chassis full of loot is lost with the haul
	LootVault.run_reset()
	var yard2: Node3D = await _yard()
	var p2: PlayerRobot = yard2.player
	p2.add_cargo("siege_body")
	var sb: Dictionary = CargoOps.entry(p2, _key_of(p2, "siege_body"))["ref"]
	Holds.put(sb, {"kind": "item", "id": "copper_coil", "count": 5, "size": Vector2i.ONE})
	var coils0 := LootVault.item_count("copper_coil")
	var bodies0 := GameState.instances_of("siege_body").size()
	CargoOps.on_run_end(p2, false)
	GameState.finish_run(false, LootInteract.haul_for_finish(p2), 0, false)
	check(GameState.instances_of("siege_body").size() == bodies0 and LootVault.item_count("copper_coil") == coils0, "sever: chassis and everything inside are lost")
	check(GameState.last_report.contains("[holding 5x Copper Coil]"), "sever report lists what was lost inside the chassis (%s)" % GameState.last_report)
	yard2.queue_free()
	await _frames(3)


# ------------------------------------------------------------------ garage
func _test_garage() -> void:
	GameState.new_game()
	LootVault.new_game()
	LootVault.add_item("data_shard", 3)
	var spare_uid := GameState.add_part("tinker_crate")  # tier 1: no assembly gate
	var garage: Node = GarageScript.new()
	add_child(garage)
	await _frames(3)
	var scr: InventoryScreen = garage.open_inventory()
	await _frames(2)
	check(scr.open_hold(spare_uid) == "" and scr.is_hold_open(), "garage: open a stashed chassis")
	var shard_key := ""
	var att_key := ""
	for e in scr._entries:
		if String(e["kind"]) == "item" and String(e["id"]) == "data_shard":
			shard_key = String(e["key"])
		if String(e["kind"]) == "attachment" and att_key == "":
			att_key = String(e["key"])
	scr.pick_up(shard_key)
	check(scr.place_held(Vector2i(0, 0), "hold") == "" and LootVault.item_count("data_shard") == 0, "garage: move Vault shards into the chassis")
	scr.pick_up(att_key)
	check(scr.place_held(Vector2i(1, 0), "hold") == "" and GameState.get_attachment(att_key).is_empty(), "garage: move a loose mod into the chassis")
	var inst := GameState.get_instance(spare_uid)
	check(Holds.count(inst) == 2, "garage: the chassis holds 2 things")
	GameState.save_game()
	GameState.load_game()
	check(Holds.count(GameState.get_instance(spare_uid)) == 2, "garage: hold saved with the stash")
	scr.refresh()
	# Hold -> stash
	var hs := ""
	for e in scr._hold_entries:
		if String(e["kind"]) == "item":
			hs = String(e["key"])
	scr._on_hold_cell_right_clicked(Vector2i.ZERO, hs)
	check(LootVault.item_count("data_shard") == 3, "garage: right-click takes shards back to the Vault")
	# Equipping a full chassis empties it into the stash
	var att_n := GameState.attachments.size()
	var eq_err := scr.equip_key(spare_uid)
	check(eq_err == "", "garage: equip the chassis (%s)" % eq_err)
	check(Holds.is_empty(GameState.get_instance(spare_uid)) and GameState.attachments.size() == att_n + 1, "garage: equipping empties the hold into the stash")
	check(not scr.is_hold_open(), "garage: hold window closes once the chassis is worn")
	# Selling / scrapping (remove_part) empties it too
	var other := GameState.add_part("siege_body")
	Holds.put(GameState.get_instance(other), {"kind": "item", "id": "copper_coil", "count": 2, "size": Vector2i.ONE})
	var coils := LootVault.item_count("copper_coil")
	GameState.remove_part(other)
	check(LootVault.item_count("copper_coil") == coils + 2, "garage: removing a chassis gives its contents back")
	scr.close()
	await _frames(2)
	garage.queue_free()
	await _frames(2)


# ------------------------------------------------------------------ C37
## Parts inside a stashed chassis stay visible: Build stash card marked IN
## HOLD, loadout tooltip says where, loading a loadout takes them out, and a
## click on the card fits it (taking it out first).
func _test_stash_view() -> void:
	Customize.save_path = "user://holds_test_custom.json"
	GameState.new_game()
	LootVault.new_game()
	Customize.save_loadout(0)
	var frame_uid := String(GameState.equipped["chassis"])
	var saw_uid := String(GameState.equipped["weapon_r"])
	check(GameState.get_instance(saw_uid)["id"] == "buzz_saw" and GameState.get_instance(frame_uid)["id"] == "light_frame", "c37: starter build is Light Frame + Buzz Saw")
	check(GameState.equip("chassis", GameState.instances_of("brawler_hull")[0]["uid"]) == "", "c37: swap to the Brawler Hull")
	check(GameState.equip("weapon_r", "") == "", "c37: take the Buzz Saw off")
	var saw := GameState.remove_part(saw_uid)
	var frame := GameState.get_instance(frame_uid)
	check(Holds.put(frame, {"kind": "part", "id": "buzz_saw", "ref": saw, "size": InvItems.part_size("buzz_saw")}) == "", "c37: store the Buzz Saw in the Light Frame")
	check(GameState.owned("buzz_saw") == 0 and Holds.is_held(saw_uid), "c37: the saw is out of the stash list, inside the hold")
	check(Holds.holder_name(saw_uid) == "Light Frame" and Holds.instance_anywhere(saw_uid)["id"] == "buzz_saw", "c37: we can say which chassis holds it")
	# Build stash shows it, marked in hold.
	var garage: Node = GarageScript.new()
	add_child(garage)
	await _frames(3)
	var sp: Node = garage.get("stash_panel")
	sp.call("set_type_filter", "all")
	var cards: Dictionary = sp.get("cards")
	check(cards.has(saw_uid), "c37: Build stash still lists the held Buzz Saw")
	check(String(sp.get("title_l").text).contains("IN HOLDS"), "c37: stash title counts parts in holds (%s)" % sp.get("title_l").text)
	var tip := PartTooltipScript.build_text(saw_uid, "weapon_r")
	check(tip.contains("IN HOLD") and tip.contains("Light Frame"), "c37: card tooltip says it is in the Light Frame's hold")
	# Loadout tooltip: no MISSING, says where it is.
	var lp: Node = LoadoutPanelScript.new()
	add_child(lp)
	var summ := String(lp.call("_summary", Customize.get_loadout(0)))
	check(not summ.contains("MISSING") and summ.contains("in Light Frame's hold"), "c37: loadout tooltip says 'in Light Frame's hold', not MISSING")
	lp.queue_free()
	# Clicking the card fits it, taking it out first.
	garage.call("equip_part", saw_uid, "weapon_r")
	check(String(GameState.equipped["weapon_r"]) == saw_uid and not Holds.is_held(saw_uid) and Holds.is_empty(frame), "c37: clicking the held card takes it out and fits it")
	check(String(garage.get("message_label").text).contains("out of Light Frame's hold"), "c37: garage message says where it came from (%s)" % garage.get("message_label").text)
	# Put it back, then load the saved loadout: it comes out, nothing missing.
	check(GameState.equip("weapon_r", "") == "", "c37: unfit the saw again")
	saw = GameState.remove_part(saw_uid)
	Holds.put(frame, {"kind": "part", "id": "buzz_saw", "ref": saw, "size": InvItems.part_size("buzz_saw")})
	var r := Customize.apply_loadout(0, false)
	check((r["missing"] as Array).is_empty() and (r["unheld"] as Array).size() == 1, "c37: loadout finds the saw in the hold (%s)" % [r])
	check(String(GameState.equipped["weapon_r"]) == saw_uid and String(GameState.equipped["chassis"]) == frame_uid, "c37: loadout fits the same Buzz Saw and Light Frame")
	# Salvage Bay path: take_out_part moves it back to the stash.
	check(GameState.equip("weapon_r", "") == "", "c37: unfit for the take-out check")
	var hull := GameState.instances_of("brawler_hull")[0] as Dictionary
	saw = GameState.remove_part(saw_uid)
	Holds.put(hull, {"kind": "part", "id": "buzz_saw", "ref": saw, "size": InvItems.part_size("buzz_saw")})
	check(Holds.take_out_part(saw_uid) == saw_uid and GameState.owned("buzz_saw") == 1 and Holds.is_empty(hull), "c37: Take out returns the part to the stash")
	garage.queue_free()
	await _frames(2)


# ------------------------------------------------------------------ loot window
func _test_loot_window() -> void:
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	var yard: Node3D = await _yard()
	var p: PlayerRobot = yard.player
	p.add_cargo("siege_body")
	var body_key := _key_of(p, "siege_body")
	var body: Dictionary = CargoOps.entry(p, body_key)["ref"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var box := LootContainer.create("crate")
	box.prefill([
		{"kind": "part", "instance": Loot.make_instance("scrap_rifle", rng)},
		{"kind": "item", "id": "copper_coil", "amount": 3},
		{"kind": "attachment", "instance": Attachments.make("drum_feeder")},
		{"kind": "item", "id": "rust_key", "amount": 1},
	])
	yard.add_child(box)
	box.global_position = p.global_position + Vector3(1.5, 0, 0)
	p.loot_interact.open_container(box)
	var ls := LootScreen.new().setup(p, box)
	add_child(ls)
	await _frames(2)
	ls.reveal_all()  # items start unidentified; skip the search here
	ls._on_bag_double_clicked(Vector2i.ZERO, body_key)
	check(ls.hold_key == body_key and ls.hold_panel.visible and ls.hold_grid.bag != null, "loot window: double-click a chassis in the bag opens its hold")
	var keys := {}
	for e in ls.source_entries():
		keys[String(e["id"])] = String(e["key"])
	var parts0 := p.cargo_parts.size()
	ls.pick_up("loot", keys["scrap_rifle"])
	check(ls.place_held("hold", Vector2i(0, 0)) == "", "loot window: drag a rifle from the container straight into the hold")
	check(Holds.count(body) == 1 and p.cargo_parts.size() == parts0 and box.contents.size() == 3, "it skipped the bag and left the container")
	ls.pick_up("loot", keys["drum_feeder"])
	check(ls.place_held("hold", Vector2i(1, 0)) == "", "loot window: a mod goes in too")
	var att: Dictionary = body["hold"]["atts"][0]
	check(bool(att.get("found", false)), "a mod looted into a hold is marked found this run")
	var body_cell: Vector2i = p.cargo_bag().rect_of(body_key).position
	ls.pick_up("loot", keys["copper_coil"])
	check(ls.place_held("bag", body_cell, body_cell) == "" and int(body["hold"]["items"].get("copper_coil", 0)) == 3 and not LootVault.run_items.has("copper_coil"), "loot window: drop coils on the chassis tile stores them inside")
	ls.pick_up("loot", keys["rust_key"])
	# (2, 0) now holds the coils dropped on the chassis tile.
	check(ls.place_held("hold", Vector2i(3, 0)) == "" and box.contents.is_empty() and Keyring.count("rust_key") == 1, "loot window: a key goes into the hold and still counts as held")
	check(Keyring.consume("rust_key") and Keyring.count("rust_key") == 0 and Holds.count(body) == 3 and not body["hold"]["items"].has("rust_key"), "spending it takes it out of the hold")
	ls._clear_held()
	# Hold -> bag (right-click); hold -> container goes straight across (Tyler 12/23)
	ls.refresh()
	var hc := ""
	for e in ls._hold_entries:
		if String(e["kind"]) == "item":
			hc = String(e["key"])
	ls._on_right_clicked(Vector2i.ZERO, hc, "hold")
	check(int(LootVault.run_items.get("copper_coil", 0)) == 3, "loot window: right-click in the hold moves it to the bag")
	ls.pick_up("hold", String(ls._hold_entries[0]["key"]))
	var hold_n := Holds.count(body)
	var box_n := box.contents.size()
	var sp: Dictionary = ls._loot_bag.find_spot(ls._hold_entries[0]["size"])
	check(not sp.is_empty() and ls.place_held("loot", Vector2i(int(sp["x"]), int(sp["y"]))) == "" and Holds.count(body) == hold_n - 1 and box.contents.size() == box_n + 1, "loot window: hold -> container goes straight across, without a stop in the bag")
	ls._clear_held()
	# A fast click-click on a normal bag item arrives as a double-click: it
	# must still put the item down, not leave it on the cursor.
	p.add_cargo("buzz_saw")
	ls.refresh()
	var saw := _key_of(p, "buzz_saw")
	var saw_cell: Vector2i = p.cargo_bag().rect_of(saw).position
	ls._on_clicked(saw_cell, saw, "bag")
	ls._on_bag_double_clicked(saw_cell, saw)
	check(ls.held.is_empty() and p.cargo_bag().has(saw), "loot window: double-clicking a non-chassis item doesn't leave it held")
	# Double-click the chassis to close then reopen: it never stays on the cursor
	var bc: Vector2i = p.cargo_bag().rect_of(body_key).position
	ls._on_clicked(bc, body_key, "bag")
	ls._on_bag_double_clicked(bc, body_key)
	check(ls.hold_key == "" and ls.held.is_empty(), "loot window: double-click closes the hold and drops nothing on the cursor")
	ls._on_clicked(bc, body_key, "bag")
	ls._on_bag_double_clicked(bc, body_key)
	check(ls.hold_key == body_key and ls.held.is_empty(), "loot window: double-click reopens it, chassis not held")
	# Drop on the chassis tile wins over topping up a bag stack
	LootVault.run_items["copper_coil"] = 1
	box.keep_leftovers(box.contents + [{"kind": "item", "id": "copper_coil", "amount": 1}])
	ls.refresh()
	ls.reveal_all()
	var lc := ""
	for e in ls.source_entries():
		if String(e["id"]) == "copper_coil":
			lc = String(e["key"])
	ls.pick_up("loot", lc)
	var hold_coils := int((body["hold"]["items"] as Dictionary).get("copper_coil", 0))
	check(ls.place_held("bag", bc, bc) == "" and int(body["hold"]["items"].get("copper_coil", 0)) == hold_coils + 1 and int(LootVault.run_items["copper_coil"]) == 1, "loot window: dropped on the chassis, it goes inside even with a coil stack in the bag")
	# Full hold with a partial stack: more of the same tops it up
	var n := 0
	while Holds.put(body, {"kind": "part", "id": "scrap_rifle", "ref": LootInteract.plain_instance("scrap_rifle"), "size": InvItems.part_size("scrap_rifle")}) == "" and n < 20:
		n += 1
	while Holds.put(body, {"kind": "item", "id": "golden_gear", "count": 5, "size": Vector2i.ONE}) == "" and n < 40:
		n += 1
	var have := int(body["hold"]["items"]["copper_coil"])
	check(have % InvItems.stack_size("copper_coil") != 0 and Holds.bag(body).find_spot(Vector2i.ONE).is_empty(), "hold is full with a partial coil stack (%d)" % have)
	box.keep_leftovers(box.contents + [{"kind": "item", "id": "copper_coil", "amount": 1}])
	ls.refresh()
	ls.reveal_all()
	for e in ls.source_entries():
		if String(e["id"]) == "copper_coil":
			lc = String(e["key"])
	ls.pick_up("loot", lc)
	check(ls.place_held("hold", Vector2i(0, 0)) == "" and int(body["hold"]["items"]["copper_coil"]) == have + 1, "loot window: a full hold still tops up a partial stack")
	# Esc closes the hold first
	var esc := InputEventAction.new()
	esc.action = "release_mouse"
	esc.pressed = true
	ls._unhandled_input(esc)
	check(ls.hold_key == "" and not ls.hold_panel.visible, "loot window: Esc closes the hold first")
	ls.close()
	ls.queue_free()
	await _frames(1)
	# Wreck: a stripped part lands in the hold at once
	var enemy: Robot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		enemy = e as Robot
		break
	enemy.global_position = p.global_position + Vector3(0, 0, -2.0)
	enemy.global_position.y = p.global_position.y
	enemy.die()
	var wl := LootScreen.new().setup(p, enemy)
	add_child(wl)
	await _frames(2)
	wl.reveal_all()  # items start unidentified; skip the search here
	body.erase("hold")  # empty it again for the strip test
	wl.open_hold(body_key)
	var target := {}
	for e in wl.source_entries():
		if String(PartDB.get_part(String(e["id"])).get("slot", "")) != "chassis" and Holds.bag(body).fits(e["size"]):
			target = e
			break
	check(not target.is_empty(), "wreck has a part that fits the hold")
	if not target.is_empty():
		var before := Holds.count(body)
		var bag_parts := p.cargo_parts.size()
		check(wl.take_into(String(target["key"]), body) == "" and wl.strip_job.is_empty(), "wreck: moving a part into the hold takes it at once (no strip timer)")
		await _frames(1)
		check(Holds.count(body) == before + 1 and p.cargo_parts.size() == bag_parts, "wreck: the stripped part lands in the hold, not the bag")
	wl.close()
	wl.queue_free()
	yard.queue_free()
	await _frames(3)
