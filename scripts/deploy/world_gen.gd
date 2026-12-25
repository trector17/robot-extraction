class_name WorldGen
extends RefCounted
## Procedural deployment world (contract: docs/deployment-interfaces.md, WorldGen).
##
## Builds ground, perimeter, the Red Yard wall with gates, a road network,
## themed districts (town / containers / scrapheap / factory), enterable
## buildings, cover and visual clutter from primitives, and returns spots for
## the other systems (loot containers, crates, enemy spawns, patrols).
##
## Performance: static props are merged into one vertex-coloured mesh per
## 80 m chunk, and their collision boxes are attached as shape owners to one
## StaticBody3D per chunk (no CollisionShape3D nodes). Each building is a
## handful of nodes: root, shell mesh, body, roof node + roof mesh, sign.
##
## Map data comes from data/maps.json. If the map has no "districts" key yet,
## the built-in DEFAULT_MAP layout (480 x 480 m Rustfield) is used instead.

const DirtRoad := preload("res://scripts/deploy/dirt_road.gd")
const Roadside := preload("res://scripts/deploy/rustfield_roadside.gd")
const Ridges := preload("res://scripts/deploy/rustfield_ridges.gd")
const Streets := preload("res://scripts/deploy/rustfield_streets.gd")
const Workshops := preload("res://scripts/deploy/rustfield_workshops.gd")
const Freight := preload("res://scripts/deploy/rustfield_freight.gd")
const RustfieldPort := preload("res://scripts/deploy/rustfield_port.gd")
const CELL := 2.0          # placement grid resolution (m)
const CHUNK := 80.0        # mesh / body chunk size (m)
const SAFE_SPAWN_MARGIN := 7.0  # diagonal jitter (2.83 m) + squad ring (3.5 m) must not push spawns into the drop-zone safe area
const FREE := 0
const SOLID := 1
const ROAD := 2
const RESERVED := 3        # no solids (keep_clear, gates, door aprons)
const BRIDGE := 4          # bridge decks: walkable, but nothing is ever placed on them
const SLOPE := 5           # 12-18 relief: walkable sloped ground, no building pads (scripts/deploy/relief.gd)

const DEFAULT_MAP := {
	"half_size": 240,
	"spawn": [0, 215],
	"zones": {
		"outer": {"buildings": 30, "containers_outdoor": 60, "obstacles": 170},
		"red": {
			"buildings": 14, "containers_outdoor": 34, "obstacles": 90,
			"bounds": {"x": [-240, 240], "z": [-240, -90]},
			"gates": [[-150, -90], [0, -90], [150, -90]],
			"gate_width": 12,
			"crate_spawns": [[0, -212], [-160, -122], [160, -126], [70, -150]],
		},
	},
	"districts": [
		{"name": "Rust Town", "style": "town", "center": [-140, 115], "size": [150, 140]},
		{"name": "Container Port", "style": "containers", "center": [145, 120], "size": [140, 140]},
		{"name": "Scrap Hills", "style": "scrapheap", "center": [10, 10], "size": [150, 100]},
		{"name": "Old Foundry", "style": "factory", "center": [-150, -30], "size": [130, 90]},
		{"name": "Pike Street", "style": "town", "center": [155, -25], "size": [120, 90]},
		{"name": "Vault Works", "style": "factory", "center": [0, -168], "size": [150, 120]},
		{"name": "Redline Row", "style": "town", "center": [-165, -165], "size": [130, 130]},
		{"name": "Crusher Heap", "style": "scrapheap", "center": [166, -166], "size": [126, 126]},
	],
}


static func build(parent: Node3D, map_id: String, rng: RandomNumberGenerator, keep_clear: Array) -> Dictionary:
	var g := _Gen.new()
	live_info = g.run(parent, map_id, rng, keep_clear)
	return live_info


## The effective layout WorldGen uses for a map (maps.json merged over the
## built-in defaults). Tests and tools may read it (gates, red bounds...).
## Can a robot stand here? (inside the cliffs, not in water). See TerrainFeatures.
static func is_walkable(info: Dictionary, p: Vector3, margin: float = 2.0) -> bool:
	return TerrainFeatures.is_walkable(info, p, margin)


## 12-18 big maps: world_info of the last build, for runtime code that has
## no world_info at hand (dropped crates, pickups). See surface_at().
static var live_info: Dictionary = {}


## Terrain height at p (0 on flat maps and on all developed ground).
static func ground_height(info: Dictionary, p: Vector3) -> float:
	return TerrainRelief.height_at(info, p)


## Level-aware floor under p: p.y is a hint for which level (a hangar floor,
## an upper storey, a catwalk or the ground). Use it wherever something is
## put down: loot, enemies, pickups, crates. See LevelFeatures.surface_y.
static func surface_y(info: Dictionary, p: Vector3) -> float:
	return LevelFeatures.surface_y(info, p)


## surface_y() against the last built world.
static func surface_at(p: Vector3) -> float:
	return LevelFeatures.surface_y(live_info, p)


## Normal of the floor plane `reach` metres around p, on p's own level (see
## surface_y). A side with a drop or a step counts as level.
static func slope_normal(info: Dictionary, p: Vector3, reach: float = 0.8) -> Vector3:
	var y := surface_y(info, p)
	var rise := Vector2.ZERO
	for i in 2:
		var axis := Vector3.RIGHT if i == 0 else Vector3.BACK
		for s: float in [-1.0, 1.0]:
			var d := surface_y(info, Vector3(p.x, y, p.z) + axis * reach * s) - y
			if absf(d) < reach:
				rise[i] += d * s * 0.5
	return Vector3(-rise.x, reach, -rise.y).normalized()


static func config(map_id: String) -> Dictionary:
	var m: Dictionary = MapDB.get_map(map_id)
	var base: Dictionary = DEFAULT_MAP.duplicate(true)
	if m.has("districts"):
		for k in ["half_size", "spawn", "districts", "terrain"]:
			if m.has(k):
				base[k] = m[k]
		var mz: Dictionary = m.get("zones", {})
		var bz: Dictionary = base["zones"]
		for zid in mz:
			if not bz.has(zid):
				bz[zid] = {}
			var src: Dictionary = mz[zid]
			for k in src:
				(bz[zid] as Dictionary)[k] = src[k]
	base["extracts"] = MapDB.extracts(map_id)
	base["from_defaults"] = not m.has("districts")
	return base


# =====================================================================
# Geometry accumulator: non-indexed triangles with vertex colours.
# =====================================================================
class _Geo:
	extends RefCounted
	const FACES := [
		[Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)],
		[Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)],
		[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1)],
		[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
		[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
		[Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)],
	]
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	## Flat frame of boxes and cylinders for surface_family.gdshader: t = metres
	## along and across the face (along = the long side), e = half its size.
	## Shapes written straight into v/n/c have none (zeros, see _frame_gap).
	var t := PackedVector2Array()
	var e := PackedVector2Array()
	## Material family the next triangles go into (SurfaceMats.FAMILIES).
	## v/n/c/t/e always hold the current family; the others wait in _store.
	var fam := "concrete"
	var _store := {}

	## Switch the material family for the following shapes. Returns self.
	func use(f: String) -> _Geo:
		if f == fam:
			return self
		_store[fam] = [v, n, c, t, e]
		var p: Array = _store.get(f, [PackedVector3Array(), PackedVector3Array(), PackedColorArray(),
			PackedVector2Array(), PackedVector2Array()])
		_store.erase(f)
		v = p[0]
		n = p[1]
		c = p[2]
		t = p[3]
		e = p[4]
		fam = f
		return self

	## Zero frames for vertices that were added without one.
	func _frame_gap() -> void:
		if t.size() != v.size():
			t.resize(v.size())
			e.resize(v.size())

	func _frame(a: Vector2, b: Vector2, d: Vector2, half: Vector2) -> void:
		t.append(a); t.append(b); t.append(d)
		e.append(half); e.append(half); e.append(half)

	func _tri(a: Vector3, b: Vector3, d: Vector3, nn: Vector3, col: Color) -> void:
		v.append(a); v.append(b); v.append(d)
		n.append(nn); n.append(nn); n.append(nn)
		c.append(col); c.append(col); c.append(col)

	func box(xf: Transform3D, size: Vector3, col: Color, bottom: bool = false) -> void:
		_frame_gap()
		var h := size * 0.5
		for i in 6:
			if i == 3 and not bottom:
				continue
			var f: Array = FACES[i]
			var nv: Vector3 = f[0]
			var cn: Vector3 = nv * h
			var cu: Vector3 = (f[1] as Vector3) * h
			var cv: Vector3 = (f[2] as Vector3) * h
			var p0: Vector3 = xf * (cn - cu - cv)
			var p1: Vector3 = xf * (cn + cu - cv)
			var p2: Vector3 = xf * (cn + cu + cv)
			var p3: Vector3 = xf * (cn - cu + cv)
			var nn: Vector3 = (xf.basis * nv).normalized()
			var fc := col
			if i == 2:
				fc = col.lightened(0.04)
			elif i != 3:
				fc = col.darkened(0.03 * float(i % 2))
			_tri(p0, p2, p1, nn, fc)
			_tri(p0, p3, p2, nn, fc)
			var hu := absf((f[1] as Vector3).dot(h))
			var hv := absf((f[2] as Vector3).dot(h))
			var half := Vector2(maxf(hu, hv), minf(hu, hv))
			if hu >= hv:
				_frame(-half, half, Vector2(hu, -hv), half)
				_frame(-half, Vector2(-hu, hv), half, half)
			else:
				_frame(-half, half, Vector2(-hv, hu), half)
				_frame(-half, Vector2(hv, -hu), half, half)

	## Prism along local Y, centred on the origin.
	func cyl(xf: Transform3D, r_bot: float, r_top: float, hgt: float, col: Color, sides: int = 10, caps: bool = true) -> void:
		_frame_gap()
		# Along = the axis; across wraps round the barrel (never an edge there).
		var arc := TAU * maxf(r_bot, r_top) / float(sides)
		var side_half := Vector2(hgt * 0.5, 1000.0)
		var y0 := -hgt * 0.5
		var y1 := hgt * 0.5
		var slope := (r_bot - r_top) / maxf(hgt, 0.001)
		for i in sides:
			var a0 := TAU * float(i) / float(sides)
			var a1 := TAU * float(i + 1) / float(sides)
			var d0 := Vector3(cos(a0), 0, sin(a0))
			var d1 := Vector3(cos(a1), 0, sin(a1))
			var b0: Vector3 = xf * (d0 * r_bot + Vector3(0, y0, 0))
			var b1: Vector3 = xf * (d1 * r_bot + Vector3(0, y0, 0))
			var t0: Vector3 = xf * (d0 * r_top + Vector3(0, y1, 0))
			var t1: Vector3 = xf * (d1 * r_top + Vector3(0, y1, 0))
			var nm := (d0 + d1).normalized()
			var nn: Vector3 = (xf.basis * (nm + Vector3(0, slope, 0)).normalized()).normalized()
			var sc := col.darkened(0.06 * float(i % 2))
			_tri(b1, t1, t0, nn, sc)
			_tri(b1, t0, b0, nn, sc)
			var s0 := arc * float(i)
			var s1 := s0 + arc
			_frame(Vector2(y0, s1), Vector2(y1, s1), Vector2(y1, s0), side_half)
			_frame(Vector2(y0, s1), Vector2(y1, s0), Vector2(y0, s0), side_half)
			if caps and r_top > 0.001:
				var ctr: Vector3 = xf * Vector3(0, y1, 0)
				_tri(ctr, t0, t1, (xf.basis * Vector3.UP).normalized(), col.lightened(0.05))
				_frame(Vector2.ZERO, Vector2(d0.x, d0.z) * r_top, Vector2(d1.x, d1.z) * r_top, Vector2(1000, 1000))
			if caps and r_bot > 0.001:
				# bottom cap too, so tipped barrels, wheels and pipes aren't hollow
				var cb: Vector3 = xf * Vector3(0, y0, 0)
				_tri(cb, b1, b0, (xf.basis * Vector3.DOWN).normalized(), col.darkened(0.08))
				_frame(Vector2.ZERO, Vector2(d1.x, d1.z) * r_bot, Vector2(d0.x, d0.z) * r_bot, Vector2(1000, 1000))

	## Flat up-facing quad, x0 < x1, z0 < z1.
	func quad(x0: float, z0: float, x1: float, z1: float, y: float, col: Color) -> void:
		var a := Vector3(x0, y, z1)
		var b := Vector3(x0, y, z0)
		var d := Vector3(x1, y, z0)
		var e := Vector3(x1, y, z1)
		_tri(a, b, d, Vector3.UP, col)
		_tri(a, d, e, Vector3.UP, col)

	## Flat up-facing disc.
	func disc(center: Vector3, r: float, col: Color, sides: int = 24) -> void:
		for i in sides:
			var a0 := TAU * float(i) / float(sides)
			var a1 := TAU * float(i + 1) / float(sides)
			_tri(center, center + Vector3(cos(a0), 0, sin(a0)) * r, center + Vector3(cos(a1), 0, sin(a1)) * r, Vector3.UP, col)

	## Builds the mesh. `mat` is either one Material for everything, or a
	## Callable(family: String) -> Material: families sharing a material are
	## merged into one surface, so low quality still costs one draw call.
	func to_mesh(mat: Variant) -> ArrayMesh:
		_store[fam] = [v, n, c, t, e]
		var groups := {}   # Material -> [v, n, c, t, e]
		var order: Array = []
		var fams := _store.keys()
		fams.sort()
		for f in fams:
			var p: Array = _store[f]
			if (p[0] as PackedVector3Array).is_empty():
				continue
			var m: Material = mat.call(f) if mat is Callable else mat
			if not groups.has(m):
				groups[m] = [PackedVector3Array(), PackedVector3Array(), PackedColorArray(),
					PackedVector2Array(), PackedVector2Array()]
				order.append(m)
			var gg: Array = groups[m]
			var gv: PackedVector3Array = gg[0]
			var gn: PackedVector3Array = gg[1]
			var gc: PackedColorArray = gg[2]
			gv.append_array(p[0])
			gn.append_array(p[1])
			gc.append_array(p[2])
			var gt: PackedVector2Array = gg[3]
			var ge: PackedVector2Array = gg[4]
			gt.append_array(p[3])
			ge.append_array(p[4])
			gt.resize(gv.size())
			ge.resize(gv.size())
			groups[m] = [gv, gn, gc, gt, ge]
		_store.erase(fam)
		if order.is_empty():
			return null
		var am := ArrayMesh.new()
		for m in order:
			var gg: Array = groups[m]
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = gg[0]
			arr[Mesh.ARRAY_NORMAL] = gg[1]
			arr[Mesh.ARRAY_COLOR] = gg[2]
			if m is ShaderMaterial:
				arr[Mesh.ARRAY_TEX_UV] = gg[3]
				arr[Mesh.ARRAY_TEX_UV2] = gg[4]
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			am.surface_set_material(am.get_surface_count() - 1, m)
		return am

	func commit(parent: Node, mat: Variant, node_name: String) -> MeshInstance3D:
		var am := to_mesh(mat)
		if am == null:
			return null
		var mi := MeshInstance3D.new()
		mi.name = node_name
		mi.mesh = am
		if not (mat is Callable):
			mi.material_override = mat
		parent.add_child(mi)
		return mi


