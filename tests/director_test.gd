extends Node
## EnemyDirector + RivalRobot test. Builds a fake deployment world (flat
## ground, a player, grid spawn spots in both zones) and checks rosters,
## squads, the boss, AI sleep, alert waves, rival arrivals, rival vs rogue
## fights, rival looting, rival extraction and rival wreck jackpots.
##
## Run headless:  godot --headless --path . res://tests/director_test.tscn

const MAP := "rustfield"

var failures: int = 0
var checks: int = 0


class FakeWorld:
	extends Node3D
	var player: PlayerRobot
	var world_info: Dictionary = {}
	var logs: Array = []
	var points: Array = []

	func _ready() -> void:
		add_to_group("yard")

	func log_msg(text: String) -> void:
		logs.append(text)
		print("      [log] ", text)

	func spawn_part_pickup(_id: String, _pos: Vector3) -> void:
		pass

	func has_log(sub: String) -> bool:
		for l in logs:
			if String(l).contains(sub):
				return true
		return false

	func _physics_process(delta: float) -> void:
		for p in points:
			if is_instance_valid(p):
				(p as ExtractPoint).tick(delta)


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


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _total_hp(r: Robot) -> float:
	var t := 0.0
	for slot in r.parts:
		t += float(r.parts[slot]["hp"])
	return t


func _build_world() -> FakeWorld:
	var w := FakeWorld.new()
	var ground := StaticBody3D.new()
	ground.collision_layer = 1
	ground.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(400, 1, 400)
	cs.shape = bs
	ground.add_child(cs)
	ground.position = Vector3(0, -0.5, 0)
	w.add_child(ground)

	var spawns: Array = []
	var patrol: Array = []
	for x in range(-80, 81, 20):
		for z in range(-85, 71, 10):
			var p := Vector3(x, 0, z)
			var zone := MapDB.zone_at(MAP, p)
			spawns.append({"pos": p, "zone": zone, "district": "grid"})
			patrol.append({"pos": p + Vector3(10, 0, 5), "zone": MapDB.zone_at(MAP, p + Vector3(10, 0, 5))})
	w.world_info = {
		"spawn_spots": spawns,
		"patrol_points": patrol,
		"landmarks": [{"name": "Vault", "pos": Vector3(0, 0, -75), "zone": "red"}],
		"crate_spots": [{"pos": Vector3(-60, 0, -50), "zone": "red"}, {"pos": Vector3(60, 0, -52), "zone": "red"}],
		"buildings": [], "container_spots": [], "roads": [], "obstacles": [],
	}
	add_child(w)

	var pl := PlayerRobot.new()
	pl.name = "Player"
	pl.health_mult = 60.0  # the test player must survive stray fire
	pl.setup(GameState.active_loadout(), "player", false)
	pl.position = Vector3(0, 0.3, 80)
	w.add_child(pl)
	pl.controls_enabled = false
	w.player = pl
	return w


