class_name ShadowTrim
extends RefCounted
## Takes shadow casting away from things whose shadow nobody can see: text
## (Label3D), flat sprites and meshes smaller than MIN_SIZE metres in every
## direction (bolts, handles, tiny props). Shadows are about half of the
## hub's draw calls (lag report 12/22, cause 4), and most of them come from
## many small pieces. Run it once over a finished scene root.
##
## A node opts out with meta "keep_shadow" (set it on a small piece whose
## shadow matters). Nodes that already cast nothing are left alone.

const MIN_SIZE := 0.3   # metres, largest side of the mesh at its world scale


## Returns how many nodes stopped casting a shadow.
static func trim(root: Node, min_size: float = MIN_SIZE) -> int:
	var n := 0
	if root == null:
		return n
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := node as GeometryInstance3D
		if gi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF or gi.has_meta("keep_shadow"):
			continue
		if gi is Label3D or gi is SpriteBase3D:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n += 1
		elif gi is MeshInstance3D:
			var mi := gi as MeshInstance3D
			if mi.mesh == null:
				continue
			var size := mi.mesh.get_aabb().size
			var sc := mi.global_transform.basis.get_scale() if mi.is_inside_tree() else mi.scale
			var biggest := maxf(size.x * absf(sc.x), maxf(size.y * absf(sc.y), size.z * absf(sc.z)))
			if biggest < min_size:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				n += 1
	return n
