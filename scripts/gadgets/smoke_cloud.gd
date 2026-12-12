class_name GadgetSmoke
extends Node3D
## A sight-blocking smoke cloud (Murk Canister, rival pilots fleeing).
## Every live cloud is in a static registry; GadgetSmoke.blocks(a, b) tells
## the AI whether a sight line passes through smoke. EnemyRobot's
## has_line_of_sight() / _can_see() call it (see the "# gadgets:" hooks), so
## both the AI brain and rival pilots lose sight of anything behind or
## inside a cloud. Very close targets (close_sense) are still sensed.

const GROW_TIME := 0.9
const FADE_TIME := 2.0

static var _live: Array = []

var radius: float = 6.5
var seconds: float = 13.0
var close_sense: float = 3.5
var age: float = 0.0
var owner_team: String = ""
var _core: CPUParticles3D
var _wisps: CPUParticles3D
var _shell: MeshInstance3D

const SHELL_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled;
void fragment() {
	float f = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = mix(vec3(0.56, 0.58, 0.61), vec3(0.74, 0.76, 0.79), f);
	ALPHA = smoothstep(0.0, 0.85, f) * 0.82;
}
"""


static func spawn(parent: Node, pos: Vector3, p_radius: float, p_seconds: float, p_close: float = 3.5, team: String = "") -> GadgetSmoke:
	var s := GadgetSmoke.new()
	s.radius = p_radius
	s.seconds = p_seconds
	s.close_sense = p_close
	s.owner_team = team
	s.name = "SmokeCloud"
	parent.add_child(s)
	s.global_position = pos
	return s


## Live clouds (freed ones are pruned).
static func live() -> Array:
	_live = _live.filter(func(c: Variant) -> bool: return is_instance_valid(c) and (c as GadgetSmoke).is_inside_tree())
	return _live


## Current blocking radius (grows in, shrinks while fading).
func effective_radius() -> float:
	var grow := clampf(age / GROW_TIME, 0.0, 1.0)
	var fade := clampf((seconds - age) / FADE_TIME, 0.0, 1.0)
	return radius * minf(grow, fade)


## True if the segment a->b passes through any live smoke cloud (ignores
## clouds when the two points are within close_sense of each other).
static func blocks(a: Vector3, b: Vector3) -> bool:
	if _live.is_empty():
		return false
	var d := a.distance_to(b)
	for c in live():
		var s := c as GadgetSmoke
		if d <= s.close_sense:
			continue
		var r := s.effective_radius()
		if r <= 0.3:
			continue
		# The cloud is a squashed sphere: treat it as a vertical capsule-ish
		# volume by flattening y so sight lines over the top still clear it.
		var center := s.global_position + Vector3(0, r * 0.35, 0)
		if _seg_dist(a, b, center, 0.6) < r:
			return true
	return false


## Distance from point c to segment a-b, with y scaled by y_scale.
static func _seg_dist(a: Vector3, b: Vector3, c: Vector3, y_scale: float) -> float:
	var sa := Vector3(a.x, a.y / y_scale, a.z)
	var sb := Vector3(b.x, b.y / y_scale, b.z)
	var sc := Vector3(c.x, c.y / y_scale, c.z)
	var ab := sb - sa
	var t := 0.0 if ab.length_squared() < 0.0001 else clampf((sc - sa).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return (sa + ab * t).distance_to(sc)


func _ready() -> void:
	add_to_group("gadget_smoke")
	_live.append(self)
	_build()
	GadgetFx.flash(get_parent(), global_position + Vector3(0, 0.6, 0), Color(0.85, 0.9, 1.0), 3.0, 8.0, 0.3)
	GadgetFx.sound(get_tree(), "flame", global_position, -6.0, 0.6)


func _exit_tree() -> void:
	_live.erase(self)


func _build() -> void:
	# Dense body: big soft puffs filling the volume.
	_core = CPUParticles3D.new()
	_core.name = "Body"
	_core.amount = 110
	_core.lifetime = 4.0
	_core.preprocess = 0.0
	_core.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	_core.mesh = q
	_core.material_override = GadgetFx.particle_mat(false)
	_core.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_core.emission_sphere_radius = radius * 0.55
	_core.direction = Vector3.UP
	_core.spread = 180.0
	_core.initial_velocity_min = 0.3
	_core.initial_velocity_max = 1.2
	_core.gravity = Vector3(0, 0.15, 0)
	_core.damping_min = 0.3
	_core.damping_max = 0.6
	_core.scale_amount_min = radius * 0.55
	_core.scale_amount_max = radius * 0.9
	_core.scale_amount_curve = GadgetFx.curve(0.5, 1.15)
	_core.color_ramp = GadgetFx.ramp(Color(0.7, 0.72, 0.75, 0.0), Color(0.6, 0.62, 0.65, 0.0), 0.12, Color(0.74, 0.76, 0.79, 0.95))
	_core.color_ramp.add_point(0.75, Color(0.66, 0.68, 0.71, 0.85))  # stay dense most of the life
	_core.angle_min = 0.0
	_core.angle_max = 360.0
	add_child(_core)
	_core.position = Vector3(0, radius * 0.3, 0)
	_core.emitting = true
	_build_shell()
	# Ground-hugging wisps that spill out past the edge.
	_wisps = CPUParticles3D.new()
	_wisps.name = "Wisps"
	_wisps.amount = 30
	_wisps.lifetime = 3.0
	_wisps.local_coords = false
	_wisps.mesh = q
	_wisps.material_override = GadgetFx.particle_mat(false)
	_wisps.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_wisps.emission_ring_axis = Vector3.UP
	_wisps.emission_ring_radius = radius * 0.8
	_wisps.emission_ring_inner_radius = radius * 0.3
	_wisps.emission_ring_height = 0.3
	_wisps.direction = Vector3(1, 0, 0)
	_wisps.spread = 180.0
	_wisps.flatness = 1.0
	_wisps.initial_velocity_min = 0.5
	_wisps.initial_velocity_max = 1.5
	_wisps.gravity = Vector3.ZERO
	_wisps.scale_amount_min = radius * 0.35
	_wisps.scale_amount_max = radius * 0.6
	_wisps.color_ramp = GadgetFx.ramp(Color(0.66, 0.68, 0.7, 0.0), Color(0.66, 0.68, 0.7, 0.0), 0.3, Color(0.7, 0.72, 0.75, 0.7))
	add_child(_wisps)
	_wisps.position = Vector3(0, 0.5, 0)
	_wisps.emitting = true
	# Initial burst so the cloud blooms instantly.
	var burst := GadgetFx.emitter(self, global_position + Vector3(0, 0.6, 0), Color(0.8, 0.82, 0.85, 0.9), Color(0.6, 0.62, 0.65, 0.0), 24, 1.6, radius * 0.6, false)
	if burst:
		burst.material_override = GadgetFx.particle_mat(false)
		burst.initial_velocity_min = radius * 1.2
		burst.initial_velocity_max = radius * 2.2
		burst.damping_min = radius * 1.0
		burst.damping_max = radius * 1.6
		burst.gravity = Vector3.ZERO


## Soft-edged volume showing the real sight-blocking area (squashed sphere,
## same shape blocks() tests). Opaque in the middle, feathered at the rim.
func _build_shell() -> void:
	_shell = MeshInstance3D.new()
	_shell.name = "Shell"
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 32
	sm.rings = 16
	_shell.mesh = sm
	var sh := Shader.new()
	sh.code = SHELL_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	_shell.material_override = m
	_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shell)
	_shell.scale = Vector3.ONE * 0.01


func _process(delta: float) -> void:
	age += delta
	if _shell:
		var r := effective_radius()
		_shell.visible = r > 0.05
		_shell.scale = Vector3(r * 0.92, r * 0.62, r * 0.92)
		_shell.position = Vector3(0, r * 0.3, 0)
	if _core and age >= seconds - _core.lifetime and _core.emitting:
		_core.emitting = false
		_wisps.emitting = false
	if age >= seconds + 0.5:
		queue_free()
