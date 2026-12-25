class_name PostFX
extends RefCounted
## One place for post-processing and the graphics quality level, so the
## hub, garage, deployment and arena all get the same look and a single
## switch can turn the expensive parts off on weak PCs.
##
## Quality is "low", "medium", "high" or "ultra" (new players start on
## medium; the quality governor only ever lowers it, see QualityGovernor).
## Cost ladder: medium = AO + glow; high adds reflections (SSR), 4 shadow
## splits and the 5th glow level; ultra adds the screen-space bounce light
## (SSIL), outdoor volumetric fog and soft sun shadows. Since C51 it is the
## "PostFX quality" option of Settings (pause menu > Settings > Graphics),
## which also migrates the old user://graphics.cfg ([graphics]
## quality="medium") once and honours --gfx=low after `--` for the session.
## Without the Settings autoload (bare tool scripts) the old file / flag are
## still read directly. set_quality() and the menu apply it live: SSAO, SSIL,
## SSR (high and up), volumetric fog (ultra, outdoor) and sun shadow
## splits on screen update at once; detail textures and
## the glow shape follow on the next scene load.
##
##   apply(env, preset)   preset: "outdoor" | "night_city" | "interior"

const QUALITIES: Array[String] = ["low", "medium", "high", "ultra"]
const CFG_PATH := "user://graphics.cfg"

## How much of a sun's shadow distance each quality keeps.
const SHADOW_REACH := {"low": 0.55, "medium": 0.75, "high": 1.0, "ultra": 1.0}

static var _quality: String = ""


static func quality() -> String:
	var s := _settings()
	if s:
		return String(s.call("postfx_quality"))
	if _quality == "":
		_quality = "medium"
		var cf := ConfigFile.new()
		if cf.load(CFG_PATH) == OK:
			var q := String(cf.get_value("graphics", "quality", "medium"))
			if q in QUALITIES:
				_quality = q
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--gfx="):
				var q2 := a.trim_prefix("--gfx=")
				if q2 in QUALITIES:
					_quality = q2
	return _quality


static func _settings() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	var s := tree.root.get_node_or_null("Settings")
	return s if s and s.has_method("postfx_quality") else null


## Sets the quality (through Settings when it is loaded, so it is saved with
## the other options and the menu shows it).
static func set_quality(q: String, save: bool = true) -> void:
	if not q in QUALITIES:
		return
	_quality = q
	var s := _settings()
	if s:
		s.call("set_value", "postfx", QUALITIES.find(q), save)
		return
	if save:
		var cf := ConfigFile.new()
		cf.load(CFG_PATH)
		cf.set_value("graphics", "quality", q)
		cf.save(CFG_PATH)


static func detail_textures() -> bool:
	return quality() != "low"


## Shared post stack. Callers keep their own fog, sky and ambient colours;
## this sets tonemapping, ambient occlusion, glow shape and grading.
static func apply(env: Environment, preset: String = "outdoor") -> void:
	SurfaceMats.watch(Engine.get_main_loop() as SceneTree)   # material families for every scene
	var q := quality()
	env.set_meta("_postfx_preset", preset)
	# ACES: punchier contrast and richer colour than Filmic, with a soft
	# highlight roll-off so bright metal glints and emissives still bloom.
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.tonemap_exposure = 1.0
	_apply_quality(env, preset, q)
	# Ambient occlusion: grounds robots, props and building corners.
	env.ssao_radius = 1.2 if preset != "interior" else 0.8
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	env.ssao_detail = 0.6
	env.ssao_horizon = 0.06
	env.ssao_light_affect = 0.15
	# Indirect bounce light is expensive; only on ultra.
	env.ssil_radius = 4.0
	env.ssil_intensity = 0.8
	# Screen-space reflections: wet streets (rain) and the hub's glossy
	# plaza. High and ultra (see _apply_quality); medium leans on the baked
	# reflection probes and the sky instead.
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.3
	# Volumetric fog (ultra, outdoors): light shafts from the sun through the
	# haze. Kept thin; the scene's own distance fog still does the depth.
	env.volumetric_fog_density = 0.004
	env.volumetric_fog_albedo = Color(0.86, 0.82, 0.76)
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_length = 72.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_ambient_inject = 0.15
	env.volumetric_fog_sky_affect = 0.0
	env.glow_enabled = true
	env.glow_normalized = false
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT if preset == "outdoor" else Environment.GLOW_BLEND_MODE_SCREEN
	env.set_glow_level(1, 0.0)
	env.set_glow_level(2, 1.0)
	env.set_glow_level(3, 0.7)
	env.set_glow_level(4, 0.6 if q != "low" else 0.0)
	env.adjustment_enabled = true
	match preset:
		"night_city":
			env.adjustment_contrast = 1.08
			env.adjustment_saturation = 1.12
			env.glow_intensity = 0.9
			env.glow_bloom = 0.06
			env.glow_hdr_threshold = 0.9
		"interior":
			env.adjustment_contrast = 1.05
			env.adjustment_saturation = 1.05
			env.glow_intensity = 0.7
			env.glow_bloom = 0.03
			env.glow_hdr_threshold = 1.0
		_:
			env.adjustment_contrast = 1.06
			env.adjustment_saturation = 1.08


## Sun shadow settings by quality (deployment sun, hub moon).
static func tune_sun(sun: DirectionalLight3D, max_distance: float = 140.0) -> void:
	sun.shadow_enabled = true
	sun.set_meta("_postfx_sun", max_distance)
	_tune_sun_quality(sun, max_distance, quality())
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.2


## The quality-dependent switches of the post stack (the expensive ones).
static func _apply_quality(env: Environment, preset: String, q: String) -> void:
	var top := q == "high" or q == "ultra"
	env.ssao_enabled = q != "low"
	env.ssil_enabled = q == "ultra"
	# Reflections on metal, wet streets and glossy floors: high and up.
	env.ssr_enabled = top
	env.ssr_max_steps = 64 if q == "ultra" else 48
	env.volumetric_fog_enabled = q == "ultra" and preset == "outdoor"
	env.set_glow_level(5, 0.4 if top else 0.0)


static func _tune_sun_quality(sun: DirectionalLight3D, max_distance: float, q: String) -> void:
	var top := q == "high" or q == "ultra"
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if top else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	# Hide jumps in shadow detail as the camera crosses cascade boundaries.
	sun.directional_shadow_blend_splits = q == "ultra"
	sun.directional_shadow_max_distance = max_distance * SHADOW_REACH.get(q, 1.0)
	sun.light_angular_distance = 0.5 if q == "ultra" else 0.0
	sun.shadow_blur = 1.5 if top else 1.0


## Re-applies the current quality to every environment and sun under `root`
## that went through apply() / tune_sun(). Settings calls this when the
## PostFX quality option changes, so the change shows without a reload.
static func refresh(root: Node) -> void:
	if root == null:
		return
	SurfaceMats.refresh_quality()
	var q := quality()
	for n in root.find_children("*", "WorldEnvironment", true, false):
		var env := (n as WorldEnvironment).environment
		if env and env.has_meta("_postfx_preset"):
			_apply_quality(env, String(env.get_meta("_postfx_preset")), q)
	for n in root.find_children("*", "DirectionalLight3D", true, false):
		if n.has_meta("_postfx_sun"):
			_tune_sun_quality(n as DirectionalLight3D, float(n.get_meta("_postfx_sun")), q)
