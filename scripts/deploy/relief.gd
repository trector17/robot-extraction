class_name TerrainRelief
extends RefCounted
## Real ground elevation for deployment maps (Tyler 12-18: "add hills,
## valleys ... the maps are currently one dimensional").
##
## Data: maps.json terrain.relief (plus the existing terrain.hills block):
##   "relief": {
##     "amplitude": 6.0,          rolling ground, +/- metres, in open land only
##     "frequency": 0.004,
##     "blend": [8, 30],          flat within 8 m of developed ground, full relief past 30 m
##     "rough_styles": ["scrapheap"],  district styles that roll with the land (not flattened)
##     "canyons": [{"name": "Rust Gulch", "points": [[x, z], ...], "width": 26,
##                  "depth": 9, "steep": true, "ramp": 34}]
##   }
## Developed ground (districts, roads, gates, extracts, water, set pieces,
## keep-clear circles) stays flat at y = 0, so buildings and everything the
## older systems place at y = 0 still sit on the ground. Relief rolls in
## the open land between districts; hills are real heightfield summits you
## can drive up; canyons cut sunken paths that dive under the roads (the
## road crosses on an overpass deck).
##
## A height grid (STEP m) is the single source of truth: the ground mesh
## (one MeshInstance3D per 80 m chunk, smooth normals), the collision
## (a box per flat chunk, a trimesh per relief chunk), WorldGen.ground_height
## and the occupancy grid (too-steep cells become SOLID, sloped ones SLOPE
## so buildings keep to flat pads) all read it. Quads can be cut out as
## holes (hangar ramps, see LevelFeatures).

const VaultCut := preload("res://scripts/deploy/rustfield_cut.gd")
const Ridges := preload("res://scripts/deploy/rustfield_ridges.gd")
const Spoil := preload("res://scripts/deploy/rustfield_spoil.gd")
const Footing := preload("res://scripts/deploy/rustfield_footing.gd")
const STEP := 4.0
const MAST_HALF := 1.3           # half-width of the summit's concrete base
const STEEP_DEG := 38.0          # steeper quads are walls on the occupancy grid
const FLAT_EPS := 0.12
const PAD_ROLL := 0.45           # rolls up to this under a building pad are levelled
const GROUND_RANGE := 900.0      # ground / road chunks: only the far side of the map is culled

const ROCK := Color(0.4, 0.35, 0.3)
const ROCK_DARK := Color(0.29, 0.26, 0.23)


# =====================================================================
# Height field
# =====================================================================
static func enabled(t: Dictionary) -> bool:
	return t.has("relief")


static func build(g, t: Dictionary) -> void:
	var r: Dictionary = t.get("relief", {})
	var half: float = g.half
	var n := int(round(half * 2.0 / STEP)) + 1
	var h := PackedFloat32Array()
	h.resize(n * n)
	h.fill(0.0)
	var holes := PackedByteArray()
	holes.resize((n - 1) * (n - 1))
	holes.fill(0)
	var rel := {"n": n, "step": STEP, "origin": -half, "h": h, "holes": holes, "hole_rects": []}
	g.info["relief"] = rel
	g.info["decks"] = []

	# --- distance (m) from every sample to developed ground
	var dist := _dev_distance(g, n, half, r.get("rough_styles", ["scrapheap"]))
	var b: Array = r.get("blend", [8, 30])
	var b0 := float(b[0])
	var b1 := float(b[1])

	# --- rolling relief
	var noise := FastNoiseLite.new()
	noise.seed = g.rng.randi()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = float(r.get("frequency", 0.004))
	noise.fractal_octaves = 3
	noise.fractal_gain = 0.45
	var amp := float(r.get("amplitude", 6.0))
	for iz in n:
		for ix in n:
			var i := iz * n + ix
			var m := smoothstep(b0, b1, dist[i])
			if m <= 0.0:
				continue
			var x := -half + ix * STEP
			var z := -half + iz * STEP
			var v := noise.get_noise_2d(x, z)
			# valleys run a little deeper than the rises are tall
			v = v * 1.25 if v < 0.0 else v
			h[i] = amp * v * m

	# Use the same curves and outer banks for hill placement and carving.
	var canyons: Array = r.get("canyons", [])
	var cuts := []
	for c in canyons:
		cuts.append(_cut_profile(c))
	_hills(g, t.get("hills", {}), dist, n, half, b0, cuts if g.map_id == "rustfield" else [])
	for i in canyons.size():
		_canyon(g, canyons[i], dist, n, half, b0, cuts[i])

	_mark_grid(g, n, half)


## Chamfer distance transform over the sample grid. Seeds: void, any
## non-free occupancy cell, district rects (grown a little).
static func _dev_distance(g, n: int, half: float, rough: Array) -> PackedFloat32Array:
	var d := PackedFloat32Array()
	d.resize(n * n)
	var big := 1e6
	var rects: Array = []
	var flats: Array = g.info.get("relief_flat", [])   # [centre, radius]: craters and other flat-floored features
	for ds in g.districts:
		if not rough.has(String(ds["style"])):   # scrap heaps roll with the land
			rects.append((ds["rect"] as Rect2).grow(6.0))
	for iz in n:
		for ix in n:
			var x := -half + ix * STEP
			var z := -half + iz * STEP
			var p := Vector3(x, 0, z)
			var dev := false
			if absf(x) >= half - 1.0 or absf(z) >= half - 1.0 or TerrainFeatures.in_void(g.info, p, 2.0):
				dev = true
			elif g.cell(x, z) != WorldGen.FREE:
				dev = true
			else:
				for rr in rects:
					if (rr as Rect2).has_point(Vector2(x, z)):
						dev = true
						break
				if not dev:
					for fc in flats:
						var fcc: Vector3 = fc[0]
						if Vector2(x - fcc.x, z - fcc.z).length() < float(fc[1]):
							dev = true
							break
			d[iz * n + ix] = 0.0 if dev else big
	var o := STEP
	var dg := STEP * 1.4142
	for iz in n:
		for ix in n:
			var i := iz * n + ix
			var v := d[i]
			if ix > 0:
				v = minf(v, d[i - 1] + o)
			if iz > 0:
				v = minf(v, d[i - n] + o)
				if ix > 0:
					v = minf(v, d[i - n - 1] + dg)
				if ix < n - 1:
					v = minf(v, d[i - n + 1] + dg)
			d[i] = v
	for iz in range(n - 1, -1, -1):
		for ix in range(n - 1, -1, -1):
			var i := iz * n + ix
			var v := d[i]
			if ix < n - 1:
				v = minf(v, d[i + 1] + o)
			if iz < n - 1:
				v = minf(v, d[i + n] + o)
				if ix < n - 1:
					v = minf(v, d[i + n + 1] + dg)
				if ix > 0:
					v = minf(v, d[i + n - 1] + dg)
			d[i] = v
	return d


