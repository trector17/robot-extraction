class_name CaveFeatures
extends RefCounted
## The Underworks (biome "underground", see Biome): a vast mining / hangar
## complex under the rock. Built from WorldGen's generator `g` (a
## WorldGen._Gen) through Biome.build_pre / build_post, so every piece goes
## through the same occupancy grid, chunked meshes and chunked collision.
##
## build_pre (claims grid cells, before the ground and buildings):
##   rock_walls   cavern walls from the floor to the roof that split the map
##                into huge caverns; every road that crosses a wall and every
##                listed tunnel point leaves a wide tunnel with a lintel
##   ledges       two-tier rock ledges with ramps (multi-level ground) and a
##                container on top; registered as hills for the minimap
##   collapses    fallen roof slabs and a broken arch
##   arches       steel support arches over the roads, with work lights
##   set_pieces   "boring_machine" (a dead tunnel borer), "vault_door"
## build_post (visual only):
##   ceiling      one rock roof mesh over the whole map with stalactites,
##                facing down (culled from above), no collision
##   rails        mine-cart rails and carts along the main roads
##   lamp strings bulbs hung along the roads
##   ore veins    glowing seams on the cavern walls and crystal clusters
##   lift shafts  freight-elevator headframes over every extract
##   flood pools  shallow pools the "flood" condition raises
##   chasms       a matte black void over "chasm" water bodies
##
## Data (maps.json biome_cfg): ceiling {height [lo, hi], stalactites},
## rock_walls [{name, points, thickness, tunnels, tunnel_width}],
## ledges [{name, at, rot}], collapses [{name, at}], arches (count),
## work_lights (count), ore_veins (count), flood_pools [{name, at, radius}],
## set_pieces [{kind, name, at, rot}].

const ROCK := Color(0.25, 0.22, 0.2)
const ROCK2 := Color(0.19, 0.17, 0.16)
const STEEL := Color(0.27, 0.28, 0.3)
const HAZARD := Color(0.85, 0.62, 0.12)
const LAMP := Color(1.0, 0.82, 0.5)
const LAMP_RED := Color(1.0, 0.35, 0.25)
const ORE := [Color(0.25, 0.95, 1.0), Color(0.7, 0.35, 1.0), Color(1.0, 0.7, 0.2)]
const DEFAULT_CEILING := [30.0, 42.0]


# =================================================================== pre
static func build_pre(g, c: Dictionary) -> void:
	var b: Dictionary = g.info["biome"]
	b["lamp_geo"] = g.road_geo.get_script().new()
	b["lamp_geo_red"] = g.road_geo.get_script().new()
	var lo_hi: Array = (c.get("ceiling", {}) as Dictionary).get("height", DEFAULT_CEILING)
	b["ceiling"] = {"lo": float(lo_hi[0]), "hi": float(lo_hi[1]), "seed": hash(String(g.map_id)) % 100000}
	_rock_walls(g, c)
	for i in (c.get("ledges", []) as Array).size():
		var l: Dictionary = c["ledges"][i]
		_ledge(g, MapDB.v3(l["at"]), deg_to_rad(float(l.get("rot", 0.0))), String(l.get("name", "Ledge %d" % (i + 1))))
	for col in c.get("collapses", []):
		_collapse(g, MapDB.v3(col["at"]), String(col.get("name", "Collapse")))
	for sp in c.get("set_pieces", []):
		var at := MapDB.v3(sp.get("at", [0, 0]))
		var rot := deg_to_rad(float(sp.get("rot", 0.0)))
		match String(sp.get("kind", "")):
			"boring_machine":
				_boring_machine(g, at, rot, String(sp.get("name", "Tunnel Borer")))
			"vault_door":
				_vault_door(g, at, rot, String(sp.get("name", "Vault Door")))
	_arches(g, int(c.get("arches", 22)))
	_rails(g)   # carts claim cells, so before the spawn spots
	_district_lights(g, int(c.get("work_lights", 26)))


## Ceiling height at a point (also used by tests and the ceiling mesh).
static func ceiling_y(b: Dictionary, x: float, z: float) -> float:
	var cl: Dictionary = b.get("ceiling", {})
	if cl.is_empty():
		return 36.0
	var n: FastNoiseLite = cl.get("noise")
	if n == null:
		n = FastNoiseLite.new()
		n.seed = int(cl.get("seed", 1))
		n.frequency = 0.012
		n.fractal_octaves = 3
		cl["noise"] = n
	var v := n.get_noise_2d(x, z) * 0.5 + 0.5
	return lerpf(float(cl["lo"]), float(cl["hi"]), clampf(v, 0.0, 1.0))


## True when cells within r of p hold a road, bridge or reserved cell.
static func _near_open_cells(g, p: Vector3, r: float) -> bool:
	var half: float = g.half
	for iz in range(g.ci(p.z - r), g.ci(p.z + r) + 1):
		for ix in range(g.ci(p.x - r), g.ci(p.x + r) + 1):
			var cx := -half + (float(ix) + 0.5) * WorldGen.CELL
			var cz := -half + (float(iz) + 0.5) * WorldGen.CELL
			if Vector2(cx - p.x, cz - p.z).length() > r:
				continue
			var v: int = g.grid[iz * g.nc + ix]
			if v == WorldGen.ROAD or v == WorldGen.BRIDGE or v == WorldGen.RESERVED:
				return true
	return false


# ------------------------------------------------------------ rock walls
static func _rock_walls(g, c: Dictionary) -> void:
	for wdef in c.get("rock_walls", []):
		var pts := TerrainFeatures._sample_path(wdef.get("points", []), false, 5.0)
		if pts.size() < 2:
			continue
		var th := float(wdef.get("thickness", 12.0))
		var tw := float(wdef.get("tunnel_width", 22.0))
		var tunnels: Array = []
		for t in wdef.get("tunnels", []):
			tunnels.append(MapDB.v3(t))
		var last_rock: Variant = null
		var gap := false
		var blocks := 0
		for i in pts.size():
			var p: Vector3 = pts[i]
			var nxt: Vector3 = pts[mini(i + 1, pts.size() - 1)]
			var prv: Vector3 = pts[maxi(i - 1, 0)]
			var dir := (nxt - prv).normalized()
			if TerrainFeatures.in_void(g.info, p, -th):
				last_rock = null   # deep in the cliffs: the cliff is the wall
				gap = false
				continue
			var open: bool = absf(p.z - float(g.wall_z)) < th * 0.5 + 16.0 or g.in_keep(p, th * 0.5 + 4.0) \
				or _near_open_cells(g, p, th * 0.5 + 3.0)
			for t in tunnels:
				if Vector2(p.x - (t as Vector3).x, p.z - (t as Vector3).z).length() < tw * 0.5:
					open = true
			if open:
				gap = true
				continue
			if gap and last_rock != null:
				_tunnel_mouth(g, last_rock, p, th)
			gap = false
			_rock_block(g, p, dir, th, blocks)
			blocks += 1
			last_rock = p
		if blocks > 0:
			(g.info["biome"]["set_pieces"] as Array).append(String(wdef.get("name", "Cavern Wall")))


