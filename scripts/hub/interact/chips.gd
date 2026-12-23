class_name HubChips
extends RefCounted
## Physical casino chips. Builds stacks of 3D chips for an amount, using the
## fewest chips per denomination, so bets read at a glance on the felt.

const DENOMS: Array[int] = [1000, 500, 100, 25, 5, 1]
const COLORS := {
	1: Color(0.92, 0.92, 0.9), 5: Color(0.85, 0.15, 0.15), 25: Color(0.15, 0.6, 0.25),
	100: Color(0.08, 0.08, 0.1), 500: Color(0.5, 0.2, 0.7), 1000: Color(0.95, 0.75, 0.15),
}
const RADIUS := 0.022
const THICK := 0.0065

## Insert (edge spot) colour per denomination.
const ACCENTS := {
	1: Color(0.16, 0.36, 0.82), 5: Color(0.97, 0.95, 0.9), 25: Color(0.97, 0.95, 0.9),
	100: Color(0.97, 0.95, 0.9), 500: Color(1.0, 0.85, 0.35), 1000: Color(0.1, 0.1, 0.12),
}
const SPOTS := 8
const BEVEL := 0.0013
const SEGS := 32

static var _mats: Dictionary = {}
static var _mesh: ArrayMesh


## [500, 100, 100, 25, 1] for 726.
static func breakdown(amount: int) -> Array[int]:
	var out: Array[int] = []
	var left := maxi(0, amount)
	for d in DENOMS:
		while left >= d:
			out.append(d)
			left -= d
	return out


static func color_of(denom: int) -> Color:
	return COLORS.get(denom, Color.WHITE)


static func accent_of(denom: int) -> Color:
	return ACCENTS.get(denom, Color.WHITE)


## Glossy clay-composite chip material with the printed face/edge atlas.
static func _mat(denom: int) -> StandardMaterial3D:
	if not _mats.has(denom):
		var m := StandardMaterial3D.new()
		m.albedo_texture = _atlas(denom)
		m.roughness = 0.42
		m.clearcoat_enabled = true
		m.clearcoat = 0.45
		m.clearcoat_roughness = 0.25
		m.rim_enabled = true
		m.rim = 0.2
		m.rim_tint = 0.5
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		_mats[denom] = m
	return _mats[denom]


static var _face_cls := PackedByteArray()
static var _face_rad := PackedFloat64Array()


## Which part of the face every pixel is (and its rim darkening): the same for
## every denomination, so it is worked out once instead of per chip colour.
static func _init_face_layout(s: int) -> void:
	if _face_cls.size() == s * s:
		return
	_face_cls.resize(s * s)
	_face_rad.resize(s * s)
	var c0 := s / 2.0
	var n := 0
	for y in s:
		for x in s:
			var dx := (x + 0.5 - c0) / c0
			var dy := (y + 0.5 - c0) / c0
			var r := sqrt(dx * dx + dy * dy)
			var a := fposmod(atan2(dy, dx), TAU)
			var spot := fposmod(a * SPOTS / TAU, 1.0)
			var cl := 0
			if r > 0.8 and spot > 0.36 and spot < 0.64:
				cl = 1
			elif r > 0.67 and r < 0.71:
				# Ring of short dashes between the inlay and the rim.
				var dash := fposmod(a * SPOTS * 3.0 / TAU, 1.0)
				cl = 1 if dash < 0.5 else 0
			elif r < 0.6:
				cl = 2
				if r > 0.555:
					cl = 3
				elif r > 0.52:
					cl = 4
			_face_cls[n] = cl
			_face_rad[n] = 1.0 - maxf(0.0, r - 0.9) * 0.6
			n += 1


## Texture atlas (256 x 320): the face disc on top (256 x 256), the edge strip
## below (u = angle around the chip). Face: outer rim with SPOTS inserts that
## line up with the edge stripes, a thin inner ring of dashes and a cream
## centre inlay with the value printed in the chip colour.
static func _atlas(denom: int) -> ImageTexture:
	return ImageTexture.create_from_image(atlas_image(denom))


