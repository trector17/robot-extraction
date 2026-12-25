class_name GadgetFx
extends RefCounted
## Procedural visuals for gadgets, in the same style as scripts/fx/world_fx.gd
## and scripts/combat/combat_fx.gd: CPUParticles3D, primitive meshes and
## short-lived lights, all built in code, all self-freeing, all safe headless.

static var _soft: Texture2D
static var _mats: Dictionary = {}


## Round soft-edged sprite used by every gadget particle (smoke, motes, sparks).
static func soft_tex() -> Texture2D:
	if _soft == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.45, Color(1, 1, 1, 0.55))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_soft = t
	return _soft


## Billboard particle material. additive=true for glowing sparks/motes.
static func particle_mat(additive: bool, shaded: bool = false) -> StandardMaterial3D:
	var key := "%s_%s" % [additive, shaded]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL if shaded else BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_texture = soft_tex() if additive else VfxKit.smoke_puff()
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[key] = m
	return m


static func glow_mat(c: Color, energy: float = 3.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = Color(c.r, c.g, c.b)
	m.emission_energy_multiplier = energy
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func solid_mat(c: Color, metal: float = 0.4) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = 0.55
	return m


static func ramp(c0: Color, c1: Color, mid: float = -1.0, cm: Color = Color.TRANSPARENT) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, c0)
	g.set_color(1, c1)
	if mid > 0.0:
		g.add_point(mid, cm)
	return g


static func curve(a: float, b: float) -> Curve:
	var cv := Curve.new()
	cv.add_point(Vector2(0, a))
	cv.add_point(Vector2(1, b))
	return cv


static func free_after(n: Node, seconds: float) -> void:
	if n != null and n.is_inside_tree():
		n.get_tree().create_timer(seconds, false).timeout.connect(n.queue_free)


static func _quad(size: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	return q


## Generic particle emitter. one_shot bursts free themselves.
static func emitter(parent: Node, pos: Vector3, c0: Color, c1: Color, amount: int, lifetime: float,
		size: float, additive: bool, one_shot: bool = true) -> CPUParticles3D:
	if parent == null or not parent.is_inside_tree():
		return null
	var p := CPUParticles3D.new()
	p.amount = maxi(1, amount)
	p.lifetime = lifetime
	p.one_shot = one_shot
	p.explosiveness = 0.95 if one_shot else 0.0
	p.local_coords = false
	p.mesh = _quad(size)
	p.material_override = particle_mat(additive)
	p.color_ramp = ramp(c0, c1)
	p.direction = Vector3.UP
	p.spread = 180.0
	p.add_to_group("fx_gadgets")
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	if one_shot:
		free_after(p, lifetime + 0.3)
	return p


## Sharp light pulse that fades out.
static func flash(parent: Node, pos: Vector3, c: Color, energy: float, light_range: float, seconds: float) -> OmniLight3D:
	if parent == null or not parent.is_inside_tree():
		return null
	var l := OmniLight3D.new()
	l.light_color = c
	l.light_energy = energy
	l.omni_range = light_range
	l.shadow_enabled = false
	parent.add_child(l)
	l.global_position = pos
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, seconds).set_ease(Tween.EASE_IN)
	tw.tween_callback(l.queue_free)
	return l


## Flat ring on the ground expanding to `radius` (blast/area read).
static func ring(parent: Node, pos: Vector3, c: Color, radius: float, seconds: float, thickness: float = 0.12) -> MeshInstance3D:
	if parent == null or not parent.is_inside_tree():
		return null
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 1.0 - thickness
	tm.outer_radius = 1.0
	tm.rings = 48
	tm.ring_segments = 6
	mi.mesh = tm
	var m := glow_mat(c, 4.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos + Vector3(0, 0.15, 0)
	mi.scale = Vector3(0.3, 0.6, 0.3)
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(radius, 1.0, radius), seconds).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(m, "albedo_color:a", 0.0, seconds).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)
	return mi


## Expanding translucent sphere (fireball / energy dome).
static func dome(parent: Node, pos: Vector3, c: Color, radius: float, seconds: float, energy: float = 3.0) -> MeshInstance3D:
	if parent == null or not parent.is_inside_tree():
		return null
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 24
	sm.rings = 12
	mi.mesh = sm
	var m := glow_mat(c, energy)
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos
	mi.scale = Vector3.ONE * radius * 0.15
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3.ONE * radius, seconds).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)
	tw.tween_property(m, "albedo_color:a", 0.0, seconds).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)
	return mi


