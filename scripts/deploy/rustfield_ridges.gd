extends RefCounted
## Summit footings and traces on the *finished* Rustfield heightfield.
## Visual triangles only. The existing mast pad owns the whole collider.
## No scheduling, placement, grid, or RNG changes.

const Spoil := preload("res://scripts/deploy/rustfield_spoil.gd")
const CAST := Color(0.35, 0.325, 0.286)
const FINES := Color(0.18, 0.156, 0.13)
const SHALE := Color(0.275, 0.247, 0.204)
const DUST := Color(0.46, 0.385, 0.293)
const OXIDE := Color(0.315, 0.224, 0.155)
const IRON := Color(0.188, 0.178, 0.158)


static func _surface(g, p: Vector3, rise: float) -> Vector3:
	return Vector3(p.x, g.ground_y(p) + rise, p.z)


static func _available(g, p: Vector3) -> bool:
	return g.cell(p.x, p.z) == WorldGen.SLOPE and not g.in_keep(p, 1.0) and not TerrainRelief.is_hole(g.info, p)


## Follow the actual destination when the map rolls another layout.
static func _towards(g, c: Vector3, name: String) -> Vector3:
	var target := c
	if name == "Dead Man's Knoll":
		target = Spoil.overlook(g, c).get("pos", c)
	elif name == "Antenna Rise":
		var nearest := INF
		for bridge in g.info.get("bridges", []):
			var pos: Vector3 = bridge["pos"]
			var distance := c.distance_squared_to(pos)
			if distance < nearest:
				nearest = distance
				target = pos
	elif name == "Signal Hill":
		for point in g.cfg.get("extracts", []):
			if point["id"] == "signal_relay":
				target = MapDB.v3(point["pos"])
	else:
		var district: String = {"Tin Hill": "Rust Town", "Bonepile Knoll": "Crusher Heap",
			"Rusty Mound": "Rust Town", "Lookout Hill": "Old Foundry"}.get(name, "")
		for area in g.districts:
			if area["name"] == district:
				target = area["center"]
				if name == "Rusty Mound":
					# Drained side facing away from town.
					target = c + (c - target)
	target.y = c.y
	return c.direction_to(target) if c.distance_squared_to(target) > 0.25 else Vector3.FORWARD


## Mixed crushed rock against the straight sides of the existing 2.6 m
## pad. The outer edge sinks into the real slope instead of a flat ring.
static func _skirt(g, c: Vector3, phase: float) -> void:
	g.fam = "rock"
	var mesh = g.geo(c)
	var last := []
	for i in 25:
		var k := i % 24
		var side := Vector3.RIGHT.rotated(Vector3.UP, -float(k / 6) * PI * 0.5)
		var along := Vector3(-side.z, 0, side.x)
		var q := c + side * 1.28 + along * (1.28 * ((k % 6) / 3.0 - 1.0))
		var out := c.direction_to(q)
		var noise := sin(phase + 2.146 * k)
		var span := 1.52 + 0.38 * noise + 0.22 * sin(phase + 0.89 * k)
		var toe := q + out * span
		var ridge := q + out * (span * 0.31)
		var row := [q + Vector3.UP * (0.59 + 0.12 * noise),
			_surface(g, ridge, 0.24 + 0.085 * noise), _surface(g, toe, -0.065)]
		if not last.is_empty():
			var shade := SHALE.lerp(DUST, 0.23 + 0.16 * noise)
			Spoil._sheet(mesh, last[0], last[1], row[1], row[0], shade)
			Spoil._sheet(mesh, last[1], last[2], row[2], row[1], shade.lerp(FINES, 0.27))
			var r := 0.35 + 0.16 * sin(k * 1.74 + phase)
			var seat := _surface(g, toe - out * (0.19 + 0.22 * noise), 0.052)
			Spoil.grit(g, g.xf(seat, k + phase), Vector3(1.65, 0.67, 1.04) * r, shade)
		last = row


