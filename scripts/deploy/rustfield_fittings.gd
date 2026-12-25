extends RefCounted
## Small permanent fittings, grouped by material into one static mesh per bay.

const Works := preload("res://scripts/deploy/rustfield_worksites.gd")
const COAL := Color("252827")
const IRON := Color("605e54")
const RUST := Color("77452e")
const CREAM := Color("ad9870")
const AMBER := Color("9f7740")
const CRIMSON := Color("80432c")
const CONCRETE := Color("665e52")


static func build(parent: Node3D, id: String, rig: Dictionary, strips := PackedVector3Array()) -> void:
	var g := WorldGen._Geo.new()
	if id in ["scrap_hills", "crusher_heap"]:
		_rails(g, id == "crusher_heap")
		# Road drift can cross the ends of the bed. The safety bars should
		# follow the gravel, even where the equipment faces a curved road.
		for material in ["steel", "paint"]:
			Works.Wear.follow_verge(g.use(material), 0, parent.transform, strips)
	elif id == "container_port":
		_strokes(g, -0.4, 1.65, 2.55, AMBER)
	elif id == "old_foundry":
		_drain(g, -2.58, 0.80, 3.5)
	else:
		for s in [-1.0, 1.0]:
			# The left Pike lamp guards the permanent pit.
			if id == "pike_street" and s < 0:
				continue
			var foot := Vector3(s * 2.63, 0, 1.68)
			if id == "redline_row" and s > 0:
				foot = Vector3(1.23, 0.166, 1.68)  # left curb of the old stop lane
			_post(g, foot, CRIMSON if id == "redline_row" else AMBER)
		if id == "redline_row":
			_boom(g)
		elif id == "rust_town":
			_conduits(g)
	Works.attached(g, id, rig)
	var mesh := MeshInstance3D.new()
	mesh.name = "SiteWorks"
	mesh.set_meta("no_auto_surface", true)
	mesh.mesh = g.to_mesh(func(f: String) -> Material: return SurfaceMats.family(f, false))
	mesh.visibility_range_end = 74.0
	parent.add_child(mesh)


# The resolver has surveyed each bay and its 3.8 m front aisle. Only flush
# repairs, scuffs and grates (<4 cm) extend into that driving lane. Long
# service connections require separate clearance against the actual layout.
static func aprons(world: Node3D, sites: Dictionary, info := {}, layouts := {}) -> Node3D:
	# A same-frame pack reload can precede the queued removal of the
	# former layer. Never leave a second set of coincident floor meshes.
	var previous := world.get_node_or_null("ServiceAprons")
	if previous and previous.is_queued_for_deletion():
		previous.free()
	var root := Node3D.new()
	root.name = "ServiceAprons"
	root.set_meta("draw_lod", false)
	world.add_child(root)
	var strips: PackedVector3Array = world.get_meta("yard_windrows", PackedVector3Array())
	for id in sites:
		var g := WorldGen._Geo.new()
		if id in ["rust_town", "pike_street", "vault_works", "redline_row"]:
			_pad(g, id)
		match id:
			"rust_town":
				_cable_trench(g)
			"pike_street":
				_valve_chamber(g)
			"vault_works":
				_bunker(g, sites[id].get("open_vault", false))
			"redline_row":
				_inspection(g)
		if id == "scrap_hills":
			# The two lamp posts belong to the permanent bed.
			_post(g, Vector3(-2.23, 0, 1.74), AMBER)
			_post(g, Vector3(2.32, 0, 2.73), AMBER)
		if layouts.has(id):
			Works.permanent(g, id, sites[id], layouts[id], info, strips)
		var item := g.commit(root, func(f: String) -> Material: return SurfaceMats.family(f, false), id)
		if not item:
			continue
		item.transform = sites[id].frame
		item.set_meta("no_auto_surface", true)
		if id == "container_port":
			# Flat tyre wear and inset rails never cast a raised silhouette.
			item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		item.visibility_range_end = 162.0 if id == "vault_works" else 92.0
	return root


static func _box(g, p: Vector3, size: Vector3, col: Color, tilt := 0.0) -> void:
	g.box(Transform3D(Basis(Vector3.BACK, tilt), p), size, col, true)


static func _pipe(g, a: Vector3, b: Vector3, r: float, col: Color) -> void:
	var axis := (b - a).normalized()
	var frame := Basis(Quaternion(Vector3.UP, axis))
	g.cyl(Transform3D(frame, (a + b) * 0.5), r, r, a.distance_to(b), col, 10)


