extends RefCounted
## A read-only search over a completed Rustfield layout. All dimensions are
## metres in the site's own XZ plane. Local +Z faces the service aisle.

const AREAS := {
	"rust_town": ["Rust Town", " Water Tower", "town_substation"],
	"container_port": ["Container Port", " Gantry", "yard_lift"],
	"scrap_hills": ["Scrap Hills", " Crane", "scrap_winch"],
	"old_foundry": ["Old Foundry", " Hall", "yard_wreck"],
	"pike_street": ["Pike Street", " Water Tower", "pike_filter"],
	"vault_works": ["Vault Works", " Smokestack", "vault_lock"],
	"redline_row": ["Redline Row", " Water Tower", "redline_checkpoint"],
	"crusher_heap": ["Crusher Heap", " Crane", "crusher_rolls"],
}
const KEEP := {"spawn_spots": 3.0, "container_spots": 1.5, "patrol_points": 1.75, "crate_spots": 2.0}
const BAY := Rect2(-4.95, -2.95, 9.90, 5.90)
# Room for the strongroom behind the vault door (VaultRoom).
const VAULT := Rect2(-4.95, -9.05, 9.90, 12.0)
const PORT := Rect2(-5.8, -3.85, 11.6, 7.75)
const HALL := Rect2(-5.0, -2.58, 9.70, 5.78)
const ANNEX := Rect2(-5.32, -4.38, 10.64, 8.76)
const GROUND := 1 << WorldGen.FREE
const OPEN := GROUND | (1 << WorldGen.ROAD)
const VIEW := OPEN | (1 << WorldGen.RESERVED)
const GANTRY := GROUND | (1 << WorldGen.RESERVED)

var sites := {}
var _info: Dictionary
var _nav: Dictionary
var _marks := {}
var _plots := {}
var _spots := PackedVector3Array() # X, radius, Z
var _used: Array[Rect2] = []
var _routes: Array = []
var _blocks: Array[AABB] = []


# Direct-space physics is not yet synchronized during DeployWorld._ready.
# Read generator and cargo shape owners before the first physics step.
func _blockers(world: Node3D, cargo: Array[StaticBody3D]) -> void:
	_blocks.clear()
	var bodies := cargo.duplicate()
	for body in world.get_children():
		if body is StaticBody3D and String(body.name).begins_with("Static_"):
			bodies.append(body)
	for body in bodies:
		for owner in body.get_shape_owners():
			var pose: Transform3D = body.global_transform * body.shape_owner_get_transform(owner)
			for index in body.shape_owner_get_shape_count(owner):
				var shape: Shape3D = body.shape_owner_get_shape(owner, index)
				var size := Vector3.ZERO
				if shape is BoxShape3D:
					size = shape.size
				elif shape is CylinderShape3D:
					size = Vector3(shape.radius * 2.0, shape.height, shape.radius * 2.0)
				else:
					continue
				var hull := pose * AABB(size * -0.5, size)
				if hull.end.y > 0.04 and hull.position.y < 8.1:
					_blocks.append(hull)


func resolve(world: Node3D, info: Dictionary, protected: Array = [], routes: Array = [],
		cargo: Array[StaticBody3D] = []) -> Dictionary:
	_blockers(world, cargo)
	_routes = routes
	_info = info
	_nav = info.nav
	sites.clear()
	_marks.clear()
	_plots.clear()
	_spots.clear()
	_used.clear()
	for d in WorldGen.config("rustfield").districts:
		var size := Vector2(d.size[0], d.size[1])
		_plots[d.name] = Rect2(Vector2(d.center[0], d.center[1]) - size * 0.5, size)
	for landmark in info.landmarks:
		_marks[landmark.name] = landmark.pos
	for key in KEEP:
		for entry in info[key]:
			_spots.append(Vector3(entry.pos.x, KEEP[key], entry.pos.z))
	for entry in protected:
		_spots.append(Vector3(entry.pos.x, entry.radius, entry.pos.z))
	for id in AREAS:
		var d: Array = AREAS[id]
		var chosen := _select(id, d[0], d[1])
		if not chosen.is_empty():
			sites[id] = chosen
			_used.append(chosen.space)
	if sites.has("old_foundry"):
		var extra := _select("annex", "Old Foundry", "")
		if not extra.is_empty():
			sites.annex = extra
	_connections()
	return sites


