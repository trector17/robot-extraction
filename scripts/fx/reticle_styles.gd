extends RefCounted
## Per-weapon crosshair families, drawn one HALF at a time: the left arm's
## family on the left of centre, the right arm's on the right (Tyler's
## "split halves" choice). Two arms with the same family make the full shape.
## Tuning and the model -> family map live in data/mechanics/reticles.json.
##
## Each draw function gets: the CanvasItem to draw on, the screen centre,
## side (-1 left, +1 right), the arm's state from Hud, the shared movement
## gap, a colour and a pixel scale. It returns how far out the half reaches
## (px), so the arm readiness bar can sit just outside it.

const DATA_PATH := "res://data/mechanics/reticles.json"
const OUTLINE := Color(0, 0, 0, 0.6)
const COL_WARM := Color(1.0, 0.72, 0.3, 0.95)
const COL_DIM_ALPHA := 0.45
const FAMILIES := ["ballistic", "spread", "precision", "beam", "energy", "launcher", "flame", "melee"]

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		if f:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_data = parsed
		if _data.is_empty():
			_data = {"families": {}, "fallback": {}, "tuning": {}}
	return _data


static func num(key: String, fallback: float) -> float:
	return float((data().get("tuning", {}) as Dictionary).get(key, fallback))


static func list(key: String, fallback: Array) -> Array:
	var v: Variant = (data().get("tuning", {}) as Dictionary).get(key, fallback)
	return v if v is Array else fallback


## Crosshair family for a weapon part's data.
static func family_for(w: Dictionary) -> String:
	var fams: Dictionary = data().get("families", {})
	var model := String(w.get("model", ""))
	if fams.has(model):
		return String(fams[model])
	var kind := String(w.get("kind", "ranged"))
	return String((data().get("fallback", {}) as Dictionary).get(kind, "melee" if kind == "melee" else "ballistic"))


# ------------------------------------------------------------- primitives
static func _line(ci: CanvasItem, a: Vector2, b: Vector2, col: Color, w: float) -> void:
	ci.draw_line(a, b, Color(OUTLINE, OUTLINE.a * col.a), w + 2.0, true)
	ci.draw_line(a, b, col, w, true)


static func _poly(ci: CanvasItem, pts: PackedVector2Array, col: Color, w: float) -> void:
	ci.draw_polyline(pts, Color(OUTLINE, OUTLINE.a * col.a), w + 2.0, true)
	ci.draw_polyline(pts, col, w, true)


static func _arc(ci: CanvasItem, c: Vector2, r: float, a0: float, a1: float, col: Color, w: float) -> void:
	ci.draw_arc(c, r, a0, a1, 32, Color(OUTLINE, OUTLINE.a * col.a), w + 2.0, true)
	ci.draw_arc(c, r, a0, a1, 32, col, w, true)


## Start/end angles of the half circle on `side` (Godot: 0 = right, +y down).
static func _half(side: float) -> Vector2:
	return Vector2(PI * 0.5, PI * 1.5) if side < 0.0 else Vector2(-PI * 0.5, PI * 0.5)


# ----------------------------------------------------------------- styles
static func draw_half(ci: CanvasItem, c: Vector2, side: float, st: Dictionary, gap: float, col: Color, k: float) -> float:
	match String(st.get("family", "ballistic")):
		"spread":
			return _spread(ci, c, side, st, gap, col, k)
		"precision":
			return _precision(ci, c, side, st, gap, col, k)
		"beam":
			return _beam(ci, c, side, st, gap, col, k)
		"energy":
			return _energy(ci, c, side, st, gap, col, k)
		"launcher":
			return _launcher(ci, c, side, st, gap, col, k)
		"flame":
			return _flame(ci, c, side, st, gap, col, k)
		"melee":
			return _melee(ci, c, side, st, gap, col, k)
	return _ballistic(ci, c, side, st, gap, col, k)


## Rifles, SMGs, chainguns: the classic ticks, spread by bloom. Left arm owns
## the left and top ticks, right arm the right and bottom ones.
static func _ballistic(ci: CanvasItem, c: Vector2, side: float, _st: Dictionary, gap: float, col: Color, k: float) -> float:
	var tl := num("tick_len", 11.0) * k
	var h := Vector2(side, 0)
	var v := Vector2(0, -1 if side < 0.0 else 1)
	for d in [h, v]:
		_line(ci, c + d * gap, c + d * (gap + tl), col, 2.5)
	return gap + tl


## Shotguns: half circle sized to the pellet cone at this range.
static func _spread(ci: CanvasItem, c: Vector2, side: float, st: Dictionary, gap: float, col: Color, k: float) -> float:
	var r := clampf(maxf(float(st.get("spread_px", 0.0)), gap + 6.0), num("spread_min_px", 14.0) * k, num("spread_max_px", 80.0) * k)
	var a := _half(side)
	_arc(ci, c, r, a.x, a.y, col, 2.0)
	_line(ci, c + Vector2(side * r, 0), c + Vector2(side * (r + 10.0 * k), 0), col, 2.0)
	return r + 10.0 * k


## Snipers, railguns: fine long cross arm plus a bullet-drop ladder below.
static func _precision(ci: CanvasItem, c: Vector2, side: float, _st: Dictionary, gap: float, col: Color, k: float) -> float:
	var inner := gap + 5.0 * k
	var len := num("precision_line_px", 54.0) * k
	_line(ci, c + Vector2(side * inner, 0), c + Vector2(side * (inner + len), 0), col, 1.3)
	_line(ci, c + Vector2(0, -inner), c + Vector2(0, -inner - len * 0.85), col, 1.3)
	var ladder := list("precision_ladder_px", [24.0, 40.0, 58.0, 80.0])
	_line(ci, c + Vector2(0, inner), c + Vector2(0, float(ladder[-1]) * k + 6.0 * k), col, 1.3)
	for i in ladder.size():
		var y := float(ladder[i]) * k
		var hw := (8.0 - 1.5 * i) * k
		_line(ci, c + Vector2(0, y), c + Vector2(side * hw, y), col, 1.3)
	return inner + len


