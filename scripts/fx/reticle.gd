class_name Reticle
extends Control
## Centre-screen targeting overlay drawn every frame:
##   - four spread ticks (movement / boost / weapon bloom)
##   - left/right arm readiness bars and optional charge arcs
##   - hit markers (normal / part destroyed / kill) with part + CRIT text
##   - red damage-direction arcs pointing at whoever hit the player
##   - one standard cross for all weapons (reticle_styles.gd is no longer drawn)
##   - C69 melee-magnet bracket on the robot a swing bent toward
## Full-rect, ignores the mouse. Hud feeds it state; it only draws.

const Styles := preload("res://scripts/fx/reticle_styles.gd")
const BASE_HEIGHT := 900.0  # reticle pixel sizes are authored at this screen height

const COL_IDLE := Color(0.6, 1.0, 1.0, 0.9)
const COL_ENEMY := Color(1.0, 0.25, 0.2, 0.95)
const COL_HIT := Color(1, 1, 1)
const COL_PART := Color(1.0, 0.6, 0.15)
const COL_KILL := Color(1.0, 0.15, 0.1)
const COL_DIR := Color(1.0, 0.12, 0.08)
const COL_READY := Color(0.4, 1.0, 0.6, 0.9)
const COL_COOL := Color(0.6, 0.6, 0.6, 0.7)
const COL_OFF := Color(0.9, 0.2, 0.2, 0.6)
const COL_CHARGE := Color(1.0, 0.85, 0.3, 0.95)
const COL_MAGNET := Color(1.0, 0.72, 0.2, 0.95)
## C66: the crosshair half of a damaged arm (past location.arm_threshold).
const COL_DAMAGED := Color(1.0, 0.68, 0.12, 0.95)

const TICK_LEN := 11.0
const TICK_WIDTH := 2.5
const MIN_GAP := 5.0
const MAX_GAP := 60.0
const ARM_BAR_OFFSET := 34.0
const ARM_BAR_SIZE := Vector2(4, 22)
const CHARGE_RADIUS := 26.0
const DIR_RADIUS := 82.0
const DIR_ARC_DEG := 38.0
const DIR_WIDTH := 7.0
const DIR_FADE := 1.0
const MARKER_TIMES := {"hit": 0.2, "part": 0.38, "kill": 0.7}
const MARKER_SIZES := {"hit": 9.0, "part": 14.0, "kill": 17.0}
const MARKER_GAP := 6.0
const TAG_TIME := 0.8

# --- state written by Hud each frame
var gap: float = MIN_GAP
var over_enemy: bool = false
## slot -> {ready: 0..1, ok: bool, charge: float, family: String, spread_px,
## splash_px, cone_px, in_reach: bool, target_heat: 0..1, damaged: 0..1}
## (see reticle_styles.gd; damaged = DamageLook.severity of that arm)
var arm_state: Dictionary = {}

# --- transient cues
var marker_kind: String = ""
var marker_t: float = 0.0
var tag_text: String = ""
var tag_color: Color = Color.WHITE
var tag_t: float = 0.0
var crit_t: float = 0.0
## Damage direction indicators: [{angle: float (radians, 0 = ahead, +cw), t: float}]
var dir_indicators: Array[Dictionary] = []
## C69 melee magnetism: screen position and half-size (px) of the bracket
## drawn round the swing's target; magnet_a 0 hides it. Hud writes these.
var magnet_pos := Vector2.ZERO
var magnet_half := 40.0
var magnet_a: float = 0.0

var _font: Font
var _pulse_t := 0.0
## What the last draw showed (snapped); tick() only redraws when this changes
## or a timed cue (marker, tag, crit, damage arc) is still animating.
var _drawn_key: Array = []
var _was_animating := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func show_hit(kind: String, part_label: String, crit: bool) -> void:
	# A weaker marker never overrides a stronger one still on screen.
	var rank := {"": 0, "hit": 1, "part": 2, "kill": 3}
	if marker_t <= 0.0 or int(rank[kind]) >= int(rank.get(marker_kind, 0)):
		marker_kind = kind
		marker_t = float(MARKER_TIMES[kind])
	if part_label != "":
		tag_text = part_label
		tag_color = COL_KILL if kind == "kill" else (COL_PART if kind == "part" else Color(1, 1, 1))
		tag_t = TAG_TIME
	if crit:
		crit_t = TAG_TIME