static func _rock_block(g, p: Vector3, dir: Vector3, th: float, idx: int) -> void:
	var ang := atan2(-dir.z, dir.x)
	var top: float = ceiling_y(g.info["biome"], p.x, p.z) + 6.0
	g.fam = "rock"
	# collision: one slab from the floor to above the roof
	g.col_box(g.xf(p + Vector3(0, top * 0.5, 0), ang), Vector3(5.8, top, th))
	# visual: a rough stack that bulges and narrows upward
	var y := 0.0
	var k := 0
	while y < top and k < 5:
		var h: float = g.rf(7.0, 14.0)
		var w: float = th * g.rf(0.8, 1.15) * (1.0 - float(k) * 0.06)
		var off: Vector3 = Vector3(-dir.z, 0, dir.x) * g.rf(-1.2, 1.2)
		g.vbox(g.xf(p + off + Vector3(0, y + h * 0.5, 0), ang + g.rf(-0.12, 0.12), g.rf(-0.05, 0.05), g.rf(-0.05, 0.05)),
			Vector3(g.rf(6.0, 8.0), h, w), g.jit(ROCK if k % 2 == 0 else ROCK2, 0.1))
		y += h * 0.85
		k += 1
	# boulders at the foot
	if g.chance(0.5):
		var side: Vector3 = Vector3(-dir.z, 0, dir.x) * (th * 0.5 + 0.6) * (1.0 if g.chance(0.5) else -1.0)
		var s: float = g.rf(1.0, 2.2)
		g.vbox(g.xf(p + side + Vector3(0, s * 0.35, 0), g.rf(0, TAU), g.rf(-0.3, 0.3)), Vector3(s * 1.5, s, s * 1.2), g.jit(ROCK2, 0.1))
	# glowing ore seams on the faces
	if idx % 3 == 0:
		var oc: Color = ORE[idx % ORE.size()]
		for sgn in [-1.0, 1.0]:
			var fp: Vector3 = p + Vector3(-dir.z, 0, dir.x) * (th * 0.5 + 0.05) * sgn
			var sh: float = g.rf(3.0, 9.0)
			g.gbox(g.xf(fp + Vector3(0, g.rf(1.0, 4.0) + sh * 0.5, 0), ang, g.rf(-0.5, 0.5)), Vector3(g.rf(0.2, 0.5), sh, 0.18), oc)
	g.mark_circle(p, th * 0.5 + 1.0, WorldGen.SOLID)
	g.obstacle(p, th * 0.5)


## Lintel over a tunnel through a cavern wall: rock beam, steel sets and
## lamps underneath.
static func _tunnel_mouth(g, a: Vector3, b: Vector3, th: float) -> void:
	var gapv := b - a
	var L := gapv.length()
	if L < 8.0 or L > 80.0:
		return
	var mid := (a + b) * 0.5
	var ang := atan2(-gapv.z, gapv.x)
	var h: float = minf(14.0, ceiling_y(g.info["biome"], mid.x, mid.z) - 6.0)
	g.fam = "rock"
	g.vbox(g.xf(mid + Vector3(0, h + 3.0, 0), ang), Vector3(L + 4.0, 6.0, th * 0.9), g.jit(ROCK2, 0.08))
	g.fam = "steel"
	g.vbox(g.xf(mid + Vector3(0, h - 0.3, 0), ang), Vector3(L, 0.7, 0.8), STEEL)
	var lg = g.info["biome"]["lamp_geo"]
	var n := int(L / 6.0)
	for k in n:
		var lp: Vector3 = a.lerp(b, (float(k) + 0.5) / float(n)) + Vector3(0, h - 0.9, 0)
		lg.box(g.xf(lp, ang), Vector3(0.9, 0.25, 0.4), LAMP)
	if g.chance(0.6):
		Biome.work_light(g, mid + Vector3(0, h - 2.0, 0), LAMP, 1.6, 26.0)


# ---------------------------------------------------------------- ledges
## Two-tier ledge: tier 1 (3.6 m) reached by a ramp from the floor, tier 2
## (7.2 m) by a ramp on tier 1. Local frame: x along the ledge, z depth.
const LEDGE_H1 := 3.6
const LEDGE_H2 := 7.2

