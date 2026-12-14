extends Node
## C87 screenshots: the Collector's Case in the Base. Boots the real hub with
## two sets finished (gold shelves, title on the crest), one half done, a
## few pieces owned but not slotted (amber ghosts) and the rest missing
## (blue ghosts). Captures the close-up you get on E, a shelf close-up, and
## the cabinet in the room.
## Run: xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --path . res://tests/visual/c87_shots.tscn -- --out=/tmp/c87

const HubScript := preload("res://scripts/hub/hub.gd")

var out_dir := "/tmp/c87"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("shot ", name)


func _run() -> void:
	get_window().size = Vector2i(1600, 900)
	GameState.save_path = "user://c87_shots_game.json"
	GameState.new_game()
	HubState.save_path = "user://c87_shots_hub.json"
	HubState.new_game()
	LootVault.save_path = "user://c87_shots_loot.json"
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	HomeBase.debug_unlock_all()
	for sid in ["pilot_figures", "arena_legends"]:
		for id in CollectorCase.pieces(sid):
			LootVault.add_item(String(id))
	var cin: Array = CollectorCase.pieces("cinema")
	LootVault.add_item(String(cin[0]))
	LootVault.add_item(String(cin[1]))
	CollectorCase.slot_all()
	LootVault.add_item(String(cin[2]))   # owned, not slotted yet
	var gems: Array = CollectorCase.pieces("crucible_gems")
	LootVault.add_item(String(gems[1]))
	var watches: Array = CollectorCase.pieces("timepieces")
	LootVault.add_item(String(watches[0]))
	HubState.flags.erase("pending_rank_up")
	HubState.flags.erase("pending_rank_from")
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var room := hub.get_node("BaseRoom") as HubBaseRoom
	var cc: HubBaseCollectorCase = room.collector_case
	cc.focus()
	await frames(40)
	await shot("c87-collectors-case")
	# close-up of the finished Arena Legends shelf
	var i := CollectorCase.set_ids().find("arena_legends")
	var y := cc.row_floor(i) + 0.17
	hub.move_focus(Hub.view(cc.to_global(Vector3(0.1, y + 0.25, 1.1)), cc.to_global(Vector3(0.1, y, 0))), 0.0, 55.0)
	await frames(10)
	await shot("c87-case-shelf-closeup")
	# the cabinet in the room
	hub.move_focus(Hub.view(Vector3(0.5, 2.6, 19.5), cc.to_global(Vector3(0, 1.3, 0))), 0.0, 60.0)
	await frames(10)
	await shot("c87-case-in-base")
	get_tree().quit()
