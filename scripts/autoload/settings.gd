extends Node
## Player settings (autoload "Settings"): gameplay, graphics, audio and key
## bindings. Saved to user://scrapline_settings.json, separate from progress
## so "Reset save" never wipes your options.
##
## How settings reach the game without touching every system:
## - Controls / camera tuning: written into ControlsConfig's loaded data, so
##   player_robot, pilot_camera and pad_input pick them up through the calls
##   they already make (ControlsConfig.num("input", "mouse_sens"), ...).
## - Audio: four buses (SFX, UI, Music, Ambient) are created under Master at
##   startup; volumes are set on the buses. SoundKit (scripts/audio) plays the
##   UI, ambience and music on them.
## - Graphics: window mode, resolution, vsync, FPS cap, 3D scale, MSAA, screen AA,
##   shadow quality and UI scale are applied to the root viewport /
##   DisplayServer. A Low / Medium / High / Ultra preset sets the quality keys
##   in one go; touching one of them afterwards shows "Custom". PostFX
##   quality ("postfx") is the single source for PostFX.quality(): the old
##   user://graphics.cfg is migrated into it once, and `--gfx=low|medium|high|ultra`
##   on the command line applies that preset for the session only (not saved).
##   "vfx" scales particle counts of every CPU/GPUParticles3D as it enters the
##   tree; "draw_distance" is an index into DRAW_METERS, read through
##   draw_distance_m() and announced with draw_distance_changed (the pilot
##   camera's far plane uses it; chunk LOD can hook the same signal).
## - Key bindings: keyboard + mouse events of rebindable actions are replaced
##   in the InputMap. Gamepad buttons have their own list (PAD_REBINDABLE,
##   "pad_binds", C34): only joypad button events are replaced there, so
##   sticks and triggers stay put.
## - Accessibility (C55): text size, reduce flashing, sound captions and the
##   rarity palette are written into A11y's static state (scripts/ui/a11y.gd),
##   which the HUD, menus, effects and Loot.tier_color read. "Reduce motion"
##   (C106) sets UiMotion.reduced (scripts/ui/ui_motion.gd).

signal changed(key: String)
## Emitted with the new distance in metres whenever "draw_distance" changes
## (menu, preset, reset). Systems that cull or LOD by distance hook this.
signal draw_distance_changed(meters: float)

## UI scale range. The canvas already stretches with the window (C1), laid
## out for 1600x900; any factor above 1.0 shrinks that space and clips the
## mech bay again (playtest 2 SCREEN-1), so 1.0 is the cap. Older saves with
## a bigger value are clamped when applied.
const UI_SCALE_MIN := 0.75
const UI_SCALE_MAX := 1.0
const SAVE_PATH := "user://scrapline_settings.json"
const ControlsConfig := preload("res://scripts/input/controls_config.gd")

const BUSES: Array[String] = ["SFX", "UI", "Music", "Ambient"]

## Actions shown in the key-binding list, in display order, with labels.
const REBINDABLE: Array = [
	["move_forward", "Move forward"],
	["move_back", "Move back"],
	["move_left", "Strafe left"],
	["move_right", "Strafe right"],
	["fire_left", "Fire left arm"],
	["fire_right", "Fire right arm"],
	["boost", "Boost (hold)"],
	["dash", "Dash"],
	["interact", "Interact / strip"],
	["vent", "Vent heat"],
	["camera_toggle", "Toggle camera"],
	["inventory", "Inventory"],
	["raid_info", "Show raid clock"],
	["zoom_in", "Zoom in (gun optic)"],
	["zoom_out", "Zoom out (gun optic)"],
]

## Fixed keys that can't be bound to an action (pause, map, drop crate, run log).
const RESERVED_KEYS: Array[int] = [KEY_ESCAPE, KEY_M, KEY_G, KEY_L, KEY_J]  # L: hold for the run log (C18); J: mission tracker (MissionRun)