static func atlas_image(denom: int) -> Image:
	var base := color_of(denom)
	var acc := accent_of(denom)
	var inlay := Color(0.96, 0.94, 0.88)
	var ink := base.darkened(0.15) if denom != 1 else acc
	if denom == 1000:
		ink = Color(0.55, 0.38, 0.05)
	var s := 256
	var img := Image.create(s, s + 64, false, Image.FORMAT_RGBA8)
	var f := FastNoiseLite.new()
	f.noise_type = FastNoiseLite.TYPE_VALUE
	f.frequency = 0.5
	f.seed = denom
	var c0 := s / 2.0
	_init_face_layout(s)
	# palette by layout class: 0 body, 1 accent, 2 inlay, 3 inlay edge, 4 inlay ring
	var pal: Array[Color] = [base, acc, inlay, base.darkened(0.2), inlay.lerp(base, 0.25)]
	var cls := _face_cls
	var rad := _face_rad
	var n := 0
	for y in s:
		for x in s:
			# Slight rim darkening and clay mottling.
			var k := rad[n] + f.get_noise_2d(x, y) * 0.03
			var c: Color = pal[cls[n]]
			img.set_pixel(x, y, Color(c.r * k, c.g * k, c.b * k, 1.0))
			n += 1
	var txt := str(denom)
	var h := minf(64.0, 128.0 / (txt.length() * 0.74))
	CasinoArt.draw_text(img, txt, Vector2(c0, c0), h, ink, 0.16)
	# Edge strip: inserts across the middle of the edge band.
	for y in 64:
		var v := (y + 0.5) / 64.0
		for x in s:
			var a := (x + 0.5) / s * TAU
			var spot := fposmod(a * SPOTS / TAU, 1.0)
			var c := base
			if v > 0.2 and v < 0.8 and spot > 0.36 and spot < 0.64:
				c = acc
			var k := 1.0 + f.get_noise_2d(x * 3.0, y * 3.0) * 0.03
			img.set_pixel(x, s + y, Color(c.r * k, c.g * k, c.b * k, 1.0))
	img.generate_mipmaps()
	return img


## Shared chip mesh: flat faces with planar UVs into the face disc, and a
## rounded edge band mapped onto the edge strip. Base at y = 0.
static func _chip_mesh() -> ArrayMesh:
	if _mesh:
		return _mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := RADIUS
	var t := THICK
	var b := BEVEL
	var fv := 256.0 / 320.0   # face disc height in the atlas
	# Edge profile (radius, y, v in strip) from the top face down.
	var prof: Array[Vector3] = []
	for i in 4:
		var a := PI / 2 * i / 3.0
		prof.append(Vector3(r - b + sin(a) * b, t - b + cos(a) * b, 0.2 * i / 3.0))
	for i in 4:
		var a := PI / 2 + PI / 2 * i / 3.0
		prof.append(Vector3(r - b + sin(a) * b, b + cos(a) * b, 0.8 + 0.2 * i / 3.0))
	for k in SEGS:
		var a0 := TAU * k / SEGS
		var a1 := TAU * (k + 1) / SEGS
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var rf := (r - b) / r
		# Top and bottom faces.
		for top in [true, false]:
			var y := t if top else 0.0
			var n := Vector3.UP if top else Vector3.DOWN
			var uvc := Vector2(0.5, 0.5 * fv)
			var uv0 := Vector2(0.5 + d0.x * 0.5 * rf, (0.5 + d0.z * 0.5 * rf) * fv)
			var uv1 := Vector2(0.5 + d1.x * 0.5 * rf, (0.5 + d1.z * 0.5 * rf) * fv)
			CasinoArt._tri_n(st, Vector3(0, y, 0), d0 * (r - b) + Vector3(0, y, 0), d1 * (r - b) + Vector3(0, y, 0), n, n, n, uvc, uv0, uv1)
		# Edge band.
		for i in prof.size() - 1:
			var p := prof[i]
			var q := prof[i + 1]
			var np := Vector2(p.x - (r - b), p.y - (t - b if i < 4 else b)).normalized()
			var nq := Vector2(q.x - (r - b), q.y - (t - b if i + 1 < 4 else b)).normalized()
			if i == 3:
				np = Vector2(1, 0)
				nq = Vector2(1, 0)
			var u0 := float(k) / SEGS
			var u1 := float(k + 1) / SEGS
			var va := fv + p.z * (1.0 - fv)
			var vb := fv + q.z * (1.0 - fv)
			var A := d0 * p.x + Vector3(0, p.y, 0)
			var B := d1 * p.x + Vector3(0, p.y, 0)
			var C := d1 * q.x + Vector3(0, q.y, 0)
			var D := d0 * q.x + Vector3(0, q.y, 0)
			var nA := d0 * np.x + Vector3(0, np.y, 0)
			var nB := d1 * np.x + Vector3(0, np.y, 0)
			var nC := d1 * nq.x + Vector3(0, nq.y, 0)
			var nD := d0 * nq.x + Vector3(0, nq.y, 0)
			CasinoArt._tri_n(st, A, B, C, nA, nB, nC, Vector2(u0, va), Vector2(u1, va), Vector2(u1, vb))
			CasinoArt._tri_n(st, A, C, D, nA, nC, nD, Vector2(u0, va), Vector2(u1, vb), Vector2(u0, vb))
	_mesh = st.commit()
	return _mesh


