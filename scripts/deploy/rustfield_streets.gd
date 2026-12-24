extends RefCounted
## Static details for Rustfield's municipal grid. Street coordinates come
## from _add_road. Cut the curb at other roads, driveways and intersections
## after all lots are known. The original road mesh and physics stay put.
const DUST := Color("75604d")
const STONE := Color("776d5d")
const IRON := Color("48453c")
const TAR := Color("2c2925")
const RUST := Color("77422a")
const INK := Color("252827")
const TAN := Color("ad9263")


# Keep the winding road treatment entirely inside developed lots. The
# 8 m margin includes both verges and keeps river and gate runs separate.
static func industrial(districts: Array, a: Vector3, b: Vector3) -> bool:
	for district in districts:
		if district.style not in ["factory", "containers"]:
			continue
		var inset := (district.rect as Rect2).grow(-8.0)
		if inset.has_point(Vector2(a.x, a.z)) and inset.has_point(Vector2(b.x, b.z)):
			return true
	return false


static func build(gen, streets: Array) -> void:
	var cells := {}
	var water_district := Rect2()
	for district in gen.districts:
		if district.get("name", "") == "Pike Street":
			water_district = district.rect
			break
	for street in streets:
		var a: Vector3 = street.a
		var b: Vector3 = street.b
		var length := a.distance_to(b)
		if length < 6.0:
			continue
		var along := (b - a).normalized()
		var right := Vector3(-along.z, 0, along.x)
		if not street.winding and water_district.has_point(Vector2(a.x + b.x, a.z + b.z) * 0.5):
			# Crossing road decks can share a height. Stagger their dust by
			# a millimetre within the 4 mm gap between road layers.
			var level: float = street.top + (0.0015 if absf(along.x) < 0.5 else 0.0025)
			var frame := Transform3D(Basis(along, Vector3.UP, right), a + Vector3.UP * level)
			_pike_wear(gen.road_geo.use("asphalt"), frame, length, street.half)
		for sign_x in [-1.0, 1.0]:
			var edge := Transform3D(Basis(along * sign_x, Vector3.UP, right * sign_x),
				(a if sign_x > 0 else b) + right * (sign_x * street.half))
			var cuts := _cuts(edge, street, gen.info, gen.street_lamps)
			var variant := floori(edge.origin.x * 4.0 + edge.origin.z * 2.0)
			# The winding road surface overlaps by half a lane at each
			# end. Work only in its exposed middle, clear of that lap.
			var margin: float = street.half + 0.55 if street.winding else 1.3
			var x := margin
			while x < length - margin - 2.36:
				var n := posmod(variant * 37, 131)
				var span := minf(length - margin - x, 2.79 + 0.012 * n)
				var open := true
				for cut in cuts:
					if x < cut.y and x + span > cut.x:
						open = false
						break
				if open:
					var frame := edge.translated_local(Vector3(x, 0, 0))
					var key := Vector2i(floori(frame.origin.x / WorldGen.CHUNK), floori(frame.origin.z / WorldGen.CHUNK))
					if not cells.has(key):
						cells[key] = []
					var tip := frame * Vector3(span, 0, 0)
					var line := Rect2(Vector2(frame.origin.x, frame.origin.z), Vector2.ZERO).expand(Vector2(tip.x, tip.z))
					cells[key].append({"frame": frame, "span": span, "road": street.top, "n": n, "line": line.grow(0.76)})
				x += span
				variant += 1
	# The service bays resolve after actors and containers spawn. Keep
	# only the small verge batches separate from permanent prop geometry.
	for key in cells:
		var item := MeshInstance3D.new()
		item.name = "StreetVerge_%d_%d" % [key.x, key.y]
		item.set_meta("street_sections", cells[key])
		item.set_meta("no_auto_surface", true)
		item.visibility_range_end = 115.0
		item.visibility_range_end_margin = 8.0
		item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		item.mesh = _mesh(cells[key])
		gen.root.add_child(item)


