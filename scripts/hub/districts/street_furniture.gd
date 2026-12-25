extends RefCounted
## Street fixtures share their existing pivots, obstacle footprints and
## seat heights. The districts instance these meshes across all three streets.
const Finish := preload("res://scripts/hub/visual/hub_finish.gd")
const IRON := Color("393b43")
const EDGE := Color("77716b")
const INK := Color("22242a")
const OAK := Color("84512f")
const WEAR := Color("ba8753")
const BRASS := Color("b7955e")
const LEAVES := [Color("56844b"), Color("577f70"), Color("7b9241")]
static var _foliage: StandardMaterial3D


## Four narrow slats and a braced back. The rear repairs at Screen
## Square have to meet the board at the same 0.18 radian rake.
static func bench(plaza := false) -> ArrayMesh:
	var f := Finish.new()
	var width := 2.1 if plaza else 1.9
	var top := 0.52 if plaza else 0.495
	var depth := 0.65 if plaza else 0.5
	var seat_back := 0.3 if plaza else 0.25
	var boards := 4 if plaza else 3
	var tilt := Vector3.ZERO if plaza else Vector3(-0.18, 0, 0)
	var pivot := Vector3(0, 0.8 if plaza else 0.78, seat_back)
	var tx := Basis.from_euler(tilt)
	var post := width * 0.5 - 0.13
	for k in 4:
		var z := (k - 1.5) * depth * 0.25
		var wood := OAK.lerp(WEAR, (k % 3) * 0.095)
		f.box(Vector3(width, 0.07, depth * 0.25 - 0.012), Vector3(0, top - 0.035, z), wood, Vector3.ZERO, "wood")
		for side in [-1.0, 1.0]:
			f.box(Vector3(0.034, 0.006, 0.034), Vector3(side * post, top, z), EDGE, Vector3.ZERO, "steel")
	for k in boards:
		var h := (k - (boards - 1) * 0.5) * 0.122
		var color := OAK.lerp(WEAR, 0.08 * (boards - k))
		f.box(Vector3(width, 0.11, 0.05), pivot + tx * Vector3(0, h, 0), color, tilt, "wood")
		for side in [-1.0, 1.0]:
			var p := pivot + tx * Vector3(post * side, h, -0.026)
			f.box(Vector3(0.035, 0.036, 0.007), p, BRASS, tilt, "steel")
	for side in [-1.0, 1.0]:
		var x: float = post * side
		var anchor := pivot + tx * Vector3(x, -0.084, 0.047)
		f.box(Vector3(0.068, 0.608 if plaza else 0.49, 0.047), anchor, IRON, tilt, "steel")
		f.box(Vector3(0.085, 0.073, depth + 0.025), Vector3(x, top - 0.107, 0.014), IRON, Vector3.ZERO, "steel")
		if plaza:
			# The plaza seats stand on solid plinths.
			f.box(Vector3(0.13, 0.386, 0.61), Vector3(x, 0.222, 0), IRON, Vector3.ZERO, "steel")
		else:
			for end in [-1.0, 1.0]:
				f.box(Vector3(0.061, 0.35, 0.055), Vector3(x, 0.201, 0.158 * end), IRON, Vector3.ZERO, "steel")
			f.box(Vector3(0.136, 0.059, 0.497), Vector3(x, 0.035, 0), INK, Vector3.ZERO, "steel")
	f.box(Vector3(width - 0.224, 0.064, 0.072), Vector3(0, top - 0.136, 0), EDGE, Vector3.ZERO, "steel")
	return f.bake()


static func planter(plaza := false) -> ArrayMesh:
	var f := Finish.new()
	var r := 0.55 if plaza else 0.6
	if not plaza:
		f.box(Vector3(1.2, 0.6, 1.2), Vector3(0, 0.3, 0), Color("6e6961"), Vector3.ZERO, "concrete")
	f.box(Vector3(2 * r - 0.1, 0.051, 2 * r - 0.1), Vector3(0, 0.622, 0), Color("433328"), Vector3.ZERO, "dirt")
	for i in 4:
		var rot := Vector3(0, i * PI / 2.0, 0)
		var tx := Basis.from_euler(rot)
		f.box(Vector3(2 * r - 0.054, 0.078, 0.117), tx * Vector3(0.058, 0.631, r - 0.027), EDGE, rot, "steel")
		f.box(Vector3(2 * r, 0.053, 0.036), tx * Vector3(0, 0.5, r), IRON, rot, "steel")
		for x in [-0.72, 0.72]:
			f.box(Vector3(0.082, 0.42, 0.038), tx * Vector3(x * r, 0.321, r + 0.014), IRON, rot, "steel")
			for y in [0.158, 0.481]:
				f.box(Vector3(0.033, 0.034, 0.021), tx * Vector3(x * r, y, r + 0.037), BRASS, rot, "steel")
	return f.bake()


