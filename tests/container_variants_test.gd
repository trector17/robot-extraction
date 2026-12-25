extends Node
## The ten shipping container designs: files, use in the Container Port, no
## matching neighbours, and the same layout and collision as the old boxes.
## Run: godot --headless --path . res://tests/container_variants_test.tscn

const SEEDS := [12345, 7, 4242]

var checks := 0
var failed := 0


func check(value: bool, what: String) -> void:
	checks += 1
	if value:
		print("  PASS  ", what)
	else:
		failed += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_art()
	_picks()
	for s: int in SEEDS:
		_map(s)
	_prop()
	ShippingContainers._available = -1
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed else 0)


func _art() -> void:
	check(ShippingContainers.available(), "all container files are in the build")
	var names := {}
	for livery: Array in ShippingContainers.LIVERIES:
		names[livery[0]] = true
	check(names.size() == 10 and names.has("rustfield"), "ten designs, Rustfield Salvage & Recovery among them")
	check(load(ShippingContainers.DIR + "liveries.webp") is TextureLayered, "the lettering sheet imports as a layered texture")
	var sheet := Image.new()
	sheet.load_webp_from_buffer(FileAccess.get_file_as_bytes(ShippingContainers.DIR + "liveries.webp"))
	var tile := sheet.get_height() / 10
	var seen := {}
	for i in 10:
		seen[hash(sheet.get_region(Rect2i(0, tile * i, sheet.get_width(), tile)).get_data())] = true
	check(tile * 2 == sheet.get_width() and seen.size() == 10, "it holds ten different tiles")
	for length: float in ShippingContainers.STEMS:
		var tris := []
		for level in 3:
			var mesh := ShippingContainers.mesh(length, level)
			var box := mesh.get_aabb()
			var count := 0
			for s in mesh.get_surface_count():
				count += (mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			tris.append(count)
			check(absf(box.size.x - length) < 0.03 and absf(box.size.y - 2.6) < 0.03 and absf(box.size.z - 2.44) < 0.03
				and box.get_center().length() < 0.02, "%.1f m box, level %d, keeps the ISO size (%s)" % [length, level, box.size])
			check(mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_TEX_UV2 != 0, "level %d carries the lettering map" % level)
		check(tris[0] < 8000 and tris[1] < tris[0] * 0.6 and tris[2] < 800, "%.1f m triangle budget %s" % [length, tris])


func _picks() -> void:
	# A 6 x 6 block, three high: every box has up to 26 neighbours.
	var picks := []
	for x in 6:
		for z in 6:
			for y in 3:
				var at := Vector3(x * 7.4, 1.3 + y * 2.6, z * 7.4)
				picks.append([at, ShippingContainers.pick_livery(at, picks)])
	var used := {}
	var clash := 0
	for i in picks.size():
		used[picks[i][1]] = int(used.get(picks[i][1], 0)) + 1
		for j in i:
			if picks[i][1] == picks[j][1] and (picks[i][0] as Vector3).distance_to(picks[j][0]) < ShippingContainers.CLOSE_M:
				clash += 1
	check(used.size() == 10 and clash == 0, "a tight block uses all ten with no matching stack (%s)" % used)


## Everything the game rules read, as one comparable list.
func _solid(root: Node3D) -> Array:
	var result := []
	for body: StaticBody3D in root.find_children("*", "StaticBody3D", true, false):
		for id in body.get_shape_owners():
			for i in body.shape_owner_get_shape_count(id):
				var shape := body.shape_owner_get_shape(id, i)
				result.append([body.global_transform * body.shape_owner_get_transform(id),
					(shape as BoxShape3D).size if shape is BoxShape3D else shape.get_class()])
	return result


func _build(seed_v: int, modelled: bool) -> Dictionary:
	ShippingContainers._available = 1 if modelled else 0
	var stage := Node3D.new()
	add_child(stage)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var info := WorldGen.build(stage, "rustfield", rng, [])
	return {"stage": stage, "root": stage.get_node("WorldGen"), "state": rng.state, "info": info}


func _map(seed_v: int) -> void:
	var old := _build(seed_v, false)
	var now := _build(seed_v, true)
	var tag := "seed %d: " % seed_v
	check(old.state == now.state, tag + "the layout's random stream is unchanged")
	for key in ["obstacles", "landmarks", "loot_spots"]:
		if old.info.has(key):
			check(str(old.info[key]) == str(now.info[key]), tag + "same " + key)
	var solid := _solid(now.root)
	check(solid.size() > 100 and str(solid) == str(_solid(old.root)), tag + "same collision (%d shapes)" % solid.size())
	check(old.root.get_node_or_null("ShippingContainers") == null
		and not old.root.find_children("CargoDoors_*", "", true, false).is_empty(), tag + "without the files the old boxes stand in")

	var picks: Array = now.root.get_meta("shipping_containers")
	var batches: Array = now.root.get_node("ShippingContainers").get_children()
	var drawn := [0, 0, 0]
	var plain := true
	for node: MultiMeshInstance3D in batches:
		var level := int(String(node.name).get_slice("_L", 1).left(1))
		drawn[level] += node.multimesh.instance_count
		plain = plain and node.material_override == ShippingContainers.material(node.get_meta("container_length"))
	check(drawn == [picks.size(), picks.size(), picks.size()], tag + "every box is drawn once per detail level (%d)" % picks.size())
	check(plain, tag + "one shared material per length")
	check(now.root.find_children("CargoDoors_*", "", true, false).is_empty(), tag + "no add-on doors over the modelled ones")

	var port := Rect2()
	for d: Dictionary in WorldGen.config("rustfield").districts:
		if d.name == "Container Port":
			port = Rect2(d.center[0] - d.size[0] * 0.5, d.center[1] - d.size[1] * 0.5, d.size[0], d.size[1])
	var used := {}
	var clash := 0
	for i in picks.size():
		var at: Vector3 = picks[i][0]
		if port.has_point(Vector2(at.x, at.z)):
			used[picks[i][1]] = int(used.get(picks[i][1], 0)) + 1
		for j in i:
			if picks[i][1] == picks[j][1] and at.distance_to(picks[j][0]) < ShippingContainers.CLOSE_M:
				clash += 1
	check(used.size() == 10, tag + "the port shows all ten (%s)" % used)
	check(clash == 0, tag + "no box matches the one beside, above or below it")
	old.stage.free()
	now.stage.free()


## The district's own box, in the place of the old one-off model.
func _prop() -> void:
	ShippingContainers._available = 1
	var host := Node3D.new()
	add_child(host)
	var near := [[Vector3(3, 1.3, 0), 0], [Vector3(-3, 1.3, 0), 3]]
	var prop := ShippingContainers.place_prop(host, "container_port", "freight", Transform3D.IDENTITY, Vector3.ZERO, near)
	var hull := (prop.get_child(0) as MeshInstance3D).transform * (prop.get_child(0) as MeshInstance3D).mesh.get_aabb()
	check(absf(hull.position.y) < 0.02 and absf(hull.size.z - 6.1) < 0.03 and absf(hull.size.y - 2.6) < 0.03, "the district box stands on the ground, same size as before")
	check(not int(prop.get_meta("livery")) in [0, 3], "and differs from the boxes next to it")
	host.free()
