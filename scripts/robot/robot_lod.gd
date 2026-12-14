class_name RobotLOD
extends RefCounted
## C52 robot LOD: small detail meshes on a robot (bolts, rivets, rails,
## vents, decal plates) stop drawing beyond DETAIL_END metres, using
## GeometryInstance3D visibility ranges, so a yard full of distant bots costs
## far fewer draw calls. The silhouette (armour, legs, weapons) always stays,
## and so does every glowing piece (eyes, seams, core, faction lights from
## C53): those are what make a bot readable at range.
##
## RobotBuilder.build() calls apply() on the model it just built. Meshes
## added later (C53 faction marks, paint decals) are untouched unless they
## set meta "lod_detail" = true and apply() runs again.

const META := "robot_lod"          # set on the robot's visual root
const DETAIL_MAX := 0.2            # longest side (m, robot space) that counts as detail
const DETAIL_END := 50.0           # metres
const DETAIL_MARGIN := 6.0         # hysteresis, so details don't flicker at the edge
const DETAIL_META := "robot_lod_detail"


## Ranges the small detail meshes under `root`; returns how many.
static func apply(root: Node3D) -> int:
	root.set_meta(META, true)
	var n := 0
	for mi in _meshes(root):
		if mi.has_meta(DETAIL_META) or is_detail(mi, root):
			mi.set_meta(DETAIL_META, true)
			mi.visibility_range_end = DETAIL_END
			mi.visibility_range_end_margin = DETAIL_MARGIN
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
			n += 1
	return n


static func is_detail(mi: MeshInstance3D, root: Node3D) -> bool:
	if mi.mesh == null or mi.visibility_range_end > 0.0:
		return false
	if mi.has_meta("lod_detail"):
		return bool(mi.get_meta("lod_detail"))
	if String(mi.get_meta("paint_role", "")) == "glow" or _emissive(mi):
		return false
	var ab := _rel_xform(root, mi) * mi.mesh.get_aabb()
	return ab.get_longest_axis_size() <= DETAIL_MAX


static func _emissive(mi: MeshInstance3D) -> bool:
	var m := mi.material_override as BaseMaterial3D
	return m != null and m.emission_enabled


static func _meshes(n: Node, out: Array = []) -> Array:
	for c in n.get_children():
		if c is MeshInstance3D:
			out.append(c)
		_meshes(c, out)
	return out


static func _rel_xform(top: Node3D, n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur and cur != top:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


## Perf A/B (tests/perf_report): draw every detail again at any range.
## apply() on the same root restores the ranges.
static func clear(root: Node3D) -> void:
	for mi in _meshes(root):
		if mi.has_meta(DETAIL_META):
			mi.visibility_range_end = 0.0
			mi.visibility_range_end_margin = 0.0
