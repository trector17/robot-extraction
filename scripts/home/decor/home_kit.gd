class_name HomeKit
extends RefCounted
## Shared look for the home quarters: cached materials (lacquered wood,
## brushed steel, chrome, rubber, woven fabric, glass, glow) with small
## procedural textures, and one-line mesh helpers that use them. Stations
## and decor items all build from here so the room reads as one set and
## materials/meshes are shared.

static var _mats: Dictionary = {}
static var _tex: Dictionary = {}


# ---------------------------------------------------------------- textures
static func _noise(seed: int, freq: float) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.frequency = freq
	n.fractal_octaves = 3
	return n


## Wood grain: long wavy streaks along +U with a few darker rings.
static func wood_tex() -> Array:
	if _tex.has("wood"):
		return _tex["wood"]
	var w := 128
	var h := 512
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var hgt := Image.create(w, h, false, Image.FORMAT_RGB8)
	var n := _noise(7, 0.02)
	for y in h:
		for x in w:
			var warp := n.get_noise_2d(x * 0.6, y * 0.15) * 9.0
			var g := 0.5 + 0.5 * sin((x + warp) * 0.55)
			g = pow(g, 3.0)
			var fine := n.get_noise_2d(x * 4.0, y * 0.4) * 0.5 + 0.5
			var v := clampf(0.78 + 0.16 * fine - 0.3 * g, 0.0, 1.0)
			img.set_pixel(x, y, Color(v, v * 0.93, v * 0.86))
			var hv := clampf(0.6 - 0.4 * g + 0.1 * fine, 0.0, 1.0)
			hgt.set_pixel(x, y, Color(hv, hv, hv))
	img.generate_mipmaps()
	hgt.bump_map_to_normal_map(2.0)
	hgt.generate_mipmaps()
	var out := [ImageTexture.create_from_image(img), ImageTexture.create_from_image(hgt)]
	_tex["wood"] = out
	return out


