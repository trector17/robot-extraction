extends RefCounted
## One cached, static mesh per level per model. Imported nodes never enter
## the room, so GLB collision, cameras, scripts and animation cannot run.

# Number of distinct PNGs referenced by the full, middle and far GLBs.
const ASSETS := {
	"town_substation": [4, 4, 4], "pike_filter": [4, 4, 4], "redline_checkpoint": [4, 4, 4],
	"scrap_winch": [4, 4, 4], "crusher_rolls": [4, 4, 4], "vault_lock": [4, 4, 4],
	"yard_lift": [17, 15, 13], "salvage_pallet": [17, 15, 15], "freight": [2, 2, 2],
	"yard_wreck": [2, 2, 2], "pipe_skid": [2, 2, 2], "breakers_heap": [2, 2, 2],
	"dock_weeds": [0, 0, 0], "foundry_annex": [2, 2, 2],
}
const SUFFIX := [".glb", "_lod1.glb", "_lod2.glb"]
const Pack := preload("res://scripts/deploy/rustfield_pack.gd")
var parts := {}


func prepare(folder: String) -> Error:
	var pack := Pack.new()
	var err := pack.open(folder)
	if err != OK:
		return err
	# A missing pack must never leave a partly installed set.
	for stem in ASSETS:
		for suffix in SUFFIX:
			if not pack.contains(stem + suffix):
				return ERR_FILE_NOT_FOUND
	var loaded := {}
	for stem in ASSETS:
		var levels := []
		var bounds := AABB()
		for tier in SUFFIX.size():
			var mesh := pack.read_mesh(stem + SUFFIX[tier], ASSETS[stem][tier])
			if not mesh:
				return ERR_FILE_CORRUPT
			levels.append({"mesh": mesh, "pose": Transform3D.IDENTITY})
			var box := mesh.get_aabb()
			if not box.is_finite() or not box.has_volume() or absf(box.position.y) > 0.025:
				return ERR_INVALID_DATA
			bounds = bounds.merge(box) if bounds.has_volume() else box
		loaded[stem] = {"levels": levels, "box": bounds}
	parts = loaded
	return OK


func place(parent: Node3D, id: String, stem: String, poses: Array) -> void:
	var art := Node3D.new()
	art.name = stem
	art.set_meta("district_id", id)
	art.set_meta("review_asset", stem)
	parent.add_child(art, true)
	var item: Dictionary = parts[stem]
	var ranges := [0.0, 23.0, 63.0, 154.0]
	if stem == "dock_weeds":
		ranges = [0.0, 12.0, 31.0, 65.0]
	elif stem == "foundry_annex":
		ranges = [0.0, 34.0, 96.0, 230.0]
	var box: AABB = poses[0] * item.box
	for p in poses:
		box = box.merge(p * item.box)
	for i in item.levels.size():
		var level: Dictionary = item.levels[i]
		var node: GeometryInstance3D
		if poses.size() == 1:
			var single := MeshInstance3D.new()
			single.mesh = level.mesh
			single.transform = poses[0] * level.pose
			node = single
		else:
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = level.mesh
			batch.instance_count = poses.size()
			for j in poses.size():
				batch.set_instance_transform(j, poses[j] * level.pose)
			var group := MultiMeshInstance3D.new()
			group.multimesh = batch
			node = group
		node.name = "Detail%d" % i
		node.set_meta("review_lod", i)
		node.set_meta("no_auto_surface", true)
		# Same conservative centre for all three levels avoids near/far gaps.
		node.custom_aabb = node.transform.affine_inverse() * box
		node.visibility_range_begin = ranges[i]
		node.visibility_range_end = ranges[i + 1]
		if i == 2 or stem == "dock_weeds":
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		art.add_child(node)
