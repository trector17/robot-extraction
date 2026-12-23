class_name MeshKit
extends RefCounted
## Procedural mesh shapes that read better than raw primitives: chamfered
## boxes (edges catch the light), tapered wedges and tread links. Meshes are
## cached by size, so a hundred bots with the same chassis share one mesh.

static var _cache := {}


## Box with rounded edges. `bevel` is the edge radius in metres; it is
## clamped to a third of the smallest side so thin plates stay valid.
## Since the graphics pass the edges are real rounded fillets with smooth
## normals (`segments` steps per 45 degrees; -1 = 2 on parts bigger than
## 15 cm, else 1), so armour catches a soft highlight along every edge
## instead of reading as a flat-shaded box. Same footprint as before.
static func bevel_box(size: Vector3, bevel: float = -1.0, segments: int = -1) -> ArrayMesh:
	var s := size.abs()
	var smin := minf(minf(s.x, s.y), s.z)
	if bevel < 0.0:
		bevel = smin * 0.14
	bevel = clampf(bevel, 0.0, smin * 0.33)
	if segments < 0:
		segments = 2 if maxf(maxf(s.x, s.y), s.z) > 0.15 and bevel > 0.006 else 1
	if bevel <= 0.0005:
		segments = 0
	var key := "bb%.3f_%.3f_%.3f_%.3f_%d" % [s.x, s.y, s.z, bevel, segments]
	if _cache.has(key):
		return _cache[key]
	var m: ArrayMesh
	if bevel > 0.0015 or segments == 0:
		m = _bevel_from_template(s, bevel, segments)
	else:
		m = _commit(_bevel_stream(s, bevel, segments))   # tiny fillets: tiny triangles may be dropped
	_cache[key] = m
	return m


## Vertices of the rounded box for any size: every vertex is `side * inner_half
## + normal * bevel` (side = the sign of each coordinate, normal = the smooth
## fillet normal), and the sides, the normals and the triangle list depend only
## on `segments`. They are read once from the reference generator (_bevel_stream
## at 1 m with a 0.1 m fillet) and each box then only needs one multiply-add
## per vertex instead of rebuilding the whole surface.
static var _bevel_tpl := {}


static func _bevel_from_template(s: Vector3, bevel: float, segments: int) -> ArrayMesh:
	var tpl: Dictionary = _bevel_tpl.get(segments, {})
	if tpl.is_empty():
		var rst := _bevel_stream(Vector3.ONE, 0.1, segments)
		rst.index()
		var ref := rst.commit_to_arrays()
		var rv: PackedVector3Array = ref[Mesh.ARRAY_VERTEX]
		var sides := PackedVector3Array()
		sides.resize(rv.size())
		for i in rv.size():
			var p := rv[i]
			sides[i] = Vector3(signf(p.x), signf(p.y), signf(p.z))
		tpl = {"sides": sides, "normals": ref[Mesh.ARRAY_NORMAL], "index": ref[Mesh.ARRAY_INDEX]}
		_bevel_tpl[segments] = tpl
	var sides: PackedVector3Array = tpl["sides"]
	var normals: PackedVector3Array = tpl["normals"]
	var n := sides.size()
	var verts := PackedVector3Array()
	verts.resize(n)
	var h := s * 0.5
	if segments > 0:
		var ih := h - Vector3.ONE * bevel
		for i in n:
			verts[i] = sides[i] * ih + normals[i] * bevel
	else:
		for i in n:
			verts[i] = sides[i] * h
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = tpl["index"]
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.set_meta(MeshBake.ARRAYS_META, [arrays])
	return m


