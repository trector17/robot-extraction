class_name MeshBake
extends RefCounted
## Static mesh merge for models made of many small boxes (enemy bots, drones,
## loot containers). A bot is built from about 170 separate MeshInstance3Ds and
## a container from about 20; every one is a node, a culling entry and (when
## seen) a draw call. After a model is fully built, painted and marked, bake()
## folds the meshes that share a joint and a material look into one
## MeshInstance3D per look. Triangles and picture stay the same; a bot ends up
## with about a third of the meshes (the rest are animated parts and glows).
##
## What is merged: visible MeshInstance3Ds with one StandardMaterial3D
## (material_override), triangle surfaces with CPU-side arrays (primitive
## meshes, and MeshKit meshes, which keep theirs), uniform scale, no script.
## Meshes are grouped per "scope" (the nearest joint that is not itself
## merged, so each joint keeps its own meshes and RobotAnim, the damage droop
## and part hiding keep working) and per look: material settings, family,
## shadow mode and visibility range must match. Opaque, non-glowing meshes
## that differ only in colour merge too: the colour moves to vertex colours
## and the shared material is white, so damage tint (white darkened) and the
## surface family still work.
##
## What is left alone (kept exactly as built):
##   - anything the caller lists in `protect` (RobotAnim's wheels, hips,
##     spinners, flames, pulses, a container's lid and blinkers) and every
##     node above them up to the root;
##   - meshes that are hidden, carry a non-Node3D child, have a surface
##     material of their own, or use tangent-space normal maps without
##     triplanar mapping;
##   - non-mesh nodes (muzzles, lights, labels, hitboxes): they are moved to
##     the joint with their world pose unchanged when a merged mesh used to
##     parent them.
##
## The merged mesh copies the first member's meta (base_color, paint_role,
## ...), so tint_pivot and the auto surface pass see an ordinary mesh. Opt a
## node (and its subtree) out with meta "no_bake". Visual only: collision and
## hitboxes are separate nodes and do not change.

const META_OPT_OUT := "no_bake"
const META_BAKED := "mesh_baked"
## Meta on a Mesh holding its surfaces' arrays on the CPU ([arrays, ...]),
## so merging never reads a mesh back from the GPU (MeshKit sets it).
const ARRAYS_META := "cpu_arrays"
## Meta on a mesh that must match for two meshes to merge.
const META_KEYS := ["no_auto_surface", "lod_detail", "robot_lod_detail", "draw_lod"]

## Perf A/B switch (tests, probes): false makes bake() a no-op. A game run
## with the user argument --no-bake (after --) starts with it off.
static var enabled := not OS.get_cmdline_user_args().has("--no-bake")

var _protected := {}     # Node -> true (never merged, never reparented)
var _groups := {}        # scope instance id -> {"scope": Node3D, "looks": {sig: [[mi, xf], ...]}}
var _moves := []         # [node, scope, xf] non-mesh nodes to re-home
var _dead := []          # merged meshes to free
var _info := {}          # MeshInstance3D -> {"arrays": [..], "fmt": [..], "verts": int}
var _emitted := 0
var stats := {"meshes_before": 0, "meshes_after": 0}


## Merges `root`'s static meshes. `protect` lists nodes (and everything above
## them up to `root`) that must stay untouched. Returns {meshes_before,
## meshes_after}.
static func bake(root: Node3D, protect: Array = []) -> Dictionary:
	var b := MeshBake.new()
	if not enabled or root == null:
		return b.stats
	for n in protect:
		var cur: Node = n as Node
		while cur != null and cur != root and not b._protected.has(cur):
			b._protected[cur] = true
			cur = cur.get_parent()
	b._collect(root, root, Transform3D.IDENTITY)
	b._apply()
	return b.stats


## Number of MeshInstance3Ds under `root` (for before/after reports).
static func count_meshes(root: Node) -> int:
	return root.find_children("*", "MeshInstance3D", true, false).size()


