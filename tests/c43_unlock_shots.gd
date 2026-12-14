extends Node
## C43 screenshots: the Neural Link "Next unlocks" list and title, the
## level-up card with what opened, the run debrief with the Smelter Row and
## boss XP multipliers, and the mech bay paint shop with the Lv30 decal.
## VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##   godot --path . --rendering-driver opengl3 res://tests/c43_unlock_shots.tscn -- --out=/tmp/x.png --mode=pilot|toast|debrief|paint

const GarageScript := preload("res://scripts/garage/garage.gd")
const Paint := preload("res://scripts/custom/robot_paint.gd")


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "/tmp/c43.png"
	var mode := "pilot"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--mode="):
			mode = a.trim_prefix("--mode=")
	GameState.save_path = "user://c43_shots_save.json"
	HubState.save_path = "user://c43_shots_hub.json"
	LootVault.save_path = "user://c43_shots_loot.json"
	HubState.new_game()
	HubState.set_profile({"callsign": "Sparks", "created": true})
	LootVault.new_game()
	GameState.new_game()
	Progression.toasts_enabled = false
	GameState.runs = 80
	GameState.extracts = 66
	Progression.lifetime = {"runs": 80, "extracts": 66, "kills": 512, "best_run": 4210, "challenges_done": 31}
	Progression.challenges = {"day": Progression.today(), "list": Progression.roll_challenges(Progression.today())}
	match mode:
		"toast":
			Progression.xp = Progression.xp_for_level(18) + 200
			_bg()
			LevelToast.show_level(18)
		"debrief":
			var c := {"kills": {"normal": 6, "elite": 4, "rival": 0, "boss": 1},
				"searches": {"box": 6, "locker": 2, "safe": 1}, "crates": [3], "parts": [2, 3, 3, 4],
				"seconds": 840.0, "visited_red": true, "map": "smelter_row"}
			var b := RunTracker.compute_breakdown(c, true)
			b["challenges"] = []
			b["total"] = int(b["run_xp"])
			b["junk"] = false
			var after := Progression.xp_for_level(22) + 300
			Progression.xp = after
			b["xp_before"] = after - int(b["total"])
			b["xp_after"] = after
			b["level_before"] = Progression.level_for_xp(int(b["xp_before"]))
			b["level_after"] = Progression.level()
			b["seen"] = false
			Progression.last_debrief = b
			var g: Node = GarageScript.new()
			add_child(g)
			await get_tree().process_frame
			await get_tree().process_frame
			for d in g.find_children("*", "", true, false):
				if d is RunDebrief:
					(d as RunDebrief).finish_now()
		"paint":
			Progression.xp = Progression.xp_for_level(30)
			Progression.last_debrief = {}
			var pnt := Paint.from_scheme("sunflare", {"emblem": "ace", "emblem_color": "#1a1b1e"})
			pnt["finish"] = "gold_leaf"
			Customize.set_paint(pnt, false)
			var g: Node = GarageScript.new()
			add_child(g)
			await get_tree().process_frame
			g.call("set_mode", "paint")
			for f in 4:
				await get_tree().process_frame
			for sc in (g.get("paint_panel") as Node).find_children("*", "ScrollContainer", true, false):
				(sc as ScrollContainer).scroll_vertical = 10000
		_:
			Progression.xp = Progression.xp_for_level(17) + int(Progression.xp_to_next(17) * 0.4)
			Progression.perks = {"reinforced_frame": 3, "quick_thrusters": 2, "field_patch": 2, "wear_guard": 1,
				"heat_sinks": 3, "thermal_baffles": 1, "overclocked_trigger": 2, "quick_hands": 2, "cargo_lattice": 1}
			_bg()
			var s := PilotScreen.new()
			get_child(get_child_count() - 1).add_child(s)
			await get_tree().process_frame
			s.select_perk("salvage_cutter")
	for f in 40:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(out))
	print("saved ", out, " ", img.get_size())
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	get_tree().quit(0)


func _bg() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.055, 0.06, 0.075)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
