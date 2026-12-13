extends Node
## Screenshots for design D2 (selling and crate cracking live in the hub):
## the Salvage Bay remote fence, its view-only vault, and Gearhead's mat
## with valuables, a full collection set and separate part copies.
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --rendering-driver opengl3 \
##     --resolution 1600x900 res://tests/visual/fence_shots.tscn -- --shot=bay_stash --out=/abs/x.png
## Shots: bay_stash, bay_vault, bay_tools, broker_mat, broker_offer, counter (Pilot Bay
## crate counter with T1-T5 crates, no Workbench), counter_crack (T5 cracked).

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
	var shot := "bay_stash"
	var out := "/tmp/shot.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://fence_shots_save.json"
	LootVault.save_path = "user://fence_shots_loot.json"
	HubState.set("save_path", "user://fence_shots_hub.json")
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	_stock()
	if shot.begins_with("bay"):
		var bay: Node = load("res://scripts/loot/salvage_bay.gd").new()
		add_child(bay)
		await _frames(4)
		if shot != "bay_stash":
			LootVault.vault_slots = maxi(LootVault.vault_slots, 6)
			LootVault.add_crate(4)   # T4/T5 show their counter price (C114)
			LootVault.add_crate(5)
		bay.tabs.current_tab = {"bay_vault": 3, "bay_tools": 4}.get(shot, 0)
		bay.refresh()
		await _frames(20)
		await _save(out)
		return
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	if shot.begins_with("counter"):
		var pb: Node3D = hub.module("pilot_bay")
		var counter: BayCounter = pb.get("counter")
		LootVault.vault = []
		for t in [4, 5, 1, 2, 3]:
			LootVault.add_crate(t)
		LootVault.tools = {}
		LootVault.add_tool("pry_bar")
		HubState.change("credits", 5000, "shot")
		counter.refresh_shelf()
		hub.pilot.global_position = counter.to_global(Vector3(0, 0, -1.6))
		await _frames(4)
		counter.interact.trigger()
		await _frames(60)
		if shot == "counter_crack":
			counter.crack(1)
			await _frames(150)
		await _save(out)
		return
	var m: Node3D = hub.module("vendors")
	hub.pilot.global_position = (m.interactables["broker"] as Node3D).global_position
	await _frames(4)
	(m.interactables["broker"] as HubInteractable).trigger()
	await _frames(90)
	var br: Node3D = m.broker
	if shot == "broker_offer":
		var star := ""
		for inst in GameState.instances_of("brawler_hull"):
			if int(inst["stars"]) > 0:
				star = String(inst["uid"])
		br.offer_sell(star)
		await _frames(70)
	await _save(out)


func _stock() -> void:
	LootVault.add_item("copper_coil", 3)
	LootVault.add_item("data_shard", 1)
	var sets: Dictionary = Loot.section("collection_sets")
	var first_set := String(sets.keys()[0])
	for id in sets[first_set].get("items", []):
		LootVault.add_item(String(id), 1)
	var plain := GameState.add_part("brawler_hull", 1.0)
	var star := GameState.add_part("brawler_hull", 1.0)
	GameState.get_instance(star)["stars"] = 1
	var worn := GameState.add_part("brawler_hull", 0.4)
	var ref := GameState.add_part("siege_body", 0.9)
	GameState.get_instance(ref)["refine"] = 1
	GameState.add_part("junk_frame", 1.0)
	for t in [1, 2, 3]:
		LootVault.add_crate(t)
	GameState.save_game()