# The municipal streets carry dusty residue on either side of worn wheel
# paths. Blend into the original asphalt at each edge and stop short of
# the white paint. Crossing paint remains above this surface.
static func _pike_wear(g, road: Transform3D, length: float, half: float) -> void:
	const ASPHALT := Color(0.23, 0.23, 0.24)
	const ACROSS := [0.09, 0.19, 0.258, 0.312, 0.447, 0.597, 0.677, 0.745, 0.837]
	const DUST_LOAD := [0.0, 0.46, -0.69, 0.38, 0.67, 0.32, -0.82, 0.42, 0.0]
	var count := maxi(3, ceili(length / 7.5))
	for lane in 2:
		var previous := PackedVector3Array()
		var ink := PackedColorArray()
		var phase := road.origin.x + road.origin.z
		for i in count + 1:
			var row := PackedVector3Array()
			var tints := PackedColorArray()
			var x := length * i / count
			var a := x * 0.26 + phase
			var drift := 0.134 * sin(a * 0.53) + 0.049 * sin(a * 1.9)
			var amount := 0.68 + 0.27 * cos(a * 0.76) + 0.05 * sin(a * 3.7)
			if i == 0 or i == count:
				amount = 0.0
			for j in ACROSS.size():
				var z: float = half * ACROSS[j] + drift + 0.041 * sin(a + j * 2.59)
				var scrub: float = amount * DUST_LOAD[j]
				row.append(road * Vector3(x, 0, z))
				tints.append(ASPHALT.lerp(DUST if scrub >= 0 else TAR, absf(scrub)))
			if i:
				for j in ACROSS.size() - 1:
					g._tri(previous[j], row[j], row[j + 1], Vector3.UP, ink[j])
					g.c[-2] = tints[j]
					g.c[-1] = tints[j + 1]
					g._tri(previous[j], row[j + 1], previous[j + 1], Vector3.UP, ink[j])
					g.c[-2] = tints[j + 1]
					g.c[-1] = ink[j + 1]
			previous = row
			ink = tints
		# Trace the opposite lane in its own direction of travel.
		road = road.translated_local(Vector3.RIGHT * length).rotated_local(Vector3.UP, PI)


static func _mesh(sections: Array) -> ArrayMesh:
	var g := WorldGen._Geo.new()
	for part in sections:
		_section(g, part.frame, part.span, part.road, part.n)
	return g.to_mesh(func(f: String) -> Material: return SurfaceMats.family(f, false))


# Rebuild only affected edges and scatter batches. Keep the originals
# for immediate pack removal or a reload with different approved bays.
static func reserve(world: Node3D, aprons: Node3D, areas: Array[Rect2]) -> void:
	for node in world.get_children():
		if node.has_meta("street_sections"):
			var parts: Array = node.get_meta("street_sections")
			var keep := []
			for part in parts:
				if not _overlaps(part.line, areas):
					keep.append(part)
			if keep.size() < parts.size():
				aprons.tree_exiting.connect(node.set.bind("mesh", node.mesh))
				node.mesh = _mesh(keep)
		elif node is MultiMeshInstance3D and node.has_meta("yard_scatter"):
			_trim_patch(node, areas, aprons)


static func _overlaps(bounds: Rect2, areas: Array[Rect2]) -> bool:
	for area in areas:
		if area.intersects(bounds):
			return true
	return false


