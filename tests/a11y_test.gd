extends Node
## C55 Accessibility: rarity pips (second cue besides colour), the
## colour-blind palette, text size, Reduce flashing and sound captions, all
## saved through Settings and listed in Settings > Accessibility.
## Run headless:  godot --headless --path . res://tests/a11y_test.tscn

const ControlsConfig := preload("res://scripts/input/controls_config.gd")
const Style := preload("res://scripts/garage/garage_style.gd")
const PartTooltip := preload("res://scripts/garage/part_tooltip.gd")

var checks := 0
var failed := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	Settings.save_path = "user://a11y_test_settings.json"
	SafeSave.remove_all(Settings.save_path)
	Settings.reset_all()
	_test_pips()
	_test_palette()
	_test_text_scale()
	_test_flashing()
	await _test_captions()
	await _test_menu()
	Settings.reset_all()
	SafeSave.remove_all(Settings.save_path)
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _test_pips() -> void:
	print("-- rarity pips")
	check(A11y.pips(0) == "●" and A11y.pips(6) == "●●●●●●●", "Junk 1 pip ... Mystic 7 pips")
	var all_diff := true
	for t in range(1, 7):
		if A11y.pip_count(t) <= A11y.pip_count(t - 1):
			all_diff = false
	check(all_diff, "every tier has more pips than the one below")
	check(A11y.tier_tag(2) == "●●● Standard", "tier tag reads '●●● Standard' (%s)" % A11y.tier_tag(2))
	# Item details and tooltips carry the pips in text.
	var e := {"kind": "item", "id": _item_of_tier(PartDB.TIER_LEGENDARY), "count": 1}
	check(String(e["id"]) != "", "found a Legendary valuable to describe")
	var uid := ""
	for id in PartDB.parts:
		if int(PartDB.get_part(String(id)).get("tier", 0)) == PartDB.TIER_MYSTIC:
			uid = GameState.add_part(String(id), 1.0)
			break
	var tip := PartTooltip.build_text(uid, "")
	check(tip.contains("●●●●●●●[/color] Mystic"), "part tooltip shows Mystic pips next to the tier name")
	GameState.remove_part(uid)


func _item_of_tier(t: int) -> String:
	for iid in Loot.section("items"):
		if int(Loot.item_info(String(iid)).get("tier", 1)) == t:
			return String(iid)
	return ""


func _test_palette() -> void:
	print("-- colour-blind palette")
	var std_green := Loot.tier_color(2)
	var std_red := Loot.tier_color(PartDB.TIER_MYSTIC)
	Settings.set_value("rarity_palette", A11y.PALETTE_CB)
	check(A11y.palette == A11y.PALETTE_CB, "setting reaches A11y.palette")
	check(Loot.tier_color(2) != std_green, "Standard changes colour")
	check(Loot.tier_color(3).b > Loot.tier_color(3).r and Loot.tier_color(5).r > Loot.tier_color(5).b and Loot.tier_color(4).b > Loot.tier_color(4).g, "Refined stays blue, Elite purple, Legendary stays orange")
	# The problem pair: under deuteranopia green and red collapse to the same
	# yellow-brown. Simulated (Machado 2009, severity 1) they must differ.
	var a := _deutan(Loot.tier_color(2))
	var b := _deutan(Loot.tier_color(PartDB.TIER_MYSTIC))
	var d_cb := Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()
	var a0 := _deutan(std_green)
	var b0 := _deutan(std_red)
	var d_std := Vector3(a0.r - b0.r, a0.g - b0.g, a0.b - b0.b).length()
	check(d_cb > d_std * 1.3 and absf(a.b - b.b) > 0.5, "deuteranopia: Standard vs Mystic apart in hue, not just lightness (%.2f vs %.2f standard)" % [d_cb, d_std])
	check(Style.tier_color(6) == Loot.tier_color(6), "mech bay colours follow the palette")
	Settings.load_settings()
	check(int(Settings.get_value("rarity_palette")) == A11y.PALETTE_CB, "palette is saved")
	Settings.set_value("rarity_palette", A11y.PALETTE_STANDARD)
	check(Loot.tier_color(2) == std_green, "Standard palette restores the settled colours")


static func _deutan(c: Color) -> Color:
	return Color(
		0.367 * c.r + 0.861 * c.g - 0.228 * c.b,
		0.280 * c.r + 0.673 * c.g + 0.047 * c.b,
		-0.012 * c.r + 0.043 * c.g + 0.969 * c.b)


func _test_text_scale() -> void:
	print("-- text size")
	check(is_equal_approx(float(Settings.get_value("text_scale")), 1.0), "text size defaults to 100%")
	Settings.set_value("text_scale", 5.0)
	check(is_equal_approx(float(Settings.get_value("text_scale")), A11y.TEXT_SCALE_MAX), "text size is capped at 130%")
	Settings.set_value("text_scale", 0.1)
	check(is_equal_approx(float(Settings.get_value("text_scale")), A11y.TEXT_SCALE_MIN), "text size floor is 90%")
	Settings.set_value("text_scale", 1.2)
	check(A11y.fs(20) == 24, "A11y.fs scales a size (20 -> %d)" % A11y.fs(20))
	var box := VBoxContainer.new()
	var l := Label.new()
	l.add_theme_font_size_override("font_size", 20)
	box.add_child(l)
	var r := RichTextLabel.new()
	r.add_theme_font_size_override("normal_font_size", 10)
	box.add_child(r)
	A11y.scale_text(box)
	check(l.get_theme_font_size("font_size") == 24 and r.get_theme_font_size("normal_font_size") == 12, "scale_text scales labels and rich text")
	Settings.set_value("text_scale", 1.3)
	A11y.scale_text(box)
	check(l.get_theme_font_size("font_size") == 26, "re-scaling starts from the original size, never compounds (%d)" % l.get_theme_font_size("font_size"))
	box.free()
	check(float(Settings.get_value("ui_scale")) <= Settings.UI_SCALE_MAX, "UI scale cap (PR 81) untouched")
	Settings.set_value("text_scale", 1.0)


