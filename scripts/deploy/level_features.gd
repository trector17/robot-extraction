class_name LevelFeatures
extends RefCounted
## Multi-level map features (Tyler 12-18: "ability to go up into
## buildings, down into large basement like hangars, the maps are
## currently one dimensional"). Data-driven per map: maps.json "levels":
##   "levels": {
##     "hangars": [{"name": "Vault Hangar", "near": [x, z], "zone": "red",
##                  "size": [42, 30], "depth": 8,
##                  "stairs": true}],         sunken hangar + wide ramp (or a grand staircase)
##     "tall_buildings": 8,       multi-storey blocks (ramps and real stairs inside,
##                                enterable floors and rooftops) in town / factory districts
##     "max_floors": 4,           tallest block (caves cap it under the roof)
##     "catwalks": 3,             skybridges joining twin blocks' rooftops,
##     "skybridges": 3,           pedestrian bridges with ramps over main roads
##     "set_pieces": [{"kind": "overpass" | "terraced_heap", "near": [x, z],
##                     "rot": deg, "name": "...", "style": "rust"}]
##   }
## WorldGen calls build_below() right after the relief (hangars and the big
## set pieces may cut holes in / flatten the ground before it is meshed) and
## build_above() after the ground (tall blocks, skybridges).
##
## Every walkable surface above or below the ground is registered as a deck
## (flat or ramped rect) so surface_y() can put loot, enemies and pickups on
## the right level, and every structure registers a small portal graph so
## steering-only AI can find the ramps (waypoint()). Upper storeys hide when
## the player is below them inside the block (update_levels()).

const FH := 6.0            # storey height (floor to floor): 5.6 m clear under a slab, room for the tallest robot (about 3.9 m) and its camera
const SLAB := 0.4
const RAMP_LEN := 16.0     # storey ramps: 6 m over 16 m = 20.5 degrees
const RAMP_W := 4.0
const STRIP := 4.6         # ramp strip width (ramp + rail clearance)
const LANDING := 5.0
const STEP_UP := 1.7       # a hint this far below a deck still counts as standing on it
const WALL_T := 0.4
const DECK_CELL := 40.0
const PAD_RIM := 10.0
const Structures := preload("res://scripts/deploy/rustfield_structures.gd")
const ServiceBays := preload("res://scripts/deploy/rustfield_service_bays.gd")

const TOWER_COLS: Array[Color] = [Color(0.52, 0.5, 0.47), Color(0.46, 0.38, 0.33), Color(0.38, 0.42, 0.46),
	Color(0.56, 0.48, 0.38), Color(0.42, 0.44, 0.4)]
const TOWER_NAMES := ["HAB BLOCK 7", "OSPREY HOUSE", "RIVET TOWER", "UNION HALL", "COIL WORKS", "SIGNAL HOUSE",
	"FOUNDRY OFFICES", "GRID CONTROL", "DEPOT 9", "WARDEN HOUSE", "ANVIL COURT", "CANTEEN"]

## The structures of the last build (for the per-frame AI waypoint hook).
static var nav_structs: Array = []
static var _hidden: Array = []
## Old behaviour (storeys above the player vanish while they are inside a block).
## Off: it showed the sky through the ceiling. Kept switchable for A/B shots.
static var hide_upper_storeys := false


# =====================================================================
# Entry points
# =====================================================================
static func _levels(g) -> Dictionary:
	var m: Dictionary = MapDB.get_map(g.map_id)
	return m.get("levels", {})


static func _ensure(g) -> Dictionary:
	if not g.info.has("levels"):
		g.info["levels"] = {"hangars": [], "stacks": [], "pieces": [], "bridges": [],
			"summary": {"hangars": 0, "tall_buildings": 0, "catwalks": 0, "skybridges": 0, "set_pieces": 0}}
		nav_structs = []
	if not g.info.has("decks"):
		g.info["decks"] = []
	return g.info["levels"]


static func build_below(g, _cfg: Dictionary) -> void:
	var lv := _levels(g)
	_ensure(g)
	nav_structs = []
	if lv.is_empty() or not g.info.has("relief"):
		return
	for hd in lv.get("hangars", []):
		_hangar(g, hd)
	for sp in lv.get("set_pieces", []):
		match String(sp.get("kind", "")):
			"overpass":
				_overpass(g, sp)
			"terraced_heap":
				_terraced_heap(g, sp)


static func build_above(g, _cfg: Dictionary) -> void:
	var lv := _levels(g)
	_ensure(g)
	if lv.is_empty() or not g.info.has("relief"):
		return
	var n := int(lv.get("tall_buildings", 0))
	var pairs := int(lv.get("catwalks", 0))
	_tall_buildings(g, n, pairs, int(lv.get("max_floors", 4)))
	for i in int(lv.get("skybridges", 0)):
		_skybridge(g)


# =====================================================================
# Decks: every walkable surface off the ground
# =====================================================================
## A deck: rect in its own frame (xf: yaw + centre at y 0), half extents,
## y0 at local -x edge, y1 at local +x edge (equal for flat decks).
static func add_deck(info: Dictionary, xf: Transform3D, half: Vector2, y0: float, y1: float, kind: String) -> void:
	if not info.has("decks"):
		info["decks"] = []
	var decks: Array = info["decks"]
	var d := {"xf": xf, "inv": xf.affine_inverse(), "half": half, "y0": y0, "y1": y1, "kind": kind}
	decks.append(d)
	if not info.has("deck_index"):
		info["deck_index"] = {}
	var idx: Dictionary = info["deck_index"]
	var ext := half.length()
	var c := xf.origin
	for iz in range(int(floorf((c.z - ext) / DECK_CELL)), int(floorf((c.z + ext) / DECK_CELL)) + 1):
		for ix in range(int(floorf((c.x - ext) / DECK_CELL)), int(floorf((c.x + ext) / DECK_CELL)) + 1):
			var k := Vector2i(ix, iz)
			if not idx.has(k):
				idx[k] = []
			(idx[k] as Array).append(decks.size() - 1)


static func _deck_y(d: Dictionary, p: Vector3, grow: float = 0.0) -> float:
	var l: Vector3 = (d["inv"] as Transform3D) * Vector3(p.x, 0, p.z)
	var hh: Vector2 = d["half"]
	if absf(l.x) > hh.x + grow or absf(l.z) > hh.y + grow:
		return NAN
	var t := clampf((l.x / maxf(hh.x, 0.001)) * 0.5 + 0.5, 0.0, 1.0)
	return lerpf(float(d["y0"]), float(d["y1"]), t)


## Level-aware floor height under p. p.y is the hint: the highest surface
## at or a little above the hint wins (ground, hangar floor, storey, ramp,
## catwalk); a hint below everything gets the lowest surface.
static func surface_y(info: Dictionary, p: Vector3) -> float:
	var best := -INF
	var lowest := INF
	if not TerrainRelief.is_hole(info, p):
		var gy := TerrainRelief.height_at(info, p)
		lowest = gy
		if gy <= p.y + STEP_UP:
			best = gy
	var idx: Variant = info.get("deck_index")
	if idx is Dictionary:
		var k := Vector2i(int(floorf(p.x / DECK_CELL)), int(floorf(p.z / DECK_CELL)))
		var decks: Array = info["decks"]
		for i in (idx as Dictionary).get(k, []):
			var y := _deck_y(decks[i], p)
			if is_nan(y):
				continue
			lowest = minf(lowest, y)
			if y <= p.y + STEP_UP and y > best:
				best = y
	if best > -INF:
		return best
	return lowest if lowest < INF else 0.0


# =====================================================================
# Shared builders
# =====================================================================
static func _new_geo(g):
	return g.road_geo.get_script().new()


## A straight ramp, top surface from `a` (low end) to `b` (high end), with
## collision, optional side rails and a deck entry. a/b are surface points.
static func _ramp(g, a: Vector3, b: Vector3, w: float, col: Color, rails: bool, geo = null, body: StaticBody3D = null, to_local: Transform3D = Transform3D(), stairs: bool = false, rail_id: int = 0, vault_bay: bool = false) -> void:
	var flat := Vector3(b.x - a.x, 0, b.z - a.z)
	var L := flat.length()
	var rise := b.y - a.y
	var dir := flat / L
	var yaw := atan2(-dir.z, dir.x)
	var tilt := atan2(rise, L)
	var slen := sqrt(L * L + rise * rise)
	var bs := Basis(Vector3.UP, yaw) * Basis(Vector3(0, 0, 1), tilt)
	var th := 0.5
	var top_mid := (a + b) * 0.5
	var xf := Transform3D(bs, top_mid - bs.y * (th * 0.5))
	var size := Vector3(slen, th, w)   # exact length: no lip at either end (robots can't step)
	if stairs:
		# real stairs: visible treads and risers, but robots still walk the smooth
		# slope under them (the collision slab is the line through the tread middles)
		if geo == null:
			g.col_box(xf, size)
		else:
			g.add_shape(body, g.box_shape(size), to_local * xf)
		_steps(g, a, b, w, col, geo, to_local, yaw, vault_bay)
		add_deck(g.info, Transform3D(Basis(Vector3.UP, yaw), Vector3(top_mid.x, 0, top_mid.z)), Vector2(L * 0.5, w * 0.5), a.y, b.y, "stairs")
		if rails:
			_stair_rails(g, a, b, w, geo, body, to_local, bs, dir, slen)
		return
	if geo == null:
		g.fam = "concrete"
		# The approaches are visible from the route under Pike Flyover.
		# Preserve the slab transform and the top face at both landings.
		g.geo(xf.origin).box(xf, size, col, g.map_id == "rustfield")
		g.col_box(xf, size)
	else:
		geo.use("concrete").box(to_local * xf, size, col)
		g.add_shape(body, g.box_shape(size), to_local * xf)
	# tread stripes
	var nstr := int(slen / 1.2)
	for i in nstr:
		var t := (float(i) + 0.5) / float(nstr)
		var sp := a.lerp(b, t) + Vector3(0, 0.02, 0)
		var sx := Transform3D(bs, sp)
		var ssz := Vector3(0.18, 0.04, w * 0.92)
		if geo == null:
			g.fam = "paint"
			g.vbox(sx, ssz, Color(0.75, 0.6, 0.12) if i % 2 == 0 else Color(0.2, 0.2, 0.2))
		else:
			geo.use("paint").box(to_local * sx, ssz, Color(0.75, 0.6, 0.12) if i % 2 == 0 else Color(0.2, 0.2, 0.2))
	if rails:
		var nr := Vector3(-dir.z, 0, dir.x)
		for sg in [-1.0, 1.0]:
			var rxf := Transform3D(bs, top_mid + nr * sg * (w * 0.5 + 0.12) + bs.y * 0.5)
			var rsz := Vector3(slen, 1.0, 0.18)
			if geo == null:
				g.fam = "steel"
				if rail_id > 0:
					Structures.parapet(g, rxf, rsz, sg, rail_id, true)
				else:
					g.sbox(rxf, rsz, Color(0.62, 0.5, 0.14))
			else:
				geo.use("steel").box(to_local * rxf, rsz, Color(0.62, 0.5, 0.14))
				g.add_shape(body, g.box_shape(rsz), to_local * rxf)
	add_deck(g.info, Transform3D(Basis(Vector3.UP, yaw), Vector3(top_mid.x, 0, top_mid.z)), Vector2(L * 0.5, w * 0.5), a.y, b.y, "ramp")


## The treads of a flight of stairs from a (low) to b (high): one box per
## step, flat on top, its top crossing the walking slope at the step's middle
## (so the smooth collision under it never differs from the tread by more
## than half a rise), with a painted nosing on every step.
const STEP_RISE := 0.26

static func _steps(g, a: Vector3, b: Vector3, w: float, col: Color, geo, to_local: Transform3D, yaw: float, vault_bay: bool = false) -> void:
	var flat := Vector3(b.x - a.x, 0, b.z - a.z)
	var L := flat.length()
	var dir := flat / L
	var rise := b.y - a.y
	var n := maxi(int(round(rise / STEP_RISE)), 4)
	var dx := L / float(n)
	var dy := rise / float(n)
	var bs := Basis(Vector3.UP, yaw)
	for i in n:
		var top_y := a.y + dy * (float(i) + 0.5)
		var base_y := a.y + dy * float(i) - 0.55
		var cx := a + dir * (dx * (float(i) + 0.5))
		var h := top_y - base_y
		var shade := 0.04 * float(i % 2)
		var xf := Transform3D(bs, Vector3(cx.x, base_y + h * 0.5, cx.z))
		var sz := Vector3(dx, h, w)
		var nose := Transform3D(bs, Vector3(cx.x - dir.x * dx * 0.42, top_y + 0.015, cx.z - dir.z * dx * 0.42))
		var nsz := Vector3(dx * 0.16, 0.035, w * 0.98)
		if geo == null:
			g.fam = "concrete"
			g.vbox(xf, sz, col.lightened(shade))
			g.fam = "paint"
			if vault_bay:
				ServiceBays.nosing(g.geo(nose.origin), nose, nsz, i, n)
			else:
				g.vbox(nose, nsz, Color(0.8, 0.64, 0.14))
		else:
			geo.use("concrete").box(to_local * xf, sz, col.lightened(shade))
			geo.use("paint").box(to_local * nose, nsz, Color(0.8, 0.64, 0.14))


