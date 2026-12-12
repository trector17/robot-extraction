class_name HackOverlay
extends Control
## In-HUD hacking minigame ("ring breach"). A ring of `segments` cells spins
## past a marker; `lit` cells glow amber. Press interact (E / gamepad A)
## while the marker is over a lit cell to burn it (green). Every hit speeds
## the marker up and flips its direction. Win with hits_needed hits; a press
## on a dark or burnt cell is a miss (the director raises the alert), and
## max_misses misses or running out of time fails the hack. Vent (R / B)
## aborts. Self-contained: build it, call begin(), listen to `finished`.

signal finished(success: bool, reason: String)
signal missed(count: int)
signal hit(count: int)

const C_BG := Color(0.02, 0.05, 0.06, 0.88)
const C_FRAME := Color(0.45, 0.95, 1.0, 0.9)
const C_DIM := Color(0.2, 0.35, 0.38, 0.9)
const C_LIT := Color(1.0, 0.72, 0.2)
const C_HIT := Color(0.35, 1.0, 0.5)
const C_MISS := Color(1.0, 0.25, 0.2)

var segments: int = 12
var hits_needed: int = 3
var max_misses: int = 3
var base_speed: float = 2.2
var speed_step: float = 0.55
var time_limit: float = 16.0
var start_grace: float = 0.35
var title: String = "TERMINAL"
var accent: Color = Color(0.35, 0.9, 1.0)

var active: bool = false
var angle: float = 0.0          # marker angle, radians (0 = up, clockwise)
var direction: float = 1.0
var speed: float = 2.2
var lit: Array = []             # segment indices still lit
var burnt: Array = []           # segment indices already hit
var hits: int = 0
var misses: int = 0
var time_left: float = 16.0
var grace: float = 0.0
var _flash: float = 0.0
var _flash_col: Color = C_HIT
var _t: float = 0.0
var _font: Font
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_font = ThemeDB.fallback_font
	visible = false


## Starts a hack. cfg is data/events.json "hack"; seed makes the lit cells
## and the start angle repeatable.
func begin(cfg: Dictionary, seed: int, p_title: String = "TERMINAL", p_accent: Color = Color(0.35, 0.9, 1.0)) -> void:
	segments = maxi(4, int(cfg.get("segments", 12)))
	hits_needed = int(cfg.get("hits_needed", 3))
	max_misses = int(cfg.get("max_misses", 3))
	base_speed = float(cfg.get("base_speed", 2.2))
	speed_step = float(cfg.get("speed_step", 0.55))
	time_limit = float(cfg.get("time_limit", 16.0))
	start_grace = float(cfg.get("start_grace", 0.35))
	title = p_title
	accent = p_accent
	_rng.seed = seed
	var n_lit := clampi(int(cfg.get("lit", 3)), hits_needed, segments / 2)
	lit.clear()
	burnt.clear()
	# Lit cells never touch each other.
	var guard := 0
	while lit.size() < n_lit and guard < 500:
		guard += 1
		var s := _rng.randi() % segments
		var ok := true
		for l in lit:
			var d := absi(int(l) - s)
			if mini(d, segments - d) < 2:
				ok = false
		if ok:
			lit.append(s)
	hits = 0
	misses = 0
	speed = base_speed
	direction = 1.0
	time_left = time_limit
	grace = start_grace
	# Start the marker half a turn away from the nearest lit cell.
	angle = (float(lit[0]) + 0.5) * TAU / segments + PI if not lit.is_empty() else 0.0
	active = true
	visible = true
	queue_redraw()


func segment_at(a: float) -> int:
	return int(floor(fposmod(a, TAU) / (TAU / segments))) % segments


## The cell under the marker right now.
func current_segment() -> int:
	return segment_at(angle)


func marker_on_lit() -> bool:
	return lit.has(current_segment())


func _process(delta: float) -> void:
	_t += delta
	_flash = maxf(0.0, _flash - delta * 3.0)
	if not active:
		if visible and _flash <= 0.0:
			visible = false
		queue_redraw()
		return
	angle = fposmod(angle + direction * speed * delta, TAU)
	time_left -= delta
	grace -= delta
	if time_left <= 0.0:
		_end(false, "timeout")
	elif grace <= 0.0 and Input.is_action_just_pressed("interact"):
		press()
	elif InputMap.has_action("vent") and Input.is_action_just_pressed("vent"):
		_end(false, "aborted")
	queue_redraw()


## One lock attempt (what pressing interact does).
func press() -> void:
	if not active:
		return
	var s := current_segment()
	if lit.has(s):
		lit.erase(s)
		burnt.append(s)
		hits += 1
		direction = -direction
		speed += speed_step
		_flash = 1.0
		_flash_col = C_HIT
		hit.emit(hits)
		if hits >= hits_needed:
			_end(true, "breached")
	else:
		misses += 1
		_flash = 1.0
		_flash_col = C_MISS
		missed.emit(misses)
		if misses >= max_misses:
			_end(false, "traced")


## Stops the minigame without a result from the player (damage, run over).
func interrupt(reason: String = "interrupted") -> void:
	if active:
		_end(false, reason)


