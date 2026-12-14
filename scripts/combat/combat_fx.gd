extends RefCounted
## Procedural combat visuals: tracers, muzzle flash blips, the continuous
## beam mesh, and flame particles. All static, all safe headless.

const TracerScript := preload("res://scripts/yard/tracer.gd")
const Cfg := preload("res://scripts/combat/combat_config.gd")

const COLORS := {
	"kinetic": Color(1.0, 0.8, 0.35),
	"energy": Color(0.3, 0.9, 1.0),
	"cutting": Color(0.92, 0.95, 1.0),
	"burn": Color(1.0, 0.45, 0.1),
}


static func color_for(dmg_type: String) -> Color:
	return COLORS.get(dmg_type, Color(1.0, 0.85, 0.4))


static func spawn_tracer(parent: Node, from: Vector3, to: Vector3, dmg_type: String, width: float = 0.07) -> void:
	if parent == null:
		return
	var t: Node3D = TracerScript.new()
	t.setup(from, to, color_for(dmg_type), width)
	parent.add_child(t)


## Short OmniLight3D blip at the muzzle.
static func muzzle_flash(muzzle: Node3D, dmg_type: String) -> void:
	if muzzle == null or not muzzle.is_inside_tree():
		return
	var g := Cfg.section("global")
	var l := OmniLight3D.new()
	l.light_color = color_for(dmg_type)
	l.light_energy = float(g.get("muzzle_flash_energy", 3.0)) * A11y.flash_scale()  # C55
	l.omni_range = float(g.get("muzzle_flash_range", 4.0))
	l.shadow_enabled = false
	muzzle.add_child(l)
	l.position = Vector3(0, 0, -0.15)
	var t := float(g.get("muzzle_flash_time", 0.05))
	muzzle.get_tree().create_timer(t).timeout.connect(l.queue_free)
	_flash_mesh(muzzle, color_for(dmg_type), dmg_type, maxf(t * 1.4, 0.06))


## Visible flash: a billboard star at the muzzle plus two crossed spikes
## along the barrel; kinetic shots also leave a little gun smoke.
static func _flash_mesh(muzzle: Node3D, c: Color, dmg_type: String, t: float) -> void:
	var star_c := c.lerp(Color.WHITE, 0.35)
	var root := Node3D.new()
	root.name = "MuzzleFlash"
	muzzle.add_child(root)
	root.position = Vector3(0, 0, -0.1)
	root.rotation.z = randf() * TAU
	var size := randf_range(0.55, 0.8) * (0.7 if dmg_type == "energy" else 1.0)
	var star := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	star.mesh = q
	var sm := VfxKit.additive_mat(star_c, VfxKit.flash_star(), 5.0)
	sm.vertex_color_use_as_albedo = false
	star.material_override = sm
	star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(star)
	var spike_m := VfxKit.additive_mat(star_c, VfxKit.soft_dot(), 4.0, BaseMaterial3D.BILLBOARD_DISABLED)
	spike_m.cull_mode = BaseMaterial3D.CULL_DISABLED
	spike_m.vertex_color_use_as_albedo = false
	for k in 2:
		var sp := MeshInstance3D.new()
		var sq := QuadMesh.new()
		sq.size = Vector2(size * 0.35, size * 1.5)
		sp.mesh = sq
		sp.material_override = spike_m
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sp.basis = Basis(Vector3(0, 0, 1), PI / 2 * k) * Basis(Vector3(1, 0, 0), -PI / 2)
		sp.position = Vector3(0, 0, -size * 0.6)
		root.add_child(sp)
	var tw := root.create_tween().set_parallel(true)
	tw.tween_property(root, "scale", Vector3(1.3, 1.3, 1.6), t)
	tw.tween_property(sm, "albedo_color:a", 0.0, t)
	tw.tween_property(spike_m, "albedo_color:a", 0.0, t)
	tw.chain().tween_callback(root.queue_free)
	if dmg_type == "kinetic" and randf() < 0.6:
		var world := muzzle.get_tree().current_scene if muzzle.get_tree().current_scene else muzzle.get_parent()
		VfxKit.puffs(world, muzzle.global_position, 2, 0.8, VfxKit.smoke_ramp(0.45, 0.3), 0.8, 0.45, 0.6)


static func _glow_mat(c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


## Persistent beam mesh (top_level child of `owner`); call update_beam
## each frame while firing and hide it when the trigger is released.
static func make_beam(owner: Node3D, dmg_type: String, width: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Beam"
	mi.top_level = true
	var bm := BoxMesh.new()
	bm.size = Vector3(width, width, 1.0)
	mi.mesh = bm
	var c := color_for(dmg_type)
	c.a = 0.85
	mi.material_override = _glow_mat(c, 6.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	owner.add_child(mi)
	return mi


static func update_beam(mi: MeshInstance3D, from: Vector3, to: Vector3, t: float) -> void:
	var length := maxf(0.05, from.distance_to(to))
	var dir := (to - from) / length
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	var pulse := 1.0 + 0.25 * sin(t * 40.0)
	var b := Basis.looking_at(dir, up).scaled(Vector3(pulse, pulse, length))
	mi.global_transform = Transform3D(b, (from + to) * 0.5)
	mi.visible = true


## Flame jet emitter parented to the muzzle (points down -Z).
static func make_flame(muzzle: Node3D, cone_deg: float, reach: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "Flame"
	p.emitting = false
	p.amount = 64
	p.lifetime = 0.45
	p.local_coords = false
	p.direction = Vector3(0, 0, -1)
	p.spread = cone_deg
	p.gravity = Vector3(0, 1.5, 0)
	p.initial_velocity_min = reach / 0.5
	p.initial_velocity_max = reach / 0.4
	p.damping_min = 2.0
	p.damping_max = 4.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 2.2))
	p.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.95, 0.6, 1.0))
	grad.set_color(1, Color(0.6, 0.1, 0.0, 0.0))
	grad.add_point(0.35, Color(1.0, 0.45, 0.05, 0.9))
	p.color_ramp = grad
	var q := QuadMesh.new()
	q.size = Vector2(0.45, 0.45)
	var m := VfxKit.additive_mat(Color(1, 0.6, 0.2), VfxKit.smoke_puff(), 3.0, BaseMaterial3D.BILLBOARD_PARTICLES)
	q.material = m
	p.mesh = q
	p.angle_max = 360.0
	muzzle.add_child(p)
	return p
