extends RefCounted
## Dirt tracks between the yard and its exits, as one ribbon mesh per map.
## The mesh only says where the track runs; scripts/visual/dirt_road.gdshader
## draws the dirt itself: a wandering, broken edge, wheel ruts and grit that
## spills onto any asphalt it meets. Looks only: no collision, no layout RNG.

const SHADER := preload("res://scripts/visual/dirt_road.gdshader")
const STEP := 2.4            # m between cross sections
const SPREAD := 2.9          # m of loose dirt past the nominal edge
const SPILL := 4.6           # m the dirt runs on past each end
const ON_GROUND := 0.05
const ON_ASPHALT := 0.092    # over the road slab (top 0.065) and its paint
const ACROSS: Array[float] = [-1.0, -0.62, -0.28, 0.0, 0.28, 0.62, 1.0]


static func material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	var spec: Array = SurfaceMats.SURFACES["dirt"]
	var detailed := PostFX.detail_textures()
	m.set_shader_parameter("detail_on", 1.0 if detailed else 0.0)
	if detailed:
		m.set_shader_parameter("col_map", SurfaceMats.surface_tex("dirt", "c"))
		m.set_shader_parameter("nrm_map", SurfaceMats.surface_tex("dirt", "n"))
	m.set_shader_parameter("noise_fbm", SurfaceMats.broad_noise())
	m.set_shader_parameter("tile", spec[0])
	m.set_shader_parameter("gain", spec[1])
	SurfaceMats.follow_rain(m)
	return m


## `runs`: [{from, to, width, col}] in the order they were laid; pieces that
## share a point are joined into one track. `paved`: the hard-surfaced roads.
static func build(g, runs: Array, paved: Array) -> MeshInstance3D:
	if runs.is_empty():
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := 0
	for track in tracks(runs):
		base = _ribbon(g, st, track, paved, base)
	var mi := MeshInstance3D.new()
	mi.name = "DirtRoads"
	mi.mesh = st.commit()
	mi.material_override = material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("no_auto_surface", true)
	g.root.add_child(mi)
	return mi


static func tracks(runs: Array) -> Array:
	var out: Array = []
	for r in runs:
		var a: Vector3 = r["from"]
		var b: Vector3 = r["to"]
		if a.distance_to(b) < 0.5:
			continue
		var last: Dictionary = out.back() if not out.is_empty() else {}
		if not last.is_empty() and (last["pts"][-1] as Vector3).distance_to(a) < 0.05:
			var pts: PackedVector3Array = last["pts"]
			pts.append(b)
			last["pts"] = pts   # packed arrays are values: put the longer one back
		else:
			out.append({"pts": PackedVector3Array([a, b]), "width": r["width"], "col": r["col"]})
	return out


static func _ribbon(g, st: SurfaceTool, track: Dictionary, paved: Array, base: int) -> int:
	var pts: PackedVector3Array = track["pts"]
	var half: float = float(track["width"]) * 0.5
	pts[0] -= (pts[1] - pts[0]).normalized() * SPILL
	var n := pts.size()
	pts[n - 1] += (pts[n - 1] - pts[n - 2]).normalized() * SPILL
	var curve := Curve3D.new()
	curve.bake_interval = 0.8
	for i in n:
		# Round every bend, so the ribbon turns instead of folding.
		var way := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]) / 6.0
		curve.add_point(pts[i], -way if i > 0 else Vector3.ZERO, way if i < n - 1 else Vector3.ZERO)
	var length := curve.get_baked_length()
	var rows := maxi(3, ceili(length / STEP))
	var near: Array = []
	var box := AABB(pts[0], Vector3.ZERO)
	for p in pts:
		box = box.expand(p)
	box = box.grow(half + 14.0)
	for r in paved:
		if AABB(r["from"], Vector3.ZERO).expand(r["to"]).grow(1.0).intersects(box):
			near.append(r)
	var cols := ACROSS.size()
	for i in rows + 1:
		var s := length * float(i) / rows
		var p := curve.sample_baked(s)
		var way := (curve.sample_baked(minf(s + 0.6, length)) - curve.sample_baked(maxf(s - 0.6, 0.0))).normalized()
		var side := Vector3(-way.z, 0, way.x)
		var from_end := minf(s, length - s) - SPILL
		var wide := half * (1.0 + 0.32 * smoothstep(5.0, -2.0, from_end))   # the mouth fans out
		for k in cols:
			var u := ACROSS[k] * (wide + SPREAD)
			var at := p + side * u
			var y: float = maxf(0.0, g.ground_y(at)) + (ON_ASPHALT if _on(near, at) else ON_GROUND)
			st.set_normal(Vector3.UP)
			st.set_color(track["col"])
			st.set_uv(Vector2(u, s))
			st.set_uv2(Vector2(from_end, wide))
			st.add_vertex(Vector3(at.x, y, at.z))
		if i:
			for k in cols - 1:
				var a := base + (i - 1) * cols + k
				var b := base + i * cols + k
				for v in [a, b, b + 1, a, b + 1, a + 1]:
					st.add_index(v)
	return base + (rows + 1) * cols


static func _on(paved: Array, p: Vector3) -> bool:
	for r in paved:
		if p.distance_to(Geometry3D.get_closest_point_to_segment(p, r["from"], r["to"])) < float(r["width"]) * 0.5 + 1.6:
			return true
	return false
