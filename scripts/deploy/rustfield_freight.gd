extends RefCounted
## Weathering for Rustfield's furnace doors and short freight boxes.
## Use the existing world chunks. There are no new objects to collide with.
const Wear := preload("res://scripts/deploy/rustfield_yard_wear.gd")
const SOOT := Color("302a25")
const CAST := Color("584a3e")
const OXIDE := Color("81452b")
const GALV := Color("968570")
const PAINT := Color("bc9655")
const FLOOR := Color("746958")


static func _box(g, t: Transform3D, p: Vector3, size: Vector3, col: Color) -> void:
	g.box(t.translated_local(p), size, col)


# The old locking bar sits 0.301 m out from the base. Its two keepers
# project another 52 mm. Worn edges follow those surfaces on every side.
static func cleanout(g, p: Vector3, vault: bool) -> void:
	for i in 4:
		var basis := Basis(Vector3.UP, i * PI * 0.5)
		var f := Transform3D(basis, p + basis.z * 3.5)
		var phase := sin(p.x * 0.3 + p.z * 0.19 + i * 2.31)
		g.use("steel")
		for sign_x: float in [-1.0, 1.0]:
			var x := 0.916 * sign_x
			_box(g, f, Vector3(x, 1.897, 0.348), Vector3(0.11, 0.387, 0.044), GALV)
			_box(g, f, Vector3(x, 1.903, 0.389), Vector3(0.238, 0.146, 0.079), CAST)
			_box(g, f, Vector3(x, 1.903, 0.436), Vector3(0.075, 0.079, 0.036), GALV)
			var z := 0.3
			_box(g, f, Vector3(sign_x * 0.525, 2.001, z), Vector3(0.498, 0.036, 0.028), GALV)
			var pos := Vector3(0.274 * sign_x, 1.903, 0.347)
			_box(g, f, pos, Vector3(0.102, 0.174, 0.122), OXIDE)
		_box(g, f, Vector3(0, 1.9, 0.426), Vector3(0.648, 0.088, 0.091), GALV)
		# Water off the concrete cap has left burnt channels down the wall.
		g.use("concrete")
		for j in 5:
			var x := (2.11 + 0.47 * sin(j * 2.42 + phase)) * (-1.0 if j % 2 else 1.0)
			var h := 1.91 + 1.41 * sin(i + j * 4.72)
			var a := f * Vector3(x, 4.594, 0.014 + j * 0.002)
			g._tri(a, a + basis.x * (0.128 + 0.124 * sin(j)), a - Vector3.UP * h, basis.z, CAST)
		# The vent is high enough to be seen behind a loaded pallet.
		# Three folded vanes deflect rain. The broken oxide band on
		# the collector comes from the same paint as the door stops.
		g.use("steel")
		var hood := f.translated_local(Vector3(0, 3.683, 0))
		# The inner face backs directly onto concrete.
		var upper := hood * Vector3(-1.782, 0.59, 0.032)
		var b := upper + basis.x * 3.564
		var c := b - basis.y * 1.19
		g._tri(upper, b, c, basis.z, SOOT)
		g._tri(upper, c, upper - basis.y * 1.19, basis.z, SOOT)
		for side: float in [-1.0, 1.0]:
			var x := side * 1.742
			_box(g, hood, Vector3(x, -0.015, 0.176), Vector3(0.143, 1.22, 0.327), OXIDE)
			_box(g, f, Vector3(x, 1.803, 0.084), Vector3(0.184, 2.573, 0.213), CAST.lerp(GALV, 0.67))
			for y in [0.81, 2.89]:
				_box(g, f, Vector3(x, y, 0.123), Vector3(0.323, 0.15, 0.3), OXIDE)
		var tint := GALV if vault else PAINT.lerp(OXIDE, 0.36)
		for j in 3:
			var fin := hood.translated_local(Vector3(0, 0.346 * (j - 1), 0.205))
			fin = fin.rotated_local(Vector3.RIGHT, 0.39 + 0.073 * sin(j + phase))
			g.box(fin, Vector3(3.39, 0.092, 0.371), CAST.lerp(tint, 0.55 + 0.25 * sin(j * 2.4 + phase)), true)
		g.box(hood.translated_local(Vector3(0, 0.614, 0.207)), Vector3(3.891, 0.147, 0.474), OXIDE, true)
		_box(g, hood, Vector3(-0.42 + phase * 0.39, 0.608, 0.451), Vector3(1.81, 0.118, 0.026), tint)
		g.use("dirt")
		var toe := f * Vector3(phase * 0.46, 0.019, 0.61)
		# The stain helper uses world axes. Keep the long side of the
		# runoff against the plinth, even for the east and west doors.
		var spread := Vector2(1.79, 0.814) if i % 2 == 0 else Vector2(0.814, 1.79)
		Wear.stain(g, toe, spread, SOOT, FLOOR, i + phase)


