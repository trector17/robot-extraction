extends Node
## Deployment test: builds the full Rustfield run (DeployWorld) and checks
## the zone rules: world + modules load, zones, one-way Red Yard gates (and the gate scan when one_way is false), call-in extracts,
## fixed extracts, Red Yard death rule with Recall Tags, lightning, roofs.
## Run headless:  godot --headless --path . res://tests/deploy_test.tscn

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


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _new_world() -> DeployWorld:
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	return w


## Stop all AI so the test player isn't killed while teleporting around.
func _freeze(w: DeployWorld) -> void:
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED


func _teleport(w: DeployWorld, pos: Vector3) -> void:
	w.player.global_position = pos + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)
	# process_frame fires *before* nodes' _process, so wait two: the second
	# guarantees DeployWorld._process (zone and gate updates) ran with the new
	# position. Three physics frames can all land in one slow frame.
	await get_tree().process_frame
	await get_tree().process_frame


func _run() -> void:
	print("== Deployment test ==")
	EnemyDirector.cap_force_off = true   # this suite counts the whole roster (the live cap has its own test)
	GameState.save_path = "user://deploy_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false

	# 1. The run builds with every module
	var t0 := Time.get_ticks_msec()
	var w := await _new_world()
	print("  info  world built in %d ms" % (Time.get_ticks_msec() - t0))
	check(w.player != null, "player spawned")
	check(w.weather != null and w.weather.current != "", "weather running (%s)" % w.weather.current)
	check((w.world_info.get("buildings", []) as Array).size() >= 30, "map has %d buildings" % (w.world_info.get("buildings", []) as Array).size())
	check(w.extract_points.size() == ExitPlan.live_extracts(w.map_id).size(), "%d extract points (this run's live exits, C47)" % w.extract_points.size())
	var roster_total := 0
	for z in ["outer", "red"]:
		for e in MapDB.zone(w.map_id, z).get("roster", []):
			roster_total += int(e.get("count", 1))
	check(w.director.alive_enemies() == roster_total, "director spawned the full roster (%d / %d)" % [w.director.alive_enemies(), roster_total])
	check(w.minimap != null and w.minimap.world == w, "minimap bound to the run")
	check(w.player_zone == "outer" and w.zone_of(w.player.global_position) == "outer", "player starts in the Outer Yard")

	# Performance sample with the AI running (informational + loose bound).
	var frames := 0
	var ts := Time.get_ticks_msec()
	while Time.get_ticks_msec() - ts < 2000:
		await get_tree().process_frame
		frames += 1
	var fps := frames / 2.0
	print("  info  headless fps with AI running: %.0f" % fps)
	check(fps > 20.0, "run keeps up (%.0f fps headless)" % fps)
	_freeze(w)

	# 1b. Drop-zone safe zone (Tyler: swarmed before leaving spawn)
	var sz := MapDB.safe_zone(w.map_id)
	var srad := float(sz["radius"])
	check(w.safe_radius == srad and w.player_protected(), "drop-zone cover is up at the start (%.0f m, %.0f s)" % [srad, w.safe_timer])
	var close_bots := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if Vector2((e as Node3D).global_position.x - w.drop_pos.x, (e as Node3D).global_position.z - w.drop_pos.z).length() < srad:
			close_bots += 1
	check(close_bots == 0, "no enemy starts inside the %.0f m safe zone (%d)" % [srad, close_bots])
	# patrols loop point -> point -> home: no leg may cut through the ring
	var bad_legs := 0
	var legs := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if not (e is EnemyRobot):
			continue
		var route: Array = (e as EnemyRobot).patrol_route
		for i in route.size():
			legs += 1
			if w.director._hits_safe_zone(route[i], route[(i + 1) % route.size()]):
				bad_legs += 1
	check(legs > 0 and bad_legs == 0, "no patrol leg crosses the safe zone (%d of %d legs)" % [bad_legs, legs])
	var bad_spots := 0
	for key in ["spawn_spots", "patrol_points"]:
		for sp in w.world_info[key]:
			if Vector2((sp["pos"] as Vector3).x - w.drop_pos.x, (sp["pos"] as Vector3).z - w.drop_pos.z).length() < srad:
				bad_spots += 1
	check(bad_spots == 0, "no enemy spawn spot or patrol point inside the safe zone (%d)" % bad_spots)
	var drop_watcher: EnemyRobot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		drop_watcher = e as EnemyRobot
		break
	var wpos := drop_watcher.global_position
	drop_watcher.global_position = w.player.global_position + Vector3(0, 0, -6)
	drop_watcher.target = w.player
	await get_tree().physics_frame
	await get_tree().process_frame
	check(not drop_watcher.has_line_of_sight(), "bots can't spot a pilot under drop-zone cover")
	w.player.cooldowns["weapon_l"] = 0.0
	w.player.heat = 0.0
	w.player.fire_weapon("weapon_l", w.player.global_position + Vector3(0, 1, -20))
	await get_tree().process_frame
	check(w.safe_timer == 0.0 and not w.player_protected(), "opening fire drops the cover")
	check(drop_watcher.has_line_of_sight(), "after that the bot can see the pilot")
	# melee / gadget hits (no weapon_fired) end the cover as well
	w.safe_timer = 30.0
	w.player.global_position = w.drop_pos + Vector3(0, 0.3, 0)
	await get_tree().process_frame
	check(w.player_protected(), "cover restored for the hit check")
	drop_watcher.take_hit("chassis", 2.0, "kinetic", w.player)  # a fist/saw hit: no weapon_fired
	await get_tree().process_frame
	check(w.safe_timer == 0.0 and not w.player_protected(), "landing a hit without firing drops the cover")
	drop_watcher.global_position = wpos

	# 2. One-way Red Yard gates (Tyler: once in, extract from the Red Yard)
	var red_cfg := MapDB.zone(w.map_id, "red")
	var gate: Array = (red_cfg["gates"] as Array)[1]
	var gz := float(gate[1])
	check(w.red_gates.size() == (red_cfg["gates"] as Array).size(), "every Red Yard gate has a one-way shutter (%d)" % w.red_gates.size())
	check(w.player.collision_mask & RedGate.SEAL_LAYER != 0, "the player collides with gate shutters")
	var rg: RedGate = null
	for g in w.red_gates:
		if absf(g.gate_x - float(gate[0])) < 0.5:
			rg = g
	check(rg != null, "found the centre gate's shutter")
	if rg == null:
		rg = w.red_gates[0]
	await _teleport(w, Vector3(float(gate[0]), 0, gz + 8))
	check(w.player_zone == "outer" and rg.in_approach(w.player.global_position), "player waits at the gate on the Outer Yard side")
	var hit := w.player.move_and_collide(Vector3(0, 0, -12), true)
	check(hit != null and (hit.get_collider() as Node).name == "Shutter", "a sealed gate blocks the way in")
	# DeployWorld._process writes the gate prompt and the robot's physics tick
	# clears it, so sample at physics_frame (which fires right after _process
	# on a frame's first tick) for a few frames.
	var gate_prompt := ""
	for _i in 20:
		await get_tree().physics_frame
		gate_prompt = w.player.prompt_text
		if gate_prompt.find("ONE WAY") >= 0:
			break
	check(gate_prompt.find("ONE WAY") >= 0, "gate prompt warns it is one way: '%s'" % gate_prompt)
	# Menus own the input: holding E in the inventory/pause menu does nothing.
	w.player.controls_enabled = false
	Input.action_press("interact")
	await _secs(rg.hold_seconds + 0.4)
	Input.action_release("interact")
	w.player.controls_enabled = true
	check(not rg.is_open, "holding E while a menu is open does not unseal the gate")
	# One press, one target: a part on the ground wins the press.
	var pk: Node3D = load("res://scripts/yard/pickup.gd").new()
	w.add_child(pk)
	pk.setup("ion_laser")
	pk.global_position = w.player.global_position + Vector3(1.0, 0, 0)
	await get_tree().process_frame
	check(w.player.has_interact_target(), "a pickup next to the gate claims Interact")
	Input.action_press("interact")
	await _secs(rg.hold_seconds + 0.4)
	Input.action_release("interact")
	check(not rg.is_open, "the gate does not unseal while another Interact target is in reach")
	if is_instance_valid(pk):
		pk.queue_free()
	w.player.cargo_parts.erase("ion_laser")
	await _frames(2)
	# A hold that started elsewhere (e.g. a search) never rolls into the gate.
	await _teleport(w, Vector3(float(gate[0]), 0, gz + 30))
	Input.action_press("interact")
	await _frames(3)
	await _teleport(w, Vector3(float(gate[0]), 0, gz + 8))
	await _secs(rg.hold_seconds + 0.4)
	Input.action_release("interact")
	check(not rg.is_open, "a hold carried in from elsewhere does not unseal the gate")
	await _frames(2)
	Input.action_press("interact")
	await _secs(rg.hold_seconds + 0.4)
	Input.action_release("interact")
	check(rg.is_open, "holding Interact unseals the gate")
	hit = w.player.move_and_collide(Vector3(0, 0, -12), true)
	check(hit == null or (hit.get_collider() as Node).name != "Shutter", "an open gate lets the player through")
	# Never close on the player: sealing waits until they are clear of the box.
	await _teleport(w, rg.global_position)
	rg.seal()
	check(not rg.is_solid(), "a shutter won't close while the player is inside it")
	rg.unseal()
	await _teleport(w, Vector3(float(gate[0]), 0, gz - 8))
	check(w.player_zone == "red" and w.committed_red, "driving through enters the Red Yard")
	check(not rg.is_open and rg.is_solid(), "the gate seals behind the player once they are clear")
	hit = w.player.move_and_collide(Vector3(0, 0, 14), true)
	check(hit != null and (hit.get_collider() as Node).name == "Shutter", "no way back: the shutter blocks the way out")
	check(not rg.in_approach(w.player.global_position), "the gate can't be unsealed from inside the Red Yard")
	check(w.hud.objective_text.find("NO WAY BACK") >= 0, "HUD says there is no way back")
	check(w.hud.objective_text.find("Beacon") < 0, "HUD only offers Red Yard exits once inside")
	await _teleport(w, Vector3(float(gate[0]), 0, gz + 8))  # forced out (tests only)
	check(w.revealed_timer == 0.0, "no gate scan in one-way mode")
	await _teleport(w, Vector3(float(gate[0]), 0, gz - 8))

	# 3. Fixed extracts are open; call-in extracts must be called
	var fixed: ExtractPoint = null
	var call_in: ExtractPoint = null
	for p in w.extract_points:
		if p.mode == "fixed" and fixed == null:
			fixed = p
		if p.mode == "call_in" and call_in == null:
			call_in = p
	check(fixed != null and fixed.is_open(), "Outer Yard beacon is always open")
	check(call_in != null and call_in.state == "idle" and call_in.zone == "red", "Red Yard lift starts closed")
	w.player.cargo_parts.append("ion_laser")
	w.player.cargo_scrap = 30
	var lasers_before := GameState.owned("ion_laser")
	await _teleport(w, call_in.global_position)
	check(call_in.state == "calling" and call_in.caller == w.player, "standing on the lift calls it in")
	await _secs(1.0)
	check(not w.run_over, "cannot extract while the lift is still being called")
	call_in.timer = 0.05   # skip the 60 s wait
	await _secs(0.3)
	check(call_in.is_open(), "lift opens after the call timer")
	await _secs(MapDB.extract_hold_seconds() + 0.6)
	check(w.run_over, "holding on the open lift extracts")
	check(GameState.owned("ion_laser") == lasers_before + 1, "haul banked from the Red Yard")
	w.queue_free()
	await _frames(5)

	# 4. Outer Yard death keeps equipped parts
	var stash := _uids()  # stash holds part instances; deaths add wear, so compare uids
	w = await _new_world()
	_freeze(w)
	w.player.take_hit("core", 9999.0, "kinetic", null)
	await _frames(3)
	check(w.run_over and _uids() == stash, "Outer Yard death keeps equipped parts")
	w.queue_free()
	await _frames(5)

	# 5. Red Yard death loses equipped parts except the Recall Tag
	GameState.new_game()  # fresh starter build, every slot fitted
	var fitted := 0
	for slot in GameState.loadout:
		if String(GameState.loadout[slot]) != "":
			fitted += 1
	stash = _uids()
	w = await _new_world()
	_freeze(w)
	await _teleport(w, Vector3(float(gate[0]), 0, gz - 20))
	check(w.player_zone == "red", "player is in the Red Yard")
	w.player.take_hit("core", 9999.0, "kinetic", null)
	await _frames(3)
	var lost := stash.size() - _uids().size()
	var tags := int(MapDB.death_rules(w.map_id, "red").get("recall_tags", 0))
	check(lost == fitted - tags, "Red Yard death lost %d of %d equipped parts (%d Recall Tag)" % [lost, fitted, tags])
	var empty_slots := 0
	for slot in GameState.loadout:
		if String(GameState.loadout[slot]) == "":
			empty_slots += 1
	check(empty_slots >= 1, "lost parts were removed from the loadout")
	check(GameState.last_report.find("Red Yard") >= 0, "garage report names the Red Yard rule")
	w.queue_free()
	await _frames(5)

	# 6. Junkyard bot never loses equipped parts, even in the Red Yard
	GameState.new_game()
	stash = _uids()
	GameState.deploying_junk = true
	w = await _new_world()
	_freeze(w)
	await _teleport(w, Vector3(float(gate[0]), 0, gz - 20))
	w.player.take_hit("core", 9999.0, "kinetic", null)
	await _frames(3)
	check(_uids() == stash, "junkyard bot death in the Red Yard costs nothing")
	w.queue_free()
	await _frames(5)
	GameState.deploying_junk = false

	# 7. Lightning, roofs
	w = await _new_world()
	_freeze(w)
	var hp_before := float(w.player.parts["chassis"]["hp"])
	w._on_lightning(w.player.global_position)
	check(float(w.player.parts["chassis"]["hp"]) < hp_before, "lightning strike damages a robot under it")
	var b: Dictionary = (w.world_info["buildings"] as Array)[0]
	await _teleport(w, b["center"])
	w._roof_timer = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	check((b["roof"] as Node3D).visible, "roof stays up while the player is inside a building (no see-through ceiling)")
	w.queue_free()
	await _frames(5)

	# 8. Review fixes: squads spread out, loot noise, rivals stay in the Red Yard,
	#    freed rival targets don't crash enemies.
	w = await _new_world()
	_freeze(w)
	var scav_spots := {}
	for r in w.director.robots():
		var en := r as EnemyRobot
		if en and en.display_name == "Scav Drone":
			scav_spots[Vector2i(int(en.global_position.x / 12.0), int(en.global_position.z / 12.0))] = true
	var scav_squads := 0
	for zid in ["outer", "red"]:
		for entry in MapDB.zone(w.map_id, zid).get("roster", []):
			if String(entry.get("type", "")) == "scav":
				scav_squads += ceili(float(entry.get("count", 1)) / float(maxi(1, int(entry.get("squad_size", 1)))))
	check(scav_spots.size() >= maxi(2, ceili(scav_squads / 2.0)), "scav squads spawn apart (%d separate spots for %d squads)" % [scav_spots.size(), scav_squads])

	var listener: EnemyRobot = null
	for r in w.director.robots():
		if r is EnemyRobot and not (r is RivalRobot):
			listener = r
			break
	var noise_pos := listener.global_position + Vector3(25, 0, 0)
	listener.investigate_timer = 0.0
	var alert_before := w.director.alert
	w.get_tree().call_group("yard", "on_loot_noise", noise_pos, 0.4)
	check(listener.investigate_timer > 0.0, "a loud search (safe) draws a bot 25 m away to investigate")
	check(w.director.alert > alert_before, "loot noise raises the alert level")
	var far_bot: EnemyRobot = null
	for r in w.director.robots():
		if r is EnemyRobot and not (r is RivalRobot) and (r as Node3D).global_position.distance_to(noise_pos) > 80.0:
			far_bot = r
			break
	far_bot.investigate_timer = 0.0
	w.on_loot_noise(noise_pos, 0.05)
	check(far_bot.investigate_timer == 0.0, "a quiet search (bag) doesn't reach a bot 80 m away")

	await _teleport(w, Vector3(float(gate[0]), 0, gz + 15))
	var hunter := w.director.spawn_rival(0, Vector3(float(gate[0]) + 5, 0, gz - 15))
	hunter.process_mode = Node.PROCESS_MODE_DISABLED
	hunter.reveal(30.0)
	hunter._goal_think()
	check(hunter.goal_kind != "stalk", "a revealed rival does not stalk the player into the Outer Yard (goal '%s')" % hunter.goal_kind)

	# Codex findings: rivals loot LootContainers; Red Yard wrecks roll red pockets.
	var box := LootContainer.create("crate", w.map_id, "red", 12345)
	w.add_child(box)
	box.global_position = Vector3(float(gate[0]) - 20, 0, gz - 30)
	var looter := w.director.spawn_rival(1, box.global_position + Vector3(1.5, 0, 0))
	looter.process_mode = Node.PROCESS_MODE_DISABLED
	var before_parts := looter.cargo_parts.size()
	var before_scrap := looter.cargo_scrap
	looter._search(box)
	check(box.is_searched, "a rival pilot can search a Loot container")
	check(looter.cargo_parts.size() > before_parts or looter.cargo_scrap > before_scrap or not box.contents.is_empty(), "rival took the loot (parts %d, scrap %d) or left the rest inside" % [looter.cargo_parts.size(), looter.cargo_scrap])
	looter.queue_free()
	var warden: EnemyRobot = null
	for r in w.director.robots():
		if r is EnemyRobot and String((r as Node).get_meta("zone", "")) == "red" and r.has_meta("boss"):
			warden = r
	check(warden != null and warden.enemy_type == "b_vault_warden", "Vault Warden rolls its own boss table (enemy_type '%s', zone red)" % (warden.enemy_type if warden else "?"))
	var crates_before := 0
	for n in get_tree().get_nodes_in_group("locked_crates"):
		crates_before += 1
	var pocket := WreckPockets.fill(warden, warden.enemy_type, null, w.map_id, "red")
	var has_crate := false
	for d in pocket:
		if String(d.get("kind", "")) == "crate":
			has_crate = true
	check(has_crate, "Red Yard boss pockets include the guaranteed boss crate")
	check(Loot.enemy_table("patrol", "red") != Loot.enemy_table("patrol", "outer"), "Red Yard patrols use a richer pocket table than the Outer Yard")

	var watcher := listener
	watcher.target = hunter
	hunter.queue_free()
	await _frames(2)
	watcher.alert(true)
	watcher._on_damaged("chassis", null)
	check(true, "enemy survives its rival target being freed (no crash)")
	w.queue_free()
	await _frames(5)

	# Maps with one_way false keep the old two-way gates and the gate scan.
	var red_zone := MapDB.zone(MapDB.default_map(), "red")
	red_zone["one_way"] = false
	var w2 := await _new_world()
	_freeze(w2)
	check(w2.red_gates.is_empty(), "one_way false: no shutters are built")
	var g2: Array = (MapDB.zone(w2.map_id, "red")["gates"] as Array)[1]
	await _teleport(w2, Vector3(float(g2[0]), 0, float(g2[1]) - 8))
	check(w2.player_zone == "red" and not w2.committed_red, "one_way false: entering the Red Yard does not commit")
	await _teleport(w2, Vector3(float(g2[0]), 0, float(g2[1]) + 8))
	check(w2.player_zone == "outer" and w2.revealed_timer > 0.0, "one_way false: leaving the Red Yard triggers the gate scan")
	red_zone["one_way"] = true
	w2.queue_free()
	await _frames(5)

	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _uids() -> Array:
	var out: Array = []
	for inst in GameState.inventory:
		out.append(String(inst["uid"]))
	out.sort()
	return out
