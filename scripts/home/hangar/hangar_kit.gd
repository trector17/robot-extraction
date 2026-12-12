class_name HangarKit
extends RefCounted
## Shared look for the home hangar (shell + the four hangar stations):
## cached materials (painted steel, bare chrome, safety yellow, hazard
## stripes, glass, rubber, glows, fake light beams), procedural textures
## (hazard stripes, deck grating, wall panels, screen scanlines), small
## geometry helpers (chamfered boxes, struts, cables, rivets via MultiMesh)
## and the in-world UPGRADE plaque every hangar station carries.
##
## Materials are shared (never tint them in place: call mat() for a key, or
## make your own copy).

static var _mats: Dictionary = {}
static var _tex: Dictionary = {}

const STEEL := Color(0.62, 0.64, 0.68)
const GUNMETAL := Color(0.2, 0.21, 0.24)
const PAINT := Color(0.26, 0.3, 0.36)
const YELLOW := Color(0.95, 0.68, 0.1)
const RUBBER := Color(0.06, 0.06, 0.065)
const CYAN := Color(0.35, 0.9, 1.0)
const AMBER := Color(1.0, 0.62, 0.18)
const GREEN := Color(0.4, 1.0, 0.5)
const RED := Color(1.0, 0.25, 0.2)


# --------------------------------------------------------------- materials
## Shared material by key: steel, chrome, gunmetal, paint, dark, yellow,
## hazard, rubber, glass, grate, panel, floor, glow_cyan/amber/green/red/white,
## beam (additive light cone), screen.
static func mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	match key:
		"steel":
			m.albedo_color = STEEL
			m.metallic = 0.85
			m.roughness = 0.32
			SurfaceMats.detail(m, 0.8, true, 0.2)
			m.metallic = 0.85
		"chrome":
			m.albedo_color = Color(0.85, 0.87, 0.9)
			m.metallic = 1.0
			m.roughness = 0.12
		"gunmetal":
			m.albedo_color = GUNMETAL
			m.metallic = 0.7
			m.roughness = 0.45
			SurfaceMats.detail(m, 0.7, true, 0.3)
		"paint":
			m.albedo_color = PAINT
			m.metallic = 0.3
			m.roughness = 0.55
			m.clearcoat_enabled = true
			m.clearcoat = 0.4
			SurfaceMats.detail(m, 0.6, true, 0.25)
		"dark":
			m.albedo_color = Color(0.1, 0.105, 0.12)
			m.metallic = 0.5
			m.roughness = 0.6
			SurfaceMats.detail(m, 0.6, true, 0.3)
		"yellow":
			m.albedo_color = YELLOW
			m.metallic = 0.2
			m.roughness = 0.45
			m.clearcoat_enabled = true
			m.clearcoat = 0.5
			SurfaceMats.detail(m, 0.9, true, 0.2)
		"hazard":
			m.albedo_texture = hazard_tex()
			m.metallic = 0.2
			m.roughness = 0.5
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * 1.4
		"rubber":
			m.albedo_color = RUBBER
			m.roughness = 0.85
		"glass":
			m.albedo_color = Color(0.6, 0.85, 1.0, 0.12)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.metallic = 0.3
			m.roughness = 0.04
			m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
			m.rim_enabled = true
			m.rim = 0.6
			m.rim_tint = 0.2
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"grate":
			m.albedo_texture = grate_tex()
			m.normal_enabled = true
			m.normal_texture = grate_normal()
			m.normal_scale = 0.8
			m.metallic = 0.75
			m.roughness = 0.45
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * 1.6
		"panel":
			m.albedo_texture = panel_tex()
			m.normal_enabled = true
			m.normal_texture = panel_normal()
			m.normal_scale = 0.7
			m.metallic = 0.45
			m.roughness = 0.55
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * 0.5
		"floor":
			m.albedo_texture = floor_tex()
			m.normal_enabled = true
			m.normal_texture = SurfaceMats.ground_normal()
			m.normal_scale = 0.25
			m.roughness = 0.5
			m.metallic = 0.1
			m.clearcoat_enabled = true
			m.clearcoat = 0.3
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_scale = Vector3.ONE * 0.25
		"glow_cyan":
			return _glow(key, CYAN, 2.4)
		"glow_amber":
			return _glow(key, AMBER, 2.4)
		"glow_green":
			return _glow(key, GREEN, 2.4)
		"glow_red":
			return _glow(key, RED, 2.6)
		"glow_white":
			return _glow(key, Color(0.9, 0.95, 1.0), 3.0)
		"beam":
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_texture = beam_tex()
			m.albedo_color = Color(0.85, 0.95, 1.0, 0.22)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		"screen":
			m.albedo_texture = scan_tex()
			m.albedo_color = Color(0.2, 0.6, 0.75)
			m.emission_enabled = true
			m.emission_texture = scan_tex()
			m.emission = Color(0.15, 0.55, 0.7)
			m.emission_energy_multiplier = 0.7
			m.roughness = 0.1
		_:
			m.albedo_color = Color.MAGENTA
	_mats[key] = m
	return m