## Each rosette has an outer fan and a taller new shoot. Fold the leaves
## about the midrib, shade the base and let the tips catch light on both
## sides. Three profiles replace the repeated ball silhouette.
static func _rosette(m, origin: Vector3, radius: float, angle: float, kind: int, tint: float) -> void:
	var ink: Color = LEAVES[kind].lightened(tint)
	for i in 17:
		var u := float(i) / 16.0
		var fwd := Vector3.RIGHT.rotated(Vector3.UP, angle + i * 2.39996)
		var side := Vector3.UP.cross(fwd) * radius * (0.173 + 0.05 * cos(i * 4.25))
		var reach := radius * (1.25 - 0.99 * u) * (0.9 + 0.13 * sin(i * 2.3))
		var h := radius * (0.79 + u * (1.28 + 0.36 * kind)) * (1.0 + 0.14 * sin(i + angle))
		var foot := origin + fwd * radius * 0.08
		var mid := foot + fwd * reach * 0.46 + Vector3.UP * (h * 0.78)
		var tip := foot + fwd * reach + Vector3.UP * (h * (0.54 + 0.46 * u))
		var root := foot - fwd * 0.024
		var ridge := mid + Vector3.UP * 0.031 - fwd * 0.027
		var tone := ink.darkened(0.31 - u * 0.25 + 0.063 * sin(i * 3.7))
		for sign_side in [-1.0, 1.0]:
			var edge: Vector3 = mid + side * sign_side
			var a: Vector3 = edge if sign_side > 0 else ridge
			var b: Vector3 = ridge if sign_side > 0 else edge
			m._tri(root, a, b, (b - root).cross(a - root).normalized(), tone)
			m._tri(tip, b, a, (a - tip).cross(b - tip).normalized(), tone.lightened(0.13))


static func plants(kind: int, rng: RandomNumberGenerator = null) -> ArrayMesh:
	var m := WorldGen._Geo.new()
	for i in 3:
		var radius := 0.265 + 0.043 * cos(i + kind)
		var origin := Vector3.RIGHT.rotated(Vector3.UP, 2.094 * i + kind) * 0.176
		var tint := 0.036 * i
		if rng != null:
			# Retain the plaza's four random samples per plant so nearby
			# decor and ambient events see the same stream as before.
			radius = rng.randf_range(0.235, 0.309)
			origin = Vector3(rng.randf_range(-0.16, 0.16), 0, rng.randf_range(-0.16, 0.16))
			tint = rng.randf_range(0.0, 0.09)
		_rosette(m, origin + Vector3.UP * 0.631, radius, 1.2 * i + kind, kind, tint)
	return _leaves(m)


static func island() -> ArrayMesh:
	var m := WorldGen._Geo.new()
	# The narrow beds leave the lamp footing in the middle clear.
	for sign_side in [-1.0, 1.0]:
		for i in 3:
			var origin := Vector3(sign_side * (0.334 + i * 0.241), 0.542, 0.039 * (i - 1))
			_rosette(m, origin, 0.172 + 0.028 * i, sign_side + i * 1.82, i, 0.04)
	return _leaves(m)


static func _leaves(m: WorldGen._Geo) -> ArrayMesh:
	if _foliage == null:
		_foliage = StandardMaterial3D.new()
		_foliage.vertex_color_use_as_albedo = true
		_foliage.vertex_color_is_srgb = true
		_foliage.roughness = 0.95
		_foliage.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m.to_mesh(_foliage)


static func bin() -> ArrayMesh:
	var f := Finish.new()
	f.cyl(0.221, 0.78, Vector3(0, 0.436, 0), Color("365541"), Vector3.ZERO, "paint", 0.256)
	for h in [0.091, 0.783]:
		f.cyl(0.236 if h < 0.5 else 0.269, 0.048, Vector3(0, h, 0), IRON)
	for i in 12:
		var rot := Vector3(0, i * PI / 6.0, 0)
		f.box(Vector3(0.022, 0.606, 0.027), Basis.from_euler(rot) * Vector3(0, 0.437, 0.238),
			Color("4e6654"), Vector3(0.043, rot.y, 0))
	f.cyl(0.225, 0.097, Vector3(0, 0.059, 0), INK)
	f.cyl(0.273, 0.078, Vector3(0, 0.85, 0), EDGE, Vector3.ZERO, "steel", 0.224)
	f.cyl(0.167, 0.021, Vector3(0, 0.889, 0), INK)
	f.box(Vector3(0.172, 0.092, 0.018), Vector3(0, 0.631, 0.26), BRASS)
	return f.bake()
