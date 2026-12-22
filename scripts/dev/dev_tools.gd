extends Node
## DevTools (autoload, registered last): in-game developer debug controls.
## See docs/DEV_TOOLS.md.
##
## Off unless one of these is true (so public builds ship with it dormant):
##   - an editor build launched from the Godot editor (F5 / F6: the editor's
##     debugger is attached). Headless test runs of the editor binary are NOT
##     enough, so tests see it disabled by default.
##   - "--dev" is on the command line (user args after "--", or plain args)
##   - a file named dev_tools.flag sits beside the executable
##   - DevTools.force_enable_for_tests() was called
## While disabled: no processing, no input handling, no UI, no files written;
## DevHooks.active stays false so every gameplay hook returns 1.0 / false.
##
## F10 toggles a side drawer (CanvasLayer 128, above the HUD and pause menu).
## Every control has a stable key ("speed.time_scale", "damage.god_mode",
## "action.heal") and is reachable from code: schema(), get_value(),
## set_value(), run_action(), reset_all(), save_preset(), load_preset().
##
## Live bridge for the local web dashboard (all under user://dev/):
##   schema.json   {"version":1,"controls":[...]}                (on enable)
##   live.json     {"version":1,"ts","pid","fps","frame_ms","scene",
##                  "values":{...},"stats":{...}}               (every 0.5 s, atomic)
##   inbox.json    {"commands":[{"id","key","value"}|{"id","action"}|{"id","preset"}]}
##                 polled every 0.25 s, read then deleted
##   outbox.jsonl  one {"id","ok","error","ts"} line per command (trimmed ~200)
##   presets.json  {"version":1,"presets":{name:{key:value}}}

const VERSION := 1
const DEFAULT_DIR := "user://dev/"
const LIVE_EVERY := 0.5
const INBOX_EVERY := 0.25
const STATS_EVERY := 0.25
const OUTBOX_MAX := 200
const PANEL_W := 420
const TOGGLE_KEY := KEY_F10
const KILL_RADIUS := 60.0
const CREDITS_STEP := 1000
const FLAG_FILE := "dev_tools.flag"

const GROUPS: Array[String] = ["Lighting", "Speed", "Damage", "Effects", "Sounds", "Animations", "World"]
const BUSES: Array[String] = ["Master", "SFX", "UI", "Music", "Ambient"]
const QUALITIES: Array[String] = ["low", "medium", "high", "ultra"]

## Built-in lighting presets (applied like any named preset).
const BUILTIN_PRESETS := {
	"Day": {"lighting.sun_energy": 1.4, "lighting.sun_temp": 5800.0, "lighting.sun_pitch": -55.0,
		"lighting.ambient_energy": 1.0, "lighting.exposure": 1.0, "lighting.fog": true,
		"lighting.fog_density": 0.002, "lighting.glow": true, "lighting.glow_intensity": 0.6},
	"Dusk": {"lighting.sun_energy": 0.8, "lighting.sun_temp": 3200.0, "lighting.sun_pitch": -12.0,
		"lighting.ambient_energy": 0.55, "lighting.exposure": 1.1, "lighting.fog": true,
		"lighting.fog_density": 0.01, "lighting.glow": true, "lighting.glow_intensity": 1.0},
	"Night": {"lighting.sun_energy": 0.12, "lighting.sun_temp": 9000.0, "lighting.sun_pitch": -35.0,
		"lighting.ambient_energy": 0.18, "lighting.exposure": 1.3, "lighting.fog": true,
		"lighting.fog_density": 0.006, "lighting.glow": true, "lighting.glow_intensity": 1.2},
	"Overcast": {"lighting.sun_energy": 0.45, "lighting.sun_temp": 7500.0, "lighting.sun_pitch": -60.0,
		"lighting.ambient_energy": 1.2, "lighting.exposure": 1.0, "lighting.fog": true,
		"lighting.fog_density": 0.02, "lighting.glow": true, "lighting.glow_intensity": 0.3},
}

static var _forced: bool = false
## Tests only: -1 = use OS.is_debug_build(), 0 = pretend release, 1 = pretend debug.
static var _debug_build_override: int = -1

## True while the tool runs (gate passed or forced).
var enabled: bool = false
## Bridge folder; tests point it elsewhere.
var dir: String = DEFAULT_DIR
## Why it is on ("editor", "--dev", "flag", "forced") or "".
var reason: String = ""

var _schema: Array = []
var _by_key: Dictionary = {}       # key -> schema entry
var _values: Dictionary = {}       # key -> current value
var _defaults: Dictionary = {}     # key -> default value
var _changed: Dictionary = {}      # keys set by the user (saved into presets)
var _light_touched: Dictionary = {}  # lighting keys applied to the current scene
var _light_orig: Dictionary = {}   # "prop" -> original scene value (restored on reset)
var _sun: WeakRef = null
var _env_ref: WeakRef = null
var _scene_id: int = 0
var _scene_us: int = 0            # when the scene last changed (real time)
var _postfx_saved: Dictionary = {}
var _slowmo_prev: float = 1.0
var _bus_base_mute: Dictionary = {}
var _t_live: float = 0.0
var _t_inbox: float = 0.0
var _t_stats: float = 0.0
var _last_us: int = 0
var _hooked_tree: bool = false

# UI
var _layer: CanvasLayer = null
var _panel: PanelContainer = null
var _pages: Dictionary = {}        # group -> VBoxContainer
var _widgets: Dictionary = {}      # key -> Control
var _value_labels: Dictionary = {} # key -> Label
var _stats_label: Label = null
var _status_label: Label = null
var _preset_name: LineEdit = null
var _preset_pick: OptionButton = null
var _syncing_ui: bool = false
var _mouse_before: int = Input.MOUSE_MODE_VISIBLE
var _open: bool = false


