extends RefCounted
## Static paint on the optional Rustfield meshes. No writes to the GLB
## resources. A placement shares its surface overrides across all LODs.

const PAINT := preload("res://scripts/deploy/rustfield_palette.gdshader")
const IDS := ["district", "oxide", "sand", "slate", "sage", "source"]
const FILE := "Rustfield-Palettes.json"
const FORMAT := "scrapline-rustfield-v1"
const MAX_BYTES := 8192
const FILE_FLAG := "--rustfield-palette-file="
const FLAG := "--rustfield-palette="

# Body and secondary enamel in sRGB. These are the paint midtones,
# before the authored soot, oxidation, worn edges and scratches.
const COATS := {
	"oxide": [Color("784c36"), Color("95714b")],
	"sand": [Color("8c7757"), Color("71523a")],
	"slate": [Color("515b5d"), Color("92724d")],
	"sage": [Color("65694f"), Color("866348")],
}

# One row per district. An asset can have a different default and
# brightness at each stop. The third value is its main authored UV cell.
const SITES := {
	"rust_town": {
		"town_substation": ["slate", 0.86, 5],
		"breakers_heap": ["oxide", 0.74, 2],
		"salvage_pallet": ["sand", 0.82, 0],
	},
	"container_port": {
		"yard_lift": ["sand", 1.07, 0],
		"salvage_pallet": ["oxide", 0.90, 0],
		"freight": ["slate", 0.77, 0],
		"breakers_heap": ["sage", 0.77, 2],
	},
	"scrap_hills": {
		"scrap_winch": ["oxide", 1.04, 1],
		"breakers_heap": ["slate", 0.74, 2],
		"salvage_pallet": ["sage", 0.83, 0],
	},
	"old_foundry": {
		"yard_wreck": ["oxide", 0.85, 0],
		"pipe_skid": ["slate", 0.91, 2],
		"foundry_annex": ["sage", 0.78, 2],
	},
	"pike_street": {
		"pike_filter": ["sage", 0.94, 4],
		"pipe_skid": ["oxide", 0.88, 2],
	},
	"vault_works": {
		"vault_lock": ["slate", 0.79, 5],
		"pipe_skid": ["sand", 0.72, 2],
	},
	"redline_row": {
		"redline_checkpoint": ["oxide", 0.96, 0],
		"salvage_pallet": ["slate", 0.78, 0],
	},
	"crusher_heap": {
		"crusher_rolls": ["sand", 0.88, 1],
		"breakers_heap": ["oxide", 0.74, 2],
	},
}
# Only known painted materials. In particular the print and lamp
# surfaces, including FoundryGraphics, never get a replacement material.
const SHEETS := {
	"FoundryEnamel": 1,
	"M08_Salvage": 2,
	"T93_Salvage": 2,
	"Rustfield • RFYU 205117": 3,
	"RF17_Ochre": 4,
	"RF17_Edge": 5,
	"RF17_Marine": 6,
	"RF17_Webbing": 7,
}

var active := "district"
var choices := {}
var asset_choices := {}
var _cache := {}


static func ids() -> PackedStringArray:
	return PackedStringArray(IDS)


static func requested(args: PackedStringArray) -> String:
	for arg in args:
		if arg.begins_with(FLAG):
			var value := arg.trim_prefix(FLAG)
			return value if value in IDS else "district"
	return "district"


static func file_path(args: PackedStringArray) -> String:
	for arg in args:
		if arg.begins_with(FILE_FLAG):
			return arg.trim_prefix(FILE_FLAG)
	if OS.has_feature("editor"):
		return ""
	return OS.get_executable_path().get_base_dir().path_join(FILE)


static func preferences(path: String) -> Dictionary:
	if path.is_empty() or not path.is_absolute_path() or not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() > MAX_BYTES:
		return {}
	return parse_preferences(file.get_buffer(MAX_BYTES + 1))