## One chip (printed face, striped edge), its base at the origin. A single
## MeshInstance3D sharing one mesh and one material per denomination, so
## hundreds of chips stay cheap.
static func make_chip(denom: int, scale: float = 1.0) -> Node3D:
	var chip := MeshInstance3D.new()
	chip.mesh = _chip_mesh()
	chip.material_override = _mat(denom)
	chip.scale = Vector3.ONE * scale
	chip.rotation.y = randf() * TAU
	chip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chip.set_meta("denom", denom)
	return chip


## A neat stack (or a few side-by-side columns past 12 chips) for an amount.
## Returns the stack root; its meta "amount" holds the value.
static func build_stack(parent: Node3D, amount: int, pos: Vector3, scale: float = 1.0) -> Node3D:
	var stack := Node3D.new()
	stack.position = pos
	stack.set_meta("amount", amount)
	parent.add_child(stack)
	var chips := breakdown(amount)
	var per_col := 12
	for i in chips.size():
		var col := i / per_col
		var row := i % per_col
		var c := make_chip(chips[i], 1.0)
		c.position = Vector3(col * RADIUS * 2.1, row * THICK, 0) + Vector3(randf_range(-0.0012, 0.0012), 0, randf_range(-0.0012, 0.0012))
		c.rotation = Vector3(randf_range(-0.03, 0.03), randf() * TAU, randf_range(-0.03, 0.03))
		stack.add_child(c)
	stack.scale = Vector3.ONE * scale
	return stack


## Chip value of a stack built by build_stack.
static func stack_amount(stack: Node3D) -> int:
	return int(stack.get_meta("amount", 0)) if stack else 0


## Slides a stack to a new local position (and optionally frees it after).
static func slide(stack: Node3D, to: Vector3, duration: float = 0.45, free_after: bool = false) -> Tween:
	SoundKit.cue_from(stack, "chip_slide", -8.0)
	var tw := stack.create_tween()
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(stack, "position", to, duration)
	if free_after:
		tw.tween_callback(stack.queue_free)
	return tw


## Drops a stack in from above with a little bounce.
static func drop_in(stack: Node3D, height: float = 0.25) -> void:
	var target := stack.position
	stack.position = target + Vector3(0, height, 0)
	var tw := stack.create_tween()
	tw.tween_callback(func() -> void: SoundKit.cue_from(stack, "chip_clack", -6.0)).set_delay(0.12)
	tw.tween_property(stack, "position", target, 0.22).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