func _end(success: bool, reason: String) -> void:
	active = false
	_flash = maxf(_flash, 0.8)
	_flash_col = C_HIT if success else C_MISS
	finished.emit(success, reason)


# ------------------------------------------------------------------ draw
func _draw() -> void:
	var vs := size
	var c := Vector2(vs.x * 0.5, vs.y * 0.47)
	var r := minf(vs.x, vs.y) * 0.17
	var panel := Rect2(c - Vector2(r * 1.75, r * 1.62), Vector2(r * 3.5, r * 3.38))
	draw_rect(panel, C_BG)
	draw_rect(panel, Color(C_FRAME, 0.35 + 0.65 * (_flash if _flash_col == C_MISS else 0.0)) if active else Color(_flash_col, 0.8), false, 2.0)
	var t := 16.0
	for corner in [panel.position, Vector2(panel.end.x, panel.position.y), Vector2(panel.position.x, panel.end.y), panel.end]:
		var dx := t if corner.x == panel.position.x else -t
		var dy := t if corner.y == panel.position.y else -t
		draw_line(corner, corner + Vector2(dx, 0), accent, 4.0)
		draw_line(corner, corner + Vector2(0, dy), accent, 4.0)
	_text(Vector2(panel.position.x, panel.position.y + 30), "JACKED IN  //  " + title.to_upper(), 18, accent, HORIZONTAL_ALIGNMENT_CENTER, panel.size.x)

	# Ring cells.
	var seg := TAU / segments
	var gap := 0.05
	for i in segments:
		var a0 := -PI * 0.5 + i * seg + gap
		var a1 := -PI * 0.5 + (i + 1) * seg - gap
		var col := C_DIM
		var w := 14.0
		if burnt.has(i):
			col = C_HIT
			w = 18.0
		elif lit.has(i):
			col = C_LIT.lerp(Color.WHITE, 0.25 * (0.5 + 0.5 * sin(_t * 10.0)))
			w = 20.0
		draw_arc(c, r, a0, a1, 12, col, w, true)
	draw_arc(c, r - 22.0, 0, TAU, 64, Color(C_FRAME, 0.25), 1.0)
	draw_arc(c, r + 18.0, 0, TAU, 64, Color(C_FRAME, 0.25), 1.0)

	# Marker.
	var ma := angle - PI * 0.5
	var dir := Vector2.from_angle(ma)
	var tip := c + dir * (r + 26.0)
	var base := c + dir * (r - 26.0)
	var mcol := Color.WHITE if active else _flash_col
	# Fading sweep trail and a bright window over the cell under the marker,
	# so it is obvious what a press would lock.
	if active:
		for k in 6:
			var a1 := ma - k * 0.06
			draw_arc(c, r, a1 - 0.06, a1, 4, Color(1, 1, 1, 0.22 * (1.0 - k / 6.0)), 26.0, true)
		draw_arc(c, r, ma - 0.05, ma + 0.05, 4, Color(1, 1, 1, 0.85), 28.0, true)
	draw_line(base, tip, Color(0, 0, 0, 0.7), 7.0)
	draw_line(base, tip, mcol, 3.5)
	var perp := dir.orthogonal()
	var head := PackedVector2Array([tip + dir * 12.0, tip + perp * 8.0, tip - perp * 8.0])
	draw_colored_polygon(head, mcol)

	# Centre readout.
	var status := "BREACH %d/%d" % [hits, hits_needed]
	var scol := accent
	if not active:
		status = "ACCESS GRANTED" if _flash_col == C_HIT else "TRACE DETECTED"
		scol = _flash_col
	_text(Vector2(c.x - r, c.y + 2), status, 24, scol, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0)
	# Miss pips.
	for i in max_misses:
		var pc := c + Vector2((i - (max_misses - 1) * 0.5) * 22.0, 30.0)
		draw_circle(pc, 7.0, C_MISS if i < misses else Color(0.25, 0.25, 0.25))
	_text(Vector2(c.x - r, c.y + 62), "TRACE", 12, Color(1, 0.6, 0.55, 0.8), HORIZONTAL_ALIGNMENT_CENTER, r * 2.0)

	# Time bar.
	var bar := Rect2(panel.position.x + 30, panel.end.y - 64, panel.size.x - 60, 8)
	draw_rect(bar, Color(0.1, 0.15, 0.16))
	var k := clampf(time_left / maxf(time_limit, 0.01), 0.0, 1.0)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * k, bar.size.y)), C_LIT if k > 0.3 else C_MISS)
	_text(Vector2(panel.position.x, panel.end.y - 24), "[E] / (A) lock on a lit cell  ·  [R] / (B) abort", 14, Color(0.85, 0.95, 0.95), HORIZONTAL_ALIGNMENT_CENTER, panel.size.x)
	if _flash > 0.0:
		draw_rect(panel, Color(_flash_col, 0.12 * _flash))


func _text(pos: Vector2, s: String, sz: int, col: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	if _font == null:
		return
	draw_string_outline(_font, pos, s, align, width, sz, 4, Color(0, 0, 0, 0.9))
	draw_string(_font, pos, s, align, width, sz, col)
