extends Node
## C56 renders: build stamp in the Registry corner, the pause menu corner and
## the faint in-game corner, plus the F8 "Bug report saved" toast.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c56_shots.tscn -- --out=/tmp/c56

const HubScript := preload("res://scripts/hub/hub.gd")

var out := "/tmp/c56"


func _shoot(nm: String, frames: int = 8) -> void:
	for f in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, nm])
	print("SHOT ", nm)


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	GameState.save_path = "user://c56_shots_save.json"
	HubState.save_path = "user://c56_shots_hub.json"
	LootVault.save_path = "user://c56_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = false
	var hub := HubScript.new()
	add_child(hub)
	for i in 6:
		await get_tree().process_frame
	hub.pilot.controls_enabled = false
	hub.module("plaza_life").call("open_creator", "New pilot registered at Scrapline. Who are you?")
	await get_tree().create_timer(0.5).timeout
	await _shoot("c56-registry-stamp")
	HubState.profile["created"] = true
	hub.close_panel()
	PauseMenu.open()
	await get_tree().create_timer(0.4).timeout
	await _shoot("c56-pause-menu-stamp")
	PauseMenu.close()
	Settings.set_value("show_build_stamp", true, false)
	var br: BugReport = PauseMenu.get("bug_report")
	BugReport.root_dir = "user://c56_shots_reports/"
	br.capture()
	var t: Label = br.find_child("BugReportToast", true, false)
	print("toast ", t.visible, " ", t.get_global_rect())
	await _shoot("c56-f8-toast-and-ingame-stamp", 2)
	Settings.set_value("show_build_stamp", false, false)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	get_tree().quit(0)
