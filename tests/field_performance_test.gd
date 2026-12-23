extends Node
## Drive the meter with known wall-clock timestamps. No GPU or long waits.
const Meter := preload("res://tests/visual/field_performance.gd")

var checks := 0
var failed := 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
	print("  PASS  " if ok else "  FAIL  ", label)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var overlay := CanvasLayer.new()
	add_child(overlay)
	var root := Control.new()
	overlay.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := Meter.new()
	root.add_child(panel)
	check(not panel.visible and panel.summary().is_empty()
		and not RenderingServer.frame_post_draw.is_connected(panel._drawn), "no sampling or UI by default")
	var ignores_input := true
	for control in [panel] + panel.find_children("*", "Control", true, false):
		ignores_input = ignores_input and control.mouse_filter == Control.MOUSE_FILTER_IGNORE
	check(ignores_input, "viewer mouse input passes through the entire panel")
	panel.toggle()
	if DisplayServer.get_name() == "headless":
		check(panel._interval == null and panel.summary().is_empty(), "headless leaves measurements unavailable")
	panel._stop()
	panel._interval = Meter.Interval.new()
	var start := 5_000_000_000
	panel._record(start, Vector3i.ZERO)
	panel._record(start + 1_999_999, Vector3i.ONE)
	var now := start + 2_070_000
	panel._record(now, Vector3i.ZERO)
	check(panel._interval.times.is_empty(), "skip the frame crossing the warm-up boundary")
	for i in 80:
		var early := i < 40
		now += 50_000 if early else 150_000
		panel._record(now, Vector3i(1000 if early else 2000, 530, 30_000_000))
		if i == 28:
			check(panel._times.text.contains("P95"), "a full rolling sample displays percentiles")
		if i == 78:
			var live := panel._interval.stats(true)
			check(panel.summary().is_empty() and live.frames == 7 and is_equal_approx(live.seconds, 1.05),
				"rolling window includes whole intervals and stays separate from the final report")
			check(is_equal_approx(live.fps, 7.0 / 1.05) and live.p50_ms == 150, "live FPS covers the latest second")
			check(panel._times.text.contains("Too few frames"), "a sparse rolling sample hides percentiles")
	var report := panel.summary()
	check(panel._interval == null and not RenderingServer.frame_post_draw.is_connected(panel._drawn),
		"collection stops automatically")
	check(report.frames == 80 and report.seconds == 8.0 and report.fps == 10.0, "rate uses frame count over elapsed time")
	check(report.p50_ms == 50 and report.p95_ms == 150, "nearest-rank percentiles use milliseconds")
	check(report.mean_draws == 1500 and report.mean_objects == 530 and report.mean_primitives == 30_000_000,
		"mean render counters exclude warm-up and handle sums above 32 bits")
	report.clear()
	check(panel.summary().frames == 80, "reading a summary cannot mutate it")
	await get_tree().process_frame
	await get_tree().process_frame
	check(panel.position == Vector2(28, 104) and panel.size.x <= 350 and panel.size.y <= 200,
		"report fits below the top controls on the viewer canvas")
	panel._focus(false)
	panel._focus(true)
	check(not panel.summary().is_empty(), "completed result survives a focus change")
	panel.toggle()
	check(not panel.visible and panel.summary().is_empty(), "close discards the report")
	panel.toggle()
	panel._stop()
	panel._interval = Meter.Interval.new()
	panel._record(0, Vector3i.ONE)
	panel._record(2_000_000, Vector3i.ONE)
	panel._record(2_075_000, Vector3i.ZERO)
	panel._record(10_300_000, Vector3i.ZERO)
	report = panel.summary()
	check(report.frames == 2 and report.seconds == 8.3 and report.p95_ms == 8225.0,
		"a stall stays in the measured interval, including overshoot")
	check(not report.has("mean_draws") and panel._counts.text.contains("unavailable"), "missing counters stay unreported")
	check(panel._times.text.contains("Too few frames"), "a very short sample does not imply stable percentiles")
	panel._show_stats({"fps": 0.1, "seconds": 10.0, "frames": 1, "p50_ms": 10000.0, "p95_ms": 10000.0}, true)
	check(panel._speed.text.ends_with("1 frame"), "one long frame is identified in the report")
	panel.toggle()
	panel.toggle()
	panel._stop()
	panel._interval = Meter.Interval.new()
	panel._record(0, Vector3i.ONE)
	panel._focus(false)
	check(panel._interval == null and panel.summary().is_empty(), "loss of focus interrupts a pending sample")
	panel._focus(true)
	panel._stop()
	panel._interval = Meter.Interval.new()
	overlay.hide()
	check(panel._interval == null and panel.summary().is_empty(), "hiding the viewer UI drops an incomplete sample")
	overlay.free()
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed else 0)
