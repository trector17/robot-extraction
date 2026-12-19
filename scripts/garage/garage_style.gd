extends RefCounted
## Shared look for the mech bay UI: palette, theme, label/button helpers and
## small formatting functions. Everything is static; preload this script.

const HEADLINE := preload("res://art/barlow/BarlowCondensed-Black.ttf")
const CONDENSED := preload("res://art/barlow/BarlowCondensed-SemiBold.ttf")
const ACCENT := Color("ffac3b")
const ACCENT_DIM := Color(0.55, 0.36, 0.14)
const BG := Color(0.055, 0.06, 0.075)
const PANEL := Color("101a20f8")
const PANEL_LIGHT := Color("1a282f")
const BORDER := Color("344147")
const TEXT := Color(0.9, 0.91, 0.94)
const TEXT_DIM := Color(0.6, 0.63, 0.7)
const TEXT_FAINT := Color(0.42, 0.45, 0.52)
const GOOD := Color("65e1c5")
const WARN := Color(1.0, 0.72, 0.25)
const BAD := Color(1.0, 0.36, 0.3)
const SCRAP := Color(1.0, 0.86, 0.35)
const COOL := Color(0.35, 0.8, 1.0)
const LOOT_SCRIPT := "res://scripts/loot/loot.gd"

const TYPE_LABELS := {
	"chassis": "Chassis",
	"head": "Head",
	"legs": "Locomotion",
	"weapon": "Weapon",
	"core": "Core",
	"chip": "AI chip",
}

static var _theme: Theme = null


# ------------------------------------------------------------------ colours
## UI rarity colour: the same ladder as world loot (data/loot.json tiers):
## Junk grey, Scrap white, Standard green, Refined blue, Elite purple,
## Legendary orange, Mystic red.
static func tier_color(tier: int) -> Color:
	if Loot.tier_count() > 0:
		# Junk's world grey is too dark for the near-black panels.
		return Loot.tier_color(tier).lightened(0.28) if tier == 0 else Loot.tier_color(tier)
	var cols: Array[Color] = RobotBuilder.TIER_COLORS
	var c: Color = cols[clampi(tier, 0, cols.size() - 1)]
	return c.lightened(0.28)


## Shown tier of a part copy: Loot.effective_tier (catalog tier + refines),
## the one rarity every screen paints. `inst` may be {} for a catalog entry.
static func part_tier(id: String, inst: Dictionary = {}) -> int:
	return Loot.effective_tier({"id": id, "refine": int(inst.get("refine", 0))})


static func condition_color(c: float) -> Color:
	if c < 0.35:
		return BAD
	if c < 0.7:
		return WARN
	return GOOD


## C123 (playtest 2 TIERS-8): condition as the robot uses it. A jury-rigged
## part whose real condition is over the cap reads "95→60%" in WARN, so the
## penalty is visible on cards, slots and bag cells. {text, color, value}.
static func cond_display(id: String, inst: Dictionary) -> Dictionary:
	var c := float(inst.get("condition", 1.0))
	var pct := int(floor(c * 100.0 + 0.001))
	if BuildStats.is_jury(id, inst) and c > HomeBase.JURY_CONDITION_CAP:
		var cap := HomeBase.JURY_CONDITION_CAP
		return {"text": "%d→%d%%" % [pct, int(cap * 100.0)], "color": WARN, "value": cap}
	return {"text": "%d%%" % pct, "color": condition_color(c), "value": c}


static func hex(c: Color) -> String:
	return "#" + c.to_html(false)


# --------------------------------------------------------------- formatting
static func stars_text(stars: int, max_stars: int = 3) -> String:
	if stars <= 0:
		return ""
	return "★".repeat(stars) + "☆".repeat(maxi(0, max_stars - stars))


static func refine_text(refine: int) -> String:
	return "+%d" % refine if refine > 0 else ""


static func type_label(part_type: String) -> String:
	return String(TYPE_LABELS.get(part_type, part_type.capitalize()))


