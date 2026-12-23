extends Node
## No external GLBs required. Exercise the frozen review stage interface.
const Study := preload("res://tests/visual/field_lighting.gd")
var checks := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
	print("  PASS  " if ok else "  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var sky := NightSky.make()
	check(sky.process_mode == Sky.PROCESS_MODE_REALTIME and sky.radiance_size == Sky.RADIANCE_SIZE_256,
		"the twinkling hub sky requests the size supported in real time")
	var study := Study.new()
	var empty := Node3D.new()
	check(study.attach(empty, "unknown") == ERR_INVALID_PARAMETER, "unknown site rejected")
	check(study.attach(empty, "hub") == ERR_INVALID_DATA, "missing world rejected")
	empty.free()
	for preset in 4:
		Settings.apply_preset(preset, false)
		for site in ["rustfield", "hub"]:
			_check_site(site, preset)
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _check_site(site: String, preset: int) -> void:
	var stage := Node3D.new()
	add_child(stage)
	var port := site == "rustfield"
	var tag := site + " " + PostFX.quality() + " "
	var world := WorldEnvironment.new()
	var base := Environment.new()
	PostFX.apply(base, "outdoor" if port else "night_city")
	base.ambient_light_energy = 0.4 if port else 1.1
	base.glow_intensity = 0.9
	base.fog_enabled = true
	world.environment = base
	stage.add_child(world)
	var assets := Node3D.new()
	assets.name = "ReviewAssets" if port else "RelayStation"
	stage.add_child(assets)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.visible = port
	sun.light_energy = 1.5
	stage.add_child(sun)
	var tasks := Node3D.new()
	tasks.name = "TaskLighting"
	assets.add_child(tasks)
	var spot := SpotLight3D.new()
	spot.light_energy = 5.6
	tasks.add_child(spot)
	var spill := OmniLight3D.new()
	spill.light_color = Color("8ad8ff")
	tasks.add_child(spill)
	var source := StandardMaterial3D.new()
	var image := Image.create(4, 4, true, Image.FORMAT_RGBA8)
	source.albedo_texture = ImageTexture.create_from_image(image)
	source.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	source.emission_enabled = true
	source.emission_energy_multiplier = 2.8
	var first := MeshInstance3D.new()
	first.mesh = BoxMesh.new()
	first.mesh.surface_set_material(0, source)
	assets.add_child(first)
	var second := MeshInstance3D.new()
	second.mesh = first.mesh
	second.set_surface_override_material(0, source)
	assets.add_child(second)
	var nearest := source.duplicate() as StandardMaterial3D
	nearest.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	var decal := MeshInstance3D.new()
	decal.mesh = first.mesh
	decal.set_surface_override_material(0, nearest)
	assets.add_child(decal)
	var study := Study.new()
	check(study.attach(stage, site) == OK and world.environment == base, tag + "attachment leaves the scene untouched")
	study.set_enabled(true)
	var current := world.environment
	check(current != base and current.ssao_enabled == (preset > 0)
		and current.ssr_enabled == (preset >= 2) and current.ssil_enabled == (preset == 3)
		and current.volumetric_fog_enabled == (preset == 3 and port), tag + "inherits the post-processing budget")
	check((current.ssao_radius < base.ssao_radius) == (preset > 0), tag + "tighter contacts only when AO is enabled")
	check(sun.visible == port and not spot.shadow_enabled, tag + "no new shadow caster or indoor moon")
	if port:
		check(sun.light_energy < 1.5 and current.ambient_light_energy > base.ambient_light_energy
			and current.fog_depth_begin >= 8.0 and current.fog_mode == Environment.FOG_MODE_DEPTH,
			tag + "cooler shadow fill and depth haze")
	else:
		check(current.glow_intensity < base.glow_intensity and spill.light_energy > 1.0
			and spot.light_energy < 5.6, tag + "controlled glare with cool rack spill")
		check((spot.light_size > 0) == (preset == 3), tag + "area shadow reserved for Ultra")
	var filtered := first.get_active_material(0) as BaseMaterial3D
	check((filtered.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC) == (preset >= 2)
		and filtered == second.get_active_material(0), tag + "high tiers reuse one filtered material")
	check(filtered.albedo_texture == source.albedo_texture and is_equal_approx(filtered.emission_energy_multiplier, 2.8)
		and source.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		and decal.get_active_material(0) == nearest, tag + "authored maps, sampling and emission preserved")
	study.set_enabled(true)
	check(current == world.environment and first.get_active_material(0) == filtered, tag + "second enable is idempotent")
	study.set_enabled(false)
	check(world.environment == base and is_equal_approx(sun.light_energy, 1.5)
		and is_equal_approx(spot.light_energy, 5.6) and is_equal_approx(spill.light_energy, 1.0)
		and is_zero_approx(spot.light_size), tag + "baseline lights and world restored")
	check(first.get_surface_override_material(0) == null and second.get_surface_override_material(0) == source,
		tag + "original per-surface overrides restored")
	study.set_enabled(true)
	check(study.attach(stage, site) == OK and world.environment == base
		and first.get_surface_override_material(0) == null, tag + "reattaching restores the previous stage")
	if port:
		for title in ["ServiceYard", "PumpHouse"]:
			assets.name = title
			study.set_enabled(true)
			check((first.get_active_material(0) != source) == (preset >= 2), tag + title + " filtering")
			study.set_enabled(false)
	stage.free()