const WINDOW_MODES: Array[String] = ["Windowed", "Borderless fullscreen", "Exclusive fullscreen"]
## Native uses the current window's full size, including --resolution and manual resizes.
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i.ZERO, Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160)
]
const RESOLUTION_LABELS: Array[String] = [
	"Native", "1600 × 900", "1920 × 1080 (1080p)", "2560 × 1440 (1440p)", "3840 × 2160 (4K)"
]
const SHADOW_LEVELS: Array[String] = ["Off", "Low", "Medium", "High"]
const MSAA_LEVELS: Array[String] = ["Off", "2x", "4x", "8x"]
const SCREEN_AA_LEVELS: Array[String] = ["Off", "FXAA", "SMAA"]
const FPS_CAPS: Array[int] = [0, 30, 60, 120, 144, 240]
const GFX_PRESETS: Array[String] = ["Low", "Medium", "High", "Ultra", "Custom"]
const GFX_CUSTOM := 4
const GFX_LOW := 0
const QUALITY_LEVELS: Array[String] = ["Low", "Medium", "High"]   # vfx
const POSTFX_LEVELS: Array[String] = ["Low", "Medium", "High", "Ultra"]
const POSTFX_IDS: Array[String] = ["low", "medium", "high", "ultra"]  # PostFX.QUALITIES
## Version 2 added Ultra. Version 3 replaces the FXAA toggle with a choice of filters.
const GFX_VERSION := 3
const VFX_SCALE: Array[float] = [0.35, 0.65, 1.0]
const DRAW_LEVELS: Array[String] = ["Near", "Medium", "Far"]
const DRAW_METERS: Array[float] = [220.0, 300.0, 400.0]
const LEGACY_GFX_CFG := "user://graphics.cfg"
## Keys a preset sets. Display options (window, resolution, vsync, FPS cap) and
## brightness are personal and stay as they are.
const PRESET_KEYS: Array[String] = ["postfx", "vfx", "draw_distance", "shadows", "msaa", "screen_aa", "render_scale"]
const PRESETS: Array[Dictionary] = [
	{"postfx": 0, "vfx": 0, "draw_distance": 0, "shadows": 1, "msaa": 0, "screen_aa": 1, "render_scale": 0.75},
	{"postfx": 1, "vfx": 1, "draw_distance": 1, "shadows": 2, "msaa": 0, "screen_aa": 1, "render_scale": 1.0},
	{"postfx": 2, "vfx": 2, "draw_distance": 2, "shadows": 2, "msaa": 1, "screen_aa": 0, "render_scale": 1.0},
	{"postfx": 3, "vfx": 2, "draw_distance": 2, "shadows": 3, "msaa": 1, "screen_aa": 0, "render_scale": 1.0},
]

const DEFAULTS := {
	# gameplay
	"mouse_sens": 1.0,          # multiplier on controls.json input.mouse_sens
	"stick_sens": 1.0,          # multiplier on input.stick_sens
	"invert_y": false,
	"fov": 0.0,                 # headset field of view in degrees; 0 = controls.json default
	"camera_shake": 1.0,        # 0..1.5 multiplier
	"screen_shake": true,       # 12/18: off = no shake, hit jolt, recoil kick or melee punch on the camera
	"motion_blur": true,        # 12/18: off = no speed FOV rush (boost/dash) and no walking head bob
	"aim_assist": true,
	"rumble": 1.0,              # 0..1 gamepad vibration strength
	"show_hints": true,         # control hints along the bottom of the HUD
	"show_fps": false,
	"hud_opacity": 1.0,
	"ui_scale": 1.0,
	"close_window_on_hit": false, # C17: a hit closes the loot window / Tab inventory
	"show_compass": true,       # C105: compass strip, top centre
	"edge_chevrons": true,      # C105: off-screen chevrons for exits, your wreck, objectives
	"pod_briefing": true,       # C99: pod visor briefing card before each drop-in (off = straight to the drop)
	# accessibility (C55, scripts/ui/a11y.gd)
	"text_scale": 1.0,          # HUD / menu / tooltip text, A11y.TEXT_SCALE_MIN..MAX
	"reduce_flashing": false,   # tames shake, hit static, TAKING FIRE, lightning, muzzle flash
	"reduce_motion": false,     # C106: menus don't scale / slide / fade (UiMotion.reduced)
	"captions": false,          # sound captions for key cues (SoundCaptions)
	"rarity_palette": 0,        # index into A11y.PALETTE_NAMES
	"show_build_stamp": false,  # C56: faint version/commit stamp in the corner in-game
	# graphics
	"gfx_preset": 1,            # index into GFX_PRESETS; new players start on Medium (defaults below match it)
	"gfx_auto": true,           # QualityGovernor may lower the preset while this is true; any pick of the player's turns it off
	"gfx_ver": GFX_VERSION,
	"postfx": 1,                # PostFX quality: index into POSTFX_IDS
	"vfx": 1,                   # particle density: index into VFX_SCALE
	"draw_distance": 1,         # index into DRAW_METERS
	"screen_aa": 1,             # index into SCREEN_AA_LEVELS
	"window_mode": 0,
	"resolution": 0,            # index into RESOLUTIONS, independent of the quality preset
	"vsync": true,
	"fps_cap": 0,               # index into FPS_CAPS
	"render_scale": 1.0,        # 3D resolution scale, 0.5..1.0
	"msaa": 0,                  # index into MSAA_LEVELS
	"shadows": 2,               # index into SHADOW_LEVELS
	"brightness": 1.0,          # read by worlds that support it (environment adjustments)
	# audio, linear 0..1
	"vol_master": 0.8,
	"vol_sfx": 1.0,
	"vol_ui": 0.9,
	"vol_music": 0.7,
	"vol_ambient": 0.8,
	"mute_unfocused": false,
	# key bindings: action -> Array of event dicts ({"key": physical_keycode} or {"mouse": button})
	"binds": {},
	"pad_binds": {},            # C34: action -> [joypad button index]
}

