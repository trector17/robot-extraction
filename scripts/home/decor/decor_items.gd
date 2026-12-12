class_name HomeDecorItems
extends RefCounted
## Builders for the Base Planner's decor items (all original, built from
## primitives + small procedural textures, cached). Each returns a Node3D
## whose origin sits on the floor (rugs, lamps, plants) or on the wall face
## (posters, shelf), facing local +Z (into the room).
##
##   HomeDecorItems.build("poster", "skyline") -> Node3D

## Options per socket kind; "" (empty) is always first.
const OPTIONS := {
	"rug": ["", "kilim", "round", "runner", "hex"],
	"poster": ["", "mech", "skyline", "ring", "chart"],
	"lamp": ["", "arc", "lava", "tube"],
	"plant": ["", "fern", "cactus", "bonsai"],
	"shelf": ["", "cups", "models", "relics"],
}
const NAMES := {
	"": "Empty", "kilim": "Woven kilim", "round": "Braided round rug", "runner": "Striped runner", "hex": "Hex shag",
	"mech": "Frame schematic", "skyline": "Scrapline sunset", "ring": "Ring fight bill", "chart": "Yard survey chart",
	"arc": "Arc floor lamp", "lava": "Blob lamp", "tube": "Neon tube",
	"fern": "Fern", "cactus": "Cactus", "bonsai": "Bonsai",
	"cups": "Trophy cups", "models": "Robot figurines", "relics": "Salvage relics",
}

static var _tex: Dictionary = {}


static func option_name(opt: String) -> String:
	return String(NAMES.get(opt, opt.capitalize()))


static func build(kind: String, opt: String) -> Node3D:
	var r := Node3D.new()
	r.name = "%s_%s" % [kind, opt]
	if opt == "":
		return r
	match kind:
		"rug": _rug(r, opt)
		"poster": _poster(r, opt)
		"lamp": _lamp(r, opt)
		"plant": _plant(r, opt)
		"shelf": _shelf(r, opt)
	for mi in r.find_children("*", "MeshInstance3D", true, false):
		if kind == "rug" or kind == "poster":
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return r


# ------------------------------------------------------------- textures
static func rug_tex(opt: String) -> ImageTexture:
	var key := "rug_" + opt
	if _tex.has(key):
		return _tex[key]
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	_paint_rug(img, opt)
	img.generate_mipmaps()
	_tex[key] = ImageTexture.create_from_image(img)
	return _tex[key]


static func _paint_rug(img: Image, opt: String) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(opt)
		var s := img.get_width()
		for y in s:
			for x in s:
				var u := float(x) / s
				var v := float(y) / s
				var c := Color(0.5, 0.2, 0.15)
				match opt:
					"kilim":
						var cu := absf(u - 0.5)
						var cv := absf(v - 0.5)
						var band := u < 0.08 or u > 0.92 or v < 0.08 or v > 0.92
						var d := fmod(cu * 6.0 + cv * 6.0, 1.0)
						c = Color(0.62, 0.18, 0.12)
						if d < 0.18:
							c = Color(0.92, 0.78, 0.48)
						elif d < 0.3:
							c = Color(0.15, 0.22, 0.35)
						if band:
							c = Color(0.18, 0.12, 0.1) if int(u * 40.0 + v * 40.0) % 2 == 0 else Color(0.9, 0.75, 0.45)
					"round":
						var r := Vector2(u - 0.5, v - 0.5).length() * 2.0
						var ring := int(r * 9.0)
						c = [Color(0.3, 0.45, 0.55), Color(0.85, 0.8, 0.68), Color(0.65, 0.35, 0.25)][ring % 3]
						var tw := sin(atan2(v - 0.5, u - 0.5) * 40.0 + r * 30.0)
						c = c.darkened(0.12 * (tw * 0.5 + 0.5))
						if r > 1.0:
							c.a = 0.0
					"runner":
						var stripe := int(v * 14.0)
						c = [Color(0.12, 0.2, 0.3), Color(0.85, 0.55, 0.2), Color(0.12, 0.2, 0.3), Color(0.88, 0.86, 0.8)][stripe % 4]
						if u < 0.04 or u > 0.96:
							c = Color(0.85, 0.8, 0.7) if int(v * 60.0) % 2 == 0 else Color(0.6, 0.55, 0.5)
					"hex":
						var hx := u * 10.0
						var hy := v * 10.0 * 1.1547
						var row := int(hy)
						var col := int(hx + (0.5 if row % 2 == 1 else 0.0))
						c = [Color(0.2, 0.35, 0.3), Color(0.32, 0.5, 0.42), Color(0.15, 0.25, 0.22)][(row * 3 + col) % 3]
						if fmod(hx + (0.5 if row % 2 == 1 else 0.0), 1.0) < 0.06 or fmod(hy, 1.0) < 0.06:
							c = Color(0.85, 0.82, 0.7)
				var fuzz := rng.randf_range(-0.05, 0.05)
				img.set_pixel(x, y, Color(clampf(c.r + fuzz, 0, 1), clampf(c.g + fuzz, 0, 1), clampf(c.b + fuzz, 0, 1), c.a))


