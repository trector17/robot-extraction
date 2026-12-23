class_name AbilityWidget
extends Control
## Compact HUD widget for the core ability: icon, name, key hint, cooldown
## sweep with seconds, an effect-time ring while active (plus the dome's
## strength for Bulwark), and a flash when it is ready again. Self-contained:
## the HUD adds it with one line ("# abilities:" in scripts/ui/hud.gd) and it
## finds the player's CoreAbility on its own. Combat charge (hits dealt or
## taken shave the cooldown) flashes the slot rim and shows "+N.Ns" under
## RECHARGING. Sits left of the heat bar,
## mirroring the gadget belt on the right.

const PadInput := preload("res://scripts/input/pad_input.gd")
const SLOT := 62.0
const HEADER := 20.0
const GAP_TO_HEAT := 178.0

var player: Node
var ability: CoreAbility
var _font: Font
## What the last draw showed; see _state_key().
var _drawn_key: Array = []


static func create(p: Node) -> AbilityWidget:
	var w := AbilityWidget.new()
	w.player = p
	w.name = "AbilityWidget"
	return w


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	custom_minimum_size = Vector2(SLOT, SLOT + HEADER)
	set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	offset_right = -GAP_TO_HEAT
	offset_left = offset_right - SLOT
	offset_top = -152.0
	offset_bottom = offset_top + custom_minimum_size.y


func _process(_delta: float) -> void:
	if ability == null or not is_instance_valid(ability):
		ability = CoreAbility.of(player) if player != null and is_instance_valid(player) else null
	visible = ability != null
	if ability == null:
		_drawn_key = []
		return
	var key := _state_key()
	if key != _drawn_key:
		_drawn_key = key
		queue_redraw()


## The ready glow's pulse, snapped to 0.02 of alpha (invisible) so the idle
## READY slot redraws ~20x a second at most instead of every frame.
static func _glow(t: float) -> float:
	return snappedf(0.35 + 0.15 * sin(t * 4.0), 0.02)


## Everything _draw() reads, snapped under a pixel / a digit on screen.
func _state_key() -> Array:
	var id := ability.ability_id
	var act := ability.is_active()
	var rdy := ability.is_ready()
	var cd := ability.cooldown_frac()
	var key: Array = [id, act, rdy, snappedf(cd, 0.004), PadInput.using_gamepad,
		ability.ready_flash > 0.0, ability.charge_flash > 0.0]
	if ability.ready_flash > 0.0:
		key.append(ability.ready_flash)   # the blooming ring: every frame
	if ability.charge_flash > 0.0:
		key.append(ability.charge_flash)  # the flaring sweep edge: every frame
		key.append(snappedf(ability.last_charge, 0.1))
	if rdy:
		key.append(_glow(Time.get_ticks_msec() / 1000.0))
	if act:
		key.append(snappedf(ability.active_frac(), 0.004))
		key.append(snappedf(float(ability.active.get(id, 0.0)), 0.1))
		if id == "bulwark":
			key.append(int(ceilf(ability.shield_hp)))
			key.append(snappedf(ability.shield_hp / maxf(0.001, ability.shield_max), 0.005))
	elif cd > 0.0:
		key.append(int(ceilf(ability.cooldown_left())))
	return key


