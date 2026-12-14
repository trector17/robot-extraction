extends Node
## C71 screenshots: the hangar's Firing Range booth (link chair, report
## screen) and the test lane (scoreboard with DPS, per-arm damage, heat).
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
##     godot --path . --rendering-driver opengl3 --resolution 1600x900 res://tests/visual/c71_shots.tscn -- --shot=booth --out=/abs/x.png
## Shots: booth, screen, lane.

const HubScript := preload("res://scripts/hub/hub.gd")


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(out: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	get_tree().quit(0)


func _run() -> void:
	var shot := "booth"
	var out := "/tmp/shot.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://c71_shots_save.json"
	LootVault.save_path = "user://c71_shots_loot.json"
	HubState.set("save_path", "user://c71_shots_hub.json")
	Customize.save_path = "user://c71_shots_custom.json"
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	HomeBase.debug_unlock_all()
	if shot == "lane":
		await _lane(out)
		return
	# A finished session so the booth screen has a report.
	var s := RangeStats.new(5.0)
	for i in 40:
		s.shot("weapon_l", i * 0.25)
		if i % 4 != 0:
			s.hit("weapon_l", 9.5, i * 0.25)
		if i % 3 == 0:
			s.shot("weapon_r", i * 0.25)
			s.hit("weapon_r", 18.0, i * 0.25 + 0.1, i == 30)
		s.heat(minf(100.0, i * 3.0), i * 3.0 >= 100.0)
	s.kill()
	s.kill()
	var sm := s.summary(10.5, {"weapon_l": PartDB.part_name(String(GameState.loadout.get("weapon_l", ""))), "weapon_r": PartDB.part_name(String(GameState.loadout.get("weapon_r", "")))})
	HubState.flags["range"] = {"last": sm, "best_dps": sm["peak_dps"], "sessions": 3}
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	var room := hub.get_node_or_null("BaseRoom") as HubBaseRoom
	var sl := room.hangar.slot("firing_range")
	var booth: HomeFiringRange = null
	for c in sl.content.get_children():
		if c is HomeFiringRange and not c.is_queued_for_deletion():
			booth = c
	hub.pilot.global_position = booth.to_global(Vector3(-2.5, 0, 4.0))
	await _frames(4)
	if shot == "screen":
		hub.focus_view(self, Hub.view(booth.to_global(Vector3(0.0, 1.6, 1.3)), booth.to_global(Vector3(0, 1.65, -1.4))), "", Callable(), 0.1)
	else:
		hub.focus_view(self, Hub.view(booth.to_global(Vector3(1.2, 2.0, 4.3)), booth.to_global(Vector3(-0.1, 1.3, -0.6))), "", Callable(), 0.1)
	await _frames(40)
	await _save(out)


func _lane(out: String) -> void:
	var w := FiringRangeWorld.new()
	add_child(w)
	await _frames(10)
	w.player.controls_enabled = false
	# Pick the 15 m post and work it over with both arms for a few seconds.
	var tgt: RangeTarget = null
	for t in w.targets:
		if t.label_text == "15 M":
			tgt = t
	w.player.global_position = Vector3(-3.6, 0.3, 1.0)
	for i in 150:
		w.player.heat = minf(w.player.heat, 70.0)
		for gun in ["weapon_l", "weapon_r"]:
			if w.player.parts.has(gun):
				w.player.fire_weapon(gun, tgt.chest_point())
		w.player.hit_weapon_slot = "weapon_r"
		if i % 6 == 0:
			tgt.take_hit("chassis", 6.0, "cutting", w.player)  # the saw's share at range (it can't reach in a still shot)
		w.player.hit_weapon_slot = ""
		await get_tree().physics_frame
	await _frames(20)
	await _save(out)
