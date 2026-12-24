extends RefCounted
## The actual jib angle determines the trolley, lifting cables and scoured
## floor. All pieces join the existing chunk. No placement or collision.

const Wear := preload("res://scripts/deploy/rustfield_yard_wear.gd")
const Plate := preload("res://scripts/deploy/rustfield_structures.gd")
const DUST := Color("ab875f")
const RUST := Color("86482c")
const OCHRE := Color("b18442")
const STEEL := Color("766857")
const IRON := Color("413e37")


static func _boom(m, p: Vector3, along: Vector3, radius: float, height: float) -> void:
	var roof := p + Vector3.UP * height
	var t := Transform3D(Basis(along, Vector3.UP, along.cross(Vector3.UP)), roof)
	m.use("steel")
	for side in [-1.0, 1.0]:
		var z: float = 0.738 * side
		Plate._box(m, t, Vector3(7.22, 0.126, z), Vector3(29.65, 0.189, 0.163), IRON)
		Plate._box(m, t, Vector3(7.22, 1.49, z), Vector3(29.58, 0.144, 0.149), STEEL)
		# Sprung tie rods run from a worn pin at the tower head.
		for x in [-6.87, 11.4, 20.8]:
			var a := t * Vector3(0, 3.61, z * 0.39)
			var b := t * Vector3(x, 1.48, z)
			Wear.pipe(m, a, b, 0.062, IRON, 5)
		# Sloping stiffeners and an occasional replacement strap.
		m.use("paint")
		for k in 10:
			var x := -5.5 + (k + 0.5) * 2.739
			var band := t.translated_local(Vector3(x, 0.81, z))
			var joint := band.rotated_local(Vector3.BACK, 0.429 if k % 2 else -0.429)
			# The original box girder backs each painted rib. Keep only
			# the outer faces and leave the trolley and rods in relief.
			var face := band.translated_local(Vector3(-1.342, 0, 0.018 * side))
			if side < 0:
				face = face.rotated_local(Vector3.UP, PI)
				joint = joint.rotated_local(Vector3.UP, PI)
			Plate._paint(m, joint, Vector3.ZERO, 2.94, 0.127, RUST if k in [0, 7] else STEEL)
			Plate._paint(m, face, Vector3.ZERO, 0.147, 1.5, IRON)
		Plate._box(m, t, Vector3(radius, -0.09, z), Vector3(1.88, 0.83, 0.201), RUST)
		Plate._box(m, t, Vector3(radius, -0.007, z + side * 0.11), Vector3(1.48, 0.263, 0.1), OCHRE)
		m.use("steel")
	Plate._box(m, t, Vector3(radius, -0.318, 0), Vector3(1.73, 0.332, 1.49), IRON)


static func _safe(g, p: Vector3) -> bool:
	return (g.cell(p.x, p.z) in [WorldGen.FREE, WorldGen.SLOPE] and not g.in_keep(p, 0.61)
			and not TerrainRelief.is_hole(g.info, p) and absf(g.ground_y(p)) < 0.86 and g._slope_deg(p) < 12.0)


# Set the outer edge of the drag on the magnet radius. Stop at a
# roadway or pad and resume only after a whole cross section is clear.
static func _sweep(g, pivot: Vector3, along: Vector3, radius: float) -> void:
	var last := PackedVector3Array()
	var bed := Color("74452e")
	var m = g.geo(pivot).use("dirt")
	# The load is dragged through the shallow part of the turn, heaping
	# dry spoil against the outer edge and exposing the darker track bed.
	var cuts := [-2.56, -1.87, -1.52, -0.835, 0.187, 0.47, 1.18, 2.02]
	var grit := DUST.lerp(bed, 0.54)
	var colors := [bed, grit, STEEL, IRON.darkened(0.16), grit, RUST, bed]
	var lifts := [-0.012, 0.048, 0.067, 0.023, 0.03, 0.082, 0.068, -0.014]
	for i in 47:
		var rad := along.rotated(Vector3.UP, (i - 23) * 0.064)
		var fade := smoothstep(0, 4, mini(i, 46 - i))
		var row := PackedVector3Array()
		for offset in cuts:
			var u := row.size()
			var p: Vector3 = pivot + rad * (radius + offset + 0.178 * sin(i * 2.17 + u))
			if not _safe(g, p):
				break
			p.y = g.ground_y(p) + lifts[u] + 0.009 * fade
			row.append(p)
		if row.size() != cuts.size():
			last.clear()
			continue
		if not last.is_empty():
			for j in colors.size():
				var shade := bed.lerp(colors[j], fade * (0.691 + 0.28 * cos(i * 1.073 + 0.16 * j)))
				Wear._top(m, row[j], last[j], last[j + 1], shade)
				Wear._top(m, row[j], last[j + 1], row[j + 1], shade)
			if i % 7 in [1, 2, 5]:
				m.use("rust")
				for k in 3:
					var at := row[6].lerp(row[7], 0.519 + 0.34 * cos(i * 3.71 + k))
					at.y = g.ground_y(at) - 0.018
					var size := Vector3(0.883 + 0.329 * sin(i * 3.8 + k), 0.12 - 0.013 * k, 0.527)
					var finish := OCHRE if k == 0 else IRON if k == 1 else RUST
					Wear.flake(m, at, size, finish, i + 0.484 * k)
				m.use("dirt")
		last = row


