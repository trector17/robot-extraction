class_name Biome
extends Node
## Per-map biome (Tyler 2026-12-18: "Maps need to feel different, lets do an
## underground map, and a space map"). A map's "biome" key in data/maps.json
## picks one of:
##   surface      the default: open sky, day/night sun, weather (no change)
##   underground  The Underworks: rock ceiling, no sky or sun, dark ambient
##                with work lights, dust / tremors / flooding / power cuts
##   lunar        Selene Breakers: black starry sky with Earth in it, a harsh
##                low sun, low gravity, meteor showers and solar flares
## Its settings live in the map's "biome_cfg" block (gravity_mult, ceiling,
## conditions, feature lists for CaveFeatures / MoonFeatures).
##
## Hooks (all small, all no-ops on surface maps):
##   WorldGen._Gen.run      Biome.build_pre(g) after the hills (layout pieces
##                          that claim grid cells: cavern walls, ledges,
##                          craters, hulls), Biome.build_post(g) before
##                          _finish (ceiling, lights, decoration);
##                          ground colours via Biome.ground_palette.
##   Weather._apply         Biome.apply_env(weather, tod, look) replaces the
##                          sky / sun / ambient / fog / rain every frame.
##   Robot._physics_process Robot.world_gravity (set here, reset on exit).
##   DeployWorld._ready     Biome.attach(self): the conditions node.
##   SoundKit, Minimap, MapCard, DeployBriefing: small lookups below.
##
## The node added by attach() runs the biome's conditions (tremors, power
## flicker, flooding, meteor showers, solar flares, the quiet of vacuum).
## Telegraphed impacts (falling rock, meteors) show a marker for warn
## seconds before they land, then damage robots inside the radius.

const SURFACE := "surface"
const UNDERGROUND := "underground"
const LUNAR := "lunar"
const KINDS := [SURFACE, UNDERGROUND, LUNAR]

## Default condition tuning per biome; maps.json biome_cfg.conditions
## overrides per key.
const CONDITIONS := {
	UNDERGROUND: {
		# Playtest 3 (P3-5): a rock never hurt a standing pilot. The first rock now lands
		# on the pilot (aim_reach x radius), so standing still through the 2.2 s warning
		# costs about a tenth of a tier 3 build; walking away from the marker costs nothing.
		"tremor": {"interval": [75.0, 140.0], "first": [50.0, 90.0], "rocks": [4, 7], "spread": 30.0,
			"damage": 40.0, "radius": 4.0, "warn": 2.2, "aim_reach": 0.55, "trauma": 0.38},
		"flicker": {"interval": [55.0, 110.0], "first": [30.0, 60.0], "seconds": 3.5, "low": 0.15},
		"flood": {"interval": [150.0, 260.0], "first": [100.0, 160.0], "seconds": 45.0, "rise": 0.45, "cool_per_second": 8.0},
	},
	LUNAR: {
		"meteors": {"interval": [80.0, 150.0], "first": [55.0, 95.0], "count": [6, 9], "spread": 55.0,
			"damage": 65.0, "radius": 5.0, "warn": 3.0, "stagger": 1.1, "aim_reach": 0.55, "trauma": 0.3},
		"flare": {"interval": [120.0, 210.0], "first": [90.0, 150.0], "warn": 6.0, "seconds": 8.0, "heat_per_second": 26.0, "heat_floor": 56.0},
		"vacuum": {"lowpass_hz": 2600.0},
	},
}

## Ground palette per biome: open ground and district styles. Families are
## SurfaceMats families (WorldGen _ground lookup).
const GROUND := {
	UNDERGROUND: {"cols": {"open": Color(0.27, 0.24, 0.21), "factory": Color(0.24, 0.24, 0.25),
		"containers": Color(0.31, 0.3, 0.28), "scrapheap": Color(0.3, 0.23, 0.17), "town": Color(0.26, 0.25, 0.24)},
		"fams": {"open": "rock", "factory": "concrete", "containers": "concrete", "scrapheap": "dirt", "town": "pavement"}},
	LUNAR: {"cols": {"open": Color(0.47, 0.47, 0.46), "factory": Color(0.4, 0.4, 0.41),
		"containers": Color(0.5, 0.5, 0.49), "scrapheap": Color(0.42, 0.41, 0.4), "town": Color(0.44, 0.44, 0.44)},
		"fams": {"open": "sand", "factory": "concrete", "containers": "concrete", "scrapheap": "sand", "town": "pavement"}},
}