static func _sample_i(n: int, half: float, p: Vector3) -> int:
	var ix := clampi(int(round((p.x + half) / STEP)), 0, n - 1)
	var iz := clampi(int(round((p.z + half) / STEP)), 0, n - 1)
	return iz * n + ix


static func _cut_profile(c: Dictionary) -> Dictionary:
	var width := float(c.get("width", 24.0))
	var edge := 1.5 if c.get("steep", true) else 4.0
	return {"path": TerrainFeatures._sample_path(c.get("points", []), true, STEP),
		"width": width, "radius": width * 0.5 + edge}


## Enclose every height sample supporting the mast base, including the
## neighbouring quad when the summit lies close to a grid line.
static func _summit_in_cut(p: Vector3, half: float, cuts: Array, margin := 0.0) -> bool:
	var at := Vector2(p.x + half, p.z + half)
	var lo := ((at - Vector2.ONE * MAST_HALF) / STEP).floor() * STEP
	var hi := ((at + Vector2.ONE * MAST_HALF) / STEP).ceil() * STEP
	var mid := (lo + hi) * 0.5
	var centre := Vector3(mid.x - half, 0, mid.y - half)
	var reach := mid.distance_to(lo) + margin
	for cut in cuts:
		var pts: Array = cut["path"]
		for i in pts.size() - 1:
			var q := Geometry3D.get_closest_point_to_segment(centre, pts[i], pts[i + 1])
			if centre.distance_to(q) <= cut["radius"] + reach:
				return true
	return false


static func _hill_fits(g, p: Vector3, r: float, dist: PackedFloat32Array, b0: float, placed: Array) -> bool:
	if absf(p.z - g.wall_z) < r + 12.0 or g.in_keep(p, r + 8.0) or TerrainFeatures.in_void(g.info, p, r * 0.6):
		return false
	if dist[_sample_i(g.info["relief"]["n"], g.half, p)] < r * 0.55 + b0:
		return false
	for q in placed:
		if p.distance_to(q["pos"]) < r + q["radius"] + 24.0:
			return false
		if p.distance_to(q["scatter"]) < q["radius"] + 5.0:
			return false   # keep the crest out of a previous hill's boulders
	return true


## Search up to one hill diameter away without consuming layout RNG.
## Leave extra room to drive around the relocated crest. If both banks
## are occupied the normal placement loop can draw a fresh candidate.
static func _nearby_hill(g, start: Vector3, r: float, dist: PackedFloat32Array, b0: float, placed: Array, cuts: Array) -> Vector3:
	for ring in range(1, floori(2.0 * r / STEP) + 1):
		for j in ring * 8:
			var angle := TAU * j / (ring * 8)
			var q := start + Vector3(cos(angle), 0, sin(angle)) * (STEP * ring)
			if maxf(absf(q.x), absf(q.z)) > g.half - r - 10.0:
				continue
			if _hill_fits(g, q, r, dist, b0, placed) and not _summit_in_cut(q, g.half, cuts, 2.0 * STEP):
				return q
	return Vector3.INF


static func _hills(g, hs: Dictionary, dist: PackedFloat32Array, n: int, half: float, b0: float, cuts: Array) -> void:
	var count := int(hs.get("count", 0))
	if count <= 0:
		return
	if not g.info.has("hills"):
		g.info["hills"] = []   # biome maps already list their ledges here
	var first_hill := (g.info["hills"] as Array).size()
	var style: Dictionary = TerrainFeatures.HILL_STYLE.get(String(hs.get("style", "earth")), TerrainFeatures.HILL_STYLE["earth"])
	var rr: Array = hs.get("radius", [30, 55])
	var hh: Array = hs.get("height", [7, 13])
	var names: Array = hs.get("names", [])
	var h: PackedFloat32Array = g.info["relief"]["h"]
	var placed: Array = []
	for attempt in count * 80:
		if placed.size() >= count:
			break
		var shrink := 1.0 - minf(float(attempt) / float(count * 80), 0.55)
		var r: float = g.rf(float(rr[0]), float(rr[1])) * shrink
		var p := Vector3(g.rf(-half + r + 10, half - r - 10), 0, g.rf(-half + r + 10, half - r - 10))
		if not _hill_fits(g, p, r, dist, b0, placed):
			continue
		var scatter := p
		if not cuts.is_empty() and _summit_in_cut(p, half, cuts):
			p = _nearby_hill(g, p, r, dist, b0, placed, cuts)
			if not p.is_finite():
				continue
		# steepest flank about 26 degrees: h * pi / (2 r) <= tan(26)
		var height: float = minf(g.rf(float(hh[0]), float(hh[1])), r * 0.31)
		var sx: float = g.rf(0.8, 1.0)
		var sz: float = g.rf(0.8, 1.0)
		var rot: float = g.rf(0, TAU)
		var i0 := clampi(int(floor((p.x - r + half) / STEP)), 0, n - 1)
		var i1 := clampi(int(ceil((p.x + r + half) / STEP)), 0, n - 1)
		var j0 := clampi(int(floor((p.z - r + half) / STEP)), 0, n - 1)
		var j1 := clampi(int(ceil((p.z + r + half) / STEP)), 0, n - 1)
		for iz in range(j0, j1 + 1):
			for ix in range(i0, i1 + 1):
				var x := -half + ix * STEP - p.x
				var z := -half + iz * STEP - p.z
				var lx := (x * cos(rot) + z * sin(rot)) / sx
				var lz := (-x * sin(rot) + z * cos(rot)) / sz
				var tt := Vector2(lx, lz).length() / r
				if tt >= 1.0:
					continue
				var i := iz * n + ix
				var m := smoothstep(b0, b0 + r * 0.45, dist[i])
				var bump := height * (0.5 + 0.5 * cos(PI * tt))
				h[i] = maxf(h[i], h[i] * (1.0 - m) + (maxf(h[i], 0.0) * 0.4 + bump) * m)
		placed.append({"pos": p, "radius": r, "scatter": scatter})
		var nm := String(names[placed.size() - 1]) if placed.size() - 1 < names.size() else ""
		(g.info["hills"] as Array).append({"pos": p, "radius": r, "height": height, "name": nm, "walkable": true})
		if nm != "":
			g.landmark(nm, p)
	# summit heights as built, and dressing (boulders, masts)
	for hi in range(first_hill, (g.info["hills"] as Array).size()):
		var hd: Dictionary = g.info["hills"][hi]
		var c: Vector3 = hd["pos"]
		var top := height_at(g.info, c)
		hd["height"] = top
		_hill_dress(g, c, float(hd["radius"]), top, style, hd["name"], placed[hi - first_hill]["scatter"])


