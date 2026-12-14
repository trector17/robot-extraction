extends Node
## Collector's Case (C87): CollectorCase rules (slotting takes the piece out
## of your stash, a finished set pays Fame + title + perk once, perks stack
## up to their cap and the sell perk raises sale Credits), then the real
## hub's cabinet in the Base: one shelf per set, plinth clicks, SLOT ALL and
## the crest/ledger plates.
## Run headless:  godot --headless --path . res://tests/collector_case_test.tscn

const HubScript := preload("res://scripts/hub/hub.gd")
const BrokerCounter := preload("res://scripts/hub/vendors/broker_counter.gd")

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _fresh() -> void:
	GameState.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	LootVault.new_game()


func _run() -> void:
	print("== Collector's Case test ==")
	GameState.save_path = "user://collector_case_test_game.json"
	HubState.save_path = "user://collector_case_test_hub.json"
	LootVault.save_path = "user://collector_case_test_loot.json"
	_fresh()
	_test_logic()
	_fresh()
	await _test_hub()
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_logic() -> void:
	var ids := CollectorCase.set_ids()
	check(ids.size() >= 5 and ids.has("pilot_figures") and ids.has("timepieces"), "logic: every collection set has a shelf (%d)" % ids.size())
	for sid in ids:
		var r := CollectorCase.reward(sid)
		check(int(r.get("fame", 0)) > 0 and String(r.get("title", "")) != "" and CollectorCase.perk_text(sid) != "", "logic: %s pays %s" % [sid, CollectorCase.reward_text(sid)])
	var figs: Array = CollectorCase.pieces("pilot_figures")
	check(CollectorCase.set_of(String(figs[0])) == "pilot_figures", "logic: a piece knows its set")
	check(CollectorCase.slot_block(String(figs[0])) != "", "logic: can't slot a piece you don't own")
	check(not bool(CollectorCase.slot("pry_bar")["ok"]), "logic: non-collection items can't be slotted")
	LootVault.add_item(String(figs[0]), 2)
	var fame0 := HubState.fame
	var r := CollectorCase.slot(String(figs[0]))
	check(bool(r["ok"]) and String(r["completed"]) == "" and LootVault.item_count(String(figs[0])) == 1 and CollectorCase.is_slotted(String(figs[0])),
		"logic: slotting takes one copy out of the stash (%s)" % r["msg"])
	check(not bool(CollectorCase.slot(String(figs[0]))["ok"]), "logic: a piece only goes in once (the spare stays sellable)")
	check(CollectorCase.slotted_count("pilot_figures") == 1 and not CollectorCase.is_complete("pilot_figures") and HubState.fame == fame0, "logic: a partial set pays nothing yet")
	for k in range(1, figs.size()):
		LootVault.add_item(String(figs[k]))
	var all := CollectorCase.slot_all()
	var rw := CollectorCase.reward("pilot_figures")
	check(int(all["count"]) == figs.size() - 1 and (all["completed"] as Array) == ["pilot_figures"], "logic: SLOT ALL fills the rest and finishes the set")
	check(CollectorCase.is_complete("pilot_figures") and HubState.fame == fame0 + int(rw["fame"]), "logic: finishing pays %d Fame once" % int(rw["fame"]))
	check(CollectorCase.current_title() == String(rw["title"]), "logic: you wear the set's title (%s)" % CollectorCase.current_title())
	check(int(CollectorCase.slot_all()["count"]) == 0 and HubState.fame == fame0 + int(rw["fame"]), "logic: nothing pays twice")
	check(is_equal_approx(CollectorCase.perk_pct("sell"), float(rw["pct"])) and CollectorCase.perk_pct("xp") == 0.0, "logic: the sell perk is live (+%d%%)" % int(rw["pct"]))
	# Sell perk: a spare figurine sells for its price x (1 + pct).
	LootVault.add_item(String(figs[0]), 9)
	var cr0 := LootVault.credits()
	var sold := LootVault.sell_item(String(figs[0]), 10)
	var base := Loot.item_sell_value(String(figs[0])) * 10
	var expect := int(floor(base * CollectorCase.perk_mult("sell")))
	check(bool(sold["ok"]) and LootVault.credits() - cr0 == expect and expect > base, "logic: selling 10 spares pays %d with the perk (base %d)" % [expect, base])
	# The quotes carry the perk too: Gearhead's tag and the Salvage Bay's
	# fence button show exactly what the sale then pays.
	var fid := String(figs[0])
	LootVault.add_item(fid, 3)
	var quote := BrokerCounter.entry_price({"kind": "item", "id": fid, "n": 3})
	cr0 = LootVault.credits()
	LootVault.sell_item(fid, 3)
	check(quote == LootVault.credits() - cr0 and quote > Loot.item_sell_value(fid) * 3, "logic: Gearhead's quotes %d for 3 spares and pays it" % quote)
	LootVault.add_item(fid, 30)
	var fquote := LootVault.item_sale_price(fid, 30, LootVault.fence_rate())
	cr0 = LootVault.credits()
	LootVault.fence_item(fid, 30)
	check(fquote == LootVault.credits() - cr0 and fquote > LootVault.fence_price(Loot.item_sell_value(fid) * 30), "logic: the fence quotes %d for 30 spares and pays it" % fquote)
	var csid := String(Loot.section("collection_sets").keys()[0])
	for id in Loot.section("collection_sets")[csid]["items"]:
		LootVault.add_item(String(id))
	var squote := BrokerCounter.entry_price({"kind": "set", "set": csid})
	var sprog := LootVault.set_progress(csid)
	cr0 = LootVault.credits()
	LootVault.sell_set(csid)
	check(squote == LootVault.credits() - cr0 and squote > int(sprog["value"]) + int(sprog["bonus"]), "logic: Gearhead's quotes %d for the full %s and pays it" % [squote, csid])
	# Saved with the hub profile.
	HubState.save_game()
	HubState.load_game()
	check(CollectorCase.is_complete("pilot_figures") and CollectorCase.slotted_count("pilot_figures") == figs.size(), "logic: the case survives a save/load")
	# Perks of a kind stack up to the cap.
	for sid in ["cinema", "arena_legends", "timepieces"]:
		for id in CollectorCase.pieces(sid):
			LootVault.add_item(String(id))
	CollectorCase.slot_all()
	var want := 0.0
	for sid in ["cinema", "arena_legends", "timepieces"]:
		want += float(CollectorCase.reward(sid)["pct"])
	var cap := float(CollectorCase.cfg()["perk_caps"]["xp"])
	check(is_equal_approx(CollectorCase.perk_pct("xp"), minf(want, cap)) and CollectorCase.titles().size() == 4, "logic: XP perks stack to +%d%% (cap %d)" % [int(CollectorCase.perk_pct("xp")), int(cap)])
	check(CollectorCase.perks_line().contains("run XP") and CollectorCase.perks_line().contains("sale Credits"), "logic: perks line: %s" % CollectorCase.perks_line())
	# The XP perk lands on a real run's debrief.
	var rt := RunTracker.new()
	add_child(rt)
	for k in 6:
		rt.note_kill("normal")
	rt.elapsed = 300.0
	var plain := int(RunTracker.compute_breakdown(rt.counts(true), true)["run_xp"])
	var xp0 := Progression.xp
	var d := rt.finish(true)
	var bonus := int(round(plain * CollectorCase.perk_pct("xp") / 100.0))
	check(bonus > 0 and int(d.get("case_bonus", 0)) == bonus and int(d["total"]) == plain + bonus and Progression.xp - xp0 == plain + bonus,
		"logic: a run banks +%d XP from the case perks (%d base)" % [bonus, plain])
	rt.queue_free()


