class_name ContainerReach
extends RefCounted
## Tyler 12/18 #3: "make sure we can reach every lootable container. Do not
## put two lootable containers too close together to where we cannot reach
## them."
##
## Settles world loot (LootContainer spots and LockedCrate spots from
## WorldGen) before DeployWorld spawns them:
##  * spacing: two containers keep a gap of at least the widest robot's
##    half-width (its collision "radius" side-on) between their footprints,
##    so the biggest chassis can always get its nose in beside either one;
##  * approach: each container has an open spot for the biggest robot body
##    on walkable ground (WorldGen.is_walkable: inside the cliffs, out of
##    water and hills), clear of static geometry and of the other
##    containers, within Interact reach, and with no wall between the spot
##    and the container;
##  * a spot that fails is nudged to the nearest nearby position that
##    passes (indoor spots stay in their building), else dropped.
## No rng: the same world always settles the same way.
##
## The same checks run on spawned worlds in tests/raid_container_reach_test.

const APPROACH_DIRS := 16
const APPROACH_STEP := 0.25
const ROBOT_LIFT := 0.35      # body box starts this high: kerbs and floor slabs pass under
const ROBOT_TOP := 2.4
const SIGHT_HEIGHTS: Array[float] = [0.7, 1.3]
const NUDGE_RINGS: Array[float] = [0.5, 1.0, 1.5, 2.0, 2.5, 3.0]
const NUDGE_DIRS := 12
const CLEAR_LIFT := 0.2       # container's own clearance box starts this high
const WORLD_MASK := 1
## The chassis body box is chassis size + this (RobotBuilder.build, body_size).
const BODY_PAD := Vector2(0.7, 0.5)
## Indoor containers may become a locked room's chest (LockedRoom.claim_containers),
## so they keep room for it.
const CHEST_KIND := "strongroom_chest"
## Upper bounds for neighbour lookups: biggest container footprint radius and
## Interact reach (a few metres; the biggest containers are ~1.4 m long).
const MAX_R := 1.2
const MAX_REACH := 4.5

var info: Dictionary
var space: PhysicsDirectSpaceState3D
## Half extents (x = half width, y = half depth) of the biggest robot body.
var robot_half: Vector2
## Settled containers: {pos: Vector3, r: float, reach: float, solid: bool}.
var placed: Array = []
## Physics bodies the checks ignore (spawned containers, when verifying).
var exclude: Array[RID] = []
var moved: int = 0
var dropped: int = 0

var _body := BoxShape3D.new()
var _gap: float
var _grid: Dictionary = {}   # Vector2i cell -> Array[int] indices into placed
var _q := PhysicsShapeQueryParameters3D.new()
const GRID_CELL := 6.0
## WorldGen.is_walkable walks every water polyline; cells no water comes
## near (_wet) use a copy of world_info without water instead.
const WET_CELL := 8.0
const WET_MARGIN := 3.0
var _dry_info: Dictionary = {}
var _wet: Dictionary = {}


static func for_world(world: Node3D, world_info: Dictionary) -> ContainerReach:
	var r := ContainerReach.new()
	r.info = world_info
	r.space = world.get_world_3d().direct_space_state
	r.robot_half = robot_extent()
	r._gap = r.robot_half.x
	r._body.size = Vector3(r.robot_half.x * 2.0, ROBOT_TOP - ROBOT_LIFT, r.robot_half.y * 2.0)
	r._q.collision_mask = WORLD_MASK
	r._index_water()
	return r


func _index_water() -> void:
	_dry_info = info.duplicate()
	_dry_info["water"] = []
	for w in info.get("water", []):
		var pts: Array = w["points"]
		var pad := float(w["width"]) * 0.5 + WET_MARGIN + WET_CELL
		for i in range(0, pts.size() - 1):
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			var n := maxi(1, ceili(_flat(a, b) / (WET_CELL * 0.5)))
			for k in n + 1:
				var c := a.lerp(b, float(k) / float(n))
				var lo := Vector2i(floori((c.x - pad) / WET_CELL), floori((c.z - pad) / WET_CELL))
				var hi := Vector2i(floori((c.x + pad) / WET_CELL), floori((c.z + pad) / WET_CELL))
				for x in range(lo.x, hi.x + 1):
					for z in range(lo.y, hi.y + 1):
						_wet[Vector2i(x, z)] = true


