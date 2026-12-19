extends Node
## Gadgets as loot (data/loot/gadgets.json) and loot-only gadgets
## (data/gadgets.json, loot_only + effect). Data integrity, tier caps,
## belt pocketing, run-haul banking, crate opening, Quartermaster kits,
## and a live Rustfield pickup that lands on the belt.
##
## Run headless:  godot --headless --path . res://tests/gadget_loot_test.tscn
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
	print("== Gadget loot test ==")
	GameState.save_path = "user://gadget_loot_test_save.json"
	LootVault.save_path = "user://gadget_loot_test_loot.json"
	HubState.set("save_path", "user://gadget_loot_test_hub.json")
	HubState.new_game()
	GameState.new_game()
	LootVault.new_game()
	Loot.reload()
	_data()
	_rolls()
	_pocket_and_bank()
	_crate_and_shop()
	await _mine_caps()
	await _live_pickup()
	print("== %d checks, %d failed ==" % [checks, failures])
	if Loot.warnings.size() > 0:
		print("  warnings: ", Loot.warnings)
	get_tree().quit(1 if failures > 0 else 0)


func _loot_only() -> Array:
	return GadgetDB.ids().filter(func(id: String) -> bool: return GadgetDB.loot_only(id))


# ------------------------------------------------------------------ data
func _data() -> void:
	var lo := _loot_only()
	check(lo.size() >= 9, "%d loot-only gadgets" % lo.size())
	var bad: Array = []
	var tiers := {}
	for id in lo:
		var eff := GadgetDB.effect(String(id))
		tiers[GadgetDB.tier(String(id))] = true
		if eff == id or not GadgetDB.exists(eff) or GadgetDB.loot_only(eff) or GadgetDB.use_kind(eff) != GadgetDB.use_kind(String(id)):
			bad.append(id)
		if GadgetDB.tier(String(id)) < 3 or GadgetDB.price(String(id)) != 0 or GadgetDB.craft_cost(String(id)) != 0:
			bad.append(id)
	check(bad.is_empty(), "loot-only gadgets reuse a shop gadget's behaviour, tier 3+, never priced %s" % [bad])
	check(tiers.has(3) and tiers.has(5) and tiers.has(6), "loot-only gadgets cover Refined, Legendary and Mystic %s" % [tiers.keys()])
	check(GadgetDB.effect("patch_nanites") == "patch_nanites", "shop gadgets run their own behaviour")
	check(GadgetDB.param("phoenix_swarm", "heal", 0.0) > GadgetDB.param("surge_nanites", "heal", 0.0)
		and GadgetDB.param("surge_nanites", "heal", 0.0) > GadgetDB.param("patch_nanites", "heal", 0.0), "rarer nanites heal more")
	check(GadgetDB.param("starfall_core", "damage", 0.0) > GadgetDB.param("breach_charge", "damage", 0.0)
		and GadgetDB.param("breach_charge", "damage", 0.0) > GadgetDB.param("shrapnel_puck", "damage", 0.0), "rarer thrown charges hit harder")
	HubState.change("credits", 100000, "test")
	GameState.scrap = 100000
	check(GadgetStock.buy("breach_charge") != "" and GadgetStock.owned("breach_charge") == 0, "loot-only gadgets can't be bought")
	check(GadgetStock.craft("oblivion_mine") != "" and GadgetStock.owned("oblivion_mine") == 0, "loot-only gadgets can't be crafted")
	check(GadgetStock.buy("arc_snare") == "" and GadgetStock.owned("arc_snare") == 1, "shop gadgets still buy")
	# every gadget entry in every table resolves
	var unresolved: Array = []
	var tables := Loot.section("tables")
	for tid in tables:
		for e in (tables[tid].get("entries", []) + tables[tid].get("guaranteed", [])):
			if String(e.get("kind", "")) != "gadget":
				continue
			if e.has("id") and not GadgetDB.exists(String(e["id"])):
				unresolved.append("%s:%s" % [tid, e["id"]])
			elif not e.has("id") and GadgetDB.ids_of_tier(int(e.get("tier", 1))).is_empty():
				unresolved.append("%s:t%d" % [tid, int(e.get("tier", 1))])
	check(unresolved.is_empty(), "every gadget drop entry resolves %s" % [unresolved])
	var warn := Loot.warnings.filter(func(w: String) -> bool: return w.contains("gadgets.json"))
	check(warn.is_empty(), "gadgets.json extends only real tables (incl. treasure rooms) %s" % [warn])


# ----------------------------------------------------------------- rolls
func _gadgets_in(table: String, map: String, zone: String, n: int, seed_value: int, cap_override: int = -1) -> Dictionary:
	var rng := _rng(seed_value)
	var out := {}
	for i in n:
		for d in Loot.roll(table, rng, map, zone, cap_override):
			if String(d["kind"]) == "gadget":
				out[String(d["id"])] = int(out.get(String(d["id"]), 0)) + int(d["amount"])
	return out


