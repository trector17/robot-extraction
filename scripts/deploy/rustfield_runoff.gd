extends RefCounted
## Rustfield's shallow wash and dry drifts follow the finished terrain.
## Keep the banks, traffic and launch clear. No rolls or solid geometry.

const Spoil := preload("res://scripts/deploy/rustfield_spoil.gd")
const WET := Color("3c3327")
const EARTH := Color("765639")
const DRY := Color("927451")


## Three facets are enough for a small, partly buried chip.
static func chip(g, t: Transform3D, size: Vector3, col: Color) -> void:
	var mesh = g.geo(t.origin)
	var a := t * (Vector3(-0.56, -0.46, -0.29) * size)
	var b := t * (Vector3(0.49, -0.47, -0.48) * size)
	var c := t * (Vector3(-0.12, -0.42, 0.59) * size)
	var tip := t * (Vector3(0.083, 0.52, -0.031) * size)
	Spoil._face(mesh, a, b, tip, col)
	Spoil._face(mesh, b, c, tip, col.darkened(0.13))
	Spoil._face(mesh, c, a, tip, col.lightened(0.05))


static func _open(g, p: Vector3, bank: bool = false) -> bool:
	var cell: int = g.cell(p.x, p.z)
	return ((cell in [WorldGen.FREE, WorldGen.SLOPE] or (bank and cell == WorldGen.SOLID))
		and not g.in_keep(p, 0.47) and not TerrainRelief.is_hole(g.info, p))


## Tip piles shed rusty fines towards the nearest river. Two small runnels
## approach the pile from uphill and part around its solid footprint.
static func channels(g, pile: Vector3) -> void:
	var distance := 22.0
	var flow := Vector3.ZERO
	for stream in g.info.get("water", []):
		if stream["style"] != "river":
			continue
		var points: Array = stream["points"]
		var half: float = stream["width"] * 0.5
		for i in points.size() - 1:
			var p := Geometry3D.get_closest_point_to_segment(pile, points[i], points[i + 1])
			var delta := pile.distance_to(p) - half
			if delta < distance:
				distance = delta
				flow = pile.direction_to(p)
	if distance < 3.2 or flow.is_zero_approx():
		return
	var mouth := pile + flow * distance
	for bridge in g.info.get("bridges", []):
		if mouth.distance_squared_to(bridge["pos"]) < 19.0 * 19.0:
			return
	var previous: String = g.fam
	var side := Vector3(-flow.z, 0, flow.x)
	for s in [-1.0, 1.0]:
		var run := 10.7 if s > 0 else 8.4
		var count := ceili((distance + run) / 0.56)
		var last := []
		for k in count + 1:
			var x := lerpf(-run, distance + 0.38, float(k) / count)
			var spread := 2.23 + 0.47 * cos(x * 0.37) + 0.42 * sin(x * 0.84)
			var q: Vector3 = pile + flow * x + side * (s * spread + 0.41 * sin(x * 0.62))
			var riffle := sin(2.39 * k + pile.x + s)
			var w := (0.87 if s > 0 else 0.64) * (0.85 + 0.21 * riffle)
			var fade := smoothstep(0.0, 4.8, run + x)
			w *= 0.10 + 0.90 * fade
			var row := []
			for sample in [Vector2(-1.2, -0.04), Vector2(-0.61, 0.11), Vector2(-0.29, 0.038),
					Vector2(0.12, 0.026), Vector2(0.51, 0.078), Vector2(1.02, -0.03)]:
				var at: Vector3 = q + side * (w * sample.x * (1.0 + 0.15 * sin(k * 2.13 + sample.x)))
				if not _open(g, at, x > distance - 2.2) or absf(g.ground_y(at) - g.ground_y(q)) > 0.35:
					row = []
					break
				row.append(Spoil._on_ground(g, at, sample.y * (0.73 + 0.21 * riffle) * fade - 0.009 * (1.0 - fade)))
			if not row.is_empty() and not last.is_empty():
				g.fam = "dirt"
				var silt := WET.lerp(Spoil.DUST, 0.28 + 0.18 * riffle)
				var colors := [Spoil.DUST, Spoil.SHALE, silt, EARTH.darkened(0.28), Spoil.DUST]
				var mesh = g.geo(q)
				for j in 5:
					Spoil._sheet(mesh, last[j], row[j], row[j + 1], last[j + 1], Spoil.DUST.lerp(colors[j], fade))
				if k % 3 != 1 and w > 0.35:
					g.fam = "rock"
					var at := q + side * w * (0.53 if k % 2 else -0.61)
					var r := 0.19 + 0.12 * riffle
					chip(g, g.xf(Spoil._on_ground(g, at, minf(0.051, 0.22 * r)), k), Vector3(1.39, 0.53, 0.94) * r, Spoil.DUST)
			last = row
	g.fam = previous


