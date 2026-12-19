class_name A11y
extends RefCounted
## Accessibility helpers (C55). Settings > Accessibility writes the static
## state below (Settings._apply_key), and every screen reads it from here:
##
##   Rarity, second cue   A11y.pips(tier) / A11y.tier_tag(tier) for text,
##                        A11y.draw_pips(canvas, ...) for drawn tiles. One pip
##                        per rung of the tier ladder (Junk 1 ... Mystic 7), so
##                        rarity never relies on colour alone.
##   Colour-blind palette A11y.palette = PALETTE_CB swaps Loot.tier_color to
##                        a ladder that keeps Standard and Mystic apart on the
##                        blue-yellow axis red-green colour blindness keeps.
##   Text size            A11y.text_scale (0.9..1.3): A11y.fs(size) for one
##                        size, A11y.scale_text(root) for a whole Control tree
##                        (HUD, pause menu, tooltips, item details). The mech
##                        bay keeps its fitted 1600x900 layout (C1, PR 81 cap).
##   Reduce flashing      A11y.flash_scale() multiplies screen shake, the
##                        headset static / hurt tint, TAKING FIRE, lightning
##                        and muzzle flashes; A11y.steady() stops blinking.
##   Sound captions       A11y.captions + SoundCaptions.say(cue, pos) (see
##                        scripts/ui/sound_captions.gd).

const TEXT_SCALE_MIN := 0.9
const TEXT_SCALE_MAX := 1.3
const PALETTE_STANDARD := 0
const PALETTE_CB := 1
const PALETTE_NAMES: Array[String] = ["Standard", "Colour-blind safe"]
## Flash strength while "Reduce flashing" is on.
const REDUCED_FLASH := 0.3
const PIP := "●"
const _FS_META := "_a11y_base_fs"
const _CAP_META := "_a11y_max_scale"
const RICH_SIZES := ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size", "mono_font_size"]

## Colour-blind safe rarity ladder. Deuteranopes / protanopes lose the
## red-green axis, so Standard green and Mystic red both turn olive. Here
## Standard is cyan (reads light blue) and Refined a deeper blue (apart from
## cyan by lightness), Elite is a light magenta (reads pale lavender-grey,
## apart from both blues by lightness), Legendary stays orange (reads yellow)
## and Mystic stays red (reads dark olive). Pips carry the rest.
const CB_TIER_COLORS: Array[Color] = [
	Color(0.35, 0.35, 0.35), Color(0.85, 0.83, 0.78), Color(0.25, 0.85, 0.95),
	Color(0.32, 0.45, 1.0), Color(0.88, 0.55, 1.0), Color(1.0, 0.6, 0.1), Color(1.0, 0.18, 0.25)]

static var palette: int = PALETTE_STANDARD
static var text_scale: float = 1.0
static var reduce_flashing: bool = false
static var captions: bool = false


# ------------------------------------------------------------------- rarity
## Tier colour under the colour-blind palette, or null when the standard
## palette is in use (Loot.tier_color then reads data/loot.json).
static func palette_color(tier: int) -> Variant:
	if palette != PALETTE_CB:
		return null
	return CB_TIER_COLORS[clampi(tier, 0, CB_TIER_COLORS.size() - 1)]


## Number of pips for a tier: Junk 1 ... Mystic 7.
static func pip_count(tier: int) -> int:
	return clampi(tier, 0, CB_TIER_COLORS.size() - 1) + 1


## "●●●" for Standard. Text form of the rarity cue.
static func pips(tier: int) -> String:
	return PIP.repeat(pip_count(tier))


## "●●● Standard": tier name with its pips.
static func tier_tag(tier: int) -> String:
	return "%s %s" % [pips(tier), Loot.tier_name(tier)]


## Draws the tier pips as small diamonds centred on `center` (a grid tile's
## rarity bar). `px` is the diamond width.
static func draw_pips(ci: CanvasItem, center: Vector2, tier: int, col: Color, px: float, alpha: float = 1.0) -> void:
	var n := pip_count(tier)
	var gap := px * 0.45
	var w := n * px + (n - 1) * gap
	var x0 := center.x - w * 0.5 + px * 0.5
	var h := px * 0.5
	# Dark pill behind the row so the pips read over any art or bar colour.
	var pill := Rect2(center.x - w * 0.5 - px * 0.6, center.y - h - 3.0, w + px * 1.2, px + 6.0)
	ci.draw_rect(pill, Color(0.02, 0.025, 0.035, 0.8 * alpha))
	for i in n:
		var c := Vector2(x0 + i * (px + gap), center.y)
		var outer := PackedVector2Array([c + Vector2(0, -h - 1.5), c + Vector2(h + 1.5, 0), c + Vector2(0, h + 1.5), c + Vector2(-h - 1.5, 0)])
		var inner := PackedVector2Array([c + Vector2(0, -h), c + Vector2(h, 0), c + Vector2(0, h), c + Vector2(-h, 0)])
		ci.draw_colored_polygon(outer, Color(0, 0, 0, 0.85 * alpha))
		ci.draw_colored_polygon(inner, Color(col.lightened(0.15), alpha))


# --------------------------------------------------------------- text size
static func fs(size: int) -> int:
	return maxi(1, int(round(size * text_scale)))


## Scales every font size under `root` by text_scale. The unscaled size is
## kept in a meta, so calling it again after the setting changes re-scales
## from the original instead of compounding.
static func scale_text(root: Node) -> void:
	if root == null:
		return
	_scale_node(root)
	for n in root.find_children("*", "Control", true, false):
		_scale_node(n)


## Caps the text scale of `c` (and re-scales it): for fixed-size HUD strips
## that would overlap their neighbours at 130%.
static func cap_scale(c: Control, max_scale: float) -> void:
	c.set_meta(_CAP_META, max_scale)
	_scale_node(c)


static func _scale_node(n: Node) -> void:
	if not n is Control:
		return
	var c := n as Control
	var k := minf(text_scale, float(c.get_meta(_CAP_META, TEXT_SCALE_MAX)))
	var names: Array = RICH_SIZES if c is RichTextLabel else ["font_size"]
	var base: Dictionary = c.get_meta(_FS_META, {})
	for key: String in names:
		if not base.has(key):
			if c.has_theme_font_size_override(key):
				base[key] = c.get_theme_font_size(key)
			elif key == "font_size" or key == "normal_font_size":
				base[key] = c.get_theme_font_size(key)
			else:
				continue
		c.add_theme_font_size_override(key, maxi(1, int(round(int(base[key]) * k))))
	c.set_meta(_FS_META, base)


# --------------------------------------------------------- reduce flashing
## 1.0 normally, REDUCED_FLASH with "Reduce flashing" on.
static func flash_scale() -> float:
	return REDUCED_FLASH if reduce_flashing else 1.0


## True when blinking / strobing UI should hold steady instead.
static func steady() -> bool:
	return reduce_flashing