# ------------------------------------------------------------------ gating
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000   # run after weather / day cycles so touched lighting holds
	set_process(false)
	set_process_input(false)
	reason = gate_reason()
	if reason != "":
		enable()


## Why the tool should be on in this process, or "" (off).
static func gate_reason() -> String:
	if _forced:
		return "forced"
	# Release exports (the public download): only a dev_tools.flag file beside
	# the exe opens the gate (Tyler 12/19, he playtests from the release). The
	# release zip never ships that file, and --dev does nothing there. Debug
	# builds (Playtest.bat / F5, or an exe with the debug template) also
	# accept --dev.
	var flag_here := FileAccess.file_exists(OS.get_executable_path().get_base_dir().path_join(FLAG_FILE))
	if not _is_debug_build():
		return "flag" if flag_here else ""
	if OS.has_feature("editor") and EngineDebugger.is_active():
		return "editor"
	var args: Array = []
	args.append_array(OS.get_cmdline_user_args())
	args.append_array(OS.get_cmdline_args())
	if "--dev" in args:
		return "--dev"
	if flag_here:
		return "flag"
	return ""


static func _is_debug_build() -> bool:
	if _debug_build_override >= 0:
		return _debug_build_override == 1
	return OS.is_debug_build()


static func _instance() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("DevTools") if tree and tree.root else null


## Turns the tool on in a run that did not pass the gate (tests).
static func force_enable_for_tests(bridge_dir: String = "") -> void:
	_forced = true
	var n := _instance()
	if n:
		if bridge_dir != "":
			n.set("dir", bridge_dir)
		n.call("enable")


## Back to the gated state (tests).
static func disable_for_tests() -> void:
	_forced = false
	var n := _instance()
	if n:
		n.call("disable")
		n.set("dir", DEFAULT_DIR)


func enable() -> void:
	if enabled:
		return
	enabled = true
	if reason == "":
		reason = "forced"
	_build_schema()
	DevHooks.values = _values
	DevHooks.active = true
	_sync_lighting_from_scene()
	_write_schema()
	_build_ui()
	if not _hooked_tree:
		get_tree().node_added.connect(_on_node_added)
		_hooked_tree = true
	_last_us = Time.get_ticks_usec()
	set_process(true)
	set_process_input(true)
	print("DevTools: enabled (%s). F10 opens the panel; bridge at %s" % [reason, ProjectSettings.globalize_path(dir)])


func disable() -> void:
	if not enabled:
		return
	reset_all()
	_set_open(false)
	enabled = false
	reason = ""
	DevHooks.active = false
	DevHooks.values = {}
	if _hooked_tree:
		get_tree().node_added.disconnect(_on_node_added)
		_hooked_tree = false
	if _layer:
		_layer.queue_free()
		_layer = null
	_widgets.clear()
	_value_labels.clear()
	_pages.clear()
	set_process(false)
	set_process_input(false)


# ------------------------------------------------------------------ schema
func _add(key: String, label: String, group: String, type: String, default: Variant,
		mn: Variant = null, mx: Variant = null, step: Variant = null, options: Variant = null) -> void:
	var e := {"key": key, "label": label, "group": group, "type": type,
		"min": mn, "max": mx, "step": step, "default": default, "options": options}
	_schema.append(e)
	_by_key[key] = e
	if type != "action":
		_defaults[key] = default
		_values[key] = default


func _f(key: String, label: String, group: String, default: float, mn: float, mx: float, step: float) -> void:
	_add(key, label, group, "float", default, mn, mx, step)


func _b(key: String, label: String, group: String, default: bool) -> void:
	_add(key, label, group, "bool", default)


func _a(key: String, label: String, group: String) -> void:
	_add(key, label, group, "action", null)


