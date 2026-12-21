extends Node
## Playtest 12/18 raid HUD: compass in the top slot, raid clock panel only
## after Left Alt (10 s, then a fade), corner map bottom-left, run log under
## the objective + cargo block, and optic zoom on the mouse wheel.
## Real layout rects are checked at 1600x900, 1280x720 and 2560x1080.
## Run headless:  godot --headless --path . res://tests/pt3_raid_hud_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const OpticZoom := preload("res://scripts/input/optic_zoom.gd")
const PadInputScript := preload("res://scripts/input/pad_input.gd")
const SIZES: Array[Vector2i] = [Vector2i(1600, 900), Vector2i(1280, 720), Vector2i(2560, 1080)]

var failures: int = 0
var checks: int = 0
var w: DeployWorld
var hud: Hud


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


func _physics(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _key(code: Key, pressed: bool, loc: KeyLocation = KEY_LOCATION_UNSPECIFIED) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.location = loc
	e.pressed = pressed
	return e


func _wheel(up: bool) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	e.pressed = true
	e.position = Vector2(800, 450)
	return e


func _scroll(up: bool, n: int = 1) -> void:
	for i in n:
		get_viewport().push_input(_wheel(up))


func _tap_alt() -> void:
	Input.parse_input_event(_key(KEY_ALT, true, KEY_LOCATION_LEFT))
	await _frames(2)
	Input.parse_input_event(_key(KEY_ALT, false, KEY_LOCATION_LEFT))
	await _frames(2)


func _run() -> void:
	print("== Playtest 3 raid HUD test ==")
	var old_paths := [GameState.save_path, HubState.save_path, LootVault.save_path, Settings.save_path]
	GameState.save_path = "user://pt3_hud_save.json"
	HubState.save_path = "user://pt3_hud_hub.json"
	LootVault.save_path = "user://pt3_hud_loot.json"
	Settings.save_path = "user://pt3_hud_settings.json"
	Settings.reset_binds()
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	_test_actions()

	w = DeployWorldScript.new()
	w.set_meta("seed", 1218)
	add_child(w)
	await _physics(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	hud = w.hud
	hud.boot_t = 0.0
	await _frames(3)

	await _test_panel()
	await _test_layout()
	await _test_zoom()
	await _test_warnings()

	w.queue_free()
	await _frames(5)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path, Settings.save_path]:
		SafeSave.remove_all(p)
	GameState.save_path = old_paths[0]
	HubState.save_path = old_paths[1]
	LootVault.save_path = old_paths[2]
	Settings.save_path = old_paths[3]
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------------ input
func _test_actions() -> void:
	print("-- actions")
	# Settings captures and re-applies the defaults: the side must survive.
	Settings.apply_binds()
	var left := _key(KEY_ALT, true, KEY_LOCATION_LEFT)
	var right := _key(KEY_ALT, true, KEY_LOCATION_RIGHT)
	check(InputMap.event_is_action(left, "raid_info"), "Left Alt is the raid clock key")
	check(not InputMap.event_is_action(right, "raid_info"), "Right Alt (AltGr) is not")
	var also: Array = []
	for a in InputMap.get_actions():
		if String(a) != "raid_info" and not String(a).begins_with("ui_") and InputMap.event_is_action(left, a):
			also.append(a)
	check(also.is_empty(), "nothing else uses Left Alt (%s)" % [also])
	also.clear()
	for a in InputMap.get_actions():
		if not String(a) in OpticZoom.ACTIONS and not String(a).begins_with("ui_") \
				and (InputMap.event_is_action(_wheel(true), a) or InputMap.event_is_action(_wheel(false), a)):
			also.append(a)
	check(also.is_empty(), "nothing else uses the wheel by default (%s)" % [also])
	var listed: Array = Settings.rebindable_actions().map(func(r: Array) -> String: return String(r[0]))
	check(listed.has("raid_info") and listed.has("zoom_in") and listed.has("zoom_out"), "all three are in Settings > Controls")
	check(Settings.binding_text("raid_info") == "Left Alt", "settings names the key (%s)" % Settings.binding_text("raid_info"))
	check(ControlHints.key_for("raid_info", false) == "Left Alt", "hints name the key (%s)" % ControlHints.key_for("raid_info", false))
	Settings.rebind("raid_info", _key(KEY_T, true))
	check(InputMap.event_is_action(_key(KEY_T, true), "raid_info") and not InputMap.event_is_action(left, "raid_info"), "rebinding moves it")
	Settings.reset_binds()
	check(InputMap.event_is_action(left, "raid_info") and not InputMap.event_is_action(right, "raid_info"), "reset brings Left Alt back")


# ------------------------------------------------------------- raid panel
func _test_panel() -> void:
	print("-- raid clock panel")
	var cs := hud.get_node("CompassStrip") as CompassStrip
	var panel := hud.get_node("RaidClockWidget") as RaidClockWidget
	check(not panel.visible, "panel hidden at the start of a raid")
	check(is_equal_approx(cs.strip_rect().position.y, CompassStrip.TOP), "compass in the top slot (%s)" % cs.strip_rect())
	check((hud.get_node("ControlsHint") as ControlHints).text.contains("Left Alt Raid clock"), "controls line names the key")
	await _tap_alt()
	check(panel.visible, "Left Alt shows the panel")
	var pr := panel.get_global_rect()
	var gap := pr.position.y - cs.strip_rect().end.y
	check(gap >= 0.0 and gap <= 10.0, "panel directly under the compass (gap %.1f)" % gap)
	check(is_equal_approx(cs.strip_rect().position.y, CompassStrip.TOP), "compass does not move for it")
	check(is_equal_approx(CompassStrip.stack_top(hud), pr.end.y + CompassStrip.GAP), "boss bar / HOT ZONE drop below it")
	# Own clock from here, so the timings are exact.
	panel.set_process(false)
	panel.reveal()
	panel.tick(9.9)
	check(panel.visible and is_equal_approx(panel.self_modulate.a, 1.0), "still solid after 9.9 s")
	panel.tick(0.1 + RaidClockWidget.fade_seconds() * 0.5)
	check(panel.visible and panel.self_modulate.a < 0.9 and panel.self_modulate.a > 0.1, "fading after 10 s (%.2f)" % panel.self_modulate.a)
	panel.reveal()
	panel.tick(9.9)
	check(panel.visible and is_equal_approx(panel.self_modulate.a, 1.0), "pressing again restarts the 10 s")
	panel.tick(0.2 + RaidClockWidget.fade_seconds())
	check(not panel.visible, "gone after the fade")
	check(is_equal_approx(CompassStrip.stack_top(hud), CompassStrip.TOP + CompassStrip.H + CompassStrip.GAP), "boss bar / HOT ZONE move back up under the compass")
	# Alt+Tab: the Alt that leaves the window must not open the panel.
	panel.reveal()
	panel.tick(0.1)
	panel.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(not panel.visible, "Alt+Tab takes back the panel its Alt opened")
	panel.reveal()
	panel.tick(5.0)
	panel.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(panel.visible, "a panel opened earlier stays through a focus loss")
	panel.tick(20.0)
	panel.set_process(true)
	# Windows keep the key to themselves.
	hud.open_inventory()
	await _frames(2)
	await _tap_alt()
	check(not panel.visible, "Alt does nothing under the inventory")
	hud.close_inventory()
	await _frames(2)
	# HUD opacity must not bring it back or fight the fade.
	Settings.set_value("hud_opacity", 0.6, false)
	await _frames(2)
	check(not panel.visible, "changing HUD opacity leaves it hidden")
	Settings.set_value("hud_opacity", 1.0, false)
	# Pads have no spare button: holding the run log shows it.
	PadInputScript.using_gamepad = true
	Input.action_press("log_history")
	await _frames(2)
	check(panel.visible, "on a pad, the run log button shows the panel too")
	Input.action_release("log_history")
	PadInputScript.using_gamepad = false
	panel.tick(20.0)
	await _frames(2)
	# Compass off: the panel takes the top slot.
	Settings.set_value("show_compass", false, false)
	await _tap_alt()
	check(is_equal_approx(panel.get_global_rect().position.y, CompassStrip.TOP), "compass off: panel in the top slot")
	Settings.set_value("show_compass", true, false)
	panel.tick(20.0)
	await _frames(2)


# ----------------------------------------------------------------- layout
func _rects() -> Dictionary:
	var damage: Control = hud.silhouette.get_parent().get_parent()
	var ability := (hud.get_node("AbilityWidget") as Control).get_global_rect().grow_side(SIDE_LEFT, 108.0)  # + its OVERDRIVE label
	var out := {
		"damage map": damage.get_global_rect(),
		"objective block": hud.top_right_box.get_global_rect(),
		"corner map": (w.minimap.get_node("Corner") as Control).get_global_rect(),
		"compass": (hud.get_node("CompassStrip") as CompassStrip).strip_rect(),
		"raid clock": (hud.get_node("RaidClockWidget") as Control).get_global_rect(),
		"heat bar": (hud.heat_bar.get_parent() as Control).get_global_rect(),
		"ability": ability,
		"gadget belt": (hud.get_node("GadgetBeltWidget") as Control).get_global_rect(),
	}
	# The hint is a wide right-aligned label: only its text is drawn.
	var hint := hud.get_node("ControlsHint") as Label
	var tw := 0.0
	for line in hint.text.split("\n"):
		tw = maxf(tw, hint.get_theme_font("font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, hint.get_theme_font_size("font_size")).x)
	var hr := hint.get_global_rect()
	out["controls line"] = Rect2(hr.end.x - tw, hr.position.y, tw, hr.size.y)
	return out


func _test_layout() -> void:
	print("-- layout")
	var root := get_tree().root
	var old_mode := root.content_scale_mode
	var old_size := root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	w.set_process(false)  # hold the objective text
	hud.objective_text = "Revealed · 30s\nPort Beacon: OPEN, closes in 0:44 · 190m"
	var panel := hud.get_node("RaidClockWidget") as RaidClockWidget
	for size in SIZES:
		root.size = size
		var at := "%dx%d" % [size.x, size.y]
		for c in hud.log_box.get_children():
			c.free()
		hud.log_msg("Rival pilot Dagny Quillwell linked into the Red Yard", "warn")
		hud.log_msg("The gate sealed behind you. The only way out is a Red Yard lift: stand on one to call it in.", "warn")
		panel.reveal()
		await _frames(5)
		var screen := Rect2(Vector2.ZERO, Vector2(size))
		check(hud.top_right_box.get_viewport_rect().size.is_equal_approx(Vector2(size)), "%s canvas" % at)
		var rs := _rects()
		var names := rs.keys()
		for i in names.size():
			check(screen.grow(0.5).encloses(rs[names[i]]), "%s: %s on screen (%s)" % [at, names[i], rs[names[i]]])
			for j in range(i + 1, names.size()):
				if (rs[names[i]] as Rect2).grow(-0.5).intersects(rs[names[j]]):
					check(false, "%s: %s %s overlaps %s %s" % [at, names[i], rs[names[i]], names[j], rs[names[j]]])
		# B: bottom-left corner.
		var map: Rect2 = rs["corner map"]
		check(is_equal_approx(map.position.x, 16.0) and is_equal_approx(map.end.y, size.y - 16.0), "%s: map in the bottom-left corner" % at)
		var free := map.position.y - (rs["damage map"] as Rect2).end.y
		print("  left column free at %s: y %.0f to %.0f (%.0f px)" % [at, (rs["damage map"] as Rect2).end.y, map.position.y, free])
		check(free >= 180.0, "%s: room left between damage map and corner map (%.0f px)" % [at, free])
		# C: run log right under the cargo line, same right edge.
		var cargo := hud.cargo_label.get_global_rect()
		var lr := hud.log_box.get_global_rect()
		check(lr.position.y >= cargo.end.y and lr.position.y - cargo.end.y <= 10.0, "%s: log directly under the cargo line" % at)
		check(is_equal_approx(lr.end.x, cargo.end.x) and is_equal_approx(lr.position.x, cargo.position.x), "%s: log lines up with the block" % at)
		for c in hud.log_box.get_children():
			check(lr.grow(0.5).encloses((c as Control).get_global_rect()), "%s: log line inside the column" % at)
		# Hold L: the history fits above the gadget belt and the hint.
		for i in 30:
			hud.log_msg("Weather: dust devil %d drifts past the cranes and over the long yard wall by the old foundry." % i, "ambient")
		hud.show_log_history(true)
		await _frames(3)
		var h := hud.log_history_panel.get_global_rect()
		check(h.size.x <= cargo.size.x + 0.5 and is_equal_approx(h.end.x, cargo.end.x), "%s: history keeps the column (%s)" % [at, h])
		check(not h.intersects(rs["gadget belt"]) and not h.intersects(rs["controls line"]) and screen.encloses(h), "%s: history clear of belt and hint (%s)" % [at, h])
		var newest := hud._log_history_box.get_child(hud._log_history_box.get_child_count() - 1) as Label
		check(newest.text.contains("dust devil 29"), "%s: history keeps the newest line" % at)
		hud.set_process(false)
		hud.show_log_history(false)
		hud.set_process(true)
		# Field tip cards sit between the damage map and the corner map.
		var tips := hud.get_node("FieldTips") as FieldTips
		tips.show_tip("room")
		await _frames(3)
		var card := hud.get_node("TipCard") as Control
		check(not card.get_global_rect().intersects(map) and not card.get_global_rect().intersects(rs["damage map"]), "%s: tip card clear of the map (%s)" % [at, card.get_global_rect()])
		tips._hide()
		await get_tree().create_timer(0.4).timeout
		panel.tick(20.0)
	root.size = old_size
	root.content_scale_mode = old_mode
	hud.objective_text = ""
	w.set_process(true)
	await _frames(3)


# ------------------------------------------------------------------- zoom
func _optic(slot: String) -> void:
	var inst: Dictionary = w.player.part_instances[slot]
	inst["mods"] = {"optic": Attachments.make("ranging_lens")}


func _test_zoom() -> void:
	print("-- optic zoom")
	var p := w.player
	var cam := p.camera
	var gun := ""
	for slot in ["weapon_l", "weapon_r"]:
		(p.part_instances[slot] as Dictionary).erase("mods")
		if String(p.weapon_data(slot).get("kind", "ranged")) != "melee":
			gun = slot
	check(gun != "", "the starter bot has a gun arm (%s)" % gun)
	if gun == "":
		return
	await _physics(5)
	var base := cam.fov
	var yaw0 := p.yaw
	_scroll(true, 3)
	await _physics(30)
	check(is_equal_approx(p.zoom.value, 1.0) and absf(cam.fov - base) < 0.05, "no optic: the wheel does not zoom")
	_optic(gun)
	check(OpticZoom.has_optic(p), "optic on a gun arm counts")
	_scroll(true)
	await _physics(1)
	check(p.zoom.value > 1.0 and p.zoom.value < p.zoom.level, "zoom eases in (%.3f of %.2f)" % [p.zoom.value, p.zoom.level])
	await _physics(60)
	var z := p.zoom.value
	check(is_equal_approx(z, 1.26), "one notch is one step (%.2f)" % z)
	check(absf(cam.fov - OpticZoom.zoomed_fov(base, z)) < 0.05 and cam.fov < base - 5.0, "the lens narrows (%.1f from %.1f)" % [cam.fov, base])
	_scroll(true, 20)
	await _physics(60)
	check(is_equal_approx(p.zoom.value, 4.0), "zoom stops at the limit (%.2f)" % p.zoom.value)
	# Look speed.
	check(is_equal_approx(p.look_scale(), 0.25), "look speed is a quarter at 4x")
	check(is_equal_approx(p.yaw, yaw0), "zooming does not turn the bot")
	# Boost / dash kicks stay, scaled to the narrow view.
	var still := cam.fov
	p.pilot_cam.dash_kick()
	await _physics(1)
	check(cam.fov > still and cam.fov - still < 6.0, "dash still kicks the view, scaled (+%.1f)" % (cam.fov - still))
	await _physics(60)
	_scroll(false, 20)
	await _physics(60)
	check(is_equal_approx(p.zoom.value, 1.0) and absf(cam.fov - base) < 0.1, "wheel down goes back to the normal view (%.1f)" % cam.fov)
	# Windows reset it and keep the wheel.
	_scroll(true, 3)
	await _physics(40)
	hud.open_inventory()
	await _physics(60)
	check(is_equal_approx(p.zoom.value, 1.0), "opening the inventory resets the zoom")
	_scroll(true, 3)
	await _physics(5)
	check(is_equal_approx(p.zoom.level, 1.0), "the wheel does not zoom under a window")
	hud.close_inventory()
	await _physics(3)
	_scroll(true, 3)
	await _physics(40)
	p._set_released(true)
	check(is_equal_approx(p.zoom.value, 1.0) and absf(cam.fov - base) < 0.1, "Esc resets the zoom at once")
	p._set_released(false)
	w.minimap.set_full_open(true)
	_scroll(true, 2)
	await _physics(3)
	check(is_equal_approx(p.zoom.level, 1.0), "the wheel does not zoom under the tactical map")
	w.minimap.set_full_open(false)
	# A wheel the player bound to something else keeps that job only.
	Settings.rebind("dash", _wheel(true))
	check(InputMap.event_is_action(_wheel(true), "dash") and not InputMap.event_is_action(_wheel(true), "zoom_in"), "binding the wheel to Dash swaps it off zoom")
	Settings.reset_binds()
	var old_bind := InputEventMouseButton.new()
	old_bind.button_index = MOUSE_BUTTON_WHEEL_UP
	InputMap.action_add_event("vent", old_bind)  # like a save from before zoom existed
	_scroll(true)
	await _physics(2)
	check(is_equal_approx(p.zoom.level, 1.0), "a wheel already bound to Vent does not zoom as well")
	InputMap.action_erase_event("vent", old_bind)
	# Arm loss.
	_scroll(true, 4)
	await _physics(40)
	check(p.zoom.value > 2.0, "zoomed again")
	check((hud.get_node("ControlsHint") as ControlHints).text.contains("Wheel Zoom"), "controls line offers zoom with an optic")
	p.parts[gun]["destroyed"] = true
	await _physics(60)
	check(is_equal_approx(p.zoom.value, 1.0), "losing the gun arm resets the zoom")
	check(not (hud.get_node("ControlsHint") as ControlHints).text.contains("Wheel Zoom"), "and drops the hint")
	p.parts[gun]["destroyed"] = false
	_scroll(true, 4)
	await _physics(40)
	p.dead = true
	await _physics(60)
	check(is_equal_approx(p.zoom.value, 1.0), "death resets the zoom")
	p.dead = false
	(p.part_instances[gun] as Dictionary).erase("mods")


# --------------------------------------------------------------- warnings
## A player who never presses Alt: every timed warning still reaches the
## centre banner (and the log). The panel stays shut until the last 30 s,
## then opens by itself (Tyler 12/21) and stays up.
func _test_warnings() -> void:
	print("-- warnings without Alt")
	var panel := hud.get_node("RaidClockWidget") as RaidClockWidget
	var clock := w.raid_clock
	var seen := {}
	var opened_early := false
	var opened_at := -1.0
	panel.set_process(false)
	clock.running = false
	w.banner_timer = 0.0
	w._banner_queue.clear()
	while clock.remaining > 5.0:
		clock.advance(1.0)
		var up: Array = [hud.center_text]
		for q in w._banner_queue:
			up.append(String(q[0]))
		for t in up:
			for key in ["CLOSING", "OFFLINE", "LINK FAILING", "LAST LIFT CALL", "TOO LATE FOR A LIFT"]:
				if String(t).contains(key) and not seen.has(key):
					seen[key] = int(clock.remaining)
		# Each banner gets its turn.
		w.banner_timer = 0.0
		hud.center_text = ""
		w._banner_queue.clear()
		panel.tick(0.0)
		if panel.visible:
			if opened_at < 0.0:
				opened_at = clock.remaining
		elif opened_at >= 0.0:
			opened_early = true  # it must not close again once it popped up
		if panel.visible and clock.remaining > RaidClockWidget.auto_show_seconds():
			opened_early = true
	print("  banners (seconds left): ", seen)
	for key in ["CLOSING", "OFFLINE", "LINK FAILING", "LAST LIFT CALL", "TOO LATE FOR A LIFT"]:
		check(seen.has(key), "%s banner without Alt" % key)
	check(not opened_early, "the panel stays shut until the last 30 s and then stays up")
	check(opened_at > 0.0 and opened_at <= RaidClockWidget.auto_show_seconds() and opened_at > RaidClockWidget.auto_show_seconds() - 2.0, "the panel pops up by itself at 30 s left (%.1f)" % opened_at)
	check(is_equal_approx(panel.self_modulate.a, 1.0), "solid, no fade, in the final stretch")
	var logs := "\n".join(hud.log_history.map(func(e: Dictionary) -> String: return String(e["text"])))
	check(logs.contains("Uplink failing") and logs.contains("Too late to call a lift"), "the last-minutes warnings are in the run log too")
