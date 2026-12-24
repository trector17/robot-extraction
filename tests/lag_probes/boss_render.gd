extends Node
## Boss fight render-CPU ablation (throwaway diagnostic). Same setup as
## boss_census.gd (night, boss alert, flashlight on) but prints the renderer's
## own measured CPU time per frame for each slice that is switched off.
## Software renderer only: draw counts are exact, CPU times are relative.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . res://tests/lag_probes/boss_render.tscn -- --scene=rustfield --hour=21 --frames=40
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
var world: Node3D
var frames := 40


func _ready() -> void:
	_run.call_deferred()


func _m(m: int) -> float:
	return Performance.get_monitor(m)


func _sample(label: String) -> void:
	var vp := get_viewport().get_viewport_rid()
	for i in 4:
		await get_tree().process_frame
	var cpu: Array = []
	var dc := 0.0; var pr := 0.0
	for i in frames:
		await get_tree().process_frame
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp))
		dc += _m(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		pr += _m(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	cpu.sort()
	var mean := 0.0
	for i in range(frames / 4, frames * 3 / 4):
		mean += cpu[i]
	mean /= (frames / 2)
	print("%-40s render cpu median-half-mean %6.2f ms | min %5.2f | draws %5.0f prims %6.0fk" % [label, mean, cpu[0], dc / frames, pr / frames / 1000.0])


func _hide_group(label: String, nodes: Array) -> void:
	nodes = nodes.filter(func(x): return is_instance_valid(x))
	for n in nodes:
		n.visible = false
	await _sample("hide " + label + " x%d" % nodes.size())
	for n in nodes:
		if is_instance_valid(n):
			n.visible = true


func _run() -> void:
	var hour := 21.0
	var scene_name := "rustfield"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="): scene_name = a.trim_prefix("--scene=")
		elif a.begins_with("--hour="): hour = float(a.trim_prefix("--hour="))
		elif a.begins_with("--frames="): frames = int(a.trim_prefix("--frames="))
	GameState.save_path = "user://br_save.json"
	HubState.save_path = "user://br_hub.json"
	LootVault.save_path = "user://br_loot.json"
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
	get_viewport().scaling_3d_scale = 0.25
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	for i in 60:
		await get_tree().physics_frame
	var dir: EnemyDirector = world.director
	var boss: Robot = null
	for r in dir.robots():
		if r.has_meta("boss"):
			boss = r
			break
	var pl: PlayerRobot = world.player
	world.weather.force("clear")
	world.weather.hour = hour
	pl.global_position = boss.global_position + Vector3(0, 0.5, 22)
	pl.set_meta("spawn_protected", false)
	dir._update_lod(true)
	(boss as EnemyRobot).alert(true)
	for i in 60:
		await get_tree().physics_frame
	var fl := Flashlight.of(pl)
	if fl != null:
		fl.set_on(true)
	await _sample("BASELINE")
	await _sample("BASELINE again")
	var suns: Array = world.find_children("*", "DirectionalLight3D", true, false)
	for s in suns:
		s.shadow_enabled = false
	await _sample("sun shadow off")
	for s in suns:
		s.shadow_enabled = true
	var omnis: Array = world.find_children("*", "OmniLight3D", true, false)
	await _hide_group("omni lights", omnis)
	var env: Environment = null
	for we in world.find_children("*", "WorldEnvironment", true, false):
		env = (we as WorldEnvironment).environment
	if env != null:
		var g := env.glow_enabled
		env.glow_enabled = false
		await _sample("glow off")
		env.glow_enabled = g
		var f := env.fog_enabled
		env.fog_enabled = false
		await _sample("fog off")
		env.fog_enabled = f
	var enemies: Array = []
	var drones: Array = []
	var containers: Array = []
	var other: Array = []
	for k in world.get_children():
		var sc = k.get_script()
		var path := String(sc.resource_path).get_file() if sc else ""
		if path == "enemy_robot.gd": enemies.append(k)
		elif path == "enemy_drone.gd": drones.append(k)
		elif path == "loot_container.gd": containers.append(k)
		elif k.name == "WorldGen": other.append(k)
	await _hide_group("enemy robots", enemies)
	await _hide_group("drones", drones)
	await _hide_group("loot containers", containers)
	await _hide_group("WorldGen terrain/buildings", other)
	await _hide_group("boss", [boss])
	await _sample("BASELINE end")
	get_tree().quit(0)
