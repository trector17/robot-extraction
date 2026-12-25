extends RefCounted
## Opaque, broken edges rather than rectangular decals. The origin is the
## surveyed floor of a level site. Heights here are metres above that floor.
const SAND := Color("a68258")
const SLAG := Color("453831")


static func box(g, p: Vector3, size: Vector3, color: Color, yaw := 0.0) -> void:
	g.box(Transform3D(Basis(Vector3.UP, yaw), p), size, color, true)


static func pipe(g, a: Vector3, b: Vector3, r: float, color: Color, n := 8) -> void:
	var basis := Basis(Quaternion(Vector3.UP, a.direction_to(b)))
	g.cyl(Transform3D(basis, (a + b) * 0.5), r, r, a.distance_to(b), color, n)


static func _top(g, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var n := (c - a).cross(b - a)
	if n.y > 0.0:
		g._tri(a, b, c, n.normalized(), color)
	elif n.y < 0.0:
		g._tri(a, c, b, -n.normalized(), color)


# An elliptical fan with a ragged dry fringe. No thin vertical walls, shine,
# projected textures, lights or per-pixel transparency on the ground.
static func stain(g, p: Vector3, radii: Vector2, c: Color, edge: Color, phase: float) -> void:
	var last := Vector3.ZERO
	var last_edge := Vector3.ZERO
	for i in 15:
		var angle := TAU * (i % 14) / 14.0
		var d := Vector3(cos(angle) * radii.x, 0, sin(angle) * radii.y)
		var spread := 0.823 + 0.115 * cos(angle * 5 + phase) + 0.062 * sin(angle * 3 + phase)
		var ring := p + d * spread
		var core := p + d * (0.52 + 0.089 * sin(angle * 3 + phase))
		if i > 0:
			# Interpolate at shared vertices. A solid rim or per-face colour
			# reads as a new stencil rather than an old water edge.
			var tint := c.lerp(edge, 0.29)
			var rim := edge.lerp(c, 0.033 * (i % 5))
			var prev := edge.lerp(c, 0.033 * ((i - 1) % 5))
			g._tri(p, last, core, Vector3.UP, c)
			g.c[-2] = tint
			g.c[-1] = tint
			g._tri(last, last_edge, ring, Vector3.UP, tint)
			g.c[-2] = prev
			g.c[-1] = rim
			g._tri(last, ring, core, Vector3.UP, tint)
			g.c[-2] = rim
		last = core
		last_edge = ring


# A shallow wash with scalloped margins and a few dry islands. The long
# axis is local Z. No sharp tips or parallel bands of high-contrast paint.
static func runoff(g, p: Vector3, size: Vector2, bed: Color, dry: Color, phase: float) -> void:
	stain(g, p, size, bed, dry, phase)
	for i in 6:
		var angle := i * 2.39996 + phase
		var side := Vector3(size.x * cos(angle), 0, size.y * sin(angle))
		var offset := side * (0.834 + 0.126 * sin(i * 4.71)) + Vector3.UP * (0.0009 + 0.0005 * i)
		var scale := 0.154 + 0.078 * cos(i * 4.11)
		stain(g, p + offset, size * scale, bed.lerp(dry, 0.244 + i * 0.086), dry, angle)


# A curved strip, with broken abrasion, paired tread lugs and an irregular
# polished centre. The first tangent comes from the pose of the actual axle.
static func trail(g, a: Vector3, b: Vector3, c: Vector3, d: Vector3, width: float,
		color: Color, rim: Color, lugs := false, divisions := 16) -> void:
	var previous := PackedVector3Array()
	for i in divisions + 1:
		var u := float(i) / divisions
		var p := a.bezier_interpolate(b, c, d, u)
		var dir := a.bezier_derivative(b, c, d, u)
		dir.y = 0.0
		dir = dir.normalized()
		var across := Vector3.UP.cross(dir)
		var fade := 1.0 - smoothstep(0.61, 1.08, u)
		var r := width * (0.29 + 0.71 * fade) * (0.433 + 0.067 * sin(i * 3.73 + d.x))
		var mark := color.lerp(rim, (1.0 - fade) * 0.86 + 0.11 * absf(sin(i * 3.21)))
		var row := PackedVector3Array([p - across * r * (1.2 + 0.28 * sin(i * 2.105)),
			p - across * r * 0.7, p + across * r * 0.7, p + across * r * (1.29 + 0.249 * cos(i * 2.59))])
		if i:
			for k in 3:
				var ink := mark if k == 1 else rim.lerp(mark, 0.27)
				_top(g, previous[k], previous[k + 1], row[k + 1], ink)
				_top(g, previous[k], row[k + 1], row[k], ink)
			if lugs and fade > 0.36 and i % 7 != 3:
				var crown := p + Vector3.UP * 0.002
				for side in [-1.0, 1.0]:
					var off: Vector3 = across * (side * r * 0.96) - dir * 0.057
					var lug := mark.darkened(0.22 + 0.07 * (i % 3))
					_top(g, crown, crown + off, crown + off + dir * 0.058, lug)
					_top(g, crown, crown + off + dir * 0.058, crown + dir * 0.044, lug)
		previous = row


# Five chipped faces per loose fragment. Anchor the skirt in the floor.
static func chip(g, p: Vector3, size: Vector3, color: Color, yaw: float) -> void:
	var x := Vector3.RIGHT.rotated(Vector3.UP, yaw) * size.x
	var z := Vector3.BACK.rotated(Vector3.UP, yaw) * size.z
	var a := p - 0.49 * x - 0.25 * z
	var b := p - 0.24 * x + 0.53 * z
	var c := p + 0.41 * x + 0.33 * z
	var d := p + 0.53 * x - 0.39 * z
	var e := p - 0.16 * x - 0.51 * z
	var top := p + 0.19 * x - 0.04 * z + Vector3.UP * size.y
	_top(g, top, a, b, color)
	_top(g, top, b, c, color.darkened(0.14))
	_top(g, top, c, d, color.lightened(0.061))
	_top(g, top, d, e, color.darkened(0.28))
	_top(g, top, e, a, color)


# A pressed fragment with a sheared edge and a partially buried tip.
# The ridge is off centre, unlike a conical stone.
static func flake(g, p: Vector3, size: Vector3, color: Color, yaw: float) -> void:
	var x := Vector3.RIGHT.rotated(Vector3.UP, yaw) * size.x
	var z := Vector3.BACK.rotated(Vector3.UP, yaw) * size.z
	var a := p - 0.53 * x - 0.38 * z
	var b := p - 0.31 * x + 0.54 * z
	var c := p + 0.46 * x + 0.29 * z
	var d := p + 0.52 * x - 0.48 * z
	var l := p - 0.36 * x - 0.074 * z + Vector3.UP * size.y
	var r := p + 0.302 * x - 0.169 * z + Vector3.UP * (size.y * 0.54)
	_top(g, a, b, l, color.darkened(0.24))
	_top(g, b, c, l, color)
	_top(g, c, r, l, color.lightened(0.044))
	_top(g, c, d, r, color.darkened(0.1))
	_top(g, d, a, l, color.darkened(0.19))
	_top(g, d, l, r, color.darkened(0.14))


# Crumpled, rust-pitted sheet. Folded ends change height independently and
# the underside is dark to keep the profile legible against a bright yard.
static func bent(g, pose: Transform3D, width: float, length: float, col: Color, bend: int) -> void:
	var last := PackedVector3Array()
	for i in 5:
		var x := (i - 2.0) * 0.25 * width
		var h := 0.061 * sin(i * 3.61 + bend) + 0.19 * pow(absf(i - 2.0) * 0.5, 3)
		var row := PackedVector3Array([pose * Vector3(x, h, -length * (0.457 + 0.064 * sin(i + bend))),
			pose * Vector3(x, h + 0.038, length * 0.05),
			pose * Vector3(x, h + 0.07 * cos(bend + i * 1.74), length * (0.414 + 0.079 * cos(5.12 * i + bend)))])
		if i:
			for k in 2:
				var tone := col.lerp(SLAG, 0.095 * ((i + k + bend) % 4))
				var a := last[k]
				var b := row[k]
				var c := row[k + 1]
				var d := last[k + 1]
				_top(g, a, b, c, tone)
				_top(g, a, c, d, tone)
				# The physical fold has a dark underside and a rolled front lip.
				g._tri(a, c, b, (b - a).cross(c - a).normalized(), SLAG)
				g._tri(a, d, c, (c - a).cross(d - a).normalized(), SLAG)
				if k == 1:
					var lip := Vector3.DOWN * 0.057
					g._tri(d, c, c + lip, pose.basis.z, SAND.darkened(0.15))
					g._tri(d, c + lip, d + lip, pose.basis.z, SAND.darkened(0.23))
		last = row


# RustfieldSpoil stores row/last in the order drawn. Work in the local
# apron and test only a few nearby strips. No physics or mesh readback.
static func follow_verge(g, start: int, frame: Transform3D, strips: PackedVector3Array) -> void:
	if strips.is_empty():
		return
	var inv := frame.affine_inverse()
	var center := frame * Vector3(0, 0, 4.54)
	var triangles := PackedVector3Array()
	for i in range(0, strips.size(), 8):
		if strips[i].distance_squared_to(center) > 64.0:
			continue
		for j in 3:
			var a := inv * strips[i + j]
			var b := inv * strips[i + j + 1]
			var c := inv * strips[i + j + 5]
			var d := inv * strips[i + j + 4]
			triangles.append_array(PackedVector3Array([a, b, c, a, c, d]))
	if triangles.is_empty():
		return
	var samples := {}
	for i in range(start, g.v.size()):
		var p: Vector3 = g.v[i]
		if p.z < 2.36:
			continue
		var key := Vector2(p.x, p.z)
		if not samples.has(key):
			var height := 0.0
			for j in range(0, triangles.size(), 3):
				var hit = Geometry3D.ray_intersects_triangle(Vector3(p.x, 1, p.z), Vector3.DOWN,
					triangles[j], triangles[j + 1], triangles[j + 2])
				if hit != null:
					height = maxf(height, hit.y)
			samples[key] = height
		g.v[i] = p + Vector3.UP * float(samples[key])


# Rubber pressed into a concrete pad. Interpolate the colour across the
# strip, using that pad's own finish at both edges. No raised tread lugs.
static func scrub(g, a: Vector3, b: Vector3, c: Vector3, d: Vector3, width: float,
		color: Color, floor_color: Color, divisions: int) -> void:
	var last := PackedVector3Array()
	var last_ink := PackedColorArray()
	for i in divisions + 1:
		var grain := sin(i * 4.137 + d.x * 2.618) * cos(i * 1.322 - d.z)
		var t := (i + (0.196 * grain if i > 0 and i < divisions else 0.0)) / divisions
		var p := a.bezier_interpolate(b, c, d, t)
		var across := Vector3.UP.cross(a.bezier_derivative(b, c, d, t)).normalized()
		var fade := 1.0 - smoothstep(0.506, 1.0, t)
		var r := width * (0.514 + 0.051 * grain) * (0.08 + 0.92 * sqrt(fade))
		var drag := sin(p.x * 19.156 + p.z * 7.163)
		var row := PackedVector3Array([p - across * r * (1.22 + 0.138 * drag),
			p - across * r * (0.545 + 0.061 * drag), p + across * r * 0.112 * grain,
			p + across * r * (0.517 - 0.074 * drag), p + across * r * (1.214 - 0.112 * drag)])
		var pressure := (0.781 + 0.204 * grain) * fade
		var ink := PackedColorArray([floor_color,
			floor_color.lerp(color, pressure * (0.719 + 0.22 * drag)),
			floor_color.lerp(color, pressure),
			floor_color.lerp(color, pressure * (0.697 - 0.23 * drag)), floor_color])
		if i:
			for j in 4:
				if (j == 0 and grain < -0.71) or (j == 3 and grain > 0.67):
					continue # breaks expose the slab at the narrow outer edge
				g._tri(last[j], last[j + 1], row[j + 1], Vector3.UP, last_ink[j])
				g.c[-2] = last_ink[j + 1]
				g.c[-1] = ink[j + 1]
				g._tri(last[j], row[j + 1], row[j], Vector3.UP, last_ink[j])
				g.c[-2] = ink[j + 1]
				g.c[-1] = ink[j]
		last = row
		last_ink = ink
