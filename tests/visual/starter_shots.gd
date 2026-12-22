extends Node
## Capture the actual starter rig and garage lights at the chosen resolution.
## Run offscreen with a renderer and pass -- --dir=/tmp/lf07.

const BayView := preload("res://scripts/garage/bay_view.gd")

var _bay: BayView
var _dir := "user://starter_shots"
var _failed := false


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dir="):
			_dir = arg.trim_prefix("--dir=")
	if DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(_dir) != OK:
		push_error("Starter shots need an offscreen renderer and a writable output folder.")
		get_tree().quit(1)
		return
	_bay = BayView.new()
	add_child(_bay)
	_bay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bay.set_process(false)
	Customize.set_paint(RobotPaint.default_paint(), false)
	_build(PartDB.starter_loadout)
	for i in 9:
		await get_tree().process_frame  # allow the reflection probe to capture all sides
	await _shot("front", PI + 0.63, -0.22, 3.61, -0.103)
	await _shot("rear", -0.54, -0.294, 3.58, -0.095)
	await _shot("rifle", PI - 0.82, -0.211, 3.75, -0.082)
	await _shot("saw", PI * 1.505, -0.176, 3.78, -0.072)
	await _shot("visor", PI + 0.48, -0.258, 2.28, 0.62)
	var paint := RobotPaint.from_scheme("rust_runner")
	paint.number = "203"
	paint.emblem = "cog"
	Customize.set_paint(paint, false)
	_build(PartDB.starter_loadout)
	await _shot("repaint", PI + 0.56, -0.215, 3.85, -0.10)
	var mix := PartDB.starter_loadout.duplicate()
	mix.chassis = "brawler_hull"
	mix.head = "bucket_helm"
	mix.weapon_r = "scrap_rifle"
	_build(mix)
	await _shot("refit", PI + 0.57, -0.2, 4.45, -0.08)
	get_tree().quit(1 if _failed else 0)


func _build(loadout: Dictionary) -> void:
	_bay.rebuild(loadout)
	_bay.find_child("Anim", true, false).set_process(false)


func _shot(label: String, yaw: float, pitch: float, distance: float, offset: float) -> void:
	_bay.camera.v_offset = offset
	_bay._yaw = yaw
	_bay._pitch = pitch
	_bay._dist = distance
	_bay._update_camera()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var file := _dir.path_join(label + ".png")
	if image.save_png(file) != OK:
		_failed = true
		push_error("Could not write " + file)
	else:
		print("Saved ", file, " ", image.get_size())
