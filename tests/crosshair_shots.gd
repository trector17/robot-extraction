extends Node
## Screenshots of the crosshair in the drone feed and headset view at several
## pitches, to check it never sits on the player's own robot. Needs a real
## renderer (not --headless), e.g.:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver vulkan res://tests/crosshair_shots.tscn -- --out=/tmp/xhair
## Prints, per shot, whether the screen-centre ray hits the player's own body.

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var out_dir := "/tmp/xhair"
var hide_hud := false  # --nohud: clean plates for reticle mockups
var world: DeployWorld


func _ready() -> void:
	_run.call_deferred()


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.trim_prefix("--out=")
		elif a == "--nohud":
			hide_hud = true
	GameState.save_path = "user://xhair_save.json"
	HubState.save_path = "user://xhair_hub.json"
	LootVault.save_path = "user://xhair_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	world = DeployWorldScript.new()
	add_child(world)
	await _secs(0.3)
	world.weather.force("clear")
	world.weather.hour = 14.0
	world.weather.day_length_seconds = 1.0e9
	world.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != world.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	world.player.health_mult = 100.0
	await _secs(2.0)
	var p := world.player
	if hide_hud:
		for cl in world.find_children("*", "CanvasLayer", true, false):
			(cl as CanvasLayer).visible = false
	for view in ["drone", "headset"]:
		p.pilot_cam.set_drone_view(view == "drone")
		for pitch in [0.5, 0.0, -0.4, -0.9, -1.15]:
			p.pitch = pitch
			p.velocity = Vector3.ZERO
			await _secs(0.6)
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			var name := "%s_pitch%+.2f" % [view, pitch]
			img.save_png("%s/%s.png" % [out_dir, name])
			print("SHOT %s own_body_under_crosshair=%s" % [name, _centre_hits_self(p)])
	for path in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	get_tree().quit(0)


## True if the screen-centre ray meets one of the player's own VISIBLE parts
## (part hitboxes; in the headset the culled chassis/head/core don't count).
func _centre_hits_self(p: PlayerRobot) -> bool:
	var cam := get_viewport().get_camera_3d()
	var c := get_viewport().get_visible_rect().size * 0.5
	var from := cam.project_ray_origin(c)
	var to := from + cam.project_ray_normal(c) * 60.0
	var fp := p.is_first_person()
	var space := p.get_world_3d().direct_space_state
	for a in p.hitboxes:
		var slot := String(a.get_meta("slot"))
		if fp and slot in ["chassis", "head", "core"]:
			continue
		var cs := a.get_child(0) as CollisionShape3D
		var xf := cs.global_transform
		# Segment test: does the ray pass through this hitbox's box?
		var aabb := AABB(-(cs.shape as BoxShape3D).size * 0.5, (cs.shape as BoxShape3D).size) if cs.shape is BoxShape3D else AABB(Vector3(-0.3, -0.3, -0.3), Vector3(0.6, 0.6, 0.6))
		var lf := xf.affine_inverse() * from
		var lt := xf.affine_inverse() * to
		if aabb.intersects_segment(lf, lt):
			return true
	return false
