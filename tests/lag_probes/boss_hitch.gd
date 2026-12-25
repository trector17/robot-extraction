extends Node
## Boss fight hitch probe (throwaway diagnostic, headless). Times the one-off
## events of a boss fight (slam wind-up and landing, adds, reinforcement wave,
## shield events) as the longest single call and the longest frame they cause.
##   godot --headless --path . res://tests/lag_probes/boss_hitch.tscn -- --scene=rustfield
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
var world: Node3D


func _ready() -> void:
	_run.call_deferred()


func _frame_after(label: String, call_us: int) -> void:
	var t0 := Time.get_ticks_usec()
	await get_tree().process_frame
	var f1 := (Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()
	await get_tree().physics_frame
	await get_tree().process_frame
	var f2 := (Time.get_ticks_usec() - t0) / 1000.0
	print("%-34s call %7.2f ms | next frame %7.2f ms | following %7.2f ms" % [label, call_us / 1000.0, f1, f2])


func _run() -> void:
	var scene_name := "rustfield"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="): scene_name = a.trim_prefix("--scene=")
	GameState.save_path = "user://bh_save.json"
	HubState.save_path = "user://bh_hub.json"
	LootVault.save_path = "user://bh_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game()
	HubState.profile["created"] = true
	if ResourceLoader.exists("res://scripts/missions/missions.gd"):
		var M = load("res://scripts/missions/missions.gd")
		for mid in MapDB.map_ids(): (M.state()["codes"] as Array).append(mid)
	GameState.extracts = 99
	DevHooks.active = true
	DevHooks.values["damage.god_mode"] = true
	GameState.deploy_map = scene_name
	GameState.deploying_junk = false
	world = DeployWorldScript.new()
	world.set_meta("seed", 4242)
	add_child(world)
	Engine.max_fps = 0
	for i in 60:
		await get_tree().physics_frame
	var dir: EnemyDirector = world.director
	var boss: Robot = null
	for r in dir.robots():
		if r.has_meta("boss"):
			boss = r
			break
	var pl: PlayerRobot = world.player
	pl.global_position = boss.global_position + Vector3(0, 0.5, 22)
	pl.set_meta("spawn_protected", false)
	dir._update_lod(true)
	(boss as EnemyRobot).alert(true)
	for i in 90:
		await get_tree().physics_frame
	var bf := BossFight.of(boss)
	print("## hitch probe %s boss at %s" % [scene_name, boss.global_position])
	for round in 2:
		print("-- round %d%s" % [round + 1, " (second time: caches warm)" if round == 1 else " (first time)"])
		var t := Time.get_ticks_usec()
		bf.slam_cd = 0.0
		bf.start_slam(pl.global_position)
		await _frame_after("slam wind-up start", Time.get_ticks_usec() - t)
		t = Time.get_ticks_usec()
		bf.windup = 0.001
		bf._land()
		await _frame_after("slam land (impact fx)", Time.get_ticks_usec() - t)
		bf._cancel_slam()
		t = Time.get_ticks_usec()
		bf.spawn_adds(4)
		await _frame_after("spawn 4 boss adds", Time.get_ticks_usec() - t)
		t = Time.get_ticks_usec()
		bf._armor_phase()
		await _frame_after("armor phase (shield + 2 adds)", Time.get_ticks_usec() - t)
		t = Time.get_ticks_usec()
		dir._spawn_wave(0, {"threshold": 50, "count": 3, "types": ["patrol", "scav", "drone"]})
		await _frame_after("reinforcement wave of 3", Time.get_ticks_usec() - t)
		t = Time.get_ticks_usec()
		bf._break_shield()
		await _frame_after("shield break", Time.get_ticks_usec() - t)
	get_tree().quit(0)