static func poster_tex(opt: String) -> ImageTexture:
	var key := "poster_" + opt
	if _tex.has(key):
		return _tex[key]
	var img := Image.create(192, 256, false, Image.FORMAT_RGBA8)
	_paint_poster(img, opt)
	img.generate_mipmaps()
	_tex[key] = ImageTexture.create_from_image(img)
	return _tex[key]


static func _paint_poster(img: Image, opt: String) -> void:
		var w := img.get_width()
		var h := img.get_height()
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(opt)
		match opt:
			"mech":
				img.fill(Color(0.1, 0.25, 0.5))
				for y in h:
					for x in w:
						if x % 16 == 0 or y % 16 == 0:
							img.set_pixel(x, y, Color(0.2, 0.4, 0.7))
				var line := Color(0.9, 0.95, 1.0)
				_rect_outline(img, Rect2i(66, 40, 60, 50), line)     # head/torso
				_rect_outline(img, Rect2i(56, 95, 80, 70), line)
				_rect_outline(img, Rect2i(30, 100, 22, 60), line)    # arms
				_rect_outline(img, Rect2i(140, 100, 22, 60), line)
				_rect_outline(img, Rect2i(62, 170, 26, 60), line)    # legs
				_rect_outline(img, Rect2i(104, 170, 26, 60), line)
				img.fill_rect(Rect2i(84, 58, 24, 8), Color(1.0, 0.7, 0.2))
				for i in 6:
					img.fill_rect(Rect2i(14, 20 + i * 4, 40 + rng.randi_range(0, 30), 1), line)
			"skyline":
				for y in h:
					var t := float(y) / h
					var c := Color(0.95, 0.55, 0.25).lerp(Color(0.35, 0.12, 0.35), clampf(1.0 - t * 1.6, 0, 1))
					for x in w:
						img.set_pixel(x, y, c)
				_disc(img, Vector2i(w / 2, int(h * 0.55)), 34, Color(1.0, 0.85, 0.45))
				var x0 := 0
				while x0 < w:
					var bw := rng.randi_range(12, 30)
					var bh := rng.randi_range(40, 140)
					img.fill_rect(Rect2i(x0, h - bh, bw, bh), Color(0.1, 0.06, 0.12))
					for k in 6:
						img.set_pixel(x0 + rng.randi_range(2, bw - 3), h - rng.randi_range(5, bh - 5), Color(1.0, 0.8, 0.4))
					x0 += bw + rng.randi_range(0, 4)
				img.fill_rect(Rect2i(0, 6, w, 18), Color(0.1, 0.05, 0.12, 1.0))
			"ring":
				img.fill(Color(0.92, 0.86, 0.72))
				img.fill_rect(Rect2i(0, 0, w, 60), Color(0.75, 0.12, 0.1))
				img.fill_rect(Rect2i(0, h - 40, w, 40), Color(0.1, 0.1, 0.12))
				_disc(img, Vector2i(60, 140), 38, Color(0.2, 0.3, 0.5))
				_disc(img, Vector2i(132, 140), 38, Color(0.75, 0.35, 0.1))
				img.fill_rect(Rect2i(88, 120, 16, 40), Color(0.1, 0.1, 0.12))
				for i in 4:
					img.fill_rect(Rect2i(20, 196 + i * 6, w - 40, 2), Color(0.3, 0.25, 0.2))
			_:
				img.fill(Color(0.85, 0.8, 0.65))
				var n := FastNoiseLite.new()
				n.seed = 4
				n.frequency = 0.03
				for y in h:
					for x in w:
						var v := n.get_noise_2d(x, y)
						if absf(fmod(v * 8.0 + 8.0, 1.0) - 0.5) < 0.06:
							img.set_pixel(x, y, Color(0.45, 0.35, 0.2))
						elif y < h * 0.35:
							img.set_pixel(x, y, img.get_pixel(x, y).lerp(Color(0.8, 0.3, 0.25), 0.25))
				for i in 4:
					var p := Vector2i(rng.randi_range(20, w - 20), rng.randi_range(30, h - 30))
					_disc(img, p, 5, Color(0.8, 0.15, 0.1))
				_rect_outline(img, Rect2i(4, 4, w - 8, h - 8), Color(0.3, 0.22, 0.12))


