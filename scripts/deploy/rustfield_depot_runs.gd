extends RefCounted
## Surface traces and utility fittings for the four loading and inspection
## sites. All transforms are in metres in the resolved bay, never map XZ.
const Wear := preload("res://scripts/deploy/rustfield_yard_wear.gd")
const Plate := preload("res://scripts/deploy/rustfield_structures.gd")
const INK := Color("2c2824")
const ORE := Color("81462f")
const EDGE := Color("958163")
const BRONZE := Color("977443")
const STONE := Color("706357")
const PLATE := Color("58574c")
const LIME := Color("a29576")


static func attached(g, id: String, rig: Dictionary) -> void:
	g.use("steel")
	if id == "pike_street":
		# Existing intake and return stubs emerge at different depths. Sweep
		# up to the corresponding flange heights on the filter's left riser.
		var filter: Transform3D = rig.pike_filter[0]
		for i in 2:
			var stub := Vector3(-2.741, 0.81, -0.75 if i == 0 else 0.112)
			var target := filter * Vector3(-1.84, 1.014 if i == 0 else 2.261, -0.15)
			var turn := Vector3(stub.x, target.y, stub.z)
			# A bent pipe joins the old mains to each inlet, with a dark
			# gasket and a pair of pale bolted flanges at the machine.
			var along := turn.direction_to(target)
			var bend := 0.161 if i == 0 else 0.246
			var start := turn - Vector3.UP * bend
			var end := turn + along * bend
			var pipe_color := Color("9b7954") if i == 0 else Color("859183")
			g.use("paint")
			Wear.pipe(g, stub, start, 0.121, pipe_color)
			var prev := start
			for j in 4:
				var p := start.bezier_interpolate(start.lerp(turn, 0.55), end.lerp(turn, 0.55), end, (j + 1) * 0.25)
				var cover := prev.direction_to(p) * 0.031
				Wear.pipe(g, prev - cover, p + cover, 0.123, pipe_color)
				prev = p
			Wear.pipe(g, end, target, 0.121, pipe_color)
			var joint := end.lerp(target, 0.43)
			var arm := along.cross(Vector3.UP)
			Wear.pipe(g, joint - along * 0.057, joint + along * 0.057, 0.194, INK, 12)
			for s in [-1.0, 1.0]:
				var hub: Vector3 = joint + along * (s * 0.061)
				Wear.pipe(g, hub - along * 0.04, hub + along * 0.04, 0.219, Color("b88c56") if s < 0 else LIME, 12)
			for j in 6:
				var bolt := joint + arm.rotated(along, j * TAU / 6.0) * 0.174
				Wear.pipe(g, bolt - along * 0.14, bolt + along * 0.129, 0.033, ORE, 6)
		for y in [1.201, 1.911]:
			var p := Vector3(-2.741, y, 0.112)
			Wear.pipe(g, p, filter * Vector3(-1.84, y, -0.15), 0.045, EDGE, 6)
			Wear.pipe(g, p - Vector3.UP * 0.065, p + Vector3.UP * 0.065, 0.159, ORE)
			Wear.pipe(g, p - Vector3.UP * 0.033, p + Vector3.UP * 0.033, 0.169, Color("e2c18b"))
	elif id == "redline_row":
		# A disused barrier. Only the enclosed cable between these two
		# terminals goes under the old lane. No active gate signal.
		var booth: Transform3D = rig.redline_checkpoint[0]
		var panel := booth * Vector3(2.093, 0.544, 0.476)
		Wear.box(g, panel, Vector3(0.205, 0.409, 0.343), PLATE)
		Wear.pipe(g, panel, Vector3(1.837, 0.54, 0.038), 0.074, ORE)
		for x in [1.837, 3.534]:
			Wear.pipe(g, Vector3(x, 0.026, 0.038), Vector3(x, 0.576, 0.038), 0.072, INK)
			Wear.pipe(g, Vector3(x, 0.064, 0.038), Vector3(x, 0.172, 0.038), 0.112, EDGE)
		Wear.pipe(g, Vector3(3.534, 0.54, 0.038), Vector3(3.817, 0.54, 0.038), 0.073, ORE)
		Wear.box(g, Vector3(4.06, 0.089, 0.09), Vector3(0.81, 0.178, 0.83), PLATE)
		for z in [-0.231, 0.41]:
			for x in [3.732, 4.399]:
				Wear.pipe(g, Vector3(x, 0.165, z), Vector3(x, 0.228, z), 0.062, ORE, 6)
		for y in [0.42, 0.51, 0.6]:
			Wear.box(g, Vector3(4.06, y, 0.468), Vector3(0.382, 0.035, 0.059), INK)
		Wear.pipe(g, Vector3(4.06, 1.13, 0.711), Vector3(4.06, 1.13, 0.75), 0.11, EDGE)
	elif id == "rust_town":
		var deck: Transform3D = rig.town_substation[0]
		for x in [-0.28, 0.28]:
			var socket := deck * Vector3(x, 0.318, 1.049)
			Wear.pipe(g, socket, Vector3(x, 0.07, 0.941), 0.074, ORE)
			Wear.pipe(g, Vector3(x, 0.07, 1.031), Vector3(x, 0.07, 1.162), 0.086, EDGE)
		Wear.box(g, Vector3(0, 0.165, 1.916), Vector3(1.029, 0.077, 0.282), PLATE)
		for x in [-0.401, -0.102, 0.187, 0.426]:
			Wear.pipe(g, Vector3(x, 0.196, 1.923), Vector3(x, 0.226, 1.923), 0.038, EDGE, 6)