static func _ledge(g, at: Vector3, rot: float, nm: String) -> void:
	var circles := [[Vector3(0, 0, 5), 19.0]]
	var p: Variant = Biome.find_footprint(g, at, rot, circles, 80.0)
	if p == null:
		return
	var c: Vector3 = p
	var bs := Basis(Vector3.UP, rot)
	var L := func(v: Vector3) -> Vector3: return c + bs * v
	var col: Color = g.jit(ROCK, 0.06)
	var top_col := Color(0.32, 0.29, 0.25)
	g.fam = "rock"
	# tier 1: x [-10, 10], z [-8, 8]
	g.sbox(Transform3D(bs, L.call(Vector3(0, LEDGE_H1 * 0.5, 0))), Vector3(20, LEDGE_H1, 16), col)
	g.fam = "concrete"
	g.vbox(Transform3D(bs, L.call(Vector3(0, LEDGE_H1 + 0.03, 0))), Vector3(19.6, 0.06, 15.6), top_col)
	# tier 2: x [-10, -1], z [-8, 1]
	g.fam = "rock"
	g.sbox(Transform3D(bs, L.call(Vector3(-5.5, LEDGE_H2 * 0.5, -3.5))), Vector3(9, LEDGE_H2, 9), g.jit(ROCK2, 0.06))
	g.fam = "concrete"
	g.vbox(Transform3D(bs, L.call(Vector3(-5.5, LEDGE_H2 + 0.03, -3.5))), Vector3(8.6, 0.06, 8.6), top_col)
	# ramp 1: floor at z = 22 up to tier 1 at z = 8, x [2, 8]
	_wedge(g, c, bs, Vector3(2, 0, 22), Vector3(8, 0, 22), Vector3(2, LEDGE_H1, 8), Vector3(8, LEDGE_H1, 8), 0.0, Color(0.36, 0.33, 0.29))
	# ramp 2: tier 1 at x = 9 up to tier 2 at x = -1, z [-7, -2]
	_wedge(g, c, bs, Vector3(9, LEDGE_H1, -7), Vector3(9, LEDGE_H1, -2), Vector3(-1, LEDGE_H2, -7), Vector3(-1, LEDGE_H2, -2), LEDGE_H1, Color(0.36, 0.33, 0.29))
	# railings (visual) on the open edges, hazard paint on the lips
	g.fam = "steel"
	for seg in [[Vector3(-10, LEDGE_H1, 8), Vector3(1.6, LEDGE_H1, 8)], [Vector3(10, LEDGE_H1, -8), Vector3(10, LEDGE_H1, 8)],
			[Vector3(-1, LEDGE_H2, 1), Vector3(-10, LEDGE_H2, 1)], [Vector3(-1, LEDGE_H2, 1), Vector3(-1, LEDGE_H2, -1.6)]]:
		var a: Vector3 = L.call(seg[0])
		var b2: Vector3 = L.call(seg[1])
		var d := b2 - a
		var ang := atan2(-d.z, d.x)
		g.vbox(g.xf((a + b2) * 0.5 + Vector3(0, 1.05, 0), ang), Vector3(d.length(), 0.08, 0.08), HAZARD)
		g.vbox(g.xf((a + b2) * 0.5 + Vector3(0, 0.08, 0), ang), Vector3(d.length(), 0.16, 0.3), HAZARD.darkened(0.2))
		var n := maxi(1, int(d.length() / 2.5))
		for k in n + 1:
			g.vbox(g.xf(a.lerp(b2, float(k) / float(n)) + Vector3(0, 0.55, 0)), Vector3(0.08, 1.1, 0.08), STEEL)
	# ore seams on the cliff faces of the ledge
	for k in 3:
		var fp: Vector3 = L.call(Vector3(g.rf(-9.0, 9.0), g.rf(0.6, 2.6), -8.05))
		g.gbox(Transform3D(bs, fp), Vector3(g.rf(1.0, 3.0), g.rf(0.15, 0.4), 0.12), ORE[k % ORE.size()])
	# work lamp on tier 2
	var lamp_p: Vector3 = L.call(Vector3(-9.2, LEDGE_H2, -7.2))
	g.vbox(g.xf(lamp_p + Vector3(0, 2.5, 0)), Vector3(0.18, 5.0, 0.18), STEEL)
	(g.info["biome"]["lamp_geo"]).box(g.xf(lamp_p + Vector3(0.4, 5.0, 0.4), rot), Vector3(0.9, 0.5, 0.6), LAMP)
	Biome.work_light(g, lamp_p + Vector3(1.5, 5.5, 1.5), LAMP, 1.8, 24.0)
	g.mark_circle(c + bs * Vector3(0, 0, 5), 19.0, WorldGen.SOLID)
	g.obstacle(c + bs * Vector3(0, 0, 5), 12.0)
	var hp: Vector3 = c + bs * Vector3(0, 0, 5)
	if not g.info.has("hills"):
		g.info["hills"] = []
	(g.info["hills"] as Array).append({"pos": hp, "radius": 19.0, "height": LEDGE_H1, "name": nm, "kind": "ledge"})
	(g.info["biome"]["perches"] as Array).append({"pos": L.call(Vector3(-5.5, LEDGE_H2 + 0.05, -4.5)), "zone": g.zone_at(c), "kind": "crate"})
	(g.info["biome"]["set_pieces"] as Array).append(nm)
	g.landmark(nm, c)


## Ramp: low edge a0-a1 (on base y), high edge b0-b1. Convex collision and
## a sloped deck with side faces.
static func _wedge(g, c: Vector3, bs: Basis, a0: Vector3, a1: Vector3, b0: Vector3, b1: Vector3, base_y: float, col: Color) -> void:
	var lb0 := Vector3(b0.x, base_y, b0.z)
	var lb1 := Vector3(b1.x, base_y, b1.z)
	var pts := PackedVector3Array([a0, a1, b0, b1, lb0, lb1])
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	g.add_shape(g.chunk(c)["body"], shape, Transform3D(bs, c))
	g.fam = "concrete"
	var gg = g.geo(c)
	var W := func(v: Vector3) -> Vector3: return c + bs * v
	var mid: Vector3 = W.call((a0 + a1 + b0 + b1) * 0.25 + Vector3(0, -1, 0))
	_face(gg, W.call(a0), W.call(a1), W.call(b1), mid, col)
	_face(gg, W.call(a0), W.call(b1), W.call(b0), mid, col)
	_face(gg, W.call(a0), W.call(b0), W.call(lb0), mid, col.darkened(0.2))
	_face(gg, W.call(a1), W.call(lb1), W.call(b1), mid, col.darkened(0.2))
	_face(gg, W.call(b0), W.call(b1), W.call(lb1), mid, col.darkened(0.25))
	_face(gg, W.call(b0), W.call(lb1), W.call(lb0), mid, col.darkened(0.25))
	# hazard chevrons on the deck, lying on the slope
	var up_dir: Vector3 = (bs * (b0 - a0)).normalized()
	var across: Vector3 = (bs * (a1 - a0)).normalized()
	var nrm := up_dir.cross(across)
	if nrm.y < 0.0:
		nrm = -nrm
	g.fam = "paint"
	for k in 4:
		var t := (float(k) + 0.5) / 4.0
		var ctr: Vector3 = W.call(((a0 + a1) * 0.5).lerp((b0 + b1) * 0.5, t)) + nrm * 0.03
		g.vbox(Transform3D(Basis(across, nrm, up_dir), ctr), Vector3(a0.distance_to(a1) * 0.85, 0.03, 0.35), HAZARD)


## One triangle facing away from `inside`.
static func _face(gg, a: Vector3, b: Vector3, d: Vector3, inside: Vector3, col: Color) -> void:
	var n := (b - a).cross(d - a)
	var ctr := (a + b + d) / 3.0
	if n.dot(ctr - inside) > 0.0:
		var t := b
		b = d
		d = t
		n = -n
	gg._tri(a, b, d, (-n).normalized(), col)


