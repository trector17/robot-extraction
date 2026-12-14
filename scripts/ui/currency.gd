class_name Currency
extends RefCounted
## The game's four currencies in one place (C26 / improvements N8): a small
## icon for each (drawn in code, no image files), a colour, and a one-line
## tooltip that says what it is, where it comes from and where it goes.
## Used by the mech bay header, the Salvage Bay, the hub wallet, Gearhead's
## shelf tags and the casino cashier so a price always shows its currency.
##
##   hb.add_child(Currency.tag("credits", "750 Cr", 22))      # icon + label + tooltip
##   Currency.on_button(buy_button, "credits")                # icon on a price button
##   Currency.sprite3d(price_tag, "chips", Vector3(...))      # icon on a 3D price card
##   Currency.rich(wallet_rtl, "fame", "12 Fame", col)        # icon inside a RichTextLabel

const ORDER: Array[String] = ["credits", "scrap", "chips", "fame"]
const ICON_PX := 32

const INFO := {
	"credits": {"name": "Credits", "color": Color(1.0, 0.82, 0.48),
		"tip": "Credits (Cr): hub money. Earned selling parts and valuables, Ring purses and contracts; spent at Gearhead's, the crate counter, gadgets, Chips and workshop repairs, refines and fuses."},
	"scrap": {"name": "Scrap", "color": Color(1.0, 0.86, 0.35),
		"tip": "Scrap: mech bay material. Hauled out of raids and from breaking down parts (or Tally's exchange); spent on repairs, upgrades, fabrication and research."},
	"chips": {"name": "Chips", "color": Color(0.5, 0.94, 1.0),
		"tip": "Chips: casino tokens. Bought for 1 Cr each at the Lucky Bolt cashier and bet on tables and Ring bouts; cash back to Credits there (10% fee)."},
	"fame": {"name": "Fame", "color": Color(0.85, 0.65, 1.0),
		"tip": "Fame: your reputation, never spent. Earned winning in the Ring, raids and contracts; higher ranks open Gearhead's top tiers and Ring divisions."},
}

static var _icons: Dictionary = {}


static func display_name(cur: String) -> String:
	return String((INFO.get(cur, {}) as Dictionary).get("name", cur.capitalize()))


static func color(cur: String) -> Color:
	return (INFO.get(cur, {}) as Dictionary).get("color", Color.WHITE)


## One line: what the currency is, where it comes from, where it goes.
static func tip(cur: String) -> String:
	return String((INFO.get(cur, {}) as Dictionary).get("tip", ""))


## The four tips, one per line (for a wallet readout's tooltip).
static func all_tips() -> String:
	var lines: Array[String] = []
	for c in ORDER:
		lines.append(tip(c))
	return "\n".join(lines)


## A small square icon for the currency (cached ImageTexture).
static func icon(cur: String) -> Texture2D:
	if _icons.has(cur):
		return _icons[cur]
	var img := Image.create(ICON_PX, ICON_PX, false, Image.FORMAT_RGBA8)
	const SS := 4  # supersamples per axis, for smooth edges
	for py in ICON_PX:
		for px in ICON_PX:
			var acc := Color(0, 0, 0, 0)
			for sy in SS:
				for sx in SS:
					var x := ((px + (sx + 0.5) / SS) / ICON_PX) * 2.0 - 1.0
					var y := ((py + (sy + 0.5) / SS) / ICON_PX) * 2.0 - 1.0
					var c := _shade(cur, x, y)
					acc += Color(c.r * c.a, c.g * c.a, c.b * c.a, c.a)
			acc /= float(SS * SS)
			if acc.a > 0.0:
				acc = Color(acc.r / acc.a, acc.g / acc.a, acc.b / acc.a, acc.a)
			img.set_pixel(px, py, acc)
	var tex := ImageTexture.create_from_image(img)
	_icons[cur] = tex
	return tex