static func bay(g, id: String, site: Dictionary, rig: Dictionary, info: Dictionary) -> void:
	match id:
		"redline_row":
			_inspection(g)
		"rust_town":
			_depot(g, site, info)
		"pike_street":
			_filter(g)
		"container_port":
			_freight(g, rig)


static func _inspection(g) -> void:
	# Duct covers between the contactor and pivot. Each strip is bedded
	# in the concrete, with a pair of dull rusted lift tabs.
	g.use("steel")
	for k in 5:
		var x := 1.835 + k * 0.433
		Wear.box(g, Vector3(x, 0.017, 0.038), Vector3(0.417, 0.028, 0.487), PLATE.lerp(ORE, 0.107 * (k % 3)))
		for z in [-0.122, 0.184]:
			g.quad(x - 0.086, z - 0.027, x + 0.086, z + 0.027, 0.034, INK)
	Wear.stain(g.use("concrete"), Vector3(4.009, 0.019, 0.238), Vector2(0.618, 0.892), ORE, STONE, 2.2)
	# Wheel pressure is baked into the concrete. Only the chipped
	# stop paint and the cancellation mark remain as painted geometry.
	g.use("paint")
	for s in [-1.0, 1.0]:
		# A fractured X instead of road arrows or fresh traffic lettering.
		for i in 9:
			if i in [2, 6] and s < 0:
				continue
			var x: float = 2.958 + (i - 4) * s * 0.147
			var z := 1.342 + (i - 4) * 0.171
			var col := BRONZE.lerp(STONE, 0.27 + 0.129 * ((i + int(s)) % 4))
			Plate._paint(g, Transform3D(Basis(Vector3.UP, s * 0.71), Vector3(x, 0.021 + s * 0.001, z))
				.rotated_local(Vector3.RIGHT, -PI * 0.5), Vector3.ZERO, 0.186, 0.207, col)
	for i in 21:
		var x := 1.531 + i * 0.138
		var wear := 0.52 + 0.417 * sin(i * 4.428)
		if wear < 0.19:
			continue
		g.quad(x, 2.998 + 0.081 * wear, x + 0.107, 3.144, 0.023, LIME.lerp(STONE, 0.719 * wear))
	# Old stop sockets, surviving beyond the boom on the back approach.
	g.use("steel")
	for x in [1.793, 4.14]:
		Wear.box(g, Vector3(x, 0.027, -1.114), Vector3(0.472, 0.063, 0.41), ORE)
		Wear.pipe(g, Vector3(x, 0.055, -1.114), Vector3(x, 0.087, -1.114), 0.139, INK)
		for i in 3:
			var yaw := i * TAU / 3
			var p := Vector3(x + cos(yaw) * 0.17, 0.055, -1.114 + sin(yaw) * 0.17)
			Wear.pipe(g, p, p + Vector3.UP * 0.054, 0.039, EDGE, 6)