## Handrails down both sides of a flight (posts only at the ends, a rail between).
static func _stair_rails(g, a: Vector3, b: Vector3, w: float, geo, body: StaticBody3D, to_local: Transform3D, bs_tilt: Basis, dir: Vector3, slen: float) -> void:
	var nr := Vector3(-dir.z, 0, dir.x)
	var mid := (a + b) * 0.5
	for sg in [-1.0, 1.0]:
		var rxf := Transform3D(bs_tilt, mid + nr * sg * (w * 0.5 + 0.1) + bs_tilt.y * 1.0)
		var rsz := Vector3(slen, 0.08, 0.08)
		var wxf := Transform3D(bs_tilt, mid + nr * sg * (w * 0.5 + 0.1) + bs_tilt.y * 0.55)
		var wsz := Vector3(slen, 1.1, 0.06)
		if geo == null:
			g.fam = "steel"
			g.vbox(rxf, rsz, Color(0.62, 0.5, 0.14))
			g.col_box(wxf, wsz)
		else:
			geo.use("steel").box(to_local * rxf, rsz, Color(0.62, 0.5, 0.14))
			g.add_shape(body, g.box_shape(wsz), to_local * wxf)


## Flatten the ground to y = 0 over r (with a soft rim) and reset the
## occupancy grid there. Only for regions that hold FREE / SLOPE cells.
static func _pad(g, r: Rect2, rim: float) -> void:
	var rel: Dictionary = g.info["relief"]
	var n: int = rel["n"]
	var o: float = rel["origin"]
	var st: float = rel["step"]
	var h: PackedFloat32Array = rel["h"]
	var outer := r.grow(rim)
	for iz in range(clampi(int(floorf((outer.position.y - o) / st)), 0, n - 1), clampi(int(ceilf((outer.end.y - o) / st)), 0, n - 1) + 1):
		for ix in range(clampi(int(floorf((outer.position.x - o) / st)), 0, n - 1), clampi(int(ceilf((outer.end.x - o) / st)), 0, n - 1) + 1):
			var p := Vector2(o + ix * st, o + iz * st)
			var dx := maxf(maxf(r.position.x - p.x, p.x - r.end.x), 0.0)
			var dz := maxf(maxf(r.position.y - p.y, p.y - r.end.y), 0.0)
			var dd := Vector2(dx, dz).length()
			var k := 1.0 - smoothstep(0.0, rim, dd)
			h[iz * n + ix] = lerpf(h[iz * n + ix], 0.0, k)
	# re-mark: flat now -> FREE, still sloped -> SLOPE (steep rims -> SOLID)
	for iz in range(g.ci(outer.position.y), g.ci(outer.end.y) + 1):
		for ix in range(g.ci(outer.position.x), g.ci(outer.end.x) + 1):
			var gi: int = iz * g.nc + ix
			var cur: int = g.grid[gi]
			if cur != WorldGen.SLOPE and cur != WorldGen.SOLID:
				continue
			var c := Vector3(-g.half + (ix + 0.5) * WorldGen.CELL, 0, -g.half + (iz + 0.5) * WorldGen.CELL)
			var y0 := TerrainRelief.height_at(g.info, c)
			var sl := maxf(absf(TerrainRelief.height_at(g.info, c + Vector3(1.5, 0, 0)) - TerrainRelief.height_at(g.info, c - Vector3(1.5, 0, 0))),
				absf(TerrainRelief.height_at(g.info, c + Vector3(0, 0, 1.5)) - TerrainRelief.height_at(g.info, c - Vector3(0, 0, 1.5)))) / 3.0
			if sl > tan(deg_to_rad(TerrainRelief.STEEP_DEG)):
				g.grid[gi] = WorldGen.SOLID
			elif absf(y0) > 0.3 or sl > 0.05:
				g.grid[gi] = WorldGen.SLOPE
			else:
				g.grid[gi] = WorldGen.FREE


## Can a structure go over r? Only FREE / SLOPE cells (no roads, water,
## cliffs, buildings), away from keep-clear circles and the Red Yard wall.
static func _region_ok(g, r: Rect2, allow_road: bool = false) -> bool:
	if r.position.x < -g.half + 12.0 or r.end.x > g.half - 12.0 or r.position.y < -g.half + 12.0 or r.end.y > g.half - 12.0:
		return false
	if absf(clampf(g.wall_z, r.position.y, r.end.y) - g.wall_z) < 0.01 or minf(absf(r.position.y - g.wall_z), absf(r.end.y - g.wall_z)) < 10.0:
		return false
	for iz in range(g.ci(r.position.y), g.ci(r.end.y) + 1):
		var row: int = iz * g.nc
		for ix in range(g.ci(r.position.x), g.ci(r.end.x) + 1):
			var v: int = g.grid[row + ix]
			if v != WorldGen.FREE and v != WorldGen.SLOPE and not (allow_road and v == WorldGen.ROAD):
				return false
	for cpt in [r.position, r.end, Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y), r.get_center()]:
		var p := Vector3(cpt.x, 0, cpt.y)
		if TerrainFeatures.in_void(g.info, p, 6.0) or g.in_keep(p, 10.0):
			return false
	var c := Vector3(r.get_center().x, 0, r.get_center().y)
	if g.in_keep(c, r.size.length() * 0.5 + 6.0):
		return false
	return true


## Hangars, ramps and terraced heaps flatten their pads after the hills are built.
## Leave the summit and its supporting height samples outside the soft rim.
static func _covers_summit(g, pad: Rect2) -> bool:
	if g.map_id != "rustfield":
		return false
	var affected := pad.grow(PAD_RIM + TerrainRelief.STEP + TerrainRelief.MAST_HALF)
	for hill in g.info.get("hills", []):
		var p: Vector3 = hill["pos"]
		if affected.has_point(Vector2(p.x, p.z)):
			return true
	return false


## Nearest spot to `near` (spiral) where the rect of size `sz` (centred)
## passes _region_ok and stays in `zone` ("" = any). Snapped to `snap`.
static func _find_region(g, near: Vector3, sz: Vector2, zone: String, snap: float, max_r: float = 260.0) -> Variant:
	var rad := 0.0
	while rad <= max_r:
		var cnt := 1 if rad == 0.0 else maxi(8, int(TAU * rad / 14.0))
		for k in cnt:
			var a := TAU * float(k) / float(cnt) + rad * 0.07
			var c := near + Vector3(cos(a), 0, sin(a)) * rad
			c = Vector3(snappedf(c.x - sz.x * 0.5, snap) + sz.x * 0.5, 0, snappedf(c.z - sz.y * 0.5, snap) + sz.y * 0.5)
			if zone != "" and (g.zone_at(c + Vector3(sz.x * 0.5, 0, sz.y * 0.5)) != zone or g.zone_at(c - Vector3(sz.x * 0.5, 0, sz.y * 0.5)) != zone):
				continue
			var pad := Rect2(Vector2(c.x, c.z) - sz * 0.5, sz)
			if _region_ok(g, pad) and not _covers_summit(g, pad):
				return c
		rad += 10.0
	return null


static func _container_kinds(zid: String) -> Dictionary:
	if zid == "red":
		return {"locker": 22, "toolbox": 18, "box": 20, "server_rack": 22, "safe": 18}
	return {"locker": 28, "toolbox": 26, "box": 30, "server_rack": 10, "safe": 6}


static func _spot(g, pos: Vector3, zid: String, where: String, indoor: bool = true) -> void:
	(g.info["container_spots"] as Array).append({"pos": pos, "kind": g.pickw(_container_kinds(zid)), "zone": zid,
		"indoor": indoor, "building": where, "level": true})


static func _spawn(g, pos: Vector3, zid: String, where: String) -> void:
	(g.info["spawn_spots"] as Array).append({"pos": pos, "zone": zid, "district": where, "level": true})


static func _light(g, pos: Vector3, col: Color, energy: float, rng: float, nm: String) -> void:
	var om := OmniLight3D.new()
	om.name = nm
	om.light_color = col
	om.light_energy = energy
	om.omni_range = rng
	om.position = pos
	om.distance_fade_enabled = true
	om.distance_fade_begin = 120.0
	om.distance_fade_length = 40.0
	g.root.add_child(om)


