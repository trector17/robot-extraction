extends Node
## Runs only in the separate art review export built by build_viewer.py.

const CameraTake := preload("res://review/camera_take.gd")
const Distances := preload("res://review/distances.gd")
const DisplayMenu := preload("res://review/display_menu.gd")
const Lighting := preload("res://review/field_lighting.gd")
const Meter := preload("res://review/field_performance.gd")
const BOLD := preload("res://art/barlow/BarlowCondensed-Black.ttf")
const REGULAR := preload("res://art/barlow/BarlowCondensed-SemiBold.ttf")
const AMBER := Color("ffc354")
const DARK := Color("10191f")
const PAPER := Color("f4f1e8")
const AQUA := Color("86e2d7")
const Effects := preload("res://review/foundry_fx.gd")
const ROUTES := ["route", "traffic", "departure", "drive"]
const CROWDS := ["traffic", "departure"]
# Departure is a room-clock offset. Ticks 389 and 390 straddle the lane change.
const DEPARTURES := [0, 389, 390, 600, 840]
const SCENES := {
	"traffic": "pilot_crowd_review", "departure": "timed_bay_review", "drive": "pump_drive",
	"lift": "lift_field_review", "pod": "pod_field_review",
	"port": "rustfield_field_review", "foundry": "foundry_field_review", "annex": "annex_field_review",
	"relay": "hub_field_review", "grid": "grid_field_review", "pilot": "pilot_field_review", "route": "bay_route_review",
}
const NAMES := {
	"traffic": "Bay traffic", "departure": "Departure", "drive": "Pump drive",
	"lift": "Pallet lift", "pod": "Link pod",
	"port": "Container Port", "foundry": "Old Foundry", "annex": "Pump house",
	"relay": "Pilot Bay", "grid": "Power service", "pilot": "Pilot", "route": "Bay walk",
}
const DRESSED := "res://tests/visual/port_ground.tscn"
const APPEARANCE := "res://tests/visual/pilot_appearance.gd"

var locations: Array[String]
var location: String
var bay := false
var extended := false
var effects: Effects
var effects_time := 0.0
var changing := false
var required_models: int
var models: String
var distances: Distances
var lighting: Lighting
var tuned := true
var dressing := true
var appearance: Variant
var pilot_levels: Array
var look := 0
var clips: Array[String]
var site_name: String
var guidance: Label
var top_buttons: HBoxContainer
var display: DisplayMenu
var meter: Meter
var light_status: Label
var measuring := false
var stage: Variant
var camera: Camera3D
var take: CameraTake
var views: Array[String] = ["hero", "pilot", "detail"]
var titles: Array[String] = ["Gantry", "Robot", "Pallet"]
var index := 0
var proposed := true
var alternate := false
var clip := "Radio_Check"
var seconds := 2.25
var playing := true
var moved := false
var origin: Vector3
var overlay: CanvasLayer
var toolbar: HBoxContainer
var buttons: Dictionary = {}
var status: Label


func _ready() -> void:
	GameState.save_path = "user://field_review_unused.json"
	for layer in [DevTools, PauseMenu]:
		layer.process_mode = Node.PROCESS_MODE_DISABLED
		layer.set_process_input(false)
		layer.set_process_unhandled_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	bay = ResourceLoader.exists(_scene("relay"))
	if bay == ResourceLoader.exists(_scene("port")) or not OS.get_user_data_dir().get_file().begins_with("Scrapline Art Review"):
		_fail("Open the separate location review package.")
		return
	for site in (["relay", "grid", "pilot", "route", "pod", "traffic", "departure"] if bay else ["port", "foundry", "annex", "lift", "drive"]):
		if ResourceLoader.exists(_scene(site)):
			locations.append(site)
	var args := OS.get_cmdline_user_args()
	extended = locations.size() > 1
	var start := locations[0]
	models = OS.get_executable_path().get_base_dir().path_join("Models").path_join("hub" if bay else "rustfield")
	var quality := 2
	for arg in args:
		if arg.begins_with("--location="):
			start = arg.trim_prefix("--location=")
		if arg.begins_with("--gfx="):
			var requested := Settings.POSTFX_IDS.find(arg.trim_prefix("--gfx="))
			if requested >= 0:
				quality = requested
		if arg.begins_with("--models=") and OS.has_feature("editor"):
			models = arg.trim_prefix("--models=")
	Settings.apply_preset(quality, false)
	if start not in locations:
		_fail("This viewer contains " + ", ".join(locations) + ".")
		return
	if not OS.has_feature("editor") and DisplayServer.get_name() != "headless" and "--verify" not in args:
		changing = true
		_transition.call_deferred(start)
		return
	if not _open(start):
		return
	if "--verify" in args:
		_verify()
	elif DisplayServer.get_name() == "headless":
		_fail("Use --verify after -- for headless checks.")


