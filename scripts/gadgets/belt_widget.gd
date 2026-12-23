class_name GadgetBeltWidget
extends Control
## Compact HUD widget for the gadget belt: 4 slots with procedural icons,
## counts, key numbers, a cooldown sweep and the selected-slot highlight,
## plus the selected gadget's name. Self-contained: the HUD adds it with one
## line (see "# gadgets:" in scripts/ui/hud.gd) and it finds the player's
## GadgetBelt on its own every frame.

const PadInput := preload("res://scripts/input/pad_input.gd")
const SLOT := 58.0
const GAP := 6.0
const HEADER := 20.0

var player: Node
var belt: GadgetBelt
var _font: Font
## What the last draw showed; the canvas is rebuilt only when this changes
## (a cooldown sweep changes it every frame while it runs, nothing else does).
var _drawn_key: Array = []


## Creates the widget anchored bottom-centre, right of the heat bar.
static func create(p: Node) -> GadgetBeltWidget:
	var w := GadgetBeltWidget.new()
	w.player = p
	w.name = "GadgetBeltWidget"
	return w


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	var n := GadgetDB.belt_slots()
	custom_minimum_size = Vector2(n * SLOT + (n - 1) * GAP, SLOT + HEADER)
	set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	offset_left = 178.0
	offset_right = offset_left + custom_minimum_size.x
	offset_top = -152.0
	offset_bottom = offset_top + custom_minimum_size.y


func _process(_delta: float) -> void:
	if belt == null or not is_instance_valid(belt):
		belt = GadgetBelt.of(player)
	visible = belt != null
	if belt == null:
		_drawn_key = []
		return
	var key := _state_key()
	if key != _drawn_key:
		_drawn_key = key
		queue_redraw()


## Everything _draw() reads: selection, aim state, pad labels and, per slot,
## gadget, count, cooldown sweep (snapped under a pixel) and seconds left.
func _state_key() -> Array:
	var key: Array = [belt.selected, belt.aiming, belt.aim_slot, PadInput.using_gamepad]
	var slots := GadgetStock.belt()
	var cds := belt.cooldowns
	for i in mini(belt.slot_count(), slots.size()):
		var sl: Dictionary = slots[i]
		var id := String(sl.get("id", ""))
		key.append(id)
		key.append(int(sl.get("count", 0)))
		if id != "" and float(cds.get(id, 0.0)) > 0.0:
			key.append(snappedf(belt.cooldown_frac(i), 0.004))
			key.append(int(ceilf(float(cds[id]))))
		else:
			key.append(0.0)
			key.append(0)
	return key


func _draw() -> void:
	if belt == null or not is_instance_valid(belt):
		return
	var n := belt.slot_count()
	# Header: selected gadget + hint.
	var sel_id := belt.slot_id(belt.selected)
	var head := "GADGETS"
	var head_col := Color(0.6, 1.0, 1.0)
	if belt.aiming:
		head = "%s · release to throw" % GadgetDB.gadget_name(belt.slot_id(belt.aim_slot)).to_upper()
		head_col = GadgetDB.color(belt.slot_id(belt.aim_slot))
	elif sel_id != "":
		var hint := "[R3] use  [D-pad] next" if PadInput.using_gamepad else "[F] use  [Q] next"
		head = "%s  %s" % [GadgetDB.gadget_name(sel_id).to_upper(), hint]
		head_col = GadgetDB.color(sel_id).lerp(Color.WHITE, 0.35)
	_text(Vector2(0, 14), head, 13, head_col)
	for i in n:
		var r := Rect2(Vector2(i * (SLOT + GAP), HEADER), Vector2(SLOT, SLOT))
		_draw_slot(i, r)


func _draw_slot(i: int, r: Rect2) -> void:
	var id := belt.slot_id(i)
	var cnt := belt.count(i)
	var sel := i == belt.selected
	var c := GadgetDB.color(id) if id != "" else Color(0.5, 0.5, 0.55)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.02, 0.04, 0.05, 0.72) if id != "" else Color(0.02, 0.03, 0.04, 0.45)
	bg.set_corner_radius_all(6)
	bg.set_border_width_all(3 if sel else 1)
	bg.border_color = c.lerp(Color.WHITE, 0.25) if sel else (GadgetDB.tier_color(id).darkened(0.25) if id != "" else Color(0.3, 0.32, 0.36, 0.6))
	if sel:
		bg.shadow_color = Color(c.r, c.g, c.b, 0.45)
		bg.shadow_size = 6
	draw_style_box(bg, r)
	if id != "":
		GadgetIcon.draw_icon(self, id, r.get_center() + Vector2(0, -2), SLOT * 0.3, c if cnt > 0 else c.darkened(0.6))
		var cs := "x%d" % cnt
		_text(Vector2(r.end.x - 6 - _w(cs, 14), r.end.y - 6), cs, 14, Color.WHITE)
		var frac := belt.cooldown_frac(i)
		if frac > 0.0:
			_pie(r.get_center(), SLOT * 0.5 - 3, frac, Color(0, 0, 0, 0.62))
			var secs := "%.0f" % ceilf(belt.cooldown_left(id))
			_text(r.get_center() + Vector2(-_w(secs, 18) * 0.5, 7), secs, 18, Color(1, 1, 1, 0.95))
	else:
		_text(r.get_center() + Vector2(-4, 6), "-", 16, Color(0.5, 0.52, 0.56))
	_text(r.position + Vector2(5, 15), GadgetInput.slot_key(i), 13, Color(1, 1, 1, 0.9) if sel else Color(0.75, 0.78, 0.82, 0.8))


func _w(s: String, size: int) -> float:
	return _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _text(pos: Vector2, s: String, size: int, col: Color) -> void:
	draw_string_outline(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(0, 0, 0, 0.85))
	draw_string(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


## Dark sweep covering the remaining `frac` of the cooldown, clockwise from 12 o'clock.
func _pie(center: Vector2, radius: float, frac: float, col: Color) -> void:
	var pts := PackedVector2Array([center])
	var steps := maxi(3, int(40 * frac))
	for k in steps + 1:
		var a := -PI / 2.0 + TAU * (1.0 - frac) + TAU * frac * float(k) / steps
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	draw_colored_polygon(pts, col)
