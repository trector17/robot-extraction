class_name Weather
extends Node
## Owns the deployment's WorldEnvironment (procedural sky with cloud cover,
## fog, glow, filmic tonemap), the sun/moon DirectionalLight3D, the
## day/night cycle, weather patterns with smooth transitions, precipitation
## and dust particles that follow the active camera, and thunderstorm
## lightning.
##
## Contract (docs/deployment-interfaces.md, "Weather"):
##   setup(map_id, rng)          reads maps.<id>.weather (falls back to DEFAULTS)
##   current, display_name, description, hour
##   visibility_mult, cooling_mult, scanner_mult
##   signal weather_changed(id, display_name, description)
##   signal lightning_strike(pos)  (damage is applied by whoever listens)
##   force(id)                    instant switch, for tests
##
## maps.<id>.weather schema (every key optional, merged over DEFAULTS):
##   {"day_length_seconds": 12600, "start_hour": 15.0, "start_hour_range": [14.0, 16.5],
##    "cycle_seconds": [90, 180],
##    "transition_seconds": 10, "start_pattern": "clear",
##    "lightning_interval": [8, 20], "lightning_radius": 60,
##    "patterns": {"rain": {"weight": 2, "name": "Rain", "description": "...",
##                          "visibility_mult": 0.8, "cooling_mult": 1.3,
##                          "scanner_mult": 0.9, "look": "rain"}}}
## Optional: "raid_modes": {"steady": 55, "front": 30, "changeable": 15}
## (per-raid mode weights, see raid_mode) and "changeable_cycle_seconds":
## [240, 420] (the cycle used by changeable raids).
## "look" picks the visual preset (defaults to the pattern id); unknown looks
## fall back to "clear".

signal weather_changed(id: String, display_name: String, description: String)
signal lightning_strike(pos: Vector3)

const DEFAULTS := {
	"day_length_seconds": 12600.0,
	"start_hour": 17.5,
	"cycle_seconds": [90.0, 180.0],
	"transition_seconds": 10.0,
	"lightning_interval": [8.0, 20.0],
	"lightning_radius": 60.0,
	"patterns": {
		"clear": {"weight": 4, "name": "Clear",
			"description": "Skies clear. Full sensor range.",
			"visibility_mult": 1.0, "cooling_mult": 1.0, "scanner_mult": 1.0},
		"overcast": {"weight": 3, "name": "Overcast",
			"description": "Cloud cover moving in. The light is dropping.",
			"visibility_mult": 0.9, "cooling_mult": 1.05, "scanner_mult": 1.0},
		"rain": {"weight": 2, "name": "Rain",
			"description": "Rain front incoming. Cooling improved, visibility reduced.",
			"visibility_mult": 0.8, "cooling_mult": 1.3, "scanner_mult": 0.9},
		"fog": {"weight": 2, "name": "Fog",
			"description": "Heavy fog across the yard. Visual range badly cut.",
			"visibility_mult": 0.5, "cooling_mult": 1.1, "scanner_mult": 0.85},
		"dust_storm": {"weight": 1.5, "name": "Dust Storm",
			"description": "Dust storm rolling in. Sensors and scanners degraded.",
			"visibility_mult": 0.45, "cooling_mult": 0.8, "scanner_mult": 0.7},
		"thunderstorm": {"weight": 1, "name": "Thunderstorm",
			"description": "Thunderstorm overhead. Lightning strikes likely, scanners unreliable.",
			"visibility_mult": 0.65, "cooling_mult": 1.35, "scanner_mult": 0.5},
	},
}

## Visual presets. Colours are tints scaled by the time-of-day light level.
const LOOKS := {
	"clear": {"cloud": 0.22, "tint": Color(0.9, 0.86, 0.82), "fog_density": 0.0028,
		"fog_color": Color(0.6, 0.5, 0.42), "fog_mix": 0.0, "fog_sky": 0.25,
		"sun_mult": 1.0, "ambient_mult": 1.0, "sky_mult": 1.0, "rain": 0.0,
		"dust": 0.0, "lightning": 0.0},
	"overcast": {"cloud": 0.85, "tint": Color(0.56, 0.57, 0.6), "fog_density": 0.0065,
		"fog_color": Color(0.5, 0.51, 0.54), "fog_mix": 0.65, "fog_sky": 0.45,
		"sun_mult": 0.32, "ambient_mult": 1.15, "sky_mult": 0.8, "rain": 0.0,
		"dust": 0.0, "lightning": 0.0},
	"rain": {"cloud": 1.0, "tint": Color(0.36, 0.4, 0.47), "fog_density": 0.014,
		"fog_color": Color(0.33, 0.38, 0.45), "fog_mix": 0.85, "fog_sky": 0.6,
		"sun_mult": 0.18, "ambient_mult": 0.95, "sky_mult": 0.6, "rain": 0.7,
		"dust": 0.0, "lightning": 0.0},
	"fog": {"cloud": 0.9, "tint": Color(0.72, 0.74, 0.74), "fog_density": 0.055,
		"fog_color": Color(0.66, 0.68, 0.69), "fog_mix": 0.92, "fog_sky": 1.0,
		"sun_mult": 0.3, "ambient_mult": 1.25, "sky_mult": 0.9, "rain": 0.0,
		"dust": 0.0, "lightning": 0.0},
	"dust_storm": {"cloud": 1.0, "tint": Color(0.8, 0.5, 0.26), "fog_density": 0.042,
		"fog_color": Color(0.72, 0.45, 0.22), "fog_mix": 1.0, "fog_sky": 1.0,
		"sun_mult": 0.42, "ambient_mult": 1.05, "sky_mult": 0.85, "rain": 0.0,
		"dust": 1.0, "lightning": 0.0},
	"thunderstorm": {"cloud": 1.0, "tint": Color(0.17, 0.19, 0.25), "fog_density": 0.019,
		"fog_color": Color(0.19, 0.22, 0.28), "fog_mix": 0.95, "fog_sky": 0.7,
		"sun_mult": 0.08, "ambient_mult": 0.6, "sky_mult": 0.4, "rain": 1.0,
		"dust": 0.0, "lightning": 1.0},
}