static func _glow(key: String, c: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	_mats[key] = m
	return m


## A fresh glow material (for things that pulse: don't animate shared ones).
static func glow(c: Color, energy: float = 2.4) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


## Painted steel in any colour (cached per colour).
static func painted(c: Color) -> Material:
	var key := "p_" + c.to_html(false)
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = 0.3
	m.roughness = 0.5
	m.clearcoat_enabled = true
	m.clearcoat = 0.4
	SurfaceMats.detail(m, 0.8, true, 0.2)
	_mats[key] = m
	return m


# ---------------------------------------------------------------- textures
static func _img_tex(key: String, build: Callable) -> Texture2D:
	if not _tex.has(key):
		var img: Image = build.call()
		img.generate_mipmaps()
		_tex[key] = ImageTexture.create_from_image(img)
	return _tex[key]


static func hazard_tex() -> Texture2D:
	return _img_tex("hazard", func() -> Image:
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		for y in n:
			for x in n:
				var band := int(floor(float(x + y) / 16.0)) % 2
				var c := Color(0.95, 0.7, 0.08) if band == 0 else Color(0.06, 0.06, 0.07)
				var wear := rng.randf()
				if wear > 0.93:
					c = c.lerp(Color(0.45, 0.45, 0.45), 0.6)
				img.set_pixel(x, y, c.darkened(rng.randf() * 0.12))
		return img)


static func _grate_height(x: int, y: int, n: int) -> float:
	# Diamond tread plate: raised lozenges on a flat plate.
	var cell := 16
	var cx := float(x % cell) - cell / 2.0
	var cy := float(y % cell) - cell / 2.0
	var flip := ((x / cell) + (y / cell)) % 2 == 0
	var u := cx * 0.7 + cy * 0.7 if flip else cx * 0.7 - cy * 0.7
	var v := -cx * 0.7 + cy * 0.7 if flip else cx * 0.7 + cy * 0.7
	return 1.0 if absf(u) < 1.6 and absf(v) < 5.5 else 0.0


static func grate_tex() -> Texture2D:
	return _img_tex("grate", func() -> Image:
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		for y in n:
			for x in n:
				var h := _grate_height(x, y, n)
				var g := 0.34 + h * 0.12 + rng.randf() * 0.05
				img.set_pixel(x, y, Color(g, g, g * 1.04))
		return img)


static func grate_normal() -> Texture2D:
	return _img_tex("grate_n", func() -> Image:
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var h := _grate_height(x, y, n)
				img.set_pixel(x, y, Color(h, h, h))
		img.bump_map_to_normal_map(4.0)
		return img)


static func _panel_height(x: int, y: int) -> float:
	# 128 px = 2 m wall panel: a seam frame, inset field and a rivet row.
	var px := x % 128
	var py := y % 128
	if px < 2 or py < 2:
		return 0.0
	if px < 10 or px > 118 or py < 10 or py > 118:
		var rx := (px - 6) % 16
		if (py < 10 or py > 118) and absi(rx - 8) <= 1 and absi((py % 120) - 6) <= 1:
			return 1.0
		return 0.75
	return 0.5


static func panel_tex() -> Texture2D:
	return _img_tex("panel", func() -> Image:
		var n := 128
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var base := Color(0.2, 0.215, 0.24)
		for y in n:
			for x in n:
				var h := _panel_height(x, y)
				var c := base.lightened(h * 0.12) if h > 0.0 else Color(0.06, 0.06, 0.07)
				# Vertical streaks (brushed + drip grime).
				c = c.darkened(absf(sin(float(x) * 0.71)) * 0.04 + (0.1 if rng.randf() > 0.985 else 0.0))
				if y > 100:
					c = c.darkened(float(y - 100) / 28.0 * 0.18)
				img.set_pixel(x, y, c)
		return img)


static func panel_normal() -> Texture2D:
	return _img_tex("panel_n", func() -> Image:
		var n := 128
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var h := _panel_height(x, y)
				img.set_pixel(x, y, Color(h, h, h))
		img.bump_map_to_normal_map(3.0)
		return img)


static func floor_tex() -> Texture2D:
	return _img_tex("floor", func() -> Image:
		# Sealed concrete, 4 m per tile, with saw-cut joints and oil stains.
		var n := 256
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var noise := FastNoiseLite.new()
		noise.seed = 3
		noise.frequency = 0.035
		var stain := FastNoiseLite.new()
		stain.seed = 9
		stain.frequency = 0.012
		for y in n:
			for x in n:
				var v := 0.25 + noise.get_noise_2d(x, y) * 0.035
				var s := stain.get_noise_2d(x, y)
				if s > 0.35:
					v -= (s - 0.35) * 0.25
				if x % 128 < 2 or y % 128 < 2:
					v = 0.13
				img.set_pixel(x, y, Color(v, v * 1.01, v * 1.04))
		return img)


static func scan_tex() -> Texture2D:
	return _img_tex("scan", func() -> Image:
		var img := Image.create(8, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			var v := 0.55 + (0.45 if y % 4 < 2 else 0.0)
			for x in 8:
				img.set_pixel(x, y, Color(v, v, v))
		return img)


static func beam_tex() -> Texture2D:
	return _img_tex("beam", func() -> Image:
		# Vertical fade: bright at the lamp (top of a cylinder's UV), gone at the floor.
		var img := Image.create(4, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			var a := pow(1.0 - float(y) / 63.0, 1.6)
			for x in 4:
				img.set_pixel(x, y, Color(1, 1, 1, a))
		return img)


# ----------------------------------------------------------------- geometry
static func box(parent: Node3D, size: Vector3, pos: Vector3, m: Variant, rot: Vector3 = Vector3.ZERO, bevel: float = -1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = MeshKit.bevel_box(size, bevel if bevel >= 0.0 else minf(minf(minf(size.x, size.y), size.z) * 0.15, 0.05))
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat(m) if m is String else m
	parent.add_child(mi)
	return mi


## Plain (unbevelled) box: flat decals, glows, thin strips.
static func flat(parent: Node3D, size: Vector3, pos: Vector3, m: Variant, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat(m) if m is String else m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func cyl(parent: Node3D, r: float, h: float, pos: Vector3, m: Variant, rot: Vector3 = Vector3.ZERO, segs: int = 20, top_r: float = -1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.bottom_radius = r
	cm.top_radius = r if top_r < 0.0 else top_r
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = cm
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat(m) if m is String else m
	parent.add_child(mi)
	return mi


static func torus(parent: Node3D, inner: float, outer: float, pos: Vector3, m: Variant, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = inner
	tm.outer_radius = outer
	tm.rings = 32
	tm.ring_segments = 8
	mi.mesh = tm
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat(m) if m is String else m
	parent.add_child(mi)
	return mi


static func sphere(parent: Node3D, r: float, pos: Vector3, m: Variant) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 16
	sm.rings = 8
	mi.mesh = sm
	mi.position = pos
	mi.material_override = mat(m) if m is String else m
	parent.add_child(mi)
	return mi


## A square bar from a to b (local coordinates of parent).
static func strut(parent: Node3D, a: Vector3, b: Vector3, thick: float, m: Variant) -> MeshInstance3D:
	var d := b - a
	var mi := box(parent, Vector3(thick, d.length(), thick), (a + b) / 2.0, m)
	if d.length() > 0.001:
		var up := d.normalized()
		var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT).normalized()
		mi.basis = Basis(side, up, side.cross(up)).orthonormalized()
	return mi


## A sagging cable from a to b made of short rubber segments.
static func cable(parent: Node3D, a: Vector3, b: Vector3, sag: float = 0.3, r: float = 0.025, m: Variant = "rubber", segs: int = 8) -> void:
	var prev := a
	for i in range(1, segs + 1):
		var t := float(i) / segs
		var p := a.lerp(b, t) + Vector3(0, -sag * 4.0 * t * (1.0 - t), 0)
		var mi := cyl(parent, r, prev.distance_to(p) + r, (prev + p) / 2.0, m, Vector3.ZERO, 6)
		var d := (p - prev).normalized()
		if d.length() > 0.5:
			var side := d.cross(Vector3.FORWARD if absf(d.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT).normalized()
			mi.basis = Basis(side, d, side.cross(d)).orthonormalized()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		prev = p


## Rivet heads at `points` (local), facing along `normal`, as one MultiMesh.
static func rivets(parent: Node3D, points: Array, normal: Vector3 = Vector3.BACK, r: float = 0.018, m: Variant = "chrome") -> MultiMeshInstance3D:
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r
	sm.radial_segments = 8
	sm.rings = 3
	sm.is_hemisphere = true
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = sm
	mm.instance_count = points.size()
	var up := normal.normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT).normalized()
	var basis := Basis(side, up, side.cross(up)).orthonormalized()
	for i in points.size():
		mm.set_instance_transform(i, Transform3D(basis, points[i]))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat(m) if m is String else m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)
	return mmi


## Fake spotlight: an additive cone from `top` down to the floor (no light).
static func beam(parent: Node3D, top: Vector3, height: float, radius: float) -> MeshInstance3D:
	var mi := cyl(parent, radius, height, top - Vector3(0, height / 2.0, 0), "beam", Vector3.ZERO, 24, radius * 0.12)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func label(parent: Node3D, pos: Vector3, text: String, color: Color = Color.WHITE, size: int = 40, pixel: float = 0.004) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = pixel
	l.modulate = color
	l.outline_size = 6
	l.outline_modulate = Color(0, 0, 0, 0.8)
	l.position = pos
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(l)
	return l


## A screw-down nameplate: dark bevelled plate, steel border, glowing edge.
static func plate(parent: Node3D, size: Vector2, pos: Vector3, text: String, color: Color = AMBER, font: int = 64, rot_y: float = 0.0) -> Label3D:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = rot_y
	parent.add_child(root)
	box(root, Vector3(size.x + 0.08, size.y + 0.08, 0.05), Vector3(0, 0, -0.01), "steel")
	box(root, Vector3(size.x, size.y, 0.06), Vector3.ZERO, "dark")
	flat(root, Vector3(size.x - 0.06, 0.015, 0.005), Vector3(0, -size.y / 2.0 + 0.05, 0.032), glow(color, 2.0))
	rivets(root, [Vector3(-size.x / 2.0 + 0.04, size.y / 2.0 - 0.04, 0.03), Vector3(size.x / 2.0 - 0.04, size.y / 2.0 - 0.04, 0.03),
		Vector3(-size.x / 2.0 + 0.04, -size.y / 2.0 + 0.04, 0.03), Vector3(size.x / 2.0 - 0.04, -size.y / 2.0 + 0.04, 0.03)], Vector3.BACK, 0.014)
	var l := label(root, Vector3(0, 0.01, 0.035), text, color, font, 0.004)
	l.name = "Text"
	return l


# ------------------------------------------------------------ upgrade plaque
## Text for a station's next upgrade: next level name + what it gives,
## cost and pilot level gate (all from data/home/home_base.json).
static func upgrade_text(id: String, effect: Callable = Callable()) -> String:
	var lv := HomeBase.station_level(id)
	var cur := HomeBase.level_def(id, lv)
	var nm := String(cur.get("name", ""))
	var head := "%s%s" % [String(HomeBase.station_def(id).get("name", id)).to_upper(), ("  " + nm.to_upper()) if nm != "" else ""]
	if lv >= HomeBase.max_station_level(id):
		return "%s\nFULLY UPGRADED" % head
	var nd := HomeBase.level_def(id, lv + 1)
	var lines: Array[String] = [head, "UPGRADE >  %s" % String(nd.get("name", "Lv %d" % (lv + 1))).to_upper()]
	if effect.is_valid():
		lines.append(String(effect.call(nd)))
	lines.append(HomeBase.cost_text(nd.get("cost", {})))
	lines.append("Needs pilot Lv %d" % int(nd.get("level", 1)))
	return "\n".join(lines)


## In-world upgrade plaque on a little post: shows upgrade_text(); clicking it
## (while focused on the station) calls slot.try_build(). Returns the clickable
## (payload = the Label3D, refresh with refresh_plaque()).
static func upgrade_plaque(slot: HomeStationSlot, parent: Node3D, pos: Vector3, rot_y: float = 0.0, effect: Callable = Callable(), post: bool = true) -> HubClickable:
	var root := Node3D.new()
	root.name = "UpgradePlaque"
	root.position = pos
	root.rotation.y = rot_y
	parent.add_child(root)
	if post:
		cyl(root, 0.05, 1.1, Vector3(0, 0.55, -0.04), "gunmetal")
		box(root, Vector3(0.34, 0.06, 0.34), Vector3(0, 0.03, -0.04), "dark")
	var face := Node3D.new()
	face.position = Vector3(0, 1.35 if post else 0.0, 0)
	face.rotation.x = -0.25 if post else 0.0
	root.add_child(face)
	box(face, Vector3(0.84, 0.6, 0.05), Vector3(0, 0, -0.02), "steel")
	var bg := box(face, Vector3(0.78, 0.54, 0.05), Vector3(0, 0, 0.0), "dark")
	var maxed := HomeBase.station_level(slot.station_id) >= HomeBase.max_station_level(slot.station_id)
	var why := HomeBase.build_block_reason(slot.station_id)
	var edge := flat(face, Vector3(0.78, 0.02, 0.01), Vector3(0, 0.26, 0.03), glow(GREEN if why == "" else (CYAN if maxed else AMBER), 2.4))
	var l := label(face, Vector3(0, 0.0, 0.03), upgrade_text(slot.station_id, effect), Color(0.9, 0.95, 1.0), 30, 0.0021)
	l.name = "Text"
	l.line_spacing = -4
	var tip := "Fully upgraded" if maxed else ("Upgrade %s (%s)" % [slot.display_name(), why if why != "" else HomeBase.cost_text(HomeBase.next_cost(slot.station_id))])
	var c := HubClickable.make(face, Vector3(0.84, 0.6, 0.12), Vector3.ZERO, tip, func(_b: int, _p: Vector3) -> void:
		if HomeBase.station_level(slot.station_id) >= HomeBase.max_station_level(slot.station_id):
			if slot.hub:
				slot.hub.announce("%s is fully upgraded" % slot.display_name(), 2.0, HubUI.CYAN)
			return
		slot.try_build())
	c.highlight = bg
	c.highlight_color = GREEN if why == "" else AMBER
	c.payload = l
	c.set_meta("edge", edge)
	return c


static func refresh_plaque(c: HubClickable, id: String, effect: Callable = Callable()) -> void:
	if c == null or not is_instance_valid(c):
		return
	(c.payload as Label3D).text = upgrade_text(id, effect)


# ------------------------------------------------------------- robot arms
## An industrial robot arm on a floor (or ceiling) mount: base, yaw turret,
## shoulder, upper arm with a hydraulic ram, elbow, forearm and a tool head.
## Bend with rotation.x on "shoulder"/"elbow" (positive leans toward local
## +Z), turn with rotation.y on "yaw". "tip" is the tool point, "glow" its
## own (animatable) emissive material. tool: torch | gripper | probe.
static func robot_arm(parent: Node3D, pos: Vector3, upper: float = 1.1, fore: float = 0.95, tool: String = "torch",
		body: Variant = "yellow", tip_color: Color = Color(0.5, 0.8, 1.0)) -> Dictionary:
	var root := Node3D.new()
	root.name = "Arm"
	root.position = pos
	parent.add_child(root)
	cyl(root, 0.26, 0.1, Vector3(0, 0.05, 0), "dark", Vector3.ZERO, 16)
	cyl(root, 0.2, 0.16, Vector3(0, 0.16, 0), "gunmetal", Vector3.ZERO, 16)
	rivets(root, [Vector3(0.21, 0.1, 0), Vector3(-0.21, 0.1, 0), Vector3(0, 0.1, 0.21), Vector3(0, 0.1, -0.21)], Vector3.UP, 0.02)
	var yaw := Node3D.new()
	yaw.name = "Yaw"
	yaw.position.y = 0.24
	root.add_child(yaw)
	box(yaw, Vector3(0.32, 0.26, 0.34), Vector3(0, 0.13, 0), body)
	cyl(yaw, 0.12, 0.42, Vector3(0, 0.3, 0), "gunmetal", Vector3(0, 0, PI / 2), 14)
	var shoulder := Node3D.new()
	shoulder.name = "Shoulder"
	shoulder.position.y = 0.3
	yaw.add_child(shoulder)
	box(shoulder, Vector3(0.17, upper, 0.19), Vector3(0, upper / 2.0, 0), body)
	box(shoulder, Vector3(0.18, upper * 0.5, 0.02), Vector3(0, upper * 0.45, 0.1), "hazard")
	# Hydraulic ram along the upper arm.
	cyl(shoulder, 0.035, upper * 0.55, Vector3(0.13, upper * 0.32, 0), "gunmetal", Vector3.ZERO, 8)
	cyl(shoulder, 0.022, upper * 0.4, Vector3(0.13, upper * 0.68, 0), "chrome", Vector3.ZERO, 8)
	var elbow := Node3D.new()
	elbow.name = "Elbow"
	elbow.position.y = upper
	shoulder.add_child(elbow)
	cyl(elbow, 0.1, 0.3, Vector3.ZERO, "gunmetal", Vector3(0, 0, PI / 2), 14)
	box(elbow, Vector3(0.13, fore, 0.14), Vector3(0, fore / 2.0, 0), body)
	cable(elbow, Vector3(-0.09, -0.25, 0.0), Vector3(-0.08, fore * 0.7, 0.0), 0.06, 0.016, "rubber", 5)
	var wrist := Node3D.new()
	wrist.name = "Wrist"
	wrist.position.y = fore
	elbow.add_child(wrist)
	sphere(wrist, 0.075, Vector3.ZERO, "chrome")
	var g := glow(tip_color, 0.4)
	var tip := Node3D.new()
	tip.name = "Tip"
	match tool:
		"gripper":
			box(wrist, Vector3(0.2, 0.08, 0.12), Vector3(0, 0.08, 0), "gunmetal")
			for sx in [-0.07, 0.07]:
				box(wrist, Vector3(0.03, 0.16, 0.06), Vector3(sx, 0.19, 0), "steel")
			flat(wrist, Vector3(0.05, 0.02, 0.05), Vector3(0, 0.13, 0), g)
			tip.position.y = 0.26
		"probe":
			cyl(wrist, 0.05, 0.16, Vector3(0, 0.1, 0), "gunmetal", Vector3.ZERO, 10)
			cyl(wrist, 0.012, 0.2, Vector3(0, 0.28, 0), "chrome", Vector3.ZERO, 6)
			sphere(wrist, 0.03, Vector3(0, 0.38, 0), g)
			tip.position.y = 0.4
		_:
			cyl(wrist, 0.055, 0.14, Vector3(0, 0.08, 0), "gunmetal", Vector3.ZERO, 10)
			cyl(wrist, 0.04, 0.16, Vector3(0, 0.23, 0), "steel", Vector3.ZERO, 10, 0.015)
			sphere(wrist, 0.03, Vector3(0, 0.32, 0), g)
			tip.position.y = 0.33
	wrist.add_child(tip)
	return {"root": root, "yaw": yaw, "shoulder": shoulder, "elbow": elbow, "wrist": wrist, "tip": tip, "glow": g}
