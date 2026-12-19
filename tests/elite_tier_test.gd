extends Node
## Elite tier test: the purple tier 4 between Refined (3) and Legendary (5).
## Covers the ladder, drop tables, save migration, parts, rooms and keys.
## Run headless:  godot --headless --path . res://tests/elite_tier_test.tscn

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


func _run() -> void:
	print("== Elite tier test ==")
	Loot.reload()
	_ladder()
	_rolls()
	_migration()
	_parts()
	_rooms_and_keys()
	_visuals()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _ladder() -> void:
	check(Loot.tier_count() == 7, "seven rarity tiers")
	check(PartDB.TIER_NAMES.size() == 7, "PartDB names seven tiers")
	var want := ["Junk", "Scrap", "Standard", "Refined", "Elite", "Legendary", "Mystic"]
	for t in want.size():
		check(Loot.tier_name(t) == want[t], "tier %d is %s (loot.json)" % [t, want[t]])
		check(PartDB.TIER_NAMES[t] == want[t], "tier %d is %s (PartDB)" % [t, want[t]])
	check(PartDB.TIER_ELITE == 4 and PartDB.TIER_LEGENDARY == 5 and PartDB.TIER_MYSTIC == 6,
		"tier constants Elite 4, Legendary 5, Mystic 6")
	var c := Loot.tier_color(4)
	check(c.is_equal_approx(Color(0.68, 0.32, 1.0)), "Elite is purple (%s)" % c)
	check(c.b > c.r and c.b > c.g, "Elite colour is blue-violet, not orange")
	for t in [3, 5]:
		var o := Loot.tier_color(t)
		check(absf(o.r - c.r) + absf(o.g - c.g) + absf(o.b - c.b) > 0.3,
			"Elite colour differs from %s" % Loot.tier_name(t))
	var g := Loot.tier_glow(4)
	check(g > Loot.tier_glow(3) and g < Loot.tier_glow(5), "Elite glow %.2f sits between Refined and Legendary" % g)
	# Crate scale is separate: five crate tiers, colours borrowed from item tiers + 1.
	check(Loot.crate_tier_max() == 5, "crate tiers unchanged (5)")
	check(Loot.crate_item_tier(3) == PartDB.TIER_ELITE, "Cipher crate reads as Elite")
	check(Loot.crate_item_tier(5) == PartDB.TIER_MYSTIC, "Null crate reads as Mystic")
	check(Loot.crate_cap(3) == 3 and Loot.crate_cap(4) == 3 and Loot.crate_cap(6) == 5,
		"item cap -> crate cap mapping (3->3, 4->3, 6->5)")