static func _rect_outline(img: Image, r: Rect2i, c: Color) -> void:
	img.fill_rect(Rect2i(r.position.x, r.position.y, r.size.x, 2), c)
	img.fill_rect(Rect2i(r.position.x, r.end.y - 2, r.size.x, 2), c)
	img.fill_rect(Rect2i(r.position.x, r.position.y, 2, r.size.y), c)
	img.fill_rect(Rect2i(r.end.x - 2, r.position.y, 2, r.size.y), c)


static func _disc(img: Image, ctr: Vector2i, rad: int, c: Color) -> void:
	for y in range(-rad, rad + 1):
		for x in range(-rad, rad + 1):
			if x * x + y * y <= rad * rad:
				var p := ctr + Vector2i(x, y)
				if p.x >= 0 and p.y >= 0 and p.x < img.get_width() and p.y < img.get_height():
					img.set_pixel(p.x, p.y, c)


static func _textured(tex: Texture2D, rough: float = 0.95, alpha: bool = false) -> StandardMaterial3D:
	var key := "m_%d_%s" % [tex.get_instance_id(), alpha]
	if _tex.has(key):
		return _tex[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = rough
	if alpha:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.5
	var wn := HomeKit.weave_tex()
	m.normal_enabled = rough > 0.8
	if m.normal_enabled:
		m.normal_texture = wn[1]
		m.normal_scale = 0.5
		m.uv1_scale = Vector3(1, 1, 1)
	_tex[key] = m
	return m


# ---------------------------------------------------------------- items
static func _rug(r: Node3D, opt: String) -> void:
	var size := Vector2(3.0, 2.0)
	if opt == "round":
		size = Vector2(2.4, 2.4)
	elif opt == "runner":
		size = Vector2(3.4, 1.0)
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	mi.position.y = 0.045
	mi.material_override = _textured(rug_tex(opt), 1.0, opt == "round")
	r.add_child(mi)
	if opt != "round":
		# Thickness edge + tassels on the short ends.
		HomeKit.box(r, Vector3(size.x, 0.012, size.y), Vector3(0, 0.035, 0), HomeKit.fabric(Color(0.3, 0.22, 0.18)), Vector3.ZERO, 0.004)
		var pts: Array = []
		for sx in [-1, 1]:
			for i in int(size.y / 0.08):
				pts.append(Vector3(sx * (size.x / 2 + 0.04), 0.04, -size.y / 2 + 0.04 + i * 0.08))
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var bm := BoxMesh.new()
		bm.size = Vector3(0.08, 0.008, 0.015)
		mm.mesh = bm
		mm.instance_count = pts.size()
		for i in pts.size():
			mm.set_instance_transform(i, Transform3D(Basis(), pts[i]))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = HomeKit.fabric(Color(0.9, 0.85, 0.72))
		r.add_child(mmi)


static func _poster(r: Node3D, opt: String) -> void:
	var w := 0.9
	var h := 1.2
	HomeKit.box(r, Vector3(w + 0.08, h + 0.08, 0.03), Vector3(0, 0, 0.015), HomeKit.wood("walnut") if opt != "mech" else HomeKit.metal("dark"))
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(w, h)
	mi.mesh = q
	mi.position = Vector3(0, 0, 0.032)
	var m := StandardMaterial3D.new()
	m.albedo_texture = poster_tex(opt)
	m.roughness = 0.6
	mi.material_override = m
	r.add_child(mi)
	# Glass with a glint, and a little brass name plate.
	var g := MeshInstance3D.new()
	var gq := QuadMesh.new()
	gq.size = Vector2(w, h)
	g.mesh = gq
	g.position = Vector3(0, 0, 0.036)
	g.material_override = HomeKit.glass(Color(0.9, 0.95, 1.0, 0.06))
	r.add_child(g)
	HomeKit.box(r, Vector3(0.24, 0.05, 0.01), Vector3(0, -h / 2 - 0.09, 0.01), HomeKit.metal("brass"))
	var titles := {"mech": "FRAME MK-0", "skyline": "SCRAPLINE", "ring": "THE RING", "chart": "SURVEY 7"}
	HomeKit.label(r, Vector3(0, -h / 2 - 0.09, 0.017), String(titles.get(opt, "")), Color(0.2, 0.13, 0.05), 20, 0.0012)


static func _lamp(r: Node3D, opt: String) -> void:
	match opt:
		"arc":
			HomeKit.cyl(r, 0.2, 0.04, Vector3(0, 0.02, 0), HomeKit.metal("dark"))
			HomeKit.cyl(r, 0.02, 1.4, Vector3(0, 0.74, 0), HomeKit.chrome())
			var prev := Vector3(0, 1.44, 0)
			for i in 6:
				var a := float(i + 1) / 6.0 * 1.3
				var p := Vector3(0, 1.44 + sin(a) * 0.5, (1.0 - cos(a)) * 0.9)
				HomeKit.strut(r, prev, p, 0.03, HomeKit.chrome())
				prev = p
			HomeKit.sphere(r, 0.2, prev + Vector3(0, -0.12, 0), HomeKit.paint(Color(0.85, 0.55, 0.15), 0.25), 0.6)
			HomeKit.sphere(r, 0.1, prev + Vector3(0, -0.2, 0), HomeKit.glow(Color(1.0, 0.88, 0.6), 4.0), 0.5)
		"lava":
			HomeKit.cyl(r, 0.16, 0.5, Vector3(0, 0.25, 0), HomeKit.wood("walnut"), Vector3.ZERO, 8)
			HomeKit.cone(r, 0.1, 0.06, 0.12, Vector3(0, 0.56, 0), HomeKit.metal("copper"))
			HomeKit.cone(r, 0.08, 0.05, 0.4, Vector3(0, 0.82, 0), HomeKit.glass(Color(1.0, 0.5, 0.6, 0.3)))
			for p in [Vector3(0, 0.72, 0), Vector3(0.02, 0.86, 0.01), Vector3(-0.01, 0.95, 0)]:
				HomeKit.sphere(r, 0.035, p, HomeKit.glow(Color(1.0, 0.35, 0.5), 2.5))
			HomeKit.cone(r, 0.05, 0.03, 0.06, Vector3(0, 1.05, 0), HomeKit.metal("copper"))
		_:
			HomeKit.box(r, Vector3(0.3, 0.05, 0.3), Vector3(0, 0.025, 0), HomeKit.metal("dark"))
			HomeKit.cyl(r, 0.035, 1.6, Vector3(0, 0.85, 0), HomeKit.glow(Color(0.3, 0.9, 1.0), 3.0))
			for y in [0.07, 1.65]:
				HomeKit.cyl(r, 0.045, 0.06, Vector3(0, y, 0), HomeKit.metal("dark"))
			HomeKit.cyl(r, 0.06, 1.5, Vector3(0, 0.85, 0), HomeKit.glass(Color(0.6, 0.95, 1.0, 0.12)))


static func _pot(r: Node3D, rad: float, h: float, c: Color) -> void:
	HomeKit.cone(r, rad * 0.8, rad, h, Vector3(0, h / 2, 0), HomeKit.paint(c, 0.6))
	HomeKit.torus(r, rad * 0.92, rad * 1.08, Vector3(0, h, 0), HomeKit.paint(c.darkened(0.15), 0.5))
	HomeKit.cyl(r, rad * 0.9, 0.02, Vector3(0, h - 0.02, 0), HomeKit.paint(Color(0.22, 0.15, 0.1), 1.0))


static func _plant(r: Node3D, opt: String) -> void:
	var leaf := HomeKit.paint(Color(0.22, 0.5, 0.25), 0.7)
	match opt:
		"fern":
			_pot(r, 0.22, 0.4, Color(0.75, 0.42, 0.28))
			var rng := RandomNumberGenerator.new()
			rng.seed = 3
			for i in 14:
				var a := float(i) / 14.0 * TAU + rng.randf() * 0.3
				var tilt := rng.randf_range(0.6, 1.1)
				var fr := Node3D.new()
				fr.position = Vector3(0, 0.4, 0)
				fr.rotation = Vector3(0, a, tilt)
				r.add_child(fr)
				HomeKit.box(fr, Vector3(0.02, 0.6, 0.008), Vector3(0, 0.3, 0), leaf)
				for k in 5:
					HomeKit.box(fr, Vector3(0.12 - k * 0.015, 0.035, 0.006), Vector3(0, 0.12 + k * 0.1, 0), HomeKit.paint(Color(0.25, 0.55, 0.28).lerp(Color(0.4, 0.65, 0.3), k / 5.0), 0.7))
		"cactus":
			_pot(r, 0.18, 0.3, Color(0.85, 0.8, 0.7))
			var green := HomeKit.paint(Color(0.3, 0.52, 0.32), 0.6)
			HomeKit.cyl(r, 0.1, 0.7, Vector3(0, 0.65, 0), green, Vector3.ZERO, 10)
			HomeKit.sphere(r, 0.1, Vector3(0, 1.0, 0), green)
			for sx in [-1, 1]:
				HomeKit.cyl(r, 0.06, 0.18, Vector3(sx * 0.15, 0.6, 0), green, Vector3(0, 0, PI / 2), 8)
				HomeKit.cyl(r, 0.06, 0.25, Vector3(sx * 0.22, 0.72 + (0.05 if sx > 0 else 0.0), 0), green, Vector3.ZERO, 8)
				HomeKit.sphere(r, 0.06, Vector3(sx * 0.22, 0.85 + (0.05 if sx > 0 else 0.0), 0), green)
			HomeKit.sphere(r, 0.04, Vector3(0, 1.1, 0), HomeKit.paint(Color(0.95, 0.4, 0.55), 0.5))
		_:
			# Bonsai on a low stand.
			HomeKit.box(r, Vector3(0.5, 0.35, 0.35), Vector3(0, 0.175, 0), HomeKit.wood("walnut"))
			HomeKit.box(r, Vector3(0.4, 0.08, 0.26), Vector3(0, 0.39, 0), HomeKit.paint(Color(0.25, 0.3, 0.4), 0.3))
			var bark := HomeKit.paint(Color(0.35, 0.25, 0.18), 0.9)
			HomeKit.strut(r, Vector3(0, 0.42, 0), Vector3(0.06, 0.6, 0), 0.05, bark)
			HomeKit.strut(r, Vector3(0.06, 0.6, 0), Vector3(-0.05, 0.75, 0.02), 0.04, bark)
			for p in [Vector3(-0.1, 0.8, 0.02), Vector3(0.1, 0.72, -0.02), Vector3(0.0, 0.86, 0.0)]:
				var c := HomeKit.sphere(r, 0.11, p, HomeKit.paint(Color(0.25, 0.45, 0.22), 0.8), 0.5)
				c.scale = Vector3(1.4, 1, 1.1)


static func _shelf(r: Node3D, opt: String) -> void:
	# Wall shelf (two boards on brackets), always present when filled.
	for y in [0.0, 0.45]:
		HomeKit.box(r, Vector3(1.4, 0.04, 0.26), Vector3(0, y, 0.13), HomeKit.wood("oak"))
		for x in [-0.55, 0.55]:
			HomeKit.box(r, Vector3(0.03, 0.14, 0.2), Vector3(x, y - 0.08, 0.1), HomeKit.metal("dark"))
	match opt:
		"cups":
			for i in 3:
				var x := -0.45 + i * 0.45
				var cm: Material = [HomeKit.metal("brass"), HomeKit.chrome(), HomeKit.metal("copper")][i]
				var hgt: float = [0.3, 0.24, 0.2][i]
				HomeKit.box(r, Vector3(0.12, 0.05, 0.1), Vector3(x, 0.045, 0.13), HomeKit.wood("walnut"))
				HomeKit.cyl(r, 0.015, hgt * 0.4, Vector3(x, 0.07 + hgt * 0.2, 0.13), cm)
				HomeKit.cone(r, 0.03, 0.07, hgt * 0.5, Vector3(x, 0.07 + hgt * 0.55, 0.13), cm)
				for sx in [-1, 1]:
					HomeKit.torus(r, 0.018, 0.028, Vector3(x + sx * 0.075, 0.07 + hgt * 0.6, 0.13), cm, Vector3(PI / 2, 0, 0))
			for i in 3:
				HomeKit.box(r, Vector3(0.18, 0.13, 0.015), Vector3(-0.4 + i * 0.4, 0.55, 0.05), HomeKit.metal("brass"), Vector3(-0.15, 0, 0))
		"models":
			var cols := [HubUI.ACCENT, Color(0.3, 0.6, 0.9), Color(0.75, 0.25, 0.2), Color(0.35, 0.6, 0.35)]
			for i in 4:
				var x := -0.5 + i * 0.33
				var b := Node3D.new()
				b.position = Vector3(x, 0.02, 0.13)
				b.rotation.y = 0.3 - i * 0.2
				r.add_child(b)
				var pm := HomeKit.paint(cols[i], 0.35)
				HomeKit.box(b, Vector3(0.1, 0.09, 0.07), Vector3(0, 0.16, 0), pm)
				HomeKit.box(b, Vector3(0.06, 0.05, 0.05), Vector3(0, 0.23, 0), HomeKit.metal("steel"))
				HomeKit.box(b, Vector3(0.04, 0.01, 0.004), Vector3(0, 0.235, 0.026), HomeKit.glow(HubUI.CYAN, 2.0))
				for sx in [-1, 1]:
					HomeKit.box(b, Vector3(0.03, 0.1, 0.03), Vector3(sx * 0.03, 0.06, 0), HomeKit.metal("dark"))
					HomeKit.box(b, Vector3(0.025, 0.08, 0.03), Vector3(sx * 0.07, 0.15, 0), pm)
			HomeKit.box(r, Vector3(0.3, 0.2, 0.15), Vector3(0.3, 0.57, 0.12), HomeKit.paint(Color(0.85, 0.82, 0.75), 0.8))
			HomeKit.label(r, Vector3(0.3, 0.57, 0.196), "MODEL KIT", Color(0.6, 0.2, 0.1), 18, 0.0012)
		_:
			# Relics: a big gear, a dented helmet, a coil of cable.
			HomeKit.torus(r, 0.07, 0.13, Vector3(-0.42, 0.15, 0.12), HomeKit.metal("copper"), Vector3(PI / 2, 0, 0))
			for i in 8:
				var a := float(i) / 8.0 * TAU
				HomeKit.box(r, Vector3(0.04, 0.04, 0.03), Vector3(-0.42 + cos(a) * 0.145, 0.15 + sin(a) * 0.145, 0.12), HomeKit.metal("copper"), Vector3(0, 0, a))
			HomeKit.sphere(r, 0.13, Vector3(0.05, 0.12, 0.13), HomeKit.paint(Color(0.55, 0.5, 0.35), 0.6), 0.85)
			HomeKit.box(r, Vector3(0.18, 0.05, 0.02), Vector3(0.05, 0.13, 0.25), HomeKit.glass(Color(0.2, 0.6, 0.8, 0.6)))
			HomeKit.torus(r, 0.05, 0.08, Vector3(0.45, 0.04, 0.13), HomeKit.rubber(Color(0.1, 0.1, 0.1)))
			HomeKit.torus(r, 0.05, 0.08, Vector3(0.45, 0.07, 0.13), HomeKit.rubber(Color(0.7, 0.15, 0.1)))
			HomeKit.cyl(r, 0.04, 0.2, Vector3(0.0, 0.56, 0.12), HomeKit.metal("steel"), Vector3(0, 0, PI / 2))
