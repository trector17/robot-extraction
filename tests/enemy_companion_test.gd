extends Node
## Enemy companion drones + hardened bosses (Tyler 12/18: "allow other
## enemies to also have companion bots with gadgets", "Bosses are too
## easy"). EnemyDrone, BossFight.harden, EnemyScaling.
##
## Run headless:  godot --headless --path . res://tests/enemy_companion_test.tscn


class YardStub extends Node3D:
	var player: Robot
	var run_over: bool = false
	var logs: Array = []

	func _ready() -> void:
		add_to_group("yard")

	func log_msg(text: String) -> void:
		logs.append(text)

	func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
		pass

	func add_alert(_amount: float, _reason: String = "") -> void:
		pass


## Stand-in director: records boss adds.
class DirectorStub extends Node:
	var adds: Array = []

	func _enter_tree() -> void:
		add_to_group("enemy_director")

	func spawn_add(type_id: String, zone_id: String, pos: Vector3, _boss_name: String = "") -> EnemyRobot:
		var t: Dictionary = PartDB.enemy_types[type_id]
		var e := EnemyRobot.new()
		e.set_meta(EnemyScaling.META_CLASS, "grunt")
		e.set_meta("zone", zone_id)
		e.setup(t["loadout"], "enemy", false)
		e.position = pos
		get_parent().add_child(e)
		e.set_physics_process(false)
		adds.append(e)
		return e


var failures: int = 0
var checks: int = 0
var arena: YardStub
var player: PlayerRobot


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


func _run() -> void:
	print("== Enemy companion test ==")
	GameState.save_path = "user://enemy_companion_test_save.json"
	HubState.save_path = "user://enemy_companion_test_hub.json"
	LootVault.save_path = "user://enemy_companion_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	await _test_deploy_rules()
	await _test_gadgets()
	await _test_drone_death()
	await _test_hardened_boss()
	await _test_wreck_keeps_gear()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _make_arena() -> void:
	if arena:
		arena.queue_free()
		await _frames(3)
	arena = YardStub.new()
	add_child(arena)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(300, 1, 300)
	cs.shape = bs
	sb.add_child(cs)
	sb.position = Vector3(0, -0.5, 0)
	arena.add_child(sb)
	player = PlayerRobot.new()
	player.health_mult = 10.0
	player.setup(PartDB.starter_loadout, "player")
	player.position = Vector3(0, 0.3, 0)
	arena.add_child(player)
	player.controls_enabled = false
	arena.player = player
	await _frames(4)


func _enemy(pos: Vector3, cls: String, type_id: String = "patrol", zone: String = "red") -> EnemyRobot:
	var t: Dictionary = PartDB.enemy_types[type_id]
	var e := EnemyRobot.new()
	e.display_name = "Test %s" % type_id
	e.set_meta(EnemyScaling.META_CLASS, cls)
	e.set_meta("zone", zone)
	if cls == "boss":
		e.set_meta("boss", true)
	e.setup(t["loadout"], "enemy", false)
	e.position = Vector3(pos.x, 0.3, pos.z)
	arena.add_child(e)
	e.target = player
	e.player_target = player
	return e


func _hurt(r: Robot, frac: float) -> void:
	for s in r.parts:
		r.parts[s]["hp"] = float(r.parts[s]["max_hp"]) * frac


func _test_deploy_rules() -> void:
	await _make_arena()
	var c := EnemyScaling.section("companions")
	check(not c.is_empty(), "companions config loads")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var boss := _enemy(Vector3(0, 0, -20), "boss", "sentinel")
	var ds := EnemyDrone.maybe_deploy(boss, "sentinel", "red", rng)
	check(ds.size() == int(c.get("boss_count", 2)), "every boss deploys %d drones" % int(c.get("boss_count", 2)))
	check(ds.size() < 2 or (ds[0] as EnemyDrone).gadget != (ds[1] as EnemyDrone).gadget, "a boss's drones carry different gadgets")
	check(EnemyDrone.drones_of(boss).size() == ds.size(), "the leader knows its drones")
	var elites := 0
	var grunts_red := 0
	var grunts_outer := 0
	for i in 40:
		var el := _enemy(Vector3(30 + i, 0, 30), "elite", "sentinel", "outer")
		elites += EnemyDrone.maybe_deploy(el, "sentinel", "outer", rng).size()
		var gr := _enemy(Vector3(-30 - i, 0, 30), "grunt", "patrol", "red")
		grunts_red += EnemyDrone.maybe_deploy(gr, "patrol", "red", rng).size()
		var go := _enemy(Vector3(-30 - i, 0, -30), "grunt", "patrol", "outer")
		grunts_outer += EnemyDrone.maybe_deploy(go, "patrol", "outer", rng).size()
	check(elites > 8 and elites < 32, "about half the elites bring a drone (%d / 40)" % elites)
	check(grunts_red > 0 and grunts_red < 20, "some Red Yard patrols bring a drone (%d / 40)" % grunts_red)
	check(grunts_outer == 0, "Outer Yard grunts never do")
	var d := ds[0] as EnemyDrone
	check(d.team == "enemy" and d.is_in_group(EnemyDrone.ENEMY_GROUP) and not d.is_in_group("enemies"), "drones are on the enemy team, outside the 'enemies' group")
	check(d.visual_root.scale.x < 1.0, "drones are companion-sized")
	check(boss.exclude_rids.has(d.get_rid()) and d.exclude_rids.has(boss.get_rid()), "drone and leader never block each other's shots")