# Choose the closest pair of facing hatches. A short duct can cross
# developed ground but must never run down a slope, over a void or
# through a building. Leave a margin for each stack's own marked cells.
static func connect_stacks(world, stacks: PackedVector3Array, yard := Vector3.ZERO) -> bool:
	var start := Vector3.ZERO
	var end := Vector3.ZERO
	var best := 26.0
	for i in stacks.size():
		for j in i:
			var a := stacks[j]
			var b := stacks[i]
			var delta := (b - a).abs()
			var distance := a.distance_to(b)
			if distance >= best or distance < 10.0 or minf(delta.x, delta.z) > 3.1:
				continue
			var axis := a.direction_to(b)
			var reach := 3.504 / maxf(absf(axis.x), absf(axis.z))
			var first := a + axis * reach
			var last := b - axis * reach
			if not _clear(world, first, last, a, b):
				continue
			start = first
			end = last
			best = distance
	if start == end:
		return false
	var forward := start.direction_to(end)
	var frame := Transform3D(Basis(Vector3.UP, atan2(forward.x, forward.z)), start)
	var center := start.lerp(end, 0.5)
	var g = world.geo(center)
	_duct(g, frame, start.distance_to(end))
	# The inspection cover is on the open side, accessible from the
	# district. Do not route a branch over another marked foundation.
	var out := frame.basis.x
	if out.dot(yard - center) < 0:
		out = -out
	var join := center + out * 0.643
	var service := Transform3D(Basis(Vector3.UP, atan2(out.x, out.z)), join)
	for i in 12:
		var pos := service * Vector3(0, 0, i * 0.5)
		if not world.rect_ok(pos.x, pos.z, 1.12, 1.12):
			return true
		for side: float in [-0.97, 0.0, 0.97]:
			var point := pos + service.basis.x * side
			if TerrainRelief.is_hole(world.info, point) or absf(world.ground_y(point)) > 0.01:
				return true
	_duct(g, service, 3.73)
	var hatch := service.translated_local(Vector3(0, 0, 4.615))
	_box(g, hatch, Vector3(0, 0.01, 0), Vector3(1.935, 0.121, 1.846), OXIDE)
	_box(g, hatch, Vector3(0, 0.016, 0), Vector3(1.691, 0.119, 1.615), SOOT)
	for j in 9:
		_box(g, hatch, Vector3(0, 0.022, (j - 4) * 0.179), Vector3(1.675, 0.127, 0.123), CAST if j % 3 else GALV)
	return true


# The placement grid rounds each plinth out to 2 m cell boundaries.
# Exempt exactly its own cells, including the far boundary.
static func _in_plinth(world, pos: Vector3, base: Vector3) -> bool:
	var ix: int = world.ci(pos.x)
	var iz: int = world.ci(pos.z)
	return (ix >= world.ci(base.x - 4) and ix <= world.ci(base.x + 4)
		and iz >= world.ci(base.z - 4) and iz <= world.ci(base.z + 4))


static func _clear(world, a: Vector3, b: Vector3, left: Vector3, right: Vector3) -> bool:
	var count := ceili(a.distance_to(b) / 0.5)
	var offset := Vector3.UP.cross(a.direction_to(b)) * 0.64
	for i in count + 1:
		var p := a.lerp(b, float(i) / count)
		for at: Vector3 in [p, p + offset, p - offset]:
			if TerrainRelief.is_hole(world.info, at) or absf(world.ground_y(at)) > 0.01:
				return false
			if _in_plinth(world, at, left) or _in_plinth(world, at, right):
				continue
			if not world.rect_ok(at.x, at.z, 0, 0):
				return false
	return true