var values: Dictionary = {}
## True while the QualityGovernor changes the preset (that is not the player's pick).
var _auto_change := false
var governor: QualityGovernor
var save_path: String = SAVE_PATH
## Pristine keyboard/mouse events per action, captured before any rebind.
var _default_events: Dictionary = {}
## Base tuning values from controls.json, captured before multipliers.
var _base: Dictionary = {}
var _fps_label: Label = null
## Values that hold for this session only (--gfx=...). Never saved; a key is
## dropped from here as soon as the player sets it in the menu.
var _session: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_buses()
	load_settings()
	_read_cmdline()
	apply_all()
	get_tree().root.size_changed.connect(_apply_render_scale)
	get_tree().node_added.connect(_on_node_added)
	governor = QualityGovernor.new()
	governor.name = "QualityGovernor"
	add_child(governor)


func _process(_delta: float) -> void:
	if _fps_label:
		_fps_label.text = "%d FPS" % Engine.get_frames_per_second()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and bool(get_value("mute_unfocused")):
		_set_bus_mute("Master", true)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_set_bus_mute("Master", false)


# ------------------------------------------------------------------- values
func get_value(key: String) -> Variant:
	var v: Variant = _session[key] if _session.has(key) else values.get(key, DEFAULTS.get(key))
	if key == "fov" and float(v) <= 0.0:
		return _base_cfg("camera", "fp_fov", 80.0)
	if key == "ui_scale":
		return clampf(float(v), UI_SCALE_MIN, UI_SCALE_MAX)
	if key == "text_scale":
		return clampf(float(v), A11y.TEXT_SCALE_MIN, A11y.TEXT_SCALE_MAX)
	return v


func set_value(key: String, v: Variant, persist: bool = true) -> void:
	if key == "gfx_preset":
		apply_preset(int(v), persist)
		return
	_session.erase(key)
	values[key] = v
	_apply_key(key)
	if key in PRESET_KEYS:
		if not _auto_change:
			values["gfx_auto"] = false   # the player picked a level: the governor leaves it alone
		_sync_preset()
	if persist:
		save_settings()
	changed.emit(key)


## Sets every quality key to preset `i` (0 Low, 1 Medium, 2 High, 3 Ultra) and
## applies them live. GFX_CUSTOM just marks the current mix as custom.
func apply_preset(i: int, persist: bool = true) -> void:
	if not _auto_change:
		values["gfx_auto"] = false
	if i < 0 or i >= PRESETS.size():
		values["gfx_preset"] = GFX_CUSTOM
	else:
		var p: Dictionary = PRESETS[i]
		for k in p:
			_session.erase(k)
			values[k] = p[k]
			_apply_key(k)
		values["gfx_preset"] = i
	_session.erase("gfx_preset")
	if persist:
		save_settings()
	changed.emit("gfx_preset")


## Which preset the current quality keys match, or GFX_CUSTOM.
func matching_preset() -> int:
	for i in PRESETS.size():
		var p: Dictionary = PRESETS[i]
		var same := true
		for k in p:
			var cur: Variant = get_value(k)
			if typeof(p[k]) == TYPE_FLOAT:
				same = same and absf(float(cur) - float(p[k])) < 0.01
			else:
				same = same and cur == p[k]
		if same:
			return i
	return GFX_CUSTOM


func _sync_preset() -> void:
	var m := matching_preset()
	if int(get_value("gfx_preset")) != m:
		_session.erase("gfx_preset")
		values["gfx_preset"] = m
		changed.emit("gfx_preset")


## The governor's step: one preset lower than the current one, saved. It is
## not the player's pick, so "auto" stays on. Returns the new preset index,
## or -1 when it must not (the player chose, Low already, --gfx session).
func auto_lower() -> int:
	if not can_auto_lower():
		return -1
	var i := int(get_value("gfx_preset")) - 1
	_auto_change = true
	apply_preset(i, true)
	_auto_change = false
	return i


## True while quality may still be lowered on its own.
func can_auto_lower() -> bool:
	if not bool(get_value("gfx_auto")) or gfx_from_command_line():
		return false
	var i := int(get_value("gfx_preset"))
	return i > GFX_LOW and i < GFX_CUSTOM


## PostFX quality id ("low" / "medium" / "high" / "ultra"); PostFX.quality() reads it.
func postfx_quality() -> String:
	return POSTFX_IDS[clampi(int(get_value("postfx")), 0, POSTFX_IDS.size() - 1)]


## Particle count multiplier for the "vfx" setting (1.0 on High).
func vfx_scale() -> float:
	return VFX_SCALE[clampi(int(get_value("vfx")), 0, VFX_SCALE.size() - 1)]


## Draw distance in metres for the "draw_distance" setting.
func draw_distance_m() -> float:
	return DRAW_METERS[clampi(int(get_value("draw_distance")), 0, DRAW_METERS.size() - 1)]


## True when this session's graphics came from --gfx on the command line.
func gfx_from_command_line() -> bool:
	return _session.has("gfx_preset")


## `--gfx=low|medium|high|ultra` (after `--`): that preset for this session only.
func _read_cmdline() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--gfx="):
			var i := POSTFX_IDS.find(a.trim_prefix("--gfx="))
			if i >= 0:
				var p: Dictionary = PRESETS[i]
				for k in p:
					_session[k] = p[k]
				_session["gfx_preset"] = i


