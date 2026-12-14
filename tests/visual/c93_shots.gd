extends Node
## C93 screenshots: the Threadbare Tailor fitting room.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
##     godot --path . --rendering-driver opengl3 --resolution 1600x900 res://tests/visual/c93_shots.tscn -- --shot=headsets --out=/abs/x.png
## Shots: headsets (trying on the Halo), visors, jackets.

const HubScript := preload("res://scripts/hub/hub.gd")


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(out: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	get_tree().quit(0)


func _run() -> void:
	var shot := "headsets"
	var out := "/tmp/shot.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://c93_shots_save.json"
	LootVault.save_path = "user://c93_shots_loot.json"
	HubState.set("save_path", "user://c93_shots_hub.json")
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	HubState.set_profile({"callsign": "Sparks", "headset": 0, "visor": 0, "jacket": 1, "hair": 2, "hair_color": 3, "created": true})
	HubState.profile["created"] = true
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	var m: Node3D = hub.module("vendors")
	hub.pilot.global_position = (m.interactables["tailor"] as Node3D).global_position
	await _frames(4)
	(m.interactables["tailor"] as HubInteractable).trigger()
	await get_tree().create_timer(1.2).timeout
	var fr: Node3D = m.tailor
	match shot:
		"headsets":
			fr.try_on(2)
		"visors":
			fr.set_kind("visor")
			fr.try_on(6)
		"jackets":
			fr.set_kind("jacket")
			fr.try_on(5)
	fr.set("_spin", 0.0)
	await _frames(20)
	await _save(out)
