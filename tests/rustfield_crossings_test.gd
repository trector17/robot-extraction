extends Node
## Test the triangles emitted into the real chunk batches. The existing
## rustfield_terrain_test also loads the full map and inspects its colliders.

const Crossing := preload("res://scripts/deploy/rustfield_crossings.gd")
const Cut := preload("res://scripts/deploy/rustfield_cut.gd")
const Runoff := preload("res://scripts/deploy/rustfield_runoff.gd")
const Roadside := preload("res://scripts/deploy/rustfield_roadside.gd")
const Spoil := preload("res://scripts/deploy/rustfield_spoil.gd")
const Structures := preload("res://scripts/deploy/rustfield_structures.gd")
var failures := 0


func _check(ok: bool, what: String) -> void:
	print("  PASS  " if ok else "  FAIL  ", what)
	if not ok:
		failures += 1


func _world() -> WorldGen._Gen:
	var g := WorldGen._Gen.new()
	g.map_id = "rustfield"
	g.half = 128.0
	g.nc = int(g.half * 2.0 / WorldGen.CELL)
	g.grid.resize(g.nc * g.nc)
	g.rng = RandomNumberGenerator.new()
	g.rng.seed = 20417
	g.drng.seed = 3098
	return g


func _vertices(g: WorldGen._Gen, family: String) -> PackedVector3Array:
	var vertices := PackedVector3Array()
	for chunk in g.chunks.values():
		vertices.append_array(chunk["geo"].use(family).v)
	return vertices


func _finish(g: WorldGen._Gen) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20417
	var intact := g.rng.state == rng.state
	rng.seed = 3098
	intact = intact and g.drng.state == rng.state
	for chunk in g.chunks.values():
		var body: StaticBody3D = chunk["body"]
		intact = intact and body.get_shape_owners().is_empty()
		body.free()
	_check(intact, "Cosmetic geometry adds no collision or random rolls")


func _banks() -> void:
	var g := _world()
	var clear := true
	var irregular := false
	var submerged := false
	var tangent := Vector3(1, 0, 0.41).normalized()
	g.fam = "rock"
	for sign_z in [-1, 1]:
		for i in range(-10, 11):
			var p := Vector3(i * 5, 0, sign_z * 9.7)
			Crossing.bank(g, p, Vector3.RIGHT, Vector3.BACK * sign_z, 5.0,
				[{"pos": Vector3.ZERO, "tangent": tangent}], 18.0, 11.0, Color.GRAY)
	for family in ["rock", "rust"]:
		for p in _vertices(g, family):
			clear = clear and absf(tangent.dot(p)) >= 5.5
			irregular = irregular or (p.y > 0.15 and absf(p.z) < 8.0)
			submerged = submerged or (p.y < 0.06 and absf(p.z) < 7.0)
	_check(clear and irregular and submerged, "Both uneven banks reach the river and clear the oblique bridge")
	_finish(g)


func _bridges() -> void:
	var g := _world()
	var grid := g.grid.duplicate()
	for name in ["Millrace Bridge", "Ironway Bridge", "Rust Bridge"]:
		Crossing.bridge(g, Transform3D.IDENTITY, 26.0, 11.0, name)
	var clear := true
	var grit := 0
	var plates := 0
	for family in ["dirt", "rock", "steel", "paint"]:
		for p in _vertices(g, family):
			if family in ["paint", "steel"]:
				clear = clear and absf(p.z) > 5.4
				plates += 1
			elif absf(p.z) < 5.3:
				clear = clear and p.y < 0.21 and absf(p.x) > 13.0
				if family == "rock":
					grit += 1
	_check(clear and plates > 600 and grit > 500 and grid == g.grid, "Rail repairs and grit leave the full travel lane open")
	_finish(g)


func _tracks() -> void:
	var g := _world()
	Cut.dress(g, Transform3D.IDENTITY, 32, 11.2, false)
	_check(_vertices(g, "dirt").is_empty(), "No wheel grooves on the painted deck")
	Cut.dress(g, Transform3D.IDENTITY, 32, 8.2, true)
	var observed := {}
	var valid := true
	for chunk in g.chunks.values():
		var soil: WorldGen._Geo = chunk["geo"].use("dirt")
		for i in soil.v.size():
			var p := soil.v[i]
			valid = valid and p.y > 0.065 and p.y < 0.09 and soil.n[i].y > 0.99
			valid = valid and absf(p.z) > 0.44 and absf(p.z) < 2.53
			observed[Vector2i(roundi(p.x), signi(roundi(p.z)))] = true
	for i in range(-21, 22):
		for s in [-1, 1]:
			valid = valid and observed.has(Vector2i(i, s))
	_check(valid, "Both upward-facing wheel paths cover the dirt span and both landings")
	_finish(g)


