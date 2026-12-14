extends Node
## C124 screenshots: Gearhead's sell mat with wear / affix / stored-build
## marks on the tags, the keeper's "think twice" warning for a stored-build
## part, and the KEPT page that holds fitted / locked / junk copies.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
##     godot --path . --resolution 1600x900 res://tests/visual/c124_shots.tscn -- --shot=marks --out=/abs/x.png
## Shots: marks, warn, kept.

const HubScript := preload("res://scripts/hub/hub.gd")


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(out: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	get_tree().quit(0)


func _run() -> void:
	var shot := "marks"
	var out := "/tmp/shot.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://c124_shots_save.json"
	LootVault.save_path = "user://c124_shots_loot.json"
	HubState.set("save_path", "user://c124_shots_hub.json")
	Customize.save_path = "user://c124_shots_custom.json"
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	var stored := _stock()
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	var m: Node3D = hub.module("vendors")
	hub.pilot.global_position = (m.interactables["broker"] as Node3D).global_position
	await _frames(4)
	(m.interactables["broker"] as HubInteractable).trigger()
	await _frames(90)
	var br: Node3D = m.broker
	match shot:
		"warn":
			br.page_to(stored)
			br.offer_sell(stored)
		"kept":
			br.sell_page = br.mat_pages().size() - 1
			br.refresh_mat()
		_:
			br.page_to(stored)
	await _frames(40)
	await _save(out)


## Six hull copies (worn, affixed, starred, refined, stored in bay 2) and
## fitted / locked / junk parts. Returns the stored-build hull's uid.
func _stock() -> String:
	GameState.add_part("brawler_hull", 0.2)
	var afx := GameState.add_part("brawler_hull", 1.0)
	GameState.get_instance(afx)["affixes"] = [{"id": "reinforced", "value": 0.15}, {"id": "lightened", "value": 0.1}]
	GameState.get_instance(GameState.add_part("brawler_hull", 1.0))["stars"] = 1
	GameState.get_instance(GameState.add_part("brawler_hull", 0.55))["refine"] = 1
	var stored := GameState.add_part("brawler_hull", 0.85)
	GameState.add_part("brawler_hull", 1.0)
	GameState.toggle_lock(GameState.add_part("scrap_rifle"))
	GameState.add_part("junk_frame", 0.4)
	Customize.loadouts[1] = {"name": "spare bot", "equipped": {"chassis": stored}}
	GameState.save_game()
	return stored
