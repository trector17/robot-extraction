class_name BugReport
extends Node
## F8 bug-report bundle (C56). Lives under the PauseMenu autoload, so it
## works on every screen (hub, mech bay, runs, the Ring, the pause menu).
##
##   F8 (pad: hold View/Back + press Start)  writes a bundle to
##       user://bug_reports/<timestamp>/ and shows a toast with the path
##   Shift+F8                                 opens the newest bundle folder
##
## A bundle holds: screenshot.png, report.txt (build stamp, scene, player
## position and zone, recent errors, file list), report.json (the same as
## data, including the graphics settings in words), log.txt (last 200 engine
## log lines), run_log.txt (the C18 run log history when a HUD is up),
## errors.txt, settings.json (every setting, graphics included), godot.log (the
## engine's session log file, when file logging is on) and saves/ (copies of
## every progress save, with its .bak, at the paths SafeSave writes). Nothing
## is uploaded: the tester attaches the folder to their report.
##
## Also owns the optional faint in-game build stamp (Settings > Interface >
## "Show build stamp").

const ROOT_DIR := "user://bug_reports/"
const LOG_LINES := 200
const ERROR_LINES := 50
const TOAST_SECONDS := 7.0

## Var so tests can write elsewhere.
static var root_dir: String = ROOT_DIR
## Ring buffers filled by the engine logger (any thread).
static var _lines: Array[String] = []
static var _errors: Array[String] = []
static var _mutex := Mutex.new()
static var _logger: Logger = null

var last_dir: String = ""
var _layer: CanvasLayer
var _toast: Label
var _stamp: Label
var _toast_id: int = 0
var _back_held: bool = false


## Captures every printed line, warning and error into the ring buffers.
class RingLogger extends Logger:
	func _log_message(message: String, error: bool) -> void:
		for l in message.strip_edges(false, true).split("\n"):
			BugReport._push(("[stderr] " if error else "") + l, false)

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		var kind: String = ["ERROR", "WARNING", "SCRIPT ERROR", "SHADER ERROR"][clampi(error_type, 0, 3)]
		var text := "%s: %s" % [kind, rationale if rationale != "" else code]
		text += "  (%s:%d %s)" % [file, line, function]
		BugReport._push(text, true)


static func _push(text: String, is_error: bool) -> void:
	var stamp := Time.get_time_string_from_system()
	_mutex.lock()
	_lines.append("%s %s" % [stamp, text])
	if _lines.size() > LOG_LINES:
		_lines.pop_front()
	if is_error:
		_errors.append("%s %s" % [stamp, text])
		if _errors.size() > ERROR_LINES:
			_errors.pop_front()
	_mutex.unlock()


## Starts capturing the log (idempotent).
static func install_logger() -> void:
	if _logger == null:
		_logger = RingLogger.new()
		OS.add_logger(_logger)


static func recent_lines() -> Array[String]:
	_mutex.lock()
	var a := _lines.duplicate()
	_mutex.unlock()
	return a


static func recent_errors() -> Array[String]:
	_mutex.lock()
	var a := _errors.duplicate()
	_mutex.unlock()
	return a


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	install_logger()
	_layer = CanvasLayer.new()
	_layer.layer = 121
	add_child(_layer)
	_toast = Label.new()
	_toast.name = "BugReportToast"
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_font_size_override("font_size", 16)
	_toast.add_theme_color_override("font_color", Color(0.55, 0.95, 1.0))
	_toast.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast.add_theme_constant_override("outline_size", 5)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.02, 0.05, 0.07, 0.88)
	bg.border_color = Color(0.35, 0.95, 1.0, 0.6)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(6)
	bg.set_content_margin_all(10)
	_toast.add_theme_stylebox_override("normal", bg)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 70)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.visible = false
	_layer.add_child(_toast)
	_stamp = BuildInfo.corner_label(11, 0.35)
	_stamp.name = "InGameBuildStamp"
	_layer.add_child(_stamp)
	Settings.changed.connect(func(k: String) -> void:
		if k == "show_build_stamp":
			_refresh_stamp())
	# The stamp names the economy profile: SaveProfile.switch_to() (pause menu
	# profile picker) reloads the saves and fires HubState.profile_changed.
	var hub := get_node_or_null("/root/HubState")
	if hub and hub.has_signal("profile_changed"):
		hub.connect("profile_changed", _refresh_stamp)
	_refresh_stamp()


func _refresh_stamp() -> void:
	_stamp.text = BuildInfo.stamp()
	_stamp.visible = bool(Settings.get_value("show_build_stamp"))


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_F8:
		get_viewport().set_input_as_handled()
		if (event as InputEventKey).shift_pressed:
			open_folder()
		else:
			capture()
		return
	if event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		if jb.button_index == JOY_BUTTON_BACK:
			_back_held = jb.pressed
		elif jb.button_index == JOY_BUTTON_START and jb.pressed and _back_held:
			get_viewport().set_input_as_handled()  # the chord must not open the pause menu
			capture()


