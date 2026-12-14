extends Node
## Playtest 1 LOW polish screenshots.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
##     godot --path . --rendering-driver opengl3 --resolution 1600x900 res://tests/visual/pt1_shots.tscn -- --shot=frame --out=/abs/x.png
## Shots: frame (Pilot Bay frame plaque), cashier (ALL asks to confirm),
## rack (blackjack +10/+25/+50/+100 rack), garage (GADGETS: EMPTY button).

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
	var shot := "frame"
	var out := "/tmp/shot.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://pt1_shots_save.json"
	LootVault.save_path = "user://pt1_shots_loot.json"
	HubState.set("save_path", "user://pt1_shots_hub.json")
	Customize.save_path = "user://pt1_shots_custom.json"
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	if shot == "garage":
		GameState.gadget_belt = GadgetStock.empty_belt()
		var g: Node = load("res://scripts/garage/garage.gd").new()
		add_child(g)
		await _frames(60)
		await _save(out)
		return
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	match shot:
		"cashier":
			var casino: Node3D = hub.module("casino")
			HubState.change("credits", 2000, "shot")
			HubState.buy_chips(300)
			hub.pilot.global_position = (casino.interactables["cashier"] as Node3D).global_position
			await _frames(4)
			casino.interactables["cashier"].trigger()
			await _frames(60)
			casino.cashier.collect_pending()
			casino.cashier.refresh()
			await _frames(5)
			casino.cashier.cash_out(-1)
			await _frames(30)
		"rack":
			var casino: Node3D = hub.module("casino")
			var key := "blackjack_1"
			hub.pilot.global_position = (casino.interactables[key] as Node3D).global_position
			await _frames(4)
			HubState.change("credits", 2000, "shot")
			HubState.buy_chips(500)
			casino.interactables[key].trigger()
			await _frames(90)
		_:
			var bay: Node3D = hub.module("pilot_bay")
			var fr: Node3D = bay.frame
			hub.focus_view(fr, Hub.view(fr.to_global(Vector3(0, 3.6, -6.5)), fr.to_global(Vector3(0, 4.2, -0.5))), "", Callable(), 0.0)
			await _frames(40)
	await _save(out)
