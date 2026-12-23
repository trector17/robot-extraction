extends CanvasLayer
## Pause menu + settings screen (autoload "PauseMenu").
##
## Esc (or Start on a pad) opens it anywhere a scene didn't already use the
## key (hub panels and the arena replay keep their own Esc). The game tree is
## paused while it is open. Pages: main (Resume / Settings / Controls / Quit)
## and Settings with Gameplay, Graphics, Audio, Controls and Accessibility (C55) tabs, plus the
## Field Manual (C25, scripts/ui/field_manual.gd): "How do I...?" answers.
##
## Other screens can open the settings directly with PauseMenu.open_settings().
##
## Run integrity (RunGuard): mid-run, "quit to desktop" asks first and then
## severs the link under the zone's death rule (Outer Yard: haul lost; Red
## Yard: equipped parts lost too).

signal opened
signal closed

const LAUNCH_SCENE := "res://scenes/launch.tscn"
const Style := preload("res://scripts/garage/garage_style.gd")
const PadInputScript := preload("res://scripts/input/pad_input.gd")

var is_open: bool = false
var root: Control
var dim: ColorRect
var main_page: Control
var settings_page: Control
var confirm_page: Control            # mid-run quit confirm
var manual_page: FieldManual         # C25: Field Manual
var _confirm_title: Label
var _confirm_body: Label
var _quit_button: Button
var _menu_button: Button        # "Return to main menu" (hidden on the start screen)
var _confirm_menu := false      # confirm page is for "return to main menu" (not "quit to desktop")
var _concede_button: Button     # Ranked Ring only
var _confirm_go: Button
var _confirm_head: Label
var _confirm_back: Button
var _confirm_forfeit := false   # confirm page is for "Forfeit bout" (no quit)
var tabs: TabContainer
var _mouse_before: int = Input.MOUSE_MODE_VISIBLE
var _mouse_at_press: int = -1
var _press_frame: int = -1
var _opened_direct: bool = false
var _paused_before: bool = false
var _capture_action: String = ""
var _capture_button: Button = null
var _bind_buttons: Dictionary = {}   # action -> Button
var _pad_bind_buttons: Dictionary = {}   # action -> Button (C34 gamepad rebinding)
var _capture_pad: bool = false       # the running capture wants a pad button
var pad_focus: PadFocus
var _status: Label
var _controls: Dictionary = {}       # settings key -> Control (for refresh)
var _dragging: bool = false
var _sub: Label                      # "LINK PAUSED" line, shows the economy profile
var _profile_pick: OptionButton
var _profile_note: Label
var _gfx_note: Label
var _resolution_note: Label
var _reset_button: Button            # Settings > Gameplay > Save: Reset save
var _reset_note: Label
var _reset_armed: bool = false
var _rarity_key: HBoxContainer       # C55: tier pips + colours preview
var _build_stamp: Label              # C56: version · commit · date · profile, bottom-right
var bug_report: BugReport            # C56: F8 bug-report bundles


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	root.visible = false
	A11y.scale_text(root)  # C55: Settings > Accessibility > Text size
	Settings.changed.connect(_on_setting_changed)
	get_window().size_changed.connect(_refresh_resolution_note)
	bug_report = BugReport.new()
	bug_report.name = "BugReport"
	add_child(bug_report)


# -------------------------------------------------------------------- input
func _input(event: InputEvent) -> void:
	if _capture_action != "":
		_handle_capture(event)
		return
	if is_open and _pad_nav(event):
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("release_mouse"):
		_mouse_at_press = Input.mouse_mode
		_press_frame = Engine.get_process_frames()
		if is_open:
			get_viewport().set_input_as_handled()
			if (settings_page.visible and not _opened_direct) or confirm_page.visible or manual_page.visible:
				_show_main()
			else:
				close()


## C34: B backs out like Esc; LB / RB switch settings tabs.
func _pad_nav(event: InputEvent) -> bool:
	var b := event as InputEventJoypadButton
	if b == null or not b.pressed:
		return false
	match b.button_index:
		JOY_BUTTON_B:
			if (settings_page.visible and not _opened_direct) or confirm_page.visible:
				_show_main()
			else:
				close()
			return true
		JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
			if settings_page.visible:
				var step := 1 if b.button_index == JOY_BUTTON_RIGHT_SHOULDER else -1
				tabs.current_tab = posmod(tabs.current_tab + step, tabs.get_tab_count())
				_pad_refocus()
				return true
	return false


## After a page / tab change on a pad, put focus on the new page.
func _pad_refocus() -> void:
	if pad_focus != null and pad_focus.active:
		pad_focus.call_deferred("focus_first")


func _unhandled_input(event: InputEvent) -> void:
	if is_open or _capture_action != "":
		return
	if event.is_action_pressed("release_mouse") and _can_open():
		get_viewport().set_input_as_handled()
		open()


func _can_open() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	return get_tree().current_scene != null


# -------------------------------------------------------------- open/close
func open() -> void:
	if is_open:
		return
	is_open = true
	_opened_direct = false
	# Use the mouse mode from before this Esc press only if the press is
	# from this frame (a scene may have consumed an earlier one).
	var fresh := _mouse_at_press >= 0 and Engine.get_process_frames() - _press_frame <= 1
	_mouse_before = _mouse_at_press if fresh else Input.mouse_mode
	_mouse_at_press = -1
	_paused_before = get_tree().paused
	get_tree().paused = true
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	root.visible = true
	_refresh_profile()
	_show_main()
	if PadInputScript.using_gamepad and pad_focus != null:
		pad_focus.set_active(true)
		_pad_refocus()
	UiMotion.open(root)  # C106: whoosh + fade/settle (instant with Reduce motion)
	opened.emit()