static func _trim_patch(patch: MultiMeshInstance3D, areas: Array[Rect2], aprons: Node3D) -> void:
	# The first render may still be pending. Do not query a GPU-derived
	# MultiMesh AABB, which can be empty until its buffer is uploaded.
	const CELL := preload("res://scripts/visual/ground_scatter.gd").PATCH
	var origin := Vector2(patch.position.x, patch.position.z)
	if not _overlaps(Rect2(origin, Vector2.ONE * CELL).grow(5.0), areas):
		return
	var src := patch.multimesh
	var keep: Array[Transform3D] = []
	var bounds := src.mesh.get_aabb()
	for i in src.instance_count:
		var t := src.get_instance_transform(i)
		var box := patch.transform * t * bounds
		if not _overlaps(Rect2(box.position.x, box.position.z, box.size.x, box.size.z), areas):
			keep.append(t)
	if keep.size() == src.instance_count:
		return
	var dst := MultiMesh.new()
	dst.transform_format = MultiMesh.TRANSFORM_3D
	dst.mesh = src.mesh
	dst.instance_count = keep.size()
	for i in keep.size():
		dst.set_instance_transform(i, keep[i])
	aprons.tree_exiting.connect(patch.set.bind("multimesh", src))
	patch.multimesh = dst


static func _cuts(edge: Transform3D, street: Dictionary, info: Dictionary, lamps: PackedVector3Array) -> Array[Vector2]:
	var inv := edge.affine_inverse()
	var cuts: Array[Vector2] = []
	for road in info.roads:
		if road.from == street.a and road.to == street.b:
			continue
		var a: Vector3 = inv * road.from
		var b: Vector3 = inv * road.to
		var h: float = road.width * 0.5 + 0.52
		if minf(a.z, b.z) - h < 0.81 and maxf(a.z, b.z) + h > -0.85:
			cuts.append(Vector2(minf(a.x, b.x) - h, maxf(a.x, b.x) + h))
	for post in lamps:
		var base := inv * post
		# The cast lamp foot extends 0.262 m on all sides. The outside
		# edge of a standard parallel return ends just short of the foot.
		if base.z > -1.23 and base.z < 0.99:
			cuts.append(Vector2(base.x - 0.34, base.x + 0.34))
	for block in info.buildings:
		for door in block.doors:
			var p: Vector3 = inv * door
			if p.z > -0.24 and p.z < 8.0:
				cuts.append(Vector2(p.x - 3.58, p.x + 3.58))
	return cuts