# =====================================================================
# Generator
# =====================================================================
class _Gen:
	extends RefCounted

	const RUST: Array[Color] = [Color(0.48, 0.28, 0.16), Color(0.38, 0.33, 0.28), Color(0.55, 0.42, 0.28),
		Color(0.3, 0.31, 0.33), Color(0.42, 0.22, 0.14), Color(0.5, 0.48, 0.42), Color(0.26, 0.22, 0.2)]
	const CONTAINER_COLS: Array[Color] = [Color(0.62, 0.2, 0.14), Color(0.18, 0.34, 0.52), Color(0.22, 0.44, 0.26),
		Color(0.7, 0.48, 0.12), Color(0.45, 0.46, 0.47), Color(0.12, 0.45, 0.45), Color(0.5, 0.18, 0.35)]
	const CAR_COLS: Array[Color] = [Color(0.55, 0.15, 0.12), Color(0.2, 0.3, 0.45), Color(0.6, 0.55, 0.42),
		Color(0.25, 0.35, 0.25), Color(0.45, 0.45, 0.48), Color(0.62, 0.45, 0.15)]
	const HOUSE_COLS: Array[Color] = [Color(0.64, 0.56, 0.44), Color(0.5, 0.6, 0.56), Color(0.68, 0.5, 0.42),
		Color(0.56, 0.53, 0.62), Color(0.62, 0.62, 0.5), Color(0.72, 0.66, 0.56)]
	const SHOP_COLS: Array[Color] = [Color(0.56, 0.29, 0.22), Color(0.7, 0.63, 0.5), Color(0.34, 0.45, 0.52), Color(0.46, 0.36, 0.5)]
	const SHED_COLS: Array[Color] = [Color(0.46, 0.49, 0.47), Color(0.36, 0.43, 0.36), Color(0.32, 0.38, 0.5), Color(0.52, 0.43, 0.32)]
	const SHOP_NAMES := ["BOLT BARN", "SCRAP 4 CASH", "VOLT & SONS", "GEARHOUSE", "OIL & AMMO", "COG MART",
		"RIVET RADIO", "SPARK PLUGZ", "SERVO SUPPLY", "THE FUSE BOX", "PISTON PAWN", "CHROME DINER",
		"WIRE WORKS", "AXLE ANNIE'S", "TORQUE SHOP", "NUTS & BOLTS"]
	const STYLE_GROUND := {
		"town": Color(0.34, 0.33, 0.32), "containers": Color(0.47, 0.46, 0.43),
		"scrapheap": Color(0.41, 0.28, 0.18), "factory": Color(0.29, 0.29, 0.3),
	}
	const OPEN_GROUND := Color(0.42, 0.36, 0.26)
	const GROUND_FAMILY := {"town": "pavement", "containers": "concrete", "scrapheap": "dirt", "factory": "concrete"}
	const RED_TINT := Color(0.36, 0.12, 0.09)

	var root: Node3D
	var rng: RandomNumberGenerator
	var cfg: Dictionary
	var map_id: String
	var half: float
	var nc: int
	var grid := PackedByteArray()
	var keep: Array = []
	var spawn := Vector3.ZERO
	var red_rect := Rect2()
	var wall_z := 0.0
	var gates: Array = []
	var gate_w := 10.0
	var districts: Array = []
	var chunks := {}
	var glow := {}
	var glow_mats := {}
	var shape_cache := {}
	var mat_vc: StandardMaterial3D
	var fam := "concrete"   # material family for sbox/vbox/vcyl/geo() (SurfaceMats.FAMILIES)
	var road_geo := _Geo.new()
	var world_props := WorldProps.new()   # car wrecks, tyres and drums
	var shipping := ShippingContainers.new()   # the ten-livery boxes, batched in _finish
	var road_count := 0
	var dirt_runs: Array = []    # dirt tracks and hard-surfaced roads, for DirtRoad
	var paved_runs: Array = []
	var apron_heights := PackedFloat32Array()
	var street_edges: Array = []
	var street_lamps := PackedVector3Array()
	var building_index := 0
	var drng := RandomNumberGenerator.new()   # visual-only detail; never the layout rng
	var shop_name_i := 0
	var terrain: Dictionary = {}
	var dwarp: FastNoiseLite = null
	var bground: Dictionary = {}   # biomes: ground colour / family lookup (Biome.ground_palette), {} on surface maps
	var info := {
		"buildings": [], "container_spots": [], "crate_spots": [], "spawn_spots": [],
		"patrol_points": [], "landmarks": [], "roads": [], "obstacles": [],
	}

	# ------------------------------------------------------------ helpers
	func rf(a: float, b: float) -> float:
		return rng.randf_range(a, b)

	func ri(a: int, b: int) -> int:
		return rng.randi_range(a, b)

	func chance(p: float) -> bool:
		return rng.randf() < p

	func pick(arr: Array) -> Variant:
		return arr[rng.randi() % arr.size()]

	func pickw(weights: Dictionary) -> String:
		var total := 0.0
		for k in weights:
			total += float(weights[k])
		var r := rng.randf() * total
		for k in weights:
			r -= float(weights[k])
			if r <= 0.0:
				return String(k)
		return String(weights.keys()[0])

	func xf(pos: Vector3, rot_y: float = 0.0, tilt_x: float = 0.0, tilt_z: float = 0.0) -> Transform3D:
		return Transform3D(Basis.from_euler(Vector3(tilt_x, rot_y, tilt_z)), pos)

	const CRATE_WALL_MARGIN := 6.0   # m: locked crates sit at least this far inside the Red Yard

	func zone_at(p: Vector3) -> String:
		return "red" if red_rect.has_point(Vector2(p.x, p.z)) else "outer"

	func district_at(p: Vector3) -> Dictionary:
		if dwarp != null:
			# freeform maps: warp the lookup so district edges are organic
			p = p + Vector3(dwarp.get_noise_2d(p.x, p.z), 0, dwarp.get_noise_2d(p.x + 731.0, p.z - 412.0)) * 14.0
		for d in districts:
			if (d["rect"] as Rect2).has_point(Vector2(p.x, p.z)):
				return d
		return {}

	## Surface family of the ground at a point (district floors; open land is earth).
	func ground_family(x: float, z: float) -> String:
		var d := district_at(Vector3(x, 0, z))
		if not bground.is_empty():
			return String((bground["fams"] as Dictionary).get(String(d["style"]) if not d.is_empty() else "open", bground["fams"]["open"]))
		return "sand" if d.is_empty() else String(GROUND_FAMILY.get(d["style"], "dirt"))

	func paved_at(x: float, z: float) -> bool:
		return ground_family(x, z) in ["concrete", "pavement", "asphalt"]

	func tint(c: Color, zone: String) -> Color:
		return c.lerp(RED_TINT, 0.28).darkened(0.08) if zone == "red" else c

	func jit(c: Color, amt: float = 0.06) -> Color:
		var k := rf(1.0 - amt, 1.0 + amt)
		return Color(clampf(c.r * k, 0, 1), clampf(c.g * k, 0, 1), clampf(c.b * k, 0, 1))

	# --------------------------------------------------------------- grid
	func ci(x: float) -> int:
		return clampi(int(floor((x + half) / CELL)), 0, nc - 1)

	func cell(x: float, z: float) -> int:
		return grid[ci(z) * nc + ci(x)]

	func rect_ok(cx: float, cz: float, hx: float, hz: float, allow_road: bool = false) -> bool:
		if cx - hx < -half + 4.0 or cx + hx > half - 4.0 or cz - hz < -half + 4.0 or cz + hz > half - 4.0:
			return false
		for iz in range(ci(cz - hz), ci(cz + hz) + 1):
			var row := iz * nc
			for ix in range(ci(cx - hx), ci(cx + hx) + 1):
				var g: int = grid[row + ix]
				if g != FREE and not (allow_road and g == ROAD):
					return false
		return true

	func mark_rect(cx: float, cz: float, hx: float, hz: float, val: int, only_free: bool = false) -> void:
		for iz in range(ci(cz - hz), ci(cz + hz) + 1):
			var row := iz * nc
			for ix in range(ci(cx - hx), ci(cx + hx) + 1):
				if only_free and grid[row + ix] != FREE:
					continue
				grid[row + ix] = val

	func mark_circle(p: Vector3, r: float, val: int, only_free: bool = false) -> void:
		for iz in range(ci(p.z - r), ci(p.z + r) + 1):
			var row := iz * nc
			for ix in range(ci(p.x - r), ci(p.x + r) + 1):
				var cxp := -half + (float(ix) + 0.5) * CELL
				var czp := -half + (float(iz) + 0.5) * CELL
				if Vector2(cxp - p.x, czp - p.z).length() > r:
					continue
				if only_free and grid[row + ix] != FREE:
					continue
				grid[row + ix] = val

	func area_open(p: Vector3, r: float) -> bool:
		## true when no SOLID (or bridge deck) cell within r (roads / reserved are fine)
		for iz in range(ci(p.z - r), ci(p.z + r) + 1):
			var row := iz * nc
			for ix in range(ci(p.x - r), ci(p.x + r) + 1):
				if grid[row + ix] == SOLID or grid[row + ix] == BRIDGE:
					return false
		return absf(p.x) < half - 5.0 and absf(p.z) < half - 5.0

	func in_keep(p: Vector3, extra: float = 0.0) -> bool:
		for k in keep:
			if Vector2(p.x - (k["pos"] as Vector3).x, p.z - (k["pos"] as Vector3).z).length() < float(k["radius"]) + extra:
				return true
		return false

	# ----------------------------------------------------- chunks / bodies
	func chunk(p: Vector3) -> Dictionary:
		var k := Vector2i(clampi(int(floor((p.x + half) / CHUNK)), 0, 99), clampi(int(floor((p.z + half) / CHUNK)), 0, 99))
		if not chunks.has(k):
			var body := StaticBody3D.new()
			body.name = "Static_%d_%d" % [k.x, k.y]
			body.collision_layer = 1
			body.collision_mask = 0
			chunks[k] = {"geo": _Geo.new(), "body": body}
		return chunks[k]

	func mat_w(f: String) -> Material:
		return SurfaceMats.family(f, false)

	func mat_l(f: String) -> Material:
		return SurfaceMats.family(f, true)

	func geo(p: Vector3) -> _Geo:
		return (chunk(p)["geo"] as _Geo).use(fam)

	func box_shape(size: Vector3) -> BoxShape3D:
		var key := "b%.2f_%.2f_%.2f" % [size.x, size.y, size.z]
		if not shape_cache.has(key):
			var s := BoxShape3D.new()
			s.size = size
			shape_cache[key] = s
		return shape_cache[key]

	func cyl_shape(r: float, h: float) -> CylinderShape3D:
		var key := "c%.2f_%.2f" % [r, h]
		if not shape_cache.has(key):
			var s := CylinderShape3D.new()
			s.radius = r
			s.height = h
			shape_cache[key] = s
		return shape_cache[key]

	func add_shape(body: CollisionObject3D, shape: Shape3D, t: Transform3D) -> void:
		var o := body.create_shape_owner(body)
		body.shape_owner_add_shape(o, shape)
		body.shape_owner_set_transform(o, t)

	func col_box(t: Transform3D, size: Vector3) -> void:
		add_shape(chunk(t.origin)["body"], box_shape(size), t)

	func col_cyl(t: Transform3D, r: float, h: float) -> void:
		add_shape(chunk(t.origin)["body"], cyl_shape(r, h), t)

	## Visual + collision box in the chunk at t.origin.
	func sbox(t: Transform3D, size: Vector3, col: Color, collide: bool = true) -> void:
		geo(t.origin).box(t, size, col)
		if collide:
			col_box(t, size)

	func vbox(t: Transform3D, size: Vector3, col: Color) -> void:
		geo(t.origin).box(t, size, col)

	func vcyl(t: Transform3D, rb: float, rt: float, h: float, col: Color, sides: int = 10) -> void:
		geo(t.origin).cyl(t, rb, rt, h, col, sides)

	func glow_geo(col: Color) -> _Geo:
		var key := col.to_html(false)
		if not glow.has(key):
			glow[key] = _Geo.new()
			glow_mats[key] = RobotBuilder.make_mat(col, true, 2.5)
		return glow[key]

	func gbox(t: Transform3D, size: Vector3, col: Color) -> void:
		glow_geo(col).box(t, size, col)

	## Terrain height (12-18 relief; 0 on flat maps and developed ground).
	func ground_y(p: Vector3) -> float:
		return TerrainRelief.height_at(info, p)

	## Map area relative to the old 480 m maps (spot budgets scale with it).
	func _area_k() -> float:
		return maxf(1.0, pow(half / 240.0, 2.0))

	## Slope of the land itself (ridges on it do not count).
	func _slope_deg(p: Vector3) -> float:
		if not info.has("relief"):
			return 0.0
		var rel: Dictionary = info["relief"]
		var dx := TerrainRelief.base_height(rel, p + Vector3(1.5, 0, 0)) - TerrainRelief.base_height(rel, p - Vector3(1.5, 0, 0))
		var dz := TerrainRelief.base_height(rel, p + Vector3(0, 0, 1.5)) - TerrainRelief.base_height(rel, p - Vector3(0, 0, 1.5))
		return rad_to_deg(atan(Vector2(dx, dz).length() / 3.0))

	func landmark(lname: String, p: Vector3) -> void:
		(info["landmarks"] as Array).append({"name": lname, "pos": Vector3(p.x, 0, p.z), "zone": zone_at(p)})

	func obstacle(p: Vector3, r: float) -> void:
		(info["obstacles"] as Array).append({"pos": Vector3(p.x, 0, p.z), "radius": r})

	# ================================================================= run
	func run(parent: Node3D, mid: String, r: RandomNumberGenerator, keep_clear: Array) -> Dictionary:
		drng.seed = 9137
		var t0 := Time.get_ticks_msec()
		rng = r
		map_id = mid
		cfg = WorldGen.config(map_id)
		half = float(cfg.get("half_size", 240))
		nc = int(ceil(half * 2.0 / CELL))
		grid.resize(nc * nc)
		grid.fill(FREE)
		var sp: Array = cfg.get("spawn", [0, half - 25])
		spawn = Vector3(float(sp[0]), 0, float(sp[1]))
		var zones: Dictionary = cfg.get("zones", {})
		var red: Dictionary = zones.get("red", {})
		var b: Dictionary = red.get("bounds", {"x": [-half, half], "z": [-half, -half / 3.0]})
		var bx: Array = b["x"]
		var bzz: Array = b["z"]
		red_rect = Rect2(float(bx[0]), float(bzz[0]), float(bx[1]) - float(bx[0]), float(bzz[1]) - float(bzz[0]))
		wall_z = float(bzz[1])
		gate_w = float(red.get("gate_width", 10))
		for g in red.get("gates", []):
			gates.append(Vector3(float(g[0]), 0, float(g[1])))
		for k in keep_clear:
			var kp: Variant = k.get("pos", Vector3.ZERO)
			var pv: Vector3 = kp if kp is Vector3 else Vector3(float(kp[0]), 0, float(kp[1]))
			keep.append({"pos": pv, "radius": float(k.get("radius", 6.0))})
		for d in cfg.get("districts", []):
			districts.append(_norm_district(d))

		mat_vc = SurfaceMats.world_vc()
		bground = Biome.ground_palette(map_id)
		terrain = cfg.get("terrain", {})
		if not terrain.is_empty():
			dwarp = FastNoiseLite.new()
			dwarp.seed = rng.randi()
			dwarp.frequency = 0.02

		root = Node3D.new()
		root.name = "WorldGen"
		parent.add_child(root)

		_reserve()
		TerrainFeatures.build_outline(self, terrain)
		_red_wall()
		_roads()
		TerrainFeatures.build_water(self, terrain)
		TerrainFeatures.build_set_pieces(self, terrain)
		# biomes with relief claim their cavern walls, ledges, craters and hulls first,
		# so the rolling ground leaves them flat (they are built on y = 0)
		var biome_first: bool = TerrainRelief.enabled(terrain) and not Biome.is_surface(map_id)
		if biome_first:
			Biome.build_pre(self)
		if TerrainRelief.enabled(terrain):
			# 12-18 big maps: real elevation, then the below-ground levels that
			# cut holes in it (scripts/deploy/relief.gd, level_features.gd)
			TerrainRelief.build(self, terrain)
			LevelFeatures.build_below(self, cfg)
		else:
			TerrainFeatures.build_hills(self, terrain)
		if not biome_first:
			Biome.build_pre(self)   # biomes: cavern walls, ledges, craters, hulls... (no-op on surface maps)
		_ground()
		LevelFeatures.build_above(self, cfg)   # multi-storey blocks, catwalks, climbable set pieces
		_perimeter()
		_district_props(true)
		_buildings()
		_district_props(false)
		_wasteland()
		_cover()
		_crate_spots()
		_outdoor_spots()
		_clutter()
		_spawn_spots()
		_patrol_points()
		_drop_void_spots()
		if info.has("relief"):
			info["relief"].erase("rolling")
		if Biome.is_surface(map_id):   # biomes: no grass in a cave or on the Moon
			var first_patch := root.get_child_count()
			preload("res://scripts/visual/yard_grass.gd").scatter(root, half, cell, spawn, paved_at)
			preload("res://scripts/visual/ground_scatter.gd").scatter(root, half, cell, spawn)
			if map_id == "rustfield":
				# These patches predate the live service-bay placement.
				for index in range(first_patch, root.get_child_count()):
					root.get_child(index).set_meta("yard_scatter", true)
		Biome.build_post(self)   # biomes: cave roof, lights, landers... (no-op on surface maps)
		_finish()
		info["build_ms"] = Time.get_ticks_msec() - t0
		return info

	## A building or zone spot right on the irregular cliff edge can land in the
	## void; ground-level spots there are unreachable, so drop them.
	func _drop_void_spots() -> void:
		for key in ["spawn_spots", "container_spots", "patrol_points"]:
			var keep_spots: Array = []
			for sp in info[key]:
				if bool(sp.get("level", false)) or TerrainFeatures.is_walkable(info, sp["pos"], 0.0):
					keep_spots.append(sp)
			info[key] = keep_spots

	func _norm_district(d: Dictionary) -> Dictionary:
		var r := Rect2()
		if d.has("x") and d.has("z"):
			var ax: Array = d["x"]
			var az: Array = d["z"]
			r = Rect2(float(ax[0]), float(az[0]), float(ax[1]) - float(ax[0]), float(az[1]) - float(az[0]))
		elif d.has("bounds"):
			var bb: Dictionary = d["bounds"]
			var ax: Array = bb["x"]
			var az: Array = bb["z"]
			r = Rect2(float(ax[0]), float(az[0]), float(ax[1]) - float(ax[0]), float(az[1]) - float(az[0]))
		else:
			var c: Array = d.get("center", d.get("pos", [0, 0]))
			var sz := Vector2(60, 60)
			if d.has("size"):
				var s: Variant = d["size"]
				if s is Array:
					sz = Vector2(float(s[0]), float(s[1] if (s as Array).size() > 1 else s[0]))
				else:
					sz = Vector2.ONE * float(s)
			elif d.has("radius"):
				sz = Vector2.ONE * float(d["radius"]) * 2.0
			r = Rect2(float(c[0]) - sz.x * 0.5, float(c[1]) - sz.y * 0.5, sz.x, sz.y)
		var ctr := Vector3(r.get_center().x, 0, r.get_center().y)
		return {
			"name": String(d.get("name", d.get("id", "District"))),
			"style": String(d.get("style", "scrapheap")),
			"zone": String(d.get("zone", zone_at(ctr))),
			"rect": r, "center": ctr, "xs": [], "zs": [],
		}

	# ------------------------------------------------------------ reserve
	func _reserve() -> void:
		mark_circle(spawn, 16.0, RESERVED)
		for g in gates:
			mark_rect(g.x, g.z, gate_w * 0.5 + 3.0, 16.0, RESERVED)
		for k in keep:
			mark_circle(k["pos"], float(k["radius"]) + 1.0, RESERVED)
		var zones: Dictionary = cfg.get("zones", {})
		for c in (zones.get("red", {}) as Dictionary).get("crate_spawns", []):
			mark_circle(Vector3(float(c[0]), 0, float(c[1])), 3.0, RESERVED)

	# ----------------------------------------------------------- red wall
	func _red_wall() -> void:
		var gl: Array = gates.duplicate()
		gl.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x < b.x)
		var x0 := red_rect.position.x
		var x1 := red_rect.end.x
		var cur := x0
		var spans: Array = []
		for g in gl:
			spans.append(Vector2(cur, g.x - gate_w * 0.5))
			cur = g.x + gate_w * 0.5
		spans.append(Vector2(cur, x1))
		var wall_c := Color(0.36, 0.3, 0.29)
		var h := 6.5
		fam = "concrete"
		for s in spans:
			var L: float = s.y - s.x
			if L <= 0.1:
				continue
			# split long spans so pieces land in their own chunks
			var nseg := int(ceil(L / 40.0))
			for i in nseg:
				var a: float = s.x + L * float(i) / float(nseg)
				var bb: float = s.x + L * float(i + 1) / float(nseg)
				var cx := (a + bb) * 0.5
				var len := bb - a
				fam = "concrete"
				sbox(xf(Vector3(cx, h * 0.5, wall_z)), Vector3(len, h, 1.2), wall_c)
				fam = "paint"
				vbox(xf(Vector3(cx, 4.6, wall_z + 0.62)), Vector3(len, 0.7, 0.06), Color(0.75, 0.14, 0.1))
				vbox(xf(Vector3(cx, 4.6, wall_z - 0.62)), Vector3(len, 0.7, 0.06), Color(0.75, 0.14, 0.1))
				fam = "steel"
				vbox(xf(Vector3(cx, h + 0.25, wall_z)), Vector3(len, 0.5, 0.4), Color(0.18, 0.17, 0.17))
			mark_rect((s.x + s.y) * 0.5, wall_z, L * 0.5, 1.5, SOLID, true)
			# buttresses + red lamps every ~24 m
			var nb := int(L / 24.0)
			for i in range(1, nb + 1):
				var bxp: float = s.x + L * float(i) / float(nb + 1)
				fam = "concrete"
				sbox(xf(Vector3(bxp, h * 0.5 + 0.3, wall_z)), Vector3(1.4, h + 0.6, 2.0), wall_c.darkened(0.15))
				gbox(xf(Vector3(bxp, h + 0.9, wall_z)), Vector3(0.5, 0.35, 0.5), Color(1.0, 0.15, 0.08))
		var idx := 0
		for g in gl:
			idx += 1
			var gx: float = g.x
			var pc := Color(0.25, 0.23, 0.24)
			for sgn in [-1.0, 1.0]:
				var px: float = gx + sgn * (gate_w * 0.5 + 0.9)
				fam = "steel"
				sbox(xf(Vector3(px, 4.75, wall_z)), Vector3(1.8, 9.5, 2.4), pc)
				fam = "paint"
				for k in 5:
					vbox(xf(Vector3(px, 0.9 + k * 1.8, wall_z + 1.22)), Vector3(1.82, 0.9, 0.04), Color(0.9, 0.75, 0.1) if k % 2 == 0 else Color(0.08, 0.08, 0.08))
				gbox(xf(Vector3(px, 9.8, wall_z)), Vector3(0.8, 0.5, 0.8), Color(1.0, 0.1, 0.05))
				gbox(xf(Vector3(px, 6.0, wall_z + 1.25)), Vector3(0.5, 0.5, 0.1), Color(1.0, 0.1, 0.05))
			fam = "paint"
			vbox(xf(Vector3(gx, 9.0, wall_z)), Vector3(gate_w + 3.6, 1.2, 1.6), Color(0.6, 0.12, 0.1))
			# scanner bar under the beam
			gbox(xf(Vector3(gx, 8.3, wall_z)), Vector3(gate_w, 0.12, 0.12), Color(1.0, 0.25, 0.15))
			# hazard stripes on the ground through the gap
			for k in int(gate_w / 1.5):
				var sx := gx - gate_w * 0.5 + 0.75 + k * 1.5
				road_geo.use("paint").box(xf(Vector3(sx, 0.07, wall_z), 0.0), Vector3(0.75, 0.04, 2.6), Color(0.85, 0.7, 0.1) if k % 2 == 0 else Color(0.1, 0.1, 0.1))
			# Beam lettering: only the span between the pillars shows (the
			# pillars stand 0.4 m proud of the beam), so fit to gate_w.
			var beam := Transform3D(Basis(), Vector3(gx, 9.0, wall_z))
			SignKit.on_board(root, beam, Vector2(gate_w, 1.2), 1.6, "RED YARD - PVP ZONE",
				{"name": "GateSign%d" % idx, "font_size": 92, "pixel": 0.0125, "outline": 14,
				"color": Color(1.0, 0.3, 0.22), "outline_color": Color(0.05, 0.0, 0.0)})
			SignKit.on_board(root, beam * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO), Vector2(gate_w, 1.2), 1.6,
				"NO EXIT" if bool(MapDB.zone(map_id, "red").get("one_way", true)) else "OUTER YARD EXIT",
				{"name": "GateSignN%d" % idx, "font_size": 64, "pixel": 0.0125, "outline": 12,
				"color": Color(0.95, 0.85, 0.6)})
			var om := OmniLight3D.new()
			om.name = "GateLight%d" % idx
			om.light_color = Color(1.0, 0.18, 0.1)
			om.light_energy = 2.2
			om.omni_range = 16.0
			om.position = Vector3(gx, 7.0, wall_z + 3.0)
			root.add_child(om)
			var gnames: Array = ["West", "Centre", "East"]
			var gname: String = "Red Gate " + (String(gnames[idx - 1]) if gl.size() == 3 else str(idx))
			landmark(gname, Vector3(gx, 0, wall_z))

	# --------------------------------------------------------------- roads
	func _add_road(a: Vector3, b: Vector3, w: float, kind: String) -> void:
		a.y = 0
		b.y = 0
		(info["roads"] as Array).append({"from": a, "to": b, "width": w})
		var col := Color(0.19, 0.19, 0.2)
		if kind == "dirt":
			col = Color(0.33, 0.26, 0.19)
		elif kind == "street":
			col = Color(0.23, 0.23, 0.24)
		if zone_at((a + b) * 0.5) == "red":
			col = col.lerp(RED_TINT, 0.15)
		var d := b - a
		var L := d.length()
		var y := 0.02 + float(road_count % 6) * 0.004
		if map_id == "rustfield":
			# Match info.roads even when a short stub has no road mesh.
			apron_heights.append(y + 0.025 if L >= 0.5 else 0.0)
		if L < 0.5:
			return
		var ang := atan2(-d.z, d.x)
		road_count += 1
		if map_id == "rustfield" and (kind == "street" or (kind == "asphalt" and Streets.industrial(districts, a, b))):
			street_edges.append({"a": a, "b": b, "half": w * 0.5, "top": y + 0.025, "winding": kind != "street"})
		var mid := (a + b) * 0.5
		if kind == "dirt":
			dirt_runs.append({"from": a, "to": b, "width": w, "col": col.lightened(0.06)})   # built in _finish (DirtRoad)
		else:
			road_geo.use("asphalt")
			paved_runs.append({"from": a, "to": b, "width": w})
			if kind == "street":
				road_geo.box(xf(Vector3(mid.x, y, mid.z), ang), Vector3(L + w, 0.05, w), col)
			else:
				# Round ends, so the pieces of a bend join in a curve.
				road_geo.box(xf(Vector3(mid.x, y, mid.z), ang), Vector3(L, 0.05, w), col)
				for e in [a, b]:
					road_geo.cyl(xf(Vector3(e.x, y - 0.0005, e.z)), w * 0.5, w * 0.5, 0.05, col, 24, false)
					road_geo.disc(Vector3(e.x, y + 0.0245, e.z), w * 0.5, col.lightened(0.04), 24)   # as the top of a box
		# kerb lines
		var perp := Vector3(-d.z, 0, d.x).normalized()
		if kind != "dirt":
			var paint := Color(0.55, 0.53, 0.48)
			if map_id == "rustfield" and preload("res://scripts/deploy/rustfield_spoil.gd")._in_yard(self, mid, 2.0):
				paint = paint.lerp(Color(0.345, 0.281, 0.213), 0.55 + 0.18 * sin(mid.x + mid.z))
			for s in [-1.0, 1.0]:
				var e: Vector3 = mid + perp * s * (w * 0.5 - 0.35)
				road_geo.box(xf(Vector3(e.x, y + 0.03, e.z), ang), Vector3(L, 0.02, 0.18), paint)
			if kind == "asphalt":
				var nd := int(L / 7.0)
				for i in nd:
					var p := a + d * ((float(i) + 0.5) / float(nd))
					road_geo.box(xf(Vector3(p.x, y + 0.03, p.z), ang), Vector3(2.6, 0.02, 0.25), Color(0.8, 0.66, 0.15))
		# mark grid
		var r := w * 0.5 + 1.0
		var x0 := ci(minf(a.x, b.x) - r)
		var x1 := ci(maxf(a.x, b.x) + r)
		var z0 := ci(minf(a.z, b.z) - r)
		var z1 := ci(maxf(a.z, b.z) + r)
		var a2 := Vector2(a.x, a.z)
		var b2 := Vector2(b.x, b.z)
		for iz in range(z0, z1 + 1):
			for ix in range(x0, x1 + 1):
				var c2 := Vector2(-half + (ix + 0.5) * CELL, -half + (iz + 0.5) * CELL)
				var q := Geometry2D.get_closest_point_to_segment(c2, a2, b2)
				if c2.distance_to(q) <= r and grid[iz * nc + ix] == FREE:
					grid[iz * nc + ix] = ROAD

	func _mst(pts: Array) -> Array:
		var edges: Array = []
		if pts.size() < 2:
			return edges
		var inside := [0]
		var rest: Array = range(1, pts.size())
		while not rest.is_empty():
			var best := INF
			var bi := -1
			var bj := -1
			for i in inside:
				for j in rest:
					var dd: float = (pts[i] as Vector3).distance_to(pts[j])
					if dd < best:
						best = dd
						bi = i
						bj = j
			edges.append([bi, bj])
			inside.append(bj)
			rest.erase(bj)
		return edges

	func _roads() -> void:
		# town street grids first (they shape the blocks)
		for d in districts:
			if d["style"] == "town":
				_town_streets(d)
		for zid in ["outer", "red"]:
			var pts: Array = []
			var kinds: Array = []
			if zid == "outer":
				pts.append(spawn + Vector3(0, 0, -6))
				kinds.append("hub")
			for d in districts:
				if d["zone"] == zid:
					pts.append(d["center"])
					kinds.append("district")
			for e in cfg.get("extracts", []):
				var ep := MapDB.v3(e["pos"])
				if zone_at(ep) == zid:
					pts.append(ep)
					kinds.append("extract")
			for g in gates:
				pts.append(g + Vector3(0, 0, 14.0 if zid == "outer" else -14.0))
				kinds.append("gate")
			var edges := _mst(pts)
			# extra loop edges between districts / gates for a less tree-like net
			for i in pts.size():
				if kinds[i] != "district":
					continue
				var best := INF
				var bj := -1
				for j in pts.size():
					if j == i or kinds[j] == "extract":
						continue
					var linked := false
					for e in edges:
						if (e[0] == i and e[1] == j) or (e[0] == j and e[1] == i):
							linked = true
					if linked:
						continue
					var dd: float = (pts[i] as Vector3).distance_to(pts[j])
					if dd < best:
						best = dd
						bj = j
				if bj >= 0 and best < half * 0.9:
					edges.append([i, bj])
			for e in edges:
				var ki: String = kinds[e[0]]
				var kj: String = kinds[e[1]]
				if ki == "extract" or kj == "extract":
					_add_winding(pts[e[0]], pts[e[1]], 7.0, "dirt")
				else:
					_add_winding(pts[e[0]], pts[e[1]], 10.0, "asphalt")
		for g in gates:
			_add_road(g + Vector3(0, 0, 14), g + Vector3(0, 0, -14), minf(gate_w - 2.0, 9.0), "asphalt")

	## Freeform maps bend their long roads into gentle S or C curves; the
	## ends stay put so junctions, gates and extracts still line up.
	func _add_winding(a: Vector3, b: Vector3, w: float, kind: String) -> void:
		var amp_max := float(terrain.get("road_wind", 0.0))
		var L := a.distance_to(b)
		if amp_max <= 0.0 or L < 40.0:
			_add_road(a, b, w, kind)
			return
		var d := (b - a) / L
		var perp := Vector3(-d.z, 0, d.x)
		var amp := minf(L * 0.13, amp_max) * rf(0.55, 1.0) * (1.0 if chance(0.5) else -1.0)
		var waves := 2.0 if L > 170.0 and chance(0.5) else 1.0
		var n := maxi(3, int(L / 14.0))
		var prev := a
		for i in range(1, n + 1):
			var t := float(i) / float(n)
			var p := a.lerp(b, t) + perp * amp * sin(PI * t * waves)
			if i == n:
				p = b
			_add_road(prev, p, w, kind)
			prev = p

	func _town_streets(d: Dictionary) -> void:
		var r: Rect2 = d["rect"]
		var xs: Array = []
		var x := r.position.x + rf(34, 42)
		while x < r.end.x - 26:
			xs.append(x)
			x += rf(38, 46)
		var zs: Array = []
		var z := r.position.y + rf(30, 36)
		while z < r.end.y - 24:
			zs.append(z)
			z += rf(34, 40)
		for sx in xs:
			_add_road(Vector3(sx, 0, r.position.y + 2), Vector3(sx, 0, r.end.y - 2), 8.0, "street")
		for sz in zs:
			_add_road(Vector3(r.position.x + 2, 0, sz), Vector3(r.end.x - 2, 0, sz), 8.0, "street")
		d["xs"] = xs
		d["zs"] = zs

	# -------------------------------------------------------------- ground
	func _ground() -> void:
		if info.has("relief"):
			TerrainRelief.build_ground(self)
			_drop_pad()
			return
		var g := _Geo.new()
		var noise := FastNoiseLite.new()
		noise.seed = rng.randi()
		noise.frequency = 0.012
		var step := 8.0
		var n := int(ceil((half + 24.0) * 2.0 / step))
		var start := -(half + 24.0)
		for iz in n:
			for ix in n:
				var x0 := start + ix * step
				var z0 := start + iz * step
				var c := Vector3(x0 + step * 0.5, 0, z0 + step * 0.5)
				var col := OPEN_GROUND
				var d := district_at(c)
				var gf := "sand"
				if not d.is_empty():
					col = STYLE_GROUND.get(d["style"], OPEN_GROUND)
					gf = String(GROUND_FAMILY.get(d["style"], "dirt"))
				elif noise.get_noise_2d(c.x * 0.5 + 900.0, c.z * 0.5) > 0.25:
					gf = "dirt"   # packed-earth patches break up the open sand
				if not bground.is_empty():   # biomes: cave rock / lunar regolith floor
					var bk := String(d["style"]) if not d.is_empty() else "open"
					col = (bground["cols"] as Dictionary).get(bk, bground["cols"]["open"])
					gf = String((bground["fams"] as Dictionary).get(bk, bground["fams"]["open"]))
				g.use(gf)
				if absf(c.x) > half or absf(c.z) > half:
					col = Color(0.3, 0.27, 0.22)
				col = tint(col, zone_at(c))
				var nv := noise.get_noise_2d(c.x, c.z)
				var nv2 := noise.get_noise_2d(c.x * 4.0 + 500.0, c.z * 4.0)
				col = col.darkened(clampf(nv * 0.35, -0.2, 0.25)).lerp(Color(0.5, 0.44, 0.32), clampf(nv2 * 0.25, 0.0, 0.15))
				col = jit(col, 0.025)
				g.quad(x0, z0, x0 + step, z0 + step, 0.0, col)
		g.commit(root, mat_w, "Ground")
		var body := StaticBody3D.new()
		body.name = "GroundBody"
		body.collision_layer = 1
		body.collision_mask = 0
		add_shape(body, box_shape(Vector3(half * 2 + 60, 2, half * 2 + 60)), Transform3D(Basis(), Vector3(0, -1, 0)))
		root.add_child(body)
		_drop_pad()

	func _drop_pad() -> void:
		# drop zone pad at the player spawn
		road_geo.use("concrete").box(xf(spawn + Vector3(0, 0.05, 0)), Vector3(14, 0.06, 14), Color(0.42, 0.42, 0.4))
		road_geo.use("paint")
		for k in 4:
			var o := Vector3(6.4 if k % 2 == 0 else -6.4, 0.09, 6.4 if k < 2 else -6.4)
			road_geo.box(xf(spawn + o), Vector3(1.2, 0.02, 1.2), Color(0.9, 0.7, 0.1))
		landmark("Drop Zone", spawn)
		# Flush maintenance tracks, inset light strips and worn safety markings.
		var yellow := Color("d89935")
		for side in [-1, 1]:
			for k in 15:
				road_geo.use("paint").box(xf(spawn + Vector3(5.92 * side, 0.086, (k - 7) * 0.82), side * 0.48),
					Vector3(0.84, 0.01, 0.41), yellow)
			for x in [2.15, 4.92]:
				road_geo.use("steel").box(xf(spawn + Vector3(x * side, 0.09, 0)), Vector3(0.22, 0.018, 13.98), Color("393939"))
				for k in 32:
					road_geo.box(xf(spawn + Vector3(x * side, 0.102, k * 0.43 - 6.7)), Vector3(0.19, 0.015, 0.032), Color("81817f"))
			for z in [-6, -3, 0, 3, 6]:
				gbox(xf(spawn + Vector3(4.62 * side, 0.091, z)), Vector3(0.12, 0.02, 1.14), Color("ff9636"))
			for k in 3:
				road_geo.use("paint").box(xf(spawn + Vector3(0.58 * side, 0.092, -3.6 - k * 1.02), -side * 0.52),
					Vector3(1.34, 0.011, 0.23), yellow)
		if map_id == "rustfield":
			Roadside.launch(road_geo, spawn)
			Roadside.rollout(road_geo, spawn, info["roads"])
		_foundry_cranes()


	## Cranes sit outside the fence with the booms above play. One shared
	## mesh, no changes to the layout RNG, navigation or cover.
	func _foundry_cranes() -> void:
		if not Biome.is_surface(map_id):
			return   # biomes: the cranes would pierce the cave roof / don't belong on the Moon
		var steel := Color("373c40")
		var paint := Color("bb6232")
		var g := _Geo.new()
		for side in [-1, 1]:
			for k in 3:
				var tower := xf(Vector3(side * (half + 12.0), 0, half * (0.77 - 0.75 * k)), (0.22 - k * 0.36) + (PI if side > 0 else 0.0))
				var height := 32.0 + k * 7.0
				for x in [-2, 2]:
					for z in [-2, 2]:
						g.use("steel").box(tower * xf(Vector3(x, height / 2, z)), Vector3(0.5, height, 0.5), steel)
				for j in int(height / 4.0):
					for face in 4:
						var frame := tower * xf(Vector3.UP * (j * 4 + 2), face * PI / 2)
						g.box(frame * xf(Vector3(0, 0, 2), 0, 0, PI * (0.25 if j % 2 else -0.25)), Vector3(0.28, 5.6, 0.28), paint)
				var deck := tower * xf(Vector3.UP * height)
				g.use("paint").box(deck, Vector3(9, 2, 7), paint, true)
				g.use("corrugated").box(deck * xf(Vector3(-8, 2, 0)), Vector3(10, 5, 6), steel, true)
				for z in [-1.6, 1.6]:
					for y in [1, 4]:
						g.use("paint").box(deck * xf(Vector3(22, y, z)), Vector3(72, 0.46, 0.45), paint, true)
					for i in 24:
						g.use("steel").box(deck * xf(Vector3(i * 3 - 12, 2.5, z), 0, 0, PI * (0.25 if i % 2 else -0.25)), Vector3(0.22, 4.25, 0.22), steel)
					g.box(deck * xf(Vector3(1, 10, z), 0, 0, -0.25), Vector3(0.54, 17, 0.54), steel)
					g.box(deck * xf(Vector3(29, 11, z), 0, 0, -0.265), Vector3(54, 0.13, 0.13), steel)
					g.box(deck * xf(Vector3(47, -6, z)), Vector3(0.11, 15, 0.11), steel)
				g.use("rust").box(deck * xf(Vector3(47, -14, 0)), Vector3(3, 1.8, 5), paint, true)
				gbox(deck * xf(Vector3(57, 4.6, 0)), Vector3(0.8, 0.7, 3.6), Color("ff5426"))
		g.commit(root, mat_w, "FoundryCranes")


	# ----------------------------------------------------------- perimeter
	func _perimeter() -> void:
		var c := Color(0.4, 0.37, 0.33)
		var h := 9.0
		fam = "concrete"
		var segs := int(ceil(half * 2.0 / 60.0))
		for i in segs:
			var a := -half + half * 2.0 * float(i) / float(segs)
			var b := -half + half * 2.0 * float(i + 1) / float(segs)
			var m := (a + b) * 0.5
			var L := b - a
			for s in [-1.0, 1.0]:
				sbox(xf(Vector3(m, h * 0.5, s * (half + 1.0))), Vector3(L + 2.0, h, 2.0), c)
				sbox(xf(Vector3(s * (half + 1.0), h * 0.5, m)), Vector3(2.0, h, L + 2.0), c)
				vbox(xf(Vector3(m, h + 0.2, s * (half + 1.0))), Vector3(L + 2.0, 0.4, 0.5), Color(0.2, 0.19, 0.18))
				vbox(xf(Vector3(s * (half + 1.0), h + 0.2, m)), Vector3(0.5, 0.4, L + 2.0), Color(0.2, 0.19, 0.18))
		if info.has("outline"):
			return   # freeform maps: the corners are buried in the cliffs
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var p := Vector3(sx * (half - 2.0), 0, sz * (half - 2.0))
				sbox(xf(p + Vector3(0, 7, 0)), Vector3(4, 14, 4), Color(0.33, 0.31, 0.29))
				vbox(xf(p + Vector3(0, 14.6, 0)), Vector3(5.2, 1.2, 5.2), Color(0.25, 0.24, 0.24))
				gbox(xf(p + Vector3(0, 15.6, 0)), Vector3(1.0, 0.6, 1.0), Color(1.0, 0.85, 0.5))
				mark_rect(p.x, p.z, 3.5, 3.5, SOLID)

	# ============================================================ buildings
	func _buildings() -> void:
		var zones: Dictionary = cfg.get("zones", {})
		for zid in ["outer", "red"]:
			var total := int((zones.get(zid, {}) as Dictionary).get("buildings", 0))
			if total <= 0:
				continue
			var ds: Array = []
			var wsum := 0.0
			for d in districts:
				if d["zone"] != zid:
					continue
				var w: float = {"town": 3.0, "factory": 2.0}.get(d["style"], 0.5) * (d["rect"] as Rect2).get_area() / 10000.0
				ds.append([d, w])
				wsum += w
			var placed := 0
			for e in ds:
				var q := int(round(float(total) * float(e[1]) / maxf(wsum, 0.001)))
				q = mini(q, total - placed)
				placed += _place_in_district(e[0], q)
			# spill: anywhere in the zone's districts, then anywhere in the zone
			var guard := 0
			while placed < total and guard < 400:
				guard += 1
				var d: Dictionary = (pick(ds)[0] if not ds.is_empty() and guard < 250 else {})
				var spec := _spec(pickw({"house": 3, "shop": 2, "shed": 2}))
				var rot: float = pick([0.0, PI * 0.5, PI, -PI * 0.5])
				var area: Rect2 = d["rect"] if not d.is_empty() else (red_rect if zid == "red" else Rect2(-half, wall_z, half * 2, half - wall_z))
				var p := Vector3(rf(area.position.x, area.end.x), 0, rf(area.position.y, area.end.y))
				if zone_at(p) != zid:
					continue
				if _try_building(spec, p, rot, zid, String(d.get("name", ""))):
					placed += 1

	func _place_in_district(d: Dictionary, quota: int) -> int:
		var placed := 0
		if quota <= 0:
			return 0
		var zid: String = d["zone"]
		var r: Rect2 = d["rect"]
		if d["style"] == "town":
			var lots: Array = []
			var bxs: Array = [r.position.x] + (d["xs"] as Array) + [r.end.x]
			var bzs: Array = [r.position.y] + (d["zs"] as Array) + [r.end.y]
			for i in bxs.size() - 1:
				for j in bzs.size() - 1:
					var x0: float = bxs[i] + 6.0
					var x1: float = bxs[i + 1] - 6.0
					var z0: float = bzs[j] + 6.0
					var z1: float = bzs[j + 1] - 6.0
					for row in [0, 1]:
						var cur := x0 + rf(0, 3)
						while cur < x1 - 9.0:
							var spec := _spec(pickw({"house": 5, "shop": 4, "shed": 1}))
							var w: float = spec["w"]
							var dd: float = spec["d"]
							if cur + w > x1:
								break
							var cz: float = (z1 - dd * 0.5) if row == 0 else (z0 + dd * 0.5)
							lots.append([spec, Vector3(cur + w * 0.5, 0, cz), 0.0 if row == 0 else PI])
							cur += w + rf(3.0, 7.0)
			# shuffle deterministically
			for i in range(lots.size() - 1, 0, -1):
				var j := rng.randi() % (i + 1)
				var tmp: Variant = lots[i]
				lots[i] = lots[j]
				lots[j] = tmp
			for lot in lots:
				if placed >= quota:
					break
				if _try_building(lot[0], lot[1], lot[2], zid, d["name"]):
					placed += 1
		var tries := 0
		while placed < quota and tries < quota * 40:
			tries += 1
			var spec: Dictionary
			if d["style"] == "factory":
				spec = _spec(pickw({"shed": 6, "shop": 2, "house": 1}))
			elif d["style"] == "town":
				spec = _spec(pickw({"house": 5, "shop": 4}))
			else:
				spec = _spec(pickw({"house": 2, "shed": 2, "shop": 1}))
			var p := Vector3(rf(r.position.x + 10, r.end.x - 10), 0, rf(r.position.y + 10, r.end.y - 10))
			if _try_building(spec, p, pick([0.0, PI * 0.5, PI, -PI * 0.5]), zid, d["name"]):
				placed += 1
		return placed

	func _spec(type: String) -> Dictionary:
		match type:
			"house":
				return {"type": "house", "w": snappedf(rf(10.5, 13.5), 0.5), "d": snappedf(rf(9.0, 11.5), 0.5), "h": 5.4}
			"shop":
				return {"type": "shop", "w": snappedf(rf(14.0, 18.0), 0.5), "d": snappedf(rf(11.5, 14.0), 0.5), "h": 5.8}
			_:
				return {"type": "shed", "w": snappedf(rf(20.0, 28.0), 0.5), "d": snappedf(rf(14.0, 19.0), 0.5), "h": 7.0}

	func _footprint(spec: Dictionary, rot: float) -> Vector2:
		var w: float = spec["w"]
		var d: float = spec["d"]
		if absf(sin(rot)) > 0.5:
			return Vector2(d, w)
		return Vector2(w, d)

	func _try_building(spec: Dictionary, p: Vector3, rot: float, zid: String, dname: String) -> bool:
		var fp := _footprint(spec, rot)
		p = Vector3(snappedf(p.x, 0.5), 0, snappedf(p.z, 0.5))
		if zone_at(p + Vector3(fp.x * 0.5, 0, fp.y * 0.5)) != zid or zone_at(p - Vector3(fp.x * 0.5, 0, fp.y * 0.5)) != zid:
			return false
		if not rect_ok(p.x, p.z, fp.x * 0.5 + 1.5, fp.y * 0.5 + 1.5):
			return false
		# the front door apron must not be solid
		var fwd := Vector3(sin(rot), 0, cos(rot))
		var depth: float = (spec["d"] as float) * 0.5
		if not area_open(p + fwd * (depth + 3.0), 1.5):
			return false
		_build_building(spec, p, rot, zid, dname)
		return true

	## Builds one enterable building. Local frame: x across, z depth,
	## front wall at +z (faces the street), y up from the ground.
	func _build_building(spec: Dictionary, center: Vector3, rot: float, zid: String, dname: String) -> void:
		var type: String = spec["type"]
		var w: float = spec["w"]
		var d: float = spec["d"]
		var h: float = spec["h"]
		var t := 0.4
		building_index += 1
		var walls := {
			"front": {"a": Vector2(-w * 0.5, d * 0.5), "b": Vector2(w * 0.5, d * 0.5), "gaps": [], "ext": true, "in": Vector2(0, -1)},
			"back": {"a": Vector2(w * 0.5, -d * 0.5), "b": Vector2(-w * 0.5, -d * 0.5), "gaps": [], "ext": true, "in": Vector2(0, 1)},
			"left": {"a": Vector2(-w * 0.5, -d * 0.5 + t * 0.5), "b": Vector2(-w * 0.5, d * 0.5 - t * 0.5), "gaps": [], "ext": true, "in": Vector2(1, 0)},
			"right": {"a": Vector2(w * 0.5, d * 0.5 - t * 0.5), "b": Vector2(w * 0.5, -d * 0.5 + t * 0.5), "gaps": [], "ext": true, "in": Vector2(-1, 0)},
		}
		var parts: Array = []        # interior partition walls (same format)
		var props: Array = []        # [Vector3 pos, Vector3 size, Color, collide]
		var blocked: Array = []      # Rect2 local areas where no spot may go
		var door_local: Array = []   # Vector3 local door centres (exterior)
		var openings: Array = []     # Vector2 local centres of every walk gap
		var door_h := 4.6   # tall enough for the biggest robot (about 3.9 m with its head)
		var col_wall: Color
		var col_roof: Color
		var col_floor: Color
		var sign_text := ""
		match type:
			"house":
				col_wall = pick(HOUSE_COLS)
				col_roof = pick([Color(0.3, 0.24, 0.22), Color(0.42, 0.26, 0.18), Color(0.26, 0.28, 0.3)])
				col_floor = Color(0.42, 0.32, 0.22)
				var vertical := w >= d
				if vertical:
					var px := snappedf(rf(-w * 0.5 + 4.6, w * 0.5 - 4.6), 0.1)
					var oz := rf(-d * 0.5 + 2.4, d * 0.5 - 2.4)
					parts.append({"a": Vector2(px, -d * 0.5 + t * 0.5), "b": Vector2(px, d * 0.5 - t * 0.5), "gaps": [[oz, 3.6, 0.0, door_h]], "ext": false})
					openings.append(Vector2(px, oz))
					# front door in the larger room
					var lroom := Vector2(-w * 0.5 + t, px - t * 0.5)
					var rroom := Vector2(px + t * 0.5, w * 0.5 - t)
					var big := lroom if (lroom.y - lroom.x) >= (rroom.y - rroom.x) else rroom
					var small := rroom if big == lroom else lroom
					var dx := clampf(rf(big.x + 2.3, big.y - 2.3), big.x + 2.2, big.y - 2.2)
					_gap(walls, "front", dx, 3.8, 0.0, door_h, door_local, openings)
					if chance(0.5):
						var bx2 := (small.x + small.y) * 0.5
						_gap(walls, "back", bx2, 3.6, 0.0, door_h, door_local, openings)
					for side in ["left", "right"]:
						if chance(0.7):
							_gap(walls, side, rf(-d * 0.5 + 1.6, d * 0.5 - 1.6) * 0.6, 1.6, 1.3, 2.7, null, null)
				else:
					var pz := snappedf(rf(-d * 0.5 + 4.4, d * 0.5 - 4.6), 0.1)
					var ox := rf(-w * 0.5 + 2.4, w * 0.5 - 2.4)
					parts.append({"a": Vector2(-w * 0.5 + t * 0.5, pz), "b": Vector2(w * 0.5 - t * 0.5, pz), "gaps": [[ox, 3.6, 0.0, door_h]], "ext": false})
					openings.append(Vector2(ox, pz))
					_gap(walls, "front", rf(-w * 0.5 + 2.4, w * 0.5 - 2.4), 3.8, 0.0, door_h, door_local, openings)
					if chance(0.45):
						var side: String = pick(["left", "right"])
						var zc := (-d * 0.5 + pz) * 0.5
						if (pz - (-d * 0.5)) > 4.4:
							_gap(walls, side, zc, 3.6, 0.0, door_h, door_local, openings)
					_gap(walls, "back", rf(-w * 0.5 + 1.6, w * 0.5 - 1.6) * 0.6, 1.6, 1.3, 2.7, null, null)
			"shop":
				col_wall = pick(SHOP_COLS)
				col_roof = Color(0.27, 0.26, 0.27)
				col_floor = Color(0.52, 0.5, 0.46)
				door_h = 4.6
				var pz := -d * 0.5 + snappedf(rf(4.2, 5.0), 0.1)
				var ox := rf(-w * 0.5 + 2.6, w * 0.5 - 2.6)
				parts.append({"a": Vector2(-w * 0.5 + t * 0.5, pz), "b": Vector2(w * 0.5 - t * 0.5, pz), "gaps": [[ox, 3.6, 0.0, door_h]], "ext": false})
				openings.append(Vector2(ox, pz))
				var dx := rf(-w * 0.18, w * 0.18)
				_gap(walls, "front", dx, 5.0, 0.0, door_h, door_local, openings)
				var lw := (dx - 2.5) - (-w * 0.5 + 0.6)
				if lw > 3.0:
					_gap(walls, "front", -w * 0.5 + 0.6 + lw * 0.5, minf(lw - 1.0, 3.6), 1.0, 3.2, null, null)
				var rw := (w * 0.5 - 0.6) - (dx + 2.5)
				if rw > 3.0:
					_gap(walls, "front", w * 0.5 - 0.6 - rw * 0.5, minf(rw - 1.0, 3.6), 1.0, 3.2, null, null)
				if chance(0.6):
					_gap(walls, "back", -rf(-w * 0.5 + 2.4, w * 0.5 - 2.4), 3.6, 0.0, door_h, door_local, openings)
				# counter along one side of the sales floor
				var cs := -1.0 if chance(0.5) else 1.0
				var cz := (pz + d * 0.5) * 0.5
				var cpos := Vector3(cs * (w * 0.5 - 1.7), 0.5, cz)
				props.append([cpos, Vector3(0.9, 1.0, 3.6), Color(0.4, 0.3, 0.22), true])
				blocked.append(Rect2(cpos.x - 1.2, cz - 2.6, 2.4, 5.2))
				sign_text = SHOP_NAMES[shop_name_i % SHOP_NAMES.size()]
				shop_name_i += 1
				spec["door_x"] = dx
			_:
				col_wall = pick(SHED_COLS)
				col_roof = Color(0.5, 0.5, 0.52)
				col_floor = Color(0.4, 0.4, 0.39)
				door_h = 5.2
				var dx := rf(-w * 0.15, w * 0.15)
				_gap(walls, "front", dx, 6.5, 0.0, door_h, door_local, openings)
				var osgn := -1.0 if chance(0.5) else 1.0   # office side
				var ow := 7.5
				var od := 5.6
				var oxp := osgn * (w * 0.5 - ow)
				var pz := -d * 0.5 + od
				var oc := osgn * (w * 0.5 - ow * 0.5)
				var a1 := Vector2(oxp, pz)
				var b1 := Vector2(osgn * (w * 0.5 - t * 0.5), pz)
				var mid := (a1 + b1) * 0.5
				# gap offset is measured along a->b from the midpoint
				parts.append({"a": a1, "b": b1, "gaps": [[(oc - mid.x) * osgn, 3.6, 0.0, door_h]], "ext": false})
				openings.append(Vector2(oc, pz))
				parts.append({"a": Vector2(oxp, -d * 0.5 + t * 0.5), "b": Vector2(oxp, pz + t * 0.5), "gaps": [], "ext": false})
				# side door on the non-office side
				var side := "left" if osgn > 0 else "right"
				var sz := rf(-d * 0.1, d * 0.3)
				_gap(walls, side, sz if side == "left" else -sz, 4.2, 0.0, 4.4, door_local, openings)
				# storage racks
				var rl := w * 0.3
				var rx := -osgn * w * 0.15
				for rz in [d * 0.14, -d * 0.2]:
					var rp := Vector3(rx, 1.2, rz)
					props.append([rp, Vector3(rl, 2.4, 1.0), Color(0.45, 0.32, 0.16), true])
					blocked.append(Rect2(rx - rl * 0.5 - 0.9, rz - 1.4, rl + 1.8, 2.8))
					for k in 3:
						props.append([Vector3(rx - rl * 0.3 + k * rl * 0.3, 2.65, rz), Vector3(1.0, 0.5, 0.8), pick(CONTAINER_COLS), false])
				_gap(walls, "back", -osgn * w * 0.25, 2.4, 3.0, 4.4, null, null)
		col_wall = tint(col_wall, zid)
		col_roof = tint(col_roof, zid)

		# ---------------- nodes
		var bnode := Node3D.new()
		bnode.name = "Building%d" % building_index
		bnode.position = center
		bnode.rotation.y = rot
		bnode.add_to_group("buildings")
		root.add_child(bnode)
		var body := StaticBody3D.new()
		body.name = "Body"
		body.collision_layer = 1
		body.collision_mask = 0
		bnode.add_child(body)
		var shell := _Geo.new()
		var wall_fam := _wall_family(type)
		shell.use({"house": "wood", "shop": "pavement"}.get(type, "concrete"))
		shell.box(Transform3D(Basis(), Vector3(0, 0.03, 0)), Vector3(w - 0.1, 0.06, d - 0.1), col_floor)
		var inner_col := col_wall.lightened(0.15)
		shell.use(wall_fam)
		for k in walls:
			_wall(shell, body, walls[k], t, h, col_wall, true)
		shell.use("plaster")
		for pw in parts:
			_wall(shell, body, pw, t * 0.75, h - 0.01, inner_col, false)
		# cornice band + base band
		shell.use("concrete" if wall_fam != "corrugated" else "steel")
		for k in ["front", "back"]:
			var zz: float = d * 0.5 if k == "front" else -d * 0.5
			shell.box(Transform3D(Basis(), Vector3(0, h - 0.25, zz)), Vector3(w + 0.2, 0.5, t + 0.16), col_wall.darkened(0.25))
		for k in ["left", "right"]:
			var xx: float = -w * 0.5 if k == "left" else w * 0.5
			shell.box(Transform3D(Basis(), Vector3(xx, h - 0.25, 0)), Vector3(t + 0.16, 0.5, d + 0.2), col_wall.darkened(0.25))
		# door frames
		shell.use("steel")
		for dl in door_local:
			var dv: Vector3 = dl
			var horiz := absf(absf(dv.z) - d * 0.5) < 0.01
			var gw: float = dv.y
			for s in [-1.0, 1.0]:
				var fp := Vector3(dv.x + (s * (gw * 0.5 + 0.12) if horiz else 0.0), door_h * 0.5, dv.z + (0.0 if horiz else s * (gw * 0.5 + 0.12)))
				shell.box(Transform3D(Basis(), fp), Vector3(0.26 if horiz else t + 0.14, door_h, t + 0.14 if horiz else 0.26), Color(0.15, 0.14, 0.13))
		for pr in props:
			var ppos: Vector3 = pr[0]
			var psz: Vector3 = pr[1]
			shell.use("wood" if psz.y > 0.9 else "paint")
			shell.box(Transform3D(Basis(), ppos), psz, pr[2])
			if pr[3]:
				add_shape(body, box_shape(psz), Transform3D(Basis(), ppos))
		# roof (separate node so the game can hide it)
		var roof := Node3D.new()
		roof.name = "Roof"
		bnode.add_child(roof)
		var rg := _Geo.new()
		rg.use("corrugated" if type == "shed" else "asphalt")
		rg.box(Transform3D(Basis(), Vector3(0, h + 0.15, 0)), Vector3(w + 0.5, 0.3, d + 0.5), col_roof, true)
		rg.use(wall_fam if wall_fam != "plaster" else "concrete")
		rg.box(Transform3D(Basis(), Vector3(0, h + 0.55, d * 0.5 + 0.1)), Vector3(w + 0.5, 0.5, 0.3), col_wall.darkened(0.3))
		rg.box(Transform3D(Basis(), Vector3(0, h + 0.55, -d * 0.5 - 0.1)), Vector3(w + 0.5, 0.5, 0.3), col_wall.darkened(0.3))
		rg.box(Transform3D(Basis(), Vector3(-w * 0.5 - 0.1, h + 0.55, 0)), Vector3(0.3, 0.5, d + 0.5), col_wall.darkened(0.3))
		rg.box(Transform3D(Basis(), Vector3(w * 0.5 + 0.1, h + 0.55, 0)), Vector3(0.3, 0.5, d + 0.5), col_wall.darkened(0.3))
		if type == "shed":
			rg.use("corrugated")
			rg.box(Transform3D(Basis(), Vector3(0, h + 0.9, 0)), Vector3(w * 0.8, 1.2, 2.4), col_roof.darkened(0.15))
			rg.use("glass")
			for k in 3:
				rg.box(Transform3D(Basis(), Vector3(-w * 0.3 + k * w * 0.3, h + 1.55, 0)), Vector3(2.0, 0.1, 2.0), Color(0.55, 0.65, 0.7))
		rg.use("paint")
		for k in ri(1, 3):
			rg.box(Transform3D(Basis(), Vector3(rf(-w * 0.3, w * 0.3), h + 0.75, rf(-d * 0.3, d * 0.3))), Vector3(rf(1.2, 2.2), 0.9, rf(1.0, 1.8)), Color(0.55, 0.56, 0.55))
		if sign_text != "":
			# Shop name board standing on the front parapet (geometry goes in the
			# shell before it commits; the lettering is added below).
			var bw := clampf(w * 0.55, 6.0, 9.0)
			var bx := clampf(float(spec.get("door_x", 0.0)), -w * 0.5 + bw * 0.5 + 0.3, w * 0.5 - bw * 0.5 - 0.3)
			var by := h + 1.25
			var bz := d * 0.5 + 0.38
			shell.use("paint")
			shell.box(Transform3D(Basis(), Vector3(bx, by, bz)), Vector3(bw, 1.3, 0.16), col_wall.darkened(0.55))
			shell.use("steel")
			shell.box(Transform3D(Basis(), Vector3(bx, by + 0.7, bz)), Vector3(bw + 0.2, 0.1, 0.22), Color(0.2, 0.2, 0.21))
			for sx in [-0.35, 0.35]:
				shell.box(Transform3D(Basis(), Vector3(bx + sx * bw, by - 0.2, bz - 0.25)), Vector3(0.1, 1.2, 0.4), Color(0.2, 0.2, 0.21))
			spec["sign_board"] = [bx, by, bz, bw]
		_dress_exterior(shell, rg, walls, type, w, d, h, t, col_wall, Transform3D(Basis(Vector3.UP, rot), center), zid, dname)
		shell.commit(bnode, mat_l, "Shell")
		rg.commit(roof, mat_l, "RoofMesh")
		# The roof stays up when you walk in (no see-through ceiling). It only
		# blocks the camera, so shots and robots behave as before.
		var roof_body := StaticBody3D.new()
		roof_body.name = "RoofCam"
		roof_body.collision_layer = 1 << 19   # PilotCamera.CAM_BLOCK_LAYER
		roof_body.collision_mask = 0
		roof.add_child(roof_body)
		add_shape(roof_body, box_shape(Vector3(w + 0.5, 0.3, d + 0.5)), Transform3D(Basis(), Vector3(0, h + 0.15, 0)))
		if sign_text != "":
			# Shop name on a board standing on the front parapet, above the
			# gutter and awning so nothing on the wall covers it.
			var sb: Array = spec["sign_board"]
			var bx: float = sb[0]
			var by: float = sb[1]
			var bz: float = sb[2]
			var bw: float = sb[3]
			SignKit.on_board(bnode, Transform3D(Basis(), Vector3(bx, by, bz)), Vector2(bw, 1.3), 0.16, sign_text,
				{"name": "Sign", "font_size": 72, "pixel": 0.011, "color": Color(1.0, 0.82, 0.35),
				"outline_color": Color(0.08, 0.05, 0.02)})

		# ---------------- world data
		var bt := Transform3D(Basis(Vector3.UP, rot), center)
		var doors_w: Array = []
		for dl in door_local:
			var dv: Vector3 = dl
			doors_w.append(bt * Vector3(dv.x, 0, dv.z))
			# keep the outside of the door clear
			var outward: Vector3 = bt.basis * _door_normal(dv, w, d)
			var ap: Vector3 = bt * Vector3(dv.x, 0, dv.z) + outward * 3.5
			mark_circle(ap, 3.2, RESERVED, true)
		var fp := _footprint(spec, rot)
		mark_rect(center.x, center.z, fp.x * 0.5 + 1.0, fp.y * 0.5 + 1.0, SOLID)
		var bname := "%s %s" % [dname if dname != "" else ("Red Yard" if zid == "red" else "Outer Yard"), {"house": "House", "shop": "Shop", "shed": "Warehouse"}[type]]
		if sign_text != "":
			bname = sign_text.capitalize()
		var bdict := {
			"node": bnode, "name": bname, "center": center, "size": Vector3(w, h, d), "rot": rot,
			"zone": zid, "district": dname, "doors": doors_w, "roof": roof, "type": type,
		}
		(info["buildings"] as Array).append(bdict)
		bnode.set_meta("info_index", (info["buildings"] as Array).size() - 1)
		# ---------------- container spots against inner walls
		var cands: Array = []
		var all_walls: Array = []
		for k in walls:
			all_walls.append(walls[k])
		all_walls.append_array(parts)
		for wl in all_walls:
			var a: Vector2 = wl["a"]
			var b: Vector2 = wl["b"]
			var L := a.distance_to(b)
			var dir := (b - a) / L
			var nrm := Vector2(-dir.y, dir.x)
			var sides: Array = [wl["in"]] if wl["ext"] else [nrm, -nrm]
			var s := 1.0
			while s < L - 1.0:
				for sd in sides:
					var sv: Vector2 = sd
					var p2: Vector2 = a + dir * s + sv * (t * 0.5 + 0.65)
					if absf(p2.x) > w * 0.5 - 0.8 or absf(p2.y) > d * 0.5 - 0.8:
						continue
					var ok := true
					for o in openings:
						if (o as Vector2).distance_to(p2) < 3.0:
							ok = false
							break
					if ok:
						for br in blocked:
							if (br as Rect2).has_point(p2):
								ok = false
								break
					if ok:
						cands.append(p2)
				s += 1.4
		for i in range(cands.size() - 1, 0, -1):
			var j := rng.randi() % (i + 1)
			var tmp: Variant = cands[i]
			cands[i] = cands[j]
			cands[j] = tmp
		var want: int = {"house": ri(3, 5), "shop": ri(4, 6), "shed": ri(5, 8)}[type]
		var chosen: Array = []
		for c in cands:
			if chosen.size() >= want:
				break
			var far := true
			for ch in chosen:
				if (ch as Vector2).distance_to(c) < 1.8:
					far = false
					break
			if far:
				chosen.append(c)
		var kinds: Dictionary
		if zid == "red":
			kinds = {"locker": 24, "toolbox": 20, "box": 22, "server_rack": 18, "safe": 16}
		else:
			kinds = {"locker": 30, "toolbox": 26, "box": 34, "server_rack": 8, "safe": 2}
		if type == "shed":
			kinds["toolbox"] = float(kinds["toolbox"]) * 1.6
			kinds["box"] = float(kinds["box"]) * 1.4
		elif type == "shop":
			kinds["locker"] = float(kinds["locker"]) * 1.3
			kinds["safe"] = float(kinds["safe"]) * 1.5
		for c in chosen:
			var cv: Vector2 = c
			(info["container_spots"] as Array).append({"pos": bt * Vector3(cv.x, 0, cv.y), "kind": pickw(kinds), "zone": zid, "indoor": true, "building": bname})
		# one spare spot becomes a locked crate in some Red Yard buildings
		if zid == "red" and building_index % 3 == 0:
			for c in cands:
				var free := true
				for ch in chosen:
					if (ch as Vector2).distance_to(c) < 2.2:
						free = false
				var cpos: Vector3 = bt * Vector3((c as Vector2).x, 0, (c as Vector2).y)
				# Playtest 1 (RUST-14): keep crates off the Red Yard wall line.
				if free and red_rect.grow(-CRATE_WALL_MARGIN).has_point(Vector2(cpos.x, cpos.z)):
					(info["crate_spots"] as Array).append({"pos": cpos, "zone": zid, "indoor": true})
					break

	## Wall material per building type; houses alternate plaster and brick by
	## building index (visual only, no rng draw so the layout is unchanged).
	func _wall_family(type: String) -> String:
		match type:
			"house":
				return "brick" if building_index % 3 == 0 else "plaster"
			"shop":
				return "brick" if building_index % 2 == 0 else "block"
		return "corrugated"

	func _door_normal(dv: Vector3, w: float, d: float) -> Vector3:
		if absf(dv.z - d * 0.5) < 0.01:
			return Vector3(0, 0, 1)
		if absf(dv.z + d * 0.5) < 0.01:
			return Vector3(0, 0, -1)
		if absf(dv.x + w * 0.5) < 0.01:
			return Vector3(-1, 0, 0)
		return Vector3(1, 0, 0)

	## Adds a gap to an exterior wall. `coord` is local x for front/back,
	## local z for left/right. Doors (y0 == 0) are recorded.
	func _gap(walls: Dictionary, side: String, coord: float, width: float, y0: float, y1: float, door_local: Variant, openings: Variant) -> void:
		var wl: Dictionary = walls[side]
		var c := coord
		if side == "back" or side == "right":
			c = -coord
		(wl["gaps"] as Array).append([c, width, y0, y1])
		if y0 <= 0.0 and door_local != null:
			var a: Vector2 = wl["a"]
			var b: Vector2 = wl["b"]
			var mid := (a + b) * 0.5
			var dir := (b - a).normalized()
			var p := mid + dir * c
			(door_local as Array).append(Vector3(p.x, width, p.y))
			(openings as Array).append(p)

	func _wall(g: _Geo, body: StaticBody3D, wl: Dictionary, t: float, h: float, col: Color, ext: bool) -> void:
		var a: Vector2 = wl["a"]
		var b: Vector2 = wl["b"]
		var L := a.distance_to(b)
		if L < 0.05:
			return
		var dir := (b - a) / L
		var ang := atan2(-dir.y, dir.x)
		var basis := Basis(Vector3.UP, ang)
		var gaps: Array = (wl["gaps"] as Array).duplicate()
		gaps.sort_custom(func(p: Array, q: Array) -> bool: return float(p[0]) < float(q[0]))
		var pieces: Array = []   # [s0, s1, y0, y1]
		var cur := 0.0
		for gp in gaps:
			var g0 := clampf(L * 0.5 + float(gp[0]) - float(gp[1]) * 0.5, 0.0, L)
			var g1 := clampf(L * 0.5 + float(gp[0]) + float(gp[1]) * 0.5, 0.0, L)
			if g0 > cur:
				pieces.append([cur, g0, 0.0, h])
			if float(gp[2]) > 0.0:
				pieces.append([g0, g1, 0.0, float(gp[2])])
			if float(gp[3]) < h:
				pieces.append([g0, g1, float(gp[3]), h])
			cur = maxf(cur, g1)
		if cur < L:
			pieces.append([cur, L, 0.0, h])
		for pc in pieces:
			var s0: float = pc[0]
			var s1: float = pc[1]
			var y0: float = pc[2]
			var y1: float = pc[3]
			if s1 - s0 < 0.02 or y1 - y0 < 0.02:
				continue
			var m := a + dir * ((s0 + s1) * 0.5)
			var size := Vector3(s1 - s0, y1 - y0, t)
			var tr := Transform3D(basis, Vector3(m.x, (y0 + y1) * 0.5, m.y))
			g.box(tr, size, col)
			add_shape(body, box_shape(size), tr)
			if ext and y0 == 0.0:
				# darker plinth outside
				var wf := g.fam
				g.use("concrete")
				g.box(Transform3D(basis, Vector3(m.x, 0.3, m.y)), Vector3(s1 - s0, 0.6, t + 0.08), col.darkened(0.3))
				g.use(wf)

	# ================================================== exterior dressing
	## Graphics pass on building exteriors: window frames, sills and mullions,
	## door lintels with lamps, awnings or porch roofs, hazard-striped shed
	## doors, siding / corrugation, corner trims, gutters and downpipes, grime
	## streaks and wall-mounted units. Visual only (no collision) and driven by
	## its own RNG, so the map layout and every spot stay exactly the same.
	func _dress_exterior(g: _Geo, rg: _Geo, walls: Dictionary, type: String, w: float, d: float, h: float,
			t: float, col_wall: Color, bt: Transform3D, zid: String, district := "") -> void:
		var dr := RandomNumberGenerator.new()
		dr.seed = building_index * 7919 + 101
		var frame_c := col_wall.darkened(0.5)
		var trim_c := col_wall.lightened(0.22) if type == "house" else col_wall.darkened(0.2)
		var grime_c := col_wall.darkened(0.32)
		var lamp_c := Color(1.0, 0.3, 0.2) if zid == "red" else Color(1.0, 0.78, 0.45)
		var o := t * 0.5
		var wall_fam := _wall_family(type)
		var frame_fam := "wood" if type == "house" else "steel"
		# corner trims
		g.use("wood" if type == "house" else ("steel" if type == "shed" else "concrete"))
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				g.box(Transform3D(Basis(), Vector3(sx * w * 0.5, h * 0.5, sz * d * 0.5)), Vector3(t + 0.2, h, t + 0.2), trim_c)
		var accent: Color = [Color(0.85, 0.62, 0.1), Color(0.65, 0.16, 0.12), Color(0.2, 0.36, 0.55)][dr.randi() % 3]
		for k in walls:
			var wl: Dictionary = walls[k]
			var a: Vector2 = wl["a"]
			var b: Vector2 = wl["b"]
			var L := a.distance_to(b)
			if L < 1.0:
				continue
			var dir := (b - a) / L
			var bs := Basis(Vector3.UP, atan2(-dir.y, dir.x))   # local +Z faces outward
			var gaps: Array = wl["gaps"]
			var busy: Array = []   # [s0, s1] spans kept clear for wall units
			for gp in gaps:
				var gc := L * 0.5 + float(gp[0])
				var gw := float(gp[1])
				var y0 := float(gp[2])
				var y1 := float(gp[3])
				busy.append([gc - gw * 0.5 - 0.7, gc + gw * 0.5 + 0.7])
				if y0 > 0.0:
					# ---- window: frame, sill, mullions, sometimes a board
					var ym := (y0 + y1) * 0.5
					g.use(frame_fam)
					g.box(_wxf(bs, a, dir, gc, y1 + 0.09, o + 0.05), Vector3(gw + 0.4, 0.18, 0.12), frame_c)
					g.use("concrete")
					g.box(_wxf(bs, a, dir, gc, y0 - 0.07, o + 0.12), Vector3(gw + 0.46, 0.12, 0.28), trim_c)
					g.use(frame_fam)
					for sx in [-1.0, 1.0]:
						g.box(_wxf(bs, a, dir, gc + sx * (gw * 0.5 + 0.1), ym, o + 0.05), Vector3(0.2, y1 - y0 + 0.1, 0.12), frame_c)
					g.box(_wxf(bs, a, dir, gc, ym, 0.0), Vector3(0.06, y1 - y0, 0.06), frame_c)
					if gw > 2.4:
						for mx in [-0.25, 0.25]:
							g.box(_wxf(bs, a, dir, gc + mx * gw, ym, 0.0), Vector3(0.05, y1 - y0, 0.05), frame_c)
					g.box(_wxf(bs, a, dir, gc, ym + (y1 - y0) * 0.1, 0.0), Vector3(gw, 0.06, 0.06), frame_c)
					if dr.randf() < 0.22:
						g.use("wood")
						var plank := Transform3D(bs * Basis(Vector3.BACK, dr.randf_range(-0.35, 0.35)), _wxf(bs, a, dir, gc, ym, o + 0.08).origin)
						g.box(plank, Vector3(gw + 0.5, 0.22, 0.05), Color(0.42, 0.32, 0.2).darkened(dr.randf() * 0.3))
				else:
					# ---- door: lintel, lamp, plus a porch roof, awning or hazard frame
					if type != "shop":   # shops keep that band clear for their name sign
						g.use("concrete")
						g.box(_wxf(bs, a, dir, gc, y1 + 0.2, o + 0.08), Vector3(gw + 0.7, 0.4, 0.16), frame_c)
						var lp := _wxf(bs, a, dir, gc, y1 + 0.75, o + 0.2)
						g.use("steel")
						g.box(Transform3D(bs, lp.origin + Vector3(0, 0.12, 0)), Vector3(0.62, 0.1, 0.36), Color(0.12, 0.12, 0.13))
						g.box(Transform3D(bs, lp.origin - bs.z * 0.1), Vector3(0.12, 0.26, 0.08), Color(0.12, 0.12, 0.13))
						gbox(bt * lp, Vector3(0.44, 0.1, 0.24), lamp_c)
					match type:
						"house":
							g.use("concrete")
							g.box(_wxf(bs, a, dir, gc, 0.1, o + 0.55), Vector3(gw + 0.5, 0.2, 1.1), Color(0.5, 0.49, 0.46))
							g.use("corrugated")
							var pr := Transform3D(bs * Basis(Vector3.RIGHT, 0.28), _wxf(bs, a, dir, gc, y1 + 0.55, o + 0.75).origin)
							g.box(pr, Vector3(gw + 1.0, 0.1, 1.5), col_wall.darkened(0.35))
							g.use("wood")
							for sx in [-1.0, 1.0]:
								g.cyl(_wxf(bs, a, dir, gc + sx * (gw * 0.5 + 0.35), y1 * 0.5 + 0.2, o + 1.35), 0.07, 0.07, y1 + 0.2, trim_c, 6)
						"shop":
							var stripes := 6
							g.use("tarp")
							for i in stripes:
								var sw := (gw + 1.4) / stripes
								var sxp := gc - (gw + 1.4) * 0.5 + sw * (i + 0.5)
								var aw := Transform3D(bs * Basis(Vector3.RIGHT, 0.42), _wxf(bs, a, dir, sxp, y1 - 0.5, o + 0.72).origin)
								g.box(aw, Vector3(sw, 0.06, 1.5), accent if i % 2 == 0 else Color(0.86, 0.84, 0.78))
							g.use("steel")
							for sx in [-1.0, 1.0]:
								g.box(_wxf(bs, a, dir, gc + sx * (gw * 0.5 + 0.7), y1 - 0.8, o + 0.7), Vector3(0.05, 0.05, 1.3), Color(0.15, 0.15, 0.15))
						_:
							g.use("paint")
							for sx in [-1.0, 1.0]:
								var n := int(y1 / 0.6)
								for i in n:
									var c := Color(0.9, 0.7, 0.1) if i % 2 == 0 else Color(0.1, 0.1, 0.1)
									g.box(_wxf(bs, a, dir, gc + sx * (gw * 0.5 + 0.13), 0.3 + i * 0.6, o + 0.1), Vector3(0.3, 0.6, 0.06), c)
							g.use("steel")
							g.box(_wxf(bs, a, dir, gc, y1 + 0.55, o + 0.3), Vector3(gw + 0.4, 0.5, 0.5), Color(0.3, 0.31, 0.32))   # roll-door drum
			# ---- wall surface: siding (house), corrugation + stripe (shed), panel seams (shop)
			g.use("wood" if wall_fam == "plaster" else wall_fam)
			match type:
				"house":
					var y := 1.0 if wall_fam != "brick" else h   # brick houses need no siding
					while y < h - 0.6:
						for run in _free_runs(L, gaps, y):
							var r0: float = run[0]
							var r1: float = run[1]
							if r1 - r0 > 0.3:
								g.box(_wxf(bs, a, dir, (r0 + r1) * 0.5, y, o + 0.015), Vector3(r1 - r0, 0.05, 0.04), col_wall.darkened(0.12))
						y += 0.5
				"shed":
					var s := 0.4
					while s < L - 0.3:
						if _clear_at(L, gaps, s, 0.15):
							g.box(_wxf(bs, a, dir, s, h * 0.5 + 0.1, o + 0.03), Vector3(0.09, h - 1.0, 0.06), col_wall.darkened(0.1))
						s += 0.75
					g.use("paint")
					for run in _free_runs(L, gaps, 2.2):
						var r0: float = run[0]
						var r1: float = run[1]
						if r1 - r0 > 0.4:
							g.box(_wxf(bs, a, dir, (r0 + r1) * 0.5, 2.2, o + 0.07), Vector3(r1 - r0, 0.45, 0.03), accent)
				_:
					var s := 2.0
					while s < L - 1.0:
						if _clear_at(L, gaps, s, 0.1):
							g.box(_wxf(bs, a, dir, s, h * 0.5, o + 0.015), Vector3(0.05, h - 0.9, 0.04), col_wall.darkened(0.18))
						s += 2.0
			# ---- gutter + downpipes on the long faces
			if k == "front" or k == "back":
				g.use("steel")
				g.box(_wxf(bs, a, dir, L * 0.5, h - 0.62, o + 0.16), Vector3(L, 0.14, 0.2), Color(0.32, 0.32, 0.33))
				for s in [0.35, L - 0.35]:
					g.cyl(_wxf(bs, a, dir, s, (h - 0.6) * 0.5, o + 0.18), 0.08, 0.08, h - 0.6, Color(0.3, 0.3, 0.31), 6)
					g.box(_wxf(bs, a, dir, s, 0.12, o + 0.32), Vector3(0.2, 0.08, 0.36), Color(0.3, 0.3, 0.31))
			# ---- grime streaks running down from the cornice
			g.use(wall_fam)
			for i in dr.randi_range(2, 4):
				var s := dr.randf_range(0.8, L - 0.8)
				if not _clear_at(L, gaps, s, 0.4):
					continue
				var sl := dr.randf_range(1.2, h * 0.6)
				g.box(_wxf(bs, a, dir, s, h - 0.5 - sl * 0.5, o + 0.025), Vector3(dr.randf_range(0.3, 1.0), sl, 0.02), grime_c)
			# ---- wall-mounted units in the clear spans
			for i in dr.randi_range(0, 2):
				var s := dr.randf_range(1.2, L - 1.2)
				var ok := true
				for sp in busy:
					if s > float(sp[0]) and s < float(sp[1]):
						ok = false
						break
				if not ok:
					continue
				busy.append([s - 1.4, s + 1.4])
				g.use("paint")
				if type == "shed" or dr.randf() < 0.35:
					# fuse box with a conduit up to the roof
					g.box(_wxf(bs, a, dir, s, 1.6, o + 0.12), Vector3(0.62, 0.85, 0.22), Color(0.36, 0.38, 0.36))
					g.box(_wxf(bs, a, dir, s, 1.82, o + 0.24), Vector3(0.22, 0.12, 0.03), Color(0.85, 0.65, 0.1))
					g.cyl(_wxf(bs, a, dir, s + 0.18, (2.05 + h) * 0.5, o + 0.08), 0.04, 0.04, h - 2.05, Color(0.22, 0.22, 0.22), 5)
				else:
					# AC unit on brackets with a drip stain below
					var yy := dr.randf_range(2.2, minf(3.0, h - 1.0))
					g.box(_wxf(bs, a, dir, s, yy, o + 0.32), Vector3(0.95, 0.6, 0.55), Color(0.72, 0.72, 0.68))
					g.box(_wxf(bs, a, dir, s, yy, o + 0.61), Vector3(0.6, 0.45, 0.03), Color(0.2, 0.2, 0.2))
					for bx in [-0.35, 0.35]:
						g.box(_wxf(bs, a, dir, s + bx, yy - 0.36, o + 0.3), Vector3(0.05, 0.08, 0.6), Color(0.25, 0.25, 0.25))
					g.box(_wxf(bs, a, dir, s, yy - 1.0, o + 0.02), Vector3(0.35, 1.4, 0.02), grime_c)
			if map_id == "rustfield" and not district.is_empty():
				Workshops.wall(g, _wxf(bs, a, dir, 0, 0, o), L, h, gaps, busy, _free_runs(L, gaps, 0.31),
					type, k, district, building_index + int(absf(a.x + a.y)), col_wall)
		# ---- ceiling lights (read through doors and windows at night)
		var nl := 1 if w * d < 90.0 else 2
		g.use("steel")
		for i in nl:
			var lx := 0.0 if nl == 1 else (-0.25 + 0.5 * i) * w
			g.box(Transform3D(Basis(), Vector3(lx, h - 0.06, 0)), Vector3(1.8, 0.08, 0.42), Color(0.18, 0.18, 0.18))
			gbox(bt * Transform3D(Basis(), Vector3(lx, h - 0.13, 0)), Vector3(1.5, 0.06, 0.24), Color(1.0, 0.86, 0.62))
		if map_id == "rustfield":
			Workshops.roof_return(rg, district, type, w, d, h, building_index)
		# ---- roof clutter: vent pipes, a chimney or skylight, an antenna
		rg.use("steel")
		for i in dr.randi_range(1, 3):
			rg.cyl(Transform3D(Basis(), Vector3(dr.randf_range(-w * 0.35, w * 0.35), h + 0.7, dr.randf_range(-d * 0.35, d * 0.35))), 0.12, 0.12, 0.8, Color(0.4, 0.4, 0.41), 6)
		if type == "house":
			var cx := dr.randf_range(-w * 0.3, w * 0.3)
			rg.use("brick")
			rg.box(Transform3D(Basis(), Vector3(cx, h + 1.1, -d * 0.25)), Vector3(0.8, 1.6, 0.8), Color(0.45, 0.25, 0.2))
			rg.box(Transform3D(Basis(), Vector3(cx, h + 1.95, -d * 0.25)), Vector3(0.95, 0.12, 0.95), Color(0.3, 0.3, 0.3))
		if dr.randf() < 0.6:
			var ap := Vector3(dr.randf_range(-w * 0.4, w * 0.4), h, dr.randf_range(-d * 0.4, d * 0.4))
			rg.use("steel")
			rg.cyl(Transform3D(Basis(), ap + Vector3(0, 1.6, 0)), 0.03, 0.02, 3.0, Color(0.25, 0.25, 0.25), 4)
			rg.box(Transform3D(Basis(), ap + Vector3(0, 2.6, 0)), Vector3(1.0, 0.04, 0.04), Color(0.25, 0.25, 0.25))
			gbox(bt * Transform3D(Basis(), ap + Vector3(0, 3.12, 0)), Vector3(0.1, 0.1, 0.1), Color(1.0, 0.15, 0.1))

	## Transform at distance s along a wall (from its "a" end), height y,
	## pushed `out` metres along the wall's outward normal.
	func _wxf(bs: Basis, a: Vector2, dir: Vector2, s: float, y: float, out: float) -> Transform3D:
		var m := a + dir * s
		return Transform3D(bs, Vector3(m.x, y, m.y) + bs.z * out)

	## True when position s along a wall is at least `margin` from every gap.
	func _clear_at(L: float, gaps: Array, s: float, margin: float) -> bool:
		for gp in gaps:
			var gc := L * 0.5 + float(gp[0])
			if absf(s - gc) < float(gp[1]) * 0.5 + margin:
				return false
		return true

	## Solid runs [s0, s1] of a wall at height y (gaps covering y removed).
	func _free_runs(L: float, gaps: Array, y: float) -> Array:
		var cuts: Array = []
		for gp in gaps:
			if y > float(gp[2]) - 0.05 and y < float(gp[3]) + 0.25:
				var gc := L * 0.5 + float(gp[0])
				cuts.append([gc - float(gp[1]) * 0.5 - 0.25, gc + float(gp[1]) * 0.5 + 0.25])
		cuts.sort_custom(func(p: Array, q: Array) -> bool: return float(p[0]) < float(q[0]))
		var runs: Array = []
		var cur := 0.2
		for c in cuts:
			if float(c[0]) > cur:
				runs.append([cur, float(c[0])])
			cur = maxf(cur, float(c[1]))
		if cur < L - 0.2:
			runs.append([cur, L - 0.2])
		return runs

	# ======================================================= district props
	## big == true: landmark structures placed before buildings so they always
	## fit; big == false: the fill props placed after buildings.
	func _district_props(big: bool) -> void:
		for d in districts:
			match String(d["style"]):
				"town":
					_town_props(d, big)
				"containers":
					_container_props(d, big)
				"scrapheap":
					_scrap_props(d, big)
				"factory":
					_factory_props(d, big)
			if not big:
				landmark(d["name"], d["center"])
				_district_sign(d)

	func _district_sign(d: Dictionary) -> void:
		var r: Rect2 = d["rect"]
		# sign on the edge nearest the map centre line toward the spawn
		var p := Vector3(r.get_center().x, 0, r.end.y + 3.0)
		if not area_open(p, 2.0) or zone_at(p) != d["zone"]:
			p = Vector3(r.get_center().x, 0, r.position.y - 3.0)
		if not area_open(p, 2.0):
			return
		# Posts sit outside the board's ends and stop inside it, so they never
		# cross the lettering; the name is painted on both faces.
		fam = "steel"
		sbox(xf(p + Vector3(-3.35, 2.1, 0)), Vector3(0.24, 4.2, 0.24), Color(0.25, 0.24, 0.23))
		sbox(xf(p + Vector3(3.35, 2.1, 0)), Vector3(0.24, 4.2, 0.24), Color(0.25, 0.24, 0.23))
		fam = "paint"
		var colmap := {"town": Color(0.2, 0.42, 0.3), "containers": Color(0.2, 0.32, 0.55), "scrapheap": Color(0.55, 0.32, 0.12), "factory": Color(0.42, 0.42, 0.44)}
		vbox(xf(p + Vector3(0, 3.6, 0)), Vector3(6.4, 1.6, 0.2), tint(colmap.get(d["style"], Color(0.4, 0.4, 0.4)), d["zone"]))
		fam = "steel"
		vbox(xf(p + Vector3(0, 4.45, 0)), Vector3(6.94, 0.12, 0.26), Color(0.25, 0.24, 0.23))   # top cap rail
		mark_rect(p.x, p.z, 3.6, 0.8, SOLID)
		SignKit.on_board(root, xf(p + Vector3(0, 3.6, 0)), Vector2(6.4, 1.6), 0.2, String(d["name"]).to_upper(),
			{"name": "Sign_" + String(d["name"]).replace(" ", "_"), "font_size": 64, "pixel": 0.01, "outline": 8, "back": true})

	func _rand_in(r: Rect2, inset: float) -> Vector3:
		return Vector3(rf(r.position.x + inset, r.end.x - inset), 0, rf(r.position.y + inset, r.end.y - inset))

	# ---- town
	func _town_props(d: Dictionary, big: bool) -> void:
		var r: Rect2 = d["rect"]
		var zid: String = d["zone"]
		if big:
			for attempt in 60:
				var p := _rand_in(r, 12)
				if rect_ok(p.x, p.z, 5, 5):
					_water_tower(p, d)
					break
			return
		# street lamps + parked cars along streets
		for sx in d["xs"]:
			var z := r.position.y + 8.0
			var side := 1.0
			while z < r.end.y - 8.0:
				_lamp(Vector3(float(sx) + side * 5.0, 0, z), zid)
				side = -side
				z += 18.0
			for k in int(r.size.y / 26.0):
				var p := Vector3(float(sx) + pick([-6.2, 6.2]), 0, rf(r.position.y + 6, r.end.y - 6))
				if rect_ok(p.x, p.z, 1.4, 2.6):
					_car(p, PI * 0.5 + pick([0.0, PI]), false)
		for sz in d["zs"]:
			var x := r.position.x + 8.0
			var side := 1.0
			while x < r.end.x - 8.0:
				_lamp(Vector3(x, 0, float(sz) + side * 5.0), zid)
				side = -side
				x += 18.0
			for k in int(r.size.x / 26.0):
				var p := Vector3(rf(r.position.x + 6, r.end.x - 6), 0, float(sz) + pick([-6.2, 6.2]))
				if rect_ok(p.x, p.z, 2.6, 1.4):
					_car(p, pick([0.0, PI]), false)
		# dumpsters, fences
		for k in int(r.get_area() / 900.0):
			var p := _rand_in(r, 4)
			if rect_ok(p.x, p.z, 1.6, 1.6):
				var rot: float = pick([0.0, PI * 0.5])
				fam = "paint"
				sbox(xf(p + Vector3(0, 0.75, 0), rot), Vector3(2.2, 1.5, 1.3), jit(Color(0.2, 0.38, 0.25)))
				vbox(xf(p + Vector3(0, 1.55, 0), rot, 0.0, 0.1), Vector3(2.3, 0.1, 1.4), Color(0.15, 0.25, 0.18))
				if map_id == "rustfield":
					Streets.bin_trim(geo(p), xf(p, rot))
				mark_rect(p.x, p.z, 1.6, 1.6, SOLID)
				obstacle(p, 1.4)

	func _lamp(p: Vector3, zid: String) -> void:
		if cell(p.x, p.z) == SOLID or cell(p.x, p.z) == BRIDGE or cell(p.x, p.z) == RESERVED or in_keep(p, 1.0):
			return   # (RESERVED: never in a door apron)
		for b in info["buildings"]:
			if (b["center"] as Vector3).distance_to(p) < 30.0:
				for dw in b["doors"]:
					if (dw as Vector3).distance_to(p) < 4.0:
						return   # nor in front of a door that faces the street
		mark_rect(p.x, p.z, 0.4, 0.4, SOLID)   # so no building puts its door against the post
		fam = "steel"
		sbox(xf(p + Vector3(0, 3.0, 0)), Vector3(0.22, 6.0, 0.22), Color(0.22, 0.22, 0.24))
		vbox(xf(p + Vector3(0, 5.9, 0)), Vector3(1.2, 0.14, 0.14), Color(0.22, 0.22, 0.24))
		if map_id == "rustfield":
			street_lamps.append(p)
			Streets.lamp(geo(p), p)
		gbox(xf(p + Vector3(0.5, 5.75, 0)), Vector3(0.45, 0.16, 0.3), Color(1.0, 0.82, 0.45) if zid == "outer" else Color(1.0, 0.35, 0.2))

	func _water_tower(p: Vector3, d: Dictionary) -> void:
		var c := Color(0.42, 0.44, 0.46)
		fam = "steel"
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				sbox(xf(p + Vector3(sx * 3.0, 7.5, sz * 3.0)), Vector3(0.45, 15.0, 0.45), c)
		for y in [4.0, 9.0, 14.0]:
			vbox(xf(p + Vector3(0, y, 3.0)), Vector3(6.2, 0.2, 0.2), c)
			vbox(xf(p + Vector3(0, y, -3.0)), Vector3(6.2, 0.2, 0.2), c)
			vbox(xf(p + Vector3(3.0, y, 0)), Vector3(0.2, 0.2, 6.2), c)
			vbox(xf(p + Vector3(-3.0, y, 0)), Vector3(0.2, 0.2, 6.2), c)
		var tank := tint(Color(0.62, 0.6, 0.52), d["zone"])
		fam = "paint"
		vcyl(xf(p + Vector3(0, 17.5, 0)), 4.4, 4.4, 5.0, tank, 16)
		fam = "rust"
		vcyl(xf(p + Vector3(0, 21.0, 0)), 4.6, 0.3, 2.0, Color(0.35, 0.25, 0.2), 16)
		fam = "paint"
		vcyl(xf(p + Vector3(0, 16.0, 0)), 4.5, 4.5, 0.6, tank.darkened(0.3), 16)
		gbox(xf(p + Vector3(0, 22.1, 0)), Vector3(0.4, 0.4, 0.4), Color(1.0, 0.1, 0.05))
		# The district's name, painted straight on the tank, front and back.
		var words := String(d["name"]).to_upper().replace(" ", "\n")
		for side in 2:
			SignKit.on_drum(root, xf(p + Vector3(0, 18.1, 0)) * Transform3D(Basis(Vector3.UP, PI * side), Vector3.ZERO), 4.4, Vector2(6.6, 2.9), words,
				{"name": "TowerName_%s_%d" % [String(d["name"]).replace(" ", "_"), side], "color": Color(0.17, 0.2, 0.22)})
		if map_id == "rustfield":
			Roadside.water_tower(geo(p), p, d["name"])
		mark_rect(p.x, p.z, 4.0, 4.0, SOLID)
		obstacle(p, 4.0)
		landmark(String(d["name"]) + " Water Tower", p)

	# ---- containers
	func _container_props(d: Dictionary, big: bool) -> void:
		var r: Rect2 = d["rect"]
		if big:
			for gi in 2:
				for attempt in 40:
					var p := _rand_in(r, 16)
					if rect_ok(p.x, p.z, 11, 6, true):
						_gantry(p, d, gi)
						break
			return
		var port := RustfieldPort.new() if map_id == "rustfield" else null
		var inner := r.grow(-5)
		var z := inner.position.y + 1.0
		while z < inner.end.y - 3.0:
			var x := inner.position.x + rf(0, 4)
			while x < inner.end.x - 6.5:
				if chance(0.16):
					x += rf(4.0, 9.0)
					continue
				var cross := chance(0.12)
				var L := 12.2 if (not cross and chance(0.7)) else 6.1
				var sx := 2.5 if cross else L
				var sz := L if cross else 2.5
				var c := Vector3(x + sx * 0.5, 0, z + sz * 0.5)
				if rect_ok(c.x, c.z, sx * 0.5 + 0.2, sz * 0.5 + 0.2):
					var stack := 1
					var roll := rng.randf()
					if roll < 0.06:
						stack = 3
					elif roll < 0.36:
						stack = 2
					_container(c, PI * 0.5 if cross else 0.0, L, stack, d["zone"], port)
					x += sx + rf(0.3, 3.0)
				else:
					x += 2.5
			z += rf(8.5, 10.0)

		if port:
			port.build_doors(root, _Geo.new(), mat_w)

	func _container(c: Vector3, rot: float, L: float, stack: int, zid: String, port: RustfieldPort = null) -> void:
		fam = "corrugated"
		var modelled := ShippingContainers.available() and ShippingContainers.STEMS.has(L)
		for i in stack:
			var col := tint(jit(pick(CONTAINER_COLS), 0.08), zid)   # drawn either way: the layout must not change
			if port:
				# Faded flanks echo the weathered port freight's painted steel.
				col = col.lerp(Color("75624d"), 0.34)
			var off := Vector3(rf(-0.25, 0.25), 0, rf(-0.15, 0.15)) if i > 0 else Vector3.ZERO
			var ry := rot + (rf(-0.06, 0.06) if i > 0 else 0.0)
			var t := xf(c + off + Vector3(0, 1.3 + i * 2.6, 0), ry)
			if modelled:
				shipping.add(t, L, zid)
				if port and i == 0:
					Freight.port(self, t, L, false)
				continue
			vbox(t, Vector3(L, 2.6, 2.44), col)
			if port:
				port.add_door(t, L)
				if i == 0:
					Freight.port(self, t, L)
			# ribs and end frames
			var bs := t.basis
			for k in [-1.0, 1.0]:
				vbox(Transform3D(bs, t.origin + bs * Vector3(k * (L * 0.5 - 0.06), 0, 0)), Vector3(0.14, 2.64, 2.5), col.darkened(0.35))
			var nr := int(L / 1.6)
			for k in range(1, nr):
				var ox := -L * 0.5 + L * float(k) / float(nr)
				vbox(Transform3D(bs, t.origin + bs * Vector3(ox, 0, 0)), Vector3(0.12, 2.5, 2.5), col.darkened(0.12))
		col_box(xf(c + Vector3(0, 1.3 * stack, 0), rot), Vector3(L, 2.6 * stack, 2.44))
		var hx := (L * 0.5 if absf(sin(rot)) < 0.5 else 1.25) + 0.3
		var hz := (1.25 if absf(sin(rot)) < 0.5 else L * 0.5) + 0.3
		mark_rect(c.x, c.z, hx, hz, SOLID)
		obstacle(c, L * 0.5)

	func _gantry(p: Vector3, d: Dictionary, idx: int) -> void:
		var y := Color(0.86, 0.62, 0.1)
		for sx in [-1.0, 1.0]:
			fam = "paint"
			for sz in [-1.0, 1.0]:
				sbox(xf(p + Vector3(sx * 10.0, 9.0, sz * 4.5)), Vector3(1.0, 18.0, 1.0), y)
				mark_rect(p.x + sx * 10.0, p.z + sz * 4.5, 1.0, 1.0, SOLID)
			vbox(xf(p + Vector3(sx * 10.0, 18.5, 0)), Vector3(1.2, 1.2, 10.2), y.darkened(0.1))
			fam = "concrete"
			vbox(xf(p + Vector3(sx * 10.0, 1.0, 0)), Vector3(1.6, 1.0, 10.6), Color(0.25, 0.25, 0.25))
		fam = "paint"
		for sz in [-1.0, 1.0]:
			vbox(xf(p + Vector3(0, 19.6, sz * 4.5)), Vector3(22.0, 1.6, 1.2), y)
		fam = "steel"
		var trolley_x := rf(-6, 6)
		vbox(xf(p + Vector3(trolley_x, 18.0, 0)), Vector3(3.0, 2.0, 9.4), Color(0.3, 0.3, 0.32))
		if map_id == "rustfield":
			RustfieldPort.dress_gantry(chunk(p)["geo"], p, trolley_x, idx)
		gbox(xf(p + Vector3(0, 20.6, 0)), Vector3(0.5, 0.4, 0.5), Color(1.0, 0.1, 0.05))
		mark_rect(p.x, p.z, 11.0, 6.0, RESERVED, true)
		landmark(String(d["name"]) + (" Gantry" if idx == 0 else " Gantry %d" % (idx + 1)), p)

	# ---- scrapheap
	func _scrap_props(d: Dictionary, big: bool) -> void:
		var r: Rect2 = d["rect"]
		var zid: String = d["zone"]
		if big:
			var cranes := 0
			for attempt in 80:
				if cranes >= 2:
					break
				var p := _rand_in(r, 14)
				if rect_ok(p.x, p.z, 2.5, 2.5):
					_tower_crane(p, d, cranes)
					cranes += 1
			return
		var heaps := clampi(int(r.get_area() / 1300.0), 4, 14)
		var made := 0
		for attempt in heaps * 12:
			if made >= heaps:
				break
			var rad := rf(6.0, 12.0)
			var p := _rand_in(r, rad + 2)
			if rect_ok(p.x, p.z, rad * 0.9, rad * 0.9):
				_junk_mound(p, rad, zid)
				made += 1
		for k in int(r.get_area() / 1100.0):
			var p := _rand_in(r, 4)
			if rect_ok(p.x, p.z, 2.8, 2.8):
				if chance(0.2):
					_bus(p, rf(0, TAU), zid)
				else:
					_car(p, rf(0, TAU), true)
		# corrugated fence runs
		for k in int(r.get_area() / 2500.0):
			var p := _rand_in(r, 8)
			var rot: float = pick([0.0, PI * 0.5])
			var L := rf(8, 16)
			var hx := L * 0.5 if rot == 0.0 else 0.6
			var hz := 0.6 if rot == 0.0 else L * 0.5
			if rect_ok(p.x, p.z, hx, hz):
				var n := int(L / 2.0)
				fam = "corrugated"
				for i in n:
					var o := Vector3(-L * 0.5 + 1.0 + i * 2.0, 0, 0).rotated(Vector3.UP, rot)
					var hh := rf(2.2, 3.0)
					# dug in, so a leaning sheet shows no gap (Tyler 12-24)
					vbox(xf(p + o + Vector3(0, hh * 0.5 - 0.1, 0), rot, 0.0, rf(-0.05, 0.05)), Vector3(2.02, hh, 0.12), tint(jit(pick(RUST)), zid))
				col_box(xf(p + Vector3(0, 1.3, 0), rot), Vector3(L, 2.6, 0.3))
				mark_rect(p.x, p.z, hx, hz, SOLID)
				obstacle(p, L * 0.5)

	func _junk_mound(p: Vector3, rad: float, zid: String) -> void:
		var H := rad * rf(0.5, 0.75)
		var layers := 4
		fam = "rust"
		for k in layers:
			var rk := rad * (1.0 - float(k) / 4.6)
			var y := H * float(k) / float(layers)
			var pieces := 6 + (layers - k) * 2
			for i in pieces:
				var a := rf(0, TAU)
				var dist := rf(0, rk * 0.6)
				var sz := Vector3(rf(rk * 0.35, rk * 0.75), rf(H * 0.25, H * 0.42), rf(rk * 0.3, rk * 0.6))
				var pp := p + Vector3(cos(a) * dist, y + sz.y * 0.4, sin(a) * dist)
				var t := xf(pp, rf(0, TAU), rf(-0.25, 0.25), rf(-0.25, 0.25))
				if k == 0:
					t = _settle(t, sz, 0.0, 0.15)
				var col := tint(jit(pick(RUST), 0.12), zid)
				if map_id == "rustfield":
					preload("res://scripts/deploy/rustfield_spoil.gd").bale(self, t, sz, col, i + k, dist > 0.33 * rk or k == 3)
				else:
					vbox(t, sz, col)
			col_box(xf(p + Vector3(0, y + H / float(layers) * 0.5, 0), rf(0, TAU)), Vector3(rk * 1.3, H / float(layers), rk * 1.3))
		# a few recognisable bits poking out
		fam = "rubber"
		for i in 3:
			var a := rf(0, TAU)
			var pp := p + Vector3(cos(a) * rad * 0.5, H * 0.5, sin(a) * rad * 0.5)
			var poke := xf(pp, rf(0, TAU), PI * 0.5, 0.0)
			if WorldProps.has("tyre"):
				world_props.add("tyre", poke * Transform3D(Basis.from_scale(Vector3.ONE * 1.75), Vector3.ZERO))
			else:
				vcyl(poke, 0.6, 0.6, 0.5, Color(0.08, 0.08, 0.08), 10)
		mark_rect(p.x, p.z, rad * 0.9, rad * 0.9, SOLID)
		obstacle(p, rad * 0.85)

	# Measured on the models from tools/blender/build_car.py.
	const CAR_WHEELS := [Vector3(-1.35, 0, -0.78), Vector3(-1.35, 0, 0.78), Vector3(1.35, 0, -0.78), Vector3(1.35, 0, 0.78)]
	const CAR_HULL := Vector3(2.10, 0.22, 0.82)   # its underside corner
	const CAR_WHEEL_R := 0.34

	## How a wreck lies: down on the wheels it still has and the corners of its
	## hull, never tilted in the air (Tyler 12-24). That is the three points
	## with everything else above them and the middle of the car between them.
	static func _car_rest(missing: Array[bool]) -> Transform3D:
		var feet := PackedVector3Array()
		for i in 4:
			var wheel: Vector3 = CAR_WHEELS[i]
			if not missing[i]:
				feet.append(wheel)
			feet.append(Vector3(signf(wheel.x) * CAR_HULL.x, CAR_HULL.y, signf(wheel.z) * CAR_HULL.z))
		for a in feet.size():
			for b in range(a + 1, feet.size()):
				for c in range(b + 1, feet.size()):
					var up := (feet[b] - feet[a]).cross(feet[c] - feet[a]).normalized()
					if absf(up.y) < 0.5:
						continue
					up *= signf(up.y)
					var lowest := true
					for f in feet:
						lowest = lowest and up.dot(f - feet[a]) > -0.001
					if lowest and Geometry2D.point_is_inside_triangle(Vector2.ZERO, Vector2(feet[a].x, feet[a].z),
							Vector2(feet[b].x, feet[b].z), Vector2(feet[c].x, feet[c].z)):
						var level := Basis(Quaternion(up, Vector3.UP))
						return Transform3D(level, Vector3(0, -(level * feet[a]).y - 0.03, 0))
		return Transform3D()

	func _car(p: Vector3, rot: float, wrecked: bool) -> void:
		var col := jit(pick(CAR_COLS), 0.1)
		var paint := col.lerp(Color(0.52, 0.45, 0.38), 0.22 if wrecked else 0.0)   # sun and dust: the model has its own rust
		if wrecked:
			col = col.lerp(Color(0.4, 0.25, 0.15), rf(0.3, 0.7))
		var t := xf(p, rot)
		var missing: Array[bool] = [false, false, false, false]
		if wrecked:
			rng.randf()   # two spare rolls keep every seed's layout
			rng.randf()
			for i in 4:
				missing[i] = chance(0.25)
			t *= _car_rest(missing)
		var bs := t.basis
		if map_id == "rustfield" and not wrecked:
			Workshops.pickup(geo(p), t, col)
			fam = "steel"
		elif _car_model(t, paint, wrecked, missing):
			pass
		else:
			fam = "rust" if wrecked and drng.randf() < 0.5 else "paint"
			vbox(Transform3D(bs, p + bs * Vector3(0, 0.75, 0)), Vector3(4.4, 0.9, 2.0), col)
			vbox(Transform3D(bs, p + bs * Vector3(-0.3, 1.55, 0)), Vector3(2.3, 0.75, 1.8), col.darkened(0.12))
			fam = "glass"
			vbox(Transform3D(bs, p + bs * Vector3(0.55, 1.55, 0)), Vector3(0.1, 0.62, 1.66), Color(0.18, 0.24, 0.28))
			_car_detail(p, bs, col, wrecked)
			if map_id == "rustfield" and wrecked:
				var ch := chunk(p)
				if not ch.has("wreck_poses"):
					ch.wreck_poses = []
				ch.wreck_poses.append(t)
			for i in 4:
				if not missing[i]:
					var sx: float = CAR_WHEELS[i].x
					var sz: float = CAR_WHEELS[i].z
					fam = "rubber"
					vcyl(Transform3D(bs * Basis(Vector3.RIGHT, PI * 0.5), p + bs * Vector3(sx, 0.38, sz)), 0.38, 0.38, 0.3, Color(0.07, 0.07, 0.07), 8)
					fam = "steel"
					vcyl(Transform3D(bs * Basis(Vector3.RIGHT, PI * 0.5), p + bs * Vector3(sx, 0.38, sz * 1.17)), 0.22, 0.22, 0.04, Color(0.5, 0.5, 0.52) if not wrecked else Color(0.35, 0.22, 0.14), 8)
		if map_id == "rustfield" and not wrecked:
			col_box(Transform3D(Basis(Vector3.UP, rot), p + Vector3(0, 0.95, 0)), Vector3(4.4, 1.9, 2.0))   # the pickup
		else:
			# Body, then cabin: shots pass over the bonnet, not through a box.
			var flat := Basis(Vector3.UP, rot)
			col_box(Transform3D(flat, p + Vector3(0, 0.46, 0)), Vector3(4.24, 0.92, 1.66))
			col_box(Transform3D(flat, p + flat * Vector3(-0.3, 1.14, 0)), Vector3(1.9, 0.52, 1.34))
		mark_rect(p.x, p.z, 2.4, 2.4, SOLID)
		obstacle(p, 2.3)

	## The hand-modelled wreck and its wheels. False when they are not in the
	## build: _car() then draws the old shape.
	func _car_model(t: Transform3D, col: Color, wrecked: bool, missing: Array[bool]) -> bool:
		if not (WorldProps.has("car_sedan") and WorldProps.has("car_hatch") and WorldProps.has("wheel")):
			return false
		# As many decoration rolls as the old shape used, so nothing after it moves.
		var rolls := []
		for i in (20 if wrecked else 0):
			rolls.append(drng.randf())
		var pose := t
		var hatch: bool = (fposmod(t.origin.x * 0.37 + t.origin.z * 0.71, 1.0) if rolls.is_empty() else rolls[1]) < 0.45
		world_props.add("car_hatch" if hatch else "car_sedan", pose, col)
		for i in 4:
			if missing[i]:
				continue
			var hub: Vector3 = CAR_WHEELS[i] + Vector3(0, CAR_WHEEL_R, 0)
			var out := signf(hub.z)
			# The wheel model's axle is +Y, its face outward. Front wheels are
			# left turned the way the last driver had them.
			var steer: Basis = Basis(Vector3.UP, (rolls[2] - 0.5) * 0.7) if wrecked and hub.x > 0 else Basis()
			var spin: Basis = Basis(Vector3.RIGHT, PI * 0.5 * out) * Basis(Vector3.UP, i * 1.7 + (rolls[3] * TAU if wrecked else 0.0))
			world_props.add("wheel", pose * Transform3D(steer * spin, hub))
		return true

	## Car body detail: bumpers, lights, side windows, door seams, mirrors,
	## and rust or a cracked windscreen on wrecks. Visual only.
	func _car_detail(p: Vector3, bs: Basis, col: Color, wrecked: bool) -> void:
		var chrome := Color(0.55, 0.56, 0.58) if not wrecked else Color(0.38, 0.3, 0.24)
		var body_fam := fam if fam != "glass" else "paint"
		for sx in [-1.0, 1.0]:
			fam = "steel"
			vbox(Transform3D(bs, p + bs * Vector3(sx * 2.24, 0.5, 0)), Vector3(0.12, 0.22, 2.04), chrome)   # bumpers
			for sz in [-0.7, 0.7]:
				var lc := Color(0.9, 0.88, 0.78) if sx > 0 else Color(0.7, 0.1, 0.08)
				if wrecked and drng.randf() < 0.4:
					lc = Color(0.08, 0.08, 0.08)
				fam = "glass"
				vbox(Transform3D(bs, p + bs * Vector3(sx * 2.21, 0.92, sz)), Vector3(0.04, 0.16, 0.36), lc)
		for sz in [-1.0, 1.0]:
			fam = "glass"
			vbox(Transform3D(bs, p + bs * Vector3(-0.3, 1.58, sz * 0.91)), Vector3(2.0, 0.5, 0.02), Color(0.16, 0.2, 0.24))   # side windows
			fam = "paint"
			vbox(Transform3D(bs, p + bs * Vector3(-0.15, 1.58, sz * 0.915)), Vector3(0.08, 0.52, 0.02), col.darkened(0.2))   # B pillar
			vbox(Transform3D(bs, p + bs * Vector3(-0.15, 0.78, sz * 1.005)), Vector3(0.03, 0.75, 0.02), col.darkened(0.35))   # door seam
			vbox(Transform3D(bs, p + bs * Vector3(0.75, 1.3, sz * 1.08)), Vector3(0.1, 0.1, 0.16), col.darkened(0.15))   # mirror
			fam = "steel"
			vbox(Transform3D(bs, p + bs * Vector3(0.2, 1.0, sz * 1.005)), Vector3(0.18, 0.04, 0.02), chrome)   # handle
		if wrecked:
			fam = "rust"
			for i in 3:
				vbox(Transform3D(bs, p + bs * Vector3(drng.randf_range(-1.8, 1.8), drng.randf_range(0.5, 1.1), 1.002 * (1.0 if drng.randf() < 0.5 else -1.0))), Vector3(drng.randf_range(0.3, 0.8), drng.randf_range(0.2, 0.4), 0.02), Color(0.42, 0.24, 0.13))
			fam = "glass"
			vbox(Transform3D(bs, p + bs * Vector3(0.6, 1.6, 0)), Vector3(0.02, 0.5, 1.4), Color(0.55, 0.6, 0.62))   # crazed glass
		fam = body_fam

	## The free spot nearest to `at` for something `r` wide in a group around
	## `middle`: drums and tyre stacks touch, they never share the same space.
	func _beside(at: Vector3, middle: Vector3, r: float, placed: Array) -> Vector3:
		var best := at
		var found := false
		for ring in 16:
			for step in (1 if ring == 0 else 16):
				var q := at + Vector3(ring * 0.13, 0, 0).rotated(Vector3.UP, step * TAU / 16.0 + ring * 0.2)
				var free := Vector2(q.x - middle.x, q.z - middle.z).length() < 2.05
				for other: Vector3 in placed:
					free = free and Vector2(q.x - other.x, q.z - other.y).length() >= r + other.z
				if free:
					best = q
					found = true
					break
			if found:
				break
		placed.append(Vector3(best.x, best.z, r))
		return best

	## The tyre model is a car tyre; the yard's loose ones are off trucks.
	const TYRE_SCALE := 1.55

	## A tyre left lying on the ground, or stood up and half sunk. On a slope it
	## lies flat against the hill, and only where the hill can hold it.
	func _loose_tyre(p: Vector3, old: Transform3D, cv: int) -> void:
		var pose := Transform3D(old.basis, p + Vector3(0, 0.15, 0))
		if absf(old.basis.y.y) < 0.1:
			pose.origin.y = p.y + 0.36
		if cv == SLOPE:
			if not Ridges.tire_fits(self, p, old.basis.x):
				return
			var bed: Variant = _lie(p, Basis(Vector3.UP, old.basis.get_euler().y), Vector3(1.0, 0.3, 1.0))
			if bed == null:
				return
			pose = bed
		world_props.add("tyre", pose * Transform3D(Basis.from_scale(Vector3.ONE * 1.45), Vector3.ZERO))

	## Barrel rims, lid and a stripe band (t = barrel centre, axis local Y).
	func _barrel(t: Transform3D, bc: Color) -> void:
		var color := jit(bc, 0.12)
		if WorldProps.has("drum"):
			drng.randf()   # the old drum's stripe roll
			world_props.add("drum", t * Transform3D(Basis(Vector3.UP, t.origin.x * 5.3 + t.origin.z * 3.1), Vector3.ZERO), color.lerp(Color(0.40, 0.34, 0.28), 0.2))
			return
		if map_id == "rustfield":
			var ch := chunk(t.origin)
			if not ch.has("drum_poses"):
				ch.drum_poses = []
			ch.drum_poses.append(t)
			Streets.drum(ch.geo, t, color, drng.randf() < 0.4)
			return
		fam = "paint"
		vcyl(t, 0.45, 0.45, 1.25, color, 10)
		for y in [-0.6, -0.2, 0.2, 0.6]:
			vcyl(Transform3D(t.basis, t.origin + t.basis * Vector3(0, y, 0)), 0.465, 0.465, 0.05, bc.darkened(0.3), 10)
		vcyl(Transform3D(t.basis, t.origin + t.basis * Vector3(0, 0.63, 0)), 0.4, 0.4, 0.02, bc.darkened(0.15), 10)
		fam = "steel"
		vcyl(Transform3D(t.basis, t.origin + t.basis * Vector3(0.22, 0.65, 0)), 0.06, 0.06, 0.04, Color(0.3, 0.3, 0.3), 6)   # bung
		fam = "paint"
		if drng.randf() < 0.4:
			vcyl(Transform3D(t.basis, t.origin), 0.458, 0.458, 0.22, Color(0.92, 0.75, 0.12) if bc.r < 0.7 else Color(0.1, 0.1, 0.1), 10)

	func _bus(p: Vector3, rot: float, zid: String) -> void:
		var col := tint(Color(0.7, 0.55, 0.15).lerp(Color(0.4, 0.25, 0.15), rf(0.2, 0.6)), zid)
		# No wheels left: the hull lies in the dirt, one end deeper than the other.
		var hull := Vector3(9.0, 2.6, 2.5)
		var t := _settle(xf(p + Vector3(0, 1.5, 0), rot, 0.0, rf(-0.1, 0.1) * 0.4), hull, 0.0, 0.0)
		fam = "rust"
		vbox(t, hull, col)
		fam = "glass"
		for k in 5:
			vbox(Transform3D(t.basis, t.origin + t.basis * Vector3(-3.6 + k * 1.8, 0.5, 0)), Vector3(1.3, 0.8, 2.56), Color(0.15, 0.18, 0.2))
		col_box(xf(p + Vector3(0, 1.5, 0), rot), Vector3(9.0, 3.0, 2.5))
		mark_rect(p.x, p.z, 4.8, 4.8, SOLID)
		obstacle(p, 4.6)

	func _tower_crane(p: Vector3, d: Dictionary, idx: int) -> void:
		var y := Color(0.88, 0.66, 0.12)
		var H := rf(24.0, 30.0)
		var hw := 0.9
		fam = "paint"
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				vbox(xf(p + Vector3(sx * hw, H * 0.5, sz * hw)), Vector3(0.22, H, 0.22), y)
		var yy := 2.0
		while yy < H:
			vbox(xf(p + Vector3(0, yy, hw)), Vector3(hw * 2, 0.14, 0.14), y)
			vbox(xf(p + Vector3(0, yy, -hw)), Vector3(hw * 2, 0.14, 0.14), y)
			vbox(xf(p + Vector3(hw, yy, 0)), Vector3(0.14, 0.14, hw * 2), y)
			vbox(xf(p + Vector3(-hw, yy, 0)), Vector3(0.14, 0.14, hw * 2), y)
			yy += 3.0
		col_box(xf(p + Vector3(0, H * 0.5, 0)), Vector3(hw * 2 + 0.2, H, hw * 2 + 0.2))
		fam = "concrete"
		vbox(xf(p + Vector3(0, 0.6, 0)), Vector3(4.0, 1.2, 4.0), Color(0.4, 0.4, 0.4))
		fam = "paint"
		col_box(xf(p + Vector3(0, 0.6, 0)), Vector3(4.0, 1.2, 4.0))
		var ang := rf(0, TAU)
		var fwd := Vector3(cos(ang), 0, -sin(ang))
		var jl := 30.0
		var jc := p + fwd * (jl * 0.5 - 8.0) + Vector3(0, H + 0.8, 0)
		vbox(xf(jc, ang), Vector3(jl, 1.4, 1.4), y)
		vbox(xf(p - fwd * 7.0 + Vector3(0, H + 0.2, 0), ang), Vector3(3.0, 2.2, 2.4), Color(0.35, 0.35, 0.36))
		vbox(xf(p + Vector3(0, H + 2.4, 0)), Vector3(0.6, 3.0, 0.6), y)
		vbox(xf(p + fwd * 1.6 + Vector3(0, H - 1.0, 0), ang), Vector3(2.0, 2.0, 2.0), Color(0.25, 0.3, 0.35))
		fam = "steel"
		var hook := p + fwd * rf(10.0, 20.0)
		var hy := rf(7.0, 12.0)
		vbox(xf(hook + Vector3(0, (H + hy) * 0.5, 0)), Vector3(0.08, H - hy, 0.08), Color(0.1, 0.1, 0.1))
		vcyl(xf(hook + Vector3(0, hy - 0.3, 0)), 1.6, 1.6, 0.6, Color(0.2, 0.2, 0.22), 12)
		if map_id == "rustfield":
			Roadside.crane(geo(p), p, hook, hy, idx)
			preload("res://scripts/deploy/rustfield_spoil.gd").crane(self, p, hook, H, hy)
		gbox(xf(p + Vector3(0, H + 4.0, 0)), Vector3(0.4, 0.4, 0.4), Color(1.0, 0.1, 0.05))
		gbox(xf(p + fwd * (jl - 8.5) + Vector3(0, H + 1.7, 0)), Vector3(0.35, 0.35, 0.35), Color(1.0, 0.1, 0.05))
		mark_rect(p.x, p.z, 2.5, 2.5, SOLID)
		obstacle(p, 2.2)
		landmark(String(d["name"]) + (" Crane" if idx == 0 else " Crane %d" % (idx + 1)), p)

	# ---- factory
	func _factory_props(d: Dictionary, big: bool) -> void:
		var r: Rect2 = d["rect"]
		var zid: String = d["zone"]
		if not big:
			_factory_fill(d)
			return
		var stacks := 0
		var vault_stacks := PackedVector3Array()
		for attempt in 120:
			if stacks >= 3:
				break
			var p := _rand_in(r, 10)
			if rect_ok(p.x, p.z, 4.5, 4.5):
				_smokestack(p, d, stacks)
				if map_id == "rustfield" and d.name == "Vault Works":
					vault_stacks.append(p)
				stacks += 1
		# one big solid foundry hall (non-enterable) as a district landmark
		for attempt in 40:
			var p := _rand_in(r, 22)
			var hw := rf(14, 18)
			var hd := rf(9, 12)
			if rect_ok(p.x, p.z, hw + 1, hd + 1):
				var c := tint(Color(0.38, 0.36, 0.34), zid)
				fam = "concrete"
				sbox(xf(p + Vector3(0, 6.0, 0)), Vector3(hw * 2, 12.0, hd * 2), c)
				var teeth := int(hw * 2 / 6.0)
				for k in teeth:
					var tx := -hw + 3.0 + k * 6.0
					fam = "corrugated"
					vbox(xf(p + Vector3(tx, 13.2, 0), 0.0, 0.0, 0.42), Vector3(6.6, 0.4, hd * 2), c.darkened(0.2))
					fam = "glass"
					vbox(xf(p + Vector3(tx + 1.3, 13.2, 0)), Vector3(0.2, 2.6, hd * 2), Color(0.55, 0.65, 0.7))
				fam = "corrugated"
				vbox(xf(p + Vector3(0, 3.0, hd + 0.05)), Vector3(8.0, 6.0, 0.1), Color(0.2, 0.2, 0.22))
				fam = "paint"
				for k in 6:
					vbox(xf(p + Vector3(-3.5 + k * 1.4, 3.0, hd + 0.08)), Vector3(0.1, 6.0, 0.1), Color(0.6, 0.5, 0.1))
				if map_id == "rustfield" and d.name in ["Old Foundry", "Vault Works"]:
					Workshops.hall(geo(p), p, hw, hd, d.name == "Vault Works")
				mark_rect(p.x, p.z, hw + 0.5, hd + 0.5, SOLID)
				obstacle(p, hw)
				landmark(String(d["name"]) + " Hall", p)
				break
		if vault_stacks.size() > 1:
			Freight.connect_stacks(self, vault_stacks, Vector3(r.get_center().x, 0, r.get_center().y))

	func _factory_fill(d: Dictionary) -> void:
		var r: Rect2 = d["rect"]
		var zid: String = d["zone"]
		# tank farms
		for k in ri(2, 4):
			for attempt in 30:
				var p := _rand_in(r, 10)
				if rect_ok(p.x, p.z, 8, 8):
					var n := ri(2, 3)
					for i in n:
						var tr := rf(2.8, 4.2)
						var th := rf(6.0, 11.0)
						var tp := p + Vector3(-4.0 + i * 4.5 if n > 1 else 0.0, 0, rf(-1.5, 1.5))
						tp.x = clampf(tp.x, p.x - 8 + tr, p.x + 8 - tr)
						var col := tint(pick([Color(0.6, 0.6, 0.58), Color(0.62, 0.52, 0.32), Color(0.4, 0.46, 0.42)]), zid)
						fam = "paint"
						vcyl(xf(tp + Vector3(0, th * 0.5, 0)), tr, tr, th, col, 14)
						vcyl(xf(tp + Vector3(0, th + 0.4, 0)), tr, tr * 0.6, 0.8, col.darkened(0.15), 14)
						fam = "steel"
						vbox(xf(tp + Vector3(tr + 0.1, th * 0.5, 0)), Vector3(0.15, th, 0.6), Color(0.25, 0.25, 0.25))
						fam = "paint"
						vbox(xf(tp + Vector3(0, th * 0.55, 0)), Vector3(tr * 2.02, 0.5, tr * 2.02) * Vector3(0.71, 1, 0.71), col.darkened(0.25))
						col_cyl(xf(tp + Vector3(0, th * 0.5, 0)), tr, th)
						obstacle(tp, tr)
					mark_rect(p.x, p.z, 8, 8, SOLID)
					break
		# conveyors on legs
		for k in ri(2, 3):
			for attempt in 30:
				var p := _rand_in(r, 14)
				var along_x := chance(0.5)
				var L := rf(22, 36)
				var hx := L * 0.5 if along_x else 1.4
				var hz := 1.4 if along_x else L * 0.5
				if rect_ok(p.x, p.z, hx, hz, true):
					_conveyor(p, 0.0 if along_x else PI * 0.5, L, zid)
					mark_rect(p.x, p.z, hx, hz, RESERVED, true)
					break
		# pallets / drums near halls handled by cover

	func _smokestack(p: Vector3, d: Dictionary, idx: int) -> void:
		var brick := tint(Color(0.48, 0.28, 0.22), d["zone"])
		fam = "concrete"
		sbox(xf(p + Vector3(0, 2.5, 0)), Vector3(7.0, 5.0, 7.0), brick.darkened(0.2))
		var H := rf(32, 42)
		fam = "brick"
		vcyl(xf(p + Vector3(0, 5.0 + H * 0.5, 0)), 2.6, 1.9, H, brick, 14)
		fam = "paint"
		col_cyl(xf(p + Vector3(0, 5.0 + H * 0.5, 0)), 2.4, H)
		for k in 3:
			var y := 5.0 + H * (0.62 + k * 0.13)
			var rr := lerpf(2.6, 1.9, (y - 5.0) / H) + 0.08
			vcyl(xf(p + Vector3(0, y, 0)), rr, rr, 1.5, Color(0.85, 0.85, 0.82) if k % 2 == 0 else Color(0.75, 0.15, 0.1), 14)
		fam = "steel"
		vcyl(xf(p + Vector3(0, 5.0 + H + 0.3, 0)), 2.1, 2.1, 0.6, Color(0.12, 0.11, 0.1), 14)
		gbox(xf(p + Vector3(2.0, 5.0 + H + 0.9, 0)), Vector3(0.5, 0.5, 0.5), Color(1.0, 0.1, 0.05))
		gbox(xf(p + Vector3(-2.0, 5.0 + H + 0.9, 0)), Vector3(0.5, 0.5, 0.5), Color(1.0, 0.1, 0.05))
		mark_rect(p.x, p.z, 4.0, 4.0, SOLID)
		if map_id == "rustfield" and d.name in ["Old Foundry", "Vault Works"]:
			Workshops.stack(geo(p), p, d.name == "Vault Works")
			Freight.cleanout(geo(p), p, d.name == "Vault Works")
		obstacle(p, 3.6)
		landmark(String(d["name"]) + (" Smokestack" if idx == 0 else " Smokestack %d" % (idx + 1)), p)

	func _conveyor(p: Vector3, rot: float, L: float, zid: String) -> void:
		var t := xf(p + Vector3(0, 4.6, 0), rot)
		var bs := t.basis
		fam = "rubber"
		vbox(t, Vector3(L, 0.35, 1.8), Color(0.12, 0.12, 0.12))
		fam = "paint"
		for s in [-1.0, 1.0]:
			vbox(Transform3D(bs, t.origin + bs * Vector3(0, 0.35, s * 1.0)), Vector3(L, 0.4, 0.15), Color(0.8, 0.6, 0.1))
		var nl := int(L / 6.0) + 1
		fam = "steel"
		for i in nl:
			var lx := -L * 0.5 + L * float(i) / float(nl - 1)
			for s in [-1.0, 1.0]:
				var lp: Vector3 = p + bs * Vector3(lx, 0, s * 0.85)
				sbox(xf(lp + Vector3(0, 2.25, 0), rot), Vector3(0.35, 4.5, 0.35), Color(0.35, 0.35, 0.37))
		fam = "rust"
		for i in int(L / 4.0):
			var ox := -L * 0.5 + 2.0 + i * 4.0
			if chance(0.6):
				vbox(Transform3D(bs, t.origin + bs * Vector3(ox, 0.5, 0)), Vector3(rf(0.6, 1.2), rf(0.4, 0.8), rf(0.6, 1.2)), tint(pick(RUST), zid))

	# ============================================================ wasteland
	const BILLBOARDS := ["LINK IN TODAY!\nSCRAPLINE PILOTS WANTED", "VOLT COLA\nTASTES LIKE A FUSE", "RUST NEVER SLEEPS",
		"BIG BOLT CASINO\nFEEL LUCKY, CHROME?", "NO PILOT? NO PROBLEM.\nREMOTE LINK RIGS", "TURN BACK\nRED YARD AHEAD",
		"SALVAGE = CASH", "DRINK OIL. STAY GREASED."]

	func _wasteland() -> void:
		var bi := 0
		var roads: Array = info["roads"]
		for ri_ in roads.size():
			var rd: Dictionary = roads[ri_]
			var w: float = rd["width"]
			if w < 9.5:
				continue
			var a: Vector3 = rd["from"]
			var b: Vector3 = rd["to"]
			var dvec := b - a
			var L := dvec.length()
			if L < 30.0:
				continue
			var dir := dvec / L
			var perp := Vector3(-dir.z, 0, dir.x)
			var side := 1.0 if ri_ % 2 == 0 else -1.0
			var prev: Variant = null
			var s := 12.0
			while s < L - 8.0:
				var p := a + dir * s + perp * side * (w * 0.5 + 3.5)
				if district_at(p).is_empty() and area_open(p, 1.2) and not in_keep(p, 2.0) and absf(p.z - wall_z) > 6.0:
					p.y = ground_y(p)
					var top := _pylon(p, atan2(-perp.z, perp.x))
					if prev != null and (prev as Array)[0].distance_to(p) < 50.0:
						for k in [-1.0, 1.0]:
							var p0: Vector3 = (prev as Array)[1] + perp * k * 1.4
							var p1: Vector3 = top + perp * k * 1.4
							var mid := (p0 + p1) * 0.5 - Vector3(0, 1.2, 0)
							_cable(p0, mid)
							_cable(mid, p1)
					prev = [p, top]
				else:
					prev = null
				s += 34.0
			# a billboard on some main roads
			if bi < BILLBOARDS.size() and L > 60.0 and chance(0.7):
				for attempt in 6:
					var p := a + dir * rf(20.0, L - 20.0) - perp * side * (w * 0.5 + 9.0)
					if district_at(p).is_empty() and rect_ok(p.x, p.z, 5.0, 2.0, true) and not in_keep(p, 4.0):
						_billboard(p, perp * side, BILLBOARDS[bi], zone_at(p))
						bi += 1
						break
		# camps and craters in open ground
		for zid in ["outer", "red"]:
			var zr := red_rect if zid == "red" else Rect2(-half, wall_z, half * 2.0, half - wall_z)
			var camps := 6 if zid == "outer" else 3
			var made := 0
			for attempt in camps * 30:
				if made >= camps:
					break
				var p := _rand_in(zr, 14)
				if zone_at(p) != zid or not district_at(p).is_empty() or in_keep(p, 8.0):
					continue
				if rect_ok(p.x, p.z, 7.0, 7.0):
					_camp(p, zid)
					made += 1
			for k in (10 if zid == "outer" else 5):
				var p := _rand_in(zr, 10)
				if not district_at(p).is_empty() or not area_open(p, 6.0) or zone_at(p) != zid:
					continue
				var r := rf(3.0, 6.5)
				if TerrainRelief.roughness(info, Rect2(p.x - r, p.z - r, r * 2.0, r * 2.0)) > 0.05:
					continue   # flat ground only
				fam = "dirt"
				geo(p).cyl(xf(p + Vector3(0, 0.02, 0)), r, r, 0.03, Color(0.16, 0.14, 0.12), 14)
				fam = "rock"
				for i in 10:
					var a := TAU * float(i) / 10.0 + rf(-0.2, 0.2)
					vbox(xf(p + Vector3(cos(a) * r, 0.15, sin(a) * r), rf(0, TAU), rf(-0.3, 0.3)), Vector3(rf(0.8, 1.6), rf(0.3, 0.6), rf(0.6, 1.2)), tint(Color(0.34, 0.28, 0.22), zid))

	func _pylon(p: Vector3, rot: float) -> Vector3:
		var c := Color(0.3, 0.28, 0.27)
		fam = "steel"
		sbox(xf(p + Vector3(0, 5.5, 0)), Vector3(0.4, 11.0, 0.4), c)
		vbox(xf(p + Vector3(0, 10.4, 0), rot), Vector3(3.4, 0.25, 0.3), c)
		for k in [-1.4, 1.4]:
			vbox(xf(p + Vector3(0, 10.65, 0) + Vector3(cos(rot), 0, -sin(rot)) * k), Vector3(0.18, 0.3, 0.18), Color(0.55, 0.6, 0.55))
		mark_rect(p.x, p.z, 0.8, 0.8, SOLID)
		return p + Vector3(0, 10.7, 0)

	func _cable(a: Vector3, b: Vector3) -> void:
		var d := b - a
		var L := d.length()
		if L < 0.1:
			return
		var basis := Basis.looking_at(d / L, Vector3.UP)
		fam = "rubber"
		vbox(Transform3D(basis, (a + b) * 0.5), Vector3(0.06, 0.06, L), Color(0.08, 0.08, 0.08))

	func _billboard(p: Vector3, face_dir: Vector3, text: String, zid: String) -> void:
		var rot := atan2(-face_dir.x, -face_dir.z)
		var t := xf(p, rot)
		var bs := t.basis
		fam = "steel"
		for k in [-2.8, 2.8]:
			sbox(Transform3D(bs, p + bs * Vector3(k, 3.5, 0)), Vector3(0.4, 7.0, 0.4), Color(0.28, 0.26, 0.25))
		var bc: Color = tint(pick([Color(0.75, 0.68, 0.5), Color(0.7, 0.3, 0.2), Color(0.3, 0.45, 0.6), Color(0.85, 0.75, 0.2)]), zid)
		fam = "tarp"
		vbox(Transform3D(bs, p + bs * Vector3(0, 7.2, 0)), Vector3(11.0, 4.4, 0.3), bc)
		fam = "steel"
		vbox(Transform3D(bs, p + bs * Vector3(0, 9.5, 0)), Vector3(11.4, 0.25, 0.5), Color(0.2, 0.2, 0.2))
		mark_rect(p.x, p.z, 4.0, 1.2, SOLID)
		# The readable face looks along face_dir (the board's -Z).
		SignKit.on_board(root, Transform3D(bs * Basis(Vector3.UP, PI), p + bs * Vector3(0, 7.2, 0)), Vector2(11.0, 4.4), 0.3, text,
			{"name": "Billboard", "font_size": 72, "pixel": 0.0105, "outline": 10,
			"color": Color(1, 1, 1) if bc.get_luminance() < 0.5 else Color(0.12, 0.1, 0.08),
			"outline_color": Color(0, 0, 0, 0.6) if bc.get_luminance() < 0.5 else Color(1, 1, 1, 0.3)})

	func _camp(p: Vector3, zid: String) -> void:
		# scavenger shack (solid), tarp lean-to, burn barrel, junk
		var rot := rf(0, TAU)
		var t := xf(p, rot)
		var bs := t.basis
		var sc := tint(jit(pick(RUST), 0.1), zid)
		fam = "corrugated"
		sbox(Transform3D(bs, p + bs * Vector3(-2.0, 1.6, 0)), Vector3(4.0, 3.2, 3.6), sc)
		vbox(Transform3D(bs * Basis(Vector3.BACK, 0.12), p + bs * Vector3(-2.0, 3.4, 0)), Vector3(4.6, 0.15, 4.2), sc.darkened(0.25))
		fam = "wood"
		vbox(Transform3D(bs, p + bs * Vector3(-0.1, 1.2, 0.6)), Vector3(0.1, 2.0, 1.2), Color(0.12, 0.1, 0.09))
		fam = "tarp"
		var tarp := tint(pick([Color(0.2, 0.35, 0.55), Color(0.55, 0.4, 0.15), Color(0.3, 0.4, 0.25)]), zid)
		vbox(Transform3D(bs * Basis(Vector3.RIGHT, 0.45), p + bs * Vector3(2.6, 1.6, 0.4)), Vector3(3.6, 0.06, 3.4), tarp)
		fam = "wood"
		for k in [-1.6, 1.6]:
			vbox(Transform3D(bs, p + bs * Vector3(2.6 + k, 1.2, 1.6)), Vector3(0.12, 2.4, 0.12), Color(0.3, 0.25, 0.2))
		var fb := p + bs * Vector3(1.2, 0, -2.6)
		fam = "rust"
		vcyl(xf(fb + Vector3(0, 0.55, 0)), 0.45, 0.45, 1.1, Color(0.2, 0.17, 0.15), 10)
		gbox(xf(fb + Vector3(0, 1.15, 0)), Vector3(0.6, 0.2, 0.6), Color(1.0, 0.5, 0.12))
		col_cyl(xf(fb + Vector3(0, 0.55, 0)), 0.45, 1.1)
		for i in 4:
			var jp := p + bs * Vector3(rf(-4.5, 4.5), 0, rf(2.6, 4.5))
			var jt := xf(jp + Vector3(0, 0.35, 0), rf(0, TAU), rf(-0.3, 0.3))
			var sz := Vector3(rf(0.8, 1.6), 0.7, rf(0.6, 1.2))
			vbox(_settle(jt, sz, 0.0, 0.05), sz, tint(jit(pick(RUST)), zid))
		mark_rect(p.x, p.z, 5.0, 5.0, SOLID)
		obstacle(p, 4.5)

	# ================================================================ cover
	func _cover() -> void:
		var zones: Dictionary = cfg.get("zones", {})
		for zid in ["outer", "red"]:
			var count := int((zones.get(zid, {}) as Dictionary).get("obstacles", 0))
			var zd: Array = []
			for d in districts:
				if d["zone"] == zid:
					zd.append(d)
			var zr := red_rect if zid == "red" else Rect2(-half, wall_z, half * 2.0, half - wall_z)
			var placed := 0
			var tries := 0
			while placed < count and tries < count * 25:
				tries += 1
				var style := ""
				var p: Vector3
				if not zd.is_empty() and chance(0.5):
					var d: Dictionary = pick(zd)
					style = d["style"]
					p = _rand_in(d["rect"], 3)
				else:
					p = _rand_in(zr, 6)
					var dd := district_at(p)
					style = String(dd.get("style", ""))
				if zone_at(p) != zid:
					continue
				var kind: String
				match style:
					"town":
						kind = pickw({"car": 3, "barriers": 3, "lowwall": 2, "barrels": 1, "sandbags": 1, "pallets": 1})
					"containers":
						kind = pickw({"container": 3, "barrels": 2, "pallets": 3, "barriers": 1})
					"scrapheap":
						kind = pickw({"junk": 4, "car": 2, "tires": 2, "barrels": 1})
					"factory":
						kind = pickw({"barrels": 3, "barriers": 2, "lowwall": 2, "pallets": 2, "container": 1})
					_:
						kind = pickw({"junk": 3, "container": 2, "lowwall": 2, "car": 2, "barriers": 2, "sandbags": 1, "barrels": 1, "tires": 1})
				var rad: float = {"container": 6.4, "junk": 3.2, "lowwall": 4.0, "barrels": 2.0, "barriers": 4.2,
					"car": 2.4, "sandbags": 3.0, "tires": 2.2, "pallets": 2.0}[kind]
				if in_keep(p, rad + 1.0):
					continue
				if not rect_ok(p.x, p.z, rad, rad):
					continue
				_cover_piece(kind, p, zid)
				placed += 1

	func _cover_piece(kind: String, p: Vector3, zid: String) -> void:
		var rot := rf(0, TAU)
		match kind:
			"container":
				var rr: float = pick([0.0, PI * 0.5]) + rf(-0.2, 0.2)
				_container(p, rr, pick([6.1, 12.2]) if chance(0.5) else 6.1, 2 if chance(0.2) else 1, zid)
				return
			"car":
				_car(p, rot, true)
				return
			"junk":
				var n := ri(3, 6)
				var heap := []
				fam = "rust"
				for i in n:
					var sz := Vector3(rf(1.0, 2.6), rf(0.6, 1.5), rf(1.0, 2.6))
					var o := Vector3(rf(-1.2, 1.2), 0, rf(-1.2, 1.2))
					var t := xf(p + o + Vector3(0, sz.y * 0.4, 0), rf(0, TAU), rf(-0.3, 0.3), rf(-0.3, 0.3))
					var bed := 0.0
					if i > 2:   # thrown on top of the others
						t.origin = p + o * 0.6
						for under in heap:
							bed = maxf(bed, _box_top(under[0], under[1], t.origin))
						t.origin.y = bed + sz.y * 0.4
					t = _settle(t, sz, bed, 0.1)
					heap.append([t, sz])
					vbox(t, sz, tint(jit(pick(RUST), 0.12), zid))
				fam = "steel"
				for i in 2:   # pipes and a bent rod sticking out of the pile
					var pa := p + Vector3(drng.randf_range(-1.0, 1.0), 0, drng.randf_range(-1.0, 1.0)) * 0.7
					var bs := Basis(Vector3.UP, drng.randf() * TAU) * Basis(Vector3.RIGHT, drng.randf_range(0.6, 1.2))
					pa.y = bs.y.y * 1.1 - 0.12   # foot in the dirt
					vcyl(Transform3D(bs, pa), 0.08, 0.08, 2.2, Color(0.35, 0.3, 0.27), 6)
				col_box(xf(p + Vector3(0, 0.8, 0), rot), Vector3(3.0, 1.6, 3.0))
				col_box(xf(p + Vector3(0, 1.8, 0), rot + 0.6), Vector3(1.8, 0.8, 1.8))
				if map_id == "rustfield":
					preload("res://scripts/deploy/rustfield_runoff.gd").channels(self, p)
			"lowwall":
				var L := rf(5.0, 8.0)
				var c := tint(jit(Color(0.55, 0.53, 0.5)), zid)
				var t := xf(p + Vector3(0, 0.8, 0), rot)
				fam = "block"
				vbox(t, Vector3(L, 1.6, 0.6), c)
				col_box(t, Vector3(L, 1.6, 0.6))
				if map_id == "rustfield":
					Roadside.retaining_wall(self, t, L, c)
				fam = "rust"
				for i in ri(2, 4):
					vbox(Transform3D(t.basis, t.origin + t.basis * Vector3(rf(-L * 0.4, L * 0.4), 1.0, 0)), Vector3(0.08, 0.6, 0.08), Color(0.35, 0.2, 0.12))
				fam = "block"
				if chance(0.5):
					vbox(Transform3D(t.basis, t.origin + t.basis * Vector3(L * 0.5 + 0.6, -0.4, 0.3)), Vector3(1.0, 0.8, 0.8), c.darkened(0.1))
			"barrels":
				var n := ri(3, 7)
				var bc: Color = pick([Color(0.2, 0.32, 0.6), Color(0.6, 0.18, 0.12), Color(0.75, 0.6, 0.12), Color(0.3, 0.38, 0.28), Color(0.45, 0.3, 0.2)])
				var placed := []   # Vector3(x, z, radius)
				for i in n:
					var bp := p + Vector3(rf(-1.4, 1.4), 0, rf(-1.4, 1.4))
					var tipped := chance(0.15)
					bp = _beside(bp, p, 0.80 if tipped else 0.47, placed)
					fam = "paint"
					if tipped:
						var tt := xf(bp + Vector3(0, 0.45, 0), rf(0, TAU), PI * 0.5)
						_barrel(tt, bc)
						fam = "glass"
						vcyl(Transform3D(Basis(), bp + tt.basis.y * 0.9 + Vector3(0, 0.01, 0)), 0.7, 0.7, 0.02, Color(0.06, 0.06, 0.05), 10)   # spill
					else:
						_barrel(xf(bp + Vector3(0, 0.63, 0)), bc)
						col_cyl(xf(bp + Vector3(0, 0.63, 0)), 0.45, 1.25)
			"barriers":
				var n := ri(3, 5)
				var t := xf(p, rot)
				for i in n:
					var o := t.basis * Vector3(-float(n - 1) * 1.05 + i * 2.1, 0, 0)
					var c := tint(Color(0.72, 0.7, 0.66) if i % 2 == 0 else Color(0.78, 0.42, 0.12), zid)
					var pp: Vector3 = p + o
					fam = "concrete"
					vbox(xf(pp + Vector3(0, 0.3, 0), rot), Vector3(2.0, 0.6, 0.9), c)
					vbox(xf(pp + Vector3(0, 0.85, 0), rot), Vector3(2.0, 0.5, 0.45), c)
					for sd in [-1.0, 1.0]:   # reflectors + lifting slot
						var bt2 := xf(pp, rot)
						fam = "paint"
						vbox(Transform3D(bt2.basis, pp + bt2.basis * Vector3(0, 0.9, sd * 0.235)), Vector3(1.6, 0.08, 0.02), Color(0.9, 0.85, 0.75))
						vbox(Transform3D(bt2.basis, pp + bt2.basis * Vector3(0, 0.12, sd * 0.455)), Vector3(0.5, 0.14, 0.02), Color(0.12, 0.12, 0.12))
					col_box(xf(pp + Vector3(0, 0.55, 0), rot), Vector3(2.0, 1.1, 0.9))
			"sandbags":
				fam = "tarp"
				for i in 5:
					var a := rot + (i - 2) * 0.35
					var pp := p + Vector3(cos(a), 0, -sin(a)) * 2.2
					for k in 2:
						vbox(xf(pp + Vector3(0, 0.3 + k * 0.5, 0), a + PI * 0.5 + rf(-0.1, 0.1)), Vector3(1.5, 0.5, 0.7), jit(Color(0.55, 0.48, 0.34)))
					col_box(xf(pp + Vector3(0, 0.55, 0), a + PI * 0.5), Vector3(1.5, 1.1, 0.7))
			"tires":
				fam = "rubber"
				var stood := []   # Vector3(x, z, radius)
				for i in ri(2, 4):
					var tp := p + Vector3(rf(-1.2, 1.2), 0, rf(-1.2, 1.2))
					tp = _beside(tp, p, 0.56, stood)
					var n := ri(2, 5)
					if WorldProps.has("tyre"):
						for k in n:
							var slip := Vector3(rf(-0.08, 0.08), 0.172 + k * 0.342, rf(-0.08, 0.08))
							world_props.add("tyre", xf(tp + slip, k * 2.3 + tp.x * 4.0) * Transform3D(Basis.from_scale(Vector3.ONE * TYRE_SCALE), Vector3.ZERO))
						col_cyl(xf(tp + Vector3(0, 0.171 * n, 0)), 0.55, 0.342 * n)
						continue
					for k in n:
						vcyl(xf(tp + Vector3(rf(-0.08, 0.08), 0.18 + k * 0.36, rf(-0.08, 0.08))), 0.55, 0.55, 0.34, Color(0.07, 0.07, 0.07), 10)
					vcyl(xf(tp + Vector3(0, 0.36 * n + 0.005, 0)), 0.3, 0.3, 0.02, Color(0.02, 0.02, 0.02), 10)   # hole
					vcyl(xf(tp + Vector3(0, 0.36 * n - 0.02, 0)), 0.5, 0.5, 0.03, Color(0.11, 0.11, 0.11), 10)   # tread wear
					col_cyl(xf(tp + Vector3(0, 0.18 * n, 0)), 0.55, 0.36 * n)
			"pallets":
				var n := ri(2, 4)
				for i in n:
					var pp := p + Vector3(rf(-1.0, 1.0), 0, rf(-1.0, 1.0))
					var hh := 1.1 * ri(1, 2)
					var c := jit(Color(0.55, 0.42, 0.26), 0.1)
					var rr := rf(0, TAU)
					fam = "tarp"
					vbox(xf(pp + Vector3(0, hh * 0.5, 0), rr), Vector3(1.2, hh, 1.2), c)
					fam = "wood"
					vbox(xf(pp + Vector3(0, hh * 0.5, 0), rr), Vector3(1.24, 0.12, 1.24), c.darkened(0.3))
					var pt := xf(pp, rr)
					for k in 3:   # pallet runners + deck slats
						vbox(Transform3D(pt.basis, pp + pt.basis * Vector3(-0.5 + k * 0.5, 0.06, 0)), Vector3(0.12, 0.12, 1.3), Color(0.4, 0.3, 0.18))
					fam = "tarp"
					for sd in [-1.0, 1.0]:   # strap over the load
						vbox(Transform3D(pt.basis, pp + pt.basis * Vector3(sd * 0.3, hh * 0.5, 0)), Vector3(0.06, hh + 0.02, 1.23), Color(0.15, 0.2, 0.45))
					vbox(Transform3D(pt.basis, pp + pt.basis * Vector3(0, hh * 0.6, 0.61)), Vector3(0.4, 0.28, 0.02), Color(0.86, 0.82, 0.7))   # shipping label
					col_box(xf(pp + Vector3(0, hh * 0.5, 0), rr), Vector3(1.2, hh, 1.2))
		var rad: float = {"junk": 2.6, "lowwall": 3.8, "barrels": 1.9, "barriers": 4.0, "sandbags": 2.8, "tires": 2.0, "pallets": 1.9}.get(kind, 2.0)
		mark_rect(p.x, p.z, rad, rad, SOLID)
		obstacle(p, rad)

	# ============================================================ loot spots
	func _crate_spots() -> void:
		var zones: Dictionary = cfg.get("zones", {})
		for c in (zones.get("red", {}) as Dictionary).get("crate_spawns", []):
			var p := Vector3(float(c[0]), 0, float(c[1]))
			(info["crate_spots"] as Array).append({"pos": p, "zone": zone_at(p)})
			mark_circle(p, 2.0, RESERVED)

	func _outdoor_spots() -> void:
		var zones: Dictionary = cfg.get("zones", {})
		var obs: Array = info["obstacles"]
		for zid in ["outer", "red"]:
			var count := int((zones.get(zid, {}) as Dictionary).get("containers_outdoor", 0))
			var zobs: Array = []
			for o in obs:
				if zone_at(o["pos"]) == zid:
					zobs.append(o)
			if zobs.is_empty():
				continue
			var placed := 0
			var tries := 0
			while placed < count and tries < count * 30:
				tries += 1
				var o: Dictionary = pick(zobs)
				var a := rf(0, TAU)
				var p: Vector3 = (o["pos"] as Vector3) + Vector3(cos(a), 0, sin(a)) * (float(o["radius"]) + rf(1.0, 2.0))
				p = Vector3(snappedf(p.x, 0.1), 0, snappedf(p.z, 0.1))
				var pc := cell(p.x, p.z)
				if zone_at(p) != zid or (pc != FREE and pc != SLOPE) or not area_open(p, 0.8) or in_keep(p, 1.0):
					continue
				if pc == SLOPE and (TerrainRelief.is_hole(info, p) or _slope_deg(p) > 20.0):
					continue
				p.y = ground_y(p)
				var kind := pickw({"crate": 35, "box": 25, "bag": 20, "duffel": 20})
				(info["container_spots"] as Array).append({"pos": p, "kind": kind, "zone": zid, "indoor": false})
				mark_circle(p, 1.2, RESERVED)
				placed += 1

	# ============================================================== clutter
	func _clutter() -> void:
		var n := int(half * half / 40.0)
		for i in n:
			var p := Vector3(rf(-half + 6, half - 6), 0, rf(-half + 6, half - 6))
			var cv := cell(p.x, p.z)
			if cv == SOLID or cv == BRIDGE:
				continue
			if cv == SLOPE:
				if TerrainRelief.is_hole(info, p):
					continue
				p.y = ground_y(p)   # 12-18 relief: sits on the slope
			var zid := zone_at(p)
			var roll := rng.randf()
			if cv == ROAD and roll > 0.25:
				continue
			if roll < 0.25 and cv != SLOPE:
				# Used to be a flat dark square. GroundScatter draws the few stains
				# there are; the draws stay so every layout is unchanged.
				var _unused := [rf(1.5, 4.5), rf(0, TAU), rf(0.5, 1.0), rf(0.0, 0.5)]
			elif roll < 0.45:
				fam = "rust"
				var t := xf(Vector3.ZERO, rf(0, TAU), rf(-0.05, 0.05), rf(-0.05, 0.05))
				var sz := Vector3(rf(0.6, 1.8), 0.08, rf(0.4, 1.2))
				var c := tint(jit(pick(RUST), 0.15), zid)
				var bed: Variant = _lie(p, t.basis, sz)
				if bed != null:
					vbox(bed, sz, c)
			elif roll < 0.6:
				fam = "rubber"
				var tire := xf(p + Vector3(0, 0.17, 0), rf(0, TAU), PI * 0.5 if chance(0.3) else 0.0)
				if WorldProps.has("tyre"):
					_loose_tyre(p, tire, cv)
				elif map_id == "rustfield":
					# Keep the same two random draws for every layout.
					if cv != SLOPE:
						Roadside.loose_tire(geo(p), tire)
					else:
						Ridges.seat_tire(self, p, tire.basis.x)   # broken ground: none
				else:
					vcyl(tire, 0.5, 0.5, 0.32, Color(0.07, 0.07, 0.07), 8)
			elif roll < 0.85:
				# dry weeds
				var wc := jit(Color(0.42, 0.42, 0.22), 0.15)
				fam = "wood"
				if zid == "red":
					wc = wc.lerp(RED_TINT, 0.3)
				# Stand-ins for the grass, which low quality does not have.
				var bare := PostFX.detail_textures() or paved_at(p.x, p.z)
				for k in 3:
					var q := p + Vector3(rf(-0.4, 0.4), 0, rf(-0.4, 0.4))
					var t := xf(q, rf(0, TAU), rf(-0.3, 0.3))
					var tall := rf(0.4, 0.8)
					t.origin.y = _under(q, cv) + tall * 0.5 - 0.08
					if not bare:
						vbox(t, Vector3(0.05, tall, 0.05), wc)
			else:
				fam = "rock"
				for k in ri(2, 5):
					var q := p + Vector3(rf(-0.7, 0.7), 0, rf(-0.7, 0.7))
					var sz := Vector3(0.45, 0.3, 0.25)
					q.y = _under(q, cv)
					var bed: Variant = _lie(q, Basis(Vector3.UP, rf(0, TAU)), sz)
					var c := jit(Color(0.5, 0.3, 0.22), 0.12)
					if bed != null:
						vbox(bed, sz, c)

	## Ground height under q for loose bits scattered round a spot on `cv`.
	func _under(q: Vector3, cv: int) -> float:
		return ground_y(q) if cv == SLOPE else 0.0

	## Pose for a loose piece lying on the ground at p, following the slope and
	## pressed in a little. Null where the ground is too broken to lie on: it
	## would hang over a dip (Tyler 12-24, planks floating on a hill).
	func _lie(p: Vector3, basis: Basis, size: Vector3) -> Variant:
		var a := basis.x * size.x * 0.5
		var b := basis.z * size.z * 0.5
		var y := [p.y, p.y, p.y, p.y]
		if cell(p.x, p.z) == SLOPE:
			y = [ground_y(p - a), ground_y(p + a), ground_y(p - b), ground_y(p + b)]
			if maxf(absf(y[0] + y[1] - 2.0 * p.y), absf(y[2] + y[3] - 2.0 * p.y)) > 0.24:
				return null
		var along := Vector3(a.x * 2.0, y[1] - y[0], a.z * 2.0)
		var across := Vector3(b.x * 2.0, y[3] - y[2], b.z * 2.0)
		var up := across.cross(along).normalized()
		var t := Transform3D(Basis(Quaternion(Vector3.UP, up)) * basis, p)
		t.origin.y = minf(p.y, (y[0] + y[1] + y[2] + y[3]) * 0.25)
		t.origin += up * size.y * 0.3
		return t

	## Lowers a tilted block until no bottom corner hangs higher than `lift`
	## over the floor at `y`, so it leans into the ground and not over it.
	func _settle(t: Transform3D, size: Vector3, y: float, lift: float) -> Transform3D:
		var high := -INF
		for x in [-0.5, 0.5]:
			for z in [-0.5, 0.5]:
				high = maxf(high, (t * (size * Vector3(x, -0.5, z))).y)
		t.origin.y -= maxf(high - y - lift, 0.0)
		return t

	## Height of a block's top face over p, 0 beside it.
	func _box_top(t: Transform3D, size: Vector3, p: Vector3) -> float:
		var up := t.basis.y
		var face := t.origin + up * size.y * 0.5
		var hit := Vector3(p.x, face.y - (up.x * (p.x - face.x) + up.z * (p.z - face.z)) / up.y, p.z)
		var q := (hit - t.origin) * t.basis   # into the block's own axes
		return hit.y if absf(q.x) < size.x * 0.5 and absf(q.z) < size.z * 0.5 else 0.0

	# ============================================================ AI points
	## Red Yard side of a gate: fresh arrivals get a moment before contact.
	func _near_inner_gate(p: Vector3, r: float) -> bool:
		for g in gates:
			if p.z < wall_z and Vector2(p.x - g.x, p.z - (wall_z - 6.0)).length() < r:
				return true
		return false

	func _spawn_spots() -> void:
		var sz := MapDB.safe_zone(map_id)
		var safe_r := float(sz["radius"])
		var gate_r := float(sz["gate_radius"])
		var step := 15.0
		var cands_o: Array = []
		var cands_r: Array = []
		var n := int(half * 2.0 / step)
		for iz in n:
			for ix in n:
				for attempt in 4:
					var p := Vector3(-half + (ix + rf(0.15, 0.85)) * step, 0, -half + (iz + rf(0.15, 0.85)) * step)
					p = Vector3(snappedf(p.x, 0.1), 0, snappedf(p.z, 0.1))
					if not area_open(p, 2.5) or in_keep(p, 2.0) or TerrainRelief.is_hole(info, p) or not WorldGen.is_walkable(info, p, 0.0):
						continue
					p.y = ground_y(p)
					if Vector2(p.x - spawn.x, p.z - spawn.z).length() < safe_r + SAFE_SPAWN_MARGIN:
						continue
					if _near_inner_gate(p, gate_r):
						continue
					if absf(p.z - wall_z) < 4.0:
						continue
					var d := district_at(p)
					var e := {"pos": p, "zone": zone_at(p), "district": String(d.get("name", ""))}
					if e["zone"] == "red":
						cands_r.append(e)
					else:
						cands_o.append(e)
					break
		for arr in [cands_o, cands_r]:
			for i in range(arr.size() - 1, 0, -1):
				var j := rng.randi() % (i + 1)
				var tmp: Variant = arr[i]
				arr[i] = arr[j]
				arr[j] = tmp
		var ak := _area_k()   # 12-18 big maps: as many spots per area as before
		var want_r := mini(int(80 * ak), cands_r.size())
		var want_o := mini(int(200 * ak) - want_r, cands_o.size())
		var out: Array = info["spawn_spots"]
		for i in want_o:
			out.append(cands_o[i])
		for i in want_r:
			out.append(cands_r[i])

	func _nearest_open(p: Vector3, max_r: float = 20.0) -> Variant:
		if area_open(p, 1.5):
			return p
		var rr := 2.0
		while rr <= max_r:
			for k in 12:
				var a := TAU * float(k) / 12.0
				var q := p + Vector3(cos(a), 0, sin(a)) * rr
				if area_open(q, 1.5):
					return q
			rr += 2.0
		return null

	func _patrol_points() -> void:
		var pts: Array = []
		for d in districts:
			var q: Variant = _nearest_open(d["center"])
			if q != null:
				pts.append(q)
		var road_pts: Array = []
		for rd in info["roads"]:
			var a: Vector3 = rd["from"]
			var b: Vector3 = rd["to"]
			var L := a.distance_to(b)
			var ns := maxi(1, int(L / 34.0))
			for i in ns + 1:
				var p := a.lerp(b, float(i) / float(ns))
				if area_open(p, 1.5) and absf(p.z - wall_z) > 6.0:
					road_pts.append(p)
		# thin road points so they stay spread out
		for p in road_pts:
			var far := true
			for q in pts:
				if (q as Vector3).distance_to(p) < 22.0:
					far = false
					break
			if far:
				pts.append(p)
		# patrols stay out of the drop-zone safe zone
		var safe_r := float(MapDB.safe_zone(map_id)["radius"])
		pts = pts.filter(func(q: Vector3) -> bool: return Vector2(q.x - spawn.x, q.z - spawn.z).length() >= safe_r)
		var out: Array = info["patrol_points"]
		var stride := maxf(1.0, float(pts.size()) / (64.0 * _area_k()))
		var f := 0.0
		while int(f) < pts.size():
			var p: Vector3 = pts[int(f)]
			out.append({"pos": Vector3(p.x, ground_y(p), p.z), "zone": zone_at(p)})
			f += stride

	# ============================================================== finish
	func _finish() -> void:
		# occupancy grid for tools/tests (SOLID = blocked for walking on foot)
		info["nav"] = {"grid": grid, "nc": nc, "cell": CELL, "half": half}
		if map_id == "rustfield":
			preload("res://scripts/deploy/rustfield_extraction_aprons.gd").build(
				self, cfg.get("extracts", []), MapDB.extract_radius(), apron_heights)
		if map_id == "rustfield" and not street_lamps.is_empty():
			root.set_meta("lamp_positions", street_lamps)
		if not street_edges.is_empty():
			Streets.build(self, street_edges)
		road_geo.commit(root, mat_w, "Roads")
		world_props.commit(root)
		shipping.commit(root)
		DirtRoad.build(self, dirt_runs, paved_runs)
		var fittings: ArrayMesh
		var trim: ArrayMesh
		var keys := chunks.keys()
		keys.sort()
		for k in keys:
			var ch: Dictionary = chunks[k]
			var props := (ch["geo"] as _Geo).commit(root, mat_w, "Props_%d_%d" % [k.x, k.y])
			if ch.has("drum_poses"):
				if not fittings:
					fittings = Streets.drum_fittings()
				Streets.fitting_batch(props, fittings, ch.drum_poses, "DrumFittings")
			if ch.has("wreck_poses"):
				if not trim:
					trim = Roadside.wreck_trim()
				Streets.fitting_batch(props, trim, ch.wreck_poses, "WreckFittings")
			var body: StaticBody3D = ch["body"]
			if body.get_shape_owners().size() > 0:
				root.add_child(body)
			else:
				body.free()
		for key in glow:
			(glow[key] as _Geo).commit(root, glow_mats[key], "Glow_" + String(key))