## Outdoor loot rolls around the original rocks. Keep those footprints
## when a summit moves, mirroring only rocks that would block its mast.
## Canyons and structure pads can still cut into the flanks, so seat the
## rocks and their colliders together once Rustfield's ground is final.
static func _hill_dress(g, c: Vector3, r: float, top: float, hs: Dictionary, title: String, scatter: Vector3) -> void:
	var rocks := []
	for k in g.ri(5, 9):
		var a: float = g.rf(0, TAU)
		var tt: float = g.rf(0.35, 0.85)
		var offset := Vector3(cos(a) * r * tt, 0, sin(a) * r * tt)
		var bp := scatter + offset
		if scatter != c and bp.distance_to(c) < 5.0:
			bp = scatter - offset
		var s: float = g.rf(1.0, 2.6)
		var xf: Transform3D = g.xf(bp, g.rf(0, TAU), g.rf(-0.3, 0.3), g.rf(-0.3, 0.3))
		rocks.append({"xf": xf, "size": s, "color": g.jit(hs["rock"], 0.1)})
		g.obstacle(bp, s * 0.8)
	var hill := {"rocks": rocks, "center": c, "name": title, "radius": r}
	if top > 6.0:
		hill["yaw"] = g.rf(0, TAU)
	if g.map_id == "rustfield":
		var rel: Dictionary = g.info["relief"]
		if not rel.has("pending_dress"):
			rel["pending_dress"] = []
		rel["pending_dress"].append(hill)
	else:
		_seat_hill(g, hill)


static func _seat_hill(g, hill: Dictionary) -> void:
	_seat_rocks(g, hill)
	_seat_summit(g, hill)


static func _seat_rocks(g, hill: Dictionary) -> void:
	g.fam = "rock"
	for rock in hill["rocks"]:
		var xf: Transform3D = rock["xf"]
		var s: float = rock["size"]
		var ground := height_at(g.info, xf.origin)
		xf.origin.y = ground + s * 0.25
		var size := Vector3(s * 1.5, s, s * 1.2)
		if g.map_id == "rustfield" and ground < -1.5 and VaultCut.in_gulch(g, xf.origin):
			g.col_box(xf, size)
			VaultCut.split_rock(g, xf, size, rock["color"])
		elif g.map_id == "rustfield":
			Spoil.cover(g, xf, size, rock["color"])
		else:
			g.sbox(xf, size, rock["color"])


static func _seat_summit(g, hill: Dictionary) -> void:
	if hill.has("yaw"):
		var tp: Vector3 = hill["center"]
		tp.y = height_at(g.info, tp)
		g.fam = "steel"
		g.vbox(g.xf(tp + Vector3(0, 5.0, 0)), Vector3(0.35, 10.0, 0.35), Color(0.3, 0.28, 0.26))
		g.vbox(g.xf(tp + Vector3(0, 8.5, 0), hill["yaw"]), Vector3(3.0, 0.18, 0.18), Color(0.3, 0.28, 0.26))
		if g.map_id == "rustfield":
			Spoil.mast(g, tp)
			Ridges.dress(g, tp, hill["name"], hill["radius"])
		g.fam = "concrete"
		g.sbox(g.xf(tp + Vector3(0, 0.3, 0)), Vector3(MAST_HALF * 2.0, 1.0, MAST_HALF * 2.0), Color(0.44, 0.43, 0.4))
		g.gbox(g.xf(tp + Vector3(0, 10.2, 0)), Vector3(0.45, 0.45, 0.45), Color(1.0, 0.15, 0.08))


