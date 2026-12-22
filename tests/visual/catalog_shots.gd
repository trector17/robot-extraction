extends Node
## Capture the Parts Lab from the real game on a private display.
## -- --dir=OUT [--shots=lab,chip,core] [--builds=1,4,8 | --builds=all]

const LAB := preload("res://scenes/catalog_playtest.tscn")
const Lab := preload("res://scripts/dev/catalog_playtest.gd")
const PREVIEWS := ["lab", "chip", "arms", "core", "helper", "drive", "solo", "range"]

var _lab: Lab
var _dir := "user://catalog_shots"
var _failed := false


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var shots := PackedStringArray(PREVIEWS)
	var builds := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dir="):
			_dir = arg.trim_prefix("--dir=")
		elif arg.begins_with("--shots="):
			shots = arg.trim_prefix("--shots=").split(",", false)
		elif arg.begins_with("--builds="):
			builds = arg.trim_prefix("--builds=").split(",", false)
	if builds.has("all"):
		builds.clear()
		for i in Lab.Presets.BUILDS.size():
			builds.append(str(i))
	if DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(_dir) != OK:
		push_error("Catalog shots need an offscreen renderer and a writable output folder.")
		get_tree().quit(1)
		return
	_lab = LAB.instantiate()
	add_child(_lab)
	for i in 9:
		await get_tree().process_frame
	for label in shots:
		match label:
			"lab": _lab.load_preset(1)
			"chip":
				_lab.load_preset(7)
				_lab.show_slot("chip")
			"arms":
				_lab.load_preset(6)
				_lab.show_slot("weapon_r")
			"core":
				_lab.load_preset(4)
				_lab.show_slot("core")
			"helper":
				_lab.load_preset(3)
				_lab.show_slot("companion")
				_lab.fit_part("comp_hound_legs")
			"drive":
				_lab.load_preset(5)
				_lab.show_slot("legs")
				_lab.show_single(true)
			"solo":
				_lab.load_preset(26)
				_lab.show_slot("weapon_r")
				_lab.show_single(true)
			"range":
				_lab.load_preset(1)
				_lab._drive_or_return()
				for i in 15:
					await get_tree().physics_frame
		await _shot(label)
		if _lab.lane:
			_lab._back()
	if not builds.is_empty():
		_lab._toggle_focus()
		for i in builds:
			_lab.load_preset(int(i))
			await _shot(_lab.build.chassis)
	get_tree().quit(1 if _failed else 0)


func _shot(label: String) -> void:
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := _dir.path_join(label + ".png")
	if image.save_png(path) != OK:
		push_error("Could not write " + path)
		_failed = true
	else:
		print("Saved ", label, " ", image.get_size(), " bay ", _lab.bay.viewport.size, " window ", get_viewport().get_visible_rect().size)
