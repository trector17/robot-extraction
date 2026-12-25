extends RefCounted
## Review-only studio. Set dressing and light directions rotate with the camera,
## so comparisons across views keep the same warm key and cool edge separation.

const SWEEP := preload("res://tests/visual/review_sweep.gdshader")
const COLORS := {
	"neutral": [Color("fff2d8"), Color("586b82"), Color("282e36")],
	"yard": [Color("ffcb93"), Color("788993"), Color("433e38")],
	"hub": [Color("ffd7a1"), Color("365065"), Color("243643")],
}


static func build(parent: Node3D, studio: String, bounds: AABB, angle: float) -> Node3D:
	var span := bounds.size[bounds.size.max_axis_index()]
	var rig := Node3D.new()
	rig.name = "Studio"
	parent.add_child(rig)
	rig.global_position = Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
	rig.rotation.y = angle
	var env := Environment.new()
	var mode := "outdoor" if studio == "yard" else ("night_city" if studio == "hub" else "interior")
	PostFX.apply(env, mode)
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("546884")
	sky.sky_horizon_color = Color("b6cedc")
	sky.ground_horizon_color = Color("997c60")
	sky.ground_bottom_color = Color("252a31")
	sky.sun_angle_max = 0.0
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("abbdd6")
	env.ambient_light_sky_contribution = 0.25
	env.ambient_light_energy = 0.55 if studio == "neutral" else 0.48
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ssao_radius = clampf(0.15 * span, 0.025, 2.0)
	env.ssao_intensity = 2.4
	env.ssao_light_affect = 0.65
	env.glow_intensity = 0.28
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.5
	if env.volumetric_fog_enabled:
		env.volumetric_fog_density = 0.02 / span
		env.volumetric_fog_length = 7.0 * span
	var world := WorldEnvironment.new()
	world.environment = env
	rig.add_child(world)
	var key := _light(rig, Vector3(-1.0, 1.45, 0.95), COLORS[studio][0], 1.7 if studio != "yard" else 1.95)
	key.light_specular = 0.24
	PostFX.tune_sun(key, span * 6.0)
	if PostFX.quality() == "ultra":
		key.light_angular_distance = 2.0
	_light(rig, Vector3(1, 0.32, 0.8), Color("a3d3ff"), 0.68 if studio != "hub" else 0.92)
	var rim := _light(rig, Vector3(0.55, 0.52, -1.0), Color("88dcff") if studio == "hub" else Color("c0e6ff"), 1.65)
	rim.light_specular = 0.15
	rim.light_cull_mask = 1  # Light the asset without a blown-out reflection on the deck.
	var set_root := Node3D.new()
	set_root.name = "Backdrop"
	rig.add_child(set_root)
	set_root.scale = Vector3.ONE * span
	_sweep(set_root, studio)
	if studio != "neutral":
		_service_wall(set_root, studio == "hub")
	return rig


static func _light(rig: Node3D, from: Vector3, tint: Color, energy: float) -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.light_color = tint
	light.light_energy = energy
	light.basis = Basis.looking_at(-from, Vector3.UP)
	rig.add_child(light)
	return light


## A curved floor-to-wall transition keeps the horizon off the asset.
static func _sweep(root: Node3D, studio: String) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var previous := Vector3(0, 0, 16)
	var normal := Vector3.UP
	for step in 18:
		var a := minf(1.0, step / 16.0) * PI * 0.5
		var next_normal := Vector3(0, cos(a), sin(a))
		var next := Vector3(0, 1, -1.5) - next_normal
		if step == 17:
			next.y = 16
		for i: int in [0, 1, 2, 0, 2, 3]:
			var first := i == 0 or i == 3
			st.set_normal(normal if first else next_normal)
			st.add_vertex((previous if first else next) + Vector3.RIGHT * (-16 if i < 2 else 16))
		previous = next
		normal = next_normal
	var material := ShaderMaterial.new()
	material.shader = SWEEP
	material.set_shader_parameter("wall_color", COLORS[studio][1])
	material.set_shader_parameter("floor_color", COLORS[studio][2])
	material.set_shader_parameter("wear", load("res://art/enamel.png" if studio == "hub" else "res://art/aggregate.png"))
	material.set_shader_parameter("detail", PostFX.detail_textures())
	material.set_shader_parameter("industrial", studio != "neutral")
	material.set_shader_parameter("hub", studio == "hub")
	_mesh(root, st.commit(), material, Vector3.ZERO)


static func _mesh(root: Node3D, mesh: Mesh, material: Material, pos: Vector3) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.set_meta("no_auto_surface", true)
	part.mesh = mesh
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.layers = 2
	part.position = pos
	root.add_child(part)
	return part


## Recessed guide lights and a pipe rack stay behind the subject. They
## provide scale cues and restrained reflections without hiding silhouette.
static func _service_wall(root: Node3D, hub: bool) -> void:
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color("2e3b4a") if hub else Color("625045")
	SurfaceMats.detail_family(metal, "gunmetal" if hub else "steel")
	metal.roughness = 0.62
	metal.clearcoat_enabled = false
	var lamp := StandardMaterial3D.new()
	lamp.albedo_color = Color("8edfff") if hub else Color("ffa93e")
	lamp.emission_enabled = true
	lamp.emission = lamp.albedo_color
	lamp.emission_energy_multiplier = 1.4
	for side: int in [-1, 1]:
		_mesh(root, MeshKit.bevel_box(Vector3(2.6, 0.23, 0.35)), metal, Vector3(side * 2.2, 0.08, -1.65))
		for i in 3:
			var x := float(side) * (1.05 + i * 0.55)
			_mesh(root, MeshKit.bevel_box(Vector3(0.19, 2.8, 0.16)), metal, Vector3(x, 1.4, -1.58))
			for j in (3 if i == 0 else 1):
				_mesh(root, MeshKit.bevel_box(Vector3(0.014, 0.10, 0.015)), lamp, Vector3(x - side * 0.058, 0.42 + j * 0.17, -1.49))
			var conduit := CylinderMesh.new()
			conduit.top_radius = 0.047
			conduit.bottom_radius = 0.047
			conduit.height = 2.8
			conduit.radial_segments = 16
			_mesh(root, conduit, metal, Vector3(x + side * 0.18, 1.4, -1.64))
			for h: float in [0.17, 0.89, 1.53]:
				_mesh(root, MeshKit.bevel_box(Vector3(0.29, 0.04, 0.19)), metal, Vector3(x + side * 0.088, h, -1.58))