# Each cross-section has a gutter, a short chamfer and a dusty return.
# Extrude the profile in the street's local +X direction. Irregular
# shoulders and missing stones are deterministic on every revisit.
static func _section(g, edge: Transform3D, span: float, road: float, n: int) -> void:
	var end := span - 0.047 - 0.027 * (n % 5)
	var top := road + (0.048 if n % 6 == 0 else 0.113)
	var base := STONE.lerp(DUST, 0.11 * (n % 7)).darkened(0.045 * (n % 5))
	g.use("concrete")
	_strip(g, edge, 0, span, Vector2(-0.215, road + 0.005), Vector2(0.009, road + 0.005), base.darkened(0.45))
	_strip(g, edge, 0, span, Vector2(0.009, road + 0.005), Vector2(0.353, 0.011), base.darkened(0.32))
	if n % 13 != 2:
		_strip(g, edge, 0, end, Vector2(-0.054, road), Vector2(-0.044, top - 0.038), base.darkened(0.27))
		_strip(g, edge, 0, end, Vector2(-0.044, top - 0.038), Vector2(0.011, top), base.lightened(0.04))
		_strip(g, edge, 0, end, Vector2(0.011, top), Vector2(0.281, top), base)
		_strip(g, edge, 0, end, Vector2(0.281, top), Vector2(0.363, 0.006), base.darkened(0.12))
		for pos in [0.0, end]:
			var a := Vector3(pos, road, -0.054)
			var b := Vector3(pos, top, 0.011)
			var c := Vector3(pos, top, 0.281)
			var d := Vector3(pos, road, 0.34)
			if pos == 0:
				_quad(g, edge, a, b, c, d, IRON)
			else:
				_quad(g, edge, d, c, b, a, IRON)
	_strip(g, edge, 0, span - 0.018, Vector2(0.324, 0.016), Vector2(0.717, 0.007), base.darkened(0.15))
	g.use("asphalt")
	if n % 6 == 1:
		# Grate inset in the asphalt, above the original thin paint.
		var y := road + 0.019
		_strip(g, edge, 0.43, 1.97, Vector2(-0.905, y), Vector2(-0.064, y), INK.darkened(0.36))
		for i in 10:
			_strip(g, edge, 0.5 + i * 0.148, 0.563 + i * 0.148, Vector2(-0.912, y + 0.005),
				Vector2(-0.056, y + 0.005), IRON if i % 5 else RUST)
		for z in [-0.852, -0.147]:
			_strip(g, edge, 0.418, 1.981, Vector2(z - 0.043, y + 0.01), Vector2(z + 0.043, y + 0.01), STONE)
	elif n % 4 != 0:
		# Windblown dust intrudes in small tongues, leaving most lane
		# paint legible. The outer edge fades back to worn asphalt.
		for i in 5:
			var x := i * span * 0.2
			var r := span * 0.2
			var a := -0.286 - 0.081 * ((n + 3 * i) % 7)
			var b := -0.286 - 0.081 * ((n + 3 * (i + 1)) % 7)
			var y := road + 0.018
			_quad(g, edge, Vector3(x, y, a), Vector3(x + r, y, b),
				Vector3(x + r, y, -0.045), Vector3(x, y, -0.045), base.darkened(0.13 + 0.037 * i))
	# Patched wheel paths and branching tar seams, clear of lane paint.
	if n % 4 == 0:
		var y := road + 0.004
		_quad(g, edge, Vector3(0.096, y, -2.325), Vector3(end, y, -2.463),
			Vector3(end - 0.23, y, -1.209), Vector3(0.15, y, -1.091), TAR.lightened(0.028 * (n % 5)))
	if n % 3 != 2:
		var y := road + 0.007
		var x := 0.32 + 0.076 * (n % 7)
		for j in 4:
			var z := -0.917 - j * 0.611
			var t := x + (0.509 + 0.014 * (j + n % 5) if j % 2 else -0.271)
			_quad(g, edge, Vector3(x, y, z), Vector3(t, y, z - 0.611),
				Vector3(t + 0.049, y, z - 0.611), Vector3(x + 0.044, y, z), TAR.darkened(0.12))
			x = t


static func _strip(g, frame: Transform3D, x0: float, x1: float, a: Vector2, b: Vector2, col: Color) -> void:
	_quad(g, frame, Vector3(x0, a.y, a.x), Vector3(x1, a.y, a.x),
		Vector3(x1, b.y, b.x), Vector3(x0, b.y, b.x), col)


