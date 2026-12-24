extends SceneTree
## Offline tool: bakes cheap box colliders for the big Rustfield props.
##
## Run from the repo root (headless):
##   godot --headless --path . -s res://tools/rustfield_colliders.gd [-- --ascii=<stem>]
##
## For each model in rustfield_art.gd (except the weeds) it voxelizes the
## middle-detail GLB, fills any fully enclosed inside, keeps everything below
## CAP_Y and greedily merges the voxels into a few boxes (local model space).
## The result is written to data/deploy/rustfield_colliders.json, which the
## game reads at raid start (scripts/deploy/rustfield_colliders.gd). Open
## frames (arches, gantries) stay open, closed hulls become solid.

const Art := preload("res://scripts/deploy/rustfield_art.gd")
const OUT := "res://data/deploy/rustfield_colliders.json"
const SKIP := ["dock_weeds"]
const CELL := 0.4
const CAP_Y := 3.2     # nothing above robot reach needs to stop a robot
const MIN_SIDE := 0.2


func _init() -> void:
	var ascii := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ascii="):
			ascii = a.trim_prefix("--ascii=")
	var art := Art.new()
	var err := art.prepare("res://art/rustfield")
	if err != OK:
		printerr("art prepare failed ", err)
		quit(1)
		return
	var out := {"cell": CELL, "cap_y": CAP_Y, "parts": {}}
	var total := 0
	for stem in art.parts:
		if stem in SKIP:
			continue
		var item: Dictionary = art.parts[stem]
		var mesh: ArrayMesh = item.levels[1].mesh
		var box: AABB = item.box
		var boxes := bake(mesh, box, stem == ascii)
		var rows := []
		for b in boxes:
			rows.append([snappedf(b.position.x, 0.01), snappedf(b.position.y, 0.01), snappedf(b.position.z, 0.01),
				snappedf(b.size.x, 0.01), snappedf(b.size.y, 0.01), snappedf(b.size.z, 0.01)])
		out.parts[stem] = rows
		total += rows.size()
		print("%s: %d boxes" % [stem, rows.size()])
	print("total ", total)
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t", false))
	f.close()
	quit()


static func bake(mesh: ArrayMesh, box: AABB, show: bool) -> Array[AABB]:
	var origin := box.position - Vector3.ONE * CELL
	var dims := Vector3i((box.size / CELL).ceil()) + Vector3i(3, 3, 3)
	var solid := PackedByteArray()
	solid.resize(dims.x * dims.y * dims.z)
	var faces := mesh.get_faces()
	for t in range(0, faces.size(), 3):
		_raster(solid, dims, origin, faces[t], faces[t + 1], faces[t + 2])
	# Fill what the outside cannot reach (closed hulls, sealed pockets).
	var outside := PackedByteArray()
	outside.resize(solid.size())
	var stack: Array[Vector3i] = [Vector3i.ZERO]
	outside[0] = 1
	while not stack.is_empty():
		var c: Vector3i = stack.pop_back()
		for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			var n: Vector3i = c + d
			if n.x < 0 or n.y < 0 or n.z < 0 or n.x >= dims.x or n.y >= dims.y or n.z >= dims.z:
				continue
			var i := _at(dims, n)
			if outside[i] == 0 and solid[i] == 0:
				outside[i] = 1
				stack.append(n)
	for i in solid.size():
		if outside[i] == 0:
			solid[i] = 1
	# Only what robots can reach.
	var cap_cells := int(ceil((CAP_Y - origin.y) / CELL))
	for y in range(cap_cells, dims.y):
		for z in dims.z:
			for x in dims.x:
				solid[_at(dims, Vector3i(x, y, z))] = 0
	if show:
		_ascii(solid, dims)
	var result: Array[AABB] = []
	var used := PackedByteArray()
	used.resize(solid.size())
	for y in dims.y:
		for z in dims.z:
			for x in dims.x:
				if solid[_at(dims, Vector3i(x, y, z))] == 0 or used[_at(dims, Vector3i(x, y, z))] == 1:
					continue
				var w := 1
				while x + w < dims.x and _free(solid, used, dims, Vector3i(x + w, y, z)):
					w += 1
				var d := 1
				while z + d < dims.z and _row(solid, used, dims, x, y, z + d, w):
					d += 1
				var h := 1
				while y + h < dims.y and _slab(solid, used, dims, x, y + h, z, w, d):
					h += 1
				for yy in h:
					for zz in d:
						for xx in w:
							used[_at(dims, Vector3i(x + xx, y + yy, z + zz))] = 1
				var lo := origin + Vector3(x, y, z) * CELL
				var cube := AABB(lo, Vector3(w, h, d) * CELL).intersection(box)
				cube = cube.intersection(AABB(Vector3(-1000, -1, -1000), Vector3(2000, CAP_Y + 1, 2000)))
				if cube.size.x >= MIN_SIDE and cube.size.y >= MIN_SIDE and cube.size.z >= MIN_SIDE:
					result.append(cube)
	return result


static func _at(dims: Vector3i, c: Vector3i) -> int:
	return (c.y * dims.z + c.z) * dims.x + c.x


static func _free(solid: PackedByteArray, used: PackedByteArray, dims: Vector3i, c: Vector3i) -> bool:
	var i := _at(dims, c)
	return solid[i] == 1 and used[i] == 0


static func _row(solid: PackedByteArray, used: PackedByteArray, dims: Vector3i, x: int, y: int, z: int, w: int) -> bool:
	for xx in w:
		if not _free(solid, used, dims, Vector3i(x + xx, y, z)):
			return false
	return true


static func _slab(solid: PackedByteArray, used: PackedByteArray, dims: Vector3i, x: int, y: int, z: int, w: int, d: int) -> bool:
	for zz in d:
		if not _row(solid, used, dims, x, y, z + zz, w):
			return false
	return true


static func _raster(solid: PackedByteArray, dims: Vector3i, origin: Vector3, a: Vector3, b: Vector3, c: Vector3) -> void:
	var longest := maxf((b - a).length(), maxf((c - b).length(), (a - c).length()))
	var n := maxi(1, ceili(longest / (CELL * 0.4)))
	for i in n + 1:
		for j in n + 1 - i:
			var u := float(i) / n
			var v := float(j) / n
			var p := a + (b - a) * u + (c - a) * v
			var cell := Vector3i(((p - origin) / CELL).floor())
			if cell.x >= 0 and cell.y >= 0 and cell.z >= 0 and cell.x < dims.x and cell.y < dims.y and cell.z < dims.z:
				solid[_at(dims, cell)] = 1


static func _ascii(solid: PackedByteArray, dims: Vector3i) -> void:
	for y in range(0, mini(dims.y, 12), 2):
		print("-- y layer ", y)
		for z in dims.z:
			var line := ""
			for x in dims.x:
				line += "#" if solid[_at(dims, Vector3i(x, y, z))] == 1 else "."
			print(line)