func _collect(node: Node, scope: Node3D, xf: Transform3D) -> void:
	for c in node.get_children():
		if c.has_meta(META_OPT_OUT) or c.has_meta(META_BAKED):
			continue
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			stats["meshes_before"] += 1
			if _bakeable(mi):
				_add_member(mi, scope, xf * mi.transform)
				continue
		if c is Node3D:
			# a joint, a protected or hidden mesh, a muzzle...: its own scope
			_collect(c, c as Node3D, Transform3D.IDENTITY)


func _add_member(mi: MeshInstance3D, scope: Node3D, cxf: Transform3D) -> void:
	var sig: int = _signature(mi)
	var entry: Dictionary = _groups.get(scope.get_instance_id(), {})
	if entry.is_empty():
		entry = {"scope": scope, "looks": {}}
		_groups[scope.get_instance_id()] = entry
	var looks: Dictionary = entry["looks"]
	if not looks.has(sig):
		looks[sig] = []
	(looks[sig] as Array).append([mi, cxf])
	# Children of a mesh that is going to be merged: more meshes join the same
	# scope (their pose composed through the merged parent); anything else
	# moves to the scope with its world pose kept.
	for c in mi.get_children():
		if c.has_meta(META_OPT_OUT):
			continue
		if c is MeshInstance3D:
			stats["meshes_before"] += 1
			if _bakeable(c as MeshInstance3D):
				_add_member(c as MeshInstance3D, scope, cxf * (c as Node3D).transform)
				continue
		if c is Node3D:
			_moves.append([c, scope, cxf * (c as Node3D).transform])
			_collect(c, c as Node3D, Transform3D.IDENTITY)


## CPU-side arrays of surface `s`, or [] when the mesh would have to be read
## back from the GPU (it then stays unmerged).
static func _surface_arrays(mesh: Mesh, s: int) -> Array:
	if mesh is PrimitiveMesh:
		return mesh.surface_get_arrays(0) if s == 0 else []
	if mesh.has_meta(ARRAYS_META):
		var l: Array = mesh.get_meta(ARRAYS_META)
		return l[s] if s < l.size() else []
	return []


