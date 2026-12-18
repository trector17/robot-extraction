class_name CasinoCard3D
extends Node3D
## A real 3D playing card for the in-world blackjack table: a thin white box
## with the rank as Label3D and procedurally drawn suit pips on the face, and
## a patterned back. Lies flat on the felt (face up = +Y). The root carries
## position and yaw; an inner pivot carries the flip, so a card can slide and
## flip at the same time.
##
##   var c := CasinoCard3D.make(card_int, false)   # face down
##   parent.add_child(c)
##   c.deal(from, to, yaw, true, 0.35)              # slide + flip face up

const W := 0.12
const H := 0.168
const THICK := 0.0035
const RED := Color(0.78, 0.08, 0.1)
const BLACK := Color(0.06, 0.06, 0.08)

const CORNER := 0.0068
const TEX_W := 250
const TEX_H := 350
const BLUE := Color(0.13, 0.22, 0.55)

static var _back_tex: ImageTexture
static var _edge_mat: StandardMaterial3D
static var _back_mat: StandardMaterial3D
static var _face_mats: Dictionary = {}    # card int -> material
static var _pip_imgs: Dictionary = {}     # "suit:size:red:flip" -> Image
static var _body_mesh: ArrayMesh

var card: int = 0
var face_up: bool = false
var pivot: Node3D
var _tween: Tween


static func make(p_card: int, p_face_up: bool) -> CasinoCard3D:
	var c := CasinoCard3D.new()
	c.card = p_card
	c.name = "Card"
	c._build()
	c.set_face(p_face_up)
	return c


func rank_text() -> String:
	return CasinoBlackjack.rank_text(card)


func _build() -> void:
	_init_shared()
	pivot = Node3D.new()
	pivot.name = "Pivot"
	add_child(pivot)
	# One rounded slab: printed face on top, patterned back below, cream edge.
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = _body_mesh
	body.set_surface_override_material(0, face_material(card))
	body.set_surface_override_material(1, _back_mat)
	body.set_surface_override_material(2, _edge_mat)
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(body)


## Glossy face material for a card (texture drawn on first use, cached).
static func face_material(p_card: int) -> StandardMaterial3D:
	_init_shared()
	if not _face_mats.has(p_card):
		var m := StandardMaterial3D.new()
		m.albedo_texture = ImageTexture.create_from_image(_draw_face(p_card))
		m.roughness = 0.3
		m.metallic_specular = 0.6
		m.clearcoat_enabled = true
		m.clearcoat = 0.3
		m.clearcoat_roughness = 0.2
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		_face_mats[p_card] = m
	return _face_mats[p_card]


## Builds up to `count` not-yet-drawn face textures (call once per frame from
## a table so the first deal doesn't hitch). Returns true once all 52 exist.
static func prewarm_faces(count: int = 2) -> bool:
	var built := 0
	for c in 52:
		if _face_mats.has(c):
			continue
		if built >= count:
			return false
		face_material(c)
		built += 1
	return true


## Shows the face (up = true) or the back, instantly.
func set_face(up: bool) -> void:
	face_up = up
	pivot.rotation.z = 0.0 if up else PI


## Slides from `from` to `to` (parent-local), turning to `yaw`, and flips to
## `up` on the way. duration <= 0 snaps.
func deal(from: Vector3, to: Vector3, yaw: float, up: bool, duration: float = 0.35) -> void:
	var was_up := face_up
	face_up = up
	if _tween and _tween.is_valid():
		_tween.kill()
	if duration <= 0.0:
		position = to
		rotation.y = yaw
		pivot.rotation.z = 0.0 if up else PI
		return
	position = from
	SoundKit.cue_from(self, "card_deal", -6.0)
	var yaw0 := rotation.y
	var flip0 := 0.0 if was_up else PI
	var flip1 := 0.0 if up else (PI if was_up == up else -PI)
	if not was_up and up:
		flip0 = PI
		flip1 = 0.0
	_tween = create_tween()
	_tween.tween_method(func(t: float) -> void:
		var e := ease(t, -1.8)
		position = from.lerp(to, e) + Vector3(0, sin(t * PI) * 0.05, 0)
		rotation.y = lerp_angle(yaw0, yaw, e)
		pivot.rotation.z = lerpf(flip0, flip1, e), 0.0, 1.0, duration)