## Jagged lightning bolt from `a` to `b` made of glowing segments; flickers
## and fades over `seconds`.
static func bolt(parent: Node, a: Vector3, b: Vector3, c: Color, seconds: float, jag: float = 0.45, width: float = 0.07) -> Node3D:
	if parent == null or not parent.is_inside_tree():
		return null
	var root := Node3D.new()
	root.name = "ArcBolt"
	root.add_to_group("fx_gadgets")
	parent.add_child(root)
	var segs := clampi(int(a.distance_to(b) / 0.8), 3, 14)
	var pts: Array[Vector3] = [a]
	for i in range(1, segs):
		var t := float(i) / segs
		var off := Vector3(randf_range(-1, 1), randf_range(-0.6, 0.6), randf_range(-1, 1)) * jag
		pts.append(a.lerp(b, t) + off)
	pts.append(b)
	var m := glow_mat(Color(c.r, c.g, c.b, 0.95), 7.0)
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	for i in pts.size() - 1:
		var p0 := pts[i]
		var p1 := pts[i + 1]
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var length := maxf(0.05, p0.distance_to(p1))
		bm.size = Vector3(width, width, length)
		mi.mesh = bm
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
		var dir := (p1 - p0) / length
		var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
		mi.global_transform = Transform3D(Basis.looking_at(dir, up), (p0 + p1) * 0.5)
	var tw := root.create_tween()
	tw.tween_property(m, "albedo_color:a", 0.25, seconds * 0.25)
	tw.tween_property(m, "albedo_color:a", 0.9, seconds * 0.15)
	tw.tween_property(m, "albedo_color:a", 0.0, seconds * 0.6)
	tw.tween_callback(root.queue_free)
	return root


## Dark scorch mark on the ground that fades out slowly.
static func scorch(parent: Node, pos: Vector3, radius: float, seconds: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 0.02
	cm.radial_segments = 24
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.03, 0.025, 0.02, 0.7)
	m.albedo_texture = soft_tex()
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos + Vector3(0, 0.03, 0)
	var tw := mi.create_tween()
	tw.tween_interval(seconds * 0.6)
	tw.tween_property(m, "albedo_color:a", 0.0, seconds * 0.4)
	tw.tween_callback(mi.queue_free)