func _build_schema() -> void:
	_schema.clear()
	_by_key.clear()
	_values.clear()
	_defaults.clear()
	_changed.clear()
	# Lighting (applied to the current scene's sun / environment once touched)
	_f("lighting.sun_energy", "Sun energy", "Lighting", 1.0, 0.0, 4.0, 0.01)
	_f("lighting.sun_temp", "Sun colour temp (K)", "Lighting", 6500.0, 1500.0, 12000.0, 50.0)
	_f("lighting.sun_pitch", "Sun pitch (deg)", "Lighting", -50.0, -90.0, 10.0, 0.5)
	_f("lighting.sun_yaw", "Sun yaw (deg)", "Lighting", 30.0, -180.0, 180.0, 1.0)
	_f("lighting.ambient_energy", "Ambient energy", "Lighting", 1.0, 0.0, 4.0, 0.01)
	_b("lighting.fog", "Fog", "Lighting", true)
	_f("lighting.fog_density", "Fog density", "Lighting", 0.01, 0.0, 0.1, 0.0005)
	_f("lighting.exposure", "Exposure", "Lighting", 1.0, 0.1, 4.0, 0.01)
	_b("lighting.glow", "Glow", "Lighting", true)
	_f("lighting.glow_intensity", "Glow intensity", "Lighting", 0.8, 0.0, 4.0, 0.01)
	_b("lighting.ssao", "SSAO", "Lighting", true)
	_b("lighting.ssr", "SSR", "Lighting", false)
	for p in BUILTIN_PRESETS:
		_a("action.light_%s" % String(p).to_lower(), "Preset: %s" % p, "Lighting")
	# Speed
	_f("speed.time_scale", "Time scale", "Speed", 1.0, 0.05, 4.0, 0.05)
	_f("speed.player_move", "Player move speed x", "Speed", 1.0, 0.1, 5.0, 0.05)
	_f("speed.enemy_move", "Enemy move speed x", "Speed", 1.0, 0.0, 5.0, 0.05)
	_a("action.slowmo_toggle", "Toggle slow-mo (0.25x)", "Speed")
	# Damage
	_f("damage.dealt_mult", "Damage dealt x", "Damage", 1.0, 0.0, 10.0, 0.05)
	_f("damage.taken_mult", "Damage taken x", "Damage", 1.0, 0.0, 10.0, 0.05)
	_b("damage.god_mode", "God mode (player takes 0)", "Damage", false)
	_b("damage.one_hit_kills", "One-hit kills", "Damage", false)
	_a("action.heal", "Full heal / repair player", "Damage")
	_a("action.kill_nearby", "Kill enemies within %dm" % int(KILL_RADIUS), "Damage")
	# Effects
	_b("effects.postfx", "Post FX (glow/SSAO/SSR/fog/adjust)", "Effects", true)
	_add("effects.postfx_quality", "PostFX quality", "Effects", "enum", PostFX.quality(), null, null, null, QUALITIES.duplicate())
	_b("effects.shake", "Screen shake", "Effects", true)
	_f("effects.shake_scale", "Shake scale", "Effects", 1.0, 0.0, 3.0, 0.05)
	_b("effects.particles", "Particles / VFX", "Effects", true)
	_b("effects.stats_overlay", "Stats overlay", "Effects", false)
	# Sounds
	for b in BUSES:
		var idx := AudioServer.get_bus_index(b)
		var lin := db_to_linear(AudioServer.get_bus_volume_db(idx)) if idx >= 0 else 1.0
		_f("sound.vol_%s" % b.to_lower(), "%s volume" % b, "Sounds", snappedf(clampf(lin, 0.0, 1.5), 0.01), 0.0, 1.5, 0.01)
		_b("sound.mute_%s" % b.to_lower(), "Mute %s" % b, "Sounds", false)
	var cues := _cue_names()
	_add("sound.cue", "Sound cue", "Sounds", "enum", cues[0] if cues.size() > 0 else "", null, null, null, cues)
	_a("action.play_cue", "Play cue", "Sounds")
	# Animations
	_f("anim.speed", "Robot anim speed x", "Animations", 1.0, 0.0, 4.0, 0.05)
	_b("anim.freeze", "Freeze robot anims", "Animations", false)
	_a("action.anim_stagger", "Stagger player (pose)", "Animations")
	_a("action.anim_flinch", "Flinch every robot", "Animations")
	# World
	_b("world.enemy_ai", "Enemy AI", "World", true)
	_a("action.add_credits", "+%d Credits" % CREDITS_STEP, "World")
	_a("action.teleport_extract", "Teleport to nearest extract", "World")
	_a("action.reset_all", "Reset all to defaults", "World")


static func _cue_names() -> Array:
	var out: Array = []
	for n in SoundSynth.ONE_SHOTS:
		out.append(n)
	for n in SoundSynthExtra.NAMES:
		if not n in out:
			out.append(n)
	return out


func schema() -> Array:
	return _schema.duplicate(true)


func has_key(key: String) -> bool:
	return _by_key.has(key)


func get_value(key: String) -> Variant:
	return _values.get(key)


func values() -> Dictionary:
	return _values.duplicate()


## Central read API (mirrors DevHooks): 1.0 / false while disabled.
func mult(key: StringName) -> float:
	return DevHooks.mult(key)


func flag(key: StringName) -> bool:
	return DevHooks.flag(key)


## Sets a control. Returns "" or an error message.
func set_value(key: String, value: Variant) -> String:
	if not enabled:
		return "dev tools disabled"
	if not _by_key.has(key):
		return "unknown key: " + key
	var e: Dictionary = _by_key[key]
	var v: Variant
	match String(e["type"]):
		"float":
			if not (value is float or value is int):
				return "%s needs a number" % key
			v = clampf(float(value), float(e["min"]), float(e["max"]))
		"bool":
			if not (value is bool or value is float or value is int):
				return "%s needs a bool" % key
			v = bool(value)
		"enum":
			var opts: Array = e["options"]
			if (value is float or value is int) and int(value) >= 0 and int(value) < opts.size():
				v = String(opts[int(value)])
			elif String(value) in opts:
				v = String(value)
			else:
				return "%s: unknown option %s" % [key, str(value)]
		_:
			return "%s is an action; use run_action" % key
	_values[key] = v
	_changed[key] = true
	_apply(key)
	_refresh_widget(key)
	return ""