static func _strokes(g, x: float, z: float, width: float, color: Color) -> void:
	g.use("paint")
	for side in [-1, 1]:
		var cx: float = x + side * width
		for j in range(10):
			var patch := 0.13 if j in [2, 6] else 0.27
			var edge := z - j * 0.33
			# Worn breaks interrupt the stripe at the larger tread marks.
			var chip := 0.012 * posmod(j * 7 + int(side), 4)
			g.quad(cx - 0.047 + chip, edge + chip, cx + 0.047, edge + patch, 0.013,
				color.lerp(RUST, 0.19 * (j % 3)).darkened(0.08 * (j % 4)))
		for j in range(3):
			var a: float = cx - side * (0.14 + j * 0.29)
			g.quad(a - 0.13, z + 0.27, a + 0.13, z + 0.36, 0.014, color)


static func _drain(g, x: float, z: float, width: float, grime := 0.0) -> void:
	g.use("steel")
	_box(g, Vector3(x, 0.013, z), Vector3(width, 0.018, 0.33), COAL.darkened(grime))
	for side in [-1, 1]:
		_box(g, Vector3(x, 0.027, z + side * 0.14), Vector3(width, 0.025, 0.035), IRON.darkened(grime * 0.43))
	var count := floori(width / 0.108)
	for i in count:
		_box(g, Vector3(x + (i + 0.5) * width / count - width * 0.5, 0.023, z),
			Vector3(0.032, 0.023, 0.255), (RUST if i % 7 == 0 else IRON).darkened(grime * (0.31 + 0.082 * (i % 4))))


# Stain the concrete itself. No decal surface or transparent draw.
# The machine runners sit over two oil tracks. Rust spreads from
# the post sockets and a dusty rim remains along the outer slabs.
static func _stained_tile(g, x: float, z: float, base: Color) -> void:
	const CELLS := 6
	for i in CELLS:
		for j in CELLS:
			var u := x - 0.897 + i * 1.794 / CELLS
			var v := z - 1.244 + j * 2.488 / CELLS
			g.quad(u, v, u + 1.794 / CELLS, v + 2.488 / CELLS, 0.007, base)
			for k in range(g.v.size() - 6, g.v.size()):
				var p: Vector3 = g.v[k]
				var patch := 0.5 + 0.5 * sin(p.x * 7.1 + p.z * 1.8) * cos(p.z * 5.7)
				var line := absf(absf(p.x) - 1.61)
				var runners := (1.0 - smoothstep(0.10, 0.71, line)) * (1.0 - smoothstep(1.0, 1.9, absf(p.z + 0.3)))
				var hull := (1.0 - smoothstep(1.72, 2.57, absf(p.x))) * (1.0 - smoothstep(0.81, 1.65, absf(p.z + 0.33)))
				var foot := Vector2(absf(p.x) - 2.63, p.z - 1.68)
				var rust := 1.0 - smoothstep(0.08, 0.59 + 0.21 * patch, foot.length())
				var oil := (0.21 * hull + 0.36 * runners + 0.38 * rust) * (0.75 + 0.25 * patch)
				g.c[k] = base.lerp(RUST, 0.66 * rust).darkened(oil + 0.085 * patch)


static func _pad(g, id: String) -> void:
	g.use("concrete")
	for i in range(-2, 3):
		for j in [-1, 1]:
			var x := i * 1.82
			var z: float = j * 1.255
			var stone := Color("684836") if id == "redline_row" else CONCRETE
			_stained_tile(g, x, z, stone.darkened(0.04 * abs(i + j)))
	if id != "redline_row":
		_strokes(g, 0.0, 1.49, 2.57, AMBER)
		if id != "pike_street":
			_drain(g, 0.0, 2.205, 4.75, 0.61 if id == "vault_works" else 0.0)
	g.use("concrete")
	for i in 5:
		var c := CREAM.lerp(CONCRETE, 0.39 + 0.09 * (i % 3))
		_box(g, Vector3((i - 2) * 1.86, 0.063, -2.66), Vector3(1.82, 0.145, 0.35), c)
	for side in [-1.0, 1.0]:
		if side > 0 and id == "redline_row":
			continue
		for j in 3:
			var c := CREAM.lerp(CONCRETE, 0.44 + 0.11 * j)
			_box(g, Vector3(4.664 * side, 0.067, -1.81 + j * 1.39), Vector3(0.34, 0.16, 1.35), c)


