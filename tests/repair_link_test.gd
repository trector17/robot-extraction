extends Node
## Repair Link stations (Tyler 12/17): placement on walkable open ground for
## every map, minimap markers, linking in by holding E, healing the most
## damaged parts, leaving the ring / taking a hit breaks the link, noise
## raises the alert, cooldown and charges run out, destroyed parts stay
## destroyed.
## Run headless:  godot --headless --path . res://tests/repair_link_test.tscn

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
	w.events.auto_schedule = false
	return w


func _freeze(w: DeployWorld) -> void:
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for i in w.director.wave_armed.size():
		w.director.wave_armed[i] = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED


func _stations() -> Array:
	return get_tree().get_nodes_in_group(RepairLink.GROUP)


func _hurt(w: DeployWorld, frac: float) -> void:
	for slot in w.player.parts:
		var p: Dictionary = w.player.parts[slot]
		if not bool(p["destroyed"]):
			p["hp"] = float(p["max_hp"]) * frac


func _hp_total(w: DeployWorld) -> float:
	var t := 0.0
	for slot in w.player.parts:
		t += float(w.player.parts[slot]["hp"])
	return t


func _place_player(w: DeployWorld, pos: Vector3) -> void:
	if w.zone_of(pos) != "red":
		w.committed_red = false
	w.player.global_position = pos + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)


func _run() -> void:
	print("== Repair Link test ==")
	GameState.save_path = "user://repair_link_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	HubState.save_path = "user://repair_link_test_hub.json"
	HubState.new_game()
	LootVault.save_path = "user://repair_link_test_loot.json"
	LootVault.new_game()

	_test_data()
	for map_id in MapDB.map_ids():
		_test_plan(String(map_id))
	await _test_world()

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_data() -> void:
	var cfg := RepairLink.config()
	check(not cfg.is_empty(), "data/repair_links.json loads")
	check(int((cfg.get("per_zone", {}) as Dictionary).get("outer", 0)) >= 2, "a few stations in the Outer Yard")
	check(int((cfg.get("per_zone", {}) as Dictionary).get("red", 0)) >= 1, "at least one in the Red Yard (it's one-way)")
	check(float(cfg.get("cooldown_seconds", 0)) > 0.0, "stations recharge between uses")


## Placement on several seeds of each map, using a real WorldGen world.
func _test_plan(map_id: String) -> void:
	var holder := Node3D.new()
	add_child(holder)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var wi := WorldGen.build(holder, map_id, rng, [])
	var want := 0
	for z in (RepairLink.config().get("per_zone", {}) as Dictionary):
		want += int(RepairLink.config()["per_zone"][z])
	for seed in [1, 77, 9001]:
		var plan := RepairLinks.plan(wi, map_id, seed)
		check(plan.size() == want, "%s seed %d: %d/%d stations placed" % [map_id, seed, plan.size(), want])
		var all_ok := true
		var zones_ok := true
		var spaced := true
		var clear := true
		var spawn := MapDB.v3(MapDB.get_map(map_id).get("spawn", [0, 72]))
		for i in plan.size():
			var p: Vector3 = plan[i]["pos"]
			if not WorldGen.is_walkable(wi, p) or not RepairLinks.is_site_ok(wi, p):
				all_ok = false
			if MapDB.zone_at(map_id, p) != String(plan[i]["zone"]):
				zones_ok = false
			if p.distance_to(spawn) < 40.0:
				clear = false
			for e in MapDB.extracts(map_id):
				if p.distance_to(MapDB.v3(e["pos"])) < 20.0:
					clear = false
			for j in range(i + 1, plan.size()):
				if p.distance_to(plan[j]["pos"]) < 20.0:
					spaced = false
		check(all_ok, "%s seed %d: every station on walkable open ground" % [map_id, seed])
		check(zones_ok, "%s seed %d: stations sit in the zone they were planned for" % [map_id, seed])
		check(spaced, "%s seed %d: stations spread out" % [map_id, seed])
		check(clear, "%s seed %d: stations clear of the drop point and extracts" % [map_id, seed])
	var again := RepairLinks.plan(wi, map_id, 77)
	check(str(again) == str(RepairLinks.plan(wi, map_id, 77)), "%s: placement is deterministic per seed" % map_id)
	holder.queue_free()