## WorldGen.is_walkable, skipping the water test where no water is near.
func walkable(p: Vector3, margin: float) -> bool:
	var wet := _wet.has(Vector2i(floori(p.x / WET_CELL), floori(p.z / WET_CELL)))
	return WorldGen.is_walkable(info if wet else _dry_info, p, margin)


## Adds a settled container: {pos: Vector3, r, reach, solid}.
func add(entry: Dictionary) -> void:
	placed.append(entry)
	var k := _cell(entry["pos"])
	if not _grid.has(k):
		_grid[k] = []
	(_grid[k] as Array).append(placed.size() - 1)


func _pop() -> void:
	var e: Dictionary = placed.pop_back()
	(_grid[_cell(e["pos"])] as Array).erase(placed.size())


static func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / GRID_CELL), floori(p.z / GRID_CELL))


## Indices of settled containers whose centre may lie within `rad` of p.
func _near(p: Vector3, rad: float) -> Array:
	var out: Array = []
	var lo := _cell(p - Vector3(rad, 0, rad))
	var hi := _cell(p + Vector3(rad, 0, rad))
	for x in range(lo.x, hi.x + 1):
		for z in range(lo.y, hi.y + 1):
			var k := Vector2i(x, z)
			if _grid.has(k):
				out.append_array(_grid[k])
	return out


## Half width / half depth of the biggest robot body a pilot can field: the
## largest chassis in PartDB (boss-only frames excluded) plus BODY_PAD.
static func robot_extent() -> Vector2:
	var best := Vector2(1.35, 1.05)   # Siege Body, if PartDB is not loaded
	var db: Node = Engine.get_main_loop().root.get_node_or_null("/root/PartDB") if Engine.get_main_loop() is SceneTree else null
	if db == null:
		return best
	for id in db.call("ids_of_type", "chassis"):
		var p: Dictionary = db.call("get_part", id)
		if bool(p.get("boss_only", false)):
			continue
		var s: Variant = p.get("size", null)
		if s is Array and (s as Array).size() >= 3:
			best.x = maxf(best.x, (float(s[0]) + BODY_PAD.x) * 0.5)
			best.y = maxf(best.y, (float(s[2]) + BODY_PAD.y) * 0.5)
	return best


static func kind_size(kind: String) -> Vector3:
	var s: Variant = Loot.container_info(kind).get("size", [0.7, 0.5, 0.7])
	return Vector3(float(s[0]), float(s[1]), float(s[2]))


## Radius of a box's footprint at any yaw (containers spawn at a random yaw).
static func footprint(size: Vector3) -> float:
	return Vector2(size.x, size.z).length() * 0.5


## Interact reach of a container of `size` (LootInteract._nearest_target).
static func container_reach(size: Vector3) -> float:
	return LootInteract.SEARCH_RANGE + maxf(size.x, size.z) * 0.5


static func crate_reach() -> float:
	return LootInteract.CRATE_RANGE


static func collides(kind: String) -> bool:
	return kind not in LootContainer.NO_COLLISION_KINDS


# ------------------------------------------------------------- settling
## Settles a container of `kind` wanted at `pos`. Returns the position to
## spawn it at (pos, or a nudged one) or null when there is no reachable
## spot near it. `indoor` keeps a nudge inside the same building.
func settle_container(pos: Vector3, kind: String, indoor: bool) -> Variant:
	var size := kind_size(kind)
	var r := footprint(size)
	# Anything inside a building footprint may be swapped for a strongroom chest
	# (LockedRoom.claim_containers), so it keeps the chest's footprint too.
	var alt := {}
	if indoor or not building_at(pos).is_empty():
		var chest := kind_size(CHEST_KIND)
		r = maxf(r, footprint(chest))
		# The chest has its own Interact reach, so its approach distances differ
		# from the container's: a marginal spot that works for one can fail for
		# the other (a chest against a back wall was sealed off that way).
		alt = {"r": footprint(chest), "reach": container_reach(chest)}
	return _settle(pos, size, r, container_reach(size), indoor, collides(kind), alt)


