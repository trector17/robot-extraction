extends Node
## Loot-side persistent state: the crate Vault, cracking tools and their
## charges, valuables/components, and the current run's non-part haul.
## Parts still live in GameState's stash; Credits live in HubState's
## ledger (when that autoload exists), Scrap in GameState.scrap.
## Saved to its own file so it never collides with GameState's save.

signal changed

const DEFAULT_SAVE_PATH := "user://scrapline_loot.json"
## 2: five crate rarities (2026-12-12). Tier 4 used to be Null, now Encrypted;
## Null is tier 5, so version-1 saves move their tier 4 crates to 5.
const SAVE_VERSION := 2

var save_path: String = DEFAULT_SAVE_PATH
var vault: Array = []            # [{"uid", "tier"}] locked crates at base
var vault_slots: int = 4
## Crates that came home while the vault was full (playtest M-17, C36).
## Same shape as vault entries. They wait here, never deleted, until the
## pilot claims them into a free slot (claim_overflow).
var overflow: Array = []
var tools: Dictionary = {}       # tool_id -> Array of remaining charges per copy
var items: Dictionary = {}       # item_id -> count (valuables, components)
var fallback_credits: int = 0    # used only if HubState is missing
var ledger: Array = []           # last 200 [{t, currency, delta, reason}]

# Current run (lost on link severed, banked on extract)
var run_items: Dictionary = {}
var run_crates: Array = []       # [tier, ...]
var run_gadgets: Dictionary = {}  # {gadget id: n} found this run with no belt room


func _ready() -> void:
	save_path = SaveProfile.path_for(DEFAULT_SAVE_PATH)  # economy profile (scripts/dev/save_profile.gd)
	load_game()


# ---------------------------------------------------------------- currency
func credits() -> int:
	var hub := get_node_or_null("/root/HubState")
	if hub and hub.has_method("get_balance"):
		return int(hub.call("get_balance", "credits"))
	if hub and "credits" in hub:
		return int(hub.get("credits"))
	return fallback_credits


## Adds (or with negative delta, spends) a currency. Returns false if the
## player cannot afford a negative change. currency: "credits" or "scrap".
func change(currency: String, delta: int, reason: String) -> bool:
	if delta < 0 and balance(currency) < -delta:
		return false
	match currency:
		"scrap":
			GameState.scrap += delta
			GameState.save_game()
		"credits":
			var hub := get_node_or_null("/root/HubState")
			if hub and hub.has_method("change"):
				hub.call("change", "credits", delta, reason)
			else:
				fallback_credits += delta
	ledger.append({"t": int(Time.get_unix_time_from_system()), "currency": currency, "delta": delta, "reason": reason})
	if ledger.size() > 200:
		ledger = ledger.slice(ledger.size() - 200)
	save_game()
	changed.emit()
	return true


func balance(currency: String) -> int:
	return GameState.scrap if currency == "scrap" else credits()


# --------------------------------------------------------------- run haul
func run_reset() -> void:
	run_items.clear()
	run_crates.clear()
	run_gadgets.clear()


func run_add_item(id: String, n: int = 1) -> void:
	run_items[id] = int(run_items.get(id, 0)) + n


func run_add_gadget(id: String, n: int = 1) -> void:
	run_gadgets[id] = int(run_gadgets.get(id, 0)) + n


func run_add_crate(tier: int) -> void:
	run_crates.append(tier)


## What the run is carrying besides parts and Scrap: "1x Old Battery",
## crate names, "2x Flare". Read by bank_run and the death banner.
func run_haul_names() -> Array[String]:
	var out: Array[String] = []
	for id in run_items:
		out.append("%dx %s" % [run_items[id], Loot.item_name(String(id))])
	for t in run_crates:
		out.append(String(Loot.crate_info(int(t)).get("name", "Crate")))
	for id in run_gadgets:
		out.append("%dx %s" % [run_gadgets[id], GadgetDB.gadget_name(String(id))])
	return out


## Called from GameState.finish_run. Returns a short report line.
## Debrief line for banked crates (playtest 2 SELL-10): where to open them.
static func crack_hint() -> String:
	if HomeBase.is_built("workbench"):
		return "Crack crates at your Workbench or the Pilot Bay crate counter."
	return "Crack crates at the Pilot Bay crate counter."