static func affix_text(affix: Dictionary) -> String:
	if ResourceLoader.exists(LOOT_SCRIPT):
		var loot: Script = load(LOOT_SCRIPT)
		if loot and loot.has_method("describe_affix"):
			return String(loot.call("describe_affix", affix))
	var aid := String(affix.get("id", "?"))
	var v: Variant = affix.get("value", 0)
	var vs := ""
	if typeof(v) == TYPE_FLOAT and absf(float(v)) < 1.0 and float(v) != 0.0:
		vs = "%+d%%" % int(round(float(v) * 100.0))
	elif typeof(v) in [TYPE_FLOAT, TYPE_INT]:
		vs = "%+d" % int(round(float(v)))
	else:
		vs = str(v)
	return "%s %s" % [aid.replace("_", " ").capitalize(), vs]


static func fmt_num(v: float) -> String:
	if absf(v - round(v)) < 0.05 or absf(v) >= 100.0:
		return str(int(round(v)))
	return "%.1f" % v


# ------------------------------------------------------------------ widgets
static func label(text: String, size: int = 14, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", UiFont.size(size))  # C125 readable floor
	l.add_theme_color_override("font_color", color)
	return l


static func rich(size: int = 14) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.add_theme_font_size_override("normal_font_size", UiFont.size(size))  # C125 readable floor
	r.add_theme_font_size_override("bold_font_size", UiFont.size(size))
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func header(text: String) -> Label:
	var l := label(text, 18, ACCENT)
	l.add_theme_font_override("font", CONDENSED)
	l.uppercase = true
	return l


static func box(bg: Color, border: Color = BORDER, border_w: int = 1, radius: int = 4, pad: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(mini(2, radius))
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad * 0.75
	sb.content_margin_bottom = pad * 0.75
	return sb


## Gamepad focus ring (outline only, drawn over the control).
static func focus_box() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = Color(1.0, 0.86, 0.55)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.set_expand_margin_all(2)
	return sb


static func panel(bg: Color = PANEL, pad: int = 10) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(bg, BORDER, 1, 6, pad))
	return p


static func button(text: String, size: int = 14) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", UiFont.size(size))  # C125 readable floor
	b.focus_mode = Control.FOCUS_NONE
	return b


static func accent_button(text: String, size: int = 18) -> Button:
	var b := button(text, size)
	b.add_theme_stylebox_override("normal", box(ACCENT, ACCENT, 1, 5, 10))
	b.add_theme_stylebox_override("hover", box(Color(0.9, 0.52, 0.12), Color(1, 0.85, 0.5), 1, 5, 10))
	b.add_theme_stylebox_override("pressed", box(Color(0.6, 0.32, 0.05), ACCENT, 1, 5, 10))
	b.add_theme_stylebox_override("disabled", box(Color(0.2, 0.17, 0.14), Color(0.32, 0.27, 0.22), 1, 5, 10))
	b.add_theme_color_override("font_color", Color(0.08, 0.05, 0.02))
	b.add_theme_color_override("font_hover_color", Color(0.05, 0.03, 0.01))
	b.add_theme_color_override("font_disabled_color", Color(0.5, 0.45, 0.4))
	return b


static func hsep() -> HSeparator:
	var s := HSeparator.new()
	s.add_theme_constant_override("separation", 6)
	return s


static func margin(child: Control, m: int) -> MarginContainer:
	var mc := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		mc.add_theme_constant_override("margin_" + side, m)
	mc.add_child(child)
	return mc


## The theme applied to the whole garage UI.
static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font_size = 14
	t.set_font("font", "Button", CONDENSED)
	t.set_color("font_color", "Label", TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_stylebox("panel", "PanelContainer", box(PANEL, BORDER, 1, 6, 10))
	t.set_stylebox("panel", "Panel", box(PANEL, BORDER, 1, 6, 10))
	t.set_stylebox("normal", "Button", box(PANEL_LIGHT, BORDER, 1, 4, 8))
	t.set_stylebox("hover", "Button", box(Color(0.17, 0.18, 0.22), ACCENT_DIM, 1, 4, 8))
	t.set_stylebox("pressed", "Button", box(Color(0.24, 0.17, 0.09), ACCENT, 1, 4, 8))
	t.set_stylebox("hover_pressed", "Button", box(Color(0.28, 0.2, 0.1), ACCENT, 1, 4, 8))
	t.set_stylebox("disabled", "Button", box(Color(0.08, 0.085, 0.1), Color(0.16, 0.17, 0.2), 1, 4, 8))
	# C34: focus only turns on while a gamepad drives a menu (PadFocus), so
	# the focus ring can be loud: an accent outline over the button.
	t.set_stylebox("focus", "Button", focus_box())
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_pressed_color", "Button", ACCENT)
	t.set_color("font_hover_pressed_color", "Button", ACCENT)
	t.set_color("font_disabled_color", "Button", TEXT_FAINT)
	t.set_stylebox("panel", "TabContainer", box(PANEL, BORDER, 1, 6, 10))
	t.set_stylebox("tab_selected", "TabContainer", box(Color(0.16, 0.12, 0.08), ACCENT, 1, 4, 10))
	t.set_stylebox("tab_unselected", "TabContainer", box(PANEL_LIGHT, BORDER, 1, 4, 10))
	t.set_stylebox("tab_hovered", "TabContainer", box(Color(0.17, 0.18, 0.22), ACCENT_DIM, 1, 4, 10))
	t.set_color("font_selected_color", "TabContainer", ACCENT)
	t.set_color("font_unselected_color", "TabContainer", TEXT_DIM)
	t.set_color("font_hovered_color", "TabContainer", TEXT)
	t.set_stylebox("panel", "TooltipPanel", box(Color(0.06, 0.065, 0.08, 0.98), ACCENT_DIM, 1, 5, 10))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 13)
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	t.set_constant("separation", "VBoxContainer", 6)
	t.set_constant("separation", "HBoxContainer", 6)
	var grab := box(Color(0.3, 0.32, 0.38), Color(0, 0, 0, 0), 0, 3, 0)
	t.set_stylebox("grabber", "VScrollBar", grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", box(ACCENT_DIM, Color(0, 0, 0, 0), 0, 3, 0))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(ACCENT, Color(0, 0, 0, 0), 0, 3, 0))
	t.set_stylebox("scroll", "VScrollBar", box(Color(0.05, 0.05, 0.06, 0.6), Color(0, 0, 0, 0), 0, 3, 0))
	# Sliders / toggles / dropdowns (settings menu).
	var track := box(Color(0.16, 0.17, 0.2), Color(0, 0, 0, 0), 0, 3, 0)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", track)
	var fill := box(ACCENT_DIM, Color(0, 0, 0, 0), 0, 3, 0)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	t.set_stylebox("grabber_area", "HSlider", fill)
	var fill_hi := box(ACCENT, Color(0, 0, 0, 0), 0, 3, 0)
	fill_hi.content_margin_top = 3
	fill_hi.content_margin_bottom = 3
	t.set_stylebox("grabber_area_highlight", "HSlider", fill_hi)
	t.set_stylebox("normal", "OptionButton", box(PANEL_LIGHT, BORDER, 1, 4, 8))
	t.set_stylebox("hover", "OptionButton", box(Color(0.17, 0.18, 0.22), ACCENT_DIM, 1, 4, 8))
	t.set_stylebox("pressed", "OptionButton", box(Color(0.24, 0.17, 0.09), ACCENT, 1, 4, 8))
	t.set_stylebox("focus", "OptionButton", focus_box())
	t.set_stylebox("focus", "HSlider", focus_box())
	t.set_stylebox("panel", "PopupMenu", box(Color(0.07, 0.075, 0.09, 0.98), ACCENT_DIM, 1, 4, 6))
	t.set_stylebox("hover", "PopupMenu", box(Color(0.24, 0.17, 0.09), ACCENT, 1, 3, 4))
	t.set_color("font_hover_color", "PopupMenu", ACCENT)
	t.set_stylebox("normal", "LineEdit", box(Color(0.05, 0.055, 0.07), BORDER, 1, 4, 8))
	t.set_stylebox("focus", "LineEdit", box(Color(0.05, 0.055, 0.07), ACCENT_DIM, 1, 4, 8))
	_theme = t
	return t
