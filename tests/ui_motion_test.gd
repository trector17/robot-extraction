extends Node
## C106 UI sound and motion pass: UiMotion button hover / press tweens,
## window open / close (sound + fade, close callback after the fade), tab
## pages fading in, the Reduce motion setting (instant, no tweens, sounds
## still play), the new procedural UI sounds, and the pause menu / hub panel
## wiring. Headless runs skip tweens unless UiMotion.force is set.

var checks := 0
var failed := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout
	await _frames(2)


func _p(n: String) -> int:
	return int(SoundKit.plays.get(n, 0))


func _run() -> void:
	Settings.save_path = "user://ui_motion_test_settings.json"
	Settings.reset_all()

	# --- sounds: new procedural recipes, routed to the UI bus
	for n in ["ui_open", "ui_close", "ui_tab"]:
		check(SoundSynth.ONE_SHOTS.has(n), "%s is a one-shot recipe" % n)
		var a := SoundSynth.render(n)
		var peak := 0.0
		for v in a:
			peak = maxf(peak, absf(v))
		check(a.size() > 500 and peak > 0.05 and peak <= 1.0, "%s renders clean audio (n=%d peak=%.2f)" % [n, a.size(), peak])
	check(SoundSynth.render("ui_open") != SoundSynth.render("ui_close"), "open and close sound different")

	# --- headless default: no tweens, everything instant
	check(not UiMotion.animates(), "headless: motion off unless forced")
	var plain := Button.new()
	plain.text = "Plain"
	add_child(plain)
	check(plain.has_meta("_ui_motion_hooked"), "SoundKit hooks motion onto every new Button")
	var cb := CheckBox.new()
	add_child(cb)
	check(not cb.has_meta("_ui_motion_hooked"), "check boxes stay still")
	var done := [0]
	var win := _panel()
	UiMotion.close(win, func() -> void: done[0] += 1)
	check(done[0] == 1, "headless close runs its callback at once")

	# --- forced motion
	UiMotion.force = true
	check(UiMotion.animates(), "force turns motion on")
	var b := Button.new()
	b.text = "Deploy"
	b.size = Vector2(200, 40)
	add_child(b)
	await _frames(2)
	var t0 := UiMotion.started
	b.mouse_entered.emit()
	await _wait(UiMotion.HOVER_TIME + 0.05)
	check(UiMotion.started > t0, "hover starts a tween")
	check(b.scale.x > 1.01 and absf(b.scale.x - UiMotion.HOVER_SCALE) < 0.01, "hover grows the button (%.3f)" % b.scale.x)
	check(b.pivot_offset.is_equal_approx(b.size * 0.5), "button scales about its centre")
	b.button_down.emit()
	await _wait(UiMotion.PRESS_TIME + 0.05)
	check(b.scale.x < 1.0, "press dips the button (%.3f)" % b.scale.x)
	b.mouse_exited.emit()
	await _wait(UiMotion.HOVER_TIME + 0.05)
	check(absf(b.scale.x - 1.0) < 0.01, "leaving settles it back to 1.0")
	b.disabled = true
	b.mouse_entered.emit()
	await _wait(UiMotion.HOVER_TIME + 0.05)
	check(absf(b.scale.x - 1.0) < 0.01, "disabled buttons don't grow")

	# open: sound + fade in from a smaller scale
	var opens := _p("ui_open")
	var p := _panel()
	UiMotion.open(p)
	check(_p("ui_open") == opens + 1, "open plays ui_open")
	check(p.modulate.a < 0.05 and p.scale.x < 1.0, "open starts faded and small")
	await _wait(UiMotion.OPEN_TIME + 0.05)
	check(is_equal_approx(p.modulate.a, 1.0) and p.scale.is_equal_approx(Vector2.ONE), "open settles at full alpha and scale")

	# close: sound, input blocked while fading, callback after the fade
	var closes := _p("ui_close")
	var freed := [false]
	UiMotion.close(p, func() -> void:
		freed[0] = true
		p.queue_free())
	check(_p("ui_close") == closes + 1, "close plays ui_close")
	check(not freed[0] and UiMotion.is_closing(p), "close waits for the fade")
	check(p.process_mode == Node.PROCESS_MODE_DISABLED, "a closing window takes no input")
	UiMotion.close(p, func() -> void: freed[0] = false)
	check(_p("ui_close") == closes + 1, "closing twice is ignored")
	await _wait(UiMotion.CLOSE_TIME + 0.05)
	check(freed[0], "close callback runs after the fade")

	# reopen mid-close cancels the close
	var q := _panel()
	var gone := [false]
	UiMotion.close(q, func() -> void: gone[0] = true)
	UiMotion.open(q, false)
	await _wait(UiMotion.CLOSE_TIME + UiMotion.OPEN_TIME)
	check(not gone[0] and q.process_mode == Node.PROCESS_MODE_INHERIT and is_equal_approx(q.modulate.a, 1.0), "reopening mid-fade cancels the close")
	q.queue_free()

	# tabs: a switched-to page fades in; a clicked tab ticks
	var tc := TabContainer.new()
	tc.size = Vector2(400, 300)
	add_child(tc)
	for n in ["One", "Two"]:
		var page := Control.new()
		page.name = n
		tc.add_child(page)
	await _frames(2)
	tc.current_tab = 1
	check(tc.get_tab_control(1).modulate.a < 1.0, "switching tab fades the new page in")
	await _wait(UiMotion.TAB_TIME + 0.05)
	check(is_equal_approx(tc.get_tab_control(1).modulate.a, 1.0), "tab page ends fully visible")
	var tabs := _p("ui_tab")
	tc.tab_clicked.emit(0)
	check(_p("ui_tab") == tabs + 1, "clicking a tab plays ui_tab")

	# --- Reduce motion: setting, instant, still audible
	check(Settings.DEFAULTS.has("reduce_motion") and not bool(Settings.get_value("reduce_motion")), "Reduce motion setting exists, off by default")
	Settings.set_value("reduce_motion", true)
	check(UiMotion.reduced and not UiMotion.animates(), "Reduce motion turns the tweens off")
	var t1 := UiMotion.started
	var c := Button.new()
	c.text = "Back"
	add_child(c)
	c.mouse_entered.emit()
	c.button_down.emit()
	check(c.scale.is_equal_approx(Vector2.ONE), "reduced: buttons don't scale")
	var r := _panel()
	opens = _p("ui_open")
	UiMotion.open(r)
	check(is_equal_approx(r.modulate.a, 1.0) and r.scale.is_equal_approx(Vector2.ONE), "reduced: windows appear at once")
	check(_p("ui_open") == opens + 1, "reduced: the open sound still plays")
	var rd := [false]
	UiMotion.close(r, func() -> void: rd[0] = true)
	check(rd[0], "reduced: windows close at once")
	check(UiMotion.started == t1, "reduced: no tweens started")
	r.queue_free()

	# --- pause menu wiring (reduced: instant, same as before C106)
	opens = _p("ui_open")
	PauseMenu.open()
	check(PauseMenu.is_open and PauseMenu.root.visible and _p("ui_open") == opens + 1, "pause menu opens with the open sound")
	check(PauseMenu._controls.has("reduce_motion"), "Accessibility tab has a Reduce motion toggle")
	closes = _p("ui_close")
	PauseMenu.close()
	check(not PauseMenu.root.visible and _p("ui_close") == closes + 1, "pause menu closes with the close sound")
	Settings.set_value("reduce_motion", false)
	check(not UiMotion.reduced, "Reduce motion off again")
	PauseMenu.open()
	await _wait(UiMotion.OPEN_TIME + 0.05)
	PauseMenu.close()
	check(not get_tree().paused and PauseMenu.root.visible and UiMotion.is_closing(PauseMenu.root), "animated: game resumes at once while the menu fades")
	await _wait(UiMotion.CLOSE_TIME + 0.05)
	check(not PauseMenu.root.visible and PauseMenu.root.process_mode == Node.PROCESS_MODE_INHERIT, "animated: menu hides after the fade, input restored")

	UiMotion.force = false
	Settings.reset_all()
	SafeSave.remove_all(Settings.save_path)
	print("ui_motion_test: %d checks, %d failed" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _panel() -> Control:
	var p := PanelContainer.new()
	p.size = Vector2(300, 200)
	add_child(p)
	return p