## Time-of-day keyframes: [hour, palette]. "light" scales weather tints.
const TOD := [
	[0.0, "night"], [4.5, "night"], [5.5, "predawn"], [6.5, "dawn"], [9.0, "day"],
	[15.5, "day"], [17.5, "golden"], [19.0, "dusk"], [20.5, "night"], [24.0, "night"],
]
const PALETTES := {
	"night": {"top": Color(0.02, 0.035, 0.09), "horizon": Color(0.07, 0.1, 0.2),
		"ground_h": Color(0.06, 0.07, 0.12), "ground_b": Color(0.02, 0.02, 0.03),
		"sun": Color(0.55, 0.68, 1.0), "sun_energy": 0.42,
		"ambient": Color(0.28, 0.36, 0.62), "ambient_energy": 0.5,
		"fog": Color(0.07, 0.09, 0.17), "light": 0.16, "glow": 1.0},
	"predawn": {"top": Color(0.06, 0.08, 0.17), "horizon": Color(0.35, 0.25, 0.3),
		"ground_h": Color(0.2, 0.15, 0.16), "ground_b": Color(0.04, 0.04, 0.05),
		"sun": Color(1.0, 0.55, 0.4), "sun_energy": 0.04,
		"ambient": Color(0.38, 0.38, 0.55), "ambient_energy": 0.5,
		"fog": Color(0.22, 0.18, 0.22), "light": 0.3, "glow": 0.8},
	"dawn": {"top": Color(0.22, 0.28, 0.44), "horizon": Color(0.88, 0.56, 0.42),
		"ground_h": Color(0.62, 0.45, 0.36), "ground_b": Color(0.15, 0.13, 0.11),
		"sun": Color(1.0, 0.72, 0.52), "sun_energy": 0.65,
		"ambient": Color(0.6, 0.5, 0.5), "ambient_energy": 0.4,
		"fog": Color(0.58, 0.46, 0.42), "light": 0.65, "glow": 0.3},
	"day": {"top": Color(0.3, 0.42, 0.6), "horizon": Color(0.7, 0.65, 0.58),
		"ground_h": Color(0.6, 0.52, 0.44), "ground_b": Color(0.2, 0.17, 0.14),
		"sun": Color(1.0, 0.95, 0.86), "sun_energy": 1.2,
		"ambient": Color(0.62, 0.62, 0.64), "ambient_energy": 0.42,
		"fog": Color(0.64, 0.6, 0.55), "light": 1.0, "glow": 0.0},
	"golden": {"top": Color(0.24, 0.27, 0.38), "horizon": Color(1.0, 0.81, 0.63),
		"ground_h": Color(0.72, 0.52, 0.38), "ground_b": Color(0.2, 0.16, 0.13),
		"sun": Color(1.0, 0.76, 0.5), "sun_energy": 1.65,
		"ambient": Color(0.53, 0.65, 0.76), "ambient_energy": 0.4,
		"fog": Color(0.65, 0.61, 0.56), "light": 0.85, "glow": 0.2},
	"dusk": {"top": Color(0.1, 0.1, 0.22), "horizon": Color(0.62, 0.28, 0.22),
		"ground_h": Color(0.36, 0.22, 0.2), "ground_b": Color(0.06, 0.05, 0.06),
		"sun": Color(1.0, 0.48, 0.3), "sun_energy": 0.06,
		"ambient": Color(0.42, 0.36, 0.5), "ambient_energy": 0.5,
		"fog": Color(0.28, 0.2, 0.24), "light": 0.4, "glow": 0.7},
}
const SUNRISE := 5.5
const SUNSET := 19.0

# ---------------------------------------------------------------- public state
var current: String = ""
var display_name: String = ""
var description: String = ""
var visibility_mult: float = 1.0
var cooling_mult: float = 1.0
var scanner_mult: float = 1.0
var hour: float = 17.5
var map_id: String = ""
## Biome of the map ("surface", "underground", "lunar"): off the surface the
## sky, sun, ambient, fog and rain come from Biome.apply_env instead.
var biome: String = "surface"

