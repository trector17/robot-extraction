extends Node
## Palette preferences and source restoration without a GLB pack or a raid.

const Palette := preload("res://scripts/deploy/rustfield_palette.gd")
const VALID := '{"format":"scrapline-rustfield-v1","districts":{"rust_town":"sage","old_foundry":"source"}}'
const CUSTOM := '{"format":"scrapline-rustfield-v1","districts":{"rust_town":"oxide"},' + \
	'"assets":{"rust_town":{"town_substation":"sage","salvage_pallet":"district"}}}'
var failures := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func _preferences() -> void:
	var bytes := VALID.to_utf8_buffer()
	var result := {"districts": {"rust_town": "sage", "old_foundry": "source"}, "assets": {}}
	_check(Palette.parse_preferences(bytes) == result, "Valid tracker subset")
	var full := VALID.rpad(Palette.MAX_BYTES).to_utf8_buffer()
	_check(Palette.parse_preferences(full) == result, "Exact 8 KiB boundary")
	full.append(32)
	_check(Palette.parse_preferences(full).is_empty(), "Oversized file")
	for text in [
		"", "null", "[]", "{", VALID + "junk", VALID.left(-1),
		VALID.replace("v1", "v2"), VALID.replace('"scrapline-rustfield-v1"', "[]"),
		VALID.replace('"districts"', '"locations"'), VALID.replace("rust_town", "annex"),
		VALID.replace('"sage"', 'null'), VALID.replace('"sage"', '["sage"]'),
		VALID.replace("sage", "SAGE"), VALID.replace("source", "blue"),
		VALID.replace('}}', ', }}'), VALID.replace('}}', '}, "extra":0}'),
		VALID.replace('}}', ', "rust_town":"oxide"}}'),
		CUSTOM.replace("town_substation", "vault_lock"), CUSTOM.replace("salvage_pallet", "crate"),
		CUSTOM.replace("rust_town", "unknown"), CUSTOM.replace('"sage"', '"ruby"'),
		CUSTOM.replace('"sage"', 'null'), CUSTOM.replace("salvage_pallet", "town_substation"),
		CUSTOM.replace('"rust_town":{"town_substation":"sage","salvage_pallet":"district"}', '"rust_town":[]'),
		VALID.left(-1) + ',"assets":null}',
	]:
		_check(Palette.parse_preferences(text.to_utf8_buffer()).is_empty(), "Accepted invalid preferences " + text)
	bytes.append(255)
	_check(Palette.parse_preferences(bytes).is_empty(), "Invalid encoding")
	if OS.has_feature("editor"):
		_check(Palette.file_path([]).is_empty(), "Editor inherited a global preference")
	_check(Palette.preferences("").is_empty(), "Empty path")
	_check(Palette.preferences("relative.json").is_empty(), "Relative path")
	_check(Palette.requested(["--rustfield-palette=sky"]) == "district", "Invalid CLI fallback")

	# An auto-deleted file in the OS temp directory exercises the explicit
	# path without creating or touching a real tracker preference.
	var temp := FileAccess.create_temp(FileAccess.WRITE_READ, "rf-paint-", "json")
	_check(temp != null, "Cannot create temporary preferences")
	if not temp:
		return
	temp.store_string(VALID)
	temp.flush()
	var path := temp.get_path_absolute()
	var file_arg := Palette.FILE_FLAG + path
	var palette := Palette.new()
	palette.configure([file_arg])
	_check(palette.choices == result.districts and palette.asset_choices.is_empty() and palette.active == "district", "Explicit preferences")
	_check(palette.selection("rust_town", "town_substation") == "sage", "District override")
	_check(palette.selection("old_foundry", "foundry_annex") == "source", "Annex inheritance")
	_check(palette.selection("container_port", "yard_lift") == "sand", "Missing district fallback")
	_check(palette.selection("container_port", "freight") == "slate", "Per-asset fallback")
	_check(palette.selection("container_port", "dock_weeds") == "source", "Protected vegetation")
	for id in Palette.ids():
		palette.configure([file_arg, Palette.FLAG + id])
		var expected := "sage" if id == "district" else id
		_check(palette.selection("rust_town", "town_substation") == expected, "Global precedence " + id)
	temp.seek(0)
	temp.store_string(CUSTOM)
	temp.flush()
	palette.configure([file_arg])
	_check(palette.selection("rust_town", "town_substation") == "sage", "Substation override")
	_check(palette.selection("rust_town", "breakers_heap") == "oxide", "District still active beside it")
	_check(palette.selection("rust_town", "salvage_pallet") == "sand", "Restore authored pallet")
	palette.configure([file_arg, Palette.FLAG + "slate"])
	_check(palette.selection("rust_town", "town_substation") == "slate", "Global over asset")
	temp.seek(0)
	temp.store_string(CUSTOM.replace("town_substation", "other_equipment"))
	temp.flush()
	palette.configure([file_arg])
	_check(palette.choices.is_empty() and palette.asset_choices.is_empty(), "Partially applied invalid choices")
	temp.store_buffer(full)
	temp.flush()
	palette.configure([file_arg])
	_check(palette.choices.is_empty(), "Oversized override retained stale preferences")
	temp = null
	palette.configure([file_arg])
	_check(palette.selection("rust_town", "town_substation") == "slate", "Missing file fallback")


