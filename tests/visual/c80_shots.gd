extends Node
## C80 screenshots: typed salvage.
##   godot --path . --resolution 1600x900 res://tests/visual/c80_shots.tscn -- --out=/tmp/c80 --shot=salvage
## --shot= salvage (Workshop Salvage tab) | breakdown (rows show salvage) | stash (salvage in the stash grid)

const GarageScript := preload("res://scripts/garage/garage.gd")

var out := "/tmp/c80"
var shot := "salvage"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--shot="):
			shot = a.trim_prefix("--shot=")
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _icons() -> void:
	for i in 400:
		await get_tree().process_frame
		if ItemIcons.pending() == 0 and i > 6:
			break
	await _frames(4)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out, name])
	print("saved ", name, " ", img.get_size())


func _run() -> void:
	GameState.save_path = "user://c80_shots_save.json"
	HubState.save_path = "user://c80_shots_hub.json"
	LootVault.save_path = "user://c80_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	GameState.scrap = 260
	HubState.credits = 800
	# A stock of salvage: enough for the Hydraulic and Optics recipes, short elsewhere.
	var stock := {"piston_rods": 7, "optic_glass": 5, "ion_coil": 6, "heat_fins": 3, "slag_billet": 9, "arc_capacitor": 2, "signal_board": 4}
	for sid in stock:
		LootVault.add_item(sid, int(stock[sid]))
	# Spare parts to break down: family parts at a few tiers, one with a star.
	for id in ["ion_laser", "brawler_hull", "pyre_lance", "longsight_rifle", "light_frame", "slag_walkers"]:
		GameState.add_part(id)
	var starred := GameState.add_part("arc_caster")
	GameState.get_instance(starred)["stars"] = 1
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	if shot == "stash":
		g.open_inventory()
		await _icons()
		await _frames(20)
		await _save("c80-stash-salvage")
	else:
		g.set_mode("workshop")
		g.workshop_panel.show_tab(shot)
		await _icons()
		await _frames(20)
		await _save("c80-workshop-" + shot)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)
