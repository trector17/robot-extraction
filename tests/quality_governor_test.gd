extends Node
## Graphics quality ladder and the automatic governor: new players start on
## Medium, Medium is light (no SSR, SSIL or volumetric fog), the governor
## only steps down and only for a level the player did not pick, and it
## says so at the bottom edge of the screen.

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


## Feeds `secs` seconds of frames at `fps`. Returns how many steps down happened.
func _feed(g: QualityGovernor, secs: float, fps: float) -> int:
	var n := 0
	var dt := 1.0 / fps
	var t := 0.0
	while t < secs:
		if g.feed(dt):
			n += 1
		t += dt
	return n


func _fresh() -> QualityGovernor:
	Settings.reset_all()
	var g := Settings.governor
	g.restart(0.0)
	g._hold = 0.0
	g._bad_streak = 0
	g.steps_taken = 0
	return g


func _run() -> void:
	Settings.save_path = "user://qg_test.json"
	SafeSave.remove_all(Settings.save_path)

	# --- the ladder -------------------------------------------------------
	check(Settings.GFX_PRESETS == ["Low", "Medium", "High", "Ultra", "Custom"], "presets are Low, Medium, High, Ultra, Custom")
	check(PostFX.QUALITIES == ["low", "medium", "high", "ultra"], "PostFX has four levels")
	Settings.reset_all()
	check(int(Settings.get_value("gfx_preset")) == 1 and PostFX.quality() == "medium", "new players start on Medium")
	check(bool(Settings.get_value("gfx_auto")), "automatic quality starts on")
	var env := Environment.new()
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	PostFX.apply(env, "outdoor")
	check(env.ssao_enabled and not env.ssr_enabled and not env.ssil_enabled and not env.volumetric_fog_enabled, "Medium: AO only (no SSR, SSIL or volumetric fog)")
	Settings.set_value("gfx_preset", 2)
	PostFX.refresh(self)
	check(env.ssr_enabled and not env.ssil_enabled and not env.volumetric_fog_enabled, "High: reflections, but no bounce light or volumetric fog")
	Settings.set_value("gfx_preset", 3)
	PostFX.refresh(self)
	check(env.ssr_enabled and env.ssil_enabled and env.volumetric_fog_enabled, "Ultra: SSIL and outdoor volumetric fog")
	var hub_env := Environment.new()
	PostFX.apply(hub_env, "night_city")
	check(hub_env.ssil_enabled and not hub_env.volumetric_fog_enabled, "Ultra: no volumetric fog in the hub")
	Settings.set_value("gfx_preset", 1)
	check(not Settings.PRESETS[1].is_empty() and Settings.matching_preset() == 1, "Medium preset matches its own keys")
	var sun_m := DirectionalLight3D.new()
	PostFX.tune_sun(sun_m, 100.0)
	check(sun_m.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS and is_equal_approx(sun_m.directional_shadow_max_distance, 75.0), "Medium sun: 2 splits, 75% reach")
	sun_m.free()

	# --- governor: steps down, only on sustained slowness ------------------
	var g := _fresh()
	check(_feed(g, 60.0, 90.0) == 0, "90 fps never steps down")
	check(_feed(g, 7.0, 20.0) == 0 and _feed(g, 30.0, 90.0) == 0, "one slow stretch (under two windows) does nothing")
	check(int(Settings.get_value("gfx_preset")) == 1, "still Medium after a short dip")
	var hitch := 0
	for i in 200:
		hitch += 1 if g.feed(0.4) else 0
	check(hitch == 0 and int(Settings.get_value("gfx_preset")) == 1, "load stalls (long frames) are not counted as lag")
	g = _fresh()
	g.restart(6.0)
	check(_feed(g, 5.0, 15.0) == 0, "warm-up after a scene change is ignored")
	var steps := _feed(g, 40.0, 25.0)
	check(steps == 1 and int(Settings.get_value("gfx_preset")) == 0, "sustained 25 fps steps Medium down to Low (once)")
	check(bool(Settings.get_value("gfx_auto")), "automatic quality stays on after a step")
	check(PostFX.quality() == "low" and Settings.postfx_quality() == "low", "the step applies at once")
	Settings.load_settings()
	check(int(Settings.get_value("gfx_preset")) == 0, "the lowered preset is saved")
	check(_feed(g, 200.0, 10.0) == 0 and int(Settings.get_value("gfx_preset")) == 0, "nothing below Low")

	g = _fresh()
	_feed(g, 9.0, 20.0)   # one bad window
	g.restart(6.0)        # scene change, pause or stall
	check(_feed(g, 15.0, 20.0) == 0 and int(Settings.get_value("gfx_preset")) == 1, "a restart forgets an earlier bad window (needs two in the same stretch)")

	# --- no flip-flop -------------------------------------------------------
	g = _fresh()
	Settings.set_value("gfx_preset", 3)
	Settings.values["gfx_auto"] = true
	_feed(g, 30.0, 20.0)
	check(int(Settings.get_value("gfx_preset")) == 2, "Ultra steps down to High")
	check(_feed(g, 30.0, 20.0) == 0 and int(Settings.get_value("gfx_preset")) == 2, "cooldown: no second step right away")
	check(_feed(g, 300.0, 144.0) == 0 and int(Settings.get_value("gfx_preset")) == 2, "great frame rate afterwards never raises it again")
	_feed(g, 60.0, 20.0)
	check(int(Settings.get_value("gfx_preset")) == 1, "still slow after the cooldown: High steps down to Medium")

	# --- the player's pick is never overridden ------------------------------
	g = _fresh()
	Settings.set_value("gfx_preset", 2)
	check(not bool(Settings.get_value("gfx_auto")), "picking a preset turns automatic quality off")
	check(_feed(g, 120.0, 12.0) == 0 and int(Settings.get_value("gfx_preset")) == 2, "a picked High is left alone however slow")
	g = _fresh()
	Settings.set_value("shadows", 1)
	check(not bool(Settings.get_value("gfx_auto")) and _feed(g, 120.0, 12.0) == 0, "changing a single quality option also counts as a pick")
	g = _fresh()
	Settings._session = {"postfx": 0, "gfx_preset": 0}
	check(not Settings.can_auto_lower(), "a --gfx session is never lowered")
	Settings._session = {}
	Settings.set_value("gfx_auto", true)
	Settings.set_value("gfx_preset", 2)
	Settings.set_value("gfx_auto", true)
	check(Settings.can_auto_lower(), "the player can switch automatic quality back on")
	Settings.reset_group(["gfx_preset", "gfx_auto", "postfx"])
	check(bool(Settings.get_value("gfx_auto")), "reset restores automatic quality")

	# --- the notice sits at the bottom edge -------------------------------------
	g = _fresh()
	_feed(g, 40.0, 20.0)
	var lab := g._label
	check(lab != null and lab.text.begins_with("Graphics lowered to Low"), "the step is announced (%s)" % (lab.text if lab else "none"))
	check(lab != null and is_equal_approx(lab.anchor_top, 1.0) and is_equal_approx(lab.anchor_left, 0.5), "the notice is anchored to the bottom edge, never the centre")

	# --- old settings files ---------------------------------------------------
	SafeSave.write_json(Settings.save_path, {"gfx_preset": 3, "postfx": 1, "vfx": 1})
	Settings.load_settings()
	check(int(Settings.get_value("gfx_preset")) == Settings.GFX_CUSTOM and not bool(Settings.get_value("gfx_auto")), "old Custom (3) stays Custom and is the player's own")
	SafeSave.write_json(Settings.save_path, {"gfx_preset": 2, "postfx": 2, "vfx": 2, "draw_distance": 2, "shadows": 2, "msaa": 1, "fxaa": false, "render_scale": 1.0})
	Settings.load_settings()
	check(int(Settings.get_value("gfx_preset")) == 2 and bool(Settings.get_value("gfx_auto")), "old default High stays High but may be lowered if it lags")
	SafeSave.write_json(Settings.save_path, {"gfx_preset": 1, "postfx": 1})
	Settings.load_settings()
	check(int(Settings.get_value("gfx_preset")) == 1 and not bool(Settings.get_value("gfx_auto")), "old Medium was picked by the player: automatic off")
	SafeSave.write_json(Settings.save_path, {"fov": 90.0})
	Settings.load_settings()
	check(int(Settings.get_value("gfx_preset")) == 1 and bool(Settings.get_value("gfx_auto")), "a file with no graphics in it gets the Medium default")

	Settings.reset_all()
	SafeSave.remove_all(Settings.save_path)
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