## Opens straight onto the settings tabs (from a garage / hub button).
func open_settings(tab: int = 0) -> void:
	open()
	_opened_direct = true
	_show_settings(tab)


func close() -> void:
	if not is_open:
		return
	_cancel_capture()
	is_open = false
	UiMotion.close(root, func() -> void:
		if not is_open:
			root.visible = false)
	get_tree().paused = _paused_before
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = _mouse_before as Input.MouseMode
	# Let a robot whose input Esc released take the controls back.
	if _mouse_before == Input.MOUSE_MODE_CAPTURED:
		for n in get_tree().get_nodes_in_group("combat_robots"):
			if n.has_method("_set_released"):
				n.call("_set_released", false)
	closed.emit()


## Quit button. Mid-run it opens the confirm page instead (see _confirm_quit).
func _quit() -> void:
	_confirm_menu = false
	if RunGuard.live_world(get_tree()) != null:
		_show_confirm()
		return
	_save_and_quit()


## "Return to main menu" button. Mid-run it asks first, exactly like quitting
## (leaving a raid is a severed link; the Ring forfeits the bout).
func _to_main_menu() -> void:
	_confirm_menu = true
	if RunGuard.live_world(get_tree()) != null:
		_show_confirm()
		return
	_return_to_menu()


## True on the start screen, where there is no menu to go back to.
func on_start_screen() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path == LAUNCH_SCENE


## Saves, closes the pause menu and loads the start screen. The saves are
## written again once the old scene is gone (hub tables refund their chips in
## _exit_tree) and then reloaded, so the next pilot starts from a clean state.
func _return_to_menu() -> void:
	_confirm_menu = false
	_save_progress()
	close()
	get_tree().change_scene_to_file(LAUNCH_SCENE)
	await get_tree().scene_changed
	_save_progress()
	SaveProfile.reload_saves()


## Confirmed: sever the run (zone death rule, saved) and quit. From the
## "Forfeit bout" confirm it gives the bout up and stays in the game instead.
func _confirm_quit() -> void:
	if _confirm_forfeit:
		_concede()
		return
	var world := RunGuard.live_world(get_tree())
	if world and world.has_method("concede"):
		world.call("concede")  # Ranked Ring: the bout is forfeited and saved
	elif world:
		world.call("sever_on_quit")
	if _confirm_menu:
		_return_to_menu()
		return
	_save_and_quit()


## Ranked Ring "Forfeit bout": asks first (it costs the entry fee and rating).
func _ask_forfeit() -> void:
	var world := RunGuard.live_world(get_tree())
	if world == null or not world.has_method("concede"):
		return
	_confirm_forfeit = true
	_confirm_head.text = "GIVE UP THE BOUT?"
	_confirm_title.text = "FORFEIT = LOSS"
	_confirm_body.text = "The bout counts as a loss: the entry fee is gone and your rating drops. Your parts are safe and you go back to the Ring terminal."
	_confirm_go.text = "Forfeit bout"
	_confirm_back.text = "Keep fighting"
	main_page.visible = false
	settings_page.visible = false
	confirm_page.visible = true


## Ranked Ring: give the bout up and go back to the hub.
func _concede() -> void:
	_confirm_forfeit = false
	var world := RunGuard.live_world(get_tree())
	if world and world.has_method("concede"):
		close()
		world.call("concede")


## The confirm text for the current run: [title, body], or [] outside a run.
func quit_warning() -> Array:
	var world := RunGuard.live_world(get_tree())
	if world == null:
		return []
	if world.has_method("concede"):
		return ["Quit = bout forfeited", "You're mid-bout in the Ranked Ring. Quitting forfeits it: it counts as a loss, the entry fee is gone and your rating drops. Your parts are safe.\n\nClosing the window or crashing counts the same."]
	var map_id := String(world.get("map_id"))
	var zone := String(world.get("player_zone"))
	var junk := bool(world.get("junk_run"))
	var title := RunGuard.quit_warning(map_id, zone, junk)
	var zname := String(MapDB.zone(map_id, zone).get("name", zone))
	var body := "You're mid-run in %s. Quitting counts as a severed link:\n" % Grammar.the_(zname)
	if junk:
		body += "everything you're carrying is lost. The junkyard bot costs nothing: its parts and your gadget belt are safe."
		body += "\n\nClosing the window or crashing counts the same."
		return [title, body]
	# C126 (D7): say exactly what the quit costs: the parts, the wear, the belt.
	body += "• Haul: everything you're carrying is lost.\n"
	# Preview from the deployed build, not what is worn now: a quit runs
	# FieldSwap.settle(player, false) first, which restores
	# GameState.active_loadout() before the death rules pick the losses.
	var lo: Dictionary = GameState.active_loadout()
	var wear := wear_pct()
	if title.contains("equipped"):
		var lost: Array = RunGuard.preview_losses(map_id, zone, lo)
		var names: Array = lost.map(func(e: Dictionary) -> String: return "%s (%s)" % [PartDB.part_name(String(e["id"])), PartDB.SLOT_LABELS.get(String(e["slot"]), String(e["slot"]))])
		var tags := RunGuard.spare_tags() + int(MapDB.death_rules(map_id, zone).get("recall_tags", 0))
		body += "• Equipped parts lost: %s" % (", ".join(names) if not names.is_empty() else "none")
		body += " (%d Recall Tag%s %s).\n" % [tags, "" if tags == 1 else "s", RunGuard.tag_keeps(tags)] if tags > 0 else ".\n"
		body += "• Wear: the parts you keep come home -%d%% condition.\n" % wear
	else:
		body += "• Wear: your equipped parts come home -%d%% condition.\n" % wear
	var belt := belt_line()
	var packed: Array = GameState.active_run.get("packed", [])  # C84: loadout bag spares
	if not packed.is_empty():
		body += "• Packed bag lost: %d spare%s (~%s Cr).\n" % [packed.size(), "" if packed.size() == 1 else "s", HaulValue.cr(LoadoutBag.value(packed))]
	body += ("• Gadget belt lost: %s." % belt) if belt != "" else "• Gadget belt: empty, nothing to lose."
	body += "\n\nClosing the window counts the same (a crash too, with lighter wear)."
	return [title, body]