static func _filter(g) -> void:
	_gauge(g)
	# The old mains and their shutoffs remain when the filter is removed.
	# An open grated end lets the two pipes return to the mud trap.
	g.use("steel")
	for x in [-3.841, -3.304]:
		var along := Vector3(x, 0.166, 0.596)
		Wear.pipe(g, Vector3(x, 0, -1.487), Vector3(x, 0.155, -1.487), 0.139, ORE)
		Wear.pipe(g, Vector3(x, 0.155, -1.487), along, 0.091, PLATE)
		for z in [-1.296, -0.071, 0.313]:
			Wear.pipe(g, Vector3(x, 0.16, z), Vector3(x, 0.16, z + 0.068), 0.128, EDGE)
	# A stamped, battered hatch and number plate on the cast front, in
	# place of another luminous UI label.
	Wear.box(g, Vector3(-3.57, 0.184, 1.728), Vector3(0.712, 0.255, 0.086), PLATE)
	Plate._marker(g, Transform3D(Basis(), Vector3(-3.57, 0.191, 1.742)).scaled_local(Vector3(0.872, 0.488, 1)), 2)
	for side in [-1.0, 1.0]:
		for i in 4:
			var x := -3.985 + i * 0.281
			g.quad(x, 1.484 + side * 0.029, x + 0.128, 1.539 + side * 0.029, 0.319, BRONZE if i % 2 else INK)
	# Irregular dry mineral fan, iron leaching at the inlet, crust around
	# the drain. The low grating and inspection lens both remain exposed.
	g.use("concrete")
	var oxide := Color("553e32")
	var chalk := Color("9d8c72")
	var edge := Color("62594d")
	Wear.runoff(g, Vector3(-3.448, 0.013, 1.879), Vector2(0.803, 0.191), chalk, edge, 1.715)
	Wear.stain(g, Vector3(-2.667, 0.016, 1.773), Vector2(0.395, 0.321), oxide, edge, 2.403)
	Wear.stain(g, Vector3(-2.295, 0.013, 1.242), Vector2(0.45, 0.799), oxide, edge, 3.234)
	for i in 5:
		var x := -3.773 + 0.431 * i
		var p := Vector3(x, 0.032, 2.186)
		Wear.stain(g, p, Vector2(0.305 + 0.057 * cos(i * 2.11), 0.116), oxide.lerp(chalk, 0.138 * i), edge, i * 1.524)
	for s in [-1.0, 1.0]:
		var p := Vector3(-2.21 + 0.527 * s, 0.021, 3.614)
		Wear.runoff(g, p, Vector2(0.338, 0.868), chalk.lerp(oxide, 0.45 + 0.29 * s), edge, 2.157 * s)
		for k in 9:
			var t := p + Vector3((0.055 + 0.128 * cos(k * 8.59)) * s, -0.016, (k - 3) * 0.197)
			Wear.flake(g, t, Vector3(0.11, 0.031, 0.173), chalk if k % 3 else oxide, k * 1.75)


# Prefer a nearby workshop. Choose an exterior corner of a real building,
# away from its door approaches. Never make a missing district mandatory.
static func depot_wall(frame: Transform3D, buildings: Array) -> Vector3:
	var target := Vector3(4.77, 0.0, 5.336)
	var score := INF
	var inv := frame.affine_inverse()
	for building in buildings:
		if building.district != "Rust Town" or building.type not in ["shed", "shop", "house"]:
			continue
		var size: Vector3 = building.size
		var local := inv * Transform3D(Basis(Vector3.UP, building.rot), building.center)
		var hull := local * AABB(-size * 0.5, size)
		var end_z: float = hull.end.z if local.origin.z < 5.336 else hull.position.z
		var away := signf(5.336 - end_z)
		for x in [hull.position.x + 1.36, hull.end.x - 1.36]:
			var p := Vector3(x, 0, end_z + away * 0.187)
			var span := absf(p.x) + absf(p.z - 5.336)
			if absf(p.x) < 6.1 or span > 57.0 or absf(p.z - 5.336) < 1.33:
				continue
			var cost := span + (18.0 if p.x < 0 else 0.0) + (0.0 if building.type == "shed" else 27.0)
			if cost >= score:
				continue
			var clear := true
			for door in building.doors:
				if (frame * p).distance_to(door) < 3.6:
					clear = false
			if clear:
				score = cost
				target = p
	return target


