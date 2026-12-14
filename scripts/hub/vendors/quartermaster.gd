class_name Quartermaster
extends RefCounted
## The Quartermaster stall on Vendor Row: Red Yard supplies for Credits
## (spare Recall Tags, crate tools, boss components, sealed crates, gadget
## kits that go to the gadget stash, and a rotating shelf of a few mods,
## C82). Stock
## comes from data/hub/vendors.json "quartermaster_stock"; each line has a
## daily limit tracked in HubState.flags["quartermaster"] = {date, bought}.
## Fame rank (D6): a line with "rank" stays locked until you reach it, and
## "rank_daily" {rank: extra} raises its daily limit (FameRank.line_daily).


## The fixed lines (data/hub/vendors.json "quartermaster_stock").
static func stock() -> Array:
	return VendorLogic.data().get("quartermaster_stock", [])


## Everything on the shelf on `date`: the fixed lines plus that day's
## rotating mods (C82).
static func shelf(date: String = "") -> Array:
	var out: Array = stock().duplicate()
	out.append_array(mod_lines(date))
	return out


static func entry(id: String, date: String = "") -> Dictionary:
	for e in shelf(date):
		if String(e["id"]) == id:
			return e
	return {}


## C82 (H26): the rotating mod shelf for `date` (data/hub/vendors.json
## "quartermaster_mods"). Seeded by the date: the same few mods all day,
## a fresh draw tomorrow. Each line is {id, kind "attachment", price, daily,
## desc, rotating: true}.
static func mod_lines(date: String = "") -> Array:
	if date == "":
		date = VendorLogic.today()
	var cfg: Dictionary = VendorLogic.data().get("quartermaster_mods", {})
	if cfg.is_empty():
		return []
	var weights: Dictionary = cfg.get("tier_weight", {})
	var fixed := {}
	for e in stock():
		fixed[String(e["id"])] = true
	var pool: Array = []
	for id in Attachments.all_ids():
		var sid := String(id)
		if fixed.has(sid) or bool(Attachments.info(sid).get("vault_only", false)):
			continue
		if float(weights.get(str(Attachments.tier(sid)), 0.0)) > 0.0:
			pool.append(sid)
	var rng := RandomNumberGenerator.new()
	rng.seed = VendorLogic._seed_for(date, "qm_mods")
	var out: Array = []
	var prices: Dictionary = cfg.get("price", {})
	for _i in mini(int(cfg.get("slots", 3)), pool.size()):
		var total := 0.0
		for id in pool:
			total += float(weights.get(str(Attachments.tier(String(id))), 0.0))
		var r := rng.randf() * total
		var pick := String(pool[pool.size() - 1])
		for id in pool:
			r -= float(weights.get(str(Attachments.tier(String(id))), 0.0))
			if r < 0.0:
				pick = String(id)
				break
		pool.erase(pick)
		var info := Attachments.info(pick)
		out.append({"id": pick, "kind": "attachment", "rotating": true,
			"price": int(prices.get(str(Attachments.tier(pick)), 300)), "daily": int(cfg.get("daily", 1)),
			"desc": "%s mod: %s. %s" % [Attachments.socket_label(String(info.get("socket", ""))), Attachments.describe(pick), String(info.get("desc", ""))]})
	return out


static func display_name(e: Dictionary) -> String:
	match String(e.get("kind", "item")):
		"crate":
			return String(Loot.crate_info(int(e.get("tier", 1))).get("name", "Locked Crate"))
		"attachment":
			return Attachments.att_name(String(e["id"]))
		"gadget":
			var gn := int(e.get("n", 1))
			return ("%dx " % gn if gn > 1 else "") + GadgetDB.gadget_name(String(e.get("gadget", e["id"])))
	return Loot.item_name(String(e["id"]))


## Credits for one of line id right now: its list price, less a C101
## supply sale discount while one is on for it (HubEvents). `date` picks the
## shelf, so a rotating mod (C82) is priced from the same day buy() sells it.
static func price(id: String, date: String = "") -> int:
	return HubEvents.qm_price(id, int(entry(id, date).get("price", 0)))


## Today's purchase record. Reads never write: only buy() starts a new day,
## so peeking at another date can't wipe today's limits.
static func _state(date: String, create: bool = false) -> Dictionary:
	var st: Dictionary = HubState.flags.get("quartermaster", {})
	if String(st.get("date", "")) != date:
		st = {"date": date, "bought": {}}
		if create:
			HubState.flags["quartermaster"] = st
	return st


static func left_today(id: String, date: String = "") -> int:
	if date == "":
		date = VendorLogic.today()
	var e := entry(id, date)
	if e.is_empty():
		return 0
	if not FameRank.line_open(e):
		return 0
	return maxi(0, FameRank.line_daily(e) - int((_state(date)["bought"] as Dictionary).get(id, 0)))


## "" if the pilot's Fame rank opens this line, else e.g. "Headliner rank".
static func rank_lock(id: String, date: String = "") -> String:
	var e := entry(id, date)
	if e.is_empty() or FameRank.line_open(e):
		return ""
	return "%s rank" % FameRank.rank_name(FameRank.line_rank(e))


## {ok, msg}. Charges Credits and hands the goods to the LootVault.
## expect_price: the price the player was shown (-1: any). If a supply sale
## started or ended since, nothing is charged and the menu should refresh.
static func buy(id: String, date: String = "", expect_price: int = -1) -> Dictionary:
	if date == "":
		date = VendorLogic.today()
	var e := entry(id, date)
	if e.is_empty():
		return {"ok": false, "msg": "Not on the shelf."}
	var nm := display_name(e)
	if rank_lock(id, date) != "":
		return {"ok": false, "msg": "Sarge only sells %s to pilots of %s." % [nm, rank_lock(id, date)]}
	if left_today(id, date) <= 0:
		return {"ok": false, "msg": "Sold out of %s for today." % nm}
	var cost := price(id, date)
	if expect_price >= 0 and cost != expect_price:
		return {"ok": false, "changed": true, "msg": "Sarge changed the tag: %s is %d Credits now." % [nm, cost]}
	var lv: Node = Engine.get_main_loop().root.get_node_or_null("/root/LootVault") if Engine.get_main_loop() is SceneTree else null
	if lv == null:
		return {"ok": false, "msg": "The Quartermaster is closed."}
	if String(e.get("kind", "")) == "crate" and int(lv.get("vault").size()) >= int(lv.get("vault_slots")):
		return {"ok": false, "msg": "Your vault is full. Crack or expand it first."}
	if String(e.get("kind", "")) == "gadget" and not GadgetDB.exists(String(e.get("gadget", id))):
		return {"ok": false, "msg": "%s is out of stock." % nm}
	if not HubState.change("credits", -cost, "quartermaster"):
		return {"ok": false, "msg": "Need %d Credits for %s." % [cost, nm]}
	match String(e.get("kind", "item")):
		"tool":
			lv.call("add_tool", id)
		"crate":
			lv.call("add_crate", int(e.get("tier", 1)))
		"attachment":
			GameState.add_attachment(String(id))
			GameState.save_game()
		"gadget":
			GameState.add_gadget(String(e.get("gadget", id)), int(e.get("n", 1)))
			GameState.save_game()
		_:
			lv.call("add_item", id, 1)
	var bought: Dictionary = _state(date, true)["bought"]
	bought[id] = int(bought.get(id, 0)) + 1
	HubState.bump_stat("quartermaster_buys")
	return {"ok": true, "msg": "Bought %s for %d Credits." % [nm, cost]}