func marker_visible() -> bool:
	return marker_t > 0.0


func add_direction(angle: float) -> void:
	# Merge with an existing arc pointing the same way.
	for d in dir_indicators:
		if absf(angle_difference(float(d["angle"]), angle)) < deg_to_rad(DIR_ARC_DEG * 0.5):
			d["angle"] = angle
			d["t"] = DIR_FADE
			return
	dir_indicators.append({"angle": angle, "t": DIR_FADE})


## C66: colour of a damaged arm's half. Amber, pulsing faster as the arm
## gets worse; over an enemy it stays half red so the target still reads.
func half_color(base: Color, damaged: float) -> Color:
	var c := COL_DAMAGED.lerp(COL_ENEMY, 0.4) if over_enemy else COL_DAMAGED
	c.a *= 0.75 + 0.25 * absf(sin(_pulse_t * (3.0 + 4.0 * damaged)))
	return c if damaged > 0.0 else base


func tick(delta: float) -> void:
	_pulse_t += delta
	marker_t = maxf(0.0, marker_t - delta)
	tag_t = maxf(0.0, tag_t - delta)
	crit_t = maxf(0.0, crit_t - delta)
	for i in range(dir_indicators.size() - 1, -1, -1):
		dir_indicators[i]["t"] = float(dir_indicators[i]["t"]) - delta
		if float(dir_indicators[i]["t"]) <= 0.0:
			dir_indicators.remove_at(i)
	# Redraw only when something on screen changed. Every cue that fades or
	# slides (hit marker, tag, CRIT, damage arcs, melee bracket) keeps it
	# redrawing every frame while it lasts; the idle cross costs nothing.
	var animating := marker_t > 0.0 or tag_t > 0.0 or crit_t > 0.0 or magnet_a > 0.0 or not dir_indicators.is_empty()
	var key := _state_key()
	# One more redraw on the frame a cue ends, so its last drawn frame is cleared.
	if animating or _was_animating or key != _drawn_key:
		_drawn_key = key
		queue_redraw()
	_was_animating = animating


## Everything _draw() reads that Hud writes each frame, snapped finer than a
## pixel so an unchanged cross never rebuilds its canvas.
func _state_key() -> Array:
	var key: Array = [snappedf(gap, 0.05), over_enemy, size]
	for slot in arm_state:
		var st: Dictionary = arm_state[slot]
		key.append(slot)
		key.append(bool(st.get("ok", true)))
		key.append(snappedf(float(st.get("ready", 1.0)), 0.005))
		key.append(snappedf(float(st.get("charge", 0.0)), 0.005))
	return key