static func _depot(g, site: Dictionary, info: Dictionary) -> void:
	# The original centre trench enters a T at the penultimate hatch.
	# Its side branch heads for the actual workshop, ducking underground
	# at roads, doors, changing terrain and occupied cells.
	var dest := depot_wall(site.frame, info.get("buildings", []))
	var side := signf(dest.x)
	var start := Vector3(0.748 * side, 0, 5.336)
	var elbow := Vector3(dest.x, 0, start.z)
	g.use("steel")
	_covers(g, site.frame, info, start, elbow, true)
	_covers(g, site.frame, info, elbow, dest, false)
	for i in 3:
		var x := side * (0.866 + i * 0.226)
		Wear.box(g, Vector3(x, 0.028, start.z), Vector3(0.122, 0.016, 0.677), BRONZE)
	# Scuffed junction, paired wheel paths and oxide on both sides of the
	# grate. Do not place ore on the inspection lamp or the centre hatches.
	g.use("concrete")
	for s in [-1.0, 1.0]:
		var a := Vector3(1.438 * s, 0.019, 2.449)
		Wear.stain(g, Vector3(s * 1.034, 0.012, 1.718), Vector2(0.86, 0.316), ORE.darkened(0.22), STONE, 1.903 * s)
		Wear.stain(g, a + Vector3.BACK * 0.387, Vector2(0.531, 0.443), ORE.darkened(0.281), STONE, 0.873 * s)
		Wear.scrub(g, a, a + Vector3.BACK * 1.373, Vector3(1.193 * s, 0.021, 4.094),
			Vector3(3.654 * s, 0.021, 6.513), 0.387, INK, Color("665e52"), 24)
		for k in 4:
			var x: float = (0.407 + k * 0.456) * s
			var p := Vector3(x, 0.024 + 0.001 * k, 2.366 + 0.056 * cos(k * 2.539))
			var tint := ORE.darkened(0.251 + 0.099 * sin(k + s))
			Wear.stain(g, p, Vector2(0.393, 0.274 + 0.072 * sin(k + s)), tint, STONE, k * s)


static func _safe(frame: Transform3D, info: Dictionary, a: Vector3, b: Vector3, off: Vector3) -> bool:
	var nav: Dictionary = info.get("nav", {})
	if nav.is_empty():
		return false
	var grid: PackedByteArray = nav.grid
	for local in [a - off, a + off, b - off, b + off]:
		var p: Vector3 = frame * local
		var x := floori((p.x + nav.half) / nav.cell)
		var z := floori((p.z + nav.half) / nav.cell)
		if x < 0 or z < 0 or x >= nav.nc or z >= nav.nc or grid[z * nav.nc + x] != WorldGen.FREE:
			return false
		if TerrainRelief.is_hole(info, p) or absf(WorldGen.ground_height(info, p)) > 0.009:
			return false
	return true