func bank_run(extracted: bool) -> String:
	run_items.erase("vault_code")   # VaultRoom.ITEM: the digits were for that raid only
	var parts_txt := run_haul_names()
	var txt := ", ".join(parts_txt)
	var report := ""
	if extracted:
		for id in run_items:
			add_item(String(id), int(run_items[id]))
		for id in run_gadgets:
			GameState.add_gadget(String(id), int(run_gadgets[id]))
		if not run_gadgets.is_empty():
			GameState.save_game()
		var stored := 0
		for t in run_crates:
			if not add_crate(int(t)):
				park_crate(int(t))
			stored += 1
		if txt != "":
			report = " Also banked: %s." % txt
		if not run_crates.is_empty():
			# SELL-10: say where banked crates get opened.
			report += " " + crack_hint()
		if stored > 0:
			_bump_stat("crates_hauled", stored)
		if not overflow.is_empty() and not run_crates.is_empty():
			report += " " + overflow_note()
	elif txt != "":
		report = " Also lost: %s." % txt
	run_reset()
	save_game()
	changed.emit()
	return report


# ------------------------------------------------------------- vault/tools
func add_crate(tier: int) -> bool:
	if vault.size() >= vault_slots:
		return false
	vault.append({"uid": Loot.new_uid().replace("p_", "c_"), "tier": tier})
	save_game()
	changed.emit()
	return true


## Tyler 12/16: a crate-only exit lifts just the crate to base storage
## mid-raid. It lands in the vault (overflow if full) and is saved now, so
## it stays safe whatever happens to the pilot afterwards. Returns true if
## it had to wait in overflow.
func lift_crate(tier: int) -> bool:
	var parked := not add_crate(tier)
	if parked:
		park_crate(tier)
	_bump_stat("crates_hauled", 1)
	return parked


func vault_full() -> bool:
	return vault.size() >= vault_slots


## Parks a crate in overflow (vault full). Never fails, never deletes.
func park_crate(tier: int) -> void:
	overflow.append({"uid": Loot.new_uid().replace("p_", "c_"), "tier": tier})
	save_game()
	changed.emit()


## Moves overflow crate `index` into a free vault slot. index -1 claims as
## many as fit, oldest first. {ok, msg, claimed}.
func claim_overflow(index: int = -1) -> Dictionary:
	if overflow.is_empty():
		return _result(false, "No crates waiting in overflow.", {"claimed": 0})
	if vault_full():
		return _result(false, "Vault full (%d/%d). Crack or sell a crate, or buy a slot, to make room." % [vault.size(), vault_slots], {"claimed": 0})
	if index >= overflow.size():
		return _result(false, "That overflow crate is gone.", {"claimed": 0})
	var claimed := 0
	if index >= 0:
		vault.append(overflow[index])
		overflow.remove_at(index)
		claimed = 1
	else:
		while not overflow.is_empty() and not vault_full():
			vault.append(overflow.pop_front())
			claimed += 1
	save_game()
	changed.emit()
	var msg := "Moved %d crate(s) from overflow into the vault (%d/%d)." % [claimed, vault.size(), vault_slots]
	if not overflow.is_empty():
		msg += " %d still waiting." % overflow.size()
	return _result(true, msg, {"claimed": claimed})


## The one-line overflow notice ("" when nothing waits).
func overflow_note() -> String:
	if overflow.is_empty():
		return ""
	return "Vault full: %d crate(s) waiting in overflow. Claim them when a slot frees." % overflow.size()


## In-run: true if a crate lifted now would not fit the vault on extract
## (vault plus crates already secured this run fill every slot).
func lift_would_overflow() -> bool:
	return vault.size() + run_crates.size() >= vault_slots


## In-run lift warning ("" when the crate will fit).
func lift_warning() -> String:
	if not lift_would_overflow():
		return ""
	return "Vault full: %d/%d, this crate will wait in overflow" % [mini(vault.size() + run_crates.size(), vault_slots), vault_slots]


func add_item(id: String, n: int = 1) -> void:
	if Loot.item_info(id).get("type", "") == "tool":
		for i in n:
			add_tool(id)
		return
	items[id] = int(items.get(id, 0)) + n
	if int(items[id]) <= 0:
		items.erase(id)
	save_game()
	changed.emit()


func item_count(id: String) -> int:
	return int(items.get(id, 0))


func add_tool(id: String) -> void:
	var charges := int(Loot.tool_info(id).get("charges", 1))
	if not tools.has(id):
		tools[id] = []
	(tools[id] as Array).append(charges)
	save_game()
	changed.emit()


