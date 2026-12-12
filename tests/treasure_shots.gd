extends Node
## Screenshots of locked rooms, dig sites and the Salvage Bay collection.
## Needs a real renderer:
##   xvfb-run -a godot --path . --rendering-method gl_compatibility --resolution 1600x900 \
##     res://tests/treasure_shots.tscn -- --shot=room --out=/abs/room.png
## Shots: room, quest_room, digsite, treasure_map (full map), collection,
## vault (all five crate rarities), tools (one cracking tool per rarity),
## gadgets (garage belt panel with loot-only finds).

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")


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
	var shot := "room"
	var out := "/tmp/shot.png"
	var map := "rustfield"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--map="): map = a.trim_prefix("--map=")
	GameState.save_path = "user://treasure_shots_save.json"
	LootVault.save_path = "user://treasure_shots_loot.json"
	HubState.set("save_path", "user://treasure_shots_hub.json")
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	GameState.extracts = 5
	if shot == "collection":
		await _collection_shot(out)
		return
	if shot == "gadgets":
		await _gadget_shot(out)
		return
	if shot == "vault" or shot == "tools":
		await _vault_shot(out, shot)
		return
	LootVault.add_item("tmap_%s_3" % map, 1)
	LootVault.add_item("tmap_%s_4" % map, 1)
	GameState.set_deploy_map(map)
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(8)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.weather.hour = 15.5
	var cam := Camera3D.new()
	cam.fov = 58.0
	cam.far = 900.0
	w.add_child(cam)
	match shot:
		"room", "quest_room":
			var best: LockedRoom = null
			for r in w.treasure.get("rooms", []):
				var lr := r as LockedRoom
				if (shot == "quest_room") == lr.is_quest() and (best == null or lr.tier > best.tier):
					best = lr
			var d: Node3D = best.doors[0]
			var outv := d.global_transform.basis.z
			var side := d.global_transform.basis.x
			cam.global_position = d.global_position + outv * 8.5 + side * 3.0 + Vector3(0, 3.2, 0)
			cam.look_at(d.global_position + Vector3(0, 2.2, 0))
			w.player.global_position = d.global_position + outv * 3.0 - side * 1.2
			w.player.look_at(d.global_position, Vector3.UP)
		"digsite":
			var site: DigSite = null
			for s in w.treasure.get("dig_sites", []):
				if (s as DigSite).is_mapped():
					site = s
					break
			cam.global_position = site.global_position + Vector3(4.5, 3.0, 5.0)
			cam.look_at(site.global_position + Vector3(0, 0.6, 0))
			w.player.global_position = site.global_position + Vector3(-2.5, 0, 2.0)
		"treasure_map":
			w.minimap.set_full_open(true)
	if shot != "treasure_map":
		cam.current = true
	await _frames(45)
	await _save(out)


func _collection_shot(out: String) -> void:
	for id in ["card_rookie_rivets", "card_gearjaw", "card_ladybolt", "card_ironmonk", "fig_drone_buddy", "fig_wrench_kid", "fig_visor_ace", "fig_headset_queen",
			"poster_rust_rising", "poster_last_signal", "gem_slag_opal", "gem_ember_garnet", "watch_brass_pocket", "watch_chrono_pilot",
			"rust_key", "brass_key", "cipher_keycard", "ember_sigil", "tmap_rustfield_3", "tmap_smelter_row_5"]:
		LootVault.add_item(id, 1)
	LootVault.add_item("fig_wrench_kid", 1)
	var bay: Node = load("res://scripts/loot/salvage_bay.gd").new()
	add_child(bay)
	await _frames(4)
	bay.tabs.current_tab = 2
	bay.refresh()
	await _frames(20)
	await _save(out)


func _vault_shot(out: String, shot: String) -> void:
	LootVault.vault_slots = 8
	for t in range(1, Loot.crate_tier_max() + 1):
		LootVault.add_crate(t)
	for id in ["arc_cutter", "cipher_spike", "codebreaker", "null_key"]:
		LootVault.add_tool(id)
	var bay: Node = load("res://scripts/loot/salvage_bay.gd").new()
	add_child(bay)
	await _frames(4)
	bay.tabs.current_tab = 3 if shot == "vault" else 4
	bay.refresh()
	await _frames(20)
	await _save(out)


func _gadget_shot(out: String) -> void:
	for id in ["surge_nanites", "breach_charge", "warden_sentry", "starfall_core", "phoenix_swarm"]:
		GameState.add_gadget(id, 1)
	GameState.gadget_belt = GadgetStock.empty_belt()
	GadgetStock.pocket("starfall_core", 1)
	GadgetStock.pocket("breach_charge", 2)
	var g: Node = load("res://scripts/garage/garage.gd").new()
	add_child(g)
	await _frames(3)
	var p := GadgetBeltPanel.open(g)
	await _frames(4)
	var sc := p.find_children("*", "ScrollContainer", true, false)
	if not sc.is_empty():
		(sc[0] as ScrollContainer).scroll_vertical = 100000
	p.refresh()
	await _frames(20)
	await _save(out)
