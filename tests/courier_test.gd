extends Node
## C59 Courier Uplink test: data and placement (rare, Outer Yard only,
## deterministic, at most one), the rules that block a shipment (empty bag,
## no fee, Red Yard, raid clock), the pick (most valuable find, never your
## own parts), a channel that drops when the pilot leaves, a channel that
## completes and banks the find in the stash (saved at once, and still
## there after the link is severed), the noise/alert cost, the map marker,
## the HUD line and the LAST RUN line.
## Run headless:  godot --headless --path . res://tests/courier_test.tscn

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
	await get_tree().process_frame
	await get_tree().process_frame


func _run() -> void:
	print("== Courier Uplink test (C59) ==")
	GameState.save_path = "user://courier_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	HubState.save_path = "user://courier_test_hub.json"
	HubState.new_game()
	LootVault.save_path = "user://courier_test_loot.json"
	LootVault.new_game()

	_test_data()
	await _test_world()

	print("== %d checks, %d failed ==" % [checks, failures])
	RaidEvents.force_seed = 0
	get_tree().quit(1 if failures > 0 else 0)


func _test_data() -> void:
	print("-- data")
	var c := CourierUplink.cfg()
	check(not c.is_empty() and String(c.get("name", "")) == "Courier Uplink", "events.json defines the Courier Uplink terminal")
	check(float(c.get("w", 1)) == 0.0, "never rolled as an ordinary terminal (w 0)")
	check(c.get("zones", []) == ["outer"], "Outer Yard only (the Red Yard is one-way)")
	check(float(c.get("chance", 0.0)) > 0.0 and float(c.get("chance", 0.0)) < 1.0, "rare: rolled per run with chance %.2f" % float(c.get("chance", 0.0)))
	for k in ["channel_seconds", "radius", "scrap_cost", "start_alert", "alert_per_second", "noise"]:
		check(float(c.get(k, 0.0)) > 0.0, "tuning %s = %s" % [k, str(c.get(k))])


func _new_world(seed: int) -> DeployWorld:
	RaidEvents.force_seed = seed
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	w.events.auto_schedule = false
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for i in w.director.wave_armed.size():
		w.director.wave_armed[i] = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	for slot in w.player.parts:
		w.player.parts[slot]["hp"] = 1e6
		w.player.parts[slot]["max_hp"] = 1e6
	return w


func _best_part() -> String:
	var best := ""
	var bt := -1
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p := PartDB.get_part(String(id))
		if bool(p.get("junk", false)) or String(p.get("slot", "")) == "chip":
			continue
		var t := Loot.part_tier(String(id))
		if t > bt and t <= 4:
			bt = t
			best = String(id)
	return best


func _held_count(part_id: String) -> int:
	var n := 0
	for h in Holds.held_parts():
		if String((h["part"] as Dictionary).get("id", "")) == part_id:
			n += 1
	return n