func reset_group(keys: Array) -> void:
	for k in keys:
		values[k] = _copy(DEFAULTS.get(k))
		_session.erase(k)
	if "gfx_preset" in keys:
		values["gfx_auto"] = true
		_sync_preset()
	apply_all()
	save_settings()
	changed.emit("*")


func reset_all() -> void:
	values = {}
	for k in DEFAULTS:
		values[k] = _copy(DEFAULTS[k])
	_session = {}
	apply_all()
	save_settings()
	changed.emit("*")


static func _copy(v: Variant) -> Variant:
	if v is Dictionary:
		return (v as Dictionary).duplicate(true)
	if v is Array:
		return (v as Array).duplicate(true)
	return v


# --------------------------------------------------------------- save/load
func load_settings() -> void:
	values = {}
	for k in DEFAULTS:
		values[k] = _copy(DEFAULTS[k])
	var data: Variant = SafeSave.read_dict(save_path, "Settings")
	if typeof(data) != TYPE_DICTIONARY:
		data = {}
	for k in data:
		if not DEFAULTS.has(k):
			continue
		var dv: Variant = DEFAULTS[k]
		var v: Variant = data[k]
		# Keep the default's type (JSON turns ints into floats).
		match typeof(dv):
			TYPE_BOOL: values[k] = bool(v)
			TYPE_INT: values[k] = int(v)
			TYPE_FLOAT: values[k] = float(v)
			TYPE_DICTIONARY: values[k] = v if typeof(v) == TYPE_DICTIONARY else {}
			_: values[k] = v
	# Before Ultra existed "Custom" was index 3. A file without the version
	# is an old one: keep Custom as Custom. An old file that still shows the
	# old default (High, untouched) may be lowered by the governor; any other
	# level was picked by the player and stays theirs.
	if int(data.get("gfx_ver", 1)) < 2:
		if data.has("gfx_preset"):
			var old_preset := int(data["gfx_preset"])
			values["gfx_preset"] = GFX_CUSTOM if old_preset == 3 else old_preset
			values["gfx_auto"] = old_preset == 2
		else:
			values["gfx_auto"] = not data.has("postfx")
	if not data.has("screen_aa") and data.has("fxaa"):
		values["screen_aa"] = 1 if bool(data["fxaa"]) else 0
	values["gfx_ver"] = GFX_VERSION
	if int(values["resolution"]) < 0 or int(values["resolution"]) >= RESOLUTIONS.size():
		values["resolution"] = DEFAULTS["resolution"]
	if int(values["screen_aa"]) < 0 or int(values["screen_aa"]) >= SCREEN_AA_LEVELS.size():
		values["screen_aa"] = DEFAULTS["screen_aa"]
	# C51: the old PostFX switch lived in user://graphics.cfg. Carry it over
	# once (settings saved before C51 have no "postfx" key).
	if not data.has("postfx"):
		var cf := ConfigFile.new()
		if cf.load(LEGACY_GFX_CFG) == OK:
			var i := POSTFX_IDS.find(String(cf.get_value("graphics", "quality", "")))
			if i >= 0:
				values["postfx"] = i
	if not data.has("gfx_preset"):
		var keep := _session
		_session = {}
		values["gfx_preset"] = matching_preset()
		_session = keep


func save_settings() -> void:
	SafeSave.write_json(save_path, values)


# ------------------------------------------------------------------- apply
func apply_all() -> void:
	for k in DEFAULTS:
		if k == "binds" or k == "pad_binds":
			continue
		_apply_key(k)
	apply_binds()
	apply_pad_binds()