## Triangle visible from the side `view_n` points to (e.g. DOWN for the roof).
static func _tri_toward(gg, a: Vector3, b: Vector3, d: Vector3, view_n: Vector3, col: Color) -> void:
	var cr := (b - a).cross(d - a)
	if cr.dot(view_n) > 0.0:
		var t := b
		b = d
		d = t
	gg._tri(a, b, d, view_n, col)


# ------------------------------------------------------------- collapses
static func _collapse(g, at: Vector3, nm: String) -> void:
	var p: Variant = Biome.find_footprint(g, at, 0.0, [[Vector3.ZERO, 14.0]], 70.0)
	if p == null:
		return
	var c: Vector3 = p
	g.fam = "rock"
	for k in g.ri(5, 8):
		var a: float = g.rf(0, TAU)
		var d: float = g.rf(0.0, 9.0)
		var sp := c + Vector3(cos(a) * d, 0, sin(a) * d)
		var sz := Vector3(g.rf(5.0, 9.0), g.rf(1.2, 2.4), g.rf(4.0, 7.0))
		var t: Transform3D = g.xf(sp + Vector3(0, sz.y * 0.5 + g.rf(0.0, 1.6), 0), g.rf(0, TAU), g.rf(-0.45, 0.45), g.rf(-0.35, 0.35))
		g.sbox(t, sz, g.jit(ROCK, 0.1))
	# a bent steel set lying in the rubble
	g.fam = "rust"
	g.vbox(g.xf(c + Vector3(3, 1.4, -2), g.rf(0, TAU), 0.3, 0.9), Vector3(14, 0.7, 0.7), Color(0.42, 0.24, 0.14))
	g.vbox(g.xf(c + Vector3(-2, 1.0, 3), g.rf(0, TAU), -0.2, 1.2), Vector3(10, 0.7, 0.7), Color(0.38, 0.22, 0.13))
	g.fam = "paint"
	for k in 4:   # warning barriers around it
		var a := TAU * float(k) / 4.0 + 0.4
		var bp := c + Vector3(cos(a), 0, sin(a)) * 13.0
		g.vbox(g.xf(bp + Vector3(0, 0.55, 0), a + PI * 0.5), Vector3(3.0, 0.4, 0.15), HAZARD)
		g.vbox(g.xf(bp + Vector3(-1.2, 0.5, 0).rotated(Vector3.UP, a + PI * 0.5), 0), Vector3(0.12, 1.0, 0.12), STEEL)
	g.mark_circle(c, 12.5, WorldGen.SOLID)
	g.obstacle(c, 11.0)
	(g.info["biome"]["set_pieces"] as Array).append(nm)
	g.landmark(nm, c)


# --------------------------------------------------------------- arches
## Steel support arches straddling the roads, each with a lamp.
static func _arches(g, want: int) -> void:
	var roads: Array = g.info.get("roads", [])
	var placed := 0
	var lg = g.info["biome"]["lamp_geo"]
	var spots: Array = []
	# winding roads come as many short pieces: a candidate every ~40 m of road
	var run := 0.0
	for rd in roads:
		var a: Vector3 = rd["from"]
		var b: Vector3 = rd["to"]
		var L := a.distance_to(b)
		if L < 3.0:
			continue
		run += L
		if run < 40.0:
			continue
		run = 0.0
		spots.append([(a + b) * 0.5, (b - a).normalized(), float(rd["width"])])
	# spread over the map: shuffle with the layout rng
	for i in range(spots.size() - 1, 0, -1):
		var j: int = g.rng.randi() % (i + 1)
		var t: Variant = spots[i]
		spots[i] = spots[j]
		spots[j] = t
	var used: Array = []
	for s in spots:
		if placed >= want:
			break
		var p: Vector3 = s[0]
		var dir: Vector3 = s[1]
		var w: float = s[2]
		var close := false
		for u in used:
			if (u as Vector3).distance_to(p) < 45.0:
				close = true
		if close:
			continue
		var perp := Vector3(-dir.z, 0, dir.x)
		var off := w * 0.5 + 3.8   # roads claim cells to w / 2 + 1
		var pa := p + perp * off
		var pb := p - perp * off
		if not _pillar_ok(g, pa) or not _pillar_ok(g, pb):
			continue
		var ang := atan2(-perp.z, perp.x)
		var top: float = minf(ceiling_y(g.info["biome"], p.x, p.z), 24.0)
		g.fam = "steel"
		for q in [pa, pb]:
			g.sbox(g.xf(q + Vector3(0, top * 0.5, 0)), Vector3(1.6, top, 1.6), STEEL)
			g.vbox(g.xf(q + Vector3(0, 0.5, 0)), Vector3(2.2, 1.0, 2.2), Color(0.3, 0.29, 0.27))
			g.fam = "paint"
			g.vbox(g.xf(q + Vector3(0, 1.6, 0)), Vector3(1.66, 0.5, 1.66), HAZARD)
			g.fam = "steel"
			g.mark_circle(q, 2.0, WorldGen.SOLID)
			g.obstacle(q, 1.2)
		var span := off * 2.0
		g.vbox(g.xf(p + Vector3(0, top - 2.0, 0), ang), Vector3(span + 1.6, 1.4, 1.2), STEEL.darkened(0.1))
		# knee braces
		for sgn in [-1.0, 1.0]:
			var kp: Vector3 = p + perp * sgn * (off - 2.2) + Vector3(0, top - 4.2, 0)
			g.vbox(Transform3D(Basis(Vector3.UP, ang) * Basis(Vector3(0, 0, 1), 0.78 * sgn), kp), Vector3(5.0, 0.5, 0.5), STEEL)
		lg.box(g.xf(p + Vector3(0, top - 2.9, 0), ang), Vector3(2.4, 0.3, 0.6), LAMP)
		if placed % 2 == 0:
			Biome.work_light(g, p + Vector3(0, top - 4.0, 0), LAMP, 1.7, 28.0)
		used.append(p)
		placed += 1
	g.info["biome"]["arches"] = placed


static func _pillar_ok(g, q: Vector3) -> bool:
	if TerrainFeatures.in_void(g.info, q, 3.0) or g.in_keep(q, 2.0) or absf(q.z - float(g.wall_z)) < 8.0:
		return false
	for iz in range(g.ci(q.z - 1.8), g.ci(q.z + 1.8) + 1):
		for ix in range(g.ci(q.x - 1.8), g.ci(q.x + 1.8) + 1):
			if g.grid[iz * g.nc + ix] != WorldGen.FREE:
				return false
	return true