## Tunables (also set from maps.json in setup). Tests shrink these.
var day_length_seconds: float = 12600.0
## The range the raid's start hour was rolled from (start_hour twice when fixed).
var start_hour_range: Vector2 = Vector2(15.0, 15.0)
var transition_seconds: float = 10.0
var cycle_range: Vector2 = Vector2(90, 180)
var lightning_interval: Vector2 = Vector2(8, 20)
var lightning_radius: float = 60.0
## Set false to freeze the pattern cycle (time of day keeps running).
var auto_cycle: bool = true
## Set false to freeze the clock.
var advance_time: bool = true

## Per-raid weather mode (Tyler, 2026-12-16: raids don't need every weather).
##   "steady"     one calm pattern all raid; only the clock moves.
##   "front"      starts calm, ONE change 35-65% in, maybe one back to calm late.
##   "changeable" the old cycle, slowed to RAID_MODE_CHANGEABLE_CYCLE.
## Rolled in setup() from maps.<id>.weather.raid_modes (weights) over
## RAID_MODE_WEIGHTS; set_raid_mode() overrides it (tests).
const RAID_MODE_WEIGHTS := {"steady": 55.0, "front": 30.0, "changeable": 15.0}
const RAID_MODE_CHANGEABLE_CYCLE := Vector2(240, 420)
const FRONT_AT := Vector2(0.35, 0.65)       # fraction of the raid for the one change
const FRONT_CLEAR_CHANCE := 0.5             # chance of clearing up again near the end
const FRONT_CLEAR_AT := Vector2(0.8, 0.92)
## Looks that never count as calm, whatever the pattern's numbers say.
const STORMY_LOOKS := ["rain", "fog", "dust_storm", "thunderstorm"]
var raid_mode: String = "changeable"
## Raid length the front timings are measured against (maps.<id>.raid_clock.total_seconds).
var raid_seconds: float = 1800.0
## Front schedule: [{"at": seconds into the raid, "to": pattern id}], in order.
var front_plan: Array = []
var _raid_t: float = 0.0
var _front_idx: int = 0

## Blended visual state and the transition target (dicts shaped like LOOKS).
var current_visual: Dictionary = {}
var target_visual: Dictionary = {}

# Nodes
var world_env: WorldEnvironment
var env: Environment
var sun: DirectionalLight3D
var splash_particles: GPUParticles3D
var _splash_t := 0.0
var _splash_y := 0.0
var sky_mat: ShaderMaterial
var rain_particles: GPUParticles3D
var dust_particles: GPUParticles3D
var debris_particles: GPUParticles3D

var _cfg: Dictionary = {}
var _patterns: Dictionary = {}
var _rng: RandomNumberGenerator
var _from_visual: Dictionary = {}
var _trans_t: float = 1.0
var _cycle_left: float = 120.0
var _lightning_left: float = 10.0
var _flash: float = 0.0
var _flash_time: float = 0.0
var _built: bool = false
var _is_setup: bool = false


func _ready() -> void:
	if not _is_setup:
		setup(MapDB.default_map(), RandomNumberGenerator.new())
	_follow_camera()
	_apply()


# ---------------------------------------------------------------- setup
## Wetness is global (SurfaceMats); dry out when the deployment ends so the
## next map does not start wet.
func _exit_tree() -> void:
	SurfaceMats.set_wetness(0.0)


func setup(p_map_id: String, rng: RandomNumberGenerator) -> void:
	map_id = p_map_id
	biome = Biome.id_of(map_id)   # biomes: no sky weather underground or in space
	_rng = rng if rng != null else RandomNumberGenerator.new()
	_cfg = _merge_cfg(MapDB.get_map(map_id).get("weather", {}))
	_patterns = _cfg["patterns"]
	day_length_seconds = maxf(1.0, float(_cfg["day_length_seconds"]))
	# Tyler 12/16: a 30 min raid covers ~3.4 game hours (12600 s days), and
	# the start hour is rolled per raid from start_hour_range when the map has one.
	var hr: Variant = _cfg.get("start_hour_range", null)
	if hr is Array and (hr as Array).size() >= 2:
		start_hour_range = Vector2(float(hr[0]), float(hr[1]))
		hour = fposmod(_rng.randf_range(start_hour_range.x, start_hour_range.y), 24.0)
	else:
		start_hour_range = Vector2(float(_cfg["start_hour"]), float(_cfg["start_hour"]))
		hour = fposmod(float(_cfg["start_hour"]), 24.0)
	transition_seconds = maxf(0.0, float(_cfg["transition_seconds"]))
	cycle_range = _range(_cfg["cycle_seconds"], Vector2(90, 180))
	lightning_interval = _range(_cfg["lightning_interval"], Vector2(8, 20))
	lightning_radius = float(_cfg["lightning_radius"])
	_build()
	var clock: Variant = MapDB.get_map(map_id).get("raid_clock", {})
	raid_seconds = maxf(60.0, float((clock as Dictionary).get("total_seconds", 1800)) if clock is Dictionary else 1800.0)
	var start := String(_cfg.get("start_pattern", ""))
	if not _patterns.has(start):
		start = _pick_pattern("")
	_is_setup = true
	var mode := _roll_raid_mode()
	if mode != "changeable" and not is_calm(start):
		start = _pick_calm()
	force(start)
	set_raid_mode(mode)


