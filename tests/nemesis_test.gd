extends Node
## Rival nemeses test: callsign generation (deterministic, unique), roster
## save/load including saves from before nemeses, trait hooks on the rival
## AI, and a real DeployWorld flow: a roster rival kills the player in the
## Red Yard, becomes a nemesis holding the actual stolen part instance and
## ranks up; next run the nemesis links in with that part fitted and is
## announced; the player kills them, strips the part back, and the bounty
## is paid into HubState only on extract. Plus revenge, retirement, and the
## Wanted board in the hub Base.
## Run headless:  godot --headless --path . res://tests/nemesis_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const HubScript := preload("res://scripts/hub/hub.gd")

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


func _new_world() -> DeployWorld:
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	return w


func _freeze(w: DeployWorld) -> void:
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for i in w.director.wave_armed.size():
		w.director.wave_armed[i] = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.auto_schedule = false


func _teleport(w: DeployWorld, pos: Vector3) -> void:
	w.player.global_position = pos + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)
	await get_tree().process_frame
	await get_tree().process_frame


func _red_spot(w: DeployWorld) -> Vector3:
	var red := MapDB.zone(w.map_id, "red")
	var gate: Array = red["gates"][0]
	var gz := float((red["bounds"]["z"] as Array)[1])
	return Vector3(float(gate[0]), 0, gz - 20)


func _log_text(w: DeployWorld) -> String:
	var out: Array[String] = []
	if w.hud and w.hud.log_box:
		for c in w.hud.log_box.get_children():
			if c is Label:
				out.append((c as Label).text)
	return "\n".join(out)


func _uids() -> Array:
	var out: Array = []
	for inst in GameState.inventory:
		out.append(String(inst["uid"]))
	return out


