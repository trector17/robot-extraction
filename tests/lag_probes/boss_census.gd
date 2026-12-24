extends Node
## Boss fight draw-call census (throwaway diagnostic). Stands the player next
## to the first map boss at night with the flashlight on, then hides one slice
## of the scene at a time and prints how many draw calls / objects / triangles
## the slice cost. Counts are exact on any renderer.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . res://tests/lag_probes/boss_census.tscn -- --scene=rustfield --hour=21
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
var world: Node3D
var base := Vector3.ZERO


func _ready() -> void:
	_run.call_deferred()


func _m(m: int) -> float:
	return Performance.get_monitor(m)


func _counts() -> Vector3:
	for i in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return Vector3(_m(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), _m(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), _m(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))


func _row(label: String, v: Vector3) -> void:
	print("%-44s draws %5.0f (%+5.0f)  objs %5.0f (%+5.0f)  prims %7.0fk (%+7.0fk)" % [label, v.x, v.x - base.x, v.y, v.y - base.y, v.z / 1000.0, (v.z - base.z) / 1000.0])


func _run() -> void:
	var hour := 21.0
	var scene_name := "rustfield"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="): scene_name = a.trim_prefix("--scene=")
		elif a.begins_with("--hour="): hour = float(a.trim_prefix("--hour="))
	DisplayServer.window_set_size(Vector2i(640, 360))
	GameState.save_path = "user://bc_save.json"
	HubState.save_path = "user://bc_hub.json"
	LootVault.save_path = "user://bc_loot.json"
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
	get_viewport().scaling_3d_scale = 0.25  # counts do not depend on resolution; keep the software renderer quick
	print("world children: ", world.get_child_count())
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
	base = Vector3.ZERO
	base = await _counts()
	_row("BASELINE (night, boss alert, flashlight)", base)
	# top-level children, grouped by node name without trailing digits/underscores
	var groups := {}
	for k in world.get_children():
		if not (k is Node3D):
			continue
		var nm := String(k.name)
		var key := nm.rstrip("0123456789_@")
		while key.length() > 0 and key[key.length() - 1] == "@":
			key = key.substr(0, key.length() - 1)
		var sc = k.get_script()
		key += " [%s]" % (String(sc.resource_path).get_file() if sc else k.get_class())
		if not groups.has(key):
			groups[key] = []
		groups[key].append(k)
	print("-- %d top-level groups" % groups.size())
	var rows: Array = []
	for key in groups:
		var arr: Array = groups[key]
		arr = arr.filter(func(x): return is_instance_valid(x))
		for k in arr:
			(k as Node3D).visible = false
		var c := await _counts()
		for k in arr:
			if is_instance_valid(k):
				(k as Node3D).visible = true
		var drop := base - c
		rows.append([drop, "%s x%d" % [key, arr.size()]])
	rows.sort_custom(func(a, b): return a[0].x > b[0].x)
	print("-- hiding each group (draws saved):")
	for r in rows:
		var d: Vector3 = r[0]
		if d.x >= 1.0 or d.z >= 100.0:
			print("  %-60s -%4.0f draws  -%4.0f objs  -%6.0fk prims" % [r[1], d.x, d.y, d.z / 1000.0])
	# robots by group
	var robs := get_tree().get_nodes_in_group("robots")
	var near := 0
	for r in robs:
		if (r as Node3D).global_position.distance_to(pl.global_position) < 60.0:
			near += 1
	print("robots total %d, within 60 m of player %d" % [robs.size(), near])
	for r in [boss, pl]:
		var was: bool = (r as Node3D).visible
		(r as Node3D).visible = false
		var c := await _counts()
		(r as Node3D).visible = was
		_row("hide " + String(r.name), c)
	# fx toggles
	var lights: Array = world.find_children("*", "Light3D", true, false)
	var sh: Array = []
	for l in lights:
		sh.append(l.shadow_enabled)
		l.shadow_enabled = false
	_row("all light shadows off (%d lights)" % lights.size(), await _counts())
	for i in lights.size():
		lights[i].shadow_enabled = sh[i]
	var suns: Array = world.find_children("*", "DirectionalLight3D", true, false)
	for s in suns:
		print("sun/moon: ", s.name, " visible ", s.visible, " shadow ", s.shadow_enabled, " mode ", s.directional_shadow_mode, " max dist ", s.directional_shadow_max_distance)
	for s in suns:
		s.visible = false
	_row("directional lights off", await _counts())
	for s in suns:
		s.visible = true
	var lcount := {}
	for l in lights:
		var key := "%s shadow=%s visible=%s" % [l.get_class(), l.shadow_enabled, l.is_visible_in_tree()]
		lcount[key] = int(lcount.get(key, 0)) + 1
	print("lights: ", lcount)
	get_tree().quit(0)
