extends Node
## C20 screenshots: the HUD PART DAMAGE MAP before and after a field swap.
## The left arm is shot off, then a found gun is worn from the cargo bag;
## the HUD row drops DESTROYED and names the new gun.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c20_hud_swap_shots.tscn -- --dir=/tmp/c20

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c20"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c20-%s.png" % name))
	print("saved ", dir.path_join("c20-%s.png" % name), " ", img.get_size())


func _fittable(ptype: String, not_id: String) -> String:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p := PartDB.get_part(String(id))
		if String(p.get("slot", "")) == ptype and String(id) != not_id and not bool(p.get("junk", false)) \
				and HomeBase.tier_block_reason(int(p.get("tier", 1))) == "":
			return String(id)
	return ""


func _cargo_key(p: PlayerRobot, id: String) -> String:
	for e in p.cargo_entries():
		if String(e["kind"]) == "part" and String(e["id"]) == id:
			return String(e["key"])
	return ""


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c20_shots_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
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
	var p: PlayerRobot = w.player

	# 1. Left arm shot off: the row reads DESTROYED.
	p.parts["weapon_l"]["hp"] = 0.0
	p.parts["weapon_l"]["destroyed"] = true
	await _frames(8)
	await _save("before-swap-destroyed")

	# 2. Wear a found gun on the left arm and a found right-arm gun.
	var gun_l := _fittable("weapon", String(p.loadout["weapon_l"]))
	p.add_cargo(gun_l)
	var err := FieldSwap.wear(p, _cargo_key(p, gun_l), "weapon_l")
	var gun_r := _fittable("weapon", gun_l)
	if gun_r != "" and gun_r != String(p.loadout["weapon_r"]):
		p.add_cargo(gun_r)
		FieldSwap.wear(p, _cargo_key(p, gun_r), "weapon_r")
	print("wear: '", err, "' L=", PartDB.part_name(gun_l), " R=", PartDB.part_name(String(p.loadout["weapon_r"])))
	await _frames(10)
	await _save("after-swap")
	get_tree().quit(0)