func _elite_parts_in(table: String, map_id: String, zone: String, n: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var hits := 0
	for i in n:
		for d in Loot.roll(table, rng, map_id, zone):
			if String(d.get("kind", "")) == "part" and Loot.part_tier(String(d["instance"]["id"])) == PartDB.TIER_ELITE:
				hits += 1
	return hits


func _rolls() -> void:
	check(Loot.zone_cap("smelter_row", "red") == 4, "Smelter Row red yard caps at Elite")
	check(Loot.zone_cap("static_docks", "outer") == 4, "Static Docks outer caps at Elite")
	check(Loot.zone_cap("rustfield", "red") == 3, "Rustfield red stays capped at Refined")
	check(Loot.zone_cap("the_crucible", "red") == 6, "Crucible red reaches Mystic")
	check(_elite_parts_in("e_slag_elite", "smelter_row", "red", 300) > 0, "Smelter red elite enemies drop Elite parts")
	check(_elite_parts_in("crate_t3", "static_docks", "outer", 100) > 0, "Cipher crate rolls Elite parts at docks")
	check(_elite_parts_in("e_slag_elite", "rustfield", "red", 300) == 0, "Rustfield never rolls Elite parts")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var got_room := false
	for i in 20:
		for d in Loot.roll("room_chest_t4", rng, "", "", 4):
			if String(d.get("kind", "")) == "part" and Loot.part_tier(String(d["instance"]["id"])) == 4:
				got_room = true
	check(got_room, "Amethyst Lockup chest guarantees Elite parts")
	# Elite items exist in each item family.
	for type in ["key", "collectible", "valuable"]:
		check(not Loot.items_of(type, 4).is_empty(), "Elite %s exists" % type)
	var elite_gadgets := 0
	for gid in GadgetDB.ids():
		if int(GadgetDB.info(String(gid)).get("tier", 0)) == 4:
			elite_gadgets += 1
	check(elite_gadgets >= 2, "Elite gadgets exist (%d)" % elite_gadgets)
	var elite_mods := 0
	for aid in Attachments.all_ids():
		if int(Attachments.info(String(aid)).get("tier", 0)) == 4:
			elite_mods += 1
	check(elite_mods >= 5, "Elite weapon mods exist (%d)" % elite_mods)


func _migration() -> void:
	var f := {"trophies": {"rare": {"3": "a", "4": "leg", "5": "myth"}}, "other": {"4": 1}}
	HubState.migrate_elite_tiers(f)
	var rare: Dictionary = f["trophies"]["rare"]
	check(rare.get("3") == "a", "migration keeps tier 3 trophies")
	check(rare.get("5") == "leg" and rare.get("6") == "myth" and not rare.has("4"),
		"migration moves old Legendary 4->5 and Mystic 5->6")
	check(f["other"].has("4"), "migration only touches item-tier keyed data")
	var empty := {}
	HubState.migrate_elite_tiers(empty)
	check(empty.is_empty(), "migration is safe on saves with no trophies")
	check(HubState.SAVE_VERSION >= 2, "save version bumped for the Elite migration")
	# A version-1 save on disk loads migrated; a version-2 save is left alone.
	var path := "user://elite_tier_test_hub.json"
	var old_path := HubState.save_path
	var old_flags: Dictionary = HubState.flags.duplicate(true)
	HubState.save_path = path
	SafeSave.write_json(path, {"version": 1, "flags": {"trophies": {"rare": {"4": "leg"}}}})
	HubState.load_game()
	check(HubState.flags["trophies"]["rare"].get("5") == "leg", "v1 hub save loads with Legendary at tier 5")
	HubState.save_game()
	HubState.load_game()
	check(HubState.flags["trophies"]["rare"].get("5") == "leg" and not HubState.flags["trophies"]["rare"].has("6"),
		"v2 save is not migrated twice")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	HubState.save_path = old_path
	HubState.flags = old_flags


func _parts() -> void:
	for slot in PartDB.PART_TYPES:
		check(not Loot.parts_of_tier(4, slot).is_empty(), "slot %s has an Elite part" % slot)


func _rooms_and_keys() -> void:
	var types: Dictionary = Loot.section("rooms").get("types", {})
	for t in range(1, 7):
		check(types.has(str(t)), "room type tier %d exists" % t)
	var r4: Dictionary = types.get("4", {})
	check(String(r4.get("name", "")) == "Amethyst Lockup", "tier 4 room is the Amethyst Lockup")
	for k in ["table", "chest"]:
		var tid := String(r4.get(k, ""))
		if tid != "":
			check(Loot.section("tables").has(tid), "room tier 4 %s '%s' exists" % [k, tid])
	var by_tier := {}
	var items := Loot.section("items")
	for id in items:
		var it: Dictionary = items[id]
		if String(it.get("type", "")) == "key" and it.has("opens_tier"):
			by_tier[int(it["opens_tier"])] = id
	for t in range(1, 7):
		check(by_tier.has(t), "a tier key opens tier %d" % t)
	check(Keyring.fits(String(by_tier[6]), PartDB.TIER_MYSTIC) and not Keyring.fits(String(by_tier[6]), PartDB.TIER_LEGENDARY), "the top key fits Mystic rooms only (exact tier)")
	check(Loot.section("tables").has("room_t4") and Loot.section("tables").has("room_chest_t4"),
		"room_t4 / room_chest_t4 tables exist")


func _decor(tier: int) -> int:
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1, 0.6, 0.8)
	mi.mesh = bm
	root.add_child(mi)
	add_child(root)
	var n := TierStyle.apply(root, tier, "elite_probe")
	root.queue_free()
	return n


func _visuals() -> void:
	var e := _decor(4)
	check(e > 0, "Elite dressing adds decorations (%d)" % e)
	check(TierStyle.seam_color(4) != TierStyle.seam_color(3) and TierStyle.seam_color(4) != TierStyle.seam_color(5),
		"Elite seam colour is its own")
	check(e != _decor(3) or e != _decor(5), "Elite dressing differs from Refined/Legendary")
