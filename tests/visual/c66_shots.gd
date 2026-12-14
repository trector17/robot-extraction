extends Node
## C66 screenshots: three scavenger bots close to the pilot (healthy, badly
## damaged left arm, badly damaged legs mid-limp), and the pilot's headset
## view with a damaged left arm (amber left crosshair half, L ARM tag pulse).
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --resolution 1600x900 res://tests/visual/c66_shots.tscn -- --dir=/tmp/c66

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const EnemyRobotScript := preload("res://scripts/robot/enemy_robot.gd")

var w: DeployWorld
var dir := "/tmp/c66"
var bots: Array[Robot] = []


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := dir.path_join("c66-%s.png" % name)
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func _set_hp(r: Robot, slot: String, ratio: float) -> void:
	r.parts[slot]["hp"] = float(r.parts[slot]["max_hp"]) * ratio
	r._update_tint(slot)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c66_shots_save.json"
	HubState.save_path = "user://c66_shots_hub.json"
	LootVault.save_path = "user://c66_shots_loot.json"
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
	w.weather.force("clear")
	w.weather.hour = 13.0
	w.weather.day_length_seconds = 1.0e9
	for r in get_tree().get_nodes_in_group(Robot.GROUP):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
			(r as Node3D).visible = false
	w.player.controls_enabled = false
	w.player.health_mult = 100.0
	var p := w.player
	p.pilot_cam.set_drone_view(true)
	await _frames(4)

	# --- three bots in a row, 7 m ahead
	var lo: Dictionary = GameState.active_loadout().duplicate()
	lo["legs"] = "walker_legs"
	var fwd := -p.camera.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	for i in 3:
		var r: Robot = EnemyRobotScript.new()
		r.setup(lo, "enemy", false, {})
		w.add_child(r)
		r.set_physics_process(false)
		if r.get("name_tag"):
			(r.get("name_tag") as Node3D).visible = false
		var pos := p.global_position + fwd * 8.5 + right * (float(i) - 1.0) * 4.2
		r.global_position = Vector3(pos.x, p.global_position.y, pos.z)
		r.look_at(Vector3(p.global_position.x, r.global_position.y, p.global_position.z), Vector3.UP)
		bots.append(r)
	_set_hp(bots[1], "weapon_l", 0.08)
	_set_hp(bots[2], "legs", 0.08)
	w.hud.visible = false
	var layers := w.find_children("*", "CanvasLayer", true, false)
	for cl in layers:
		(cl as CanvasLayer).visible = false
	p.visible = false
	# A side-on 3/4 camera close to the row, so the sag and the limp read.
	var cam := Camera3D.new()
	w.add_child(cam)
	var mid := bots[1].global_position
	cam.global_position = mid - fwd * 6.5 - right * 3.0 + Vector3(0, 1.8, 0)
	cam.look_at(mid + Vector3(0, 1.0, 0), Vector3.UP)
	cam.fov = 60.0
	cam.current = true
	# Let the droop settle and smoke build; walk the limping bot on the spot
	# (a small back-and-forth) so its stride and dip are live.
	var start := bots[2].global_position
	var shot := false
	for f in 150:
		var k := float(f) / 60.0
		bots[2].global_position = start + (-bots[2].global_transform.basis.z) * (fmod(k * 2.4, 1.2))
		await get_tree().process_frame
		# Grab the frame at the bottom of a limp dip.
		var dl := bots[2].get_node("DamageLook") as DamageLook
		if f > 100 and not shot and dl.limp_dip() > 0.045:
			await _save("bots-healthy-arm-legs")
			shot = true
	if not shot:
		await _save("bots-healthy-arm-legs")

	# --- pilot headset: damaged left arm -> amber left crosshair half
	for r in bots:
		r.queue_free()   # out of the way of the crosshair probe
	cam.current = false
	p.camera.current = true
	p.visible = true
	for cl in layers:
		(cl as CanvasLayer).visible = true
	w.hud.visible = true
	p.pilot_cam.set_drone_view(false)
	_set_hp(p, "weapon_l", 0.12)
	p.pitch = 0.16   # crosshair against the sky so the amber half reads
	await get_tree().create_timer(1.5).timeout
	await _save("headset-amber-left-half")
	for path in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(path)
	get_tree().quit(0)
