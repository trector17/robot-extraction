class_name HubOcclusion
extends RefCounted
## Occlusion culling for the hub (lag work 12/23). From inside the Pilot Bay
## the camera sees ~1000 meshes in front of it, but the frustum behind the bay
## walls holds 3000-4000 more that nobody can see; frustum culling alone still
## draws all of them. This adds an OccluderInstance3D (a solid box the size of
## the thing) to every big, opaque, solid box in the hub (walls, building
## shells, roofs) so Godot's occlusion culling skips what stands behind them.
## Nothing about the look changes: it only decides what is NOT drawn.
##
## Needs rendering/occlusion_culling/use_occlusion_culling in project.godot.
## Run once over the finished hub (Hub._ready defers it past the modules).
##
## A body opts out with meta "no_occluder". Only a StaticBody3D with a
## BoxShape3D plus a visible, opaque mesh of the same size qualifies, so
## invisible blockers, glass and open frames never hide anything.

const MIN_FACE_M2 := 14.0     # largest face of the box, in square metres
const MIN_THICK_M := 0.1      # thinner than this is a decal, not a wall
const SHRINK := 0.12          # the occluder is smaller than the mesh by this (m): no popping at the surface
const MAX_OCCLUDERS := 220    # each costs CPU in the occlusion raster, keep the biggest

static var last_count := 0


## Returns how many occluders were added under `root`.
static func build(root: Node) -> int:
	if root == null:
		return 0
	var found: Array = []   # [face area, body, box size]
	for node in root.find_children("*", "StaticBody3D", true, false):
		var body := node as StaticBody3D
		if body.has_meta("no_occluder") or not body.is_visible_in_tree():
			continue
		var shape := _box_shape(body)
		if shape == null:
			continue
		var sc := body.global_transform.basis.get_scale()
		var ws := Vector3(shape.size.x * absf(sc.x), shape.size.y * absf(sc.y), shape.size.z * absf(sc.z))
		var dims := [ws.x, ws.y, ws.z]
		dims.sort()
		if dims[0] < MIN_THICK_M or dims[1] * dims[2] < MIN_FACE_M2:
			continue
		if not _has_solid_mesh(body, shape.size):
			continue
		found.append([dims[1] * dims[2], body, shape.size])
	found.sort_custom(func(a, b): return a[0] > b[0])
	var n := 0
	for f in found:
		if n >= MAX_OCCLUDERS:
			break
		var body: StaticBody3D = f[1]
		var size: Vector3 = f[2]
		var occ := OccluderInstance3D.new()
		occ.name = "Occluder"
		var box := BoxOccluder3D.new()
		var sc := body.global_transform.basis.get_scale()
		# Shrink in world metres, whatever the scale of the parents.
		box.size = Vector3(maxf(size.x - SHRINK / maxf(absf(sc.x), 0.001), 0.02),
			maxf(size.y - SHRINK / maxf(absf(sc.y), 0.001), 0.02),
			maxf(size.z - SHRINK / maxf(absf(sc.z), 0.001), 0.02))
		occ.occluder = box
		body.add_child(occ)
		n += 1
	last_count = n
	return n


static func _box_shape(body: StaticBody3D) -> BoxShape3D:
	var shape: BoxShape3D = null
	for c in body.get_children():
		if c is CollisionShape3D and not (c as CollisionShape3D).disabled:
			if shape != null:
				return null   # several shapes: not a plain box
			shape = (c as CollisionShape3D).shape as BoxShape3D
			if shape == null or (c as CollisionShape3D).transform != Transform3D.IDENTITY:
				return null
	return shape


## A visible, fully opaque mesh child whose bounds match the collision box.
static func _has_solid_mesh(body: StaticBody3D, box: Vector3) -> bool:
	for c in body.get_children():
		var mi := c as MeshInstance3D
		if mi == null or not mi.visible or mi.mesh == null:
			continue
		if mi.transform != Transform3D.IDENTITY or mi.layers & 1 == 0:
			continue
		var s := mi.mesh.get_aabb().size
		if absf(s.x - box.x) > 0.12 or absf(s.y - box.y) > 0.12 or absf(s.z - box.z) > 0.12:
			continue
		var m: Material = mi.material_override if mi.material_override else mi.get_active_material(0)
		var sm := m as StandardMaterial3D
		if sm == null:
			continue   # shaders (glass, holograms, water) may be see-through
		if sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or sm.albedo_color.a < 0.99 or sm.cull_mode == BaseMaterial3D.CULL_FRONT:
			continue
		if mi.transparency > 0.0 or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			continue
		return true
	return false