## Plays a procedural sound through the run's FxDirector Sfx, if there is one.
static func sound(tree: SceneTree, name: String, pos: Vector3, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if tree == null:
		return
	var y := tree.get_first_node_in_group("yard")
	if y == null:
		return
	var hud: Variant = y.get("hud")
	if not (hud is Node) or not is_instance_valid(hud):
		return
	var fx: Variant = (hud as Node).get("fx")
	if not (fx is Node) or not is_instance_valid(fx):
		return
	var sfx: Variant = (fx as Node).get("sfx")
	if sfx is Node and is_instance_valid(sfx) and (sfx as Node).has_method("play_3d"):
		(sfx as Node).call("play_3d", name, pos, volume_db, pitch)


# ------------------------------------------------------------ composites
## Explosive blast: fireball, flash, shockwave ring, sparks, shrapnel, smoke, scorch.
## `tint` (alpha > 0) recolours the fireball for loot-only variants.
static func explosion(parent: Node, pos: Vector3, radius: float, tint: Color = Color(0, 0, 0, 0)) -> void:
	var k := 0.65 if tint.a > 0.0 else 0.0
	var tn := Color(tint.r, tint.g, tint.b)
	var hot := Color(1.0, 0.6, 0.22).lerp(tn, k)
	flash(parent, pos + Vector3(0, 1.0, 0), hot, 12.0, radius * 3.0, 0.45)
	var dc := Color(1.0, 0.55, 0.18).lerp(tn, k)
	dome(parent, pos + Vector3(0, 0.4, 0), Color(dc.r, dc.g, dc.b, 0.85), radius * 0.75, 0.32, 4.0)
	var rc := Color(1.0, 0.8, 0.5).lerp(tn.lerp(Color.WHITE, 0.3), k)
	ring(parent, pos, Color(rc.r, rc.g, rc.b, 0.9), radius, 0.4, 0.1)
	var f0 := Color(1.0, 0.85, 0.45).lerp(tn.lerp(Color.WHITE, 0.4), k)
	var f1 := Color(0.6, 0.12, 0.02).lerp(tn.darkened(0.5), k)
	var fire := emitter(parent, pos + Vector3(0, 0.5, 0), Color(f0.r, f0.g, f0.b, 1.0), Color(f1.r, f1.g, f1.b, 0.0), 40, 0.55, 1.1, true)
	if fire:
		fire.initial_velocity_min = radius * 0.8
		fire.initial_velocity_max = radius * 2.0
		fire.damping_min = 4.0
		fire.damping_max = 8.0
		fire.scale_amount_curve = curve(1.0, 2.2)
	var shards := emitter(parent, pos + Vector3(0, 0.3, 0), Color(1.0, 0.95, 0.7, 1.0), Color(1.0, 0.4, 0.1, 0.0), 50, 0.5, 0.12, true)
	if shards:
		shards.initial_velocity_min = radius * 3.0
		shards.initial_velocity_max = radius * 5.0
		shards.gravity = Vector3(0, -18, 0)
		shards.direction = Vector3.UP
		shards.spread = 100.0
	var smoke := emitter(parent, pos + Vector3(0, 0.8, 0), Color(0.18, 0.15, 0.13, 0.75), Color(0.35, 0.33, 0.3, 0.0), 22, 2.4, 2.2, false, true)
	if smoke:
		smoke.explosiveness = 0.8
		smoke.initial_velocity_min = 1.0
		smoke.initial_velocity_max = 3.0
		smoke.gravity = Vector3(0, 1.2, 0)
		smoke.damping_min = 1.0
		smoke.damping_max = 2.0
		smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		smoke.emission_sphere_radius = radius * 0.4
		smoke.scale_amount_curve = curve(0.6, 1.8)
	scorch(parent, pos, radius * 0.55, 10.0)


## Electric burst: blue-white flash, crackling dome, ring and bolts.
static func arc_burst(parent: Node, pos: Vector3, radius: float, targets: Array) -> void:
	var c := Color(0.45, 0.9, 1.0)
	flash(parent, pos + Vector3(0, 1.2, 0), c, 14.0, radius * 3.0, 0.6)
	dome(parent, pos + Vector3(0, 0.5, 0), Color(0.4, 0.85, 1.0, 0.55), radius, 0.35, 5.0)
	ring(parent, pos, Color(0.6, 0.95, 1.0, 1.0), radius, 0.45, 0.08)
	var sp := emitter(parent, pos + Vector3(0, 0.6, 0), Color(0.9, 1.0, 1.0, 1.0), Color(0.2, 0.6, 1.0, 0.0), 60, 0.45, 0.16, true)
	if sp:
		sp.initial_velocity_min = radius * 1.5
		sp.initial_velocity_max = radius * 3.0
		sp.gravity = Vector3(0, -6, 0)
	var origin := pos + Vector3(0, 0.6, 0)
	for i in 7:
		var ang := TAU * i / 7.0 + randf() * 0.5
		var end := pos + Vector3(cos(ang), 0, sin(ang)) * radius * randf_range(0.6, 1.0) + Vector3(0, randf_range(0.1, 1.2), 0)
		bolt(parent, origin, end, c, 0.4, 0.5)
	for t in targets:
		var r := t as Robot
		if r and is_instance_valid(r):
			bolt(parent, origin, r.chest_point(), Color(0.85, 0.97, 1.0), 0.55, 0.35, 0.09)


## Crackle that clings to a stunned robot for `seconds`.
static func stun_crackle(r: Node3D, height: float, seconds: float) -> void:
	if r == null or not r.is_inside_tree():
		return
	var root := Node3D.new()
	root.name = "StunCrackle"
	root.add_to_group("fx_gadgets")
	r.add_child(root)
	root.position = Vector3(0, height, 0)
	var p := CPUParticles3D.new()
	p.amount = 26
	p.lifetime = 0.25
	p.local_coords = true
	p.mesh = _quad(0.14)
	p.material_override = particle_mat(true)
	p.color_ramp = ramp(Color(0.9, 1.0, 1.0, 1.0), Color(0.2, 0.6, 1.0, 0.0))
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.9
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 3.0
	p.gravity = Vector3.ZERO
	root.add_child(p)
	p.emitting = true
	var l := OmniLight3D.new()
	l.light_color = Color(0.45, 0.85, 1.0)
	l.light_energy = 2.5
	l.omni_range = 4.0
	root.add_child(l)
	var tw := root.create_tween().set_loops(int(seconds / 0.16))
	tw.tween_property(l, "light_energy", 0.6, 0.08)
	tw.tween_property(l, "light_energy", 2.8, 0.08)
	var kill := Timer.new()
	kill.one_shot = true
	kill.wait_time = seconds
	kill.autostart = true
	kill.timeout.connect(root.queue_free)
	root.add_child(kill)


## Ring of motes that rise around a robot (repair / coolant), lasting `seconds`.
static func aura(r: Node3D, c: Color, seconds: float, amount: int = 30, light: bool = true) -> Node3D:
	if r == null or not r.is_inside_tree():
		return null
	var root := Node3D.new()
	root.name = "GadgetAura"
	root.add_to_group("fx_gadgets")
	r.add_child(root)
	root.position = Vector3(0, 0.3, 0)
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = 1.1
	p.local_coords = false
	p.mesh = _quad(0.22)
	p.material_override = particle_mat(true)
	p.color_ramp = ramp(Color(c.r, c.g, c.b, 0.0), Color(c.r, c.g, c.b, 0.0), 0.3, Color(c.r, c.g, c.b, 1.0))
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = 1.1
	p.emission_ring_inner_radius = 0.7
	p.emission_ring_height = 0.2
	p.direction = Vector3.UP
	p.spread = 10.0
	p.initial_velocity_min = 1.2
	p.initial_velocity_max = 2.4
	p.gravity = Vector3.ZERO
	p.tangential_accel_min = 2.0
	p.tangential_accel_max = 4.0
	root.add_child(p)
	p.emitting = true
	if light:
		var l := OmniLight3D.new()
		l.light_color = c
		l.light_energy = 1.6
		l.omni_range = 4.5
		l.position = Vector3(0, 1.0, 0)
		root.add_child(l)
	var stop := Timer.new()
	stop.one_shot = true
	stop.wait_time = seconds
	stop.autostart = true
	stop.timeout.connect(func() -> void:
		p.emitting = false
		for ch in root.get_children():
			if ch is OmniLight3D:
				ch.queue_free())
	root.add_child(stop)
	var kill := Timer.new()
	kill.one_shot = true
	kill.wait_time = seconds + p.lifetime + 0.1
	kill.autostart = true
	kill.timeout.connect(root.queue_free)
	root.add_child(kill)
	return root


# ------------------------------------------------------- loot-only flair
## Signature flourish for loot-only gadgets (data/gadgets.json "loot_only"),
## played on top of the base effect they reuse so each one reads as its own
## thing: tinted ring + spark burst (Refined), a second delayed shockwave
## and flash (Legendary), and a light pillar with drifting embers (Mystic).
## Colours come from the gadget's own "color"; the rarity sets how much.
static func signature(parent: Node, pos: Vector3, id: String, radius: float = 3.0) -> void:
	if parent == null or not parent.is_inside_tree() or not GadgetDB.loot_only(id):
		return
	var c := GadgetDB.color(id)
	var t := GadgetDB.tier(id)
	var hi := c.lerp(Color.WHITE, 0.45)
	ring(parent, pos, Color(c.r, c.g, c.b, 1.0), radius * 1.1, 0.55, 0.07)
	var sp := emitter(parent, pos + Vector3(0, 0.6, 0), Color(hi.r, hi.g, hi.b, 1.0), Color(c.r, c.g, c.b, 0.0), 30 + 15 * maxi(0, t - 3), 0.6, 0.12, true)
	if sp:
		sp.initial_velocity_min = radius * 1.2
		sp.initial_velocity_max = radius * 2.4
		sp.gravity = Vector3(0, -5, 0)
		sp.direction = Vector3.UP
		sp.spread = 80.0
	if t >= 4:
		flash(parent, pos + Vector3(0, 1.5, 0), c, 8.0, radius * 2.5, 0.7)
		var tw := (parent as Node).get_tree().create_timer(0.18)
		var pref: WeakRef = weakref(parent)  # a captured freed node errors on call
		tw.timeout.connect(func() -> void:
			var par: Node = pref.get_ref()
			if par and par.is_inside_tree():
				ring(par, pos, Color(hi.r, hi.g, hi.b, 1.0), radius * 1.6, 0.7, 0.05))
	if t >= 5:
		_pillar(parent, pos, c, 1.6)
		var em := emitter(parent, pos + Vector3(0, 0.3, 0), Color(hi.r, hi.g, hi.b, 1.0), Color(c.r, c.g, c.b, 0.0), 40, 2.2, 0.1, true)
		if em:
			em.explosiveness = 0.2
			em.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
			em.emission_sphere_radius = radius * 0.6
			em.direction = Vector3.UP
			em.spread = 20.0
			em.gravity = Vector3(0, 1.4, 0)
			em.initial_velocity_min = 0.4
			em.initial_velocity_max = 1.4


## Fading vertical beam of light (Mystic gadget signature).
static func _pillar(parent: Node, pos: Vector3, c: Color, seconds: float) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.15
	cm.bottom_radius = 0.6
	cm.height = 14.0
	cm.cap_top = false
	cm.cap_bottom = false
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(c.r, c.g, c.b, 0.5)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos + Vector3(0, 7.0, 0)
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(m, "albedo_color:a", 0.0, seconds).set_ease(Tween.EASE_IN)
	tw.tween_property(mi, "scale", Vector3(0.3, 1.0, 0.3), seconds)
	tw.chain().tween_callback(mi.queue_free)