# =====================================================================
# Hangars: big basements under the ground, down a wide ramp
# =====================================================================
static func _hangar(g, hd: Dictionary) -> void:
	var size: Array = hd.get("size", [42, 30])
	# footprint (interior + 1 m walls) on the 4 m ground grid, with the 12 m
	# ramp trench centred on a grid line: fw = 8n + 4, fd = 4n
	var fw0 := float(size[0]) + 2.0
	var fw_n := 8.0 * ceilf((fw0 - 4.0) / 8.0) + 4.0
	var W := fw_n - 2.0
	var D := 4.0 * ceilf((float(size[1]) + 2.0) / 4.0) - 2.0
	var depth := float(hd.get("depth", 8.0))
	var rl := 28.0                       # ramp run (8 m down over 28 m = 16 degrees)
	var tw := 12.0                       # trench width (10 m ramp + 1 m walls)
	var nm := String(hd.get("name", "Hangar"))
	var zone := String(hd.get("zone", ""))
	var rot_i := int(roundf(float(hd.get("rot", 0.0)) / 90.0)) % 4
	var rot := float(rot_i) * PI * 0.5
	var near := MapDB.v3(hd.get("near", [0, 0]))
	# local frame: interior W x D at the origin, walls 1 m, ramp trench to +z
	var fw := W + 2.0
	var fd := D + 2.0
	var tot_d := fd + rl
	var lsz := Vector2(fw, tot_d)
	var wsz := lsz if rot_i % 2 == 0 else Vector2(lsz.y, lsz.x)
	var spot: Variant = _find_region(g, near, wsz + Vector2(8, 8), zone, TerrainRelief.STEP)
	if spot == null:
		push_warning("LevelFeatures: no room for hangar %s" % nm)
		return
	var wc: Vector3 = spot
	var bs := Basis(Vector3.UP, rot)
	# local centre of the whole (footprint + trench) is at z = rl / 2
	var c: Vector3 = wc - bs * Vector3(0, 0, rl * 0.5)
	var bt := Transform3D(bs, c)
	var zid: String = g.zone_at(c)
	var tint := func(col: Color) -> Color: return g.tint(col, zid)
	_pad(g, Rect2(wc.x - wsz.x * 0.5 - 4.0, wc.z - wsz.y * 0.5 - 4.0, wsz.x + 8.0, wsz.y + 8.0), PAD_RIM)
	# holes: footprint + trench (world AABBs, already on the 4 m grid)
	var fp_w := _waabb(bt, Rect2(-fw * 0.5, -fd * 0.5, fw, fd))
	var tr_w := _waabb(bt, Rect2(-tw * 0.5, fd * 0.5, tw, rl))
	TerrainRelief.cut_hole(g.info, fp_w)
	TerrainRelief.cut_hole(g.info, tr_w)
	# occupancy: roof slab is open ground (nothing placed on it), the ramp
	# is a walkway, the trench walls are walls
	g.mark_rect(fp_w.get_center().x, fp_w.get_center().y, fp_w.size.x * 0.5, fp_w.size.y * 0.5, WorldGen.RESERVED)
	g.mark_rect(tr_w.get_center().x, tr_w.get_center().y, tr_w.size.x * 0.5, tr_w.size.y * 0.5, WorldGen.BRIDGE)
	for sg in [-1.0, 1.0]:
		var wp: Vector3 = bt * Vector3(sg * (tw * 0.5 - 0.5), 0, fd * 0.5 + rl * 0.5)
		var half_l := Vector2(0.8, rl * 0.5) if rot_i % 2 == 0 else Vector2(rl * 0.5, 0.8)
		g.mark_rect(wp.x, wp.z, half_l.x, half_l.y, WorldGen.SOLID)
	var apron: Vector3 = bt * Vector3(0, 0, fd * 0.5 + rl + 5.0)
	g.mark_circle(apron, 5.0, WorldGen.RESERVED, true)

	var concrete: Color = tint.call(Color(0.42, 0.41, 0.39))
	var dark: Color = tint.call(Color(0.27, 0.27, 0.28))
	var floor_y := -depth
	# --- roof slab (ground level, walkable), drawn top and underside
	g.fam = "concrete"
	var slab_xf := Transform3D(bs, c + Vector3(0, -0.4, 0))
	g.geo(c).box(slab_xf, Vector3(fw, 0.8, fd), concrete, true)
	g.col_box(slab_xf, Vector3(fw, 0.8, fd))
	add_deck(g.info, Transform3D(bs, c), Vector2(fw * 0.5, fd * 0.5), 0.0, 0.0, "hangar_roof")
	# roof dressing: vent stacks, skylight grates, hazard ring round the slab
	g.fam = "steel"
	for k in 4:
		var vp: Vector3 = bt * Vector3(-W * 0.35 + k * W * 0.23, 0, -D * 0.25 + (k % 2) * D * 0.3)
		g.sbox(g.xf(vp + Vector3(0, 0.9, 0), rot), Vector3(1.6, 1.8, 1.6), Color(0.33, 0.34, 0.35))
		g.vbox(g.xf(vp + Vector3(0, 1.85, 0), rot), Vector3(2.0, 0.12, 2.0), Color(0.22, 0.22, 0.23))
		g.mark_rect(vp.x, vp.z, 1.2, 1.2, WorldGen.SOLID)
		g.obstacle(vp, 1.2)
	g.fam = "glass"
	for k in 3:
		g.vbox(Transform3D(bs, bt * Vector3(-W * 0.3 + k * W * 0.3, 0.03, D * 0.15)), Vector3(4.0, 0.04, 2.4), Color(0.3, 0.42, 0.46))
	g.fam = "paint"
	for sg in [-1.0, 1.0]:
		g.vbox(Transform3D(bs, bt * Vector3(0, 0.03, sg * (fd * 0.5 - 0.3))), Vector3(fw, 0.03, 0.5), Color(0.85, 0.66, 0.12))
		g.vbox(Transform3D(bs, bt * Vector3(sg * (fw * 0.5 - 0.3), 0.03, 0)), Vector3(0.5, 0.03, fd), Color(0.85, 0.66, 0.12))
	# --- interior: floor, walls (gap for the ramp), pillars, lights
	g.fam = "concrete"
	g.sbox(Transform3D(bs, bt * Vector3(0, floor_y - 0.3, 0)), Vector3(fw, 0.6, fd), dark)
	add_deck(g.info, Transform3D(bs, bt * Vector3(0, 0, 0)), Vector2(W * 0.5, D * 0.5), floor_y, floor_y, "hangar_floor")
	var wh := depth - 0.8
	var wy := floor_y + wh * 0.5
	g.fam = "block"
	g.sbox(Transform3D(bs, bt * Vector3(0, wy, -fd * 0.5 + 0.5)), Vector3(fw, wh, 1.0), concrete)
	for sg in [-1.0, 1.0]:
		g.sbox(Transform3D(bs, bt * Vector3(sg * (fw * 0.5 - 0.5), wy, 0)), Vector3(1.0, wh, fd - 2.0), concrete)
		var seg := (fw - 10.0) * 0.5
		g.sbox(Transform3D(bs, bt * Vector3(sg * (5.0 + seg * 0.5), wy, fd * 0.5 - 0.5)), Vector3(seg, wh, 1.0), concrete)
	# lintel over the ramp mouth
	g.sbox(Transform3D(bs, bt * Vector3(0, -0.8 - 0.6, fd * 0.5 - 0.5)), Vector3(10.0, 1.2, 1.0), dark)
	# wall stripes + numbers band
	g.fam = "paint"
	for sg in [-1.0, 1.0]:
		g.vbox(Transform3D(bs, bt * Vector3(sg * (fw * 0.5 - 1.02), floor_y + 1.2, 0)), Vector3(0.04, 0.6, fd - 2.4), Color(0.85, 0.66, 0.12))
	g.vbox(Transform3D(bs, bt * Vector3(0, floor_y + 1.2, -fd * 0.5 + 1.02)), Vector3(fw - 2.4, 0.6, 0.04), Color(0.85, 0.66, 0.12))
	# floor markings: parking bays
	var vault_bay: bool = g.map_id == "rustfield" and nm == "Vault Hangar"
	var marking_y := 0.002 if vault_bay else 0.02
	var paint := Color(0.8, 0.78, 0.7)
	if vault_bay:
		paint = paint.lerp(dark, 0.44)
	for k in 5:
		var line := Vector3(-W * 0.4 + k * W * 0.2, floor_y + marking_y, -D * 0.25)
		g.vbox(Transform3D(bs, bt * line), Vector3(0.2, 0.02, D * 0.4), paint)
	# pillars on a grid, clear of the ramp lane
	g.fam = "concrete"
	var pillars: Array = []
	var nx := int(W / 11.0)
	var nz := int(D / 11.0)
	for ix in range(1, nx + 1):
		for iz in range(1, nz + 1):
			var lx := -W * 0.5 + W * float(ix) / float(nx + 1)
			var lz := -D * 0.5 + D * float(iz) / float(nz + 1)
			if absf(lx) < 6.5 and lz > -2.0:
				continue
			pillars.append(Vector2(lx, lz))
			g.sbox(Transform3D(bs, bt * Vector3(lx, floor_y + wh * 0.5, lz)), Vector3(1.3, wh, 1.3), concrete.darkened(0.05))
			g.fam = "paint"
			g.vbox(Transform3D(bs, bt * Vector3(lx, floor_y + 0.6, lz)), Vector3(1.34, 1.2, 1.34), Color(0.85, 0.66, 0.12))
			g.fam = "concrete"
	# ceiling beams + light strips
	g.fam = "steel"
	for k in nx + 2:
		var lx := -W * 0.5 + W * float(k) / float(nx + 1)
		g.vbox(Transform3D(bs, bt * Vector3(lx, -1.2, 0)), Vector3(0.6, 0.8, D), Color(0.3, 0.29, 0.28))
	for k in 3:
		g.gbox(Transform3D(bs, bt * Vector3(-W * 0.3 + k * W * 0.3, -0.9, 0)), Vector3(0.4, 0.12, D * 0.7), Color(0.85, 0.95, 1.0))
	_light(g, bt * Vector3(-W * 0.22, floor_y + wh - 1.2, 0), Color(0.85, 0.92, 1.0), 2.2, maxf(W, D) * 0.55, "HangarLight_%s_a" % nm.replace(" ", ""))
	# The Vault's warm ceiling run ends over the hoist rails. Shift its
	# existing light towards that end, leaving the ramp's cool fill alone.
	var warm := Vector3(W * 0.22, floor_y + wh - 1.2, -D * 0.28 if vault_bay else 0.0)
	_light(g, bt * warm, Color(1.0, 0.75, 0.45), 1.8, maxf(W, D) * 0.55, "HangarLight_%s_b" % nm.replace(" ", ""))
	# cover / props: crate stacks, a parked carrier frame, fuel drums
	var props: Array = [Vector2(-W * 0.32, D * 0.3), Vector2(W * 0.3, -D * 0.3), Vector2(-W * 0.1, -D * 0.34), Vector2(W * 0.36, D * 0.28)]
	for i in props.size():
		var pp: Vector2 = props[i]
		var wp := bt * Vector3(pp.x, floor_y, pp.y)
		if i == 2:
			g.fam = "paint"
			g.sbox(Transform3D(bs, wp + Vector3(0, 1.4, 0)), Vector3(8.0, 2.8, 4.0), tint.call(Color(0.32, 0.36, 0.3)))
			g.fam = "rubber"
			for sx in [-3.0, 0.0, 3.0]:
				for sz in [-2.1, 2.1]:
					g.vcyl(Transform3D(bs * Basis(Vector3.RIGHT, PI * 0.5), wp + bs * Vector3(sx, 0.7, sz)), 0.7, 0.7, 0.5, Color(0.08, 0.08, 0.08), 10)
			g.fam = "glass"
			g.vbox(Transform3D(bs, wp + bs * Vector3(3.2, 2.4, 0)), Vector3(1.4, 0.9, 3.6), Color(0.3, 0.42, 0.46))
		else:
			g.fam = "wood"
			for k in 3:
				g.sbox(Transform3D(bs * Basis(Vector3.UP, g.rf(-0.2, 0.2)), wp + bs * Vector3((k - 1) * 1.6, 0.6 + (1.2 if k == 1 else 0.0), 0)), Vector3(1.4, 1.2, 1.4), tint.call(Color(0.5, 0.38, 0.22)).darkened(g.rf(0.0, 0.2)))
	# --- the ramp, its trench walls and parapets
	var ra: Vector3 = bt * Vector3(0, floor_y, fd * 0.5 - 1.0)
	var rb: Vector3 = bt * Vector3(0, 0.0, fd * 0.5 + rl)
	var service_bay: bool = g.map_id == "rustfield" and nm in ["Foundry Undercroft", "Vault Hangar"]
	_ramp(g, ra, rb, 10.0, concrete.darkened(0.1), false, null, null, Transform3D(), bool(hd.get("stairs", false)), 0, vault_bay)
	g.fam = "block"
	for sg in [-1.0, 1.0]:
		var wp: Vector3 = bt * Vector3(sg * (tw * 0.5 - 0.5), (floor_y + 0.9) * 0.5 - 0.3, fd * 0.5 + rl * 0.5)
		g.sbox(Transform3D(bs, wp), Vector3(1.0, -floor_y + 1.5, rl), concrete)
		g.fam = "paint"
		var k := 0
		var s := 0.5
		while s < rl:
			g.vbox(Transform3D(bs, bt * Vector3(sg * (tw * 0.5 - 0.5), 0.92, fd * 0.5 + s)), Vector3(1.04, 0.06, 1.0), Color(0.9, 0.7, 0.1) if k % 2 == 0 else Color(0.1, 0.1, 0.1))
			s += 1.0
			k += 1
		g.fam = "block"
		g.gbox(Transform3D(bs, bt * Vector3(sg * (tw * 0.5 - 0.5), 1.1, fd * 0.5 + rl - 0.4)), Vector3(0.5, 0.3, 0.5), Color(1.0, 0.6, 0.2))
	# sign over the mouth (on the slab edge, facing up the ramp)
	var sign_xf := Transform3D(bs * Basis(Vector3.UP, 0.0), bt * Vector3(0, 1.4, fd * 0.5 + 0.2))
	g.fam = "paint"
	g.sbox(Transform3D(bs, bt * Vector3(0, 1.4, fd * 0.5 - 0.2)), Vector3(10.0, 1.6, 0.3), Color(0.15, 0.15, 0.16))
	SignKit.on_board(g.root, sign_xf, Vector2(9.6, 1.4), 0.3, nm.to_upper(),
		{"name": "HangarSign_" + nm.replace(" ", ""), "font_size": 80, "pixel": 0.012, "color": Color(1.0, 0.75, 0.3),
		"outline_color": Color(0.05, 0.03, 0.0)})
	if service_bay:
		ServiceBays.hangar(g.geo(c), bt, W, D, depth, rl + 1.0, pillars, props[2], vault_bay)
	# --- loot, enemies, portal graph
	var spots_l: Array = [Vector2(-W * 0.5 + 1.6, -D * 0.3), Vector2(-W * 0.5 + 1.6, D * 0.1), Vector2(W * 0.5 - 1.6, -D * 0.2),
		Vector2(W * 0.5 - 1.6, D * 0.25), Vector2(-W * 0.2, -D * 0.5 + 1.6), Vector2(W * 0.15, -D * 0.5 + 1.6), Vector2(W * 0.38, -D * 0.5 + 1.6)]
	for sl in spots_l:
		_spot(g, bt * Vector3(sl.x, floor_y, sl.y), zid, nm)
	if zid == "red":
		(g.info["crate_spots"] as Array).append({"pos": bt * Vector3(W * 0.05, floor_y, -D * 0.5 + 2.2), "zone": zid, "indoor": true, "level": true})
	for sl in [Vector2(-W * 0.25, 0.0), Vector2(W * 0.25, 0.0), Vector2(0.0, -D * 0.3)]:
		_spawn(g, bt * Vector3(sl.x, floor_y, sl.y), zid, nm)
	(g.info["patrol_points"] as Array).append({"pos": bt * Vector3(0, floor_y, -D * 0.1), "zone": zid, "level": true})
	g.landmark(nm, c)
	var lv := _ensure(g)
	(lv["hangars"] as Array).append({"name": nm, "rect": fp_w, "ramp": tr_w, "depth": depth, "zone": zid, "center": c})
	lv["summary"]["hangars"] += 1
	# portal graph: ground (level 0) <-> hangar (level -1) through the ramp
	nav_structs.append({"kind": "hangar", "rect": fp_w.grow(1.0), "ramp_rect": tr_w,
		"floor_y": floor_y, "top": bt * Vector3(0, 0, fd * 0.5 + rl + 4.0), "top_in": bt * Vector3(0, 0, fd * 0.5 + rl - 3.0),
		"bottom": bt * Vector3(0, floor_y, fd * 0.5 - 4.0), "bottom_out": bt * Vector3(0, floor_y, fd * 0.5 + 3.0)})