func _run() -> void:
	print("== Director test ==")
	EnemyDirector.cap_force_off = true   # this suite counts the whole roster (the live cap has its own test)
	GameState.save_path = "user://director_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false

	var w := _build_world()
	await _frames(2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var d := EnemyDirector.new()
	w.add_child(d)
	d.setup(w, MAP, rng)
	await _frames(3)

	# 1. Rosters per zone
	var zones: Dictionary = MapDB.get_map(MAP)["zones"]
	for zid in zones:
		var expected := 0
		for entry in (zones[zid] as Dictionary).get("roster", []):
			expected += int(entry.get("count", 1))
		var got := 0
		for e in get_tree().get_nodes_in_group("enemies"):
			if String((e as Node).get_meta("zone", "")) == zid:
				got += 1
		check(got == expected, "zone '%s' roster spawned %d/%d" % [zid, got, expected])
	check(d.alive_enemies() == get_tree().get_nodes_in_group("enemies").size(), "alive_enemies() counts every rogue bot (%d)" % d.alive_enemies())
	var all_in_robots := true
	for e in get_tree().get_nodes_in_group("enemies"):
		if not (e as Node).is_in_group("robots"):
			all_in_robots = false
	check(all_in_robots, "every enemy is in group 'robots'")
	var routed := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if (e as EnemyRobot).patrol_route.size() >= 2:
			routed += 1
	check(routed == get_tree().get_nodes_in_group("enemies").size(), "every enemy has a patrol route")

	# 2. Boss
	var boss: EnemyRobot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if (e as Node).has_meta("boss"):
			boss = e
	check(boss != null and String(boss.get_meta("zone")) == "red", "boss spawned in the Red Yard")
	check(boss != null and boss.name_tag.text == "BOSS: Vault Warden", "boss name tag reads 'BOSS: Vault Warden'")
	check(boss != null and boss.visual_root.scale.x > 1.1, "boss is drawn larger")

	# 3. Squads alert together
	var squad: Array = []
	for s in d.squads:
		if (s as Array).size() >= 2:
			squad = s
			break
	check(squad.size() >= 2, "a squad of %d exists" % squad.size())
	var spread := 0.0
	for m in squad:
		spread = maxf(spread, (m as Node3D).global_position.distance_to((squad[0] as Node3D).global_position))
	check(spread < 12.0, "squad members spawned together (spread %.1f m)" % spread)
	(squad[0] as EnemyRobot).alert(false)
	var all_engaged := true
	for m in squad:
		if (m as EnemyRobot).state != "engage":
			all_engaged = false
	check(all_engaged, "alerting one squad member alerts the whole squad")

	# 4. AI sleep (LOD)
	d._update_lod(true)
	var far_asleep := true
	var near_awake := true
	var n_far := 0
	var n_near := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		var dist := (e as Node3D).global_position.distance_to(w.player.global_position)
		if dist > d.sleep_distance:
			n_far += 1
			if (e as Node).is_physics_processing():
				far_asleep = false
		elif dist < d.sleep_distance - d.wake_margin:
			n_near += 1
			if not (e as Node).is_physics_processing():
				near_awake = false
	check(n_far > 0 and far_asleep, "robots beyond %d m are asleep (%d)" % [int(d.sleep_distance), n_far])
	check(n_near > 0 and near_awake, "robots near the player are awake (%d)" % n_near)
	# Walk the player north: sleepers wake.
	var sleeper: Node3D = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if not (e as Node).is_physics_processing():
			sleeper = e
			break
	var old_pos := w.player.global_position
	w.player.global_position = sleeper.global_position + Vector3(0, 0, 60)
	d._update_lod(false)
	check(sleeper.is_physics_processing(), "a sleeping robot wakes when the player comes close")
	w.player.global_position = old_pos
	d._update_lod(false)

	# 5. Alert and waves
	var waves: Array = []
	d.wave_spawned.connect(func(i: int) -> void: waves.append(i))
	var changes: Array = []
	d.alert_changed.connect(func(v: float) -> void: changes.append(v))
	var before := d.alive_enemies()
	w.player.cooldowns["weapon_l"] = 0.0
	w.player.fire_weapon("weapon_l", w.player.global_position + Vector3(0, 1, -20))
	await _frames(2)
	check(d.alert > 0.0, "a player gunshot raises the alert (%.2f)" % d.alert)
	d.add_alert(float(d.alert_cfg["waves"][0]["threshold"]) + 5.0, "test")
	check(changes.size() > 0, "alert_changed emitted")
	check(waves.has(0), "crossing the first threshold spawned wave 0")
	check(d.alive_enemies() > before, "reinforcements spawned (%d -> %d)" % [before, d.alive_enemies()])
	check(w.has_log("reinforcements inbound"), "log announces reinforcements")
	var wave_ok := true
	var nw := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if (e as Node).has_meta("wave"):
			nw += 1
			var dist := (e as Node3D).global_position.distance_to(w.player.global_position)
			if dist < 45.0 or dist > 85.0:
				wave_ok = false
	check(nw > 0 and wave_ok, "wave units arrive 50-80 m from the player (%d)" % nw)
	d.add_alert(1.0, "")
	check(waves.size() == 1, "wave does not re-fire while armed=false")
	d._set_alert(5.0)
	check(bool(d.wave_armed[0]), "wave re-arms after the alert drops 20 below its threshold")
	d._set_alert(0.0)

	# 6. Rival arrival
	d.time_scale = 200.0
	var waited := 0
	while d.alive_rivals() == 0 and waited < 300:
		await _frames(1)
		waited += 1
	d.time_scale = 1.0
	d.rivals_enabled = false
	check(d.alive_rivals() == 1, "a rival pilot arrived on schedule")
	check(w.has_log("Rival pilot Kestrel linked into the Red Yard"), "log: 'Rival pilot Kestrel linked into the Red Yard'")
	var first: RivalRobot = get_tree().get_nodes_in_group("rivals")[0] if d.alive_rivals() > 0 else null
	check(first != null and MapDB.zone_at(MAP, first.global_position) == "red", "rival linked in inside the Red Yard")
	check(first != null and first.is_in_group("robots") and not first.is_in_group("enemies"), "rival is in 'rivals'/'robots', not 'enemies'")
	if first:
		first.queue_free()
	await _frames(2)

	# 7. Rival vs rogue bot (far from the player)
	var foe := d._make_enemy("patrol", {}, "outer", Vector3(-70, 0, 0))
	foe.patrol_route = [foe.global_position]
	# Tougher foe so it lives long enough to answer, even on a loaded machine
	# where the rival may land its volleys first.
	for slot in foe.parts:
		foe.parts[slot]["hp"] = float(foe.parts[slot]["hp"]) * 3.0
		foe.parts[slot]["max_hp"] = float(foe.parts[slot]["max_hp"]) * 3.0
	var hunter := d.spawn_rival(0, Vector3(-70, 0, -16))  # outer zone, away from the player
	await _frames(2)
	var foe_hp := _total_hp(foe)
	var hunter_hp := _total_hp(hunter)
	var t := 0.0
	while t < 30.0 and not foe.dead and (_total_hp(foe) >= foe_hp or _total_hp(hunter) >= hunter_hp):
		await _secs(0.25)
		t += 0.25
	check(_total_hp(foe) < foe_hp, "rival shot the rogue bot (%.0f HP lost)" % (foe_hp - _total_hp(foe)))
	check(_total_hp(hunter) < hunter_hp, "rogue bot fought back at the rival (%.0f HP lost)" % (hunter_hp - _total_hp(hunter)))
	if is_instance_valid(hunter):
		hunter.queue_free()
	if is_instance_valid(foe):
		foe.queue_free()
	await _frames(2)

	# Freeze the rest of the world for the looting tests.
	d.process_mode = Node.PROCESS_MODE_DISABLED
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)

	# 8. Rival strips a wreck
	var victim := d._make_enemy("patrol", {}, "outer", Vector3(60, 0, 10))
	victim.set_physics_process(false)
	victim.take_hit("core", 9999.0, "energy", null)
	check(victim.dead and victim.salvage.size() > 0, "victim is a wreck with %d parts" % victim.salvage.size())
	var looter := d.spawn_rival(1, Vector3(60, 0, 18))
	looter.detect_range = 4.0
	looter.strip_time = 0.3
	t = 0.0
	while t < 8.0 and looter.cargo_parts.size() < 2:
		await _secs(0.25)
		t += 0.25
	check(looter.cargo_parts.size() >= 2, "rival stripped the wreck into its cargo %s" % [looter.cargo_parts])
	looter.queue_free()
	await _frames(2)

	# 9. Rival calls an idle red extract and extracts
	var pt := ExtractPoint.new()
	pt.setup({"id": "vault_lift", "name": "Vault Lift", "pos": [-24, -82], "zone": "red", "mode": "call_in", "call_seconds": 1.0, "open_seconds": 10.0}, MapDB.extract_radius())
	w.add_child(pt)
	w.points.append(pt)
	d._connect_extracts()
	var ex_rival := d.spawn_rival(1, Vector3(-24, 0, -72))
	ex_rival.detect_range = 4.0
	ex_rival.cargo_parts = ["scrap_rifle", "buzz_saw"]
	ex_rival.start_extract()
	check(ex_rival.goal_kind == "extract" and ex_rival.extract_point == pt, "rival heads for the red extract")
	var saw_call := false
	t = 0.0
	while t < 20.0 and is_instance_valid(ex_rival):
		if pt.state != "idle" and pt.caller == ex_rival:
			saw_call = true
		await _secs(0.1)
		t += 0.1
	check(saw_call, "rival called in the idle extract")
	check(w.has_log("Rival Magpie called Vault Lift. Contest it!"), "log: 'Rival Magpie called Vault Lift. Contest it!'")
	check(not is_instance_valid(ex_rival), "rival extracted and left the map (%.1f s)" % t)
	check(w.has_log("Rival Magpie extracted with 2 parts"), "log: 'Rival Magpie extracted with 2 parts'")

	# 10. Dead rival's wreck holds its cargo
	var rich := d.spawn_rival(2, Vector3(40, 0, -60), true)  # C33: a Jackpot carrier
	rich.set_physics_process(false)
	rich._add_cargo("ion_laser")
	rich._add_cargo("slug_cannon")
	rich.take_hit("core", 9999.0, "energy", w.player)
	await _frames(2)
	var ids: Array = []
	for s in rich.salvage:
		ids.append(String(s["id"]))
	check(rich.dead and rich.is_in_group("wrecks"), "rival destroyed -> wreck")
	check(ids.has("ion_laser") and ids.has("slug_cannon"), "rival wreck salvage includes its cargo %s" % [ids])
	check(w.has_log("Jackpot") and ids.has(rich.jackpot_part), "log announces the rival jackpot wreck (%s)" % rich.jackpot_part)
	var gold := "\nJACKPOT: %s inside" % PartDB.part_name(rich.jackpot_part)
	check(PlayerRobot.wreck_prompt(rich).ends_with(gold), "the [E] prompt names the jackpot part (%s)" % PlayerRobot.wreck_prompt(rich))
	var kept := rich.salvage.duplicate()
	rich.salvage = kept.filter(func(e: Dictionary) -> bool: return String(e["id"]) != rich.jackpot_part)
	check(not PlayerRobot.wreck_prompt(rich).contains("JACKPOT"), "and stops once that part is taken")
	rich.salvage.assign(kept)

	# 11. Player extract call: red bots converge, hunters ambush
	var pt2 := ExtractPoint.new()
	var near_red := Vector3(76, 0, -150)
	for e in get_tree().get_nodes_in_group("enemies"):
		if not (e as Robot).dead and String((e as Node).get_meta("zone", "")) == "red":
			near_red = (e as Node3D).global_position + Vector3(20, 0, 0)
			break
	pt2.setup({"id": "smoke_stack", "name": "Smoke Stack", "pos": [near_red.x, near_red.z], "zone": "red", "mode": "call_in", "call_seconds": 30.0, "open_seconds": 10.0}, MapDB.extract_radius())
	w.add_child(pt2)
	d._connect_extracts()
	var amb := d.spawn_rival(0, near_red + Vector3(30, 0, 10))
	amb.set_physics_process(false)
	var alert_before := d.alert
	pt2.call_in(w.player)
	var conv := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if (e as EnemyRobot).investigate_timer > 0.0 and String((e as Node).get_meta("zone", "")) == "red":
			conv += 1
	check(conv > 0, "red-zone bots converge on the player's extract (%d)" % conv)
	check(amb.ambush_timer > 0.0, "hunter rival goes to ambush the player's extract")
	check(d.alert > alert_before, "player extract flare raises the alert")
	d.reveal_player(20.0)
	check(amb.revealed, "reveal_player marks rivals revealed")

	w.queue_free()
	await _frames(3)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
