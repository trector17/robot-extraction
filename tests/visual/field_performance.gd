extends PanelContainer
## Optional viewer panel. Add to the overlay root, then call toggle() from
## a viewer key. A second press closes the report. Nothing is saved.
## Measures elapsed time between completed Godot draw callbacks, including
## frame caps, VSync and CPU stalls. These intervals are not GPU timings.

const BOLD := preload("res://art/barlow/BarlowCondensed-Black.ttf")
const REGULAR := preload("res://art/barlow/BarlowCondensed-SemiBold.ttf")
const WARMUP_US := 2_000_000
const SAMPLE_US := 8_000_000
const REFRESH_US := 250_000


class Interval:
	var warmup_until := -1
	var last := -1
	var elapsed := 0
	var times := PackedInt64Array()
	var _draws := 0
	var _objects := 0
	var _primitives := 0
	var _counts_available := true

	func record(now: int, counters: Vector3i) -> void:
		if warmup_until < 0:
			warmup_until = now + WARMUP_US
		if now < warmup_until or elapsed >= SAMPLE_US:
			return
		# The first draw after warm-up sets the boundary. No interval that
		# includes loading or warm-up time enters the sample.
		if last >= 0 and now > last:
			times.append(now - last)
			elapsed += now - last
			_draws += counters.x
			_objects += counters.y
			_primitives += counters.z
			if counters.x < 0 or counters.y < 0 or counters.z < 0 or counters == Vector3i.ZERO:
				_counts_available = false
		last = maxi(last, now)

	func stats(rolling: bool) -> Dictionary:
		if times.is_empty():
			return {}
		var duration := elapsed
		var first := 0
		if rolling:
			# Use whole intervals covering the latest second, including a
			# long frame straddling its start. Keep that frame in the report.
			duration = 0
			first = times.size()
			while first > 0 and duration < 1_000_000:
				first -= 1
				duration += times[first]
		var sorted := times.slice(first)
		sorted.sort()
		var n := sorted.size()
		# Nearest-rank percentiles of frame intervals, in milliseconds.
		var result := {"frames": n, "seconds": duration / 1e6, "fps": n * 1e6 / duration,
			"p50_ms": sorted[ceili(n * 0.50) - 1] / 1000.0,
			"p95_ms": sorted[ceili(n * 0.95) - 1] / 1000.0}
		if not rolling and _counts_available:
			result.mean_draws = float(_draws) / n
			result.mean_objects = float(_objects) / n
			result.mean_primitives = float(_primitives) / n
		return result


var _interval: Interval
var _report := {}
var _next_update := 0
var _focused := true
var _title: Label
var _speed: Label
var _times: Label
var _counts: Label


func _init() -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	# The viewer scales this 1600 × 900 canvas with its toolbars.
	position = Vector2(28, 104)
	custom_minimum_size.x = 278
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("0d161df0")
	panel.set_corner_radius_all(4)
	panel.set_content_margin_all(12)
	add_theme_stylebox_override("panel", panel)
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation", 2)
	add_child(stack)
	_title = _label(stack, BOLD, 21, Color("ffc354"))
	_speed = _label(stack, REGULAR, 24, Color("f4f1e8"))
	_times = _label(stack, REGULAR, 20, Color("86e2d7"))
	_counts = _label(stack, REGULAR, 19, Color("d0dbe0"))
	visibility_changed.connect(_visibility)
	get_window().size_changed.connect(restart)
	get_window().focus_exited.connect(_focus.bind(false))
	get_window().focus_entered.connect(_focus.bind(true))


func _label(stack: VBoxContainer, font: Font, points: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", color)
	stack.add_child(label)
	return label


func toggle() -> void:
	_report.clear()
	visible = not visible


func summary() -> Dictionary:
	return _report.duplicate()


func _focus(active: bool) -> void:
	_focused = active
	_visibility()


func _visibility() -> void:
	if not is_visible_in_tree():
		_stop()
	elif _report.is_empty():
		restart()


func restart() -> void:
	if not is_visible_in_tree():
		return
	_stop()
	_report.clear()
	_counts.hide()
	_times.text = "Elapsed time between frames"
	if DisplayServer.get_name() == "headless":
		_title.text = "FRAME SAMPLE"
		_speed.text = "Renderer unavailable"
	elif not _focused:
		_title.text = "SAMPLE INTERRUPTED"
		_speed.text = "Refocus to restart"
	else:
		_title.text = "WARMING UP"
		_speed.text = "8 s sample starts in 2 s"
		_interval = Interval.new()
		_next_update = 0
		RenderingServer.frame_post_draw.connect(_drawn)


func _stop() -> void:
	if RenderingServer.frame_post_draw.is_connected(_drawn):
		RenderingServer.frame_post_draw.disconnect(_drawn)
	_interval = null


func _exit_tree() -> void:
	_stop()


func _drawn() -> void:
	var now := Time.get_ticks_usec()
	# Global counters include the viewer UI and additional rendering passes.
	var totals := Vector3i(
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	_record(now, totals)


func _record(now: int, totals: Vector3i) -> void:
	_interval.record(now, totals)
	if _interval.elapsed >= SAMPLE_US:
		_report = _interval.stats(false)
		_stop()
		_show_stats(_report, true)
	elif now >= _next_update:
		_next_update = now + REFRESH_US
		if _interval.times.is_empty():
			_speed.text = "8 s sample starts in %.1f s" % (maxi(0, _interval.warmup_until - now) / 1e6)
		else:
			_show_stats(_interval.stats(true), false)


func _show_stats(data: Dictionary, done: bool) -> void:
	if data.frames < 20:
		_times.text = "Too few frames for reliable percentiles"
	else:
		_times.text = "P50  %.2f ms      P95  %.2f ms" % [data.p50_ms, data.p95_ms]
	if not done:
		_title.text = "SAMPLING    /    %.1f s left" % ((SAMPLE_US - _interval.elapsed) / 1e6)
		_speed.text = "%.1f FPS    /    last %.2f s" % [data.fps, data.seconds]
		return
	_title.text = "FRAME REPORT    /    %.2f s" % data.seconds
	_speed.text = "%.1f FPS    /    %d %s" % [data.fps, data.frames, "frame" if data.frames == 1 else "frames"]
	_counts.show()
	if data.has("mean_draws"):
		_counts.text = "Avg per frame    /    %.0f draw calls\n%.0f objects    /    %.0f primitives" % [
			data.mean_draws, data.mean_objects, data.mean_primitives]
	else:
		_counts.text = "Render counts unavailable"