# ---------------------------------------------------------------- raid modes
## Calm = no rain/fog/dust/storm look and little visibility penalty.
func is_calm(id: String) -> bool:
	if not _patterns.has(id):
		return false
	var p: Dictionary = _patterns[id]
	return float(p.get("visibility_mult", 1.0)) >= 0.85 \
		and not STORMY_LOOKS.has(String(p.get("look", id)))


func calm_ids() -> Array:
	return _patterns.keys().filter(func(id): return is_calm(String(id)))


func _pick_calm() -> String:
	var start := String(_cfg.get("start_pattern", ""))
	if is_calm(start):
		return start
	var calm := calm_ids()
	if calm.is_empty():
		return current if current != "" else String(_patterns.keys()[0])
	return String(_pick_from(calm, ""))


func _pick_from(ids: Array, exclude: String) -> String:
	var total := 0.0
	for id in ids:
		if id != exclude:
			total += maxf(0.0, float(_patterns[id].get("weight", 1.0)))
	if total <= 0.0:
		return exclude
	var r := _rng.randf() * total
	for id in ids:
		if id == exclude:
			continue
		r -= maxf(0.0, float(_patterns[id].get("weight", 1.0)))
		if r <= 0.0:
			return String(id)
	return String(ids[-1])


func _roll_raid_mode() -> String:
	var w: Dictionary = RAID_MODE_WEIGHTS.duplicate()
	var over: Variant = _cfg.get("raid_modes", {})
	if over is Dictionary:
		for k in over:
			if w.has(k):
				w[k] = float(over[k])
	var total := 0.0
	for k in w:
		total += maxf(0.0, float(w[k]))
	if total <= 0.0:
		return "steady"
	var r := _rng.randf() * total
	for k in w:
		r -= maxf(0.0, float(w[k]))
		if r <= 0.0:
			return String(k)
	return "steady"


## Switch the raid's weather mode now ("steady", "front" or "changeable").
## A front is planned from the current pattern, timed from now.
func set_raid_mode(mode: String) -> void:
	raid_mode = mode if mode in RAID_MODE_WEIGHTS else "changeable"
	front_plan = []
	_raid_t = 0.0
	_front_idx = 0
	match raid_mode:
		"steady":
			auto_cycle = false
		"front":
			auto_cycle = true
			var t1 := _rng.randf_range(FRONT_AT.x, FRONT_AT.y) * raid_seconds
			# The front brings real weather when the map has any.
			var rough: Array = _patterns.keys().filter(func(id): return not is_calm(String(id)))
			var to := _pick_from(rough, current) if not rough.is_empty() else _pick_pattern(current)
			if to != "" and to != current:
				front_plan.append({"at": t1, "to": to})
				if _rng.randf() < FRONT_CLEAR_CHANCE:
					var back := current if is_calm(current) else _pick_calm()
					if back != to:
						front_plan.append({"at": _rng.randf_range(FRONT_CLEAR_AT.x, FRONT_CLEAR_AT.y) * raid_seconds, "to": back})
		_:
			auto_cycle = true
			cycle_range = _range(_cfg.get("changeable_cycle_seconds", null), RAID_MODE_CHANGEABLE_CYCLE)
			_cycle_left = _rng.randf_range(cycle_range.x, cycle_range.y)


## One line for the drop-in log, e.g. "steady skies".
func forecast_text() -> String:
	match raid_mode:
		"steady":
			return _steady_text()
		"front":
			if front_plan.is_empty():
				return _steady_text()
			var to := String(_patterns[front_plan[0]["to"]].get("name", front_plan[0]["to"]))
			return "a front is moving in. %s later in the raid." % to
	return "changeable. Expect the weather to turn a few times."


func _steady_text() -> String:
	if is_calm(current):
		return "steady skies. %s all raid." % display_name
	return "%s all raid. It isn't lifting." % display_name


func pattern_ids() -> Array:
	return _patterns.keys()


func pattern_info(id: String) -> Dictionary:
	return _patterns.get(id, {})


## Instantly switch to a pattern (visuals and gameplay multipliers).
func force(id: String) -> void:
	_set_pattern(id, true)


## Start a smooth transition to a pattern (what the cycle uses).
func transition_to(id: String) -> void:
	_set_pattern(id, false)


## 0..1 progress of the current visual transition.
func transition_progress() -> float:
	return _trans_t


func is_night() -> bool:
	return hour < SUNRISE or hour >= SUNSET


## 0 (pitch dark) .. 1 (full day): how bright the raid is right now. The
## Flashlight reads this. Surface maps follow the time of day (dusk 0.4,
## night 0.16); the Underworks stay at a fixed lamp-lit level.
func daylight() -> float:
	if biome == "underground":
		return clampf(Flashlight.num("darkness", "underground", 0.3), 0.0, 1.0)
	return clampf(float(_tod_palette(hour)["light"]), 0.0, 1.0)


