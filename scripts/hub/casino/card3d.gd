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

static var _suit_tex: Array[ImageTexture] = []
static var _back_tex: ImageTexture
static var _edge_mat: StandardMaterial3D
static var _face_mat: StandardMaterial3D
static var _back_mat: StandardMaterial3D
static var _pip_mats: Dictionary = {}     # "suit:red" -> material
static var _body_mesh: BoxMesh
static var _face_mesh: QuadMesh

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
	var body := MeshInstance3D.new()
	body.mesh = _body_mesh
	body.material_override = _edge_mat
	body.position.y = THICK / 2
	pivot.add_child(body)
	# Face (+Y) and back (-Y).
	var face := MeshInstance3D.new()
	face.mesh = _face_mesh
	face.material_override = _face_mat
	face.rotation.x = -PI / 2
	face.position.y = THICK + 0.0002
	pivot.add_child(face)
	var back := MeshInstance3D.new()
	back.mesh = _face_mesh
	back.material_override = _back_mat
	back.rotation.x = PI / 2
	back.position.y = -0.0002
	pivot.add_child(back)
	var red := CasinoBlackjack.is_red(card)
	var col := RED if red else BLACK
	var suit := CasinoBlackjack.suit_of(card)
	var top := THICK + 0.0006
	# Corner indices (rank over a small pip), top-left and bottom-right.
	for corner in [-1, 1]:
		var sgn := float(corner)
		var l := Label3D.new()
		l.text = rank_text()
		l.font_size = 64
		l.pixel_size = 0.0005
		l.modulate = col
		l.outline_size = 0
		l.double_sided = false
		l.alpha_cut = Label3D.ALPHA_CUT_DISCARD
		l.rotation = Vector3(-PI / 2, 0.0 if corner < 0 else PI, 0)
		l.position = Vector3(sgn * (W / 2 - 0.019), top, sgn * (H / 2 - 0.021))
		pivot.add_child(l)
		var pip := _pip(suit, red, 0.021)
		pip.rotation = Vector3(-PI / 2, 0.0 if corner < 0 else PI, 0)
		pip.position = Vector3(sgn * (W / 2 - 0.019), top, sgn * (H / 2 - 0.05))
		pivot.add_child(pip)
	# Big centre pip; face cards get a framed letter instead.
	var r := CasinoBlackjack.rank_of(card)
	if r >= 10:
		var frame := MeshInstance3D.new()
		var fq := QuadMesh.new()
		fq.size = Vector2(W * 0.56, H * 0.6)
		frame.mesh = fq
		frame.material_override = _pip_mat_plain(Color(0.98, 0.9, 0.62) if red else Color(0.75, 0.85, 1.0))
		frame.rotation.x = -PI / 2
		frame.position.y = top - 0.0002
		pivot.add_child(frame)
		var big := Label3D.new()
		big.text = rank_text()
		big.font_size = 96
		big.pixel_size = 0.0006
		big.modulate = col
		big.outline_size = 0
		big.double_sided = false
		big.alpha_cut = Label3D.ALPHA_CUT_DISCARD
		big.rotation.x = -PI / 2
		big.position = Vector3(0, top, -0.014)
		pivot.add_child(big)
		var small := _pip(suit, red, 0.036)
		small.rotation.x = -PI / 2
		small.position = Vector3(0, top, 0.031)
		pivot.add_child(small)
	else:
		var centre := _pip(suit, red, 0.06 if r == 0 else 0.048)
		centre.rotation.x = -PI / 2
		centre.position = Vector3(0, top, 0)
		pivot.add_child(centre)


func _pip(suit: int, red: bool, size: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	mi.mesh = q
	var key := "%d:%s" % [suit, red]
	if not _pip_mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_texture = _suit_tex[suit]
		m.albedo_color = RED if red else BLACK
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.5
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_pip_mats[key] = m
	mi.material_override = _pip_mats[key]
	return mi


static func _pip_mat_plain(c: Color) -> StandardMaterial3D:
	var key := "plain:" + c.to_html()
	if not _pip_mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.8
		_pip_mats[key] = m
	return _pip_mats[key]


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
	_body_mesh = BoxMesh.new()
	_body_mesh.size = Vector3(W, THICK, H)
	_face_mesh = QuadMesh.new()
	_face_mesh.size = Vector2(W * 0.97, H * 0.97)
	_edge_mat = StandardMaterial3D.new()
	_edge_mat.albedo_color = Color(0.93, 0.92, 0.88)
	_edge_mat.roughness = 0.7
	_face_mat = StandardMaterial3D.new()
	_face_mat.albedo_color = Color(0.99, 0.985, 0.97)
	_face_mat.roughness = 0.6
	_back_tex = ImageTexture.create_from_image(_draw_back())
	_back_mat = StandardMaterial3D.new()
	_back_mat.albedo_texture = _back_tex
	_back_mat.roughness = 0.6
	for s in 4:
		_suit_tex.append(ImageTexture.create_from_image(_draw_suit(s)))


## Card back: deep teal with a gold border and a diamond lattice.
static func _draw_back() -> Image:
	var w := 70
	var h := 98
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var base := Color(0.05, 0.22, 0.3)
	var line := Color(0.12, 0.45, 0.55)
	var gold := Color(0.92, 0.72, 0.3)
	for y in h:
		for x in w:
			var c := base
			var bx := mini(x, w - 1 - x)
			var by := mini(y, h - 1 - y)
			if bx < 3 or by < 3:
				c = Color(0.97, 0.96, 0.92)
			elif bx < 5 or by < 5:
				c = gold
			elif (x + y) % 10 == 0 or (x - y + 1000) % 10 == 0:
				c = line
			var dx := absf(x - w / 2.0) / 14.0
			var dy := absf(y - h / 2.0) / 18.0
			if dx + dy < 1.0:
				c = gold if dx + dy > 0.7 else base.lightened(0.15)
			img.set_pixel(x, y, c)
	return img


## Suit pip as a white-on-transparent mask (tinted by the material).
static func _draw_suit(suit: int) -> Image:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var u := (x + 0.5) / n * 2.0 - 1.0    # -1..1, +right
			var v := 1.0 - (y + 0.5) / n * 2.0    # -1..1, +up
			var inside := false
			match suit:
				0: inside = _spade(u, v)
				1: inside = _heart(u, v)
				2: inside = absf(u) / 0.68 + absf(v) / 0.95 <= 1.0
				_: inside = _club(u, v)
			img.set_pixel(x, y, Color(1, 1, 1, 1) if inside else Color(1, 1, 1, 0))
	return img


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
