class_name VendorLogic
extends RefCounted
## Rules for Vendor Row (pure logic, no nodes) so they can be tested
## without the 3D storefronts: part prices, the daily rotating stock, the
## Scrap Exchange, Rust Ramen and the daily contract board.
## Tuning lives in data/hub/vendors.json.
##
## Persistent state lives in HubState.flags:
##   "vendor_stock": {"date": "YYYY-MM-DD", "bought": {part_id: n}}
##   "contracts":    {"date": d, "offers": [ids], "active": {id: baseline}, "claimed": [ids]}

const DATA_PATH := "res://data/hub/vendors.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		if f == null:
			push_error("VendorLogic: cannot open %s" % DATA_PATH)
			return {}
		var d: Variant = JSON.parse_string(f.get_as_text())
		if typeof(d) == TYPE_DICTIONARY:
			_data = d
		else:
			push_error("VendorLogic: %s is not valid JSON" % DATA_PATH)
	return _data


static func today() -> String:
	return Time.get_date_string_from_system()


static func _seed_for(date: String, salt: String) -> int:
	return hash(date + "|" + salt)


# ------------------------------------------------------------ parts broker
## Credits paid for one copy of a part (0 for junk / unknown).
static func sell_price(id: String) -> int:
	if PartDB.get_part(id).is_empty() or PartDB.is_junk(id):
		return 0
	var prices: Dictionary = data().get("tier_sell_price", {})
	return int(prices.get(PartDB.tier_name(id), 0))


## Credits Gearhead's pays for one exact copy (a stash instance). This is
## the hub's full price; the garage Salvage Bay's remote fence pays a cut of
## it (LootVault.fence_price). Effective tier (refine counts), +affix_bonus
## per affix, x(1 + stars), and worn parts down to worn_floor at 0%
## condition. A pristine plain copy pays exactly sell_price(id).
static func instance_price(inst: Dictionary) -> int:
	var id := String(inst.get("id", ""))
	if sell_price(id) <= 0:
		return 0
	var d := data()
	var prices: Dictionary = d.get("tier_sell_price", {})
	var base := float(prices.get(PartDB.TIER_NAMES[Loot.effective_tier(inst)], 0))
	base *= 1.0 + float(d.get("affix_bonus", 0.15)) * (inst.get("affixes", []) as Array).size()
	base *= 1.0 + int(inst.get("stars", 0))
	var floor_v := float(d.get("worn_floor", 0.5))
	base *= lerpf(floor_v, 1.0, clampf(float(inst.get("condition", 1.0)), 0.0, 1.0))
	return int(round(base))


static func buy_price(id: String) -> int:
	return int(round(sell_price(id) * buy_markup(id)))


## Gearhead's markup for a part's tier: steeper on the top tiers so buying a
## Mystic doesn't undercut the loot chase (C10). Falls back to buy_markup.
static func buy_markup(id: String) -> float:
	var d := data()
	var by_tier: Dictionary = d.get("tier_buy_markup", {})
	return float(by_tier.get(PartDB.tier_name(id), d.get("buy_markup", 2.5)))


## Copies in the stash that are not bolted onto the current loadout.
static func free_count(id: String) -> int:
	return maxi(0, GameState.owned(id) - GameState.count_in_loadout(GameState.loadout, id))


## "" if one copy can be sold, otherwise the reason it cannot.
static func sell_block_reason(id: String) -> String:
	if PartDB.get_part(id).is_empty():
		return "Unknown part"
	if PartDB.is_junk(id):
		return "Junk: worthless"
	if GameState.owned(id) <= 0:
		return "Not owned"
	if free_count(id) <= 0:
		return "Equipped"
	if cheapest_spare(id) == "":
		return "Locked"
	return ""


# ---------------------------------------------------------------- buyback
## C40: Gearhead's keeps the last BUYBACK_MAX parts you sold today (here or
## through the Salvage Bay fence), and sells each back for what you got.
const BUYBACK_MAX := 5


static func record_sale(inst: Dictionary, price: int) -> void:
	if inst.is_empty():
		return
	var keep := inst.duplicate(true)
	keep.erase("mods")      # attachments went back to your stash on the sale
	keep.erase("locked")
	var st := _buyback_state()
	var items: Array = st["items"]
	items.append({"inst": keep, "price": price})
	while items.size() > BUYBACK_MAX:
		items.pop_front()


