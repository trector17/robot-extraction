extends Node
## Screenshot: the mech bay with no LAST RUN overlay (the report lives on the
## base Run Board). A fake last report is set so the old panel would have shown.
##   godot --path . res://tests/mech_bay_no_report_shots.tscn -- --dir=/abs/dir/

const GarageScript := preload("res://scripts/garage/garage.gd")


func _run() -> void:
	var dir := "res://docs/screenshots/"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	GameState.save_path = "user://mech_bay_shots_save.json"
	GameState.new_game()
	GameState.last_report = "EXTRACTED  ·  3 parts recovered  ·  +240 cr"
	var g: Node = GarageScript.new()
	add_child(g)
	for f in 40:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir + "mech-bay-no-last-run.png")
	print("saved")
	SafeSave.remove_all(GameState.save_path)
	get_tree().quit(0)


func _ready() -> void:
	_run.call_deferred()
