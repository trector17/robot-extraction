extends Node
## C81 screenshots: Gearhead's BULK keys (SELL EXTRAS ticked, register
## total, keeper quote), the SURE? warning for a last Refined copy, and the
## home Recycler's FEED ALL JUNK key armed with its quote.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
##     godot --path . --resolution 1600x900 res://tests/visual/c81_shots.tscn -- --shot=broker_extras --out=/abs/x.png
## Shots: broker_extras, broker_warn, recycler.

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
	var shot := "broker_extras"
	var out := "/tmp/shot.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://c81_shots_save.json"
	LootVault.save_path = "user://c81_shots_loot.json"
	HubState.set("save_path", "user://c81_shots_hub.json")
	Customize.save_path = "user://c81_shots_custom.json"
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	var siege := _stock()
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	if shot == "recycler":
		HomeBase.debug_unlock_all()
		await _frames(4)
		var room := hub.get_node_or_null("BaseRoom") as HubBaseRoom
		var s := room.hangar.slot("recycler")
		var rec: HomeRecycler = null
		for c in s.content.get_children():
			if c is HomeRecycler and not c.is_queued_for_deletion():
				rec = c
		hub.pilot.global_position = rec.to_global(Vector3(-0.6, 0, -1.6))
		await _frames(4)
		rec.start()
		await _frames(60)
		rec.bulk_feed("junk")
		await _frames(20)
		await _save(out)
		return
	var m: Node3D = hub.module("vendors")
	hub.pilot.global_position = (m.interactables["broker"] as Node3D).global_position
	await _frames(4)
	(m.interactables["broker"] as HubInteractable).trigger()
	await _frames(90)
	var br: Node3D = m.broker
	if shot == "broker_extras":
		br.bulk_key("extras")
	else:
		br.bulk_key("pick")
		for inst in GameState.instances_of("light_frame"):
			if not GameState.is_equipped(String(inst["uid"])):
				br.page_to(String(inst["uid"]))
				br.offer_sell(String(inst["uid"]))
				break
		br.page_to(siege)
		br.offer_sell(siege)
		br.confirm_sell()
	await _frames(40)
	await _save(out)


## Spares with duplicates, junk and a single Refined copy (first on the mat).
func _stock() -> String:
	for i in 2:
		GameState.add_part("light_frame", 0.8)
	GameState.add_part("brawler_hull", 0.6)
	GameState.get_instance(GameState.add_part("brawler_hull", 1.0))["stars"] = 1
	GameState.add_part("scrap_rifle", 0.7)
	for i in 3:
		GameState.add_part("junk_frame", 0.5 + i * 0.2)
	var siege := GameState.add_part("siege_body", 0.9)
	GameState.save_game()
	return siege