# ------------------------------------------------------------ set pieces
## A dead tunnel boring machine: cutter head, shield and trailing gantry.
static func _boring_machine(g, at: Vector3, rot: float, nm: String) -> void:
	var circles := [[Vector3(-12, 0, 0), 8.0], [Vector3(0, 0, 0), 8.0], [Vector3(12, 0, 0), 8.0]]
	var p: Variant = Biome.find_footprint(g, at, rot, circles, 90.0)
	if p == null:
		return
	var c: Vector3 = p
	var bs := Basis(Vector3.UP, rot)
	var side := Basis(Vector3(0, 0, 1), PI * 0.5)   # cylinder axis along local x
	g.fam = "paint"
	var body := Color(0.62, 0.45, 0.12)
	# shield (lying cylinder)
	var sh := Transform3D(bs * side, c + bs * Vector3(-2, 5.2, 0))
	g.geo(c).cyl(sh, 5.2, 5.2, 16.0, body, 16)
	g.col_box(Transform3D(bs, c + bs * Vector3(-2, 4.6, 0)), Vector3(16.0, 9.2, 9.6))
	# cutter head disc with teeth
	g.fam = "steel"
	var head := Transform3D(bs * side, c + bs * Vector3(7.0, 5.6, 0))
	g.geo(c).cyl(head, 6.4, 6.4, 1.6, STEEL, 20)
	g.col_box(Transform3D(bs, c + bs * Vector3(7.0, 5.6, 0)), Vector3(1.8, 11.0, 11.0))
	for k in 12:
		var a := TAU * float(k) / 12.0
		var tp := c + bs * Vector3(8.0, 5.6 + sin(a) * 4.8, cos(a) * 4.8)
		g.vbox(Transform3D(bs, tp), Vector3(0.6, 0.7, 0.7), Color(0.55, 0.55, 0.57))
		if k % 3 == 0:
			g.gbox(Transform3D(bs, c + bs * Vector3(8.1, 5.6 + sin(a) * 2.4, cos(a) * 2.4)), Vector3(0.2, 0.5, 0.5), ORE[0])
	# trailing gantry: two portal frames and a conveyor
	g.fam = "rust"
	for gx in [-14.0, -20.0]:
		for sz in [-3.6, 3.6]:
			g.sbox(Transform3D(bs, c + bs * Vector3(gx, 3.5, sz)), Vector3(0.6, 7.0, 0.6), Color(0.4, 0.24, 0.14))
		g.vbox(Transform3D(bs, c + bs * Vector3(gx, 7.2, 0)), Vector3(0.8, 0.6, 8.0), Color(0.4, 0.24, 0.14))
	g.vbox(Transform3D(bs, c + bs * Vector3(-17, 4.0, 0)), Vector3(10, 0.4, 2.0), Color(0.15, 0.15, 0.15))
	(g.info["biome"]["lamp_geo"]).box(Transform3D(bs, c + bs * Vector3(-5, 10.5, 0)), Vector3(1.2, 0.4, 1.2), LAMP_RED)
	SignKit.on_board(g.root, Transform3D(bs * Basis(Vector3.UP, PI * 0.5), c + bs * Vector3(-2, 5.2, 5.25)), Vector2(6.0, 1.2), 0.1, nm.to_upper(),
		{"name": "Sign_" + nm.replace(" ", "_"), "font_size": 56, "pixel": 0.01, "outline": 8})
	for circ in circles:
		g.mark_circle(c + bs * (circ[0] as Vector3), float(circ[1]), WorldGen.SOLID)
	g.obstacle(c + bs * Vector3(-2, 0, 0), 9.0)
	g.obstacle(c + bs * Vector3(-17, 0, 0), 5.0)
	(g.info["biome"]["set_pieces"] as Array).append(nm)
	g.landmark(nm, c)


## The Core Vault's great round door, rolled half open in its frame.
static func _vault_door(g, at: Vector3, rot: float, nm: String) -> void:
	var circles := [[Vector3(-7, 0, 0), 8.0], [Vector3(7, 0, 0), 8.0]]
	var p: Variant = Biome.find_footprint(g, at, rot, circles, 80.0)
	if p == null:
		return
	var c: Vector3 = p
	var bs := Basis(Vector3.UP, rot)
	var face := Basis(Vector3(1, 0, 0), PI * 0.5)   # disc facing local z
	g.fam = "concrete"
	# frame: two piers and a lintel
	for sx in [-9.5, 9.5]:
		g.sbox(Transform3D(bs, c + bs * Vector3(sx, 9.0, 0)), Vector3(3.0, 18.0, 4.0), Color(0.33, 0.32, 0.31))
	g.vbox(Transform3D(bs, c + bs * Vector3(0, 17.5, 0)), Vector3(22.0, 3.0, 4.2), Color(0.3, 0.29, 0.28))
	# the door, rolled aside
	g.fam = "steel"
	var door := Transform3D(bs * face, c + bs * Vector3(10.5, 7.6, 2.8))
	g.geo(c).cyl(door, 7.4, 7.4, 2.0, Color(0.42, 0.43, 0.45), 24)
	g.col_box(Transform3D(bs, c + bs * Vector3(10.5, 7.6, 2.8)), Vector3(10.0, 15.0, 2.0))
	for k in 8:   # locking bolts
		var a := TAU * float(k) / 8.0
		g.vbox(Transform3D(bs, c + bs * Vector3(10.5 + cos(a) * 6.2, 7.6 + sin(a) * 6.2, 4.0)), Vector3(0.9, 0.9, 0.6), Color(0.6, 0.6, 0.62))
	g.gbox(Transform3D(bs, c + bs * Vector3(0, 16.0, 2.2)), Vector3(14.0, 0.4, 0.2), LAMP_RED)
	SignKit.on_board(g.root, Transform3D(bs, c + bs * Vector3(0, 17.5, 2.2)), Vector2(12.0, 2.0), 0.1, nm.to_upper(),
		{"name": "Sign_" + nm.replace(" ", "_"), "font_size": 72, "pixel": 0.012, "outline": 8})
	Biome.work_light(g, c + bs * Vector3(0, 12.0, 6.0), LAMP_RED, 2.2, 30.0)
	for sx in [-9.5, 9.5]:
		g.mark_circle(c + bs * Vector3(sx, 0, 0), 3.5, WorldGen.SOLID)
		g.obstacle(c + bs * Vector3(sx, 0, 0), 2.5)
	g.mark_circle(c + bs * Vector3(10.5, 0, 2.8), 5.5, WorldGen.SOLID)
	g.obstacle(c + bs * Vector3(10.5, 0, 2.8), 5.0)
	(g.info["biome"]["set_pieces"] as Array).append(nm)
	g.landmark(nm, c)


