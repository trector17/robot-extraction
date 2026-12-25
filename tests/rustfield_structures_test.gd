extends Node
## Compare identical generated landings, ramps and a terraced heap, then
## inspect the shape and cost of the additional visual geometry in isolation.
const Steel := preload("res://scripts/deploy/rustfield_structures.gd")
var failures := 0


func _check(ok: bool, label: String) -> void:
	if ok:
		print("  PASS ", label)
	else:
		failures += 1
		printerr("  FAIL ", label)


func _city(id: String):
	var g := WorldGen._Gen.new()
	g.root = Node3D.new()
	add_child(g.root)
	g.map_id = id
	g.half = 176
	g.nc = 176
	g.wall_z = -125
	g.grid.resize(g.nc * g.nc)
	g.rng = RandomNumberGenerator.new()
	g.rng.seed = 20417
	g.drng.seed = 9137
	var heights := PackedFloat32Array()
	heights.resize(89 * 89)
	g.info.relief = {"n": 89, "origin": -176.0, "step": 4.0, "h": heights}
	LevelFeatures._ensure(g)
	return g


func _size(g) -> int:
	var result := 0
	for ch in g.chunks.values():
		result += ch.geo.v.size()
		for set_data in ch.geo._store.values():
			result += set_data[0].size()
	return result


func _layout(id: String) -> Dictionary:
	var g = _city(id)
	LevelFeatures._terraced_heap(g, {"name": "Crusher Mound", "near": [73, 41], "style": "rust"})
	var heap := _size(g)
	var tower := {"name": "Vault", "district": "Vault Works", "zone": "outer", "floors": 2,
		"center": Vector3(-95, 0, 42), "size": Vector3(30, 13.1, 20)}
	LevelFeatures._catwalk(g, tower, {"center": Vector3(-49, 0, 42)})
	var walk := _size(g) - heap
	g.info.roads.append({"from": Vector3(-96, 0, -72), "to": Vector3(96, 0, -72), "width": 10.0})
	LevelFeatures._skybridge(g)
	var sky := _size(g) - heap - walk
	for x in [-143, 0, 137]:
		for i in 4:
			var t := Transform3D(Basis(Vector3.RIGHT, PI * 0.5 if i == 3 else 0.0), Vector3(x, 0.63, 6 + 2 * i))
			g._barrel(t, Color("573626"))
	g._finish()
	var shapes := []
	for body in g.root.find_children("Static_*", "StaticBody3D", false, false):
		for owner in body.get_shape_owners():
			var box := body.shape_owner_get_shape(owner, 0) as BoxShape3D
			shapes.append([body.shape_owner_get_transform(owner), box.size])
	var batches: Array = g.root.find_children("DrumFittings", "MultiMeshInstance3D", true, false)
	if id == "rustfield":
		if WorldProps.has("drum"):
			_drum_models(g.root, batches)
		else:
			_drum_batches(g.root, batches)
	else:
		_check(batches.is_empty(), "Non-Rustfield drums keep their stock meshes")
	var data := {"shapes": shapes, "decks": g.info.decks, "grid": g.grid, "navigation": LevelFeatures.nav_structs.duplicate(true),
		"marks": g.info.landmarks, "crates": g.info.container_spots, "spawns": g.info.spawn_spots,
		"rng": [g.rng.state, g.drng.state], "cost": Vector3i(heap, walk, sky)}
	g.root.free()
	return data


## Modelled drums: batched per map cell, three levels that hand over without a
## gap, and none of the old fittings on top of them.
func _drum_models(world: Node3D, old: Array) -> void:
	var view := world.get_node("WorldProps") as WorldProps.View
	var near := view.count("drum")
	var levels := {}
	for batch in view.batches:
		if batch.stem == "drum":
			levels[batch.level] = Vector2(batch.from, batch.to)
	_check(near == 12 and old.is_empty(), "Twelve upright and tipped drums use the modelled barrel (%d)" % near)
	_check(levels.size() == 3 and levels[0].x == 0.0 and levels[0].y == levels[1].x and levels[1].y == levels[2].x,
		"Its detail levels meet: %s" % [levels])


func _drum_batches(world: Node3D, batches: Array) -> void:
	var draw := DrawDistance.new()
	draw.target = world
	draw.collect()
	var count := 0
	var shared := true
	for item in batches:
		count += item.multimesh.instance_count
		shared = shared and item.multimesh.mesh == batches[0].multimesh.mesh and item.multimesh.mesh.get_surface_count() == 1
		shared = shared and item.multimesh.mesh.surface_get_array_len(0) <= 912
		shared = shared and item.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_check(batches.size() == 3 and count == 12 and shared, "Twelve upright and tipped drums share one small steel mesh across three chunks")
	for distance in Settings.DRAW_METERS:
		draw._meters = distance
		draw.apply()
		var together := true
		for item in batches:
			var end: float = item.visibility_range_end
			var body: float = item.get_parent().visibility_range_end
			var start: float = body - item.get_parent().visibility_range_end_margin
			if end <= 0.0 or end > 96.0 or (body > 0.0 and end + item.visibility_range_end_margin > start):
				together = false
		_check(together, "At %d m draw distance, fittings cannot outlast the shell" % distance)
	draw.free()


