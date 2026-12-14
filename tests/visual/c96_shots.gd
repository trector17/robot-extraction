extends Node
## C96 screenshots: the Base facade LED ticker scrolling real headlines.
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --rendering-driver opengl3 --path . \
##     --resolution 1600x900 res://tests/visual/c96_shots.tscn -- --out=/abs/dir

const HubScript := preload("res://scripts/hub/hub.gd")

var out := "/tmp/c96"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/c96-%s.png" % [out, name])
	print("saved ", name)


func _run() -> void:
	GameState.save_path = "user://c96s_save.json"
	HubState.save_path = "user://c96s_hub.json"
	LootVault.save_path = "user://c96s_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	NemesisRoster.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	var best := ""
	for id in PartDB.parts:
		if not PartDB.is_junk(String(id)) and int(PartDB.get_part(String(id)).get("tier", 0)) == 3:
			best = String(id)
			break
	NewsWire.note_run({"ok": false, "value": 640, "map": "rustfield"})
	GameState.runs += 1
	NewsWire.note_run({"ok": true, "value": 2380, "map": "rustfield", "boss": 1, "best": best})
	GameState.runs += 1
	var n := NemesisRoster.new_pilot()
	n["grudge"] = 1
	HubState.flags["arena"] = {"history": [{"kind": "ranked", "title": "RANKED #1", "seed": 1, "names": ["Sparks", "LADY VOLT"], "winner": 0, "method": "KO", "loadouts": [{}, {}], "insts": [{}, {}], "duration": 30.0}],
		"season": {"n": 1, "bouts": 4, "wins": 3, "losses": 1}}
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(20)
	var decor: PlazaDecor = hub.find_children("*", "PlazaDecor", true, false)[0]
	decor.refresh_ticker()
	print(decor.ticker_text)
	var spans := decor.ticker_spans
	# Wide: the facade from the plaza, the boss headline crossing.
	decor.ticker_pos = float(int(spans[0]["start"]) + 2)
	hub.focus_view(decor, Hub.view(Vector3(0, 3.2, -1.5), Vector3(0, 5.6, 11.7)), "", Callable(), 0.0)
	await _frames(6)
	await _save("ticker-facade")
	# Close-ups on two more headlines (extract, nemesis).
	var shots := {"extract": "ticker-extract", "nemesis": "ticker-nemesis"}
	for kind in shots:
		for s in spans:
			if String(s["kind"]) == kind:
				decor.ticker_pos = float(int(s["start"]) - 8)
				break
		hub.focus_view(decor, Hub.view(Vector3(0, 5.0, 3.0), Vector3(0, 6.65, 11.7)), "", Callable(), 0.0)
		await _frames(6)
		await _save(String(shots[kind]))
	get_tree().quit()