## Lasers, prisms, beam cutters: small half ring, plus an outer arc that
## fills with the heat of the robot under the crosshair (beams burn cooling).
static func _beam(ci: CanvasItem, c: Vector2, side: float, st: Dictionary, gap: float, col: Color, k: float) -> float:
	var a := _half(side)
	var r := num("beam_ring_px", 10.0) * k + gap * 0.3
	_arc(ci, c, r, a.x, a.y, col, 2.0)
	var hr := num("beam_heat_ring_px", 26.0) * k + gap * 0.3
	ci.draw_arc(c, hr, a.x, a.y, 32, Color(1, 1, 1, 0.22 * col.a), 3.0, true)
	var heat := clampf(float(st.get("target_heat", 0.0)), 0.0, 1.0)
	if heat > 0.0:
		# Fills from the bottom up on each side.
		var start := PI * 0.5
		var sweep := PI * heat * (1.0 if side < 0.0 else -1.0)
		ci.draw_arc(c, hr, start, start + sweep, 32, Color(COL_WARM, col.a), 3.0, true)
	return hr + 3.0


## Plasma, tesla: half diamond plus dashed ring showing chain-jump reach.
static func _energy(ci: CanvasItem, c: Vector2, side: float, _st: Dictionary, gap: float, col: Color, k: float) -> float:
	var s := num("energy_diamond_px", 15.0) * k + gap * 0.4
	_poly(ci, PackedVector2Array([c + Vector2(0, -s), c + Vector2(side * s, 0), c + Vector2(0, s)]), col, 2.0)
	var rr := num("energy_chain_ring_px", 52.0) * k + gap * 0.4
	var dash := Color(0.6, 0.8, 1.0, 0.8 * col.a)
	var base := PI if side < 0.0 else 0.0
	for off in [-0.62, 0.1]:
		ci.draw_arc(c, rr, base + off * side, base + (off + 0.52) * side, 10, dash, 1.6, true)
	return rr + 2.0


## Cannons, howitzers: chevron, shell-drop ladder, and the blast area at the
## aim point drawn as a flat ellipse below. Rockets and missiles fly straight
## (st.drop false, C30): no ladder, the blast ring sits on the aim point.
static func _launcher(ci: CanvasItem, c: Vector2, side: float, st: Dictionary, gap: float, col: Color, k: float) -> float:
	var top := c + Vector2(0, -6.0 * k - gap * 0.3)
	_line(ci, top, c + Vector2(side * 14.0 * k, 8.0 * k + gap * 0.3), col, 2.0)
	var drop := bool(st.get("drop", true))
	var ladder := list("launcher_ladder_px", [28.0, 50.0, 78.0])
	if drop:
		for i in ladder.size():
			var y := float(ladder[i]) * k
			_line(ci, c + Vector2(side * 2.0 * k, y), c + Vector2(side * (12.0 - 2.0 * i) * k, y), col, 1.5)
	var w := clampf(float(st.get("splash_px", 40.0)), num("launcher_splash_min_px", 14.0) * k, num("launcher_splash_max_px", 90.0) * k)
	var cy := float(ladder[-1]) * k if drop else 0.0
	var squash := 0.26 if drop else 1.0
	var pts := PackedVector2Array()
	var a := _half(side)
	for i in 17:
		var t := lerpf(a.x, a.y, i / 16.0)
		pts.append(c + Vector2(cos(t) * w, cy + sin(t) * w * squash))
	_poly(ci, pts, Color(COL_WARM, col.a), 2.0)
	return maxf(w, 16.0 * k)


## Flamers: inner bracket = full burn, outer bracket = cone edge at range.
## The outer bracket lights up when a target is inside the flame's reach.
static func _flame(ci: CanvasItem, c: Vector2, side: float, st: Dictionary, gap: float, col: Color, k: float) -> float:
	var ix := num("flame_inner_px", 18.0) * k + gap * 0.3
	_poly(ci, PackedVector2Array([c + Vector2(side * ix, -20.0 * k), c + Vector2(side * (ix + 12.0 * k), 0), c + Vector2(side * ix, 20.0 * k)]), col, 2.0)
	var ox := clampf(float(st.get("cone_px", 60.0)), ix + 20.0 * k, num("flame_cone_max_px", 170.0) * k)
	var oc := Color(COL_WARM, col.a if bool(st.get("in_reach", false)) else col.a * COL_DIM_ALPHA)
	_poly(ci, PackedVector2Array([c + Vector2(side * (ox - 18.0 * k), -34.0 * k), c + Vector2(side * ox, 0), c + Vector2(side * (ox - 18.0 * k), 34.0 * k)]), oc, 2.0)
	return ox


## Melee: half of a reach arc over the centre. Dim when nothing is in reach,
## solid when a target is (red over an enemy). The charge ring is drawn by
## the reticle for every family.
static func _melee(ci: CanvasItem, c: Vector2, side: float, st: Dictionary, gap: float, col: Color, k: float) -> float:
	var r := num("melee_reach_px", 44.0) * k + gap * 0.3
	var mc := col if bool(st.get("in_reach", false)) else Color(col, col.a * COL_DIM_ALPHA)
	var up := PI * 1.5  # straight up (Godot angles grow clockwise from +x)
	var a0 := deg_to_rad(200.0) if side < 0.0 else up
	var a1 := up if side < 0.0 else deg_to_rad(340.0)
	_arc(ci, c, r, a0, a1, mc, 3.0)
	return r
