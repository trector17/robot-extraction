extends RefCounted
## Rustfield landscape. Work in the existing material/chunk batches. Never
## draw from the map or detail RNGs here, even for purely cosmetic choices.

const OXIDE := Color(0.35, 0.235, 0.165)
const SHALE := Color(0.28, 0.245, 0.205)
const DUST := Color(0.44, 0.35, 0.266)
const IRON := Color(0.17, 0.163, 0.15)
const FLAKE := Color(0.51, 0.405, 0.29)


static func _face(mesh, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	mesh._tri(a, b, c, (c - a).cross(b - a).normalized(), col)


## A broken plate of shale with a sloping, off-centre crown. The base extends
## into the ground. The same fracture pattern reads as chips at smaller scales.
static func shale(g, t: Transform3D, size: Vector3, col: Color, fracture: float = 0.0) -> void:
	var mesh = g.geo(t.origin)
	var a := t * (Vector3(-0.49, -0.54, -0.38) * size)
	var b := t * (Vector3(0.37, -0.55, -0.52) * size)
	var c := t * (Vector3(0.51, -0.52, 0.34) * size)
	var d := t * (Vector3(-0.36, -0.52, 0.52) * size)
	var e := t * (Vector3(-0.29, 0.29 - 0.16 * fracture, -0.26) * size)
	var f := t * (Vector3(0.27, 0.47 + 0.11 * fracture, -0.28) * size)
	var h := t * (Vector3(0.34 - 0.11 * fracture, 0.32 + 0.24 * fracture, 0.13) * size)
	var j := t * (Vector3(-0.23, 0.13 - 0.24 * fracture, 0.42 - 0.09 * fracture) * size)
	_face(mesh, a, b, f, col)
	_face(mesh, a, f, e, col)
	_face(mesh, b, c, h, col)
	_face(mesh, b, h, f, col.darkened(0.08))
	_face(mesh, c, d, j, col.darkened(0.1))
	_face(mesh, c, j, h, col)
	_face(mesh, d, a, e, col)
	_face(mesh, d, e, j, col)
	_face(mesh, e, f, j, col.lightened(0.04))
	_face(mesh, j, f, h, col)
	# Exposed ledges and fault faces are also visible from the canyon floor.
	_face(mesh, a, c, b, col.darkened(0.16))
	_face(mesh, a, d, c, col.darkened(0.16))


## Six closed faces on small embedded chips. Keep the fuller shale profile
## on ledges, upright faces and cover that can be viewed from below.
static func grit(g, t: Transform3D, size: Vector3, col: Color) -> void:
	var mesh = g.geo(t.origin)
	var a := t * (Vector3(-0.49, -0.52, -0.38) * size)
	var b := t * (Vector3(0.37, -0.55, -0.52) * size)
	var c := t * (Vector3(0.51, -0.38, 0.34) * size)
	var d := t * (Vector3(-0.34, 0.20, 0.37) * size)
	var e := t * (Vector3(0.19, 0.46, -0.14) * size)
	_face(mesh, a, b, e, col)
	_face(mesh, b, c, e, col.darkened(0.08))
	_face(mesh, c, d, e, col.lightened(0.04))
	_face(mesh, d, a, e, col)
	_face(mesh, a, c, b, col.darkened(0.16))
	_face(mesh, a, d, c, col.darkened(0.16))


## Keep the registered wall at its exact footprint. The first bench has
## a bed joint, with increasingly broken, leaning strata behind the rim.
static func cliff(g, p: Vector3, inward: Vector3, size: Vector3, col: Color, layer: int) -> void:
	var mesh = g.geo(p)
	var span := Vector3.UP.cross(inward)
	var x := span * (size.x if absf(span.x) > 0.5 else size.z) * 0.5
	var z := inward * (size.x if absf(inward.x) > 0.5 else size.z) * 0.5
	var y := Vector3.UP * size.y
	var base := p - Vector3.UP * 0.5
	var angle := p.x * 0.127 + p.z * 0.105
	var tilt := sin(angle * 2.17)
	var shift := cos(angle)
	var rise := 1.0 + (0.016 if layer == 0 else 0.26) * shift
	var top := base + y * rise + x * tilt * (0.19 if layer == 0 else 0.86)
	var front := inward * (0.36 + 0.51 * tilt)
	var a := base - x - z
	var b := base + x - z
	var c := base + x + z
	var d := base - x + z
	var e := top - x - z + y * (0.06 * tilt)
	var f := top + x - z - y * (0.05 * shift)
	var h := top + x * 0.91 + z - front - y * (0.07 - 0.06 * shift)
	var j := top - x + z - front - y * (0.08 + 0.08 * tilt)
	var footpoint := (c + d) * 0.5 + Vector3.UP * 0.5
	var quarry := _by_exit(g, footpoint)
	if quarry and layer > 0:
		_crest(mesh, PackedVector3Array([a, b, c, d]), PackedVector3Array([e, f, h, j]), angle, col)
		return
	_face(mesh, a, b, f, col)
	_face(mesh, a, f, e, col)
	_face(mesh, b, h, f, col.darkened(0.05))
	_face(mesh, d, a, e, col)
	_face(mesh, e, f, j, col.lightened(0.03))
	_face(mesh, j, f, h, col)
	if layer == 0:
		# Staggered, slanted break in the face of the cutting.
		var r := c.lerp(h, 0.52 + 0.19 * shift) + inward * 0.33
		var l := d.lerp(j, 0.57 + 0.23 * shift) + inward * 0.48
		var dr := r - inward * 0.4 + y * 0.04
		var dl := l - inward * 0.39 + y * 0.02
		_face(mesh, b, c, r, col)
		_face(mesh, b, r, dr, col)
		_face(mesh, b, dr, h, col)
		_face(mesh, e, j, dl, col)
		_face(mesh, e, dl, l, col)
		_face(mesh, e, l, d, col)
		_face(mesh, c, d, l, col.darkened(0.22))
		_face(mesh, c, l, r, col.darkened(0.19))
		_face(mesh, r, l, dl, col.lightened(0.08))
		_face(mesh, r, dl, dr, col.lightened(0.08))
		_face(mesh, dr, dl, j, col)
		_face(mesh, dr, j, h, col)
		if quarry:
			_seam(mesh, c, d, l, r, inward, angle, col)
			if shift < 0.48:
				_seam(mesh, dr, dl, j, h, inward, angle + 3.19, col.lerp(OXIDE, 0.21))
			if tilt > -0.47:
				_quarry_foot(g, footpoint, inward, angle, col)
		if _in_yard(g, p, 41.0):
			# Shattered shale tucked against the quarry wall, over the buried
			# end of the blade marks. The broken toes taper out onto the floor.
			var toe := (c + d) * 0.5 + Vector3.UP * 0.5
			var frame := Transform3D(Basis(span, Vector3.UP, inward), toe)
			var hand := 1.0 if shift > 0 else -1.0
			var foot := frame.translated_local(Vector3(0.694 * tilt, 1.11, -0.11))
			foot.basis *= Basis.from_euler(Vector3(0.147, 0.047 * hand, 0.15 * shift))
			shale(g, foot, Vector3(5.93, 5.7 + 2.3 * tilt, 2.08), SHALE, shift)
			for i in 3:
				var q := frame.translated_local(Vector3(1.32 * (i - 1), 0.22 - 0.06 * i, 0.89 + 0.62 * i))
				shale(g, q, Vector3(3.96 - 0.71 * i, 0.97 - 0.24 * i, 2.74), col.lerp(SHALE, 0.2 + i * 0.13), tilt)
			if tilt > 0.32:
				g.fam = "corrugated"
				var plate := frame.translated_local(Vector3(0.16, 0.347, 2.48)).rotated_local(Vector3.RIGHT, 0.26)
				g.geo(toe).box(plate, Vector3(2.43, 0.091, 3.32), OXIDE, true)
				g.fam = "rock"
	else:
		_face(mesh, b, c, h, col)
		_face(mesh, d, e, j, col)
		_face(mesh, c, d, j, col)
		_face(mesh, c, j, h, col.darkened(0.11))


# Fractured caps on the two outer rows of the quarry. The original slab
# still runs up to the shoulder. Vary the width and lean of its exposed
# crown to avoid repeating a straight skyline behind every entrance.
static func _crest(mesh, foot: PackedVector3Array, rim: PackedVector3Array,
		phase: float, tint: Color) -> void:
	var waist := PackedVector3Array()
	var lip := PackedVector3Array()
	var centre := (rim[0] + rim[1] + rim[2] + rim[3]) * 0.25
	var level := 0.725 + 0.086 * sin(phase * 1.29)
	for i in 4:
		var k := cos(phase + i * 3.86)
		var height := rim[i].y - foot[i].y
		waist.append(foot[i].lerp(rim[i], level + 0.064 * k))
		var q := rim[i].lerp(centre, 0.34 + 0.18 * k)
		q.y = maxf(waist[i].y + 0.29, rim[i].y + height * (0.043 + 0.096 * sin(phase * 1.8 + i * 1.37)))
		lip.append(q)
	for i in 4:
		var j := (i + 1) % 4
		var stone := tint.darkened(0.06 + 0.045 * cos(phase + i))
		_sheet(mesh, foot[i], foot[j], waist[j], waist[i], stone)
		_sheet(mesh, waist[i], waist[j], lip[j], lip[i], stone.lerp(DUST, 0.29))
	_face(mesh, lip[0], lip[1], lip[3], tint.lightened(0.02))
	_face(mesh, lip[3], lip[1], lip[2], tint)


## Split the wall where old access roads end at the quarry. Work from the
## two surveyed edges of each bench so the exposed bands follow the grade.
## Use the configured exits, including inactive ones, never the current roll.
static func _by_exit(g, toe: Vector3) -> bool:
	for e in g.cfg.get("extracts", []):
		if toe.distance_squared_to(MapDB.v3(e.pos)) < 74.0 * 74.0:
			return true
	return false


static func _seam(mesh, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3,
		phase: float, col: Color) -> void:
	var previous := PackedVector3Array()
	var slope := 0.26 * cos(phase * 0.83)
	for i in 6:
		var t := i * 0.2
		var k := sin(phase * 2.13 + i * 3.59)
		var f := 0.47 + 0.11 * cos(phase) + slope * (t - 0.5) + 0.048 * k
		var u := t + (0.04 * k if i > 0 and i < 5 else 0.0)
		var low := a.lerp(b, u)
		var high := d.lerp(c, u)
		var p := low.lerp(high, f)
		var r := 0.32 + 0.25 * sin(phase + 0.66 * i) + 0.102 * k
		if i == 0 or i == 5:
			r = -0.21
		var row := PackedVector3Array([
			low.lerp(high, f - 0.221) - out * 0.55,
			p + out * r,
			p + Vector3.UP * (0.11 + 0.046 * k) + out * (r - 0.071),
			low.lerp(high, f + 0.142) - out * 0.36])
		if i:
			_sheet(mesh, previous[0], row[0], row[1], previous[1], col.darkened(0.09 + 0.09 * k))
			_sheet(mesh, previous[1], row[1], row[2], previous[2], col.lerp(FLAKE, 0.61))
			_sheet(mesh, previous[2], row[2], row[3], previous[3], col.darkened(0.33))
		previous = row


static func _quarry_foot(g, toe: Vector3, inward: Vector3, phase: float, col: Color) -> void:
	var frame := Transform3D(Basis(Vector3.UP.cross(inward), Vector3.UP, inward), toe)
	# A buried wedge and a taper of smaller debris. Nothing stands on
	# the path. The largest stones lean back into the original slab.
	var shift := sin(phase * 2.19)
	var slab := frame.translated_local(Vector3(0.67 * shift, 0.68, 0.13))
	slab = slab.rotated_local(Vector3.FORWARD, 0.41 * shift)
	shale(g, slab, Vector3(3.81 + 0.79 * shift, 4.1, 2.11), col.lerp(SHALE, 0.56), shift)
	for i in 5:
		var k := cos(phase * 1.78 + i * 2.37)
		var extent := 0.48 + 0.326 * k
		var chip := frame.translated_local(Vector3((i - 2.0) * 0.848, -0.018, 0.76 + 0.64 * k))
		chip = chip.rotated_local(Vector3.UP, 0.52 * sin(i * 3.2 + phase))
		grit(g, chip, Vector3(extent * 2.84, extent, extent * 1.78), col.lerp(DUST, 0.37 + k * 0.31))


## A fall fans out below the rim. The large pieces sink into the solid
## cliff, transitioning to low, walk-over scree on the playable side.
static func talus(g, toe: Vector3, inward: Vector3, scale: float) -> void:
	var x := Vector3.UP.cross(inward)
	var basis := Basis(x, Vector3.UP, inward)
	var pos := toe - inward * 0.85
	shale(g, Transform3D(basis, pos), Vector3(10.5 * scale, 5.6 * scale, 4.35), SHALE)
	for k in 4:
		var t := float(k) / 3.0
		var q := toe + inward * (1.1 + t * 2.8 * scale) + x * (2.4 - 4.1 * t + sin(scale * 15.0 + k))
		var r := (1.68 - 1.19 * t) * scale
		grit(g, g.xf(q, k * 1.6 + scale), Vector3(1.6 * r, 0.46 * r, r), SHALE.lerp(DUST, t * 0.7))


static func _sheet(mesh, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	_face(mesh, a, b, c, col)
	_face(mesh, a, c, d, col)


static func _on_ground(g, p: Vector3, lift: float) -> Vector3:
	return Vector3(p.x, g.ground_y(p) + lift, p.z)


static func _in_yard(g, p: Vector3, margin: float) -> bool:
	for d in g.districts:
		if d["style"] == "scrapheap" and (d["rect"] as Rect2).grow(margin).has_point(Vector2(p.x, p.z)):
			return true
	return false


static func _slope(g, p: Vector3) -> bool:
	return g.cell(p.x, p.z) == WorldGen.SLOPE and g.ground_y(p) > 0.32 and not g.in_keep(p, 3.0)


## Use the actual gradient of the cut. A frame following a nominal cone
## could bridge over a canyon or stand on end at a pad, so check both ends.
static func _on_grade(g, p: Vector3, out: Vector3) -> Transform3D:
	var normal := Vector3(g.ground_y(p - Vector3.RIGHT) - g.ground_y(p + Vector3.RIGHT), 2.0,
		g.ground_y(p - Vector3.BACK) - g.ground_y(p + Vector3.BACK)).normalized()
	var side := normal.cross(out).normalized()
	return Transform3D(Basis(side, normal, side.cross(normal)), _on_ground(g, p, 0.0))


## Sink the lowest corner of a tilted panel into the actual terrain. Use
## the same transform for ribs so they stay attached on uneven slopes.
static func _plant(g, t: Transform3D, size: Vector3) -> Transform3D:
	var gap: float = t.origin.y - g.ground_y(t.origin) - size.y * 0.5
	for x in [-0.5, 0.5]:
		for z in [-0.5, 0.5]:
			var p := t * (Vector3(x, -0.5, z) * size)
			gap = minf(gap, p.y - g.ground_y(p))
	t.origin.y -= maxf(0.0, gap + 0.065)
	return t


## Crushed underframes buried nose-first at the foot of a bench. All outer
## corners follow the slope. The higher wrecks use the rock bodies below.
static func _bale_frame(g, t: Transform3D, w: float, bent: bool) -> void:
	if not _slope(g, t.origin - t.basis.x * w * 0.56) or not _slope(g, t.origin + t.basis.x * w * 0.56):
		return
	var sign_x := 1.0 if bent else -1.0
	var skin := t.translated_local(Vector3(-w * 0.21, 0.14, 0.12))
	skin.basis *= Basis.from_euler(Vector3(-0.1, 0.19 * sign_x, 0.04))
	# A fan of folded, corrugated doors. The worn lips and box sections
	# read at road distance. The open chassis faces downhill.
	g.fam = "corrugated"
	var sheet = g.geo(t.origin)
	for i in 3:
		var panel := skin.translated_local(Vector3((i - 1) * w * 0.2, 0.035 * i, -0.37 * i))
		panel.basis *= Basis.from_euler(Vector3(-0.07 * (i - 1), sign_x * (i - 1) * 0.39, 0.09 * (1 - i)))
		var finish: Color = [Color(0.28, 0.31, 0.28), OXIDE, Color(0.42, 0.31, 0.17)][i]
		var size := Vector3(w * 0.32, 0.14, 3.91)
		panel = _plant(g, panel, size)
		sheet.box(panel, size, finish, true)
		sheet.box(panel.translated_local(Vector3(0, 0.11, 1.82)), Vector3(w * 0.33, 0.16, 0.18), DUST, true)
		sheet.box(panel.translated_local(Vector3(0, 0.11, -1.2)), Vector3(w * 0.33, 0.15, 0.15), IRON, true)
	g.fam = "rust"
	var metal = g.geo(t.origin)
	var frame := t.translated_local(Vector3(w * 0.12, 0.08, 1.93))
	frame.basis *= Basis.from_euler(Vector3(0.09, -0.23 * sign_x, 0.03))
	frame = _plant(g, frame, Vector3(w, 0.21, 2.12))
	for edge in [-1.06, 1.06]:
		metal.box(frame.translated_local(Vector3(0, 0.08, edge)), Vector3(w, 0.32, 0.26), IRON, true)
		metal.box(frame.translated_local(Vector3(0, 0.26, edge)), Vector3(w, 0.09, 0.35), FLAKE, true)
	for x in [-0.48, -0.19, 0.13, 0.47]:
		metal.box(frame.translated_local(Vector3(w * x, 0.06, 0)), Vector3(0.28, 0.30, 2.1), IRON, true)
	g.fam = "rock"


## Broken edges of old loading cuts on low rolling ground between the major
## hills. Choose a downhill face in each patch of spoil, clear of the road.
static func _loading_cuts(g, rng: RandomNumberGenerator, rect: Rect2) -> void:
	var anchors: Array[Vector3] = []
	for z in range(int(rect.position.y) + 4, int(rect.end.y), 7):
		for x in range(int(rect.position.x) + 4, int(rect.end.x), 7):
			var p := Vector3(x, 0, z)
			if not _slope(g, p) or g.ground_y(p) > 4.8:
				continue
			var uphill := Vector3(g.ground_y(p + Vector3.RIGHT * 2.2) - g.ground_y(p - Vector3.RIGHT * 2.2), 0,
				g.ground_y(p + Vector3.BACK * 2.2) - g.ground_y(p - Vector3.BACK * 2.2))
			if uphill.length_squared() < 0.11 or uphill.length_squared() > 2.37:
				continue
			var close := false
			for q in anchors:
				if p.distance_squared_to(q) < 23.0 * 23.0:
					close = true
					break
			if close:
				continue
			var out := -uphill.normalized()
			var side := Vector3.UP.cross(out)
			if not _slope(g, p - side * 4.0) or not _slope(g, p + side * 4.0):
				continue
			anchors.append(p)
			for i in range(-2, 3):
				var base := p + side * i * 3.3 + out * rng.randf_range(-0.88, 0.71)
				if not _slope(g, base):
					continue
				var t := _on_grade(g, base, out)
				var stone := SHALE.lerp(IRON, rng.randf())
				shale(g, t, Vector3(rng.randf_range(5.2, 8.1), rng.randf_range(1.05, 1.56), 4.3), stone)
				shale(g, t.translated_local(Vector3(-0.8, 0.19, 1.49)), Vector3(4.0, 0.75, 2.65), OXIDE)
				grit(g, t.translated_local(Vector3(1.73, 0, 2.09)), Vector3(1.9, 0.38, 2.12), DUST.darkened(0.34))
			_bale_frame(g, _on_grade(g, p + out * 1.7, out), rng.randf_range(5.9, 7.9), rng.randf() > 0.5)
			if anchors.size() >= 14:
				return


## Existing cover provides the solid envelope for a recognisable wreck:
## a crimped engine bay with reinforcing rails and a partly exposed wheel.
static func cover(g, t: Transform3D, size: Vector3, col: Color) -> void:
	var base := t.origin
	var downslope := Vector3(g.ground_y(base - Vector3.RIGHT) - g.ground_y(base + Vector3.RIGHT), 0,
		g.ground_y(base - Vector3.BACK) - g.ground_y(base + Vector3.BACK))
	if downslope.is_zero_approx():
		downslope = Vector3.RIGHT
	var out := downslope.normalized()
	var low := _on_grade(g, base, out)
	if g.ground_y(base) < -0.3 or not _in_yard(g, base, 19.0):
		g.sbox(t, size, col)
		shale(g, low, size * Vector3(1.85, 1.23, 1.84), SHALE)
		return
	g.col_box(t, size)
	var s := size.y
	g.fam = "corrugated"
	var shell = g.geo(base)
	shell.box(t, size, IRON, true)
	shell.box(t.translated_local(Vector3(0.08, 0.43, 0) * size), size * Vector3(0.87, 0.22, 1.04), OXIDE, true)
	g.fam = "rust"
	var metal = g.geo(base)
	for z in [-0.51, 0.51]:
		metal.box(t.translated_local(Vector3(0.03, 0.23, z) * size), size * Vector3(1.09, 0.16, 0.13), FLAKE, true)
		metal.box(t.translated_local(Vector3(-0.49, 0.13, z) * size), size * Vector3(0.11, 0.84, 0.11), OXIDE, true)
		var wheel := t.translated_local(Vector3(0.25, 0, z) * size)
		wheel.basis *= Basis(Vector3.RIGHT, PI * 0.5)
		g.fam = "rubber"
		g.vcyl(wheel, s * 0.38, s * 0.4, 0.31, Color(0.116, 0.11, 0.1))
		g.fam = "rust"
		g.vcyl(wheel, s * 0.21, s * 0.22, 0.38, OXIDE)
	g.fam = "rock"
	if _slope(g, base):
		_bale_frame(g, _on_grade(g, base + out * 1.08, out), 5.4 + s * 0.63, base.z > 0.0)


## The scar of a loader bucket follows a broken arc around the hill.
## A worn upper shelf, darker exposed face and loose foot meet the actual
## heightfield. Both edges tuck into it. No change to the driveable mesh.
static func _bench(g, rng: RandomNumberGenerator, center: Vector3, r: float, phase: float) -> void:
	var steps := maxi(12, ceili(TAU * r / 3.4))
	var last: Array = []
	var run := 0
	var length := 0
	var tone := SHALE
	for i in steps + 1:
		var angle := phase + TAU * i / float(steps)
		var out := Vector3(cos(angle), 0, sin(angle))
		if run <= 0:
			length = rng.randi_range(5, 12)
			run = length + rng.randi_range(2, 6)
			tone = IRON.lerp(SHALE, rng.randf()).darkened(rng.randf_range(-0.07, 0.18))
		run -= 1
		var p := center + out * (r + sin(angle * 3.0 + phase) * 1.6 + rng.randf_range(-0.49, 0.49))
		if run >= length or not _slope(g, p) or not _slope(g, p - out * 2.5) or not _slope(g, p + out * 2.2):
			last = []
			continue
		var fade := clampf(float(mini(run, length - 1 - run)) / 2.0, 0.0, 1.0)
		var fracture := 0.5 + 0.5 * sin(angle * 8.7 + phase)
		var crest := _on_ground(g, p, (0.33 + 0.22 * fracture) * fade)
		var bench := [
			_on_ground(g, p - out * 3.41, -0.14), crest,
			_on_ground(g, p + out * 0.32, 0.16 * fade),
			_on_ground(g, p + out * 2.18, 0.15 * fade),
			_on_ground(g, p + out * 3.48, -0.08)]
		if not last.is_empty():
			var mesh = g.geo(p)
			var cut := tone.darkened(rng.randf_range(-0.05, 0.11))
			_sheet(mesh, last[0], last[1], bench[1], bench[0], cut.lerp(DUST, 0.50))
			_sheet(mesh, last[1], last[2], bench[2], bench[1], cut.lightened(0.084))
			_sheet(mesh, last[2], last[3], bench[3], bench[2], cut)
			_sheet(mesh, last[3], last[4], bench[4], bench[3], cut.darkened(0.19))
		last = bench
		if fade < 0.5:
			continue
		if run == 2 or run == 5 or rng.randf() < 0.17:
			var xf := _on_grade(g, p + out * rng.randf_range(0.35, 1.58), out)
			shale(g, xf, Vector3(rng.randf_range(5.6, 9.4), 1.34 + 0.73 * fracture, 4.62), tone, fracture - 0.3)
			grit(g, xf.translated_local(Vector3(1.6, 0, 1.21)), Vector3(4.4, 0.83, 2.79), DUST.darkened(0.22))
		if run == 3 and rng.randf() < 0.52:
			_bale_frame(g, _on_grade(g, p + out * 2.35, out), rng.randf_range(5.2, 7.7), rng.randf() > 0.5)


## WorldGen's road rectangles extend half a road width past both ends.
## Reject intersecting streets including their shoulders, while allowing
## consecutive segments of the same gently bending road to meet.
static func _junctions(roads: Array, a: Vector3, b: Vector3, width: float) -> Array:
	var dir := a.direction_to(b)
	var near := []
	for road in roads:
		var start: Vector3 = road["from"]
		var end: Vector3 = road["to"]
		var length := start.distance_to(end)
		if length < 0.5:
			continue
		var along := (end - start) / length
		var shared := start == a or start == b or end == a or end == b
		if shared and absf(along.dot(dir)) >= 0.94:
			continue
		var half: float = road["width"] * 0.5
		var mid := (start + end) * 0.5
		if mid.distance_to((a + b) * 0.5) > (a.distance_to(b) + length + width) * 0.5 + half * 1.5 + 4.0:
			continue
		near.append({"mid": mid, "along": along, "across": Vector3(-along.z, 0, along.x),
			"span": length * 0.5 + half, "width": half})
	return near


## Project the entire windrow section onto each neighbouring road. Checking
## a single grid cell misses diagonal intersections and short T junctions.
static func _in_junction(near: Array, edge: Vector3, out: Vector3) -> bool:
	for road in near:
		var along: Vector3 = road["along"]
		var across: Vector3 = road["across"]
		var delta: Vector3 = edge + out * 0.77 - road["mid"]
		var x := absf(out.dot(along))
		var z := absf(out.dot(across))
		if absf(delta.dot(along)) <= road["span"] + 1.95 * x + 1.16 * z and absf(delta.dot(across)) <= road["width"] + 1.95 * z + 1.16 * x:
			return true
	return false


## Thin the verge into the straight asphalt margin. Most of the white edge
## remains visible, with occasional shallow drifts of soil breaking it up.
static func _shoulder(g, rng: RandomNumberGenerator, a: Vector3, b: Vector3, width: float, height: float,
		near: Array, strips: PackedVector3Array) -> void:
	var dir := a.direction_to(b)
	var out := Vector3(-dir.z, 0, dir.x)
	var steps := maxi(1, ceili(a.distance_to(b) / 1.13))
	var last: Array = []
	var phase := rng.randf_range(0.0, TAU)
	for i in steps + 1:
		var edge := a.lerp(b, float(i) / steps) + out * (0.5 * width)
		var outside := edge + out * rng.randf_range(1.53, 2.65)
		if _in_junction(near, edge, out) or g.cell(outside.x, outside.z) not in [WorldGen.FREE, WorldGen.ROAD]:
			last = []
			continue
		if absf(g.ground_y(outside)) > 0.04 or g.in_keep(outside, 1.0):
			last = []
			continue
		# The line is 35 cm in from the edge and 15 mm above the
		# asphalt. Vary the buried width, including on short bends.
		var drift := smoothstep(-0.36, 0.92, sin(i * 0.74 + phase) + 0.33 * sin(i * 2.31))
		var rim := edge - out * (0.12 + drift * rng.randf_range(0.68, 0.99))
		var wind := height + rng.randf_range(0.037, 0.058) + 0.027 * drift
		var row := [rim + Vector3.UP * (height - 0.009), edge + Vector3.UP * wind,
			edge + out * 0.47 + Vector3.UP * wind * 0.71, outside - Vector3.UP * 0.016]
		if not last.is_empty():
			# Keep the six triangles' control points. Equipment is resolved
			# later and may run a tyre mark over this exact strip of gravel.
			for point in row:
				strips.append(point)
			for point in last:
				strips.append(point)
			var mat := SHALE.lerp(OXIDE, rng.randf_range(0.10, 0.69))
			var mesh = g.geo(edge)
			_sheet(mesh, row[0], row[1], last[1], last[0], mat)
			_sheet(mesh, row[1], row[2], last[2], last[1], mat.lerp(DUST, 0.56))
			_sheet(mesh, row[2], row[3], last[3], last[2], mat.lerp(DUST, 0.28))
			if rng.randf() < 0.33:
				var site := edge + out * rng.randf_range(0.53, 1.26)
				g.fam = "rock"
				for k in 3:
					var v := site + dir * rng.randf_range(-0.50, 0.50) + out * rng.randf_range(-0.14, 0.36)
					var scale := rng.randf_range(0.38, 0.62) - 0.12 * k
					var seat := _on_ground(g, v, 0.085 * scale)
					var chip := mat.lerp(FLAKE, rng.randf_range(0.04, 0.52))
					grit(g, g.xf(seat, rng.randf_range(0, TAU)), Vector3(scale * 1.21, scale * 0.58, scale), chip)
				g.fam = "dirt"
		last = row


## The shuttle leaves the east side of the pad and turns back toward
## the yard. Treads thin out in the dirt. Grade the outer shoulder with
## loose flakes swept out of the curve. Skip road junctions, reserved
## spawns, steep ground and ramp openings. No bodies or placement rolls.
static func _turnaround(g) -> void:
	var start: Vector3 = g.spawn
	var last := []
	for i in 53:
		var t := float(i) / 52.0
		var offset := Vector3(8, 0, 2).bezier_interpolate(
			Vector3(29, 0, -3), Vector3(26, 0, -28), Vector3(15, 0, -46), t)
		var q := start + offset
		var fade := smoothstep(16.5, 24.0, offset.length()) * smoothstep(0.0, 0.22, 1.0 - t)
		if fade < 0.03 or g.in_keep(q, 1.5):
			last = []
			continue
		var tangent := Vector3(8, 0, 2).bezier_derivative(
			Vector3(29, 0, -3), Vector3(26, 0, -28), Vector3(15, 0, -46), t).normalized()
		var across := Vector3(-tangent.z, 0, tangent.x)
		var base_y: float = g.ground_y(q)
		var safe := true
		for k in [-2.2, -0.9, 0.0, 1.2, 2.57]:
			var edge: Vector3 = q + across * k
			if (g.cell(edge.x, edge.z) not in [WorldGen.FREE, WorldGen.SLOPE] or g.in_keep(edge, 0.38)
					or absf(g.ground_y(edge) - base_y) > 0.39 or TerrainRelief.is_hole(g.info, edge)):
				safe = false
				break
		if not safe:
			last = []
			continue
		var row := []
		var w := 0.29 * fade
		var r := 0.11 * sin(i * 2.41)
		for x in [-1.63 + r, -1.02 - w + 0.5 * r, -1.02 + w + r, 0.96 - w + r,
				0.96 + w + r, 1.66 + r, 2.18 - r]:
			var h := 0.021
			if row.is_empty() or row.size() == 6:
				h = -0.012
			elif row.size() == 5:
				h = 0.059 * fade
			row.append(_on_ground(g, q + across * x, h))
		if not last.is_empty():
			g.fam = "dirt"
			var mesh = g.geo(q)
			var track := SHALE.lerp(IRON, 0.37 + 0.19 * sin(i * 1.42))
			var earth := DUST.lerp(SHALE, 0.37 + r)
			for k in 6:
				var ink: Color = track if k == 1 or k == 3 else earth
				if k == 5:
					ink = OXIDE.lerp(SHALE, fade * 0.71)
				_sheet(mesh, row[k], row[k + 1], last[k + 1], last[k], DUST.lerp(ink, fade))
			if i % 4 != 0 and fade > 0.36:
				g.fam = "rock"
				for j in 3:
					var pos := q + across * (1.96 + 0.19 * j + r) + tangent * sin(j * 3.81 + i) * 0.43
					if g.in_keep(pos, 0.45):
						continue
					var scale := 0.46 - 0.116 * j + r
					grit(g, g.xf(_on_ground(g, pos, 0.015), i + j), Vector3(1.31, 0.42, 0.87) * scale, SHALE.lerp(FLAKE, 0.29 * j))
		last = row


# The steeper side of a hill is marked as a wall on the placement grid.
# Accept that side only where the final grade confirms a steep face.
# This still rejects level pads, props on flat ground, roads and trenches.
static func _exposed(g, p: Vector3) -> bool:
	if TerrainRelief.is_hole(g.info, p):
		return false
	if _slope(g, p):
		return true
	return g.cell(p.x, p.z) == WorldGen.SOLID and g.ground_y(p) > 1.0 and not g.in_keep(p, 3.0) and g._slope_deg(p) > 32.0


# Short tilted exposures cut across the round contour of the heightfield.
# The back, both ends and the foot are buried. Sample every crease so a
# layer cannot bridge over the lip of a trench or hang above a road.
static func _scarp(g, center: Vector3, out: Vector3, width: float, depth: float, rise: float,
		phase: float, metal: bool, summit := Vector3.INF) -> void:
	var side := Vector3.UP.cross(out)
	var rows: Array[PackedVector3Array] = []
	var dip := 0.31 * cos(phase * 2.73)
	var ore := OXIDE if metal else SHALE
	var dry := FLAKE.lerp(DUST, 0.55 + 0.34 * sin(phase * 2.1))
	var bed := SHALE.lerp(IRON, 0.31 + 0.28 * cos(phase))
	var n := clampi(ceili(width * 0.38), 4, 8)
	for i in n + 1:
		var u := i / float(n)
		var slip := sin(phase + 2.44 * i)
		var bend := sin(u * 4.64 + phase)
		var offset := (u - 0.5) * width
		var edge := center + side * offset + out * (offset * dip + depth * (0.23 * bend + 0.094 * slip))
		var face := 0.29 + 0.17 * bend
		var row := PackedVector3Array()
		for advance in [-0.65 * depth, 0.0, face, face + 0.26, (0.851 + 0.04 * bend) * depth]:
			var p: Vector3 = edge + out * advance
			# Keep the whole course on the downhill side of the summit pad.
			# A radial check on corners alone would allow long faces across it.
			if summit.is_finite() and (p - summit).dot(out) <= 2.0:
				return
			if not _exposed(g, p):
				return
			var point := _on_ground(g, p, 0.0)
			if not row.is_empty() and absf(point.y - row[-1].y) > depth * 0.77:
				return
			if i > 0 and absf(point.y - rows[-1][row.size()].y) > width / n * 1.59:
				return
			row.append(point)
		rows.append(row)
	var mesh = g.geo(center)
	for i in n + 1:
		var slip := sin(phase + 2.44 * i)
		var high := rise * (0.79 + 0.21 * slip)
		var profile := [-0.09, high, high * 0.769, high * 0.274, -0.1]
		var row := rows[i]
		for j in row.size():
			row[j].y += profile[j] if i > 0 and i < n else -0.088
		if i > 0:
			var lip := rows[i - 1]
			var ink := dry.lerp(bed, 0.27 + slip * 0.16)
			var tint := [ink.lerp(ore, 0.26), dry, bed.darkened(0.14), ore.lerp(dry, 0.14)]
			for j in 4:
				_sheet(mesh, lip[j], row[j], row[j + 1], lip[j + 1], tint[j])


# A loader has taken bites out of the steep face. Find the exposed
# height in each direction since a road can narrow a hill on one side.
# Short slabs follow the steepest ground, with larger gaps at the toe.
static func _working_face(g, center: Vector3, radius: float, phase: float) -> void:
	var peak: float = g.ground_y(center)
	for k in 12:
		var ray := Vector3.RIGHT.rotated(Vector3.UP, phase + k * TAU / 12.0)
		var cut := peak * (0.59 + 0.11 * sin(k + phase))
		for i in range(8, ceili(radius), 2):
			var p := center + ray * i
			if g.ground_y(p) > cut:
				continue
			if not _exposed(g, p) or g._slope_deg(p) < 31.0:
				break
			var out := _on_grade(g, p, ray).basis.y.slide(Vector3.UP).normalized()
			if out.dot(ray) < 0.47:
				break
			var side := Vector3.UP.cross(out)
			for j in range(-1, 2):
				var angle := k * 1.76 + j * 2.77
				var base := p + out * (j * 3.27) + side * (2.18 * sin(angle))
				var axis := out.rotated(Vector3.UP, 0.207 * sin(phase + j))
				var width := 9.46 + 2.72 * cos(angle)
				var rise := 1.027 + 0.36 * cos(k + j * 4.13)
				_scarp(g, base, axis, width, 2.48 + 0.45 * sin(k), rise, phase + angle, true, center)
			break


# At this bend the knoll can be almost equidistant from two spans.
# The worn side faces Rust Bridge unless another crossing is much closer.
static func overlook(g, center: Vector3) -> Dictionary:
	var nearest := INF
	var crossing := {}
	for bridge in g.info.get("bridges", []):
		var dist := center.distance_squared_to(bridge["pos"])
		if bridge.get("name", "") == "Rust Bridge":
			dist *= 0.79
		if dist < nearest:
			nearest = dist
			crossing = bridge
	return crossing


# Follow the crossing out to dry land, clear of the channel and either
# landing. Grade the exposed beds down one side of the bank.
static func _bank(g, center: Vector3) -> void:
	var crossing := overlook(g, center)
	if not crossing.has_all(["dir", "length"]):
		return
	var pos: Vector3 = crossing["pos"]
	var heading: Vector3 = crossing["dir"]
	if heading.dot(pos - center) < 0.0:
		heading = -heading
	var side := Vector3.UP.cross(heading)
	if side.dot(pos - center) > 0.0:
		side = -side
	var shore := pos + heading * float(crossing["length"]) * 0.5
	for i in 7:
		var edge := shore + side * (17.5 + 11.6 * i)
		for step in range(3, 44, 2):
			var p := edge + heading * step
			if not _slope(g, p) or g.ground_y(p) < 2.14 or g.ground_y(p) > 5.1:
				continue
			var downhill := _on_grade(g, p, heading).basis.y.slide(Vector3.UP)
			if downhill.dot(heading) > -0.042:
				continue
			var out := downhill.normalized()
			for j in 2:
				var location := p - out * j * 4.38 + side * 2.86 * sin(i * 2.43 + j)
				var span := 13.7 + 2.8 * cos(i * 1.37)
				_scarp(g, location, out, span, 3.48, 0.81 + 0.21 * cos(i + j), i + 0.29 * j, false)
			break


# Distinct groups of upper and lower breaks rather than concentric rings.
# Keep the summit pad and its approaches clear of the higher exposures.
static func _outcrops(g, center: Vector3, radius: float, yard: bool) -> void:
	if radius < 26.0 or g.ground_y(center) < 5.0:
		return
	var phase := center.x * 0.183 + center.z * 0.147
	var scale := clampf(radius / 49.0, 0.67, 1.28)
	if yard:
		_working_face(g, center, radius, phase)
	var count := 9 if yard else 5
	for k in count:
		var seed_angle := phase + k * 2.39996
		var out := Vector3.RIGHT.rotated(Vector3.UP, seed_angle)
		var slip := sin(seed_angle * 3.347)
		var across := Vector3.UP.cross(out)
		var distance := maxf(8.9, radius * (0.204 + 0.07 * slip))
		for layer in (3 if yard else 2):
			var p := center + out * (distance + layer * 0.191 * radius)
			p += across * (layer * scale * 5.64 * cos(phase + k))
			var axis := out.rotated(Vector3.UP, 0.36 * sin(k + 1.46 * layer))
			var width := (12.3 + 3.48 * cos(seed_angle) + layer * 4.39) * scale
			var depth := (4.1 + 0.51 * slip + 0.89 * layer) * scale
			var height := (1.06 + 0.28 * cos(k * 2.38 + layer)) * (1.09 if yard else 0.69)
			_scarp(g, p, axis, width, depth, height, seed_angle + 1.37 * layer, yard, center)


# Lower knolls are part of the rolling yard, independent of the named
# hills. Find their working faces from the real crane pads in this layout.
static func _yard_edges(g, pivot: Vector3) -> void:
	var used := PackedVector3Array()
	for i in 16:
		var dir := Vector3.LEFT.rotated(Vector3.UP, i * TAU / 16)
		for distance in range(12, 65, 3):
			var p := pivot + dir * distance
			if not _slope(g, p) or g.ground_y(p) < 1.26 or g.ground_y(p) > 6.04:
				continue
			var downhill := _on_grade(g, p, dir).basis.y.slide(Vector3.UP)
			if downhill.dot(dir) > -0.116 or downhill.length() > 0.39:
				continue
			var nearby := false
			for q in used:
				if q.distance_squared_to(p) < 14.1 * 14.1:
					nearby = true
					break
			if nearby:
				break
			used.append(p)
			var out := downhill.normalized()
			var side := Vector3.UP.cross(out)
			for k in 3:
				var edge := p - out * (k * 4.93) + side * (5.6 * sin(i * 1.493 + k))
				_scarp(g, edge, out, 14.2 + k * 2.87, 4.83, 0.751 + k * 0.36, i + k * 1.72, true)
			if g.ground_y(p) < 2.68:
				_bale_frame(g, _on_grade(g, p - out * 3.38, out), 6.47, i % 2 == 0)
			break
		if used.size() == 6:
			break


static func yards(g) -> void:
	_turnaround(g)
	var rng := RandomNumberGenerator.new()
	g.fam = "rock"
	for hill in g.info.get("hills", []):
		var center: Vector3 = hill["pos"]
		var radius: float = hill["radius"]
		var yard := _in_yard(g, center, radius * 0.84)
		_outcrops(g, center, radius, yard)
		if hill.get("name", "") == "Dead Man's Knoll":
			_bank(g, center)
		if not yard:
			continue
		rng.seed = hash(center)
		for fraction in [0.22, 0.42, 0.61, 0.79]:
			_bench(g, rng, center, radius * fraction, rng.randf_range(0, TAU))
		_ore_seams(g, center, radius)
	for district in g.districts:
		if district["style"] == "scrapheap":
			rng.seed = hash(district["rect"])
			_loading_cuts(g, rng, district["rect"])
	g.fam = "dirt"
	var index := 0
	var strips := PackedVector3Array()
	for road in g.info["roads"]:
		var a: Vector3 = road["from"]
		var b: Vector3 = road["to"]
		if a.distance_squared_to(b) < 0.25:
			continue
		# Same top surface offsets as WorldGen._add_road().
		var top := 0.045 + float(index % 6) * 0.004
		index += 1
		if not _in_yard(g, (a + b) * 0.5, 2.0):
			continue
		rng.seed = hash(a)
		var near := _junctions(g.info["roads"], a, b, road["width"])
		_shoulder(g, rng, a, b, road["width"], top, near, strips)
		_shoulder(g, rng, b, a, road["width"], top, near, strips)
	if not strips.is_empty():
		g.root.set_meta("yard_windrows", strips)


## Folded panels, crimped car shells and bundles of strapped plate in the
## original compacted heaps. Keep the aggregate collision and pile profile.
static func bale(g, t: Transform3D, size: Vector3, tint: Color, variant: int, exposed: bool) -> void:
	var tone := tint.lerp(IRON if variant % 2 == 0 else OXIDE, 0.72).darkened(0.09)
	g.fam = "corrugated" if variant % 3 == 1 else "rust"
	g.geo(t.origin).box(t, size, tone, true)
	if exposed:
		g.fam = "rust"
		var metal = g.geo(t.origin)
		if variant % 3 == 0:
			# Broken chassis members with a pinched roof.
			var roof := t.translated_local(Vector3(-0.09, 0.51, 0.04) * size)
			roof.basis *= Basis.from_euler(Vector3(-0.08, -0.13, 0.07))
			metal.box(roof, size * Vector3(0.70, 0.16, 0.81), IRON, true)
			for side in [-0.493, 0.493]:
				var rail := t.translated_local(Vector3(0, 0.27, side) * size)
				metal.box(rail, size * Vector3(1.07, 0.13, 0.11), tone.lightened(0.08), true)
		elif variant % 3 == 1:
			for x in [-0.29, 0.34]:
				metal.box(t.translated_local(Vector3(x * size.x, 0, 0)), Vector3(0.13, size.y + 0.07, size.z + 0.09), IRON, true)
		else:
			metal.box(t, size * Vector3(1.04, 0.18, 1.06), OXIDE.darkened(0.25), true)
	g.fam = "rust"


## Segmented salvage retaining wall below each walkable shelf. Its ribs
## stay on the wall side of the gap between the terrace and the ramp.
static func facing(g, t: Transform3D, size: Vector3, col: Color, panel: int) -> void:
	g.fam = "corrugated" if panel % 3 else "rust"
	var metal = g.geo(t.origin)
	metal.box(t, size, col.lerp(IRON if panel % 3 else OXIDE, 0.47))
	g.fam = "rust"
	metal = g.geo(t.origin)
	metal.box(t.translated_local(Vector3(-1.79, 0, -0.07)), Vector3(0.24, 3.55, 0.18), IRON)
	metal.box(t.translated_local(Vector3(0, 1.59, -0.08)), Vector3(3.97, 0.22, 0.19), OXIDE)
	var y := size.y * (0.19 if panel % 4 == 0 else -0.37)
	metal.box(t.translated_local(Vector3(0, y, -0.063)), Vector3(3.72, 0.15, 0.12), IRON)
	if panel % 3 == 1:
		var patch := t.translated_local(Vector3(0.51, 0.25, -0.08))
		patch.basis *= Basis(Vector3.BACK, 0.11)
		metal.box(patch, Vector3(1.66, 0.88, 0.075), OXIDE)
	g.fam = "steel"


static func mast(g, p: Vector3) -> void:
	# A cantilevered aerial frame above head height. The old ground stays
	# and solid 2 m shelf blocked the sightline from every ridge pad.
	g.fam = "rust"
	var mesh = g.geo(p)
	for side in [-1.0, 1.0]:
		for axis in [0.0, PI * 0.5]:
			var base := Vector3(side * 1.16, 2.97, 0).rotated(Vector3.UP, axis)
			var leg := Vector3(side * 0.66, 4.86, 0).rotated(Vector3.UP, axis)
			mesh.box(g.xf(p + base, axis), Vector3(0.16, 0.17, 2.48), IRON, true)
			mesh.box(g.xf(p + leg, axis, 0, 0.26 * side), Vector3(0.17, 3.96, 0.17), OXIDE, true)
		mesh.box(g.xf(p + Vector3(side * 1.32, 8.56, 0)), Vector3(0.13, 1.4, 0.13), IRON, true)
	for y in [4.4, 5.9]:
		var w: float = 2.48 - 0.51 * (y - 2.97)
		mesh.box(g.xf(p + Vector3(0, y, 0)), Vector3(w, 0.16, w), IRON, true)
	mesh.box(g.xf(p + Vector3(0, 8.1, 0)), Vector3(2.84, 0.15, 0.19), IRON, true)
	mesh.box(g.xf(p + Vector3(0, 8.9, -0.6), 0, 0.18), Vector3(0.2, 0.21, 1.48), OXIDE, true)


## Thick, overlapping beds emerge beyond the old perimeter wall. Long
## oblique fractures break the vertical pattern of the underlying boxes.
static func ledges(g, toe: Vector3, inward: Vector3, height: float, col: Color) -> void:
	var x := Vector3.UP.cross(inward)
	var lean := sin((toe.x + toe.z) * 0.41)
	var band := cos(toe.x * 0.29 - toe.z * 0.143)
	var width := 0.81 + 0.22 * band
	var basis := Basis(x, Vector3.UP, inward) * Basis.from_euler(Vector3(-0.16, 0.092 * lean, 0.23 * lean))
	var low := toe - inward * 0.86 + Vector3.UP * (height * (0.14 + 0.05 * lean))
	shale(g, Transform3D(basis, low), Vector3(14.5 * width, height * 0.77, 5.01), col.lerp(IRON, 0.39), lean * 0.47)
	var middle := low - x * (1.81 * lean) - inward * 0.22 + Vector3.UP * (height * (0.22 + 0.11 * band))
	shale(g, Transform3D(basis, middle), Vector3(12.4 * width, height * 0.38, 5.14), col.lerp(OXIDE, 0.37), 0.57 * band)
	var seam := middle - x * 0.53 + Vector3.UP * (height * 0.12)
	if band > -0.49:
		shale(g, Transform3D(basis, seam), Vector3(10.7 * width, 0.86, 4.96), col.lerp(DUST, 0.64), lean)
		if _in_yard(g, toe, 41.0):
			_shale_fall(g, Transform3D(basis, seam), 10.7 * width, inward, col)
	var brow := middle + x * 2.87 - inward * 0.6 + Vector3.UP * (height * 0.2)
	shale(g, Transform3D(basis, brow), Vector3(10.75 * width, height * 0.72, 4.9), col.lerp(SHALE, 0.71), 0.63 * lean)


## Stepped splinters under the thin, projecting shale in the crane yard.
## The two ends turn back into the cut. Only flat chips reach the floor.
static func _shale_fall(g, ledge: Transform3D, width: float, inward: Vector3, col: Color) -> void:
	var side := Vector3.UP.cross(inward)
	var wall = g.geo(ledge.origin)
	var last := []
	var steps := ceili(width * 1.31)
	for i in steps + 1:
		var u := float(i) / steps
		# Front edge of the same broken plate emitted by shale().
		var rim := ledge * Vector3(lerpf(-0.36, 0.51, u) * width, -0.31, lerpf(0.52, 0.34, u) * 4.96)
		var r := sin(rim.x * 1.7 + rim.z * 1.33)
		var t := cos(3.49 * i + ledge.origin.y)
		var base := Vector3(rim.x, 0, rim.z) - inward * (3.1 * pow(absf(u * 2.0 - 1.0), 6))
		var slab := base + side * (0.23 * r) + Vector3.UP * (rim.y * (0.39 + 0.15 * t))
		var row := [base + inward * (1.46 + r * 0.58) - Vector3.UP * 0.14,
			base + inward * (0.68 + t * 0.21) + Vector3.UP * 0.14,
			slab + inward * (0.52 + 0.43 * r),
			slab + inward * (0.17 + 0.39 * r) + Vector3.UP * 0.24,
			base + inward * (0.13 + t * 0.48) + Vector3.UP * (rim.y * (0.76 + 0.11 * t)),
			base - inward * 0.35 + Vector3.UP * rim.y]
		if i > 0:
			var stone := col.lerp(SHALE, 0.39 + 0.31 * t)
			var tones := [DUST, stone, stone.lightened(0.12), stone.darkened(0.15), stone.darkened(0.26)]
			for j in tones.size():
				_sheet(wall, last[j], last[j + 1], row[j + 1], row[j], tones[j])
		if i % 4 == 2:
			var q := base + inward * (1.42 + 0.38 * r)
			var plate := Transform3D(Basis(side, Vector3.UP, inward) * Basis(Vector3.UP, 0.61 * r), q)
			shale(g, plate, Vector3(3.23 + r, 0.31, 2.1), col.lerp(DUST, 0.41), t)
		last = row


## Retain the full heightfield cut and its clean central corridor. The
## cladding retreats toward the rim with each fractured layer of rock.
static func gulch(g, wall: Vector3, out: Vector3, bottom: float, top: float, width: float, col: Color) -> void:
	var x := Vector3.UP.cross(-out)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(wall)
	var face := Basis(x, Vector3.UP, -out)
	var height := top - bottom
	var floor_pos := wall + Vector3.UP * bottom
	# Split the face into uneven beds and dip each fault into the bank.
	# The major spurs span more than one bed, breaking the horizontal seams.
	var n := clampi(ceili(height / rng.randf_range(4.6, 9.5)), 2, 5)
	var dip := rng.randf_range(-0.23, 0.23)
	var previous := 0.0
	for i in n:
		var end := 1.0 if i == n - 1 else (i + rng.randf_range(0.67, 1.34)) / n
		var thick := (end - previous) * height
		var f := lerpf(previous, end, 0.44)
		previous = end
		var tilt := rng.randf_range(-0.34, -0.12)
		var roll := dip + rng.randf_range(-0.14, 0.14)
		var basis := face * Basis.from_euler(Vector3(tilt, rng.randf_range(-0.20, 0.20), roll))
		var m := floor_pos + x * rng.randf_range(-2.15, 2.15) + out * (f * 3.18 - 0.6) + Vector3.UP * (f * height)
		var tone := col.darkened(0.20 * (1.0 - f)).lerp(OXIDE, rng.randf_range(0.04, 0.35))
		var size := Vector3(width * rng.randf_range(1.23, 1.85), thick * 1.90, rng.randf_range(3.18, 4.17))
		shale(g, Transform3D(basis, m), size, tone, rng.randf_range(-1.0, 1.0))
		if rng.randf() < 0.47:
			var ledge := m + x * rng.randf_range(-1.34, 1.34) + Vector3.UP * (thick * rng.randf_range(-0.13, 0.24))
			var lip := Vector3(width * rng.randf_range(0.64, 1.25), thick * rng.randf_range(0.4, 0.73), 4.64)
			shale(g, Transform3D(basis, ledge), lip, tone.lightened(0.08), rng.randf_range(-0.8, 0.8))
	if rng.randf() < 0.65:
		var spur := floor_pos + x * rng.randf_range(-3.68, 3.68) + Vector3.UP * (height * 0.31)
		var tilted := face * Basis.from_euler(Vector3(-0.17, rng.randf_range(-0.28, 0.28), -1.26 * dip))
		var size := Vector3(rng.randf_range(3.15, 6.81), height * 1.12, 4.07)
		shale(g, Transform3D(tilted, spur), size, col.lerp(SHALE, 0.44), rng.randf_range(-0.9, 0.9))
	# Scatter a low apron, graded down to coarse gravel. True ground height
	# here is the canyon floor rather than the height of its rim.
	for k in 5:
		var q := wall + x * (float(k) - 2.0) * 1.36 - out * (2.29 + sin(wall.x * 0.72 + k))
		var r := 1.09 + 0.79 * sin(wall.z + k * 2.13)
		var at := _on_ground(g, q, 0.0)
		grit(g, g.xf(at, dip + k), Vector3(1.46 * r, r * 0.74, r), SHALE.lerp(col, 0.46))


## Partial faces of pressed scrap exposed where a loader has cut into a
## hill above a yard. Each row follows the actual heightfield. Work only
## on intact rising ground, outside flat pads, traffic and the summit.
static func _ore_seams(g, center: Vector3, radius: float) -> void:
	if g.map_id != "rustfield" or radius < 29.0:
		return
	var nearest := INF
	var toward := Vector3.ZERO
	for district in g.districts:
		if district["style"] != "scrapheap":
			continue
		var p: Vector3 = district["center"]
		var delta := Vector3(p.x - center.x, 0, p.z - center.z)
		if delta.length_squared() < nearest:
			toward = delta.normalized()
			nearest = delta.length_squared()
	if toward.is_zero_approx() or not _in_yard(g, center, radius * 0.84):
		return
	var old: String = g.fam
	g.fam = "rock"
	# Narrow bands of oxide at the top, darker compressed fines downhill.
	# The gaps and short staggered courses avoid rings around the ridge.
	var phase := fposmod(center.x * 0.47 + center.z * 0.22, TAU)
	for i in 9:
		var row := floori(i / 3.0)
		var a := (i % 3 - 1) * 0.771 + 0.24 * cos(phase + i * 1.119)
		var face := toward.rotated(Vector3.UP, a)
		var scatter := sin(1.83 * i + phase)
		var mid := center + face * (radius * (0.243 + 0.192 * row + 0.054 * scatter))
		var side := Vector3.UP.cross(face).rotated(Vector3.UP, 0.284 * scatter)
		var n := 4 + (i * 5 % 4)
		var span := minf(3.68, radius * (0.047 + 0.007 * row))
		var length := 3.87 + 0.66 * scatter
		for j in n:
			if (i + j * 5) % 13 == 4:
				continue
			var p := mid + side * span * (j - (n - 1.0) * 0.5)
			var slip := sin(i * 0.712 + j * 2.041 + phase)
			p += face * (0.61 * slip)
			_pressed(g, p, side, face, span - 0.12, length + 0.61 * slip, i + 3 * j)
	g.fam = old


# Anchor both lips at each sample. A small stepped fold sheds a dark
# shadow down the exposed side. Crossing a cut or reservation cancels
# this entire fragment, including the folded edge.
static func _pressed(g, p: Vector3, side: Vector3, out: Vector3, width: float, depth: float, v: int) -> void:
	var top := PackedVector3Array()
	var foot := PackedVector3Array()
	for i in 4:
		var edge := p + side * width * (i / 3.0 - 0.5)
		for j in 5:
			var u := (j - 2.0) * 0.25
			var sample := edge + out * (depth * u + 0.236 * sin(i * 4.33 + v) + u * 0.47 * cos(v * 2.21))
			if not _slope(g, sample) or TerrainRelief.is_hole(g.info, sample):
				return
			var point := _on_ground(g, sample, 0)
			if j > 0 and absf(foot[-1].y + 0.135 - point.y) > 1.14:
				return
			foot.append(point - Vector3.UP * 0.135)
			var raised := 0.254 + 0.128 * sin(i * 0.817 + v) + 0.073 * cos(i + j * 0.781)
			top.append(point + Vector3.UP * (-0.077 if j == 0 else raised))
	# X is across the cut and Z runs downhill. Draw all faces clockwise.
	var m = g.geo(p)
	var shade := IRON.lerp(OXIDE, 0.34 + 0.27 * sin(v * 3.44))
	for i in 3:
		var k := i * 5
		for j in 4:
			var n := k + j
			var tint := shade.lerp(FLAKE if v % 3 == 2 else DUST, 0.46 if j == 3 else 0.14)
			if j == 2 and v % 4 == 1:
				tint = OXIDE
			_sheet(m, top[n], top[n + 5], top[n + 6], top[n + 1], tint)
			if i == 0:
				_sheet(m, top[n], top[n + 1], foot[n + 1], foot[n], shade)
			elif i == 2:
				_sheet(m, top[n + 5], foot[n + 5], foot[n + 6], top[n + 6], shade.darkened(0.17))
		var a := k + 4
		if v % 3 == 1:
			_sheet(m, top[a], top[a + 5], foot[a + 5], foot[a], shade.darkened(0.29))
		else:
			# Different depths of compacted ballast and sheared metal.
			var seam := top[a].lerp(foot[a], 0.28 + 0.115 * sin(i + v))
			var end := top[a + 5].lerp(foot[a + 5], 0.28 + 0.115 * sin(i + 1 + v))
			_sheet(m, top[a], top[a + 5], end, seam, OXIDE if v % 2 else FLAKE)
			_sheet(m, seam, end, foot[a + 5], foot[a], shade.darkened(0.36))


static func crane(g, pivot: Vector3, hook: Vector3, height: float, hoist: float) -> void:
	var previous: String = g.fam
	g.fam = "rock"
	_yard_edges(g, pivot)
	preload("res://scripts/deploy/rustfield_crane.gd").dress(g, pivot, hook, height, hoist)
	g.fam = previous