func _scene(site: String) -> String:
	return "res://tests/visual/%s.tscn" % SCENES[site]


func _next() -> String:
	return locations[(locations.find(location) + 1) % locations.size()]


func _reload_preset() -> void:
	if changing:
		return
	changing = true
	_transition.call_deferred(location)


func _choose(which: int) -> void:
	if not changing and locations[which] != location:
		changing = true
		_transition.call_deferred(locations[which])


func _transition(site: String) -> void:
	# Give the window a real first frame before generating a large map.
	var screen := CanvasLayer.new()
	screen.layer = 80
	add_child(screen)
	var cover := ColorRect.new()
	cover.color = DARK
	screen.add_child(cover)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	cover.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stack := VBoxContainer.new()
	center.add_child(stack)
	var title := _label(stack, NAMES[site].to_upper(), true, AMBER)
	title.add_theme_font_size_override("font_size", 58)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var subtitle := _label(stack, "Loading the scene and model details…", false, PAPER)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	await RenderingServer.frame_post_draw
	_open(site)
	screen.queue_free()


func _animated() -> bool:
	return bay or location in ["lift", "drive"]


func _setup_controls() -> void:
	site_name = ("HUB" if bay else "RUSTFIELD") + "   /   " + NAMES[location].to_upper()
	views = ["hero", "pilot", "detail"]
	clips.clear()
	required_models = 2
	playing = true
	match location:
		"relay":
			views = ["hero", "player", "detail", "radio"]
			titles = ["Station", "Pilot", "Bench", "Technician"]
			clips = ["Radio_Check", "Shift_Idle"]
			seconds = 2.25
		"grid":
			views = ["hero", "player", "meter", "walk"]
			titles = ["Charger", "Pilot", "Meter", "Rounds"]
			clips = ["Grid_Rounds", "Off_Duty"]
		"pilot":
			views = ["full", "portrait", "medium", "profile", "back"]
			titles = ["Suit", "Face", "Headset", "Profile", "Harness"]
			clips = ["Preflight", "At_Rest"]
			required_models = 1
			seconds = 1.5
		"drive":
			views = ["follow", "switch", "approach", "door", "aisle"]
			titles = ["Drone", "Headset", "Approach", "Door", "Aisle"]
			required_models = 1
			seconds = 0.0
		"departure":
			views = ["start0", "tick389", "tick390", "start10", "start14"]
			titles = ["0 s", "6.483 s", "6.50 s", "10 s", "14 s"]
			required_models = 5
			seconds = 0.0
		"route", "traffic":
			views = ["follow", "relay", "grid", "aisle"]
			titles = ["Follow", "Radio", "Charger", "Aisle"]
			required_models = 5
		"pod":
			views = ["hero", "aisle", "visor", "controls", "hinge"]
			titles = ["Chair", "Aisle", "Visor", "Controls", "Hinge"]
			clips = ["Pod_Link"]
			seconds = 0.0
		"lift":
			views = ["hero", "pilot", "detail", "mast", "forks"]
			titles = ["Gantry", "Robot", "Load", "Mast", "Forks"]
			clips = ["Pallet_Lift"]
			required_models = 5
			seconds = 0.0
		"port":
			required_models = 3
			titles = ["Gantry", "Robot", "Pallet"]
			if ResourceLoader.exists(DRESSED):
				views.append("scrap")
				titles.append("Scrap")
				required_models += 2
		"foundry":
			views.append("skid")
			titles = ["Yard", "Robot", "Tug", "Manifold"]
		"annex":
			views.append("inside")
			titles = ["Exterior", "Robot", "Entrance", "Inside"]
			required_models = 1
	clip = clips[0] if clips else ""


