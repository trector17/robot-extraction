extends Node
## C106 screenshots: the mech bay stash window settling in (four frames of
## UiMotion.open in one strip, with the hovered DEPLOY button grown), and
## Settings > Accessibility with the new Reduce motion toggle.
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --rendering-driver opengl3 \
##     res://tests/visual/c106_shots.tscn -- --dir=/tmp/c106

const GarageScript := preload("res://scripts/garage/garage.gd")

var dir := "/tmp/c106"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _grab() -> Image:
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _save(img: Image, name: String) -> void:
	var path := dir.path_join("c106-%s.png" % name)
	img.save_png(path)
	print("saved ", path, " ", img.get_size())


func _find_button(n: Node, word: String) -> Button:
	if n is Button and (n as Button).text.to_upper().contains(word) and (n as Button).is_visible_in_tree():
		return n as Button
	for c in n.get_children():
		var b := _find_button(c, word)
		if b:
			return b
	return null


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	Settings.save_path = "user://c106_shots_settings.json"
	Settings.reset_all()
	GameState.save_path = "user://c106_shots_save.json"
	LootVault.save_path = "user://c106_shots_loot.json"
	GameState.new_game()
	LootVault.new_game()

	# 1) Mech bay: hover DEPLOY, then open the stash window and film it.
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(10)
	var dep := _find_button(g, "DEPLOY")
	if dep:
		dep.mouse_entered.emit()
	await get_tree().create_timer(0.2).timeout
	var shots: Array[Image] = []
	var labels := ["0 ms", "50 ms", "100 ms", "settled"]
	var screen: Control = g.call("open_inventory")
	# Freeze the open tween and step it by hand so each frame is exact.
	var tw: Tween = screen.get_meta("_ui_motion_tween") if screen.has_meta("_ui_motion_tween") else null
	if tw:
		tw.pause()
	var t_prev := 0.0
	for t in [0.001, 0.05, 0.10, UiMotion.OPEN_TIME + 0.05]:
		if tw and tw.is_valid():
			tw.custom_step(t - t_prev)
		t_prev = t
		await _frames(1)
		var im := await _grab()
		if t > UiMotion.OPEN_TIME:
			_save(im.duplicate() as Image, "stash-open-settled")
		shots.append(im)
	# 2x2 contact sheet at half size, with a frame label.
	var w := shots[0].get_width() / 2
	var h := shots[0].get_height() / 2
	var sheet := Image.create(w * 2 + 6, h * 2 + 6, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.05, 0.05, 0.06))
	for i in shots.size():
		var im: Image = shots[i]
		im.convert(Image.FORMAT_RGBA8)
		im.resize(w, h, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(im, Rect2i(0, 0, w, h), Vector2i((i % 2) * (w + 6), (i / 2) * (h + 6)))
	_save(sheet, "stash-open-motion")
	print("frames: ", labels)
	screen.emit_signal("closed")
	await _frames(20)

	# 2) Settings > Accessibility: Reduce motion toggle.
	PauseMenu.open_settings(4)
	await get_tree().create_timer(0.6, true, false, true).timeout
	await _frames(10)
	_save(await _grab(), "settings-reduce-motion")
	PauseMenu.close()
	await _frames(5)
	g.queue_free()
	await _frames(3)
	Settings.reset_all()
	get_tree().quit()