const SPACE_SKY := """
shader_type sky;

uniform vec3 earth_dir = vec3(-0.35, 0.42, -0.84);
uniform vec3 sun_dir = vec3(0.6, 0.28, 0.75);
uniform float exposure = 1.0;
uniform float flare = 0.0;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col = vec3(0.004, 0.005, 0.01);
	// Stars: hashed cells on the view sphere; brighter ones are rarer.
	vec3 cell = floor(d * 260.0);
	float s = hash(cell);
	float star = step(0.9965, s) * (0.4 + 0.6 * hash(cell + 7.0));
	col += vec3(0.85, 0.9, 1.0) * star * smoothstep(-0.05, 0.08, d.y);
	// A faint milky band.
	float band = exp(-pow(dot(d, normalize(vec3(0.3, 0.5, -0.8))) * 3.2, 2.0));
	col += vec3(0.05, 0.05, 0.07) * band * smoothstep(-0.05, 0.2, d.y);
	// Earth: blue disc with cloud swirls, lit from the sun side, thin halo.
	vec3 ed = normalize(earth_dir);
	float ang = acos(clamp(dot(d, ed), -1.0, 1.0));
	float er = 0.085;
	if (ang < er) {
		vec3 n = normalize(d - ed * cos(ang));
		float lit = clamp(dot(normalize(cross(cross(ed, sun_dir), ed)), n) * 0.8 + 0.35, 0.05, 1.0);
		float cl = hash(floor(d * 90.0)) * 0.5 + hash(floor(d * 40.0)) * 0.5;
		vec3 sea = vec3(0.06, 0.2, 0.55);
		vec3 land = vec3(0.16, 0.32, 0.14);
		vec3 e = mix(sea, land, step(0.62, hash(floor(d * 28.0))));
		e = mix(e, vec3(0.92), smoothstep(0.55, 0.85, cl));
		col = e * lit * 1.4;
	}
	col += vec3(0.25, 0.45, 1.0) * exp(-max(ang - er, 0.0) * 90.0) * 0.35;
	// The sun: hard white disc with a tight glare (wider during a flare).
	float sa = acos(clamp(dot(d, normalize(sun_dir)), -1.0, 1.0));
	col += vec3(1.0, 0.98, 0.92) * (smoothstep(0.03, 0.022, sa) * 12.0 + exp(-sa * mix(22.0, 6.0, flare)) * (0.6 + flare * 2.0));
	COLOR = col * exposure;
}
"""

# ------------------------------------------------------------------ lookups
static func id_of(map_id: String) -> String:
	var b := String(MapDB.get_map(map_id).get("biome", SURFACE))
	return b if b in KINDS else SURFACE


static func is_surface(map_id: String) -> bool:
	return id_of(map_id) == SURFACE


## The map's biome_cfg block ({} on surface maps).
static func settings(map_id: String) -> Dictionary:
	var c: Variant = MapDB.get_map(map_id).get("biome_cfg", {})
	return c if c is Dictionary else {}


## Robot gravity on this map (m/s^2). Default Robot.GRAVITY.
static func gravity(map_id: String) -> float:
	return Robot.GRAVITY * float(settings(map_id).get("gravity_mult", 1.0))


static func has_ceiling(map_id: String) -> bool:
	return id_of(map_id) == UNDERGROUND


## Skyline (a distant city) only around surface maps.
static func shows_skyline(map_id: String) -> bool:
	return is_surface(map_id)


## Condition tuning for a map: defaults merged with biome_cfg.conditions.
static func conditions(map_id: String) -> Dictionary:
	var out: Dictionary = (CONDITIONS.get(id_of(map_id), {}) as Dictionary).duplicate(true)
	var over: Variant = settings(map_id).get("conditions", {})
	if over is Dictionary:
		for k in over:
			if over[k] is Dictionary and out.has(k):
				(out[k] as Dictionary).merge(over[k], true)
			elif over[k] is Dictionary:
				out[k] = (over[k] as Dictionary).duplicate()
	return out


## WorldGen ground lookup: {"cols": {style|open: Color}, "fams": {...}} or {}.
static func ground_palette(map_id: String) -> Dictionary:
	return GROUND.get(id_of(map_id), {})


## SoundKit ambient beds for the yard ({} = leave the surface beds alone).
static func bed_targets(map_id: String, red: bool) -> Dictionary:
	match id_of(map_id):
		UNDERGROUND:
			return {"hum": 0.9 if red else 0.65, "wind": 0.18}   # machinery + a draught down the shafts
		LUNAR:
			return {"hum": 0.55 if red else 0.4}                 # no air: only the suit's own hum
	return {}


## Time-of-day word for the briefing / HUD ("" = use the surface label).
static func time_label(map_id: String, hour: float) -> String:
	match id_of(map_id):
		UNDERGROUND:
			return "Night shift" if hour >= 18.0 or hour < 6.0 else "Day shift"
		LUNAR:
			return "Lunar day"
	return ""


