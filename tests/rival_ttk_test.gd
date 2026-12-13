extends Node
## C33 / playtest M-19 (REDYARD-4): Red Yard rivals must not melt to the
## starter rifle. A controlled fight in the real combat engine: a starter
## build (Scrap Rifle in weapon_l) stands 18 m from a freshly linked-in
## rank-1 rival and holds fire at its chassis. The rival stands still and
## does not shoot back, so the number is pure time-to-kill (heat, spread,
## overheat shutdowns and part hp all count). Prints the TTK of every
## trial, then checks the average is well above the old ~5 s.
##
## Also checks the "Jackpot wreck": some rivals carry a higher-tier part
## that ends up in their wreck, under a gold beacon.
##
## Run headless:  godot --headless --path . res://tests/rival_ttk_test.tscn

const MAP := "rustfield"
const DummyScript := preload("res://tests/combat_dummy.gd")
const MIN_AVG_TTK := 5.5    # seconds, standing still; was ~2.2 s here (~5 s in the strafing M-19 playtest)
const TRIAL_CAP := 60.0

var failures: int = 0
var checks: int = 0


class FakeWorld:
	extends Node3D
	var player: Robot
	var world_info: Dictionary = {}
	var logs: Array = []

	func _ready() -> void:
		add_to_group("yard")

	func log_msg(text: String) -> void:
		logs.append(text)

	func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
		pass

	func has_log(sub: String) -> bool:
		for l in logs:
			if String(l).contains(sub):
				return true
		return false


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
	w.world_info = {"spawn_spots": [], "patrol_points": [], "landmarks": [], "crate_spots": [],
		"buildings": [], "container_spots": [], "roads": [], "obstacles": []}
	add_child(w)
	# The real player robot stays far off; the shooter below is a stand-in.
	var pl := PlayerRobot.new()
	pl.name = "Player"
	pl.health_mult = 60.0
	pl.setup(GameState.active_loadout(), "player", false)
	pl.position = Vector3(150, 0.3, 150)
	w.add_child(pl)
	pl.controls_enabled = false
	pl.set_physics_process(false)
	w.player = pl
	return w


func _director(w: FakeWorld, seed_value: int) -> EnemyDirector:
	var d := EnemyDirector.new()
	d.world = w
	d.map_id = MAP
	d.rng = RandomNumberGenerator.new()
	d.rng.seed = seed_value
	d.alert_cfg = EnemyDirector.DEFAULT_ALERT.duplicate(true)
	d.alert_cfg["waves"] = []  # kills raise alert; no reinforcement waves here
	d.rival_cfg = EnemyDirector.DEFAULT_RIVALS.duplicate(true)
	var rc: Variant = MapDB.zone(MAP, "red").get("rivals", null)
	if rc is Dictionary:
		d.rival_cfg.merge(rc, true)
	w.add_child(d)
	d.set_physics_process(false)  # no rosters, no arrivals: only the rivals we spawn
	return d


## One controlled fight. Returns the in-game seconds until the rival died
## (TRIAL_CAP if it survived).
func _ttk(w: FakeWorld, rival: RivalRobot) -> float:
	rival.set_physics_process(false)  # stands still, never fires back
	var shooter: Robot = DummyScript.new()
	shooter.display_name = "Starter"
	shooter.setup(PartDB.starter_loadout, "player", false, {})
	shooter.position = rival.global_position + Vector3(0, 0, 18)
	w.add_child(shooter)
	await _frames(2)
	shooter.look_at(Vector3(rival.global_position.x, shooter.global_position.y, rival.global_position.z))
	var t := 0.0
	while not rival.dead and t < TRIAL_CAP:
		var aim: Vector3 = (rival.pivots["chassis"] as Node3D).global_position
		shooter.fire_weapon("weapon_l", aim)
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	shooter.queue_free()
	return t