## Spalled patches around old base bolts, with a concrete repair seam at
## Tin Hill. The top remains within a few centimetres of the original pad.
static func _anchors(g, c: Vector3, name: String) -> void:
	var cap := c + Vector3.UP * 0.807
	g.fam = "concrete"
	var slab = g.geo(c)
	if name == "Tin Hill":
		slab.box(g.xf(cap + Vector3(-0.50, 0, -0.84)), Vector3(1.52, 0.011, 0.89), CAST)
		slab.box(g.xf(cap + Vector3(0.79, 0, -0.84)), Vector3(0.98, 0.011, 0.89), CAST.lightened(0.08))
		# The old saw cut is patched with dusty concrete. Only short
		# pieces of the darker joint remain at the chipped edge.
		for k in 6:
			var z := -1.213 + k * 0.147
			var tone := DUST if k in [0, 1, 4] else CAST.lerp(SHALE, 0.64)
			slab.box(g.xf(cap + Vector3(0.28, 0.002, z)), Vector3(0.046, 0.011, 0.147), tone)
		slab.box(g.xf(cap + Vector3(0, 0, -0.36)), Vector3(2.58, 0.01, 0.05), CAST)
	for i in 4:
		var out := Vector3.RIGHT.rotated(Vector3.UP, i * PI * 0.5)
		var side := Vector3(-out.z, 0, out.x)
		var corner := cap + (out - side) * 1.276 + Vector3.UP * 0.011
		var across := corner + side * (0.74 + 0.28 * cos(i * 2.34))
		var back := corner - out * (0.63 + 0.19 * sin(i + c.z))
		var middle := corner - out * 0.39 + side * 0.32
		g.fam = "concrete"
		Spoil._sheet(g.geo(c), back, corner, across, middle, CAST.lerp(OXIDE, 0.56))
		g.fam = "steel"
		var stud := corner - out * 0.22 + side * 0.17
		g.vbox(g.xf(stud, 0.08 * sin(c.x + i)), Vector3(0.26, 0.023, 0.24), CAST.lerp(OXIDE, 0.42))
		g.fam = "concrete"
		g.vcyl(g.xf(stud + Vector3.UP * 0.03), 0.071, 0.068, 0.046, DUST.lerp(CAST, 0.47), 6)


## Close-spaced cross sections follow the real slopes and stop at roads,
## cliffs, water, hangar trenches and protected points. The middle is worn
## pale, with thin seams of darker material at either side.
static func _trail(g, c: Vector3, out: Vector3, radius: float, switchback: bool) -> void:
	var side := Vector3(-out.z, 0, out.x)
	var steps := mini(46, floori(radius * 0.93))
	var last := []
	g.fam = "dirt"
	for i in steps:
		var dist := 1.8 + i * 0.72
		var turn := sin(i * 0.17 + c.z) * minf(dist * 0.17, 1.4)
		if switchback:
			turn = -sin(i * 0.43) * minf(i * 0.28, 2.8)
		var q := c + out * dist + side * turn
		var span := (0.81 + 0.122 * sin(i * 1.72)) * smoothstep(0.0, 6.0, steps - i)
		var left := q - side * span
		var right := q + side * span
		if not _available(g, q) or not _available(g, left) or not _available(g, right):
			break
		var row := [_surface(g, left, -0.019), _surface(g, q - side * span * 0.53, 0.046),
			_surface(g, q + side * span * 0.56, 0.033), _surface(g, right, -0.024)]
		if not last.is_empty():
			if absf(row[1].y - last[1].y) > 0.73:
				break
			var mesh = g.geo(q)
			# Dry patches interrupt the outer rut. The approach blends out
			# where the tyres ride off the slab and into the loose shoulder.
			var fade := smoothstep(0.0, 4.5, i) * smoothstep(0.0, 5.0, steps - i)
			var wear := DUST.lightened(0.12).lerp(CAST, 0.21 + 0.17 * sin(i * 0.77))
			var edge := SHALE.lerp(DUST, 0.24 + 0.23 * sin(0.61 * i + c.x))
			var dirt := SHALE.lerp(DUST, 0.31 + 0.23 * cos(0.95 * i + c.z))
			Spoil._sheet(mesh, last[0], row[0], row[1], last[1], DUST.lerp(edge, fade))
			Spoil._sheet(mesh, last[1], row[1], row[2], last[2], wear)
			Spoil._sheet(mesh, last[2], row[2], row[3], last[3], DUST.lerp(dirt, fade))
		last = row