## Hotkey entry: grabs the frame on screen and writes the bundle.
func capture() -> String:
	var img: Image = null
	if DisplayServer.get_name() != "headless":
		var tex := get_viewport().get_texture()
		img = tex.get_image() if tex else null
	var dir := write_report(img)
	if dir != "":
		_show_toast("Bug report saved: %s\nAttach this folder to your report.  Shift+F8 opens it." % ProjectSettings.globalize_path(dir))
	else:
		_show_toast("Bug report could not be written (see the log).")
	return dir


## Opens the newest bundle folder (or the bug_reports folder) in the OS.
func open_folder() -> void:
	var d := last_dir if last_dir != "" else root_dir
	DirAccess.make_dir_recursive_absolute(d)
	OS.shell_open(ProjectSettings.globalize_path(d))


func _show_toast(text: String) -> void:
	_toast_id += 1
	var id := _toast_id
	_toast.text = text
	_toast.visible = true
	get_tree().create_timer(TOAST_SECONDS, true, false, true).timeout.connect(func() -> void:
		if id == _toast_id:
			_toast.visible = false)


# ------------------------------------------------------------------ bundle
## Writes a bundle and returns its folder ("" on failure). img may be null
## (headless): the report then says there is no screenshot.
func write_report(img: Image = null) -> String:
	var t := Time.get_datetime_dict_from_system()
	var stamp := "%04d-%02d-%02d_%02d-%02d-%02d" % [t.year, t.month, t.day, t.hour, t.minute, t.second]
	var dir := root_dir.path_join(stamp)
	var n := 2
	while DirAccess.dir_exists_absolute(dir):
		dir = root_dir.path_join("%s_%d" % [stamp, n])
		n += 1
	if DirAccess.make_dir_recursive_absolute(dir.path_join("saves")) != OK:
		push_error("BugReport: cannot create %s" % dir)
		return ""
	var files: Array[String] = []
	if img != null and not img.is_empty() and img.save_png(dir.path_join("screenshot.png")) == OK:
		files.append("screenshot.png")
	var data := collect()
	data["time"] = Time.get_datetime_string_from_system(false, true)
	_write(dir.path_join("log.txt"), "\n".join(recent_lines()) + "\n")
	files.append("log.txt")
	_write(dir.path_join("errors.txt"), "\n".join(recent_errors()) + "\n")
	files.append("errors.txt")
	var run_log: Array = data.get("run_log", [])
	if not run_log.is_empty():
		_write(dir.path_join("run_log.txt"), "\n".join(run_log) + "\n")
		files.append("run_log.txt")
	_write(dir.path_join("settings.json"), JSON.stringify(Settings.values, "  ", true))
	files.append("settings.json")
	# The engine's own log file for this session (full history, if file logging is on).
	var engine_log := String(ProjectSettings.get_setting("debug/file_logging/log_path", "user://logs/godot.log"))
	if FileAccess.file_exists(engine_log) and DirAccess.copy_absolute(engine_log, dir.path_join("godot.log")) == OK:
		files.append("godot.log")
	for p in save_paths():
		for f in [p, p + SafeSave.BAK]:
			if FileAccess.file_exists(f) and DirAccess.copy_absolute(f, dir.path_join("saves").path_join(f.get_file())) == OK:
				files.append("saves/" + f.get_file())
	data["files"] = files
	data.erase("run_log")
	_write(dir.path_join("report.json"), JSON.stringify(data, "  ", false))
	_write(dir.path_join("report.txt"), summary_text(data))
	last_dir = dir
	print("Bug report saved: ", ProjectSettings.globalize_path(dir))
	return dir


static func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(text)
		f.close()


## Every save file the game writes for the active profile (through SafeSave),
## plus the profile choice.
func save_paths() -> Array[String]:
	var out: Array[String] = []
	for n in ["GameState", "HubState", "LootVault", "Customize", "Settings"]:
		var node := get_tree().root.get_node_or_null(n)
		if node and node.get("save_path") != null:
			out.append(String(node.get("save_path")))
	out.append(SaveProfile.choice_path)
	return out