## One line for the map card / briefing about what the biome does.
static func briefing_line(map_id: String) -> String:
	match id_of(map_id):
		UNDERGROUND:
			return "Underground: no sky, work lights only. Tremors drop rock, the power flickers, the sumps flood."
		LUNAR:
			return "Lunar: low gravity, hard vacuum. Meteor showers and solar flares; shelter in hulls and domes."
	return ""


## Minimap colour for a water body style, or `fallback`.
static func water_color(style: String, fallback: Color) -> Color:
	match style:
		"chasm", "rille":
			return Color(0.03, 0.03, 0.04)
		"flood":
			return Color(0.12, 0.26, 0.24)
	return fallback


## MapCard preview ground tint, or `fallback`.
static func card_color(map_id: String, fallback: Color) -> Color:
	match id_of(map_id):
		UNDERGROUND:
			return Color(0.16, 0.13, 0.11)
		LUNAR:
			return Color(0.3, 0.3, 0.32)
	return fallback


# ----------------------------------------------------------- WorldGen hooks
## Layout pieces that claim grid cells (run after the hills, before the
## ground and buildings). `g` is a WorldGen._Gen.
static func build_pre(g) -> void:
	var kind := id_of(String(g.map_id))
	if kind == SURFACE:
		return
	var c := settings(String(g.map_id))
	g.info["biome"] = {"kind": kind, "lights": [], "light_mats": [], "flood": [], "perches": [],
		"shelters": [], "set_pieces": [], "ceiling": {}}
	match kind:
		UNDERGROUND:
			CaveFeatures.build_pre(g, c)
		LUNAR:
			MoonFeatures.build_pre(g, c)


## Visual dressing (run just before WorldGen commits its chunks).
static func build_post(g) -> void:
	var kind := id_of(String(g.map_id))
	if kind == SURFACE or not g.info.has("biome"):
		return
	var c := settings(String(g.map_id))
	match kind:
		UNDERGROUND:
			CaveFeatures.build_post(g, c)
		LUNAR:
			MoonFeatures.build_post(g, c)


## Spot near `at` where every local circle [Vector3 offset, radius] of a
## piece rotated by rot lands on free ground away from cliffs and keep-clear
## circles. null when there is none within max_r.
static func find_footprint(g, at: Vector3, rot: float, circles: Array, max_r: float = 90.0) -> Variant:
	var rad := 0.0
	while rad <= max_r:
		var n := 1 if rad == 0.0 else 16
		for k in n:
			var a := TAU * float(k) / float(n)
			var p := at + Vector3(cos(a), 0, sin(a)) * rad
			var ok := true
			for c in circles:
				var q: Vector3 = p + Basis(Vector3.UP, rot) * (c[0] as Vector3)
				var r := float(c[1])
				if TerrainFeatures.in_void(g.info, q, r + 4.0) or g.in_keep(q, r) or not TerrainFeatures._circle_free(g, q, r) \
						or absf(q.z - float(g.wall_z)) < r + 8.0:
					ok = false
					break
			if ok:
				return p
		rad += 6.0
	return null


## A material whose emission the power flicker can dim (CaveFeatures and
## MoonFeatures commit their lamp geometry with these).
static func lamp_mat(g, col: Color, energy: float = 2.4) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.set_meta("base_energy", energy)
	(g.info["biome"]["light_mats"] as Array).append(m)
	return m