# Look up the surveyed solid face after all placement decisions. These
# optional details never make a plot fail, move a prop or reserve a cell.
func _connections() -> void:
	for id in ["vault_works", "old_foundry"]:
		if not sites.has(id):
			continue
		var site: Dictionary = sites[id]
		var frame: Transform3D = site.frame
		var vault: bool = id == "vault_works"
		if vault and not String(site.source).begins_with("Vault Works Smokestack"):
			continue
		if not vault and site.source != "Old Foundry Hall":
			continue
		var center: Vector3 = _marks[site.source]
		var inv := frame.affine_inverse()
		var local: Vector3 = inv * center
		for block in _blocks:
			var c := block.get_center()
			if absf(c.x - center.x) > 0.03 or absf(c.z - center.z) > 0.03:
				continue
			var wall: AABB = inv * block
			if vault and absf(wall.size.y - 5.0) < 0.01 and absf(wall.size.x - 7.0) < 0.01:
				var back := (site.bounds as Rect2).position.y if site.has("bounds") else BAY.position.y
				if absf(local.x) > 1.51 or wall.end.z > back - 1.26 or wall.end.z < -21.0:
					continue
				var gap := AABB(Vector3(local.x - 1.28, 3.73, wall.end.z + 0.07),
					Vector3(2.56, 1.51, -wall.end.z + back - 0.04))
				if _clear_span(frame, gap):
					site.stack_face = Vector3(local.x, 0, wall.end.z)
				break
			if not vault and absf(wall.size.y - 12.0) < 0.01 and wall.size.x > 27.9:
				if wall.position.x < 5.5 or wall.position.x > 14.0 or wall.position.z > 0.22 or wall.end.z < 2.79:
					continue
				var line := AABB(Vector3(3.85, 0.041, 1.2), Vector3(wall.position.x - 3.91, 0.18, 0.82))
				if _clear_span(frame, line):
					site.hall_face = Vector3(wall.position.x, 0, 1.61)
				break


func _clear_span(frame: Transform3D, gap: AABB) -> bool:
	var world: AABB = frame * gap
	for solid in _blocks:
		if world.intersects(solid):
			return false
	for b in _info.get("buildings", []):
		var t := Transform3D(Basis(Vector3.UP, b.rot), b.center)
		var footprint := t * AABB(Vector3(-b.size.x / 2, 0, -b.size.z / 2), b.size)
		if footprint.intersects(world):
			return false
	var count := ceili(maxf(gap.size.x, gap.size.z))
	for i in count + 1:
		for delta in [0.0, 0.5, 1.0]:
			var u := float(i) / count
			var p: Vector3 = frame * (gap.position + gap.size * (Vector3(u, 0, delta) if gap.size.x > gap.size.z else Vector3(delta, 0, u)))
			if TerrainRelief.is_hole(_info, p) or absf(WorldGen.ground_height(_info, p)) > 0.014:
				return false
	return true


func _select(id: String, district: String, suffix: String) -> Dictionary:
	if not _marks.has(district):
		return {}
	var key := district + suffix
	var plot: Rect2 = _plots[district]
	var base: Vector3 = _marks[district]
	# Replay the audited 20417 locations only when still clear on this map.
	if id == "container_port":
		for mark in [key, key + " 2"]:
			if not _marks.has(mark):
				continue
			for dx in [0.0, -1.0, 1.0, -2.0, 2.0]:
				for turn in [2, 0]:
					var p: Vector3 = _marks[mark] + Vector3.RIGHT * dx
					var site := _trial(PORT, plot, mark, p, turn, true)
					if not site.is_empty():
						return site
	if id == "old_foundry" and _marks.has(key):
		var exact := _trial(HALL, plot, key, _marks[key] + Vector3(26, 0, 3.50), 2)
		if not exact.is_empty():
			return exact
	if id == "annex":
		var exact := _trial(ANNEX, plot, key, base + Vector3(-20, 0, -4), 2)
		if not exact.is_empty():
			return exact
	var box := ANNEX if id == "annex" else (PORT if id == "container_port" else BAY)
	if id == "vault_works" and VaultRoom.available():
		box = VAULT
	# A missing hall or second crane is ordinary. Prefer surviving landmarks,
	# then try a bounded portion of this district only. Never force a fit.
	if not suffix.is_empty():
		for mark in [key, key + " 2", key + " 3"]:
			if _marks.has(mark):
				var near := _around(box, plot, mark, 34.0, true)
				if not near.is_empty():
					return near
	var radius := 110.0 if id == "container_port" else (90.0 if id == "annex" else 64.0)
	var centre := _around(box, plot, district, radius, false)
	if not centre.is_empty():
		return centre
	# A spawned patrol can cross every central plot. Try the rest of
	# the same district before omitting it, retaining every spacing rule.
	var far := _around(box, plot, district, plot.size.length() * 0.5, false, radius)
	if far.is_empty() and id == "annex":
		return _annex_gaps(district, plot)
	return far


func _annex_gaps(name: String, plot: Rect2) -> Dictionary:
	# A 10.64 x 8.76 m building fits into six by five 2 m cells with
	# >0.6 m spare on each edge. Use part of that margin to avoid patrols
	# or line up the rear passage. Every offset gets the full trial.
	var step: float = _nav.cell
	for i in range(floori(plot.position.x / step), ceili(plot.end.x / step)):
		for j in range(floori(plot.position.y / step), ceili(plot.end.y / step)):
			for turn in [0, 3, 1, 2]:
				var basis := Basis(Vector3.UP, turn * PI * 0.5)
				var p := Vector3(i, 0, j) * step + basis.z.abs() * (step * 0.5)
				if not _cells(rect(Transform3D(basis, p), ANNEX), GROUND):
					continue
				for dx in [0.0, 0.55, -0.55]:
					for dz in [0.0, 0.55, -0.55]:
						if dx == 0.0 and dz == 0.0:
							continue
						var choice := _trial(ANNEX, plot, name, p + Vector3(dx, 0, dz), turn)
						if not choice.is_empty():
							return choice
	return {}