func _open(site: String) -> bool:
	take = null
	changing = false
	if stage:
		lighting.set_enabled(false)
		lighting = null
		distances = null
		effects = null
		camera = null
		buttons.clear()
		overlay.free()
		stage.free()
	location = site
	pilot_levels = []
	appearance = null
	look = 0
	proposed = true
	alternate = false
	dressing = true
	tuned = true
	_setup_controls()
	var path := DRESSED if location == "port" and ResourceLoader.exists(DRESSED) else _scene(site)
	stage = load(path).instantiate()
	add_child(stage)
	var loaded: bool = stage.stage(models) == OK if bay else stage.setup(models)
	if not loaded:
		_fail("Could not load the art. Extract the whole archive, keeping Models beside both viewers.")
		return false
	distances = Distances.new()
	lighting = Lighting.new()
	if distances.attach(stage, models) != OK or lighting.attach(stage, "hub" if bay else "rustfield") != OK:
		_fail("Invalid model levels or missing environment. Extract the entire archive before launching.")
		return false
	if location == "foundry":
		effects = Effects.new()
		if effects.attach(stage) != OK:
			effects.free()
			_fail("Could not find the vent and spark positions.")
			return false
		effects.hide()
	if location == "traffic":
		stage.set_traffic("pass")
	if location in ["pilot", "route", "pod", "traffic", "departure"]:
		var pilot_asset := "seated_pilot" if location == "pod" else "pilot"
		appearance = load(APPEARANCE)
		for group in distances.groups:
			if group.levels[0].get_meta("review_asset", "") == pilot_asset:
				pilot_levels = group.levels
		if not appearance or pilot_levels.size() != 3:
			_fail("Missing pilot appearance resources.")
			return false
	camera = stage.camera
	lighting.set_enabled(tuned)
	_build_ui()
	_select(3 if location == "departure" else 0)
	return true


func _set_look(next: int) -> bool:
	# Release any per-instance filter overrides before replacing the pilot
	# mesh. Reapply them to the selected surfaces under the same lighting.
	lighting.set_enabled(false)
	var result: Error = appearance.apply(pilot_levels, appearance.LOOKS[next])
	lighting.set_enabled(tuned and proposed)
	if result != OK:
		_fail("The pilot colours need the three matching model revisions.")
		return false
	look = next
	return true


func _suit() -> String:
	return "Orange" if look == 0 else String(appearance.LOOKS[look]).capitalize()


func _fail(reason: String) -> void:
	push_error(reason)
	if DisplayServer.get_name() != "headless":
		OS.alert(reason, "Scrapline Art Review")
	get_tree().quit(1)


func _style(fill: Color, x: int, y: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_content_margin_all(y)
	style.content_margin_left = x
	style.content_margin_right = x
	style.set_corner_radius_all(4)
	return style


func _bar(parent: Control, bottom: bool, right: bool = false) -> HBoxContainer:
	var panel := PanelContainer.new()
	parent.add_child(panel)
	panel.add_theme_stylebox_override("panel", _style(Color("0d161df0"), 15, 12))
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT if bottom else Control.PRESET_TOP_LEFT)
	if right:
		panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		panel.offset_right = -28
	else:
		panel.offset_left = 28
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN if bottom else Control.GROW_DIRECTION_END
	if bottom:
		panel.offset_bottom = -28
	else:
		panel.offset_top = 28
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	panel.add_child(row)
	return row


func _label(row: Control, title: String, heavy: bool, color: Color) -> Label:
	var item := Label.new()
	row.add_child(item)
	item.text = title
	item.add_theme_font_override("font", BOLD if heavy else REGULAR)
	item.add_theme_font_size_override("font_size", 26 if heavy else 21)
	item.add_theme_color_override("font_color", color)
	return item


func _button(key: Key, title: String, at_top: bool = false) -> void:
	var item := Button.new()
	(top_buttons if at_top else toolbar).add_child(item)
	buttons[key] = item
	item.text = title
	item.add_theme_font_override("font", REGULAR)
	item.add_theme_font_size_override("font_size", 22)
	item.add_theme_stylebox_override("hover", _style(PAPER, 12, 6))
	item.add_theme_stylebox_override("pressed", _style(AQUA, 12, 6))
	item.add_theme_color_override("font_hover_color", DARK)
	item.add_theme_color_override("font_pressed_color", DARK)
	item.focus_mode = Control.FOCUS_NONE
	item.pressed.connect(_key.bind(key))