## A cheap work light (no shadows) the flicker can dim.
static func work_light(g, pos: Vector3, col: Color, energy: float, rng_m: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = "BiomeLight%d" % (g.info["biome"]["lights"] as Array).size()
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng_m
	l.omni_attenuation = 1.2
	l.shadow_enabled = false
	l.position = pos
	l.set_meta("base_energy", energy)
	l.distance_fade_enabled = true
	l.distance_fade_begin = 120.0
	l.distance_fade_length = 40.0
	g.root.add_child(l)
	(g.info["biome"]["lights"] as Array).append(l)
	return l


# ------------------------------------------------------------ Weather hook
## Called at the end of Weather._apply on non-surface maps: replaces the sky,
## sun, ambient, fog and precipitation for the biome. `v` is the blended
## weather look (fog_density, dust...), used for dust clouds / haze.
static func apply_env(w: Weather, _tod: Dictionary, v: Dictionary) -> void:
	if w.env == null or w.sun == null:
		return
	var node: Biome = null
	if w.has_meta("biome_node"):
		var n: Variant = w.get_meta("biome_node")
		if n is Biome and is_instance_valid(n):
			node = n
	var power := node.power if node != null else 1.0
	var flare := node.flare if node != null else 0.0
	var dust_bump := node.dust_bump if node != null else 0.0
	var env := w.env
	# No rain or snow in a cave or in vacuum, ever.
	if w.rain_particles:
		w.rain_particles.emitting = false
		w.rain_particles.amount_ratio = 0.0
	if w.splash_particles:
		w.splash_particles.emitting = false
	var dust := clampf(float(v.get("dust", 0.0)) + dust_bump, 0.0, 1.0)
	var vfx := Settings.vfx_scale()
	if w.dust_particles:
		w.dust_particles.amount_ratio = dust * vfx
		w.dust_particles.emitting = dust > 0.01
	if w.debris_particles:
		w.debris_particles.amount_ratio = dust * vfx * 0.6
		w.debris_particles.emitting = dust > 0.01
	match w.biome:
		UNDERGROUND:
			SurfaceMats.set_wetness(0.22)   # damp rock
			env.background_mode = Environment.BG_COLOR
			env.background_color = Color(0.02, 0.018, 0.016)
			env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
			env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			# Never full dark (Tyler): the floor of the ambient stays readable
			# even when the power drops.
			env.ambient_light_color = Color(0.62, 0.55, 0.47)
			env.ambient_light_energy = lerpf(0.42, 0.62, power)
			# The day/night sun never lights the cave: a fixed, shadowless
			# overhead fill stands in for the work-light wash.
			w.sun.basis = Basis.from_euler(Vector3(deg_to_rad(-78.0), deg_to_rad(30.0), 0.0))
			w.sun.light_color = Color(0.78, 0.8, 0.86)
			w.sun.light_energy = 0.32 * power
			w.sun.shadow_enabled = false
			var fd := float(v.get("fog_density", 0.003))
			env.fog_density = clampf(0.006 + fd * 0.5 + dust_bump * 0.02, 0.004, 0.04)
			env.fog_light_color = Color(0.16, 0.13, 0.1).lerp((v.get("fog_color", Color(0.5, 0.4, 0.3)) as Color) * 0.35, 0.5)
			env.fog_light_energy = 1.0
			env.fog_sky_affect = 1.0
			env.glow_intensity = 1.1
			env.glow_bloom = 0.1
			env.glow_hdr_threshold = 0.8
			env.tonemap_exposure = 1.12
		LUNAR:
			SurfaceMats.set_wetness(0.0)
			if not (env.sky != null and env.sky.sky_material is ShaderMaterial and (env.sky.sky_material as ShaderMaterial).has_meta("space_sky")):
				env.sky = space_sky(String(w.map_id))
			env.background_mode = Environment.BG_SKY
			var sm := env.sky.sky_material as ShaderMaterial
			sm.set_shader_parameter("flare", flare)
			sm.set_shader_parameter("exposure", 1.0 + flare * 0.4)
			env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.ambient_light_color = Color(0.45, 0.5, 0.62).lerp(Color(1.0, 0.95, 0.85), flare * 0.5)
			env.ambient_light_energy = 0.34 + flare * 0.5
			# Harsh, low, white sun that doesn't move (a lunar day is 15 Earth days).
			var sd := sun_dir(String(w.map_id))
			w.sun.basis = Basis.looking_at(-sd, Vector3.UP)
			w.sun.light_color = Color(1.0, 0.98, 0.94)
			w.sun.light_energy = 2.3 + flare * 1.6
			w.sun.shadow_enabled = true
			w.sun.shadow_opacity = 1.0
			# Vacuum: no aerial haze, only drifting dust.
			env.fog_density = 0.0008 + dust * 0.006
			env.fog_light_color = Color(0.3, 0.3, 0.32)
			env.fog_sky_affect = 0.0
			env.glow_intensity = 0.8 + flare * 0.8
			env.glow_bloom = 0.04 + flare * 0.2
			env.glow_hdr_threshold = 1.0 - flare * 0.25
			env.tonemap_exposure = 1.0 + flare * 0.55


static func sun_dir(map_id: String) -> Vector3:
	var a: Variant = settings(map_id).get("sun_dir", [0.55, 0.3, 0.78])
	return Vector3(float(a[0]), float(a[1]), float(a[2])).normalized()


static func earth_dir(map_id: String) -> Vector3:
	var a: Variant = settings(map_id).get("earth_dir", [-0.35, 0.42, -0.84])
	return Vector3(float(a[0]), float(a[1]), float(a[2])).normalized()


static func space_sky(map_id: String) -> Sky:
	var sky := Sky.new()
	var sh := Shader.new()
	sh.code = SPACE_SKY
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_meta("space_sky", true)
	m.set_shader_parameter("earth_dir", earth_dir(map_id))
	m.set_shader_parameter("sun_dir", sun_dir(map_id))
	sky.sky_material = m
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	return sky


# ======================================================== conditions node
var map_id: String = ""
var kind: String = SURFACE
var world: Node3D = null
var cond: Dictionary = {}
## 0..1 power of the work lights (power flicker).
var power: float = 1.0
## 0..1 solar flare glare.
var flare: float = 0.0
## Extra dust after a tremor, decays.
var dust_bump: float = 0.0
## Times each condition fired this run (tests, debrief).
var fired: Dictionary = {}
## Telegraphed impacts waiting to land: [{pos, t, radius, damage, cause, marker, body, from}].
var pending: Array = []
var _timers: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _flicker_left: float = 0.0
var _flicker_t: float = 0.0
var _flood_left: float = 0.0
var _flood_level: float = 0.0
var _flare_warn: float = -1.0
var _flare_left: float = 0.0
var _lowpass_idx: int = -1
var _marker_mat: StandardMaterial3D = null
var _rock_mat: StandardMaterial3D = null


## DeployWorld hook. Returns null on surface maps.
static func attach(w: Node3D) -> Biome:
	var mid := String(w.get("map_id")) if w.get("map_id") is String else ""
	if is_surface(mid):
		Robot.world_gravity = Robot.GRAVITY
		return null
	var b := Biome.new()
	b.name = "Biome"
	b.map_id = mid
	b.kind = id_of(mid)
	b.world = w
	w.add_child(b)
	return b


func _ready() -> void:
	cond = conditions(map_id)
	_rng.seed = hash("biome|%s|%d" % [map_id, Time.get_ticks_usec()])
	for k in cond:
		var c: Dictionary = cond[k]
		if c.has("interval"):
			var f: Array = c.get("first", c["interval"])
			_timers[k] = _rng.randf_range(float(f[0]), float(f[1]))
	# Low gravity for robots and for loose debris (rigid bodies use the
	# world's space gravity).
	Robot.world_gravity = gravity(map_id)
	var mult := Robot.world_gravity / Robot.GRAVITY
	if not is_equal_approx(mult, 1.0) and world != null and world.is_inside_tree():
		PhysicsServer3D.area_set_param(world.get_world_3d().space, PhysicsServer3D.AREA_PARAM_GRAVITY, 9.8 * mult)
	var wx: Variant = world.get("weather") if world else null
	if wx is Weather:
		(wx as Weather).set_meta("biome_node", self)
	if cond.has("vacuum"):
		_add_lowpass(float((cond["vacuum"] as Dictionary).get("lowpass_hz", 2600.0)))
	_spawn_perch_loot()
	var line := briefing_line(map_id)
	if line != "" and world and world.has_method("log_msg"):
		world.call("log_msg", line)


func _exit_tree() -> void:
	Robot.world_gravity = Robot.GRAVITY
	if world != null and world.is_inside_tree():
		PhysicsServer3D.area_set_param(world.get_world_3d().space, PhysicsServer3D.AREA_PARAM_GRAVITY, 9.8)
	_remove_lowpass()


func _info() -> Dictionary:
	var wi: Variant = world.get("world_info") if world else null
	return (wi as Dictionary).get("biome", {}) if wi is Dictionary else {}


## Loot on the high ground: a container on each ledge top (CaveFeatures
## "perches"), so climbing pays.
func _spawn_perch_loot() -> void:
	var perches: Array = _info().get("perches", [])
	if perches.is_empty() or not ResourceLoader.exists("res://scripts/loot/loot_container.gd"):
		return
	var lc: Script = load("res://scripts/loot/loot_container.gd")
	for p in perches:
		var node: Variant = lc.call("create", String(p.get("kind", "crate")), map_id, String(p.get("zone", "outer")), _rng.randi())
		if node is Node3D:
			world.add_child(node)
			(node as Node3D).global_position = p["pos"]


func _physics_process(delta: float) -> void:
	if world == null or bool(world.get("run_over")):
		return
	for k in _timers.keys():
		_timers[k] = float(_timers[k]) - delta
		if float(_timers[k]) <= 0.0:
			var iv: Array = (cond[k] as Dictionary)["interval"]
			_timers[k] = _rng.randf_range(float(iv[0]), float(iv[1]))
			fire(String(k))
	_tick_impacts(delta)
	_tick_flicker(delta)
	_tick_flood(delta)
	_tick_flare(delta)
	dust_bump = move_toward(dust_bump, 0.0, delta * 0.08)


## Fire a condition now ("tremor", "flicker", "flood", "meteors", "flare").
func fire(id: String) -> void:
	if not cond.has(id):
		return
	fired[id] = int(fired.get(id, 0)) + 1
	var c: Dictionary = cond[id]
	match id:
		"tremor":
			_say("TREMOR - ROCKFALL", "Tremor! Rock is coming down from the roof. Watch for the red markers.")
			_shake(float(c.get("trauma", 0.35)))
			dust_bump = 1.0
			var n := _rng.randi_range(int(c["rocks"][0]), int(c["rocks"][1]))
			for i in n:
				_telegraph(_near_player(float(c.get("spread", 30.0)), i == 0, float(c.get("radius", 4.0)) * float(c.get("aim_reach", 0.0))), float(c.get("warn", 2.2)) + float(i) * 0.25,
					float(c.get("radius", 4.0)), float(c.get("damage", 40.0)), "Rockfall", "rock")
		"flicker":
			_say("", "Power fluctuation in the galleries. Lights unstable.")
			_flicker_left = float(c.get("seconds", 3.5))
		"flood":
			_say("SUMP FLOODING", "The pumps are failing: the flood pools are rising. Standing water cools your bot.")
			_flood_left = float(c.get("seconds", 45.0))
		"meteors":
			_say("METEOR SHOWER", "Meteor shower inbound. Get clear of the glowing impact markers.")
			var n := _rng.randi_range(int(c["count"][0]), int(c["count"][1]))
			for i in n:
				_telegraph(_near_player(float(c.get("spread", 55.0)), i == 0, float(c.get("radius", 5.0)) * float(c.get("aim_reach", 0.0))), float(c.get("warn", 3.0)) + float(i) * float(c.get("stagger", 1.1)),
					float(c.get("radius", 5.0)), float(c.get("damage", 65.0)), "Meteor strike", "meteor")
		"flare":
			_say("SOLAR FLARE WARNING", "Solar flare in %d seconds. Get under a hull or into a dome." % int(c.get("warn", 6.0)))
			_flare_warn = float(c.get("warn", 6.0))


func _say(banner: String, line: String) -> void:
	if world == null:
		return
	if banner != "" and world.has_method("_banner"):
		world.call("_banner", banner, 3.0, 1)
	if world.has_method("log_msg"):
		world.call("log_msg", line)


func _player() -> Node3D:
	var p: Variant = world.get("player") if world else null
	return p if p is Node3D and is_instance_valid(p) else null


func _shake(trauma: float) -> void:
	var p := _player()
	if p == null:
		return
	var cam: Variant = p.get("pilot_cam")
	if cam is Node and is_instance_valid(cam) and (cam as Node).has_method("add_trauma"):
		(cam as Node).call("add_trauma", trauma)


## A ground point near the player, kept on walkable ground. The first one lands
## close so a shower is felt: with aim_reach > 0 it lands within that many metres
## of where the pilot stands (a hit if they ignore the marker for the whole
## warning), otherwise 3 to 9 m away.
func _near_player(spread: float, close: bool, aim_reach: float = 0.0) -> Vector3:
	var p := _player()
	var c := p.global_position if p else Vector3.ZERO
	var wi: Variant = world.get("world_info")
	for attempt in 12:
		var a := _rng.randf() * TAU
		var d := (_rng.randf_range(0.0, aim_reach) if aim_reach > 0.0 else _rng.randf_range(3.0, 9.0)) if close else sqrt(_rng.randf()) * spread
		var q := Vector3(c.x + cos(a) * d, 0.0, c.z + sin(a) * d)
		if not (wi is Dictionary) or WorldGen.is_walkable(wi, q, 0.5):
			return q
	return Vector3(c.x, 0.0, c.z)


func _ground_y(p: Vector3) -> float:
	if not is_inside_tree():
		return 0.0
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 30.0, p + Vector3.DOWN * 5.0, 1)
	var hit: Dictionary = space.intersect_ray(q)
	return float((hit["position"] as Vector3).y) if not hit.is_empty() else 0.0


