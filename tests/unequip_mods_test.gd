extends Node
## Tyler 12/18: "when I take an item off my fitted robot, the attachments
## should come off and be put into my inventory as well". Fits a rifle with
## three mods, takes it off by every path (inventory Unequip, garage ✕,
## replacing it from the inventory screen, replacing it in the garage) and
## checks each mod lands in the loose stash exactly once: no loss, no dupes.
## A part still fitted to a stored bay robot keeps its mods.
##
## Run headless:  godot --headless --path . res://tests/unequip_mods_test.tscn
## Uses separate save files, so your real save is untouched.

const GarageScript := preload("res://scripts/garage/garage.gd")
const MODS := {"muzzle": "long_bore", "optic": "hunter_optic", "feed": "coolant_jacket"}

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
	print("== Unequip mods test ==")
	GameState.save_path = "user://unequip_mods_test_save.json"
	LootVault.save_path = "user://unequip_mods_test_loot.json"
	HubState.set("save_path", "user://unequip_mods_test_hub.json")
	Customize.save_path = "user://unequip_mods_test_customize.json"
	for i in Customize.LOADOUT_SLOTS:
		Customize.clear_loadout(i)
	HubState.new_game()
	GameState.new_game()
	LootVault.new_game()
	var garage: Node = GarageScript.new()
	add_child(garage)
	await _frames(3)

	# 1. Inventory screen Unequip button.
	var scr: InventoryScreen = garage.open_inventory()
	await _frames(2)
	var rifle := _fit_modded("weapon_l")
	var before := _census()
	check(scr.unequip_slot("weapon_l") == "", "inventory: Unequip succeeds")
	_assert_stripped(rifle, before, "inventory Unequip")
	check(scr.last_message.contains("Unequipped Scrap Rifle") and scr.last_message.contains("3 attachments moved to stash"),
		"inventory: status says so (%s)" % scr.last_message)

	# 2. Inventory screen: fitting another rifle over the modded one.
	rifle = _fit_modded("weapon_l")
	var spare := GameState.add_part("scrap_rifle")
	scr.refresh()
	before = _census()
	check(scr.equip_key(spare, "weapon_l") == "" and String(GameState.equipped["weapon_l"]) == spare, "inventory: a spare rifle replaces the modded one")
	_assert_stripped(rifle, before, "inventory replace")
	check(scr.last_message.contains("3 attachments moved to stash"), "inventory replace: status says so (%s)" % scr.last_message)
	scr.close()
	await _frames(3)

	# 3. Garage ✕ (unequip_slot).
	rifle = _fit_modded("weapon_l")
	before = _census()
	check(garage.unequip_slot("weapon_l") == "", "garage: unequip succeeds")
	_assert_stripped(rifle, before, "garage unequip")
	var gtext := String((garage.get("message_label") as Label).text)
	check(gtext.contains("Unequipped Scrap Rifle") and gtext.contains("3 attachments moved to stash"), "garage: status says so (%s)" % gtext)

	# 4. Garage: fitting another part over the modded one.
	rifle = _fit_modded("weapon_l")
	before = _census()
	check(garage.equip_part(spare, "weapon_l") == "" and String(GameState.equipped["weapon_l"]) == spare, "garage: a spare rifle replaces the modded one")
	_assert_stripped(rifle, before, "garage replace")
	gtext = String((garage.get("message_label") as Label).text)
	check(gtext.contains("3 attachments moved to stash"), "garage replace: status says so (%s)" % gtext)

	# 5. Arm swap and moving a weapon between arms keep its mods (not unequipped).
	rifle = _fit_modded("weapon_l")
	before = _census()
	garage.swap_arms()
	check(GameState.equipped_slot(rifle) == "weapon_r" and Attachments.mods_of(GameState.get_instance(rifle)).size() == 3,
		"swap arms: the rifle keeps its mods")
	check(_census() == before, "swap arms: nothing moved")
	garage.swap_arms()

	# 6. A part that stays on a stored bay robot keeps its mods.
	HomeBase.state()["unlocked"] = true   # 217: only built storage bays own parts; unbuilt loadouts are templates
	(HomeBase.state()["stations"] as Dictionary)["storage"] = 3
	Customize.save_loadout(0, "Bay test")
	before = _census()
	garage.unequip_slot("weapon_l")
	check(GameState.is_stored(rifle) and Attachments.mods_of(GameState.get_instance(rifle)).size() == 3,
		"stored bay robot's part keeps its mods")
	check(_census() == before, "stored bay part: nothing moved or lost")
	Customize.clear_loadout(0)

	# 7. Save round trip keeps loose mods once each.
	garage.equip_part(rifle, "weapon_l")
	garage.unequip_slot("weapon_l")
	var after := _census()
	GameState.save_game()
	GameState.load_game()
	check(_census() == after, "save/load: stash mods survive exactly once")

	garage.queue_free()
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


## Fits a fresh Scrap Rifle in `slot` with three mods from the stash.
func _fit_modded(slot: String) -> String:
	var uid := GameState.add_part("scrap_rifle")
	for socket in MODS:
		var a := GameState.add_attachment(String(MODS[socket]))
		var err := GameState.attach_mod(uid, String(socket), a)
		if err != "":
			printerr("attach failed: ", err)
	var err2 := GameState.equip(slot, uid)
	if err2 != "":
		printerr("equip failed: ", err2)
	return uid


## {attachment uid: [id, where]} for every owned attachment: loose or mounted.
func _census() -> Dictionary:
	var c := {}
	for a in GameState.attachments:
		c[String(a["uid"])] = [String(a["id"]), "loose"]
	for inst in GameState.inventory:
		for s in Attachments.mods_of(inst):
			var m: Dictionary = Attachments.mods_of(inst)[s]
			c[String(m.get("uid", ""))] = [String(m["id"]), String(inst["uid"])]
	return c


func _assert_stripped(rifle: String, before: Dictionary, what: String) -> void:
	var inst := GameState.get_instance(rifle)
	check(not inst.is_empty() and not GameState.is_equipped(rifle), "%s: the rifle is in the stash" % what)
	check(Attachments.mods_of(inst).is_empty(), "%s: the rifle has no mods left" % what)
	var after := _census()
	check(after.size() == before.size(), "%s: same number of attachments owned (%d → %d)" % [what, before.size(), after.size()])
	var moved := 0
	for u in before:
		if String(before[u][1]) == rifle:
			var now: Variant = after.get(u)
			if now != null and String(now[1]) == "loose" and String(now[0]) == String(before[u][0]):
				moved += 1
	check(moved == 3, "%s: all 3 mods are loose in the stash (%d)" % [what, moved])
	var seen := {}
	var dupes := 0
	for a in GameState.attachments:
		var u := String(a["uid"])
		if seen.has(u):
			dupes += 1
		seen[u] = true
	check(dupes == 0, "%s: no duplicate stash uids" % what)