## Runs an action key. Returns "" or an error message.
func run_action(key: String) -> String:
	if not enabled:
		return "dev tools disabled"
	if not _by_key.has(key) or String(_by_key[key]["type"]) != "action":
		return "unknown action: " + key
	if key.begins_with("action.light_"):
		for pn in BUILTIN_PRESETS:
			if "action.light_" + String(pn).to_lower() == key:
				return "" if load_preset(pn) else "preset failed"
	match key:
		"action.slowmo_toggle":
			var cur := float(_values["speed.time_scale"])
			if absf(cur - 0.25) < 0.01:
				return set_value("speed.time_scale", _slowmo_prev)
			_slowmo_prev = cur
			return set_value("speed.time_scale", 0.25)
		"action.heal":
			return _heal_player()
		"action.kill_nearby":
			return _kill_nearby()
		"action.play_cue":
			var sk := get_node_or_null("/root/SoundKit")
			if sk == null:
				return "no SoundKit"
			sk.call("play", String(_values["sound.cue"]), "UI")
			return ""
		"action.anim_stagger":
			var p := _player()
			if p == null:
				return "no player robot"
			p.call("stagger", 0.6)
			return ""
		"action.anim_flinch":
			var n := 0
			for r in _robots():
				for a in _anims_of(r):
					a.call("_kick", 1.0, true)
					n += 1
			return "" if n > 0 else "no robot rigs in this scene"
		"action.add_credits":
			var hs := get_node_or_null("/root/HubState")
			if hs == null:
				return "no HubState"
			hs.call("change", "credits", CREDITS_STEP, "dev_tools")
			return ""
		"action.teleport_extract":
			return _teleport_extract()
		"action.reset_all":
			reset_all()
			return ""
	return "unhandled action: " + key


## Every control back to its default; scene lighting and Engine.time_scale
## restored.
func reset_all() -> void:
	if not enabled:
		return
	_restore_lighting()
	for k in _defaults:
		_values[k] = _defaults[k]
	_changed.clear()
	for k in _defaults:
		if not String(k).begins_with("lighting."):
			_apply(k)
	Engine.time_scale = 1.0
	_sync_lighting_from_scene()
	_refresh_all_widgets()


# ------------------------------------------------------------------ presets
func _presets_path() -> String:
	return dir.path_join("presets.json")


func user_presets() -> Dictionary:
	var txt := FileAccess.get_file_as_string(_presets_path())
	var d: Variant = JSON.parse_string(txt) if txt != "" else null
	if d is Dictionary and d.get("presets") is Dictionary:
		return d["presets"]
	return {}


func preset_names() -> Array:
	var out: Array = BUILTIN_PRESETS.keys()
	for n in user_presets():
		if not n in out:
			out.append(n)
	return out


## Saves every control the user has changed (and touched lighting) by name.
func save_preset(preset_name: String) -> bool:
	preset_name = preset_name.strip_edges()
	if not enabled or preset_name == "":
		return false
	var snap := {}
	for k in _changed:
		snap[k] = _values[k]
	for k in _light_touched:
		snap[k] = _values[k]
	var all := user_presets()
	all[preset_name] = snap
	DirAccess.make_dir_recursive_absolute(dir)
	var ok := _write_atomic(_presets_path(), JSON.stringify({"version": VERSION, "presets": all}, "\t"))
	_refresh_preset_pick()
	return ok


func load_preset(preset_name: String) -> bool:
	if not enabled:
		return false
	var p: Variant = user_presets().get(preset_name, BUILTIN_PRESETS.get(preset_name))
	if not p is Dictionary:
		return false
	for k in p:
		if _by_key.has(k) and String(_by_key[k]["type"]) != "action":
			set_value(k, p[k])
	return true


func delete_preset(preset_name: String) -> bool:
	var all := user_presets()
	if not all.has(preset_name):
		return false
	all.erase(preset_name)
	var ok := _write_atomic(_presets_path(), JSON.stringify({"version": VERSION, "presets": all}, "\t"))
	_refresh_preset_pick()
	return ok


# ------------------------------------------------------------------ apply
func _apply(key: String) -> void:
	var v: Variant = _values.get(key)
	if key.begins_with("lighting."):
		_light_touched[key] = true
		_apply_light(key)
		return
	match key:
		"speed.time_scale":
			Engine.time_scale = float(v)
		"effects.postfx":
			_apply_postfx(bool(v))
		"effects.postfx_quality":
			if String(v) != PostFX.quality():
				PostFX.set_quality(String(v), false)
		"effects.particles":
			_apply_particles(get_tree().root, bool(v))
		"effects.stats_overlay":
			if _stats_label:
				_stats_label.visible = bool(v)
		"world.enemy_ai":
			for r in _robots():
				_apply_ai(r, bool(v))
		_:
			if key.begins_with("sound.vol_") or key.begins_with("sound.mute_"):
				_apply_bus(key.get_slice("_", 1))
	DevHooks.values = _values


func _apply_bus(bus_lower: String) -> void:
	var bus := ""
	for b in BUSES:
		if b.to_lower() == bus_lower:
			bus = b
	var idx := AudioServer.get_bus_index(bus)
	if idx < 0:
		return
	var lin := float(_values.get("sound.vol_" + bus_lower, 1.0))
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(lin, 0.0001)))
	AudioServer.set_bus_mute(idx, bool(_values.get("sound.mute_" + bus_lower, false)) or lin <= 0.001)


# Lighting -------------------------------------------------------------
## The live scene: main.gd swaps hub / garage / yard under its `current`.
func _scene() -> Node:
	var cs := get_tree().current_scene
	if cs == null:
		return null
	var inner: Variant = cs.get("current")
	if inner is Node and is_instance_valid(inner) and (inner as Node).is_inside_tree():
		return inner
	return cs


func _find_env() -> Environment:
	if _env_ref and _env_ref.get_ref():
		return _env_ref.get_ref()
	var env: Environment = null
	var cam := get_viewport().get_camera_3d()
	if cam and cam.environment:
		env = cam.environment
	if env == null:
		var w := get_tree().root.find_world_3d()
		if w and w.environment:
			env = w.environment
	if env == null and _scene():
		for n in _scene().find_children("*", "WorldEnvironment", true, false):
			if (n as WorldEnvironment).environment:
				env = (n as WorldEnvironment).environment
				break
	_env_ref = weakref(env) if env else null
	return env