## Flips over where it lies (the dealer turning the hole card).
func flip(up: bool, duration: float = 0.3) -> void:
	if up == face_up:
		return
	face_up = up
	if _tween and _tween.is_valid():
		_tween.kill()
	if duration <= 0.0:
		pivot.rotation.z = 0.0 if up else PI
		return
	var base := position
	SoundKit.cue_from(self, "card_flip", -6.0)
	var a := pivot.rotation.z
	var b := 0.0 if up else PI
	_tween = create_tween()
	_tween.tween_method(func(t: float) -> void:
		pivot.rotation.z = lerpf(a, b, t)
		position = base + Vector3(0, sin(t * PI) * 0.06, 0), 0.0, 1.0, duration)


## Slides somewhere (e.g. split apart, or swept to the discard tray).
func slide_to(to: Vector3, duration: float = 0.3, free_after: bool = false) -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	if duration <= 0.0:
		position = to
		if free_after:
			queue_free()
		return
	_tween = create_tween()
	_tween.tween_property(self, "position", to, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if free_after:
		_tween.tween_callback(queue_free)


# ------------------------------------------------------------ shared art
static func _init_shared() -> void:
	if _body_mesh != null:
		return
	_body_mesh = CasinoArt.rounded_slab(W, H, THICK, CORNER)
	_edge_mat = StandardMaterial3D.new()
	_edge_mat.albedo_color = Color(0.86, 0.85, 0.8)
	_edge_mat.roughness = 0.7
	var bimg := _draw_back()
	bimg.generate_mipmaps()
	_back_tex = ImageTexture.create_from_image(bimg)
	_back_mat = StandardMaterial3D.new()
	_back_mat.albedo_texture = _back_tex
	_back_mat.roughness = 0.32
	_back_mat.metallic_specular = 0.6
	_back_mat.clearcoat_enabled = true
	_back_mat.clearcoat = 0.3
	_back_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


## The shared card-back material (for discard piles and shoes).
static func back_material() -> StandardMaterial3D:
	_init_shared()
	return _back_mat


## Card back: cream margin, a gold double border, a teal field with a fine
## diamond lattice and dots, and a central medallion with a lightning bolt.
static func _draw_back() -> Image:
	var w := TEX_W
	var h := TEX_H
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var cream := Color(0.97, 0.96, 0.92)
	var base := Color(0.04, 0.2, 0.28)
	var line := Color(0.1, 0.4, 0.5)
	var gold := Color(0.9, 0.7, 0.28)
	var cx := w / 2.0
	var cy := h / 2.0
	for y in h:
		for x in w:
			var bx := mini(x, w - 1 - x)
			var by := mini(y, h - 1 - y)
			var m := mini(bx, by)
			var c := base
			if m < 11:
				c = cream
			elif m < 14 or (m >= 17 and m < 18):
				c = gold
			elif m < 17:
				c = base.darkened(0.3)
			else:
				var lx := fposmod(x + y, 18.0)
				var ly := fposmod(x - y + 1800.0, 18.0)
				if lx < 1.4 or ly < 1.4:
					c = line
				elif absf(lx - 9.0) < 2.0 and absf(ly - 9.0) < 2.0:
					c = line.lightened(0.15)
			# Medallion: gold ring around a darker oval.
			var e := Vector2((x - cx) / 62.0, (y - cy) / 84.0).length()
			if e < 1.0:
				c = gold if e > 0.9 else (base.darkened(0.25) if e < 0.86 else base)
			img.set_pixel(x, y, c)
	var bolt := PackedVector2Array([Vector2(cx + 14, cy - 58), Vector2(cx - 26, cy + 6), Vector2(cx - 2, cy + 6),
		Vector2(cx - 16, cy + 58), Vector2(cx + 28, cy - 10), Vector2(cx + 4, cy - 10), Vector2(cx + 20, cy - 58)])
	CasinoArt.fill_poly(img, bolt, gold)
	_round_corners(img, Color(0.86, 0.85, 0.8, 1.0))
	return img


## Paints the texture's corners outside the rounded outline (edge colour, so
## mip filtering never bleeds a dark fringe onto the rounded geometry).
static func _round_corners(img: Image, clear: Color) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var r := CORNER / W * w
	for y in int(r) + 1:
		for x in int(r) + 1:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(Vector2(r, r))
			if d > r:
				for p in [Vector2i(x, y), Vector2i(w - 1 - x, y), Vector2i(x, h - 1 - y), Vector2i(w - 1 - x, h - 1 - y)]:
					img.set_pixelv(p, clear)


## A coloured, anti-aliased pip image (cached).
static func _pip_img(suit: int, size: int, red: bool, flip: bool) -> Image:
	var key := "%d:%d:%s:%s" % [suit, size, red, flip]
	if _pip_imgs.has(key):
		return _pip_imgs[key]
	var col := RED if red else BLACK
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var hits := 0
			for sy in 3:
				for sx in 3:
					var u := (x + (sx + 0.5) / 3.0) / size * 2.0 - 1.0
					var v := 1.0 - (y + (sy + 0.5) / 3.0) / size * 2.0
					if flip:
						v = -v
					if _in_suit(suit, u, v):
						hits += 1
			img.set_pixel(x, y, Color(col.r, col.g, col.b, hits / 9.0))
	_pip_imgs[key] = img
	return img


static func _in_suit(suit: int, u: float, v: float) -> bool:
	match suit:
		0: return _spade(u, v)
		1: return _heart(u, v)
		2: return absf(u) / 0.68 + absf(v) / 0.95 <= 1.0
	return _club(u, v)


static func _stamp(img: Image, suit: int, red: bool, center: Vector2, size: int, flip: bool = false) -> void:
	var p := _pip_img(suit, size, red, flip)
	img.blend_rect(p, Rect2i(0, 0, size, size), Vector2i(int(center.x - size / 2.0), int(center.y - size / 2.0)))


## Pip positions (fractions of the card) for ranks 2..10.
static func pip_layout(n: int) -> Array[Vector2]:
	var L := 0.31
	var M := 0.5
	var Rr := 0.69
	var out: Array[Vector2] = []
	match n:
		2: out = [Vector2(M, 0.2), Vector2(M, 0.8)]
		3: out = [Vector2(M, 0.2), Vector2(M, 0.5), Vector2(M, 0.8)]
		4: out = [Vector2(L, 0.2), Vector2(Rr, 0.2), Vector2(L, 0.8), Vector2(Rr, 0.8)]
		5: out = [Vector2(L, 0.2), Vector2(Rr, 0.2), Vector2(M, 0.5), Vector2(L, 0.8), Vector2(Rr, 0.8)]
		6: out = [Vector2(L, 0.2), Vector2(Rr, 0.2), Vector2(L, 0.5), Vector2(Rr, 0.5), Vector2(L, 0.8), Vector2(Rr, 0.8)]
		7: out = [Vector2(L, 0.2), Vector2(Rr, 0.2), Vector2(M, 0.35), Vector2(L, 0.5), Vector2(Rr, 0.5), Vector2(L, 0.8), Vector2(Rr, 0.8)]
		8: out = [Vector2(L, 0.2), Vector2(Rr, 0.2), Vector2(M, 0.35), Vector2(L, 0.5), Vector2(Rr, 0.5), Vector2(M, 0.65), Vector2(L, 0.8), Vector2(Rr, 0.8)]
		9: out = [Vector2(L, 0.2), Vector2(Rr, 0.2), Vector2(L, 0.4), Vector2(Rr, 0.4), Vector2(M, 0.5), Vector2(L, 0.6), Vector2(Rr, 0.6), Vector2(L, 0.8), Vector2(Rr, 0.8)]
		10: out = [Vector2(L, 0.2), Vector2(Rr, 0.2), Vector2(M, 0.3), Vector2(L, 0.4), Vector2(Rr, 0.4), Vector2(L, 0.6), Vector2(Rr, 0.6), Vector2(M, 0.7), Vector2(L, 0.8), Vector2(Rr, 0.8)]
	return out


## The printed face of a card: indices in both corners, pips in the
## standard layouts, a big ornate ace and stylised court art for J/Q/K.
static func _draw_face(p_card: int) -> Image:
	var w := TEX_W
	var h := TEX_H
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.985, 0.98, 0.965))
	var red := CasinoBlackjack.is_red(p_card)
	var suit := CasinoBlackjack.suit_of(p_card)
	var r := CasinoBlackjack.rank_of(p_card)
	var col := RED if red else BLACK
	var txt := CasinoBlackjack.rank_text(p_card)
	# Corner indices (rank over a small pip), turned round at the bottom.
	var ih := 34.0 if txt.length() == 1 else 27.0
	var ix := 24.0 if txt.length() == 1 else 26.0
	CasinoArt.draw_text(img, txt, Vector2(ix, 30), ih, col, 0.16)
	CasinoArt.draw_text(img, txt, Vector2(w - ix, h - 30), ih, col, 0.16, true)
	_stamp(img, suit, red, Vector2(24, 66), 24)
	_stamp(img, suit, red, Vector2(w - 24, h - 66), 24, true)
	if r == 0:
		# Ace: one large pip inside a dotted ornamental oval.
		var big := 112 if suit == 0 else 92
		_stamp(img, suit, red, Vector2(w / 2.0, h / 2.0), big)
		for k in 40:
			var a := k * TAU / 40.0
			CasinoArt.fill_circle(img, Vector2(w / 2.0 + cos(a) * 80, h / 2.0 + sin(a) * 100), 1.8, Color(col.r, col.g, col.b, 0.5))
	elif r >= 10:
		_draw_court(img, r, suit, red)
	else:
		for p in pip_layout(r + 1):
			_stamp(img, suit, red, Vector2(p.x * w, p.y * h), 46, p.y > 0.52)
	_round_corners(img, Color(0.86, 0.85, 0.8, 1.0))
	img.generate_mipmaps()
	return img


