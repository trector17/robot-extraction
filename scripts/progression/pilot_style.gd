extends RefCounted
## Look for the pilot progression UI. Mirrors the mech bay palette (dark
## panels, orange accent) but is self-contained so a garage restyle can't
## break these screens. Everything is static; preload this script.

const ACCENT := Color(1.0, 0.62, 0.18)
const ACCENT_DIM := Color(0.55, 0.36, 0.14)
const BG := Color(0.055, 0.06, 0.075)
const PANEL := Color(0.085, 0.092, 0.11, 0.97)
const PANEL_LIGHT := Color(0.12, 0.13, 0.155, 1.0)
const BORDER := Color(0.22, 0.24, 0.29)
const TEXT := Color(0.9, 0.91, 0.94)
const TEXT_DIM := Color(0.6, 0.63, 0.7)
const TEXT_FAINT := Color(0.42, 0.45, 0.52)
const GOOD := Color(0.42, 0.92, 0.48)
const BAD := Color(1.0, 0.36, 0.3)
const CREDITS := Color(1.0, 0.82, 0.48)
const XP := Color(0.55, 0.85, 1.0)

static var _theme: Theme = null


static func label(text: String, size: int = 14, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", UiFont.size(size))  # C125 readable floor
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func header(text: String) -> Label:
	var l := label(text, 13, ACCENT)
	l.uppercase = true
	return l


static func box(bg: Color, border: Color = BORDER, border_w: int = 1, radius: int = 4, pad: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad * 0.75
	sb.content_margin_bottom = pad * 0.75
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


static func accent_button(text: String, size: int = 16) -> Button:
	var b := button(text, size)
	b.add_theme_stylebox_override("normal", box(Color(0.75, 0.42, 0.08), ACCENT, 1, 5, 10))
	b.add_theme_stylebox_override("hover", box(Color(0.9, 0.52, 0.12), Color(1, 0.85, 0.5), 1, 5, 10))
	b.add_theme_stylebox_override("pressed", box(Color(0.6, 0.32, 0.05), ACCENT, 1, 5, 10))
	b.add_theme_stylebox_override("disabled", box(Color(0.2, 0.17, 0.14), Color(0.32, 0.27, 0.22), 1, 5, 10))
	b.add_theme_color_override("font_color", Color(0.08, 0.05, 0.02))
	b.add_theme_color_override("font_hover_color", Color(0.05, 0.03, 0.01))
	b.add_theme_color_override("font_disabled_color", Color(0.5, 0.45, 0.4))
	return b


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font_size = 14
	t.set_color("font_color", "Label", TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_stylebox("panel", "PanelContainer", box(PANEL, BORDER, 1, 6, 10))
	t.set_stylebox("normal", "Button", box(PANEL_LIGHT, BORDER, 1, 4, 8))
	t.set_stylebox("hover", "Button", box(Color(0.17, 0.18, 0.22), ACCENT_DIM, 1, 4, 8))
	t.set_stylebox("pressed", "Button", box(Color(0.24, 0.17, 0.09), ACCENT, 1, 4, 8))
	t.set_stylebox("disabled", "Button", box(Color(0.08, 0.085, 0.1), Color(0.16, 0.17, 0.2), 1, 4, 8))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", TEXT_FAINT)
	t.set_stylebox("panel", "TooltipPanel", box(Color(0.06, 0.065, 0.08, 0.98), ACCENT_DIM, 1, 5, 10))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 13)
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	_theme = t
	return t


## A horizontal XP bar (background + fill), returns {root, fill}.
static func bar(height: float, fill_color: Color = ACCENT) -> Dictionary:
	var root := Panel.new()
	root.custom_minimum_size = Vector2(0, height)
	root.add_theme_stylebox_override("panel", box(Color(0.04, 0.045, 0.055), BORDER, 1, 3, 0))
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := Panel.new()
	fill.add_theme_stylebox_override("panel", box(fill_color, fill_color.lightened(0.3), 0, 3, 0))
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.anchor_bottom = 1.0
	fill.anchor_right = 0.0
	fill.offset_left = 1
	fill.offset_top = 1
	fill.offset_bottom = -1
	root.add_child(fill)
	return {"root": root, "fill": fill}


static func set_bar(fill: Control, ratio: float) -> void:
	fill.anchor_right = clampf(ratio, 0.0, 1.0)
	fill.offset_right = -1 if ratio > 0.0 else 1