static func _waabb(bt: Transform3D, r: Rect2) -> Rect2:
	var pts: Array = [bt * Vector3(r.position.x, 0, r.position.y), bt * Vector3(r.end.x, 0, r.position.y),
		bt * Vector3(r.position.x, 0, r.end.y), bt * Vector3(r.end.x, 0, r.end.y)]
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in pts:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.z))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.z))
	return Rect2(lo, hi - lo)


# =====================================================================
# Multi-storey blocks
# =====================================================================
static func _tall_buildings(g, count: int, pairs: int, max_floors: int = 4) -> void:
	if count <= 0:
		return
	var ds: Array = []
	for d in g.districts:
		if d["style"] == "town" or d["style"] == "factory":
			ds.append(d)
	if ds.is_empty():
		return
	var made: Array = []
	var catwalks := 0
	var guard := 0
	while made.size() < count and guard < count * 60:
		guard += 1
		var d: Dictionary = ds[(made.size() + guard) % ds.size()]
		var r: Rect2 = d["rect"]
		var W: float = [28.0, 30.0, 32.0][g.ri(0, 2)]
		var D: float = [20.0, 22.0][g.ri(0, 1)]
		var floors: int = g.ri(2, max_floors)
		var rot: float = [0.0, PI * 0.5, PI, -PI * 0.5][g.ri(0, 3)]
		var p := Vector3(snappedf(g.rf(r.position.x + 20, r.end.x - 20), 0.5), 0, snappedf(g.rf(r.position.y + 20, r.end.y - 20), 0.5))
		var zid := String(d["zone"])
		if not _tower_fits(g, p, W, D, rot, zid):
			continue
		var want_twin := pairs > 0 and made.size() + 1 < count and catwalks < pairs
		if want_twin:
			# a twin across the street, joined roof to roof by a catwalk
			var side := Vector3(cos(rot), 0, -sin(rot))
			var done := false
			for gap in [14.0, 18.0, 22.0, 26.0]:
				var tp: Vector3 = p + side * (W + gap)
				if not _tower_fits(g, tp, W, D, rot, zid):
					continue
				var a := _tower(g, p, W, D, floors, rot, zid, String(d["name"]), 1)
				made.append(a)
				if _tower_fits(g, tp, W, D, rot, zid):
					var b := _tower(g, tp, W, D, floors, rot, zid, String(d["name"]), -1)
					made.append(b)
					_catwalk(g, a, b)
					catwalks += 1
				done = true
				break
			if done:
				continue
		made.append(_tower(g, p, W, D, floors, rot, zid, String(d["name"]), 0))


## Does a block fit at p (flat, free, in the zone, a clear front door)?
static func _tower_fits(g, p: Vector3, W: float, D: float, rot: float, zid: String) -> bool:
	var fp := Vector2(D, W) if absf(sin(rot)) > 0.5 else Vector2(W, D)
	if g.zone_at(p + Vector3(fp.x * 0.5, 0, fp.y * 0.5)) != zid or g.zone_at(p - Vector3(fp.x * 0.5, 0, fp.y * 0.5)) != zid:
		return false
	if not g.rect_ok(p.x, p.z, fp.x * 0.5 + 2.0, fp.y * 0.5 + 2.0):
		return false
	if TerrainRelief.roughness(g.info, Rect2(p.x - fp.x * 0.5 - 2.0, p.z - fp.y * 0.5 - 2.0, fp.x + 4.0, fp.y + 4.0)) > 0.02:
		return false
	if g.in_keep(p, Vector2(W, D).length() * 0.5 + 4.0):
		return false
	var fwd := Vector3(sin(rot), 0, cos(rot))
	if not g.area_open(p + fwd * (D * 0.5 + 3.0), 2.0):
		return false
	return true


## cat_side: +1 / -1 opens the roof parapet on the local +x / -x side for a catwalk.
static func _tower(g, center: Vector3, W: float, D: float, floors: int, rot: float, zid: String, dname: String, cat_side: int = 0) -> Dictionary:
	g.building_index += 1
	var lv := _ensure(g)
	var bi: int = lv["summary"]["tall_buildings"]
	var tname := String(TOWER_NAMES[(bi + g.map_id.length()) % TOWER_NAMES.size()])
	var t := WALL_T
	var bs := Basis(Vector3.UP, rot)
	var bt := Transform3D(bs, center)
	var col_wall: Color = g.tint(TOWER_COLS[g.ri(0, TOWER_COLS.size() - 1)], zid)
	var col_floor: Color = Color(0.46, 0.45, 0.42)
	var col_trim: Color = col_wall.darkened(0.35)
	var bnode := Node3D.new()
	bnode.name = "Tower%d" % g.building_index
	bnode.transform = bt
	bnode.add_to_group("buildings")
	g.root.add_child(bnode)
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	bnode.add_child(body)
	# ramp strips along the back wall (local -z); x0 = west end of the run
	var x0 := -W * 0.5 + t + LANDING
	var x1 := x0 + RAMP_LEN
	var zA := -D * 0.5 + t + STRIP * 0.5
	var zB := zA + STRIP
	var level_nodes: Array = []
	var doors_w: Array = []
	var wname := "%s %s" % [dname, tname.capitalize()]
	for k in floors + 1:   # 0..floors-1 storeys, floors = roof
		var y := float(k) * FH
		var ln := Node3D.new()
		ln.name = "Shell" if k == 0 else ("Top" if k == floors else "Level%d" % k)
		ln.position = Vector3(0, y, 0)
		bnode.add_child(ln)
		var lbody := body if k == 0 else StaticBody3D.new()
		if k > 0:
			lbody.name = "Body%d" % k
			lbody.collision_layer = 1
			lbody.collision_mask = 0
			ln.add_child(lbody)
		var geo = _new_geo(g)
		var rgeo = _new_geo(g)
		# ---- floor slab with the ramp well (ramp k-1 arrives from below)
		if k == 0:
			geo.use("concrete").box(Transform3D(Basis(), Vector3(0, 0.03, 0)), Vector3(W - 0.1, 0.06, D - 0.1), col_floor)
		else:
			var wz := zA if (k - 1) % 2 == 0 else zB
			var hole := Rect2(x0, wz - STRIP * 0.5, RAMP_LEN, STRIP)
			_slab_with_hole(g, geo, lbody, Rect2(-W * 0.5 + t * 0.5, -D * 0.5 + t * 0.5, W - t, D - t), hole, col_floor if k < floors else g.tint(Color(0.36, 0.35, 0.34), zid))
			# rails round the well: the open end is where the ramp arrives
			var arrive_east := (k - 1) % 2 == 0
			_rail(g, geo, lbody, Vector2(x0, wz + STRIP * 0.5), Vector2(x1, wz + STRIP * 0.5))
			if wz == zB:
				_rail(g, geo, lbody, Vector2(x0, wz - STRIP * 0.5), Vector2(x1, wz - STRIP * 0.5))
			var closed_x := x0 if arrive_east else x1
			_rail(g, geo, lbody, Vector2(closed_x, wz - STRIP * 0.5), Vector2(closed_x, wz + STRIP * 0.5))
			add_deck(g.info, Transform3D(bs, center), Vector2(W * 0.5 - t, D * 0.5 - t), y, y, "storey" if k < floors else "rooftop")
		# ---- walls (storeys) or parapet (roof)
		var walls := {}
		var wall_h := FH if k < floors else 1.1
		var front := {"a": Vector2(-W * 0.5, D * 0.5), "b": Vector2(W * 0.5, D * 0.5), "gaps": [], "ext": true, "in": Vector2(0, -1)}
		var back := {"a": Vector2(W * 0.5, -D * 0.5), "b": Vector2(-W * 0.5, -D * 0.5), "gaps": [], "ext": true, "in": Vector2(0, 1)}
		var left := {"a": Vector2(-W * 0.5, -D * 0.5 + t * 0.5), "b": Vector2(-W * 0.5, D * 0.5 - t * 0.5), "gaps": [], "ext": true, "in": Vector2(1, 0)}
		var right := {"a": Vector2(W * 0.5, D * 0.5 - t * 0.5), "b": Vector2(W * 0.5, -D * 0.5 + t * 0.5), "gaps": [], "ext": true, "in": Vector2(-1, 0)}
		walls = {"front": front, "back": back, "left": left, "right": right}
		if k == floors and cat_side != 0:
			((right if cat_side > 0 else left)["gaps"] as Array).append([0.0, 3.6, 0.0, 2.0])
		if k == 0:
			# doors: front (main) and the east side
			(front["gaps"] as Array).append([W * 0.22, 4.6, 0.0, 4.8])
			(right["gaps"] as Array).append([-D * 0.18, 4.4, 0.0, 4.8])
			(front["gaps"] as Array).append([-W * 0.25, 3.0, 1.6, 4.4])
			doors_w.append(bt * Vector3(W * 0.22, 0, D * 0.5))
			doors_w.append(bt * Vector3(W * 0.5, 0, D * 0.18))
		elif k < floors:
			# windows all round (shoot out of them, see in)
			for wd in [[front, W], [back, W]]:
				var n := int((wd[1] as float) / 5.0)
				for i in n:
					var cc: float = -(wd[1] as float) * 0.5 + (float(i) + 0.5) * (wd[1] as float) / float(n)
					((wd[0] as Dictionary)["gaps"] as Array).append([cc, 2.2, 1.5, 4.4])
			for wd in [left, right]:
				var n := int(D / 5.5)
				for i in n:
					var cc := -D * 0.5 + (float(i) + 0.5) * D / float(n)
					(wd["gaps"] as Array).append([cc, 2.0, 1.5, 4.4])
		var fam_w := "brick" if bi % 2 == 0 else "block"
		geo.use(fam_w)
		for wk in walls:
			g._wall(geo, lbody, walls[wk], t, wall_h, col_wall, true)
		if k < floors:
			g._dress_exterior(geo, rgeo, walls, "shop" if k == 0 else "house", W, D, FH, t, col_wall, Transform3D(bs, center + Vector3(0, y, 0)), zid,
				dname if k == 0 and dname == "Old Foundry" else "")
			# floor band between storeys
			geo.use("concrete")
			for sg in [-1.0, 1.0]:
				geo.box(Transform3D(Basis(), Vector3(0, FH - 0.2, sg * (D * 0.5 + 0.05))), Vector3(W + 0.3, 0.4, t + 0.2), col_trim)
				geo.box(Transform3D(Basis(), Vector3(sg * (W * 0.5 + 0.05), FH - 0.2, 0)), Vector3(t + 0.2, 0.4, D + 0.3), col_trim)
		else:
			# roof: coping, plant, water tank, antenna, sandbag nest
			geo.use("concrete")
			for sg in [-1.0, 1.0]:
				geo.box(Transform3D(Basis(), Vector3(0, 1.2, sg * D * 0.5)), Vector3(W + 0.3, 0.2, t + 0.3), col_trim)
				geo.box(Transform3D(Basis(), Vector3(sg * W * 0.5, 1.2, 0)), Vector3(t + 0.3, 0.2, D + 0.3), col_trim)
			geo.use("steel")
			var ac := Vector3(W * 0.28, 0.8, D * 0.18)
			geo.box(Transform3D(Basis(), ac), Vector3(3.0, 1.6, 2.2), Color(0.55, 0.56, 0.55))
			g.add_shape(lbody, g.box_shape(Vector3(3.0, 1.6, 2.2)), Transform3D(Basis(), ac))
			geo.use("rust")
			var tank := Vector3(-W * 0.32, 0, D * 0.22)
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					geo.box(Transform3D(Basis(), tank + Vector3(sx * 1.3, 1.5, sz * 1.3)), Vector3(0.25, 3.0, 0.25), Color(0.3, 0.26, 0.22))
			geo.cyl(Transform3D(Basis(), tank + Vector3(0, 4.3, 0)), 2.0, 2.0, 2.6, g.tint(Color(0.48, 0.3, 0.18), zid), 12)
			geo.use("steel")
			geo.box(Transform3D(Basis(), Vector3(W * 0.4, 4.0, -D * 0.05)), Vector3(0.25, 8.0, 0.25), Color(0.28, 0.28, 0.28))
			g.gbox(bt * Transform3D(Basis(), Vector3(W * 0.4, y + 8.2, -D * 0.05)), Vector3(0.4, 0.4, 0.4), Color(1.0, 0.15, 0.08))
			geo.use("tarp")
			for i in 5:
				var a := PI * 0.2 + float(i) * PI * 0.15
				var sp := Vector3(W * 0.05, 0.35, D * 0.12) + Vector3(cos(a), 0, sin(a)) * 2.6
				geo.box(Transform3D(Basis(Vector3.UP, -a), sp), Vector3(0.6, 0.7, 1.4), Color(0.5, 0.46, 0.34))
			g.add_shape(lbody, g.box_shape(Vector3(3.0, 0.7, 1.2)), Transform3D(Basis(), Vector3(W * 0.05, 0.35, D * 0.12 + 2.6)))
		if g.map_id == "rustfield" and dname in ["Vault Works", "Old Foundry"]:
			preload("res://scripts/deploy/rustfield_workshops.gd").tower(geo, tname, W, D, k, floors, FH, walls, dname == "Old Foundry")
		if g.map_id == "rustfield" and k < floors:
			preload("res://scripts/deploy/rustfield_tower_rooms.gd").build(
				geo, ln, tname, W, D, k, WALL_T, dname == "Old Foundry")
		# ---- interior props on storeys: desks / crates as cover
		if k > 0 and k < floors:
			geo.use("wood")
			for i in 2:
				var pp := Vector3(W * (0.12 + 0.2 * i), 0.55, D * 0.2 - i * 2.5)
				geo.box(Transform3D(Basis(Vector3.UP, 0.1 * i), pp), Vector3(2.2, 1.1, 1.0), Color(0.42, 0.32, 0.22))
				g.add_shape(lbody, g.box_shape(Vector3(2.2, 1.1, 1.0)), Transform3D(Basis(Vector3.UP, 0.1 * i), pp))
		# ---- the ramp up to the next level (switchback strips A / B)
		if k < floors:
			var on_a := k % 2 == 0
			var rz := zA if on_a else zB
			var a_l := Vector3(x0 if on_a else x1, 0, rz)
			var b_l := Vector3(x1 if on_a else x0, FH, rz)
			# every other storey climbs by real stairs, the rest by ramps
			_ramp(g, bt * (a_l + Vector3(0, y, 0)), bt * (b_l + Vector3(0, y, 0)), RAMP_W, Color(0.5, 0.49, 0.46), false, geo, lbody,
				Transform3D(bs, center + Vector3(0, y, 0)).affine_inverse(), k % 2 == 1)
		var mi = geo.commit(ln, g.mat_l, "Mesh")
		if k == floors and rgeo != null:
			rgeo.commit(ln, g.mat_l, "RoofBits")
		level_nodes.append({"y": y, "node": ln})
		# ---- loot + enemies per level (world coords)
		var lvl_name := "%s (%s)" % [tname.capitalize(), "ground floor" if k == 0 else ("roof" if k == floors else "floor %d" % k)]
		var cands: Array = [Vector2(W * 0.5 - 1.2, D * 0.3), Vector2(W * 0.5 - 1.2, -D * 0.05), Vector2(-W * 0.5 + 1.2, D * 0.35),
			Vector2(W * 0.05, D * 0.5 - 1.2), Vector2(-W * 0.3, D * 0.5 - 1.2), Vector2(W * 0.38, D * 0.5 - 1.2)]
		var want := 2 if k == 0 else (3 if k < floors else 2)
		var used := 0
		for cc in cands:
			if used >= want:
				break
			var cp: Vector2 = cc
			var near_door := false
			if k == 0 and (absf(cp.x - W * 0.22) < 3.0 and cp.y > D * 0.3 or absf(cp.y + D * 0.18) < 3.0 and cp.x > W * 0.4):
				near_door = true
			if near_door or (cp.y < zB + STRIP * 0.5 + 0.8):
				continue
			_spot(g, bt * Vector3(cp.x, y, cp.y), zid, wname, k < floors)
			used += 1
		if k > 0:
			_spawn(g, bt * Vector3(W * 0.15, y, D * 0.25), zid, wname)
	# ---- the block's world data (it is a building too: minimap, roofs, doors)
	var top_node: Node3D = (level_nodes[level_nodes.size() - 1] as Dictionary)["node"]
	# "roof" is the generic building contract (deploy_world hides it from
	# inside): blocks hide their storeys themselves (update_levels), so this
	# one stays empty and the rooftop stays visible while you stand on it.
	var roof_node := Node3D.new()
	roof_node.name = "Roof"
	bnode.add_child(roof_node)
	var fpv := Vector2(D, W) if absf(sin(rot)) > 0.5 else Vector2(W, D)
	g.mark_rect(center.x, center.z, fpv.x * 0.5 + 1.0, fpv.y * 0.5 + 1.0, WorldGen.SOLID)
	for dw in doors_w:
		var outward: Vector3 = ((dw as Vector3) - center)
		outward.y = 0
		var ap: Vector3 = dw + _snap_out(bs, outward) * 3.5
		g.mark_circle(ap, 3.2, WorldGen.RESERVED, true)
	var total_h := float(floors) * FH + 1.1
	var bdict := {"node": bnode, "name": wname, "center": center, "size": Vector3(W, total_h, D), "rot": rot,
		"zone": zid, "district": dname, "doors": doors_w, "roof": roof_node, "type": "tower", "floors": floors}
	(g.info["buildings"] as Array).append(bdict)
	bnode.set_meta("info_index", (g.info["buildings"] as Array).size() - 1)
	# sign on the roof edge (front)
	SignKit.on_board(top_node, Transform3D(Basis(), Vector3(0, 2.1, D * 0.5 + 0.3)), Vector2(minf(W * 0.6, 12.0), 1.5), 0.2, tname,
		{"name": "TowerSign", "font_size": 84, "pixel": 0.012, "color": Color(0.95, 0.9, 0.7), "outline_color": Color(0.05, 0.05, 0.05)})
	var sgeo = _new_geo(g)
	sgeo.use("paint").box(Transform3D(Basis(), Vector3(0, 2.1, D * 0.5 + 0.15)), Vector3(minf(W * 0.6, 12.0) + 0.3, 1.8, 0.2), col_wall.darkened(0.55))
	sgeo.use("steel")
	for sx in [-0.4, 0.4]:
		sgeo.box(Transform3D(Basis(), Vector3(sx * minf(W * 0.6, 12.0), 1.4, D * 0.5 + 0.05)), Vector3(0.15, 1.6, 0.15), Color(0.2, 0.2, 0.2))
	sgeo.commit(top_node, g.mat_l, "SignBoard")
	g.landmark(tname.capitalize(), center)
	lv["summary"]["tall_buildings"] += 1
	(lv["stacks"] as Array).append({"name": wname, "center": center, "rot": rot, "size": Vector2(W, D), "floors": floors, "levels": level_nodes})
	# portal graph: ramp k from level k (bottom) to level k+1 (top)
	var ramps: Array = []
	for k in floors:
		var on_a := k % 2 == 0
		var rz := zA if on_a else zB
		var lo_x := x0 if on_a else x1
		var hi_x := x1 if on_a else x0
		var dirx := 1.0 if on_a else -1.0
		ramps.append({"bottom": bt * Vector3(lo_x - dirx * 2.0, float(k) * FH, rz), "top": bt * Vector3(hi_x + dirx * 2.0, float(k + 1) * FH, rz),
			"rect_c": bt * Vector3((x0 + x1) * 0.5, 0, rz), "half": Vector2(RAMP_LEN * 0.5, STRIP * 0.5)})
	var door_pts: Array = []
	for i in doors_w.size():
		var outward: Vector3 = ((doors_w[i] as Vector3) - center)
		outward.y = 0
		var nrm := _snap_out(bs, outward)
		door_pts.append({"out": (doors_w[i] as Vector3) + nrm * 3.0, "in": (doors_w[i] as Vector3) - nrm * 2.5})
	nav_structs.append({"kind": "tower", "center": center, "inv": bt.affine_inverse(), "half": Vector2(W * 0.5, D * 0.5),
		"rect": _waabb(bt, Rect2(-W * 0.5 - 1.0, -D * 0.5 - 1.0, W + 2.0, D + 2.0)), "floors": floors, "ramps": ramps, "doors": door_pts, "basis": bs,
		"x0": x0, "zA": zA, "zB": zB})
	return bdict


