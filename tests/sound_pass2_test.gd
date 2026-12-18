extends Node
## Second sound pass (casino, arena, hub pilot, loot handling, dash,
## workshop, arcade): every new recipe renders clean audio, SoundKit queues
## them, cues are rate-limited, gamble results pick win / lose stings, the
## hub pilot's walk makes footfalls, and the hooked game code (cards, chips,
## slot machine) reaches SoundKit. Headless: counted, never played.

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


func _n(sound: String) -> int:
	return int(SoundKit.plays.get(sound, 0))


func _run() -> void:
	# --- recipes
	var bad: Array = []
	var t0 := Time.get_ticks_msec()
	for n in SoundSynthExtra.NAMES:
		var a := SoundSynth.render(n)   # falls through to SoundSynthExtra
		var peak := 0.0
		var nan := false
		for v in a:
			if is_nan(v) or is_inf(v):
				nan = true
			peak = maxf(peak, absf(v))
		if a.size() < 100 or nan or peak < 0.05 or peak > 1.0:
			bad.append("%s(n=%d peak=%.2f nan=%s)" % [n, a.size(), peak, nan])
		if not SoundSynth.ONE_SHOTS.has(n) and SoundSynth.make(n) == null:
			bad.append(n + "(no wav)")
	check(bad.is_empty(), "all %d second-pass recipes render clean audio %s" % [SoundSynthExtra.NAMES.size(), str(bad)])
	print("  info  rendered in %d ms" % (Time.get_ticks_msec() - t0))
	var dup := SoundSynthExtra.NAMES.filter(func(n: String) -> bool: return SoundSynth.ONE_SHOTS.has(n) or SoundSynth.LOOPS.has(n))
	check(dup.is_empty(), "no name clashes with the first pass %s" % str(dup))
	var ball := SoundSynthExtra.render("roulette_ball")
	check(absf(float(ball.size()) / SoundSynthExtra.SR - RouletteTable.BALL_TIME) < 0.05, "roulette ball run matches the table's BALL_TIME")

	# --- cue API
	var before := _n("chip_clack")
	SoundKit.cue("chip_clack")
	SoundKit.cue("chip_clack")   # same frame: rate-limited
	check(_n("chip_clack") == before + 1, "cue plays once per gap")
	check(_n("chip_clack_skipped") >= 1, "the repeat was counted as skipped")
	var w0 := _n("win_small")
	var l0 := _n("lose")
	var b0 := _n("win_big")
	SoundKit.gamble_result(50)
	await get_tree().create_timer(0.6).timeout
	SoundKit.gamble_result(-20)
	await get_tree().create_timer(0.6).timeout
	SoundKit.gamble_result(500, true)
	SoundKit.gamble_result(0)
	check(_n("win_small") == w0 + 1 and _n("lose") == l0 + 1 and _n("win_big") == b0 + 1, "gamble results: win, lose, big win, push silent")

	# --- pilot footfalls: PilotModel swings sin(t * 9), two steps a cycle
	var f0 := _n("pilot_footfall")
	var t := 0.0
	SoundKit.pilot_walk(t, 1.0)
	for i in 70:   # 1 s of walking at 70 fps, one cycle = 2 PI / 9 s
		t += 1.0 / 70.0
		SoundKit.pilot_walk(t, 1.0)
	var steps := _n("pilot_footfall") - f0
	check(steps >= 2 and steps <= 4, "a second of walking makes %d footfalls (2-4)" % steps)
	var f1 := _n("pilot_footfall")
	for i in 70:
		t += 1.0 / 70.0
		SoundKit.pilot_walk(t, 0.0)
	check(_n("pilot_footfall") == f1, "standing still makes no footfalls")

	# --- no robot footfalls in the hub (Tyler 12/17: walking bots swooshed)
	var bot := Node3D.new()
	add_child(bot)
	var cam0 := Camera3D.new()   # positional footfalls need a camera nearby
	add_child(cam0)
	cam0.current = true
	await get_tree().process_frame
	SoundKit.context = "hub"
	var o0 := _n("footfall_offworld")
	var p0 := _n("footfall_positional")
	SoundKit.footstep(bot, "biped", 1.0)
	check(_n("footfall_offworld") == o0 + 1 and _n("footfall_positional") == p0, "hub: robot footfalls are muted")
	SoundKit.context = "yard"
	SoundKit.footstep(bot, "biped", 1.0)
	check(_n("footfall_positional") == p0 + 1, "raid: robot footfalls still play")
	SoundKit.context = ""
	bot.queue_free()
	cam0.queue_free()

	# --- hooked game code
	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	var holder := Node3D.new()
	add_child(holder)
	await get_tree().process_frame
	var d0 := _n("card_deal")
	var card := CasinoCard3D.make(7, false)
	holder.add_child(card)
	card.deal(Vector3(0.5, 0, 0), Vector3.ZERO, 0.0, true, 0.2)
	check(_n("card_deal") == d0 + 1, "dealing a card plays card_deal")
	await get_tree().create_timer(0.3).timeout
	var fl0 := _n("card_flip")
	card.flip(false, 0.1)
	check(_n("card_flip") == fl0 + 1, "flipping a card plays card_flip")
	await get_tree().create_timer(0.1).timeout
	var s0 := _n("chip_slide")
	var stack := HubChips.build_stack(holder, 125, Vector3.ZERO)
	HubChips.slide(stack, Vector3(0.3, 0, 0), 0.1)
	check(_n("chip_slide") == s0 + 1, "sliding chips plays chip_slide")
	var c0 := _n("chip_clack")
	HubChips.drop_in(stack, 0.1)
	await get_tree().create_timer(0.4).timeout
	check(_n("chip_clack") == c0 + 1, "dropping chips plays chip_clack as they land")
	var far := Node3D.new()
	holder.add_child(far)
	far.position = Vector3(0, 0, 500)
	await get_tree().process_frame
	var x0 := _n("crowd_cheer")
	SoundKit.cue_at("crowd_cheer", far)
	check(_n("crowd_cheer") == x0 + 1, "headless counts positional cues even off-camera (tests can check wiring)")

	print("sound_pass2_test: %d checks, %d failed" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
