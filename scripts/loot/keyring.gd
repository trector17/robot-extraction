class_name Keyring
extends RefCounted
## Keys for locked rooms. A key counts if it is in the vault (your keyring
## at home), was picked up this run, or is stowed in a chassis hold (carried
## or in the stash, see HoldStock). Using one spends the run copy first.
## Keys are items in data/loot/treasure.json: type "key" with opens_tier
## (tier keys) or quest_room (named quest keys).


static func count(id: String) -> int:
	return int(LootVault.run_items.get(id, 0)) + LootVault.item_count(id) \
		+ HoldStock.count(HoldStock.run_containers(), id) + HoldStock.count(HoldStock.home_containers(), id)


## Tier keys fit exactly one room tier: a key opens a room only when its
## opens_tier is the room's tier (playtest 12-18: a Null-grade key must
## never be burnt on a common door). Compared as tier ids, not by order, so
## inserting a tier (e.g. a new purple between blue and orange) can't make
## one tier's key open another's rooms.
static func same_tier(a: Variant, b: Variant) -> bool:
	var na := typeof(a) == TYPE_INT or typeof(a) == TYPE_FLOAT
	var nb := typeof(b) == TYPE_INT or typeof(b) == TYPE_FLOAT
	if na and nb:
		return int(a) == int(b)
	return str(a) == str(b)


## True if tier key `id` fits a room of `tier` (quest keys never do).
static func fits(id: String, tier: Variant) -> bool:
	var it := Loot.item_info(id)
	if String(it.get("type", "")) != "key" or not it.has("opens_tier"):
		return false
	return same_tier(it["opens_tier"], tier)


## A held tier key that opens a room of exactly `tier` ("" if none).
static func key_for_tier(tier: Variant) -> String:
	var all := Loot.section("items")
	for id in all:
		if fits(String(id), tier) and count(String(id)) > 0:
			return String(id)
	return ""


## Held tier keys that do NOT fit a room of `tier` (for the "wrong key" hint).
static func other_tier_keys(tier: Variant) -> Array[String]:
	var out: Array[String] = []
	var all := Loot.section("items")
	for id in all:
		var it: Dictionary = all[id]
		if String(it.get("type", "")) == "key" and it.has("opens_tier") and not fits(String(id), tier) and count(String(id)) > 0:
			out.append(String(id))
	return out


## Name of the tier key that opens the room, owned or not.
static func key_name_for_tier(tier: Variant) -> String:
	var all := Loot.section("items")
	for id in all:
		if fits(String(id), tier):
			return String(all[id].get("name", id))
	return "a tier %s key" % str(tier)


## Spends one key. Returns false if none is held.
static func consume(id: String) -> bool:
	var run_n := int(LootVault.run_items.get(id, 0))
	if run_n > 0:
		if run_n == 1:
			LootVault.run_items.erase(id)
		else:
			LootVault.run_items[id] = run_n - 1
		return true
	if HoldStock.spend(HoldStock.run_containers(), id):
		return true
	if LootVault.item_count(id) > 0:
		LootVault.items[id] = LootVault.item_count(id) - 1
		if int(LootVault.items[id]) <= 0:
			LootVault.items.erase(id)
		LootVault.save_game()
		return true
	if HoldStock.spend(HoldStock.home_containers(), id):
		GameState.save_game()
		return true
	return false
