extends Node
## Screenshots for screen fit and the mech bay status strip (C1-C3).
##   godot --path . --resolution 1280x720 res://tests/visual/screen_fit_shots.tscn -- --out=/tmp/fit --shot=garage
## --shot= garage | blocked | message | pilot | hub | yard | recall | filters
## Uses throwaway save files, removed on exit.

const GarageScript := preload("res://scripts/garage/garage.gd")
const HubScript := preload("res://scripts/hub/hub.gd")
const YardScript := preload("res://scripts/deploy/deploy_world.gd")

var out := "/tmp/fit"
var shot := "garage"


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


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var win := DisplayServer.window_get_size()
	img.save_png("%s/%s-%dx%d.png" % [out, name, win.x, win.y])
	print("saved ", name, " ", img.get_size(), " visible ", get_viewport().get_visible_rect().size)


func _run() -> void:
	GameState.save_path = "user://fit_shots_save.json"
	HubState.save_path = "user://fit_shots_hub.json"
	LootVault.save_path = "user://fit_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	if shot == "bj":
		await _blackjack()
		_cleanup()
		return
	if shot == "hub" or shot == "yard":
		var w: Node = (HubScript if shot == "hub" else YardScript).new()
		add_child(w)
		await _frames(60)
		await _save(shot)
		_cleanup()
		return
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	match shot:
		"blocked":
			# Like coming back from a Red Yard death: chassis and legs gone.
			for slot in ["chassis", "legs"]:
				var uid := String(GameState.equipped.get(slot, ""))
				if uid != "":
					GameState.remove_part(uid)
			g.refresh_all()
		"message":
			g.select_slot("weapon_l")
			g.equip_part(String(GameState.equipped.get("weapon_r", "")), "weapon_l")
		"pilot":
			PilotScreen.open_over(g)
		"worn", "patch":
			# A broke Real-economy pilot after four deaths: every part at 0%.
			for inst in GameState.equipped_instances().values():
				inst["condition"] = 0.0
			GameState.scrap = 5
			g.refresh_all()
			if shot == "patch":
				g.set_mode("workshop")
				g.workshop_panel.call("show_tab", "repair")
		"uiscale150":
			Settings.set_value("ui_scale", 1.5, false)
			Settings.call("_apply_key", "ui_scale")
			g.refresh_all()
		"saved":
			GameState.toggle_recall("weapon_r")
			var lost := RunGuard.death_losses(GameState.current_deploy_map(), "red", GameState.loadout)["lost"] as Array
			GameState.finish_run(false, [], 0, false, lost, "Red Yard")
			g.refresh_all()
		"lock":
			# C40: two spare hulls, one locked, on the Break down tab.
			var u1 := GameState.add_part("brawler_hull")
			GameState.add_part("brawler_hull")
			GameState.toggle_lock(u1)
			g.set_mode("workshop")
			g.workshop_panel.call("show_tab", "breakdown")
		"filters":
			# SCREEN-6: right-click to Workshop and back, then two filter jumps.
			g.set_mode("workshop")
			g.set_mode("build")
			g.stash_panel.set_type_filter("weapon")
			g.stash_panel.set_type_filter("core")
		"recall":
			# Two tags: the free Red Yard one plus a spare from the Quartermaster.
			LootVault.add_item("recall_tag", 1)
			g.toggle_recall("weapon_r")
			g.toggle_recall("core")
	await _frames(40)
	await _save(shot)
	_cleanup()


## C8: sit at blackjack, then click the betting circle with real mouse events
## (through Hub.pick_clickable), three times.
func _blackjack() -> void:
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(20)
	HubState.change("credits", 3000, "shots")
	HubState.buy_chips(500)
	var casino := hub.module("casino")
	var table := casino.get_node("BlackjackTable1") as CasinoBlackjackTable
	table.set_npcs(0)
	(casino.interactables["blackjack_1"] as HubInteractable).trigger()
	for i in 600:
		await get_tree().process_frame
		if not hub._focusing and table.st == CasinoBlackjackTable.St.BETTING:
			break
	await _frames(10)
	var circle: HubClickable = table.circle_clicks[CasinoBlackjackTable.PLAYER_SEAT]
	var screen := hub.focus_cam.unproject_position(circle.global_position)
	for i in 3:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = true
		ev.position = screen
		hub._unhandled_input(ev)
		await _frames(5)
	print("bet after 3 real clicks: ", table.player_bet())
	Input.warp_mouse(screen)
	await _frames(30)
	await _save("bj-real-clicks")


func _cleanup() -> void:
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)
