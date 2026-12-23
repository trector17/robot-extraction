class_name EventFx
extends RefCounted
## Code-built VFX for raid events: smoke trails, flare beams, dust bursts,
## lightning bolts, sparks, ground rings and storm domes. CPU particles and
## unshaded meshes only, so it works on every renderer and headless.


static func unshaded(c: Color, alpha: float = 1.0, energy: float = 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(c, alpha)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static var _puff_tex: GradientTexture2D


## Soft round puff (radial alpha falloff) so smoke reads as smoke, not squares.
static func _puff() -> GradientTexture2D:
	if _puff_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.7), Color(1, 1, 1, 0)])
		_puff_tex = GradientTexture2D.new()
		_puff_tex.gradient = g
		_puff_tex.fill = GradientTexture2D.FILL_RADIAL
		_puff_tex.fill_from = Vector2(0.5, 0.5)
		_puff_tex.fill_to = Vector2(1.0, 0.5)
		_puff_tex.width = 64
		_puff_tex.height = 64
	return _puff_tex


static func _particle_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _puff()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _ramp(cols: Array) -> Gradient:
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var cs := PackedColorArray()
	for i in cols.size():
		offs.append(float(i) / float(maxi(1, cols.size() - 1)))
		cs.append(cols[i])
	g.offsets = offs
	g.colors = cs
	return g


## Thick smoke left behind a falling or burning object (world-space puffs).
static func smoke_trail(parent: Node3D, tint: Color = Color(0.55, 0.55, 0.55)) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "SmokeTrail"
	p.amount = 160
	p.lifetime = 6.0
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(3.4, 3.4)
	q.material = _particle_mat()
	p.mesh = q
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.6
	p.direction = Vector3.UP
	p.spread = 25.0
	p.gravity = Vector3(0.4, 0.6, 0)
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 1.5
	p.scale_amount_min = 0.8
	p.scale_amount_max = 1.6
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.5))
	curve.add_point(Vector2(1, 2.4))
	p.scale_amount_curve = curve
	p.color_ramp = _ramp([Color(1.0, 0.6, 0.25, 1.0), Color(tint.lightened(0.15), 0.9), Color(tint, 0.6), Color(tint.darkened(0.3), 0.0)])
	parent.add_child(p)
	return p


## Rising coloured flare smoke and sparks marking a spot (signal flare).
static func flare_smoke(parent: Node3D, col: Color) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "FlareSmoke"
	p.amount = 70
	p.lifetime = 7.0
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(1.3, 1.3)
	q.material = _particle_mat()
	p.mesh = q
	p.position = Vector3(0, 0.6, 0)
	p.direction = Vector3.UP
	p.spread = 8.0
	p.gravity = Vector3(1.2, 0.6, 0.4)
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 4.5
	p.damping_min = 0.3
	p.damping_max = 0.6
	p.scale_amount_min = 0.8
	p.scale_amount_max = 1.2
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.3))
	curve.add_point(Vector2(1, 3.2))
	p.scale_amount_curve = curve
	p.color_ramp = _ramp([Color(1.0, 0.85, 0.6, 0.95), Color(col, 0.55), Color(col.darkened(0.2), 0.25), Color(0.4, 0.3, 0.3, 0.0)])
	parent.add_child(p)
	return p


## A tall glowing column with a light at its base (seen from far away).
static func beam(parent: Node3D, col: Color, height: float = 60.0, radius: float = 0.45, alpha: float = 0.35) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Beam"
	var cm := CylinderMesh.new()
	cm.top_radius = radius * 0.4
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 12
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = unshaded(col, alpha, 2.5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0, height * 0.5, 0)
	parent.add_child(mi)
	return mi


static func light(parent: Node3D, col: Color, rng_m: float, energy: float, pos: Vector3 = Vector3(0, 2, 0)) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.omni_range = rng_m
	l.light_energy = energy
	l.position = pos
	l.shadow_enabled = false
	parent.add_child(l)
	return l