static func _quad(g, frame: Transform3D, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	var normal := frame.basis * (c - a).cross(b - a).normalized()
	g._tri(frame * a, frame * b, frame * c, normal, col)
	g._tri(frame * a, frame * c, frame * d, normal, col)


static func lamp(g, p: Vector3) -> void:
	g.use("steel")
	g.box(Transform3D(Basis(), p + Vector3.UP * 0.067), Vector3(0.524, 0.134, 0.524), IRON)
	g.box(Transform3D(Basis(), p + Vector3.UP * 0.574), Vector3(0.316, 1.103, 0.316), RUST)
	g.box(Transform3D(Basis(), p + Vector3.UP * 1.109), Vector3(0.38, 0.108, 0.38), IRON)
	g.box(Transform3D(Basis(), p + Vector3.UP * 0.826), Vector3(0.33, 0.126, 0.33), TAN)
	g.box(Transform3D(Basis(), p + Vector3(0.532, 5.92, 0)), Vector3(0.767, 0.215, 0.516), IRON, true)
	g.box(Transform3D(Basis(Vector3.BACK, -0.654), p + Vector3(-0.276, 5.7, 0)), Vector3(0.629, 0.083, 0.104), RUST, true)


static func bin_trim(g, frame: Transform3D) -> void:
	g.use("steel")
	for y in [0.168, 1.34]:
		g.box(frame.translated_local(Vector3.UP * y), Vector3(2.309, 0.149, 1.395), IRON)
	for side in [-1.0, 1.0]:
		for x in [-1.013, -0.364, 0.364, 1.013]:
			g.box(frame.translated_local(Vector3(x, 0.75, side * 0.661)), Vector3(0.087, 1.36, 0.124), IRON)
		g.box(frame.translated_local(Vector3(side * 1.128, 0.861, 0)), Vector3(0.183, 0.258, 0.852), RUST, true)
		g.box(frame.translated_local(Vector3(side * 1.222, 0.861, 0)), Vector3(0.05, 0.125, 0.699), INK, true)
		g.box(frame.translated_local(Vector3(0, 1.063, side * 0.652)), Vector3(0.593, 0.259, 0.033), TAN)
		g.box(frame.translated_local(Vector3(0, 1.043, side * 0.669)), Vector3(0.453, 0.059, 0.03), IRON)
		g.box(frame.translated_local(Vector3(side * 0.84, 1.499, -0.664)), Vector3(0.304, 0.187, 0.193), RUST)


# Keep each drum's original paint, stripe and inset lids on its parent
# chunk even at long range. The body extends 7 mm under each rolled lip,
# meeting the coloured lid when small fittings are culled.
static func drum(g, frame: Transform3D, original: Color, marked: bool) -> void:
	var col := original.lerp(DUST, 0.379)
	g.use("paint")
	g.cyl(frame, 0.447, 0.447, 1.243, col, 16)
	g.cyl(frame, 0.452, 0.452, 0.224, TAN if marked else col.darkened(0.123), 16, false)
	g.use("steel")
	for s in [-1.0, 1.0]:
		g.cyl(frame.translated_local(Vector3.UP * (s * 0.625)), 0.399, 0.399, 0.013, col.darkened(0.23), 16)


# The compression rings, rolled lips and bungs are identical across
# standing and tipped drums. Build one steel mesh per world, once.
static func drum_fittings() -> ArrayMesh:
	var g := WorldGen._Geo.new().use("steel")
	var frame := Transform3D.IDENTITY
	for s in [-1.0, 1.0]:
		g.cyl(frame.translated_local(Vector3.UP * (s * 0.602)), 0.465, 0.465, 0.044, IRON, 16)
		g.cyl(frame.translated_local(Vector3.UP * (s * 0.236)), 0.472, 0.472, 0.061, IRON, 16, false)
		g.cyl(frame.translated_local(Vector3.UP * (s * 0.189)), 0.458, 0.458, 0.028, RUST, 16, false)
	g.cyl(frame.translated_local(Vector3(0.22, 0.649, 0)), 0.078, 0.073, 0.053, IRON, 6)
	g.cyl(frame.translated_local(Vector3(-0.24, 0.639, 0)), 0.044, 0.044, 0.031, RUST, 6)
	return g.to_mesh(SurfaceMats.family("steel", false))


static func fitting_batch(props: MeshInstance3D, fittings: ArrayMesh, poses: Array, label: String) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = fittings
	batch.instance_count = poses.size()
	for i in poses.size():
		batch.set_instance_transform(i, poses[i])
	# Share the parent's culling centre and draw-distance tier. A separate
	# cap removes this small detail early, never after the body disappears.
	batch.custom_aabb = props.mesh.get_aabb()
	var item := MultiMeshInstance3D.new()
	item.name = label
	item.multimesh = batch
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	item.set_meta("no_auto_surface", true)
	# Even the nearest graphics preset must keep the body visible
	# for the entire fitting fade, including a tiny edge-of-world patch.
	var near := DrawDistance.end_for(batch.custom_aabb.get_longest_axis_size(), Settings.DRAW_METERS[0])
	item.visibility_range_end = minf(96.0, near * 0.74) if near > 0 else 96.0
	item.visibility_range_end_margin = 8.0
	item.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	props.add_child(item)
