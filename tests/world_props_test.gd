extends Node
## Hand-modelled raid props (art/props, scripts/deploy/world_props.gd): the art
## is complete, round where it must be, sized to the numbers WorldGen uses, and
## WorldGen never lets two drums or tyre stacks share the same space.

const STEMS := ["car_sedan", "car_hatch", "wheel", "tyre", "drum", "carton", "carton_flap"]
var failures := 0


func _check(ok: bool, label: String) -> void:
	if ok:
		print("  PASS ", label)
	else:
		failures += 1
		printerr("  FAIL ", label)


func _ready() -> void:
	_art()
	_round()
	_car_fit()
	_groups()
	_same_layout()
	_carton()
	print("world_props_test: %s" % ("OK" if failures == 0 else "%d FAILED" % failures))
	get_tree().quit(1 if failures else 0)


func _city(id: String = "rustfield"):
	var g := WorldGen._Gen.new()
	g.root = Node3D.new()
	add_child(g.root)
	g.map_id = id
	g.half = 240
	g.nc = 240
	g.grid.resize(g.nc * g.nc)
	g.rng = RandomNumberGenerator.new()
	g.rng.seed = 20417
	g.drng.seed = 9137
	return g


func _tris(mesh: Mesh) -> int:
	var n := 0
	for s in mesh.get_surface_count():
		n += (mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return n


func _art() -> void:
	for stem: String in STEMS:
		var ok := WorldProps.has(stem)
		var counts := []
		if ok:
			for level in 3:
				counts.append(_tris(WorldProps.mesh(stem, level)))
			ok = counts[0] < 40000 and counts[1] < counts[0] * 0.5 and counts[2] < counts[1] * 0.6
			var m := WorldProps.material(stem)
			for map in ["albedo_map", "orm_map", "normal_map"]:
				ok = ok and m.get_shader_parameter(map) is Texture2D
		_check(ok, "%s has three light-to-heavy levels and its textures %s" % [stem, counts])


## Distinct directions of the outermost points: a ring, not an octagon.
func _round() -> void:
	for spec in [["tyre", 0.34, 0], ["wheel", 0.34, 0], ["drum", 0.455, 0], ["tyre", 0.34, 2], ["drum", 0.455, 2]]:
		var seen := {}
		var widest := 0.0
		for p: Vector3 in WorldProps.mesh(spec[0], spec[2]).get_faces():
			var r := Vector2(p.x, p.z).length()
			widest = maxf(widest, r)
			if r > spec[1] * 0.93:
				seen[roundi(rad_to_deg(atan2(p.z, p.x)) / 10.0) % 36] = true
		var need := 30 if spec[2] == 0 else 12
		_check(seen.size() >= need and absf(widest - spec[1]) < 0.03, "%s level %d is round (%d of 36 directions, radius %.2f)" % [spec[0], spec[2], seen.size(), widest])


## The model and the numbers that decide how a wreck lies belong together.
func _car_fit() -> void:
	for stem in ["car_sedan", "car_hatch"]:
		var box := WorldProps.mesh(stem, 0).get_aabb()
		var hull: Vector3 = WorldGen._Gen.CAR_HULL
		_check(absf(box.end.x - hull.x) < 0.14 and absf(box.position.x + hull.x) < 0.14 and box.size.x < 4.5 and box.size.z < 2.0,
			"%s is as long and wide as the hull numbers say (%.2f x %.2f)" % [stem, box.size.x, box.size.z])
	var g = _city()
	for i in 12:
		g._car(Vector3(i * 9 - 50, 0, 0), i * 0.7, true)
	var cars: int = g.world_props.count("car_sedan") + g.world_props.count("car_hatch")
	_check(cars == 12 and g.world_props.count("car_hatch") > 0 and g.world_props.count("car_sedan") > 0 and g.world_props.count("wheel") > 20,
		"Twelve wrecks of both kinds with their own wheels (%d wheels)" % g.world_props.count("wheel"))
	g._finish()
	g.root.free()


func _groups() -> void:
	var g = _city()
	var tight := INF
	var spread := 0.0
	var drums := 0
	for i in 40:
		var at := Vector3((i % 8) * 20 - 70, 0, (i / 8) * 20 - 40)
		var before := _poses(g, "drum").size()
		g._cover_piece("barrels", at, "outer")
		var group := _poses(g, "drum").slice(before)
		drums += group.size()
		for a in group.size():
			spread = maxf(spread, Vector2(group[a].origin.x - at.x, group[a].origin.z - at.z).length())
			for b in a:
				# Centre lines, short of the flat ends by one radius.
				var ends := Geometry3D.get_closest_points_between_segments(
					group[a] * Vector3(0, -0.17, 0), group[a] * Vector3(0, 0.17, 0),
					group[b] * Vector3(0, -0.17, 0), group[b] * Vector3(0, 0.17, 0))
				tight = minf(tight, ends[0].distance_to(ends[1]))
	_check(drums > 120 and tight > 0.92 and spread < 2.1, "%d drums in 40 groups never merge (closest %.2f m, 0.91 m wide)" % [drums, tight])
	tight = INF
	var stacks := {}
	for i in 30:
		g._cover_piece("tires", Vector3((i % 8) * 20 - 70, 0, (i / 8) * 20 + 80), "outer")
	for pose: Transform3D in _poses(g, "tyre"):
		if pose.origin.y > 0.2:
			continue
		for key: Vector3 in stacks:
			tight = minf(tight, key.distance_to(pose.origin))
		stacks[pose.origin] = true
	_check(stacks.size() >= 60 and tight > 0.88, "%d tyre stacks stand apart (closest %.2f m)" % [stacks.size(), tight])
	g._finish()
	g.root.free()


func _poses(g, stem: String) -> Array:
	var out := []
	for key: Array in g.world_props._groups:
		if key[0] == stem:
			out.append_array(g.world_props._groups[key].poses)
	return out


## The models must not move anything else: both random streams end up where
## the old code-built shapes left them.
func _same_layout() -> void:
	var states := []
	for with_art in [true, false]:
		if not with_art:
			for stem: String in STEMS:
				WorldProps._present[stem] = false
		var g = _city()
		for i in 6:
			g._car(Vector3(i * 12 - 40, 0, 0), i, i != 3)
			g._cover_piece("barrels", Vector3(i * 12 - 40, 0, 20), "outer")
			g._cover_piece("tires", Vector3(i * 12 - 40, 0, 40), "outer")
		states.append([g.rng.state, g.drng.state, g.info.get("obstacles", []), g.grid])
		g._finish()
		g.root.free()
	WorldProps._present.clear()
	_check(states[0] == states[1], "Layout, cover list and walking grid match the old shapes")


func _carton() -> void:
	var size := Vector3(0.7, 0.55, 0.7)
	var skins := {}
	var fits := true
	var opens := true
	for i in 12:
		var v := Node3D.new()
		add_child(v)
		var built := ContainerModels.build(v, "box", size, Color(0.65, 0.5, 0.3), i)
		var box := AABB()
		for mi: MeshInstance3D in v.find_children("carton_L*", "MeshInstance3D", true, false):
			box = box.merge(mi.transform * mi.get_aabb())
			skins[mi.material_override] = true
			fits = fits and mi.has_meta("no_auto_surface")
		fits = fits and box.size.x < 0.80 and box.size.z < 0.80 and box.size.y < 0.60 and box.size.y > 0.5
		var lid: Node3D = built["lid"]
		var shut := (lid.transform * Vector3(-0.35, 0, 0)).y
		lid.rotation = built["lid_open"]
		var tip: Vector3 = lid.transform * Vector3(-0.35, 0, 0)
		opens = opens and shut > 0.5 and shut < 0.68 and tip.x > 0.5
		v.free()
	_check(fits and skins.size() == 2, "Cardboard boxes keep their size and come in two boards")
	_check(opens, "The flap folds back over the side, not through the box")
