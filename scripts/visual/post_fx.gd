class_name PostFX
extends RefCounted
## One place for post-processing and the graphics quality level, so the
## hub, garage, deployment and arena all get the same look and a single
## switch can turn the expensive parts off on weak PCs.
##
## Quality is "low", "medium" or "high" (default high). It is read from
## user://graphics.cfg ([graphics] quality="medium") or the command line
## (--gfx=low after `--`), and can be set at runtime with set_quality().
##
##   apply(env, preset)   preset: "outdoor" | "night_city" | "interior"

const QUALITIES: Array[String] = ["low", "medium", "high"]
const CFG_PATH := "user://graphics.cfg"

static var _quality: String = ""


static func quality() -> String:
	if _quality == "":
		_quality = "high"
		var cf := ConfigFile.new()
		if cf.load(CFG_PATH) == OK:
			var q := String(cf.get_value("graphics", "quality", "high"))
			if q in QUALITIES:
				_quality = q
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--gfx="):
				var q2 := a.trim_prefix("--gfx=")
				if q2 in QUALITIES:
					_quality = q2
	return _quality


## Takes effect for environments and materials built after the call
## (the next scene load); scenes already on screen keep their settings.
static func set_quality(q: String, save: bool = true) -> void:
	if not q in QUALITIES:
		return
	_quality = q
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
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	# Ambient occlusion: grounds robots, props and building corners.
	env.ssao_enabled = q != "low"
	env.ssao_radius = 1.2 if preset != "interior" else 0.8
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	env.ssao_detail = 0.6
	env.ssao_horizon = 0.06
	env.ssao_light_affect = 0.15
	# Indirect bounce light is expensive; only on high.
	env.ssil_enabled = q == "high" and preset != "outdoor"
	env.ssil_radius = 4.0
	env.ssil_intensity = 0.8
	# Screen-space reflections: wet streets (rain) and the hub's glossy
	# plaza. High quality only.
	env.ssr_enabled = q == "high"
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 2.0
	env.glow_enabled = true
	env.glow_normalized = false
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT if preset == "outdoor" else Environment.GLOW_BLEND_MODE_SCREEN
	env.set_glow_level(1, 0.0)
	env.set_glow_level(2, 1.0)
	env.set_glow_level(3, 0.7)
	env.set_glow_level(4, 0.6 if q != "low" else 0.0)
	env.set_glow_level(5, 0.4 if q == "high" else 0.0)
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
		_:
			env.adjustment_contrast = 1.06
			env.adjustment_saturation = 1.08


## Sun shadow settings by quality (deployment sun, hub moon).
static func tune_sun(sun: DirectionalLight3D, max_distance: float = 140.0) -> void:
	var q := quality()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if q != "low" else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = max_distance if q != "low" else max_distance * 0.6
	sun.shadow_blur = 1.5
	sun.light_angular_distance = 0.5 if q == "high" else 0.0
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.2
