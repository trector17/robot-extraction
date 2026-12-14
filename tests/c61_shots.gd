extends Node
## C61 screenshots: the Intel Table's per-map yard conditions board and the
## mech bay map card's condition line.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --resolution 1600x900 res://tests/c61_shots.tscn -- --shot=intel --out=/abs/dir
## --shot= intel (table + board, and a board close-up) | bay

const GarageScript := preload("res://scripts/garage/garage.gd")
const HubScript := preload("res://scripts/hub/hub.gd")

var out := "/tmp/c61"
var shot := "intel"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/c61-%s.png" % [out, name])
	print("saved ", name)


func _run() -> void:
	GameState.save_path = "user://c61s_save.json"
	HubState.save_path = "user://c61s_hub.json"
	LootVault.save_path = "user://c61s_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	HubState.credits = 1450
	GameState.extracts = 2
	GameState.set_deploy_map("rustfield")
	# A run where both maps roll a different, non-quiet condition.
	for r in range(1, 200):
		var a := YardConditions.condition_id("rustfield", r)
		var b := YardConditions.condition_id("smelter_row", r)
		if a != "quiet" and b != "quiet" and a != b:
			GameState.runs = r
			break
	print("run ", GameState.runs, ": ", YardConditions.briefing_line("rustfield"), " / ", YardConditions.briefing_line("smelter_row"))
	match shot:
		"intel":
			HomeBase.debug_unlock_all()
			var hub: Hub = HubScript.new()
			add_child(hub)
			await _frames(20)
			var t: HomeIntelTable = hub.find_children("*", "HomeIntelTable", true, false)[0]
			t.refresh()
			hub.focus_view(t, Hub.view(t.to_global(Vector3(0.35, 2.3, 2.2)), t.to_global(Vector3(0.3, HomeIntelTable.PLATE_Y + 0.15, -0.2))), "", Callable(), 0.0)
			await _frames(40)
			await _save("intel-conditions")
			var b := t.cond_board
			hub.focus_view(t, Hub.view(b.to_global(Vector3(-0.05, 0.02, 0.75)), b.to_global(Vector3(0, -0.12, 0))), "", Callable(), 0.0)
			await _frames(30)
			await _save("conditions-board")
		"bay":
			var g = GarageScript.new()
			add_child(g)
			await _frames(30)
			g.refresh_all()
			await _frames(10)
			await _save("mech-bay-condition")
	get_tree().quit()