## Condition each equipped part loses on a quit (GameState.WEAR_SEVERED, Wear Guard perk applied).
static func wear_pct() -> int:
	return int(round(GameState.WEAR_SEVERED * Perks.mult("wear") * 100.0))


## "2x Smoke Bomb, 1x EMP Mine": what is on the gadget belt now ("" if empty).
static func belt_line() -> String:
	var out: Array = []
	for s in GadgetStock.belt():
		if int(s.get("count", 0)) > 0:
			out.append("%dx %s" % [int(s["count"]), GadgetDB.gadget_name(String(s["id"]))])
	return ", ".join(out)


func _save_progress() -> void:
	for n in [GameState, HubState]:
		if n and n.has_method("save_game"):
			n.call("save_game")


func _save_and_quit() -> void:
	_save_progress()
	get_tree().quit()


# -------------------------------------------------------------------- build
func _build() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = Style.theme()
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	dim = ColorRect.new()
	dim.color = Color(0.02, 0.025, 0.035, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	# Scanline strip across the top for a headset-HUD feel.
	var strip := ColorRect.new()
	strip.color = Color(Style.ACCENT, 0.85)
	strip.set_anchors_preset(Control.PRESET_TOP_WIDE)
	strip.custom_minimum_size = Vector2(0, 3)
	root.add_child(strip)

	main_page = _build_main()
	root.add_child(main_page)
	settings_page = _build_settings()
	root.add_child(settings_page)
	confirm_page = _build_confirm()
	root.add_child(confirm_page)
	manual_page = FieldManual.new()
	manual_page.visible = false
	manual_page.back_requested.connect(_show_main)
	root.add_child(manual_page)
	_build_stamp = BuildInfo.corner_label(12, 0.6)
	root.add_child(_build_stamp)
	# C34: D-pad / stick focus on a pad; the first control of the open page.
	pad_focus = PadFocus.attach(root, _pad_first)


func _pad_first() -> Control:
	if settings_page.visible and pad_focus != null:
		return pad_focus._first_focusable(tabs.get_current_tab_control())
	return null


func _center(w: float, h: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Style.box(Color(0.07, 0.075, 0.09, 0.98), Style.ACCENT_DIM, 1, 8, 22))
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.custom_minimum_size = Vector2(w, h)
	p.offset_left = -w * 0.5
	p.offset_right = w * 0.5
	p.offset_top = -h * 0.5
	p.offset_bottom = h * 0.5
	return p


func _build_main() -> Control:
	var p := _center(420, 520)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	var title := Style.label("SCRAPLINE", 34, Style.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := Style.label("LINK PAUSED", 13, Style.TEXT_DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	_sub = sub
	v.add_child(Style.hsep())
	var resume := Style.accent_button("Resume", 20)
	resume.custom_minimum_size = Vector2(0, 52)
	resume.pressed.connect(close)
	v.add_child(resume)
	for row in [["Field Manual", show_manual],
			["Settings", func() -> void: _show_settings(0)],
			["Controls", func() -> void: _show_settings(3)],
			["Audio", func() -> void: _show_settings(2)]]:
		var b := Style.button(String(row[0]), 17)
		b.custom_minimum_size = Vector2(0, 44)
		b.pressed.connect(row[1])
		v.add_child(b)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(spacer)
	var concede := Style.button("Forfeit bout", 15)
	concede.custom_minimum_size = Vector2(0, 40)
	concede.add_theme_color_override("font_color", Style.BAD)
	concede.pressed.connect(_ask_forfeit)
	concede.visible = false
	v.add_child(concede)
	_concede_button = concede
	var menu := Style.button("Return to main menu", 15)
	menu.custom_minimum_size = Vector2(0, 40)
	menu.pressed.connect(_to_main_menu)
	v.add_child(menu)
	_menu_button = menu
	var quit := Style.button("Save and quit to desktop", 15)
	quit.custom_minimum_size = Vector2(0, 40)
	quit.add_theme_color_override("font_color", Style.BAD)
	quit.pressed.connect(_quit)
	v.add_child(quit)
	_quit_button = quit
	var hint := Style.label("Esc / Start to resume", 12, Style.TEXT_FAINT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint)
	return p


func _build_settings() -> Control:
	var p := _center(860, 640)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var t := Style.label("SETTINGS", 24, Style.ACCENT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	_status = Style.label("", 13, Style.TEXT_DIM)
	head.add_child(_status)

	tabs = TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(tabs)
	tabs.add_child(_tab_gameplay())
	tabs.add_child(_tab_graphics())
	tabs.add_child(_tab_audio())
	tabs.add_child(_tab_controls())
	tabs.add_child(_tab_accessibility())

	var foot := HBoxContainer.new()
	v.add_child(foot)
	var reset := Style.button("Reset this tab", 14)
	reset.pressed.connect(_reset_tab)
	foot.add_child(reset)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)
	var back := Style.accent_button("Done", 16)
	back.custom_minimum_size = Vector2(140, 40)
	back.pressed.connect(func() -> void:
		if _opened_direct:
			close()
		else:
			_show_main())
	foot.add_child(back)
	return p


func _scroll_page(title: String) -> Array:
	var sc := ScrollContainer.new()
	sc.name = title
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true  # C34: pad focus scrolls the page
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 8)
	sc.add_child(v)
	return [sc, v]


func _section(v: VBoxContainer, text: String) -> void:
	var l := Style.header(text)
	if v.get_child_count() > 0:
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(0, 6)
		v.add_child(gap)
	v.add_child(l)


func _row(v: VBoxContainer, text: String, hint: String = "") -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var l := Style.label(text, 15)
	l.custom_minimum_size = Vector2(250, 0)
	if hint != "":
		l.tooltip_text = hint
		l.mouse_filter = Control.MOUSE_FILTER_PASS
	h.add_child(l)
	v.add_child(h)
	return h


func _slider(v: VBoxContainer, key: String, text: String, lo: float, hi: float, step: float, fmt: Callable, hint: String = "") -> void:
	var h := _row(v, text, hint)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = Vector2(260, 24)
	s.focus_mode = Control.FOCUS_NONE
	h.add_child(s)
	var val := Style.label("", 14, Style.ACCENT)
	val.custom_minimum_size = Vector2(70, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(val)
	s.value = float(Settings.get_value(key))
	val.text = String(fmt.call(s.value))
	s.value_changed.connect(func(x: float) -> void:
		val.text = String(fmt.call(x))
		if _dragging:  # C106: a tick per step while you drag (not when a reset moves it)
			SoundKit.tick(inverse_lerp(s.min_value, s.max_value, x))
		Settings.set_value(key, x, not _dragging))
	s.drag_started.connect(func() -> void: _dragging = true)
	s.drag_ended.connect(func(_c: bool) -> void:
		_dragging = false
		Settings.save_settings())
	_controls[key] = [s, val, fmt]


func _toggle(v: VBoxContainer, key: String, text: String, hint: String = "") -> void:
	var h := _row(v, text, hint)
	var c := CheckButton.new()
	c.focus_mode = Control.FOCUS_NONE
	c.button_pressed = bool(Settings.get_value(key))
	c.toggled.connect(func(on: bool) -> void: Settings.set_value(key, on))
	h.add_child(c)
	_controls[key] = [c]


func _option(v: VBoxContainer, key: String, text: String, items: Array, hint: String = "") -> void:
	var h := _row(v, text, hint)
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	o.custom_minimum_size = Vector2(260, 0)
	for it in items:
		o.add_item(str(it))
	o.select(clampi(int(Settings.get_value(key)), 0, items.size() - 1))
	o.item_selected.connect(func(i: int) -> void: Settings.set_value(key, i))
	h.add_child(o)
	_controls[key] = [o]


static func _pct(x: float) -> String:
	return "%d%%" % int(round(x * 100.0))


static func _mult(x: float) -> String:
	return "%.2fx" % x


static func _deg(x: float) -> String:
	return "%d°" % int(round(x))


func _tab_gameplay() -> Control:
	var pv := _scroll_page("Gameplay")
	var v: VBoxContainer = pv[1]
	# ECON-6: the profile picker leads the page, so it's visible without
	# scrolling at 720p.
	_section(v, "Economy profile")
	_profile_row(v)
	_section(v, "Aim and camera")
	_slider(v, "mouse_sens", "Mouse sensitivity", 0.2, 3.0, 0.05, _mult)
	_slider(v, "stick_sens", "Stick sensitivity", 0.3, 2.5, 0.05, _mult)
	_toggle(v, "invert_y", "Invert look Y")
	_slider(v, "fov", "Headset field of view", 60.0, 110.0, 1.0, _deg, "Field of view through your robot's optics. The drone cam keeps its own offset.")
	_toggle(v, "screen_shake", "Screen shake", "Off: no camera shake from hits, slams, rams and explosions, and no recoil kick or melee punch on the view.")
	_slider(v, "camera_shake", "Screen shake strength", 0.0, 1.5, 0.05, _pct, "How strong the shake is while Screen shake is on.")
	_toggle(v, "motion_blur", "Motion blur", "Off: no speed rush when you boost or dash (the view stays at your field of view) and no head bob while walking.")
	_toggle(v, "aim_assist", "Gamepad aim assist", "Light look friction near enemies on a gamepad. Never snaps.")
	_slider(v, "rumble", "Gamepad vibration", 0.0, 1.0, 0.05, _pct)
	_section(v, "Interface")
	_slider(v, "ui_scale", "UI scale", Settings.UI_SCALE_MIN, Settings.UI_SCALE_MAX, 0.05, _pct)
	_slider(v, "hud_opacity", "HUD opacity", 0.3, 1.0, 0.05, _pct)
	_toggle(v, "show_hints", "Show control hints")
	_toggle(v, "show_compass", "Show compass strip", "Heading tape at the top of the screen with live exits, tracked objectives, pinged loot and your wreck.")
	_toggle(v, "pod_briefing", "Pod visor briefing", "The briefing card on the pod visor before each drop-in: map, exits, yard condition, weather, raid clock and what is at stake. Off drops you straight in; it is skippable with any key either way.")
	_toggle(v, "edge_chevrons", "Off-screen target chevrons", "Chevrons around the reticle point to the nearest exit, your wreck and tracked objectives when they are off screen.")
	_toggle(v, "show_fps", "Show FPS counter")
	_toggle(v, "show_build_stamp", "Show build stamp", "Faint version, commit and profile in the bottom-right corner, so screenshots say which build they came from. F8 saves a bug report on any screen.")
	_toggle(v, "close_window_on_hit", "Close loot window when hit", "Off: the loot window and Tab inventory flash red and show TAKING FIRE. On: a hit closes them so you can fight back.")
	_section(v, "Save")
	_reset_save_row(v)
	return pv[0]


# ---------------------------------------------------------- reset save
## Reset save (moved here from the mech bay, Tyler 12/18). Click twice to
## confirm; only in the hub or mech bay, never mid-run. Settings are kept.
func _reset_save_row(v: VBoxContainer) -> void:
	var h := _row(v, "Reset save", "Wipe this profile's pilot, parts, wallet and vault and start as a new pilot. Your settings stay.")
	var b := Style.button("Reset save", 14)
	b.custom_minimum_size = Vector2(260, 34)
	b.add_theme_color_override("font_color", Style.BAD)
	b.pressed.connect(_on_reset_save)
	h.add_child(b)
	_reset_button = b
	_reset_note = Style.label("", 12, Style.TEXT_FAINT)
	_reset_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_reset_note)
	_disarm_reset()


func _on_reset_save() -> void:
	if not _profile_switch_allowed():
		_reset_note.text = "Finish or leave the run first: you can reset in the hub or mech bay."
		_reset_note.add_theme_color_override("font_color", Style.BAD)
		return
	if not _reset_armed:
		_reset_armed = true
		_reset_button.text = "Confirm reset?"
		_reset_note.text = "Click 'Confirm reset?' to wipe your save and start as a new pilot. This can't be undone."
		_reset_note.add_theme_color_override("font_color", Style.BAD)
		get_tree().create_timer(5.0, true, false, true).timeout.connect(func() -> void:
			if _reset_armed:
				_disarm_reset())
		return
	_disarm_reset()
	reset_save()
	close()
	GameState.request_scene("hub")


func _disarm_reset() -> void:
	_reset_armed = false
	if _reset_button:
		_reset_button.text = "Reset save"
	if _reset_note:
		_reset_note.remove_theme_color_override("font_color")
		_reset_note.text = "Starts over as a new pilot in this profile. Settings are kept. Only in the hub or mech bay."


## Wipes the active profile's saves: a new pilot starts clean everywhere
## (raid save, hub wallet/contracts, loot vault, paint and saved loadouts).
func reset_save() -> void:
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	Customize.new_game()  # playtest 1 (BUILDER-12): paint and saved loadouts reset too


# ------------------------------------------------------- economy profile
## Playtest (bankroll) or Real economy (own save files, normal prices and
## gates). See scripts/dev/save_profile.gd.
func _profile_row(v: VBoxContainer) -> void:
	var h := _row(v, "Profile", "Playtest tops your wallet up for quick feature checks. Real economy is a separate pilot and save with the normal start and no bankroll.")
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	o.custom_minimum_size = Vector2(260, 0)
	for id in SaveProfile.IDS:
		o.add_item(SaveProfile.display_name(String(id)))
	o.item_selected.connect(_on_profile_picked)
	h.add_child(o)
	_profile_pick = o
	_profile_note = Style.label("", 12, Style.TEXT_FAINT)
	_profile_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_profile_note)
	_refresh_profile()


## Switching is only allowed in the hub or mech bay, never mid-run.
func _profile_switch_allowed() -> bool:
	var main := get_tree().current_scene
	var cur: Variant = main.get("current") if main else null
	return cur is Node and ["Hub", "Garage"].has(String((cur as Node).name))


func _on_profile_picked(i: int) -> void:
	var id := String(SaveProfile.IDS[i])
	if id == SaveProfile.active():
		return
	if not _profile_switch_allowed():
		_refresh_profile()
		_profile_note.text = "Finish or leave the run first: profiles switch in the hub or mech bay."
		_profile_note.add_theme_color_override("font_color", Style.BAD)
		return
	for n in [GameState, HubState, LootVault]:
		n.call("save_game")
	SaveProfile.switch_to(id)
	close()
	GameState.request_scene("hub")


func _refresh_profile() -> void:
	if _build_stamp:
		_build_stamp.text = BuildInfo.stamp() + "  ·  F8: bug report"
	if _sub:
		# Playtest 1 (HUB-13): only a deployed bot has a link to pause.
		var head := "LINK PAUSED" if is_inside_tree() and RunGuard.live_world(get_tree()) != null else "PAUSED"
		_sub.text = head + ("  ·  REAL ECONOMY" if SaveProfile.is_real() else "  ·  PLAYTEST BANKROLL" if PlaytestMode.enabled() else "")
	if _profile_pick:
		_profile_pick.select(maxi(0, SaveProfile.IDS.find(SaveProfile.active())))
	if _profile_note:
		_profile_note.remove_theme_color_override("font_color")
		var where := "user://profiles/real/" if SaveProfile.is_real() else "the original save files"
		_profile_note.text = "Saving to %s.%s Switching reloads into the hub; each profile keeps its own pilot, parts and wallet." % [
			where, " (Set by the command line for this session.)" if SaveProfile.from_command_line() else ""]


## C55: Accessibility. Rarity always shows pips (●) next to its colour;
## these options cover text size, flashing, captions and the palette.
func _tab_accessibility() -> Control:
	var pv := _scroll_page("Accessibility")
	var v: VBoxContainer = pv[1]
	_section(v, "Text")
	_slider(v, "text_scale", "Text size", A11y.TEXT_SCALE_MIN, A11y.TEXT_SCALE_MAX, 0.05, _pct,
		"Text in the HUD, this menu, tooltips and item details. The mech bay keeps its fitted layout so nothing clips; use UI scale there.")
	_section(v, "Flashing and motion")
	_toggle(v, "reduce_flashing", "Reduce flashing",
		"Tames screen shake, the headset static and red hit tint, the TAKING FIRE flash, lightning and muzzle flashes. Warnings hold steady instead of blinking.")
	_toggle(v, "reduce_motion", "Reduce motion",
		"Menus and windows appear and vanish at once instead of fading and settling, and buttons stop growing on hover. Their sounds still play.")
	_section(v, "Sound")
	_toggle(v, "captions", "Sound captions",
		"Shows a caption with a direction for key sounds: a lift coming in, a gate sealing, a boss slam winding up, thunder and footsteps nearby.")
	_section(v, "Colour")
	_option(v, "rarity_palette", "Rarity colours", A11y.PALETTE_NAMES,
		"Colour-blind safe turns Standard green into cyan (and Refined a deeper blue), so it never reads like Mystic red with red-green colour blindness. Every rarity also shows pips: ● Junk up to ●●●●●●● Mystic.")
	var key := HBoxContainer.new()
	key.add_theme_constant_override("separation", 14)
	v.add_child(key)
	for t in PartDB.TIER_NAMES.size():
		var l := Style.label(A11y.tier_tag(t), 14, Style.tier_color(t))
		l.set_meta("a11y_tier", t)
		key.add_child(l)
	_rarity_key = key
	return pv[0]


func _refresh_rarity_key() -> void:
	if _rarity_key == null:
		return
	for l in _rarity_key.get_children():
		(l as Label).add_theme_color_override("font_color", Style.tier_color(int(l.get_meta("a11y_tier", 0))))


func _tab_graphics() -> Control:
	var pv := _scroll_page("Graphics")
	var v: VBoxContainer = pv[1]
	_section(v, "Quality preset")
	_option(v, "gfx_preset", "Preset", Settings.GFX_PRESETS,
		"Sets every option under Quality at once. Changing one of them afterwards shows Custom.")
	(_controls["gfx_preset"][0] as OptionButton).set_item_disabled(Settings.GFX_CUSTOM, true)
	_gfx_note = Style.label("", 13, Style.TEXT_DIM)
	_gfx_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_gfx_note)
	_toggle(v, "gfx_auto", "Lower quality automatically", "If the frame rate stays low, the game steps the preset down by itself and tells you at the bottom of the screen. It never goes back up. Picking a preset yourself turns this off.")
	_section(v, "Quality")
	_option(v, "postfx", "Post-processing", Settings.POSTFX_LEVELS,
		"Medium: ambient occlusion and bloom. High adds reflections. Ultra adds bounce light, light shafts and soft sun shadows. The biggest FPS saver on weak GPUs.")
	_option(v, "vfx", "Particles / effects", Settings.QUALITY_LEVELS,
		"How many particles sparks, smoke, rain and dust use.")
	_option(v, "draw_distance", "Draw distance", Settings.DRAW_LEVELS,
		"How far the 3D world is drawn (Near %d m, Medium %d m, Far %d m)." % Settings.DRAW_METERS)
	_option(v, "shadows", "Shadow quality", Settings.SHADOW_LEVELS)
	_option(v, "msaa", "Anti-aliasing (MSAA)", Settings.MSAA_LEVELS)
	_option(v, "screen_aa", "Edge smoothing", Settings.SCREEN_AA_LEVELS,
		"FXAA is fast. SMAA keeps fine edges sharper at a higher cost. Both can be used with MSAA.")
	_slider(v, "render_scale", "3D render scale", 0.5, 1.0, 0.05, _pct, "Lowers the 3D resolution for more FPS. Menus and HUD stay sharp.")
	_section(v, "Display")
	_option(v, "window_mode", "Window mode", Settings.WINDOW_MODES)
	_option(v, "resolution", "Resolution", Settings.RESOLUTION_LABELS,
		"Native uses the current window or screen. A fixed size fits the window to your desktop. In fullscreen it limits 3D height and keeps the screen's shape.")
	_resolution_note = Style.label("", 13, Style.TEXT_DIM)
	_resolution_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_resolution_note)
	_toggle(v, "vsync", "V-Sync")
	var caps: Array = []
	for c in Settings.FPS_CAPS:
		caps.append("Unlimited" if c == 0 else "%d FPS" % c)
	_option(v, "fps_cap", "Frame rate limit", caps)
	_slider(v, "brightness", "Brightness", 0.6, 1.5, 0.02, _pct)
	return pv[0]


