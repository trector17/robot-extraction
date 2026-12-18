class_name MeshKit
extends RefCounted
## Procedural mesh shapes that read better than raw primitives: chamfered
## boxes (edges catch the light), tapered wedges and tread links. Meshes are
## cached by size, so a hundred bots with the same chassis share one mesh.

static var _cache := {}


## Box with chamfered edges. `bevel` is the chamfer width in metres; it is
## clamped to a third of the smallest side so thin plates stay valid.
static func bevel_box(size: Vector3, bevel: float = -1.0) -> ArrayMesh:
	var s := size.abs()
	if bevel < 0.0:
		bevel = minf(minf(s.x, s.y), s.z) * 0.14
	bevel = clampf(bevel, 0.0, minf(minf(s.x, s.y), s.z) * 0.33)
	var key := "bb%.3f_%.3f_%.3f_%.3f" % [s.x, s.y, s.z, bevel]
	if _cache.has(key):
		return _cache[key]
	var h := s * 0.5
	var b := bevel
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Corner points: for each corner, one point on each of the 3 faces.
	var px := func(sx: float, sy: float, sz: float) -> Vector3: return Vector3(sx * h.x, sy * (h.y - b), sz * (h.z - b))
	var py := func(sx: float, sy: float, sz: float) -> Vector3: return Vector3(sx * (h.x - b), sy * h.y, sz * (h.z - b))
	var pz := func(sx: float, sy: float, sz: float) -> Vector3: return Vector3(sx * (h.x - b), sy * (h.y - b), sz * h.z)
	for sgn in [-1.0, 1.0]:
		# Main faces.
		_quad(st, px.call(sgn, -1, -1), px.call(sgn, 1, -1), px.call(sgn, 1, 1), px.call(sgn, -1, 1), Vector3(sgn, 0, 0))
		_quad(st, py.call(-1, sgn, -1), py.call(1, sgn, -1), py.call(1, sgn, 1), py.call(-1, sgn, 1), Vector3(0, sgn, 0))
		_quad(st, pz.call(-1, -1, sgn), pz.call(1, -1, sgn), pz.call(1, 1, sgn), pz.call(-1, 1, sgn), Vector3(0, 0, sgn))
	if b > 0.0005:
		for a in [-1.0, 1.0]:
			for c in [-1.0, 1.0]:
				# Edge chamfers (X-Y edges run along Z, etc.).
				_quad(st, px.call(a, c, -1), py.call(a, c, -1), py.call(a, c, 1), px.call(a, c, 1), Vector3(a, c, 0).normalized())
				_quad(st, px.call(a, -1, c), pz.call(a, -1, c), pz.call(a, 1, c), px.call(a, 1, c), Vector3(a, 0, c).normalized())
				_quad(st, py.call(-1, a, c), pz.call(-1, a, c), pz.call(1, a, c), py.call(1, a, c), Vector3(0, a, c).normalized())
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					_tri(st, px.call(sx, sy, sz), py.call(sx, sy, sz), pz.call(sx, sy, sz), Vector3(sx, sy, sz).normalized())
	var m := st.commit()
	_cache[key] = m
	return m


## Wedge: a box whose top face is shrunk by `taper` (0..1) toward the back
## (+Z) and lowered at the front, like an armour glacis. Bevel-free.
static func wedge(size: Vector3, taper: float = 0.5) -> ArrayMesh:
	var key := "wd%.3f_%.3f_%.3f_%.2f" % [size.x, size.y, size.z, taper]
	if _cache.has(key):
		return _cache[key]
	var h := size * 0.5
	var ft := -h.z + size.z * taper   # top front edge pulled back
	var p := [
		Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z),
		Vector3(-h.x, h.y, ft), Vector3(h.x, h.y, ft), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z),
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_quad(st, p[0], p[1], p[2], p[3], Vector3.DOWN)
	_quad(st, p[4], p[5], p[6], p[7], Vector3.UP)
	_quad(st, p[0], p[1], p[5], p[4], (p[4] - p[0]).cross(Vector3.RIGHT).normalized())
	_quad(st, p[3], p[2], p[6], p[7], Vector3.BACK)
	_quad(st, p[0], p[3], p[7], p[4], Vector3.LEFT)
	_quad(st, p[1], p[2], p[6], p[5], Vector3.RIGHT)
	var m := st.commit()
	_cache[key] = m
	return m


## Adds a quad with a flat normal; vertex order is fixed up so the face
## points along `n` whatever order the corners were given in.
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	_tri(st, a, b, c, n)
	_tri(st, a, c, d, n)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	# Godot treats clockwise (seen from the front) as front-facing.
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t := b
		b = c
		c = t
	st.set_normal(n)
	st.add_vertex(a)
	st.set_normal(n)
	st.add_vertex(b)
	st.set_normal(n)
	st.add_vertex(c)


## Interleaved chevron tread in a single surface, shared by all scout wheels.
## The axle runs along X. Offset the tread blocks to meet at the tyre crown.
static func tread(radius: float) -> ArrayMesh:
	var key := "tread%.3f" % radius
	if _cache.has(key):
		return _cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var block := bevel_box(Vector3(0.166, 0.048, 0.074), 0.008)
	for i in 16:
		var angle := TAU * i / 16.0
		for side in [-1, 1]:
			var roll := Basis(Vector3.RIGHT, angle)
			var pose := roll * Basis(Vector3.FORWARD, side * 0.38)
			var pos := roll * Vector3(side * 0.078, 0.0, radius)
			st.append_from(block, 0, Transform3D(pose, pos))
	_cache[key] = st.commit()
	return _cache[key]
