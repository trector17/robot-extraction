extends Node
## Exercise the same imported scenes as the shop, workshop and firing range.
## Check both arm positions against the crowd rig, including rotating barrels.

const CounterParts := preload("res://scripts/hub/vendors/part_models.gd")
var failures := 0
var checks := 0
var previews := 0
var mounts := 0
var signatures := {}


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL  ", what)


func _run() -> void:
	# Keep only the baseline parts resident across the refit loop, as the
	# real bay does while the previous robot is pending deletion.
	var starter := Node3D.new()
	add_child(starter)
	RobotBuilder.build(starter, PartDB.starter_loadout, "player")
	for type in ["head", "legs", "core", "chassis", "weapon", "chip"]:
		for id in PartDB.ids_of_type(type):
			var part := PartDB.get_part(id)
			if not RobotModels.has_model(id):
				_check(false, id + " has no import")
				continue
			var preview := RobotBuilder.build_part_preview(_holder(), id)
			_check_preview(id, preview, type)
			if type != "chip":
				for slot in (["weapon_l", "weapon_r"] if type == "weapon" else [type]):
					_check_refit(id, slot, bool(part.get("companion_only", false)))
			preview.get_parent().free()
		print("Checked ", type, " through preview and refit. ", previews, " previews, ", mounts, " mountings.")
		await get_tree().process_frame
	starter.free()
	_check(previews == PartDB.parts.size(), "every catalog id reached the preview")
	_check(not RobotModels.has_model("missing_part"), "unknown ids retain their fallback")
	_check_tools()
	print("== ", checks, " checks, ", failures, " failed ==")
	get_tree().quit(1 if failures else 0)


func _holder() -> Node3D:
	var node := Node3D.new()
	add_child(node)
	return node


func _check_preview(id: String, preview: Node3D, type: String) -> void:
	previews += 1
	var pivot := preview.get_child(0) as Node3D
	_check(pivot.get_meta("authored_model", "") == id, id + " is an imported preview")
	var pieces := pivot.find_children("*", "MeshInstance3D", true, false)
	var shape := []
	var faces := 0
	var box := AABB()
	var first := true
	for piece: MeshInstance3D in pieces:
		if not piece.has_meta("paint_role") or piece.has_meta("tier_style"):
			continue
		_check(piece.global_transform.is_finite() and piece.mesh is ArrayMesh and piece.mesh.get_surface_count() == 1,
			id + " has valid geometry")
		_check(piece.material_override != null and piece.has_meta("no_auto_surface"), id + " keeps factory finish")
		var b := piece.global_transform * piece.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
		faces += piece.mesh.surface_get_array_index_len(0) / 3
		shape.append([piece.mesh.surface_get_array_len(0), b.position.snapped(Vector3.ONE * 0.001),
			b.size.snapped(Vector3.ONE * 0.001)])
	_check(shape.size() >= 6 and faces >= 3000, id + " has distinct fitted surfaces and physical detail")
	_check(box.get_longest_axis_size() <= 0.91 and box.get_longest_axis_size() > 0.1, id + " fits the preview")
	var sig := hash(shape)
	_check(not signatures.has(sig), "%s repeats geometry from %s" % [id, signatures.get(sig, "")])
	signatures[sig] = id
	if type in ["head", "chip"]:
		var counter := CounterParts.build(preview, id)
		_check((counter.get_child(0) as Node).get_meta("authored_model", "") == id, id + " uses its model at the vendor")
		counter.free()


func _check_refit(id: String, slot: String, companion: bool) -> void:
	var parts := PartDB.starter_loadout.duplicate()
	if companion:
		parts = {"chassis": "comp_shell_tinker", "legs": "comp_hover_wheels", "core": "comp_micro_cell",
			"weapon_l": "comp_tack_driver", "weapon_r": ""}
	parts[slot] = id
	var rig := _holder()
	var info := RobotBuilder.build(rig, parts, "player")
	var crowd := _holder()
	var before := RobotBuilder.build(crowd, parts, "enemy")
	var a := rig.get_node("Anim") as RobotAnim
	var old := crowd.get_node("Anim") as RobotAnim
	var label := id + " / " + slot
	_check(info.slots.size() == before.slots.size() and info.body_size == before.body_size, label + " body size")
	for key in info.slots:
		var fitted: Dictionary = info.slots[key]
		_check(fitted.pivot.get_meta("authored_model", "") == parts[key], label + " fits " + key)
		_check(not before.slots[key].pivot.has_meta("authored_model"), label + " keeps lightweight enemies")
		var stock: Dictionary = before.slots[key]
		_check(fitted.pos == stock.pos and fitted.shape.get_debug_mesh().get_aabb().is_equal_approx(
			stock.shape.get_debug_mesh().get_aabb()), label + " preserves collision on " + key)
	var pivot: Node3D = info.slots[slot].pivot
	if slot == "legs":
		_check_gear(a, pivot, id)
	if slot == "core":
		_check(not a.pulses.is_empty(), id + " has a powered emitter")
		RobotBuilder.tint_pivot(pivot, 0.8)
	if slot == "chassis":
		_check_chassis(rig, parts)
	if slot.begins_with("weapon"):
		_check(a.bolts.has(slot) or a.spinners.any(func(sp: Dictionary) -> bool:
			return pivot.is_ancestor_of(sp.node)) or a.chains.any(func(c: Dictionary) -> bool:
			return c.slot == slot) or a.jaws.any(func(j: Dictionary) -> bool:
			return j.slot == slot), label + " has a moving mechanism")
		a._cycle_weapon(slot, Vector3.ZERO, Vector3.FORWARD)
	for step in 5:
		a._process(0.032)
		old._process(0.032)
		for arm in info.muzzles:
			var mz := info.muzzles[arm] as Node3D
			var ref := before.muzzles[arm] as Node3D
			_check(is_instance_valid(mz) and mz.global_position.distance_to(ref.global_position) < 0.0001,
				label + " preserves the outlet on " + arm)
		if slot == "legs":
			rig.position += Vector3(0.08, 0, -0.13)
			crowd.position = rig.position
	if slot == "core":
		_check(a.pulses.all(func(m: MeshInstance3D) -> bool:
			return m.material_override.emission_energy_multiplier < 1.0), id + " damage dims every emitter")
	for mesh in pivot.find_children("*", "MeshInstance3D", true, false):
		_check((mesh as MeshInstance3D).global_transform.is_finite(), label + " finite moving geometry")
	rig.free()
	crowd.free()
	mounts += 1