## Preset follows individual changes (and the other way round) while the
## menu is open.
func _on_setting_changed(key: String) -> void:
	if key == "gfx_preset" or key == "*":
		_refresh_controls()
	elif key in ["render_scale", "window_mode", "resolution"]:
		_refresh_resolution_note()
	# C55: text size re-scales this menu (the HUD listens on its own).
	if key == "text_scale" or key == "*":
		A11y.scale_text(root)
	if key == "rarity_palette" or key == "*":
		_refresh_rarity_key()


func _refresh_gfx_note() -> void:
	if _gfx_note == null:
		return
	var lines: Array[String] = ["Changes apply right away. Detail textures follow on the next area load."]
	if Settings.gfx_from_command_line():
		lines.append("%s preset set by --gfx for this session; pick a preset to save your own." % Settings.GFX_PRESETS[int(Settings.get_value("gfx_preset"))])
	_gfx_note.text = " ".join(lines)
	_refresh_resolution_note()


func _refresh_resolution_note() -> void:
	var window := get_window()
	var pixels := Settings.world_pixels(window)
	_resolution_note.text = "Display %d × %d   ·   3D world %d × %d" % [window.size.x, window.size.y, pixels.x, pixels.y]


func _tab_audio() -> Control:
	var pv := _scroll_page("Audio")
	var v: VBoxContainer = pv[1]
	_section(v, "Volume")
	_slider(v, "vol_master", "Master", 0.0, 1.0, 0.01, _pct)
	_slider(v, "vol_sfx", "Effects (weapons, world, casino, arena)", 0.0, 1.0, 0.01, _pct)
	_slider(v, "vol_ui", "Interface", 0.0, 1.0, 0.01, _pct)
	_slider(v, "vol_music", "Music", 0.0, 1.0, 0.01, _pct)
	_slider(v, "vol_ambient", "Ambience (wind, machinery, crowd)", 0.0, 1.0, 0.01, _pct)
	_toggle(v, "mute_unfocused", "Mute when the window loses focus")
	return pv[0]