## Brushed metal: fine horizontal streaks and a few scratches.
static func brushed_tex() -> Array:
	if _tex.has("brushed"):
		return _tex["brushed"]
	var s := 256
	var img := Image.create(s, s, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var rows: Array[float] = []
	for y in s:
		rows.append(rng.randf())
	for y in s:
		for x in s:
			var v := 0.82 + 0.12 * rows[(y + int(x / 64.0)) % s] + 0.04 * rng.randf()
			img.set_pixel(x, y, Color(v, v, v))
	for i in 18:
		var x0 := rng.randi_range(0, s - 1)
		var y0 := rng.randi_range(0, s - 1)
		var ln := rng.randi_range(10, 50)
		var dy := rng.randf_range(-0.4, 0.4)
		for k in ln:
			var px := (x0 + k) % s
			var py := posmod(int(y0 + k * dy), s)
			img.set_pixel(px, py, Color(1, 1, 1))
	img.generate_mipmaps()
	var hgt := img.duplicate() as Image
	hgt.clear_mipmaps()
	hgt.bump_map_to_normal_map(1.0)
	hgt.generate_mipmaps()
	var out := [ImageTexture.create_from_image(img), ImageTexture.create_from_image(hgt)]
	_tex["brushed"] = out
	return out


## Clean glossy enamel (appliances): no grime, a light clearcoat.
static func enamel(c: Color) -> StandardMaterial3D:
	var key := "enamel_%s" % c.to_html()
	if _mats.has(key):
		return _mats[key]
	var m := _base(key, c, 0.3, 0.05)
	m.clearcoat_enabled = true
	m.clearcoat = 0.5
	m.clearcoat_roughness = 0.2
	return m


## Woven fabric: a tight over-under weave with soft fuzz.
static func weave_tex() -> Array:
	if _tex.has("weave"):
		return _tex["weave"]
	var s := 64
	var img := Image.create(s, s, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for y in s:
		for x in s:
			var cell := (int(x / 4.0) + int(y / 4.0)) % 2
			var along := float(x % 4) / 3.0 if cell == 0 else float(y % 4) / 3.0
			var v := 0.78 + 0.18 * sin(along * PI) + rng.randf_range(-0.05, 0.05)
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	var hgt := img.duplicate() as Image
	hgt.clear_mipmaps()
	hgt.bump_map_to_normal_map(3.0)
	hgt.generate_mipmaps()
	var out := [ImageTexture.create_from_image(img), ImageTexture.create_from_image(hgt)]
	_tex["weave"] = out
	return out


## Perforated pegboard: a grid of round holes (white board, dark holes).
static func pegboard_tex() -> Texture2D:
	if _tex.has("peg"):
		return _tex["peg"]
	var s := 64
	var img := Image.create(s, s, false, Image.FORMAT_RGB8)
	for y in s:
		for x in s:
			var dx := float(x % 16) - 7.5
			var dy := float(y % 16) - 7.5
			var v := 0.15 if dx * dx + dy * dy < 5.0 else 0.92
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_tex["peg"] = t
	return t


# --------------------------------------------------------------- materials
static func _base(key: String, c: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = key
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	_mats[key] = m
	return m


## Lacquered wood (glossy clearcoat over grain). tone: "oak" / "walnut" / "birch".
static func wood(tone: String = "oak") -> StandardMaterial3D:
	var key := "wood_" + tone
	if _mats.has(key):
		return _mats[key]
	var c: Color = {"oak": Color(0.62, 0.42, 0.25), "walnut": Color(0.38, 0.24, 0.15), "birch": Color(0.85, 0.72, 0.52)}.get(tone, Color(0.6, 0.4, 0.25))
	var m := _base(key, c, 0.45, 0.0)
	var t := wood_tex()
	m.albedo_texture = t[0]
	m.normal_enabled = true
	m.normal_texture = t[1]
	m.normal_scale = 0.4
	m.clearcoat_enabled = true
	m.clearcoat = 0.6
	m.clearcoat_roughness = 0.25
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(3.0, 3.0, 3.0)
	return m


## Brushed metal. tone: "steel" / "dark" / "brass" / "copper" / "gun".
static func metal(tone: String = "steel") -> StandardMaterial3D:
	var key := "metal_" + tone
	if _mats.has(key):
		return _mats[key]
	var c: Color = {"steel": Color(0.62, 0.64, 0.68), "dark": Color(0.2, 0.21, 0.24), "brass": Color(0.85, 0.65, 0.3),
		"copper": Color(0.78, 0.45, 0.28), "gun": Color(0.12, 0.13, 0.15)}.get(tone, Color(0.6, 0.6, 0.6))
	var m := _base(key, c, 0.38, 0.85)
	var t := brushed_tex()
	m.albedo_texture = t[0]
	m.normal_enabled = true
	m.normal_texture = t[1]
	m.normal_scale = 0.25
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(2, 2, 2)
	return m


static func chrome() -> StandardMaterial3D:
	if _mats.has("chrome"):
		return _mats["chrome"]
	return _base("chrome", Color(0.85, 0.87, 0.9), 0.08, 1.0)


static func rubber(c: Color = Color(0.07, 0.07, 0.08)) -> StandardMaterial3D:
	var key := "rubber_%s" % c.to_html()
	if _mats.has(key):
		return _mats[key]
	return _base(key, c, 0.92, 0.0)


## Painted metal with a satin finish (cabinets, frames).
static func paint(c: Color, rough: float = 0.5) -> StandardMaterial3D:
	var key := "paint_%s_%.2f" % [c.to_html(), rough]
	if _mats.has(key):
		return _mats[key]
	var m := _base(key, c, rough, 0.25)
	SurfaceMats.detail(m, 0.8, false, 0.2)
	m.albedo_color = c
	return m


## Matte woven fabric (blankets, cushions, rugs).
static func fabric(c: Color) -> StandardMaterial3D:
	var key := "fabric_%s" % c.to_html()
	if _mats.has(key):
		return _mats[key]
	var m := _base(key, c, 0.95, 0.0)
	var t := weave_tex()
	m.albedo_texture = t[0]
	m.normal_enabled = true
	m.normal_texture = t[1]
	m.normal_scale = 0.6
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(6, 6, 6)
	return m


## Leather/vinyl with a soft sheen.
static func leather(c: Color) -> StandardMaterial3D:
	var key := "leather_%s" % c.to_html()
	if _mats.has(key):
		return _mats[key]
	var m := _base(key, c, 0.4, 0.0)
	m.clearcoat_enabled = true
	m.clearcoat = 0.3
	m.clearcoat_roughness = 0.5
	return m


static func glass(c: Color = Color(0.7, 0.85, 1.0, 0.18)) -> StandardMaterial3D:
	var key := "glass_%s" % c.to_html()
	if _mats.has(key):
		return _mats[key]
	var m := _base(key, c, 0.04, 0.2)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Emissive (screens, LEDs, light strips). Shared per colour+energy.
static func glow(c: Color, energy: float = 2.0) -> StandardMaterial3D:
	var key := "glow_%s_%.1f" % [c.to_html(), energy]
	if _mats.has(key):
		return _mats[key]
	var m := _base(key, c, 0.4, 0.0)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


## A private (unshared) glow material, for things that pulse or change colour.
static func own_glow(c: Color, energy: float = 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


## Unshaded translucent hologram material (private).
static func holo(c: Color, alpha: float = 0.35) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(c.r, c.g, c.b, alpha)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


# ------------------------------------------------------------------ meshes
static func _mi(parent: Node3D, mesh: Mesh, pos: Vector3, rot: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat
	parent.add_child(mi)
	return mi


## Chamfered box.
static func box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, bevel: float = -1.0) -> MeshInstance3D:
	if bevel < 0.0:
		bevel = minf(minf(minf(size.x, size.y), size.z) * 0.15, 0.03)
	return _mi(parent, MeshKit.bevel_box(size, bevel), pos, rot, mat)


static func _cyl_mesh(r_top: float, r_bot: float, h: float, segs: int) -> CylinderMesh:
	var key := "cyl%.3f_%.3f_%.3f_%d" % [r_top, r_bot, h, segs]
	if _tex.has(key):
		return _tex[key]
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	_tex[key] = cm
	return cm


static func cyl(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, segs: int = 20) -> MeshInstance3D:
	return _mi(parent, _cyl_mesh(r, r, h, segs), pos, rot, mat)


static func cone(parent: Node3D, r_bot: float, r_top: float, h: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, segs: int = 20) -> MeshInstance3D:
	return _mi(parent, _cyl_mesh(r_top, r_bot, h, segs), pos, rot, mat)


static func sphere(parent: Node3D, r: float, pos: Vector3, mat: Material, squash: float = 1.0) -> MeshInstance3D:
	var key := "sph%.3f_%.2f" % [r, squash]
	var sm: SphereMesh = _tex.get(key)
	if sm == null:
		sm = SphereMesh.new()
		sm.radius = r
		sm.height = r * 2.0 * squash
		sm.radial_segments = 18
		sm.rings = 9
		_tex[key] = sm
	return _mi(parent, sm, pos, Vector3.ZERO, mat)


static func torus(parent: Node3D, inner: float, outer: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var key := "tor%.3f_%.3f" % [inner, outer]
	var tm: TorusMesh = _tex.get(key)
	if tm == null:
		tm = TorusMesh.new()
		tm.inner_radius = inner
		tm.outer_radius = outer
		tm.rings = 24
		tm.ring_segments = 10
		_tex[key] = tm
	return _mi(parent, tm, pos, rot, mat)


## Bar from a to b.
static func strut(parent: Node3D, a: Vector3, b: Vector3, thick: float, mat: Material, round_bar: bool = true) -> MeshInstance3D:
	var d := b - a
	var length := maxf(d.length(), 0.001)
	var mesh: Mesh = _cyl_mesh(thick * 0.5, thick * 0.5, length, 10) if round_bar else MeshKit.bevel_box(Vector3(thick, length, thick), thick * 0.15)
	var mi := _mi(parent, mesh, Vector3.ZERO, Vector3.ZERO, mat)
	var dir := d / length
	var side := Vector3.RIGHT if absf(dir.dot(Vector3.RIGHT)) < 0.95 else Vector3.FORWARD
	var x := side.cross(dir).normalized()
	var z := x.cross(dir).normalized()
	mi.transform = Transform3D(Basis(x, dir, z), (a + b) * 0.5)
	return mi


## A row of screw heads / rivets (one MultiMesh).
static func rivets(parent: Node3D, points: Array, r: float = 0.008, mat: Material = null, axis: Vector3 = Vector3.BACK) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _cyl_mesh(r, r * 1.15, r * 0.6, 8)
	mm.instance_count = points.size()
	var up := axis.normalized()
	var side := Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.95 else Vector3.FORWARD
	var x := side.cross(up).normalized()
	var z := x.cross(up).normalized()
	for i in points.size():
		mm.set_instance_transform(i, Transform3D(Basis(x, up, z), points[i]))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat if mat else chrome()
	parent.add_child(mmi)
	return mmi


## An invisible solid box so the pilot can't walk through a station.
static func collider(parent: Node3D, size: Vector3, pos: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Collider"
	body.position = pos
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	parent.add_child(body)
	return body


## Lit world text (labels on screens, plaques).
static func label(parent: Node3D, pos: Vector3, text: String, color: Color = Color.WHITE, size: int = 32,
		pixel: float = 0.003, rot: Vector3 = Vector3.ZERO) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = pixel
	l.modulate = color
	l.outline_size = 6
	l.outline_modulate = Color(0, 0, 0, 0.8)
	l.position = pos
	l.rotation = rot
	parent.add_child(l)
	return l


## Upgrade / info plaque: a small brass plate on a stand with the station
## name, level, and next-level text; clicking it calls slot.try_build().
static func plaque(parent: Node3D, slot: HomeStationSlot, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> HubClickable:
	var root := Node3D.new()
	root.position = pos
	root.rotation = rot
	parent.add_child(root)
	var plate := box(root, Vector3(0.34, 0.16, 0.02), Vector3.ZERO, metal("brass"))
	rivets(root, [Vector3(-0.15, 0.06, 0.011), Vector3(0.15, 0.06, 0.011), Vector3(-0.15, -0.06, 0.011), Vector3(0.15, -0.06, 0.011)], 0.006)
	var id := slot.station_id
	var lv := HomeBase.station_level(id)
	var nm := String(HomeBase.level_def(id, lv).get("name", ""))
	var title := String(HomeBase.station_def(id).get("name", id)).to_upper()
	label(root, Vector3(0, 0.035, 0.012), title + ("  " + nm.to_upper() if nm != "" else ""), Color(0.18, 0.12, 0.05), 22, 0.0011)
	var max_lv := HomeBase.max_station_level(id)
	var tip := "%s: fully upgraded" % title.capitalize()
	var sub := "MAX LEVEL"
	if lv < max_lv:
		var nd := HomeBase.level_def(id, lv + 1)
		sub = "NEXT: %s  %s  (PILOT LV %d)" % [String(nd.get("name", "Lv %d" % (lv + 1))), HomeBase.cost_text(nd.get("cost", {})), int(nd.get("level", 1))]
		tip = "Upgrade: " + sub.capitalize()
	label(root, Vector3(0, -0.03, 0.012), sub, Color(0.25, 0.17, 0.08), 16, 0.0009)
	var c := HubClickable.make(root, Vector3(0.36, 0.18, 0.06), Vector3.ZERO, tip, func(_b: int, _p: Vector3) -> void:
		if lv < max_lv:
			slot.try_build())
	c.highlight = plate
	return c


## Today's date as "YYYY-MM-DD" (local time), for once-a-day stations.
static func today() -> String:
	var d := Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [int(d["year"]), int(d["month"]), int(d["day"])]
