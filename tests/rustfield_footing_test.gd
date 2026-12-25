extends Node3D
## Run with godot --headless --path . res://tests/rustfield_footing_test.tscn
## Tyler's Dec 24 list: robots sank into the ridges on a hill, planks and wall
## panels hung over the ground, and the winch vanished when you walked up to it.

const Clearance := preload("res://scripts/deploy/rustfield_clearance.gd")
const Model := preload("res://scripts/visual/district_model.gd")

var failures := 0
var info := {}


func _check(ok: bool, message: String) -> void:
	if ok:
		print("  PASS  ", message)
	else:
		failures += 1
		printerr("  FAIL  ", message)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20417
	info = WorldGen.build(self, "rustfield", rng, [])
	await get_tree().physics_frame
	await get_tree().physics_frame
	_pads()
	_ridges()
	_climb()
	_pieces()
	_fade()
	print("Rustfield footing failures %d" % failures)
	get_tree().quit(1 if failures else 0)


func _cell(p: Vector3) -> int:
	var nav: Dictionary = info["nav"]
	var nc: int = nav["nc"]
	return nav["grid"][clampi(int((p.z + nav["half"]) / nav["cell"]), 0, nc - 1) * nc
		+ clampi(int((p.x + nav["half"]) / nav["cell"]), 0, nc - 1)]


## Whatever is built on open ground is built at y = 0.
func _pads() -> void:
	var half: float = info["nav"]["half"]
	var open := 0
	var off := 0
	for z in range(int(-half) + 3, int(half) - 2, 2):
		for x in range(int(-half) + 3, int(half) - 2, 2):
			var p := Vector3(x, 0, z)
			if _cell(p) != WorldGen.FREE:
				continue
			open += 1
			if absf(TerrainRelief.base_height(info["relief"], p)) > 0.05:
				off += 1
	_check(open > 40000 and off < 20, "open ground is level (%d of %d cells roll)" % [off, open])


## The collision, the drawn ridge and the height loot is placed at agree.
func _ridges() -> void:
	var rel: Dictionary = info["relief"]
	var n: int = rel["rise_n"]
	var rise: PackedFloat32Array = rel["rise"]
	var space := get_world_3d().direct_space_state
	var tall := 0
	var soft := 0
	for i in range(0, n * n, 3):
		if rise[i] < 0.25:
			continue
		var p := Vector3(i % n - (n - 1) / 2.0, 0, i / n - (n - 1) / 2.0)
		if _cell(p) != WorldGen.SLOPE:
			continue
		tall += 1
		p.y = TerrainRelief.height_at(info, p)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.5, p - Vector3.UP, 1))
		# A boulder or a mast base may stand on the ridge.
		if hit.is_empty() or (hit.position as Vector3).y < p.y - 0.06:
			soft += 1
	_check(tall > 1000, "sampled %d points on ridges" % tall)
	_check(soft == 0, "%d ridge points let a robot sink in" % soft)


## Solid ridges must not wall off any ground a robot could reach before.
func _climb() -> void:
	var rel: Dictionary = info["relief"]
	var n: int = rel["rise_n"]
	var rise: PackedFloat32Array = rel["rise"]
	var land := PackedFloat32Array()
	var open := PackedInt32Array()
	land.resize(n * n)
	open.resize(n * n)
	for i in n * n:
		var p := Vector3(i % n - (n - 1) / 2.0, 0, i / n - (n - 1) / 2.0)
		land[i] = TerrainRelief.base_height(rel, p)
		open[i] = _cell(p)
	var steep := 0
	for i in range(n, n * (n - 1)):
		for j: int in [i - 1, i + 1, i - n, i + n]:
			if open[i] == WorldGen.SLOPE and open[j] == WorldGen.SLOPE and rise[i] + rise[j] > 0.0:
				steep += 1 if absf(land[j] - land[i]) < 0.7 and land[j] + rise[j] - land[i] - rise[i] > 1.0 else 0
	_check(steep < 60, "%d ledges too steep to climb" % steep)
	var counts := []
	for k in [0.0, 1.0]:
		var seen := PackedByteArray()
		seen.resize(n * n)
		var queue := PackedInt32Array()
		for i in n * n:
			if open[i] == WorldGen.ROAD:
				seen[i] = 1
				queue.append(i)
		var head := 0
		while head < queue.size():
			var i := queue[head]
			head += 1
			if i % n < 1 or i % n > n - 2 or i < n or i >= n * (n - 1):
				continue
			for j: int in [i - 1, i + 1, i - n, i + n]:
				# 45 degrees is the steepest floor a robot stands on.
				if not seen[j] and open[j] != WorldGen.SOLID and land[j] + rise[j] * k - land[i] - rise[i] * k <= 1.0:
					seen[j] = 1
					queue.append(j)
		counts.append(queue.size())
	_check(counts[0] - counts[1] <= 20, "ridges cut off %d m2 of %d" % [counts[0] - counts[1], counts[0]])