## A flat, irregular fan of fines and chips. Keep the broken sheet partly
## buried, with a single crease raised on the windward edge.
static func _drift(g, p: Vector3, radius: float, angle: float, tall: bool) -> void:
	if not _open(g, p):
		return
	var along := Vector3.RIGHT.rotated(Vector3.UP, angle)
	var side := Vector3(-along.z, 0, along.x)
	var row := []
	var height := 0.28 if tall else 0.103
	var crown := Spoil._on_ground(g, p, height)
	for i in 14:
		var a := TAU * i / 14.0
		var r := radius * (0.85 + 0.26 * sin(3.46 * i + p.x))
		var q := p + (along * cos(a) + side * (0.51 * sin(a))) * r
		if not _open(g, q) or absf(g.ground_y(q) - crown.y) > 0.87:
			return
		row.append(Spoil._on_ground(g, q, -0.033))
	g.fam = "dirt"
	var soil = g.geo(p)
	for i in row.size():
		var tint := EARTH.lerp(Spoil.DUST, 0.53 + 0.31 * sin(i))
		Spoil._face(soil, crown, row[i - 1], row[i], tint)
	g.fam = "rock"
	for i in 33:
		var q := p.lerp(row[i % row.size()], 0.75 + 0.42 * sin(i * 2.96 + p.z))
		if not _open(g, q):
			continue
		var r := (0.21 + 0.14 * cos(i * 1.47)) * (1.84 if tall else 1.0)
		var t: Transform3D = g.xf(Spoil._on_ground(g, q, minf(0.022, 0.17 * r)), angle + 0.75 * i)
		var tint := Spoil.SHALE.lerp(DRY, 0.52 + 0.46 * sin(i))
		if r > 0.25:
			Spoil.grit(g, t, Vector3(1.69, 0.42, 0.92) * r, tint)
		else:
			chip(g, t, Vector3(1.81, 0.43, 0.92) * r, tint)
	if tall:
		Spoil.shale(g, g.xf(p + Vector3.UP * g.ground_y(p), angle), Vector3(2.97, 0.89, 1.83), Spoil.SHALE)
	else:
		g.fam = "rust"
		var mesh = g.geo(p)
		var a := Spoil._on_ground(g, p - along * 0.97, 0.07)
		var b := Spoil._on_ground(g, p + along * 0.83, 0.107)
		var fold := side * 0.16 + Vector3.UP * 0.041
		Spoil._sheet(mesh, a, b, b + fold, a + fold, Spoil.OXIDE)
		Spoil._sheet(mesh, a + fold, b + fold, b + side * 0.48 - Vector3.UP * 0.16,
			a + side * 0.61 - Vector3.UP * 0.19, Spoil.IRON)


## Follow the south cliff and the inside of the existing shuttle bend.
## The drop pad itself, its reservations and both ruts remain clear.
static func perimeter(g) -> void:
	var outline: Dictionary = g.info.get("outline", {})
	if outline.is_empty():
		return
	var previous: String = g.fam
	for i in range(-8, 9):
		var x: float = g.spawn.x + 9.64 * i
		var z: float = g.half - TerrainFeatures._inset(outline, TerrainFeatures.SOUTH, x)
		var toe := Vector3(x, 0, z - 5.2 - 1.1 * sin(i))
		_drift(g, toe, 4.5 + 0.69 * sin(i * 2.73), 0.49 * cos(i), true)
	# Thin the soil and debris as the crosswind carries them inland.
	for i in 6:
		var q: Vector3 = g.spawn + Vector3(8.3 + 1.09 * i + 1.76 * cos(i * 1.79), 0, -18.2 - i * 4.1)
		_drift(g, q, 2.79 + 0.75 * cos(i * 2.31), 0.41 + 0.31 * sin(i), false)
	g.fam = previous