func _max_tier(found: Dictionary) -> int:
	var m := -1
	for id in found:
		m = maxi(m, GadgetDB.tier(String(id)))
	return m


func _rolls() -> void:
	var outer := _gadgets_in("c_weapon_locker", "rustfield", "outer", 2000, 1)
	check(not outer.is_empty() and _max_tier(outer) <= 2, "Rustfield outer lockers drop gadgets, never above its tier cap (max %d)" % _max_tier(outer))
	var red := _gadgets_in("c_red_cache", "rustfield", "red", 1500, 2)
	check(_max_tier(red) == 3, "Red Yard caches can drop Refined gadgets (max %d)" % _max_tier(red))
	var lo_seen := red.keys().any(func(id: String) -> bool: return GadgetDB.loot_only(id))
	check(lo_seen, "a loot-only gadget turns up in Red Yard caches %s" % [red.keys()])
	var t5 := _gadgets_in("crate_t5", "", "", 600, 3, Loot.tier_count() - 1)
	check(_max_tier(t5) == PartDB.TIER_MYSTIC, "Null crates hold Mystic gadgets %s" % [t5.keys()])
	var warden := _gadgets_in("b_vault_warden", "rustfield", "red", 300, 4)
	check(warden.has("warden_sentry"), "the Vault Warden drops its Warden Sentry (%d in 300)" % int(warden.get("warden_sentry", 0)))
	var chest := _gadgets_in("room_chest_t6", "", "", 400, 5, 6)
	check(_max_tier(chest) == PartDB.TIER_MYSTIC, "Ember Sanctum chests hold Mystic gadgets %s" % [chest.keys()])
	var t := Loot.section("tables")
	t["_test_named"] = {"rolls": 0, "guaranteed": [{"kind": "gadget", "id": "breach_charge"}], "entries": []}
	t["_test_named_ic"] = {"rolls": 0, "guaranteed": [{"kind": "gadget", "id": "breach_charge", "ignore_cap": true}], "entries": []}
	check(_gadgets_in("_test_named", "rustfield", "outer", 5, 9).is_empty(), "a named Legendary gadget respects a cap-2 zone")
	check(_gadgets_in("_test_named_ic", "rustfield", "outer", 5, 9).has("breach_charge"), "unless the entry says ignore_cap")
	t.erase("_test_named")
	t.erase("_test_named_ic")
	var d := {"kind": "gadget", "id": "breach_charge", "amount": 2}
	check(Loot.describe_drop(d) == "2x Breach Charge (gadget)" and Loot.drop_color(d) == Loot.tier_color(PartDB.TIER_LEGENDARY), "gadget drops describe and colour by tier")


# -------------------------------------------------------- belt and haul
func _pocket_and_bank() -> void:
	GameState.gadget_belt = GadgetStock.empty_belt()
	GadgetStock.load_slot(0, "patch_nanites", 0)
	GameState.gadgets["shrapnel_puck"] = 1
	GadgetStock.load_slot(1, "shrapnel_puck", 1)
	var loaded := GadgetStock.pocket("shrapnel_puck", 4)
	check(loaded == 4 and int(GadgetStock.slot(1)["count"]) == GadgetDB.stack("shrapnel_puck"), "found pucks top up their own slot first (%d loaded)" % loaded)
	check(String(GadgetStock.slot(0)["id"]) == "shrapnel_puck" and int(GadgetStock.slot(0)["count"]) == 2, "then spill into an empty slot")
	for i in GadgetDB.belt_slots():
		GameState.gadget_belt[i] = {"id": "cryo_flask", "count": GadgetDB.stack("cryo_flask")}
	check(GadgetStock.pocket("breach_charge", 1) == 0, "a full belt takes nothing")
	LootVault.run_reset()
	LootVault.run_add_gadget("breach_charge", 1)
	var before := GadgetStock.owned("breach_charge")
	var rep := LootVault.bank_run(true)
	check(GadgetStock.owned("breach_charge") == before + 1 and rep.contains("Breach Charge"), "haul gadgets reach the stash on extract (%s)" % rep.strip_edges())
	LootVault.run_add_gadget("starfall_core", 1)
	rep = LootVault.bank_run(false)
	check(GadgetStock.owned("starfall_core") == 0 and rep.contains("lost"), "haul gadgets are lost on a sever (%s)" % rep.strip_edges())


