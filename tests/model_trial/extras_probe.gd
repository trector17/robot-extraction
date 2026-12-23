extends Node
## Which nodes carry the triangles of a far-model robot?
func _ready() -> void:
	await get_tree().process_frame
	PartModels.enabled = true
	PartModels.build_lod = 2
	var lo: Dictionary = PartDB.enemy_types[PartDB.enemy_types.keys()[0]].get("loadout", {})
	var r := Node3D.new()
	add_child(r)
	RobotBuilder.build(r, lo, "enemy")
	for mi in r.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).mesh
		var arr := m.surface_get_arrays(0)
		var idx: Variant = arr[Mesh.ARRAY_INDEX]
		var t: int = (idx.size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		print(r.get_path_to(mi), " ", t, " has part_model ancestor: ", _has(mi))
	get_tree().quit()
func _has(n: Node) -> bool:
	while n:
		if n.has_meta("part_model"): return true
		n = n.get_parent()
	return false