## Everything the report says, as data.
func collect() -> Dictionary:
	var b := BuildInfo.info()
	var d := {
		"build": {"stamp": BuildInfo.stamp(), "version": b["version"], "commit": b["commit"],
			"date": b["date"], "branch": b["branch"], "source": b["source"]},
		"profile": SaveProfile.active(),
		"playtest_bankroll": PlaytestMode.enabled(),
		"engine": Engine.get_version_info().get("string", ""),
		"os": "%s (%s)" % [OS.get_name(), OS.get_version()],
		"window": str(DisplayServer.window_get_size()) if DisplayServer.get_name() != "headless" else "headless",
		"pilot_level": HomeBase.pilot_level(),
		"graphics": graphics_summary(),
		"errors": recent_errors(),
	}
	var tree := get_tree()
	var main := tree.current_scene
	var cur: Variant = main.get("current") if main else null
	var scene: Node = cur if cur is Node else main
	d["scene"] = String(scene.name) if scene else "?"
	d["paused"] = tree.paused
	var world := RunGuard.live_world(tree)
	var w: Node = world if world else scene
	if w:
		for k in ["map_id", "player_zone", "junk_run", "run_over"]:
			if w.get(k) != null:
				d[k] = w.get(k)
		var body: Variant = w.get("player")
		if not (body is Node3D):
			body = w.get("pilot")
		if body is Node3D and is_instance_valid(body):
			var p := (body as Node3D).global_position
			d["player_pos"] = [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)]
		var hud: Variant = w.get("hud")
		if hud is Object and is_instance_valid(hud) and (hud as Object).get("log_history") is Array:
			var rl: Array = []
			for e in (hud as Object).get("log_history"):
				rl.append("%6.1fs [%s] %s" % [float(e.get("t", 0)) / 1000.0, String(e.get("cat", "")), String(e.get("text", ""))] if e is Dictionary else str(e))
			d["run_log"] = rl
	return d


## The graphics settings in words (preset, quality levels, display), so a
## report says what the tester saw without reading settings.json.
static func graphics_summary() -> Dictionary:
	var v := func(k: String) -> Variant: return Settings.get_value(k)
	var pick := func(names: Array, k: String) -> String:
		var i := int(v.call(k))
		return String(names[i]) if i >= 0 and i < names.size() else str(i)
	var cap := int(v.call("fps_cap"))
	var fps: int = Settings.FPS_CAPS[cap] if cap >= 0 and cap < Settings.FPS_CAPS.size() else 0
	return {
		"preset": pick.call(Settings.GFX_PRESETS, "gfx_preset"),
		"postfx": pick.call(Settings.POSTFX_LEVELS, "postfx"),
		"vfx": pick.call(Settings.QUALITY_LEVELS, "vfx"),
		"draw_distance": pick.call(Settings.DRAW_LEVELS, "draw_distance"),
		"shadows": pick.call(Settings.SHADOW_LEVELS, "shadows"),
		"msaa": pick.call(Settings.MSAA_LEVELS, "msaa"),
		"screen_aa": pick.call(Settings.SCREEN_AA_LEVELS, "screen_aa"),
		"render_scale": float(v.call("render_scale")),
		"window_mode": pick.call(Settings.WINDOW_MODES, "window_mode"),
		"resolution": pick.call(Settings.RESOLUTION_LABELS, "resolution"),
		"vsync": bool(v.call("vsync")),
		"fps_cap": "Off" if fps == 0 else str(fps),
	}


static func summary_text(d: Dictionary) -> String:
	var b: Dictionary = d.get("build", {})
	var s := "SCRAPLINE BUG REPORT\n====================\n"
	s += "Build:   %s\n" % String(b.get("stamp", ""))
	s += "Branch:  %s  (commit source: %s)\n" % [String(b.get("branch", "")), String(b.get("source", ""))]
	s += "Time:    %s\n" % String(d.get("time", ""))
	s += "Engine:  %s   OS: %s   Window: %s\n" % [d.get("engine", ""), d.get("os", ""), d.get("window", "")]
	s += "Profile: %s   Playtest bankroll: %s\n" % [d.get("profile", ""), d.get("playtest_bankroll", false)]
	s += "\nScene:   %s%s\n" % [d.get("scene", ""), "  (paused)" if bool(d.get("paused", false)) else ""]
	if d.has("map_id"):
		s += "Map:     %s   Zone: %s   Junk run: %s\n" % [d.get("map_id", ""), d.get("player_zone", ""), d.get("junk_run", false)]
	if d.has("player_pos"):
		s += "Player:  %s\n" % str(d["player_pos"])
	s += "Pilot level: %s\n" % str(d.get("pilot_level", "?"))
	var g: Dictionary = d.get("graphics", {})
	if not g.is_empty():
		s += "Graphics: preset %s, post-FX %s, VFX %s, draw %s, shadows %s, MSAA %s, screen AA %s, render scale %s\n" % [
			g.get("preset", ""), g.get("postfx", ""), g.get("vfx", ""), g.get("draw_distance", ""),
			g.get("shadows", ""), g.get("msaa", ""), g.get("screen_aa", ""), str(g.get("render_scale", ""))]
		s += "Display:  %s, resolution %s, vsync %s, FPS cap %s\n" % [g.get("window_mode", ""), g.get("resolution", ""), "on" if g.get("vsync", false) else "off", g.get("fps_cap", "")]
	var errs: Array = d.get("errors", [])
	s += "\nRecent errors (%d):\n" % errs.size()
	for e in errs.slice(maxi(0, errs.size() - 10)):
		s += "  " + String(e) + "\n"
	s += "\nFiles:\n"
	for f in d.get("files", []):
		s += "  " + String(f) + "\n"
	s += "\nWhat happened? (write it here before you send the folder)\n\n"
	return s