static func _snap_out(bs: Basis, outward: Vector3) -> Vector3:
	var l := bs.inverse() * outward
	if absf(l.x) > absf(l.z):
		return (bs * Vector3(signf(l.x), 0, 0)).normalized()
	return (bs * Vector3(0, 0, signf(l.z))).normalized()


## Slab (top at local y 0, collides) over r minus the hole rect.
static func _slab_with_hole(g, geo, body: StaticBody3D, r: Rect2, hole: Rect2, col: Color) -> void:
	var parts: Array = []
	parts.append(Rect2(r.position.x, r.position.y, r.size.x, hole.position.y - r.position.y))            # south
	parts.append(Rect2(r.position.x, hole.end.y, r.size.x, r.end.y - hole.end.y))                         # north
	parts.append(Rect2(r.position.x, hole.position.y, hole.position.x - r.position.x, hole.size.y))      # west
	parts.append(Rect2(hole.end.x, hole.position.y, r.end.x - hole.end.x, hole.size.y))                   # east
	geo.use("concrete")
	for pr in parts:
		var rr: Rect2 = pr
		if rr.size.x < 0.05 or rr.size.y < 0.05:
			continue
		var xf := Transform3D(Basis(), Vector3(rr.get_center().x, -SLAB * 0.5, rr.get_center().y))
		geo.box(xf, Vector3(rr.size.x, SLAB, rr.size.y), col, true)
		g.add_shape(body, g.box_shape(Vector3(rr.size.x, SLAB, rr.size.y)), xf)


static func _rail(g, geo, body: StaticBody3D, a: Vector2, b: Vector2) -> void:
	var d := b - a
	var L := d.length()
	if L < 0.1:
		return
	var xf := Transform3D(Basis(Vector3.UP, atan2(-d.y, d.x)), Vector3((a.x + b.x) * 0.5, 0.55, (a.y + b.y) * 0.5))
	geo.use("steel").box(xf, Vector3(L, 0.12, 0.12), Color(0.75, 0.6, 0.12))
	geo.box(xf * Transform3D(Basis(), Vector3(0, -0.45, 0)), Vector3(L, 0.08, 0.08), Color(0.75, 0.6, 0.12))
	var n := int(L / 1.6) + 1
	for i in n + 1:
		var px := -L * 0.5 + L * float(i) / float(n)
		geo.box(xf * Transform3D(Basis(), Vector3(px, -0.25, 0)), Vector3(0.1, 1.1, 0.1), Color(0.3, 0.3, 0.3))
	g.add_shape(body, g.box_shape(Vector3(L, 1.1, 0.25)), xf)


## Roof-to-roof catwalk between twin blocks of the same height.
static func _catwalk(g, a: Dictionary, b: Dictionary) -> void:
	var y := float(int(a["floors"])) * FH
	var ca: Vector3 = a["center"]
	var cb: Vector3 = b["center"]
	var d := Vector3(cb.x - ca.x, 0, cb.z - ca.z)
	var dist := d.length()
	var dir := d / dist
	var wa: float = (a["size"] as Vector3).x * 0.5
	var p0 := ca + dir * (wa - 1.0)
	var p1 := cb - dir * (wa - 1.0)
	var L := p0.distance_to(p1)
	var mid := (p0 + p1) * 0.5 + Vector3(0, y, 0)
	var yaw := atan2(-dir.z, dir.x)
	var bs := Basis(Vector3.UP, yaw)
	var zid: String = a["zone"]
	g.fam = "steel"
	g.sbox(Transform3D(bs, mid + Vector3(0, -0.2, 0)), Vector3(L, 0.4, 3.2), g.tint(Color(0.36, 0.36, 0.37), zid))
	var lv := _ensure(g)
	var rail_id := 11 + int(lv["summary"]["catwalks"]) if g.map_id == "rustfield" else 0
	if rail_id:
		Structures.deck(g, Transform3D(bs, mid), L, 3.2, a.get("district", "") == "Vault Works")
	else:
		g.fam = "paint"
		var s := -L * 0.5 + 0.5
		while s < L * 0.5:
			g.vbox(Transform3D(bs, mid + bs * Vector3(s, 0.02, 0)), Vector3(0.12, 0.03, 3.0), Color(0.25, 0.25, 0.25))
			s += 0.8
	g.fam = "steel"
	var nr := Vector3(-dir.z, 0, dir.x)
	for sg in [-1.0, 1.0]:
		var rail := Transform3D(bs, mid + nr * sg * 1.6 + Vector3(0, 0.55, 0))
		if rail_id:
			Structures.parapet(g, rail, Vector3(L, 1.1, 0.14), sg, rail_id)
		else:
			g.sbox(rail, Vector3(L, 1.1, 0.14), Color(0.75, 0.6, 0.12))
	# hanging cables + a truss under the span
	g.vbox(Transform3D(bs, mid + Vector3(0, -0.9, 0)), Vector3(L, 0.3, 0.3), Color(0.3, 0.29, 0.28))
	for i in int(L / 3.0):
		var px := -L * 0.5 + 1.5 + i * 3.0
		g.vbox(Transform3D(bs * Basis(Vector3(0, 0, 1), 0.6 if i % 2 == 0 else -0.6), mid + bs * Vector3(px, -0.55, 0)), Vector3(0.12, 1.0, 0.12), Color(0.3, 0.29, 0.28))
	add_deck(g.info, Transform3D(bs, Vector3(mid.x, 0, mid.z)), Vector2(L * 0.5 + 0.6, 1.6), y, y, "catwalk")
	lv["summary"]["catwalks"] += 1
	(lv["bridges"] as Array).append({"from": p0 + Vector3(0, y, 0), "to": p1 + Vector3(0, y, 0), "width": 3.2, "kind": "catwalk"})
	g.landmark("%s Catwalk" % String(a["name"]).get_slice(" ", 0), mid)
	nav_structs.append({"kind": "catwalk", "rect": Rect2(minf(p0.x, p1.x) - 2.0, minf(p0.z, p1.z) - 2.0, absf(p1.x - p0.x) + 4.0, absf(p1.z - p0.z) + 4.0)})


