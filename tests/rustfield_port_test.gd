extends Node
## Compare the same generator run with and without Rustfield's visual pass.

var checks := 0
var failed := 0


func check(value: bool, what: String) -> void:
	checks += 1
	print("  PASS  " if value else "  FAIL  ", what)
	if not value:
		failed += 1


func _district(map_id: String):
	var g := WorldGen._Gen.new()
	g.root = Node3D.new()
	add_child(g.root)
	g.half = 80
	g.nc = 80
	g.grid.resize(g.nc * g.nc)
	g.rng = RandomNumberGenerator.new()
	g.rng.seed = 357
	g.map_id = map_id
	var district := {"name": "Port", "rect": Rect2(-70, -70, 140, 140), "zone": "outer"}
	g._container_props(district, true)
	g._container_props(district, false)
	g._finish()
	return g


func _collision(root: Node3D) -> Array:
	var result := []
	for b in root.find_children("*", "StaticBody3D", false, false):
		for owner in b.get_shape_owners():
			var box := b.shape_owner_get_shape(owner, 0) as BoxShape3D
			result.append([b.shape_owner_get_transform(owner), box.size])
	return result


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	# The code-built fallback: the add-on doors only go with it.
	var modelled = _district("rustfield")
	ShippingContainers._available = 0
	var base = _district("static_docks")
	var port = _district("rustfield")
	check(base.rng.state == port.rng.state, "layout random stream is unchanged")
	check(base.grid == port.grid and base.info.obstacles == port.info.obstacles, "all occupied cells and obstacles match")
	check(base.info.landmarks == port.info.landmarks and port.info.landmarks.size() == 2, "both gantries keep their positions")
	var rails := false
	for chunk in port.root.find_children("Props_*", "MeshInstance3D", false, false):
		if chunk.get_aabb().end.y > 21.0:
			rails = true
	check(rails, "gantry service rails are part of the static chunk")
	var shapes := _collision(port.root)
	check(shapes.size() > 8 and shapes == _collision(base.root), "collision boxes and transforms are unchanged")
	var expected := 0
	for shape in shapes:
		var size: Vector3 = shape[1]
		if is_equal_approx(size.z, 2.44):
			expected += roundi(size.y / 2.6)
	var batches: Array = port.root.find_children("CargoDoors_*", "MultiMeshInstance3D", false, false)
	check(base.root.find_children("CargoDoors_*", "", false, false).is_empty(), "other maps keep the original geometry")
	check(batches.size() > 0 and batches.size() <= 16, "hardware is grouped in local batches (%d)" % batches.size())
	var count := 0
	var shared := true
	var capped := true
	for batch in batches:
		count += batch.multimesh.instance_count
		shared = shared and batch.multimesh.mesh == batches[0].multimesh.mesh
		capped = capped and batch.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF \
			and is_equal_approx(batch.visibility_range_end, WorldGen.RustfieldPort.DOOR_RANGE_M)
	check(count > 0 and count == expected, "one set of fittings per container, including upper stacks (%d)" % count)
	check(shared, "all batches reuse one mesh")
	check(capped, "small parts have a short draw range and cast no shadows")
	if not batches.is_empty():
		var bounds: AABB = batches[0].multimesh.mesh.get_aabb()
		check(bounds.position.x >= -0.01 and bounds.end.x <= 0.2 and bounds.size.y <= 2.6 and bounds.size.z <= 2.5,
			"fittings stay on the door and inside the placement allowance")
	ShippingContainers._available = -1
	check(modelled.rng.state == port.rng.state and modelled.grid == port.grid and _collision(modelled.root) == shapes,
		"the modelled containers keep the same layout and collision")
	check(modelled.root.find_children("CargoDoors_*", "", false, false).is_empty()
		and modelled.root.get_meta("shipping_containers").size() == expected, "and replace every box, doors included")
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed else 0)
