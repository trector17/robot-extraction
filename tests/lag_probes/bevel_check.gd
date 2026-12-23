extends Node
## MeshKit.bevel_box: the template path must give the same mesh as the reference generator.
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var bad := 0
	var n := 0
	for i in 400:
		var s := Vector3(rng.randf_range(0.01, 3.0), rng.randf_range(0.01, 3.0), rng.randf_range(0.01, 3.0))
		if i % 7 == 0:
			s.y = rng.randf_range(0.004, 0.02)
		var bev := -1.0 if i % 3 == 0 else rng.randf_range(0.0, 0.2)
		var sa := s.abs()
		var smin := minf(minf(sa.x, sa.y), sa.z)
		var b := smin * 0.14 if bev < 0.0 else bev
		b = clampf(b, 0.0, smin * 0.33)
		var seg := 2 if maxf(maxf(sa.x, sa.y), sa.z) > 0.15 and b > 0.006 else 1
		if b <= 0.0005:
			seg = 0
		var fast: ArrayMesh = MeshKit.bevel_box(s, bev)
		var ref_st: SurfaceTool = MeshKit._bevel_stream(sa, b, seg)
		var ref: ArrayMesh = MeshKit._commit(ref_st)
		var fa: Array = fast.surface_get_arrays(0)
		var ra: Array = ref.surface_get_arrays(0)
		n += 1
		var fv: PackedVector3Array = fa[Mesh.ARRAY_VERTEX]
		var rv: PackedVector3Array = ra[Mesh.ARRAY_VERTEX]
		var fn: PackedVector3Array = fa[Mesh.ARRAY_NORMAL]
		var rn: PackedVector3Array = ra[Mesh.ARRAY_NORMAL]
		var fi: PackedInt32Array = fa[Mesh.ARRAY_INDEX]
		var ri: PackedInt32Array = ra[Mesh.ARRAY_INDEX]
		var ok := fi.size() == ri.size() and _tri_set(fv, fn, fi) == _tri_set(rv, rn, ri)
		if not ok:
			bad += 1
			if bad == 1:
				var a1 := _tri_set(fv, fn, fi)
				var a2 := _tri_set(rv, rn, ri)
				var shown := 0
				for k in a1.size():
					if a1[k] != a2[k] and shown < 3:
						print("  fast ", a1[k], "\n  ref  ", a2[k])
						shown += 1
			print("MISMATCH size=%s bevel=%.4f seg=%d verts %d/%d idx %d/%d" % [s, b, seg, fv.size(), rv.size(), fi.size(), ri.size()])
	print("bevel_check: %d boxes, %d mismatches" % [n, bad])
	get_tree().quit(1 if bad > 0 else 0)


static func _q(v: Vector3, k: float = 2000.0) -> String:
	return "%d,%d,%d" % [roundi(v.x * k), roundi(v.y * k), roundi(v.z * k)]


## The triangles as a sorted list of corner (position + normal) keys.
static func _tri_set(v: PackedVector3Array, nrm: PackedVector3Array, idx: PackedInt32Array) -> Array:
	var out: Array = []
	for t in idx.size() / 3:
		var c: Array = []
		for k in 3:
			var vi := idx[t * 3 + k]
			c.append(_q(v[vi]) + "/" + _q(nrm[vi], 100.0))
		out.append("|".join(c))
	out.sort()
	return out
