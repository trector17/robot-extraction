class_name WorldFx
extends RefCounted
## Spawners for 3D combat effects: impact sparks, part-break bursts, smoke
## trails, death explosions and per-part hit flashes. All procedural
## (CPUParticles3D + primitive meshes), all self-freeing.

const SPARK_COUNT := 14
const SPARK_LIFETIME := 0.35
const BURST_COUNT := 40
const SMOKE_TRAIL_TIME := 4.0
const WRECK_SMOKE_TIME := 9.0
const EXPLOSION_LIGHT_ENERGY := 9.0
const EXPLOSION_LIGHT_RANGE := 14.0
const SHOCKWAVE_RADIUS := 6.0
const SHOCKWAVE_TIME := 0.45
const HIT_FLASH_TIME := 0.12
const HIT_FLASH_COLOR := Color(1.0, 0.95, 0.85, 0.75)

## Colour per damage type; unknown types fall back to "kinetic".
const TYPE_COLORS := {
	"kinetic": Color(1.0, 0.75, 0.3),
	"energy": Color(0.35, 0.9, 1.0),
	"cutting": Color(1.0, 1.0, 0.75),
	"fire": Color(1.0, 0.45, 0.1),
	"thermal": Color(1.0, 0.45, 0.1),
}

static var _spark_mesh: Mesh
static var _smoke_mesh: Mesh
static var _smoke_mat: StandardMaterial3D
static var _ring_mesh: Mesh


static func type_color(dmg_type: String) -> Color:
	return TYPE_COLORS.get(dmg_type, TYPE_COLORS["kinetic"])


static func _glow_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = c
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 3.0
	m.albedo_texture = VfxKit.soft_dot()
	return m


static func _ensure_resources() -> void:
	if _spark_mesh != null:
		return
	var q := QuadMesh.new()
	q.size = Vector2(0.11, 0.11)
	_spark_mesh = q
	var sq := QuadMesh.new()
	sq.size = Vector2(0.9, 0.9)
	_smoke_mesh = sq
	_smoke_mat = StandardMaterial3D.new()
	_smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_smoke_mat.vertex_color_use_as_albedo = true
	_smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_smoke_mat.albedo_color = Color(1, 1, 1, 1)
	_smoke_mat.albedo_texture = VfxKit.smoke_puff()
	var ring := TorusMesh.new()
	ring.inner_radius = 0.9
	ring.outer_radius = 1.0
	ring.rings = 32
	ring.ring_segments = 6
	_ring_mesh = ring


static func _fade_ramp(c: Color) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(c.r, c.g, c.b, 1.0))
	g.set_color(1, Color(c.r, c.g, c.b, 0.0))
	return g


static func _free_after(n: Node, seconds: float) -> void:
	if n.is_inside_tree():
		n.get_tree().create_timer(seconds, false).timeout.connect(n.queue_free)


