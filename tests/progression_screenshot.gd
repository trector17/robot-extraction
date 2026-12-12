extends Node
## Saves screenshots of the Pilot screen and the end-of-run debrief.
## Needs a real renderer (not --headless), e.g.:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver vulkan res://tests/progression_screenshot.tscn -- --out=/tmp/pilot.png
## User args after `--`: --out=/abs/path.png  --mode=pilot|debrief|garage
##   pilot    Pilot screen with a mid-progress pilot (default)
##   debrief  the mech bay with the run debrief popup after a Red Yard run
##   garage   the mech bay top bar with the PILOT button

const GarageScript := preload("res://scripts/garage/garage.gd")


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "res://docs/screenshots/pilot.png"
	var mode := "pilot"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--mode="):
			mode = a.trim_prefix("--mode=")
	GameState.save_path = "user://progression_screenshot_save.json"
	HubState.save_path = "user://progression_screenshot_hub.json"
	LootVault.save_path = "user://progression_screenshot_loot.json"
	HubState.new_game()
	HubState.set_profile({"callsign": "Sparks", "created": true})
	LootVault.new_game()
	GameState.new_game()
	Progression.toasts_enabled = false
	GameState.runs = 23
	GameState.extracts = 17
	GameState.scrap = 860
	GameState.last_report = "EXTRACTED. Banked Ion Laser, Walker Legs and 86 Scrap."
	# A mid-progress pilot: level 12, a few perks in each branch, 2 points left.
	Progression.xp = Progression.xp_for_level(12) + int(Progression.xp_to_next(12) * 0.62)
	Progression.perks = {
		"reinforced_frame": 3, "quick_thrusters": 1, "field_patch": 1,
		"heat_sinks": 2, "thermal_baffles": 1, "overclocked_trigger": 1,
		"quick_hands": 1,
	}
	Progression.lifetime = {"runs": 23, "extracts": 17, "kills": 148, "best_run": 1862, "challenges_done": 9}
	var list: Array = []
	var picks := Progression.roll_challenges(Progression.today())
	for i in picks.size():
		var e: Dictionary = picks[i]
		var def := Progression.challenge_def(String(e["id"]))
		var target := int(def.get("target", 1))
		e["progress"] = [target, mini(target - 1, maxi(1, target / 2)), 0][i % 3]
		e["done"] = int(e["progress"]) >= target
		e["paid"] = e["done"]
		list.append(e)
	Progression.challenges = {"day": Progression.today(), "list": list}

	match mode:
		"debrief", "garage":
			if mode == "debrief":
				# A real breakdown from the XP rules: a Red Yard extract.
				var c := {"kills": {"normal": 7, "elite": 3, "rival": 0, "boss": 0},
					"searches": {"box": 5, "locker": 2, "server_rack": 1, "safe": 1},
					"crates": [2], "parts": [1, 2, 2, 3], "seconds": 642.0, "visited_red": true}
				var b := RunTracker.compute_breakdown(c, true)
				var ch := Progression.challenge_def("elite_melee")
				b["challenges"] = [{"id": "elite_melee", "name": ch.get("name", ""), "xp": int(ch.get("xp", 0)), "credits": int(ch.get("credits", 0))}]
				b["total"] = int(b["run_xp"]) + int(ch.get("xp", 0))
				b["junk"] = false
				# Land just past a level-up so the bar animates through it.
				var after := Progression.xp_for_level(12) + int(b["total"]) - 400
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
		_:
			var layer := CanvasLayer.new()
			add_child(layer)
			var bg := ColorRect.new()
			bg.color = Color(0.055, 0.06, 0.075)
			bg.set_anchors_preset(Control.PRESET_FULL_RECT)
			layer.add_child(bg)
			var s := PilotScreen.new()
			layer.add_child(s)
			await get_tree().process_frame
			s.select_perk("heat_sinks")
	for f in 40:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(out))
	print("saved ", out, " ", img.get_size())
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)