func _apply_key(key: String) -> void:
	match key:
		"mouse_sens":
			_set_cfg("input", "mouse_sens", _base_cfg("input", "mouse_sens", 0.0025) * float(get_value(key)))
		"stick_sens":
			_set_cfg("input", "stick_sens", _base_cfg("input", "stick_sens", 3.2) * float(get_value(key)))
		"invert_y":
			var ym := absf(_base_cfg("input", "stick_sens_y_mult", 0.75))
			_set_cfg("input", "stick_sens_y_mult", -ym if bool(get_value(key)) else ym)
			_set_cfg("input", "invert_y", bool(get_value(key)))
		"fov":
			var fov := float(get_value(key))
			_set_cfg("camera", "fp_fov", fov)
			# Drone cam keeps its offset from the headset FOV.
			var off := _base_cfg("camera", "tp_fov", 72.0) - _base_cfg("camera", "fp_fov", 80.0)
			_set_cfg("camera", "tp_fov", fov + off)
		"camera_shake", "screen_shake":
			var on := 1.0 if bool(get_value("screen_shake")) else 0.0
			_set_cfg("camera", "shake_scale", _base_cfg("camera", "shake_scale", 1.0) * float(get_value("camera_shake")) * A11y.flash_scale() * on)
		"motion_blur":
			# The speed-feel layer: FOV rush on boost / dash and the head bob.
			_set_cfg("camera", "motion_scale", 1.0 if bool(get_value(key)) else 0.0)
		"text_scale":
			A11y.text_scale = float(get_value(key))
		"reduce_flashing":
			A11y.reduce_flashing = bool(get_value(key))
			_apply_key("camera_shake")
		"reduce_motion":
			UiMotion.reduced = bool(get_value(key))
		"captions":
			A11y.captions = bool(get_value(key))
		"rarity_palette":
			A11y.palette = clampi(int(get_value(key)), 0, A11y.PALETTE_NAMES.size() - 1)
		"aim_assist":
			_set_cfg("aim_assist", "enabled", bool(get_value(key)))
		"rumble":
			_set_cfg("rumble", "scale", float(get_value(key)))
		"show_fps":
			_update_fps_label()
		"ui_scale":
			if not _headless():
				get_tree().root.content_scale_factor = clampf(float(get_value(key)), UI_SCALE_MIN, UI_SCALE_MAX)
		"window_mode":
			_apply_window_mode()
		"resolution":
			_apply_resolution()
		"vsync":
			var vm := DisplayServer.VSYNC_ENABLED if bool(get_value(key)) else DisplayServer.VSYNC_DISABLED
			if not _headless() and DisplayServer.window_get_vsync_mode() != vm:
				DisplayServer.window_set_vsync_mode(vm)
		"fps_cap":
			Engine.max_fps = FPS_CAPS[clampi(int(get_value(key)), 0, FPS_CAPS.size() - 1)]
		"render_scale":
			_apply_render_scale()
		"msaa":
			var m := [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X]
			get_tree().root.msaa_3d = m[clampi(int(get_value(key)), 0, 3)]
		"screen_aa":
			var modes := [Viewport.SCREEN_SPACE_AA_DISABLED, Viewport.SCREEN_SPACE_AA_FXAA, Viewport.SCREEN_SPACE_AA_SMAA]
			get_tree().root.screen_space_aa = modes[clampi(int(get_value(key)), 0, modes.size() - 1)]
		"postfx":
			if is_inside_tree():
				PostFX.refresh(get_tree().root)
		"vfx":
			if is_inside_tree():
				for n in get_tree().root.find_children("*", "GPUParticles3D", true, false):
					_apply_particles(n)
				for n in get_tree().root.find_children("*", "CPUParticles3D", true, false):
					_apply_particles(n)
		"draw_distance":
			draw_distance_changed.emit(draw_distance_m())
		"shadows":
			_apply_shadows()
			if is_inside_tree():
				apply_to_world(get_tree().root)
		"brightness":
			if is_inside_tree():
				apply_to_world(get_tree().root)
		"vol_master":
			_set_bus_volume("Master", float(get_value(key)))
		"vol_sfx":
			_set_bus_volume("SFX", float(get_value(key)))
		"vol_ui":
			_set_bus_volume("UI", float(get_value(key)))
		"vol_music":
			_set_bus_volume("Music", float(get_value(key)))
		"vol_ambient":
			_set_bus_volume("Ambient", float(get_value(key)))
		"binds":
			apply_binds()
		"pad_binds":
			apply_pad_binds()


func _headless() -> bool:
	return DisplayServer.get_name() == "headless"


func _base_cfg(sec: String, key: String, fallback: float) -> float:
	var id := sec + "." + key
	if not _base.has(id):
		_base[id] = ControlsConfig.num(sec, key, fallback)
	return float(_base[id])


func _set_cfg(sec: String, key: String, v: Variant) -> void:
	var d := ControlsConfig.data()
	if not d.has(sec) or typeof(d[sec]) != TYPE_DICTIONARY:
		d[sec] = {}
	(d[sec] as Dictionary)[key] = v


func _apply_window_mode() -> void:
	if _headless():
		return
	match int(get_value("window_mode")):
		1: DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		2: DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		_:
			if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
				_apply_resolution()


## One display calculation for the settings page and art review.
static func world_pixels(window: Window) -> Vector2i:
	return Vector2i(Vector2(window.size) * window.scaling_3d_scale)


## Keep the title bar and controls within the usable desktop, even after
## moving a saved 4K preference to a smaller monitor.
static func fit_window(target: Vector2i, available: Vector2i) -> Vector2i:
	if target.x <= 0 or target.y <= 0 or available.x <= 0 or available.y <= 0:
		return Vector2i.ZERO
	var fit := minf(1.0, minf(float(available.x) / target.x, float(available.y) / target.y))
	return Vector2i(Vector2(target) * fit)


func _apply_resolution() -> void:
	var target := RESOLUTIONS[int(get_value("resolution"))]
	if not _headless() and target != Vector2i.ZERO and int(get_value("window_mode")) == 0:
		var window := get_tree().root
		var rect := DisplayServer.screen_get_usable_rect(window.current_screen)
		var frame := window.get_size_with_decorations() - window.size
		var size := fit_window(target, rect.size - frame)
		if size != Vector2i.ZERO and size != window.size:
			var offset := window.position - window.get_position_with_decorations()
			window.size = size
			window.position = rect.position + (rect.size - frame - size) / 2 + offset
	_apply_render_scale()


