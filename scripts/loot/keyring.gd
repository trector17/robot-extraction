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


## The weakest tier key that opens a room of `tier` ("" if none).
static func key_for_tier(tier: int) -> String:
	var best := ""
	var best_t := 99
	var all := Loot.section("items")
	for id in all:
		var it: Dictionary = all[id]
		if String(it.get("type", "")) != "key" or not it.has("opens_tier"):
			continue
		var t := int(it["opens_tier"])
		if t >= tier and t < best_t and count(String(id)) > 0:
			best = String(id)
			best_t = t
	return best


## Name of the weakest tier key that would open the room, owned or not.
static func key_name_for_tier(tier: int) -> String:
	var all := Loot.section("items")
	for id in all:
		var it: Dictionary = all[id]
		if String(it.get("type", "")) == "key" and int(it.get("opens_tier", -1)) == tier:
			return String(it.get("name", id))
	return "a tier %d key" % tier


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
