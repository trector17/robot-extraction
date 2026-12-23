extends Node
## Mesh / rig-node counts per detail level for a few robots (why do draw calls stay high?).
func _ready() -> void:
	await get_tree().process_frame
	PartModels.merge_far = false
	for id in ["brawler_hull", "walker_legs", "heavy_treads", "scrap_rifle", "overclock_core", "bucket_helm"]:
		for lod in [0, 1, 2]:
			var m := PartModels.instance(id, "enemy", lod)
			var meshes := m.find_children("*", "MeshInstance3D", true, false)
			var roles := {}
			var blocked := 0
			for mi in meshes:
				var cur: Node = mi
				var still := true
				while cur != null and cur != m:
					if not (cur is MeshInstance3D) and not PartModels.STILL_ROLES.has(PartModels._role(cur)):
						still = false
						roles[PartModels._role(cur)] = int(roles.get(PartModels._role(cur), 0)) + 1
						break
					cur = cur.get_parent()
				if not still:
					blocked += 1
			var mats := {}
			for mi in meshes:
				mats[String(mi.get_meta("glb_material"))] = true
			print(id, " lod", lod, " meshes ", meshes.size(), " blocked ", blocked, " ", roles, " materials ", mats.size())
			m.free()
	get_tree().quit()