func _bakeable(mi: MeshInstance3D) -> bool:
	if _protected.has(mi) or not mi.visible or mi.mesh == null or mi.get_script() != null:
		return false
	if mi.has_meta(FactionMarks.MARK_META):
		return false   # friend/foe lights: other systems find and recolour them
	var m := mi.material_override as StandardMaterial3D
	if m == null:
		return false
	var mesh := mi.mesh
	var n := mesh.get_surface_count()
	if n == 0:
		return false
	var surfaces := []
	var fmts := []
	var verts := 0
	for s in n:
		if mi.get_surface_override_material(s) != null:
			return false
		var a := _surface_arrays(mesh, s)
		if a.is_empty() or a[Mesh.ARRAY_VERTEX] == null:
			return false
		var fmt := _format(a)
		if (fmt & Mesh.ARRAY_FORMAT_TANGENT) != 0 and m.normal_enabled and not m.uv1_triplanar:
			return false   # tangent space would need re-deriving
		if (fmt & Mesh.ARRAY_FORMAT_TEX_UV2) != 0:
			return false
		surfaces.append(a)
		fmts.append(fmt & ~Mesh.ARRAY_FORMAT_TANGENT)   # tangents are dropped: nothing reads them here
		verts += (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var sc := mi.transform.basis.get_scale()
	if absf(sc.x - sc.y) > 0.001 or absf(sc.y - sc.z) > 0.001 or sc.x < 0.0001:
		return false
	for ch in mi.get_children():
		if not (ch is Node3D):
			return false
	_info[mi] = {"arrays": surfaces, "fmt": fmts, "verts": verts}
	return true


## The ARRAY_FORMAT_* bits that matter for merging, read off a surface's arrays.
static func _format(a: Array) -> int:
	var f := 0
	if a[Mesh.ARRAY_NORMAL] != null: f |= Mesh.ARRAY_FORMAT_NORMAL
	if a[Mesh.ARRAY_TANGENT] != null: f |= Mesh.ARRAY_FORMAT_TANGENT
	if a[Mesh.ARRAY_COLOR] != null: f |= Mesh.ARRAY_FORMAT_COLOR
	if a[Mesh.ARRAY_TEX_UV] != null: f |= Mesh.ARRAY_FORMAT_TEX_UV
	if a[Mesh.ARRAY_TEX_UV2] != null: f |= Mesh.ARRAY_FORMAT_TEX_UV2
	return f


## True when the colour can ride on the vertices: an opaque, non-glowing
## material that does not already use vertex colours. Such meshes that differ
## only in colour merge into one mesh (colour baked per vertex, material
## albedo white).
static func _colour_mergeable(mi: MeshInstance3D, info: Dictionary) -> bool:
	var m := mi.material_override as StandardMaterial3D
	if m.emission_enabled or m.vertex_color_use_as_albedo or m.albedo_color.a < 0.999:
		return false
	for f in info["fmt"]:
		if (int(f) & Mesh.ARRAY_FORMAT_COLOR) != 0:
			return false
	return true


## True when SurfaceMats' automatic pass would give this mesh's plain
## material an object family once it is in the tree (not for glowing,
## textured, or "no_auto_surface" meshes, which keep their own finish).
static func _gets_auto_family(mi: MeshInstance3D, m: StandardMaterial3D) -> bool:
	return PostFX.detail_textures() and not mi.has_meta("no_auto_surface") and SurfaceMats._plain(m)


## The object family the automatic surface pass would give this plain
## material (SurfaceMats._family_for's small-part rule).
static func _guess_family(m: StandardMaterial3D) -> String:
	var fam := SurfaceMats.guess_family(m.albedo_color)
	if fam == "paint" or (fam == "steel" and m.metallic < 0.5):
		fam = "matte"
	elif fam == "rust" and m.metallic < 0.3:
		fam = "matte"
	return fam


## Key of a mesh's look: meshes with the same key (in the same scope) merge.
func _signature(mi: MeshInstance3D) -> int:
	var m := mi.material_override as StandardMaterial3D
	var fam := String(m.get_meta("surface_family", ""))
	if fam == "" and _gets_auto_family(mi, m):
		fam = "~" + _guess_family(m)   # what the automatic surface pass will give it
	var by_colour := _colour_mergeable(mi, _info[mi])
	var key: Array = [fam, null if by_colour else m.albedo_color, m.emission_enabled,
		m.emission if m.emission_enabled else null, m.emission_energy_multiplier if m.emission_enabled else 0.0,
		m.metallic, m.roughness, m.metallic_specular, m.rim_enabled, m.rim, m.clearcoat_enabled, m.clearcoat,
		m.transparency, m.cull_mode, m.shading_mode, m.vertex_color_use_as_albedo, m.uv1_scale,
		m.albedo_texture, m.normal_texture, m.roughness_texture,
		mi.cast_shadow, mi.visibility_range_end, mi.visibility_range_end_margin, mi.visibility_range_fade_mode, mi.layers,
		_info[mi]["fmt"]]
	for k in META_KEYS:
		if mi.has_meta(k):
			key.append(k)
			key.append(mi.get_meta(k))
	return key.hash()


func _apply() -> void:
	for sid in _groups:
		var entry: Dictionary = _groups[sid]
		var scope: Node3D = entry["scope"]
		var looks: Dictionary = entry["looks"]
		for sig in looks:
			_emit(scope, looks[sig])
	for mv in _moves:
		var n: Node3D = mv[0]
		var scope: Node3D = mv[1]
		if n.get_parent():
			n.get_parent().remove_child(n)
		scope.add_child(n)
		n.transform = mv[2]
	for d in _dead:
		if is_instance_valid(d):
			var p: Node = (d as Node).get_parent()
			if p:
				p.remove_child(d)
			(d as Node).queue_free()
	stats["meshes_after"] = stats["meshes_before"] - _dead.size() + _emitted


func _emit(scope: Node3D, members: Array) -> void:
	var first: MeshInstance3D = members[0][0]
	if members.size() == 1:
		# nothing to merge with: keep the node, just re-home it in the scope
		if first.get_parent() != scope:
			first.get_parent().remove_child(first)
			scope.add_child(first)
		first.transform = members[0][1]
		return
	var fmt0 := int((_info[first]["fmt"] as Array)[0])
	var by_colour := _colour_mergeable(first, _info[first])
	var has_normal := (fmt0 & Mesh.ARRAY_FORMAT_NORMAL) != 0
	var has_uv := (fmt0 & Mesh.ARRAY_FORMAT_TEX_UV) != 0
	var has_col := (fmt0 & Mesh.ARRAY_FORMAT_COLOR) != 0
	var pos := PackedVector3Array()
	var nor := PackedVector3Array()
	var uv := PackedVector2Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	for e in members:
		var mi: MeshInstance3D = e[0]
		var xf: Transform3D = e[1]
		var rot := Transform3D(xf.basis.orthonormalized(), Vector3.ZERO)
		var tint := (mi.material_override as StandardMaterial3D).albedo_color
		for a in (_info[mi]["arrays"] as Array):
			var off := pos.size()
			var src_pos: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			pos.append_array(xf * src_pos)
			if has_normal:
				nor.append_array(rot * (a[Mesh.ARRAY_NORMAL] as PackedVector3Array))
			if has_uv:
				uv.append_array(a[Mesh.ARRAY_TEX_UV])
			if by_colour:
				var seg := PackedColorArray()
				seg.resize(src_pos.size())
				seg.fill(tint)
				col.append_array(seg)
			elif has_col:
				col.append_array(a[Mesh.ARRAY_COLOR])
			var at := idx.size()
			if a[Mesh.ARRAY_INDEX] == null:   # plain triangle list
				var vn := src_pos.size()
				idx.resize(at + vn)
				for i in vn:
					idx[at + i] = off + i
			else:
				var src_idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
				var n := src_idx.size()
				idx.resize(at + n)
				for i in n:
					idx[at + i] = src_idx[i] + off
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	if has_normal:
		arrays[Mesh.ARRAY_NORMAL] = nor
	if has_uv:
		arrays[Mesh.ARRAY_TEX_UV] = uv
	if by_colour or has_col:
		arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := first.material_override as StandardMaterial3D
	var auto_family := "" if (mat.has_meta("surface_family") or not _gets_auto_family(first, mat)) else _guess_family(mat)
	if by_colour:
		if mat.get_reference_count() > 2:   # shared with a mesh that stays: leave it alone
			var shared := mat
			mat = shared.duplicate() as StandardMaterial3D
			for k in shared.get_meta_list():
				mat.set_meta(k, shared.get_meta(k))
		mat.albedo_color = Color.WHITE
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		if auto_family != "":
			SurfaceMats.detail_family(mat, auto_family)
	var merged := MeshInstance3D.new()
	merged.name = "Baked"
	merged.mesh = mesh
	merged.material_override = mat
	merged.cast_shadow = first.cast_shadow
	merged.layers = first.layers
	merged.visibility_range_end = first.visibility_range_end
	merged.visibility_range_end_margin = first.visibility_range_end_margin
	merged.visibility_range_fade_mode = first.visibility_range_fade_mode
	for k in first.get_meta_list():
		merged.set_meta(k, first.get_meta(k))
	if by_colour:
		merged.set_meta("base_color", Color.WHITE)   # damage tint darkens white x vertex colour
	merged.set_meta(META_BAKED, true)
	scope.add_child(merged)
	_emitted += 1
	for e in members:
		_dead.append(e[0])