# =====================================================================
# Skybridges: pedestrian bridges with ramps over the main roads
# =====================================================================
static func _skybridge(g) -> void:
	var roads: Array = g.info["roads"]
	if roads.is_empty():
		return
	var lv := _ensure(g)
	for attempt in 160:
		var rd: Dictionary = roads[g.ri(0, roads.size() - 1)]
		var a: Vector3 = rd["from"]
		var b: Vector3 = rd["to"]
		var w: float = rd["width"]
		if w < 9.5 or a.distance_to(b) < 10.0:
			continue
		var dir := (b - a).normalized()
		var p: Vector3 = a.lerp(b, g.rf(0.3, 0.7))
		if not g.district_at(p).is_empty() or g.in_keep(p, 20.0) or absf(p.z - g.wall_z) < 20.0:
			continue
		var too_close := false
		for br in lv["bridges"]:
			if ((br["from"] as Vector3) + (br["to"] as Vector3)).distance_to(p * 2.0) < 160.0:
				too_close = true
		if too_close:
			continue
		var nr := Vector3(-dir.z, 0, dir.x)
		var H := 6.2
		var span := w + 6.0
		var rl := 17.0
		var ok := true
		for sg in [-1.0, 1.0]:
			var rc: Vector3 = p + nr * sg * (span * 0.5 + rl * 0.5)
			var rr := Rect2(rc.x - 4.0, rc.z - 4.0, 8.0, 8.0).merge(Rect2(p.x + nr.x * sg * span * 0.5 - 3.0, p.z + nr.z * sg * span * 0.5 - 3.0, 6.0, 6.0))
			var tip: Vector3 = p + nr * sg * (span * 0.5 + rl)
			if not _region_ok(g, Rect2(tip.x - 3.0, tip.z - 3.0, 6.0, 6.0)) or TerrainRelief.roughness(g.info, rr.grow(4.0)) > 1.2:
				ok = false
			for q in [0.3, 0.6, 0.9]:
				var qp: Vector3 = p + nr * sg * (span * 0.5 + rl * q)
				var cv: int = g.cell(qp.x, qp.z)
				if cv != WorldGen.FREE and cv != WorldGen.SLOPE:
					ok = false
		if not ok:
			continue
		var zid: String = g.zone_at(p)
		var yaw := atan2(-nr.z, nr.x)
		var bs := Basis(Vector3.UP, yaw)
		g.fam = "steel"
		g.sbox(Transform3D(bs, p + Vector3(0, H - 0.25, 0)), Vector3(span, 0.5, 3.6), g.tint(Color(0.4, 0.38, 0.36), zid))
		var rail_id := 21 + int(lv["summary"]["skybridges"]) if g.map_id == "rustfield" else 0
		if rail_id:
			Structures.deck(g, Transform3D(bs, p + Vector3.UP * H), span, 3.6, false)
		for sg in [-1.0, 1.0]:
			var rail := Transform3D(bs, p + dir * sg * 1.9 + Vector3(0, H + 0.55, 0))
			if rail_id:
				Structures.parapet(g, rail, Vector3(span, 1.1, 0.14), -sg, rail_id)
			else:
				g.sbox(rail, Vector3(span, 1.1, 0.14), Color(0.75, 0.6, 0.12))
			# piers at the deck ends, outside the road
			var pe: Vector3 = p + nr * sg * (span * 0.5 - 1.0)
			if rail_id:
				Structures.shoe(g, Transform3D(bs, pe + Vector3.UP * (H - 0.5)))
			g.fam = "concrete"
			g.sbox(g.xf(pe + Vector3(0, (H - 0.5) * 0.5, 0), yaw), Vector3(1.0, H - 0.5, 3.0), Color(0.45, 0.44, 0.41))
			g.fam = "steel"
			var r0: Vector3 = p + nr * sg * (span * 0.5 + rl)
			r0.y = g.ground_y(r0)  # 12-18 relief: the foot sits on the real ground
			var r1: Vector3 = p + nr * sg * (span * 0.5) + Vector3(0, H, 0)
			_ramp(g, r0, r1, 3.6, Color(0.42, 0.41, 0.39), true, null, null, Transform3D(), false, rail_id)
			# grid: ramps are walkways, their low ends walls to the side
			var steps := int(rl / 2.0)
			for k in steps + 1:
				var sp: Vector3 = r0.lerp(r1, float(k) / float(steps))
				g.mark_circle(Vector3(sp.x, 0, sp.z), 2.6, WorldGen.BRIDGE)
			g.mark_circle(r0 + nr * sg * 4.0, 3.0, WorldGen.RESERVED, true)
		add_deck(g.info, Transform3D(bs, Vector3(p.x, 0, p.z)), Vector2(span * 0.5 + 0.5, 1.8), H, H, "skybridge")
		if not rail_id:  # Rustfield uses recessed landing markers, leaving the aisle clear.
			g.gbox(Transform3D(bs, p + Vector3(0, H + 1.4, 0)), Vector3(span, 0.12, 0.12), Color(1.0, 0.7, 0.3))
		var nm := "%s Skybridge" % String(g.district_at(p - nr * 60.0).get("name", ["North", "Mill", "Rail", "Ash"][lv["summary"]["skybridges"] % 4]))
		g.landmark(nm, p)
		lv["summary"]["skybridges"] += 1
		(lv["bridges"] as Array).append({"from": p - nr * span * 0.5 + Vector3(0, H, 0), "to": p + nr * span * 0.5 + Vector3(0, H, 0), "width": 3.6, "kind": "skybridge"})
		# a loot spot and an overwatch spawn on the span
		_spot(g, p + dir * 1.2 + Vector3(0, H, 0), zid, nm, false)
		_spawn(g, p - dir * 0.6 + Vector3(0, H, 0), zid, nm)
		var e0: Vector3 = p - nr * (span * 0.5 + rl + 3.0)
		var e1: Vector3 = p + nr * (span * 0.5 + rl + 3.0)
		nav_structs.append({"kind": "skybridge", "rect": Rect2(Vector2(e0.x, e0.z), Vector2.ZERO).expand(Vector2(e1.x, e1.z)).grow(4.0), "hw": 3.0,
			"deck_y": H, "ends": [p - nr * (span * 0.5 + rl + 3.0), p + nr * (span * 0.5 + rl + 3.0)],
			"ups": [p - nr * (span * 0.5 + rl - 1.0), p + nr * (span * 0.5 + rl - 1.0)], "center": p})
		return


