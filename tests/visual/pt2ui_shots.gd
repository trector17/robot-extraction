extends Node
## Screenshots for the playtest 2 LOW UI polish bundle.
##   godot --path . --resolution 1280x720 res://tests/visual/pt2ui_shots.tscn -- --out=/tmp/pt2ui --shot=power
## --shot= power (red Power pill clicked with no bigger core: arm selected, message says what to swap)
##       | clip (Recall Tag clip left on an emptied arm + "more below" pill on the Build column)
##       | bj_deal (blackjack while cards are dealt: the hint says the plaques come on your move)
##       | bj_turn (blackjack on your move: bank counter clear of the HIT plaque)
## Uses throwaway save files, removed on exit.

const GarageScript := preload("res://scripts/garage/garage.gd")
const HubScript := preload("res://scripts/hub/hub.gd")

var out := "/tmp/pt2ui"
var shot := "power"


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
	img.save_png("%s/pt2ui-%s.png" % [out, name])
	print("saved ", name, " ", img.get_size())


func _run() -> void:
	GameState.save_path = "user://pt2ui_shots_save.json"
	HubState.save_path = "user://pt2ui_shots_hub.json"
	LootVault.save_path = "user://pt2ui_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	if shot.begins_with("bj"):
		await _blackjack()
	else:
		var g: Node = GarageScript.new()
		add_child(g)
		await _frames(3)
		if shot == "power":
			for slot in ["weapon_l", "weapon_r"]:
				var uid := GameState.add_part("ion_laser")
				GameState.equip(slot, uid, false, false)
			g.refresh_all()
			await _frames(20)
			(g.check_pills["power"] as Button).pressed.emit()
		else:
			g.toggle_recall("weapon_r")
			g.unequip_slot("weapon_r")
			g.refresh_all()
		await _frames(40)
		await _save(shot)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			SafeSave.remove_all(p)
	get_tree().quit(0)


func _blackjack() -> void:
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(20)
	HubState.change("credits", 3000, "shots")
	HubState.buy_chips(500)
	if shot == "bj_turn":
		HubState.change("chips", 99625, "shots")  # the tester's 100075-chip bank
	var casino := hub.module("casino")
	var table := casino.get_node("BlackjackTable1") as CasinoBlackjackTable
	table.set_npcs(0)
	(casino.interactables["blackjack_1"] as HubInteractable).trigger()
	for i in 600:
		await get_tree().process_frame
		if not hub._focusing and table.st == CasinoBlackjackTable.St.BETTING:
			break
	await _frames(10)
	table.add_chip(25)
	table.add_chip(25)
	table.deal_now()
	if shot == "bj_deal":
		await _frames(4)
		await _save(shot)
		return
	for i in 1200:
		await get_tree().process_frame
		if table.call("_player_turn"):
			break
	await _frames(20)
	await _save(shot)