static func _buyback_state() -> Dictionary:
	var st: Dictionary = HubState.flags.get("vendor_buyback", {})
	if String(st.get("date", "")) != today():
		st = {"date": today(), "items": []}
		HubState.flags["vendor_buyback"] = st
	return st


## Today's sold parts, oldest first: [{inst, price}].
static func buyback_list() -> Array:
	return _buyback_state()["items"]


static func buyback_block(i: int) -> String:
	var items := buyback_list()
	if i < 0 or i >= items.size():
		return "Gone"
	if not HubState.can_afford("credits", int(items[i]["price"])):
		return "Not enough Credits"
	return ""


## Buys back entry i. Returns the restored uid ("" = refused).
static func buy_back(i: int) -> String:
	if buyback_block(i) != "":
		return ""
	var items := buyback_list()
	var e: Dictionary = items[i]
	if not HubState.change("credits", -int(e["price"]), "buyback_part"):
		return ""
	items.remove_at(i)
	# Undo the sale's count so sell-and-buy-back can't farm sell contracts.
	HubState.stats["parts_sold"] = maxi(0, int(HubState.stats.get("parts_sold", 0)) - 1)
	var uid := GameState.add_part(e["inst"])
	GameState.save_game()
	HubState.save_game()
	return uid


## "" if this exact copy can be sold, otherwise why not.
static func sell_block_reason_uid(uid: String) -> String:
	var inst := GameState.get_instance(uid)
	if inst.is_empty():
		return "Not owned"
	var id := String(inst["id"])
	if PartDB.get_part(id).is_empty():
		return "Unknown part"
	if PartDB.is_junk(id):
		return "Junk: worthless"
	if GameState.is_equipped(uid):
		return "Equipped"
	if GameState.is_locked(uid):
		return "Locked"
	return ""


## Sells one exact copy at its instance_price. Returns the Credits paid
## (0 = refused).
static func sell_uid(uid: String) -> int:
	if sell_block_reason_uid(uid) != "":
		return 0
	var price := instance_price(GameState.get_instance(uid))
	record_sale(GameState.remove_part(uid), price)
	GameState.save_game()
	HubState.change("credits", price, "sell_part")
	HubState.bump_stat("parts_sold")
	return price


## The spare copy of `id` that is worth the least (the one to let go of
## when nobody picked a copy).
static func cheapest_spare(id: String) -> String:
	var best := ""
	var best_v := 1 << 30
	for inst in GameState.instances_of(id):
		var uid := String(inst["uid"])
		if GameState.is_equipped(uid) or GameState.is_locked(uid):
			continue
		var v := instance_price(inst)
		if v < best_v:
			best_v = v
			best = uid
	return best


## Sells the least valuable spare copy of `id` (never a fitted one).
static func sell_part(id: String) -> bool:
	if sell_block_reason(id) != "":
		return false
	return sell_uid(cheapest_spare(id)) > 0


## Spare copies on the SELL mat, one entry per instance so the player picks
## which copy goes: [{uid, id}] best first (tier, then price), then fitted
## and junk copies (shown with a red tag).
static func stash_copies() -> Array:
	var out: Array = []
	for inst in GameState.inventory:
		var id := String(inst["id"])
		if not PartDB.get_part(id).is_empty():
			out.append({"uid": String(inst["uid"]), "id": id})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ba := sell_block_reason_uid(String(a["uid"])) == ""
		var bb := sell_block_reason_uid(String(b["uid"])) == ""
		if ba != bb:
			return ba
		var ta := int(PartDB.get_part(String(a["id"])).get("tier", 0))
		var tb := int(PartDB.get_part(String(b["id"])).get("tier", 0))
		if ta != tb:
			return ta > tb
		if String(a["id"]) != String(b["id"]):
			return PartDB.part_name(String(a["id"])) < PartDB.part_name(String(b["id"]))
		return instance_price(GameState.get_instance(String(a["uid"]))) > instance_price(GameState.get_instance(String(b["uid"]))))
	return out


