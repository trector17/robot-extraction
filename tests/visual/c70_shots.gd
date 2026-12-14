extends Node
## C70 screenshots: one rogue bot per role lined up in front of the pilot so
## the role glyphs read (close and at ~45 m), and a support moment: a
## Shieldbearer's Bulwark in front of a Longshot while a Patch Medic's Mend
## Field heals a hurt Patrol Bot.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
##     godot --path . --rendering-driver opengl3 res://tests/visual/c70_shots.tscn -- --dir=/tmp/c70

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const EnemyRobotScript := preload("res://scripts/robot/enemy_robot.gd")

const LINE := ["scav", "patrol", "brute", "sentinel", "sniper", "mender", "shieldbearer"]

var w: DeployWorld
var dir := "/tmp/c70"
var bots: Array[EnemyRobot] = []


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := dir.path_join("c70-%s.png" % name)
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func _freeze(r: Node) -> void:
	for n in [r] + r.get_children():
		(n as Node).set_process(false)
		(n as Node).set_physics_process(false)


func _spawn(type_id: String) -> EnemyRobot:
	var t: Dictionary = PartDB.enemy_types[type_id]
	var e: EnemyRobot = EnemyRobotScript.new()
	e.display_name = String(t.get("name", type_id))
	e.enemy_type = type_id
	if String(t.get("role", "")) != "":
		e.role = String(t["role"])
	e.setup(t["loadout"], "enemy", false)
	w.add_child(e)
	_freeze(e)
	bots.append(e)
	return e


## Places bots in a row `dist` m in front of the pilot, facing him.
func _line_up(list: Array, dist: float, spacing: float) -> void:
	var p := w.player
	var fwd := -p.camera.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	for i in list.size():
		var r: Robot = list[i]
		var pos := p.global_position + fwd * dist + right * ((float(i) - (list.size() - 1) * 0.5) * spacing)
		r.global_position = Vector3(pos.x, p.global_position.y, pos.z)
		r.look_at(Vector3(p.global_position.x, r.global_position.y, p.global_position.z), Vector3.UP)
		r.rotate_y(PI)
	p.pitch = -0.04


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c70_shots_save.json"
	HubState.save_path = "user://c70_shots_hub.json"
	LootVault.save_path = "user://c70_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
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
	w.player.yaw += 0.35
	w.player.rotation.y = w.player.yaw
	w.weather.force("clear")
	w.weather.hour = 15.0
	await _frames(6)

	for t in LINE:
		_spawn(t)
	_line_up(bots, 13.0, 3.4)
	await _frames(10)
	await _save("roles-lineup")

	for b in bots:
		b.name_tag.visible = true
	_line_up(bots, 45.0, 6.0)
	await _frames(10)
	await _save("roles-45m")

	# Support moment: Longshot behind its Shieldbearer (dome up), Patch Medic
	# dropping a Mend Field on a hurt Patrol Bot.
	var ward: EnemyRobot = bots[4]
	var guard: EnemyRobot = bots[6]
	var medic: EnemyRobot = bots[5]
	var hurt: EnemyRobot = bots[1]
	for i in [0, 2, 3]:
		bots[i].visible = false
	_line_up([hurt, medic, ward], 17.0, 5.0)
	var p := w.player.global_position
	var toward := (Vector3(p.x, ward.global_position.y, p.z) - ward.global_position).normalized()
	guard.global_position = ward.global_position + toward * 3.2
	guard.look_at(Vector3(p.x, guard.global_position.y, p.z), Vector3.UP)
	guard.rotate_y(PI)
	medic.global_position = hurt.global_position.lerp(ward.global_position, 0.5) + toward * -1.5
	for s in ["chassis", "weapon_r"]:
		hurt.parts[s]["hp"] = float(hurt.parts[s]["max_hp"]) * 0.3
		hurt._update_tint(s)
	var ga := CoreAbility.attach(guard, "bulwark", 1.0)
	ga.try_use("bulwark")
	var ma := CoreAbility.attach(medic, "mend_field", 0.8)
	ma.try_use("mend_field")
	var field: Node3D = ma.get_meta("mend_field")
	field.global_position = hurt.global_position.lerp(medic.global_position, 0.4)
	await _frames(24)
	await _save("support-roles")

	for sp in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(sp)
	get_tree().quit(0)
