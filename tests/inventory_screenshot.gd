extends Node
## Saves screenshots of the inventory screens to docs/screenshots/.
## Needs a real renderer (not --headless), e.g.:
##   xvfb-run -a godot --path . --rendering-method gl_compatibility --resolution 1600x900 res://tests/inventory_screenshot.tscn -- --mode=run
## User args after `--`:  --mode=run|garage  --out=/abs/path.png
##   --swap=held|after  (run: found Heavy Treads held over the robot, or worn)

const YardScript := preload("res://scripts/yard/yard.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var mode := "run"
	var out := ""
	var swap := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mode="):
			mode = a.trim_prefix("--mode=")
		elif a.begins_with("--swap="):
			swap = a.trim_prefix("--swap=")
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	if out == "":
		out = "res://docs/screenshots/inventory-%s.png" % mode
	GameState.save_path = "user://inventory_screenshot_save.json"
	LootVault.save_path = "user://inventory_screenshot_loot.json"
	GameState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	var rifle := String(GameState.equipped["weapon_l"])
	for a in GameState.attachments.duplicate():
		if String(a["id"]) == "flash_baffle":
			GameState.attach_mod(rifle, "muzzle", String(a["uid"]))
	if mode == "garage":
		for id in ["ion_laser", "slug_cannon", "reactor_core", "heavy_treads", "power_fist", "siege_body"]:
			if PartDB.parts.has(id):
				GameState.add_part(id, randf_range(0.5, 1.0))
		for id in ["steady_gyro", "coolant_jacket", "cargo_rack", "fin_array", "serrated_teeth"]:
			GameState.add_attachment(id)
		LootVault.add_item("data_shard", 2)
		LootVault.add_item("copper_coil", 7)
		GameState.scrap = 420
		var g: Node = GarageScript.new()
		add_child(g)
		await get_tree().process_frame
		var coach := g.get_node_or_null("TrainingCoach")
		if coach:
			coach.queue_free()   # the first-shift foreman card would cover the corner
		var scr: InventoryScreen = g.open_inventory()
		await get_tree().process_frame
		for e in scr._entries:
			if String(e["kind"]) == "attachment" and String(e["id"]) == "steady_gyro":
				scr.pick_up(String(e["key"]))
				break
	else:
		LootVault.run_reset()
		var yard: Node3D = YardScript.new()
		add_child(yard)
		for f in 10:
			await get_tree().physics_frame
		var p: PlayerRobot = yard.player
		p.add_cargo("ion_laser", Loot.make_instance("ion_laser", RandomNumberGenerator.new()))
		if swap == "":
			p.add_cargo("brawler_hull")
		p.add_cargo("buzz_saw")
		LootVault.run_add_item("copper_coil", 4)
		LootVault.run_add_item("data_shard", 1)
		LootVault.run_add_item("gold_contacts", 2)
		p.add_cargo_attachment(Attachments.make("steady_gyro"))
		p.add_cargo_attachment(Attachments.make("drum_feeder"))
		p.cargo_scrap = 37
		yard.hud.open_inventory()
		await get_tree().process_frame
		var scr2: InventoryScreen = yard.hud.inventory_screen
		if swap != "":
			p.add_cargo("heavy_treads")
			scr2.refresh()
			var tk := ""
			for e in p.cargo_entries():
				if String(e["id"]) == "heavy_treads":
					tk = String(e["key"])
			scr2.pick_up(tk)
			if swap == "after":
				scr2.wear_key(tk, "legs")
		else:
			scr2.pick_up(String(p.cargo_attachments[0]["uid"]))
			scr2.grid.hover_cell = Vector2i(4, 2)
	for f in 40:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out)
	get_tree().quit()