func _build_ui() -> void:
	overlay = CanvasLayer.new()
	add_child(overlay)
	var root := Control.new()
	overlay.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top := _bar(root, false)
	if extended:
		var selector := MenuButton.new()
		top.add_child(selector)
		selector.text = site_name + " "
		DisplayMenu.add_arrow(selector, AMBER)
		selector.focus_mode = Control.FOCUS_NONE
		selector.tooltip_text = "Jump directly to a location"
		selector.add_theme_font_override("font", BOLD)
		selector.add_theme_font_size_override("font_size", 26)
		selector.add_theme_color_override("font_color", AMBER)
		var menu := selector.get_popup()
		menu.add_theme_font_override("font", REGULAR)
		menu.add_theme_font_size_override("font_size", 22)
		for i in locations.size():
			menu.add_item("  F%d     %s   " % [i + 1, NAMES[locations[i]]], i)
		menu.id_pressed.connect(_choose)
	else:
		_label(top, site_name, true, AMBER)
	status = _label(top, "", false, AQUA)
	top_buttons = _bar(root, false, true)
	display = DisplayMenu.new()
	top_buttons.add_child(display)
	display.preset_changed.connect(_reload_preset)
	if extended:
		_button(KEY_TAB, "", true)
	_button(KEY_V, "", true)
	_button(KEY_L, "", true)
	if location == "port" and required_models > 3:
		_button(KEY_G, "", true)
	if effects:
		_button(KEY_X, "", true)
	if appearance:
		_button(KEY_Y, "", true)
		buttons[KEY_Y].tooltip_text = "Try different pilot jackets, skin tones and hair colours"
	toolbar = _bar(root, true)
	for i in views.size():
		_button(KEY_1 + i, "%d   %s" % [i + 1, titles[i]])
	_button(KEY_K, "K   Tour")
	buttons[KEY_K].tooltip_text = "Play the recorded camera path in 3D. Choose a camera to leave the tour."
	_button(KEY_SPACE, "")
	_button(KEY_T, "")
	if clips.size() > 1 or location in CROWDS:
		_button(KEY_C, "")
		if location in CROWDS:
			buttons[KEY_C].tooltip_text = "Swap the three background walkers at the current time"
	_button(KEY_P, "")
	_button(KEY_M, "M   Stats")
	_button(KEY_R, "R   Reset")
	_button(KEY_H, "H   Hide")
	guidance = _label(root, "", false, PAPER)
	guidance.add_theme_color_override("font_shadow_color", Color.BLACK)
	guidance.add_theme_constant_override("shadow_outline_size", 5)
	guidance.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	guidance.offset_left = 32
	guidance.offset_top = -122
	light_status = _label(root, "", false, PAPER)
	light_status.add_theme_color_override("font_shadow_color", Color.BLACK)
	light_status.add_theme_constant_override("shadow_outline_size", 5)
	light_status.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	light_status.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	light_status.offset_right = -32
	light_status.offset_top = 104
	meter = Meter.new()
	root.add_child(meter)


func _refresh() -> void:
	var light := "17:45" if alternate else "15:15"
	if extended:
		buttons[KEY_TAB].text = "Tab   " + NAMES[_next()]
	if buttons.has(KEY_G):
		buttons[KEY_G].text = "G   Ground " + ("on" if dressing else "off")
	if appearance:
		buttons[KEY_Y].text = "Y   " + _suit()
	if effects:
		buttons[KEY_X].text = "X   Effects " + ("on" if effects.visible else "off")
	buttons[KEY_P].visible = _animated() or take != null or (effects and effects.visible)
	buttons[KEY_P].text = "P   Pause" if playing else ("P   Replay" if _finished() else "P   Play")
	buttons[KEY_V].text = "V   " + ("New light" if tuned else "Base light")
	buttons[KEY_L].text = "L   " + Distances.LABELS[distances.mode]
	if bay:
		light = "Bay" if alternate or (not proposed and location not in ["pilot", "pod"]) else "Task lights"
		if location in CROWDS:
			buttons[KEY_C].text = "C   " + ("New crew" if stage.enabled else "Old crew")
		elif buttons.has(KEY_C):
			buttons[KEY_C].text = "C   " + clip.replace("_", " ")
	var shot := "Tour" if take else ("Free camera" if moved else titles[index])
	if location == "departure":
		var lane := "West" if stage.departure_tick < stage.CHANGE_TICK else "East"
		shot = "Start %s   %s" % [titles[index], lane] + ("   Tour" if take else ("   Free" if moved else ""))
	status.text = "   /   %s   /   %s   /   %s" % ["NEW ASSETS" if proposed else "ORIGINAL", shot, light]
	guidance.text = "Right-drag to look   /   Wheel to zoom   /   WASD to move   /   Q & E for height   /   F fullscreen   /   Esc exit"
	if bay and views[index] == "player" and proposed and not moved:
		guidance.text = "Your pilot wears orange.   " + ("The mechanic wears a white helmet." if location == "grid" else "The technician in teal carries a radio.")
	if location in ["lift", "pod"] and not moved and proposed:
		guidance.text = "Press P to pause and use the arrows to inspect contact.   /   Home to rewind"
	if location == "route" and not moved and proposed:
		guidance.text = "Pilot in %s with a headset.   The technician in teal carries a radio.   The mechanic checks the charger." % _suit().to_lower()
	if location == "traffic" and not moved and proposed:
		guidance.text = "C changes the passing crew.   /   The technician in teal keeps the radio.   /   P pauses the walk."
	if location == "departure" and not moved and proposed:
		guidance.text = "1–5 change the start time.   /   2 and 3 are one room tick apart.   /   C swaps the crew.   /   P pauses the walk."
	if location == "drive" and not moved and proposed:
		guidance.text = "1 stays with the drone.   /   2 switches to the headset on approach.   /   P to pause   /   Home to rewind"
	if take:
		guidance.text = "K to leave the tour   /   P to pause   /   H for a clean view   /   Space to compare" if proposed else "Tour paused   /   K to leave the tour   /   Space to return to the new art"
	if proposed and not playing and buttons[KEY_P].visible:
		var current := seconds if _animated() or take else effects_time
		var length := _duration() if _animated() or take else Effects.LOOP
		guidance.text = "%.2f / %.2f s     Left or right arrow to step one frame     /     Home to rewind     /     P to play" % [current, length]
	light_status.text = ""
	buttons[KEY_SPACE].text = "Space   Show original" if proposed else "Space   Show new"
	buttons[KEY_T].text = "T   Lighting" if bay else "T   Time"
	for key in buttons:
		var selected: bool = key == KEY_1 + index and (location == "departure" or (not moved and not take))
		var active: bool = selected or (key == KEY_SPACE and proposed) or (key == KEY_M and meter.visible)
		if key == KEY_K:
			buttons[key].disabled = not proposed and not take
		elif key in [KEY_V, KEY_L, KEY_G, KEY_X, KEY_C, KEY_P, KEY_Y] or (key == KEY_T and bay):
			buttons[key].disabled = not proposed or (take and key == KEY_C and location not in CROWDS)
		active = active or (proposed and ((key == KEY_K and take) or (key == KEY_V and tuned) or (key == KEY_G and dressing)
				or (key == KEY_X and effects.visible)))
		buttons[key].add_theme_stylebox_override("normal", _style(AMBER if active else Color("293842"), 12, 6))
		buttons[key].add_theme_color_override("font_color", DARK if active else PAPER)


