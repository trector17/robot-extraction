extends RefCounted
## Procedural combat visuals: tracers, muzzle flash blips, the continuous
## beam mesh, and flame particles. All static, all safe headless.

const TracerScript := preload("res://scripts/yard/tracer.gd")
const Visuals := preload("res://scripts/combat/shot_visuals.gd")
const Cfg := preload("res://scripts/combat/combat_config.gd")

const COLORS := {
	"kinetic": Color(1.0, 0.8, 0.35),
	"energy": Color(0.3, 0.9, 1.0),
	"cutting": Color(0.92, 0.95, 1.0),
	"burn": Color(1.0, 0.45, 0.1),
}


static func color_for(dmg_type: String) -> Color:
	return COLORS.get(dmg_type, Color(1.0, 0.85, 0.4))


static func spawn_tracer(parent: Node, from: Vector3, to: Vector3, dmg_type: String, width: float = 0.07, weapon: Dictionary = {}) -> void:
	if parent == null:
		return
	var t: Node3D = TracerScript.new()
	var kind := Visuals.style(weapon)
	var tint := color_for(dmg_type) if weapon.is_empty() else Visuals.color(weapon, kind)
	t.setup(from, to, tint, width, kind)
	parent.add_child(t)


## Short OmniLight3D blip at the muzzle.
static func muzzle_flash(muzzle: Node3D, dmg_type: String, weapon: Dictionary = {}) -> void:
	if muzzle == null or not muzzle.is_inside_tree():
		return
	var g := Cfg.section("global")
	var l := OmniLight3D.new()
	l.light_color = color_for(dmg_type) if weapon.is_empty() else Visuals.color(weapon, Visuals.style(weapon))
	l.light_energy = float(g.get("muzzle_flash_energy", 3.0)) * A11y.flash_scale()  # C55
	l.omni_range = float(g.get("muzzle_flash_range", 4.0))
	l.shadow_enabled = false
	muzzle.add_child(l)
	l.position = Vector3.ZERO
	var t := float(g.get("muzzle_flash_time", 0.05))
	muzzle.get_tree().create_timer(t).timeout.connect(l.queue_free)
	_flash_mesh(muzzle, l.light_color, dmg_type, maxf(t * 1.4, 0.06))


## Compact flash at the muzzle, with a little smoke for kinetic shots.
static func _flash_mesh(muzzle: Node3D, c: Color, dmg_type: String, t: float) -> void:
	var star_c := c.lerp(Color.WHITE, 0.35)
	var root := Node3D.new()
	root.name = "MuzzleFlash"
	muzzle.add_child(root)
	var size := 0.19 if dmg_type == "energy" else 0.32
	var star := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	star.mesh = q
	var sm := VfxKit.additive_mat(star_c, VfxKit.flash_star(), 5.0)
	sm.vertex_color_use_as_albedo = false
	star.material_override = sm
	star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(star)
	var tw := root.create_tween().set_parallel(true)
	tw.tween_property(root, "scale", Vector3(1.3, 1.3, 1.6), t)
	tw.tween_property(sm, "albedo_color:a", 0.0, t)
	tw.chain().tween_callback(root.queue_free)
	if dmg_type == "kinetic" and randf() < 0.6:
		var world := muzzle.get_tree().current_scene if muzzle.get_tree().current_scene else muzzle.get_parent()
		VfxKit.puffs(world, muzzle.global_position, 2, 0.8, VfxKit.smoke_ramp(0.45, 0.3), 0.8, 0.45, 0.6)


const ARC_SEGMENTS := 14


## A straight beam or a crackling arc. All segments use world-space endpoints.
## `segments` (arc beams only) sets how many zig-zag pieces it has: chain arcs
## use a few, to stay cheap when a Ninefold Halo draws six at once.
static func make_beam(owner: Node3D, weapon: Dictionary, width: float, segments: int = ARC_SEGMENTS) -> Node3D:
	var root := Node3D.new()
	root.name = "Beam"
	root.top_level = true
	root.visible = false
	var kind := Visuals.style(weapon)
	var tint := Visuals.color(weapon, kind)
	var width_scale := Vector2.ONE
	if kind == "cutter":
		width_scale = Vector2(1.65, 0.65)
	var outer := BoxMesh.new()
	outer.size = Vector3(width * width_scale.x, width * width_scale.y, 1.0)
	var inner := BoxMesh.new()
	inner.size = Vector3(outer.size.x * 0.4, outer.size.y * 0.4, 1.0)
	var halo := Visuals.glow(Color(tint, 0.38), 2.1)
	var core := Visuals.glow(tint.lerp(Color.WHITE, 0.45), 3.0)
	for i in segments if kind == "arc" else 1:
		var segment := MeshInstance3D.new()
		segment.mesh = outer
		segment.material_override = halo
		segment.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(segment)
		var center := MeshInstance3D.new()
		center.mesh = inner
		center.material_override = core
		center.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		segment.add_child(center)
	owner.add_child(root)
	root.global_transform = Transform3D.IDENTITY
	return root


static func arc_point(from: Vector3, to: Vector3, fraction: float, phase: float) -> Vector3:
	var offset := to - from
	var frame := Visuals.aim_basis(offset)
	var envelope := sin(PI * fraction) * minf(0.62, offset.length() * 0.07)
	var k := fraction * ARC_SEGMENTS
	var zigzag := sin(k * 2.42 + phase) * 0.8 + cos(k * 1.13 - phase) * 0.2
	return from.lerp(to, fraction) + envelope * (frame.x * zigzag + frame.y * sin(k * 2.83 - phase) * 0.42)


static func update_beam(beam: Node3D, from: Vector3, to: Vector3, time: float) -> void:
	var count := beam.get_child_count()
	var previous := from
	var phase := 0.0 if A11y.steady() else floorf(time * 13.0) * 1.83
	for i in count:
		var point := to
		if i + 1 < count:
			point = arc_point(from, to, float(i + 1) / count, phase)
		var segment := beam.get_child(i) as MeshInstance3D
		var offset := point - previous
		var length := offset.length()
		segment.visible = length > 0.001
		# Scale along the beam's local Z only, then orient it toward the endpoint.
		var oriented := Visuals.aim_basis(offset).scaled_local(Vector3(1.0, 1.0, length))
		segment.transform = Transform3D(oriented, (previous + point) * 0.5)
		previous = point
	beam.visible = true


## Flame jet emitter parented to the muzzle (points down -Z).
static func make_flame(muzzle: Node3D, cone_deg: float, reach: float, weapon: Dictionary = {}) -> CPUParticles3D:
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
	grad.add_point(0.35, Color(Visuals.color(weapon, "flame"), 0.9))
	p.color_ramp = grad
	var q := QuadMesh.new()
	q.size = Vector2(0.45, 0.45)
	var m := VfxKit.additive_mat(Color(1, 0.6, 0.2), VfxKit.smoke_puff(), 3.0, BaseMaterial3D.BILLBOARD_PARTICLES)
	q.material = m
	p.mesh = q
	p.angle_max = 360.0
	muzzle.add_child(p)
	return p