## A sunken path: carved below the relief, steep-walled or a soft valley,
## ramping up at both ends. Where a road crosses at a decent angle the
## road stays on an overpass deck and the canyon runs underneath.
static func _canyon(g, c: Dictionary, dist: PackedFloat32Array, n: int, half: float, b0: float, cut: Dictionary = {}) -> void:
	if cut.is_empty():
		cut = _cut_profile(c)
	var pts: Array = cut["path"]
	if pts.size() < 2:
		return
	var width: float = cut["width"]
	var outer: float = cut["radius"]
	var depth := float(c.get("depth", 8.0))
	var steep := bool(c.get("steep", true))
	var ramp := float(c.get("ramp", 34.0))
	var cname := String(c.get("name", "Gulch"))
	var vault: bool = g.map_id == "rustfield" and cname == "Vault Cut"
	var grades := {}
	var faces := []
	var hw := width * 0.5
	var arc := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		arc.append(arc[i - 1] + (pts[i] as Vector3).distance_to(pts[i - 1]))
	var L: float = arc[arc.size() - 1]
	# --- overpasses where roads cross
	var decks: Array = []
	for rd in g.info["roads"]:
		var a: Vector3 = rd["from"]
		var b: Vector3 = rd["to"]
		var a2 := Vector2(a.x, a.z)
		var b2 := Vector2(b.x, b.z)
		for i in pts.size() - 1:
			var p2 := Vector2((pts[i] as Vector3).x, (pts[i] as Vector3).z)
			var q2 := Vector2((pts[i + 1] as Vector3).x, (pts[i + 1] as Vector3).z)
			var hit: Variant = Geometry2D.segment_intersects_segment(a2, b2, p2, q2)
			if hit == null:
				continue
			var s: float = arc[i] + p2.distance_to(hit)
			if s < ramp * 0.6 or s > L - ramp * 0.6:
				continue   # near the canyon's ends it is shallow: the road just dips
			var rdir := (b2 - a2).normalized()
			var cdir := (q2 - p2).normalized()
			var sn := absf(rdir.cross(cdir))
			if sn < 0.55:
				continue   # too glancing for a deck: the canyon fades out under the road
			var hp: Vector2 = hit
			var dl := minf(width / sn + 10.0, 64.0)
			decks.append({"pos": Vector3(hp.x, 0, hp.y), "dir": Vector3(rdir.x, 0, rdir.y), "len": dl,
				"width": float(rd["width"]) + 1.2, "road": rd})
	# --- carve (stamp per path segment, nearest segment wins)
	var best := PackedFloat32Array()
	best.resize(n * n)
	best.fill(1e9)
	var bpar := PackedFloat32Array()
	bpar.resize(n * n)
	var touched: Dictionary = {}
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var lo := Vector2(minf(a.x, b.x), minf(a.z, b.z)) - Vector2(hw + 6, hw + 6)
		var hi := Vector2(maxf(a.x, b.x), maxf(a.z, b.z)) + Vector2(hw + 6, hw + 6)
		for iz in range(clampi(int(floor((lo.y + half) / STEP)), 0, n - 1), clampi(int(ceil((hi.y + half) / STEP)), 0, n - 1) + 1):
			for ix in range(clampi(int(floor((lo.x + half) / STEP)), 0, n - 1), clampi(int(ceil((hi.x + half) / STEP)), 0, n - 1) + 1):
				var sp := Vector2(-half + ix * STEP, -half + iz * STEP)
				var q := Geometry2D.get_closest_point_to_segment(sp, Vector2(a.x, a.z), Vector2(b.x, b.z))
				var dd := q.distance_to(sp)
				var k := iz * n + ix
				if dd < best[k]:
					best[k] = dd
					bpar[k] = arc[i] + q.distance_to(Vector2(a.x, a.z))
					touched[k] = true
	var h: PackedFloat32Array = g.info["relief"]["h"]
	var fl := FastNoiseLite.new()
	fl.seed = g.rng.randi()
	fl.frequency = 0.05
	for k in touched:
		var dd: float = best[k]
		if dd > outer:
			continue
		var across: float
		if steep:
			across = 1.0 - smoothstep(hw - 2.5, outer, dd)
		else:
			across = 0.5 + 0.5 * cos(PI * clampf(dd / outer, 0.0, 1.0))
		var s: float = bpar[k]
		var along := clampf(minf(s, L - s) / maxf(ramp, 1.0), 0.0, 1.0)
		along = along * along * (3.0 - 2.0 * along)
		var ix: int = k % n
		var iz: int = k / n
		var sp := Vector3(-half + ix * STEP, 0, -half + iz * STEP)
		# developed ground keeps the canyon out, except right under a deck
		var keep := smoothstep(2.0, 10.0, dist[k])
		for dk in decks:
			if _in_deck(dk, sp, 3.0):
				keep = 1.0
		# never under a cliff face, the water or a keep-clear circle
		if TerrainFeatures.in_void(g.info, sp, 1.0) or g.in_keep(sp, 4.0):
			keep = 0.0
		var cv: int = g.cell(sp.x, sp.z)
		if cv == WorldGen.SOLID or cv == WorldGen.BRIDGE or cv == WorldGen.RESERVED:
			keep = 0.0
		var dep := depth * across * along * keep
		if dep <= 0.05:
			continue
		dep += fl.get_noise_2d(sp.x, sp.z) * 0.6 * across * along * keep
		h[k] = minf(h[k], -dep)
		if vault and cv == WorldGen.FREE and keep < 1.0:
			var weight := VaultCut.apron(g, decks, sp, dd, hw)
			if weight > keep:
				grades[k] = Vector2(h[k], -dep * weight / keep)
	if not g.info.has("canyons"):
		g.info["canyons"] = []
	(g.info["canyons"] as Array).append({"name": cname, "points": pts, "width": width, "depth": depth, "steep": steep})
	g.landmark(cname, pts[pts.size() / 2])
	# canyon walls: rock slabs along the steep edges (visual + a little cover)
	if steep:
		g.fam = "rock"
		var step := 9.0
		var sacc := ramp
		while sacc < L - ramp:
			var pose := TerrainFeatures._pose_at(pts, arc, sacc)
			var cp: Vector3 = pose[0]
			var tg: Vector3 = pose[1]
			var nr := Vector3(-tg.z, 0, tg.x)
			for sg in [-1.0, 1.0]:
				var wp: Vector3 = cp + nr * sg * (hw - 0.5)
				var under := false
				for dk in decks:
					if _in_deck(dk, wp, 4.0):
						under = true
				if under:
					continue
				var top := height_at(g.info, wp + nr * sg * 3.0)
				var bot := height_at(g.info, cp)
				var wh := top - bot
				if wh < 2.0:
					continue
				var slab := Vector3(g.rf(6.0, 9.5), wh + 0.6, g.rf(1.2, 2.4))
				var rock: Color = g.jit(ROCK_DARK if int(sacc) % 2 == 0 else ROCK, 0.08)
				if vault:
					faces.append({"wall": wp, "center": cp, "out": nr * sg, "width": slab.x, "color": rock})
				elif g.map_id == "rustfield":
					Spoil.gulch(g, wp, nr * sg, bot, top, slab.x, rock)
				else:
					var bs := Basis(Vector3.UP, atan2(-tg.z, tg.x)) * Basis(Vector3.RIGHT, sg * 0.18)
					g.vbox(Transform3D(bs, wp + Vector3(0, bot + wh * 0.5, 0)), slab, rock)
			sacc += step
	if vault:
		g.info["relief"]["vault_cut"] = {"grades": grades, "faces": faces}
	for dk in decks:
		_overpass(g, dk, cname)