static func parse_preferences(bytes: PackedByteArray) -> Dictionary:
	if bytes.is_empty() or bytes.size() > MAX_BYTES:
		return {}
	for value in bytes:
		if value > 127 or (value < 32 and value not in [9, 10, 13]):
			return {}
	var raw := bytes.get_string_from_ascii()
	var json := JSON.new()
	if json.parse(raw) != OK or not json.data is Dictionary:
		return {}
	var doc: Dictionary = json.data
	if doc.size() != (3 if doc.has("assets") else 2):
		return {}
	if not doc.get("format") is String or doc.format != FORMAT:
		return {}
	if not doc.get("districts") is Dictionary or not doc.get("assets", {}) is Dictionary:
		return {}
	var entries: Dictionary = doc.districts
	var assets: Dictionary = doc.get("assets", {})
	var fields := doc.size() + entries.size() + assets.size()
	for key in entries:
		if not SITES.has(key) or not entries[key] is String or entries[key] not in IDS:
			return {}
	for district in assets:
		if not SITES.has(district) or not assets[district] is Dictionary:
			return {}
		var selections: Dictionary = assets[district]
		fields += selections.size()
		for stem in selections:
			if not SITES[district].has(stem) or not selections[stem] is String or selections[stem] not in IDS:
				return {}
	# Godot tolerates trailing commas and repeated keys. Neither is part
	# of the tracker format. No legal key or value contains a colon.
	var compact := raw.replace(" ", "").replace("\n", "").replace("\r", "").replace("\t", "")
	if raw.count(":") != fields or compact.contains(",}"):
		return {}
	return {"districts": entries, "assets": assets}


func configure(args: PackedStringArray) -> void:
	var rules := preferences(file_path(args))
	choices = rules.get("districts", {})
	asset_choices = rules.get("assets", {})
	active = requested(args)
	_cache.clear()


func selection(district: String, stem: String) -> String:
	var plan: Dictionary = SITES.get(district, {})
	if not plan.has(stem):
		return "source"
	if active != "district":
		return active
	var local: Dictionary = asset_choices.get(district, {})
	var selected: String = local.get(stem, choices.get(district, "district"))
	return plan[stem][0] if selected == "district" else selected


func apply(root: Node3D, id: String) -> bool:
	if id not in IDS or not is_instance_valid(root):
		return false
	active = id
	for group in root.get_children():
		if not group.has_meta("service_lane"):
			continue
		for asset in group.get_children():
			if not asset.has_meta("review_asset"):
				continue
			var stem := String(asset.get_meta("review_asset"))
			var district := String(asset.get_meta("district_id"))
			if not SITES.has(district) or not SITES[district].has(stem):
				continue
			var selected := selection(district, stem)
			asset.set_meta("rustfield_palette", selected)
			for node in asset.get_children():
				_apply_level(node, district, stem, selected)
	return true


func _apply_level(node: GeometryInstance3D, district: String, stem: String, selected: String) -> void:
	var batch := node as MultiMeshInstance3D
	var mesh: Mesh = batch.multimesh.mesh if batch else (node as MeshInstance3D).mesh
	# MultiMesh has a single override for the whole batch. Only the
	# single-surface scrap heaps qualify. Mixed-surface GLBs stay intact.
	if batch and mesh.get_surface_count() != 1:
		return
	for index in mesh.get_surface_count():
		var original := mesh.surface_get_material(index) as BaseMaterial3D
		if not original or not SHEETS.has(original.resource_name):
			continue
		if not original.albedo_texture or not original.roughness_texture or original.metallic_texture != original.roughness_texture:
			continue
		var material: ShaderMaterial
		if selected != "source":
			material = _paint(original, district, stem, selected)
		if batch:
			batch.material_override = material
		else:
			(node as MeshInstance3D).set_surface_override_material(index, material)


func _paint(original: BaseMaterial3D, district: String, stem: String, selected: String) -> ShaderMaterial:
	var key := district + "/" + stem
	if not _cache.has(key):
		_cache[key] = {}
	var shared: Dictionary = _cache[key]
	if not shared.has(original):
		var surface := ShaderMaterial.new()
		surface.shader = PAINT
		surface.set_shader_parameter("enamel", original.albedo_texture)
		surface.set_shader_parameter("orm", original.roughness_texture)
		surface.set_shader_parameter("sheet", SHEETS[original.resource_name])
		surface.set_shader_parameter("primary_cell", SITES[district][stem][2])
		surface.set_shader_parameter("wear_phase", SITES[district][stem][1])
		shared[original] = surface
	var mat: ShaderMaterial = shared[original]
	mat.set_shader_parameter("body_paint", COATS[selected][0])
	mat.set_shader_parameter("trim_paint", COATS[selected][1])
	return mat