## Sleeve exits through the side of the concrete, then disappears beneath
## the loose apron. Each section shares its ends with the next one.
static func _cable(g, c: Vector3, out: Vector3) -> void:
	var radial := Vector3(signf(out.x), 0, 0) if absf(out.x) > absf(out.z) else Vector3(0, 0, signf(out.z))
	var side := Vector3(-radial.z, 0, radial.x)
	var rim := c + radial * 1.37 + side * 0.41
	var toe := rim + radial * 1.73
	var points := [c + radial * 0.18 + side * 0.41 + Vector3.UP * 0.853,
		rim + Vector3.UP * 0.853, rim + Vector3.UP * 0.38,
		_surface(g, toe - radial * 0.61, 0.101), _surface(g, toe, -0.09)]
	g.fam = "steel"
	g.vbox(g.xf(c + side * 0.29 + Vector3.UP * 0.88), Vector3(0.53, 0.15, 0.53), IRON)
	for i in points.size() - 1:
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		var basis := Basis(Quaternion(Vector3.UP, a.direction_to(b)))
		g.fam = "rubber"
		g.vcyl(Transform3D(basis, (a + b) * 0.5), 0.068, 0.068, a.distance_to(b) + 0.048, IRON, 7)
		g.fam = "steel"
		g.vcyl(Transform3D(basis, a), 0.094, 0.094, 0.112, OXIDE, 7)


## An uneven pocket of crushed fines, with a sloped edge and small chips.
static func _pocket(g, p: Vector3, out: Vector3, width: float, tint: Color) -> void:
	var side := Vector3(-out.z, 0, out.x)
	var pin := _surface(g, p, 0.116)
	g.fam = "rock"
	var mesh = g.geo(p)
	var last := Vector3.ZERO
	for i in 11:
		var angle := TAU * float(i % 10) / 10.0
		var offset := side * width * sin(angle) + out * 0.91 * cos(angle)
		var q := p + offset * (1.0 + 0.19 * sin(p.x + angle * 3))
		var edge := _surface(g, q, -0.042)
		if i > 0:
			Spoil._face(mesh, pin, last, edge, tint.lerp(SHALE, 0.19 * (i % 3)))
			if i % 2 == 0:
				var r := 0.28 + 0.177 * sin(i + p.x)
				var pos := _surface(g, p.lerp(q, 0.71), 0.064)
				Spoil.grit(g, g.xf(pos, i * 0.72), Vector3(1.24, 0.61, 1.0) * r, SHALE.lerp(DUST, 0.64))
		last = edge


## A folded sheet exposed along a compressed seam at Bonepile. The ends
## run into the earth, with a rolled edge catching the light above the fold.
static func _seam(g, p: Vector3, out: Vector3, width: float) -> void:
	var side := Vector3(-out.z, 0, out.x)
	var last := []
	for i in 7:
		var q := p + side * ((i - 3) * width / 3.0) + out * (0.19 * sin(p.z + i * 1.74))
		var h := 0.23 + 0.119 * sin(i * 1.32 + p.x) if i > 0 and i < 6 else -0.07
		var row := [_surface(g, q - out * 0.72, -0.04), _surface(g, q, h),
			_surface(g, q + out * 0.088, h - 0.021), _surface(g, q + out * 0.82, -0.055)]
		if i > 0:
			g.fam = "corrugated"
			var mesh = g.geo(q)
			Spoil._sheet(mesh, last[0], last[1], row[1], row[0], OXIDE if i < 4 else SHALE)
			Spoil._sheet(mesh, last[2], last[3], row[3], row[2], IRON)
			g.fam = "steel"
			Spoil._sheet(g.geo(q), last[1], last[2], row[2], row[1], CAST)
		if i in [0, 1, 5, 6]:
			g.fam = "rock"
			for k in 3:
				var at := q - out * (0.11 + 0.237 * k) + side * (0.193 * sin(i + k * 4.17))
				var r := 0.571 - 0.107 * k
				var shade := DUST.lerp(OXIDE, 0.83 if k == 1 else 0.24)
				Spoil.grit(g, g.xf(_surface(g, at, 0.063), 2.84 * k + i), Vector3(1.7, 0.71, 1.1) * r, shade)
		last = row