## Fullscreen uses the native desktop for crisp UI. Cap the 3D image by
## height so ultrawide views keep their aspect ratio. The quality slider
## acts on that target and never supersamples a smaller window.
func _apply_render_scale() -> void:
	var window := get_tree().root
	var target := RESOLUTIONS[int(get_value("resolution"))]
	var scale := clampf(float(get_value("render_scale")), 0.5, 1.0)
	if target.y > 0 and window.size.y > target.y:
		scale *= float(target.y) / window.size.y
	window.scaling_3d_scale = maxf(0.1, scale)


func _apply_shadows() -> void:
	var lvl := clampi(int(get_value("shadows")), 0, 3)
	var sizes := [512, 2048, 4096, 8192]
	RenderingServer.directional_shadow_atlas_set_size(sizes[lvl], lvl >= 2)
	var q := [RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM]
	RenderingServer.directional_soft_shadow_filter_set_quality(q[lvl])
	RenderingServer.positional_soft_shadow_filter_set_quality(q[lvl])
	# "Off" is applied per light: worlds call Settings.shadows_enabled().


## False when the player turned shadows off; lights should skip shadows.
func shadows_enabled() -> bool:
	return int(get_value("shadows")) > 0


## Applies per-node settings (light shadows, environment brightness) to
## everything under `root`. New nodes get this automatically via node_added.
func apply_to_world(root: Node) -> void:
	if root == null:
		return
	for n in root.find_children("*", "Light3D", true, false):
		_apply_light(n as Light3D)
	for n in root.find_children("*", "WorldEnvironment", true, false):
		_apply_env(n as WorldEnvironment)


func _on_node_added(n: Node) -> void:
	if n is Light3D or n is WorldEnvironment:
		_apply_node_deferred.call_deferred(n.get_instance_id())  # id: the node may be freed first
	elif (n is CPUParticles3D or n is GPUParticles3D) and vfx_scale() < 0.999:
		_apply_node_deferred.call_deferred(n.get_instance_id())


func _apply_node_deferred(id: int) -> void:
	var n := instance_from_id(id) as Node
	if n == null:
		return
	if n is Light3D:
		_apply_light(n as Light3D)
	elif n is WorldEnvironment:
		_apply_env(n as WorldEnvironment)
	else:
		_apply_particles(n, true)


## Scales a particle system to the "vfx" density. The authored amount is
## kept in metadata so moving the setting back up restores it.
func _apply_particles(n: Node, fresh: bool = false) -> void:
	var f := vfx_scale()
	if n is GPUParticles3D:
		(n as GPUParticles3D).amount_ratio = f
	elif n is CPUParticles3D:
		var p := n as CPUParticles3D
		if not p.has_meta("_settings_amount"):
			if f >= 0.999:
				return
			p.set_meta("_settings_amount", p.amount)
		var want := maxi(1, int(round(int(p.get_meta("_settings_amount")) * f)))
		if p.amount != want:
			var burst := fresh and p.one_shot and p.emitting
			p.amount = want
			if burst:
				p.restart()   # a just-spawned burst plays in full at the new count


func _apply_light(light: Light3D) -> void:
	if not light.has_meta("_settings_shadow"):
		light.set_meta("_settings_shadow", light.shadow_enabled)
	light.shadow_enabled = shadows_enabled() and bool(light.get_meta("_settings_shadow"))


func _apply_env(we: WorldEnvironment) -> void:
	var env := we.environment
	if env == null:
		return
	var b := float(get_value("brightness"))
	if absf(b - 1.0) < 0.01 and not env.adjustment_enabled:
		return
	env.adjustment_enabled = true
	env.adjustment_brightness = b


# ------------------------------------------------------------------- audio
func _ensure_buses() -> void:
	for b in BUSES:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, b)
			AudioServer.set_bus_send(idx, "Master")


func _set_bus_volume(bus: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus)
	if idx < 0:
		return
	linear = clampf(linear, 0.0, 1.0)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(idx, linear <= 0.001)


func _set_bus_mute(bus: String, mute: bool) -> void:
	var idx := AudioServer.get_bus_index(bus)
	if idx >= 0:
		AudioServer.set_bus_mute(idx, mute or float(get_value("vol_master")) <= 0.001)


# ---------------------------------------------------------------- fps label
func _update_fps_label() -> void:
	var on := bool(get_value("show_fps"))
	if on and _fps_label == null:
		var layer := CanvasLayer.new()
		layer.layer = 120
		add_child(layer)
		_fps_label = Label.new()
		_fps_label.position = Vector2(8, 4)
		_fps_label.add_theme_font_size_override("font_size", 13)
		_fps_label.add_theme_color_override("font_color", Color(0.6, 1.0, 0.6))
		_fps_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_fps_label.add_theme_constant_override("outline_size", 3)
		_fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(_fps_label)
	elif not on and _fps_label:
		_fps_label.get_parent().queue_free()
		_fps_label = null