# ================================================================== post
static func build_post(g, c: Dictionary) -> void:
	var b: Dictionary = g.info["biome"]
	_ceiling(g, c)
	_lamp_strings(g)
	_ore_veins(g, int(c.get("ore_veins", 90)))
	_lift_shafts(g)
	_flood_pools(g, c)
	_chasms(g)
	# lamp geometry: one mesh per colour, with materials the flicker dims
	for key in [["lamp_geo", LAMP], ["lamp_geo_red", LAMP_RED]]:
		var lg = b.get(key[0])
		if lg != null:
			var mi: MeshInstance3D = lg.commit(g.root, Biome.lamp_mat(g, key[1]), "CaveLamps" + ("Red" if key[0] == "lamp_geo_red" else ""))
			if mi:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.erase(key[0])


## One rock roof over the map and past the cliffs, facing down, with
## stalactites. No collision (the camera and rays from above pass).
static func _ceiling(g, c: Dictionary) -> void:
	var b: Dictionary = g.info["biome"]
	var gg = g.road_geo.get_script().new()
	gg.use("rock")
	var half: float = g.half
	var ext := half + 70.0
	var step := 14.0
	var n := int(ceil(ext * 2.0 / step))
	var ys := PackedFloat32Array()
	ys.resize((n + 1) * (n + 1))
	for iz in n + 1:
		for ix in n + 1:
			var x := -ext + float(ix) * step
			var z := -ext + float(iz) * step
			var y := ceiling_y(b, x, z)
			# the roof comes down to meet the cavern walls past the cliffs
			var edge := maxf(absf(x), absf(z)) - (half - 20.0)
			if edge > 0.0:
				y -= minf(edge * 0.25, 10.0)
			ys[iz * (n + 1) + ix] = y
	for iz in n:
		for ix in n:
			var x0 := -ext + float(ix) * step
			var z0 := -ext + float(iz) * step
			var p00 := Vector3(x0, ys[iz * (n + 1) + ix], z0)
			var p10 := Vector3(x0 + step, ys[iz * (n + 1) + ix + 1], z0)
			var p01 := Vector3(x0, ys[(iz + 1) * (n + 1) + ix], z0 + step)
			var p11 := Vector3(x0 + step, ys[(iz + 1) * (n + 1) + ix + 1], z0 + step)
			var col: Color = ROCK2.darkened(0.15).lerp(ROCK, clampf((p00.y - float(b["ceiling"]["lo"])) / 14.0, 0.0, 1.0) * 0.6)
			col = g.jit(col, 0.06)
			_tri_toward(gg, p00, p10, p11, Vector3.DOWN, col)
			_tri_toward(gg, p00, p11, p01, Vector3.DOWN, col.darkened(0.04))
	# stalactites (tip down), steel roof bolts and ventilation ducts
	var count := int((c.get("ceiling", {}) as Dictionary).get("stalactites", 160))
	for k in count:
		var x: float = g.drng.randf_range(-half, half)
		var z: float = g.drng.randf_range(-half, half)
		var top := ceiling_y(b, x, z)
		var L: float = g.drng.randf_range(2.5, 9.0)
		var r: float = g.drng.randf_range(0.6, 2.0)
		gg.cyl(g.xf(Vector3(x, top - L * 0.5 + 0.4, z), g.drng.randf_range(0, TAU)), 0.08, r, L, g.jit(ROCK, 0.1), 6)
		if k % 3 == 0:   # a cluster
			gg.cyl(g.xf(Vector3(x + r * 1.6, top - L * 0.3 + 0.3, z + r), 0.0), 0.06, r * 0.6, L * 0.6, ROCK2, 6)
	gg.use("steel")
	for k in 26:   # long ventilation ducts under the roof
		var x: float = g.drng.randf_range(-half * 0.9, half * 0.9)
		var z: float = g.drng.randf_range(-half * 0.9, half * 0.9)
		var y := ceiling_y(b, x, z) - 2.5
		var ang: float = g.drng.randf_range(0, PI)
		gg.cyl(Transform3D(Basis(Vector3.UP, ang) * Basis(Vector3(0, 0, 1), PI * 0.5), Vector3(x, y, z)), 1.1, 1.1, g.drng.randf_range(30.0, 70.0), Color(0.36, 0.37, 0.38), 8)
	var mi: MeshInstance3D = gg.commit(g.root, SurfaceMats.family("rock", false), "CaveCeiling")
	if mi:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_meta("draw_lod", false)
		mi.set_meta("no_auto_surface", true)
	b["ceiling_mesh"] = mi


## Mine-cart rails along the wide roads, with a cart now and then.
static func _rails(g) -> void:
	var rg = g.road_geo
	var n_roads := 0
	for rd in g.info.get("roads", []):
		var w := float(rd["width"])
		if w < 9.0:
			continue
		var a: Vector3 = rd["from"]
		var b: Vector3 = rd["to"]
		var L := a.distance_to(b)
		if L < 12.0:
			continue
		n_roads += 1
		var dir := (b - a) / L
		var perp := Vector3(-dir.z, 0, dir.x)
		var ang := atan2(-dir.z, dir.x)
		var off := perp * (w * 0.5 - 1.8)
		var mid := (a + b) * 0.5 + off
		rg.use("steel")
		for s in [-0.55, 0.55]:
			rg.box(g.xf(mid + perp * s + Vector3(0, 0.1, 0), ang), Vector3(L, 0.08, 0.1), Color(0.5, 0.48, 0.45))
		rg.use("wood")
		var ns := int(L / 1.6)
		for k in ns:
			var sp := a + off + dir * ((float(k) + 0.5) * L / float(ns))
			rg.box(g.xf(sp + Vector3(0, 0.06, 0), ang + PI * 0.5), Vector3(1.6, 0.06, 0.22), Color(0.3, 0.22, 0.15))
		# a cart parked on the rails, never on a bridge or at a gate
		if n_roads % 2 == 0:
			var cp: Vector3 = a + off + dir * (L * g.drng.randf_range(0.3, 0.7))
			if g.cell(cp.x, cp.z) == WorldGen.ROAD and not g.in_keep(cp, 3.0) and absf(cp.z - float(g.wall_z)) > 18.0:
				_cart(g, cp, ang)
				g.mark_circle(cp, 1.6, WorldGen.SOLID)