# =====================================================================
# Set pieces you climb: a broken elevated highway, a terraced heap
# =====================================================================
static func _overpass(g, sp: Dictionary) -> void:
	var L := float(sp.get("length", 110.0))
	var H := float(sp.get("height", 7.0))
	var w := 12.0
	var rl := 28.0
	var rot := deg_to_rad(float(sp.get("rot", 0.0)))
	var nm := String(sp.get("name", "Overpass"))
	var near := MapDB.v3(sp.get("near", [0, 0]))
	var dir := Vector3(cos(rot), 0, -sin(rot))
	var nr := Vector3(-dir.z, 0, dir.x)
	var tot := L + rl * 2.0
	var ramp_half := Vector2(absf(dir.x) * (rl * 0.5 + 6.0) + absf(nr.x) * (w * 0.5 + 3.0),
		absf(dir.z) * (rl * 0.5 + 6.0) + absf(nr.z) * (w * 0.5 + 3.0))
	var pads: Array[Rect2] = []
	# search: the whole run (deck + both ramps) on FREE / SLOPE ground
	var best: Variant = null
	var rad := 0.0
	while rad <= 240.0 and best == null:
		var cnt := 1 if rad == 0.0 else maxi(8, int(TAU * rad / 16.0))
		for k in cnt:
			var a := TAU * float(k) / float(cnt)
			var c := near + Vector3(cos(a), 0, sin(a)) * rad
			var ok := true
			var s := -tot * 0.5
			while s <= tot * 0.5 and ok:
				var q: Vector3 = c + dir * s
				var on_ramp := absf(s) > L * 0.5 - 4.0
				if not _region_ok(g, Rect2(q.x - w * 0.5 - 2.0, q.z - w * 0.5 - 2.0, w + 4.0, w + 4.0), not on_ramp):
					ok = false
				elif absf(s) < L * 0.5 + 4.0 and g.ground_y(q) > H - 4.5:
					ok = false   # relief: the ground stays well under the deck
				elif on_ramp and absf(g.ground_y(q)) > 1.5:
					ok = false   # ramps land on near-level ground
				s += 8.0
			if ok and g.zone_at(c - dir * tot * 0.5) == g.zone_at(c + dir * tot * 0.5):
				pads.clear()
				for sg in [-1.0, 1.0]:
					var rc: Vector3 = c + dir * sg * (L * 0.5 + rl * 0.5)
					var pad := Rect2(Vector2(rc.x, rc.z) - ramp_half, ramp_half * 2.0)
					if _covers_summit(g, pad):
						break
					pads.append(pad)
				if pads.size() != 2:
					continue
				best = c
				break
		rad += 12.0
	if best == null:
		push_warning("LevelFeatures: no room for overpass %s" % nm)
		return
	var c: Vector3 = best
	var zid: String = g.zone_at(c)
	var bs := Basis(Vector3.UP, rot)
	# flatten the ramp feet; the pillars stand on whatever ground is there
	for pad in pads:
		_pad(g, pad, PAD_RIM)
	var con: Color = g.tint(Color(0.46, 0.45, 0.42), zid)
	# The road is visible from underneath. Use the same closed slab for
	# rendering and collision, including the soffit above the lower route.
	g.fam = "concrete"
	var deck := Transform3D(bs, c + Vector3(0, H - 0.5, 0))
	var span := Vector3(L, 1.0, w)
	g.geo(c).box(deck, span, con, g.map_id == "rustfield")
	g.col_box(deck, span)
	if g.map_id == "rustfield":
		# Shallow steel flanges and transverse expansion joints. Leave the
		# existing pier caps as the lowest points under the road.
		g.fam = "steel"
		var beams = g.geo(c)
		for z in [-0.45, -0.21, 0.21, 0.45]:
			var t := deck.translated_local(Vector3(0, -0.63, w * z))
			beams.box(t, Vector3(L - 0.1, 0.29, 0.19), Color(0.22, 0.19, 0.16), true)
			beams.box(t.translated_local(Vector3(0, -0.15, 0)), Vector3(L - 0.1, 0.07, 0.41), Color(0.29, 0.22, 0.17), true)
		var joint := -L * 0.5 + 3.0
		while joint < L * 0.5:
			beams.box(deck.translated_local(Vector3(joint, -0.55, 0)), Vector3(0.23, 0.13, w + 0.04), Color(0.24, 0.21, 0.18), true)
			joint += 6.0
		Structures.flyover(g, deck.translated_local(Vector3.UP * 0.5), L, w)
	add_deck(g.info, Transform3D(bs, c), Vector2(L * 0.5, w * 0.5), H, H, "overpass")
	# barriers + lamp posts + lane paint
	for sg in [-1.0, 1.0]:
		g.fam = "concrete"
		g.sbox(Transform3D(bs, c + nr * sg * (w * 0.5 - 0.3) + Vector3(0, H + 0.45, 0)), Vector3(L, 0.9, 0.6), con.lightened(0.05))
		g.fam = "steel"
		var s := -L * 0.5 + 6.0
		while s < L * 0.5:
			var lp: Vector3 = c + dir * s + nr * sg * (w * 0.5 - 0.3)
			g.vbox(g.xf(lp + Vector3(0, H + 3.5, 0)), Vector3(0.22, 5.0, 0.22), Color(0.3, 0.3, 0.31))
			g.vbox(g.xf(lp + Vector3(0, H + 5.9, 0) - nr * sg * 0.8, rot), Vector3(0.2, 0.15, 1.8), Color(0.3, 0.3, 0.31))
			g.gbox(g.xf(lp + Vector3(0, H + 5.8, 0) - nr * sg * 1.5), Vector3(0.5, 0.15, 0.35), Color(1.0, 0.78, 0.45))
			s += 24.0
	g.fam = "paint"
	var s2 := -L * 0.5 + 2.0
	while s2 < L * 0.5 - 2.0:
		var dash := Transform3D(bs, c + dir * s2 + Vector3(0, H + 0.02, 0))
		if g.map_id == "rustfield":
			Structures.worn_dash(g, dash, roundi((s2 + L * 0.5 - 2.0) / 7.0))
		else:
			g.vbox(dash, Vector3(3.0, 0.02, 0.25), Color(0.85, 0.7, 0.2))
		s2 += 7.0
	# pillars every 18 m, down to the ground under them
	g.fam = "concrete"
	var s3 := -L * 0.5 + 9.0
	while s3 < L * 0.5 - 4.0:
		var pp: Vector3 = c + dir * s3
		if g.cell(pp.x, pp.z) == WorldGen.ROAD:
			s3 += 18.0
			continue   # the deck just spans the road here
		var gy: float = g.ground_y(pp)
		var ph := H - 1.0 - gy
		if ph < 1.0:
			s3 += 18.0
			continue
		g.sbox(g.xf(pp + Vector3(0, gy + ph * 0.5, 0), rot), Vector3(2.2, ph, 7.0), con.darkened(0.1))
		if g.map_id == "rustfield":
			Structures.flyover_pier(g, g.xf(pp + Vector3.UP * gy, rot), ph, con.darkened(0.1))
		g.geo(pp).box(g.xf(pp + Vector3(0, H - 1.3, 0), rot), Vector3(3.0, 0.6, w - 0.5), con.darkened(0.2), g.map_id == "rustfield")
		g.mark_rect(pp.x, pp.z, 2.5, 2.5, WorldGen.SOLID)
		g.obstacle(Vector3(pp.x, 0, pp.z), 2.4)
		s3 += 18.0
	# ramps: an on-ramp at one end, the collapsed span at the other
	for sg in [-1.0, 1.0]:
		var top: Vector3 = c + dir * sg * (L * 0.5) + Vector3(0, H, 0)
		var foot: Vector3 = c + dir * sg * (L * 0.5 + rl)
		var collapsed: bool = sg > 0.0
		_ramp(g, foot, top, w if not collapsed else w - 2.0, con.darkened(0.05 if not collapsed else 0.15), not collapsed)
		var steps := int(rl / 2.0)
		for k in steps + 1:
			var q: Vector3 = foot.lerp(top, float(k) / float(steps))
			g.mark_circle(Vector3(q.x, 0, q.z), w * 0.5 + 0.5, WorldGen.BRIDGE)
		g.mark_circle(foot + dir * sg * 6.0, 5.0, WorldGen.RESERVED, true)
		if collapsed:
			# rebar and broken slab chunks at the break
			g.fam = "rust"
			for k in 7:
				var rp: Vector3 = top + nr * g.rf(-w * 0.4, w * 0.4) + Vector3(0, -0.4, 0)
				g.vbox(Transform3D(bs * Basis(Vector3(0, 0, 1), g.rf(-0.9, -0.3)), rp + dir * 0.6), Vector3(2.4, 0.08, 0.08), Color(0.4, 0.22, 0.12))
			g.fam = "concrete"
			for k in 4:
				var cp: Vector3 = foot + dir * sg * g.rf(-6.0, 4.0) + nr * (w * 0.5 + g.rf(1.5, 4.5)) * (1.0 if k % 2 == 0 else -1.0)   # beside the foot, never across it
				cp.y = g.ground_y(cp)
				g.sbox(g.xf(cp + Vector3(0, 0.6, 0), g.rf(0, TAU), g.rf(-0.3, 0.3)), Vector3(g.rf(2.0, 3.5), 1.2, g.rf(1.6, 2.8)), con.darkened(0.15))
				g.obstacle(cp, 1.8)
	# wrecked cars on the deck as cover, loot, a sniper perch spawn
	# (fixed stations along the deck so no wreck lands on a loot / spawn spot)
	var side_i := 0
	for f in [-0.33, 0.05, 0.31]:
		# parked along the barriers, alternating sides, so the middle lane stays open
		var lat: float = (3.4 if side_i % 2 == 0 else -3.4) + float(g.rf(-0.3, 0.3))
		side_i += 1
		var cp: Vector3 = c + dir * (L * float(f)) + nr * lat + Vector3(0, H, 0)
		g._car(cp, rot + g.rf(-0.2, 0.2), true)
	var where := nm
	for k in 4:
		_spot(g, c + dir * (-L * 0.4 + k * L * 0.27) + nr * (w * 0.5 - 1.4) * (1.0 if k % 2 == 0 else -1.0) + Vector3(0, H, 0), zid, where, false)
	_spawn(g, c + dir * (L * 0.2) + Vector3(0, H, 0), zid, where)
	_spawn(g, c - dir * (L * 0.25) + Vector3(0, H, 0), zid, where)
	(g.info["patrol_points"] as Array).append({"pos": c + Vector3(0, H, 0), "zone": zid, "level": true})
	g.landmark(nm, c)
	var lv := _ensure(g)
	lv["summary"]["set_pieces"] += 1
	(lv["pieces"] as Array).append({"name": nm, "kind": "overpass", "from": c - dir * (L * 0.5 + rl), "to": c + dir * (L * 0.5 + rl), "width": w})
	var e0: Vector3 = c - dir * (tot * 0.5 + 4.0)
	var e1: Vector3 = c + dir * (tot * 0.5 + 4.0)
	nav_structs.append({"kind": "overpass", "rect": Rect2(Vector2(e0.x, e0.z), Vector2.ZERO).expand(Vector2(e1.x, e1.z)).grow(w * 0.5 + 4.0), "hw": w * 0.5 + 1.0,
		"deck_y": H, "ends": [c - dir * (L * 0.5 + rl + 4.0), c + dir * (L * 0.5 + rl + 4.0)],
		"ups": [c - dir * (L * 0.5 + rl - 2.0), c + dir * (L * 0.5 + rl - 2.0)], "center": c, "dir": dir, "half_l": L * 0.5, "w": w})


## Three climbable terraces (scrap / slag / containers) with ramps
## spiralling to a lookout on top.
static func _terraced_heap(g, sp: Dictionary) -> void:
	var nm := String(sp.get("name", "The Heap"))
	var style := String(sp.get("style", "rust"))
	var near := MapDB.v3(sp.get("near", [0, 0]))
	var sizes: Array = [44.0, 30.0, 18.0]
	var th := 3.6
	var foot := 44.0 + 14.0
	var spot: Variant = _find_region(g, near, Vector2(foot, foot), "", 1.0)
	if spot == null:
		push_warning("LevelFeatures: no room for %s" % nm)
		return
	var c: Vector3 = spot
	_pad(g, Rect2(c.x - foot * 0.5, c.z - foot * 0.5, foot, foot), PAD_RIM)
	var zid: String = g.zone_at(c)
	var pal: Array = {"rust": [Color(0.46, 0.3, 0.2), Color(0.36, 0.33, 0.3), "rust"],
		"slag": [Color(0.22, 0.2, 0.19), Color(0.3, 0.27, 0.25), "rock"],
		"containers": [Color(0.5, 0.2, 0.14), Color(0.18, 0.34, 0.52), "paint"]}.get(style, [Color(0.46, 0.3, 0.2), Color(0.36, 0.33, 0.3), "rust"])
	var ramp_sides: Array = [Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, -1)]
	for k in 3:
		var s: float = sizes[k]
		var y0 := float(k) * th
		var col: Color = g.tint((pal[0] as Color) if k % 2 == 0 else (pal[1] as Color), zid)
		g.fam = String(pal[2])
		g.sbox(g.xf(c + Vector3(0, y0 + th * 0.5, 0)), Vector3(s, th, s), col)
		add_deck(g.info, Transform3D(Basis(), c), Vector2(s * 0.5, s * 0.5), y0 + th, y0 + th, "terrace")
		# face detail: plates / container doors / slag drips
		g.fam = "steel" if style != "slag" else "rock"
		for f in 4:
			var fn := Vector3(cos(f * PI * 0.5), 0, sin(f * PI * 0.5))
			var ft := Vector3(-fn.z, 0, fn.x)
			for i in int(s / 4.0):
				var fp: Vector3 = c + fn * (s * 0.5 + 0.05) + ft * (-s * 0.5 + 2.0 + i * 4.0) + Vector3(0, y0 + th * 0.5, 0)
				var face := Transform3D(Basis(Vector3.UP, atan2(-ft.z, ft.x)), fp)
				var panel := Vector3(3.6, th * g.rf(0.6, 0.95), 0.1)
				var finish: Color = col.darkened(g.rf(0.05, 0.3))
				if g.map_id == "rustfield" and style == "rust":
					preload("res://scripts/deploy/rustfield_spoil.gd").facing(g, face, panel, finish, i + k + f)
				else:
					g.vbox(face, panel, finish)
		# ramp from this level's ground / ledge up onto the terrace (spiral)
		var side: Vector3 = ramp_sides[k]
		var tang := Vector3(-side.z, 0, side.x)
		var rl := 11.0
		var off := s * 0.5 + 2.6
		var rb: Vector3 = c + side * off + tang * (rl * 0.5) + Vector3(0, y0, 0)
		var rt: Vector3 = c + side * off - tang * (rl * 0.5) + Vector3(0, y0 + th, 0)
		if k == 0:
			rb.y = g.ground_y(rb)
		_ramp(g, rb, rt, 4.2, g.tint(Color(0.4, 0.38, 0.35), zid), false)
		if g.map_id == "rustfield" and style == "rust":
			Structures.mound(g, c, s, y0, th, k, side)
			Structures.terrace_top(g, c, s, y0 + th, k)
			Structures.slope(g, rb, rt, 4.2)
		# a landing plate past the ramp top, flush with the ramp and the
		# terrace (robots can't step up even a few cm): ramp -> plate -> terrace
		g.fam = "steel"
		var pin := s * 0.5 - 0.3
		var pout := off + 2.1
		var bp: Vector3 = c + side * ((pin + pout) * 0.5) - tang * (rl * 0.5 + 2.3) + Vector3(0, y0 + th - 0.15, 0)
		var pw := pout - pin
		g.sbox(g.xf(bp), Vector3(4.6 if absf(side.x) < 0.5 else pw, 0.3, pw if absf(side.x) < 0.5 else 4.6), Color(0.35, 0.35, 0.36))
		add_deck(g.info, Transform3D(Basis(), Vector3(bp.x, 0, bp.z)), Vector2(2.3, pw * 0.5) if absf(side.x) < 0.5 else Vector2(pw * 0.5, 2.3), y0 + th, y0 + th, "terrace")
		# loot on each terrace
		var lp: Vector3 = c + (-side) * (s * 0.5 - 2.0) + Vector3(0, y0 + th, 0)
		_spot(g, lp, zid, nm, false)
		# junk on the ledges (cover)
		g.fam = String(pal[2])
		for i in (3 if k < 2 else 0):   # the top terrace keeps its lookout clear
			var jp: Vector3 = c + tang * g.rf(-s * 0.35, s * 0.35) - side * g.rf(s * 0.1, s * 0.3) + Vector3(0, y0 + th, 0)
			g.sbox(g.xf(jp + Vector3(0, 0.6, 0), g.rf(0, TAU), g.rf(-0.2, 0.2)), Vector3(g.rf(1.2, 2.2), 1.2, g.rf(1.0, 2.0)), col.darkened(0.2))
	# lookout on top: beacon mast, sandbags, the best loot
	var top_y := 3.0 * th
	g.fam = "steel"
	g.vbox(g.xf(c + Vector3(0, top_y + 5.0, 0)), Vector3(0.4, 10.0, 0.4), Color(0.3, 0.3, 0.3))
	g.gbox(g.xf(c + Vector3(0, top_y + 10.3, 0)), Vector3(0.7, 0.7, 0.7), Color(1.0, 0.55, 0.15))
	g.fam = "tarp"
	for i in 4:   # a horseshoe nest, open toward the last ramp (-z)
		var a := float(i) * TAU / 6.0 - PI / 6.0
		g.sbox(g.xf(c + Vector3(cos(a) * 4.0, top_y + 0.35, sin(a) * 4.0), -a), Vector3(0.7, 0.7, 2.0), Color(0.5, 0.46, 0.34))
	_spot(g, c + Vector3(1.5, top_y, -1.5), zid, nm, false)
	_spawn(g, c + Vector3(-2.0, top_y, 2.0), zid, nm)
	(g.info["patrol_points"] as Array).append({"pos": c + Vector3(0, 0, foot * 0.5 + 4.0), "zone": zid})
	_light(g, c + Vector3(0, top_y + 9.0, 0), Color(1.0, 0.6, 0.25), 2.0, 24.0, "HeapBeacon_" + nm.replace(" ", ""))
	g.mark_rect(c.x, c.z, foot * 0.5 - 4.0, foot * 0.5 - 4.0, WorldGen.SOLID)
	g.obstacle(c, 22.0)
	g.landmark(nm, c)
	var lv := _ensure(g)
	lv["summary"]["set_pieces"] += 1
	(lv["pieces"] as Array).append({"name": nm, "kind": "terraced_heap", "center": c, "size": foot})
	var ups: Array = []
	for k in 3:
		var side: Vector3 = ramp_sides[k]
		var tang := Vector3(-side.z, 0, side.x)
		var s: float = sizes[k]
		var off := s * 0.5 + 2.6
		var y0 := float(k) * th
		ups.append({"bottom": c + side * off + tang * 7.5 + Vector3(0, y0, 0),
			"top": c + side * off - tang * 7.6 + Vector3(0, y0 + th, 0),
			"land": c + side * (s * 0.5 - 2.5) - tang * 7.8 + Vector3(0, y0 + th, 0),
			"rc": c + side * off, "along": tang, "side": side})
	nav_structs.append({"kind": "heap", "rect": Rect2(c.x - foot * 0.5, c.z - foot * 0.5, foot, foot), "center": c, "th": th, "ups": ups, "sizes": sizes})