func _find_sun() -> DirectionalLight3D:
	if _sun and _sun.get_ref() and (_sun.get_ref() as Node).is_inside_tree():
		return _sun.get_ref()
	var best: DirectionalLight3D = null
	var root: Node = _scene() if _scene() else get_tree().root
	for n in root.find_children("*", "DirectionalLight3D", true, false):
		var l := n as DirectionalLight3D
		if l.is_visible_in_tree() and (best == null or l.light_energy > best.light_energy):
			best = l
	_sun = weakref(best) if best else null
	return best


static func kelvin_to_color(k: float) -> Color:
	# Tanner Helland's approximation, 1000..40000 K.
	var t := clampf(k, 1000.0, 40000.0) / 100.0
	var r: float
	var g: float
	var b: float
	if t <= 66.0:
		r = 255.0
		g = 99.4708025861 * log(t) - 161.1195681661
		b = 0.0 if t <= 19.0 else 138.5177312231 * log(t - 10.0) - 305.0447927307
	else:
		r = 329.698727446 * pow(t - 60.0, -0.1332047592)
		g = 288.1221695283 * pow(t - 60.0, -0.0755148492)
		b = 255.0
	return Color(clampf(r, 0, 255) / 255.0, clampf(g, 0, 255) / 255.0, clampf(b, 0, 255) / 255.0)


## prop -> [object getter, property path]
func _light_target(key: String) -> Array:
	var sun := _find_sun()
	var env := _find_env()
	match key:
		"lighting.sun_energy": return [sun, "light_energy"]
		"lighting.sun_temp": return [sun, "light_color"]
		"lighting.sun_pitch": return [sun, "global_rotation_degrees"]
		"lighting.sun_yaw": return [sun, "global_rotation_degrees"]
		"lighting.ambient_energy": return [env, "ambient_light_energy"]
		"lighting.fog": return [env, "fog_enabled"]
		"lighting.fog_density": return [env, "fog_density"]
		"lighting.exposure": return [env, "tonemap_exposure"]
		"lighting.glow": return [env, "glow_enabled"]
		"lighting.glow_intensity": return [env, "glow_intensity"]
		"lighting.ssao": return [env, "ssao_enabled"]
		"lighting.ssr": return [env, "ssr_enabled"]
	return [null, ""]


func _apply_light(key: String) -> void:
	var t := _light_target(key)
	var obj: Object = t[0]
	if obj == null:
		return
	var prop: String = t[1]
	var okey := "%d:%s" % [obj.get_instance_id(), prop]
	if not _light_orig.has(okey):
		_light_orig[okey] = [weakref(obj), prop, obj.get(prop)]
	var v: Variant = _values[key]
	match key:
		"lighting.sun_temp":
			obj.set(prop, kelvin_to_color(float(v)))
		"lighting.sun_pitch":
			var r: Vector3 = obj.get(prop)
			obj.set(prop, Vector3(float(v), r.y, r.z))
		"lighting.sun_yaw":
			var r2: Vector3 = obj.get(prop)
			obj.set(prop, Vector3(r2.x, float(v), r2.z))
		_:
			obj.set(prop, v)


func _restore_lighting() -> void:
	for okey in _light_orig:
		var o: Array = _light_orig[okey]
		var obj: Object = (o[0] as WeakRef).get_ref()
		if obj:
			obj.set(String(o[1]), o[2])
	_light_orig.clear()
	_light_touched.clear()


## Shows the scene's own values for lighting keys the user has not touched.
func _sync_lighting_from_scene() -> void:
	for e in _schema:
		var key: String = e["key"]
		if not key.begins_with("lighting.") or _light_touched.has(key) or String(e["type"]) == "action":
			continue
		var t := _light_target(key)
		var obj: Object = t[0]
		if obj == null:
			continue
		var cur: Variant = obj.get(String(t[1]))
		match key:
			"lighting.sun_temp":
				continue  # colour -> kelvin is lossy; keep the slider's value
			"lighting.sun_pitch":
				cur = (cur as Vector3).x
			"lighting.sun_yaw":
				cur = (cur as Vector3).y
		if String(e["type"]) == "float":
			cur = clampf(float(cur), float(e["min"]), float(e["max"]))
		_values[key] = cur


# PostFX -------------------------------------------------------------
const POSTFX_PROPS: Array[String] = ["glow_enabled", "ssao_enabled", "ssr_enabled", "ssil_enabled",
	"sdfgi_enabled", "fog_enabled", "volumetric_fog_enabled", "adjustment_enabled"]


func _apply_postfx(on: bool) -> void:
	var env := _find_env()
	if env == null:
		return
	if not on:
		if _postfx_saved.is_empty() or _postfx_saved.get("env") != env:
			_postfx_saved = {"env": env}
			for p in POSTFX_PROPS:
				_postfx_saved[p] = env.get(p)
		for p in POSTFX_PROPS:
			env.set(p, false)
	elif _postfx_saved.get("env") == env:
		for p in POSTFX_PROPS:
			env.set(p, _postfx_saved[p])
		_postfx_saved.clear()


# Particles / AI on spawned nodes ---------------------------------------
static func _is_particles(n: Node) -> bool:
	return n is GPUParticles3D or n is CPUParticles3D or n is GPUParticles2D or n is CPUParticles2D


func _apply_particles(root: Node, on: bool) -> void:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if _is_particles(n):
			_set_particle(n, on)
		stack.append_array(n.get_children())