func _run() -> void:
	print("== Nemesis test ==")
	# Pin the roster salt: new games roll a random one, and an unlucky salt
	# can give 10 pilots only two traits (the trait-variety check below).
	NemesisRoster.force_salt = 777
	GameState.save_path = "user://nemesis_test_save.json"
	HubState.save_path = "user://nemesis_test_hub.json"
	LootVault.save_path = "user://nemesis_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	GameState.deploying_junk = false
	NemesisRun.force_seed = 4242

	# 1. Callsigns: deterministic and unique
	check(NemesisRoster.callsign_for_seed(123) == NemesisRoster.callsign_for_seed(123), "same seed gives the same callsign (%s)" % NemesisRoster.callsign_for_seed(123))
	var names_a: Array = []
	for i in 10:
		names_a.append(String(NemesisRoster.new_pilot()["callsign"]))
	var uniq := {}
	for n in names_a:
		uniq[n] = true
	check(uniq.size() == 10, "10 generated pilots have 10 different callsigns: %s" % ", ".join(names_a))
	var traits_seen := {}
	for p in NemesisRoster.pilots:
		traits_seen[String(p["trait"])] = true
	var first: Dictionary = NemesisRoster.pilots[0]
	check(int(first["rank"]) == 1 and (first["build"] as Dictionary).size() >= 5, "%s starts at rank 1 with a full build" % first["callsign"])
	check(traits_seen.size() >= 3, "pilots roll varied traits (%s)" % ", ".join(traits_seen.keys()))
	NemesisRoster.force_salt = -1
	NemesisRoster.reset()
	var names_b: Array = []
	for i in 10:
		names_b.append(String(NemesisRoster.new_pilot()["callsign"]))
	check(names_a == names_b, "a fresh roster grows the same pilots in the same order")

	# 2. Save / load, and old saves
	var p0: Dictionary = NemesisRoster.pilots[0]
	p0["grudge"] = 2
	p0["grudge_kind"] = "nemesis"
	p0["rank"] = 3
	p0["stolen"] = [{"uid": "p_999", "id": "ion_laser", "condition": 0.77, "stars": 1, "refine": 0, "affixes": [], "slot": "weapon_r"}]
	GameState.save_game()
	NemesisRoster.reset()
	GameState.load_game()
	var lp := NemesisRoster.get_pilot(String(p0["id"]))
	check(NemesisRoster.pilots.size() == 10, "roster survives save and load (%d pilots)" % NemesisRoster.pilots.size())
	check(int(lp.get("rank", 0)) == 3 and int(lp.get("grudge", 0)) == 2, "rank and grudge survive save and load")
	check((lp.get("stolen", []) as Array).size() == 1 and String(lp["stolen"][0]["uid"]) == "p_999" and is_equal_approx(float(lp["stolen"][0]["condition"]), 0.77), "stolen part instance (uid, condition) survives save and load")
	var nid_before := NemesisRoster.next_id
	var fresh := NemesisRoster.new_pilot()
	check(not NemesisRoster.callsign_taken("") and String(fresh["id"]) == "n_%d" % nid_before, "ids keep counting after a load")
	# A save written before this feature: no "nemesis" key at all.
	var f := FileAccess.open(GameState.save_path, FileAccess.READ)
	var old: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	old.erase("nemesis")
	f = FileAccess.open(GameState.save_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(old))
	f.close()
	GameState.load_game()
	check(NemesisRoster.pilots.is_empty() and GameState.inventory.size() > 0, "an old save without a roster loads cleanly with an empty roster")
	NemesisRoster.from_dict({"pilots": [{"callsign": "Hand Edited", "trait": "bogus", "rank": 99, "stolen": [{"id": "not_a_part"}]}]})
	var he: Dictionary = NemesisRoster.pilots[0]
	check(String(he["trait"]) == "hunter" and int(he["rank"]) == NemesisRoster.max_rank() and (he["stolen"] as Array).is_empty(), "bad roster entries are normalised")
	NemesisRoster.from_dict({"pilots": [{"callsign": "No Id A"}, {"id": "n_2", "callsign": "Has Id"}, {"callsign": "No Id B"}]})
	var ids := {}
	for hp in NemesisRoster.pilots:
		ids[String(hp["id"])] = true
	var nxt := String(NemesisRoster.new_pilot()["id"])
	check(ids.size() == 3 and not ids.has(nxt), "entries without an id get distinct, unused ids (%s, then %s)" % [", ".join(ids.keys()), nxt])
	# Salt: rolled per new game, saved, pinned by force_salt; old saves keep the legacy salt.
	NemesisRoster.new_game()
	var salt_a := NemesisRoster.salt
	NemesisRoster.new_game()
	var salt_b := NemesisRoster.salt
	NemesisRoster.new_pilot()
	var cs_b := String(NemesisRoster.pilots[0]["callsign"])
	check(salt_a != salt_b, "each new game rolls a new rival salt (%d, %d)" % [salt_a, salt_b])
	var rd := NemesisRoster.to_dict()
	NemesisRoster.new_game()
	NemesisRoster.from_dict(JSON.parse_string(JSON.stringify(rd)))
	NemesisRoster.pilots.clear()
	NemesisRoster.next_id = 1
	check(NemesisRoster.salt == salt_b and String(NemesisRoster.new_pilot()["callsign"]) == cs_b, "the salt survives save and load, so the same save grows the same rivals")
	NemesisRoster.from_dict({"pilots": [], "next_id": 1})
	check(NemesisRoster.salt == NemesisRoster.LEGACY_SALT, "a roster saved before the salt was saved keeps the old salt")
	NemesisRoster.force_salt = 555
	NemesisRoster.new_game()
	check(NemesisRoster.salt == 555, "tests can pin the salt (force_salt)")
	NemesisRoster.force_salt = -1
	NemesisRoster.reset()

	# 3. Traits tune the existing rival AI parameters
	var base := RivalRobot.new()
	var tuned := {}
	for t in NemesisRoster.TRAITS:
		var r := RivalRobot.new()
		NemesisRun.apply_trait(r, {"trait": t})
		tuned[t] = r
	check(tuned["hunter"].stalk_range > base.stalk_range and tuned["hunter"].reveal_mult > 1.0, "Hunter: longer stalk range and gate-scan tracking (x%.1f)" % tuned["hunter"].reveal_mult)
	check(tuned["ambusher"].camp_extracts and tuned["ambusher"].stalk_range < base.stalk_range, "Ambusher: camps extracts, stalks less")
	check(tuned["scavenger"].personality == "looter" and tuned["scavenger"].reveal_mult < 1.0, "Scavenger: looter AI that avoids fights")
	var duel := NemesisRoster.build_for({"seed": 5, "rank": 3, "trait": "duelist"})
	var melee_only := true
	for s in ["weapon_l", "weapon_r"]:
		melee_only = melee_only and String(PartDB.get_part(String(duel[s])).get("kind", "")) == "melee"
	check(melee_only, "Duelist builds carry melee arms (%s, %s)" % [duel["weapon_l"], duel["weapon_r"]])
	var r1 := NemesisRoster.build_for({"seed": 9, "rank": 1, "trait": "hunter"})
	var r5 := NemesisRoster.build_for({"seed": 9, "rank": 5, "trait": "hunter"})
	check(int(PartDB.get_part(String(r5["chassis"]))["tier"]) > int(PartDB.get_part(String(r1["chassis"]))["tier"]), "builds upgrade with rank (%s -> %s)" % [r1["chassis"], r5["chassis"]])
	base.free()
	for t in tuned:
		(tuned[t] as Node).free()

	# 4. A roster rival kills the player in the Red Yard
	GameState.new_game()
	HubState.new_game()
	var w := await _new_world()
	_freeze(w)
	check(w.nemesis != null, "DeployWorld attaches a NemesisRun")
	var spot := _red_spot(w)
	await _teleport(w, spot)
	check(w.player_zone == "red", "player is in the Red Yard")
	var killer := w.director.spawn_rival(0, spot + Vector3(6, 0, -4))
	killer.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(2)
	check(killer.nemesis_id != "" and killer.display_name == String(NemesisRoster.get_pilot(killer.nemesis_id)["callsign"]), "every rival is a roster pilot (%s)" % killer.display_name)
	var kp := NemesisRoster.get_pilot(killer.nemesis_id)
	var rank_before := int(kp["rank"])
	var equipped_before := GameState.equipped_instances()
	w.player.take_hit("chassis", 1.0, "kinetic", killer)
	w.player.take_hit("core", 99999.0, "kinetic", killer)
	await _frames(3)
	check(w.run_over, "the player's link is severed")
	check(NemesisRoster.is_nemesis(kp) and String(kp["grudge_kind"]) == "nemesis" and int(kp["grudge"]) == 1, "the killer becomes your nemesis (grudge 1)")
	check(int(kp["rank"]) == rank_before + 1, "the nemesis ranks up (%d -> %d)" % [rank_before, int(kp["rank"])])
	var stolen: Array = kp["stolen"]
	check(stolen.size() == 1, "the nemesis took one part")
	var st: Dictionary = stolen[0] if stolen.size() > 0 else {}
	var src: Dictionary = equipped_before.get(String(st.get("slot", "")), {})
	check(not src.is_empty() and String(src["uid"]) == String(st.get("uid", "")) and String(src["id"]) == String(st.get("id", "")), "they hold the actual instance (uid %s, %s)" % [st.get("uid", "?"), st.get("id", "?")])
	check(not _uids().has(String(st.get("uid", ""))), "the stolen part left your stash")
	var best_tier := 0
	for slot in equipped_before:
		if GameState.get_instance(String(equipped_before[slot]["uid"])).is_empty():
			best_tier = maxi(best_tier, int(PartDB.get_part(String(equipped_before[slot]["id"])).get("tier", 0)))
	check(int(PartDB.get_part(String(st.get("id", ""))).get("tier", -1)) == best_tier, "they took your best lost part (tier %d)" % best_tier)
	check(GameState.last_report.contains("Nemesis:") and GameState.last_report.contains(String(kp["callsign"])), "LAST RUN names the new nemesis")
	var stolen_uid := String(st.get("uid", ""))
	var stolen_id := String(st.get("id", ""))
	var stolen_slot := String(st.get("slot", ""))
	var nem_id := String(kp["id"])
	w.queue_free()
	await _frames(5)
	# The roster was saved with the kill.
	GameState.load_game()
	kp = NemesisRoster.get_pilot(nem_id)
	check(NemesisRoster.is_nemesis(kp) and String(kp["stolen"][0]["uid"]) == stolen_uid, "nemesis and stolen part are on disk")

	# 5. Next run: the nemesis links in with the part fitted, announced
	var credits_before := HubState.balance("credits")
	w = await _new_world()
	_freeze(w)
	spot = _red_spot(w)
	await _teleport(w, spot)
	w.director.rng.seed = 99
	var nem: RivalRobot = null
	var spawned_names: Array = []
	for i in 4:
		var rv := w.director.spawn_rival(-1, spot + Vector3(-8 + 4 * i, 0, -10))
		rv.process_mode = Node.PROCESS_MODE_DISABLED
		spawned_names.append(rv.display_name)
		if rv.nemesis_id == nem_id:
			nem = rv
			break
	await _frames(2)
	check(nem != null, "the nemesis links in within the first rivals (%s)" % ", ".join(spawned_names))
	if nem == null:
		_finish()
		return
	check(String(nem.loadout.get(stolen_slot, "")) == stolen_id and nem.parts.has(stolen_slot), "the nemesis has your %s fitted in %s" % [stolen_id, stolen_slot])
	var log := _log_text(w)
	var pname := PartDB.part_name(stolen_id)
	check(log.contains("%s has linked in" % kp["callsign"]) and log.contains("carrying your %s" % pname), "announced: \"%s has linked in. They're carrying your %s.\"" % [kp["callsign"], pname])
	check(nem.name_tag.text.contains("NEMESIS") and nem.name_tag.text.contains(pname), "name tag shows NEMESIS and the stolen part")
	check(nem.get_node_or_null("NemesisEmblem") != null, "the nemesis flies their emblem pennant")
	var dup := 0
	for r in get_tree().get_nodes_in_group("rivals"):
		if (r as RivalRobot).nemesis_id == nem_id:
			dup += 1
	check(dup == 1, "a pilot links in at most once per run")

	# 6. Kill the nemesis: wreck holds the instance, bounty owed on extract
	nem.take_hit("chassis", 1.0, "kinetic", w.player)
	nem.take_hit("core", 99999.0, "kinetic", w.player)
	await _frames(3)
	check(nem.dead, "the nemesis is destroyed")
	var found := {}
	for e in nem.salvage:
		if (e as Dictionary).has("instance") and String(e["instance"].get("uid", "")) == stolen_uid:
			found = e
	check(not found.is_empty(), "their wreck holds your stolen instance (%s)" % stolen_uid)
	check(w.nemesis.pending_bounty == NemesisRoster.bounty_for({"rank": int(kp["rank"]) + 1}) and w.nemesis.pending_bounty > 0, "bounty owed: %d Cr (rank %d)" % [w.nemesis.pending_bounty, int(kp["rank"]) + 1])
	check(HubState.balance("credits") == credits_before, "no Credits paid before extract")
	check(String(kp["grudge_kind"]) != "nemesis" and int(kp["grudge"]) <= 1 and (kp["stolen"] as Array).is_empty() and int(kp["defeats"]) == 1, "the nemesis grudge resets (now '%s') and the stolen list clears" % kp["grudge_kind"])
	check(int(kp["rank"]) == 1, "the defeated nemesis drops a rank (now %d)" % int(kp["rank"]))
	# Strip the wreck into the player's cargo, then extract.
	var guard := 0
	while not nem.salvage.is_empty() and guard < 20:
		guard += 1
		var entry := nem.strip_next_entry()
		w.player.add_cargo(String(entry["id"]), entry.get("instance", {}))
	w.end_run(true)
	await _frames(3)
	var back := GameState.get_instance(stolen_uid)
	check(not back.is_empty() and String(back["id"]) == stolen_id, "your stolen %s is back in the stash after extract (same uid)" % pname)
	check(HubState.balance("credits") >= credits_before + w.nemesis.pending_bounty, "bounty paid into HubState on extract (+%d Cr)" % w.nemesis.pending_bounty)
	check(HubState.ledger_total("credits", "nemesis_bounty") == w.nemesis.pending_bounty, "ledger records the nemesis bounty")
	check(GameState.last_report.contains("bounty paid"), "LAST RUN reports the bounty")
	w.queue_free()
	await _frames(5)

	# 7. Bounty forfeited on a sever
	var p2 := NemesisRoster.new_pilot("hunter")
	p2["grudge"] = 1
	p2["grudge_kind"] = "nemesis"
	credits_before = HubState.balance("credits")
	w = await _new_world()
	_freeze(w)
	var victim := RivalRobot.new()
	victim.nemesis_id = String(p2["id"])
	victim.setup(NemesisRoster.loadout_for(p2)["loadout"], "rival_x")
	victim.died.connect(w.nemesis._on_rival_died)
	victim.damaged.connect(w.nemesis._on_rival_damaged.bind(victim))
	w.add_child(victim)
	victim.global_position = w.player.global_position + Vector3(0, 0, -6)
	victim.process_mode = Node.PROCESS_MODE_DISABLED
	victim.take_hit("core", 99999.0, "kinetic", w.player)
	await _frames(2)
	check(w.nemesis.pending_bounty > 0, "killing a nemesis owes a bounty")
	w.end_run(false)
	await _frames(3)
	check(HubState.balance("credits") == credits_before and GameState.last_report.contains("forfeited"), "dying before extract forfeits the bounty")
	w.queue_free()
	await _frames(5)

	# 7b. The early arrival only happens when a nemesis wins the roll, and
	# that nemesis is the one that links in.
	var hn := NemesisRoster.new_pilot("hunter")
	hn["grudge"] = 1
	hn["grudge_kind"] = "nemesis"
	hn["stolen"] = [{"uid": "p_4242", "id": "ion_laser", "condition": 0.66, "stars": 0, "refine": 0, "affixes": [], "slot": "weapon_r"}]
	w = await _new_world()
	_freeze(w)
	var sp: Dictionary = NemesisRoster.data()["spawn"]
	var sp_saved := sp.duplicate()
	sp["nemesis_base_chance"] = 0.0
	sp["chance_per_grudge"] = 0.0
	w.director._next_arrival_time = 300.0
	w.nemesis.promised_id = ""
	w.nemesis._hurry_nemesis()
	check(is_equal_approx(w.director._next_arrival_time, 300.0) and w.nemesis.promised_id == "", "no early arrival when the nemesis roll fails")
	sp["nemesis_base_chance"] = 1.0
	sp["max_chance"] = 1.0
	w.nemesis._hurry_nemesis()
	var early := float(sp.get("early_arrival_seconds", 25))
	check(w.director._next_arrival_time <= early and w.nemesis.promised_id == String(hn["id"]), "a nemesis that wins the roll hurries the first arrival (%.0f s)" % w.director._next_arrival_time)
	sp.clear()
	sp.merge(sp_saved)
	var hrv := w.director.spawn_rival(-1, w.player.global_position + Vector3(0, 0, -12))
	hrv.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(2)
	check(hrv.nemesis_id == String(hn["id"]) and String(hrv.loadout.get("weapon_r", "")) == "ion_laser", "the hurried nemesis is the first to link in, stolen part fitted")

	# 7c. A stolen part cut off intact is recovered exactly once (same uid).
	hrv.take_hit("weapon_r", 99999.0, "cutting", w.player)
	await _frames(2)
	check(bool(hrv.parts["weapon_r"]["destroyed"]), "the stolen weapon is cut off")
	hrv.take_hit("core", 99999.0, "kinetic", w.player)
	await _frames(3)
	check(hrv.dead, "the nemesis is destroyed")
	var copies := 0
	var pickup_has := false
	for pk in get_tree().get_nodes_in_group("pickups"):
		var pinst: Variant = pk.get("instance")
		if pinst is Dictionary and String((pinst as Dictionary).get("uid", "")) == "p_4242":
			copies += 1
			pickup_has = true
	for e in hrv.salvage:
		if String(((e as Dictionary).get("instance", {}) as Dictionary).get("uid", "")) == "p_4242":
			copies += 1
	check(copies == 1 and pickup_has, "exactly one recoverable copy of the stolen part, on the detached pickup (%d found)" % copies)
	w.end_run(false)
	await _frames(3)
	w.queue_free()
	await _frames(5)

	# 8. Revenge chance and retirement
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var revenge := {"hunter": 0, "scavenger": 0}
	for t in revenge:
		for i in 200:
			var p := {"seed": i, "rank": 1, "trait": t, "grudge": 0, "grudge_kind": "", "defeats": 0, "stolen": [], "retired": false}
			if bool(NemesisRoster.on_killed_by_player(p, rng)["revenge"]):
				revenge[t] += 1
	check(revenge["hunter"] > revenge["scavenger"] and revenge["scavenger"] > 0, "revenge chance after a kill, Hunter bias (%d vs %d of 200)" % [revenge["hunter"], revenge["scavenger"]])
	var vet := {"seed": 1, "rank": 4, "trait": "duelist", "grudge": 2, "grudge_kind": "nemesis", "defeats": 0, "stolen": [], "retired": false}
	for i in int(NemesisRoster.cfg("retire_after_defeats", 3)):
		vet["grudge"] = 1
		NemesisRoster.on_killed_by_player(vet, rng)
	check(bool(vet["retired"]) and int(vet["rank"]) < 4, "retired after %d defeats (rank dropped to %d)" % [int(vet["defeats"]), int(vet["rank"])])
	var spawn_lo := NemesisRoster.spawn_chance({"grudge": 1})
	var spawn_hi := NemesisRoster.spawn_chance({"grudge": 3})
	check(spawn_hi > spawn_lo and spawn_lo > 0.0, "spawn priority grows with grudge (%.2f -> %.2f)" % [spawn_lo, spawn_hi])

	# 9. Wanted board in the hub Base
	NemesisRoster.reset()
	var a := NemesisRoster.new_pilot("ambusher")
	NemesisRoster.on_killed_player(a, {"uid": "p_77", "id": "ion_laser", "condition": 0.9, "stars": 0, "refine": 0, "affixes": [], "slot": "weapon_r"})
	var b := NemesisRoster.new_pilot("duelist")
	NemesisRoster.on_killed_player(b, {})
	NemesisRoster.on_killed_player(b, {})
	NemesisRoster.new_pilot("scavenger")
	HubState.profile["created"] = true
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(8)
	var board: Node = hub.modules.get("wanted_board")
	check(board != null, "the hub loads the Wanted board module")
	if board:
		var txt: String = board.board_text()
		check(txt.contains(String(a["callsign"]).to_upper()) and txt.contains(String(b["callsign"]).to_upper()), "board shows the nemeses' callsigns")
		check(txt.contains("STOLE: ION LASER") and txt.contains("%d CR" % NemesisRoster.bounty_for(b)), "board shows what they stole and the bounty")
		check(String(board.posters[0]["id"]) == String(b["id"]), "the biggest grudge gets the first poster")
		check(hub.zone_at((board as Node3D).global_position) == "base", "the board hangs inside the Base")
	hub.queue_free()
	await _frames(3)
	_finish()


func _finish() -> void:
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("== Nemesis test: %d checks, %d failures ==" % [checks, failures])
	print("RESULT: %s" % ("PASS" if failures == 0 else "FAIL"))
	get_tree().quit(1 if failures > 0 else 0)