## Keep a tire intact at a cliff lip or trench. A steep step cannot
## support a draped sidewall. The caller falls back to a rigid ring.
static func seat_tire(g, p: Vector3, out: Vector3) -> bool:
	if not tire_fits(g, p, out):
		return false
	_tire(g, p, out)
	return true


static func tire_fits(g, p: Vector3, out: Vector3) -> bool:
	for i in 8:
		var q := p + out.rotated(Vector3.UP, i * PI / 4) * 0.6
		if TerrainRelief.is_hole(g.info, q) or absf(g.ground_y(q) - p.y) > 0.41:
			return false
	return true


## Small, worn sidewalls emerging from the wash. The hollow centre shows
## the fines below. Mold the whole lip to the slope, burying one side.
static func _tire(g, p: Vector3, out: Vector3) -> void:
	g.fam = "rubber"
	var mesh = g.geo(p)
	var last := []
	for i in 11:
		var angle := TAU * float(i % 10) / 10.0
		var radial := out.rotated(Vector3.UP, -angle)
		var h := 0.139 + 0.123 * sin(angle + p.z)
		var outer := p + radial * 0.53
		var inner := p + radial * 0.264
		var row := [_surface(g, outer, -0.05), _surface(g, outer, h),
			_surface(g, outer - radial * 0.069, h + 0.044),
			_surface(g, inner, h + 0.057), _surface(g, inner, -0.06)]
		if i > 0:
			var dust := DUST.lerp(CAST, 0.21 + 0.16 * sin(angle + p.z))
			Spoil._sheet(mesh, last[0], row[0], row[1], last[1], IRON.lerp(dust, 0.19))
			Spoil._sheet(mesh, last[1], row[1], row[2], last[2], dust)
			Spoil._sheet(mesh, last[2], row[2], row[3], last[3], IRON.lerp(dust, 0.42 + 0.32 * cos(angle) * cos(angle)))
			Spoil._sheet(mesh, last[3], row[3], row[4], last[4], IRON.lerp(dust, 0.16))
		last = row


## Low runs of dry sedge collect in sheltered pockets beside the stone.
static func _rushes(g, q: Vector3, side: Vector3) -> void:
	g.fam = "wood"
	var mesh = g.geo(q)
	for i in 12:
		var p := _surface(g, q + side * (0.54 * sin(i * 1.81)), -0.018)
		var lean := Vector3.RIGHT.rotated(Vector3.UP, i * 2.33)
		var tip := p + Vector3.UP * (0.263 + 0.122 * cos(i * 0.75)) + lean * 0.16
		var across := lean.cross(Vector3.UP) * 0.045
		var color := Color(0.36, 0.321, 0.197).lerp(DUST, float(i % 3) * 0.21)
		Spoil._face(mesh, p - across, p + across, tip, color)
		Spoil._face(mesh, p + across, p - across, tip, color)