func tool_charges(id: String) -> int:
	var total := 0
	for c in tools.get(id, []):
		total += int(c)
	return total


## The owned tool (with charges) that opens this crate tier. Tyler 12/19:
## crate tools fit only their own tier, like room keys, so a rare tool is
## never spent on a lower crate.
func best_tool_for(tier: int) -> String:
	for id in tools:
		if int(Loot.tool_info(String(id)).get("opens", 0)) == tier and tool_charges(String(id)) > 0:
			return String(id)
	return ""


func use_tool_charge(id: String) -> bool:
	var arr: Array = tools.get(id, [])
	for i in arr.size():
		if int(arr[i]) > 0:
			arr[i] = int(arr[i]) - 1
			if int(arr[i]) <= 0:
				arr.remove_at(i)
			if arr.is_empty():
				tools.erase(id)
			save_game()
			return true
	return false


# ---------------------------------------------------------------- economy
# Every operation returns {"ok": bool, "msg": String, ...} so the Salvage
# Bay (and later the hub shops) can show the message as-is.

func _bump_stat(key: String, by: int = 1) -> void:
	var hs := get_node_or_null("/root/HubState")
	if hs:
		hs.call("bump_stat", key, by)


func _result(ok: bool, msg: String, extra: Dictionary = {}) -> Dictionary:
	var r := {"ok": ok, "msg": msg}
	r.merge(extra)
	return r


## Spare copies of a part: owned minus what the current loadout needs.
## Junk parts are never spare (they can't be sold or broken down).
func spare_count(part_id: String) -> int:
	if PartDB.get_part(part_id).is_empty() or PartDB.is_junk(part_id):
		return 0
	return maxi(0, GameState.owned(part_id) - GameState.count_in_loadout(GameState.loadout, part_id))


# The garage Salvage Bay is a remote fence (design D2): it pays fence_rate
# (data/loot.json salvage_bay) of what the hub pays, for the exact copy the
# player picked. Full price, crate cracking and break-down live in the hub
# (Gearhead's, the Pilot Bay crate counter / Workbench, Workshop / Recycler).

func fence_rate() -> float:
	return clampf(float(Loot.section("salvage_bay").get("fence_rate", 0.6)), 0.0, 1.0)


## What the fence pays for something the hub would buy for `full` Credits.
func fence_price(full: int) -> int:
	return int(floor(float(full) * fence_rate()))


## Credits a sale of n of a valuable / collectible pays at `rate` (1.0 =
## Gearhead's, fence_rate() = Salvage Bay), the Collector's Case sale perk
## included. The one formula for both the quoted price and the payout.
func item_sale_price(id: String, n: int = 1, rate: float = 1.0) -> int:
	return int(floor(Loot.item_sell_value(id) * n * rate * CollectorCase.perk_mult("sell")))


## Credits selling a complete set pays at `rate`, bonus and sale perk included.
func set_sale_price(set_id: String, rate: float = 1.0) -> int:
	var prog := set_progress(set_id)
	return int(floor((int(prog["value"]) + int(prog["bonus"])) * rate * CollectorCase.perk_mult("sell")))


## Credits sell_all_valuables(rate) pays, sale perk included.
func valuables_sale_price(rate: float = 1.0) -> int:
	return int(floor(valuables_value() * rate * CollectorCase.perk_mult("sell")))


## Remote-fence offer for one exact stash copy (0 = can't be sold).
func fence_part_value(uid: String) -> int:
	if VendorLogic.sell_block_reason_uid(uid) != "":
		return 0
	return fence_price(VendorLogic.instance_price(GameState.get_instance(uid)))


## Sells exactly this copy through the remote fence.
func fence_part(uid: String) -> Dictionary:
	var why := VendorLogic.sell_block_reason_uid(uid)
	if why != "":
		return _result(false, {"Equipped": "That copy is fitted to your bot. Unequip it first.", "Not owned": "You don't own that part.", "Junk: worthless": "Junk parts are worthless to the fence.", "Locked": GameState.LOCKED_WHY}.get(why, GameState.stored_why(uid) if GameState.is_stored(uid) else why))
	var inst := GameState.get_instance(uid)
	var id := String(inst["id"])
	var value := fence_part_value(uid)
	VendorLogic.record_sale(GameState.remove_part(uid), value)
	GameState.save_game()
	change("credits", value, "fence_part")
	_bump_stat("parts_sold")
	return _result(true, "Fenced %s for %d Credits (Gearhead's pays %d in person)." % [PartDB.part_name(id), value, VendorLogic.instance_price(inst)], {"credits": value})