func _test_world() -> void:
	var w := await _new_world()
	_freeze(w)
	var sts := _stations()
	check(sts.size() >= 3, "raid spawns Repair Link stations (%d)" % sts.size())
	var marks := w.events.markers(true).filter(func(m: Dictionary) -> bool: return m.get("kind", "") == "repair")
	check(marks.size() == sts.size(), "every station has a map marker")
	var corner := w.events.markers(false).filter(func(m: Dictionary) -> bool: return m.get("kind", "") == "repair")
	check(corner.size() == sts.size(), "stations show on the corner minimap too")
	var st: RepairLink = null
	for s in sts:
		if (s as RepairLink).zone == "outer":
			st = s
			break
	check(st != null, "an Outer Yard station exists")
	if st == null:
		w.queue_free()
		return
	for p in w.player.parts:
		w.player.parts[p]["max_hp"] = 400.0
	# Full health: nothing to repair, can't link.
	for p in w.player.parts:
		w.player.parts[p]["hp"] = 400.0
	await _place_player(w, st.global_position + Vector3(0, 0, 2.0))
	check(not st.ev_can_interact(w.player), "can't link in with nothing to repair")
	check(st.ev_prompt(0.0).contains("no damage"), "prompt says there's nothing to repair")

	# Damaged: hold E to link in.
	_hurt(w, 0.3)
	var hp0 := _hp_total(w)
	var alert0 := w.director.alert
	check(st.ev_can_interact(w.player), "damaged pilot can link in")
	check(w.events.interact.nearest() == st, "E targets the station")
	Input.action_press("interact")
	await _secs(st.ev_hold_time() + 0.4)
	Input.action_release("interact")
	await _frames(2)
	check(st.linked == w.player, "holding E links in")
	check(st.uses_left == st.max_uses - 1, "linking in spends a charge")
	check(w.director.alert > alert0, "linking in is loud (zone alert rises)")
	await _secs(2.0)
	var hp1 := _hp_total(w)
	check(hp1 > hp0 + 20.0, "station repairs over time (+%d HP)" % roundi(hp1 - hp0))
	check(hp1 < hp0 + st.heal_rate() * 3.5, "repair is slow, not instant")
	check(st.ev_prompt(0.0).begins_with("Repairing"), "prompt shows repair in progress")
	# Leave the ring: link breaks.
	await _place_player(w, st.global_position + Vector3(st.tether_range() + 3.0, 0, 0))
	await _frames(2)
	check(st.linked == null and st.last_end_reason == "left", "walking out of the ring breaks the link")
	check(st.state() == "recharging", "station recharges after a use")
	await _place_player(w, st.global_position + Vector3(0, 0, 2.0))
	check(not st.ev_can_interact(w.player), "can't link while recharging")
	check(st.ev_prompt(0.0).contains("recharging"), "prompt shows the recharge timer")

	# Second charge: a hit breaks the link.
	st.cooldown = 0.01
	await _frames(3)
	check(st.state() == "ready", "station ready again after the cooldown")
	# Destroy one part; the station must not rebuild it.
	var dslot := ""
	for slot in w.player.parts:
		if slot != "chassis" and slot != "legs":
			dslot = slot
			break
	if dslot != "":
		w.player.parts[dslot]["destroyed"] = true
		w.player.parts[dslot]["hp"] = 0.0
	check(st.start_link(w.player), "second charge links in")
	await _secs(0.5)
	w.player.damaged.emit("chassis", null)
	await _frames(3)
	check(st.linked == null and st.last_end_reason == "hit", "taking a hit breaks the link")
	check(st.uses_left == 0 and st.state() == "drained", "station drained after its charges")
	check(not st.ev_can_interact(w.player), "drained station can't be used")
	var mk := RepairLinks.markers(get_tree()).filter(func(m: Dictionary) -> bool: return m["pos"] == Vector2(st.global_position.x, st.global_position.z))
	check(mk.size() == 1 and String(mk[0]["label"]).contains("drained"), "map marker shows the station is drained")
	if dslot != "":
		check(bool(w.player.parts[dslot]["destroyed"]) and float(w.player.parts[dslot]["hp"]) == 0.0, "destroyed parts are not rebuilt")

	# A full charge ends on its own once the pool is spent.
	var st2: RepairLink = null
	for s in sts:
		if s != st:
			st2 = s
			break
	if st2:
		_hurt(w, 0.05)
		await _place_player(w, st2.global_position + Vector3(0, 0, 2.0))
		check(st2.start_link(w.player), "another station links in")
		st2.pool_left = 15.0
		await _secs(1.2)
		check(st2.linked == null and st2.last_end_reason == "done", "link ends when the charge's heal pool is spent")
		check(absf(st2.healed - 15.0) < 0.5, "heals exactly its pool (%.1f)" % st2.healed)
	w.queue_free()
	await _frames(3)