static func _covers(g, frame: Transform3D, info: Dictionary, start: Vector3, end: Vector3, local_leg: bool) -> void:
	var length := start.distance_to(end)
	if length < 0.5:
		return
	var direction := start.direction_to(end)
	var turn := atan2(direction.x, direction.z)
	var normal := Vector3.UP.cross(direction)
	var count := ceili(length / 1.225)
	var span := length / count
	for i in count:
		var p := start + direction * (i * span)
		var q := p + direction * span
		var mid := (p + q) * 0.5
		if not (local_leg and absf(q.x) < 4.9) and not _safe(frame, info, p, q, normal * 0.47):
			continue
		var col := PLATE.lerp(ORE, 0.119 * (i % 5))
		Wear.box(g, mid + Vector3.UP * 0.01, Vector3(0.914, 0.024, span - 0.005), INK, turn)
		Wear.box(g, mid + Vector3.UP * 0.019, Vector3(0.813, 0.019, span - 0.066), col, turn)
		for s in [-1.0, 1.0]:
			var tab: Vector3 = mid + direction * (s * span * 0.287)
			Wear.box(g, tab + Vector3.UP * 0.028, Vector3(0.178, 0.01, 0.069), INK, turn)


static func _freight(g, rig: Dictionary) -> void:
	var lift: Transform3D = rig.yard_lift[0]
	var load: Transform3D = rig.salvage_pallet[0]
	var freight: Transform3D = rig.freight[0]
	var floor_color: Color = WorldGen._Gen.STYLE_GROUND.containers
	g.use("concrete")
	Wear.stain(g, lift.origin + Vector3.UP * 0.009, Vector2(1.944, 1.88), INK, STONE, 1.742)
	# Two polished runners on the actual container feet and a darker
	# residue below its doors tie the old stack to the same freight lane.
	for s in [-1.0, 1.0]:
		var p := freight * Vector3(s * 1.041, 0.009, 0)
		Wear.box(g, p, Vector3(0.353, 0.027, 6.39), PLATE, freight.basis.get_euler().y)
		Wear.stain(g, freight * Vector3(s * 1.006, 0.011, 3.132), Vector2(0.345, 0.526), ORE, STONE, 0.39 * s)
		var rear := lift * Vector3(s * 0.626, 0.012, -1.704)
		var front := lift * Vector3(s * 0.697, 0.013, 0.118)
		# A loaded turn and two rear wheel scrubs, feathered into dusty
		# concrete before the front service lane ends.
		var exit := Vector3(-3.625, 0.014, 5.933 + s * 0.693)
		Wear.scrub(g, rear, rear + lift.basis.z * 0.71, front - lift.basis.z * 0.76,
			front + lift.basis.z * 0.38, 0.398, INK, floor_color, 13)
		Wear.scrub(g, front + Vector3.UP * 0.003, front + lift.basis.z * 2.952,
			exit + Vector3.RIGHT * 2.723, exit, 0.356, INK, floor_color, 34)
		Wear.scrub(g, rear + Vector3.UP * 0.001, rear - lift.basis.z * 0.962,
			Vector3(3.815 + s * 0.591, 0.013, -1.303), Vector3(3.85 + s * 0.624, 0.015, -3.238), 0.32, Color("4c4841"), floor_color, 17)
		var skid := load * Vector3(s * 0.494, 0.019, 0.096)
		Wear.scrub(g, skid, skid + lift.basis.z * 0.845, skid + lift.basis.z * 1.54,
			skid + lift.basis.z * 2.793, 0.184, Color("785338"), floor_color, 17)
		Wear.scrub(g, skid + lift.basis.x * 0.11, skid + lift.basis.z * 0.904, skid + lift.basis.z * 1.291,
			skid + lift.basis.z * 2.926 + lift.basis.x * 0.067, 0.048, Color("443931"), floor_color, 15)
	# The two rail-side joints are outside the working path. The district's
	# existing weed clumps grow here rather than in front of the forks.
	g.use("steel")
	for s in [-1.0, 1.0]:
		var x: float = 5.309 * s
		Wear.box(g, Vector3(x, 0.004, 0), Vector3(0.386, 0.02, 7.462), INK)
		Wear.box(g, Vector3(x, 0.021, 0), Vector3(0.14, 0.023, 7.462), PLATE)
		for i in 9:
			var z := -3.48 + 0.836 * i
			Wear.box(g, Vector3(x, 0.015, z), Vector3(0.58, 0.024, 0.116), ORE if i % 3 else EDGE)
	for i in 12:
		var x := 1.606 + i * 0.273
		if i in [2, 9]:
			continue
		g.quad(x, 3.541 + 0.029 * (i % 2), x + 0.233, 3.702, 0.015, BRONZE.lerp(STONE, 0.112 * (i % 5)))