# ------------------------------------------------------------ key bindings
func _capture_defaults() -> void:
	for row in REBINDABLE:
		var action := String(row[0])
		if _default_events.has(action) or not InputMap.has_action(action):
			continue
		var evs: Array = []
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey or ev is InputEventMouseButton:
				evs.append(event_to_dict(ev))
		_default_events[action] = evs


## Rebindable actions that exist in this build (e.g. "inventory" only once
## the grid inventory is merged).
func rebindable_actions() -> Array:
	var out: Array = []
	for row in REBINDABLE:
		if InputMap.has_action(String(row[0])):
			out.append(row)
	return out


func apply_binds() -> void:
	_capture_defaults()
	var binds: Dictionary = get_value("binds")
	for row in REBINDABLE:
		var action := String(row[0])
		if not InputMap.has_action(action):
			continue
		var want: Variant = binds.get(action, _default_events.get(action, []))
		if not (want is Array) or not _valid_binds(want):
			want = _default_events.get(action, [])
		_replace_kbm_events(action, want)


## A saved binding list is usable if it has at least one key / mouse event.
static func _valid_binds(evs: Array) -> bool:
	for d in evs:
		if dict_to_event(d) != null:
			return true
	return false


func _replace_kbm_events(action: String, evs: Array) -> void:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey or ev is InputEventMouseButton:
			InputMap.action_erase_event(action, ev)
	for d in evs:
		var ev := dict_to_event(d)
		if ev:
			InputMap.action_add_event(action, ev)


## Binds `action` to a single key or mouse button (replacing its keyboard /
## mouse events). If another rebindable action used that input, it swaps to
## this action's old binding so nothing is left unbound. Returns the action
## that was swapped ("" if none).
func rebind(action: String, ev: InputEvent) -> String:
	_capture_defaults()
	var d := event_to_dict(ev)
	if d.is_empty() or int(d.get("key", -1)) in RESERVED_KEYS:
		return ""
	var binds: Dictionary = (get_value("binds") as Dictionary).duplicate(true)
	var old: Array = binds.get(action, _default_events.get(action, []))
	var swapped := ""
	for row in REBINDABLE:
		var other := String(row[0])
		if other == action or not InputMap.has_action(other):
			continue
		var cur: Array = binds.get(other, _default_events.get(other, []))
		for od in cur:
			if _same(od, d):
				var keep: Array = cur.filter(func(x: Variant) -> bool: return not _same(x, d))
				keep.append_array(old)
				binds[other] = keep
				swapped = other
				break
	binds[action] = [d]
	set_value("binds", binds)
	return swapped


func reset_binds() -> void:
	set_value("binds", {})


func binding_text(action: String) -> String:
	if not InputMap.has_action(action):
		return "-"
	var parts: Array[String] = []
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey or ev is InputEventMouseButton:
			parts.append(event_label(event_to_dict(ev)))
	return " / ".join(parts) if parts.size() > 0 else "Unbound"


static func _same(a: Variant, b: Variant) -> bool:
	if typeof(a) != TYPE_DICTIONARY or typeof(b) != TYPE_DICTIONARY:
		return false
	return int(a.get("key", -1)) == int(b.get("key", -1)) and int(a.get("mouse", -1)) == int(b.get("mouse", -1))


static func event_to_dict(ev: InputEvent) -> Dictionary:
	if ev is InputEventKey:
		var k := ev as InputEventKey
		var code := k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		if code == KEY_ALT and k.location != KEY_LOCATION_UNSPECIFIED:
			return {"key": int(code), "loc": int(k.location)}  # left Alt is not AltGr
		return {"key": int(code)}
	if ev is InputEventMouseButton:
		return {"mouse": int((ev as InputEventMouseButton).button_index)}
	return {}


static func dict_to_event(d: Variant) -> InputEvent:
	if typeof(d) != TYPE_DICTIONARY:
		return null
	if d.has("key"):
		var k := InputEventKey.new()
		k.physical_keycode = int(d["key"]) as Key
		k.location = int(d.get("loc", 0)) as KeyLocation
		return k
	if d.has("mouse"):
		var m := InputEventMouseButton.new()
		m.button_index = int(d["mouse"]) as MouseButton
		return m
	return null


static func event_label(d: Dictionary) -> String:
	if d.has("key"):
		var side: String = ["", "Left ", "Right "][clampi(int(d.get("loc", 0)), 0, 2)]
		return side + OS.get_keycode_string(int(d["key"]) as Key)
	if d.has("mouse"):
		match int(d["mouse"]):
			MOUSE_BUTTON_LEFT: return "Left Mouse"
			MOUSE_BUTTON_RIGHT: return "Right Mouse"
			MOUSE_BUTTON_MIDDLE: return "Middle Mouse"
			MOUSE_BUTTON_XBUTTON1: return "Mouse 4"
			MOUSE_BUTTON_XBUTTON2: return "Mouse 5"
			MOUSE_BUTTON_WHEEL_UP: return "Wheel Up"
			MOUSE_BUTTON_WHEEL_DOWN: return "Wheel Down"
		return "Mouse %d" % int(d["mouse"])
	return "?"


