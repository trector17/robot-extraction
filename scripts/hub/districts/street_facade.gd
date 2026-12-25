extends RefCounted
## Street-facing skins. The solid block keeps its original collision footprint.
## Its opaque core stops behind the displays, so the recesses also work when
## viewed along the pavement or with Godot's occlusion culling enabled.

const Finish := preload("res://scripts/hub/visual/hub_finish.gd")
const DEPTH := 0.9
const HALF_SHOP := 2.25
const DARK := Color("232837")
const ZINC := Color("828994")


static func build(body: StaticBody3D, center: Vector3, normal: Vector3, length: float,
		height: float, block: Dictionary, shop_offsets: Array[float], workbench: bool) -> void:
	var color: Color = block.col
	var lining: String = block.skin
	var front := Finish.new()
	var accent := color.lerp(ZINC, 0.35)
	var has_shops := not shop_offsets.is_empty()
	var depth := DEPTH if has_shops else 0.045
	if has_shops:
		_set_back_wall(body, normal, length, height, color, lining)
	# One continuous floor beam and a shadow gap separate homes from street shops.
	front.box(Vector3(length, 0.24, 0.22), Vector3(0, 4.31, 0.08), DARK)
	front.box(Vector3(length, 0.065, 0.28), Vector3(0, 4.39, 0.1), accent)
	# A thin light line in the street's own colour runs along the beam.
	front.box(Vector3(length - 0.3, 0.035, 0.02), Vector3(0, 4.27, 0.197), block.neon, Vector3.ZERO, "lamp")
	front.box(Vector3(length, 0.065, 0.2), Vector3(0, 0.71, 0.08), accent)
	front.box(Vector3(length, 0.19, 0.11), Vector3(0, 0.17, 0.1), DARK)
	shop_offsets.sort()
	var start := -length * 0.5
	for x in shop_offsets:
		_infill(front, start, x - HALF_SHOP, depth, color, lining, workbench, block.neon)
		start = x + HALF_SHOP
	_infill(front, start, length * 0.5, depth, color, lining, workbench, block.neon)
	var skin := front.build(body, "StreetFront")
	skin.position = center - body.position
	skin.rotation.y = atan2(normal.x, normal.z)


static func _set_back_wall(body: StaticBody3D, normal: Vector3, length: float,
		height: float, color: Color, lining: String) -> void:
	var wall := body.get_child(1) as MeshInstance3D
	var size := ((body.get_child(0) as CollisionShape3D).shape as BoxShape3D).size
	# The upper storeys retain the full footprint. Only the ground floor
	# steps back, so the shell stays centred on the original physics body.
	var core := Finish.new()
	core.box(size - normal.abs() * DEPTH, -normal * DEPTH * 0.5, color, Vector3.ZERO, lining)
	var setback := normal * (normal.abs().dot(size) - DEPTH) * 0.5
	core.box(Vector3(length, height - 3.2, DEPTH), setback + Vector3.UP * 1.6,
		color.lightened(0.18), Vector3(0, atan2(normal.x, normal.z), 0), lining)
	wall.mesh = core.bake()
	wall.material_override = null
	wall.set_meta("no_auto_surface", true)
	# Keep one centred occluder strictly inside the opaque core. A full
	# collision-sized occluder would hide the shelves from oblique views.
	body.set_meta("no_occluder", true)
	var bounds := BoxOccluder3D.new()
	bounds.size = size - normal.abs() * (2.0 * DEPTH) - Vector3.ONE * HubOcclusion.SHRINK
	var occ := OccluderInstance3D.new()
	occ.name = "CoreOccluder"
	occ.occluder = bounds
	body.add_child(occ)


static func _infill(f: Finish, start: float, stop: float, depth: float, color: Color, family: String, workbench: bool, neon: Color) -> void:
	var w := stop - start
	if w <= 0.0:
		return
	var mid := (start + stop) * 0.5
	var inset := -depth * 0.5 if depth == DEPTH else 0.0
	f.box(Vector3(w, 3.2, depth), Vector3(mid, 1.6, inset), color.lightened(0.15), Vector3.ZERO, family)
	if w < 0.38:
		return
	# Shallow pilasters, bolted shoes, utility grilles and rolled service
	# shutters divide the remaining long wall runs between businesses.
	var count := maxi(1, roundi(w / 4.7))
	var pitch := w / count
	for i in count + 1:
		var x := start + 0.15 + (w - 0.3) * i / count
		f.box(Vector3(0.21, 3.45, 0.19), Vector3(x, 2.45, 0.07), color.lightened(0.33))
		f.box(Vector3(0.32, 0.8, 0.23), Vector3(x, 0.41, 0.09), DARK)
		for y in [0.72, 3.95]:
			f.box(Vector3(0.3, 0.15, 0.22), Vector3(x, y, 0.1), ZINC)
		# Every other pilaster carries a recessed light bar.
		if i % 2 == 1:
			f.box(Vector3(0.075, 2.7, 0.02), Vector3(x, 2.35, 0.168), DARK)
			f.box(Vector3(0.035, 2.56, 0.02), Vector3(x, 2.35, 0.174), neon.lerp(Color.WHITE, 0.12), Vector3.ZERO, "lamp")
		if i == count or pitch < 3.0:
			continue
		var c := start + (i + 0.5) * pitch
		# The shared tinker table and its flush SWAP & FIX board occupy
		# the centre bay on Market Street's north wall.
		if workbench and absf(c + 0.5) < pitch * 0.5:
			continue
		if i % 3 == 1:
			var span := minf(3.5, pitch - 0.7)
			f.box(Vector3(span, 2.86, 0.09), Vector3(c, 1.47, 0.1), DARK)
			for j in 11:
				f.box(Vector3(span - 0.25, 0.21, 0.065), Vector3(c, 0.17 + j * 0.24, 0.165),
					color.lerp(ZINC, 0.33), Vector3(0.09, 0, 0))
			f.box(Vector3(span + 0.1, 0.27, 0.38), Vector3(c, 2.9, 0.15), ZINC)
			f.box(Vector3(span - 0.22, 0.045, 0.08), Vector3(c, 2.77, 0.33), Color("bea97d"), Vector3.ZERO, "lamp")
		else:
			var vent := c + pitch * (0.22 if i % 2 == 0 else -0.22)
			f.box(Vector3(1.06, 0.74, 0.13), Vector3(vent, 2.76, 0.075), DARK)
			for j in 5:
				f.box(Vector3(0.93, 0.072, 0.14), Vector3(vent, 2.51 + j * 0.126, 0.15), ZINC, Vector3(0.42, 0, 0))
			f.box(Vector3(0.06, 2.28, 0.09), Vector3(vent - 0.42, 1.3, 0.124), ZINC)
			f.box(Vector3(0.36, 0.54, 0.14), Vector3(vent - 0.42, 1.34, 0.15), DARK)
			f.box(Vector3(0.1, 0.036, 0.02), Vector3(vent - 0.4, 1.48, 0.23), Color("f1ae65"), Vector3.ZERO, "lamp")