func _wash() -> void:
	var g := _world()
	var pile := Vector3(0, 0, 16.0)
	g.info["water"] = [{"style": "river", "points": [Vector3.LEFT * 40, Vector3.RIGHT * 40], "width": 18.0}]
	g.grid.fill(WorldGen.ROAD)
	Runoff.channels(g, pile)
	_check(g.chunks.is_empty(), "Runoff yields to a road")
	g.grid.fill(WorldGen.FREE)
	g.info["bridges"] = [{"pos": Vector3.ZERO}]
	Runoff.channels(g, pile)
	_check(g.chunks.is_empty(), "Runoff skips a bridge approach")
	g.info["bridges"] = []
	Runoff.channels(g, pile)
	var lips := {}
	var shallow := true
	for p in _vertices(g, "dirt"):
		shallow = shallow and absf(p.y) < 0.14
		if p.z < 9.0:
			lips[signf(p.x)] = true
	_check(shallow and lips.size() == 2, "Two shallow channels run around the pile to the water")
	_finish(g)


func _perimeter() -> void:
	var g := _world()
	g.spawn = Vector3(0, 0, 82)
	g.keep = [{"pos": g.spawn, "radius": 18.0}]
	var samples := PackedFloat32Array()
	samples.resize(65)
	samples.fill(12.0)
	g.info["outline"] = {"edges": [samples, samples, samples, samples], "half": g.half, "step": 4.0}
	Runoff.perimeter(g)
	var open := true
	var turn := 0
	var cliff := 0
	for family in ["rock", "dirt", "rust"]:
		for p in _vertices(g, family):
			var rel := p - g.spawn
			open = open and rel.length() > 18.0
			if rel.z > 0:
				cliff += 1
				continue
			turn += 1
			open = open and p.y < 0.16
			for i in 27:
				var q := Vector3(8, 0, 2).bezier_interpolate(
					Vector3(29, 0, -3), Vector3(26, 0, -28), Vector3(15, 0, -46), i / 26.0)
				open = open and rel.distance_squared_to(q) >= 4.0
	_check(open and turn > 300 and cliff > 300, "Debris follows the cliff and clears the landing and both ruts")
	_finish(g)


# Each face can be on a different side of the map. Compare a cutting
# beside a configured exit with one well outside the service area.
func _quarry() -> void:
	var g := _world()
	g.fam = "rock"
	g.cfg = {"extracts": [{"pos": [0.0, 0.0]}]}
	_check(Spoil._by_exit(g, Vector3.RIGHT * 50.0) and not Spoil._by_exit(g, Vector3.LEFT * 81.0),
		"Quarry wear follows the configured exits, including closed ones")
	var count := 0
	var valid := true
	var clear := true
	for axis: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		for i in 9:
			var depth := 3.0 + 1.45 * i
			var pos := axis * (3.0 + 4.18 * i)
			var sample := g.geo(pos)
			for layer in 3:
				var start: int = sample.v.size()
				var size := Vector3(5.0, 8.0 + i * 1.55, depth)
				if axis.x != 0.0:
					size = Vector3(depth, size.y, 5.0)
				Spoil.cliff(g, pos, axis, size, Color("66584d"), layer)
				var vertices: PackedVector3Array = sample.v
				for j in range(start, vertices.size(), 3):
					var a := vertices[j]
					var normal := (vertices[j + 2] - a).cross(vertices[j + 1] - a)
					valid = valid and normal.is_finite() and normal.dot(sample.n[j]) > 0.000001
					for k in 3:
						var point := vertices[j + k]
						var reach := axis.dot(point - pos) - depth * 0.5
						if layer == 0 and reach > 1.59:
							clear = clear and point.y < 0.4 and reach < 2.95
					count += 1
	_check(valid and count > 2300 and count < 6200, "All cliff orientations have finite, bounded rock meshes")
	_check(clear, "Only low chips extend beyond the base of the quarry")
	_finish(g)