func settle_crate(pos: Vector3, indoor: bool) -> Variant:
	var size := LockedCrate.BOX_SIZE
	return _settle(pos, size, footprint(size), crate_reach(), indoor, true)


func _settle(pos: Vector3, size: Vector3, r: float, reach: float, indoor: bool, solid: bool, alt: Dictionary = {}) -> Variant:
	pos.y = _ground(pos)   # 12-18 relief: settle on the real ground, not y = 0 under a hill
	var bld: Dictionary = building_at(pos) if indoor else {}
	if _fits(pos, size, r, reach, bld, solid, alt) and _keeps_neighbours(pos, r, reach, solid, alt):
		return pos
	for ring in NUDGE_RINGS:
		for k in NUDGE_DIRS:
			var a := TAU * float(k) / float(NUDGE_DIRS)
			var q := pos + Vector3(cos(a), 0.0, sin(a)) * ring
			if _same_place(pos, q, bld) and _fits(q, size, r, reach, bld, solid, alt) and _keeps_neighbours(q, r, reach, solid, alt):
				moved += 1
				return q
	dropped += 1
	return null


## Adds the container at `p` to `placed` if every settled neighbour it could
## crowd still has an approach spot (and Interact still finds it there).
func _keeps_neighbours(p: Vector3, r: float, reach: float, solid: bool, alt: Dictionary = {}) -> bool:
	add({"pos": p, "r": r, "reach": reach, "solid": solid, "alt": alt})
	var me := placed.size() - 1
	var near := r + robot_half.length() * 2.0
	for i in _near(p, MAX_REACH + MAX_R + near):
		if i == me:
			continue
		var o: Dictionary = placed[i]
		if _flat(p, o["pos"]) > float(o["reach"]) + float(o["r"]) + near:
			continue
		if approach_spot(o["pos"], float(o["r"]), float(o["reach"]), i) == null:
			_pop()
			return false
		# an indoor container may become the strongroom chest, with its own reach
		var oalt: Dictionary = o.get("alt", {})
		if not oalt.is_empty() and approach_spot(o["pos"], float(oalt["r"]), float(oalt["reach"]), i) == null:
			_pop()
			return false
	return true


func _fits(p: Vector3, size: Vector3, r: float, reach: float, bld: Dictionary, solid: bool, alt: Dictionary = {}) -> bool:
	if not spacing_ok(p, r):
		return false
	if not walkable(p, 0.5):
		return false
	if solid and not _clear(p, size):
		return false
	if not bld.is_empty() and not _inside(bld, p, r):
		return false
	if approach_spot(p, r, reach) == null:
		return false
	return alt.is_empty() or approach_spot(p, float(alt["r"]), float(alt["reach"])) != null


## Indoor nudges stay in the building, outdoor ones stay out of buildings.
func _same_place(from: Vector3, q: Vector3, bld: Dictionary) -> bool:
	if not bld.is_empty():
		return true   # _fits checks _inside
	var b := building_at(q)
	return b.is_empty() or not building_at(from).is_empty()


## True when `p` keeps the minimum gap to every settled container.
func spacing_ok(p: Vector3, r: float, skip: int = -1) -> bool:
	for i in _near(p, r + MAX_R + _gap):
		if i == skip:
			continue
		var o: Dictionary = placed[i]
		if _flat(p, o["pos"]) < r + float(o["r"]) + _gap - 0.01:
			return false
	return true


## The building whose interior holds `p`, or {}.
func building_at(p: Vector3) -> Dictionary:
	for b in info.get("buildings", []):
		var bd: Dictionary = b
		if _inside(bd, p, 0.0):
			return bd
	return {}


static func _inside(b: Dictionary, p: Vector3, margin: float) -> bool:
	var c: Vector3 = b.get("center", Vector3.ZERO)
	var size: Vector3 = b.get("size", Vector3.ONE)
	var local := (p - c).rotated(Vector3.UP, -float(b.get("rot", 0.0)))
	return absf(local.x) < size.x * 0.5 - margin and absf(local.z) < size.z * 0.5 - margin