func _tab_controls() -> Control:
	var pv := _scroll_page("Controls")
	var v: VBoxContainer = pv[1]
	_section(v, "Keyboard and mouse  ·  click a binding, then press a key or mouse button")
	for row in Settings.rebindable_actions():
		var action := String(row[0])
		var h := _row(v, String(row[1]))
		var b := Style.button(Settings.binding_text(action), 14)
		b.custom_minimum_size = Vector2(260, 34)
		b.pressed.connect(func() -> void: _start_capture(action, b))
		h.add_child(b)
		_bind_buttons[action] = b
	_section(v, "Gamepad  ·  select a binding (A), then press a pad button  ·  Start cancels")
	for row in Settings.pad_rebindable_actions():
		var action := String(row[0])
		var h := _row(v, String(row[1]))
		var b := Style.button(Settings.pad_binding_text(action), 14)
		b.custom_minimum_size = Vector2(260, 34)
		b.pressed.connect(func() -> void: _start_capture(action, b, true))
		h.add_child(b)
		_pad_bind_buttons[action] = b
	_section(v, "Fixed")
	for line in ["Esc / Start (Menu): pause menu (also frees the mouse)  ·  M: map  ·  G: drop hauled crate",
			"Gamepad: left stick move, right stick look, LT / RT fire",
			"View (tap): core ability  ·  hold View + D-pad up / right / down / left: gadget slot 1 / 2 / 3 / 4",
			"Menus on a pad: D-pad / left stick move, A select, B back, LB / RB switch tabs",
			"Bag and loot grids: D-pad move, A pick up / put down, X quick move, Y rotate, LB / RB switch grid"]:
		var l := Style.label(line, 13, Style.TEXT_DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	return pv[0]


# ------------------------------------------------------------ page changes
## C25: the Field Manual page ("How do I...?"). `topic` picks a question by
## part of its text ("" keeps the last one).
func show_manual(topic: String = "") -> void:
	_pad_refocus()
	main_page.visible = false
	settings_page.visible = false
	confirm_page.visible = false
	manual_page.visible = true
	UiMotion.open(manual_page, false)  # C106: pages settle in
	manual_page.on_shown()
	if topic != "":
		var i := FieldManual.find(topic)
		if i >= 0:
			manual_page.select(i)


func _show_main() -> void:
	_pad_refocus()
	main_page.visible = true
	settings_page.visible = false
	confirm_page.visible = false
	manual_page.visible = false
	UiMotion.open(main_page, false)
	_confirm_forfeit = false
	var world := RunGuard.live_world(get_tree())
	var ring := world != null and world.has_method("concede")
	_concede_button.visible = ring
	if ring:
		_quit_button.text = "Quit to desktop (bout forfeited)"
		_menu_button.text = "Return to main menu (bout forfeited)"
	else:
		_quit_button.text = "Quit to desktop (link severed)" if world != null else "Save and quit to desktop"
		_menu_button.text = "Return to main menu (link severed)" if world != null else "Return to main menu"
	_menu_button.visible = not on_start_screen()


func _show_confirm() -> void:
	_pad_refocus()
	var w := quit_warning()
	if w.is_empty():
		return
	_confirm_forfeit = false
	_confirm_title.text = String(w[0]).to_upper()
	var ring: bool = RunGuard.live_world(get_tree()).has_method("concede")
	var leave := "return" if _confirm_menu else "quit"
	_confirm_go.text = ("Forfeit and " if ring else "Sever link and ") + leave
	_confirm_head.text = ("LEAVE MID-BOUT?" if _confirm_menu else "QUIT MID-BOUT?") if ring else ("LEAVE MID-RUN?" if _confirm_menu else "QUIT MID-RUN?")
	_confirm_back.text = "Keep fighting" if ring else "Keep playing"
	_confirm_body.text = String(w[1])
	main_page.visible = false
	settings_page.visible = false
	manual_page.visible = false
	confirm_page.visible = true
	UiMotion.open(confirm_page, false)


func _build_confirm() -> Control:
	var p := _center(600, 420)
	p.add_theme_stylebox_override("panel", Style.box(Color(0.09, 0.05, 0.05, 0.98), Style.BAD, 2, 8, 22))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	var head := Style.label("QUIT MID-RUN?", 14, Style.TEXT_DIM)
	_confirm_head = head
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(head)
	_confirm_title = Style.label("QUIT = HAUL LOST", 26, Style.BAD)
	_confirm_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_confirm_title)
	v.add_child(Style.hsep())
	_confirm_body = Style.label("", 15, Style.TEXT)
	_confirm_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_confirm_body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	v.add_child(row)
	var back := Style.accent_button("Keep playing", 17)
	back.custom_minimum_size = Vector2(0, 46)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.pressed.connect(_confirm_keep)
	_confirm_back = back
	row.add_child(back)
	var go := Style.button("Sever link and quit", 15)
	go.custom_minimum_size = Vector2(0, 46)
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go.add_theme_color_override("font_color", Style.BAD)
	go.pressed.connect(_confirm_quit)
	_confirm_go = go
	row.add_child(go)
	p.visible = false
	return p