func _run() -> void:
	print("== Rival time-to-kill test (C33) ==")
	GameState.save_path = "user://rival_ttk_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	check(PartDB.starter_loadout.get("weapon_l", "") == "scrap_rifle", "starter build fires a Scrap Rifle (%s)" % PartDB.starter_loadout.get("weapon_l", ""))

	var w := _build_world()
	await _frames(2)
	NemesisRun.force_seed = 33
	NemesisRun.attach(w)
	var d := _director(w, 3301)

	# 1. Time-to-kill: roster rivals (the Red Yard path) and map profiles
	var times: Array = []
	var builds: Array = []
	for i in 4:
		var r := d.spawn_rival(-1, Vector3(-60 + 40 * i, 0, -80))
		await _frames(2)
		check(int(NemesisRoster.get_pilot(r.nemesis_id).get("rank", 0)) == 1, "trial %d: fresh roster pilot %s is rank 1" % [i + 1, r.display_name])
		builds.append("%s/%s/%s/%s/%s" % [r.loadout.get("chassis"), r.loadout.get("legs"), r.loadout.get("weapon_l"), r.loadout.get("weapon_r"), r.loadout.get("core")])
		var tier_sum := 0
		for slot in ["chassis", "legs", "core"]:
			tier_sum += int(PartDB.get_part(String(r.loadout.get(slot, ""))).get("tier", 1))
		check(tier_sum >= 6, "trial %d: rank-1 rival frame is above starter tier (%s, tier sum %d)" % [i + 1, builds[-1], tier_sum])
		var t := await _ttk(w, r)
		times.append(t)
		print("      TTK trial %d  %-60s  %5.2f s" % [i + 1, builds[-1], t])
	# Map profile without a roster pilot (old "Magpie" path)
	var prof_w := _build_world()
	await _frames(2)
	var d2 := _director(prof_w, 3302)
	var mag := d2.spawn_rival(1, Vector3(0, 0, -80))
	await _frames(2)
	var mt := await _ttk(prof_w, mag)
	print("      TTK profile %-12s %-48s  %5.2f s" % [mag.display_name, "%s/%s" % [mag.loadout.get("chassis"), mag.loadout.get("legs")], mt])
	times.append(mt)
	var avg := 0.0
	var lo := INF
	for t in times:
		avg += float(t)
		lo = minf(lo, float(t))
	avg /= times.size()
	print("      TTK average %.2f s, fastest %.2f s over %d trials" % [avg, lo, times.size()])
	check(avg >= MIN_AVG_TTK, "starter rifle needs %.1f s on average to drop a rank-1 rival (>= %.0f s)" % [avg, MIN_AVG_TTK])
	check(lo >= 3.0, "no rank-1 rival dies in under 3 s (fastest %.1f s)" % lo)
	check(times.max() < TRIAL_CAP, "every rival still dies to the starter rifle (slowest %.1f s)" % times.max())

	# 2. Jackpot wreck: a rich rival carries a higher-tier part and a beacon
	w.logs.clear()
	var rich := d.spawn_rival(-1, Vector3(0, 0, -20), true)
	await _frames(2)
	check(rich.jackpot, "spawn_rival(..., jackpot=true) makes a Jackpot rival")
	check(rich.jackpot_part != "" and int(PartDB.get_part(rich.jackpot_part).get("tier", 1)) >= 3, "Jackpot rival carries a tier 3+ part (%s)" % rich.jackpot_part)
	check(rich.get_node_or_null("JackpotGlint") != null, "live Jackpot rival shows a gold glint")
	rich.set_physics_process(false)
	rich.take_hit("core", 9999.0, "energy", w.player)
	await _frames(3)
	var ids: Array = []
	for s in rich.salvage:
		ids.append(String(s["id"]))
	check(ids.has(rich.jackpot_part), "Jackpot wreck holds the rich part %s" % [ids])
	check(rich.get_node_or_null("JackpotBeacon") != null, "Jackpot wreck raises a gold beacon")
	check(w.has_log("Jackpot wreck"), "log announces the Jackpot wreck")
	var plain := d.spawn_rival(-1, Vector3(20, 0, -20), false)
	await _frames(2)
	plain.set_physics_process(false)
	plain.take_hit("core", 9999.0, "energy", w.player)
	await _frames(3)
	check(not plain.jackpot and plain.get_node_or_null("JackpotBeacon") == null, "a plain rival's wreck has no beacon")
	var n_logs := 0
	for l in w.logs:
		if String(l).contains("Jackpot wreck"):
			n_logs += 1
	check(n_logs == 1, "only the rich wreck is called a Jackpot (%d)" % n_logs)

	# 3. Jackpot odds come from data and stay a minority
	var chance := float((d.rival_cfg.get("jackpot", {}) as Dictionary).get("chance", 0.0))
	check(chance > 0.0 and chance <= 0.5, "maps.json red.rivals.jackpot.chance is a minority roll (%.2f)" % chance)
	var rolls := 0
	var hits := 0
	for i in 200:
		var probe := RivalRobot.new()
		d._maybe_jackpot(probe, null)
		rolls += 1
		hits += 1 if probe.jackpot else 0
		probe.free()
	check(hits > 0 and hits < rolls / 2, "about %d%% of rivals roll a Jackpot (%d/%d)" % [roundi(chance * 100), hits, rolls])

	# 4. Saved rank-1 pilots from before C33 re-roll their starter-kit build
	var old := {"id": "n_old", "seed": 77, "rank": 1, "trait": "hunter", "stolen": [],
		"build": {"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "scrap_rifle", "weapon_r": "buzz_saw", "core": "battery_core"}}
	NemesisRoster.refresh_build(old)
	check(String(old["build"]["chassis"]) != "light_frame" and int(old.get("build_v", 0)) == NemesisRoster.build_version(), "an old save's rank-1 pilot re-rolls its build (%s)" % old["build"]["chassis"])

	NemesisRun.force_seed = -1
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
