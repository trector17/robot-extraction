extends Node3D
## Optional, seekable study on the two frozen Old Foundry models.
## All motion is a function of the requested time. No physics or game events.

const LOOP := 6.0
const IMPACT := 2.0
const GRAVITY := 9.81
# Local metres after Blender export. Brass separator relief and the exposed
# contact at the end of the broken right headlamp cable.
const RELIEF := Vector3(-0.213, 2.452, -0.26737)
const CONTACT := Vector3(0.93618, 0.539, 2.2335)
# Concurrent vent puffs, smoke puffs, metal fragments.
const LIMITS := {"low": Vector3i(6, 3, 8), "medium": Vector3i(10, 5, 14),
	"high": Vector3i(16, 8, 23), "ultra": Vector3i(22, 11, 31)}

const VAPOUR := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform sampler2D cloud : filter_linear_mipmap;
void vertex() {
	float a = INSTANCE_CUSTOM.x;
	vec2 offset = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * VERTEX.xy;
	vec4 center = MODELVIEW_MATRIX[3];
	center.xy += offset * length(MODEL_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * center;
}
void fragment() {
	float n = texture(cloud, UV).r;
	vec2 p = UV * 2.0 - 1.0;
	float edge = smoothstep(0.0, 0.87, 1.0 - dot(p, p));
	ALBEDO = COLOR.rgb * (0.65 + 0.75 * n);
	ALPHA = COLOR.a * edge * smoothstep(0.19, 0.84, n);
}
"""
const METAL := """
shader_type spatial;
varying float leading;
void vertex() {
	leading = VERTEX.y + 0.5;
}
void fragment() {
	ALBEDO = vec3(0.085, 0.046, 0.025);
	METALLIC = 0.65;
	ROUGHNESS = 0.76;
	EMISSION = COLOR.rgb * COLOR.a * mix(0.12, 2.6, leading);
}
"""

var _vent: Vector3
var _strike: Vector3
var _wind: Vector3
var _limit: Vector3i
var _velocities: Array[Vector3] = []
var _mist: MultiMesh
var _metal: MultiMesh
var _puffs := 0


func attach(stage: Node3D) -> Error:
	if get_parent():
		return ERR_ALREADY_IN_USE
	if not is_instance_valid(stage):
		return ERR_INVALID_PARAMETER
	var yard := stage.get_node_or_null("ServiceYard") as Node3D
	if not yard:
		return ERR_INVALID_DATA
	var pipe := yard.get_node_or_null("pipe_skid") as Node3D
	var tug := yard.get_node_or_null("yard_wreck") as Node3D
	if not pipe or not tug:
		return ERR_INVALID_DATA
	_vent = pipe.transform * RELIEF
	_strike = tug.transform * CONTACT
	_wind = pipe.basis.x.normalized() * 0.42
	_limit = LIMITS[PostFX.quality()]
	var rng := RandomNumberGenerator.new()
	rng.seed = 93408
	for i in _limit.z:
		var a := rng.randf_range(-0.69, 0.38) if i % 2 else rng.randf_range(1.1, 1.66)
		var away := tug.basis * Vector3(sin(a), 0, cos(a))
		_velocities.append(away * rng.randf_range(1.0, 2.4) + Vector3.UP * rng.randf_range(-0.1, 3.8))
	var noise := FastNoiseLite.new()
	noise.seed = 408
	noise.frequency = 0.025
	var cloud := noise.get_image(128, 128)
	cloud.generate_mipmaps()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_mist = _batch(quad, VAPOUR, _limit.x + _limit.y + 3 + ceili(_limit.z / 5.0))
	quad.material.set_shader_parameter("cloud", ImageTexture.create_from_image(cloud))
	var fragment := CylinderMesh.new()
	fragment.radial_segments = 4
	fragment.rings = 0
	fragment.height = 1.0
	fragment.top_radius = 0.5
	fragment.bottom_radius = 0.08
	_metal = _batch(fragment, METAL, _limit.z)
	yard.add_child(self)
	sample(0.0)
	return OK


func _batch(mesh: PrimitiveMesh, code: String, count: int) -> MultiMesh:
	var shader := Shader.new()
	shader.code = code
	var material := ShaderMaterial.new()
	material.shader = shader
	mesh.material = material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = mesh is QuadMesh
	batch.mesh = mesh
	batch.instance_count = count
	var display := MultiMeshInstance3D.new()
	display.multimesh = batch
	display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	display.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(display)
	return batch


func _puff(at: Vector3, width: float, angle: float, tint: Color) -> void:
	_mist.set_instance_transform(_puffs, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * width), at))
	_mist.set_instance_custom_data(_puffs, Color(angle, 0, 0))
	_mist.set_instance_color(_puffs, tint)
	_puffs += 1


func sample(seconds: float) -> void:
	if not _mist:
		return
	var t := fposmod(seconds, LOOP)
	_puffs = 0
	# Join the intermittent billows to a thin, continuous stream at the valve.
	if t >= 0.22 and t < 2.36:
		var pressure := smoothstep(0.22, 0.4, t) * (1.0 - smoothstep(2.16, 2.36, t))
		for i in 3:
			var height := 0.04 + 0.072 * i
			_puff(_vent + Vector3.UP * height, 0.115 + 0.044 * i, 2.4 * i + t * 2.0,
				Color(0.78, 0.87, 0.92, 0.56 * pressure))
	for i in _limit.x:
		var age := t - 0.24 - 2.07 * i / _limit.x
		if age < 0.0 or age >= 1.32:
			continue
		# A narrow fast jet loses momentum as it expands into the breeze.
		var rise := 0.18 * (1.0 - exp(-5.0 * age)) + 0.8 * age
		var offset := Vector3(0.09 * sin(i * 2.4), 0, 0.11 * cos(i)) * age
		var at := _vent + Vector3.UP * rise + _wind * age * age + offset
		var opacity := 0.54 * smoothstep(0.0, 0.055, age) * (1.0 - smoothstep(0.14, 1.32, age))
		_puff(at, 0.14 + 0.82 * age, 2.4 * i + age, Color(0.78, 0.87, 0.92, opacity))
	for i in _limit.y:
		var age := t - IMPACT - 0.075 * i
		if age < 0.0 or age >= 1.85:
			continue
		var at := _strike + Vector3.UP * age * 0.76 + _wind * age + Vector3(0, 0, 0.12 * sin(i) * age)
		var opacity := 0.44 * smoothstep(0.0, 0.1, age) * (1.0 - smoothstep(0.1, 1.85, age))
		_puff(at, 0.17 + age * 0.61, i * 2.4 - age, Color(0.065, 0.058, 0.05, opacity))
	var pieces := 0
	for i in _limit.z:
		var age := t - IMPACT - 0.13 * i / _limit.z
		if age >= 0 and age < 2.8:
			_fragment(i, age, pieces)
			pieces += 1
	_mist.visible_instance_count = _puffs
	_metal.visible_instance_count = pieces


func _fragment(i: int, age: float, index: int) -> void:
	var velocity := _velocities[i]
	var chip := i % 5 == 0
	var width := 0.022 if chip else 0.011
	var floor_y := width * 0.52
	var landing_speed := sqrt(velocity.y * velocity.y + 2.0 * GRAVITY * (_strike.y - floor_y))
	var impact_time := (velocity.y + landing_speed) / GRAVITY
	var flight := minf(age, impact_time)
	var at := _strike + velocity * flight - Vector3.UP * (0.5 * GRAVITY * flight * flight)
	velocity.y -= GRAVITY * flight
	if age >= impact_time:
		# A single inelastic bounce, then settle on the level apron.
		var elapsed := age - impact_time
		if chip and elapsed < 0.62 and _limit.z > 8:
			var dust := at + Vector3.UP * (0.02 + 0.28 * elapsed) + _wind * elapsed * 0.54
			_puff(dust, 0.09 + 0.7 * elapsed, 1.7 * i, Color(0.34, 0.23, 0.15, 0.4 * (1.0 - elapsed / 0.62)))
		velocity *= 0.46
		velocity.y = 0.24 * landing_speed
		var bounce := minf(elapsed, 2.0 * velocity.y / GRAVITY)
		at += velocity * bounce - Vector3.UP * (0.5 * GRAVITY * bounce * bounce)
		velocity.y = 0.0 if elapsed > bounce else velocity.y - GRAVITY * bounce
	var heat := 1.0 - smoothstep(0.05, 0.52 + 0.045 * (i % 7), age)
	width *= 1.0 - smoothstep(1.9, 2.8, age)
	var length := width * 1.3 + minf(age, 0.035) * velocity.length() * heat
	var basis := Basis.looking_at(velocity) * Basis(Vector3.RIGHT, -PI * 0.5)
	_piece(index, Transform3D(basis.scaled_local(Vector3(width, length, width)), at), heat)


func _piece(index: int, pose: Transform3D, heat: float) -> void:
	_metal.set_instance_transform(index, pose)
	_metal.set_instance_color(index, Color(1.0, 0.02 + 0.18 * heat, 0.008 * heat, heat))