## "Keep playing" / "Keep fighting" on the quit confirm goes straight back to
## the game (playtest 2 RAID-7); Esc / B still steps back to the menu. The
## Ring's "Forfeit bout?" confirm, opened from the menu, steps back to it.
func _confirm_keep() -> void:
	if _confirm_forfeit:
		_show_main()
	else:
		close()


func _show_settings(tab: int) -> void:
	_pad_refocus()
	_refresh_controls()
	_refresh_profile()
	main_page.visible = false
	confirm_page.visible = false
	manual_page.visible = false
	settings_page.visible = true
	_disarm_reset()
	UiMotion.open(settings_page, false)
	tabs.current_tab = clampi(tab, 0, tabs.get_tab_count() - 1)
	_status.text = ""


func _refresh_controls() -> void:
	for key in _controls:
		var arr: Array = _controls[key]
		var c: Control = arr[0]
		if c is HSlider:
			(c as HSlider).set_value_no_signal(float(Settings.get_value(key)))
			(arr[1] as Label).text = String((arr[2] as Callable).call(float(Settings.get_value(key))))
		elif c is CheckButton:
			(c as CheckButton).set_pressed_no_signal(bool(Settings.get_value(key)))
		elif c is OptionButton:
			(c as OptionButton).select(int(Settings.get_value(key)))
	for action in _bind_buttons:
		(_bind_buttons[action] as Button).text = Settings.binding_text(String(action))
	for action in _pad_bind_buttons:
		(_pad_bind_buttons[action] as Button).text = Settings.pad_binding_text(String(action))
	_refresh_gfx_note()


