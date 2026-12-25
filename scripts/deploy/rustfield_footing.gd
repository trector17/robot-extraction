extends RefCounted
## Makes Rustfield's ridges solid (Tyler 12-24: "character blending through
## ground"). The benches, scarps and shale that dress a hill rise up to 1.5 m
## over the heightfield but were pictures only, so a robot drove through them
## up to its chest.
##
## One rise per metre, read off the triangles the dressing really drew, gives
## both the collision (a trimesh over the ridges alone, on top of the ground's)
## and the height every placement asks for (TerrainRelief.height_at), so loot,
## spawns and clutter stand on a ridge too.

const TerrainFamilies := ["rock", "dirt"]   # sheets and rails lying on a hill stay soft
const REACH := 2.6      # anything drawn higher than this over the ground is overhead
const PROUD := 0.1      # how far a drawn edge may stand over the solid bank
const WIDEN := 3        # metres a sheer face is spread over, to each side
const LEAST := 0.05     # flatter than this, the ground's own collider does


## Vertex counts before the dressing runs, to tell its triangles from the rest.
static func mark(g) -> Dictionary:
	var seen := {}
	for k in g.chunks:
		seen[k] = {}
		for fam in TerrainFamilies:
			seen[k][fam] = _vertices(g.chunks[k]["geo"], fam).size()
	return seen


static func _vertices(geo, fam: String) -> PackedVector3Array:
	if geo.fam == fam:
		return geo.v
	return geo._store[fam][0] if geo._store.has(fam) else PackedVector3Array()


## Collects the rises drawn since `seen` and adds them to the relief.
static func raise(g, seen: Dictionary) -> void:
	var n := int(g.half) * 2 + 1
	var rise := PackedFloat32Array()
	rise.resize(n * n)
	for k in g.chunks:
		for fam in TerrainFamilies:
			var v := _vertices(g.chunks[k]["geo"], fam)
			for i in range(int((seen.get(k, {}) as Dictionary).get(fam, 0)), v.size(), 3):
				_raster(g, rise, n, v[i], v[i + 1], v[i + 2])
	_bank(g, rise, n)
	g.info["relief"]["rise"] = rise
	g.info["relief"]["rise_n"] = n
	for k in g.chunks:
		for fam in TerrainFamilies:
			var v := _vertices(g.chunks[k]["geo"], fam)
			for i in range(int((seen.get(k, {}) as Dictionary).get(fam, 0)), v.size()):
				var over: float = v[i].y - g.ground_y(v[i])
				if over > PROUD and over < REACH:
					v[i].y -= (over - PROUD) * 0.8


static func _raster(g, rise: PackedFloat32Array, n: int, a: Vector3, b: Vector3, c: Vector3) -> void:
	var o: float = g.half
	var x0 := maxi(ceili(minf(a.x, minf(b.x, c.x)) + o), 0)
	var x1 := mini(floori(maxf(a.x, maxf(b.x, c.x)) + o), n - 1)
	if x1 < x0:
		return
	var z0 := maxi(ceili(minf(a.z, minf(b.z, c.z)) + o), 0)
	var z1 := mini(floori(maxf(a.z, maxf(b.z, c.z)) + o), n - 1)
	if z1 < z0:
		return
	var area := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
	if absf(area) < 0.000001:
		return   # a sheer face covers no ground
	for iz in range(z0, z1 + 1):
		for ix in range(x0, x1 + 1):
			var x := ix - o
			var z := iz - o
			var u := ((b.z - c.z) * (x - c.x) + (c.x - b.x) * (z - c.z)) / area
			var w := ((c.z - a.z) * (x - c.x) + (a.x - c.x) * (z - c.z)) / area
			if u < 0.0 or w < 0.0 or u + w > 1.0:
				continue
			var p := Vector3(x, 0, z)
			var up: float = u * a.y + w * b.y + (1.0 - u - w) * c.y - g.ground_y(p)
			var i := iz * n + ix
			if up > rise[i] and up < REACH:
				rise[i] = up


## Robots cannot step up, so a sheer ledge would stop them halfway up a hill.
## Averaging over a robot's width turns every face into a bank it can climb,
## and raise() then wears the drawn edge down to it. Ground outside the hills
## keeps its height.
static func _bank(g, rise: PackedFloat32Array, n: int) -> void:
	var near := {}
	for iz in range(WIDEN + 1, n - WIDEN - 1):
		for ix in range(WIDEN + 1, n - WIDEN - 1):
			if rise[iz * n + ix] <= 0.0:
				continue
			if g.cell(ix - g.half, iz - g.half) != WorldGen.SLOPE:
				rise[iz * n + ix] = 0.0
				continue
			for z in range(iz - WIDEN, iz + WIDEN + 1):
				for x in range(ix - WIDEN, ix + WIDEN + 1):
					near[z * n + x] = true
	var cells := PackedInt32Array()
	for i: int in near:
		if g.cell(i % n - g.half, i / n - g.half) == WorldGen.SLOPE:
			cells.append(i)
	for step in WIDEN:
		var last := rise.duplicate()
		for i in cells:
			var sum := last[i]
			for j: int in [i - 1, i + 1, i - n, i + n, i - n - 1, i - n + 1, i + n - 1, i + n + 1]:
				sum += last[j]
			rise[i] = sum / 9.0
	for i in cells:   # the rim lies flush
		if rise[i] < LEAST:
			rise[i] = 0.0


## The trimesh over every square metre a ridge covers. Its rim lies flush on
## the ground.
static func collide(g, body: StaticBody3D) -> void:
	var rel: Dictionary = g.info["relief"]
	var rise: PackedFloat32Array = rel["rise"]
	var n: int = rel["rise_n"]
	var tile := int(WorldGen.CHUNK)
	for tz in range(0, n - 1, tile):
		for tx in range(0, n - 1, tile):
			var faces := PackedVector3Array()
			for iz in range(tz, mini(tz + tile, n - 1)):
				for ix in range(tx, mini(tx + tile, n - 1)):
					var i := iz * n + ix
					if maxf(maxf(rise[i], rise[i + 1]), maxf(rise[i + n], rise[i + n + 1])) <= 0.0:
						continue
					var p00 := _top(g, ix, iz)
					var p10 := _top(g, ix + 1, iz)
					var p01 := _top(g, ix, iz + 1)
					var p11 := _top(g, ix + 1, iz + 1)
					faces.append_array([p00, p10, p11, p00, p11, p01])
			if faces.is_empty():
				continue
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(faces)
			g.add_shape(body, shape, Transform3D())


static func _top(g, ix: int, iz: int) -> Vector3:
	var p := Vector3(ix - g.half, 0, iz - g.half)
	p.y = g.ground_y(p)
	return p


## Rise at p, on the same triangles as the collision.
static func rise_at(rel: Dictionary, p: Vector3) -> float:
	var n: int = rel["rise_n"]
	var fx := p.x - float(rel["origin"])
	var fz := p.z - float(rel["origin"])
	if fx < 0.0 or fz < 0.0 or fx >= float(n - 1) or fz >= float(n - 1):
		return 0.0
	var i := int(fz) * n + int(fx)
	var r: PackedFloat32Array = rel["rise"]
	var u := fx - floorf(fx)
	var v := fz - floorf(fz)
	if u >= v:
		return r[i] + (r[i + 1] - r[i]) * u + (r[i + n + 1] - r[i + 1]) * v
	return r[i] + (r[i + n + 1] - r[i + n]) * u + (r[i + n] - r[i]) * v
