extends Node
## C55 screenshots: rarity pips on grid tiles and details, the colour-blind
## palette in the mech bay stash, sound captions with 130% text in the HUD,
## and Settings > Accessibility.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c55_a11y_shots.tscn -- --dir=/tmp/c55

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")

var dir := "/tmp/c55"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c55-%s.png" % name))
	print("saved ", dir.path_join("c55-%s.png" % name), " ", img.get_size())


## One part id per tier 1..5 (weapons first, so they fit the bag).
func _parts_by_tier() -> Array:
	var out: Array = []
	for t in range(1, 6):
		var pick := ""
		for id in PartDB.parts:
			var p := PartDB.get_part(String(id))
			if int(p.get("tier", 0)) == t and not bool(p.get("junk", false)) and String(p.get("slot", "")) == "weapon":
				pick = String(id)
				break
		if pick != "":
			out.append(pick)
	return out


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	Settings.save_path = "user://c55_shots_settings.json"
	Settings.reset_all()
	GameState.save_path = "user://c55_shots_save.json"
	LootVault.save_path = "user://c55_shots_loot.json"
	GameState.new_game()
	LootVault.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false

	# 1) Mech bay stash in the colour-blind palette: cards with pips.
	Settings.set_value("rarity_palette", A11y.PALETTE_CB)
	for id in _parts_by_tier():
		GameState.add_part(id, 0.9)
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(8)
	await _save("garage-stash-colourblind")
	g.queue_free()
	await _frames(3)
	Settings.set_value("rarity_palette", A11y.PALETTE_STANDARD)

	# 2) In-run Tab inventory: pips on every tile and in the details.
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	var p := w.player
	for id in _parts_by_tier():
		p.add_cargo(id, Loot.make_instance(id, RandomNumberGenerator.new()))
	LootVault.run_add_item("copper_coil", 4)
	LootVault.run_add_item("data_shard", 1)
	w.hud.open_inventory()
	await _frames(4)
	var scr: InventoryScreen = w.hud.inventory_screen
	var best := ""
	var bt := -1
	for e in scr._entries:
		if String(e["kind"]) == "part" and InvItems.tier_of(e) > bt and scr.side_of(String(e["key"])) == "main":
			bt = InvItems.tier_of(e)
			best = String(e["key"])
	scr.selected_key = best
	scr.refresh()
	await _frames(4)
	await _save("inventory-pips")
	w.hud.close_inventory()
	await _frames(4)

	# 3) HUD at 130% text with sound captions.
	Settings.set_value("text_scale", 1.3)
	Settings.set_value("captions", true)
	Settings.set_value("reduce_flashing", true)
	await _frames(2)
	var cam := get_viewport().get_camera_3d()
	var fwd := -cam.global_transform.basis.z
	var right := cam.global_transform.basis.x
	var at := cam.global_position
	SoundCaptions.say("lift_incoming", at + fwd * 40.0 - right * 30.0)
	SoundCaptions.say("thunder", at - fwd * 50.0)
	SoundCaptions.say("footsteps", at - fwd * 6.0 + right * 6.0)
	await _frames(6)
	await _save("hud-captions-text130")

	# 4) Settings > Accessibility (text back to 100% so the page shows as most see it).
	Settings.set_value("text_scale", 1.0)
	PauseMenu.open_settings(4)
	await _frames(6)
	await _save("settings-accessibility")
	PauseMenu.close()
	Settings.reset_all()
	await _frames(2)
	get_tree().quit()