func _test_gadgets() -> void:
	await _make_arena()
	var e := _enemy(Vector3(0, 0, -10), "elite", "sentinel")
	e.alert(false)
	await _frames(2)
	# shield bubble: hurt leader -> Bulwark dome on the leader
	var d := EnemyDrone.deploy(e, "shield_bubble")
	d.target = player
	check(not d.use_gadget(), "shield drone waits while its leader is healthy")
	_hurt(e, 0.6)
	check(d.use_gadget(), "shield drone throws a dome over its hurt leader")
	var a := CoreAbility.of(e)
	check(a != null and a.is_active("bulwark") and e.has_meta(CoreAbility.META_SHIELD), "the leader's Bulwark dome is up")
	# repair pulse
	var d2 := EnemyDrone.deploy(e, "repair_pulse")
	d2.target = player
	_hurt(e, 0.5)
	var hp0 := AbilityAI.hp_ratio(e)
	check(d2.use_gadget(), "mender drone drops a repair ring")
	await _frames(40)
	check(AbilityAI.hp_ratio(e) > hp0, "the repair ring heals the leader (%.2f -> %.2f)" % [hp0, AbilityAI.hp_ratio(e)])
	# smoke
	var d3 := EnemyDrone.deploy(e, "smoke")
	d3.target = player
	_hurt(e, 0.3)
	check(d3.use_gadget() and not get_tree().get_nodes_in_group("gadget_smoke").is_empty() or arena.find_child("*Smoke*", true, false) != null, "smoke drone covers a badly hurt leader")
	# stun mine between leader and player
	var d4 := EnemyDrone.deploy(e, "stun_mine")
	d4.target = player
	d4.global_position = Vector3(0, 0.3, -5)
	check(d4.use_gadget(), "mine drone places a stun mine")
	var mines := get_tree().get_nodes_in_group("gadget_mines")
	check(mines.size() == 1 and (mines[0] as Node).has_meta("stun_mine"), "the mine is a stun mine owned by the enemy team")
	var m := mines[0] as Node3D
	m.global_position = player.global_position
	await _frames(int(GadgetDB.param("clamp_mine", "arm_time", 1.2) * 60.0) + 20)
	check(GadgetEffects.is_stunned(player) or player.stagger_timer > 0.0, "stepping on it stuns the pilot")
	# sentry
	var d5 := EnemyDrone.deploy(e, "sentry")
	d5.target = player
	d5.global_position = Vector3(0, 0.3, -8)
	check(d5.use_gadget(), "sentry drone deploys a turret")
	var pods := get_tree().get_nodes_in_group("gadget_sentries") if not get_tree().get_nodes_in_group("gadget_sentries").is_empty() else arena.find_children("SentryPod*", "", true, false)
	check(not pods.is_empty() and String((pods[0] as Node).get("owner_team")) == "enemy", "the turret fights for the enemy team")


func _test_drone_death() -> void:
	await _make_arena()
	var e := _enemy(Vector3(0, 0, -10), "elite", "sentinel")
	var d := EnemyDrone.deploy(e, "shield_bubble")
	await _frames(2)
	for i in 60:
		if d.dead:
			break
		d.take_hit("chassis", 40.0, "kinetic", player)
	check(d.dead, "drones are killable")
	var sr: Array = EnemyScaling.section("companions").get("scrap", [6, 14])
	check(d.salvage.is_empty() and d.salvage_scrap >= int(sr[0]) and d.salvage_scrap <= int(sr[1]) * 2, "a drone wreck holds a little scrap and no parts (%d scrap)" % d.salvage_scrap)
	check(d.is_in_group("wrecks"), "its wreck can be stripped for that scrap")


