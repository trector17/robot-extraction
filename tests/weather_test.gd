extends Node3D
## Headless test for scripts/deploy/weather.gd.
## Run:  godot --headless --path . res://tests/weather_test.tscn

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


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _run() -> void:
	print("== Weather test ==")
	# Works with no camera, set up before entering the tree.
	var lonely := Weather.new()
	var rng0 := RandomNumberGenerator.new()
	rng0.seed = 7
	lonely.setup("rustfield", rng0)
	add_child(lonely)
	await _frames(3)
	check(lonely.current != "", "setup before add_child works without a camera (%s)" % lonely.current)
	lonely.force("thunderstorm")
	lonely.strike()
	await _frames(2)
	lonely.queue_free()
	await _frames(2)

	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(30, 2, -40)
	cam.make_current()

	var w := Weather.new()
	add_child(w)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var changes: Array = []
	w.weather_changed.connect(func(id: String, dname: String, desc: String) -> void:
		changes.append([id, dname, desc]))
	w.setup("rustfield", rng)
	w.auto_cycle = false
	await _frames(2)

	check(w.world_env is WorldEnvironment and w.world_env.is_inside_tree(), "WorldEnvironment exists")
	check(w.world_env.environment != null and w.world_env.environment.fog_enabled, "environment has fog")
	check(w.sun is DirectionalLight3D and w.sun.shadow_enabled, "sun DirectionalLight3D with shadows")
	check(w.current in w.pattern_ids(), "initial pattern is a known id (%s)" % w.current)
	check(w.rain_particles.global_position.distance_to(cam.global_position) < 30.0, "particles follow the camera")

	var map_w: Variant = MapDB.get_map("rustfield").get("weather", null)
	var ids: Array = (map_w["patterns"] as Dictionary).keys() if map_w is Dictionary and map_w.has("patterns") else w.pattern_ids()
	for need in ["clear", "overcast", "rain", "fog", "dust_storm", "thunderstorm"]:
		check(need in w.pattern_ids(), "pattern '%s' available" % need)
	var expect := {
		"clear": [1.0, 1.0, 1.0], "rain": [0.8, 1.3, -1.0], "fog": [0.5, -1.0, -1.0],
		"dust_storm": [0.45, 0.8, 0.7], "thunderstorm": [0.65, -1.0, 0.5],
	}
	for id in ids:
		changes.clear()
		w.force(id)
		var info := w.pattern_info(id)
		var ok := is_equal_approx(w.visibility_mult, float(info.get("visibility_mult", 1.0))) \
			and is_equal_approx(w.cooling_mult, float(info.get("cooling_mult", 1.0))) \
			and is_equal_approx(w.scanner_mult, float(info.get("scanner_mult", 1.0)))
		if expect.has(id) and map_w == null:
			var e: Array = expect[id]
			for i in 3:
				var got: float = [w.visibility_mult, w.cooling_mult, w.scanner_mult][i]
				if e[i] >= 0.0 and not is_equal_approx(got, e[i]):
					ok = false
		check(w.current == id and ok, "force('%s'): vis %.2f cool %.2f scan %.2f" % [id, w.visibility_mult, w.cooling_mult, w.scanner_mult])
		check(changes.size() == 1 and changes[0][0] == id and String(changes[0][2]) != "", "weather_changed fired for '%s': %s" % [id, changes[0][2] if changes.size() > 0 else "-"])
		await _frames(1)

	# Patterns look different: fog density and particles.
	w.force("clear")
	await _frames(1)
	var clear_fog := w.env.fog_density
	check(not w.rain_particles.emitting and not w.dust_particles.emitting, "clear: no particles")
	w.force("rain")
	await _frames(1)
	check(w.rain_particles.emitting and w.env.fog_density > clear_fog, "rain: rain particles on, fog thicker")
	# C51: the Low particle density survives weather's per-frame update.
	var vfx_was := int(Settings.get_value("vfx"))
	Settings.set_value("vfx", 2)
	await _frames(1)
	var rain_high := w.rain_particles.amount_ratio
	Settings.set_value("vfx", 0)
	await _frames(3)
	check(w.rain_particles.amount_ratio <= rain_high * Settings.VFX_SCALE[0] + 0.001 and w.rain_particles.amount_ratio > 0.0, "particles 35%%: rain ratio %.3f <= 0.35 x %.3f" % [w.rain_particles.amount_ratio, rain_high])
	Settings.set_value("vfx", vfx_was)
	await _frames(1)
	check(is_equal_approx(w.rain_particles.amount_ratio, rain_high), "particles back to High restores rain ratio")
	w.force("dust_storm")
	await _frames(1)
	check(w.dust_particles.emitting and not w.rain_particles.emitting and w.env.fog_density > 0.03, "dust storm: dust on, heavy fog")
	w.force("fog")
	await _frames(1)
	check(w.env.fog_density > 0.04, "fog: heavy fog (%.3f)" % w.env.fog_density)

	# Lightning.
	w.lightning_interval = Vector2(0.1, 0.3)
	w.force("thunderstorm")
	var strikes: Array = []
	w.lightning_strike.connect(func(p: Vector3) -> void: strikes.append(p))
	var t := 0.0
	while strikes.is_empty() and t < 3.0:
		await _wait(0.05)
		t += 0.05
	check(not strikes.is_empty(), "thunderstorm emits lightning_strike (%.2fs)" % t)
	if not strikes.is_empty():
		var sp: Vector3 = strikes[0]
		var d := Vector2(sp.x - cam.global_position.x, sp.z - cam.global_position.z).length()
		check(d <= w.lightning_radius + 0.1, "strike within %d m of the camera (%.1f m)" % [int(w.lightning_radius), d])
	check(w.get_node_or_null("LightningBolt") != null, "lightning bolt mesh + light spawned")
	w.force("clear")
	strikes.clear()
	await _wait(0.6)
	check(strikes.is_empty(), "no lightning outside thunderstorms")

	# Hour advances.
	w.day_length_seconds = 24.0  # one game hour per real second
	var h0 := w.hour
	await _wait(0.5)
	var dh := fposmod(w.hour - h0, 24.0)
	check(dh > 0.2 and dh < 1.5, "hour advances (%.2f -> %.2f)" % [h0, w.hour])
	w.hour = 1.0
	await _frames(1)
	check(w.is_night() and w.env.ambient_light_energy > 0.3, "night keeps ambient light (%.2f)" % w.env.ambient_light_energy)
	w.hour = 12.0
	await _frames(1)
	var noon_sun := w.sun.light_energy
	check(noon_sun > 0.9, "noon sun is bright (%.2f)" % noon_sun)

	# Smooth transition reaches the target.
	w.advance_time = false
	w.force("clear")
	w.transition_seconds = 0.5
	w.transition_to("fog")
	await _frames(2)
	var mid := w.env.fog_density
	check(w.transition_progress() < 1.0 and mid < float(w.target_visual["fog_density"]), "transition in progress (fog %.4f)" % mid)
	await _wait(0.8)
	check(is_equal_approx(w.transition_progress(), 1.0), "transition completes")
	check(is_equal_approx(w.env.fog_density, float(w.target_visual["fog_density"])), "fog density reached target (%.4f)" % w.env.fog_density)
	check((w.current_visual["fog_color"] as Color).is_equal_approx(w.target_visual["fog_color"]), "fog colour reached target")

	# Auto cycle picks a new pattern.
	changes.clear()
	w.cycle_range = Vector2(0.1, 0.2)
	w.auto_cycle = true
	await _wait(0.5)
	check(changes.size() >= 1 and changes[0][0] != "fog", "auto cycle changes pattern (%s)" % [changes.map(func(c): return c[0])])

	# No camera: still no crash.
	cam.queue_free()
	await _frames(3)
	w.force("thunderstorm")
	w.strike()
	await _frames(3)
	check(true, "runs with no camera")

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