static func _cart(g, p: Vector3, ang: float) -> void:
	g.fam = "rust"
	g.sbox(g.xf(p + Vector3(0, 0.85, 0), ang), Vector3(2.2, 1.1, 1.3), Color(0.42, 0.26, 0.15))
	g.fam = "steel"
	for sx in [-0.7, 0.7]:
		for sz in [-0.5, 0.5]:
			g.vcyl(Transform3D(Basis(Vector3.UP, ang) * Basis(Vector3(1, 0, 0), PI * 0.5), p + Basis(Vector3.UP, ang) * Vector3(sx, 0.25, sz)), 0.25, 0.25, 0.12, Color(0.2, 0.2, 0.2), 8)
	g.fam = "rock"
	g.vbox(g.xf(p + Vector3(0, 1.45, 0), ang), Vector3(1.9, 0.3, 1.1), Color(0.3, 0.27, 0.24))   # ore load
	g.gbox(g.xf(p + Vector3(0.3, 1.62, 0.1), ang), Vector3(0.4, 0.15, 0.3), ORE[0])
	g.obstacle(p, 1.3)


## Bulbs strung along the roads on a sagging cable.
static func _lamp_strings(g) -> void:
	var lg = g.info["biome"]["lamp_geo"]
	var lr = g.info["biome"]["lamp_geo_red"]
	var i := 0
	for rd in g.info.get("roads", []):
		i += 1
		if i % 2 == 0:
			continue
		var a: Vector3 = rd["from"]
		var b: Vector3 = rd["to"]
		var L := a.distance_to(b)
		if L < 20.0:
			continue
		var red: bool = g.zone_at((a + b) * 0.5) == "red"
		var spans := int(L / 22.0)
		for s in spans:
			var p0 := a.lerp(b, float(s) / float(spans))
			var p1 := a.lerp(b, float(s + 1) / float(spans))
			var h0 := 9.0
			for k in 6:
				var t := (float(k) + 0.5) / 6.0
				var q := p0.lerp(p1, t)
				var y := h0 - sin(t * PI) * 1.6
				(lr if red else lg).box(g.xf(Vector3(q.x, y - 0.25, q.z)), Vector3(0.22, 0.28, 0.22), LAMP_RED if red else LAMP)
			var d := p1 - p0
			g.fam = "rubber"
			var ang := atan2(-d.z, d.x)
			for half_k in 2:   # the cable as two straight halves
				var qa := p0.lerp(p1, float(half_k) * 0.5)
				var qb := p0.lerp(p1, float(half_k + 1) * 0.5)
				var ya := h0 - (0.0 if half_k == 0 else 1.6)
				var yb := h0 - (1.6 if half_k == 0 else 0.0)
				var m := (qa + qb) * 0.5
				var seg := Vector3(qb.x - qa.x, yb - ya, qb.z - qa.z)
				var tilt := atan2(seg.y, Vector2(seg.x, seg.z).length())
				g.vbox(Transform3D(Basis(Vector3.UP, ang) * Basis(Vector3(0, 0, 1), tilt), Vector3(m.x, (ya + yb) * 0.5, m.z)), Vector3(seg.length(), 0.05, 0.05), Color(0.08, 0.08, 0.08))


## Glowing seams on the cliff walls and crystal clusters at their feet.
static func _ore_veins(g, count: int) -> void:
	var o: Dictionary = g.info.get("outline", {})
	if o.is_empty():
		return
	var half: float = g.half
	for k in count:
		var e: int = g.drng.randi() % 4
		var s: float = g.drng.randf_range(-half * 0.95, half * 0.95)
		var inset := TerrainFeatures._inset(o, e, s)
		var fp := TerrainFeatures._edge_point(e, s, inset - 0.4, half)
		var col: Color = ORE[g.drng.randi() % ORE.size()]
		var ang := 0.0 if e < 2 else PI * 0.5
		var h: float = g.drng.randf_range(2.0, 10.0)
		g.gbox(g.xf(fp + Vector3(0, g.drng.randf_range(0.5, 6.0) + h * 0.5, 0), ang + g.drng.randf_range(-0.4, 0.4), 0.0, g.drng.randf_range(-0.6, 0.6)), Vector3(0.3, h, 0.2), col)
		if k % 3 == 0:   # crystal cluster on the floor in front of the wall
			var cp := TerrainFeatures._edge_point(e, s + g.drng.randf_range(-3.0, 3.0), inset + 1.8, half)
			if g.cell(cp.x, cp.z) == WorldGen.FREE:
				for j in 4:
					var t: Transform3D = g.xf(cp + Vector3(g.drng.randf_range(-0.8, 0.8), 0.5, g.drng.randf_range(-0.8, 0.8)), g.drng.randf_range(0, TAU), g.drng.randf_range(-0.5, 0.5), g.drng.randf_range(-0.5, 0.5))
					g.glow_geo(col).cyl(t, 0.25, 0.02, g.drng.randf_range(0.8, 1.8), col, 5)