func _start_take() -> void:
	take = CameraTake.new(stage, location, effects)
	if clips:
		clip = clips[0]
	moved = false
	seconds = 0.0
	playing = true
	_sample()


func _select(i: int) -> void:
	# Keep the walk clock when changing room starts, just as the drive
	# matches the two robot feeds to the same recorded instant.
	var previous := 0 if take else index
	var keep_time := location == "departure" or (location == "drive" and i != previous and i < 2 and previous < 2)
	take = null
	index = i
	if location == "departure":
		if stage.set_departure(DEPARTURES[i] / float(stage.HZ)) != OK:
			_fail("Could not set the Pilot Bay departure time.")
			return
	else:
		stage.set_view(views[i])
	if location == "grid":
		# Show the hand contact until playback. Rounds starts at the aisle entrance.
		clip = "Grid_Rounds"
		playing = views[i] == "walk"
		seconds = 0.0 if playing else 4.25
		stage.pose(clip, seconds)
	elif location in ["lift", "pod"]:
		stage.pose(clip, seconds)
	elif location in ROUTES:
		if not keep_time:
			playing = views[i] in ["follow", "switch"]
			seconds = stage.cue(views[i])
		stage.seek_route(seconds, true)
	distances.apply(camera)
	origin = camera.position
	moved = false
	_refresh()


