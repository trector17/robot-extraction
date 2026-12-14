extends Node
## C90 screenshots: the Scrapline Wire morning feed in the hub.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a godot --path . --resolution 1600x900 \
##     --rendering-driver opengl3 res://tests/visual/c90_shots.tscn -- --shot=paper|nemesis --day=2028-03-06 --out=/abs/x.png

const FeedModule := preload("res://scripts/hub/modules/morning_feed.gd")


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var shot := "paper"
	var out := "/tmp/c90.png"
	var day := "2028-03-06"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--day="): day = a.trim_prefix("--day=")
	GameState.save_path = "user://c90_shots_save.json"
	LootVault.save_path = "user://c90_shots_loot.json"
	HubState.set("save_path", "user://c90_shots_hub.json")
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	Progression.reset()
	Progression.xp = Progression.xp_for_level(4) + 50
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Tyler"
	HubState.fame = 40
	GameState.runs = 6
	GameState.extracts = 4
	MorningFeed.today_override = day
	JobBoard.today_override = day
	HubState.flags.erase("jobs")
	if shot == "nemesis":
		NemesisRoster.reset()
		var p := NemesisRoster.new_pilot("hunter")
		p["grudge"] = 3
		p["rank"] = 3
		p["stolen"] = [{"id": "slug_cannon", "slot": "weapon_r"}]
		var q := NemesisRoster.new_pilot("ambusher")
		q["grudge"] = 1
		JobBoard.take(String(JobBoard.offers()[0]))
	HomeBase.debug_unlock_all()
	FeedModule.show_delay = 0.3
	FeedModule.only_in_main = false
	var hub: Node = load("res://scripts/hub/hub.gd").new()
	add_child(hub)
	await _frames(5)
	hub.pilot.global_position = Hub.spawn_point()
	await get_tree().create_timer(2.2).timeout
	await _frames(20)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size(), " sections ", hub.modules["morning_feed"].get("section_ids"))
	get_tree().quit(0)