## Freight-elevator headframes over every extract: four posts up to the
## roof, cross bracing, a sheave wheel and lamps. Visual only (the pad
## stays clear); crate lifts are a yellow spoil skip.
static func _lift_shafts(g) -> void:
	var b: Dictionary = g.info["biome"]
	for e in g.cfg.get("extracts", []):
		var p := MapDB.v3(e["pos"])
		var red: bool = String(e.get("zone", "outer")) == "red"
		var crate: bool = String(e.get("kind", "")) == "crate"
		var top: float = ceiling_y(b, p.x, p.z) + 2.0
		var col := HAZARD if crate else (Color(0.45, 0.16, 0.14) if red else STEEL)
		g.fam = "paint" if crate or red else "steel"
		var gg = g.geo(p)
		for sx in [-6.0, 6.0]:
			for sz in [-6.0, 6.0]:
				gg.box(g.xf(p + Vector3(sx, top * 0.5, sz)), Vector3(0.7, top, 0.7), col)
		var y := 5.0
		while y < top - 2.0:
			for side in 4:
				var a := PI * 0.5 * float(side)
				var fp := p + Vector3(cos(a), 0, sin(a)) * 6.0 + Vector3(0, y, 0)
				gg.box(Transform3D(Basis(Vector3.UP, a + PI * 0.5) * Basis(Vector3(0, 0, 1), 0.7 if int(y) % 2 == 0 else -0.7), fp), Vector3(15.0, 0.25, 0.25), col.darkened(0.2))
			y += 7.0
		# headframe: sheave wheel and a cage hanging above the pad
		var hy := minf(top - 4.0, 22.0)
		gg.cyl(Transform3D(Basis(Vector3(1, 0, 0), PI * 0.5), p + Vector3(0, hy, 0)), 2.6, 2.6, 0.5, Color(0.5, 0.5, 0.52), 14)
		gg.box(g.xf(p + Vector3(0, hy * 0.5 + 6.0, 0)), Vector3(0.12, hy - 12.0, 0.12), Color(0.15, 0.15, 0.15))
		var lamp = b["lamp_geo_red"] if red else b["lamp_geo"]
		for sx in [-6.0, 6.0]:
			for sz in [-6.0, 6.0]:
				lamp.box(g.xf(p + Vector3(sx * 0.92, 4.2, sz * 0.92)), Vector3(0.5, 0.35, 0.5), LAMP_RED if red else LAMP)
		Biome.work_light(g, p + Vector3(0, 9.0, 0), LAMP_RED if red else LAMP, 2.0, 22.0)
		var label := String(e.get("name", "Lift")).to_upper()
		SignKit.on_board(g.root, g.xf(p + Vector3(0, 7.0, 6.4)), Vector2(6.0, 1.1), 0.1, label,
			{"name": "Sign_" + String(e.get("id", "lift")), "font_size": 56, "pixel": 0.01, "outline": 8, "back": true})


## Shallow pools on the floor (walkable). The flood condition raises them.
static func _flood_pools(g, c: Dictionary) -> void:
	var b: Dictionary = g.info["biome"]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.2, 0.19, 0.82)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.05
	mat.metallic = 0.3
	for fp in c.get("flood_pools", []):
		var at := MapDB.v3(fp["at"])
		var r := float(fp.get("radius", 14.0))
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = r
		cm.bottom_radius = r
		cm.height = 0.04
		cm.radial_segments = 28
		mi.mesh = cm
		mi.material_override = mat
		mi.name = "FloodPool_" + String(fp.get("name", "Pool")).replace(" ", "_")
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var holder := Node3D.new()
		holder.position = Vector3(at.x, 0.03, at.z)
		g.root.add_child(holder)
		holder.add_child(mi)
		(b["flood"] as Array).append({"pos": at, "radius": r, "mesh": mi, "name": String(fp.get("name", "Pool"))})
		if fp.has("name"):
			g.landmark(String(fp["name"]), at)


## Matte black void over chasm water, with rock lips and a faint glow far
## below, so the rift reads as a drop and not a river.
static func _chasms(g, styles: Array = ["chasm"], lip: Color = ROCK2, glow: Color = Color(0.9, 0.25, 0.08)) -> void:
	var void_geo = g.road_geo.get_script().new()
	var deep_geo = g.road_geo.get_script().new()
	var any := false
	for w in g.info.get("water", []):
		if not styles.has(String(w.get("style", ""))):
			continue
		any = true
		var pts: Array = w["points"]
		var width := float(w["width"])
		for i in pts.size() - 1:
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			var m := (a + b) * 0.5
			var d := b - a
			var L := d.length()
			if L < 0.05 or TerrainFeatures.in_void(g.info, m, -3.0):
				continue
			var ang := atan2(-d.z, d.x)
			void_geo.box(g.xf(m + Vector3(0, 0.055, 0), ang), Vector3(L + 1.0, 0.02, width + 0.4), Color(0.0, 0.0, 0.0))
			if i % 2 == 0:
				deep_geo.box(g.xf(m + Vector3(0, 0.07, 0), ang), Vector3(L + 1.0, 0.01, 0.6), glow * 0.65)
			var perp := Vector3(-d.z, 0, d.x) / L
			g.fam = "rock"
			for sgn in [-1.0, 1.0]:
				if i % 2 == 0:
					var lp: Vector3 = m + perp * sgn * (width * 0.5 + 0.3)
					g.vbox(g.xf(lp + Vector3(0, 0.3, 0), ang + g.rf(-0.2, 0.2), g.rf(-0.2, 0.2)), Vector3(L * 0.8, 0.6, 1.2), g.jit(lip, 0.1))
	if not any:
		return
	var vm := StandardMaterial3D.new()
	vm.albedo_color = Color(0, 0, 0)
	vm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mi: MeshInstance3D = void_geo.commit(g.root, vm, "ChasmVoid")
	if mi:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dm := StandardMaterial3D.new()
	dm.vertex_color_use_as_albedo = true
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.emission_enabled = true
	dm.emission = glow
	dm.emission_energy_multiplier = 0.6
	deep_geo.commit(g.root, dm, "ChasmGlow")


## Floodlight towers near district centres (and the lights the flicker dims).
static func _district_lights(g, budget: int) -> void:
	var have: int = (g.info["biome"]["lights"] as Array).size()
	var lg = g.info["biome"]["lamp_geo"]
	for d in g.districts:
		if have >= budget:
			break
		var q: Variant = g._nearest_open(d["center"] + Vector3(6, 0, 6), 24.0)
		if q == null:
			continue
		var p: Vector3 = q
		g.fam = "steel"
		g.sbox(g.xf(p + Vector3(0, 5.0, 0)), Vector3(0.4, 10.0, 0.4), STEEL)
		g.vbox(g.xf(p + Vector3(0, 0.4, 0)), Vector3(1.6, 0.8, 1.6), HAZARD.darkened(0.3))
		g.vbox(g.xf(p + Vector3(0, 10.1, 0)), Vector3(2.6, 0.2, 0.3), STEEL)
		for sx in [-1.0, 1.0]:
			lg.box(g.xf(p + Vector3(sx, 10.4, 0.0), 0.0, -0.4), Vector3(0.8, 0.5, 0.4), LAMP)
		g.mark_circle(p, 1.2, WorldGen.SOLID)
		g.obstacle(p, 0.8)
		Biome.work_light(g, p + Vector3(0, 9.0, 0), LAMP, 2.2, 34.0)
		have += 1