func _check_chassis(rig: Node3D, parts: Dictionary) -> void:
	var tag := rig.find_child("FactoryTag", true, false) as Node3D
	var paint := RobotPaint.from_scheme("rust_runner")
	paint.number = "203"
	paint.emblem = "cog"
	RobotPaint.paint_tree(rig, paint, parts)
	_check(is_instance_valid(tag) and not tag.visible and rig.has_node("chassis/HullNumber"),
		parts.chassis + " has a replaceable factory number")
	# The original Light Frame has fixed sockets. Check the actual lights
	# and emblems after fitting so both mounting schemes must work.
	FactionMarks.build(rig, parts, "friendly", FactionMarks.FRIENDLY)
	var lights := 0
	var badges := 0
	for child in rig.get_node("chassis").get_children():
		if child.has_meta(FactionMarks.MARK_META):
			lights += 1
		if child is MeshInstance3D and child.has_meta("paint_decal"):
			badges += 1
	_check(lights == 4 and badges == 3, parts.chassis + " carries the IFF ring, tail lights and three emblems")


func _check_gear(a: RobotAnim, pivot: Node3D, id: String) -> void:
	var low := INF
	for m: MeshInstance3D in pivot.find_children("*", "MeshInstance3D", true, false):
		low = minf(low, (m.global_transform * m.mesh.get_aabb()).position.y)
	var kind := String(PartDB.get_part(id).type)
	_check(low > -0.02 and low < (0.27 if kind in ["jets", "hover"] else 0.02), id + " ground clearance")
	match kind:
		"wheels": _check(not a.wheels.is_empty(), id + " rolls")
		"treads": _check(a.tracks.size() == 2, id + " has a left and right track")
		"spider", "legs", "quad": _check(not a.hips.is_empty(), id + " has jointed legs")
		"hover", "jets": _check(not a.bobbers.is_empty() or not a.flames.is_empty(), id + " floats")
	for belt in a.tracks:
		_check_belt(belt, id)


func _check_belt(belt: RobotAnim.Track, id: String) -> void:
	var rest := {}
	for link in belt.shoes:
		rest[link] = link.transform
	belt.advance(0.65)
	_check(not belt.shoes[0].transform.is_equal_approx(rest[belt.shoes[0]]), id + " belt travels")
	belt.advance(-0.65)
	for link in belt.shoes:
		var initial: Transform3D = rest[link]
		_check(link.position.distance_to(initial.origin) < 0.0001 and link.basis.y.distance_to(initial.basis.y) < 0.0001,
			id + " belt retraces its path")


func _check_tools() -> void:
	var rig := _holder()
	RobotBuilder.build(rig, {"weapon_l": "grandmother_engine", "weapon_r": "gravedigger_claw"}, "player")
	var anim := rig.get_node("Anim") as RobotAnim
	_check(anim.chains.size() == 2 and anim.jaws.size() == 3, "two separate chains and three moving tines")
	for chain in anim.chains:
		_check_belt(chain.belt, "twin saw")
	anim._cycle_weapon("weapon_l", Vector3.ZERO, Vector3.FORWARD)
	_check(anim.chains.all(func(c: Dictionary) -> bool: return c.boost > 0.0)
		and anim.jaws.all(func(j: Dictionary) -> bool: return j.bend == 0.0), "only the left saw accelerates")
	anim._cycle_weapon("weapon_r", Vector3.ZERO, Vector3.FORWARD)
	anim._process(0.035)
	_check(anim.jaws.all(func(j: Dictionary) -> bool: return not j.node.basis.is_equal_approx(j.rest)), "claw closes")
	anim._process(0.36)
	_check(anim.jaws.all(func(j: Dictionary) -> bool: return j.node.basis.is_equal_approx(j.rest)), "claw releases")
	rig.free()