func _geometry() -> void:
	var safe := true
	for tilt in [0.0, 0.352]:
		for side in [-1.0, 1.0]:
			var g = _city("rustfield")
			var t := Transform3D(Basis(Vector3.UP, 0.591) * Basis(Vector3.BACK, tilt), Vector3(3, 7.2, 4))
			var size := Vector3(18.0, 1.0, 0.18) if tilt else Vector3(16, 1.1, 0.14)
			Steel.parapet(g, t, size, side, 21, tilt > 0)
			var envelope := AABB(size * -0.5, size).grow(0.0001)
			var inv := t.affine_inverse()
			for p in g.geo(t.origin).use("steel").v:
				if not envelope.has_point(inv * p):
					safe = false
			for glow in g.glow.values():
				for p in glow.v:
					if not envelope.has_point(inv * p):
						safe = false
			g._finish()
			g.root.free()
	_check(safe, "Plate walls, caps, markers and bolts stay within the old rail envelopes")
	for tier in 3:
		var g = _city("rustfield")
		var s: float = [44.0, 30.0, 18.0][tier]
		var side: Vector3 = [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD][tier]
		var tang := Vector3(-side.z, 0, side.x)
		var clear := true
		Steel.mound(g, Vector3.ZERO, s, 0, 3.6, tier, side)
		for ch in g.chunks.values():
			for p in ch.geo.to_mesh(SurfaceMats.world_vc()).get_faces():
				var extent := maxf(absf(p.x), absf(p.z)) - s * 0.5
				var across := side.dot(p) - s * 0.5
				var along := tang.dot(p)
				if (p.y > 3.6001 and extent < 0) or (absf(along) <= 5.5 and across > 0.43):
					clear = false
				if p.y > 3.6001 and across > -0.3 and along < -5.5 and along >= -10.1:
					clear = false
			ch.body.free()
		_check(clear, "Mound tier %d keeps its ramp, top surface and landing clear" % (tier + 1))
		g.root.free()


func _flyover() -> void:
	var g = _city("rustfield")
	var xf := Transform3D(Basis(Vector3.UP, 0.73), Vector3(12, 7, -17))
	var inverse := xf.affine_inverse()
	var before := [g.rng.state, g.drng.state, g.fam, g.info.duplicate(true)]
	Steel.flyover(g, xf, 110.0, 12.0)
	var flush := true
	var plates := 0
	var sides := 0
	var dash := 0
	for i in 15:
		Steel.worn_dash(g, xf.translated_local(Vector3(-53 + 7 * i, 0.02, 0)), i)
	for ch in g.chunks.values():
		flush = flush and ch.body.get_shape_owners().is_empty()
		for v in ch.geo.to_mesh(SurfaceMats.world_vc()).get_faces():
			var p: Vector3 = inverse * v
			flush = flush and absf(p.x) <= 55 and absf(p.z) < 6 and p.y < 0.901
			if absf(p.z) < 5.22:
				flush = flush and p.y <= 0.031
				if absf(p.z) < 0.16:
					dash += 1
				else:
					plates += 1
			else:
				sides += 1
		ch.body.free()
	_check(flush and sides > 250 and plates > 250 and dash > 500,
		"Flyover repairs follow a rotated deck, with guide paint, flush joints and plates inside the barriers")
	_check(_size(g) < 12000 and before == [g.rng.state, g.drng.state, g.fam, g.info],
		"Flyover detail stays in the existing batches without placement rolls or colliders")
	g.root.free()


func _run() -> void:
	var previous := _layout("static_docks")
	var current := _layout("rustfield")
	var cost: Vector3i = current.cost
	print("Raw vertices (mound, catwalk, skybridge including ramps) ", cost)
	_check(cost.x < 110000 and cost.y < 19000 and cost.z < 31000, "Raised structures stay within the geometry budget")
	_check(current.shapes.size() >= 25 and current.shapes == previous.shapes, "Same solid boxes and transforms for all raised structures")
	_check(current.decks.size() == 13 and current.decks == previous.decks, "All 13 walkable surfaces retain footprints and elevations")
	_check(current.grid == previous.grid and current.navigation == previous.navigation, "Identical grid, ramp paths and navigation records")
	_check(current.marks == previous.marks and current.crates == previous.crates and current.spawns == previous.spawns
		and current.rng == previous.rng, "Landmarks, loot, spawns and both random streams unchanged")
	_geometry()
	_flyover()
	print("Rustfield raised structures failures ", failures)
	get_tree().quit(1 if failures else 0)


func _ready() -> void:
	_run.call_deferred()
