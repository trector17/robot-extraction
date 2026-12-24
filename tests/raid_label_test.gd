extends Node
## Raid floating text must never swell up close (Tyler's Dec 23 recording:
## "WRECK: Brute", "CRATE LIFT" and "HACKING 41%" filled the screen centre).
## RaidLabel caps a label's apparent height by shrinking its scale up close and
## leaves it at full size from afar.
## Run headless:  godot --headless --path . res://tests/raid_label_test.tscn

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	print("== Raid label scale test ==")
	# Pure maths first.
	var line := 0.32  # a name tag line (pixel_size 0.008 x font 40)
	var far := RaidLabel.scale_for(60.0, line)
	var mid := RaidLabel.scale_for(8.0, line)
	var near := RaidLabel.scale_for(2.0, line)
	var touch := RaidLabel.scale_for(0.0, line)
	check(far == 1.0, "far away the label keeps its full size (%.2f)" % far)
	check(mid < 1.0 and mid > near, "closer shrinks it (%.2f > %.2f)" % [mid, near])
	check(touch >= RaidLabel.MIN_SCALE and touch <= 0.06, "right on top it is tiny but never zero (%.3f)" % touch)
	# Apparent height (degrees) of a line never passes the cap at any distance.
	var worst := 0.0
	for d in [0.5, 1.0, 2.0, 4.0, 8.0, 16.0, 40.0]:
		var apparent := rad_to_deg(atan(line * RaidLabel.scale_for(d, line) / d))
		worst = maxf(worst, apparent)
	check(worst <= RaidLabel.DEFAULT_MAX_DEG + 0.2, "a text line never looks taller than %.1f deg (worst %.2f)" % [RaidLabel.DEFAULT_MAX_DEG, worst])
	# The old giant extract sign: 72 px x 0.02 = 1.44 m per line.
	var pad_close := rad_to_deg(atan(1.44 * RaidLabel.scale_for(3.0, 1.44, 3.2) / 3.0))
	check(pad_close <= 3.4, "extract sign at 3 m is capped (%.2f deg)" % pad_close)

	# In the tree: a label follows the camera.
	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.pixel_size = 0.008
	l.font_size = 40
	l.text = "WRECK: Brute\n1 part to strip"
	l.position = Vector3(0, 0, -40)
	add_child(l)
	var rl := RaidLabel.attach(l)
	check(rl != null and l.get_node_or_null("RaidLabel") == rl, "attach adds one RaidLabel child")
	check(RaidLabel.attach(l) == rl and l.get_child_count() == 1, "attaching twice reuses it")
	await _frames(3)
	check(is_equal_approx(l.scale.x, 1.0), "40 m away: full size (%.2f)" % l.scale.x)
	check(not rl.is_processing(), "a label far past its cap distance is parked (no per-frame work)")
	l.position = Vector3(0, 0, -3)
	await get_tree().create_timer(0.4).timeout  # the waker looks at parked labels a few times a second
	await _frames(3)
	check(rl.is_processing(), "the waker restarts a label the camera came close to")
	var s3 := l.scale.x
	check(s3 < 0.5 and s3 > 0.1, "3 m away: shrunk (%.2f)" % s3)
	l.position = Vector3(0, 0, -1)
	await _frames(3)
	check(l.scale.x < s3, "1 m away: smaller still (%.2f)" % l.scale.x)
	l.position = Vector3(0, 0, -40)
	await _frames(3)
	check(is_equal_approx(l.scale.x, 1.0), "walking away restores full size (%.2f)" % l.scale.x)
	await get_tree().create_timer(0.1).timeout
	# A hidden label is left alone.
	l.position = Vector3(0, 0, -2)
	l.visible = false
	await _frames(3)
	check(is_equal_approx(l.scale.x, 1.0), "hidden label is not touched")

	# Every raid label site hooks it.
	for f in ["res://scripts/robot/enemy_robot.gd", "res://scripts/deploy/extract_point.gd", "res://scripts/loot/loot_container.gd", "res://scripts/loot/locked_crate.gd", "res://scripts/loot/dig_site.gd", "res://scripts/loot/locked_room.gd", "res://scripts/ai/enemy_drone.gd", "res://scripts/ai/ai_brain.gd", "res://scripts/events/event_fx.gd"]:
		check(FileAccess.get_file_as_string(f).contains("RaidLabel.attach("), "%s attaches RaidLabel" % f.get_file())
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
