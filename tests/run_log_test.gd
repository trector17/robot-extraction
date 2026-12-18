extends Node
## Run log test (C18, improvements N9, playtest RUST-7): log lines get a
## category (rules/warnings, combat, loot, weather, event) with colour and
## glyph; warnings outlast chatter; hold L shows the run's history; the log
## column stays clear of the ability widget and the controls hint; centre
## banners queue instead of cutting each other short or being dropped.
## Run headless:  godot --headless --path . res://tests/run_log_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var failures: int = 0
var checks: int = 0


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


func _cats(hud: Hud) -> Array:
	var out: Array = []
	for c in hud.log_box.get_children():
		if not c.is_queued_for_deletion():
			out.append(String(c.get_meta("cat", "")))
	return out


func _run() -> void:
	print("== Run log test ==")
	# 1. Categories from the wording of real log lines.
	var samples := {
		"Red Yard gate: one way in. Lifts inside must be called in (60 s).": "warn",
		"Death here costs your equipped parts (2 Recall Tags).": "warn",
		"Uplink failing: 2:00 left. Get to an open lift or lose everything.": "warn",
		"You opened fire: drop-zone cover is off.": "warn",
		"Weather: Acid Rain. Parts corrode faster.": "ambient",
		"The magnetic storm is passing. Scanner restored.": "ambient",
		"Rival Vex is down! Jackpot wreck: 4 parts to strip.": "combat",
		"Scrapper: Left Arm destroyed": "combat",
		"Rival Vex is down! Jackpot wreck: Ion Lance (tier 3) and 4 more parts to strip. Follow the gold beacon.": "combat",
		"FURNACE HEAT: the slag is cooking your bot (heat rising). Get off the bridges and away from the canal to cool down.": "warn",
		"Junkyard bot deployed. Nothing to lose but the haul. Junk runs earn half XP and half raid Fame, with no Red Yard XP bonus.": "warn",
		"Red Yard: extracts must be called in. Death costs only the haul (junkyard bot).": "warn",
		"+ Buzz Saw [Common] stowed (4/18 cells)": "loot",
		"+ 12 Scrap salvaged from Scrapper": "loot",
		"Link established. Outer Yard, Rustfield.": "event",
		"Supply drop inbound over Cinder Yard. Rogue bots and rival pilots will want it too.": "event",
	}
	for line in samples:
		check(Hud.log_category(line) == samples[line], "'%s' -> %s (got %s)" % [line.left(40), samples[line], Hud.log_category(line)])
	check(float(Hud.LOG_CATS["warn"]["life"]) > 2.0 * float(Hud.LOG_CATS["ambient"]["life"]), "warnings stay on screen much longer than weather chatter")

	GameState.save_path = "user://run_log_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	for i in 10:
		await get_tree().physics_frame
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.hud.boot_t = 0.0
	await _frames(3)
	var hud: Hud = w.hud

	# 2. Lines carry their category colour and glyph; warnings survive chatter.
	for c in hud.log_box.get_children():
		c.free()
	hud.log_msg("Red Yard gate: one way in. Lifts inside must be called in (60 s) and every pilot sees the flare. Death here: lose equipped parts.")
	for i in 8:
		hud.log_msg("Weather: dust devil %d drifts past the cranes." % i)
	await _frames(2)
	var cats := _cats(hud)
	check(cats.size() == Hud.LOG_LINES, "log keeps %d live lines (%d)" % [Hud.LOG_LINES, cats.size()])
	check(cats.has("warn"), "the gate rule is still on screen after 8 chatter lines")
	var first: Label = hud.log_box.get_child(0)
	check(first.get_meta("cat") == "warn" and first.get_theme_color("font_color") == Hud.LOG_CATS["warn"]["color"], "rule line in the warning colour")
	check((first.get_node("Glyph") as Label).text == "!", "rule line has the ! glyph")
	hud.log_msg("Explicit loot line", "loot")
	await _frames(1)
	check(String(hud.log_box.get_child(hud.log_box.get_child_count() - 1).get_meta("cat")) == "loot", "explicit category wins over the wording")

	# 3. RUST-7: the log column never runs behind the ability widget or the hint.
	hud.log_msg("This is a deliberately long event line that would have run straight behind the OVERDRIVE READY widget and into the controls hint before the log wrapped its lines.")
	await _frames(3)
	var ability: Control = null
	for c in hud.get_children():
		if c is AbilityWidget:
			ability = c
	var hint: Control = hud.get_node("ControlsHint")
	for c in hud.log_box.get_children():
		var r: Rect2 = (c as Control).get_global_rect()
		if ability:
			var ar := ability.get_global_rect().grow_side(SIDE_LEFT, 130.0)  # + the OVERDRIVE / READY label left of the slot
			check(not r.intersects(ar), "log line clear of the ability widget and its label (%s vs %s)" % [r, ar])
		check(not r.intersects(hint.get_global_rect()), "log line clear of the controls hint")
		check(r.end.y <= hud.get_viewport().get_visible_rect().end.y, "log line on screen")
	check(_hint_has_l(hud), "controls hint mentions hold L")

	# 4. Hold L: the history panel shows earlier lines, the live column hides.
	check(hud.log_history.size() >= 11, "history keeps every line (%d)" % hud.log_history.size())
	Input.action_press(Hud.LOG_ACTION)
	await _frames(3)
	check(hud.log_history_panel.visible and not hud.log_box.visible, "holding L opens the run log history")
	var txt := ""
	for c in hud._log_history_box.get_children():
		if c is Label:
			txt += (c as Label).text + "\n"
	check(txt.contains("dust devil 0"), "history shows lines that scrolled off the live log")
	check(not hud.log_history_panel.get_global_rect().intersects(hint.get_global_rect()), "history panel clear of the controls hint")
	Input.action_release(Hud.LOG_ACTION)
	await _frames(3)
	check(not hud.log_history_panel.visible and hud.log_box.visible, "releasing L closes it")

	# 2b. Six live warnings, then chatter: the new line must not be freed
	# under log_msg (Codex P2); the warnings stay and the log stays usable.
	for c in hud.log_box.get_children():
		c.free()
	for i in Hud.LOG_LINES:
		hud.log_msg("Warning %d" % i, "warn")
	var hist_before := hud.log_history.size()
	hud.log_msg("Weather: a plain chatter line.", "ambient")
	await _frames(1)
	cats = _cats(hud)
	check(cats.size() == Hud.LOG_LINES and not cats.has("ambient"), "six live warnings keep their spot over new chatter (%s)" % [cats])
	check(hud.log_history.size() == hist_before + 1 and String(hud.log_history.back()["cat"]) == "ambient", "the dropped chatter line still reaches the history")
	hud.log_msg("Warning 6", "warn")
	await _frames(1)
	cats = _cats(hud)
	var last: Label = hud.log_box.get_child(hud.log_box.get_child_count() - 1)
	check(cats.size() == Hud.LOG_LINES and last.text == "Warning 6" and (hud.log_box.get_child(0) as Label).text == "Warning 1", "a new warning over six pushes out the oldest warning")

	# 5. Banners queue: a second banner waits for the first instead of replacing it.
	w.banner_timer = 0.0
	hud.center_text = ""
	w._banner_queue.clear()
	check(w._banner("FIRST BANNER\nline", 0.4), "first banner shown")
	check(w._banner("SECOND BANNER", 0.4), "second banner accepted")
	await _frames(1)
	check(hud.center_text.begins_with("FIRST BANNER"), "first banner still up (not cut short)")
	check(w._banner_queue.size() == 1, "second banner waiting in the queue")
	w._banner("SECOND BANNER", 0.4)
	check(w._banner_queue.size() == 1, "same banner never queued twice")
	await get_tree().create_timer(0.6).timeout
	check(hud.center_text == "SECOND BANNER", "second banner shows once the first ends (%s)" % hud.center_text.replace("\n", " / "))
	await get_tree().create_timer(0.6).timeout
	check(hud.center_text == "", "centre clears after the queue drains")
	# Priority: an answer to the player's own action takes the centre at once;
	# the news banner it displaced waits and comes back afterwards.
	check(w._banner("NEWS BANNER", 0.4), "news banner shown")
	check(w._banner("EXTRACTION CALLED\nlift", 0.4, 4), "priority banner accepted")
	check(hud.center_text.begins_with("EXTRACTION CALLED"), "priority banner takes the centre at once")
	check(w._banner_queue.size() == 1 and String(w._banner_queue[0][0]) == "NEWS BANNER", "displaced news banner waits its turn")
	await get_tree().create_timer(0.6).timeout
	check(hud.center_text == "NEWS BANNER", "news banner comes back after the priority one")
	await get_tree().create_timer(1.8).timeout
	check(hud.center_text == "" and w._banner_queue.is_empty(), "queue drained")
	# Mid-extract, a normal banner waits for the hold to end instead of being dropped.
	w.extract_timer = 1.0
	check(not w._banner("REINFORCEMENTS INBOUND", 1.0), "no banner over the extract countdown")
	check(w._banner_queue.size() == 1, "...but it is queued")
	w.extract_timer = 0.0
	await _frames(2)
	check(hud.center_text == "REINFORCEMENTS INBOUND", "queued banner shows after the hold")

	for line in hud.log_box.get_children():
		line.free()
	hud.log_msg("Opening notice", "warn", 0.8)
	var opening := hud.log_box.get_child(0) as Label
	await get_tree().create_timer(0.4).timeout
	check(is_instance_valid(opening) and opening.modulate.a < 1.0, "opening notice fades before it expires")
	await get_tree().create_timer(0.6).timeout
	check(not is_instance_valid(opening) and hud.log_history.back()["text"] == "Opening notice", "opening notice clears from the HUD and stays in history")

	w.queue_free()
	await _frames(5)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _hint_has_l(hud: Hud) -> bool:
	# C19: the hint is the live ControlHints line (PR 110's log_history action).
	var h := hud.get_node("ControlsHint") as ControlHints
	h.force_pad = false
	h.refresh()
	var ok := h.text.contains("hold L log history")
	h.force_pad = null
	return ok
