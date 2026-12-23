class_name DamageSilhouette
extends Control
## C103 (H47): robot-silhouette damage display beside the HUD's PART DAMAGE
## MAP rows. One segment per fitted slot (the garage layout: head on top,
## chassis with the core inside it, arms either side, legs below, chip as a
## module on the head). Each segment fills from the bottom to its health and
## tints along DamageSilhouette.health_color(), so damage reads by fill level
## and shape, not colour alone (C55). Under the colour-blind palette the ramp
## runs blue -> yellow -> orange-red, on the axis red-green colour blindness
## keeps. Chassis and core are drawn bigger with heavier outlines (they end
## the run) and pulse red with the HUD's INTEGRITY CRITICAL warning. A hit
## flashes the segment (held steady with Reduce flashing); a destroyed part
## goes dark and is crossed out.

const W := 104.0
const H := 150.0
const FLASH_TIME := 0.5
const OUTLINE := Color(0.55, 0.95, 1.0, 0.75)
const CRIT := Color(1.0, 0.2, 0.15)
const DEAD := Color(0.16, 0.05, 0.05, 0.95)
const BACK := Color(0.03, 0.06, 0.08, 0.9)

## Health ramp, full -> half -> empty. Standard and colour-blind safe.
const RAMP_STD: Array[Color] = [Color(0.3, 1.0, 0.4), Color(1.0, 0.78, 0.2), Color(1.0, 0.22, 0.18)]
const RAMP_CB: Array[Color] = [Color(0.3, 0.62, 1.0), Color(1.0, 0.88, 0.25), Color(0.95, 0.38, 0.05)]

## Segment rects in the W x H box. "legs" is two rects; "core" is a disc
## inside the chassis (centre + radius in a Rect2: position = centre,
## size.x = radius).
const SEGMENTS := {
	"head": [Rect2(38, 4, 26, 18)],
	"chip": [Rect2(68, 6, 11, 11)],
	"chassis": [Rect2(27, 26, 50, 50)],
	"weapon_l": [Rect2(4, 30, 19, 46)],
	"weapon_r": [Rect2(81, 30, 19, 46)],
	"legs": [Rect2(30, 80, 17, 50), Rect2(57, 80, 17, 50)],
}
const CORE_CENTRE := Vector2(52, 51)
const CORE_R := 12.0
## The run-ending parts: drawn heavier and tied to INTEGRITY CRITICAL.
const VITAL := ["chassis", "core"]
## Slots whose health the draw reads (SEGMENTS plus the core disc).
const KEY_SLOTS := ["head", "chip", "chassis", "weapon_l", "weapon_r", "legs", "core"]

var player: Node = null   # a Robot (duck-typed: reads parts / dead)
var critical_ratio: float = 0.3   # Hud.LOW_INTEGRITY
var _flash: Dictionary = {}       # slot -> seconds left
var _t: float = 0.0
## What the last draw showed. Part health, palette and the like are compared
## against this each frame; only a change (or a live flash / critical pulse)
## rebuilds the canvas.
var _drawn_key: Array = []
var _was_flashing := false


static func create(p: Node) -> DamageSilhouette:
	var s := DamageSilhouette.new()
	s.name = "DamageSilhouette"
	s.player = p
	s.custom_minimum_size = Vector2(W, H)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return s


## Health colour for a 0..1 ratio under the current palette (A11y, C55).
static func health_color(ratio: float) -> Color:
	var ramp: Array[Color] = RAMP_CB if A11y.palette == A11y.PALETTE_CB else RAMP_STD
	var r := clampf(ratio, 0.0, 1.0)
	if r >= 0.5:
		return ramp[1].lerp(ramp[0], (r - 0.5) * 2.0)
	return ramp[2].lerp(ramp[1], r * 2.0)


func flash(slot: String) -> void:
	_flash[slot] = FLASH_TIME


func flash_left(slot: String) -> float:
	return float(_flash.get(slot, 0.0))


func has_slot(slot: String) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	var parts: Variant = player.get("parts")
	return parts is Dictionary and (parts as Dictionary).has(slot)


## 0..1 health of a fitted slot, 0 when destroyed, -1 when not fitted.
func ratio(slot: String) -> float:
	if not has_slot(slot):
		return -1.0
	var p: Dictionary = (player.get("parts") as Dictionary)[slot]
	if bool(p.get("destroyed", false)):
		return 0.0
	return clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0)


## True while a vital part is under the critical ratio (pulses red).
func is_critical(slot: String) -> bool:
	return slot in VITAL and has_slot(slot) and ratio(slot) < critical_ratio and not bool(player.get("dead"))


func _process(delta: float) -> void:
	_t += delta
	var flashing := false
	for k in _flash.keys():
		_flash[k] = maxf(0.0, float(_flash[k]) - delta)
		if float(_flash[k]) > 0.0:
			flashing = true
	var key := _state_key()
	# A flash or a critical pulse animates every frame; otherwise redraw only
	# when a part's health, fit or the palette changed.
	var pulsing := not A11y.steady() and (key[key.size() - 1] as bool)
	# One more redraw on the frame the last flash ends, to clear its tint.
	if flashing or _was_flashing or pulsing or key != _drawn_key:
		_drawn_key = key
		queue_redraw()
	_was_flashing = flashing