func _set_pattern(id: String, instant: bool) -> void:
	if not _patterns.has(id):
		push_warning("Weather: unknown pattern '%s'" % id)
		return
	var p: Dictionary = _patterns[id]
	current = id
	display_name = String(p.get("name", id.capitalize()))
	description = String(p.get("description", ""))
	visibility_mult = float(p.get("visibility_mult", 1.0))
	cooling_mult = float(p.get("cooling_mult", 1.0))
	scanner_mult = float(p.get("scanner_mult", 1.0))
	var look: Dictionary = LOOKS.get(String(p.get("look", id)), LOOKS["clear"])
	target_visual = look.duplicate()
	if instant or current_visual.is_empty() or transition_seconds <= 0.0:
		current_visual = target_visual.duplicate()
		_from_visual = target_visual.duplicate()
		_trans_t = 1.0
	else:
		_from_visual = current_visual.duplicate()
		_trans_t = 0.0
	_cycle_left = _rng.randf_range(cycle_range.x, cycle_range.y)
	_lightning_left = _rng.randf_range(lightning_interval.x, lightning_interval.y)
	_apply()
	weather_changed.emit(current, display_name, description)


func _pick_pattern(exclude: String) -> String:
	var total := 0.0
	for id in _patterns:
		if id != exclude:
			total += maxf(0.0, float(_patterns[id].get("weight", 1.0)))
	if total <= 0.0:
		return exclude if exclude != "" else String(_patterns.keys()[0])
	var r := _rng.randf() * total
	for id in _patterns:
		if id == exclude:
			continue
		r -= maxf(0.0, float(_patterns[id].get("weight", 1.0)))
		if r <= 0.0:
			return id
	return String(_patterns.keys()[-1])


func _merge_cfg(over: Variant) -> Dictionary:
	var cfg: Dictionary = DEFAULTS.duplicate(true)
	if typeof(over) != TYPE_DICTIONARY:
		return cfg
	for k in over:
		if k == "patterns" and typeof(over[k]) == TYPE_DICTIONARY:
			var pats: Dictionary = {}
			for pid in over[k]:
				var base: Dictionary = (cfg["patterns"] as Dictionary).get(pid, {}).duplicate()
				base.merge(over[k][pid], true)
				pats[pid] = base
			if not pats.is_empty():
				cfg["patterns"] = pats
		else:
			cfg[k] = over[k]
	return cfg


static func _range(v: Variant, fallback: Vector2) -> Vector2:
	if v is Array and (v as Array).size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	if v is float or v is int:
		return Vector2(float(v) * 0.6, float(v) * 1.4)
	return fallback


# ---------------------------------------------------------------- frame update
func _process(delta: float) -> void:
	if not _is_setup:
		return
	if advance_time:
		hour = fposmod(hour + delta * 24.0 / day_length_seconds, 24.0)
	if _trans_t < 1.0:
		_trans_t = minf(1.0, _trans_t + delta / maxf(transition_seconds, 0.001))
		var s := smoothstep(0.0, 1.0, _trans_t)
		for k in target_visual:
			current_visual[k] = _lerp_any(_from_visual.get(k, target_visual[k]), target_visual[k], s)
	if auto_cycle and raid_mode == "front":
		_raid_t += delta
		if _front_idx < front_plan.size() and _raid_t >= float(front_plan[_front_idx]["at"]):
			_front_idx += 1
			transition_to(String(front_plan[_front_idx - 1]["to"]))
	elif auto_cycle:
		_cycle_left = minf(_cycle_left, cycle_range.y) - delta
		if _cycle_left <= 0.0:
			transition_to(_pick_pattern(current))
	if _flash > 0.0:
		_flash_time += delta
		# Double flicker then decay.
		var f := exp(-_flash_time * 7.0) * A11y.flash_scale()
		if _flash_time > 0.08 and _flash_time < 0.16 and not A11y.steady():
			f *= 0.25
		_flash = f if f > 0.01 else 0.0
	_follow_camera()
	_apply()


func _physics_process(delta: float) -> void:
	if not _is_setup or float(current_visual.get("lightning", 0.0)) < 0.5:
		return
	_lightning_left -= delta
	if _lightning_left <= 0.0:
		_lightning_left = _rng.randf_range(lightning_interval.x, lightning_interval.y)
		strike()


## Fire one lightning strike near the camera now. Returns the ground point.
func strike() -> Vector3:
	var center := Vector3.ZERO
	var cam := _camera()
	if cam:
		center = cam.global_position
	var ang := _rng.randf() * TAU
	var dist := sqrt(_rng.randf()) * lightning_radius
	return strike_at(Vector3(center.x + cos(ang) * dist, 0.0, center.z + sin(ang) * dist))


## Strike a specific spot (y is snapped to the ground). Emits lightning_strike.
func strike_at(pos: Vector3) -> Vector3:
	pos.y = _ground_y(pos)
	_flash = A11y.flash_scale()  # C55: Reduce flashing dims the sky flash
	_flash_time = 0.0
	_spawn_bolt(pos)
	lightning_strike.emit(pos)
	return pos


