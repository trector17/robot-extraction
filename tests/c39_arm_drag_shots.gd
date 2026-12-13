extends "res://tests/arm_drag_test.gd"
## C39 screenshots: the arm-to-arm drag in the mech bay, driven by the same
## real mouse events as tests/arm_drag_test.gd. Before, mid-drag (preview
## over the right arm), after.
##
## VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##   godot --path . --rendering-driver opengl3 res://tests/c39_arm_drag_shots.tscn

const OUT := "/mnt/project-files/screenshots/builder/"
var _shot_mid := true


func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT)
	var img := get_viewport().get_texture().get_image()
	img.save_png(OUT.path_join("c39-%s.png" % name))
	print("saved c39-", name)


func _before_arm_drag(_garage: Node) -> void:
	await _snap("1-before-drag")


func _after_arm_drag(_garage: Node) -> void:
	await _snap("3-after-drag")


func drag(a: Vector2, b: Vector2, steps: int = 12) -> void:
	if not _shot_mid:
		await super(a, b, steps)
		return
	_shot_mid = false
	_button(a, true)
	await _frames(2)
	var last := a
	for i in range(1, steps + 1):
		var p := a.lerp(b, float(i) / steps)
		_motion(last, p)
		last = p
		await _frames(1)
	await _snap("2-mid-drag")
	_button(b, false)
	await _frames(3)
