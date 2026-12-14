extends Node
## C79 screenshots: the builder stats panel with 2/3/4-piece set tiers, and
## a part tooltip whose part would lift a set to its 4-piece tier.
##   godot --path . --resolution 1600x900 res://tests/visual/c79_shots.tscn -- --out=/tmp/c79 --shot=stats
## --shot= stats | tooltip

const GarageScript := preload("res://scripts/garage/garage.gd")
const Tooltip := preload("res://scripts/garage/part_tooltip.gd")
const Style := preload("res://scripts/garage/garage_style.gd")

var out := "/tmp/c79"
var shot := "stats"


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


func _run() -> void:
	GameState.save_path = "user://c79_shots_save.json"
	HubState.save_path = "user://c79_shots_hub.json"
	LootVault.save_path = "user://c79_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HomeBase.debug_unlock_all()
	var fit := {"chassis": "kiln_hull", "head": "kiln_crest", "core": "furnace_heart", "legs": "heavy_treads",
		"weapon_l": "scrap_rifle", "weapon_r": "power_fist", "chip": "red_mist"}
	if shot == "tooltip":
		fit["chip"] = ""
	for slot in fit:
		if String(fit[slot]) == "":
			GameState.equip(slot, "")
			continue
		var u := GameState.add_part(String(fit[slot]), 0.95)
		GameState.equip(slot, u)
	var spare := GameState.add_part("red_mist", 1.0) if shot == "tooltip" else ""
	for id in ["searing_edge", "brawler_jaw", "ion_whisper", "salvage_savant", "bastion_cupola", "oracle_halo"]:
		GameState.add_part(id, 0.9)
	GameState.scrap = 900
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	g.select_slot("chip" if shot == "tooltip" else "weapon_l")
	if shot == "tooltip":
		var tip: Control = Tooltip.make_control(spare, "chip")
		var pc := PanelContainer.new()
		pc.theme = Style.theme()
		pc.add_theme_stylebox_override("panel", pc.theme.get_stylebox("panel", "TooltipPanel"))
		pc.add_child(tip)
		pc.position = Vector2(get_viewport().get_visible_rect().size.x - 720, 120)
		var layer := CanvasLayer.new()
		layer.layer = 10
		add_child(layer)
		layer.add_child(pc)
	await _frames(30)
	if shot == "stats":
		# Scroll the left column down to the budgets, stat tiles and set bonuses.
		var sc: Node = (g.stats_panel as Node).get_parent()
		while sc != null and not (sc is ScrollContainer):
			sc = sc.get_parent()
		if sc != null:
			(sc as ScrollContainer).ensure_control_visible(g.stats_panel.sets_text)
			(sc as ScrollContainer).scroll_vertical = 100000
	await _frames(30)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/c79-%s.png" % [out, shot])
	print("saved ", shot, " ", img.get_size())
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)
