extends Node
## Playtest 2 economy LOW polish screenshots.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
##     godot --path . --rendering-driver opengl3 --resolution 1600x900 res://tests/visual/pt2econ_shots.tscn -- --shot=kiosk --out=/abs/x.png
## Shots: kiosk (ECON-10 have/need, grey BUY plate), gearhead (TIERS-10 red
## NEEDS tags), fence (SELL-12 Salvage Bay asks twice), exchange (SELL-14).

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
	var shot := "kiosk"
	var out := "/tmp/shot.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://pt2econ_shots_save.json"
	LootVault.save_path = "user://pt2econ_shots_loot.json"
	HubState.set("save_path", "user://pt2econ_shots_hub.json")
	Customize.save_path = "user://pt2econ_shots_custom.json"
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Tyler"
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	Progression.reset()
	Progression.xp = Progression.xp_for_level(5) + 50
	HubState.credits = 1110
	GameState.scrap = 389
	if shot == "fence":
		var stored := GameState.add_part("brawler_hull", 0.85)
		GameState.add_part("brawler_hull", 1.0)
		Customize.loadouts[1] = {"name": "spare bot", "equipped": {"chassis": stored}}
		var bay := SalvageBay.new()
		add_child(bay)
		await _frames(3)
		bay.refresh()
		await _frames(2)
		for b in _buttons(bay.stash_box, "Fence  +"):
			if (b as Button).tooltip_text.contains("bay 2"):
				(b as Button).pressed.emit()
				break
		await _frames(10)
		await _save(out)
		return
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	match shot:
		"kiosk":
			var room := hub.get_node_or_null("BaseRoom") as HubBaseRoom
			hub.pilot.global_position = room.pipe.kiosk_it.global_position
			await _frames(4)
			room.pipe.open_kiosk()
			await _frames(90)
		"exchange":
			var m: Node3D = hub.module("vendors")
			hub.pilot.global_position = (m.interactables["exchange"] as Node3D).global_position
			await _frames(4)
			(m.interactables["exchange"] as HubInteractable).trigger()
			await _frames(90)
			m.exchange.say("Tally here. Pile Scrap on the scale, pull the lever, and I'll pay Credits by weight.", 8.0)
			await _frames(10)
		_:
			var m: Node3D = hub.module("vendors")
			hub.pilot.global_position = (m.interactables["broker"] as Node3D).global_position
			await _frames(4)
			(m.interactables["broker"] as HubInteractable).trigger()
			await _frames(90)
	await _save(out)


func _buttons(n: Node, prefix: String, out: Array = []) -> Array:
	for c in n.get_children():
		if c is Button and (c as Button).text.begins_with(prefix):
			out.append(c)
		_buttons(c, prefix, out)
	return out