# Erosion fans out from the low side of the footing, with the fines
# collecting between two broken edges. Work over the final terrain.
static func _erosion(g, c: Vector3, out: Vector3) -> void:
	var side := Vector3(-out.z, 0, out.x)
	g.fam = "dirt"
	for k in range(-2, 3):
		var last := PackedVector3Array()
		for i in 15:
			var f := i / 14.0
			var bend := (k - 1.42) * (1.17 + f * 4.63) + 0.29 * sin(k * 3.43 + i * 0.737)
			var offset := bend * (1.16 if k < 0 else 1.0)
			var q := c + out * (1.84 + i * 0.75) + side * offset
			var width := (0.419 + 0.129 * sin(i * 2.03 + k)) * (1.0 - 0.76 * f)
			if not _available(g, q) or not _available(g, q + side * width) or not _available(g, q - side * width):
				break
			var row := PackedVector3Array([_surface(g, q - side * width, -0.018),
				_surface(g, q - side * width * 0.43, 0.052), _surface(g, q, 0.026),
				_surface(g, q + side * width, -0.014)])
			if i:
				if absf(last[2].y - row[2].y) > 0.65:
					break
				var mesh = g.geo(q)
				var shades := [OXIDE, DUST.lightened(0.13), SHALE.lerp(DUST, f * 0.76)]
				for j in 3:
					Spoil._sheet(mesh, last[j], row[j], row[j + 1], last[j + 1], shades[j])
			last = row


static func _apron(g, c: Vector3, out: Vector3, name: String) -> void:
	var side := Vector3(-out.z, 0, out.x)
	for i in 3:
		var sign_side := 1.0 if i == 1 else -1.0
		var q := c + out * (3.45 + 2.15 * i) + side * sign_side * (1.73 + 0.34 * i)
		if not _available(g, q) or absf(g.ground_y(q) - c.y) > 3.8:
			continue
		# A channel can remove just the far end of an otherwise valid seam.
		var intact := true
		for axis in [side * 2.5, out * 1.18]:
			for sign_axis in [-1, 1]:
				var edge: Vector3 = q + axis * sign_axis
				if not _available(g, edge) or absf(g.ground_y(edge) - g.ground_y(q)) > axis.length() * 0.65:
					intact = false
		if not intact:
			continue
		var weathered := name in ["Antenna Rise", "Dead Man's Knoll"]
		var fines := FINES if i != 1 else SHALE
		if weathered:
			fines = fines.lerp(DUST.lightened(0.12), 0.78)
			_rushes(g, q + out * 0.52, side)
			# Break the dark outer edge into small flakes, with the
			# lightest chips settling farthest down the bank.
			for k in 6:
				var grain := 0.33 - 0.042 * k
				var pos := q - side * (1.18 + 0.148 * k) + out * (0.46 * sin(i + k * 2.78))
				g.fam = "rock"
				Spoil.grit(g, g.xf(_surface(g, pos, 0.037), i + k), Vector3(1.74, 0.42, 1.21) * grain, fines.lerp(DUST, k / 6.0))
		_pocket(g, q, out, 1.4, fines)
		match name:
			"Dead Man's Knoll":
				# Leave the crest low and the long sightline open.
				continue
			"Bonepile Knoll":
				_seam(g, q, out.rotated(Vector3.UP, 0.17 * (1 - i)), 1.9 + 0.26 * i)
			"Tin Hill":
				if i < 2:
					_tire(g, q, out)
			"Rusty Mound":
				_rushes(g, q + out * 0.39, side)
			_:
				if i != 2:
					Spoil.shale(g, g.xf(_surface(g, q, 0.025), i + c.x), Vector3(1.68, 0.52, 1.27), DUST.lightened(0.06) if weathered else SHALE)


static func dress(g, c: Vector3, name: String, radius: float) -> void:
	if g.map_id != "rustfield" or name.is_empty() or c.y < 2.0 or not _available(g, c):
		return
	# Skip a summit cut through by a canyon, or flattened by a later pad.
	for i in 8:
		var q := c + Vector3.RIGHT.rotated(Vector3.UP, i * PI * 0.25) * 3.4
		if not _available(g, q) or absf(g.ground_y(q) - c.y) > 1.35:
			return
	var previous: String = g.fam
	_skirt(g, c, c.x * 0.37 + c.z * 0.27)
	_anchors(g, c, name)
	var out := _towards(g, c, name)
	if name == "Signal Hill":
		_cable(g, c, out)
	elif name == "Rusty Mound":
		_erosion(g, c, out)
	if name in ["Lookout Hill", "Signal Hill", "Tin Hill", "Antenna Rise"]:
		_trail(g, c, out, radius, name == "Signal Hill")
	_apron(g, c, out, name)
	g.fam = previous