## Colour of the icon at (x, y) in [-1, 1] (y down). Transparent outside.
static func _shade(cur: String, x: float, y: float) -> Color:
	var r := sqrt(x * x + y * y)
	var a := atan2(y, x)
	var none := Color(0, 0, 0, 0)
	match cur:
		"credits":  # gold coin: dark rim, raised face, a stamped "C"
			if r > 0.92:
				return none
			if r > 0.78:
				return Color(0.62, 0.42, 0.08)
			var face := Color(1.0, 0.8, 0.25).lerp(Color(1.0, 0.95, 0.6), clampf(-(x + y) * 0.4 + 0.3, 0.0, 1.0))
			if r > 0.28 and r < 0.52 and not (x > 0.12 and absf(y) < 0.22):
				return Color(0.62, 0.42, 0.08)
			return face
		"scrap":  # steel cog with a rust spot and a bolt hole
			var teeth := 0.74 + (0.16 if fposmod(a * 8.0 / TAU, 1.0) < 0.5 else 0.0)
			if r > teeth or r < 0.26:
				return none
			if r < 0.36:
				return Color(0.35, 0.35, 0.38)
			var steel := Color(0.72, 0.74, 0.78).lerp(Color(0.92, 0.93, 0.96), clampf(-(x + y) * 0.5 + 0.2, 0.0, 1.0))
			if Vector2(x - 0.3, y - 0.32).length() < 0.2:
				return Color(0.78, 0.42, 0.16)
			return steel
		"chips":  # casino chip: cyan disc, white edge spots, inner ring
			if r > 0.92:
				return none
			if r > 0.66:
				return Color(0.95, 0.97, 1.0) if fposmod(a * 6.0 / TAU, 1.0) < 0.35 else Color(0.1, 0.62, 0.78)
			if r > 0.56:
				return Color(0.92, 0.96, 1.0)
			return Color(0.18, 0.78, 0.92).lerp(Color(0.55, 0.95, 1.0), clampf(-(x + y) * 0.4 + 0.2, 0.0, 1.0))
		"fame":  # five-point star
			var k := fposmod(a + PI / 2.0, TAU / 5.0) - TAU / 10.0  # angle from the nearest point
			var edge := lerpf(0.95, 0.42, absf(k) / (TAU / 10.0))
			if r > edge:
				return none
			if r > edge - 0.12:
				return Color(0.45, 0.25, 0.65)
			return Color(0.78, 0.55, 1.0).lerp(Color(0.95, 0.85, 1.0), clampf(-(x + y) * 0.5, 0.0, 1.0))
	return none


## Icon + amount label in a row, with the currency's tooltip. The Label is
## child "Amount" (see amount_label()) so callers can keep updating it.
static func tag(cur: String, text: String, font_size: int = 16, col: Variant = null) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.name = "%sTag" % display_name(cur)
	hb.add_theme_constant_override("separation", 5)
	hb.mouse_filter = Control.MOUSE_FILTER_STOP
	hb.tooltip_text = tip(cur)
	hb.set_meta("currency", cur)
	var tr := TextureRect.new()
	tr.name = "Icon"
	tr.texture = icon(cur)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var px := roundi(font_size * 1.05)
	tr.custom_minimum_size = Vector2(px, px)
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(tr)
	var l := Label.new()
	l.name = "Amount"
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color(cur) if col == null else (col as Color))
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(l)
	return hb


static func amount_label(tag_node: Control) -> Label:
	return tag_node.get_node("Amount") as Label


## Puts the currency icon on a price button and adds its tooltip line.
static func on_button(b: Button, cur: String, icon_px: int = 18) -> Button:
	b.icon = icon(cur)
	b.expand_icon = false
	b.add_theme_constant_override("icon_max_width", icon_px)
	b.tooltip_text = tip(cur) if b.tooltip_text == "" else b.tooltip_text + "\n" + tip(cur)
	return b


## Appends icon + coloured text to a RichTextLabel (built with the push API,
## because [img] BBCode needs a file path and these icons live in memory).
static func rich(rtl: RichTextLabel, cur: String, text: String, col: Color, icon_px: int = 18) -> void:
	rtl.add_image(icon(cur), icon_px, icon_px, Color.WHITE, INLINE_ALIGNMENT_CENTER)
	rtl.push_color(col)
	rtl.add_text(" " + text)
	rtl.pop()


## A flat icon for in-world price cards and signs. Faces +Z like Label3D.
static func sprite3d(parent: Node3D, cur: String, pos: Vector3, pixel_size: float = 0.0016) -> Sprite3D:
	var s := Sprite3D.new()
	s.name = "%sIcon" % display_name(cur)
	s.texture = icon(cur)
	s.pixel_size = pixel_size
	s.position = pos
	s.shaded = false
	s.double_sided = false
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	parent.add_child(s)
	return s


## Moves icon sprite s (a child of label l) onto one line of l (0 = first):
## just after `prefix` (the start of that line), or before the line when
## prefix is "". Assumes the label's default centred alignment.
static func pin_to_label(s: Sprite3D, l: Label3D, prefix: String, line: int = 0) -> void:
	var font: Font = l.font if l.font else ThemeDB.fallback_font
	var text := l.text.get_slice("\n", line).strip_edges()  # Label3D trims edge spaces
	var w_line := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.font_size).x * l.pixel_size
	var w_pre := font.get_string_size(prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, l.font_size).x * l.pixel_size
	var line_h := font.get_height(l.font_size) * l.pixel_size
	var half_icon := s.texture.get_width() * s.pixel_size * 0.5 if s.texture else 0.0
	var x := -w_line / 2.0 + w_pre + half_icon + 0.004 if prefix != "" else -w_line / 2.0 - half_icon - 0.004
	s.position = Vector3(x, line_h * (l.text.count("\n") / 2.0 - line), 0.002)