func _key(key: Key) -> void:
	if changing:
		return
	if key >= KEY_F1 and key < KEY_F1 + locations.size():
		_choose(key - KEY_F1)
		return
	if key == KEY_TAB and extended:
		_choose(locations.find(_next()))
		return
	if buttons.has(key) and buttons[key].disabled:
		return
	if key >= KEY_1 and key < KEY_1 + views.size():
		_select(key - KEY_1)
		return
	match key:
		KEY_ESCAPE:
			get_tree().quit()
		KEY_F, KEY_F11:
			var fullscreen := get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
			Settings.set_value("window_mode", 0 if fullscreen else 1, false)
		KEY_R:
			_select(index)
		KEY_H:
			overlay.visible = not overlay.visible
		KEY_M:
			meter.toggle()
		KEY_K:
			if take:
				_select(index)
			else:
				_start_take()
		KEY_Y:
			if appearance and not _set_look((look + 1) % appearance.LOOKS.size()):
				return
		KEY_SPACE, KEY_B:
			proposed = not proposed
			stage.set_proposed(proposed)
			lighting.set_enabled(tuned and proposed)
		KEY_L:
			distances.mode = (distances.mode + 1) % Distances.LABELS.size()
			distances.apply(camera)
		KEY_V:
			tuned = not tuned
			lighting.set_enabled(proposed and tuned)
		KEY_G:
			if buttons.has(KEY_G):
				dressing = not dressing
				stage.ground.visible = dressing
		KEY_X:
			if effects:
				effects.visible = not effects.visible
				if not take:
					playing = true
					effects_time = 0.0
				effects.sample(effects_time)
		KEY_T:
			lighting.set_enabled(false)
			alternate = not alternate
			if bay:
				stage.task_lights.visible = not alternate
			else:
				stage.weather.hour = 17.75 if alternate else 15.25
				stage.weather.force("clear")
			lighting.set_enabled(tuned and proposed)
		KEY_C:
			if location in CROWDS:
				stage.set_crowd(not stage.enabled)
			elif clips.size() > 1:
				playing = true
				clip = clips[(clips.find(clip) + 1) % clips.size()]
				seconds = 0.0
				_sample()
		KEY_P:
			if _animated() or take:
				if _finished():
					seconds = 0.0
					_sample()
				playing = not playing
			elif effects and effects.visible:
				playing = not playing
		KEY_HOME, KEY_LEFT, KEY_RIGHT:
			if not proposed or not buttons[KEY_P].visible:
				return
			var change := (-1.0 if key == KEY_LEFT else 1.0) / CameraTake.fps(location)
			playing = false
			if _animated() or take:
				# The last sample occupies a whole frame. Step from its
				# actual timestamp even after the clock reaches duration.
				var at := minf(seconds, take.last_frame()) if take else seconds
				seconds = 0.0 if key == KEY_HOME else clampf(at + change, 0.0, _duration())
				# Repeated steps from Home must hit the same cut as
				# frame_index / FPS, without accumulating round-off.
				var frame := seconds * CameraTake.fps(location)
				if absf(frame - roundf(frame)) < 1e-8:
					seconds = roundf(frame) / CameraTake.fps(location)
				if take and (seconds >= take.last_frame() or is_equal_approx(seconds, take.last_frame())):
					seconds = take.duration
				_sample()
			else:
				effects_time = 0.0 if key == KEY_HOME else clampf(effects_time + change, 0.0, Effects.LOOP)
				effects.sample(effects_time)
		_:
			return
	_refresh()


func _manual() -> void:
	# Leave the lens and pose where they are when the user takes control.
	if take:
		take = null
		origin = camera.position
	if location == "drive" and not stage.invalid:
		stage.inspect_hull()
	if not moved:
		moved = true
		_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if camera == null or changing:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		_key(event.keycode)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		var sensitivity := 0.000045 * camera.fov
		camera.rotation.y -= event.relative.x * sensitivity
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * sensitivity, -1.53, 1.53)
		_manual()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			camera.fov = clampf(camera.fov + (-3 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 3), 12, 95)
			_manual()


func _axis(negative: Key, positive: Key) -> float:
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))


func _move(direction: Vector3, distance: float) -> void:
	var offset := camera.position - origin + direction.normalized() * distance
	camera.position = origin + offset.limit_length(10.0 if bay else 38.0)
	camera.position.y = clampf(camera.position.y, 0.1, 5.5 if bay else 14.0)
	_manual()


func _duration() -> float:
	if take:
		return take.duration
	return stage.DURATION if location in ROUTES else stage.animation.get_animation(clip).length


func _finished() -> bool:
	return (take or location in ROUTES or clip == "Grid_Rounds") and seconds >= _duration()


func _sample() -> void:
	if take:
		take.sample(seconds)
		origin = camera.position
		if effects:
			effects_time = seconds
	elif location in ROUTES:
		stage.seek_route(seconds, not moved)
		if not moved:
			origin = camera.position
	else:
		# pose() loops at the clip boundary. Hold the last frame of a one-way crossing.
		stage.pose(clip, minf(seconds, _duration() - 0.0001))
	distances.apply(camera)


func _advance(delta: float) -> void:
	if not proposed:
		return
	if not take and effects and effects.visible and playing:
		effects_time = fposmod(effects_time + delta, Effects.LOOP)
		effects.sample(effects_time)
	if (not _animated() and not take) or not playing:
		return
	seconds += delta
	if _finished():
		seconds = _duration()
		playing = false
		_refresh()
	else:
		seconds = fposmod(seconds, _duration())
	_sample()


func _process(delta: float) -> void:
	if camera == null or measuring or changing:
		return
	_advance(delta)
	var vector := camera.basis * Vector3(_axis(KEY_A, KEY_D), 0, _axis(KEY_W, KEY_S))
	vector.y += _axis(KEY_Q, KEY_E)
	if vector.length_squared() > 0.0:
		var speed := 1.65 if bay else 4.2
		_move(vector, speed * minf(delta, 0.10) * (2.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0))
	if proposed and ((not _animated() and not take) or not playing or not vector.is_zero_approx()):
		distances.apply(camera)
	if distances.mode == 1 and proposed:
		light_status.text = "Full  %d     /     Middle  %d     /     Far  %d" % distances.totals
	elif not light_status.text.is_empty():
		light_status.text = ""


