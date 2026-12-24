extends Node
## Boss fight probe (throwaway diagnostic). Drops the player next to the first
## map boss (the Scrap King on Rustfield), engages it, and reports per-frame
## script time plus render counts for each fight feature, one at a time.
## Run with a software renderer in the cloud (relative numbers only):
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . res://tests/lag_probes/boss.tscn -- --scene=rustfield --hour=21 --secs=3
## Args: --scene=<map_id> --hour=<0-24> --secs=N per case --seed=N
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
var scene_name := "rustfield"
var hour := 21.0
var secs := 3
var rng_seed := 4242
var world: Node3D
var boss: Robot
var pl: PlayerRobot


func _ready() -> void:
	_run.call_deferred()


func _m(m: int) -> float:
	return Performance.get_monitor(m)


## Average per-frame numbers over `n` frames (frame-time via wall clock).
func _sample(label: String, n: int) -> void:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	for i in 6:
		await get_tree().process_frame
	var t0 := Time.get_ticks_usec()
	var ps := 0.0; var phs := 0.0; var dc := 0.0; var prim := 0.0; var obj := 0.0; var cpu := 0.0; var gpu := 0.0
	for i in n:
		await get_tree().process_frame
		ps += _m(Performance.TIME_PROCESS); phs += _m(Performance.TIME_PHYSICS_PROCESS)
		dc += _m(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		prim += _m(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		obj += _m(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp)
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	var wall := (Time.get_ticks_usec() - t0) / 1000.0 / n
	print("%-34s wall %6.1f ms | script %5.2f phys %5.2f | render cpu %5.2f gpu(sw) %6.1f | draws %5.0f objs %5.0f prims %7.0fk" % [
		label, wall, ps / n * 1000.0, phs / n * 1000.0, cpu / n, gpu / n, dc / n, obj / n, prim / n / 1000.0])


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="): scene_name = a.trim_prefix("--scene=")
		elif a.begins_with("--hour="): hour = float(a.trim_prefix("--hour="))
		elif a.begins_with("--secs="): secs = int(a.trim_prefix("--secs="))
		elif a.begins_with("--seed="): rng_seed = int(a.trim_prefix("--seed="))
	DisplayServer.window_set_size(Vector2i(1280, 720))
	GameState.save_path = "user://boss_save.json"
	HubState.save_path = "user://boss_hub.json"
	LootVault.save_path = "user://boss_loot.json"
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
	world.set_meta("seed", rng_seed)
	add_child(world)
	Engine.max_fps = 0
	for i in 60:
		await get_tree().physics_frame
	var dir: EnemyDirector = world.director
	for r in dir.robots():
		if r.has_meta("boss"):
			boss = r
			break
	if boss == null:
		print("no boss on ", scene_name)
		get_tree().quit(1)
		return
	pl = world.player
	world.weather.force("clear")
	world.weather.hour = hour
	print("## boss probe %s boss %s at %s, hour %.1f, quality %s" % [scene_name, boss.display_name, boss.global_position, hour, PostFX.quality()])
	# Stand 22 m south of the boss, facing it.
	pl.global_position = boss.global_position + Vector3(0, 0.5, 22)
	pl.set_meta("spawn_protected", false)
	pl.velocity = Vector3.ZERO
	dir._update_lod(true)
	for i in 40:
		await get_tree().physics_frame
	await _sample("0 idle, boss asleep-ish", secs * 30)
	(boss as EnemyRobot).alert(true)
	for i in 60:
		await get_tree().physics_frame
	var bf := BossFight.of(boss)
	print("boss shield %.0f/%.0f phase %s engaged %s awake %s" % [bf.shield_hp, bf.shield_max, bf.phase, bf.engaged(), not dir.is_asleep(boss)])
	await _sample("1 boss alert, shield up", secs * 30)
	var fl := Flashlight.of(pl)
	if fl != null:
		fl.set_on(true)
		await _sample("2 + flashlight on", secs * 30)
	# slam marker + glow light
	bf.slam_cd = 0.0
	bf.start_slam(pl.global_position)
	await _sample("3 + slam wind-up (marker, light)", 30)
	bf.windup = 0.01
	await get_tree().process_frame
	await _sample("4 slam landed (fx burst)", 20)
	# shield off
	bf._set_shield(0.0)
	await _sample("5 shield off", secs * 30)
	# adds
	bf.spawn_adds(4)
	await _sample("6 + 4 adds spawned", secs * 30)
	bf._armor_phase()
	await _sample("7 armor phase (shield + 2 adds)", secs * 30)
	if fl != null:
		fl.set_on(false)
		await _sample("8 flashlight off again", secs * 30)
	get_tree().quit(0)
