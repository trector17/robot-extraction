extends Node
## Collectibles, keys, locked rooms, treasure maps and buried treasure
## (data/loot/treasure.json). Data integrity, statistical rolls, the
## keyring and collection sets, then live Rustfield and Smelter Row
## deployments with locked rooms and dig sites.
##
## Run headless:  godot --headless --path . res://tests/treasure_test.tscn
## Uses separate save files, so your real save is untouched.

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


func _rng(seed_value: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	return r


func _run() -> void:
	print("== Treasure test ==")
	GameState.save_path = "user://treasure_test_save.json"
	LootVault.save_path = "user://treasure_test_loot.json"
	HubState.set("save_path", "user://treasure_test_hub.json")
	HubState.new_game()
	GameState.new_game()
	LootVault.new_game()
	Loot.reload()
	_data()
	_rolls()
	_keyring()
	_collections()
	_digging()
	await _rustfield_run()
	await _smelter_run()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _of_type(t: String) -> Array:
	var out: Array = []
	var all := Loot.section("items")
	for id in all:
		if String(all[id].get("type", "")) == t:
			out.append(String(id))
	return out


# ------------------------------------------------------------------- data
func _data() -> void:
	var cols := _of_type("collectible")
	var cats := {}
	var tiers := {}
	for id in cols:
		var it := Loot.item_info(id)
		cats[String(it.get("category", ""))] = true
		tiers[int(it.get("tier", 0))] = true
	check(cols.size() >= 30, "data/loot/treasure.json merges into the loot items (%d collectibles)" % cols.size())
	check(["card", "figure", "poster", "gem", "watch"].all(func(c: String) -> bool: return cats.has(c)), "collectibles cover cards, figures, posters, gems and watches")
	check([1, 2, 3, 4, 5, 6].all(func(t: int) -> bool: return tiers.has(t)), "collectibles span every rarity tier")
	var bad_sets: Array = []
	var sets: Dictionary = Loot.section("collection_sets")
	for sid in sets:
		var pieces: Array = sets[sid].get("items", [])
		if pieces.size() < 3 or int(sets[sid].get("bonus", 0)) <= 0:
			bad_sets.append(sid)
		for pid in pieces:
			if String(Loot.item_info(String(pid)).get("set", "")) != String(sid):
				bad_sets.append("%s/%s" % [sid, pid])
	check(sets.size() >= 5 and bad_sets.is_empty(), "%d collection sets, each with 3+ real pieces and a bonus %s" % [sets.size(), bad_sets])
	var key_tiers := {}
	for id in _of_type("key"):
		if Loot.item_info(id).has("opens_tier"):
			key_tiers[int(Loot.item_info(id)["opens_tier"])] = true
	check([1, 2, 3, 4, 5, 6].all(func(t: int) -> bool: return key_tiers.has(t)), "there is a key for every room tier 1-6 (Elite included)")
	var quests: Dictionary = Loot.section("rooms").get("quests", {})
	var bad_q: Array = []
	for qid in quests:
		var q: Dictionary = quests[qid]
		var key := String(q.get("key", ""))
		if String(Loot.item_info(key).get("quest_room", "")) != String(qid):
			bad_q.append(qid)
	check(quests.size() >= 4 and bad_q.is_empty(), "every quest room has a matching quest key %s" % [bad_q])
	var guaranteed_keys: Array = []
	for b in ["b_scrap_king", "b_vault_warden", "b_slag_titan", "b_crucible_matron"]:
		for g in Loot.section("tables")[b].get("guaranteed", []):
			if String(Loot.item_info(String(g.get("id", ""))).get("quest_room", "")) != "":
				guaranteed_keys.append(b)
	check(guaranteed_keys.size() == 4, "each boss guarantees its quest key %s" % [guaranteed_keys])
	var missing: Array = []
	var tables: Dictionary = Loot.section("tables")
	for t in Loot.section("rooms").get("types", {}).values():
		for k in ["table", "chest"]:
			if not tables.has(String(t[k])):
				missing.append(t[k])
	for q in quests.values():
		for k in ["table", "chest"]:
			if not tables.has(String(q[k])):
				missing.append(q[k])
	for id in _of_type("treasure_map"):
		if not tables.has(String(Loot.item_info(id).get("dig_table", ""))):
			missing.append(id)
	for t in Loot.section("dig").get("cache_table", {}).values():
		if not tables.has(String(t)):
			missing.append(t)
	check(missing.is_empty(), "every room, chest, map and cache table exists %s" % [missing])
	var bag: Array = tables["c_bag"].get("entries", [])
	check(bag.any(func(e: Dictionary) -> bool: return String(e.get("kind", "")) == "collectible"), "table_additions extend existing tables (bags can hold collectibles)")
	for m in ["rustfield", "smelter_row"]:
		var n := _of_type("treasure_map").filter(func(id: String) -> bool: return String(Loot.item_info(id).get("map", "")) == m).size()
		check(n >= 4, "%s has %d treasure maps" % [m, n])
	check(PartDB.parts.has("gravedigger_claw") and float(PartDB.get_part("gravedigger_claw").get("dig", 0)) > 0.0, "digging arms load into PartDB")
	check(float(Attachments.info("spade_edge").get("dig", 0)) > 0.0, "the Spade Edge mod can dig")
	var vault_mods := Attachments.all_ids().filter(func(a: String) -> bool: return Attachments.tier(a) == PartDB.TIER_MYSTIC)
	check(vault_mods.size() >= 4, "vault-only Mystic mods exist (%d)" % vault_mods.size())
	var leaked := {}
	var arng := _rng(5)
	for i in 3000:
		var aid := Attachments.roll_id(arng, "red")
		if bool(Attachments.info(aid).get("vault_only", false)):
			leaked[aid] = true
	check(leaked.is_empty(), "vault mods never drop from ordinary containers or wrecks %s" % [leaked.keys()])
	var qm_ids: Array = VendorLogic.data().get("quartermaster_stock", []).map(func(e: Dictionary) -> String: return String(e["id"]))
	var dup := qm_ids.filter(func(i: String) -> bool: return qm_ids.count(i) > 1)
	check(dup.is_empty() and qm_ids.has("rust_key") and qm_ids.has("spade_edge"), "the Quartermaster stocks keys and the Spade Edge once each %s" % [dup])
	check(Loot.warnings.is_empty(), "loot data loads without warnings %s" % [Loot.warnings])


# ------------------------------------------------------------------ rolls
func _rolls() -> void:
	var rng := _rng(77)
	var over_cap := 0
	var quest_only := 0
	var got_col := 0
	Loot.current_map = "rustfield"
	for i in 2000:
		for d in Loot.roll("c_safe", rng, "rustfield", "outer"):
			if String(d["kind"]) != "item":
				continue
			var it := Loot.item_info(String(d["id"]))
			if String(it.get("type", "")) in ["collectible", "key", "treasure_map"]:
				got_col += 1
				if int(it.get("tier", 0)) > 2:
					over_cap += 1
				if not bool(it.get("random", true)) or it.has("quest_room"):
					quest_only += 1
	check(got_col > 100, "outer safes drop collectibles, keys and maps (%d in 2000)" % got_col)
	check(over_cap == 0, "Outer Yard caps collectibles and keys at Standard (%d over)" % over_cap)
	check(quest_only == 0, "quest pieces and quest keys never roll at random")
	var map_ok := true
	for i in 200:
		var id := Loot.pick_item("treasure_map", 3, rng)
		if String(Loot.item_info(id).get("map", "")) != "rustfield":
			map_ok = false
	check(map_ok, "treasure maps that drop on Rustfield are for Rustfield")
	var mystic_parts := 0
	var t5_mods := 0
	for i in 200:
		for d in Loot.roll("room_chest_t6", rng, "rustfield", "outer", PartDB.TIER_MYSTIC):
			if String(d["kind"]) == "part" and Loot.part_tier(String(d["instance"]["id"])) == PartDB.TIER_MYSTIC:
				mystic_parts += 1
			if String(d["kind"]) == "attachment" and Attachments.tier(String(d["instance"]["id"])) == PartDB.TIER_MYSTIC:
				t5_mods += 1
	check(mystic_parts >= 400 and t5_mods >= 200, "Ember Sanctum chests always hold Mystic parts and a vault mod (%d, %d per 200)" % [mystic_parts, t5_mods])
	var heart := 0
	for i in 20:
		for d in Loot.roll("room_q_reliquary", rng, "smelter_row", "red", PartDB.TIER_MYSTIC):
			if String(d["kind"]) == "item" and String(d["id"]) == "gem_furnace_heart":
				heart += 1
	check(heart == 20, "the Reliquary always holds the Heart of the Furnace")


# ---------------------------------------------------------------- keyring
func _keyring() -> void:
	LootVault.items.clear()
	LootVault.run_reset()
	check(Keyring.key_for_tier(2) == "", "no keys, no entry")
	LootVault.add_item("gilded_key", 1)
	LootVault.add_item("brass_key", 1)
	check(Keyring.key_for_tier(2) == "brass_key", "the key of the room's tier is used (Brass for a tier 2 room)")
	check(Keyring.key_for_tier(3) == "", "a higher key doesn't open a lower room (exact tier only)")
	check(Keyring.key_for_tier(PartDB.TIER_MYSTIC) == "", "nothing opens an Ember Sanctum but an Ember Sigil")
	LootVault.run_add_item("brass_key", 1)
	check(Keyring.count("brass_key") == 2 and Keyring.consume("brass_key") and int(LootVault.run_items.get("brass_key", 0)) == 0 and LootVault.item_count("brass_key") == 1, "keys found this run are spent before the vault copy")
	LootVault.items.clear()


# ------------------------------------------------------------ collections
func _collections() -> void:
	LootVault.items.clear()
	var st: Dictionary = Loot.section("collection_sets")["pilot_figures"]
	var pieces: Array = st["items"]
	for i in pieces.size() - 1:
		LootVault.add_item(String(pieces[i]), 1)
	var c0 := LootVault.credits()
	check(not LootVault.sell_set("pilot_figures")["ok"] and LootVault.credits() == c0, "an incomplete set can't be sold as a set")
	LootVault.add_item(String(pieces[-1]), 2)
	var prog := LootVault.set_progress("pilot_figures")
	check(bool(prog["complete"]) and int(prog["have"]) == pieces.size(), "set progress counts distinct pieces")
	var r := LootVault.sell_set("pilot_figures")
	check(r["ok"] and LootVault.credits() == c0 + int(prog["value"]) + int(st["bonus"]), "selling a full set pays every piece plus the bonus (+%d)" % (LootVault.credits() - c0))
	check(LootVault.item_count(String(pieces[-1])) == 1 and LootVault.item_count(String(pieces[0])) == 0, "a set sale takes one of each piece and keeps duplicates")
	LootVault.add_item("card_rookie_rivets", 1)
	LootVault.add_item("copper_coil", 2)
	var vv := LootVault.valuables_value()
	check(vv == Loot.item_sell_value("copper_coil") * 2, "Sell All Valuables leaves collectibles alone")
	var c1 := LootVault.credits()
	check(LootVault.sell_item("card_rookie_rivets", 1)["ok"] and LootVault.credits() == c1 + Loot.item_sell_value("card_rookie_rivets"), "a single collectible sells on its own")
	LootVault.add_item("rust_key", 1)
	check(not LootVault.sell_item("rust_key", 1)["ok"], "keys can't be sold")
	LootVault.items.clear()


# ---------------------------------------------------------------- digging
func _digging() -> void:
	var r := Robot.new()
	add_child(r)
	r.setup({"chassis": "light_frame", "legs": "cartwheel_bogies", "weapon_r": "gravedigger_claw", "core": "dynamo_cell"}, "enemy")
	check(Digging.dig_speed(r) == 1.5, "a robot with a Gravedigger Claw can dig (speed %.1f)" % Digging.dig_speed(r))
	r.parts["weapon_r"]["destroyed"] = true
	check(not Digging.can_dig(r), "a shot-off digging arm can't dig")
	r.queue_free()
	var r2 := Robot.new()
	add_child(r2)
	r2.setup({"chassis": "light_frame", "legs": "cartwheel_bogies", "weapon_r": "grapple_claw", "core": "dynamo_cell"}, "enemy")
	check(not Digging.can_dig(r2), "an ordinary claw can't dig")
	r2.queue_free()


# --------------------------------------------------------- live: Rustfield
func _rustfield_run() -> void:
	LootVault.items.clear()
	LootVault.run_reset()
	LootVault.add_item("tmap_rustfield_3", 1)
	GameState.deploying_junk = false
	GameState.set_deploy_map("rustfield")
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	var rooms: Array = w.treasure.get("rooms", [])
	var zones := {}
	var quest: LockedRoom = null
	for r in rooms:
		var lr := r as LockedRoom
		zones[lr.zone] = int(zones.get(lr.zone, 0)) + 1
		if lr.quest_id == "foremans_office":
			quest = lr
	check(int(zones.get("outer", 0)) >= 3 and int(zones.get("red", 0)) >= 3, "Rustfield seals rooms in both zones %s" % [zones])
	check(quest != null, "the Foreman's Office quest room is placed in Rustfield")
	var all_sealed := true
	var with_doors := true
	var chest_ok := true
	for r in rooms:
		var lr := r as LockedRoom
		if lr.doors.is_empty():
			with_doors = false
		if lr.containers.is_empty() or not lr.containers.any(func(c: LootContainer) -> bool: return c.kind == "strongroom_chest"):
			chest_ok = false
		for c in lr.containers:
			if not (c as LootContainer).sealed or (c as LootContainer).cap_override != lr.tier:
				all_sealed = false
	check(with_doors, "every locked room has shutters over its doors")
	check(all_sealed and chest_ok, "room containers are sealed, roll at the room tier, and include a strongroom chest")
	# Shutters really block: a ray through a door hits the shutter.
	var lr0 := rooms[0] as LockedRoom
	var door: Node3D = lr0.doors[0]
	var space := w.get_world_3d().direct_space_state
	var out := door.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(door.global_position + out * 3.0 + Vector3.UP, door.global_position - out * 3.0 + Vector3.UP)
	var hit := space.intersect_ray(q)
	check(not hit.is_empty() and hit["collider"] == door, "a sealed door blocks the doorway")
	# The player can't search through the wall.
	var sealed_c: LootContainer = lr0.containers[0]
	w.player.global_position = sealed_c.global_position + Vector3(0.5, 0, 0)
	await _frames(2)
	check(w.player.loot_interact.call("_nearest_target") != sealed_c, "sealed containers can't be searched")
	# Unlock with the right key.
	var tier_room: LockedRoom = null
	for r in rooms:
		if not (r as LockedRoom).is_quest():
			tier_room = r
			break
	var kid := String(Keyring.key_name_for_tier(tier_room.tier))
	check(not tier_room.unlock(w.player), "no key, no unlock (needs %s)" % kid)
	var key_id := ""
	for id in _of_type("key"):
		if int(Loot.item_info(id).get("opens_tier", -1)) == tier_room.tier:
			key_id = id
	LootVault.run_add_item(key_id, 1)
	var opened0 := int(HubState.stats.get("rooms_opened", 0))
	check(tier_room.unlock(w.player) and tier_room.is_open, "a %s opens the %s" % [Loot.item_name(key_id), tier_room.room_name])
	check(Keyring.count(key_id) == 0 and int(HubState.stats.get("rooms_opened", 0)) == opened0 + 1, "the key is spent and the room counts toward stats")
	check(tier_room.containers.all(func(c: LootContainer) -> bool: return not is_instance_valid(c) or not c.sealed), "unlocking unseals the containers")
	await _frames(3)
	var open_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create((tier_room.doors[0] as Node3D).global_position + (tier_room.doors[0] as Node3D).global_transform.basis.z * 3.0 + Vector3.UP, (tier_room.doors[0] as Node3D).global_position - (tier_room.doors[0] as Node3D).global_transform.basis.z * 0.5 + Vector3.UP))
	check(open_hit.is_empty() or open_hit["collider"] != tier_room.doors[0], "an unlocked door no longer blocks")
	# Quest room needs its own key.
	LootVault.run_add_item("ember_sigil", 1)
	check(not quest.unlock(w.player), "tier keys don't open quest rooms")
	LootVault.run_add_item("foremans_key", 1)
	check(quest.unlock(w.player), "the Foreman's Key opens the Foreman's Office")
	var watch := false
	for c in quest.containers:
		if is_instance_valid(c) and (c as LootContainer).kind == "strongroom_chest":
			for d in (c as LootContainer).roll_contents():
				if String(d["kind"]) == "item" and String(d["id"]) == "watch_foremans":
					watch = true
	check(watch, "the Foreman's Office chest holds the Foreman's Watch")
	# Dig sites.
	var sites: Array = w.treasure.get("dig_sites", [])
	var mapped: DigSite = null
	var caches := 0
	for s in sites:
		var ds := s as DigSite
		if ds.is_mapped():
			mapped = ds
		else:
			caches += 1
	check(caches >= 4, "unmapped buried caches are hidden around Rustfield (%d)" % caches)
	check(mapped != null and mapped.map_item == "tmap_rustfield_3" and mapped.zone == "outer", "a treasure map in the vault marks its dig site")
	check(mapped.dig_time(w.player) < 0.0 or Digging.can_dig(w.player), "without a digging arm the site can't be dug")
	var spare_slot := "weapon_l" if w.player.parts.has("weapon_l") else "weapon_r"
	var old_id := String(w.player.parts[spare_slot]["id"])
	w.player.parts[spare_slot]["id"] = "gravedigger_claw"
	check(absf(mapped.dig_time(w.player) - float(Digging.config()["dig_time"]) / 1.5) < 0.01, "a Gravedigger Claw digs in %.1f s" % mapped.dig_time(w.player))
	var drops := mapped.dig_up()
	check(not drops.is_empty() and mapped.is_dug and Keyring.count("tmap_rustfield_3") == 0, "digging up the site pays out and spends the map (%d drops)" % drops.size())
	check(drops.any(func(d: Dictionary) -> bool: return String(d["kind"]) == "item" and String(Loot.item_info(String(d["id"])).get("type", "")) == "collectible"), "a Prospector's Chart cache always holds a collectible")
	w.player.parts[spare_slot]["id"] = old_id
	# A terminal or Courier Uplink beside a sealed door stole Interact from it
	# (reviewer full run, 12/14). The placer keeps them clear of locked doors.
	var near_door := 0
	var door_n := 0
	for r in get_tree().get_nodes_in_group(LockedRoom.GROUP):   # the Vault Works vault too
		for dp in (r as LockedRoom).building.get("doors", []):
			door_n += 1
			for t in w.events.terminals:
				if is_instance_valid(t) and (t as Node3D).global_position.distance_to(dp as Vector3) < RaidEvents.LOCKED_DOOR_CLEARANCE - 0.5:
					near_door += 1
	var avoid_doors := w.events.avoid_list().filter(func(a: Dictionary) -> bool: return is_equal_approx(float(a["radius"]), RaidEvents.LOCKED_DOOR_CLEARANCE)).size()
	check(near_door == 0 and avoid_doors == door_n and door_n > 0, "no terminal sits within Interact reach of a locked-room door (%d doors, %d too close)" % [door_n, near_door])
	# Playtest through the real controls: walk up, hold Interact. Enemies
	# are paused so a patrol can't interrupt the hold.
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var room2: LockedRoom = null
	for r in rooms:
		if not (r as LockedRoom).is_open and not (r as LockedRoom).is_quest():
			room2 = r
			break
	var d2: Node3D = room2.doors[0]
	for id in _of_type("key"):
		if int(Loot.item_info(id).get("opens_tier", -1)) == room2.tier:
			LootVault.run_add_item(id, 1)
	w.player.global_position = d2.global_position + d2.global_transform.basis.z * 1.8
	w.player.velocity = Vector3.ZERO
	await _frames(3)
	var prompt0 := String(w.player.prompt_text)
	Input.action_press("interact")
	await _frames(int((LockedRoom.UNLOCK_TIME + 0.6) * Engine.physics_ticks_per_second))
	Input.action_release("interact")
	check(prompt0.contains("unlock") and room2.is_open, "holding Interact at a sealed door with the key opens it ('%s')" % prompt0)
	var site2: DigSite = null
	for s2 in sites:
		if (s2 as DigSite).is_dug:
			continue
		var clear := true
		for c in get_tree().get_nodes_in_group(LootContainer.GROUP):
			if (c as Node3D).global_position.distance_to((s2 as Node3D).global_position) < 6.0:
				clear = false
		if clear:
			site2 = s2
			break
	w.player.parts[spare_slot]["id"] = "gravedigger_claw"
	w.player.global_position = site2.global_position + Vector3(1.5, 0, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)
	print("  INFO  dig prompt: '%s' target=%s dist=%.1f" % [w.player.prompt_text, w.player.loot_interact.call("_nearest_target"), w.player.global_position.distance_to(site2.global_position)])
	var haul0 := LootVault.run_items.size() + w.player.cargo_parts.size() + w.player.cargo_scrap
	Input.action_press("interact")
	await _frames(int((site2.dig_time(w.player) + 0.6) * Engine.physics_ticks_per_second))
	Input.action_release("interact")
	check(site2.is_dug and LootVault.run_items.size() + w.player.cargo_parts.size() + w.player.cargo_scrap > haul0, "holding Interact on a buried cache with a digging arm digs it into the cargo bag")
	w.player.parts[spare_slot]["id"] = old_id
	# Nobody, rivals included, can empty a sealed container.
	var sealed_left: LootContainer = null
	for r in rooms:
		if not (r as LockedRoom).is_open:
			for c in (r as LockedRoom).containers:
				if is_instance_valid(c):
					sealed_left = c
			if sealed_left:
				break
	check(sealed_left != null and sealed_left.complete_search().is_empty() and sealed_left.has_loot(), "a sealed container gives nothing to anyone until its room is unlocked")
	# A map found mid-run marks a site right away.
	var before := get_tree().get_nodes_in_group(DigSite.GROUP).size()
	LootVault.run_add_item("tmap_rustfield_2", 1)
	w.on_item_found("tmap_rustfield_2")
	check(get_tree().get_nodes_in_group(DigSite.GROUP).size() == before + 1, "a treasure map picked up mid-run marks a new dig site")
	var cap := int(Digging.config().get("max_mapped_sites", 3))
	for k in cap + 2:
		w.on_item_found("tmap_rustfield_4")
	var open_mapped := get_tree().get_nodes_in_group(DigSite.GROUP).filter(func(n: Node) -> bool: return (n as DigSite).is_mapped() and not (n as DigSite).is_dug).size()
	check(open_mapped <= cap, "maps found mid-run respect max_mapped_sites (%d open, cap %d)" % [open_mapped, cap])
	before = get_tree().get_nodes_in_group(DigSite.GROUP).size()
	w.on_item_found("tmap_smelter_row_2")
	check(get_tree().get_nodes_in_group(DigSite.GROUP).size() == before, "maps for other yards don't mark sites here")
	w.queue_free()
	await _frames(3)
	LootVault.run_reset()
	LootVault.items.clear()


# ------------------------------------------------------- live: Smelter Row
func _smelter_run() -> void:
	GameState.extracts = int(MapDB.get_map("smelter_row").get("unlock_extracts", 2))
	GameState.set_deploy_map("smelter_row")
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	check(w.map_id == "smelter_row", "deployed to Smelter Row")
	var rooms: Array = w.treasure.get("rooms", [])
	var quests := rooms.filter(func(r: LockedRoom) -> bool: return r.is_quest()).map(func(r: LockedRoom) -> String: return r.quest_id)
	check(rooms.size() >= 6, "Smelter Row seals %d rooms" % rooms.size())
	check(quests.has("kiln_study") and quests.has("reliquary"), "Smelter Row places the Kiln Master's Study and the Reliquary %s" % [quests])
	var red_tiers := rooms.filter(func(r: LockedRoom) -> bool: return r.zone == "red" and not r.is_quest()).map(func(r: LockedRoom) -> int: return r.tier)
	check(red_tiers.all(func(t: int) -> bool: return t >= 3), "the Crucible only holds Cipher Vaults and better %s" % [red_tiers])
	w.queue_free()
	await _frames(3)
