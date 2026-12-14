extends Node
## C78 screenshots: the Workshop Fuse tab with other-part fodder.
##   godot --path . --resolution 1600x900 res://tests/visual/c78_shots.tscn -- --out=/tmp/c78 --shot=fuse
## --shot= fuse (lone parts ready from same-slot fodder) | focus (a part selected, ½-point fodder)

const GarageScript := preload("res://scripts/garage/garage.gd")

var out := "/tmp/c78"
var shot := "fuse"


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


func _ids(slot: String, tier: int) -> Array[String]:
	var res: Array[String] = []
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p: Dictionary = PartDB.parts[id]
		if int(p.get("tier", 0)) == tier and String(p.get("slot", "")) == slot and not bool(p.get("junk", false)) and not PartDB.is_boss_only(String(id)):
			res.append(String(id))
	return res


func _run() -> void:
	GameState.save_path = "user://c78_shots_save.json"
	HubState.save_path = "user://c78_shots_hub.json"
	LootVault.save_path = "user://c78_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	var focus := ""
	# Weapons: one kept rifle plus two different Standard weapons as fodder.
	var w := _ids("weapon", 2)
	GameState.add_part(w[0])
	GameState.add_part(w[3])
	GameState.add_part(w[5])
	# Chassis: one copy + one other chassis.
	var c := _ids("chassis", 2)
	GameState.add_part(c[0])
	GameState.add_part(c[0])
	GameState.add_part(c[2])
	# Legs at 1★: three ½-point legs (needs one more).
	var l: Array[String] = []
	for id in _ids("legs", 2):
		if String(PartDB.get_part(id).get("family", "")) == "":
			l.append(id)
	var lt := GameState.add_part(l[0])
	GameState.get_instance(lt)["stars"] = 1
	for i in 3:
		var u := GameState.add_part(_ids("legs", 2).filter(func(x: String) -> bool: return x != l[0])[i])
		GameState.get_instance(u)["stars"] = 1
	if shot == "focus":
		focus = lt
	GameState.scrap = 2500
	HubState.credits = 900
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	g.set_mode("workshop")
	g.workshop_panel.show_tab("fuse")
	if focus != "":
		g.workshop_panel.set_focus(focus)
	await _icons()
	if shot == "fuse":
		for b in g.workshop_panel.find_children("*", "Button", true, false):
			if (b as Button).text.begins_with("Fuse  ·") and not (b as Button).disabled:
				(b as Button).emit_signal("pressed")
				break
		await _icons()
	await _frames(20)
	await _save("c78-fuse-" + shot)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)