func _set_particle(n: Node, on: bool) -> void:
	if not is_instance_valid(n):
		return
	if not on:
		if n.get("visible"):
			n.set("visible", false)
			n.set_meta("_dev_hidden", true)
	elif n.has_meta("_dev_hidden"):
		n.remove_meta("_dev_hidden")
		n.set("visible", true)


func _apply_ai(r: Node, on: bool) -> void:
	if not is_instance_valid(r) or not r is EnemyRobot:
		return
	if not on:
		if r.get("brain") != null:
			r.set_meta("_dev_brain", r.get("brain"))
			r.set("brain", null)
			(r as Robot).velocity = Vector3.ZERO
	elif r.has_meta("_dev_brain"):
		r.set("brain", r.get_meta("_dev_brain"))
		r.remove_meta("_dev_brain")


func _on_node_added(n: Node) -> void:
	if _is_particles(n) and not bool(_values.get("effects.particles", true)):
		_set_particle.call_deferred(n, false)
	elif n is EnemyRobot and not bool(_values.get("world.enemy_ai", true)):
		_apply_ai.call_deferred(n, false)  # the brain is made in _ready


# ------------------------------------------------------------------ world helpers
func _robots() -> Array:
	return get_tree().get_nodes_in_group(Robot.GROUP)


func _player() -> Robot:
	for r in _robots():
		if r is PlayerRobot and is_instance_valid(r):
			return r
	return null


func _anims_of(r: Node) -> Array:
	var out: Array = []
	var stack: Array[Node] = [r]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is RobotAnim:
			out.append(n)
		stack.append_array(n.get_children())
	return out


func _enemies() -> Array:
	var out: Array = []
	for r in _robots():
		if is_instance_valid(r) and not r.dead and String(r.team) != "player":
			out.append(r)
	return out


func _heal_player() -> String:
	var p := _player()
	if p == null:
		return "no player robot"
	for slot in p.parts:
		var part: Dictionary = p.parts[slot]
		if not bool(part.get("destroyed", false)):
			part["hp"] = float(part.get("max_hp", part.get("hp", 0.0)))
			p.call("_update_tint", slot)
	p.heat = 0.0
	p.shutdown_timer = 0.0
	return ""


func _kill_nearby() -> String:
	var p := _player()
	var n := 0
	for r in _enemies():
		if p == null or (r as Node3D).global_position.distance_to(p.global_position) <= KILL_RADIUS:
			r.call("die")
			n += 1
	return "" if n > 0 else "no enemies in range"


func _teleport_extract() -> String:
	var p := _player()
	if p == null:
		return "no player robot"
	var best: Node3D = null
	for e in get_tree().get_nodes_in_group("extracts"):
		var x := e as Node3D
		if x and (best == null or x.global_position.distance_to(p.global_position) < best.global_position.distance_to(p.global_position)):
			best = x
	if best == null:
		return "no extract points in this scene"
	p.global_position = best.global_position + Vector3(0, 1.0, 2.5)
	p.velocity = Vector3.ZERO
	return ""


func player_hp() -> Array:
	var p := _player()
	if p == null:
		return [null, null]
	var hp := 0.0
	var mx := 0.0
	for slot in p.parts:
		var part: Dictionary = p.parts[slot]
		hp += maxf(0.0, float(part.get("hp", 0.0)))
		mx += float(part.get("max_hp", 0.0))
	return [snappedf(hp, 0.1), snappedf(mx, 0.1)]


func scene_name() -> String:
	var s := _scene()
	if s == null:
		return ""
	if s.scene_file_path != "":
		return s.scene_file_path
	var scr: Variant = s.get_script()
	return String(s.name) + (" (%s)" % (scr as Script).resource_path if scr is Script else "")


func stats() -> Dictionary:
	var hp := player_hp()
	return {
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"memory_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
		"enemies": _enemies().size(),
		"player_hp": hp[0],
		"player_hp_max": hp[1],
	}


# ------------------------------------------------------------------ loop
func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var dt := float(now - _last_us) / 1000000.0   # real seconds, ignores time_scale
	_last_us = now
	_check_scene()
	for k in _light_touched:
		_apply_light(k)   # hold touched lighting against weather / day cycles
	_t_inbox += dt
	_t_live += dt
	_t_stats += dt
	if _t_inbox >= INBOX_EVERY:
		_t_inbox = 0.0
		poll_inbox()
	if _t_live >= LIVE_EVERY:
		_t_live = 0.0
		if now - _scene_us < 3000000:
			# The new scene may still be building its sun / environment.
			_sun = null
			_env_ref = null
			_sync_lighting_from_scene()
			_refresh_all_widgets()
		write_live()
	if _t_stats >= STATS_EVERY and _stats_label and _stats_label.visible:
		_t_stats = 0.0
		_update_stats_label()


func _check_scene() -> void:
	var s := _scene()
	var id := s.get_instance_id() if s else 0
	if id == _scene_id:
		return
	_scene_id = id
	_scene_us = Time.get_ticks_usec()
	_sun = null
	_env_ref = null
	_light_orig.clear()
	_postfx_saved.clear()
	for k in _light_touched:
		_apply_light(k)
	_sync_lighting_from_scene()
	if not bool(_values.get("effects.postfx", true)):
		_apply_postfx.call_deferred(false)
	_refresh_all_widgets()


func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k and k.pressed and not k.echo and k.keycode == TOGGLE_KEY:
		_set_open(not _open)
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ bridge
func _write_atomic(path: String, text: String) -> bool:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	var gp := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(gp)   # Windows rename does not replace
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), gp) == OK


