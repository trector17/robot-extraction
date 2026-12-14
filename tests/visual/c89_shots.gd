extends Node
## C89 screenshots: the Milestones page (Pilot screen) and a milestone toast.
## VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##   godot --path . --rendering-driver opengl3 res://tests/visual/c89_shots.tscn -- --out=/tmp/x.png --mode=page|toast


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "/tmp/c89.png"
	var mode := "page"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--mode="):
			mode = a.trim_prefix("--mode=")
	GameState.save_path = "user://c89_shots_save.json"
	HubState.save_path = "user://c89_shots_hub.json"
	LootVault.save_path = "user://c89_shots_loot.json"
	HubState.new_game()
	HubState.set_profile({"callsign": "Sparks", "created": true})
	LootVault.new_game()
	GameState.new_game()
	Progression.toasts_enabled = false
	Progression.xp = Progression.xp_for_level(14) + 300
	Progression.lifetime = {"runs": 162, "extracts": 118, "kills": 1450, "kills_elite": 64, "searches": 640,
		"best_run": 2350, "challenges_done": 31}
	HubState.stats = {"bots_destroyed": 1210, "rival_kills": 12, "boss_kills": 19, "arena_wins": 11,
		"crates_opened": 27, "parts_sold": 88, "casino_hands": 40}
	HubState.fame = 190
	GameState.scrap_banked = 8600
	Milestones.check(false)
	Milestones.unseen = ["bosses:2", "ring:2"]
	Milestones.equipped = "Wrecker"
	var layer := CanvasLayer.new()
	add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.055, 0.06, 0.075)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	if mode == "toast":
		var ps := PilotScreen.new()
		layer.add_child(ps)
		await get_tree().process_frame
		MilestoneToast.show_awards([{"id": "bosses", "tier": 3, "title": Milestones.title_of("bosses", 3), "name": "Boss Slayer"}])
		MilestoneToast.show_awards([{"id": "extracts", "tier": 4, "title": Milestones.title_of("extracts", 4), "name": "Lift Rider"}])
	else:
		var ps := PilotScreen.new()
		layer.add_child(ps)
		await get_tree().process_frame
		ps.open_milestones()
	for f in 30:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(out))
	print("saved ", out, " ", img.get_size())
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	get_tree().quit(0)
