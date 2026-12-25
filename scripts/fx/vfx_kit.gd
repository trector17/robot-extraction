class_name VfxKit
extends RefCounted
## Shared procedural VFX textures and one-shot effect pieces used by WorldFx
## (impacts, explosions) and CombatFx (muzzle flashes). Everything is
## generated in code (gradients and noise), so there are no image assets.
##
##   soft_dot()       round falloff sprite (sparks, glows)
##   smoke_puff()     noisy soft puff sprite (smoke, dust, fireballs)
##   flash_star()     four-point muzzle flash sprite
##   scorch()         dark burn mark for decals
##   flash_quad(...)  a billboard glow that pops and fades
##   puffs(...)       a burst of billowing puffs (dust, smoke, fireball)
##   debris(...)      tumbling dark chunks that fall under gravity
##   scorch_mark(...) a fading ground decal

static var _tex := {}
static var _decals: Array = []
const MAX_DECALS := 24


static func soft_dot() -> Texture2D:
	if not _tex.has("dot"):
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.35, Color(1, 1, 1, 0.55))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_tex["dot"] = t
	return _tex["dot"]


## One billow of smoke with an uneven, eaten-into outline (baked by
## tools/textures/bake_smoke.py), so a cloud never reads as stacked discs.
static func smoke_puff() -> Texture2D:
	return preload("res://art/fx/smoke_puff.webp")


## Steam and thin smoke: drawn-out wisps that rise, spread, turn slowly and
## fade out. Four sprites from one sheet, one draw call, no lights. `size` is
## the width of a grown wisp in metres; low quality runs half as many. The
## caller places it and may set `emitting`.
static func steam(amount: int, lifetime: float, size: float, alpha: float, speed: float,
		c: Color = Color(0.86, 0.9, 0.96)) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var detailed := PostFX.detail_textures()
	p.amount = amount if detailed else maxi(3, amount / 2)
	p.lifetime = lifetime
	p.lifetime_randomness = 0.35
	p.preprocess = lifetime
	var q := QuadMesh.new()
	q.size = Vector2(size, size * 1.35)
	p.mesh = q
	p.material_override = _steam_mat(detailed)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.direction = Vector3.UP
	p.spread = 9.0
	p.initial_velocity_min = speed * 0.7
	p.initial_velocity_max = speed * 1.25
	p.damping_min = speed * 0.25 / lifetime
	p.damping_max = speed * 0.5 / lifetime
	p.gravity = Vector3(speed * 0.10, 0, speed * 0.05) / lifetime
	p.angle_min = -28.0
	p.angle_max = 28.0
	p.angular_velocity_min = -11.0
	p.angular_velocity_max = 11.0
	p.anim_offset_min = 0.0
	p.anim_offset_max = 1.0
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.15
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.22))
	grow.add_point(Vector2(0.35, 0.62))
	grow.add_point(Vector2(1, 1.0))
	p.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.18, 0.55, 1.0])
	fade.colors = PackedColorArray([Color(c, 0.0), Color(c, alpha), Color(c, alpha * 0.55), Color(c, 0.0)])
	p.color_ramp = fade
	return p


static func _steam_mat(detailed: bool) -> StandardMaterial3D:
	var key := "steam_mat" + ("" if detailed else "_low")
	if not _tex.has(key):
		var m := alpha_mat(preload("res://art/fx/steam_wisps.webp"))
		m.particles_anim_h_frames = 2
		m.particles_anim_v_frames = 2
		m.particles_anim_loop = false
		# Fade where a wisp meets a wall or a pot instead of cutting a line.
		m.proximity_fade_enabled = detailed
		m.proximity_fade_distance = 0.25
		_tex[key] = m
	return _tex[key]


static func flash_star() -> Texture2D:
	if not _tex.has("star"):
		var size := 64
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		for y in size:
			for x in size:
				var p := Vector2(x - size * 0.5 + 0.5, y - size * 0.5 + 0.5) / (size * 0.5)
				var r := p.length()
				var core := clampf(1.0 - r * 2.2, 0.0, 1.0)
				var rays := maxf(clampf(1.0 - absf(p.x) * 9.0, 0.0, 1.0) * clampf(1.0 - absf(p.y), 0.0, 1.0),
					clampf(1.0 - absf(p.y) * 9.0, 0.0, 1.0) * clampf(1.0 - absf(p.x), 0.0, 1.0))
				var a := clampf(core + rays * 0.9 + clampf(1.0 - r, 0.0, 1.0) * 0.25, 0.0, 1.0)
				img.set_pixel(x, y, Color(1, 1, 1, a))
		img.generate_mipmaps()
		_tex["star"] = ImageTexture.create_from_image(img)
	return _tex["star"]


static func scorch() -> Texture2D:
	if not _tex.has("scorch"):
		var size := 128
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		var n := FastNoiseLite.new()
		n.frequency = 0.06
		n.fractal_octaves = 4
		n.seed = 11
		for y in size:
			for x in size:
				var p := Vector2(x - size * 0.5 + 0.5, y - size * 0.5 + 0.5)
				var d := p.length() / (size * 0.5)
				var nv := n.get_noise_2d(x, y) * 0.5 + 0.5
				var a := clampf((1.0 - d) * 1.6 - 0.25 + (nv - 0.5) * 0.9, 0.0, 0.92)
				img.set_pixel(x, y, Color(0.04, 0.035, 0.03, a))
		img.generate_mipmaps()
		_tex["scorch"] = ImageTexture.create_from_image(img)
	return _tex["scorch"]