## Remote-fence sale of n valuables / collectibles.
func fence_item(id: String, n: int = 1) -> Dictionary:
	return sell_item(id, n, fence_rate())


## Sells n of a valuable (components and tools can't be sold).
## `rate` < 1 is the remote fence's cut (fence_item); the hub pays 1.0.
func sell_item(id: String, n: int = 1, rate: float = 1.0) -> Dictionary:
	var info := Loot.item_info(id)
	if info.is_empty() or not String(info.get("type", "")) in ["valuable", "collectible"]:
		return _result(false, "%s can't be sold." % Loot.item_name(id))
	var have := item_count(id)
	if have <= 0 or n <= 0:
		return _result(false, "You have no %s." % Loot.item_name(id))
	n = mini(n, have)
	var value := item_sale_price(id, n, rate)  # C87: Collector's Case perk included
	items[id] = have - n
	if int(items[id]) <= 0:
		items.erase(id)
	change("credits", value, "sell_item")
	_bump_stat("collectibles_sold" if String(info.get("type", "")) == "collectible" else "valuables_sold", n)
	return _result(true, "Sold %dx %s for %d Credits." % [n, Loot.item_name(id), value], {"credits": value})


func valuables_value() -> int:
	var total := 0
	for id in items:
		if String(Loot.item_info(String(id)).get("type", "")) == "valuable":
			total += Loot.item_sell_value(String(id)) * int(items[id])
	return total


func sell_all_valuables(rate: float = 1.0) -> Dictionary:
	var total := valuables_sale_price(rate)  # C87: Collector's Case perk included
	var count := 0
	for id in items.keys():
		if String(Loot.item_info(String(id)).get("type", "")) != "valuable":
			continue
		count += int(items[id])
		items.erase(id)
	if count == 0:
		return _result(false, "No valuables to sell.")
	change("credits", total, "sell_item")
	_bump_stat("valuables_sold", count)
	return _result(true, "Sold %d valuables for %d Credits." % [count, total], {"credits": total})


# ------------------------------------------------------------ collections
## Collection sets (data/loot/treasure.json collection_sets): owning one of
## every piece lets you sell the full set at once for a bonus.
func set_progress(set_id: String) -> Dictionary:
	var st: Dictionary = Loot.section("collection_sets").get(set_id, {})
	var pieces: Array = st.get("items", [])
	var have := 0
	var value := 0
	for id in pieces:
		if item_count(String(id)) > 0:
			have += 1
		value += Loot.item_sell_value(String(id))
	return {"have": have, "total": pieces.size(), "value": value, "bonus": int(st.get("bonus", 0)), "complete": pieces.size() > 0 and have == pieces.size()}


func sell_set(set_id: String, rate: float = 1.0) -> Dictionary:
	var st: Dictionary = Loot.section("collection_sets").get(set_id, {})
	if st.is_empty():
		return _result(false, "Unknown collection.")
	var prog := set_progress(set_id)
	if not bool(prog["complete"]):
		return _result(false, "%s: %d of %d pieces. Find the rest first." % [String(st.get("name", set_id)), int(prog["have"]), int(prog["total"])])
	var total := set_sale_price(set_id, rate)  # C87: Collector's Case perk included
	for id in st.get("items", []):
		items[id] = item_count(String(id)) - 1
		if int(items[id]) <= 0:
			items.erase(id)
	change("credits", total, "sell_set")
	var hs := get_node_or_null("/root/HubState")
	if hs:
		hs.call("bump_stat", "sets_completed")
	return _result(true, "Sold the full %s for %d Credits (%d collector's bonus)." % [String(st.get("name", set_id)), total, int(prog["bonus"])], {"credits": total})


## The tool type that opens this tier, owned or not (used for "Need Arc
## Cutter" hints). Tools fit only their own crate tier (Tyler 12/19).
func tool_needed_for(tier: int) -> String:
	var all := Loot.section("tools")
	for id in all:
		if int(all[id].get("opens", 0)) == tier:
			return String(id)
	return ""


