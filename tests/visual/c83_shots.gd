extends Node
## C83 screenshots: the Workshop Fabricate tab with boss recipes and known
## blueprints, and a break-down that teaches a blueprint.
##   godot --path . --resolution 1600x900 res://tests/visual/c83_shots.tscn -- --out=/tmp/c83 --shot=fabricate
## --shot= fabricate | breakdown | stash

const GarageScript := preload("res://scripts/garage/garage.gd")

var out := "/tmp/c83"
var shot := "fabricate"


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


## Learnable parts of a tier, by id.
func _learnable(tier: int, n: int) -> Array[String]:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	var outl: Array[String] = []
	for id in ids:
		if int(PartDB.parts[id].get("tier", 0)) == tier and Blueprints.can_learn(String(id)) and String(PartDB.parts[id].get("slot", "")) != "chip":
			outl.append(String(id))
			if outl.size() >= n:
				break
	return outl


func _run() -> void:
	GameState.save_path = "user://c83_shots_save.json"
	HubState.save_path = "user://c83_shots_hub.json"
	LootVault.save_path = "user://c83_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	for t in [1, 2, 3, 4]:
		for id in _learnable(t, 1 if t > 2 else 2):
			Blueprints.learn(id)
	LootVault.add_item("kings_cog", 3)
	LootVault.add_item("warden_lockplate", 1)
	GameState.scrap = 900
	HubState.credits = 400
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	if shot == "stash":
		LootVault.add_item("titan_piston", 2)
		g.call("open_inventory")
		await _frames(6)
		await _icons()
		await _save("c83-boss-components-stash")
	else:
		g.set_mode("workshop")
		if shot == "breakdown":
			var target: String = _learnable(3, 3)[2]
			var rng := RandomNumberGenerator.new()
			rng.seed = 83
			var uid := GameState.add_part(Loot.make_instance(target, rng, "crate"))
			(Blueprints.data()["learn_chance"] as Dictionary)["Refined"] = 1.0  # force the lucky roll for the shot
			g.workshop_panel.show_tab("breakdown")
			g.workshop_panel.call("breakdown_part", uid, true)
			(Blueprints.data()["learn_chance"] as Dictionary)["Refined"] = 0.08
			g.workshop_panel.show_tab("fabricate")
		else:
			g.workshop_panel.show_tab("fabricate")
		await _icons()
		await _frames(10)
		await _save("c83-" + ("blueprint-learned" if shot == "breakdown" else "fabricate-blueprints"))
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)
