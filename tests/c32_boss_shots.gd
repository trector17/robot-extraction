extends Node
## C32 screenshots: the Vault Warden (made by the real EnemyDirector from
## its maps.json entry) with the HUD boss bar mid-fight (an arm shot off ->
## ENRAGED), and the Lockdown Slam telegraph (wind-up glow, red ground
## marker filling under the pilot, HUD callout). Needs a real renderer:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c32_boss_shots.tscn -- --out=/tmp/c32

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var out_dir := "/tmp/c32"
var world: DeployWorld


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _secs(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _grab(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/c32-%s.png" % [out_dir, name])
	print("SHOT c32-%s" % name)


func _warden_entry() -> Dictionary:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/maps.json"))
	var stack: Array = [d]
	while not stack.is_empty():
		var v: Variant = stack.pop_back()
		if v is Dictionary:
			if String((v as Dictionary).get("name", "")) == "Vault Warden" and bool((v as Dictionary).get("boss", false)):
				return v
			for k in v:
				stack.append(v[k])
		elif v is Array:
			stack.append_array(v)
	return {}


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out_dir)
	GameState.save_path = "user://c32_shots_save.json"
	HubState.save_path = "user://c32_shots_hub.json"
	LootVault.save_path = "user://c32_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	world = DeployWorldScript.new()
	add_child(world)
	await _frames(10)
	world.weather.force("clear")
	world.weather.hour = 16.5
	world.weather.day_length_seconds = 1.0e9
	world.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != world.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
			(r as Node3D).visible = false
	for n in world.find_children("*", "", true, false):
		if n.get_script() != null and String(n.get_script().resource_path).find("companion_robot") >= 0:
			(n as Node3D).visible = false
			n.process_mode = Node.PROCESS_MODE_DISABLED
	var p := world.player
	p.health_mult = 100.0
	await _secs(2.0)
	world.hud.boot_t = 0.0  # the slow software renderer stretches the wall-clock boot banner

	var origin := MapDB.v3(MapDB.get_map(world.map_id).get("spawn", [0, 72])) + Vector3(4, 0, -6)
	p.global_position = origin + Vector3(0, 0.3, 0)
	p.velocity = Vector3.ZERO
	p.yaw = 0.0
	p.rotation.y = 0.0
	p.pitch = -0.08
	var entry := _warden_entry()
	print("warden entry: ", entry)
	var boss := world.director._make_enemy("sentinel", entry, "red", origin + Vector3(0, 0, -13))
	boss.global_position = origin + Vector3(0, 0.3, -13)
	boss.look_at(Vector3(origin.x, boss.global_position.y, origin.z), Vector3.UP)
	boss.set_physics_process(false)
	var f := BossFight.of(boss)
	await _secs(0.5)

	# Shot 1: boss bar mid-fight. Damage spread over parts, left arm gone.
	boss.take_hit("chassis", 160.0, "kinetic", p)
	boss.take_hit("legs", 70.0, "kinetic", p)
	boss._destroy_part("weapon_l", "kinetic")  # shot off (no giant damage number in frame)
	boss.take_hit("core", 40.0, "kinetic", p)
	f.phase_flash = 0.0
	await _secs(2.5)
	await _grab("boss-bar")

	# Shot 2: the Lockdown Slam telegraph, marker under the pilot.
	p.pilot_cam.set_drone_view(true)
	p.pitch = -0.35
	await _secs(1.0)
	f.set_physics_process(false)  # hold the wind-up at ~60% for the slow renderer
	f.start_slam(p.global_position)
	f.windup = BossFight.SLAM_WINDUP * 0.4
	f._update_marker()
	await _secs(0.8)
	f._update_marker()
	await _grab("telegraph")

	# Shot 3: the impact.
	f.windup = 0.0
	f._land()
	await _secs(0.15)
	await _grab("slam-impact")
	for s in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(s)
	get_tree().quit(0)
