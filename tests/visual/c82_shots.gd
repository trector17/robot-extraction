extends Node
## C82 screenshots: the Workshop Fabricate tab's Mods view, Sarge's mod
## tray on the Quartermaster counter, and the Quartermaster menu's mod shelf.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
##     godot --path . --resolution 1600x900 res://tests/visual/c82_shots.tscn -- --shot=fab --out=/abs/x.png
## Shots: fab, tray, menu.

const GarageScript := preload("res://scripts/garage/garage.gd")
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
	var shot := "fab"
	var out := "/tmp/c82.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://c82_shots_save.json"
	LootVault.save_path = "user://c82_shots_loot.json"
	HubState.set("save_path", "user://c82_shots_hub.json")
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	GameState.scrap = 240
	HubState.credits = 900
	GameState.research_done.append("scrap_ballistics")
	GameState.research_done.append("lens_grinding")
	if shot == "fab":
		var g: Node = GarageScript.new()
		add_child(g)
		await _frames(3)
		g.set_mode("workshop")
		g.workshop_panel.show_tab("fabricate")
		g.workshop_panel.show_fab_mode("mods")
		g.workshop_panel.fabricate_mod("steady_gyro")
		g.workshop_panel.refresh()
		await _frames(10)
		# Scroll to the tier 2 recipes (some built, some research-locked).
		for sc in g.workshop_panel.find_children("*", "ScrollContainer", true, false):
			if (sc as ScrollContainer).is_visible_in_tree():
				(sc as ScrollContainer).scroll_vertical = 100000
		await _frames(20)
		await _save(out)
		return
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	var m: Node3D = hub.module("vendors")
	hub.pilot.global_position = (m.interactables["quartermaster"] as Node3D).global_position
	await _frames(6)
	if shot == "tray":
		var tray: Node3D = m.get("mod_tray")
		var cam := Camera3D.new()
		tray.add_child(cam)
		cam.fov = 50
		cam.global_position = tray.to_global(Vector3(-0.85, 0.55, -0.05))
		cam.look_at(tray.to_global(Vector3(0.0, 0.1, 0.0)), Vector3.UP)
		cam.make_current()
		await _frames(30)
		await _save(out)
		return
	(m.interactables["quartermaster"] as HubInteractable).trigger()
	await _frames(10)
	for sc in hub.find_children("*", "ScrollContainer", true, false):
		if (sc as ScrollContainer).is_visible_in_tree():
			(sc as ScrollContainer).scroll_vertical = 100000
	await _frames(20)
	await _save(out)
