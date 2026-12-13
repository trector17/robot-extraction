extends Node
## C21 screenshots: the stash before and after fitting a mid-list part. The
## clicked card (highlighted) stays in the same spot after the equip.
##   xvfb-run -a godot --path . --rendering-driver opengl3 res://tests/c21_stash_order_shots.tscn -- --dir=/abs/dir/

const GarageScript := preload("res://scripts/garage/garage.gd")


func _ready() -> void:
	_run.call_deferred()


func _shot(path: String) -> void:
	for f in 20:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func _run() -> void:
	var dir := "res://docs/screenshots/"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	GameState.save_path = "user://c21_shots_save.json"
	GameState.new_game()
	for id in ["ion_laser", "slug_cannon", "power_fist", "brawler_hull", "reactor_core", "walker_legs", "heavy_treads", "scav_logic", "buzz_saw", "marksman_eye", "lookout_dome", "turtle_dome"]:
		if PartDB.parts.has(id):
			GameState.add_part(id, 0.8)
	var g: Node = GarageScript.new()
	add_child(g)
	await get_tree().process_frame
	var pick := ""
	for u in g.stash_panel.visible_uids():
		if String(GameState.get_instance(u)["id"]) == "heavy_treads" and not GameState.is_equipped(u):
			pick = u
	g.focus_part(pick)
	await get_tree().process_frame
	g.stash_panel.scroll.ensure_control_visible(g.stash_panel.cards[pick])
	await _shot(dir + "c21-stash-before-equip.png")
	var scroll_before: int = g.stash_panel.scroll.scroll_vertical
	g._on_card_clicked(pick)  # fit Heavy Treads: before C21 it jumped to the top
	g.focus_part(pick)
	await _shot(dir + "c21-stash-after-equip.png")
	print("scroll ", scroll_before, " -> ", g.stash_panel.scroll.scroll_vertical)
	print("order index ", g.stash_panel.visible_uids().find(pick))
	SafeSave.remove_all(GameState.save_path)
	get_tree().quit(0)
