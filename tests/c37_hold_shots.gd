extends Node
## C37 screenshots: a Buzz Saw stored inside the stashed Light Frame stays
## visible. Shots (user arg --shot=stash|loadout|bay, --out=/abs/path.png):
##   stash   - Build stash card marked IN HOLD, with its tooltip
##   loadout - loading a saved loadout takes the saw out of the hold
##   bay     - Salvage Bay stash lists it with a Take out button
## Needs a real renderer:
##   xvfb-run -a godot --path . --rendering-driver opengl3 res://tests/c37_hold_shots.tscn -- --shot=stash --out=/tmp/x.png

const GarageScript := preload("res://scripts/garage/garage.gd")


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	var shot := "stash"
	var out := "/tmp/c37.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	GameState.save_path = "user://c37_shots_save.json"
	LootVault.save_path = "user://c37_shots_loot.json"
	Customize.save_path = "user://c37_shots_custom.json"
	GameState.new_game()
	LootVault.new_game()
	Customize.save_loadout(0)
	# Playtest repro (BUILDER-9): swap to the Brawler Hull, then store the
	# Buzz Saw inside the loose Light Frame.
	var frame_uid := String(GameState.equipped["chassis"])
	var saw_uid := String(GameState.equipped["weapon_r"])
	GameState.equip("chassis", String(GameState.instances_of("brawler_hull")[0]["uid"]))
	GameState.equip("weapon_r", "")
	var saw := GameState.remove_part(saw_uid)
	Holds.put(GameState.get_instance(frame_uid), {"kind": "part", "id": "buzz_saw", "ref": saw, "size": InvItems.part_size("buzz_saw")})
	GameState.save_game()
	if shot == "bay":
		var bay: Node = load("res://scripts/loot/salvage_bay.gd").new()
		add_child(bay)
		await _frames(4)
		bay.tabs.current_tab = 0
		bay.refresh()
		await _frames(20)
		await _save(out)
		return
	var g: Node = GarageScript.new()
	add_child(g)
	var coach := g.get_node_or_null("TrainingCoach")
	if coach:
		coach.queue_free()   # keep the first-shift foreman card out of the picture
	await _frames(3)
	if shot == "loadout":
		# Tooltip as it read before the click (saw shown "in hold", not
		# MISSING), then the click's result in the message bar.
		var tip_text := String(g.loadout_panel.call("_summary", Customize.get_loadout(0)))
		g.loadout_panel.load_slot(0)
		g.refresh_all()
		_overlay(Label.new(), "Loadout 1 tooltip before the click:\n" + tip_text)
	else:
		g.select_slot("weapon_r")
		_overlay(preload("res://scripts/garage/part_tooltip.gd").make_control(saw_uid, "weapon_r"), "")
	await _frames(40)
	await _save(out)


func _overlay(c: Control, text: String) -> void:
	if c is Label:
		(c as Label).text = text
	var pc := PanelContainer.new()
	pc.theme = preload("res://scripts/garage/garage_style.gd").theme()
	pc.add_theme_stylebox_override("panel", pc.theme.get_stylebox("panel", "TooltipPanel"))
	pc.add_child(c)
	pc.position = Vector2(get_viewport().get_visible_rect().size.x - 1180, 200)
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	layer.add_child(pc)


func _save(out: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	for p in [GameState.save_path, LootVault.save_path, Customize.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)