## The rounded box surface, triangle by triangle (the original generator).
static func _bevel_stream(s: Vector3, bevel: float, segments: int) -> SurfaceTool:
	var h := s * 0.5
	var ih := h - Vector3.ONE * bevel if segments > 0 else h
	# Sample positions along one face axis: the flat middle plus the fillet
	# steps, spaced by angle (tan) so the curve is even.
	var steps: Array[float] = []
	for k in range(segments, 0, -1):
		steps.append(tan(PI * 0.25 * float(k) / float(segments)))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for axis in 3:
		var ua := (axis + 1) % 3
		var va := (axis + 2) % 3
		var uc := _axis_samples(ih[ua], bevel, steps)
		var vc := _axis_samples(ih[va], bevel, steps)
		for sgn in [-1.0, 1.0]:
			var fn := Vector3.ZERO
			fn[axis] = sgn
			var grid: Array = []
			for vi in vc.size():
				var row: Array = []
				for ui in uc.size():
					var q := Vector3.ZERO
					q[axis] = sgn * h[axis]
					q[ua] = uc[ui]
					q[va] = vc[vi]
					var inner := q.clamp(-ih, ih)
					var d := q - inner
					var n := d.normalized() if d.length() > 0.000001 else fn
					row.append([inner + n * bevel if segments > 0 else q, n if segments > 0 else fn])
				grid.append(row)
			for vi in vc.size() - 1:
				for ui in uc.size() - 1:
					var a: Array = grid[vi][ui]
					var b: Array = grid[vi][ui + 1]
					var c: Array = grid[vi + 1][ui + 1]
					var d2: Array = grid[vi + 1][ui]
					_tri_n(st, a, b, c, fn)
					_tri_n(st, a, c, d2, fn)
	return st


## SurfaceTool.commit(), keeping the CPU-side arrays on the mesh (meta
## MeshBake.ARRAYS_META) so MeshBake can merge it without reading the mesh
## back from the GPU.
static func _commit(st: SurfaceTool) -> ArrayMesh:
	st.index()   # shared vertices: smaller meshes, cheaper to merge
	var arrays := st.commit_to_arrays()
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.set_meta(MeshBake.ARRAYS_META, [arrays])
	return m


static func _axis_samples(ihv: float, bevel: float, steps: Array[float]) -> Array[float]:
	var out: Array[float] = []
	for t in steps:
		out.append(-ihv - bevel * t)
	out.append(-ihv)
	out.append(ihv)
	for i in range(steps.size() - 1, -1, -1):
		out.append(ihv + bevel * steps[i])
	if steps.is_empty():
		out = [-ihv, ihv]
	return out


## Triangle with per-vertex smooth normals; winding fixed against `fn`.
static func _tri_n(st: SurfaceTool, a: Array, b: Array, c: Array, fn: Vector3) -> void:
	var pa: Vector3 = a[0]
	var pb: Vector3 = b[0]
	var pc: Vector3 = c[0]
	if (pb - pa).cross(pc - pa).length_squared() < 1e-14:
		return
	if (pb - pa).cross(pc - pa).dot(fn) > 0.0:
		var t := b
		b = c
		c = t
	for v in [a, b, c]:
		st.set_normal(v[1])
		st.add_vertex(v[0])


## Flat-shaded chamfered box (the pre-graphics-pass bevel_box): 44
## triangles, for distant scenery where the rounded version costs too much.
## Box with chamfered edges. `bevel` is the chamfer width in metres; it is
## clamped to a third of the smallest side so thin plates stay valid.
static func chamfer_box(size: Vector3, bevel: float = -1.0) -> ArrayMesh:
	var s := size.abs()
	if bevel < 0.0:
		bevel = minf(minf(s.x, s.y), s.z) * 0.14
	bevel = clampf(bevel, 0.0, minf(minf(s.x, s.y), s.z) * 0.33)
	var key := "cb%.3f_%.3f_%.3f_%.3f" % [s.x, s.y, s.z, bevel]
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
	var m := _commit(st)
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
	var m := _commit(st)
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
	var block := bevel_box(Vector3(0.166, 0.048, 0.074), 0.008, 1)
	for i in 16:
		var angle := TAU * i / 16.0
		for side in [-1, 1]:
			var roll := Basis(Vector3.RIGHT, angle)
			var pose := roll * Basis(Vector3.FORWARD, side * 0.38)
			var pos := roll * Vector3(side * 0.078, 0.0, radius)
			st.append_from(block, 0, Transform3D(pose, pos))
	_cache[key] = _commit(st)
	return _cache[key]