## Court card: a framed, mirrored half-figure (a visored pilot in robes)
## with a crown (K), a tiara (Q) or a feathered cap (J).
static func _draw_court(img: Image, r: int, suit: int, red: bool) -> void:
	var w := TEX_W
	var h := TEX_H
	var fx0 := 44
	var fy0 := 40
	var fx1 := w - 44
	var fy1 := h - 40
	var ink := RED if red else BLUE
	var robes: Array[Color] = [Color(0.12, 0.42, 0.3), Color(0.15, 0.25, 0.62), Color(0.72, 0.12, 0.12)]
	var robe: Color = robes[r - 10]
	var gold := Color(0.92, 0.72, 0.22)
	var skin := Color(0.96, 0.82, 0.66)
	var cream := Color(0.99, 0.95, 0.84)
	img.fill_rect(Rect2i(fx0, fy0, fx1 - fx0, fy1 - fy0), ink)
	img.fill_rect(Rect2i(fx0 + 3, fy0 + 3, fx1 - fx0 - 6, fy1 - fy0 - 6), cream)
	# Draw the top half into its own image, then mirror it into the bottom.
	var hw := fx1 - fx0 - 6
	var hh := (fy1 - fy0 - 6) / 2
	var half := Image.create(hw, hh, false, Image.FORMAT_RGBA8)
	half.fill(cream)
	var cx := hw / 2.0
	for y in hh:
		for x in hw:
			if (x + y) % 12 == 0 or (x - y + 1200) % 12 == 0:
				half.set_pixel(x, y, cream.lerp(gold, 0.35))
	# Robe: shoulders with gold stripes, a tabard and a collar.
	var shoulders := PackedVector2Array([Vector2(8, hh), Vector2(18, hh - 46), Vector2(cx - 18, hh - 62), Vector2(cx + 18, hh - 62), Vector2(hw - 18, hh - 46), Vector2(hw - 8, hh)])
	CasinoArt.fill_poly(half, shoulders, robe)
	for k in 5:
		var sx := 22.0 + k * (hw - 44.0) / 4.0
		CasinoArt.fill_poly(half, PackedVector2Array([Vector2(sx - 3, hh), Vector2(sx - 2, hh - 44), Vector2(sx + 2, hh - 44), Vector2(sx + 3, hh)]), gold)
	CasinoArt.fill_poly(half, PackedVector2Array([Vector2(cx - 16, hh - 62), Vector2(cx + 16, hh - 62), Vector2(cx + 8, hh), Vector2(cx - 8, hh)]), ink)
	CasinoArt.fill_poly(half, PackedVector2Array([Vector2(cx - 22, hh - 60), Vector2(cx + 22, hh - 60), Vector2(cx + 20, hh - 52), Vector2(cx - 20, hh - 52)]), gold)
	# Head with a visor band.
	var hy := hh - 92.0
	CasinoArt.fill_circle(half, Vector2(cx, hy), 23, skin)
	half.fill_rect(Rect2i(int(cx - 20), int(hy - 6), 40, 9), Color(0.08, 0.1, 0.14))
	half.fill_rect(Rect2i(int(cx - 17), int(hy - 4), 34, 3), Color(0.35, 0.9, 1.0))
	CasinoArt.fill_circle(half, Vector2(cx, hy + 12), 3, ink.lightened(0.2))
	match r:
		12:   # crown
			var crown := PackedVector2Array([Vector2(cx - 24, hy - 16), Vector2(cx - 26, hy - 42), Vector2(cx - 13, hy - 28), Vector2(cx, hy - 48), Vector2(cx + 13, hy - 28), Vector2(cx + 26, hy - 42), Vector2(cx + 24, hy - 16)])
			CasinoArt.fill_poly(half, crown, gold)
			for jx in [-13.0, 0.0, 13.0]:
				CasinoArt.fill_circle(half, Vector2(cx + jx, hy - 21), 3.2, ink)
		11:   # hair and a tiara
			CasinoArt.fill_poly(half, PackedVector2Array([Vector2(cx - 27, hy + 18), Vector2(cx - 28, hy - 12), Vector2(cx - 18, hy - 24), Vector2(cx + 18, hy - 24), Vector2(cx + 28, hy - 12), Vector2(cx + 27, hy + 18), Vector2(cx + 21, hy + 4), Vector2(cx + 20, hy - 14), Vector2(cx - 20, hy - 14), Vector2(cx - 21, hy + 4)]), Color(0.45, 0.25, 0.1))
			var tiara := PackedVector2Array([Vector2(cx - 20, hy - 17), Vector2(cx - 8, hy - 30), Vector2(cx, hy - 38), Vector2(cx + 8, hy - 30), Vector2(cx + 20, hy - 17)])
			CasinoArt.fill_poly(half, tiara, gold)
			CasinoArt.fill_circle(half, Vector2(cx, hy - 27), 4, ink)
		_:    # jack: cap with a feather
			CasinoArt.fill_poly(half, PackedVector2Array([Vector2(cx - 26, hy - 12), Vector2(cx - 18, hy - 32), Vector2(cx + 20, hy - 34), Vector2(cx + 28, hy - 12)]), ink)
			half.fill_rect(Rect2i(int(cx - 27), int(hy - 15), 55, 5), gold)
			CasinoArt.fill_poly(half, PackedVector2Array([Vector2(cx + 16, hy - 30), Vector2(cx + 44, hy - 58), Vector2(cx + 36, hy - 34)]), gold.lightened(0.2))
	# Held item on the left: sword (K), flower (Q), wrench (J).
	var ix := 30.0
	match r:
		12:
			half.fill_rect(Rect2i(int(ix - 2), 18, 5, hh - 40), Color(0.75, 0.78, 0.82))
			half.fill_rect(Rect2i(int(ix - 9), hh - 26, 19, 4), gold)
		11:
			half.fill_rect(Rect2i(int(ix - 1), 40, 3, hh - 50), Color(0.2, 0.5, 0.25))
			for k in 5:
				var a := k * TAU / 5.0
				CasinoArt.fill_circle(half, Vector2(ix + cos(a) * 7, 36 + sin(a) * 7), 5, ink.lightened(0.15))
			CasinoArt.fill_circle(half, Vector2(ix, 36), 4, gold)
		_:
			half.fill_rect(Rect2i(int(ix - 2), 34, 5, hh - 46), Color(0.7, 0.72, 0.76))
			CasinoArt.fill_circle(half, Vector2(ix, 30), 9, Color(0.7, 0.72, 0.76))
			half.fill_rect(Rect2i(int(ix - 3), 18, 7, 12), cream)
	half.blend_rect(_pip_img(suit, 26, red, false), Rect2i(0, 0, 26, 26), Vector2i(hw - 36, 8))
	img.blit_rect(half, Rect2i(0, 0, hw, hh), Vector2i(fx0 + 3, fy0 + 3))
	var flipped := half.duplicate() as Image
	flipped.flip_x()
	flipped.flip_y()
	img.blit_rect(flipped, Rect2i(0, 0, hw, hh), Vector2i(fx0 + 3, fy0 + 3 + hh))
	img.fill_rect(Rect2i(fx0 + 3, fy0 + 3 + hh - 1, hw, 2), ink)


static func _heart(u: float, v: float) -> bool:
	# Two lobes on top, a point at the bottom.
	if Vector2(u + 0.42, v - 0.35).length() < 0.47 or Vector2(u - 0.42, v - 0.35).length() < 0.47:
		return true
	return v <= 0.38 and v >= -0.9 and absf(u) <= (v + 0.9) * 0.68


static func _spade(u: float, v: float) -> bool:
	if _heart(u, -v + 0.25):
		return v > -0.55
	# Stem with a flared foot.
	return v <= -0.3 and v >= -0.95 and absf(u) <= 0.08 + (-0.3 - v) * 0.45


static func _club(u: float, v: float) -> bool:
	if Vector2(u, v - 0.42).length() < 0.36:
		return true
	if Vector2(u - 0.42, v + 0.05).length() < 0.36 or Vector2(u + 0.42, v + 0.05).length() < 0.36:
		return true
	if Vector2(u, v).length() < 0.2:
		return true
	return v <= 0.0 and v >= -0.95 and absf(u) <= 0.07 + (-v) * 0.3