# ----------------------------------------------------- crates and shop
func _crate_and_shop() -> void:
	var tables := Loot.section("tables")
	tables["_test_gadget_crate"] = {"rolls": 0, "guaranteed": [{"kind": "gadget", "id": "tempest_snare", "min": 2, "max": 2}], "entries": []}
	var crates := Loot.section("crates")
	var real := String(crates["1"]["table"])
	crates["1"]["table"] = "_test_gadget_crate"
	LootVault.add_crate(1)
	var r := LootVault.open_crate(LootVault.vault.size() - 1, _rng(7))
	crates["1"]["table"] = real
	tables.erase("_test_gadget_crate")
	check(bool(r["ok"]) and GadgetStock.owned("tempest_snare") == 2, "gadgets cracked from a vault crate go to the gadget stash")
	var date := "2099-01-01"
	var mines := GadgetStock.owned("clamp_mine")
	var res := Quartermaster.buy("kit_demo", date)
	check(bool(res["ok"]) and GadgetStock.owned("clamp_mine") == mines + 4, "Quartermaster demolition kit adds four Clamp Mines (%s)" % res["msg"])
	check(Quartermaster.display_name(Quartermaster.entry("kit_sentry")) == "2x Sentry Pod", "kits show their contents")
	check(not bool(Quartermaster.buy("kit_demo", date)["ok"]), "kits respect the daily limit")
	var stock := Quartermaster.stock()
	stock.append({"id": "_kit_bad", "kind": "gadget", "gadget": "no_such_gadget", "n": 1, "price": 50, "daily": 1})
	var cr := HubState.credits
	check(not bool(Quartermaster.buy("_kit_bad", date)["ok"]) and HubState.credits == cr and Quartermaster.left_today("_kit_bad", date) == 1,
		"a kit with a bad gadget id charges nothing")
	stock.pop_back()
	var cheaper := true
	for e in Quartermaster.stock():
		if String(e.get("kind", "")) == "gadget":
			var g := String(e["gadget"])
			if GadgetDB.loot_only(g) or int(e["price"]) >= GadgetDB.price(g) * int(e.get("n", 1)):
				cheaper = false
	check(cheaper, "every kit is a shop gadget and cheaper than the belt shop")


# ------------------------------------------------------------ mine caps
## Oblivion Mines reuse the Clamp Mine node; each type keeps its own
## live-mine cap so placing one never frees the other.
func _mine_caps() -> void:
	var MineScript: GDScript = load("res://scripts/gadgets/proximity_mine.gd")
	var holder := Node3D.new()
	add_child(holder)
	var mines: Array = []
	for id in ["clamp_mine", "clamp_mine", "clamp_mine", "oblivion_mine", "clamp_mine", "oblivion_mine", "oblivion_mine"]:
		var m: Node3D = MineScript.new()
		m.setup(null, id)
		holder.add_child(m)
		mines.append(m)
	await get_tree().process_frame
	var live := {}
	for m in mines:
		if is_instance_valid(m) and not m.is_queued_for_deletion():
			live[String(m.gadget_id)] = int(live.get(String(m.gadget_id), 0)) + 1
	check(int(live.get("clamp_mine", 0)) == 4 and int(live.get("oblivion_mine", 0)) == int(GadgetDB.param("oblivion_mine", "max_active", 2)),
		"Clamp and Oblivion Mines keep separate caps %s" % [live])
	holder.queue_free()
	await get_tree().process_frame


# ------------------------------------------------------- live pickup
func _live_pickup() -> void:
	GameState.deploying_junk = false
	GameState.set_deploy_map("rustfield")
	GameState.gadget_belt = GadgetStock.empty_belt()
	LootVault.run_reset()
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	var p := w.player
	for i in GadgetDB.belt_slots():
		GameState.gadget_belt[i] = {"id": "", "count": 0}
	var left := LootInteract.give_drops(p, [{"kind": "gadget", "id": "surge_nanites", "amount": 3}], p)
	var on := 0
	for s in GadgetStock.belt():
		if String(s["id"]) == "surge_nanites":
			on += int(s["count"])
	check(left.is_empty() and on == 3, "a found gadget loads onto the belt mid-run (%d on the belt)" % on)
	check(GadgetBelt.of(p) != null and GadgetBelt.of(p).slot_id(0) == "surge_nanites", "the run belt sees it on key 1")
	# damage a part, then use it: the variant runs the nanite behaviour
	for k in p.parts:
		var part: Dictionary = p.parts[k]
		if not bool(part["destroyed"]):
			part["hp"] = float(part["max_hp"]) * 0.4
			break
	var used := GadgetEffects.apply_self("surge_nanites", p)
	check(used, "Surge Nanites run the repair-swarm behaviour")
	GameState.deploying_junk = true
	left = LootInteract.give_drops(p, [{"kind": "gadget", "id": "breach_charge", "amount": 1}], p)
	check(int(LootVault.run_gadgets.get("breach_charge", 0)) == 1, "a junk bot's finds ride in the haul, not the belt")
	GameState.deploying_junk = false
	w.queue_free()
	await _frames(2)
