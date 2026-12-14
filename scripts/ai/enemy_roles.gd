class_name EnemyRoles
extends RefCounted
## C70: enemy roles beyond the original four, and the role glyph.
##
## Roles (tuning in data/mechanics/ai.json "roles", behaviour in ai_brain.gd):
##   skirmisher, trooper, brawler, sentinel  - the original four
##   marksman     - keeps long range and backs off when you close in (Longshot)
##   medic        - hangs back; walks to the most hurt ally and drops a Mend
##                  Field on it (Patch Medic)
##   shieldbearer - stands between a squadmate and you, Bulwark dome up
##
## Density: support roles never add bots. role_swaps in ai.json turns the
## last member of some squads into a support type one for one (swap_type).
##
## Glyph: a small faction-coloured emblem over every brain-driven bot's head
## (fixed on-screen size, so it reads at range). Shape = role, colour =
## faction (C53 FactionMarks), so the two read together and stay
## colour-blind safe.

## ai_config.gd has no class_name: preloaded so yard.gd / the director can
## use this file without loading the brain.
const AIConfigRef := preload("res://scripts/ai/ai_config.gd")
const GLYPH_NAME := "RoleGlyph"
const TEX := 64

## role -> glyph shape. Unknown roles draw nothing.
const SHAPES := {
	"skirmisher": "double_chevron",
	"trooper": "chevron_bar",
	"brawler": "cross_blades",
	"sentinel": "diamond",
	"marksman": "crosshair",
	"medic": "plus",
	"shieldbearer": "shield",
}

static var _tex_cache: Dictionary = {}


static func cfg() -> Dictionary:
	return AIConfigRef.section("role_glyph")


## The enemy type a roster slot spawns as. `base` = roster type, `squad_no`
## = 0-based squad number within its roster entry, `last_member` = this bot
## is the last one of a full squad of `squad_size`.
static func swap_type(base: String, squad_no: int, squad_size: int, last_member: bool) -> String:
	var rs := AIConfigRef.section("role_swaps")
	if not last_member or squad_size < int(rs.get("min_squad", 2)):
		return base
	var nth := maxi(1, int(rs.get("every_nth_squad", 2)))
	if squad_no % nth != 0:
		return base
	var to := String((rs.get("by_type", {}) as Dictionary).get(base, ""))
	return to if to != "" and PartDB.enemy_types.has(to) else base


## Classic Outer Yard: the last bot of a listed type becomes the support type.
static func yard_swap(base: String, index: int, count: int) -> String:
	if count < 2 or index != count - 1:
		return base
	var to := String((AIConfigRef.section("role_swaps").get("yard", {}) as Dictionary).get(base, ""))
	return to if to != "" and PartDB.enemy_types.has(to) else base


# ------------------------------------------------------------------ glyph
## Adds or refreshes the glyph over `body` for `role`. Returns the sprite
## (null when the role has no glyph).
static func apply_glyph(body: Node3D, role: String, col: Color) -> Sprite3D:
	if body == null:
		return null
	var s := body.get_node_or_null(GLYPH_NAME) as Sprite3D
	if not SHAPES.has(role):
		if s:
			s.visible = false
		return s
	if s == null:
		s = Sprite3D.new()
		s.name = GLYPH_NAME
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		s.fixed_size = true
		s.shaded = false
		s.double_sided = true
		s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var c := cfg()
		# fixed_size: world height scales with distance. About 704 px per
		# unit at 1080p and the 75 deg camera, so this is ~size_px tall.
		s.pixel_size = float(c.get("size_px", 32.0)) / 704.0 / float(TEX)
		var ch: Variant = body.get("chest_height")
		s.position = Vector3(0, (float(ch) if ch != null else 1.0) + float(c.get("height", 1.85)), 0)
		# Bottom edge on the anchor, so at any range it sits above the name
		# tag instead of growing down over it.
		s.offset = Vector2(0, TEX * 0.5)
		body.add_child(s)
	s.texture = glyph_texture(role)
	s.modulate = Color(col.r, col.g, col.b, float(cfg().get("alpha", 0.95)))
	s.set_meta("role", role)
	s.visible = true
	return s


