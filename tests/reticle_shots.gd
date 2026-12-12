extends Node
## Screenshots of every per-weapon crosshair family in a real run, both arms
## on the same family, plus mixed-arm examples of the split-halves layout.
## Needs a real renderer (not --headless), e.g.:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver vulkan res://tests/reticle_shots.tscn -- --out=/tmp/reticles

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const Styles := preload("res://scripts/fx/reticle_styles.gd")
## family -> model shown for it
const SHOW := {"ballistic": "rifle", "spread": "shotgun", "precision": "sniper", "beam": "laser",
	"energy": "tesla", "launcher": "cannon", "flame": "flamer", "melee": "hammer"}
const MIXED := [["rifle", "saw"], ["shotgun", "flamer"], ["sniper", "cannon"]]

var out_dir := "/tmp/reticles"
var world: DeployWorld


func _ready() -> void:
	_run.call_deferred()


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _part_with_model(model: String) -> Dictionary:
	for id in PartDB.parts:
		var w: Dictionary = PartDB.get_part(String(id))
		if String(w.get("slot", "")) == "weapon" and String(w.get("model", "")) == model:
			return w
	return {}


func _equip(slot: String, model: String) -> void:
	var w := _part_with_model(model)
	if not w.is_empty():
		world.player.parts[slot]["data"] = w
		world.player.parts[slot]["id"] = String(w.get("id", ""))


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.trim_prefix("--out=")
	GameState.save_path = "user://reticle_shots_save.json"
	HubState.save_path = "user://reticle_shots_hub.json"
	LootVault.save_path = "user://reticle_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	world = DeployWorldScript.new()
	add_child(world)
	await _secs(0.3)
	world.weather.force("clear")
	world.weather.hour = 14.0
	world.weather.day_length_seconds = 1.0e9
	world.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != world.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	world.player.health_mult = 100.0
	world.player.controls_enabled = false
	world.player.pilot_cam.set_drone_view(false)
	world.player.pitch = -0.05
	await _secs(2.2)
	for fam in Styles.FAMILIES:
		_equip("weapon_l", SHOW[fam])
		_equip("weapon_r", SHOW[fam])
		await _shot(fam)
	for pair in MIXED:
		_equip("weapon_l", pair[0])
		_equip("weapon_r", pair[1])
		await _shot("mixed_%s_%s" % [pair[0], pair[1]])
	for path in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	get_tree().quit(0)


func _shot(name: String) -> void:
	await _secs(0.5)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out_dir, name])
	print("SHOT ", name)
