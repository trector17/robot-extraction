extends Node
## C76 screenshots: workshop Repair / Refine / Fuse buttons priced in Scrap + Credits,
## and the refusal when the pilot is short.
##   godot --path . --resolution 1600x900 res://tests/visual/c76_shots.tscn -- --out=/tmp/c76 --shot=repair
## --shot= repair | refine | fuse

const GarageScript := preload("res://scripts/garage/garage.gd")

var out := "/tmp/c76"
var shot := "repair"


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


func _first(tier: int, slot: String, skip: int = 0) -> String:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p: Dictionary = PartDB.parts[id]
		if int(p.get("tier", 0)) == tier and String(p.get("slot", "")) == slot and not bool(p.get("junk", false)):
			if skip == 0:
				return String(id)
			skip -= 1
	return ""


func _run() -> void:
	GameState.save_path = "user://c76_shots_save.json"
	HubState.save_path = "user://c76_shots_hub.json"
	LootVault.save_path = "user://c76_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	var rng := RandomNumberGenerator.new()
	rng.seed = 76
	var worn := [[2, "weapon", 0.35], [3, "chassis", 0.55], [4, "legs", 0.4], [3, "weapon", 0.7], [2, "core", 0.6]]
	for w in worn:
		var id := _first(int(w[0]), String(w[1]))
		if id != "":
			var uid := GameState.add_part(Loot.make_instance(id, rng, "crate"))
			GameState.get_instance(uid)["condition"] = float(w[2])
	for inst in GameState.equipped_instances().values():
		inst["condition"] = 1.0 if shot == "repair" else 0.6
	if shot == "fuse":
		for t in [2, 3]:
			var id := _first(t, "weapon", 1)
			for i in 3:
				GameState.add_part(id)
	GameState.scrap = 900
	HubState.credits = int({"repair": 40, "refine": 140, "fuse": 50}[shot])
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	g.set_mode("workshop")
	g.workshop_panel.show_tab(shot)
	await _icons()
	# Press a button the pilot can't afford so the refusal shows.
	var verb: String = {"repair": "Repair  ·", "refine": "Refine  ·", "fuse": "Fuse  ·"}[shot]
	for b in g.workshop_panel.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with(verb) and (b as Button).tooltip_text.contains("short") and not (b as Button).disabled:
			(b as Button).emit_signal("pressed")
			break
	await _frames(20)
	await _save("c76-workshop-" + shot)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)