func _around(box: Rect2, plot: Rect2, name: String, limit: float, facing: bool, inner := -1.0) -> Dictionary:
	var origin: Vector3 = _marks[name]
	var best := {}
	var cost := INF
	var step: float = _nav.cell
	var count := ceili(limit / step)
	# Odd spans sit on cell centres, even spans on boundaries. This fits
	# the small bays in five by three free cells without shaving the edges.
	for turn in [0, 3, 1, 2]:
		var basis := Basis(Vector3.UP, turn * PI * 0.5)
		var parity := Vector3(ceili(box.size.x / step) % 2, 0, ceili(box.size.y / step) % 2)
		var shift := (basis * parity).abs() * step * 0.5
		var centre := (origin - shift).snapped(Vector3(step, 1.0, step)) + shift
		for i in range(-count, count + 1):
			for j in range(-count, count + 1):
				var point := centre + Vector3(i * step, 0, j * step)
				var delta := point - origin
				if delta.length_squared() > limit * limit or (facing and delta.dot(basis.z) < 2.0):
					continue
				var distance := delta.length()
				if distance <= inner:
					continue
				var score: float = distance + absf(delta.dot(basis.x)) * 0.65 + turn * 0.2
				if score >= cost:
					continue
				var choice := _trial(box, plot, name, point, turn)
				if not choice.is_empty():
					cost = score
					best = choice
	return best


static func rect(frame: Transform3D, box: Rect2) -> Rect2:
	var a := frame * Vector3(box.position.x, 0, box.position.y)
	var b := frame * Vector3(box.end.x, 0, box.end.y)
	return Rect2(Vector2(a.x, a.z), Vector2(b.x - a.x, b.z - a.z)).abs()


func _cells(box: Rect2, allowed: int) -> bool:
	var first := ((_nav.half * Vector2.ONE + box.position) / _nav.cell) as Vector2
	var last := ((_nav.half * Vector2.ONE + box.end) / _nav.cell) as Vector2
	var grid: PackedByteArray = _nav.grid
	for row in range(floori(first.y), floori(last.y) + 1):
		var start: int = _nav.nc * row
		for x in range(floori(first.x), floori(last.x) + 1):
			if not (allowed & (1 << grid[start + x])):
				return false
	return true


func _trial(box: Rect2, plot: Rect2, name: String, point: Vector3, turn: int, gantry := false) -> Dictionary:
	var frame := Transform3D(Basis(Vector3.UP, turn * PI * 0.5), point)
	var floor_area := rect(frame, box)
	if not plot.encloses(floor_area) or not _cells(floor_area, GANTRY if gantry else GROUND):
		return {}
	# A continuous front aisle for the Siege envelope with 10 cm drift
	# and ±5° heading tolerance. Camera clearance extends into the street.
	var side := minf(4.95, box.size.x * 0.5)
	var lane := rect(frame, Rect2(-side, box.end.y, side * 2.0, 3.8))
	var eye := rect(frame, Rect2(-2.95, box.end.y, 5.9, 9.0 - box.end.y))
	if not _cells(lane, VIEW if gantry else OPEN) or not _cells(eye, VIEW):
		return {}
	var space := floor_area.merge(lane).merge(eye)
	if box == ANNEX:
		var rear := rect(frame, Rect2(-1.75, -9.5, 3.5, 5.12))
		if not _cells(rear, OPEN):
			return {}
		space = space.merge(rear)
	if not plot.encloses(space):
		return {}
	for prior in _used:
		if space.intersects(prior):
			return {}
	for spot in _spots:
		if floor_area.grow(spot.y).has_point(Vector2(spot.x, spot.z)):
			return {}
	if not _routes.is_empty():
		# Protect the complete initial patrol loops, including return legs.
		var pad := floor_area.grow(1.8)
		var obstacle := AABB(Vector3(pad.position.x, -4.0, pad.position.y), Vector3(pad.size.x, 14.0, pad.size.y))
		for route in _routes:
			for i in route.size():
				if obstacle.intersects_segment(route[i], route[(i + 1) % route.size()]) != null:
					return {}
	var volume := AABB(Vector3(floor_area.position.x, 0.04, floor_area.position.y),
		Vector3(floor_area.size.x, 8.0, floor_area.size.y))
	var access := AABB(Vector3(lane.position.x, 0.04, lane.position.y), Vector3(lane.size.x, 2.72, lane.size.y))
	for block in _blocks:
		if volume.intersects(block) or access.intersects(block):
			return {}
	for check in [floor_area, lane]:
		for i in 3:
			for j in 3:
				var xz: Vector2 = check.position + check.size * Vector2(i, j) * 0.5
				var p := Vector3(xz.x, 0, xz.y)
				if absf(WorldGen.ground_height(_info, p)) > 0.015 or not WorldGen.is_walkable(_info, p, 0):
					return {}
	return {"frame": frame, "source": name, "bounds": box, "space": space, "lane": lane, "gantry": gantry}