func _ground_y(pos: Vector3) -> float:
	if not is_inside_tree() or sun == null or not sun.is_inside_tree():
		return 0.0
	var space := sun.get_world_3d().direct_space_state
	if space == null:
		return 0.0
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 200.0, pos + Vector3.DOWN * 50.0, 1)
	var hit := space.intersect_ray(q)
	return float((hit["position"] as Vector3).y) if not hit.is_empty() else 0.0


func _camera() -> Camera3D:
	if not is_inside_tree():
		return null
	var vp := get_viewport()
	return vp.get_camera_3d() if vp else null


func _follow_camera() -> void:
	var cam := _camera()
	if cam == null or rain_particles == null:
		return
	var p := cam.global_position
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	# Bias the volume ahead of the camera, where the player is looking.
	var ahead := fwd.normalized() * 8.0 if fwd.length() > 0.01 else Vector3.ZERO
	rain_particles.global_position = p + ahead + Vector3(0, 16, 0)
	dust_particles.global_position = p + ahead * 1.5 + Vector3(0, 2, 0)
	debris_particles.global_position = p + ahead + Vector3(0, 0.5, 0)
	if splash_particles:
		var sp := p + ahead * 0.6
		_splash_t -= get_process_delta_time()
		if _splash_t <= 0.0:   # one ground probe every quarter second is plenty
			_splash_t = 0.25
			_splash_y = _ground_y(sp)
		splash_particles.global_position = Vector3(sp.x, _splash_y + 0.03, sp.z)


# ---------------------------------------------------------------- applying visuals
func _tod_palette(h: float) -> Dictionary:
	for i in range(TOD.size() - 1):
		var a: Array = TOD[i]
		var b: Array = TOD[i + 1]
		if h >= float(a[0]) and h <= float(b[0]):
			var t := (h - float(a[0])) / maxf(0.001, float(b[0]) - float(a[0]))
			t = smoothstep(0.0, 1.0, t)
			var pa: Dictionary = PALETTES[a[1]]
			var pb: Dictionary = PALETTES[b[1]]
			var out := {}
			for k in pa:
				out[k] = _lerp_any(pa[k], pb[k], t)
			return out
	return PALETTES["night"].duplicate()


func _light_basis(h: float) -> Basis:
	var elev: float
	var az: float
	if not is_night():
		var t := (h - SUNRISE) / (SUNSET - SUNRISE)
		elev = maxf(sin(t * PI) * 62.0, 3.0)
		az = lerpf(100.0, 260.0, t)   # rises east-ish, sets west-ish
	else:
		# Moon: hangs fairly high so night shadows read well.
		var nl := 24.0 - SUNSET + SUNRISE
		var t := fposmod(h - SUNSET, 24.0) / nl
		elev = 28.0 + sin(t * PI) * 22.0
		az = lerpf(120.0, 240.0, t)
	return Basis.from_euler(Vector3(deg_to_rad(-elev), deg_to_rad(az), 0.0))


func _apply() -> void:
	if not _built or current_visual.is_empty():
		return
	var tod := _tod_palette(hour)
	var v := current_visual
	var light: float = tod["light"]
	var cloud: float = v["cloud"]
	var tint: Color = v["tint"]
	var cloud_col := tint * (0.25 + light * 0.75)
	cloud_col.a = 1.0

	# Sky: weather tint replaces the clear-sky gradient as cloud cover grows.
	var overcast_amt := clampf((cloud - 0.22) / 0.78, 0.0, 1.0)
	sky_mat.set_shader_parameter("zenith", (tod["top"] as Color).lerp(cloud_col * 0.75, overcast_amt))
	sky_mat.set_shader_parameter("haze", (tod["horizon"] as Color).lerp(cloud_col, overcast_amt))
	sky_mat.set_shader_parameter("earth", (tod["ground_b"] as Color).lerp(cloud_col * 0.3, overcast_amt))
	sky_mat.set_shader_parameter("storm", overcast_amt)
	sky_mat.set_shader_parameter("exposure", float(v["sky_mult"]) + _flash * 3.5)

	sun.basis = _light_basis(hour)
	sun.light_color = (tod["sun"] as Color).lerp(Color(0.8, 0.88, 1.0), _flash)
	sun.light_energy = float(tod["sun_energy"]) * float(v["sun_mult"]) + _flash * 3.0
	sun.shadow_opacity = lerpf(1.0, 0.55, overcast_amt)

	# Ambient: sky-driven plus a fixed colour floor so night stays playable.
	env.ambient_light_color = (tod["ambient"] as Color).lerp(cloud_col.lightened(0.15), overcast_amt * 0.6)
	env.ambient_light_energy = float(tod["ambient_energy"]) * float(v["ambient_mult"]) + _flash * 2.0

	# Fog.
	var fog_col := (tod["fog"] as Color).lerp((v["fog_color"] as Color) * (0.2 + light * 0.8), v["fog_mix"])
	env.fog_light_color = fog_col.lerp(Color(0.85, 0.9, 1.0), _flash * 0.6)
	env.fog_density = float(v["fog_density"])
	env.fog_sky_affect = float(v["fog_sky"])
	env.fog_light_energy = 1.0 + _flash * 2.0
	env.volumetric_fog_albedo = fog_col.lightened(0.15)   # god-ray haze (high quality) takes the air's colour

	# Glow: stronger at night so emissive cores and beacons pop.
	var g: float = tod["glow"]
	env.glow_intensity = lerpf(0.6, 1.2, g)
	env.glow_bloom = lerpf(0.02, 0.12, g)
	env.glow_hdr_threshold = lerpf(1.0, 0.75, g)
	env.tonemap_exposure = lerpf(1.0, 1.15, g)

	# Particles. The Settings particle density (Low/Medium) scales the ratio
	# here, since this runs every frame and would otherwise undo it.
	var vfx := Settings.vfx_scale()
	var rain: float = v["rain"]
	rain_particles.amount_ratio = clampf(rain, 0.0, 1.0) * vfx
	rain_particles.emitting = rain > 0.01
	SurfaceMats.set_wetness(clampf(rain * 1.2, 0.0, 1.0))
	if splash_particles:
		splash_particles.amount_ratio = clampf(rain, 0.0, 1.0) * vfx
		splash_particles.emitting = rain > 0.05
	var rm := rain_particles.draw_pass_1.surface_get_material(0) as StandardMaterial3D
	if rm:
		var rc := Color(0.7, 0.75, 0.85).lerp(Color(0.45, 0.55, 0.8), 1.0 - light)
		rc.a = lerpf(0.28, 0.45, 1.0 - light) + _flash * 0.3
		rm.albedo_color = rc
	var dust: float = v["dust"]
	dust_particles.amount_ratio = clampf(dust, 0.0, 1.0) * vfx
	dust_particles.emitting = dust > 0.01
	debris_particles.amount_ratio = clampf(dust, 0.0, 1.0) * vfx
	debris_particles.emitting = dust > 0.01
	var dm := dust_particles.draw_pass_1.surface_get_material(0) as StandardMaterial3D
	if dm:
		var dc := (v["fog_color"] as Color) * (0.25 + light * 0.5)
		dc.a = 0.32
		dm.albedo_color = dc
	if biome != "surface":
		Biome.apply_env(self, tod, v)   # biomes: cave lights / lunar sky replace the day/night sky


