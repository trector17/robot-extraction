extends Node
## C53 screenshots: a scavenger bot, a Red Yard rival, a nemesis and a
## friendly bot lined up ~50 m from the pilot, by day and at night, before
## (FactionMarks off) and after; plus a close look at the shape cues.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c53_faction_shots.tscn -- --dir=/tmp/c53

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const EnemyRobotScript := preload("res://scripts/robot/enemy_robot.gd")
const RivalRobotScript := preload("res://scripts/deploy/rival_robot.gd")

var w: DeployWorld
var dir := "/tmp/c53"
var bots: Array[Robot] = []
var turn := 0.35
var probe := false


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := dir.path_join("c53-%s.png" % name)
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func _freeze(r: Node) -> void:
	for n in [r] + r.get_children():
		(n as Node).set_process(false)
		(n as Node).set_physics_process(false)


func _spawn(r: Robot, lo: Dictionary, team: String) -> Robot:
	r.setup(lo, team, false, {})
	w.add_child(r)
	_freeze(r)
	if r.get("name_tag"):
		(r.get("name_tag") as Node3D).visible = false   # judge the bodies, not the tags
	bots.append(r)
	return r


## Lines the bots up `dist` m in front of the pilot, facing him.
func _line_up(dist: float, spacing: float, shift: float = 0.0) -> void:
	var p := w.player
	var fwd := -p.camera.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	for i in bots.size():
		var r := bots[i]
		var pos := p.global_position + fwd * dist + right * ((float(i) - (bots.size() - 1) * 0.5) * spacing + shift)
		r.global_position = Vector3(pos.x, p.global_position.y, pos.z)
		r.look_at(Vector3(p.global_position.x, r.global_position.y, p.global_position.z), Vector3.UP)
		r.rotate_y(PI)
	p.pitch = -0.02


func _rebuild() -> void:
	for r in bots:
		r.refit(r.loadout.duplicate(), {})
		_freeze(r)


func _time(hour: float, pattern: String) -> void:
	w.weather.force(pattern)
	w.weather.hour = hour
	await _frames(12)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		elif a.begins_with("--turn="):
			turn = float(a.trim_prefix("--turn="))
		elif a == "--probe":
			probe = true
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c53_shots_save.json"
	HubState.save_path = "user://c53_shots_hub.json"
	LootVault.save_path = "user://c53_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	NemesisRoster.reset()
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
			(r as Node3D).visible = false
	w.hud.visible = false
	w.player.controls_enabled = false

	w.player.yaw += turn
	w.player.rotation.y = w.player.yaw
	await _frames(4)
	if probe:
		FactionMarks.enabled = true
		_spawn(EnemyRobotScript.new(), GameState.active_loadout().duplicate(), "enemy")
		bots[0].visible = false
		for k in 6:
			w.player.yaw += 0.5
			w.player.rotation.y = w.player.yaw
			await _frames(6)
			await _save("probe-%d" % k)
		get_tree().quit()
		return
	FactionMarks.enabled = false
	var lo: Dictionary = GameState.active_loadout().duplicate()
	var scav_lo: Dictionary = (PartDB.enemy_types[PartDB.enemy_types.keys()[0]] as Dictionary)["loadout"]
	_spawn(EnemyRobotScript.new(), scav_lo, "enemy")
	_spawn(RivalRobotScript.new(), lo, "rival_1")
	var nem := NemesisRoster.new_pilot("hunter")
	nem["color"] = [0.95, 0.85, 0.25]
	var nr: Robot = RivalRobotScript.new()
	nr.set_meta("nemesis_id", String(nem["id"]))
	_spawn(nr, lo, "rival_2")
	_spawn(EnemyRobotScript.new(), lo, "player")   # a friendly bot on the pilot's own build
	print("factions ", bots.map(func(r: Robot) -> String: return FactionMarks.faction_of(r)))

	_line_up(50.0, 4.5, -7.0)
	await _time(13.0, "clear")
	await _save("50m-day-before")
	await _time(23.0, "rain")
	await _save("50m-night-before")

	FactionMarks.enabled = true
	_rebuild()
	await _frames(4)
	await _time(13.0, "clear")
	await _save("50m-day-after")
	await _time(23.0, "rain")
	await _save("50m-night-after")
	_line_up(9.0, 3.2)
	await _time(19.5, "clear")
	await _save("close-shapes")
	get_tree().quit()