static func _in_deck(dk: Dictionary, p: Vector3, grow: float) -> bool:
	var d: Vector3 = dk["dir"]
	var rel := p - (dk["pos"] as Vector3)
	var along := rel.x * d.x + rel.z * d.z
	var across := -rel.x * d.z + rel.z * d.x
	return absf(along) <= float(dk["len"]) * 0.5 + grow and absf(across) <= float(dk["width"]) * 0.5 + grow


## Road deck over a canyon: the road stays at y = 0, the canyon passes under.
static func _overpass(g, dk: Dictionary, cname: String) -> void:
	var p: Vector3 = dk["pos"]
	var d: Vector3 = dk["dir"]
	var L := float(dk["len"])
	var w := float(dk["width"])
	var ang := atan2(-d.z, d.x)
	var bs := Basis(Vector3.UP, ang)
	var nr := Vector3(-d.z, 0, d.x)
	g.fam = "concrete"
	var deck := Transform3D(bs, p + Vector3(0, -0.45, 0))
	var span := Vector3(L, 0.9, w)
	g.geo(p).box(deck, span, Color(0.4, 0.39, 0.37), g.map_id == "rustfield")
	g.col_box(deck, span)
	# girders under the deck
	g.fam = "steel"
	for sg in [-0.32, 0.0, 0.32]:
		var beam := Transform3D(bs, p + nr * (sg * w) + Vector3(0, -1.35, 0))
		g.geo(beam.origin).box(beam, Vector3(L - 1.0, 0.9, 0.5), Color(0.3, 0.28, 0.27), g.map_id == "rustfield")
	# side rails (collide) with hazard paint
	for sg in [-1.0, 1.0]:
		g.fam = "concrete"
		g.sbox(Transform3D(bs, p + nr * sg * (w * 0.5 + 0.25) + Vector3(0, 0.55, 0)), Vector3(L, 1.1, 0.5), Color(0.5, 0.49, 0.46))
		g.fam = "paint"
		var k := 0
		var s := -L * 0.5 + 1.0
		while s < L * 0.5 - 0.5:
			g.vbox(Transform3D(bs, p + d * s + nr * sg * (w * 0.5 + 0.52) + Vector3(0, 0.55, 0)), Vector3(1.0, 0.5, 0.04),
				Color(0.9, 0.7, 0.1) if k % 2 == 0 else Color(0.1, 0.1, 0.1))
			s += 1.0
			k += 1
		g.gbox(Transform3D(bs, p + d * (L * 0.5 - 0.6) + nr * sg * (w * 0.5 + 0.25) + Vector3(0, 1.3, 0)), Vector3(0.35, 0.3, 0.35), Color(1.0, 0.8, 0.45))
	# abutment piers down to the canyon floor near each end
	for se in [-1.0, 1.0]:
		for sg in [-1.0, 1.0]:
			var pp: Vector3 = p + d * se * (L * 0.5 - 3.0) + nr * sg * (w * 0.35)
			var fy := height_at(g.info, pp)
			if fy < -1.0:
				g.fam = "concrete"
				g.sbox(g.xf(Vector3(pp.x, fy * 0.5 - 0.5, pp.z), ang), Vector3(1.4, -fy, 1.4), Color(0.36, 0.35, 0.33))
	if g.map_id == "rustfield" and cname == "Vault Cut":
		VaultCut.dress(g, Transform3D(bs, p), L, w, float(dk["road"]["width"]) <= 7.0)
	LevelFeatures.add_deck(g.info, Transform3D(bs, Vector3(p.x, 0, p.z)), Vector2(L * 0.5, w * 0.5), 0.0, 0.0, "road_deck")
	g.landmark(cname + " Underpass", p)