static func _post(g, p: Vector3, accent: Color) -> void:
	g.use("steel")
	_box(g, p + Vector3.UP * 0.04, Vector3(0.33, 0.08, 0.33), IRON)
	for x in [-0.12, 0.12]:
		for z in [-0.12, 0.12]:
			_pipe(g, p + Vector3(x, 0.08, z), p + Vector3(x, 0.115, z), 0.024, COAL)
	g.use("paint")
	var start: int = g.v.size()
	_pipe(g, p + Vector3.UP * 0.075, p + Vector3.UP * 1.14, 0.11, accent)
	for i in range(start, g.v.size()):
		var v: Vector3 = g.v[i] - p
		var scuff := 0.14 + 0.12 * sin(v.x * 58.0 + v.z * 72.0)
		var scale := 1.0 - smoothstep(0.0, 1.0, v.y)
		g.c[i] = accent.lerp(RUST, scuff + 0.48 * scale).darkened(0.34 * scale)
	for h in [0.24, 0.54, 0.84]:
		_pipe(g, p + Vector3.UP * h, p + Vector3.UP * (h + 0.145), 0.113, COAL.lerp(RUST, 0.37 * (1.0 - h)))
	_pipe(g, p + Vector3.UP * 1.024, p + Vector3.UP * 1.091, 0.113, CREAM)
	_pipe(g, p + Vector3.UP * 1.14, p + Vector3.UP * 1.178, 0.115, IRON)


static func _boom(g) -> void:
	g.use("steel")
	_box(g, Vector3(4.06, 0.64, 0.09), Vector3(0.63, 1.28, 0.68), COAL)
	_box(g, Vector3(4.06, 1.30, 0.09), Vector3(0.69, 0.1, 0.74), IRON)
	g.use("paint")
	_box(g, Vector3(4.06, 0.57, 0.44), Vector3(0.51, 0.91, 0.035), CRIMSON)
	_box(g, Vector3(3.19, 1.13, 0.57), Vector3(2.53, 0.17, 0.12), CREAM)
	for i in 6:
		_box(g, Vector3(2.13 + i * 0.391, 1.13, 0.57), Vector3(0.187, 0.171, 0.125), CRIMSON)
	_pipe(g, Vector3(4.06, 1.13, 0.43), Vector3(4.06, 1.13, 0.72), 0.16, COAL)