static func label(parent: Node3D, text: String, col: Color, height: float, size: int = 64, far: float = 0.0) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = size
	l.pixel_size = 0.012
	l.outline_size = 12
	l.modulate = col
	l.no_depth_test = false
	l.render_priority = 10  # draw over event smoke (both are transparent)
	l.outline_render_priority = 9
	l.position = Vector3(0, height, 0)
	if far > 0.0:
		l.visibility_range_end = far
	parent.add_child(l)
	RaidLabel.attach(l)  # raid text never swells up close
	return l


## A flat glowing ring on the ground.
static func ground_ring(parent: Node3D, radius: float, col: Color, width: float = 0.6) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Ring"
	var tm := TorusMesh.new()
	tm.inner_radius = maxf(0.05, radius - width * 0.5)
	tm.outer_radius = radius + width * 0.5
	tm.rings = 64
	tm.ring_segments = 4
	mi.mesh = tm
	mi.scale = Vector3(1, 0.08, 1)
	mi.position = Vector3(0, 0.12, 0)
	mi.material_override = unshaded(col, 0.85, 3.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## A translucent dome (storm cells, vault shields).
static func dome(parent: Node3D, radius: float, height: float, col: Color, alpha: float = 0.10) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Dome"
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 32
	sm.rings = 12
	sm.is_hemisphere = true
	mi.mesh = sm
	mi.scale = Vector3(1, height / radius, 1)
	var m := unshaded(col, alpha, 1.5)
	m.no_depth_test = false
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## A one-shot burst (dust on landing, sparks on a hit). Frees itself.
static func burst(world: Node, pos: Vector3, col: Color, amount: int = 40, speed: float = 8.0, size: float = 1.2, life: float = 1.2, up_bias: float = 0.4) -> void:
	if world == null or not world.is_inside_tree():
		return
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.95
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = _particle_mat()
	p.mesh = q
	p.direction = Vector3(0, 1, 0)
	p.spread = 180.0 * (1.0 - up_bias)
	p.gravity = Vector3(0, -6, 0)
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.damping_min = 2.0
	p.damping_max = 4.0
	p.color_ramp = _ramp([Color(col.lightened(0.3), 1.0), Color(col, 0.7), Color(col.darkened(0.3), 0.0)])
	world.add_child(p)
	p.global_position = pos
	p.emitting = true
	world.get_tree().create_timer(life + 0.5).timeout.connect(p.queue_free)


## A jagged lightning bolt from the sky to pos with a flash. Frees itself.
static func bolt(world: Node, pos: Vector3, col: Color, rng: RandomNumberGenerator, height: float = 45.0) -> void:
	if world == null or not world.is_inside_tree():
		return
	var root := Node3D.new()
	root.name = "Bolt"
	world.add_child(root)
	root.global_position = pos
	var mat := unshaded(col, 0.95, 6.0)
	var prev := Vector3(0, height, 0)
	var steps := 8
	for i in steps:
		var y := height * (1.0 - float(i + 1) / steps)
		var nxt := Vector3(rng.randf_range(-2.2, 2.2), y, rng.randf_range(-2.2, 2.2)) if i < steps - 1 else Vector3.ZERO
		var seg := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var len := prev.distance_to(nxt)
		bm.size = Vector3(0.28, len, 0.28)
		seg.mesh = bm
		seg.material_override = mat
		seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(seg)
		var mid := (prev + nxt) * 0.5
		var up := (prev - nxt).normalized()
		seg.transform = Transform3D(Basis(Quaternion(Vector3.UP, up)), mid)
		prev = nxt
	light(root, col, 26.0, 8.0, Vector3(0, 3, 0))
	burst(world, pos + Vector3(0, 0.3, 0), col, 28, 9.0, 0.6, 0.6, 0.7)
	world.get_tree().create_timer(0.28).timeout.connect(root.queue_free)