static func glyph_texture(role: String) -> Texture2D:
	var shape := String(SHAPES.get(role, ""))
	if shape == "":
		return null
	if _tex_cache.has(shape):
		return _tex_cache[shape]
	var img := Image.create(TEX, TEX, true, Image.FORMAT_RGBA8)
	var mask := PackedByteArray()
	mask.resize(TEX * TEX)
	for y in TEX:
		for x in TEX:
			var u := (float(x) + 0.5) / TEX * 2.0 - 1.0
			var v := (float(y) + 0.5) / TEX * 2.0 - 1.0
			mask[y * TEX + x] = 1 if _inside(shape, u, -v) else 0
	# White fill with a dark outline (modulate tints the fill; the outline
	# stays dark so the glyph reads against sky and bright fog).
	const R := 3
	for y in TEX:
		for x in TEX:
			if mask[y * TEX + x] == 1:
				img.set_pixel(x, y, Color(1, 1, 1, 1))
				continue
			var near := false
			for dy in range(-R, R + 1):
				for dx in range(-R, R + 1):
					if dx * dx + dy * dy > R * R + 1:
						continue
					var xx := x + dx
					var yy := y + dy
					if xx >= 0 and yy >= 0 and xx < TEX and yy < TEX and mask[yy * TEX + xx] == 1:
						near = true
						break
				if near:
					break
			img.set_pixel(x, y, Color(0.03, 0.03, 0.04, 0.85) if near else Color(0, 0, 0, 0))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[shape] = tex
	return tex


## Shape tests in a [-1, 1] square, y up.
static func _inside(shape: String, x: float, y: float) -> bool:
	match shape:
		"plus":
			return (absf(x) < 0.22 and absf(y) < 0.78) or (absf(y) < 0.22 and absf(x) < 0.78)
		"shield":
			# Heater shield: flat top, straight sides, curved point, with a
			# hollow centre bar so it doesn't read as a blob at range.
			var outer := _shield(x, y, 1.0)
			var inner := _shield(x, y * 1.0 + 0.0, 0.62)
			return outer and not (inner and absf(x) > 0.12)
		"crosshair":
			var r := sqrt(x * x + y * y)
			if r > 0.5 and r < 0.72:
				return true
			if absf(x) < 0.09 and absf(y) > 0.28 and absf(y) < 0.92:
				return true
			if absf(y) < 0.09 and absf(x) > 0.28 and absf(x) < 0.92:
				return true
			return r < 0.13
		"diamond":
			var m := absf(x) + absf(y)
			return (m < 0.9 and m > 0.56) or m < 0.2
		"double_chevron":
			return _chevron(x, y - 0.36) or _chevron(x, y + 0.3)
		"chevron_bar":
			return _chevron(x, y - 0.45) or (absf(x) < 0.62 and absf(y + 0.62) < 0.13)
		"cross_blades":
			var d1 := absf(x - y) / sqrt(2.0)
			var d2 := absf(x + y) / sqrt(2.0)
			var inb := absf(x) < 0.8 and absf(y) < 0.8
			return inb and (d1 < 0.15 or d2 < 0.15)
	return false


## A ^ chevron centred at the origin, arms 0.17 thick.
static func _chevron(x: float, y: float) -> bool:
	if absf(x) > 0.82:
		return false
	var ridge := 0.25 - absf(x) * 0.75
	return y < ridge and y > ridge - 0.3


static func _shield(x: float, y: float, s: float) -> bool:
	var xs := x / s
	var ys := y / s
	if ys > 0.8 or ys < -0.95 or absf(xs) > 0.72:
		return false
	if ys >= 0.0:
		return true
	# Lower half narrows to a point along a curve.
	var half := 0.72 * sqrt(maxf(0.0, 1.0 - (ys / -0.95) * (ys / -0.95)))
	return absf(xs) < half