# Cast cheek walls run up either side of the 4.80 m wide, 4.26 m high
# lock. Leave the left skid envelope (x < -3.09) completely open.
static func _bunker(g, hollow := false) -> void:
	var stone := Color("887762")
	g.use("concrete")
	if hollow:   # room for the strongroom of VaultRoom
		_box(g, Vector3(0, 2.34, -2.85), Vector3(5.82, 4.68, 0.098), stone.darkened(0.19))
		_box(g, Vector3(0, 4.43, -2.085), Vector3(5.82, 0.50, 1.432), stone.darkened(0.19))
		for side in [-1.0, 1.0]:
			_box(g, Vector3(side * 2.45, 2.09, -2.085), Vector3(0.92, 4.18, 1.432), stone.darkened(0.19))
	else:
		_box(g, Vector3(0, 2.34, -2.134), Vector3(5.82, 4.68, 1.53), stone.darkened(0.19))
	_box(g, Vector3(0, 4.677, -1.004), Vector3(6.13, 0.594, 3.73), stone)
	_box(g, Vector3(0, 5.068, -1.012), Vector3(6.22, 0.214, 3.829), stone.darkened(0.28))
	for side in [-1.0, 1.0]:
		var x: float = side * 2.73
		for i in 4:
			var depth := 2.63 - 0.193 * i
			_box(g, Vector3(x, 0.56 + 1.093 * i, depth * 0.5 - 1.42),
				Vector3(0.59, 1.068, depth), stone.darkened(0.059 * ((i + 1) % 3)))
		_box(g, Vector3(x, 0.31, 0.07), Vector3(0.668, 0.621, 2.69), stone.darkened(0.33))
	# An asymmetric service wing and conduits on the unoccupied side.
	for i in 3:
		_box(g, Vector3(3.802, 0.677 + i * 1.326, -1.54), Vector3(1.778, 1.295, 2.572),
			stone.darkened(0.079 * (i + 1)))
	_box(g, Vector3(3.83, 4.12, -1.497), Vector3(1.941, 0.245, 2.794), stone)
	g.use("steel")
	_box(g, Vector3(0, 4.351, 0.593), Vector3(5.113, 0.135, 0.397), COAL)
	_box(g, Vector3(0, 4.74, 0.863), Vector3(6.143, 0.261, 0.109), IRON)
	for side in [-1.0, 1.0]:
		_box(g, Vector3(side * 2.474, 2.21, 0.254), Vector3(0.137, 4.411, 0.793), COAL)
		_box(g, Vector3(side * 2.753, 2.494, 0.929), Vector3(0.211, 3.743, 0.257), RUST, side * 0.037)
		for i in 5:
			var x: float = (0.634 * i + 0.388) * side
			_pipe(g, Vector3(x, 4.745, 0.892), Vector3(x, 4.745, 0.962), 0.072, RUST)
		for y in [1.27, 2.42, 3.63, 4.21]:
			_box(g, Vector3(side * 2.729, y, 0.828), Vector3(0.58, 0.138, 0.687), IRON)
	# A bank of risers held by steel cross-straps on the outer return.
	for i in 3:
		var x := 3.368 + i * 0.432
		_pipe(g, Vector3(x, 0, 0.144), Vector3(x, 2.283, 0.144), 0.131, RUST if i == 1 else IRON)
		_pipe(g, Vector3(x, 2.29, 0.17), Vector3(x, 2.29, -0.291), 0.147, IRON)
		for y in [0.32, 1.851]:
			_pipe(g, Vector3(x, y, 0.144), Vector3(x, y + 0.105, 0.144), 0.174, COAL)
	for y in [0.645, 1.69]:
		_box(g, Vector3(3.804, y, 0.052), Vector3(1.549, 0.153, 0.691), IRON)
	_box(g, Vector3(3.814, 3.255, -0.218), Vector3(1.43, 1.118, 0.14), COAL)
	for i in 5:
		_box(g, Vector3(3.814, 2.892 + i * 0.193, -0.056), Vector3(1.337, 0.073, 0.22), IRON)
	# Flush access to the buried supply below the pipe bank. The covers
	# follow the checked aisle and stop before its boundary.
	g.use("concrete")
	for j in 3:
		var z := 2.497 + j * 1.237
		g.quad(2.45, z, 4.621, z + 1.216, 0.013, Color("594538").darkened(0.056 * j))
		_lid(g, 3.569, z + 0.622, 0.731, 0.503, IRON.lerp(RUST, 0.336 * j))
		g.use("concrete")
	for i in 5:
		_box(g, Vector3(2.331, 0.027, 2.654 + i * 0.726), Vector3(0.123, 0.015, 0.438), CONCRETE)


static func _conduits(g) -> void:
	for x in [-0.28, 0.28]:
		g.use("steel")
		_pipe(g, Vector3(x, 0.07, 0.72), Vector3(x, 0.07, 1.88), 0.064, COAL)
		for z in [1.33, 1.67]:
			_pipe(g, Vector3(x, 0.07, z), Vector3(x, 0.07, z + 0.047), 0.077, IRON)
	_box(g, Vector3(0, 0.082, 1.914), Vector3(1.15, 0.15, 0.25), RUST)


static func _main(g) -> void:
	g.use("paint")
	for z in [-0.75, 0.112]:
		var p := Vector3(-3.48, 0.81, z)
		_pipe(g, p - Vector3.UP * 0.81, p, 0.185, Color("89765b"))
		_pipe(g, p, p + Vector3.RIGHT, 0.187, Color("7e8677"))
		for i in [0.25, 0.82]:
			var base: Vector3 = p + Vector3.RIGHT * i
			_pipe(g, base, base + Vector3.RIGHT * 0.094, 0.258, Color("ac5935"))
			_pipe(g, base, base + Vector3.RIGHT * 0.029, 0.268, CREAM)