# =====================================================================
# Occupancy grid: too steep -> SOLID, sloped -> SLOPE (no building pads)
# =====================================================================
static func _mark_grid(g, n: int, half: float) -> void:
	var h: PackedFloat32Array = g.info["relief"]["h"]
	var tan_steep := tan(deg_to_rad(STEEP_DEG))
	var tan_flat := tan(deg_to_rad(3.0))
	var steep_n := 0
	for iz in n - 1:
		for ix in n - 1:
			var h00 := h[iz * n + ix]
			var h10 := h[iz * n + ix + 1]
			var h01 := h[(iz + 1) * n + ix]
			var h11 := h[(iz + 1) * n + ix + 1]
			var mx := maxf(maxf(absf(h00), absf(h10)), maxf(absf(h01), absf(h11)))
			if mx < FLAT_EPS:
				continue
			var gx := ((h10 - h00) + (h11 - h01)) / (2.0 * STEP)
			var gz := ((h01 - h00) + (h11 - h10)) / (2.0 * STEP)
			var gd := maxf(Vector2(gx, gz).length(), maxf(absf(h11 - h00), absf(h10 - h01)) / (STEP * 1.4142))
			var val := -1
			if gd > tan_steep:
				val = WorldGen.SOLID
				steep_n += 1
			elif gd > tan_flat or mx > 0.35:
				val = WorldGen.SLOPE
			if val < 0:
				continue
			var x0 := -half + ix * STEP
			var z0 := -half + iz * STEP
			for sz in 2:
				for sx in 2:
					var cx: float = x0 + (float(sx) + 0.5) * WorldGen.CELL
					var cz: float = z0 + (float(sz) + 0.5) * WorldGen.CELL
					var gi: int = g.ci(cz) * g.nc + g.ci(cx)
					var cur: int = g.grid[gi]
					if cur == WorldGen.FREE or (val == WorldGen.SOLID and cur == WorldGen.SLOPE):
						g.grid[gi] = val
	g.info["relief"]["steep_quads"] = steep_n


# =====================================================================
# Queries
# =====================================================================
## Terrain height at p, on top of any ridge drawn there (RustfieldFooting).
## 0 without relief.
static func height_at(info: Dictionary, p: Vector3) -> float:
	var rel: Variant = info.get("relief")
	if not (rel is Dictionary):
		return 0.0
	if rel.has("rise"):
		return base_height(rel, p) + Footing.rise_at(rel, p)
	return base_height(rel, p)


## The bare heightfield at p (exactly on the ground mesh's triangles).
static func base_height(rel: Dictionary, p: Vector3) -> float:
	var n: int = rel["n"]
	var o: float = rel["origin"]
	var fx := (p.x - o) / STEP
	var fz := (p.z - o) / STEP
	if fx < 0.0 or fz < 0.0 or fx >= float(n - 1) or fz >= float(n - 1):
		return 0.0
	var ix := int(fx)
	var iz := int(fz)
	var u := fx - float(ix)
	var v := fz - float(iz)
	var h: PackedFloat32Array = rel["h"]
	var h00 := h[iz * n + ix]
	var h10 := h[iz * n + ix + 1]
	var h01 := h[(iz + 1) * n + ix]
	var h11 := h[(iz + 1) * n + ix + 1]
	# quads split along (0,0)-(1,1), as the mesh and the trimesh are
	if u >= v:
		return h00 + (h10 - h00) * u + (h11 - h10) * v
	return h00 + (h11 - h01) * u + (h01 - h00) * v


static func is_hole(info: Dictionary, p: Vector3) -> bool:
	var rel: Variant = info.get("relief")
	if not (rel is Dictionary):
		return false
	var n: int = rel["n"]
	var o: float = rel["origin"]
	var ix := int(floor((p.x - o) / STEP))
	var iz := int(floor((p.z - o) / STEP))
	if ix < 0 or iz < 0 or ix >= n - 1 or iz >= n - 1:
		return false
	return (rel["holes"] as PackedByteArray)[iz * (n - 1) + ix] != 0


## Cut the ground out over r (snapped outward to the STEP grid). Returns
## the snapped rect. Heights under it are forced to 0 (its rim stays flush).
static func cut_hole(info: Dictionary, r: Rect2) -> Rect2:
	var rel: Dictionary = info["relief"]
	var n: int = rel["n"]
	var o: float = rel["origin"]
	var i0 := clampi(int(floor((r.position.x - o) / STEP)), 0, n - 2)
	var i1 := clampi(int(ceil((r.end.x - o) / STEP)) - 1, 0, n - 2)
	var j0 := clampi(int(floor((r.position.y - o) / STEP)), 0, n - 2)
	var j1 := clampi(int(ceil((r.end.y - o) / STEP)) - 1, 0, n - 2)
	var holes: PackedByteArray = rel["holes"]
	var h: PackedFloat32Array = rel["h"]
	for iz in range(j0, j1 + 1):
		for ix in range(i0, i1 + 1):
			holes[iz * (n - 1) + ix] = 1
	for iz in range(j0, j1 + 2):
		for ix in range(i0, i1 + 2):
			h[iz * n + ix] = 0.0
	var snapped := Rect2(o + i0 * STEP, o + j0 * STEP, (i1 - i0 + 1) * STEP, (j1 - j0 + 1) * STEP)
	(rel["hole_rects"] as Array).append(snapped)
	return snapped


## Max |height| and steepest slope (deg) over a rect: for flat-pad checks.
static func roughness(info: Dictionary, r: Rect2) -> float:
	var rel: Variant = info.get("relief")
	if not (rel is Dictionary):
		return 0.0
	var n: int = rel["n"]
	var o: float = rel["origin"]
	var h: PackedFloat32Array = rel.get("rolling", rel["h"])
	var mx := 0.0
	for iz in range(clampi(int(floor((r.position.y - o) / STEP)), 0, n - 1), clampi(int(ceil((r.end.y - o) / STEP)), 0, n - 1) + 1):
		for ix in range(clampi(int(floor((r.position.x - o) / STEP)), 0, n - 1), clampi(int(ceil((r.end.x - o) / STEP)), 0, n - 1) + 1):
			mx = maxf(mx, absf(h[iz * n + ix]))
	return mx


