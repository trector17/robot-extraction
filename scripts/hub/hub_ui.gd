class_name HubUI
extends RefCounted
## Shared UI helpers for every hub panel so shops, casino, arena and arcade
## look like one game. Panels are plain Controls handed to Hub.open_panel().

const ACCENT := Color(1.0, 0.62, 0.15)
const CYAN := Color(0.4, 0.95, 1.0)
const GOOD := Color(0.45, 1.0, 0.5)
const BAD := Color(1.0, 0.4, 0.35)
const DIM := Color(0.7, 0.72, 0.78)
const BG := Color(0.06, 0.07, 0.09, 0.96)


static func label(text: String, size: int = 16, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", UiFont.size(size))  # C125 readable floor
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 4)
	return l


static func wrap_label(text: String, size: int = 15, color: Color = Color.WHITE) -> Label:
	var l := label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, cb: Callable, min_w: float = 0.0, font: int = 16) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 36)
	b.add_theme_font_size_override("font_size", font)
	if cb.is_valid():
		b.pressed.connect(cb)
	return b


static func hbox(sep: int = 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func vbox(sep: int = 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func style_box(bg: Color, border: Color = ACCENT, border_w: int = 2, radius: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	return sb


## A centred modal window. Returns {"root": Control (give to Hub.open_panel),
## "body": VBoxContainer (put content here), "title": Label}.
## The window has a Close button that calls Hub.close_panel via the "close_requested"
## user signal on root.
static func window(title: String, size: Vector2 = Vector2(760, 560), accent: Color = ACCENT) -> Dictionary:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_user_signal("close_requested")
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style_box(BG, accent))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = size
	panel.offset_left = -size.x / 2
	panel.offset_top = -size.y / 2
	panel.offset_right = size.x / 2
	panel.offset_bottom = size.y / 2
	root.add_child(panel)

	var outer := vbox(10)
	panel.add_child(outer)
	var head := hbox()
	var t := label(title, 24, accent)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	head.add_child(button("Close  [Esc]", func() -> void: root.emit_signal("close_requested"), 120))
	outer.add_child(head)
	outer.add_child(HSeparator.new())

	var body := vbox(8)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(body)
	return {"root": root, "body": body, "title": t, "panel": panel}


## Formats a currency amount, e.g. money(1200, "credits") -> "1,200 Cr".
static func money(amount: int, cur: String = "credits") -> String:
	var s := str(absi(amount))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	out = ("-" if amount < 0 else "") + s + out
	match cur:
		"credits": return out + " Cr"
		"chips": return out + " Chips"
		"fame": return out + " Fame"
		"scrap": return out + " Scrap"
	return out