## Stash part ids worth listing on the SELL tab, sorted by tier then name.
static func stash_ids() -> Array[String]:
	var out: Array[String] = []
	for inst in GameState.inventory:  # part instances; list each id once
		var id := String(inst["id"])
		if not out.has(id) and not PartDB.get_part(id).is_empty():
			out.append(id)
	out.sort_custom(func(a: String, b: String) -> bool:
		var ta := int(PartDB.get_part(a).get("tier", 0))
		var tb := int(PartDB.get_part(b).get("tier", 0))
		return ta > tb if ta != tb else PartDB.part_name(a) < PartDB.part_name(b))
	return out


## Today's six stock entries: [{id, price, qty}] (qty = starting quantity).
## Deterministic for a given date string.
static func daily_stock(date: String = "") -> Array:
	if date == "":
		date = today()
	var pool: Array[String] = []
	for id in PartDB.parts:
		if not PartDB.is_junk(String(id)) and not PartDB.is_boss_only(String(id)) and sell_price(String(id)) > 0:
			pool.append(String(id))
	pool.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_for(date, "stock")
	# Weighted draw without replacement, by tier (C10): common tiers most
	# days, a Legendary now and then, a Mystic rarely. Seeded per date.
	var weights: Dictionary = data().get("daily_stock_tier_weight", {})
	var n := mini(int(data().get("daily_stock_size", 6)), pool.size())
	var picked: Array[String] = []
	for k in n:
		var total := 0.0
		for id in pool:
			total += float(weights.get(PartDB.tier_name(id), 1.0))
		if total <= 0.0:
			break
		var roll := rng.randf() * total
		var pick := pool[pool.size() - 1]
		for id in pool:
			roll -= float(weights.get(PartDB.tier_name(id), 1.0))
			if roll < 0.0:
				pick = id
				break
		picked.append(pick)
		pool.erase(pick)
	var qtys: Dictionary = data().get("daily_stock_qty", {})
	var out: Array = []
	for id in picked:
		out.append({"id": id, "price": buy_price(id), "qty": int(qtys.get(PartDB.tier_name(id), 1))})
	return out


static func _stock_state(date: String) -> Dictionary:
	var st: Dictionary = HubState.flags.get("vendor_stock", {})
	if String(st.get("date", "")) != date:
		st = {"date": date, "bought": {}}
		HubState.flags["vendor_stock"] = st
	return st


static func stock_left(id: String, date: String = "") -> int:
	if date == "":
		date = today()
	for e in daily_stock(date):
		if String(e["id"]) == id:
			var bought: Dictionary = _stock_state(date)["bought"]
			return maxi(0, int(e["qty"]) - int(bought.get(id, 0)))
	return 0


## "" if one copy can be bought today, otherwise why not.
static func buy_block_reason(id: String, date: String = "") -> String:
	if stock_left(id, date) <= 0:
		return "Sold out"
	# Tier 4-5 stock needs a Fame rank or your Assembly mark (D6 / C10).
	var rank_why := FameRank.gearhead_block(int(PartDB.get_part(id).get("tier", 0)))
	if rank_why != "":
		return rank_why
	if not HubState.can_afford("credits", buy_price(id)):
		return "Not enough Credits"
	return ""


static func buy_part(id: String, date: String = "") -> bool:
	if date == "":
		date = today()
	if buy_block_reason(id, date) != "":
		return false
	if not HubState.change("credits", -buy_price(id), "buy_part"):
		return false
	var bought: Dictionary = _stock_state(date)["bought"]
	bought[id] = int(bought.get(id, 0)) + 1
	GameState.add_part(id)
	GameState.save_game()
	HubState.bump_stat("parts_bought")
	HubState.save_game()
	return true


# ----------------------------------------------------------- scrap exchange
static func scrap_rate() -> int:
	return int(data().get("scrap_to_credits", 2))


static func scrap_buy_rate() -> int:
	return int(data().get("credits_per_scrap", 4))


## Sells Scrap for Credits. Returns Credits received (0 if not enough Scrap).
static func sell_scrap(amount: int) -> int:
	if amount <= 0 or GameState.scrap < amount:
		return 0
	var got := amount * scrap_rate()
	HubState.change("scrap", -amount, "scrap_exchange")
	HubState.change("credits", got, "scrap_exchange")
	HubState.bump_stat("scrap_exchanged", amount)
	return got