static func _lerp_any(a: Variant, b: Variant, t: float) -> Variant:
	if a is Color:
		return (a as Color).lerp(b, t)
	if a is float or a is int:
		return lerpf(float(a), float(b), t)
	return b if t >= 0.5 else a


# ---------------------------------------------------------------- building nodes
func _build() -> void:
	if _built:
		return
	_built = true
	env = Environment.new()
	PostFX.apply(env, "outdoor")
	var sky := Sky.new()
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = preload("res://scripts/visual/steelworks.gdshader")
	sky_mat.set_shader_parameter("works", preload("res://art/steelworks.png"))
	sky_mat.set_shader_parameter("clouds", _cloud_texture())
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.glow_enabled = true
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.set_glow_level(2, 1.0)
	env.set_glow_level(4, 0.8)
	env.fog_enabled = true
	env.fog_sun_scatter = 0.32
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.05
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	PostFX.tune_sun(sun, 140.0)
	add_child(sun)

	rain_particles = _make_rain()
	add_child(rain_particles)
	splash_particles = _make_splashes()
	add_child(splash_particles)
	dust_particles = _make_dust()
	add_child(dust_particles)
	debris_particles = _make_debris()
	add_child(debris_particles)


func _cloud_texture() -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.006
	noise.fractal_octaves = 5
	noise.seed = 1337
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.set_color(1, Color(1, 1, 1, 1))
	ramp.set_offset(0, 0.42)
	ramp.set_offset(1, 0.78)
	var tex := NoiseTexture2D.new()
	tex.width = 1024
	tex.height = 512
	tex.seamless = true
	tex.noise = noise
	tex.color_ramp = ramp
	return tex


func _soft_dot() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	return t


func _particle_mat(color: Color, tex: Texture2D, billboard: int) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = color
	m.albedo_texture = tex
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = billboard
	m.billboard_keep_scale = true
	m.disable_receive_shadows = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Little rings of spray where drops hit the ground around the camera.
func _make_splashes() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "RainSplashes"
	p.amount = 500
	p.lifetime = 0.3
	p.local_coords = false
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-20, -2, -20), Vector3(40, 4, 40))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(16, 0.02, 16)
	pm.direction = Vector3.UP
	pm.spread = 30.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 0.8
	pm.gravity = Vector3(0, -4, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.3))
	sc.add_point(Vector2(1, 1.4))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	var g := Gradient.new()
	g.set_color(0, Color(0.85, 0.9, 1.0, 0.55))
	g.set_color(1, Color(0.85, 0.9, 1.0, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.16, 0.08)
	q.material = _particle_mat(Color(1, 1, 1, 1), _soft_dot(), BaseMaterial3D.BILLBOARD_PARTICLES)
	p.draw_pass_1 = q
	return p


func _make_rain() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Rain"
	p.amount = 4000
	p.lifetime = 1.1
	p.preprocess = 1.0
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 60, 80))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(32, 2, 32)
	pm.direction = Vector3(0.12, -1, 0.05)
	pm.spread = 2.0
	pm.initial_velocity_min = 22.0
	pm.initial_velocity_max = 28.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.8
	pm.scale_max = 1.2
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.03, 0.9)
	q.material = _particle_mat(Color(0.7, 0.75, 0.85, 0.35), null, BaseMaterial3D.BILLBOARD_FIXED_Y)
	p.draw_pass_1 = q
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


