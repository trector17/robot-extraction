extends RefCounted
## Reversible lighting study for the frozen port and Pilot Bay reviews.
## Attach after building the site. Keep this instance to restore the baseline.

var _stage: Node3D
var _site: String
var _world: WorldEnvironment
var _base: Environment
var _lights: Dictionary = {}
var _surfaces: Array = []


func attach(root_stage: Node3D, site: String) -> Error:
	set_enabled(false)
	_stage = null
	if not is_instance_valid(root_stage) or site not in ["rustfield", "hub"]:
		return ERR_INVALID_PARAMETER
	var worlds := root_stage.find_children("*", "WorldEnvironment", true, false)
	if worlds.size() != 1 or not worlds[0].environment:
		return ERR_INVALID_DATA
	_stage = root_stage
	_site = site
	_world = worlds[0]
	return OK


func set_enabled(enabled: bool) -> void:
	if not enabled:
		if _base and is_instance_valid(_world):
			_world.environment = _base
		_base = null
		for lamp in _lights:
			if is_instance_valid(lamp):
				for prop in _lights[lamp]:
					lamp.set(prop, _lights[lamp][prop])
		_lights.clear()
		for entry in _surfaces:
			if is_instance_valid(entry[0]):
				entry[0].set_surface_override_material(entry[1], entry[2])
		_surfaces.clear()
		return
	if _base or not is_instance_valid(_stage) or not is_instance_valid(_world):
		return
	_base = _world.environment
	var env := _base.duplicate() as Environment
	var tier := PostFX.quality()
	var high := tier in ["high", "ultra"]
	# Leave AO, SSR, SSIL and volumetric fog switches to the active preset.
	# A shorter radius confines contact shading to boots, tyres and seams.
	if env.ssao_enabled:
		env.ssao_radius = 0.55 if _site == "rustfield" else 0.32
		env.ssao_intensity = 2.35
		env.ssao_power = 1.35
		env.ssao_detail = 0.76
		env.ssao_light_affect = 0.32
	env.adjustment_contrast = 1.0
	env.adjustment_saturation = 1.04
	if _site == "rustfield":
		_port(env, high)
	else:
		_bay(env, high, tier == "ultra")
	_world.environment = env
	if high:
		_filter_assets("ReviewAssets" if _site == "rustfield" else "RelayStation")


func _tune(lamp: Light3D, changes: Dictionary) -> void:
	var original := {}
	for prop in changes:
		original[prop] = lamp.get(prop)
		lamp.set(prop, changes[prop])
	_lights[lamp] = original


func _port(env: Environment, high: bool) -> void:
	# Keep the hour's sky and sun direction. Let cooler skylight reach the
	# shaded side of the steel, then introduce haze beyond the loading apron.
	env.ambient_light_color = env.ambient_light_color.lerp(Color("a7c1e0"), 0.7)
	env.ambient_light_energy *= 1.6
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 8.0
	env.fog_depth_end = 156.0
	env.fog_depth_curve = 1.15
	env.fog_density = 0.42
	env.fog_light_color = env.fog_light_color.lerp(Color("a8c1d3"), 0.52)
	env.fog_sun_scatter = 0.16
	env.fog_sky_affect = 0.14
	var sun := _stage.find_child("Sun", true, false) as DirectionalLight3D
	if sun:
		_tune(sun, {"light_energy": sun.light_energy * 0.88, "light_specular": 0.38,
			"shadow_opacity": sun.shadow_opacity * 0.93, "shadow_blur": 2.2 if high else sun.shadow_blur})


func _bay(env: Environment, high: bool, ultra: bool) -> void:
	# Keep the moon off and reuse the task lamps. Cap broad bloom so the
	# inspection lamp doesn't cover nearby labels or the technician's visor.
	env.ambient_light_color = Color("8f9bb8")
	env.ambient_light_energy = 1.4
	env.tonemap_exposure = 1.2
	env.glow_bloom = 0.055
	env.glow_intensity = 0.64
	env.glow_hdr_threshold = 1.08
	env.glow_hdr_luminance_cap = 6.0
	var lights := _stage.find_child("TaskLighting", true, false)
	if not lights:
		return
	for lamp: Light3D in lights.find_children("*", "Light3D", true, false):
		if lamp is SpotLight3D:
			_tune(lamp, {"light_energy": lamp.light_energy * 0.88, "light_color": Color("ffd6a4"),
				"light_specular": 0.11, "light_size": 0.09 if ultra else lamp.light_size,
				"shadow_blur": 1.8 if high else lamp.shadow_blur})
		elif lamp is OmniLight3D:
			var cool := lamp.light_color.b > lamp.light_color.r
			_tune(lamp, {"light_energy": lamp.light_energy * (1.16 if cool else 0.76),
				"light_specular": lamp.light_specular * 0.66})


## Per-instance overrides leave the imported resources and texture pool intact.
func _filter_assets(root_name: String) -> void:
	var assets := _stage.find_child(root_name, true, false)
	if not assets and root_name == "ReviewAssets":
		assets = _stage.find_child("ServiceYard", true, false)
		if not assets:
			assets = _stage.find_child("PumpHouse", true, false)
	if not assets:
		return
	var replacements := {}
	for part: MeshInstance3D in assets.find_children("*", "MeshInstance3D", true, false):
		if not part.mesh or part.material_override:
			continue
		for i in part.mesh.get_surface_count():
			var source := part.get_active_material(i) as BaseMaterial3D
			if not source or not source.albedo_texture or source.texture_filter != BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS:
				continue
			if not replacements.has(source):
				var copy := source.duplicate() as BaseMaterial3D
				copy.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				replacements[source] = copy
			_surfaces.append([part, i, part.get_surface_override_material(i)])
			part.set_surface_override_material(i, replacements[source])