func _shale_fall() -> void:
	var g := _world()
	g.fam = "rock"
	Spoil.ledges(g, Vector3.ZERO, Vector3.BACK, 14.0, Color.GRAY)
	var old := _vertices(g, "rock")
	g.districts.append({"style": "scrapheap", "rect": Rect2(-8, -12, 16, 12)})
	Spoil.ledges(g, Vector3.ZERO, Vector3.BACK, 14.0, Color.GRAY)
	var floor_chips := false
	var fall := false
	var below_rim := true
	for p in _vertices(g, "rock"):
		if old.has(p):
			continue
		floor_chips = floor_chips or (p.z > 2.9 and p.y > 0.04)
		fall = fall or (p.y > 3.0 and p.z > 1.0)
		below_rim = below_rim and p.y < 8.5 and (p.z < 2.9 or p.y < 0.2)
	_check(fall and below_rim and floor_chips, "Only the crane yard has a shale fall below the shelf and flat chips at its foot")
	_finish(g)


func _gulch_rocks() -> void:
	var g := _world()
	g.info["canyons"] = [
		{"name": "Rust Gulch", "points": [Vector3.LEFT * 40, Vector3.RIGHT * 40], "width": 24.0},
		{"name": "Vault Cut", "points": [Vector3.FORWARD * 40, Vector3.BACK * 40], "width": 22.0}]
	_check(Cut.in_gulch(g, Vector3(0, -8, 9)) and not Cut.in_gulch(g, Vector3(0, -8, 26)),
		"Only rocks within the Rust Gulch walls receive the fractured faces")
	# A tilted block on a bank that falls a full metre under one corner.
	var h := PackedFloat32Array()
	for j in 5:
		for i in 5:
			h.append(-8.0 + 3.3 * (2 - i) - 0.72 * (j - 2))
	var holes := PackedByteArray()
	holes.resize(16)
	g.info["relief"] = {"n": 5, "origin": -8.0, "h": h, "holes": holes}
	g.fam = "rock"
	var center := Vector3(0, -7.5, 0)
	Cut.split_rock(g, g.xf(center, 0.3, 0.09, -0.04), Vector3(3, 2, 2.4), Color.GRAY)
	var shapes := {}
	var edges := {}
	var buried := true
	var bottoms := 0
	for chunk in g.chunks.values():
		var rock: WorldGen._Geo = chunk["geo"].use("rock")
		for i in range(0, rock.v.size(), 3):
			var floor_face := rock.n[i].y < -0.9999
			if floor_face:
				bottoms += 1
			for j in 3:
				var p := rock.v[i + j]
				var q := rock.v[i + (j + 1) % 3]
				if p.y > center.y + 0.1:
					shapes[roundi(p.y * 20)] = true
				if floor_face:
					buried = buried and p.y < g.ground_y(p)
				if not edges.erase([q, p]):
					edges[[p, q]] = true
	_check(shapes.size() > 5, "Exposed rock has broken faces and an uneven crown")
	_check(buried and bottoms > 0 and edges.is_empty(), "Rock bases follow the grade and all edges close without daylight")
	_finish(g)


func _footings() -> void:
	var g := _world()
	g.fam = "concrete"
	var wall := g.xf(Vector3(5, 0.8, 8))
	Roadside.retaining_wall(g, wall, 6.3, Color.GRAY)
	_check(_vertices(g, "concrete").is_empty(), "Only a wall beneath a flyover receives water staining")
	LevelFeatures.add_deck(g.info, Transform3D.IDENTITY, Vector2(51, 6), 7, 7, "overpass")
	Roadside.retaining_wall(g, wall, 6.3, Color.GRAY)
	var concrete := _vertices(g, "concrete")
	var close := concrete.size() > 300
	for p in concrete:
		close = close and absf(p.z - 8.0) <= 0.36 and p.y >= -0.001 and p.y <= 1.601
	_check(close, "Staining follows the two wall faces")
	Structures.flyover_pier(g, Transform3D.IDENTITY, 6.0, Color.GRAY)
	_check(_vertices(g, "concrete").size() > concrete.size() + 500, "The four faces of the supporting pier receive the same treatment")
	_finish(g)


func _ready() -> void:
	_banks()
	_bridges()
	_tracks()
	_wash()
	_perimeter()
	_quarry()
	_shale_fall()
	_gulch_rocks()
	_footings()
	print("Rustfield crossings test, %d failed" % failures)
	get_tree().quit(1 if failures else 0)