## Short spray of hot sparks where a shot or swing connected.
static func sparks(parent: Node, pos: Vector3, normal_hint: Vector3, dmg_type: String, scale: float = 1.0) -> CPUParticles3D:
	if parent == null or not parent.is_inside_tree():
		return null
	_ensure_resources()
	var c := type_color(dmg_type)
	var p := CPUParticles3D.new()
	p.name = "ImpactSparks"
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = int(SPARK_COUNT * scale)
	p.lifetime = SPARK_LIFETIME
	p.mesh = _spark_mesh
	p.material_override = _glow_mat(c)
	p.direction = normal_hint if normal_hint.length() > 0.01 else Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 3.0 * scale
	p.initial_velocity_max = 9.0 * scale
	p.gravity = Vector3(0, -14, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	p.color_ramp = _fade_ramp(c)
	p.add_to_group("fx_sparks")
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	_free_after(p, SPARK_LIFETIME + 0.2)
	# Impact glow pop, plus a dust/smoke puff for physical hits.
	VfxKit.flash_quad(parent, pos + p.direction * 0.05, c, 0.7 * scale, 0.09)
	if dmg_type in ["kinetic", "cutting"]:
		VfxKit.puffs(parent, pos, int(3 * scale) + 1, 0.7, VfxKit.dust_ramp(Color(0.55, 0.5, 0.44)), 1.4, 0.5 * scale, 0.5)
	return p


## Big chunky burst when a part breaks.
static func part_burst(parent: Node, pos: Vector3, c: Color) -> void:
	var s := sparks(parent, pos, Vector3.UP, "fire", 2.2)
	if s:
		s.amount = BURST_COUNT
		s.color_ramp = _fade_ramp(c.lerp(Color(1, 0.6, 0.2), 0.5))
	VfxKit.debris(parent, pos, 7, c.darkened(0.3), 6.0)
	VfxKit.puffs(parent, pos, 5, 0.6, VfxKit.fire_ramp(), 2.0, 0.8, 1.0)


## Continuous dark smoke attached to `host` (follows it) at a local offset.
static func smoke_trail(host: Node3D, local_pos: Vector3, seconds: float, thickness: float = 1.0) -> CPUParticles3D:
	if host == null or not host.is_inside_tree():
		return null
	_ensure_resources()
	var p := CPUParticles3D.new()
	p.name = "SmokeTrail"
	p.amount = int(24 * thickness)
	p.lifetime = 1.6
	p.mesh = _smoke_mesh
	p.material_override = _smoke_mat
	p.direction = Vector3.UP
	p.spread = 18.0
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 1.8
	p.gravity = Vector3(0, 0.6, 0)
	p.scale_amount_min = 0.5 * thickness
	p.scale_amount_max = 1.2 * thickness
	var g := Gradient.new()
	g.set_color(0, Color(0.15, 0.13, 0.12, 0.7))
	g.set_color(1, Color(0.3, 0.28, 0.26, 0.0))
	p.color_ramp = g
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = curve
	p.local_coords = false
	p.position = local_pos
	p.add_to_group("fx_smoke")
	host.add_child(p)
	p.emitting = true
	# Stop emitting, let the last puffs fade, then free. Timers are children
	# of the emitter so nothing dangles if the host is freed first.
	var stop := Timer.new()
	stop.one_shot = true
	stop.wait_time = seconds
	stop.autostart = true
	stop.timeout.connect(p.set.bind("emitting", false))
	p.add_child(stop)
	var kill := Timer.new()
	kill.one_shot = true
	kill.wait_time = seconds + p.lifetime + 0.1
	kill.autostart = true
	kill.timeout.connect(p.queue_free)
	p.add_child(kill)
	return p


## Death explosion: flash light, expanding shockwave ring, fireball sparks
## and a smoke column on the wreck.
static func explosion(parent: Node, pos: Vector3, wreck: Node3D) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	_ensure_resources()
	var root := Node3D.new()
	root.name = "Explosion"
	root.add_to_group("fx_explosions")
	parent.add_child(root)
	root.global_position = pos

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.65, 0.3)
	light.light_energy = EXPLOSION_LIGHT_ENERGY
	light.omni_range = EXPLOSION_LIGHT_RANGE
	root.add_child(light)

	var ring := MeshInstance3D.new()
	ring.mesh = _ring_mesh
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.albedo_color = Color(1.0, 0.85, 0.6, 0.8)
	rm.emission_enabled = true
	rm.emission = Color(1.0, 0.6, 0.3)
	rm.emission_energy_multiplier = 3.0
	ring.material_override = rm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.scale = Vector3.ONE * 0.2
	ring.position = Vector3(0, -0.6, 0)
	root.add_child(ring)

	var fire := sparks(root, pos, Vector3.UP, "fire", 3.0)
	if fire:
		fire.amount = 60
		fire.spread = 180.0
		fire.lifetime = 0.6
	# Fireball, smoke column, flying debris, white-hot flash, scorch mark.
	VfxKit.flash_quad(root, pos, Color(1.0, 0.8, 0.5), 5.0, 0.28)
	VfxKit.puffs(root, pos, 18, 1.0, VfxKit.fire_ramp(), 4.5, 1.8, 1.5)
	VfxKit.puffs(root, pos + Vector3(0, 0.4, 0), 12, 2.6, VfxKit.smoke_ramp(0.12, 0.75), 3.0, 2.3, 1.6)
	VfxKit.debris(root, pos, 16, Color(0.2, 0.19, 0.18), 10.0)
	VfxKit.scorch_mark(parent, pos, 2.4)
	var tw := root.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector3.ONE * SHOCKWAVE_RADIUS, SHOCKWAVE_TIME).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(rm, "albedo_color:a", 0.0, SHOCKWAVE_TIME)
	tw.tween_property(light, "light_energy", 0.0, 0.5).set_ease(Tween.EASE_IN)
	_free_after(root, 3.0)
	if wreck:
		smoke_trail(wreck, Vector3(0, 1.0, 0), WRECK_SMOKE_TIME, 1.6)


## Collects every MeshInstance3D under a pivot (recursive).
static func _meshes(n: Node, out: Array[MeshInstance3D]) -> void:
	for c in n.get_children():
		if c is MeshInstance3D:
			out.append(c)
		_meshes(c, out)


## Brief white flash of every mesh in a robot part. Uses material_overlay
## (which robot.gd never touches) so the part's own material, tint and
## emission are left alone and nothing has to be restored by hand.
static func hit_flash(pivot: Node3D, strength: float = 1.0) -> int:
	if pivot == null or not pivot.is_inside_tree() or not pivot.visible:
		return 0
	var meshes: Array[MeshInstance3D] = []
	_meshes(pivot, meshes)
	if meshes.is_empty():
		return 0
	strength *= A11y.flash_scale()  # C55: Reduce flashing
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(HIT_FLASH_COLOR, HIT_FLASH_COLOR.a * clampf(strength, 0.2 * A11y.flash_scale(), 1.0))
	m.emission_enabled = true
	m.emission = HIT_FLASH_COLOR
	m.emission_energy_multiplier = 2.5 * strength
	for mi in meshes:
		mi.material_overlay = m
	var tw := pivot.create_tween()
	tw.tween_property(m, "albedo_color:a", 0.0, HIT_FLASH_TIME)
	tw.parallel().tween_property(m, "emission_energy_multiplier", 0.0, HIT_FLASH_TIME)
	tw.tween_callback(func() -> void:
		for mi in meshes:
			if is_instance_valid(mi) and mi.material_overlay == m:
				mi.material_overlay = null)
	return meshes.size()
