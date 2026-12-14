extends Node
## C88 screenshots: the Base trophy wall of a mid-game pilot (gold Warden's
## Head, silver beacon, a real Refined and Legendary part under glass, Ring
## belts, retired-nemesis posters, locked shadows) and the Plaza Hall of Fame.
## Run: xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --path . res://tests/visual/c88_shots.tscn -- --out=/tmp/c88

const HubScript := preload("res://scripts/hub/hub.gd")

var out_dir := "/tmp/c88"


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
	GameState.save_path = "user://c88_shots_game.json"
	GameState.new_game()
	HubState.save_path = "user://c88_shots_hub.json"
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	NemesisRoster.new_game()
	# a mid-game pilot: trophies at every metal, a rare part, belts, posters
	HubState.change("fame", 120, "test")
	HubState.flags.erase("pending_rank_up")
	HubState.flags.erase("pending_rank_from")
	HubState.stats["boss_kills"] = 20
	HubState.stats["rival_kills"] = 12
	HubState.stats["red_extracts"] = 2
	HubState.stats["extracts_rustfield"] = 14
	var p3 := ""
	var p4 := ""
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var t := int(PartDB.parts[id].get("tier", 1))
		if t == 3 and p3 == "" and String(PartDB.parts[id].get("slot", "")) == "weapon":
			p3 = String(id)
		if t == 4 and p4 == "" and String(PartDB.parts[id].get("slot", "")) == "chassis":
			p4 = String(id)
	Trophies.note_extract([p3, p4])
	for k in 3:
		var n := NemesisRoster.new_pilot()
		n["defeats"] = 3 if k < 2 else 1
		n["retired"] = k < 2
		n["rank"] = 2 + k
	HubState.flags["arena"] = {"belts": [{"div": "Scrap League", "season": 1, "defenses": 1, "lost": true}, {"div": "Tin League", "season": 2, "defenses": 3, "lost": false}]}
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var wall: HomeTrophyWall = (hub.get_node("BaseRoom") as HubBaseRoom).trophies
	wall.refresh(true)
	wall.focus()
	await frames(45)
	await shot("c88-trophy-wall")
	hub.move_focus(Hub.view(wall.to_global(Vector3(-1.05, 1.75, 2.1)), wall.to_global(Vector3(-1.05, 1.6, 0.2))), 0.0, 55.0)
	await frames(20)
	await shot("c88-trophy-wall-close")
	var hall: Node3D = hub.module("hall_of_fame")
	var pl: Node = hub.module("plaza_life")
	if pl and pl.get("crowd"):
		(pl.get("crowd") as Node3D).visible = false   # keep walkers out of the frame
	hall.call("refresh", true)
	hub.end_focus(0.0)
	await frames(3)
	hall.call("focus")
	await frames(45)
	await shot("c88-hall-of-fame")
	get_tree().quit()