func _draw() -> void:
	var c := size * 0.5
	var col := COL_ENEMY if over_enemy else COL_IDLE
	# One standard four-tick cross for every weapon; the gap widens with spread.
	for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var a: Vector2 = c + dir * gap
		draw_line(a, a + dir * TICK_LEN, Color(0, 0, 0, 0.6), TICK_WIDTH + 2.0)
		draw_line(a, a + dir * TICK_LEN, col, TICK_WIDTH)
	draw_circle(c, 2.2, Color(0, 0, 0, 0.6))
	draw_circle(c, 1.6, col)

	# Arm readiness bars and charge arcs
	for slot in arm_state:
		var st: Dictionary = arm_state[slot]
		var side := -1.0 if slot == "weapon_l" else 1.0
		var x := c.x + side * (gap + TICK_LEN + ARM_BAR_OFFSET * 0.5) - ARM_BAR_SIZE.x * 0.5
		var rect := Rect2(Vector2(x, c.y - ARM_BAR_SIZE.y * 0.5), ARM_BAR_SIZE)
		draw_rect(rect, Color(0, 0, 0, 0.5))
		if not bool(st.get("ok", true)):
			draw_rect(rect, COL_OFF)
		else:
			var r := clampf(float(st.get("ready", 1.0)), 0.0, 1.0)
			var fill := Rect2(Vector2(x, rect.end.y - ARM_BAR_SIZE.y * r), Vector2(ARM_BAR_SIZE.x, ARM_BAR_SIZE.y * r))
			draw_rect(fill, COL_READY if r >= 1.0 else COL_COOL)
		var ch := float(st.get("charge", 0.0))
		if ch > 0.0:
			# Left arm charges the left half ring (bottom->top), right the right half.
			var start := PI * 0.5 if side < 0.0 else PI * 0.5
			var sweep := PI * ch * (1.0 if side < 0.0 else -1.0)
			draw_arc(c, CHARGE_RADIUS + gap * 0.3, start, start + sweep, 24, COL_CHARGE, 3.0, true)

	# Hit marker
	if marker_t > 0.0:
		var total := float(MARKER_TIMES[marker_kind])
		var k := marker_t / total
		var mc: Color = COL_HIT
		if marker_kind == "part":
			mc = COL_PART
		elif marker_kind == "kill":
			mc = COL_KILL
		var sz := float(MARKER_SIZES[marker_kind]) * (1.0 + 0.5 * pow(k, 3.0))
		var g := MARKER_GAP + gap * 0.25
		var w := 3.0 if marker_kind == "hit" else 4.0
		mc.a = clampf(k * 2.5, 0.0, 1.0)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var dn: Vector2 = d.normalized()
			draw_line(c + dn * g, c + dn * (g + sz), Color(0, 0, 0, mc.a * 0.6), w + 2.0)
			draw_line(c + dn * g, c + dn * (g + sz), mc, w)
		if marker_kind == "kill":
			_text_centered("KILL", c + Vector2(0, -44), 26, Color(COL_KILL, mc.a))

	if tag_t > 0.0:
		var a2 := clampf(tag_t / TAG_TIME * 2.0, 0.0, 1.0)
		_text_centered(tag_text, c + Vector2(64, -18), 15, Color(tag_color, a2), HORIZONTAL_ALIGNMENT_LEFT)
	if crit_t > 0.0:
		var a3 := clampf(crit_t / TAG_TIME * 2.0, 0.0, 1.0)
		_text_centered("CRIT", c + Vector2(64, 2), 18, Color(1.0, 0.85, 0.2, a3), HORIZONTAL_ALIGNMENT_LEFT)

	if magnet_a > 0.0:
		_draw_magnet_bracket()

	# Damage direction arcs (angle 0 = straight ahead = up on screen).
	for d in dir_indicators:
		var ang := float(d["angle"]) - PI * 0.5
		var half := deg_to_rad(DIR_ARC_DEG) * 0.5
		var alpha := clampf(float(d["t"]) / DIR_FADE, 0.0, 1.0)
		draw_arc(c, DIR_RADIUS, ang - half, ang + half, 16, Color(0, 0, 0, alpha * 0.5), DIR_WIDTH + 3.0, true)
		draw_arc(c, DIR_RADIUS, ang - half, ang + half, 16, Color(COL_DIR, alpha), DIR_WIDTH, true)
		var tip := c + Vector2(cos(ang), sin(ang)) * (DIR_RADIUS + 10.0)
		draw_circle(tip, 3.0, Color(COL_DIR, alpha))


## Four corner brackets round the magnet target; they close in as they fade.
func _draw_magnet_bracket() -> void:
	var a := clampf(magnet_a, 0.0, 1.0)
	var h := magnet_half * (0.85 + 0.25 * a)
	var arm := clampf(h * 0.38, 6.0, 28.0)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner := magnet_pos + Vector2(sx * h, sy * h)
			var pts := PackedVector2Array([corner - Vector2(sx * arm, 0), corner, corner - Vector2(0, sy * arm)])
			draw_polyline(pts, Color(0, 0, 0, a * 0.6), 5.0, true)
			draw_polyline(pts, Color(COL_MAGNET, a), 2.5, true)


func _text_centered(t: String, pos: Vector2, fsize: int, col: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> void:
	if _font == null:
		return
	var w := 200.0
	var origin := pos - Vector2(w * 0.5, 0) if align == HORIZONTAL_ALIGNMENT_CENTER else pos
	draw_string_outline(_font, origin, t, align, w, fsize, 6, Color(0, 0, 0, col.a * 0.85))
	draw_string(_font, origin, t, align, w, fsize, col)