# A ground-level lid with rim, recessed pull slots and mismatched
# fasteners. It is part of the pavement mesh, never a loot target.
static func _lid(g, x: float, z: float, w: float, d: float, color: Color) -> void:
	g.use("steel")
	g.quad(x - w, z - d, x + w, z + d, 0.021, COAL)
	g.quad(x - w + 0.052, z - d + 0.052, x + w - 0.052, z + d - 0.052, 0.024, color)
	for side in [-1.0, 1.0]:
		var edge: float = x + side * (w - 0.17)
		g.quad(edge - 0.045, z - 0.106, edge + 0.045, z + 0.106, 0.027, COAL)
		for end in [-1.0, 1.0]:
			var p := Vector3(edge, 0.025, z + end * (d - 0.134))
			_pipe(g, p, p + Vector3.UP * 0.011, 0.048, RUST)


# Rows of cable trough covers lead from the switchgear to the edge of
# the checked apron. Left and right shoulders are different old pours.
static func _cable_trench(g) -> void:
	g.use("concrete")
	for i in 3:
		var z := 2.489 + i * 1.321
		g.quad(-2.43, z, -0.77, z + 1.29, 0.015, CONCRETE.lerp(IRON, 0.17 + 0.258 * i))
		g.quad(0.77, z, 2.43, z + 1.29, 0.015, CONCRETE.lerp(CREAM, 0.128 * (i % 2)))
	for i in 5:
		_lid(g, 0, 2.899 + i * 0.812, 0.748, 0.39, IRON.lerp(RUST, 0.17 * (i % 4)))
	for s in [-1.0, 1.0]:
		g.use("concrete")
		_box(g, Vector3(s * 3.53, 0.058, 2.582), Vector3(1.92, 0.137, 0.298), CONCRETE.lerp(CREAM, 0.54))
		g.use("paint")
		for i in 4:
			_box(g, Vector3(s * (2.82 + i * 0.435), 0.124, 2.582), Vector3(0.177, 0.017, 0.307), AMBER.darkened(i * 0.12))


# Cast perimeter, black sump, flanges and a handwheel on the two old
# inlet mains. Form the recess above the original driveable ground so
# its opening never creates a hole in the navigation or physics floor.
static func _valve_chamber(g) -> void:
	var stone := CONCRETE.lerp(CREAM, 0.57)
	_post(g, Vector3(-2.63, 0, 1.68), AMBER)
	g.use("steel")
	_box(g, Vector3(-3.54, 0.013, -0.152), Vector3(1.947, 0.016, 3.695), COAL.darkened(0.48))
	g.use("concrete")
	for x in [-4.377, -2.802]:
		_box(g, Vector3(x, 0.154, -0.143), Vector3(0.201, 0.325, 3.698), stone)
		_box(g, Vector3(x, 0.316, -0.143), Vector3(0.253, 0.058, 3.714), IRON)
	for z in [-1.807, 1.586]:
		_box(g, Vector3(-3.586, 0.154, z), Vector3(1.442, 0.318, 0.248), stone.darkened(0.147))
	_main(g)
	g.use("paint")
	for z in [-0.75, 0.112]:
		var p := Vector3(-3.48, 0.81, z)
		_pipe(g, p - Vector3.UP * 0.46, p - Vector3.UP * 0.337, 0.257, Color("ba7648"))
		_pipe(g, p - Vector3.RIGHT * 0.1, p + Vector3.RIGHT * 0.107, 0.256, CREAM)
		_pipe(g, p, p + Vector3.UP * 0.416, 0.079, IRON)
		_pipe(g, p + Vector3.UP * 0.223, p + Vector3.UP * 0.301, 0.143, Color("d1b57c"))
		var hub := p + Vector3.UP * 0.46
		for i in 12:
			var a := Basis(Vector3.UP, TAU * i / 12) * Vector3.RIGHT * 0.285
			var b := Basis(Vector3.UP, TAU * (i + 1) / 12) * Vector3.RIGHT * 0.285
			_pipe(g, hub + a, hub + b, 0.043, Color("b45131") if i % 5 else CREAM)
			if i % 3 == 0:
				_pipe(g, hub, hub + a, 0.024, AMBER)
		_pipe(g, hub - Vector3.UP * 0.075, hub + Vector3.UP * 0.077, 0.086, CREAM)
	# Short takeoff from the high line to the sight tube, below the wheel.
	var lead := Vector3(-4.377, 0.81, 0.622)
	_pipe(g, lead, Vector3(-3.49, 0.81, 0.112), 0.073, Color("b48754"))
	_pipe(g, lead, lead + Vector3.UP * 0.491, 0.093, CREAM)
	g.use("steel")
	for i in 7:
		_box(g, Vector3(-3.582, 0.245, 0.547 + 0.133 * i), Vector3(1.44, 0.098, 0.067), IRON)
	# Flush interceptor with a branch down the curb cut. The worn
	# concrete returns sit level with the grate, clear of wheel paths.
	g.use("concrete")
	_box(g, Vector3(-0.24, 0.014, 2.196), Vector3(8.341, 0.029, 0.256), CONCRETE)
	for i in 4:
		_box(g, Vector3(-3.332 + i * 2.077, 0.017, 2.747), Vector3(2.033, 0.035, 0.238), CONCRETE.darkened(i * 0.057))
	g.use("steel")
	_box(g, Vector3(-0.237, 0.012, 2.471), Vector3(8.357, 0.013, 0.375), COAL)
	for i in 63:
		_box(g, Vector3(-4.335 + i * 0.132, 0.026, 2.471), Vector3(0.056, 0.02, 0.324), IRON if i % 6 else RUST)
	for side in [-1.0, 1.0]:
		g.use("concrete")
		for i in 3:
			var x: float = -2.21 + side * 0.796
			g.quad(x - 0.487, 2.875 + i * 1.216, x + 0.487, 4.057 + i * 1.216, 0.016,
				stone.darkened(0.076 * (i + 1) + 0.08 * side))
	g.use("steel")
	g.quad(-2.505, 2.864, -1.915, 6.487, 0.017, COAL)
	for i in 26:
		var z := 2.878 + i * 0.139
		g.quad(-2.509, z, -1.911, z + 0.063, 0.032, IRON if i % 4 else RUST)
	_lid(g, -0.39, 3.57, 0.694, 0.583, IRON)