## Cracks the crate in vault slot `index` with the tool of its tier. Banks everything and returns the drops for the reveal.
## Pass a seeded rng for deterministic tests.
## tool_override: crack it with this tool (home workbench: the one the pilot
## picked). free_tool: the tool isn't the pilot's (Pilot Bay clerk), so no
## charge is spent.
func open_crate(index: int, rng: RandomNumberGenerator = null, tool_override: String = "", free_tool: bool = false) -> Dictionary:
	if index < 0 or index >= vault.size():
		return _result(false, "That vault slot is empty.")
	var tier := int(vault[index].get("tier", 1))
	var info := Loot.crate_info(tier)
	if info.is_empty():
		return _result(false, "Unknown crate tier %d." % tier)
	var table_id := String(info.get("table", ""))
	if not Loot.section("tables").has(table_id):
		return _result(false, "Crate tier %d has no loot table '%s'." % [tier, table_id])
	var tool := tool_override if tool_override != "" else best_tool_for(tier)
	if tool != "" and int(Loot.tool_info(tool).get("opens", 0)) != tier:
		tool = ""  # Tyler 12/19: a tool only fits its own crate tier, even when picked by hand
	if tool == "":
		return _result(false, "Need %s to open %s." % [Grammar.a_(Loot.item_name(tool_needed_for(tier))), Grammar.a_(String(info.get("name", "crate")))])
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	if not free_tool:
		use_tool_charge(tool)
	vault.remove_at(index)

	var drops := Loot.roll(table_id, rng, "", "", Loot.tier_count() - 1)
	# Floor guarantee: at least one part at or above the crate's floor tier.
	var floor_tier := int(info.get("floor", 1))
	var has_floor := false
	for d in drops:
		if String(d["kind"]) == "part" and Loot.part_tier(String(d["instance"]["id"])) >= floor_tier:
			has_floor = true
	if not has_floor:
		var pid := Loot.pick_part(floor_tier, rng)
		if pid != "":
			drops.append({"kind": "part", "instance": Loot.make_instance(pid, rng, "crate")})

	var cr: Array = info.get("credits", [0, 0])
	var credits_won := rng.randi_range(int(cr[0]), int(cr[1]))
	var parked := 0
	for d in drops:
		match String(d["kind"]):
			"part":
				_stash_add(d["instance"])
			"item":
				add_item(String(d["id"]), int(d["amount"]))
			"scrap":
				change("scrap", int(d["amount"]), "crate_open")
			"gadget":
				GameState.add_gadget(String(d["id"]), int(d.get("amount", 1)))
			"crate":
				if not add_crate(int(d["tier"])):
					park_crate(int(d["tier"]))
					parked += 1
	GameState.save_game()
	if credits_won > 0:
		change("credits", credits_won, "crate_open")
	save_game()
	changed.emit()
	var msg := "Cracked %s with %s. +%d Credits, %d drops." % [Grammar.the_(String(info.get("name", "crate"))), Grammar.a_(Loot.item_name(tool)), credits_won, drops.size()]
	if parked > 0:
		msg += " Vault full: %d crate(s) wait in overflow." % parked
	_bump_stat("crates_opened")
	return _result(true, msg, {"drops": drops, "credits": credits_won, "tool": tool, "tier": tier, "open_time": float(info.get("open_time", 3.0))})


## {ok, msg} for whether the player can pay a tool's craft recipe now.
func can_craft(id: String) -> Dictionary:
	var craft: Dictionary = Loot.tool_info(id).get("craft", {})
	if Loot.tool_info(id).is_empty() or craft.is_empty():
		return _result(false, "%s can't be crafted." % Loot.item_name(id))
	if balance("scrap") < int(craft.get("scrap", 0)):
		return _result(false, "Need %d Scrap." % int(craft.get("scrap", 0)))
	if balance("credits") < int(craft.get("credits", 0)):
		return _result(false, "Need %d Credits." % int(craft.get("credits", 0)))
	var need: Dictionary = craft.get("items", {})
	for item_id in need:
		if item_count(String(item_id)) < int(need[item_id]):
			return _result(false, "Need %dx %s." % [int(need[item_id]), Loot.item_name(String(item_id))])
	return _result(true, "")


func craft_tool(id: String) -> Dictionary:
	var ok := can_craft(id)
	if not ok["ok"]:
		return ok
	var craft: Dictionary = Loot.tool_info(id)["craft"]
	if int(craft.get("scrap", 0)) > 0:
		change("scrap", -int(craft["scrap"]), "craft_tool")
	if int(craft.get("credits", 0)) > 0:
		change("credits", -int(craft["credits"]), "craft_tool")
	var need: Dictionary = craft.get("items", {})
	for item_id in need:
		add_item(String(item_id), -int(need[item_id]))
	add_tool(id)
	return _result(true, "Crafted %s (%d charges)." % [Grammar.a_(Loot.item_name(id)), int(Loot.tool_info(id).get("charges", 1))])