static func _duct(g, t: Transform3D, length_m: float) -> void:
	g.use("steel")
	_box(g, t, Vector3(0, 0.011, length_m * 0.5), Vector3(1.24, 0.092, length_m), SOOT)
	for sign_x: float in [-1.0, 1.0]:
		_box(g, t, Vector3(0.578 * sign_x, 0.029, length_m * 0.5), Vector3(0.123, 0.113, length_m), GALV)
		_box(g, t, Vector3(0.245 * sign_x, 0.017, length_m * 0.5), Vector3(0.273, 0.103, length_m), OXIDE)
	var n := ceili(length_m / 0.94)
	var pitch := length_m / n
	for i in n:
		var along := (i + 0.5) * pitch
		if i % 4 == 1:
			for j in 5:
				_box(g, t, Vector3(0, 0.032, along + (j - 2) * pitch / 5), Vector3(1.13, 0.11, pitch * 0.102), CAST)
		else:
			_box(g, t, Vector3(0, 0.03, along), Vector3(1.076, 0.106, pitch - 0.054), CAST if i % 3 else OXIDE)
			_box(g, t, Vector3(0, 0.033, along - pitch * 0.32), Vector3(0.277, 0.11, 0.086), SOOT)


# Only the short boxes under a working crane get fork scars. Approach
# from the aisle away from the crane and turn around the near corner.
# The modelled boxes bring their own bottom rail, so they skip `fittings`.
static func port(world, t: Transform3D, length_m: float, fittings: bool = true) -> bool:
	if length_m > 6.2:
		return false
	var best := 23.0
	var facing := 0.0
	for entry in world.info.landmarks:
		if not String(entry.name).begins_with("Container Port Gantry"):
			continue
		var delta: Vector3 = entry.pos - t.origin
		if delta.length() < best:
			best = delta.length()
			facing = delta.dot(t.basis.z)
	if absf(facing) < 3.5:
		return false
	var f := Transform3D(t.basis, t.origin - Vector3.UP * 1.3)
	if facing > 0.0:
		f = f.rotated_local(Vector3.UP, PI)
	var g = world.geo(f.origin)
	var half := length_m * 0.5
	var sign_x := 1.0 if sin(t.origin.z * 0.43 + t.origin.x) > 0 else -1.0
	var corner := f * Vector3(sign_x * (half - 0.017), 0.008, 1.44)
	g.use("dirt")
	Wear.stain(g, corner, Vector2(0.85, 0.571), CAST, FLOOR, f.origin.z)
	for i in 15:
		var phase := t.origin.x + i * 2.37
		var pos := corner + f.basis.x * cos(phase) * 0.063 * i + f.basis.z * (0.31 * sin(phase * 2.0) + 0.143)
		pos.y = -0.024
		Wear.chip(g, pos, Vector3(0.084 + 0.057 * sin(phase), 0.079 + 0.024 * cos(phase), 0.137), GALV.lerp(OXIDE, 0.28 + 0.25 * cos(phase)), phase)
	for i in 2:
		var y := 0.008 + 0.003 * i
		var side := 0.967 * i
		Wear.trail(g, f * Vector3(-sign_x * (half + 0.451), y, 2.58 + side),
			f * Vector3(sign_x * 1.08, y, 2.259 + side),
			f * Vector3(sign_x * (half + 1.173 + side), y, 3.266 + side),
			f * Vector3(sign_x * (half + 1.257 + side), y, 0.34), 0.343, SOOT.lerp(FLOOR, 0.31), FLOOR, true, 18)
	if not fittings:
		return true
	g.use("steel")
	_box(g, f, Vector3(0, 0.13, 1.237), Vector3(length_m - 0.144, 0.222, 0.068), CAST)
	for s: float in [-1.0, 1.0]:
		_box(g, f, Vector3(s * 0.78, 0.11, 1.282), Vector3(0.67, 0.19, 0.049), GALV)
		_box(g, f, Vector3(s * 0.78, 0.11, 1.314), Vector3(0.552, 0.107, 0.04), SOOT)
	return true
