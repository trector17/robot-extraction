extends Node3D
## Offline review inventory and lighting checks with generated geometry.
const Inventory := preload("res://tests/visual/district_assets.gd")
const Rig := preload("res://tests/visual/district_lighting.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	print("  PASS  " if ok else "  FAIL  ", label)
	if not ok:
		failures += 1


func _group(assets: Node3D, name_id: String, copies: int, levels: int = 3) -> Node3D:
	var placement := Node3D.new()
	placement.set_meta("district_id", "yard")
	placement.set_meta("review_asset", name_id)
	assets.add_child(placement)
	for i in levels:
		var mesh := ArrayMesh.new()
		var mat := StandardMaterial3D.new()
		for j in 3 - i:
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
			mesh.surface_set_material(j, mat)
		var part: GeometryInstance3D
		if copies == 1:
			var single := MeshInstance3D.new()
			single.mesh = mesh
			part = single
		else:
			var batch := MultiMeshInstance3D.new()
			batch.multimesh = MultiMesh.new()
			batch.multimesh.mesh = mesh
			batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
			batch.multimesh.instance_count = copies
			part = batch
		part.set_meta("review_lod", i)
		part.set_meta("no_auto_surface", true)
		part.visibility_range_begin = 10 * i
		part.visibility_range_end = 10 * (i + 1)
		placement.add_child(part)
	return placement


func _ready() -> void:
	var assets := Node3D.new()
	add_child(assets)
	var marks := [{"transform": Transform3D(Basis.IDENTITY, Vector3(5, 3, 8))}, {}]
	var area := {"id": "yard", "focus": Vector3(5, 1, 0), "views": marks}
	var box := _group(assets, "box", 1)
	_group(assets, "box", 1)
	var weeds := _group(assets, "weeds", 7)
	var table := Inventory.new()
	check(table.attach(assets, [area], true) == OK, "accept individual placements and MultiMesh groups")
	var stats: Dictionary = table.areas.yard
	check(stats.placements == 9 and stats.models == {"box": 2, "weeds": 7}, "count actual copies once across levels")
	check(stats.triangles == [324, 216, 108], "multiply geometry by instance count at each tier")
	check(stats.surfaces == [9, 6, 3], "count only one set of batch surfaces per tier")
	for level in [1, 2, 3]:
		table.select(level)
		check(table.check() and box.get_child(level - 1).visible and weeds.get_child(level - 1).visibility_range_end == 30,
			"lock tier %d and keep the outer cull limit" % level)
	table.select(0)
	check(table.check() and weeds.get_child(1).visibility_range_begin == 10, "return to native distance selection")
	var image := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	image.generate_mipmaps()
	var override := StandardMaterial3D.new()
	override.albedo_texture = ImageTexture.create_from_image(image)
	weeds.get_child(0).material_override = override
	box.get_child(2).material_override = override
	var audit := table.resources()
	check(audit.meshes == 9 and audit.textures == 1 and audit.mipmapped == 1 and audit.image_bytes == 84,
		"count one decoded texture shared across batches and active overrides")
	var rejected := Node3D.new()
	add_child(rejected)
	_group(rejected, "partial", 1, 2)
	check(Inventory.new().attach(rejected, [area], false) == ERR_INVALID_DATA, "reject missing tiers")
	check(not Rig.starts_enabled(false, {}) and Rig.starts_enabled(true, {}), "game lights in Rustfield, study lights in the hub")
	for hub in [false, true]:
		check(Rig.starts_enabled(hub, {"study-light": ""}) and not Rig.starts_enabled(hub, {"base-light": ""}),
			"honor study and base overrides in " + ("the hub" if hub else "Rustfield"))
	check(not Rig.starts_enabled(true, {"base-light": "", "study-light": ""}), "base lighting takes precedence")
	var rig := Rig.new()
	add_child(rig)
	rig.aim(area, false, false)
	var key := rig.get_child(0) as SpotLight3D
	var rim := rig.get_child(1) as SpotLight3D
	var radius := key.global_position.distance_to(area.focus)
	for night in [false, true]:
		rig.aim(area, night, false)
		check(key.light_energy < radius and rim.light_energy < radius * 0.5 and key.light_color.r > key.light_color.b
			and rim.light_color.r > rim.light_color.b and key.light_specular < 0.02 and rim.light_specular < 0.02,
			"restrained warm Rustfield fill by " + ("night" if night else "day"))
		rig.aim(area, night, true)
		check(key.light_color.is_equal_approx(Color("ffcd8e")) and rim.light_color.is_equal_approx(Color("84ccff"))
			and is_equal_approx(key.light_specular, 0.18) and is_equal_approx(rim.light_specular, 0.18)
			and is_equal_approx(key.light_energy, radius * (2.4 if night else 3.2))
			and is_equal_approx(rim.light_energy, radius * (2.9 if night else 2.3)),
			"preserve the original hub study lights by " + ("night" if night else "day"))
	check(key.global_basis.z.dot((key.global_position - area.focus).normalized()) > 0.999,
		"aim the work light at the selected art")
	check(not key.shadow_enabled and not rim.shadow_enabled, "avoid extra shadow maps")
	check(rim.visible == (PostFX.quality() in ["high", "ultra"]), "keep the rim on High and Ultra")
	var close := Vector3(-12, 4, 9)
	marks.append({"focus": close, "transform": Transform3D(Basis.IDENTITY, close + Vector3.BACK * 3)})
	rig.aim(area, true, true, 2)
	check(key.global_basis.z.dot((key.global_position - close).normalized()) > 0.999,
		"retarget the local lights for a separate inspection mark")
	print("== %d failed ==" % failures)
	get_tree().quit(1 if failures else 0)
