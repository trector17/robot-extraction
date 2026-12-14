extends Node
## C103 screenshots: the robot-silhouette damage display (standard palette,
## then colour-blind palette with the core critical) and the tactical map's
## full legend with the new marker shapes.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/visual/c103_shots.tscn -- --dir=/tmp/c103

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c103"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(name))
	print("saved ", dir.path_join(name))


func _hurt(slot: String, frac: float) -> void:
	var p: Dictionary = w.player.parts[slot]
	p["hp"] = float(p["max_hp"]) * frac


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c103_shots_save.json"
	GameState.new_game()
	GameState.extracts = 99
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	for tid in FieldTips.RUN_TIPS:
		FieldTips.seen[tid] = true
	w = DeployWorldScript.new()
	w.set_meta("seed", 1031)
	add_child(w)
	await _frames(12)
	w.weather.force("clear")
	w.weather.hour = 12.0
	w.weather.day_length_seconds = 1e9
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.safe_timer = 0.0
	w.hud.boot_t = 0.0
	w._banner_queue.clear()
	w.banner_timer = 0.0
	w.hud.center_text = ""

	# 1. Standard palette: arm hurt, legs half, an arm hit flashing.
	A11y.palette = A11y.PALETTE_STANDARD
	_hurt("weapon_l", 0.35)
	_hurt("legs", 0.55)
	_hurt("head", 0.8)
	_hurt("chassis", 0.72)
	await _frames(4)
	w.hud.silhouette.flash("weapon_l")
	await _frames(2)
	await _save("c103-silhouette-standard.png")

	# 2. Colour-blind palette: core critical (INTEGRITY CRITICAL pulse), an
	# arm destroyed.
	A11y.palette = A11y.PALETTE_CB
	_hurt("core", 0.18)
	_hurt("weapon_r", 0.0)
	w.player.parts["weapon_r"]["destroyed"] = true
	w.hud.center_text = ""
	await _frames(6)
	await _save("c103-silhouette-colourblind.png")
	A11y.palette = A11y.PALETTE_STANDARD

	# 3. Tactical map with the full legend.
	w.hud.center_text = ""
	w.minimap.set_full_open(true)
	await _frames(6)
	await _save("c103-map-legend.png")
	get_tree().quit(0)