func _verify() -> void:
	measuring = true
	display.populate()
	var prior := int(Settings.get_value("screen_aa"))
	display.choose(DisplayMenu.FILTER + 2)
	if Settings.get_value("screen_aa") != 2 or display.get_popup().item_count != 15:
		return _fail("Display menu does not match Settings.")
	display.choose(DisplayMenu.FILTER + prior)
	display.choose(DisplayMenu.RESOLUTION + 2)
	if Settings.get_value("resolution") != 2:
		return _fail("Failed preview resolution switch.")
	display.choose(DisplayMenu.RESOLUTION)
	if not _check_stage():
		return _fail("Failed review checks in " + site_name)
	for i in range(1, locations.size()):
		if not _open(_next()) or not _check_stage():
			return _fail("Failed checks in " + site_name)
	print("FIELD_REVIEW_OK ", OS.get_user_data_dir().get_file())
	get_tree().quit()


func _check_pair() -> bool:
	if location not in ["lift", "pod"]:
		return true
	var performers := 0
	for group in distances.groups:
		var player: AnimationPlayer = group.players[0]
		if not player:
			continue
		if not player.has_animation(clip) or not is_equal_approx(player.get_animation(clip).length, 10.0):
			return false
		if player.assigned_animation != clip or not is_equal_approx(player.current_animation_position, seconds):
			return false
		performers += 1
	return performers == 2


func _check_take() -> bool:
	_key(KEY_K)
	if not take or not playing or not buttons[KEY_P].visible:
		return false
	var first := camera.transform
	var span := take.duration
	if location == "pod":
		_key(KEY_HOME)
		for frame in range(1, 56):
			_key(KEY_RIGHT)
			var insert := camera.transform.is_equal_approx(take.controls)
			if not _check_pair() or insert != (frame >= 24 and frame < 54):
				return false
		_key(KEY_LEFT)
		if camera.transform.is_equal_approx(take.controls):
			return false
		_key(KEY_LEFT)
		if not camera.transform.is_equal_approx(take.controls):
			return false
		_key(KEY_HOME)
		_key(KEY_P)
	_advance(span * 0.5)
	if not _check_pair():
		return false
	var mid := camera.transform
	var lens := camera.fov
	_key(KEY_SPACE)
	_advance(0.6)
	if not is_equal_approx(seconds, span * 0.5) or camera.transform != mid:
		return false
	_key(KEY_SPACE)
	_key(KEY_P)
	_advance(0.2)
	_key(KEY_RIGHT)
	_key(KEY_LEFT)
	if playing or not camera.transform.is_equal_approx(mid) or not is_equal_approx(camera.fov, lens):
		return false
	if not distances.check():
		return false
	_key(KEY_P)
	_advance(span)
	if playing or not _finished():
		return false
	_key(KEY_LEFT)
	if not is_equal_approx(seconds, span - 2.0 / CameraTake.fps(location)):
		return false
	_key(KEY_RIGHT)
	if playing or not _finished():
		return false
	_key(KEY_P)
	if not playing or not is_zero_approx(seconds) or not camera.transform.is_equal_approx(first):
		return false
	_move(Vector3.RIGHT, 0.2)
	if take or not moved:
		return false
	_key(KEY_K)
	_key(KEY_SPACE)
	_key(KEY_K)
	if take or proposed:
		return false
	_key(KEY_SPACE)
	if effects:
		_key(KEY_X)
	return take == null and not moved and (not effects or not effects.visible)


func _check_departure() -> bool:
	_key(KEY_HOME)
	_key(KEY_P)
	_advance(5.0)
	_key(KEY_2)
	if not playing or seconds != 5.0 or stage.departure_tick != 389 or not status.text.contains("West"):
		return false
	_key(KEY_P)
	var west := camera.transform
	var west_lane: Curve3D = stage.path
	for i in DEPARTURES.size():
		_key(KEY_1 + i)
		if playing or seconds != 5.0 or stage.departure_tick != DEPARTURES[i]:
			return false
		if not is_equal_approx(stage.bay._t, seconds + DEPARTURES[i] / 60.0):
			return false
		if (stage.path == west_lane) != (i < 2) or (i >= 2 and camera.transform.is_equal_approx(west)):
			return false
	_key(KEY_3)
	var east := camera.transform
	_key(KEY_K)
	_advance(5.0)
	_key(KEY_P)
	_key(KEY_C)
	if not take or take.duration != 14.0 or playing or stage.enabled or stage.crowd.visible or not status.text.contains("East"):
		return false
	_key(KEY_C)
	if not stage.crowd.visible or not camera.transform.is_equal_approx(east) or stage.departure_tick != 390:
		return false
	_key(KEY_K)
	_key(KEY_2)
	return not playing and seconds == 5.0 and camera.transform.is_equal_approx(west)