## Show a pulsing marker at pos; after warn seconds the rock / meteor lands.
func _telegraph(pos: Vector3, warn: float, radius: float, damage: float, cause: String, look: String) -> void:
	pos.y = _ground_y(pos)
	if _marker_mat == null:
		_marker_mat = StandardMaterial3D.new()
		_marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_marker_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_marker_mat.albedo_color = Color(1.0, 0.2, 0.1, 0.45)
		_marker_mat.emission_enabled = true
		_marker_mat.emission = Color(1.0, 0.25, 0.1)
		_marker_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_rock_mat = StandardMaterial3D.new()
		_rock_mat.albedo_color = Color(0.3, 0.27, 0.24)
		_rock_mat.roughness = 0.95
	var marker := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = radius
	disc.bottom_radius = radius
	disc.height = 0.04
	disc.radial_segments = 20
	marker.mesh = disc
	marker.material_override = _marker_mat
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(marker)
	marker.global_position = pos + Vector3(0, 0.06, 0)
	marker.scale = Vector3(0.2, 1, 0.2)
	var body := MeshInstance3D.new()
	if look == "meteor":
		var sm := SphereMesh.new()
		sm.radius = 0.9
		sm.height = 1.8
		sm.radial_segments = 8
		sm.rings = 4
		body.mesh = sm
		var mm := StandardMaterial3D.new()
		mm.albedo_color = Color(0.25, 0.2, 0.18)
		mm.emission_enabled = true
		mm.emission = Color(1.0, 0.55, 0.2)
		mm.emission_energy_multiplier = 3.0
		body.material_override = mm
	else:
		var bm := BoxMesh.new()
		bm.size = Vector3(1.6, 1.2, 1.4) * _rng.randf_range(0.8, 1.3)
		body.mesh = bm
		body.material_override = _rock_mat
	body.visible = false
	world.add_child(body)
	var from := pos + (Vector3(_rng.randf_range(-30, 30), 120.0, _rng.randf_range(-30, 30)) if look == "meteor" else Vector3(0, 26.0, 0))
	pending.append({"pos": pos, "t": warn, "warn": warn, "radius": radius, "damage": damage, "cause": cause,
		"marker": marker, "body": body, "from": from, "look": look})