## The two helpers that put loose pieces down.
func _pieces() -> void:
	var g := WorldGen._Gen.new()
	g.half = info["nav"]["half"]
	g.nc = info["nav"]["nc"]
	g.grid = info["nav"]["grid"]
	g.info = info
	var size := Vector3(1.6, 0.08, 1.1)
	var laid := 0
	var hung := 0
	for i in range(0, g.grid.size(), 7):
		if g.grid[i] != WorldGen.SLOPE:
			continue
		var p := Vector3((i % g.nc + 0.5) * WorldGen.CELL - g.half, 0, (i / g.nc + 0.5) * WorldGen.CELL - g.half)
		p.y = g.ground_y(p)
		var bed: Variant = g._lie(p, Basis(Vector3.UP, i), size)
		if bed == null:
			continue
		laid += 1
		for x in [-0.5, 0.5]:
			for z in [-0.5, 0.5]:
				var corner: Vector3 = bed * (size * Vector3(x, -0.5, z))
				if corner.y - g.ground_y(corner) > 0.3:
					hung += 1
					break
	_check(laid > 1000 and hung < laid * 0.02, "plates lie on the hills (%d of %d stick out)" % [hung, laid])
	var block := Vector3(2.4, 0.8, 2.0)
	var t: Transform3D = g._settle(g.xf(Vector3(3, 0.5, 4), 0.7, 0.3, -0.25), block, 0.0, 0.1)
	var high := -INF
	for x in [-0.5, 0.5]:
		for z in [-0.5, 0.5]:
			high = maxf(high, (t * (block * Vector3(x, -0.5, z))).y)
	_check(high <= 0.101, "a leaning block leaves no corner in the air")
	for lost in 16:
		var missing: Array[bool] = []
		for i in 4:
			missing.append((lost >> i) & 1 == 1)
		var pose := WorldGen._Gen._car_rest(missing)
		var down := 0
		var low := INF
		for i in 4:
			var wheel: Vector3 = WorldGen._Gen.CAR_WHEELS[i]
			var points := [Vector3(signf(wheel.x), 1, signf(wheel.z)) * WorldGen._Gen.CAR_HULL]
			if not missing[i]:
				points.append(wheel)
			for q: Vector3 in points:
				low = minf(low, (pose * q).y)
				down += 1 if (pose * q).y < 0.0 else 0
		if down < 3 or low < -0.04 or pose.basis.y.y < 0.95:
			_check(false, "car without wheels %s rests on %d points, lowest %.2f" % [missing, down, low])
	_check(is_equal_approx(g._box_top(g.xf(Vector3(1, 2, 3)), Vector3(2, 1, 2), Vector3(1.5, 0, 3)), 2.5)
		and g._box_top(g.xf(Vector3(1, 2, 3)), Vector3(2, 1, 2), Vector3(2.5, 0, 3)) == 0.0, "finds the block below")


## A prop stays put while you walk up to it, and gives way to the camera only.
func _fade() -> void:
	for id in ["scrap_winch", "town_substation", "freight", "foundry_annex", "breakers_heap"]:
		var scene := (load("res://art/rustfield/%s.glb" % id) as PackedScene).instantiate()
		var mesh: Mesh = (scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		scene.free()
		var surface := mesh.generate_triangle_mesh()
		var item := {"box": mesh.get_aabb(), "surface": surface, "faces": surface.get_faces()}
		var box: AABB = item.box
		var mid := box.get_center()
		var reach := maxf(box.size.x, box.size.z) * 0.5
		var kept := true
		for i in 24:
			var way := Vector3.BACK.rotated(Vector3.UP, i * TAU / 24.0)
			var side := way * (minf(box.size.x * 0.5 / maxf(absf(way.x), 0.001), box.size.z * 0.5 / maxf(absf(way.z), 0.001)))
			var body := Vector3(mid.x, 1.3, mid.z) + side + way * 0.7
			# from behind, and from the robot's own head 0.3 m off the face
			kept = kept and Clearance._target(item, body, body + way * 5.0 + Vector3.UP * 1.5, true) == 0.0
			kept = kept and Clearance._target(item, body, body - way * 0.4, true) == 0.0
		_check(kept, "%s stays when the robot walks up to it" % id)
		if id == "foundry_annex":   # a pump room with an open door
			_check(Clearance._target(item, Vector3(mid.x, 1.3, mid.z), Vector3(mid.x, 1.7, mid.z + 1.0), true) == 0.0,
				"the room you stand in stays")
			continue
		if id == "freight":
			_check(Clearance._target(item, Vector3(mid.x, 1.3, 9.0), mid, true) == 1.0,
				"a container the camera is inside of is hidden")
		var through := Clearance._target(item, Vector3(mid.x, 0.8, mid.z + reach + 1.0),
			Vector3(mid.x, minf(1.2, box.end.y * 0.7), mid.z - reach - 3.0), true)
		_check(is_equal_approx(through, Clearance.GHOST), "%s turns see-through in front of the robot" % id)