# =====================================================================
# Ground mesh + collision (replaces WorldGen's flat ground)
# =====================================================================
## Cells free for building count as flat (_mark_grid), but could still roll by
## up to 0.35 m, and everything placed on them stands at y = 0: fences, cars
## and barrels hung over the dips (Tyler 12-24). Make them truly level.
## The old heights stay in rel["rolling"] until the map is built: they decide
## where things go (roughness), so every seed keeps its layout.
static func _level_pads(g, rel: Dictionary) -> void:
	var n: int = rel["n"]
	var h: PackedFloat32Array = rel["h"]
	rel["rolling"] = h.duplicate()
	for iz in n - 1:
		for ix in n - 1:
			var i := iz * n + ix
			var corners := [i, i + 1, i + n, i + n + 1]
			var rolls := false
			for c in corners:
				rolls = rolls or h[c] != 0.0 and absf(h[c]) <= PAD_ROLL
			if not rolls:
				continue
			for k in 4:
				var x: float = -g.half + ix * STEP + (k % 2 + 0.5) * WorldGen.CELL
				var z: float = -g.half + iz * STEP + (k / 2 + 0.5) * WorldGen.CELL
				if g.cell(x, z) in [WorldGen.FREE, WorldGen.ROAD, WorldGen.RESERVED]:
					for c in corners:
						if absf(h[c]) <= PAD_ROLL:
							h[c] = 0.0
					break


static func build_ground(g) -> void:
	var rel: Dictionary = g.info["relief"]
	if g.map_id == "rustfield":
		var previous: String = g.fam
		if rel.has("vault_cut"):
			VaultCut.finish(g, rel["vault_cut"])
			rel.erase("vault_cut")
		g.fam = previous
	_level_pads(g, rel)
	if g.map_id == "rustfield":
		var previous: String = g.fam
		var hills: Array = rel.get("pending_dress", [])
		for hill in hills:
			_seat_rocks(g, hill)   # boulders bring their own colliders
		var drawn := Footing.mark(g)
		for hill in hills:
			_seat_summit(g, hill)
		rel.erase("pending_dress")
		Spoil.yards(g)
		Footing.raise(g, drawn)
		preload("res://scripts/deploy/rustfield_runoff.gd").perimeter(g)
		g.fam = previous
	var n: int = rel["n"]
	var half: float = g.half
	var h: PackedFloat32Array = rel["h"]
	var rolling: PackedFloat32Array = rel["rolling"]
	var holes: PackedByteArray = rel["holes"]
	var noise := FastNoiseLite.new()
	noise.seed = 4711
	noise.frequency = 0.012
	var per := int(round(WorldGen.CHUNK / STEP))   # quads per chunk side
	var nq := n - 1
	var chunks := int(ceil(float(nq) / float(per)))
	var tan_rock := tan(deg_to_rad(30.0))
	var root := Node3D.new()
	root.name = "Ground"
	root.set_meta("draw_lod", false)   # ranged here, not by DrawDistance
	g.root.add_child(root)
	var body := StaticBody3D.new()
	body.name = "GroundBody"
	body.collision_layer = 1
	body.collision_mask = 0
	g.root.add_child(body)
	var stats := {"flat": 0, "relief": 0}
	# Colours belong to the corners, so neighbouring tiles run into each other
	# instead of meeting as squares.
	var tones := {}
	var tone_at := func(ix: int, iz: int) -> Color:
		var key := iz * n + ix
		if not tones.has(key):
			var up := _normal(h, n, ix, iz)
			var fall := Vector2(up.x, up.z).length() / maxf(up.y, 0.01)
			tones[key] = _ground_color(g, noise, Vector3(-half + ix * STEP, h[key], -half + iz * STEP), fall, fall / tan_rock)[1]
		return tones[key]
	for cz in chunks:
		for cx in chunks:
			var q0x := cx * per
			var q0z := cz * per
			var q1x := mini(q0x + per, nq)
			var q1z := mini(q0z + per, nq)
			var flat := true
			for iz in range(q0z, q1z + 1):
				for ix in range(q0x, q1x + 1):
					if absf(rolling[iz * n + ix]) > 0.001:
						flat = false
						break
				if not flat:
					break
			if flat:
				for iz in range(q0z, q1z):
					for ix in range(q0x, q1x):
						if holes[iz * nq + ix] != 0:
							flat = false
							break
					if not flat:
						break
			var geo = g.road_geo.get_script().new()
			var x0 := -half + q0x * STEP
			var z0 := -half + q0z * STEP
			var x1 := -half + q1x * STEP
			var z1 := -half + q1z * STEP
			if flat:
				stats["flat"] += 1
				# 8 m tiles, coloured as before
				var s8 := STEP * 2.0
				for iz in range(q0z, q1z, 2):
					for ix in range(q0x, q1x, 2):
						var a := Vector3(-half + ix * STEP, 0, -half + iz * STEP)
						var jx := mini(ix + 2, q1x)
						var jz := mini(iz + 2, q1z)
						var b := Vector3(-half + jx * STEP, 0, -half + jz * STEP)
						geo.use(_ground_color(g, noise, a + Vector3(s8, 0, s8) * 0.5, 0.0, 0.0)[0])
						g.jit(Color.BLACK)   # one draw per tile, so the rest of the layout stays put
						var up := Vector3.UP
						var ca: Color = tone_at.call(ix, iz)
						var cb: Color = tone_at.call(jx, jz)
						_vtri(geo, a, Vector3(b.x, 0, a.z), b, up, up, up, ca, tone_at.call(jx, iz), cb)
						_vtri(geo, a, b, Vector3(a.x, 0, b.z), up, up, up, ca, cb, tone_at.call(ix, jz))
				g.add_shape(body, g.box_shape(Vector3(x1 - x0, 2.0, z1 - z0)), Transform3D(Basis(), Vector3((x0 + x1) * 0.5, -1.0, (z0 + z1) * 0.5)))
			else:
				stats["relief"] += 1
				var faces := PackedVector3Array()
				for iz in range(q0z, q1z):
					for ix in range(q0x, q1x):
						if holes[iz * nq + ix] != 0:
							continue
						var xa := -half + ix * STEP
						var za := -half + iz * STEP
						var p00 := Vector3(xa, h[iz * n + ix], za)
						var p10 := Vector3(xa + STEP, h[iz * n + ix + 1], za)
						var p01 := Vector3(xa, h[(iz + 1) * n + ix], za + STEP)
						var p11 := Vector3(xa + STEP, h[(iz + 1) * n + ix + 1], za + STEP)
						var gx := ((p10.y - p00.y) + (p11.y - p01.y)) / (2.0 * STEP)
						var gz := ((p01.y - p00.y) + (p11.y - p10.y)) / (2.0 * STEP)
						var slope := Vector2(gx, gz).length()
						var cc := Vector3(xa + STEP * 0.5, (p00.y + p11.y) * 0.5, za + STEP * 0.5)
						geo.use(_ground_color(g, noise, cc, slope, slope / tan_rock)[0])
						g.jit(Color.BLACK)   # as above
						var c00: Color = tone_at.call(ix, iz)
						var c11: Color = tone_at.call(ix + 1, iz + 1)
						var n00 := _normal(h, n, ix, iz)
						var n10 := _normal(h, n, ix + 1, iz)
						var n01 := _normal(h, n, ix, iz + 1)
						var n11 := _normal(h, n, ix + 1, iz + 1)
						# split along p00-p11 (see height_at); CCW seen from above
						_vtri(geo, p00, p10, p11, n00, n10, n11, c00, tone_at.call(ix + 1, iz), c11)
						_vtri(geo, p00, p11, p01, n00, n11, n01, c00, c11, tone_at.call(ix, iz + 1))
						faces.append_array([p00, p10, p11, p00, p11, p01])
				if not faces.is_empty():
					var shape := ConcavePolygonShape3D.new()
					shape.backface_collision = true
					shape.set_faces(faces)
					g.add_shape(body, shape, Transform3D())
			var mi: MeshInstance3D = geo.commit(root, g.mat_w, "Ground_%d_%d" % [cx, cz])
			if mi:
				mi.visibility_range_end = GROUND_RANGE
				mi.visibility_range_end_margin = 80.0
				mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if rel.has("rise"):
		Footing.collide(g, body)
	rel["chunks"] = stats
	# rim outside the square (under / beyond the cliffs): flat, 24 m wide
	var rim = g.road_geo.get_script().new()
	rim.use("sand")
	var e := half + 24.0
	var rc := Color(0.3, 0.27, 0.22)
	for qd in [[-e, -e, e, -half], [-e, half, e, e], [-e, -half, -half, half], [half, -half, e, half]]:
		rim.quad(qd[0], qd[1], qd[2], qd[3], 0.0, rc)
	rim.commit(root, g.mat_w, "GroundRim")
	for bx in [[0.0, -half - 12.0, e * 2.0, 24.0], [0.0, half + 12.0, e * 2.0, 24.0], [-half - 12.0, 0.0, 24.0, half * 2.0], [half + 12.0, 0.0, 24.0, half * 2.0]]:
		g.add_shape(body, g.box_shape(Vector3(bx[2], 2.0, bx[3])), Transform3D(Basis(), Vector3(bx[0], -1.0, bx[1])))