func _tick_impacts(delta: float) -> void:
	var i := 0
	while i < pending.size():
		var e: Dictionary = pending[i]
		e["t"] = float(e["t"]) - delta
		var t := float(e["t"])
		var warn := maxf(float(e["warn"]), 0.01)
		var marker: MeshInstance3D = e["marker"]
		var body: MeshInstance3D = e["body"]
		if is_instance_valid(marker):
			var k := clampf(1.0 - t / warn, 0.0, 1.0)
			var pulse := 0.85 + 0.15 * sin(float(Time.get_ticks_msec()) * 0.02)
			marker.scale = Vector3.ONE * lerpf(0.2, 1.0, k) * pulse
			marker.scale.y = 1.0
		# the falling body shows for the last 0.7 s
		if is_instance_valid(body):
			var fall := 0.7
			if t < fall:
				body.visible = true
				body.global_position = (e["pos"] as Vector3).lerp(e["from"], clampf(t / fall, 0.0, 1.0))
				body.rotation += Vector3(3.0, 2.0, 1.0) * delta
		if t <= 0.0:
			_land(e)
			pending.remove_at(i)
			continue
		i += 1


func _land(e: Dictionary) -> void:
	var pos: Vector3 = e["pos"]
	var radius := float(e["radius"])
	var dmg := float(e["damage"])
	for r in get_tree().get_nodes_in_group("robots"):
		var robot := r as Robot
		if robot == null or robot.dead:
			continue
		var d := Vector2(robot.global_position.x - pos.x, robot.global_position.z - pos.z).length()
		if d < radius:
			if robot == _player():
				robot.set_meta(RunEndScreen.CAUSE_META, String(e["cause"]))
			robot.take_hit("chassis", dmg * (1.0 - d / radius * 0.5), "kinetic", null)
	var p := _player()
	if p and p.global_position.distance_to(pos) < 30.0:
		_shake(0.22 if String(e["look"]) == "meteor" else 0.12)
	if is_instance_valid(e["marker"]):
		(e["marker"] as Node).queue_free()
	var body: Variant = e["body"]
	if is_instance_valid(body):
		var b := body as MeshInstance3D
		b.global_position = pos + Vector3(0, 0.4, 0)
		# the rock or meteor stays a moment, then is cleared
		get_tree().create_timer(6.0).timeout.connect(func() -> void:
			if is_instance_valid(b):
				b.queue_free())
	var sk := get_node_or_null("/root/SoundKit")
	if sk and sk.has_method("thunder"):
		sk.call("thunder", pos)