func _write_schema() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	_write_atomic(dir.path_join("schema.json"), JSON.stringify({"version": VERSION, "controls": _schema}, "\t"))


func live_snapshot() -> Dictionary:
	return {
		"version": VERSION,
		"ts": Time.get_unix_time_from_system(),
		"pid": OS.get_process_id(),
		"fps": Engine.get_frames_per_second(),
		"frame_ms": snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.01),
		"scene": scene_name(),
		"values": _values.duplicate(),
		"stats": stats(),
	}


func write_live() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	_write_atomic(dir.path_join("live.json"), JSON.stringify(live_snapshot()))


## Reads, deletes and applies user://dev/inbox.json. Returns commands run.
func poll_inbox() -> int:
	var path := dir.path_join("inbox.json")
	if not FileAccess.file_exists(path):
		return 0
	var txt := FileAccess.get_file_as_string(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var d: Variant = JSON.parse_string(txt)
	var cmds: Array = []
	if d is Dictionary and d.get("commands") is Array:
		cmds = d["commands"]
	elif d is Array:
		cmds = d
	else:
		_outbox([{"id": null, "ok": false, "error": "inbox.json is not {\"commands\":[...]}"}])
		return 0
	var results: Array = []
	for c in cmds:
		results.append(_run_command(c))
	_outbox(results)
	return cmds.size()


func _run_command(c: Variant) -> Dictionary:
	if not c is Dictionary:
		return {"id": null, "ok": false, "error": "command is not an object"}
	var err := ""
	if c.has("preset"):
		err = "" if load_preset(String(c["preset"])) else "unknown preset: " + str(c["preset"])
	elif c.has("action"):
		err = run_action(String(c["action"]))
	elif c.has("key"):
		if not c.has("value"):
			err = "missing value"
		elif _by_key.has(String(c["key"])) and String(_by_key[String(c["key"])]["type"]) == "action":
			err = run_action(String(c["key"]))
		else:
			err = set_value(String(c["key"]), c["value"])
	else:
		err = "command needs key, action or preset"
	return {"id": c.get("id"), "ok": err == "", "error": err if err != "" else null}


func _outbox(results: Array) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("outbox.jsonl")
	var lines: PackedStringArray = []
	if FileAccess.file_exists(path):
		for l in FileAccess.get_file_as_string(path).split("\n", false):
			lines.append(l)
	var ts := Time.get_unix_time_from_system()
	for r in results:
		var row: Dictionary = r
		lines.append(JSON.stringify({"id": row.get("id"), "ok": row.get("ok"), "error": row.get("error"), "ts": ts}))
	if lines.size() > OUTBOX_MAX:
		lines = lines.slice(lines.size() - OUTBOX_MAX / 2)
	_write_atomic(path, "\n".join(lines) + "\n")


# ------------------------------------------------------------------ UI
func is_open() -> bool:
	return _open


func _set_open(on: bool) -> void:
	if _layer == null:
		_open = false
		return
	if on == _open:
		return
	_open = on
	_panel.visible = on
	if on:
		_mouse_before = Input.mouse_mode
		if DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_refresh_all_widgets()
		_refresh_preset_pick()
	else:
		if DisplayServer.get_name() != "headless":
			Input.mouse_mode = _mouse_before as Input.MouseMode
		var f := _panel.get_viewport().gui_get_focus_owner() if _panel.is_inside_tree() else null
		if f and _panel.is_ancestor_of(f):
			f.release_focus()


func _build_ui() -> void:
	if _layer:
		return
	_layer = CanvasLayer.new()
	_layer.name = "DevToolsLayer"
	_layer.layer = 128
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)
	var th := Theme.new()
	th.default_font_size = 15
	_panel = PanelContainer.new()
	_panel.name = "DevToolsPanel"
	_panel.theme = th
	_panel.visible = false
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.09, 0.93)
	sb.border_color = Color(0.95, 0.6, 0.15)
	sb.border_width_left = 2
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	_panel.add_theme_stylebox_override("panel", sb)
	_layer.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	_panel.offset_left = -PANEL_W
	_panel.offset_right = 0
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	_panel.add_child(col)
	var title := Label.new()
	title.text = "DEV TOOLS  ·  F10 to close"
	title.add_theme_color_override("font_color", Color(1.0, 0.7, 0.25))
	title.add_theme_font_size_override("font_size", 17)
	col.add_child(title)
	# Group buttons
	var tabs := GridContainer.new()
	tabs.columns = 4
	col.add_child(tabs)
	var bg := ButtonGroup.new()
	for g in GROUPS:
		var b := Button.new()
		b.text = g
		b.toggle_mode = true
		b.button_group = bg
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_show_group.bind(g))
		tabs.add_child(b)
		if g == GROUPS[0]:
			b.button_pressed = true
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(stack)
	for g in GROUPS:
		var page := VBoxContainer.new()
		page.name = g
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page.add_theme_constant_override("separation", 4)
		page.visible = g == GROUPS[0]
		stack.add_child(page)
		_pages[g] = page
	for e in _schema:
		_add_widget(e)
	# Presets
	col.add_child(HSeparator.new())
	var row := HBoxContainer.new()
	col.add_child(row)
	_preset_name = LineEdit.new()
	_preset_name.placeholder_text = "preset name"
	_preset_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_preset_name)
	var save := Button.new()
	save.text = "Save"
	save.pressed.connect(func() -> void: _status(("Saved preset " + _preset_name.text) if save_preset(_preset_name.text) else "Name the preset first"))
	row.add_child(save)
	var row2 := HBoxContainer.new()
	col.add_child(row2)
	_preset_pick = OptionButton.new()
	_preset_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(_preset_pick)
	var load_btn := Button.new()
	load_btn.text = "Load"
	load_btn.pressed.connect(func() -> void:
		if _preset_pick.selected >= 0:
			var n := _preset_pick.get_item_text(_preset_pick.selected)
			_status(("Loaded " + n) if load_preset(n) else "Could not load " + n))
	row2.add_child(load_btn)
	var reset := Button.new()
	reset.text = "Reset all"
	reset.pressed.connect(func() -> void:
		reset_all()
		_status("Everything back to defaults"))
	row2.add_child(reset)
	_status_label = Label.new()
	_status_label.add_theme_color_override("font_color", Color(0.7, 0.8, 0.9))
	_status_label.text = "Bridge: " + ProjectSettings.globalize_path(dir)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status_label)
	# Stats overlay (top-left, outside the drawer)
	_stats_label = Label.new()
	_stats_label.name = "DevStats"
	_stats_label.visible = false
	_stats_label.position = Vector2(12, 12)
	_stats_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stats_label.add_theme_font_size_override("font_size", 15)
	_stats_label.add_theme_color_override("font_color", Color(0.75, 1.0, 0.75))
	_stats_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_stats_label.add_theme_constant_override("outline_size", 5)
	_layer.add_child(_stats_label)
	_refresh_preset_pick()