static func additive_mat(c: Color, tex: Texture2D, energy: float = 3.0, billboard: int = BaseMaterial3D.BILLBOARD_ENABLED) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = tex
	m.albedo_color = c
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = billboard
	m.billboard_keep_scale = true
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	m.disable_receive_shadows = true
	m.no_depth_test = false
	return m


static func alpha_mat(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = tex
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.disable_receive_shadows = true
	return m


static func _free_after(n: Node, seconds: float) -> void:
	if n.is_inside_tree():
		n.get_tree().create_timer(seconds, false).timeout.connect(n.queue_free)


## Billboard glow that pops to `size` and fades over `time`.
static func flash_quad(parent: Node, pos: Vector3, c: Color, size: float, time: float, tex: Texture2D = null) -> MeshInstance3D:
	if parent == null or not parent.is_inside_tree():
		return null
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	mi.mesh = q
	var m := additive_mat(c, tex if tex else soft_dot(), 4.0)
	m.vertex_color_use_as_albedo = false
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos
	mi.scale = Vector3.ONE * 0.4
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3.ONE, time * 0.35).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, time).set_ease(Tween.EASE_IN)
	tw.tween_property(m, "emission_energy_multiplier", 0.0, time)
	_free_after(mi, time + 0.05)
	return mi


## Burst of billowing puffs. `ramp` colours over life (alpha fades out).
static func puffs(parent: Node, pos: Vector3, amount: int, lifetime: float, ramp: Gradient,
		speed: float = 2.0, size: float = 1.0, rise: float = 0.8, additive: bool = false) -> CPUParticles3D:
	if parent == null or not parent.is_inside_tree():
		return null
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = amount
	p.lifetime = lifetime
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	p.mesh = q
	if additive:
		var am := additive_mat(Color.WHITE, smoke_puff(), 2.5, BaseMaterial3D.BILLBOARD_PARTICLES)
		p.material_override = am
	else:
		p.material_override = alpha_mat(smoke_puff())
	p.direction = Vector3.UP
	p.spread = 90.0
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.damping_min = speed * 0.8
	p.damping_max = speed * 1.2
	p.gravity = Vector3(0, rise, 0)
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.angular_velocity_min = -30.0
	p.angular_velocity_max = 30.0
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.3
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.35))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(1, 1.7))
	p.scale_amount_curve = curve
	p.color_ramp = ramp
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.3 * size
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	_free_after(p, lifetime + 0.2)
	return p


static func debris(parent: Node, pos: Vector3, amount: int, c: Color, speed: float = 8.0) -> CPUParticles3D:
	if parent == null or not parent.is_inside_tree():
		return null
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = 1.4
	var bm := BoxMesh.new()
	bm.size = Vector3(0.14, 0.08, 0.2)
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = 0.6
	m.roughness = 0.5
	m.emission_enabled = true
	m.emission = Color(1.0, 0.45, 0.1)
	m.emission_energy_multiplier = 0.6
	bm.material = m
	p.mesh = bm
	p.direction = Vector3.UP
	p.spread = 75.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -16, 0)
	p.angular_velocity_min = -400.0
	p.angular_velocity_max = 400.0
	p.particle_flag_rotate_y = true
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.8
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	_free_after(p, 1.6)
	return p


## Burn mark projected down onto whatever is below `pos`. Old marks are
## recycled past MAX_DECALS.
static func scorch_mark(parent: Node, pos: Vector3, radius: float, life: float = 20.0) -> Decal:
	if parent == null or not parent.is_inside_tree():
		return null
	var d := Decal.new()
	d.texture_albedo = scorch()
	d.size = Vector3(radius * 2.0, 3.0, radius * 2.0)
	d.upper_fade = 0.3
	d.lower_fade = 0.3
	d.cull_mask = 1
	parent.add_child(d)
	d.global_position = pos
	d.rotation.y = randf() * TAU
	var tw := d.create_tween()
	tw.tween_interval(life * 0.7)
	tw.tween_property(d, "albedo_mix", 0.0, life * 0.3)
	tw.tween_callback(d.queue_free)
	_decals = _decals.filter(func(x: Variant) -> bool: return is_instance_valid(x))
	_decals.append(d)
	while _decals.size() > MAX_DECALS:
		var old: Variant = _decals.pop_front()
		if is_instance_valid(old):
			(old as Node).queue_free()
	return d


static func fire_ramp() -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.92, 0.6, 1.0))
	g.add_point(0.3, Color(1.0, 0.6, 0.15, 0.95))
	g.add_point(0.6, Color(0.45, 0.16, 0.06, 0.7))
	g.set_color(g.get_point_count() - 1, Color(0.08, 0.07, 0.07, 0.0))
	return g


static func smoke_ramp(dark: float = 0.15, alpha: float = 0.6) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(dark, dark * 0.95, dark * 0.9, alpha))
	g.set_color(1, Color(dark * 2.0, dark * 1.9, dark * 1.8, 0.0))
	return g


static func dust_ramp(c: Color) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(c.r, c.g, c.b, 0.55))
	g.set_color(1, Color(c.r, c.g, c.b, 0.0))
	return g