func _test_flashing() -> void:
	print("-- reduce flashing")
	Settings.set_value("camera_shake", 1.0)
	var shake := ControlsConfig.num("camera", "shake_scale", 0.0)
	Settings.set_value("reduce_flashing", true)
	check(A11y.steady() and A11y.flash_scale() < 0.5, "toggle reaches A11y")
	check(ControlsConfig.num("camera", "shake_scale", 0.0) < shake * 0.5, "screen shake is tamed (%.2f -> %.2f)" % [shake, ControlsConfig.num("camera", "shake_scale", 0.0)])
	var tf := TakingFireFlash.new()
	add_child(tf)
	tf.ping("Left arm hit")
	tf._process(0.05)
	check(is_equal_approx(tf.banner.modulate.a, 1.0), "TAKING FIRE holds steady instead of blinking")
	tf.queue_free()
	var w := Weather.new()
	w.strike_at(Vector3.ZERO)
	check(w._flash <= A11y.REDUCED_FLASH + 0.001, "lightning sky flash is dimmed (%.2f)" % w._flash)
	w.free()
	Settings.set_value("reduce_flashing", false)
	check(is_equal_approx(ControlsConfig.num("camera", "shake_scale", 0.0), shake), "turning it off restores the shake")


func _test_captions() -> void:
	print("-- sound captions")
	var cap := SoundCaptions.create()
	add_child(cap)
	await _frames(1)
	SoundCaptions.say("thunder")
	check(cap.get_child_count() == 0, "captions off by default: nothing shown")
	Settings.set_value("captions", true)
	SoundCaptions.say("thunder")
	await _frames(1)
	check(cap.get_child_count() == 1, "SoundCaptions.say shows a caption")
	var lbl := cap.get_child(0).get_child(0) as Label
	check(lbl.text == "[Thunder]", "caption text: %s" % lbl.text)
	SoundCaptions.say("thunder")
	check(cap.get_child_count() == 1, "a repeat within the rate limit merges")
	# Self-hooking: a lift beacon added to the tree is captioned when called.
	var ep := ExtractPoint.new()
	ep.mode = "call_in"
	ep.state = "idle"
	add_child(ep)
	await _frames(1)
	ep.called.emit(ep, null)
	check(_has_caption(cap, "Lift engines inbound"), "calling a lift shows 'Lift engines inbound'")
	var gate := RedGate.new()
	add_child(gate)
	await _frames(1)
	gate.sealed.emit(gate)
	check(_has_caption(cap, "Gate slams shut"), "a sealing gate is captioned")
	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	cam.global_position = Vector3.ZERO
	cam.look_at(Vector3(0, 0, -10))
	check(cap.direction_text(Vector3(0, 0, -20)) == "ahead" and cap.direction_text(Vector3(0, 0, 20)) == "behind", "direction ahead / behind")
	check(cap.direction_text(Vector3(-20, 0, 0)) == "left" and cap.direction_text(Vector3(20, 0, 0)) == "right", "direction left / right")
	# Footsteps: an EnemyRobot that is only in Robot.GROUP (ring fight /
	# classic yard; never joined "robots") walking unseen behind you.
	var t: Dictionary = PartDB.enemy_types[PartDB.enemy_types.keys()[0]]
	var e := EnemyRobot.new()
	e.setup(t["loadout"], "enemy", false)
	add_child(e)
	await _frames(1)
	e.set_physics_process(false)
	e.global_position = Vector3(0, 0, 8)
	e.velocity = Vector3(3, 0, 0)
	check(e.is_in_group(Robot.GROUP) and not e.is_in_group("robots"), "test robot is only in Robot.GROUP")
	cap._poll_footsteps()
	check(_has_caption(cap, "ootstep"), "an unseen walking enemy in Robot.GROUP within 14 m is captioned")
	for n in [ep, gate, cam, cap, e]:
		n.queue_free()
	Settings.set_value("captions", false)
	await _frames(1)


func _has_caption(cap: Node, text: String) -> bool:
	for p in cap.get_children():
		if (p.get_child(0) as Label).text.contains(text):
			return true
	return false


func _test_menu() -> void:
	print("-- Settings > Accessibility")
	PauseMenu.open_settings(4)
	await _frames(2)
	check(PauseMenu.tabs.get_tab_count() >= 5 and PauseMenu.tabs.get_child(4).name == "Accessibility", "Accessibility tab in the settings menu")
	for k in ["text_scale", "reduce_flashing", "captions", "rarity_palette"]:
		check(PauseMenu._controls.has(k), "menu has a control for %s" % k)
	Settings.set_value("reduce_flashing", true)
	PauseMenu._reset_tab()
	check(not bool(Settings.get_value("reduce_flashing")), "Reset this tab restores accessibility defaults")
	PauseMenu.close()
	await _frames(1)