static func _vtri(geo, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3,
		ca: Color, cb: Color, cc: Color) -> void:
	geo.v.append(a); geo.v.append(b); geo.v.append(c)
	geo.n.append(na); geo.n.append(nb); geo.n.append(nc)
	geo.c.append(ca); geo.c.append(cb); geo.c.append(cc)


static func _normal(h: PackedFloat32Array, n: int, ix: int, iz: int) -> Vector3:
	var hl := h[iz * n + maxi(ix - 1, 0)]
	var hr := h[iz * n + mini(ix + 1, n - 1)]
	var hd := h[maxi(iz - 1, 0) * n + ix]
	var hu := h[mini(iz + 1, n - 1) * n + ix]
	return Vector3(hl - hr, 2.0 * STEP, hd - hu).normalized()


## [family, colour] for a ground patch (matches WorldGen's flat ground
## palette, plus rock on steep faces and darker canyon floors).
static func _ground_color(g, noise: FastNoiseLite, c: Vector3, slope: float, rockiness: float) -> Array:
	var col: Color = g.OPEN_GROUND
	var d: Dictionary = g.district_at(c)
	var gf := "sand"
	if not d.is_empty():
		col = g.STYLE_GROUND.get(d["style"], g.OPEN_GROUND)
		gf = String(g.GROUND_FAMILY.get(d["style"], "dirt"))
	elif noise.get_noise_2d(c.x * 0.5 + 900.0, c.z * 0.5) > 0.25:
		gf = "dirt"
	var biome: bool = not g.bground.is_empty()
	if biome:   # cave rock / lunar regolith palette, as on the flat biome ground
		var bk := String(d["style"]) if not d.is_empty() else "open"
		col = (g.bground["cols"] as Dictionary).get(bk, g.bground["cols"]["open"])
		gf = String((g.bground["fams"] as Dictionary).get(bk, g.bground["fams"]["open"]))
	col = g.tint(col, g.zone_at(c))
	var nv := noise.get_noise_2d(c.x, c.z)
	var nv2 := noise.get_noise_2d(c.x * 4.0 + 500.0, c.z * 4.0)
	col = col.darkened(clampf(nv * 0.35, -0.2, 0.25))
	if not biome:
		col = col.lerp(Color(0.5, 0.44, 0.32), clampf(nv2 * 0.25, 0.0, 0.15))
	if c.y > 2.0 and not biome:
		col = col.lerp(Color(0.47, 0.44, 0.3), clampf((c.y - 2.0) / 10.0, 0.0, 0.35))   # dry grass on the heights
	elif c.y < -1.5:
		col = col.darkened(clampf((-c.y - 1.5) / 12.0, 0.0, 0.35))                    # shaded canyon floors
	if rockiness > 0.7:
		gf = "rock"
		col = col.lerp(g.tint(ROCK, g.zone_at(c)), clampf((rockiness - 0.7) * 2.0, 0.0, 0.85))
	elif slope > 0.12 and gf == "sand":
		gf = "dirt"
	return [gf, col]