func _show_group(g: String) -> void:
	for k in _pages:
		(_pages[k] as Control).visible = k == g


func _status(text: String) -> void:
	if _status_label:
		_status_label.text = text


func _add_widget(e: Dictionary) -> void:
	var page: VBoxContainer = _pages.get(e["group"])
	if page == null:
		return
	var key: String = e["key"]
	match String(e["type"]):
		"float":
			var row := HBoxContainer.new()
			var l := Label.new()
			l.text = e["label"]
			l.custom_minimum_size.x = 150
			l.clip_text = true
			row.add_child(l)
			var s := HSlider.new()
			s.min_value = float(e["min"])
			s.max_value = float(e["max"])
			s.step = float(e["step"])
			s.value = float(_values[key])
			s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			s.focus_mode = Control.FOCUS_CLICK
			s.value_changed.connect(_on_ui_value.bind(key))
			row.add_child(s)
			var vl := Label.new()
			vl.custom_minimum_size.x = 64
			vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			row.add_child(vl)
			page.add_child(row)
			_widgets[key] = s
			_value_labels[key] = vl
		"bool":
			var c := CheckBox.new()
			c.text = e["label"]
			c.button_pressed = bool(_values[key])
			c.focus_mode = Control.FOCUS_NONE
			c.toggled.connect(_on_ui_value.bind(key))
			page.add_child(c)
			_widgets[key] = c
		"enum":
			var row2 := HBoxContainer.new()
			var l2 := Label.new()
			l2.text = e["label"]
			l2.custom_minimum_size.x = 150
			row2.add_child(l2)
			var o := OptionButton.new()
			for opt in e["options"]:
				o.add_item(String(opt))
			o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			o.focus_mode = Control.FOCUS_NONE
			o.item_selected.connect(_on_ui_value.bind(key))
			row2.add_child(o)
			page.add_child(row2)
			_widgets[key] = o
		"action":
			var b := Button.new()
			b.text = e["label"]
			b.focus_mode = Control.FOCUS_NONE
			b.pressed.connect(func() -> void:
				var err := run_action(key)
				_status(("Done: " + String(e["label"])) if err == "" else err))
			page.add_child(b)
			_widgets[key] = b
	_refresh_widget(key)


func _on_ui_value(v: Variant, key: String) -> void:
	if _syncing_ui:
		return
	var err := set_value(key, v)
	if err != "":
		_status(err)


func _refresh_widget(key: String) -> void:
	var w: Variant = _widgets.get(key)
	if w == null or not is_instance_valid(w):
		return
	var v: Variant = _values.get(key)
	_syncing_ui = true
	if w is HSlider:
		(w as HSlider).set_value_no_signal(float(v))
		var vl: Label = _value_labels.get(key)
		if vl:
			var st := float(_by_key[key]["step"])
			vl.text = ("%.0f" % float(v)) if st >= 1.0 else (("%.4f" if st < 0.001 else "%.2f") % float(v))
	elif w is CheckBox:
		(w as CheckBox).set_pressed_no_signal(bool(v))
	elif w is OptionButton:
		var opts: Array = _by_key[key]["options"]
		(w as OptionButton).select(opts.find(String(v)))
	_syncing_ui = false


func _refresh_all_widgets() -> void:
	for k in _widgets:
		_refresh_widget(k)


func _refresh_preset_pick() -> void:
	if _preset_pick == null:
		return
	_preset_pick.clear()
	for n in preset_names():
		_preset_pick.add_item(String(n))


func _update_stats_label() -> void:
	var s := stats()
	var hp := ""
	if s["player_hp"] != null:
		hp = "\nPlayer HP %d / %d" % [int(s["player_hp"]), int(s["player_hp_max"])]
	_stats_label.text = "FPS %d  ·  %.1f ms\nDraw calls %d  ·  Nodes %d\nMemory %.0f MB  ·  Enemies %d\nScene %s  ·  x%.2f%s" % [
		Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		s["draw_calls"], s["nodes"], s["memory_mb"], s["enemies"], scene_name().get_file(), Engine.time_scale, hp]
