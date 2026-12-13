extends Node
## C49 screenshots: roulette reports NET Chips; the blackjack felt has no
## insurance band.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a godot --path . \
##     --rendering-driver opengl3 --resolution 1600x900 res://tests/c49_casino_shots.tscn -- --shot=roulette_loss --out=/abs/x.png
## --shot= roulette_loss | roulette_win | blackjack

const HubScript := preload("res://scripts/hub/hub.gd")


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func _run() -> void:
	var shot := "roulette_loss"
	var out := "/tmp/c49.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://c49_save.json"
	HubState.save_path = "user://c49_hub.json"
	LootVault.save_path = "user://c49_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(20)
	HubState.change("credits", 3000, "shots")
	HubState.buy_chips(500)
	var casino := hub.module("casino")
	if shot == "blackjack":
		var bj := casino.get_node("BlackjackTable1") as CasinoBlackjackTable
		bj.set_npcs(0)
		(casino.interactables["blackjack_1"] as HubInteractable).trigger()
		for i in 600:
			await get_tree().process_frame
			if not hub._focusing and bj.st == CasinoBlackjackTable.St.BETTING:
				break
		await _frames(10)
		await _save(out)
	else:
		var table := casino.get_node("RouletteTable") as RouletteTable
		table.debug_fast = true
		while table.phase != RouletteTable.Phase.BETTING or table.phase_time > 0.5:
			table.step(0.25)
		table.sit()
		await _frames(5)
		if shot == "roulette_loss":
			# The playtest case (TAGBJ-6): 5 on RED, 5 on BLACK, 5 on 17; 34 RED.
			table.place_bet("red", 0, 5)
			table.place_bet("black", 0, 5)
			table.place_bet("straight", 17, 5)
			table.force_result(34)
		else:
			# M-10: 50 on RED + 25 on BLACK, 34 RED: 100 back, so +25 net (was "You won 100").
			table.place_bet("red", 0, 50)
			table.place_bet("black", 0, 25)
			table.force_result(34)
		table.advance(RouletteTable.BET_TIME + RouletteTable.SPIN_TIME + 0.1)
		print("message: ", table.last_message)
		await _frames(3)
		await _save(out)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)