## Everything _draw() reads, snapped finer than a pixel: per-slot ratio
## (-1 not fitted), palette, reduce-flashing, then whether any vital part is
## critical (always the last element).
func _state_key() -> Array:
	var dead := player != null and is_instance_valid(player) and bool(player.get("dead"))
	var key: Array = [A11y.palette, A11y.steady(), dead]
	var crit := false
	var parts: Variant = player.get("parts") if player != null and is_instance_valid(player) else null
	if parts is Dictionary:
		for slot: String in KEY_SLOTS:
			var r := -1.0
			if (parts as Dictionary).has(slot):
				var p: Dictionary = parts[slot]
				r = 0.0 if bool(p.get("destroyed", false)) else clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0)
				if not dead and r < critical_ratio and slot in VITAL:
					crit = true
			key.append(snappedf(r, 0.002))
	key.append(crit)
	return key


func _draw() -> void:
	if player == null or not is_instance_valid(player):
		return
	var pulse := 0.6 if A11y.steady() else 0.5 + 0.5 * sin(_t * 8.0)
	for slot: String in SEGMENTS:
		for r: Rect2 in SEGMENTS[slot]:
			_draw_rect_segment(slot, r, pulse)
	_draw_core(pulse)
	var font := ThemeDB.fallback_font
	if font:
		var fs := UiFont.size(13)
		for side in [["L", 13.5], ["R", 90.5]]:
			var at := Vector2(float(side[1]) - 5.0, 94.0)
			draw_string_outline(font, at, side[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.9))
			draw_string(font, at, side[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.55, 0.75, 0.8))


func _flash_tint(slot: String, base: Color) -> Color:
	var f := flash_left(slot)
	if f <= 0.0:
		return base
	var k := f / FLASH_TIME
	var blink := 1.0 if A11y.steady() or int(f * 16.0) % 2 == 0 else 0.35
	return base.lerp(Color(1.0, 1.0, 1.0) * blink, k * 0.8)


func _draw_rect_segment(slot: String, r: Rect2, pulse: float) -> void:
	var vital := slot in VITAL
	var w := 2.5 if vital else 1.5
	if not has_slot(slot):
		_dashed_rect(r, Color(0.5, 0.6, 0.65, 0.45))
		return
	var hp := ratio(slot)
	draw_rect(r, BACK)
	if hp <= 0.0:
		draw_rect(r, DEAD)
		var xc := Color(1.0, 0.3, 0.3)
		draw_line(r.position + Vector2(3, 3), r.end - Vector2(3, 3), xc, 2.0)
		draw_line(Vector2(r.end.x - 3, r.position.y + 3), Vector2(r.position.x + 3, r.end.y - 3), xc, 2.0)
	else:
		var col := health_color(hp)
		draw_rect(r, Color(col, 0.22))
		var fh := r.size.y * hp
		draw_rect(Rect2(r.position.x, r.end.y - fh, r.size.x, fh), Color(col, 0.85))
		# Tick marks on the big segments so the fill level reads without colour.
		if vital or slot == "legs":
			for q: float in [0.25, 0.5, 0.75]:
				var y := r.end.y - r.size.y * q
				draw_line(Vector2(r.position.x, y), Vector2(r.position.x + 4, y), Color(0, 0, 0, 0.6), 1.0)
	var f := flash_left(slot)
	if f > 0.0:
		draw_rect(r, Color(_flash_tint(slot, Color(1.0, 0.3, 0.25)), 0.55 * f / FLASH_TIME))
	var oc := OUTLINE
	if is_critical(slot):
		oc = CRIT.lerp(Color.WHITE, 0.3 * pulse)
		draw_rect(r.grow(2.0 + 2.0 * pulse), Color(CRIT, 0.25 + 0.35 * pulse), false, 2.0)
	draw_rect(r, oc, false, w)


func _draw_core(pulse: float) -> void:
	var c := CORE_CENTRE
	if not has_slot("core"):
		draw_arc(c, CORE_R, 0, TAU, 24, Color(0.5, 0.6, 0.65, 0.45), 1.0)
		return
	var hp := ratio("core")
	draw_circle(c, CORE_R + 2.0, Color(0, 0, 0, 0.85))
	if hp <= 0.0:
		draw_circle(c, CORE_R, DEAD)
		var d := CORE_R * 0.6
		draw_line(c + Vector2(-d, -d), c + Vector2(d, d), Color(1.0, 0.3, 0.3), 2.0)
		draw_line(c + Vector2(-d, d), c + Vector2(d, -d), Color(1.0, 0.3, 0.3), 2.0)
	else:
		var col := health_color(hp)
		draw_circle(c, CORE_R, Color(col, 0.25))
		draw_circle(c, CORE_R * (0.35 + 0.65 * hp), Color(col, 0.9))
		# Health as a ring too, clockwise from the top.
		draw_arc(c, CORE_R + 0.5, -PI * 0.5, -PI * 0.5 + TAU * hp, 24, col.lightened(0.2), 2.5)
	var f := flash_left("core")
	if f > 0.0:
		draw_circle(c, CORE_R, Color(_flash_tint("core", Color(1.0, 0.3, 0.25)), 0.55 * f / FLASH_TIME))
	if is_critical("core"):
		draw_arc(c, CORE_R + 4.0 + 2.0 * pulse, 0, TAU, 28, Color(CRIT, 0.4 + 0.5 * pulse), 2.5)


func _dashed_rect(r: Rect2, col: Color) -> void:
	var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]
	for i in 4:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var n := maxi(2, int(a.distance_to(b) / 5.0))
		for j in range(0, n, 2):
			draw_line(a.lerp(b, float(j) / n), a.lerp(b, float(j + 1) / n), col, 1.0)