# A battered level gauge on the pit curb, facing the inspector. The top
# clamp and the small outfall stay with the chamber when the pump is gone.
static func _gauge(g) -> void:
	var stem := Transform3D(Basis(), Vector3(-4.377, 0.345, 0.68))
	var clay := Color("ae8860")
	var scale := Color("b1a57b")
	var gasket := Color("272621")
	var ivory := Color("f2e5bb")
	var bronze := Color("bd874f")
	g.use("steel")
	Plate._box(g, stem, Vector3(0, 0.045, 0), Vector3(0.304, 0.114, 0.51), PLATE)
	Plate._box(g, stem, Vector3(0, 1.02, 0), Vector3(0.207, 1.916, 0.124), ORE)
	Plate._box(g, stem, Vector3(0, 1.281, 0.094), Vector3(0.474, 1.975, 0.154), PLATE)
	Plate._box(g, stem, Vector3(0, 2.257, 0.134), Vector3(0.49, 0.097, 0.367), ORE)
	# Pale enamel against a dark backing. The float and marker touch the
	# same graduation, visible even when the inspection light is off.
	g.use("paint")
	Plate._paint(g, stem, Vector3(0.082, 1.27, 0.176), 0.263, 1.726, ivory)
	Plate._paint(g, stem, Vector3(-0.133, 1.27, 0.176), 0.165, 1.726, gasket)
	for i in 11:
		var width := 0.223 if i % 2 == 0 else 0.123
		Plate._paint(g, stem, Vector3(0.202 - width * 0.5, 0.471 + 0.16 * i, 0.183),
			width, 0.063 if i % 2 == 0 else 0.039, INK if i < 9 else ORE)
	for y in [0.363, 2.176]:
		Plate._box(g, stem, Vector3(0, y, 0.207), Vector3(0.483, 0.112, 0.102), bronze)
		for x in [-0.173, 0.173]:
			Plate._bolt(g, stem, Vector3(x, y, 0.258), 0.037)
	var tap := stem.origin + Vector3(-0.133, 0.393, 0.236)
	Wear.pipe(g, tap, tap + Vector3.UP * 1.76, 0.053, Color("799287"))
	Wear.pipe(g, tap, tap + Vector3.UP * 0.874, 0.064, Color("d99644"))
	Wear.pipe(g, tap + Vector3.UP * 0.819, tap + Vector3.UP * 0.928, 0.076, ivory)
	Plate._box(g, stem, Vector3(-0.053, 1.271, 0.292), Vector3(0.234, 0.077, 0.027), Color("b74922"))
	for x in [-0.117, 0.117]:
		var p := stem.origin + Vector3(x, 0.095, 0.186)
		Wear.pipe(g, p, p + Vector3.UP * 0.051, 0.033, bronze, 6)
	g.use("steel")
	# Short iron bleed on the side of the numbered hatch, above the old
	# grate. The drip line crosses the lip and breaks up at the slots.
	var neck := Vector3(-3.011, 0.168, 1.664)
	Wear.pipe(g, neck, neck + Vector3.BACK * 0.285, 0.082, ORE)
	Wear.pipe(g, neck + Vector3.BACK * 0.021, neck + Vector3.BACK * 0.105, 0.132, EDGE)
	Wear.pipe(g, neck + Vector3.BACK * 0.274, neck + Vector3.BACK * 0.295, 0.093, PLATE)
	Wear.pipe(g, neck + Vector3.BACK * 0.289, neck + Vector3.BACK * 0.302, 0.062, gasket)
	g.use("concrete")
	Wear.runoff(g, Vector3(-3.086, 0.023, 1.898), Vector2(0.227, 0.167), ORE, clay, 1.881)
	Wear.runoff(g, Vector3(-3.041, 0.036, 2.191), Vector2(0.263, 0.108), clay, scale.darkened(0.205), 4.61)