# ------------------------------------------------------------- approach
## An open stand-in spot for the biggest robot body within Interact reach of
## a container at `p` (footprint radius `r`), or null. `skip` is the
## container's own index in `placed` (verifying spawned worlds).
func approach_spot(p: Vector3, r: float, reach: float, skip: int = -1) -> Variant:
	var d0 := r + robot_half.y + 0.05
	# A container inside a building is looted from inside it: a spot beyond the
	# wall (seen through a window gap) is no approach.
	var bld := building_at(p)
	for k in APPROACH_DIRS:
		var a := TAU * float(k) / float(APPROACH_DIRS)
		var dir := Vector3(cos(a), 0.0, sin(a))
		# Outermost first: the same reach always tries the same distances.
		var d := reach - 0.1
		while d >= d0:
			var q := p + dir * d
			q.y = _ground(q)
			if not bld.is_empty() and not _inside(bld, q, 0.0):
				d -= APPROACH_STEP
				continue
			if _robot_fits(q, dir, skip) and _targets(q, p, d, skip) and _sight(q, p):
				return q
			d -= APPROACH_STEP
	return null


func _robot_fits(q: Vector3, dir: Vector3, skip: int) -> bool:
	if not walkable(q, robot_half.y):
		return false
	# Robot body faces the container: local z along dir, x across.
	var side := Vector2(-dir.z, dir.x)
	var fwd := Vector2(dir.x, dir.z)
	for i in _near(q, robot_half.length() + MAX_R):
		if i == skip:
			continue
		var o: Dictionary = placed[i]
		if not bool(o["solid"]):
			continue
		var op: Vector3 = o["pos"]
		var rel := Vector2(op.x - q.x, op.z - q.z)
		var lx := clampf(rel.dot(side), -robot_half.x, robot_half.x)
		var lz := clampf(rel.dot(fwd), -robot_half.y, robot_half.y)
		if (rel - side * lx - fwd * lz).length() < float(o["r"]):
			return false
	_q.shape = _body
	_q.exclude = exclude
	_q.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), q + Vector3(0, (ROBOT_LIFT + ROBOT_TOP) * 0.5, 0))
	return space.intersect_shape(_q, 1).is_empty()


## From `q` facing the container at `p` (`d` away), Interact picks it over
## every other settled container in reach (LootInteract._nearest_target).
func _targets(q: Vector3, p: Vector3, d: float, skip: int) -> bool:
	var fwd := Vector2(p.x - q.x, p.z - q.z) / maxf(d, 0.01)
	for i in _near(q, MAX_REACH):
		if i == skip:
			continue
		var o: Dictionary = placed[i]
		var op: Vector3 = o["pos"]
		var od := _flat(q, op)
		if od >= float(o["reach"]):
			continue
		var to := Vector2(op.x - q.x, op.z - q.z) / maxf(od, 0.01)
		if od + LootInteract.FACING_WEIGHT * (1.0 - fwd.dot(to)) * 0.5 <= d + 0.05:
			return false
	return true


## No wall or prop between the robot's spot and the container.
func _sight(q: Vector3, p: Vector3) -> bool:
	for h in SIGHT_HEIGHTS:
		var rq := PhysicsRayQueryParameters3D.create(q + Vector3(0, h, 0), p + Vector3(0, h, 0), WORLD_MASK, exclude)
		if space.intersect_ray(rq).is_empty():
			return true
	return false


## The container's own box (any yaw) is not inside a wall or prop.
func _clear(p: Vector3, size: Vector3) -> bool:
	var cyl := CylinderShape3D.new()
	cyl.radius = footprint(size) * 0.9
	cyl.height = maxf(size.y - CLEAR_LIFT, 0.2)
	_q.shape = cyl
	_q.exclude = exclude
	_q.transform = Transform3D(Basis(), p + Vector3(0, CLEAR_LIFT + cyl.height * 0.5, 0))
	return space.intersect_shape(_q, 1).is_empty()


## Ground height under p (0 on flat maps; hills, canyons and slopes on the 12-18 relief maps).
func _ground(p: Vector3) -> float:
	return LevelFeatures.surface_y(info, Vector3(p.x, 0.0, p.z))


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