func _surfaces() -> void:
	var palette := Palette.new()
	var root := Node3D.new()
	var group := Node3D.new()
	group.set_meta("service_lane", Rect2())
	root.add_child(group)
	var plant := Node3D.new()
	plant.set_meta("district_id", "rust_town")
	plant.set_meta("review_asset", "town_substation")
	group.add_child(plant)
	var material := StandardMaterial3D.new()
	material.resource_name = "FoundryEnamel"
	var image := Image.create(2, 2, true, Image.FORMAT_RGBA8)
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.roughness_texture = ImageTexture.create_from_image(image)
	material.metallic_texture = material.roughness_texture
	var graphics := material.duplicate() as BaseMaterial3D
	graphics.resource_name = "FoundryGraphics"
	var mesh := ArrayMesh.new()
	var arrays := BoxMesh.new().get_mesh_arrays()
	for source in [material, graphics]:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, source)
	for i in 3:
		var level := MeshInstance3D.new()
		level.mesh = mesh
		level.transparency = 0.5
		plant.add_child(level)
	var first: MeshInstance3D = plant.get_child(0)
	_check(palette.apply(root, "district"), "Missing district palette")
	var shared := first.get_surface_override_material(0) as ShaderMaterial
	_check(shared != null, "Paint missing")
	if shared:
		_check(shared.get_shader_parameter("enamel") == material.albedo_texture, "Copied albedo")
		_check(shared.get_shader_parameter("orm") == material.metallic_texture, "Copied metal/roughness")
		for id in ["sand", "sage", "source", "slate", "oxide", "district"]:
			_check(palette.apply(root, id), "Missing palette " + id)
			_check(not palette.apply(root, "neon") and palette.active == id, "Invalid selection changed state")
			for level in plant.get_children():
				_check(level.mesh == mesh and level.transparency == 0.5, "Changed geometry or fade")
				_check(level.get_active_material(1) == graphics, "Overrode graphics")
				if id == "source":
					_check(level.get_surface_override_material(0) == null, "Source override retained")
				else:
					var name_id: String = "slate" if id == "district" else id
					_check(level.get_active_material(0) == shared, "Lost cached material")
					_check(shared.get_shader_parameter("body_paint") == Palette.COATS[name_id][0], "Wrong paint")
	# Two props sharing the same underlying test mesh should display two
	# colours simultaneously, with identical settings on repeated props.
	var rules := Palette.parse_preferences(CUSTOM.to_utf8_buffer())
	palette.choices = rules.districts
	palette.asset_choices = rules.assets
	var piles := []
	for i in 2:
		var pile := Node3D.new()
		pile.set_meta("district_id", "rust_town")
		pile.set_meta("review_asset", "breakers_heap")
		var level := MeshInstance3D.new()
		level.mesh = mesh
		pile.add_child(level)
		group.add_child(pile)
		piles.append(level)
	palette.apply(root, "district")
	var nearby := piles[0].get_active_material(0) as ShaderMaterial
	_check(nearby != null and nearby == piles[1].get_active_material(0), "Repeated prop sharing")
	if shared and nearby:
		_check(shared.get_shader_parameter("body_paint") == Palette.COATS.sage[0], "Asset lost its finish")
		_check(nearby.get_shader_parameter("body_paint") == Palette.COATS.oxide[0], "Adjacent finish changed")
	_check(mesh.surface_get_material(0) == material, "Modified original surface")
	root.free()


func _ready() -> void:
	_preferences()
	_surfaces()
	print("Rustfield palette checks. Failures ", failures)
	get_tree().quit(1 if failures else 0)