# The pad itself is a four metre square. The steel sockets sit over the
# corners and the plate tails and casting scars sit flush with the yard.
static func _feet(g, p: Vector3) -> void:
	var m = g.geo(p)
	for k in 4:
		var t := Transform3D(Basis(Vector3.UP, k * PI * 0.5), p)
		m.use("paint")
		Plate._box(m, t, Vector3(0, 1.11, 2.016), Vector3(3.89, 0.143, 0.142), STEEL)
		# A worn sill wraps the casting above the floor. Each outer rib
		# spreads into a foot and a scraped plate at the base.
		m.use("rust")
		Plate._box(m, t, Vector3(0, 0.146, 2.131), Vector3(4.29, 0.276, 0.293), IRON)
		Plate._box(m, t, Vector3(0, 0.318, 2.139), Vector3(4.365, 0.087, 0.311), DUST)
		for sign_x in [-1.0, 1.0]:
			var sx: float = 1.618 * sign_x
			Plate._box(m, t, Vector3(sx, 0.593, 2.12), Vector3(0.278, 0.998, 0.176), STEEL)
			Plate._box(m, t, Vector3(sx, 0.409, 2.232), Vector3(0.42, 0.413, 0.21), OCHRE)
			Plate._box(m, t, Vector3(sx, 0.742, 2.173), Vector3(0.309, 0.151, 0.147), DUST)
		m.use("paint")
		var corner := t.translated_local(Vector3(1.59, 0, 1.59))
		Plate._box(m, corner, Vector3(0.215, 0.079, 0.215), Vector3(1.11, 0.168, 1.11), IRON)
		for x in [0.11, 0.58]:
			Plate._box(m, corner, Vector3(x, 0.17, 0.562), Vector3(0.264, 0.149, 0.236), OCHRE)
		for i in 7:
			var col := OCHRE.lerp(RUST, 0.088 * ((k + i * 3) % 6))
			Plate._paint(m, t, Vector3((i - 3) * 0.41, 1.118, 2.091), 0.321, 0.084, col)
		for level in [2.18, 5.18, 14.18, 20.18]:
			var cuff := t.translated_local(Vector3(0.9, level, 0.9))
			Plate._box(m, cuff, Vector3.ZERO, Vector3(0.327, 0.684, 0.327), STEEL)
			Plate._paint(m, cuff, Vector3(0, 0.067, 0.171), 0.327, 0.398, RUST)
			Plate._paint(m, cuff.rotated_local(Vector3.UP, PI * 0.5), Vector3(0, 0.067, 0.171), 0.327, 0.398, RUST)
		m.use("dirt")
		for sign_x in [-1.0, 1.0]:
			var x: float = 1.59 * sign_x
			var track := PackedVector3Array()
			for i in 7:
				var d := 2.18 + i * (0.609 + 0.093 * cos(p.x + k + sign_x))
				var lead: float = x + (0.179 * i + 0.17 * sin(2.16 * i)) * sign_x
				var span := (0.69 + 0.073 * sin(3.31 * i)) * smoothstep(0, 3, 6.83 - i)
				var row := PackedVector3Array()
				for offset in [-1.49, -0.72, 0.72, 1.51]:
					var q := t * Vector3(lead + offset * span, 0, d)
					if not _safe(g, q):
						break
					q.y = g.ground_y(q) + (0.037 if absf(offset) < 1.0 else -0.014)
					row.append(q)
				if row.size() < 4:
					break
				if not track.is_empty():
					for j in 3:
						var tint := IRON if j == 1 else DUST
						if i < 4 and j == 1:
							m.use("rust")
							tint = STEEL if i == 2 else OCHRE
						Wear._top(m, track[j], track[j + 1], row[j + 1], tint)
						Wear._top(m, track[j], row[j + 1], row[j], tint)
						m.use("dirt")
				track = row


static func dress(g, p: Vector3, hook: Vector3, height: float, hoist: float) -> void:
	var radius := p.distance_to(hook)
	var dir := p.direction_to(hook)
	_boom(g.geo(p), p, dir, radius, height)
	_feet(g, p)
	_sweep(g, p, dir, radius)
	var m = g.geo(p).use("steel")
	var center := hook + Vector3.UP * (hoist - 0.7)
	m.cyl(Transform3D(Basis.IDENTITY, center), 1.16, 1.28, 0.099, RUST, 12)
	m.cyl(Transform3D(Basis.IDENTITY, center - Vector3.UP * 0.063), 0.822, 0.913, 0.077, IRON, 12)
	for i in 8:
		var t := Transform3D(Basis(Vector3.UP, i * PI * 0.25), center)
		Plate._box(m, t, Vector3(0, -0.04, 1.025), Vector3(0.362, 0.086, 0.32), STEEL)
