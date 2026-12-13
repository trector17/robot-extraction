extends Node
## Saves a screenshot of the garage to docs/screenshots/garage.png.
## Needs a real renderer (not --headless), e.g.:
##   xvfb-run -a godot --path . --rendering-method gl_compatibility res://tests/garage_screenshot.tscn
## Optional: --resolution 1280x720 and user args after `--`:
##   --out=/abs/path.png  --mode=workshop  --tab=research  --slot=weapon_l  --tooltip
##   --swap=before|after  (Scrap Rifle left / Buzz Saw right, then optionally Swap arms)

const GarageScript := preload("res://scripts/garage/garage.gd")


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "res://docs/screenshots/garage.png"
	var mode := "build"
	var slot := "weapon_r"
	var tooltip := false
	var tip_part := ""  # part id whose tooltip to show (default: first unequipped in the list)
	var tab := "repair"
	var swap := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--mode="):
			mode = a.trim_prefix("--mode=")
		elif a.begins_with("--tab="):
			tab = a.trim_prefix("--tab=")
		elif a == "--tooltip":
			tooltip = true
		elif a.begins_with("--slot="):
			slot = a.trim_prefix("--slot=")
		elif a.begins_with("--swap="):
			swap = a.trim_prefix("--swap=")
		elif a.begins_with("--tip_part="):
			tip_part = a.trim_prefix("--tip_part=")
	GameState.save_path = "user://garage_screenshot_save.json"
	GameState.new_game()
	# A lived-in stash: a few salvaged, worn, starred and refined parts.
	var picks := ["ion_laser", "slug_cannon", "power_fist", "brawler_hull", "reactor_core", "walker_legs", "heavy_treads", "scav_logic", "ion_laser", "buzz_saw", "marksman_eye", "lookout_dome", "turtle_dome"]
	var i := 0
	for id in picks:
		if PartDB.parts.has(id):
			var u := GameState.add_part(id, 0.3 + 0.07 * i)
			var inst := GameState.get_instance(u)
			inst["stars"] = i % 4 if i % 3 == 0 else 0
			inst["refine"] = 1 if i == 4 else 0
		i += 1
	for id in PartDB.parts:
		if randf() < 0.35:
			GameState.add_part(String(id), randf_range(0.4, 1.0))
	for s in ["chassis", "weapon_r", "core", "head"]:
		var want := String({"chassis": "brawler_hull", "weapon_r": "ion_laser", "core": "reactor_core", "head": "marksman_eye"}[s])
		GameState.equip_id(s, want)
	GameState.scrap = 1240
	GameState.runs = 7
	GameState.extracts = 5
	GameState.last_report = "EXTRACTED. Banked Ion Laser, Walker Legs and 86 Scrap."
	var g: Node = GarageScript.new()
	add_child(g)
	await get_tree().process_frame
	if swap != "":
		GameState.equip_id("weapon_l", "scrap_rifle")
		GameState.equip_id("weapon_r", "buzz_saw")
		g.refresh_all()
		slot = ""
		if swap == "after":
			g.swap_arms()
	if mode == "workshop":
		g.set_mode("workshop")
		g.workshop_panel.show_tab(tab)
	elif slot != "":
		g.select_slot(slot)
	if tooltip:
		# Show the hover tooltip of the first unequipped stash weapon, as the game would.
		for u in g.stash_panel.visible_uids():
			if not GameState.is_equipped(u) and (tip_part == "" or String(GameState.get_instance(u)["id"]) == tip_part):
				var tip: Control = preload("res://scripts/garage/part_tooltip.gd").make_control(u, slot if slot != "" else "weapon_r")
				var pc := PanelContainer.new()
				pc.theme = preload("res://scripts/garage/garage_style.gd").theme()
				pc.add_theme_stylebox_override("panel", pc.theme.get_stylebox("panel", "TooltipPanel"))
				pc.add_child(tip)
				pc.position = Vector2(get_viewport().get_visible_rect().size.x - 760, 200)
				var layer := CanvasLayer.new()
				layer.layer = 10
				add_child(layer)
				layer.add_child(pc)
				break
	for f in 40:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(out))
	print("saved ", out, " ", img.get_size())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	get_tree().quit(0)