func _tick_flicker(delta: float) -> void:
	if _flicker_left > 0.0:
		_flicker_left -= delta
		_flicker_t -= delta
		if _flicker_t <= 0.0:
			_flicker_t = _rng.randf_range(0.05, 0.16)
			var low := float((cond.get("flicker", {}) as Dictionary).get("low", 0.15))
			power = _rng.randf_range(low, 1.0) if _rng.randf() < 0.7 else low
		if _flicker_left <= 0.0:
			power = 1.0
		_apply_power()


func _apply_power() -> void:
	var a11y_floor := 0.6 if A11y.steady() else 0.0   # Reduce flashing: gentler dips
	var pw := maxf(power, a11y_floor)
	for l in _info().get("lights", []):
		if is_instance_valid(l):
			(l as OmniLight3D).light_energy = float((l as Node).get_meta("base_energy", 1.0)) * pw
	for m in _info().get("light_mats", []):
		if m is StandardMaterial3D:
			(m as StandardMaterial3D).emission_energy_multiplier = float((m as Material).get_meta("base_energy", 2.0)) * lerpf(0.25, 1.0, pw)


func _tick_flood(delta: float) -> void:
	var c: Dictionary = cond.get("flood", {})
	if c.is_empty():
		return
	var target := float(c.get("rise", 0.45)) if _flood_left > 0.0 else 0.0
	if _flood_left > 0.0:
		_flood_left -= delta
		if _flood_left <= 0.0:
			_say("", "The pumps caught up. The flood pools are draining.")
	if is_equal_approx(_flood_level, target) and target <= 0.0:
		return
	_flood_level = move_toward(_flood_level, target, delta * 0.06)
	var pools: Array = _info().get("flood", [])
	for f in pools:
		var mi: Variant = f.get("mesh")
		if is_instance_valid(mi):
			(mi as Node3D).position.y = _flood_level
			(mi as Node3D).scale = Vector3.ONE * (1.0 + _flood_level * 0.9)
			(mi as Node3D).scale.y = 1.0
	if _flood_level > 0.05:
		var cool := float(c.get("cool_per_second", 8.0)) * delta
		for r in get_tree().get_nodes_in_group("robots"):
			var robot := r as Robot
			if robot == null or robot.dead:
				continue
			for f in pools:
				var fp: Vector3 = f["pos"]
				if Vector2(robot.global_position.x - fp.x, robot.global_position.z - fp.z).length() < float(f["radius"]) * (1.0 + _flood_level * 0.9):
					robot.heat = maxf(0.0, robot.heat - cool)
					break