func _reset_tab() -> void:
	var groups := [
		["mouse_sens", "stick_sens", "invert_y", "fov", "camera_shake", "screen_shake", "motion_blur", "aim_assist", "rumble", "ui_scale", "hud_opacity", "show_hints", "show_compass", "edge_chevrons", "pod_briefing", "show_fps", "show_build_stamp", "close_window_on_hit"],
		["gfx_preset", "gfx_auto", "postfx", "vfx", "draw_distance", "screen_aa", "window_mode", "resolution", "vsync", "fps_cap", "render_scale", "msaa", "shadows", "brightness"],
		["vol_master", "vol_sfx", "vol_ui", "vol_music", "vol_ambient", "mute_unfocused"],
		["binds", "pad_binds"],
		["text_scale", "reduce_flashing", "reduce_motion", "captions", "rarity_palette"],
	]
	Settings.reset_group(groups[tabs.current_tab])
	_refresh_controls()
	_status.text = "Defaults restored"


# ------------------------------------------------------------ key capture
func _start_capture(action: String, b: Button, pad: bool = false) -> void:
	_cancel_capture()
	_capture_action = action
	_capture_button = b
	_capture_pad = pad
	b.text = "Press a pad button...  (Start cancels)" if pad else "Press a key...  (Esc cancels)"
	b.add_theme_color_override("font_color", Style.ACCENT)


