class_name AbilityFx
extends RefCounted
## Code-built VFX for the core abilities. Reuses GadgetFx (rings, domes,
## bolts, auras, emitters) and VfxKit (flash quads, puffs, scorch decals)
## and adds the pieces only abilities need: the Bulwark hex dome shader,
## Echo Ping wall-hack markers, the Mend Field ring, the magnet swirl and the
## purge flame jet. Every node here is visual only.

const DOME_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color = vec4(0.35, 0.8, 1.0, 1.0);
uniform float hit = 0.0;
uniform float charge = 1.0;
uniform float fade = 1.0;
void fragment() {
	float rim = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 2.0);
	vec2 g = UV * vec2(40.0, 12.0);
	g.x += step(1.0, mod(floor(g.y), 2.0)) * 0.5;
	vec2 f = abs(fract(g) - 0.5);
	float cell = smoothstep(0.36, 0.47, max(f.x * 1.15, f.y));
	float scan = 0.5 + 0.5 * sin(TIME * 5.0 - UV.y * 30.0);
	float flicker = charge < 0.3 ? 0.65 + 0.35 * step(0.5, fract(TIME * 9.0)) : 1.0;
	float a = (0.06 + rim * 0.85 + cell * (0.22 + 0.25 * scan)) * (0.5 + 0.5 * charge) * flicker + hit * (0.35 + cell * 0.6);
	ALBEDO = tint.rgb * (1.2 + hit * 1.6);
	ALPHA = clamp(a * fade, 0.0, 1.0);
}
"""

static var _dome_shader: Shader
static var _diamond: Texture2D


static func sound(r: Node3D, name: String, vol: float = 0.0, pitch: float = 1.0) -> void:
	if r == null or not r.is_inside_tree():
		return
	GadgetFx.sound(r.get_tree(), name, r.global_position + Vector3(0, 1, 0), vol, pitch)


## Stops every particle emitter under `n` and frees it once they fade.
static func stop_emitters(n: Node) -> void:
	if n == null or not is_instance_valid(n):
		return
	for c in n.find_children("*", "CPUParticles3D", true, false):
		(c as CPUParticles3D).emitting = false
	for c in n.find_children("*", "OmniLight3D", true, false):
		c.queue_free()
	if n.is_inside_tree():
		n.get_tree().create_timer(1.6, false).timeout.connect(n.queue_free)
	else:
		n.queue_free()


static func _col(id: String) -> Color:
	return AbilityDB.color(id)


static func _light(parent: Node3D, c: Color, energy: float, rng: float, local: Vector3 = Vector3(0, 1, 0)) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = c
	l.light_energy = energy
	l.omni_range = rng
	l.shadow_enabled = false
	l.position = local
	parent.add_child(l)
	return l


# =============================================================== bulwark
static func shield_up(a: CoreAbility, radius: float) -> void:
	var r := a.robot
	if a.shield_node != null and is_instance_valid(a.shield_node):
		a.shield_node.queue_free()
	var root := Node3D.new()
	root.name = "BulwarkDome"
	r.add_child(root)
	root.position = Vector3(0, r.chest_height * 0.62, -0.35)
	var mi := MeshInstance3D.new()
	mi.name = "Dome"
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.is_hemisphere = true
	sm.radial_segments = 48
	sm.rings = 16
	mi.mesh = sm
	mi.rotation.x = -PI / 2.0  # the hemisphere's dome faces forward (-Z)
	if _dome_shader == null:
		_dome_shader = Shader.new()
		_dome_shader.code = DOME_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = _dome_shader
	mat.set_shader_parameter("tint", _col("bulwark"))
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	# Emitter ring around the dome's rim.
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 0.06
	tm.outer_radius = radius + 0.04
	tm.rings = 48
	tm.ring_segments = 6
	rim.mesh = tm
	rim.rotation.x = PI / 2.0
	rim.material_override = GadgetFx.glow_mat(_col("bulwark").lerp(Color.WHITE, 0.3), 5.0)
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(rim)
	_light(root, _col("bulwark"), 1.6, radius * 2.2, Vector3(0, 0, -radius * 0.5))
	root.scale = Vector3.ONE * 0.2
	root.create_tween().tween_property(root, "scale", Vector3.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	a.shield_node = root
	if r.get_parent():
		GadgetFx.ring(r.get_parent(), r.global_position, _col("bulwark"), radius * 1.3, 0.5)


static func _dome_mat(a: CoreAbility) -> ShaderMaterial:
	if a.shield_node == null or not is_instance_valid(a.shield_node):
		return null
	var mi := a.shield_node.get_node_or_null("Dome") as MeshInstance3D
	return mi.material_override as ShaderMaterial if mi else null


static func shield_update(a: CoreAbility) -> void:
	var m := _dome_mat(a)
	if m:
		m.set_shader_parameter("charge", clampf(a.shield_hp / maxf(1.0, a.shield_max), 0.0, 1.0))


static func shield_hit(a: CoreAbility, attacker: Robot) -> void:
	var m := _dome_mat(a)
	if m == null:
		return
	m.set_shader_parameter("hit", 1.0)
	a.shield_node.create_tween().tween_method(func(v: float) -> void: m.set_shader_parameter("hit", v), 1.0, 0.0, 0.3)
	var r := a.robot
	var dir := -r.global_transform.basis.z
	if attacker != null and is_instance_valid(attacker):
		dir = (attacker.chest_point() - r.chest_point())
		dir.y *= 0.4
		dir = dir.normalized() if dir.length() > 0.01 else -r.global_transform.basis.z
	var p := a.shield_node.global_position + dir * 2.2
	VfxKit.flash_quad(r.get_parent(), p, _col("bulwark").lerp(Color.WHITE, 0.4), 1.4, 0.25)


static func shield_down(a: CoreAbility) -> void:
	var n := a.shield_node
	a.shield_node = null
	if n == null or not is_instance_valid(n):
		return
	var m := (n.get_node_or_null("Dome") as MeshInstance3D)
	var tw := n.create_tween().set_parallel(true)
	tw.tween_property(n, "scale", Vector3.ONE * 1.25, 0.25)
	if m and m.material_override is ShaderMaterial:
		var sm := m.material_override as ShaderMaterial
		tw.tween_method(func(v: float) -> void: sm.set_shader_parameter("fade", v), 1.0, 0.0, 0.25)
	tw.chain().tween_callback(n.queue_free)
	GadgetFx.emitter(a.robot.get_parent(), n.global_position, _col("bulwark").lerp(Color.WHITE, 0.4), Color(0.2, 0.5, 1.0, 0.0), 30, 0.6, 0.14, true)


# ============================================================= overclock
static func overclock_aura(r: Robot, secs: float) -> Node3D:
	var c := _col("overclock")
	var root := GadgetFx.aura(r, c, secs, 44, true)
	if root == null:
		return null
	# Hot exhaust sparks out the back of the frame.
	var p := CPUParticles3D.new()
	p.amount = 40
	p.lifetime = 0.5
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.12)
	p.mesh = q
	p.material_override = GadgetFx.particle_mat(true)
	p.color_ramp = GadgetFx.ramp(Color(1.0, 0.9, 1.0, 1.0), Color(c.r, c.g * 0.4, c.b, 0.0))
	p.direction = Vector3(0, 0.6, 1)
	p.spread = 25.0
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 6.0
	p.gravity = Vector3(0, 1.5, 0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.4, 0.2, 0.1)
	p.position = Vector3(0, r.chest_height * 0.9, 0.55)
	root.add_child(p)
	p.emitting = true
	# Pulsing ring at the feet.
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.05
	tm.outer_radius = 1.2
	ring.mesh = tm
	ring.material_override = GadgetFx.glow_mat(c, 4.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position = Vector3(0, -0.2, 0)
	root.add_child(ring)
	var tw := ring.create_tween().set_loops(int(ceil(secs / 0.5)))
	tw.tween_property(ring, "scale", Vector3(1.25, 1, 1.25), 0.25)
	tw.tween_property(ring, "scale", Vector3.ONE, 0.25)
	VfxKit.flash_quad(r.get_parent(), r.chest_point(), c, 3.0, 0.35)
	return root


# ============================================================ phase step
static func blink(r: Robot, start: Vector3, to: Vector3) -> void:
	var parent := r.get_parent()
	if parent == null:
		return
	var c := _col("phase_step")
	var h := r.chest_height
	# Afterimage at the start: a glowing ghost of the frame that fades.
	var ghost := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.2, h * 1.3, 1.0)
	ghost.mesh = bm
	var gm := GadgetFx.glow_mat(Color(c.r, c.g, c.b, 0.45), 3.0)
	gm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ghost.material_override = gm
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(ghost)
	ghost.global_position = start + Vector3(0, h * 0.65, 0)
	ghost.rotation.y = r.rotation.y
	var tw := ghost.create_tween().set_parallel(true)
	tw.tween_property(ghost, "scale", Vector3(0.2, 1.4, 0.2), 0.45).set_ease(Tween.EASE_IN)
	tw.tween_property(gm, "albedo_color:a", 0.0, 0.45)
	tw.chain().tween_callback(ghost.queue_free)
	# Streak between the two points.
	var seg := to - start
	var len := seg.length()
	if len > 0.5:
		var streak := MeshInstance3D.new()
		var sb := BoxMesh.new()
		sb.size = Vector3(0.18, 0.18, len)
		streak.mesh = sb
		var smat := GadgetFx.glow_mat(Color(c.r, c.g, c.b, 0.8), 6.0)
		smat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		streak.material_override = smat
		streak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(streak)
		var mid := start.lerp(to, 0.5) + Vector3(0, h * 0.6, 0)
		streak.global_position = mid
		streak.look_at(to + Vector3(0, h * 0.6, 0), Vector3.UP)
		var tw2 := streak.create_tween().set_parallel(true)
		tw2.tween_property(streak, "scale", Vector3(0.1, 0.1, 1.0), 0.35)
		tw2.tween_property(smat, "albedo_color:a", 0.0, 0.35)
		tw2.chain().tween_callback(streak.queue_free)
		for i in 5:
			var t := float(i + 1) / 6.0
			VfxKit.flash_quad(parent, start.lerp(to, t) + Vector3(0, h * 0.6, 0), c, 1.0, 0.3 + 0.05 * i)
	VfxKit.flash_quad(parent, start + Vector3(0, h * 0.6, 0), c.lerp(Color.WHITE, 0.3), 3.0, 0.35)
	VfxKit.flash_quad(parent, to + Vector3(0, h * 0.6, 0), c.lerp(Color.WHITE, 0.5), 3.4, 0.4)
	GadgetFx.emitter(parent, to + Vector3(0, h * 0.5, 0), c.lerp(Color.WHITE, 0.5), Color(c.r, c.g, c.b, 0.0), 36, 0.6, 0.12, true)
	GadgetFx.ring(parent, to, c, 2.6, 0.45)
	GadgetFx.flash(parent, to + Vector3(0, 1.2, 0), c, 4.0, 8.0, 0.35)


# =========================================================== shock pulse
static func pulse(r: Robot, radius: float, hits: Array) -> void:
	var parent := r.get_parent()
	if parent == null:
		return
	var c := _col("shock_pulse")
	var pos := r.global_position
	GadgetFx.ring(parent, pos, c.lerp(Color.WHITE, 0.5), radius, 0.4, 0.06)
	GadgetFx.ring(parent, pos + Vector3(0, 0.25, 0), c, radius * 0.8, 0.6, 0.14)
	shock_wall(parent, pos, c, radius, 0.45)
	GadgetFx.flash(parent, pos + Vector3(0, 1.5, 0), c, 4.0, radius * 1.4, 0.35)
	VfxKit.flash_quad(parent, r.chest_point(), c.lerp(Color.WHITE, 0.5), 3.0, 0.25)
	VfxKit.puffs(parent, pos + Vector3(0, 0.2, 0), 10, 0.9, VfxKit.dust_ramp(Color(0.62, 0.58, 0.5)), radius * 0.6, 0.9, 0.1)
	for t in hits:
		var tr := t as Robot
		if tr and is_instance_valid(tr):
			GadgetFx.bolt(parent, r.chest_point(), tr.chest_point(), c.lerp(Color.WHITE, 0.3), 0.35, 0.5, 0.07)
			GadgetFx.stun_crackle(tr, tr.chest_height, 0.6)
			VfxKit.flash_quad(parent, tr.chest_point(), c.lerp(Color.WHITE, 0.4), 1.8, 0.3)


## Open translucent cylinder that races outward: reads as a shock front
## even when the camera is inside the blast.
static func shock_wall(parent: Node, pos: Vector3, c: Color, radius: float, secs: float) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 1.4
	cm.cap_top = false
	cm.cap_bottom = false
	cm.radial_segments = 48
	mi.mesh = cm
	var m := GadgetFx.glow_mat(Color(c.r, c.g, c.b, 0.55), 3.0)
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos + Vector3(0, 0.7, 0)
	mi.scale = Vector3(0.5, 1.0, 0.5)
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(radius, 0.35, radius), secs).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(m, "albedo_color:a", 0.0, secs).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)


# ============================================================= echo ping
class PingMarker extends Node3D:
	var target: Robot
	var viewer: Node3D
	var life: float = 8.0
	var label: Label3D
	var icon: MeshInstance3D
	var _t: float = 0.0

	func _process(delta: float) -> void:
		_t += delta
		if _t >= life or target == null or not is_instance_valid(target) or target.dead:
			queue_free()
			return
		if label and viewer and is_instance_valid(viewer):
			label.text = "%d m" % int(round(viewer.global_position.distance_to(global_position)))
		var fade := clampf((life - _t) / 1.0, 0.0, 1.0)
		var blink: float = 1.0 if _t > 0.6 else (0.4 + (0.6 if fmod(_t * 8.0, 1.0) > 0.5 else 0.0))
		if icon and icon.material_override:
			(icon.material_override as StandardMaterial3D).albedo_color.a = fade * blink
		if label:
			label.modulate.a = fade
			label.outline_modulate.a = fade * 0.8


static func diamond_tex() -> Texture2D:
	if _diamond == null:
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var half := n * 0.5
		for y in n:
			for x in n:
				var d := absf(x + 0.5 - half) + absf(y + 0.5 - half)
				var a := 0.0
				if d < half * 0.92:
					a = 1.0 if d > half * 0.62 else (0.35 if d < half * 0.38 else 0.0)
				img.set_pixel(x, y, Color(1, 1, 1, a))
		_diamond = ImageTexture.create_from_image(img)
	return _diamond


static func ping(r: Robot, found: Array, secs: float) -> void:
	var parent := r.get_parent()
	if parent == null:
		return
	var c := _col("echo_ping")
	var pos := r.global_position
	GadgetFx.ring(parent, pos, c, 34.0, 1.2, 0.03)
	GadgetFx.ring(parent, pos, c.lerp(Color.WHITE, 0.4), 14.0, 0.7, 0.06)
	GadgetFx.flash(parent, pos + Vector3(0, 2, 0), c, 4.0, 12.0, 0.6)
	# Beacon pillar.
	var pillar := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.06
	cm.bottom_radius = 0.22
	cm.height = 14.0
	pillar.mesh = cm
	var pm := GadgetFx.glow_mat(Color(c.r, c.g, c.b, 0.6), 4.0)
	pm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pillar.material_override = pm
	pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(pillar)
	pillar.global_position = pos + Vector3(0, 7.0, 0)
	var tw := pillar.create_tween()
	tw.tween_property(pm, "albedo_color:a", 0.0, 0.7).set_ease(Tween.EASE_IN)
	tw.tween_callback(pillar.queue_free)
	for t in found:
		var tr := t as Robot
		if tr and is_instance_valid(tr):
			_marker(tr, r, secs)


static func _marker(t: Robot, viewer: Node3D, secs: float) -> void:
	var old := t.get_node_or_null("PingMarker")
	if old:
		old.free()
	var c := _col("echo_ping")
	if t.is_in_group("rivals"):
		c = Color(1.0, 0.55, 0.2)
	var m := PingMarker.new()
	m.name = "PingMarker"
	m.target = t
	m.viewer = viewer
	m.life = secs
	t.add_child(m)
	m.position = Vector3(0, t.chest_height + 2.1, 0)
	var icon := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.065, 0.065)
	icon.mesh = q
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.fixed_size = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_texture = diamond_tex()
	mat.albedo_color = c
	mat.render_priority = 10
	icon.material_override = mat
	icon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.add_child(icon)
	m.icon = icon
	var lb := Label3D.new()
	lb.no_depth_test = true
	lb.fixed_size = true
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.pixel_size = 0.0006
	lb.font_size = 36
	lb.outline_size = 10
	lb.modulate = c.lerp(Color.WHITE, 0.4)
	lb.render_priority = 11
	lb.outline_render_priority = 10
	lb.position = Vector3(0, -0.6, 0)
	lb.text = ""
	m.add_child(lb)
	m.label = lb


# ============================================================ mend field
static func mend_field(field: Node3D, radius: float, secs: float) -> Node3D:
	var c := _col("mend_field")
	var root := Node3D.new()
	root.name = "MendFx"
	field.add_child(root)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 0.12
	tm.outer_radius = radius
	tm.rings = 64
	tm.ring_segments = 6
	ring.mesh = tm
	ring.material_override = GadgetFx.glow_mat(c, 4.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position = Vector3(0, 0.12, 0)
	root.add_child(ring)
	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = 0.02
	cyl.radial_segments = 48
	disc.mesh = cyl
	var dm := GadgetFx.glow_mat(Color(c.r, c.g, c.b, 0.16), 1.5)
	dm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	disc.material_override = dm
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.position = Vector3(0, 0.08, 0)
	root.add_child(disc)
	# Inner rotating ring.
	var inner := MeshInstance3D.new()
	var tm2 := TorusMesh.new()
	tm2.inner_radius = radius * 0.55 - 0.06
	tm2.outer_radius = radius * 0.55
	inner.mesh = tm2
	inner.material_override = GadgetFx.glow_mat(c.lerp(Color.WHITE, 0.3), 3.0)
	inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	inner.position = Vector3(0, 0.1, 0)
	root.add_child(inner)
	var tw := inner.create_tween().set_loops(int(ceil(secs / 1.0)))
	tw.tween_property(inner, "scale", Vector3(1.5, 1, 1.5), 0.5)
	tw.tween_property(inner, "scale", Vector3.ONE, 0.5)
	# Rising repair motes.
	var p := CPUParticles3D.new()
	p.amount = 70
	p.lifetime = 1.6
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(0.2, 0.2)
	p.mesh = q
	p.material_override = GadgetFx.particle_mat(true)
	p.color_ramp = GadgetFx.ramp(Color(c.r, c.g, c.b, 0.0), Color(c.r, c.g, c.b, 0.0), 0.3, Color(0.8, 1.0, 0.8, 1.0))
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = radius * 0.95
	p.emission_ring_inner_radius = 0.2
	p.emission_ring_height = 0.1
	p.direction = Vector3.UP
	p.spread = 8.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 2.4
	p.gravity = Vector3.ZERO
	root.add_child(p)
	p.emitting = true
	_light(root, c, 2.0, radius * 1.6, Vector3(0, 1.2, 0))
	var fade := root.create_tween()
	fade.tween_interval(maxf(0.0, secs - 0.6))
	fade.tween_property(root, "scale", Vector3(1.05, 0.2, 1.05), 0.5)
	return root


static func mend_spark(r: Robot) -> void:
	if r.get_parent() == null:
		return
	var c := _col("mend_field")
	VfxKit.flash_quad(r.get_parent(), r.chest_point() + Vector3(randf_range(-0.5, 0.5), randf_range(-0.3, 0.6), randf_range(-0.5, 0.5)), c, 0.9, 0.4)


# =========================================================== scrap magnet
static func magnet(r: Robot, radius: float, secs: float) -> Node3D:
	var c := _col("magnet_lure")
	var root := Node3D.new()
	root.name = "MagnetFx"
	r.add_child(root)
	root.position = Vector3(0, 0.4, 0)
	var p := CPUParticles3D.new()
	p.amount = 90
	p.lifetime = 1.0
	p.local_coords = true
	var q := QuadMesh.new()
	q.size = Vector2(0.16, 0.16)
	p.mesh = q
	p.material_override = GadgetFx.particle_mat(true)
	p.color_ramp = GadgetFx.ramp(Color(c.r, c.g, c.b, 0.0), Color(1.0, 0.95, 0.7, 1.0))
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = minf(radius * 0.3, 8.0)
	p.emission_ring_inner_radius = minf(radius * 0.25, 7.0)
	p.emission_ring_height = 0.8
	p.direction = Vector3.UP
	p.spread = 5.0
	p.initial_velocity_min = 0.0
	p.initial_velocity_max = 0.3
	p.radial_accel_min = -9.0
	p.radial_accel_max = -7.0
	p.tangential_accel_min = 4.0
	p.tangential_accel_max = 6.0
	p.gravity = Vector3.ZERO
	root.add_child(p)
	p.emitting = true
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.05
	ring.mesh = tm
	ring.material_override = GadgetFx.glow_mat(c, 4.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	var tw := ring.create_tween().set_loops(int(ceil(secs / 0.4)))
	tw.tween_property(ring, "scale", Vector3(2.2, 1, 2.2), 0.4).from(Vector3(0.6, 1, 0.6))
	_light(root, c, 1.6, 6.0, Vector3(0, 0.8, 0))
	GadgetFx.ring(r.get_parent(), r.global_position, c, minf(radius, 20.0), 0.6, 0.05)
	return root


static func tether(r: Robot, target: Node3D) -> void:
	if r.get_parent() == null or target == null or not target.is_inside_tree():
		return
	GadgetFx.bolt(r.get_parent(), r.chest_point(), target.global_position + Vector3(0, 0.4, 0), _col("magnet_lure").lerp(Color.WHITE, 0.2), 0.35, 0.3, 0.05)


# ============================================================ heat purge
static func purge(r: Robot, from: Vector3, fwd: Vector3, reach: float, cone: float) -> void:
	var parent := r.get_parent()
	if parent == null:
		return
	var c := _col("heat_purge")
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.75
	p.amount = 140
	p.lifetime = 0.7
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(0.7, 0.7)
	p.mesh = q
	var am := VfxKit.additive_mat(Color.WHITE, VfxKit.smoke_puff(), 2.6, BaseMaterial3D.BILLBOARD_PARTICLES)
	am.vertex_color_use_as_albedo = true
	p.material_override = am
	p.color_ramp = VfxKit.fire_ramp()
	p.direction = Vector3.FORWARD
	p.spread = cone * 0.45
	p.initial_velocity_min = reach * 1.3
	p.initial_velocity_max = reach * 2.0
	p.damping_min = reach * 1.2
	p.damping_max = reach * 2.0
	p.gravity = Vector3(0, 2.0, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	p.scale_amount_curve = GadgetFx.curve(0.4, 2.2)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.3
	parent.add_child(p)
	p.global_position = from
	p.look_at(from + fwd, Vector3.UP if absf(fwd.y) < 0.95 else Vector3.RIGHT)
	p.emitting = true
	GadgetFx.free_after(p, p.lifetime + 0.4)
	_flame_cone(parent, from, fwd, reach, cone, c)
	for k in 3:
		var at := from + fwd * reach * (0.3 + 0.28 * k)
		VfxKit.puffs(parent, at, 8, 0.6 + 0.15 * k, VfxKit.fire_ramp(), 2.0 + k, 1.2 + 0.7 * k, 1.5, true)
	VfxKit.puffs(parent, from + fwd * reach * 0.6, 14, 2.2, VfxKit.smoke_ramp(0.2, 0.5), 2.5, 2.0, 1.2)
	VfxKit.flash_quad(parent, from, c.lerp(Color.WHITE, 0.4), 3.5, 0.3)
	GadgetFx.flash(parent, from + fwd * 2.0, c, 8.0, reach * 1.6, 0.5)
	# Vent steam off the frame itself.
	VfxKit.puffs(parent, r.chest_point() + Vector3(0, 0.4, 0), 10, 1.6, VfxKit.smoke_ramp(0.75, 0.45), 1.6, 1.0, 2.0)
	var flat := Vector3(fwd.x, 0, fwd.z).normalized()
	for k in 2:
		VfxKit.scorch_mark(parent, r.global_position + flat * (reach * (0.45 + 0.35 * k)), 1.4 + k * 0.6, 12.0)


## Translucent fire cone (tip at the grille, mouth at `reach`) that flares
## and fades.
static func _flame_cone(parent: Node, from: Vector3, fwd: Vector3, reach: float, cone: float, c: Color) -> void:
	for layer in 2:
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		var mouth := reach * tan(deg_to_rad(cone * 0.5)) * (1.0 if layer == 0 else 0.55)
		cm.top_radius = 0.15
		cm.bottom_radius = mouth
		cm.height = reach * (1.0 if layer == 0 else 0.8)
		cm.cap_top = false
		cm.cap_bottom = false
		cm.radial_segments = 32
		mi.mesh = cm
		var col := c if layer == 0 else Color(1.0, 0.85, 0.4)
		var m := GadgetFx.glow_mat(Color(col.r, col.g, col.b, 0.4 if layer == 0 else 0.55), 4.0)
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
		# Cylinder axis is +Y (top = tip): point +Y back at the grille.
		var y := -fwd.normalized()
		var x := y.cross(Vector3.UP)
		if x.length() < 0.01:
			x = Vector3.RIGHT
		x = x.normalized()
		var z := x.cross(y).normalized()
		mi.global_transform = Transform3D(Basis(x, y, z), from + fwd * cm.height * 0.5)
		var full := mi.scale
		mi.scale = Vector3(0.3, 0.3, 0.3)
		var tw := mi.create_tween()
		tw.tween_property(mi, "scale", full, 0.1).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(m, "albedo_color:a", 0.0, 0.55).set_ease(Tween.EASE_IN).set_delay(0.08)
		tw.tween_callback(mi.queue_free)
