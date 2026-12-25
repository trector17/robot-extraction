class_name SignKit
extends RefCounted
## One way to put text on a sign board so it always reads right:
##  - the text faces the same way as the board's front (never mirrored,
##    never a billboard that swings away from its board),
##  - the font shrinks until the text fits inside the board (with a margin),
##  - single-sided, so it can't show through backwards from behind.
## Every sign built with on_board() carries meta "sign_board" (Vector2 board
## size in metres) so tests/sign_test.gd can check fit and facing.

const MARGIN := 0.86   # text may use this share of the board's width/height
const LIFT := 0.03     # metres in front of the board face (no z-fighting)


## Rendered size of a Label3D's text in metres (before node scale).
static func text_size(l: Label3D) -> Vector2:
	var font: Font = l.font if l.font else ThemeDB.fallback_font
	var w := l.width if l.autowrap_mode != TextServer.AUTOWRAP_OFF else -1.0
	var dim := font.get_multiline_string_size(l.text, l.horizontal_alignment, w, l.font_size, -1,
		TextServer.BREAK_MANDATORY | (TextServer.BREAK_WORD_BOUND if w > 0 else 0))
	var lines := l.text.count("\n") + 1
	dim.y += l.line_spacing * maxf(0, lines - 1)
	return Vector2(dim.x, dim.y) * l.pixel_size


## Largest font size <= size whose text fits max_w x max_h metres.
static func fit_size(text: String, max_w: float, max_h: float, size: int, pixel: float, font: Font = null) -> int:
	var f: Font = font if font else ThemeDB.fallback_font
	var s := size
	while s > 8:
		var dim := f.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, s)
		if dim.x * pixel <= max_w and dim.y * pixel <= max_h:
			break
		s -= 2
	return s


## Puts text on the front face of a board.
## board: transform of the board's centre in parent space; its +Z is the
##   direction the readable face looks toward.
## size: board face width x height (metres); depth: board thickness.
## opts: font_size (max), pixel, color, outline, outline_color, back (also
##   letter the back face, readable from behind), name.
static func on_board(parent: Node3D, board: Transform3D, size: Vector2, depth: float, text: String, opts: Dictionary = {}) -> Label3D:
	var l := _make(board, size, depth, text, opts)
	l.name = String(opts.get("name", "SignText"))
	parent.add_child(l)
	if bool(opts.get("back", false)):
		var b := _make(board * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO), size, depth, text, opts)
		b.name = l.name + "Back"
		parent.add_child(b)
	return l


static func _make(board: Transform3D, size: Vector2, depth: float, text: String, opts: Dictionary) -> Label3D:
	var l := Label3D.new()
	l.text = text
	var pixel := float(opts.get("pixel", 0.01))
	l.pixel_size = pixel
	l.font_size = fit_size(text, size.x * MARGIN, size.y * MARGIN, int(opts.get("font_size", 64)), pixel)
	var ol := int(opts.get("outline", 10))
	l.outline_size = mini(ol, maxi(2, l.font_size / 6))
	l.modulate = opts.get("color", Color(1, 1, 1))
	l.outline_modulate = opts.get("outline_color", Color(0, 0, 0))
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.double_sided = false
	l.transform = board.orthonormalized() * Transform3D(Basis(), Vector3(0, 0, depth * 0.5 + LIFT))
	l.set_meta("sign_board", size)
	return l


# ----------------------------------------------------------- painted drums
## Paints text straight onto the side of an upright drum (a water tower
## tank): the letters are a thin mesh wrapped round the curve, in flat worn
## paint, so there is no board and no floating label. It carries no Label3D.
## parent/centre: the drum's centre in parent space, front = its local +Z.
## radius: drum radius. size: arc length x height the text may use (metres).
## opts: color, name, wear (0..1 share of paint flaked off).
static func on_drum(parent: Node3D, centre: Transform3D, radius: float, size: Vector2, text: String, opts: Dictionary = {}) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = String(opts.get("name", "DrumText"))
	mi.mesh = _wrap_mesh(text, radius + LIFT, size)
	mi.transform = centre
	mi.material_override = _drum_paint(opts.get("color", Color(0.2, 0.18, 0.16)), float(opts.get("wear", 0.16)))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("no_auto_surface", true)
	mi.set_meta("drum_text", text)
	parent.add_child(mi)
	return mi


## Flat letters from a TextMesh, scaled to fit `size`, cut into narrow
## slices and bent round a circle of radius r (x becomes arc length).
static func _wrap_mesh(text: String, r: float, size: Vector2) -> ArrayMesh:
	var tm := TextMesh.new()
	tm.text = text
	tm.font_size = 64
	tm.pixel_size = 0.02
	tm.depth = 0.0
	tm.curve_step = 2.0
	tm.line_spacing = -14.0
	var box := tm.get_aabb()
	var k := minf(size.x / maxf(box.size.x, 0.01), size.y / maxf(box.size.y, 0.01))
	var mid := box.get_center()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in tm.get_surface_count():
		var arr := tm.surface_get_arrays(s)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
		for i in range(0, idx.size() - 2, 3):
			var tri: Array[Vector2] = []
			for j in 3:
				var p := (v[idx[i + j]] - mid) * k
				tri.append(Vector2(p.x, p.y))
			_wrap_tri(st, tri, r, 0)
	return st.commit()


static func _wrap_tri(st: SurfaceTool, t: Array[Vector2], r: float, depth: int) -> void:
	# Split the widest edge until every piece is narrow enough to follow the curve.
	var worst := 0
	var wide := 0.0
	for j in 3:
		var w := absf(t[j].x - t[(j + 1) % 3].x)
		if w > wide:
			wide = w
			worst = j
	if wide > r * 0.09 and depth < 8:
		var a := t[worst]
		var b := t[(worst + 1) % 3]
		var c := t[(worst + 2) % 3]
		var m := (a + b) * 0.5
		_wrap_tri(st, [a, m, c], r, depth + 1)
		_wrap_tri(st, [m, b, c], r, depth + 1)
		return
	for p in t:
		var ang := p.x / r
		var n := Vector3(sin(ang), 0, cos(ang))
		st.set_normal(n)
		st.set_uv(p * 0.3)
		st.add_vertex(n * r + Vector3(0, p.y, 0))


static var _drum_mats := {}


## Matte paint with flakes missing (alpha scissor, so it still sorts and
## fogs like the tank under it).
static func _drum_paint(col: Color, wear: float) -> StandardMaterial3D:
	var key := "%s_%.2f" % [col.to_html(), wear]
	if _drum_mats.has(key):
		return _drum_mats[key]
	var noise := FastNoiseLite.new()
	noise.seed = 43
	noise.frequency = 0.035
	noise.fractal_octaves = 4
	var src := noise.get_seamless_image(128, 128)
	var img := Image.create(128, 128, true, Image.FORMAT_RGBA8)
	for y in 128:
		for x in 128:
			var n := src.get_pixel(x, y).r
			img.set_pixel(x, y, Color(1, 1, 1, clampf((n - wear) * 6.0 + 0.5, 0.0, 1.0)))
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	m.roughness = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_drum_mats[key] = m
	return m