func _test_hub() -> void:
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var room := hub.get_node("BaseRoom") as HubBaseRoom
	var cc: HubBaseCollectorCase = room.collector_case
	check(cc != null and cc.rows.size() == CollectorCase.set_ids().size(), "hub: the case in the Base has a shelf per set (%d)" % (cc.rows.size() if cc else 0))
	check(Hub.ZONES["base"].has_point(Vector2(cc.global_position.x, cc.global_position.z)), "hub: the case stands inside the Base")
	check(room.floor_clear(cc.global_position + Vector3(1.2, 0, 1.0)) == false, "hub: the maintenance bot steers around it")
	var gems: Array = CollectorCase.pieces("crucible_gems")
	var p0: HubClickable = cc.plinths.get(String(gems[0]))
	check(p0 != null and not p0.enabled and p0.tooltip.contains("not found"), "hub: a missing piece is a ghost you can't click")
	LootVault.add_item(String(gems[0]))
	await frames(2)
	p0 = cc.plinths.get(String(gems[0]))
	check(p0 != null and p0.enabled and p0.tooltip.contains("click to slot") and cc.ready_mats.size() == 1, "hub: a piece you own glows and can be clicked")
	cc.focus()
	await frames(3)
	check(hub.is_focused() and hub.focus_owner == cc, "hub: E on the case eases the camera in")
	p0.click()
	await frames(2)
	check(CollectorCase.is_slotted(String(gems[0])) and LootVault.item_count(String(gems[0])) == 0, "hub: clicking the plinth slots the piece")
	var p0b: HubClickable = cc.plinths.get(String(gems[0]))
	check(p0b != null and not p0b.enabled and p0b.tooltip.contains("in the case"), "hub: the slotted piece shows as in the case")
	for k in range(1, gems.size()):
		LootVault.add_item(String(gems[k]))
	var fame0 := HubState.fame
	var r := cc.click_slot_all()
	await frames(2)
	check((r["completed"] as Array).has("crucible_gems") and HubState.fame == fame0 + int(CollectorCase.reward("crucible_gems")["fame"]), "hub: SLOT ALL finishes Crucible Gems and pays its Fame")
	check(cc.crest_label.text.contains("SPARKS") and cc.crest_label.text.contains(CollectorCase.current_title().to_upper()), "hub: the crest shows callsign and title (%s)" % cc.crest_label.text.replace("\n", " / "))
	check(cc.ledger_label.text.contains("SETS 1 /") and cc.ledger_label.text.contains("sale Credits"), "hub: the ledger plate lists perks (%s)" % cc.ledger_label.text)
	var row: Dictionary = cc.rows["crucible_gems"]
	check((row["strip_mat"] as StandardMaterial3D).emission_energy_multiplier > 1.0 and String((row["plate"] as Label3D).text).contains("COMPLETE"), "hub: the finished shelf lights up gold")
	hub.end_focus(0.0)
	hub.queue_free()
	await frames(2)