func _test_world() -> void:
	print("-- placement")
	var w := await _new_world(5151)
	var ev := w.events
	var with := 0
	var bad_zone := false
	var many := false
	var tried := 0
	for s in range(1, 41):
		tried += 1
		var plan := TerminalPlacer.plan(w.world_info, w.map_id, s, ev.avoid_list())
		var n := 0
		for p in plan:
			if String(p["type"]) == "courier":
				n += 1
				if String(p["zone"]) != "outer" or MapDB.zone_at(w.map_id, p["pos"]) != "outer":
					bad_zone = true
		if n > 0:
			with += 1
		if n > 1:
			many = true
	check(with > 0 and with < tried, "a Courier Uplink appears on some runs, not all (%d of %d seeds)" % [with, tried])
	check(not bad_zone, "uplinks only stand in the Outer Yard")
	check(not many, "never more than one uplink per run")
	check(TerminalPlacer.plan(w.world_info, w.map_id, 7, []) == TerminalPlacer.plan(w.world_info, w.map_id, 7, []), "placement stays deterministic")

	print("-- rules")
	var p := w.player
	p.cargo_parts.clear()
	p.cargo_instances.clear()
	LootVault.run_items.clear()
	p.cargo_scrap = 0
	var t := HackTerminal.create("courier", 11)
	ev.register_terminal(t)
	w.add_child(t)
	var at := p.global_position + Vector3(4, 0, 0)
	t.global_position = Vector3(at.x, 0.0, at.z)
	await _frames(2)
	check(t.get_node_or_null("Dish") != null and t.get_node_or_null("UplinkSign") != null, "the uplink has its own dish model and a lettered plate")
	check(CourierUplink.block_reason(ev, p).contains("nothing in the bag"), "empty bag: nothing to ship")
	check(not t.ev_can_interact(p) and t.ev_prompt(0.0).contains("nothing in the bag"), "prompt says why it can't start")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var pid := _best_part()
	var inst := Loot.make_instance(pid, rng)
	p.cargo_parts.append(pid)
	p.cargo_instances.append(inst)
	LootVault.run_add_item("copper_coil", 2)
	var pk := CourierUplink.pick(p)
	check(String(pk.get("kind", "")) == "part" and String(pk.get("id", "")) == pid, "pick is the most valuable find (%s ~%d Cr)" % [PartDB.part_name(pid), int(pk.get("value", 0))])
	check(CourierUplink.block_reason(ev, p).contains("Scrap"), "no Scrap for the fee: blocked (%s)" % CourierUplink.block_reason(ev, p))
	p.cargo_scrap = 40
	check(CourierUplink.block_reason(ev, p) == "", "with a find and the fee it can start")
	check(t.ev_prompt(0.0).contains(PartDB.part_name(pid)) and t.ev_prompt(0.0).contains("fee"), "prompt names the find and the fee: %s" % t.ev_prompt(0.0))
	w.committed_red = true
	check(CourierUplink.block_reason(ev, p).contains("Red Yard"), "no uplink once committed to the Red Yard")
	w.committed_red = false
	if w.raid_clock:
		var rem := w.raid_clock.remaining
		w.raid_clock.remaining = 20.0
		check(CourierUplink.block_reason(ev, p).contains("too late"), "raid clock: won't start a shipment it can't finish")
		# The link drops when the Outer Yard goes dark, long before raid end.
		var off := w.raid_clock.outer_offline_at()
		w.raid_clock.remaining = off + 20.0
		check(off > 100.0 and CourierUplink.block_reason(ev, p).contains("too late"), "raid clock: won't start a shipment the Outer Yard shutdown would cut off (%s)" % CourierUplink.block_reason(ev, p))
		w.raid_clock.remaining = off + 120.0
		check(CourierUplink.block_reason(ev, p) == "", "with time before the Outer Yard goes dark it can start")
		w.raid_clock.remaining = rem
	var mk := ev.markers(false)
	var on_map := mk.filter(func(m: Dictionary) -> bool: return String(m.get("kind", "")) == "uplink")
	check(on_map.size() >= 1 and bool(on_map[0].get("pin", false)), "the uplink is pinned on the corner map")

	print("-- channel dropped")
	var alert0 := w.director.alert
	t.set_state("done")  # what a won hack does first
	ev._reward(t)
	await _frames(1)
	check(ev.courier != null and ev.courier.state == "channel", "a won hack starts the shipping channel")
	check(p.cargo_scrap == 40 - int(CourierUplink.cfg()["scrap_cost"]), "the fee is paid from cargo Scrap (%d left)" % p.cargo_scrap)
	check(w.director.alert >= alert0 + float(CourierUplink.cfg()["start_alert"]), "the dish is loud: alert %.0f -> %.0f" % [alert0, w.director.alert])
	check(t.state == "ready" and not t.ev_can_interact(p), "the uplink stays live but can't be re-hacked mid-channel")
	check(ev.objective_lines().size() > 0 and String(ev.objective_lines()[0]).begins_with("UPLINK"), "HUD objective: %s" % ev.objective_lines()[0])
	var ring := ev.markers(true).filter(func(m: Dictionary) -> bool: return String(m.get("kind", "")) == "uplink" and m.has("radius"))
	check(ring.size() == 1, "the map shows the uplink with its hold radius while shipping")
	ev.courier.time_scale = 4.0
	await get_tree().create_timer(0.6).timeout
	var prog := ev.courier.progress
	check(prog > 0.5, "the channel fills while the pilot stands at the dish (%.1fs)" % prog)
	p.global_position += Vector3(40, 0, 0)
	await _frames(3)
	check(ev.courier.objective().begins_with("UPLINK PAUSED"), "walking away pauses it")
	ev.courier.out_time = float(CourierUplink.cfg()["abandon_seconds"]) - 0.01
	await _frames(3)
	check(ev.courier == null and t.state == "locked", "out of range too long: the link drops and the uplink locks out")
	check(p.cargo_parts.has(pid), "a dropped channel ships nothing")

	print("-- channel completes")
	p.global_position = t.global_position + Vector3(2, 0.4, 0)
	await _frames(3)
	t.lockout = 0.0
	await _frames(2)
	check(t.state == "ready", "lockout ends")
	var stash0 := GameState.instances_of(pid).size()
	t.set_state("done")
	ev._reward(t)
	ev.courier.time_scale = 30.0
	for i in 40:
		await _frames(1)
		if ev.courier == null:
			break
	check(ev.courier == null and t.state == "done", "the shipment completes and the uplink goes offline")
	check(GameState.instances_of(pid).size() == stash0 + 1, "the find is in the stash now")
	check(not p.cargo_parts.has(pid), "and out of the cargo bag")
	check(ev.courier_shipped.size() == 1, "one shipment recorded: %s" % str(ev.courier_shipped))
	var txt := FileAccess.get_file_as_string(GameState.save_path)
	check(txt.contains("\"%s\"" % pid), "the stash was saved at once (safe from a crash)")
	check(CourierUplink.block_reason(ev, p).contains("one shipment"), "one shipment per run")
	var tp := Vector2(t.global_position.x, t.global_position.z)
	var mk2 := ev.markers(false).filter(func(m: Dictionary) -> bool: return String(m.get("kind", "")) == "uplink" and (m["pos"] as Vector2).distance_to(tp) < 0.5)
	check(mk2.is_empty(), "a used uplink leaves the map")

	print("-- shipped chassis holding your own part")
	var box := ""
	var cids: Array = PartDB.parts.keys()
	cids.sort()
	for id in cids:
		if Holds.is_container_id(String(id)) and String(id) != pid:
			box = String(id)
			break
	var own_uid := String(GameState.equipped.get("weapon_r", ""))
	var own_rec := GameState.get_instance(own_uid)
	check(box != "" and not own_rec.is_empty(), "a found chassis with a hold (%s) and your own gun (%s)" % [box, own_uid])
	if box != "" and not own_rec.is_empty():
		var own_id := String(own_rec["id"])
		var copy := own_rec.duplicate(true)
		p.field_owned[own_uid] = true
		var box_inst := LootInteract.plain_instance(box)
		p.cargo_parts.append(box)
		p.cargo_instances.append(box_inst)
		var herr := Holds.put(box_inst, {"kind": "part", "id": own_id, "ref": copy, "size": InvItems.part_size(own_id)})
		check(herr == "" and Holds.count(box_inst) == 1, "your own gun stowed in the found chassis's hold (%s)" % herr)
		var own_n := GameState.instances_of(own_id).size() + _held_count(own_id)
		var inv_n := GameState.inventory.size()
		var nm := CourierUplink.ship(p, String(box_inst["uid"]))
		check(nm != "" and GameState.inventory.size() == inv_n + 1, "only the chassis joins the stash (%d -> %d)" % [inv_n, GameState.inventory.size()])
		var own_after := GameState.instances_of(own_id).size() + _held_count(own_id)
		check(own_after == own_n and not GameState.get_instance(own_uid).is_empty(), "your own gun keeps its identity, no duplicate in the stash or the shipped hold (%d -> %d)" % [own_n, own_after])
		check(not p.field_owned.has(own_uid), "the gun is no longer tracked as a field copy")

	print("-- run fails")
	w.end_run(false)
	await _frames(2)
	check(GameState.instances_of(pid).size() == stash0 + 1, "the shipped find survives a severed link")
	check(GameState.last_report.contains("Courier Uplink shipped home"), "LAST RUN: %s" % GameState.last_report)
	w.queue_free()
	await _frames(5)
