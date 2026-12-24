extends RefCounted
## Static cabinet surrounds on both long walls. Coordinates are local to
## the arcade. The live marquees, game screens and ticket slots stay clear.

const Finish := preload("res://scripts/hub/visual/hub_finish.gd")
const GRAPHITE := Color("282332")
const RECESS := Color("111324")
const EDGE := Color("6b6682")
const VIOLET := Color("674097")
const CYAN := Color("33819a")


static func build(room: Node3D, playable_x: Array) -> void:
	var f := Finish.new()
	for side in [1, -1]:
		var z := -3.6 if side == 1 else 7.6
		var tint := VIOLET if side == 1 else CYAN
		# A removable kick strip and a two-piece service trunk under the
		# existing chrome rail. The nearest surface stays behind the cabinets.
		for i in 14:
			var x := 21.3 + i * 1.79
			f.box(Vector3(1.76, 0.26, 0.019), Vector3(x, 0.196, z + side * 0.042), GRAPHITE)
			f.box(Vector3(1.73, 0.026, 0.02), Vector3(x, 0.32, z + side * 0.059), EDGE)
			f.box(Vector3(1.76, 0.18, 0.048), Vector3(x, 0.69, z + side * 0.058), RECESS)
			f.box(Vector3(1.74, 0.038, 0.013), Vector3(x, 0.69, z + side * 0.088), tint)
			if i % 3 == 0:
				for j in 6:
					f.box(Vector3(0.065, 0.115, 0.015), Vector3(x - 0.24 + 0.095 * j, 0.19, z + side * 0.058), RECESS)
		# Hood on the wall tubes, clear of their glass, poster boxes and clips.
		f.box(Vector3(25.2, 0.17, 0.025), Vector3(33, 4.35, z + side * 0.013), GRAPHITE)
		f.box(Vector3(25.2, 0.035, 0.17), Vector3(33, 4.451, z + side * 0.088), EDGE)
		for x in ([22.0, 27.0, 31.0, 35.0, 38.8, 42.5] if side == 1 else [21.5, 25.5, 28.3, 33.5, 37.25, 41.0]):
			_rib(f, x, z, side, tint)
	for x in playable_x:
		_score_frame(f, x)
	for center in [Vector2(37.0, -3.6), Vector2(40.6, -3.6), Vector2(35.5, 7.6), Vector2(39.0, 7.6),
			Vector2(26.5, 7.6), Vector2(31.8, 7.6)]:
		_poster_frame(f, center)
	f.build(room, "ArcadeServiceWall")


## Clamp each cable to the trunk, then return it to the rear side panel.
## Built on the wall, so the lead remains when a decorative shell swaps.
static func power_feeds(room: Node3D, cabinets: Array[Node3D]) -> void:
	var f := Finish.new()
	for i in cabinets.size():
		var xf := cabinets[i].transform
		var side := -1.0 if i % 2 == 0 else 1.0
		var trim := VIOLET if xf.origin.z < 0.0 else CYAN
		var socket := xf * Vector3(side * 0.819, 0.69, -0.37)
		f.box(Vector3(0.207, 0.264, 0.099), socket, EDGE)
		f.box(Vector3(0.176, 0.226, 0.033), socket + xf.basis.z * 0.057, GRAPHITE)
		f.box(Vector3(0.094, 0.031, 0.019), socket + xf.basis * Vector3(0, 0.063, 0.081),
				trim.lightened(0.25), Vector3.ZERO, "lamp")
		var points := [Vector3(0.819, 0.654, -0.304), Vector3(0.819, 0.654, -0.211),
				Vector3(0.819, 0.59, -0.15), Vector3(0.819, 0.39, -0.15),
				Vector3(0.75, 0.32, -0.15), Vector3(0.523, 0.32, -0.15)]
		var prev := Vector3.ZERO
		for j in points.size():
			var p: Vector3 = xf * (points[j] * Vector3(side, 1, 1))
			if j > 0:
				f.beam(prev, p, 0.044, RECESS, "rubber")
			if j == 1 or j == 3:
				f.box(Vector3(0.063, 0.057, 0.057), p, trim)
			prev = p
		f.box(Vector3(0.058, 0.117, 0.124), xf * Vector3(0.51 * side, 0.32, -0.15), EDGE)
	f.build(room, "CabinetFeeds")


static func _rib(f: Finish, x: float, z: float, side: int, color: Color) -> void:
	var front := z + side * 0.058
	f.box(Vector3(0.29, 3.05, 0.092), Vector3(x, 2.74, front), GRAPHITE)
	for sign_x in [-1, 1]:
		f.box(Vector3(0.026, 3.04, 0.037), Vector3(x + sign_x * 0.129, 2.74, front + side * 0.05), EDGE)
	for i in 5:
		var y := 1.52 + i * 0.175
		f.box(Vector3(0.13, 0.102, 0.045), Vector3(x, y, front + side * 0.056),
				color.lightened(0.075 * i), Vector3.ZERO, "lamp")
	for i in 7:
		f.box(Vector3(0.186, 0.055, 0.045), Vector3(x, 3.29 + i * 0.118, front + side * 0.05), RECESS)


static func _score_frame(f: Finish, x: float) -> void:
	f.box(Vector3(2.78, 1.8, 0.044), Vector3(x, 3.4, -3.574), RECESS)
	for sx in [-1, 1]:
		f.box(Vector3(0.096, 1.78, 0.158), Vector3(x + sx * 1.352, 3.4, -3.51), EDGE)
		f.box(Vector3(0.046, 1.76, 0.06), Vector3(x + sx * 1.42, 3.4, -3.544), VIOLET)
	f.box(Vector3(2.8, 0.102, 0.2), Vector3(x, 2.545, -3.48), GRAPHITE)
	for i in 10:
		f.box(Vector3(0.074, 0.038, 0.037), Vector3(x - 0.54 + i * 0.12, 2.55, -3.376), EDGE)


static func _poster_frame(f: Finish, center: Vector2) -> void:
	var side := 1 if center.y < 0.0 else -1
	var wide := center.x < 33.0
	var y := 3.0 if wide else 3.45
	var half := 0.803 if wide else 0.48
	var h := 1.115 if wide else 1.31
	for sx in [-1, 1]:
		f.box(Vector3(0.085, h, 0.097),
				Vector3(center.x + half * sx, y, center.y + side * 0.05), EDGE)
		f.box(Vector3(2.0 * half, 0.086, 0.115),
				Vector3(center.x, y + 0.5 * h * sx, center.y + side * 0.064), GRAPHITE)
	# Purposefully low output. Keeps the original poster in a deep cowl.
	f.box(Vector3(half * 1.4, 0.037, 0.076),
			Vector3(center.x, y + 0.5 * h - 0.056, center.y + side * 0.094), Color("ad9ec7"), Vector3.ZERO, "lamp")


## Trim on the old cabinets is parented to each housing so the district
## visibility switch always hides it along with the original cabinet.
static func end_caps(cab: Node3D, col: Color, variant: int) -> void:
	var f := Finish.new()
	for side in [-1, 1]:
		var x: float = 0.48 * side
		f.box(Vector3(0.012, 0.17, 0.776), Vector3(x, 0.135, 0), GRAPHITE)
		f.box(Vector3(0.016, 0.027, 0.778), Vector3(x, 0.218, 0), EDGE)
		for i in 3 + variant % 3:
			var line_z := -0.318 + i * 0.124
			f.beam(Vector3(x, 0.27, line_z), Vector3(x, 0.495, line_z + 0.12),
					0.024, col.lerp(EDGE, i * 0.17), "lamp")
	f.build(cab, "CabinetEndCaps")