func buy_tool(id: String) -> Dictionary:
	var cost := int(Loot.tool_info(id).get("buy", 0))
	if cost <= 0:
		return _result(false, "Nobody sells %s." % Grammar.a_(Loot.item_name(id)))
	if not change("credits", -cost, "buy_tool"):
		return _result(false, "Need %d Credits for %s." % [cost, Grammar.a_(Loot.item_name(id))])
	add_tool(id)
	return _result(true, "Bought %s for %d Credits." % [Grammar.a_(Loot.item_name(id)), cost], {"credits": -cost})


## Credits for the next vault slot, or -1 when the vault is maxed.
func next_slot_cost() -> int:
	var v := Loot.section("vault")
	if vault_slots >= int(v.get("max_slots", 12)):
		return -1
	var costs: Array = v.get("slot_cost", [])
	if costs.is_empty():
		return -1
	var i := clampi(vault_slots - int(v.get("start_slots", 4)), 0, costs.size() - 1)
	return int(costs[i])


func buy_vault_slot() -> Dictionary:
	var cost := next_slot_cost()
	if cost < 0:
		return _result(false, "Vault is fully expanded.")
	if not change("credits", -cost, "vault_slot"):
		return _result(false, "Need %d Credits for another vault slot." % cost)
	vault_slots += 1
	save_game()
	changed.emit()
	return _result(true, "Vault expanded to %d slots (-%d Credits)." % [vault_slots, cost], {"credits": -cost})


# Stash access lives here only, so swapping counts for part instances
# (Builder thread) touches two functions.
## Works with both stash formats: id -> count (prototype) and a list of
## part instances (Builder's GameState.add_part / remove_part).
func _instance_stash() -> bool:
	return GameState.has_method("remove_part") and GameState.has_method("instances_of")


## Part ids present in the stash, either format.
func stash_part_ids() -> Array:
	var ids: Array = []
	var inv: Variant = GameState.get("inventory")
	if inv is Array:
		for inst in inv:
			var id := String((inst as Dictionary).get("id", ""))
			if id != "" and id not in ids:
				ids.append(id)
	elif inv is Dictionary:
		for id in inv:
			if int(inv[id]) > 0:
				ids.append(String(id))
	return ids


func _stash_add(instance: Dictionary) -> void:
	if GameState.has_method("add_part"):
		GameState.call("add_part", instance)
	else:
		var id := String(instance.get("id", ""))
		var inv: Dictionary = GameState.get("inventory")
		inv[id] = int(inv.get(id, 0)) + 1
	GameState.save_game()


# ------------------------------------------------------------------ saving
func new_game() -> void:
	vault = []
	overflow = []
	vault_slots = int(Loot.section("vault").get("start_slots", 4))
	tools = {}
	items = {}
	fallback_credits = 0
	ledger = []
	run_reset()
	for id in Loot.section("tools"):
		for i in int(Loot.tool_info(String(id)).get("starter", 0)):
			if not tools.has(id):
				tools[id] = []
			(tools[id] as Array).append(int(Loot.tool_info(String(id)).get("charges", 1)))
	save_game()


func save_game() -> void:
	SafeSave.write_json(save_path, {
		"version": SAVE_VERSION, "vault": vault, "overflow": overflow, "vault_slots": vault_slots, "tools": tools,
		"items": items, "fallback_credits": fallback_credits, "ledger": ledger,
	})


func load_game() -> void:
	var d: Variant = SafeSave.read_dict(save_path, "Loot vault save")
	if typeof(d) != TYPE_DICTIONARY:
		new_game()
		return
	vault = d.get("vault", [])
	if int(d.get("version", 1)) < 2:
		for c in vault:
			if c is Dictionary and int(c.get("tier", 1)) == 4:
				c["tier"] = 5
	overflow = d.get("overflow", [])
	vault_slots = int(d.get("vault_slots", 4))
	tools = d.get("tools", {})
	items = d.get("items", {})
	fallback_credits = int(d.get("fallback_credits", 0))
	ledger = d.get("ledger", [])
	run_reset()
