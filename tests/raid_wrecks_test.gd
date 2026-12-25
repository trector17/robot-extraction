extends Node
## Tyler 12/18 raid feedback:
##  1. Stash items inside a wrecked robot (loot window put back) and take
##     them out again later in the same raid.
## 10. An emptied loot container or wreck leaves the raid (sinks, label and
##     map marker gone, no longer interactable) - unless something is
##     stashed in it.
## 11. A wreck shredded down to nothing loses its WRECK label and map X too.
##
## Run headless:  godot --headless --path . res://tests/raid_wrecks_test.tscn

const YardScript := preload("res://scripts/yard/yard.gd")

var failures: int = 0
var checks: int = 0
var _yard_node: Node3D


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
	print("== Raid wrecks test ==")
	GameState.save_path = "user://raid_wrecks_test_save.json"
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	var yard: Node3D = YardScript.new()
	add_child(yard)
	_yard_node = yard
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
	var player: PlayerRobot = yard.player
	await _test_container(yard, player)
	await _test_wreck_stash(yard, player)
	await _test_shred(yard, player)
	await _test_exempt(yard, player)
	await _test_followups(yard, player)
	SafeSave.remove_all(GameState.save_path)
	print("\n== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


## A dead enemy next to the player, its salvage limited to body parts (no
## pocket loot, so it can be shredded clean).
func _wreck(player: PlayerRobot, off: Vector3) -> EnemyRobot:
	var t: Dictionary = PartDB.enemy_types.values()[0]
	var e := EnemyRobot.new()
	e.setup(t["loadout"], "enemy", false)
	e.display_name = "Test Wreck"
	_yard_node.add_child(e)
	e.global_position = player.global_position + off
	e.set_physics_process(false)
	e.die()
	e.salvage = e.salvage.filter(func(s: Dictionary) -> bool: return e.parts.has(String(s.get("slot", ""))))
	for c in get_tree().get_nodes_in_group(LootContainer.GROUP):
		if (c as Node3D).global_position.distance_to(e.global_position) < 4.0 and String((c as LootContainer).kind) == "bag":
			c.queue_free()  # its pocket loot bag (not under test)
	return e


func _label_shown(n: Node) -> bool:
	for l in n.find_children("*", "Label3D", true, false):
		if (l as Label3D).visible:
			return true
	return false


func _minimap_wrecks(near: Vector3) -> int:
	var k := 0
	for n in get_tree().get_nodes_in_group("wrecks"):
		var r := n as Robot
		if r == null or r.team == "player" or r.global_position.distance_to(near) > 3.0:
			continue
		var sal: Variant = Minimap._prop(n, "salvage", [])
		var st: Variant = Minimap._prop(n, "stash", [])
		if (sal is Array and not (sal as Array).is_empty()) or int(Minimap._prop(n, "salvage_scrap", 0)) > 0 or (st is Array and not (st as Array).is_empty()):
			k += 1
	return k


# ------------------------------------------------------------- 10: containers
func _test_container(yard: Node3D, player: PlayerRobot) -> void:
	var box := LootContainer.create("crate")
	box.prefill([{"kind": "item", "id": "copper_coil", "amount": 2}])
	yard.add_child(box)
	box.global_position = player.global_position + Vector3(1.5, 0, 0)
	var y0 := box.global_position.y
	player.loot_interact.open_container(box)
	var ls := LootScreen.new().setup(player, box)
	add_child(ls)
	await _frames(2)
	ls.reveal_all()
	check(ls.take_all() == 1 and box.contents.is_empty(), "container emptied through the loot window")
	await _frames(2)
	check(box.is_in_group(LootContainer.GROUP) and not RaidCleanup.is_cleared(box), "an emptied container stays while its loot window is open (you can put things back)")
	ls.close()
	ls.queue_free()
	await _frames(2)
	check(RaidCleanup.is_cleared(box), "closing the window on an empty container clears it away")
	check(not box.is_in_group(LootContainer.GROUP), "a cleared container leaves the loot_containers group (map marker, Interact)")
	check(not _label_shown(box), "a cleared container's floating label is gone")
	check(player.loot_interact.world_target(null, null) != box, "a cleared container can't be interacted with")
	await get_tree().create_timer(RaidCleanup.SINK_TIME + 0.3).timeout
	check(not box.visible and box.global_position.y < y0 - 0.5, "it sinks out of sight")

	# Something left inside: it stays.
	var box2 := LootContainer.create("crate")
	box2.prefill([{"kind": "item", "id": "copper_coil", "amount": 1}, {"kind": "part", "instance": LootInteract.plain_instance("kiln_hull")}])
	yard.add_child(box2)
	box2.global_position = player.global_position + Vector3(-1.5, 0, 0)
	player.loot_interact.open_container(box2)
	var ls2 := LootScreen.new().setup(player, box2)
	add_child(ls2)
	await _frames(2)
	ls2.reveal_all()
	for e in ls2.source_entries():
		if String(e["kind"]) == "item":
			ls2.take(String(e["key"]))
	ls2.close()
	ls2.queue_free()
	await _frames(2)
	check(not RaidCleanup.is_cleared(box2) and box2.is_in_group(LootContainer.GROUP) and _label_shown(box2), "a container with loot left in it stays")

	# Headless take-everything path (no loot window) clears it too.
	var box3 := LootContainer.create("crate")
	box3.prefill([{"kind": "scrap", "amount": 5}])
	yard.add_child(box3)
	box3.global_position = player.global_position + Vector3(0, 0, 1.5)
	player.loot_interact.take_from(box3)
	await _frames(2)
	check(RaidCleanup.is_cleared(box3), "a container emptied in one go is cleared away")
	box2.queue_free()


# ------------------------------------------------------------- 1 + 10: stash
func _test_wreck_stash(_yard: Node3D, player: PlayerRobot) -> void:
	var w := _wreck(player, Vector3(0, 0, -2.0))
	check(w.salvage.size() > 0 and w.stash.is_empty(), "the wreck has parts and no stash yet (%d)" % w.salvage.size())
	LootVault.run_add_item("copper_coil", 1)
	var ls := LootScreen.new().setup(player, w)
	add_child(ls)
	await _frames(2)
	ls.reveal_all()
	var coil_key := ""
	for e in player.cargo_entries():
		if String(e["kind"]) == "item" and String(e["id"]) == "copper_coil":
			coil_key = String(e["key"])
	var coils0 := int(LootVault.run_items.get("copper_coil", 0))
	check(coil_key != "" and ls.put_back(coil_key) == "", "put a cargo item into the wreck")
	check(w.stash.size() == 1 and int(LootVault.run_items.get("copper_coil", 0)) == 0, "it moved from the bag into the wreck's stash (%d left)" % int(LootVault.run_items.get("copper_coil", 0)))
	ls.refresh()
	var stashed: Array = ls.source_entries().filter(func(x: Dictionary) -> bool: return bool(x.get("stash", false)))
	check(stashed.size() == 1 and String(stashed[0]["id"]) == "copper_coil" and not ls.is_hidden(String(stashed[0]["key"])), "the loot grid shows the stashed item, already identified")
	# Strip every part and the loose Scrap: only the stash is left.
	var parts := ls.source_entries().filter(func(x: Dictionary) -> bool: return not bool(x.get("stash", false)))
	for e in parts:
		ls.take(String(e["key"]))
	ls.refresh()
	check(w.salvage.is_empty() and w.stash.size() == 1, "every part stripped, the stash untouched (%d parts left)" % w.salvage.size())
	player.cargo_scrap += w.take_wreck_scrap()
	ls.close()
	ls.queue_free()
	await _frames(2)
	check(not RaidCleanup.is_cleared(w) and w.is_in_group("wrecks"), "a wreck holding stashed loot is not cleared away")
	check(_minimap_wrecks(w.global_position) == 1, "it keeps its map X while something is stashed in it")
	check(player._nearest_wreck_with_salvage() == w, "it can still be opened (Interact finds it)")
	check(not _label_shown(w), "no floating text over the stash wreck")
	# Later in the raid: take it back out.
	var ls2 := LootScreen.new().setup(player, w)
	add_child(ls2)
	await _frames(2)
	var back := ls2.take_all()
	check(back == 1 and w.stash.is_empty() and int(LootVault.run_items.get("copper_coil", 0)) == coils0, "take the stashed item back out later (Take All)")
	await _frames(2)
	check(not RaidCleanup.is_cleared(w), "still there while the window is open")
	ls2.close()
	ls2.queue_free()
	await _frames(2)
	check(RaidCleanup.is_cleared(w) and not w.is_in_group("wrecks"), "the emptied wreck is cleared away once the window closes")
	check(not _label_shown(w), "its WRECK label is gone")
	check(_minimap_wrecks(w.global_position) == 0, "its map X is gone")
	check(player._nearest_wreck_with_salvage() != w, "it can't be interacted with any more")
	await get_tree().create_timer(RaidCleanup.SINK_TIME + 0.3).timeout
	check(not w.visible, "it sinks out of sight")


# ------------------------------------------------------------- 11: shredding
func _test_shred(_yard: Node3D, player: PlayerRobot) -> void:
	var w := _wreck(player, Vector3(3.0, 0, 0))
	w.salvage_scrap = 9
	check(w.is_shreddable_wreck(), "a fresh wreck can be shredded")
	var scrap0 := player.cargo_scrap
	var guard := 0
	while not w.salvage.is_empty() and guard < 200:
		guard += 1
		w._wreck_hit(String(w.salvage[0]["slot"]), 99999.0, player)
		if guard == 1:
			await _frames(2)
			check(not RaidCleanup.is_cleared(w) and not _label_shown(w), "a part-shredded wreck stays, with no text over it")
	check(w.salvage.is_empty(), "every part shredded off")
	check(w.salvage_scrap == 0 and player.cargo_scrap >= scrap0 + 9, "shredding the last part also hands over the wreck's loose Scrap (%d -> %d)" % [scrap0, player.cargo_scrap])
	await _frames(2)
	check(RaidCleanup.is_cleared(w) and not w.is_in_group("wrecks"), "a fully shredded wreck is cleared away")
	check(not _label_shown(w), "the floating WRECK label goes")
	check(_minimap_wrecks(w.global_position) == 0, "the map X where it died goes")
	for a in w.hitboxes:
		if is_instance_valid(a) and a.collision_layer != 0:
			check(false, "a cleared wreck has no shootable hitboxes")
			break


# ------------------------------------------------------------- exemptions
func _test_exempt(_yard: Node3D, player: PlayerRobot) -> void:
	# Partly stripped, Scrap still lying there: not empty, stays.
	var w := _wreck(player, Vector3(-7.0, 0, 0))  # out of walk-up Scrap pickup range
	w.salvage.clear()
	w.salvage_scrap = 4
	RaidCleanup.request(w)
	await _frames(2)
	check(not RaidCleanup.is_cleared(w), "a wreck with loose Scrap left is not cleared")
	w.take_wreck_scrap()
	await _frames(2)
	check(RaidCleanup.is_cleared(w), "picking up its last Scrap clears it")
	# The pilot's recoverable lost wreck (C57) keeps its own RECOVERED plate.
	var lw := _wreck(player, Vector3(-3.0, 0, 3.0))
	lw.add_to_group(WreckRecovery.GROUP)
	lw.salvage.clear()
	lw.salvage_scrap = 0
	RaidCleanup.request(lw)
	await _frames(2)
	check(not RaidCleanup.is_cleared(lw), "your own lost wreck is never cleared away")
	check(not RaidCleanup.try_clear(player), "the pilot's bot is never cleared away")


# ------------------------------------------------- PR 210 review follow-ups
func _test_followups(_yard: Node3D, player: PlayerRobot) -> void:
	# 1. A node freed before the deferred check runs is skipped, not an error.
	var gone := _wreck(player, Vector3(0, 0, -6.0))
	gone.salvage.clear()
	gone.salvage_scrap = 0
	RaidCleanup.request(gone)
	gone.free()
	await _frames(2)
	check(true, "a cleanup request for a freed wreck runs without a script error")
	# 2. Shredding the last part off a wreck holding a stash keeps it visible.
	var sw := _wreck(player, Vector3(0, 0, 6.0))
	sw.stash.append({"id": "scrap_rifle", "kind": "part"})
	var guard := 0
	while not sw.salvage.is_empty() and guard < 200:
		guard += 1
		sw._wreck_hit(String(sw.salvage[0]["slot"]), 99999.0, player)
	await _frames(2)
	check(sw.visual_root == null or sw.visual_root.visible, "a shredded wreck with your stash stays visible")
	check(not RaidCleanup.is_cleared(sw), "and it isn't cleared away")
	check(PlayerRobot.wreck_prompt(sw) == "Press [E] to search Test Wreck wreck (your stash, 1 item)", "the [E] prompt says only your stash is left (%s)" % PlayerRobot.wreck_prompt(sw))
	# The pick-up prompt carries what the floating label used to say.
	var rare := {"id": "scrap_rifle", "affixes": [{"id": Loot.section("affixes").keys()[0], "value": 0.1}]}
	var afx := Loot.affix_names(rare)
	check(afx != "" and PlayerRobot.pickup_prompt("scrap_rifle", rare).ends_with("\n" + afx), "a dropped part's prompt names its affixes (%s)" % afx)
	check(PlayerRobot.pickup_prompt("scrap_rifle", rare, "9/9 cells").begins_with("No room for"), "also when it doesn't fit")
	check(not PlayerRobot.pickup_prompt("scrap_rifle", {}).contains("\n"), "a plain part's prompt stays one line")
	# 3. A cleared wreck's tag stays hidden while it sinks.
	sw.stash.clear()
	RaidCleanup.request(sw)
	await _frames(2)
	sw.refresh_overhead_marks()
	check(sw.name_tag == null or not sw.name_tag.visible, "a cleared wreck's name tag stays hidden during the sink")
