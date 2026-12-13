extends RefCounted
## Fame rank tests (decision D6): Fame is kept, never spent; ranks gate
## Gearhead's top tiers (or your Assembly mark), Quartermaster lines and
## daily limits, Ring champions, and show on the locker and Sarge's board.


static func run(t: Node, hub: Hub) -> void:
	var fame0 := HubState.fame
	var cr0 := HubState.credits
	var flags0: Dictionary = HubState.flags.duplicate(true)

	# ---- ranks
	t.check(FameRank.count() >= 4, "at least four Fame ranks")
	var ok_order := true
	for i in range(1, FameRank.count()):
		if FameRank.threshold(i) <= FameRank.threshold(i - 1):
			ok_order = false
	t.check(ok_order and FameRank.threshold(0) == 0, "rank thresholds start at 0 and rise")
	t.check(FameRank.rank(0) == 0 and FameRank.rank(FameRank.threshold(1)) == 1 and FameRank.rank(FameRank.threshold(1) - 1) == 0, "rank boundaries")
	t.check(FameRank.rank(999999) == FameRank.count() - 1 and FameRank.to_next(999999) == 0, "top rank has nothing left")
	var divs := {}
	for i in FameRank.count():
		divs[FameRank.division(i)] = true
	t.check(divs.size() == FameRank.count(), "each rank has its own Ring division")

	# ---- Fame is never spent
	HubState.fame = 10
	t.check(not HubState.change("fame", -5, "test_spend") and HubState.fame == 10, "Fame cannot be spent")
	var ups: Array = []
	var cb := func(r: int) -> void: ups.append(r)
	HubState.fame_rank_up.connect(cb)
	HubState.change("fame", FameRank.threshold(1) - 10, "test_gain")
	HubState.change("fame", 1, "test_gain")
	HubState.fame_rank_up.disconnect(cb)
	t.check(ups == [1], "crossing a threshold emits fame_rank_up once %s" % [ups])
	t.check(int(HubState.flags.get("pending_rank_up", -1)) == 1, "a rank-up is kept pending until the hub shows it")
	hub._show_rank_up(1)
	t.check(not HubState.flags.has("pending_rank_up") and String(hub.announce_label.text).begins_with("FAME RANK UP"), "the hub shows the rank-up banner and clears it")

	# ---- raid Fame (playtest 2, ECON-1)
	var plain := FameRank.raid_fame("rustfield", "outer", {})
	var red := FameRank.raid_fame("smelter_row", "red", {"boss": 1, "rival": 2, "bots": 11})
	t.check(int(plain["total"]) > 0, "a plain extract pays Fame (%d)" % int(plain["total"]))
	t.check(int(red["total"]) > int(plain["total"]) * 3, "a Red Yard run with kills pays far more (%d)" % int(red["total"]))
	t.check(int(FameRank.raid_fame("the_crucible", "red", {"boss": 9, "rival": 9, "bots": 99})["total"]) == int(FameRank.data()["raid"]["max_per_run"]), "raid Fame is capped per run")
	t.check(FameRank.raid_fame_line(red).begins_with("+%d Fame (" % int(red["total"])), "raid Fame line for LAST RUN")
	t.check(FameRank.rank_name(0) != "Unknown", "rank 0 has a real name")

	# ---- Gearhead's
	var legend_tier_rank := FameRank.rank_for_tier(5)
	var leg_tier_rank := FameRank.rank_for_tier(4)
	t.check(leg_tier_rank > 0 and legend_tier_rank > leg_tier_rank, "Legendary then Mystic open at higher ranks")
	HubState.fame = 0
	var base_tier := FameRank.gearhead_max_tier()
	t.check(FameRank.gearhead_block(3) == "" , "Refined is always on sale")
	if base_tier < 4:
		t.check(FameRank.gearhead_block(4).begins_with("Needs Fame rank"), "Legendary locked for a new pilot")
	HubState.fame = FameRank.threshold(leg_tier_rank)
	t.check(FameRank.gearhead_block(4) == "", "Legendary opens at %s" % FameRank.rank_name(leg_tier_rank))
	HubState.fame = FameRank.threshold(legend_tier_rank)
	t.check(FameRank.gearhead_block(5) == "", "Mystic opens at %s" % FameRank.rank_name(legend_tier_rank))
	# A Fame-locked part on the shelf can't be bought, even with the Credits.
	HubState.fame = 0
	var locked_id := ""
	var locked_date := ""
	for d in 60:
		var date := "2031-02-%02d" % (d % 28 + 1) if d < 28 else "2031-03-%02d" % (d - 27)
		for e in VendorLogic.daily_stock(date):
			if FameRank.gearhead_block(int(PartDB.get_part(String(e["id"])).get("tier", 0))) != "":
				locked_id = String(e["id"])
				locked_date = date
				break
		if locked_id != "":
			break
	if locked_id != "" and base_tier < 4:
		HubState.credits = 1000000
		t.check(VendorLogic.buy_block_reason(locked_id, locked_date).begins_with("Needs Fame rank") and not VendorLogic.buy_part(locked_id, locked_date), "Fame-locked stock can't be bought")
		HubState.fame = 999999
		t.check(VendorLogic.buy_block_reason(locked_id, locked_date) == "", "top rank can buy it")
		HubState.flags = flags0.duplicate(true)

	# ---- Quartermaster
	var gated := ""
	var bonus := ""
	for e in Quartermaster.stock():
		if FameRank.line_rank(e) > 0 and gated == "":
			gated = String(e["id"])
		if not (e.get("rank_daily", {}) as Dictionary).is_empty() and bonus == "":
			bonus = String(e["id"])
	t.check(gated != "" and bonus != "", "Quartermaster has rank lines and rank daily bonuses")
	HubState.fame = 0
	HubState.flags.erase("quartermaster")
	t.check(Quartermaster.rank_lock(gated) != "" and Quartermaster.left_today(gated) == 0, "rank line locked for a new pilot")
	HubState.credits = 1000000
	t.check(not bool(Quartermaster.buy(gated)["ok"]), "locked line can't be bought")
	var base_daily := int(Quartermaster.entry(bonus).get("daily", 1))
	t.check(Quartermaster.left_today(bonus) == base_daily, "base daily limit at rank 0")
	HubState.fame = 999999
	t.check(Quartermaster.rank_lock(gated) == "" and Quartermaster.left_today(gated) > 0, "rank line opens at its rank")
	t.check(Quartermaster.left_today(bonus) > base_daily, "daily limit rises with rank")
	var vend: Node3D = hub.module("vendors")
	if vend:
		t.check(vend.get("rank_board") != null, "Sarge's rank board is built")
		var heads := 0
		for c in (vend.get("rank_board") as Node3D).get_children():
			if c is Label3D:
				heads += 1
		t.check(heads == FameRank.count() + 1, "rank board lists every rank")

	# ---- Ring champions
	var arena: Node = hub.module("arena")
	if arena:
		var pool: Array = arena.get("pool")
		HubState.fame = 0
		var champ_seen := false
		for salt in 40:
			for elo in [1000, 1400, 1600]:
				var i := ArenaRivals.pick_opponent(pool, "Middle", elo, salt, {}, FameRank.champions_open())
				if bool((pool[i] as Dictionary).get("champion", false)):
					champ_seen = true
		t.check(not champ_seen, "no champions below %s" % FameRank.rank_name(FameRank.champions_rank()))
		HubState.fame = FameRank.threshold(FameRank.champions_rank())
		champ_seen = false
		for salt in 40:
			for cls in ["Light", "Middle", "Heavy"]:
				var i := ArenaRivals.pick_opponent(pool, cls, 1500, salt, {}, FameRank.champions_open())
				if bool((pool[i] as Dictionary).get("champion", false)):
					champ_seen = true
		t.check(champ_seen, "champions fight you once your rank allows")

	HubState.fame = fame0
	HubState.credits = cr0
	HubState.flags = flags0
	HubState.save_game()
