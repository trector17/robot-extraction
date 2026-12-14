extends Node
## Screenshots for C125 (playtest 2 SCREEN-7..10).
##   godot --path . --resolution 1280x720 res://tests/visual/c125_shots.tscn -- --out=/tmp/c125 --shot=flash
## --shot= flash (blocked LINK IN clicked: red pills flash, message bar says why)
##       | bay (mech bay text at the 13 px floor) | bj (blackjack close-up: no walk hint)
## Uses throwaway save files, removed on exit.

const GarageScript := preload("res://scripts/garage/garage.gd")
const HubScript := preload("res://scripts/hub/hub.gd")

var out := "/tmp/c125"
var shot := "flash"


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
	img.save_png("%s/c125-%s.png" % [out, name])
	print("saved ", name, " ", img.get_size())


func _run() -> void:
	GameState.save_path = "user://c125_shots_save.json"
	HubState.save_path = "user://c125_shots_hub.json"
	LootVault.save_path = "user://c125_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	if shot == "bj":
		await _blackjack()
	else:
		var g: Node = GarageScript.new()
		add_child(g)
		await _frames(3)
		if shot == "flash":
			for slot in ["weapon_l", "weapon_r"]:
				var uid := String(GameState.equipped.get(slot, ""))
				if uid != "":
					GameState.remove_part(uid)
			g.refresh_all()
			await _frames(30)
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = true
			g.deploy_button.gui_input.emit(click)
			await get_tree().create_timer(0.1).timeout
		else:
			await _frames(40)
		await _save(shot)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)


## Sit at blackjack (a hub close-up): the venue hint owns the bottom of the
## screen and the "WASD walk" line is hidden.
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
	await _frames(30)
	await _save("bj")