func _draw() -> void:
	if ability == null or not is_instance_valid(ability):
		return
	var id := ability.ability_id
	var c := AbilityDB.color(id)
	var r := Rect2(Vector2(0, HEADER), Vector2(SLOT, SLOT))
	var center := r.get_center()
	var cd := ability.cooldown_frac()
	var act := ability.is_active()
	var rdy := ability.is_ready()
	var t := Time.get_ticks_msec() / 1000.0

	# Header: ability name, right-aligned over the slot.
	var nm := AbilityDB.ability_name(id).to_upper()
	_text(Vector2(SLOT - _w(nm, 13), 14), nm, 13, c.lerp(Color.WHITE, 0.35))

	# Ready flash: a ring that blooms out of the slot.
	if ability.ready_flash > 0.0:
		var k := 1.0 - ability.ready_flash / 0.9
		var fc := Color(c.r, c.g, c.b, (1.0 - k) * 0.9)
		draw_arc(center, SLOT * 0.5 + 4.0 + k * 22.0, 0, TAU, 40, fc, 3.0, true)

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.02, 0.04, 0.05, 0.78)
	bg.set_corner_radius_all(8)
	bg.set_border_width_all(3 if rdy or act else 1)
	bg.border_color = c.lerp(Color.WHITE, 0.2) if rdy or act else c.darkened(0.5)
	if rdy:
		bg.shadow_color = Color(c.r, c.g, c.b, _glow(t))
		bg.shadow_size = 7
	draw_style_box(bg, r)
	AbilityIcon.draw_icon(self, id, center + Vector2(0, -1), SLOT * 0.3, c if rdy or act else c.darkened(0.55))

	if act:
		# Effect time left: a bright ring that drains clockwise.
		var f := ability.active_frac()
		draw_arc(center, SLOT * 0.5 - 4.0, -PI / 2.0, -PI / 2.0 + TAU * f, 40, c.lerp(Color.WHITE, 0.4), 4.0, true)
	elif cd > 0.0:
		_pie(center, SLOT * 0.5 - 3.0, cd, Color(0, 0, 0, 0.66))
		var secs := "%d" % int(ceilf(ability.cooldown_left()))
		_text(center + Vector2(-_w(secs, 20) * 0.5, 8), secs, 20, Color(1, 1, 1, 0.95))
		if ability.charge_flash > 0.0:
			# Combat charge: the leading edge of the sweep flares.
			var ck := ability.charge_flash / maxf(0.01, float(AbilityDB.charge_cfg().get("flash_seconds", 0.6)))
			var edge := -PI / 2.0 + TAU * (1.0 - cd)
			draw_arc(center, SLOT * 0.5 - 2.0, -PI / 2.0, edge, 40, Color(c.r, c.g, c.b, 0.9 * ck), 4.0, true)

	# Key hint in the corner.
	var key := AbilityInput.key_label(PadInput.using_gamepad)
	_text(r.position + Vector2(5, 15), key, 13, Color(1, 1, 1, 0.92) if rdy else Color(0.75, 0.78, 0.82, 0.8))

	# Status to the left of the slot.
	var status := "READY"
	var scol := c.lerp(Color.WHITE, 0.5)
	if act:
		status = "ACTIVE %.1fs" % float(ability.active.get(id, 0.0))
		if id == "bulwark":
			status = "DOME %d" % int(ceilf(ability.shield_hp))
	elif cd > 0.0:
		status = "RECHARGING"
		scol = Color(0.7, 0.74, 0.78)
		if ability.charge_flash > 0.0:
			status = "CHARGE +%.1fs" % ability.last_charge
			scol = c.lerp(Color.WHITE, 0.5)
	# Dark backing so the label stays legible over long HUD log lines.
	var tw := maxf(_w("OVERDRIVE", 13), _w(status, 15)) + 12.0
	var back_h := 58.0 if (act and id == "bulwark") else 50.0
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.03, 0.05, 0.07, 0.82)
	back.set_corner_radius_all(4)
	draw_style_box(back, Rect2(Vector2(-6 - maxf(tw, 86.0), HEADER + 6), Vector2(maxf(tw, 86.0), back_h)))
	_text(Vector2(-8 - _w("OVERDRIVE", 13), HEADER + 22), "OVERDRIVE", 13, Color(0.6, 1.0, 1.0, 0.85))
	_text(Vector2(-8 - _w(status, 15), HEADER + 42), status, 15, scol)
	if act and id == "bulwark" and ability.shield_max > 0.0:
		var bw := 74.0
		var br := Rect2(Vector2(-8 - bw, HEADER + 50), Vector2(bw, 6))
		draw_rect(br, Color(0, 0, 0, 0.6))
		draw_rect(Rect2(br.position, Vector2(bw * clampf(ability.shield_hp / ability.shield_max, 0.0, 1.0), 6)), c)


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