# ------------------------------------------------------- gamepad bindings (C34)
## Pad actions you can move to another button, in display order. Sticks,
## triggers, Start (pause) and View (core ability + the gadget-slot layer,
## see PadChords) stay fixed.
const PAD_REBINDABLE: Array = [
	["interact", "Interact / loot"],
	["dash", "Dash"],
	["vent", "Vent heat"],
	["camera_toggle", "Toggle camera"],
	["boost", "Boost (hold)"],
	["gadget_use", "Use gadget"],
	["gadget_cycle", "Next gadget"],
	["gadget_cycle_back", "Previous gadget"],
	["inventory", "Inventory"],
	["toggle_map", "Tactical map"],
	["drop_crate", "Drop crate"],
	["log_history", "Run log (hold)"],
]
const PAD_RESERVED: Array[int] = [JOY_BUTTON_START, JOY_BUTTON_BACK, JOY_BUTTON_GUIDE]
const PAD_NAMES := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_BACK: "View", JOY_BUTTON_START: "Menu", JOY_BUTTON_GUIDE: "Guide",
	JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down",
	JOY_BUTTON_DPAD_LEFT: "D-pad left", JOY_BUTTON_DPAD_RIGHT: "D-pad right",
}

var _pad_defaults: Dictionary = {}   # action -> [button index]


func _capture_pad_defaults() -> void:
	for row in PAD_REBINDABLE:
		var action := String(row[0])
		if _pad_defaults.has(action) or not InputMap.has_action(action):
			continue
		_pad_defaults[action] = pad_buttons(action)


## Joypad buttons currently bound to `action`.
static func pad_buttons(action: String) -> Array:
	var out: Array = []
	if InputMap.has_action(action):
		for ev in InputMap.action_get_events(action):
			if ev is InputEventJoypadButton:
				out.append(int((ev as InputEventJoypadButton).button_index))
	return out


func pad_rebindable_actions() -> Array:
	var out: Array = []
	for row in PAD_REBINDABLE:
		if InputMap.has_action(String(row[0])):
			out.append(row)
	return out


func _pad_want(action: String, binds: Dictionary) -> Array:
	var want: Variant = binds.get(action, null)
	if want is Array and not (want as Array).is_empty():
		var ok: Array = []
		for b in want:
			if int(b) >= 0 and int(b) < JOY_BUTTON_SDL_MAX and not int(b) in PAD_RESERVED:
				ok.append(int(b))
		if not ok.is_empty():
			return ok
	return _pad_defaults.get(action, [])


func apply_pad_binds() -> void:
	_capture_pad_defaults()
	var binds: Dictionary = get_value("pad_binds")
	for row in PAD_REBINDABLE:
		var action := String(row[0])
		if not InputMap.has_action(action):
			continue
		for ev in InputMap.action_get_events(action):
			if ev is InputEventJoypadButton:
				InputMap.action_erase_event(action, ev)
		for b in _pad_want(action, binds):
			var ev := InputEventJoypadButton.new()
			ev.device = -1
			ev.button_index = int(b) as JoyButton
			InputMap.action_add_event(action, ev)


## Binds `action` to one pad button. Another rebindable action on that
## button swaps to this action's old button(s), so nothing is left without
## a pad button. Returns the swapped action ("" if none), or "reserved".
func rebind_pad(action: String, button: int) -> String:
	_capture_pad_defaults()
	if button in PAD_RESERVED:
		return "reserved"
	var binds: Dictionary = (get_value("pad_binds") as Dictionary).duplicate(true)
	var old: Array = _pad_want(action, binds)
	var swapped := ""
	for row in PAD_REBINDABLE:
		var other := String(row[0])
		if other == action or not InputMap.has_action(other):
			continue
		var cur: Array = _pad_want(other, binds)
		if cur.has(button):
			var keep: Array = cur.filter(func(x: Variant) -> bool: return int(x) != button)
			for b in old:
				if not keep.has(b):
					keep.append(b)
			binds[other] = keep
			swapped = other
			break
	binds[action] = [button]
	set_value("pad_binds", binds)
	return swapped


func reset_pad_binds() -> void:
	set_value("pad_binds", {})


static func pad_button_name(b: int) -> String:
	return String(PAD_NAMES.get(b, "Button %d" % b))


## "A", "D-pad up / R3", or "Unbound".
func pad_binding_text(action: String) -> String:
	var names: Array[String] = []
	for b in pad_buttons(action):
		names.append(pad_button_name(int(b)))
	return " / ".join(names) if not names.is_empty() else "Unbound"


## Short "[G]" / "[R3]" prompt tag for an action on the device in use.
func prompt_tag(action: String, pad: bool) -> String:
	var t := pad_binding_text(action) if pad else binding_text(action)
	if t == "Unbound" or t == "-":
		t = binding_text(action) if pad else pad_binding_text(action)
	return "[%s]" % t.get_slice(" / ", 0)