# The booth's +X side is the old inspection lane. Two wheel tracks, a
# heavily abraded stop bar and capped drains lead back under its boom.
# No traffic arrows, lights or new markers for the one-way Red Yard.
static func _inspection(g) -> void:
	var stone := Color("764f3b")
	g.use("concrete")
	# The last pour crumbles into the adjacent brick. Split the edge
	# sections and tint the wheel tracks into the concrete itself.
	for i in 24:
		var z := -2.443 + i * 0.368
		for j in 18:
			var x := 1.395 + j * 0.188
			var wear := posmod(19 * i + 23 * j + i * j, 31)
			if (j in [0, 17] and wear > 19) or i > 20 + wear % 4:
				continue
			var length := 0.368 - (0.023 if i % 4 == 3 else 0.0)
			var width := 0.188 - (0.019 if j == 8 else 0.0)
			# Sample the wheel turns in the concrete itself. Subdivide only
			# where the two narrow arcs need more than one vertex per slab.
			var parts := 3 if z > 2.976 and (x < 2.49 or (x > 2.726 and x < 4.11)) else 1
			var start: int = g.v.size()
			for iz in parts:
				for ix in parts:
					g.quad(x + ix * width / parts, z + iz * length / parts,
						x + (ix + 1) * width / parts, z + (iz + 1) * length / parts, 0.015, stone)
			for k in range(start, g.v.size()):
				var p: Vector3 = g.v[k]
				var fade := smoothstep(4.01, 6.32, p.z)
				var age := 0.5 + 0.5 * sin(p.x * 7.9 + p.z * 4.38) * cos(p.z * 9.13)
				var base := stone.lerp(CONCRETE, 0.478 + age * 0.26).lerp(Color("5e3d31"), fade)
				g.c[k] = _brake_wear(p, base.darkened(0.072 * age))
	# Splayed curb returns within the reservation, leaving the aisle level.
	for x in [1.232, 4.667]:
		for end in [-1.0, 1.0]:
			var z: float = end * 1.91
			_box(g, Vector3(x, 0.083, z), Vector3(0.307, 0.166, 1.429), CONCRETE.lerp(CREAM, 0.516))
			var angle: float = -end * signf(x - 3.0) * 0.695
			g.box(Transform3D(Basis(Vector3.UP, angle), Vector3(x + signf(3.0 - x) * 0.098, 0.056, z + end * 0.757)),
				Vector3(0.28, 0.116, 0.358), IRON)
	g.use("steel")
	for z in [-1.747, 2.609]:
		_box(g, Vector3(2.963, 0.019, z), Vector3(2.981, 0.018, 0.414), COAL)
		for i in 22:
			_box(g, Vector3(1.526 + i * 0.136, 0.028, z), Vector3(0.054, 0.02, 0.428), IRON if i % 6 else RUST)
	g.use("paint")
	for i in 16:
		var x := 1.572 + i * 0.179
		var chip := 0.069 * ((3 * i) % 4)
		g.quad(x, 3.144 + chip, x + 0.154, 3.513, 0.022, CREAM.lerp(CONCRETE, 0.371 + chip * 2.4))
	for i in 15:
		var z := -2.371 + i * 0.552
		for x in [1.578, 4.339]:
			if i < 13 and i % 5 != 3:
				g.quad(x, z, x + 0.115, z + 0.363, 0.022, AMBER.darkened(0.087 * (i % 4)))
	_lid(g, -2.147, 2.735, 1.246, 0.61, IRON)