func _make_dust() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Dust"
	p.amount = 700
	p.lifetime = 5.0
	p.preprocess = 3.0
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-60, -20, -60), Vector3(120, 40, 120))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(40, 5, 40)
	pm.direction = Vector3(1, 0.05, 0.3)
	pm.spread = 12.0
	pm.initial_velocity_min = 9.0
	pm.initial_velocity_max = 16.0
	pm.gravity = Vector3.ZERO
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 2.0
	pm.turbulence_influence_min = 0.05
	pm.turbulence_influence_max = 0.15
	pm.scale_min = 2.5
	pm.scale_max = 6.0
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.25, Color(1, 1, 1, 1))
	fade.add_point(0.75, Color(1, 1, 1, 1))
	var ft := GradientTexture1D.new()
	ft.gradient = fade
	pm.color_ramp = ft
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	q.material = _particle_mat(Color(0.6, 0.4, 0.22, 0.3), _soft_dot(), BaseMaterial3D.BILLBOARD_PARTICLES)
	p.draw_pass_1 = q
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


func _make_debris() -> GPUParticles3D:
	# Fast low grit streaks skimming the ground during dust storms.
	var p := GPUParticles3D.new()
	p.name = "Grit"
	p.amount = 1500
	p.lifetime = 1.4
	p.preprocess = 1.0
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-40, -10, -40), Vector3(80, 20, 80))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(26, 2.5, 26)
	pm.direction = Vector3(1, 0.02, 0.3)
	pm.spread = 6.0
	pm.initial_velocity_min = 18.0
	pm.initial_velocity_max = 28.0
	pm.gravity = Vector3(0, -0.5, 0)
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.5, 0.025)
	q.material = _particle_mat(Color(0.75, 0.55, 0.35, 0.5), null, BaseMaterial3D.BILLBOARD_ENABLED)
	p.draw_pass_1 = q
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


func _spawn_bolt(pos: Vector3) -> void:
	if not is_inside_tree():
		return
	var root := Node3D.new()
	root.name = "LightningBolt"
	add_child(root)
	root.global_position = pos
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.0, 0.0, 0.0)
	mat.emission_enabled = true
	mat.emission = Color(0.75, 0.82, 1.0)
	mat.emission_energy_multiplier = 12.0
	mat.disable_receive_shadows = true
	var top := 110.0
	var pts: Array[Vector3] = [Vector3(_rng.randf_range(-12, 12), top, _rng.randf_range(-12, 12))]
	var segs := 14
	for i in range(1, segs + 1):
		var t := float(i) / segs
		var y := lerpf(top, 0.0, t)
		var jitter := 5.0 * (1.0 - t * 0.7)
		var base := pts[0].lerp(Vector3(0, 0, 0), t)
		pts.append(Vector3(base.x + _rng.randf_range(-jitter, jitter), y, base.z + _rng.randf_range(-jitter, jitter)))
	pts[-1] = Vector3.ZERO
	_bolt_line(root, pts, 0.3, mat)
	# A couple of short branches.
	for b in 2:
		var start_i := _rng.randi_range(3, segs - 5)
		var bp: Array[Vector3] = [pts[start_i]]
		var dir := Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized()
		for j in 4:
			var last: Vector3 = bp[-1]
			bp.append(last + dir * _rng.randf_range(3, 6) + Vector3(_rng.randf_range(-2, 2), -_rng.randf_range(4, 8), _rng.randf_range(-2, 2)))
		_bolt_line(root, bp, 0.15, mat)
	var light := OmniLight3D.new()
	light.position = Vector3(0, 6, 0)
	light.light_color = Color(0.75, 0.82, 1.0)
	light.light_energy = 12.0
	light.omni_range = 45.0
	light.shadow_enabled = false
	root.add_child(light)
	var k := A11y.flash_scale()  # C55: no strobe with Reduce flashing
	light.light_energy *= k
	mat.emission_energy_multiplier *= k
	var tw := root.create_tween()
	if not A11y.steady():
		tw.tween_property(light, "light_energy", 2.0, 0.08)
		tw.tween_property(light, "light_energy", 10.0, 0.05)
	tw.tween_property(light, "light_energy", 0.0, 0.2)
	tw.tween_callback(root.queue_free)


func _bolt_line(root: Node3D, pts: Array[Vector3], width: float, mat: Material) -> void:
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var seg := b - a
		var seg_len := seg.length()
		if seg_len < 0.01:
			continue
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(width, width, seg_len)
		mi.mesh = box
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var up := Vector3.UP if absf(seg.normalized().dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
		mi.transform = Transform3D(Basis.looking_at(seg, up), (a + b) * 0.5)
		root.add_child(mi)
