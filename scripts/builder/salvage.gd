class_name Salvage
extends RefCounted
## C80 (H24): typed salvage. Breaking down a family part (Workshop break
## down, home Recycler) pays its usual Scrap plus that family's salvage
## (Ion Coils, Piston Rods, Optic Glass...). Salvage recipes spend one
## family's salvage plus Scrap to build a family part.
##
## Data: data/loot/salvage.json (merged into Loot's data): salvage items
## live in "items" (type "salvage", "family"), the yield table and the
## recipes in the "salvage" section. Counts are LootVault.items, so the
## stash grid shows them like any other material.


## {family id: salvage item id}, from the items' "family" field.
static func family_map() -> Dictionary:
	var out := {}
	var all := Loot.section("items")
	for id in all:
		var it: Dictionary = all[id]
		if String(it.get("type", "")) == "salvage" and String(it.get("family", "")) != "":
			out[String(it["family"])] = String(id)
	return out


## Every salvage item id, in family-name order.
static func ids() -> Array[String]:
	var out: Array[String] = []
	for f in family_map():
		out.append(String(family_map()[f]))
	out.sort_custom(func(a: String, b: String) -> bool: return item_name(a) < item_name(b))
	return out


static func is_salvage(item_id: String) -> bool:
	return String(Loot.item_info(item_id).get("type", "")) == "salvage"


static func item_name(item_id: String) -> String:
	return Loot.item_name(item_id)


static func item_color(item_id: String) -> Color:
	var c: Variant = Loot.item_info(item_id).get("color", [0.7, 0.7, 0.7])
	if c is Array and (c as Array).size() >= 3:
		return Color(float(c[0]), float(c[1]), float(c[2]))
	return Color(0.7, 0.7, 0.7)


## Salvage item for family `fam` ("" when none).
static func type_for_family(fam: String) -> String:
	return String(family_map().get(fam, ""))


static func type_for_part(part_id: String) -> String:
	return type_for_family(String(PartDB.get_part(part_id).get("family", "")))


static func count(item_id: String) -> int:
	return LootVault.item_count(item_id)


static func _cfg() -> Dictionary:
	return Loot.section("salvage")


# ------------------------------------------------------------------ yields
## What breaking down `inst` pays in salvage: {item id: n} (empty for
## junk and for parts with no family).
static func yield_for(inst: Dictionary) -> Dictionary:
	var id := String(inst.get("id", ""))
	if id == "" or PartDB.is_junk(id):
		return {}
	var sid := type_for_part(id)
	if sid == "":
		return {}
	var table: Dictionary = _cfg().get("yield_by_tier", {})
	var t := Loot.effective_tier(inst)
	var n := int(table.get(PartDB.TIER_NAMES[clampi(t, 0, PartDB.TIER_NAMES.size() - 1)], 0))
	if n <= 0:
		return {}
	n += int(_cfg().get("per_star", 1)) * int(inst.get("stars", 0))
	return {sid: n}


static func yield_for_uid(uid: String) -> Dictionary:
	return yield_for(GameState.get_instance(uid))


## Adds a yield to the vault.
static func grant(y: Dictionary) -> void:
	for sid in y:
		if int(y[sid]) > 0:
			LootVault.add_item(String(sid), int(y[sid]))


## "+2 Ion Coil" ("" for an empty yield).
static func yield_text(y: Dictionary) -> String:
	var parts: Array[String] = []
	for sid in y:
		parts.append("+%d %s" % [int(y[sid]), item_name(String(sid))])
	return ", ".join(parts)


## Sums yields into `into` (for bulk break downs).
static func add_into(into: Dictionary, y: Dictionary) -> void:
	for sid in y:
		into[sid] = int(into.get(sid, 0)) + int(y[sid])


# ----------------------------------------------------------------- recipes
static func recipes() -> Array:
	var out: Array = []
	for r in _cfg().get("recipes", []):
		if r is Dictionary and PartDB.parts.has(String((r as Dictionary).get("part", ""))):
			out.append(r)
	return out


static func recipe(rid: String) -> Dictionary:
	for r in recipes():
		if String(r.get("id", "")) == rid:
			return r
	return {}


## Family of a recipe's part ("" if none).
static func recipe_family(r: Dictionary) -> String:
	return String(PartDB.get_part(String(r.get("part", ""))).get("family", ""))


## "8 Ion Coil + 120 Scrap"
static func cost_text(r: Dictionary) -> String:
	var parts: Array[String] = []
	var sv: Dictionary = r.get("salvage", {})
	for sid in sv:
		parts.append("%d %s" % [int(sv[sid]), item_name(String(sid))])
	if int(r.get("scrap", 0)) > 0:
		parts.append("%d Scrap" % int(r["scrap"]))
	return " + ".join(parts)


## "" when recipe `rid` can be crafted now, else what's short.
static func craft_block(rid: String) -> String:
	var r := recipe(rid)
	if r.is_empty():
		return "Unknown salvage recipe."
	var short: Array[String] = []
	var sv: Dictionary = r.get("salvage", {})
	for sid in sv:
		var miss := int(sv[sid]) - count(String(sid))
		if miss > 0:
			short.append("%d %s" % [miss, item_name(String(sid))])
	var sc := int(r.get("scrap", 0))
	if GameState.scrap < sc:
		short.append("%d Scrap" % (sc - GameState.scrap))
	if short.is_empty():
		return ""
	return "Need %s to build %s: short %s." % [cost_text(r), PartDB.part_name(String(r["part"])), " and ".join(short)]


## Builds recipe `rid`'s part. Returns "" or a player-facing error.
static func craft(rid: String) -> String:
	var why := craft_block(rid)
	if why != "":
		return why
	var r := recipe(rid)
	var sv: Dictionary = r.get("salvage", {})
	for sid in sv:
		LootVault.add_item(String(sid), -int(sv[sid]))
	GameState.scrap -= int(r.get("scrap", 0))
	GameState.add_part(String(r["part"]))
	HubState.bump_stat("salvage_crafts")
	GameState.save_game()
	return ""
