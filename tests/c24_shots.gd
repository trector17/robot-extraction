extends Node
## C24 Pilot Services renders: builds the hub for a starter pilot (no home
## base) with two rival pilots on the Wanted board, and saves shots of the
## public Wanted board, mirror and Neural Link kiosk in the lane outside the
## Pilot Bay, plus the Registry's skip-registration warning.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c24_shots.tscn -- --out=/tmp/c24
## The Compatibility renderer caps lights (32 by default) and the hub has more, so
## the lane props may render unlit; for true-to-game shots (Forward+ has no such
## cap) put a temporary override.cfg with [rendering] limits/opengl/max_renderable_lights=256.

const HubScript := preload("res://scripts/hub/hub.gd")

var args := {}
var cam: Camera3D


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	_run.call_deferred()


func _shoot(out: String, eye: Vector3, look: Vector3, nm: String) -> void:
	cam.global_position = eye
	cam.look_at(look)
	for f in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, nm])
	print("SHOT ", nm)


func _run() -> void:
	GameState.save_path = "user://c24_shots_save.json"
	HubState.save_path = "user://c24_shots_hub.json"
	LootVault.save_path = "user://c24_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	NemesisRoster.new_game()
	for i in 2:
		var p := NemesisRoster.new_pilot()
		NemesisRoster.on_killed_player(p, {}, i + 1)
	var out := String(args.get("out", "/tmp/c24"))
	DirAccess.make_dir_recursive_absolute(out)
	var hub := HubScript.new()
	add_child(hub)
	for i in 4:
		await get_tree().process_frame
	var layers := get_tree().root.find_children("*", "CanvasLayer", true, false)
	for n in layers:
		(n as CanvasLayer).visible = false
	cam = Camera3D.new()
	cam.fov = 60
	cam.far = 400
	add_child(cam)
	cam.make_current()
	await _shoot(out, Vector3(25.0, 1.7, 21.5), Vector3(14.2, 1.9, 26.0), "c24-services-from-bay-door")
	await _shoot(out, Vector3(19.4, 2.3, 35.5), Vector3(14.2, 1.7, 26.5), "c24-services-lane")
	await _shoot(out, Vector3(18.6, 1.9, 29.6), Vector3(14.2, 2.0, 29.6), "c24-mirror-and-neural-link")
	await _shoot(out, Vector3(18.9, 1.6, 23.2), Vector3(14.2, 1.65, 23.2), "c24-public-wanted-board")
	# Registry: first Close shows the skip warning.
	for n in layers:
		(n as CanvasLayer).visible = true
	HubState.profile["created"] = false
	hub.module("plaza_life").call("open_creator", "New pilot registered at Scrapline. Who are you?")
	hub.current_panel.emit_signal("close_requested")
	await _shoot(out, Vector3(25.0, 1.7, 21.5), Vector3(14.2, 1.9, 26.0), "c24-registry-close-warning")
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)