func _test_hardened_boss() -> void:
	await _make_arena()
	var dir := DirectorStub.new()
	arena.add_child(dir)
	var e := _enemy(Vector3(0, 0, -12), "boss", "sentinel")
	e.set_physics_process(false)
	var f := BossFight.attach(e, "")
	await _frames(3)
	var cfg := EnemyScaling.section("boss")
	check(f.hardened and f.has_signature(), "a scaled boss is hardened and gets the Lockdown Slam by default")
	check(f.shield_hp > 0.0 and e.has_meta("boss_shield"), "it starts behind an energy shield (%.0f)" % f.shield_hp)
	var hp0 := AbilityAI.hp_ratio(e)
	e.take_hit("chassis", 40.0, "kinetic", player)
	check(is_equal_approx(AbilityAI.hp_ratio(e), hp0), "the shield soaks hits before the plating")
	var guard := 0
	while f.shield_hp > 0.0 and guard < 400:
		e.take_hit("chassis", 30.0, "kinetic", player)
		guard += 1
	check(f.shield_hp <= 0.0 and f.shield_breaks == 1 and e.stagger_timer > 0.0, "breaking the shield staggers the boss")
	e.take_hit("chassis", 30.0, "kinetic", player)
	check(AbilityAI.hp_ratio(e) < hp0, "with the shield down the plating takes damage")
	# Armor phase: drop it under the first threshold.
	var th: Array = cfg.get("armor_phases", [0.66])
	var mx := 0.0
	for s in e.parts:
		mx += float(e.parts[s]["max_hp"])
	for s in e.parts:
		e.parts[s]["hp"] = float(e.parts[s]["max_hp"]) * (float(th[0]) - 0.02)
	e.take_hit("legs", 1.0, "kinetic", player)
	check(f.armor_phase == 1 and f.shield_hp > 0.0, "crossing an armor threshold re-shields the boss")
	check(dir.adds.size() == int(cfg.get("adds_per_phase", 2)), "and calls in %d adds" % dir.adds.size())
	# Enrage
	for s in e.parts:
		e.parts[s]["hp"] = float(e.parts[s]["max_hp"]) * (float(cfg.get("enrage_below", 0.35)) - 0.05)
	f._set_shield(0.0)
	var dm0 := e.damage_mult
	e.take_hit("legs", 1.0, "kinetic", player)
	check(f.phases_seen.has("enraged") and e.damage_mult > dm0, "below %.0f%% HP it enrages and hits harder" % (100.0 * float(cfg.get("enrage_below", 0.35))))
	check(f.adds_spawned <= int(cfg.get("adds_max_alive", 4)), "adds stay capped")
	# Enraged slams chain a quick follow-up.
	player.global_position = Vector3(0, 0.3, -2)
	f.start_slam(player.global_position)
	await _frames(int(BossFight.SLAM_WINDUP * 60.0) + 6)
	check(f.slams == 1 and f.winding_up() and f.windup_total < BossFight.SLAM_WINDUP, "an enraged boss chains a quicker second slam")
	await _frames(int(float(cfg.get("double_slam_windup", 0.75)) * 60.0) + 6)
	check(f.slams == 2 and not f.winding_up(), "the follow-up lands, then the chain stops")


func _test_wreck_keeps_gear() -> void:
	await _make_arena()
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var t: Dictionary = PartDB.enemy_types["patrol"]
	var g := EnemyScaling.gear(t["loadout"], 4, "boss", rng)
	var e := EnemyRobot.new()
	e.setup(g["loadout"], "enemy", false, g["instances"])
	e.position = Vector3(0, 0.3, -6)
	arena.add_child(e)
	await _frames(2)
	var stars_in := 0
	for s in g["instances"]:
		stars_in += int(g["instances"][s].get("stars", 0))
	check(stars_in > 0, "boss-class gear has fusion stars")
	var base := PartDB.get_part(String(g["loadout"]["chassis"]))
	check(float(e.parts["chassis"]["max_hp"]) > float(base.get("health", 0)), "the stars raise the bot's real part HP (%.0f > %.0f)" % [float(e.parts["chassis"]["max_hp"]), float(base.get("health", 0))])
	e.die()
	var kept := 0
	for entry in e.salvage:
		var inst: Dictionary = entry.get("instance", {})
		kept += int(inst.get("stars", 0))
	check(kept > 0, "parts stripped from its wreck keep their stars")