## True when pos is under cover from a flare: inside a building footprint, a
## hull or a dome.
func sheltered(pos: Vector3) -> bool:
	for s in _info().get("shelters", []):
		var sp: Vector3 = s["pos"]
		if s.has("half"):
			var local := Basis(Vector3.UP, float(s.get("rot", 0.0))).inverse() * (pos - sp)
			var h: Vector2 = s["half"]
			if absf(local.x) <= h.x and absf(local.z) <= h.y:
				return true
		elif Vector2(pos.x - sp.x, pos.z - sp.z).length() < float(s.get("radius", 0.0)):
			return true
	var wi: Variant = world.get("world_info") if world else null
	if wi is Dictionary:
		for b in (wi as Dictionary).get("buildings", []):
			var c: Vector3 = b["center"]
			var sz: Vector3 = b["size"]
			var local := Basis(Vector3.UP, float(b.get("rot", 0.0))).inverse() * (pos - c)
			if absf(local.x) <= sz.x * 0.5 and absf(local.z) <= sz.z * 0.5:
				return true
	return false


func _tick_flare(delta: float) -> void:
	var c: Dictionary = cond.get("flare", {})
	if c.is_empty():
		return
	if _flare_warn > 0.0:
		_flare_warn -= delta
		if _flare_warn <= 0.0:
			_flare_left = float(c.get("seconds", 8.0))
			_say("SOLAR FLARE", "Solar flare! Bots in the open are heating up.")
	var target := 0.0
	if _flare_left > 0.0:
		_flare_left -= delta
		target = 1.0 if not A11y.steady() else 0.5
		var hps := float(c.get("heat_per_second", 20.0)) * delta
		var floor_h := float(c.get("heat_floor", 45.0))   # like the slag canals: can't cool below this in the open
		for r in get_tree().get_nodes_in_group("robots"):
			var robot := r as Robot
			if robot == null or robot.dead or sheltered(robot.global_position):
				continue
			robot.add_heat(maxf(hps, floor_h - robot.heat) if robot.heat < floor_h else hps)
	flare = move_toward(flare, target, delta * (2.5 if target > flare else 0.6))


## True while a flare is burning (tests).
func flare_active() -> bool:
	return _flare_left > 0.0


func flood_level() -> float:
	return _flood_level


# -------------------------------------------------------- quiet of vacuum
func _add_lowpass(hz: float) -> void:
	var bus := AudioServer.get_bus_index("SFX")
	if bus < 0:
		return
	var lp := AudioEffectLowPassFilter.new()
	lp.cutoff_hz = hz
	lp.resonance = 0.4
	lp.resource_name = "BiomeVacuum"
	AudioServer.add_bus_effect(bus, lp)
	_lowpass_idx = AudioServer.get_bus_effect_count(bus) - 1


func _remove_lowpass() -> void:
	if _lowpass_idx < 0:
		return
	var bus := AudioServer.get_bus_index("SFX")
	if bus >= 0:
		for i in range(AudioServer.get_bus_effect_count(bus) - 1, -1, -1):
			var fx := AudioServer.get_bus_effect(bus, i)
			if fx and fx.resource_name == "BiomeVacuum":
				AudioServer.remove_bus_effect(bus, i)
	_lowpass_idx = -1


## True while the vacuum low-pass sits on the SFX bus (tests).
func muffled() -> bool:
	return _lowpass_idx >= 0