## Buys Scrap with Credits. Returns Scrap received (0 if not affordable).
static func buy_scrap(amount: int) -> int:
	var cost := amount * scrap_buy_rate()
	if amount <= 0 or not HubState.can_afford("credits", cost):
		return 0
	HubState.change("credits", -cost, "scrap_exchange")
	HubState.change("scrap", amount, "scrap_exchange")
	return amount


# --------------------------------------------------------------- ramen
static func ramen_price() -> int:
	return int(data().get("ramen_price", 12))


## Returns a funny line, or "" if the pilot cannot pay.
static func buy_ramen() -> String:
	if not HubState.change("credits", -ramen_price(), "ramen"):
		return ""
	HubState.bump_stat("ramen_bowls")
	var lines: Array = data().get("ramen_lines", ["Slurp."])
	var n := int(HubState.stats.get("ramen_bowls", 1))
	return String(lines[(n * 7 + hash(today())) % lines.size()])


# ------------------------------------------------------------- contracts
static func contract_def(cid: String) -> Dictionary:
	for c in data().get("contract_pool", []):
		if String(c["id"]) == cid:
			return c
	return {}


## Current value of the counter a contract watches.
static func counter(stat: String) -> int:
	match stat:
		"extracts": return GameState.extracts
		"runs": return GameState.runs
		"scrap": return GameState.scrap_banked  # banked from runs, not the balance
	return int(HubState.stats.get(stat, 0))


## Today's 3 contract ids (deterministic per date, no duplicates).
static func daily_contract_ids(date: String) -> Array[String]:
	var ids: Array[String] = []
	for c in data().get("contract_pool", []):
		ids.append(String(c["id"]))
	var rng := RandomNumberGenerator.new()
	rng.seed = _seed_for(date, "contracts")
	for i in range(ids.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := ids[i]
		ids[i] = ids[j]
		ids[j] = tmp
	return ids.slice(0, mini(int(data().get("contracts_per_day", 3)), ids.size()))


## The contracts state for date, re-rolled when the day changes.
static func contracts_state(date: String = "") -> Dictionary:
	if date == "":
		date = today()
	var st: Dictionary = HubState.flags.get("contracts", {})
	if String(st.get("date", "")) != date:
		var offers: Array = []
		for cid in daily_contract_ids(date):
			offers.append(cid)
		st = {"date": date, "offers": offers, "active": {}, "claimed": []}
		HubState.flags["contracts"] = st
		HubState.save_game()
	return st


## "offered" | "active" | "ready" | "claimed" | "" (not on today's board).
static func contract_status(cid: String, date: String = "") -> String:
	var st := contracts_state(date)
	if not (st["offers"] as Array).has(cid):
		return ""
	if (st["claimed"] as Array).has(cid):
		return "claimed"
	if not (st["active"] as Dictionary).has(cid):
		return "offered"
	return "ready" if contract_progress(cid, date) >= int(contract_def(cid).get("target", 1)) else "active"


static func contract_progress(cid: String, date: String = "") -> int:
	var st := contracts_state(date)
	var active: Dictionary = st["active"]
	if not active.has(cid):
		return 0
	var def := contract_def(cid)
	var p := counter(String(def.get("stat", ""))) - int(active[cid])
	return clampi(p, 0, int(def.get("target", 1)))


static func accept_contract(cid: String, date: String = "") -> bool:
	if contract_status(cid, date) != "offered":
		return false
	var st := contracts_state(date)
	(st["active"] as Dictionary)[cid] = counter(String(contract_def(cid).get("stat", "")))
	HubState.save_game()
	return true


## Pays out a finished contract. Returns true if paid.
static func claim_contract(cid: String, date: String = "") -> bool:
	if contract_status(cid, date) != "ready":
		return false
	var st := contracts_state(date)
	(st["claimed"] as Array).append(cid)
	var def := contract_def(cid)
	if int(def.get("credits", 0)) > 0:
		HubState.change("credits", int(def["credits"]), "contract")
	if int(def.get("fame", 0)) > 0:
		HubState.change("fame", int(def["fame"]), "contract")
	HubState.bump_stat("contracts_done")
	HubState.save_game()
	return true


static func reward_text(def: Dictionary) -> String:
	var s := HubUI.money(int(def.get("credits", 0)), "credits")
	if int(def.get("fame", 0)) > 0:
		s += " + " + HubUI.money(int(def["fame"]), "fame")
	return s
