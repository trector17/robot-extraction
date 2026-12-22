class_name QualityGovernor
extends Node
## Steps the graphics preset down by itself when the frame rate stays low,
## so a weak PC does not have to dig through the settings to get a playable
## game. Child of the Settings autoload.
##
## Rules (Tyler 12/22: lag report cause 3):
## - Only a level the player did not pick is touched (Settings "gfx_auto").
##   Picking a preset or any quality option turns it off for good.
## - It only ever goes down, one preset at a time (Ultra, High, Medium, Low).
##   It never raises quality again, so it cannot flip back and forth.
## - Only sustained slowness counts: BAD_WINDOWS windows of WINDOW_S seconds
##   in a row under LOW_FPS. Loading, scene changes, the pause menu, an
##   unfocused window and a player frame cap below 50 never count.
## - After a step there is a COOLDOWN_S pause before it can judge again.
## - It says so once, small, at the bottom edge of the screen (never the
##   centre, never in the way of a fight): "Graphics lowered to Medium ...".
##
## feed(dt) is the whole logic and takes real seconds, so tests drive it
## without a window.

const LOW_FPS := 45.0       # a window averaging under this is "bad"
const OK_FPS := 50.0        # a window at or over this clears the streak
const WINDOW_S := 8.0       # length of one measuring window
const BAD_WINDOWS := 2      # bad windows in a row before a step down
const WARMUP_S := 6.0       # ignored after a scene change, a pause or a step
const COOLDOWN_S := 40.0    # ignored after a step down
const HITCH_S := 0.25       # a frame longer than this is a load or a stall, not slowness
const NOTICE_S := 7.0

signal lowered(preset_index: int)

var _t := 0.0               # seconds in the current window
var _frames := 0
var _bad_streak := 0
var _hold := WARMUP_S       # seconds still to ignore
var _scene_id := 0
var _last_us := 0
var _was_paused := false
var steps_taken := 0
var last_window_fps := 0.0
var _layer: CanvasLayer
var _label: Label
var _tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_last_us = Time.get_ticks_usec()


func _process(_delta: float) -> void:
	# Real time, so slow-motion effects (Engine.time_scale) do not look like lag.
	var now := Time.get_ticks_usec()
	var dt := float(now - _last_us) / 1000000.0
	_last_us = now
	if DisplayServer.get_name() == "headless":
		return
	var tree := get_tree()
	var scene_id := tree.current_scene.get_instance_id() if tree.current_scene else 0
	if scene_id != _scene_id:
		_scene_id = scene_id
		restart(WARMUP_S)
	if tree.paused or not DisplayServer.window_is_focused():
		_was_paused = true
		return
	if _was_paused:
		_was_paused = false
		restart(WARMUP_S)   # coming back from the menu is a hitch, not slowness
		return
	var cap := Engine.max_fps
	if cap > 0 and cap < int(OK_FPS):
		return   # the player's own frame limit would read as lag
	feed(dt)


## Ignores the next `seconds` and forgets the measuring so far (the
## half-finished window and any bad-window streak), so two slow windows
## must both come from the same stretch of play.
func restart(seconds: float = WARMUP_S) -> void:
	_hold = maxf(_hold, seconds)
	_t = 0.0
	_frames = 0
	_bad_streak = 0


## One frame of `dt` real seconds. Returns true when it stepped the preset down.
func feed(dt: float) -> bool:
	if not _enabled():
		return false
	if _hold > 0.0:
		_hold -= dt
		return false
	if dt > HITCH_S:
		restart(2.0)   # a stall or a load: wait it out, do not count it
		return false
	_t += dt
	_frames += 1
	if _t < WINDOW_S:
		return false
	last_window_fps = float(_frames) / _t
	_t = 0.0
	_frames = 0
	if last_window_fps < LOW_FPS:
		_bad_streak += 1
	elif last_window_fps >= OK_FPS:
		_bad_streak = 0
	if _bad_streak < BAD_WINDOWS:
		return false
	_bad_streak = 0
	return _step_down()


func _enabled() -> bool:
	var s := get_parent()
	return s != null and s.has_method("can_auto_lower") and bool(s.call("can_auto_lower"))


func _step_down() -> bool:
	var s := get_parent()
	var i := int(s.call("auto_lower"))
	if i < 0:
		return false
	steps_taken += 1
	_hold = COOLDOWN_S
	lowered.emit(i)
	var names: Array = s.get("GFX_PRESETS")
	show_notice("Graphics lowered to %s to keep the game smooth. You can change this in Settings > Graphics." % String(names[i]))
	return true


## A small dim line at the bottom edge of the screen, away from the centre
## and from the raid HUD's alert lanes. Fades out by itself.
func show_notice(text: String) -> void:
	if _layer == null:
		_layer = CanvasLayer.new()
		_layer.layer = 110
		add_child(_layer)
		_label = Label.new()
		_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_label.offset_top = -12.0
		_label.offset_bottom = -12.0
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.add_theme_font_size_override("font_size", 13)
		_label.add_theme_color_override("font_color", Color(0.78, 0.84, 0.88))
		_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		_label.add_theme_constant_override("outline_size", 4)
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_layer.add_child(_label)
	_label.text = text
	_label.modulate.a = 0.0
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_label, "modulate:a", 1.0, 0.4)
	_tween.tween_interval(NOTICE_S)
	_tween.tween_property(_label, "modulate:a", 0.0, 1.2)