func _check_motion() -> bool:
	if location == "departure":
		return _check_departure()
	if location not in ["drive", "traffic"]:
		return true
	_select(0)
	_advance(3.1)
	_key(KEY_P)
	var pose := camera.transform
	if location == "traffic":
		_key(KEY_C)
		if stage.enabled or stage.crowd.visible:
			return false
		_key(KEY_C)
		if not stage.crowd.visible or stage.pilots.size() != 3:
			return false
	else:
		_key(KEY_2)
		if stage.invalid or camera.transform.is_equal_approx(pose) or playing:
			return false
		var mask := camera.cull_mask
		_move(Vector3.RIGHT, 0.1)
		if camera.cull_mask != mask:
			return false
		_move(Vector3.RIGHT, 3.0)
		if camera.cull_mask == mask:
			return false
		_key(KEY_1)
		if mask == camera.cull_mask:
			return false
	return not playing and is_equal_approx(seconds, 3.1) and camera.transform.is_equal_approx(pose)


func _check_stage() -> bool:
	var proposal: Node3D = stage.proposal if bay else stage.models
	var count := required_models
	if distances.groups.size() != count or not _check_take() or not _check_motion():
		return false
	_key(KEY_M)
	if not meter.visible:
		return false
	_key(KEY_M)
	if meter.visible:
		return false
	if appearance:
		var before: Transform3D = pilot_levels[0].transform
		var prior := seconds
		for i in appearance.LOOKS.size():
			_key(KEY_Y)
			if look != (i + 1) % appearance.LOOKS.size() or prior != seconds or pilot_levels[0].transform != before:
				return false
			_key(KEY_V)
			_key(KEY_V)
			if not distances.check() or not _check_pair():
				return false
	for i in views.size():
		_select(i)
		var original := camera.transform
		_key(KEY_SPACE)
		if proposal.visible or camera.transform != original or (effects and effects.is_visible_in_tree()):
			return false
		_key(KEY_SPACE)
		_move(Vector3.FORWARD, 0.35)
		if not proposal.visible or camera.transform == original:
			return false
		_key(KEY_R)
		if not camera.transform.is_equal_approx(original):
			return false
		for turn in range(4):
			_key(KEY_L)
			if not distances.check():
				return false
	if _animated():
		_key(KEY_L)
		_key(KEY_L)
		playing = true
		_advance(0.31)
		if not distances.check() or not _check_pair():
			return false
		_key(KEY_L)
		_advance(0.37)
		if not distances.check() or not _check_pair():
			return false
		_key(KEY_L)
	if location == "grid" or location in ROUTES:
		_select(3 if location == "grid" else 0)
		_advance(_duration() + 0.1)
		if playing or not _finished():
			return false
		_key(KEY_P)
		if not playing or seconds != 0.0:
			return false
	if effects:
		_key(KEY_X)
		_advance(2.18)
		if not effects.is_visible_in_tree() or not is_equal_approx(effects_time, 2.18):
			return false
		_key(KEY_SPACE)
		if effects.is_visible_in_tree():
			return false
		_key(KEY_SPACE)
	if effects or _animated():
		_key(KEY_HOME)
		_key(KEY_RIGHT)
		_advance(2.5)
		if playing or not is_equal_approx(seconds if _animated() else effects_time, 1.0 / CameraTake.fps(location)):
			return false
		_key(KEY_LEFT)
		if not is_zero_approx(seconds if _animated() else effects_time):
			return false
	if effects:
		_key(KEY_X)
	_key(KEY_V)
	_key(KEY_T)
	if bay:
		playing = true
		if clips.size() > 1:
			_key(KEY_C)
			if stage.animation.current_animation != clips[1]:
				return false
		_key(KEY_P)
		if stage.task_lights.visible or playing:
			return false
	elif stage.weather.hour != 17.75:
		return false
	if buttons.has(KEY_G):
		_key(KEY_G)
		if stage.ground.visible:
			return false
		_key(KEY_G)
	_key(KEY_T)
	_key(KEY_V)
	_key(KEY_H)
	if location == "drive" and stage.invalid:
		return false
	print(site_name, " / ", views.size(), " starts / " if location == "departure" else " cameras / ", count, " model sets")
	return not overlay.visible