static func _brake_wear(p: Vector3, stone: Color) -> Color:
	var t := clampf((p.z - 3.595) / 3.026, 0.0, 1.0)
	var center := 2.953 - t * t * (0.264 + 0.314 * t)
	var distance := absf(absf(p.x - center) - 0.818)
	var chips := sin(28.31 * p.z + p.x * 12.513) * cos(10.82 * p.z - p.x * 21.245)
	var pressure := 1.0 - smoothstep(0.046, 0.265 + 0.061 * chips, distance)
	var stop := smoothstep(2.556, 3.546, p.z) * (1.0 - smoothstep(4.51, 6.51, p.z))
	return stone.darkened(pressure * (0.227 + 0.31 * stop) * (0.838 + 0.263 * chips))


static func _rails(g, red: bool) -> void:
	g.use("steel")
	for side in [-1, 1]:
		var x: float = side * 1.60
		var toe := 0.559 if red else 0.845
		_box(g, Vector3(x, 0.04, (2.835 + toe) * 0.5), Vector3(0.22, 0.08, 2.835 - toe), RUST)
		for j in 5:
			_box(g, Vector3(x, 0.085, 1.19 + j * 0.38), Vector3(0.31, 0.067, 0.077), IRON)
	g.use("paint")
	for i in range(-4, 5):
		_box(g, Vector3(i * 0.31, 0.022, 2.57), Vector3(0.19, 0.022, 0.31), AMBER if i % 2 else COAL)
	if red:
		_post(g, Vector3(-2.23, 0, 1.74), CRIMSON)


# Reuse one mesh per type across all the generated landmarks, including
# secondary stacks and cranes. The first horizontal braces are above traffic.
static func landmarks(parent: Node3D, marks: Array) -> void:
	var cache := {}
	for mark in marks:
		var label := String(mark.name).trim_suffix(" 2").trim_suffix(" 3")
		var kind := ""
		if label.ends_with(" Water Tower"):
			kind = "Tower"
		elif label in ["Scrap Hills Crane", "Crusher Heap Crane"]:
			kind = "Crane"
		elif label in ["Old Foundry Smokestack", "Vault Works Smokestack"]:
			kind = "Stack"
		elif label == "Container Port Gantry":
			kind = "Gantry"
		else:
			continue
		if not cache.has(kind):
			var g := WorldGen._Geo.new()
			match kind:
				"Tower":
					_truss(g, 3.0, 4.0, 5.0, 2)
					_catwalk(g, 14.91, 4.1, 4.98)
					_ladder(g, Vector3(0, 4.05, 5.14), 11.81, 2.15, 5.0)
				"Crane":
					_truss(g, 0.90, 5.0, 3.0, 6)
					_catwalk(g, 11.0, 1.41, 2.00)
					_ladder(g, Vector3(0, 5.0, 2.17), 6.95, 1.28, 3.0)
				"Stack":
					_catwalk(g, 13.28, 2.35, 3.24)
					_ladder(g, Vector3(0, 5.0, 3.40), 9.2, 1.15)
					for y in [7.1, 10.9, 16.2]:
						_band(g, y, 2.64 - (y - 5.0) * 0.018)
				"Gantry":
					for side in [-1, 1]:
						_ladder(g, Vector3(10 * side, 3.75, 5.23), 14.88, 0.31)
			cache[kind] = g.to_mesh(func(f: String) -> Material: return SurfaceMats.family(f, false))
		var detail := MeshInstance3D.new()
		detail.name = kind + "Steelwork"
		detail.position = mark.pos
		detail.set_meta("no_auto_surface", true)
		detail.set_meta("landmark", mark.name)
		detail.mesh = cache[kind]
		detail.visibility_range_end = 117.0
		parent.add_child(detail, true)


