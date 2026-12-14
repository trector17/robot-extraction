class_name WreckPockets
extends RefCounted
## What a rogue bot was carrying when it went down. On death its enemy
## type's pocket table (Loot.enemy_table) is rolled once: scrap joins the
## wreck's loose scrap, parts become extra strippable salvage entries
## ({slot: "pocket", id, instance}), items go into a small loot bag on the
## ground and crates drop beside the wreck as LockedCrates.


## Rolls and applies pocket loot. Returns the drops that were rolled.
## map_id / zone pick the zone's pocket table and tier cap (empty = Loot's
## current map / zone). The deployment passes the zone the bot spawned in.
static func fill(wreck: Robot, enemy_type: String, rng: RandomNumberGenerator = null, map_id: String = "", zone: String = "") -> Array:
	var r := rng
	if r == null:
		r = RandomNumberGenerator.new()
		r.randomize()
	var drops := Loot.roll(Loot.enemy_table(enemy_type, zone, map_id), r, map_id, zone)
	var bag_drops: Array = []
	var parent := wreck.get_parent()
	var crate_n := 0
	for d in drops:
		match String(d.get("kind", "")):
			"scrap":
				wreck.salvage_scrap += int(d.get("amount", 0))
			"part":
				var inst: Dictionary = d["instance"]
				wreck.salvage.append({"slot": "pocket", "id": String(inst.get("id", "")), "instance": inst})
			"item", "gadget":
				bag_drops.append(d)
			"crate":
				if parent == null:
					continue
				var crate := LockedCrate.create(int(d["tier"]))
				parent.add_child(crate)
				crate_n += 1
				var a := r.randf_range(0, TAU)
				crate.global_position = wreck.global_position + Vector3(cos(a), 0, sin(a)) * (1.8 + crate_n * 0.6)
				crate.global_position.y = 0.0
	bag_drops.append_array(Attachments.roll_bonus("wreck", zone, r))  # after the table roll
	if not bag_drops.is_empty() and parent != null:
		var bag := LootContainer.create("bag")
		bag.display_name = "Loot Bag"
		bag.prefill(bag_drops)
		bag.set_meta(RareFanfare.DONE_META, true)  # the wreck's fanfare covers it
		parent.add_child(bag)
		var a2 := r.randf_range(0, TAU)
		bag.global_position = wreck.global_position + Vector3(cos(a2), 0, sin(a2)) * 1.5
		bag.global_position.y = 0.0
	if wreck.is_inside_tree():
		RareFanfare.celebrate(drops + bag_drops, wreck)  # C104
	return drops
