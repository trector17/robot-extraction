extends Node
## C77 screenshots: the Workshop Affixes tab (reroll one affix for Scrap + Credits)
## and a refine that rolls a new affix.
##   godot --path . --resolution 1600x900 res://tests/visual/c77_shots.tscn -- --out=/tmp/c77 --shot=affixes
## --shot= affixes | refine

const GarageScript := preload("res://scripts/garage/garage.gd")

var out := "/tmp/c77"
var shot := "affixes"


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
	GameState.save_path = "user://c77_shots_save.json"
	HubState.save_path = "user://c77_shots_hub.json"
	LootVault.save_path = "user://c77_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	Workshop.rng().seed = 7
	var want := [[3, "weapon", 0], [4, "head", 0], [3, "chip", 0], [4, "chassis", 0], [5, "weapon", 0]] if shot == "affixes" else [[2, "weapon", 0], [2, "legs", 0], [3, "core", 0], [1, "weapon", 0]]
	var uids: Array = []
	for w in want:
		var id := _first(int(w[0]), String(w[1]), int(w[2]))
		if id != "":
			uids.append(GameState.add_part(Loot.make_instance(id, rng, "crate")))
	GameState.scrap = 900
	HubState.credits = 1200
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	g.set_mode("workshop")
	g.workshop_panel.show_tab("affixes" if shot == "affixes" else "refine")
	await _icons()
	if shot == "affixes":
		for b in g.workshop_panel.find_children("*", "Button", true, false):
			if (b as Button).text.begins_with("Reroll  ·") and not (b as Button).disabled:
				(b as Button).emit_signal("pressed")
				break
	else:
		# Refine the Standard weapon to Refined: it rolls its first affix.
		g.workshop_panel.set_focus(String(uids[0]))
		g.workshop_panel.refine_part(String(uids[0]))
		g.workshop_panel.refresh()
	await _icons()
	await _frames(20)
	await _save("c77-workshop-" + shot)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)