static func _truss(g, half: float, start: float, height: float, levels: int) -> void:
	g.use("steel")
	for face in 4:
		var side := Basis(Vector3.UP, face * PI * 0.5)
		for i in levels:
			var y := start + height * i
			var span := half * (1.0 if i % 2 else -1.0)
			var a := side * Vector3(span, y + 0.05, half)
			var b := side * Vector3(-span, y + height - 0.05, half)
			_pipe(g, a, b, 0.077, IRON)
			if half > 1.0:
				_pipe(g, a + Vector3.UP * (height - 0.1), b - Vector3.UP * (height - 0.1), 0.057, RUST)
			g.box(Transform3D(side, a + side.z * (0.24 if half > 1.0 else 0.13)), Vector3(0.33, 0.49, 0.08), COAL, true)


static func _band(g, y: float, radius: float) -> void:
	g.use("steel")
	for i in 24:
		var side := Basis(Vector3.UP, TAU * i / 24.0)
		g.box(Transform3D(side, side.z * radius + Vector3.UP * y), Vector3(radius * 0.27, 0.22, 0.13), COAL, true)
		if i % 4 == 0:
			g.box(Transform3D(side, side.z * (radius + 0.09) + Vector3.UP * y), Vector3(0.22, 0.29, 0.13), RUST, true)


static func _catwalk(g, y: float, inner: float, outer: float) -> void:
	var centre := (inner + outer) * 0.5
	var width := outer - inner
	for i in 24:
		var side := Basis(Vector3.UP, TAU * i / 24.0)
		var p := side.z * outer + Vector3.UP * y
		var q := Basis(Vector3.UP, TAU * (i + 1) / 24.0).z * outer + Vector3.UP * y
		g.use("steel")
		g.box(Transform3D(side, side.z * centre + Vector3.UP * y), Vector3(outer * 0.268, 0.12, width),
			IRON.darkened(0.07 * (i % 3)), true)
		if i % 2 == 0:
			_pipe(g, p, p - side.z * (width + 0.19) - Vector3.UP * 0.77, 0.061, RUST)
			_pipe(g, p, p + Vector3.UP * 1.03, 0.046, COAL)
		if i == 0 or i == 23:
			continue
		_pipe(g, p + Vector3.UP * 0.49, q + Vector3.UP * 0.49, 0.029, IRON)
		g.use("paint")
		_pipe(g, p + Vector3.UP, q + Vector3.UP, 0.042, AMBER)


static func _ladder(g, origin: Vector3, height: float, bracket: float, spacing := 2.4) -> void:
	g.use("steel")
	for x in [-0.32, 0.32]:
		var rail: Vector3 = origin + Vector3.RIGHT * x
		_box(g, rail + Vector3.UP * height * 0.5, Vector3(0.055, height, 0.083), IRON)
		for i in range(ceili(height / spacing)):
			_box(g, rail + Vector3(0, i * spacing, -bracket * 0.5), Vector3(0.07, 0.10, bracket), COAL)
	for i in floori((height - 0.8) / 0.32):
		var p := origin + Vector3.UP * (0.18 + 0.32 * i)
		_box(g, p, Vector3(0.65, 0.037, 0.052), RUST if i % 6 == 0 else IRON)
	g.use("paint")
	var hoops := floori((height - 1.6) / 1.35)
	for j in 8:
		var a := Vector3(-cos(j * PI / 8), 0, sin(j * PI / 8)) * 0.49
		var b := Vector3(-cos((j + 1) * PI / 8), 0, sin((j + 1) * PI / 8)) * 0.49
		for i in hoops:
			var p := origin + Vector3.UP * (1.50 + i * 1.35)
			_pipe(g, p + a, p + b, 0.024, AMBER)
			if j == 0 or j == 7:
				_box(g, p + Vector3.RIGHT * (-0.405 if j == 0 else 0.405), Vector3(0.19, 0.045, 0.045), AMBER)
		if j in [2, 4, 6]:
			_pipe(g, origin + a + Vector3.UP * 1.5, origin + a + Vector3.UP * (1.5 + 1.35 * (hoops - 1)), 0.02, IRON)
