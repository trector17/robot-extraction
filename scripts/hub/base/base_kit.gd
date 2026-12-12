class_name HubBaseKit
extends RefCounted
## Small helpers shared by the Base props: unlit/overlay materials, world
## labels, spark and steam particles, and a stretched "leader line" bar.


static func unlit(c: Color, on_top: bool = false, priority: int = 0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = on_top
	m.render_priority = priority
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func glow_mat(c: Color, energy: float = 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


static func quad(parent: Node3D, size: Vector2, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	mi.mesh = q
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Lit (unshaded) world text. on_top draws over geometry (spec cards).
static func label(parent: Node3D, pos: Vector3, text: String, color: Color = Color.WHITE, size: int = 32,
		pixel: float = 0.003, on_top: bool = false, priority: int = 2) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = pixel
	l.modulate = color
	l.outline_size = 8
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.position = pos
	l.no_depth_test = on_top
	l.render_priority = priority
	l.outline_render_priority = priority - 1
	parent.add_child(l)
	return l


## A thin glowing bar from a to b (world space), e.g. a spec card leader.
static func stretch_bar(bar: MeshInstance3D, a: Vector3, b: Vector3, thickness: float = 0.012) -> void:
	var d := b - a
	var dist := d.length()
	if dist < 0.001:
		bar.visible = false
		return
	bar.visible = true
	var up := Vector3.UP if absf(d.normalized().dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	var bs := Basis.looking_at(d.normalized(), up)
	bar.global_transform = Transform3D(bs * Basis.from_scale(Vector3(thickness, thickness, dist)), (a + b) * 0.5)


static func bar_mesh(parent: Node3D, color: Color, on_top: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	mi.mesh = bm
	mi.material_override = unlit(color, on_top, 1)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## One-shot burst of hot sparks at a parent-local position.
static func sparks(parent: Node3D, pos: Vector3, color: Color = Color(1.0, 0.75, 0.3), amount: int = 26) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = amount
	p.lifetime = 0.55
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 1.2
	p.initial_velocity_max = 3.2
	p.gravity = Vector3(0, -7.0, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.0
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.012, 0.012, 0.05)
	p.mesh = mesh
	p.particle_flag_align_y = true
	p.material_override = glow_mat(color, 6.0)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 1))
	ramp.set_color(1, Color(1, 0.4, 0.1, 0))
	p.color_ramp = ramp
	parent.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p


## Soft rising steam (continuous until emitting = false).
static func steam(parent: Node3D, pos: Vector3, size: float = 1.0) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.position = pos
	p.amount = 14
	p.lifetime = 1.6
	p.direction = Vector3.UP
	p.spread = 12.0
	p.initial_velocity_min = 0.08 * size
	p.initial_velocity_max = 0.18 * size
	p.gravity = Vector3(0, 0.06, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.3))
	sc.add_point(Vector2(1, 1.0))
	p.scale_amount_curve = sc
	var mesh := SphereMesh.new()
	mesh.radius = 0.018 * size
	mesh.height = 0.036 * size
	mesh.radial_segments = 6
	mesh.rings = 3
	p.mesh = mesh
	var m := unlit(Color(0.9, 0.92, 0.95, 0.35))
	m.vertex_color_use_as_albedo = true
	p.material_override = m
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0.5))
	ramp.set_color(1, Color(1, 1, 1, 0.0))
	p.color_ramp = ramp
	p.emitting = false
	parent.add_child(p)
	return p


## Every MeshInstance3D under a node (for hover glow overlays).
static func meshes_under(n: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	_collect_meshes(n, out)
	return out


static func _collect_meshes(n: Node, out: Array[MeshInstance3D]) -> void:
	for c in n.get_children():
		if c is MeshInstance3D:
			out.append(c)
		_collect_meshes(c, out)
