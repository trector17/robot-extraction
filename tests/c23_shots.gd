extends Node
## C23 wayfinding renders: builds the hub for a new starter pilot (no home
## base) and saves shots of the Plaza directory board and floor guide lines.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c23_shots.tscn -- --out=/tmp/c23
## Extra shot: --eye=x,y,z --look=x,y,z --name=foo

const HubScript := preload("res://scripts/hub/hub.gd")

var args := {}
var cam: Camera3D


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	_run.call_deferred()


func _v(s: String) -> Vector3:
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))


func _run() -> void:
	GameState.save_path = "user://c23_shots_save.json"
	HubState.save_path = "user://c23_shots_hub.json"
	LootVault.save_path = "user://c23_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	var out := String(args.get("out", "/tmp/c23"))
	DirAccess.make_dir_recursive_absolute(out)
	var hub := HubScript.new()
	add_child(hub)
	for i in 4:
		await get_tree().process_frame
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false
	cam = Camera3D.new()
	cam.fov = 60
	cam.far = 400
	add_child(cam)
	cam.make_current()
	var shots: Array = []
	if args.has("eye"):
		shots.append([_v(args["eye"]), _v(args.get("look", "0,1,0")), String(args.get("name", "custom"))])
	else:
		# Walking out of the Pilot Bay roller door: the board on the Base wall.
		shots.append([Vector3(22.5, 1.7, 19.0), Vector3(14.0, 1.6, 13.0), "c23-directory-from-bay-door"])
		# Close read of the board.
		shots.append([Vector3(18.4, 1.8, 17.4), Vector3(14.2, 1.75, 17.4), "c23-directory-close"])
		# Floor guide lines fanning out from the lane into the Plaza.
		shots.append([Vector3(17.5, 7.5, 18.0), Vector3(6.0, 0.0, -6.0), "c23-floor-lines"])
	for s in shots:
		cam.global_position = s[0]
		cam.look_at(s[1])
		for f in 6:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, s[2]])
		print("SHOT ", s[2])
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)