func _cancel_capture() -> void:
	if _capture_button:
		_capture_button.remove_theme_color_override("font_color")
		_capture_button.text = Settings.pad_binding_text(_capture_action) if _capture_pad else Settings.binding_text(_capture_action)
	_capture_action = ""
	_capture_button = null
	_capture_pad = false


func _handle_capture(event: InputEvent) -> void:
	if _capture_pad:
		_handle_pad_capture(event)
		return
	var accept := false
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_cancel_capture()
			return
		if (event as InputEventKey).physical_keycode in Settings.RESERVED_KEYS:
			get_viewport().set_input_as_handled()
			_status.text = "%s is reserved" % OS.get_keycode_string((event as InputEventKey).physical_keycode)
			return
		accept = true
	elif event is InputEventMouseButton and event.pressed:
		accept = true
	if not accept:
		return
	get_viewport().set_input_as_handled()
	var action := _capture_action
	var swapped := Settings.rebind(action, event)
	_cancel_capture()
	_refresh_controls()
	if swapped != "":
		var nice := swapped
		for row in Settings.REBINDABLE:
			if String(row[0]) == swapped:
				nice = String(row[1])
		_status.text = "Swapped with %s" % nice
	else:
		_status.text = "Bound"


## C34: pad rebinding. Takes the next pad button press; Start or Esc
## cancels, View / Guide are reserved. Keys and sticks are ignored.
func _handle_pad_capture(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_cancel_capture()
		return
	var b := event as InputEventJoypadButton
	if b == null:
		if event is InputEventJoypadMotion:
			get_viewport().set_input_as_handled()  # don't let the stick move focus mid-capture
		return
	get_viewport().set_input_as_handled()
	if not b.pressed:
		return
	if b.button_index == JOY_BUTTON_START:
		_cancel_capture()
		return
	var action := _capture_action
	var swapped := Settings.rebind_pad(action, b.button_index)
	if swapped == "reserved":
		_status.text = "%s is reserved" % Settings.pad_button_name(b.button_index)
		return
	var btn := _capture_button
	_cancel_capture()
	_refresh_controls()
	if btn != null and pad_focus != null and pad_focus.active:
		btn.grab_focus()
	if swapped != "":
		var nice := swapped
		for row in Settings.PAD_REBINDABLE:
			if String(row[0]) == swapped:
				nice = String(row[1])
		_status.text = "Swapped with %s" % nice
	else:
		_status.text = "Bound to %s" % Settings.pad_button_name(b.button_index)