# =====================================================================
# Runtime: storeys above the player hide, AI finds the ramps
# =====================================================================
## Hide every storey above the player while they are inside a block.
static func update_levels(info: Dictionary, player_pos: Vector3) -> void:
	var want: Array = []
	if not hide_upper_storeys:
		# Every ceiling stays: with the camera held inside the storey (PilotCamera
		# sweeps against slabs) there is nothing to gain from hiding them, and a
		# hidden storey is a hole in the ceiling you can see the sky through.
		for n in _hidden:
			if is_instance_valid(n):
				(n as Node3D).visible = true
		_hidden = []
		return
	var lv: Variant = info.get("levels")
	if lv is Dictionary:
		for st in (lv as Dictionary).get("stacks", []):
			var c: Vector3 = st["center"]
			var sz: Vector2 = st["size"]
			var local := (player_pos - c).rotated(Vector3.UP, -float(st["rot"]))
			if absf(local.x) < sz.x * 0.5 and absf(local.z) < sz.y * 0.5 and player_pos.y > c.y - 1.0:
				for e in st["levels"]:
					if float(e["y"]) > player_pos.y + 1.2 and is_instance_valid(e["node"]):
						want.append(e["node"])
				break
	for n in _hidden:
		if is_instance_valid(n) and not want.has(n):
			(n as Node3D).visible = true
	for n in want:
		(n as Node3D).visible = false
	_hidden = want


## Next point to steer for on the way from `from` to `goal`, through the
## ramps of any multi-level structure involved. Cheap when none is.
static func waypoint(from: Vector3, goal: Vector3) -> Vector3:
	if nav_structs.is_empty():
		return goal
	var f2 := Vector2(from.x, from.z)
	var g2 := Vector2(goal.x, goal.z)
	for s in nav_structs:
		var r: Rect2 = s["rect"]
		var fin := r.has_point(f2)
		var gin := r.has_point(g2)
		if not fin and not gin:
			continue
		match String(s["kind"]):
			"hangar":
				var wp: Variant = _wp_hangar(s, from, goal, fin, gin)
				if wp != null:
					return wp
			"tower":
				var wp: Variant = _wp_tower(s, from, goal)
				if wp != null:
					return wp
			"overpass", "skybridge":
				var wp: Variant = _wp_deck(s, from, goal)
				if wp != null:
					return wp
			"heap":
				var wp: Variant = _wp_heap(s, from, goal)
				if wp != null:
					return wp
	return goal


static func _flat_d(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _on_deck(s: Dictionary, p: Vector3) -> bool:
	var ends: Array = s["ends"]
	var a: Vector3 = ends[0]
	var b: Vector3 = ends[1]
	var q := Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), Vector2(a.x, a.z), Vector2(b.x, b.z))
	return q.distance_to(Vector2(p.x, p.z)) < float(s.get("hw", 3.0))


## Follow the leg a -> b: once within r of the leg (flat), head for b;
## otherwise head for a first. No flip-flop half way along the leg.
static func _go(from: Vector3, a: Vector3, b: Vector3, r: float) -> Vector3:
	var f2 := Vector2(from.x, from.z)
	var q := Geometry2D.get_closest_point_to_segment(f2, Vector2(a.x, a.z), Vector2(b.x, b.z))
	return b if f2.distance_to(q) < r else a


static func _in_rect(r: Rect2, p: Vector3) -> bool:
	return r.has_point(Vector2(p.x, p.z))


static func _wp_hangar(s: Dictionary, from: Vector3, goal: Vector3, fin: bool, gin: bool) -> Variant:
	var fy: float = s["floor_y"]
	var below_f := from.y < fy * 0.5
	var below_g := goal.y < fy * 0.5
	var on_ramp := _in_rect(s["ramp_rect"], from)
	var want_down := below_g and gin
	if on_ramp:
		return s["bottom"] if want_down else s["top"]
	if below_f and fin:
		if want_down:
			return null
		return _go(from, s["bottom_out"], s["top"], 2.5)
	if want_down:
		return _go(from, s["top"], s["top_in"], 2.5)
	return null


static func _tower_level(s: Dictionary, p: Vector3) -> int:
	var l: Vector3 = (s["inv"] as Transform3D) * p
	var hh: Vector2 = s["half"]
	if absf(l.x) > hh.x + 0.5 or absf(l.z) > hh.y + 0.5:
		return -1
	return clampi(int(floorf((l.y + 0.5) / FH)), 0, int(s["floors"]))


static func _wp_tower(s: Dictionary, from: Vector3, goal: Vector3) -> Variant:
	var lf := _tower_level(s, from)
	var lg := _tower_level(s, goal)
	var ramps: Array = s["ramps"]
	var inv: Transform3D = s["inv"]
	# on a ramp? ride it to the end before turning toward anything
	var lp: Vector3 = inv * from
	for k in ramps.size():
		var rp: Dictionary = ramps[k]
		var l: Vector3 = inv * (rp["rect_c"] as Vector3)
		var hh: Vector2 = rp["half"]
		if absf(lp.x - l.x) <= hh.x and absf(lp.z - l.z) <= hh.y and lp.y > float(k) * FH + 0.3 and lp.y < float(k + 1) * FH - 0.05:
			return rp["top"] if lg > k else rp["bottom"]
	if lf == -1 and lg == -1:
		return null
	var target: Vector3 = goal
	if lf == -1:
		# outside -> in through the nearest door
		var best: Dictionary = (s["doors"] as Array)[0]
		for d in s["doors"]:
			if _flat_d(from, d["out"]) < _flat_d(from, best["out"]):
				best = d
		return _go(from, best["out"], best["in"], 2.2)
	elif lg == -1 or lg < lf:
		if lf == 0:
			var best: Dictionary = (s["doors"] as Array)[0]
			for d in s["doors"]:
				if _flat_d(goal, d["out"]) < _flat_d(goal, best["out"]):
					best = d
			target = _go(from, best["in"], best["out"], 2.2)
		else:
			var r: Dictionary = ramps[lf - 1]
			target = _go(from, r["top"], r["bottom"], 1.2)
			if target == r["bottom"]:
				return target   # boarding the ramp down
	elif lg > lf:
		var r2: Dictionary = ramps[lf]
		target = _go(from, r2["bottom"], r2["top"], 1.2)
		if target == r2["top"]:
			return target   # boarding the ramp up
	# the ramp well / ramps along the back wall: go round, never across
	var blk: Rect2 = _tower_block(s, lf).grow(1.1)
	var lt: Vector3 = inv * target
	var f2 := Vector2(lp.x, lp.z)
	var t2 := Vector2(lt.x, lt.z)
	if _seg_hits_rect(f2, t2, blk):
		# round the end you are nearest (or, standing in front, the target's end)
		var ref_x := lt.x if lp.z > blk.end.y - 0.3 else lp.x   # in front: round toward the target
		var side_x := blk.position.x - 1.0 if ref_x < blk.get_center().x else blk.end.x + 1.0
		var corner := Vector3(side_x, lp.y, blk.end.y + 0.6)
		if Vector2(corner.x - lp.x, corner.z - lp.z).length() > 0.8:
			return (inv.affine_inverse() * corner)
	if lf == lg and target == goal:
		return null
	return target


## The no-go block on storey lf (local frame): the well you came up
## through plus the ramp on to the next storey.
static func _tower_block(s: Dictionary, lf: int) -> Rect2:
	var x0: float = s["x0"]
	var zA: float = s["zA"]
	var zB: float = s["zB"]
	var st: float = STRIP
	if lf <= 0:
		return Rect2(x0, zA - st * 0.5, RAMP_LEN, st)
	if lf < int(s["floors"]):
		return Rect2(x0, zA - st * 0.5, RAMP_LEN, st * 2.0)
	var wz := zA if (lf - 1) % 2 == 0 else zB
	return Rect2(x0, wz - st * 0.5, RAMP_LEN, st)


static func _seg_hits_rect(a: Vector2, b: Vector2, r: Rect2) -> bool:
	if r.has_point(a) or r.has_point(b):
		return true
	var c := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		if Geometry2D.segment_intersects_segment(a, b, c[i], c[(i + 1) % 4]) != null:
			return true
	return false


static func _wp_deck(s: Dictionary, from: Vector3, goal: Vector3) -> Variant:
	var H: float = s["deck_y"]
	var up_f := from.y > H * 0.6
	var up_g := goal.y > H * 0.6 and _on_deck(s, goal)
	if up_f == up_g:
		return null
	var ends: Array = s["ends"]
	var i := 0 if _flat_d(from, ends[0]) < _flat_d(from, ends[1]) else 1
	if up_g:
		var deck_c: Vector3 = s["center"] + Vector3(0, H, 0)
		return deck_c if from.y > 0.8 else _go(from, ends[i], deck_c, 2.5)
	return ends[i] if from.y > 0.8 else goal


static func _wp_heap(s: Dictionary, from: Vector3, goal: Vector3) -> Variant:
	var th: float = s["th"]
	var ups: Array = s["ups"]
	var sizes: Array = s["sizes"]
	var c: Vector3 = s["center"]
	var lf := clampi(int(floorf((from.y + 0.3) / th)), 0, 3)
	var lg := clampi(int(floorf((goal.y + 0.3) / th)), 0, 3)
	if not _in_rect(s["rect"], goal):
		lg = 0
	# on a ramp: ride it to the end
	for k in ups.size():
		var u: Dictionary = ups[k]
		var rel: Vector3 = from - (u["rc"] as Vector3)
		var al: Vector3 = u["along"]
		var sd: Vector3 = u["side"]
		if absf(rel.dot(al)) < 5.6 and absf(rel.dot(sd)) < 2.2 and from.y > float(k) * th + 0.2 and from.y < float(k + 1) * th - 0.2:
			return u["top"] if lg > k else u["bottom"]
	if lf == lg:
		return null
	if lg > lf:
		if lf >= 1:
			var prev: Dictionary = ups[lf - 1]
			# off the ramp top: across the plate onto the terrace first
			var pt: Vector3 = prev["top"]
			var pl: Vector3 = prev["land"]
			var q := Geometry2D.get_closest_point_to_segment(Vector2(from.x, from.z), Vector2(pt.x, pt.z), Vector2(pl.x, pl.z))
			var depth: float = (from - c).dot(prev["side"] as Vector3)
			if q.distance_to(Vector2(from.x, from.z)) < 1.6 and depth > float(sizes[lf - 1]) * 0.5 - 1.2:
				return pl   # still on the plate / terrace lip
		var u2: Dictionary = ups[lf]
		var tgt := _go(from, u2["bottom"], u2["top"], 2.0)
		if lf >= 1 and tgt == u2["bottom"]:
			# round the next terrace's corner, not through it
			var hs: float = float(sizes[lf]) * 0.5 + 1.1
			var sq := Rect2(c.x - hs, c.z - hs, hs * 2.0, hs * 2.0)
			if _seg_hits_rect(Vector2(from.x, from.z), Vector2(tgt.x, tgt.z), sq):
				var corner: Vector3 = c + ((ups[lf - 1]["side"] as Vector3) + (u2["side"] as Vector3)) * (float(sizes[lf]) * 0.5 + 2.5)
				corner.y = from.y
				if _flat_d(from, corner) > 1.0:
					return corner
		return tgt
	var d: Dictionary = ups[lf - 1]
	var dn := _go(from, d["land"], d["top"], 1.6)
	return d["bottom"] if dn == d["top"] and _flat_d(from, d["top"]) < 1.2 else dn
