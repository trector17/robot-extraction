extends Node
## C84 screenshots: the pre-run loadout bag. "panel" = the LOADOUT BAG
## overlay with spares packed into the cargo grid; "bay" = the mech bay with
## the BAG pill and the At stake line on the pre-deploy checklist.
##   godot --path . --resolution 1600x900 res://tests/visual/c84_shots.tscn -- --out=/tmp/c84 --shot=panel
## --shot= panel | bay

const GarageScript := preload("res://scripts/garage/garage.gd")

var out := "/tmp/c84"
var shot := "panel"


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


func _first(tier: int, slot: String) -> String:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p: Dictionary = PartDB.parts[id]
		if int(p.get("tier", 0)) == tier and String(p.get("slot", "")) == slot and not bool(p.get("junk", false)):
			return String(id)
	return ""


func _run() -> void:
	GameState.save_path = "user://c84_shots_save.json"
	HubState.save_path = "user://c84_shots_hub.json"
	LootVault.save_path = "user://c84_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	var rng := RandomNumberGenerator.new()
	rng.seed = 84
	var pack: Array = []
	for w in [[2, "weapon"], [2, "core"], [1, "chip"], [3, "weapon"], [2, "legs"]]:
		var id := _first(int(w[0]), String(w[1]))
		if id != "":
			var uid := GameState.add_part(Loot.make_instance(id, rng, "crate"))
			pack.append(uid)
	for uid in pack.slice(0, 3):
		LoadoutBag.pack(String(uid))
	var spare_rifle := ""
	for inst in GameState.instances_of("scrap_rifle"):
		if not GameState.is_equipped(String(inst["uid"])):
			spare_rifle = String(inst["uid"])
	LoadoutBag.pack(spare_rifle)
	GameState.scrap = 420
	HubState.credits = 650
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	g.refresh_all()
	if shot == "panel":
		var p: Control = g.open_loadout_bag()
		await _frames(2)
		p.call("_status", "%s packed. It rides in the cargo bag next run." % PartDB.part_name("scrap_rifle"))
	await _icons()
	await _frames(10)
	await _save("c84-loadout-bag-" + shot)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)
