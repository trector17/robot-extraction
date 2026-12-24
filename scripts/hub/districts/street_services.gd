extends RefCounted
## The service connections belong to the street. Both the imported and
## original vendors can be hidden independently of their surroundings.

const Detail := preload("res://scripts/hub/visual/venue_detail.gd")
const DARK := Detail.SHADOW
const STEEL := Detail.STEEL
const EDGE := Detail.SILVER
const AMBER := Detail.AMBER
const COPPER := Detail.COPPER
const SEA := Color("357879")


static func market(parent: Node3D) -> void:
	var f := Detail.new()
	# Metered shore power on M3, with the isolator handle and a sheltered
	# analogue dial readable above the truck bumper.
	var m := Vector3(42.22, 1.67, -1.16)
	f.box(Vector3(1.15, 1.48, 0.36), m, DARK)
	f.box(Vector3(1.02, 1.34, 0.075), m + Vector3(0, 0, -0.21), SEA)
	f.box(Vector3(1.34, 0.091, 0.65), m + Vector3(0, 0.776, -0.12), STEEL,
		Vector3(-0.116, 0, 0), "steel")
	f.box(Vector3(1.33, 0.052, 0.055), m + Vector3(0, 0.718, -0.425), AMBER)
	var dial := m + Vector3(0.182, 0.258, -0.239)
	f.tube(dial, dial + Vector3.FORWARD * 0.095, 0.266, DARK, 12)
	f.tube(dial + Vector3.FORWARD * 0.091, dial + Vector3.FORWARD * 0.11, 0.204,
		Color("d1c6a5"), 12, true, "lamp")
	# Calibrated arc with a short copper sector at the high end.
	for n in 7:
		var a := (n - 3) * 0.62
		var radial := Vector3(sin(a), cos(a), 0)
		f.beam(dial + radial * 0.147 + Vector3.FORWARD * 0.118,
			dial + radial * 0.192 + Vector3.FORWARD * 0.118, 0.017, COPPER if n == 6 else DARK)
	f.beam(dial + Vector3(0, -0.059, -0.119), dial + Vector3(-0.102, 0.116, -0.119), 0.036, DARK)
	f.box(Vector3(0.22, 0.542, 0.09), m + Vector3(-0.26, 0.24, -0.25), DARK)
	f.box(Vector3(0.152, 0.092, 0.23), m + Vector3(-0.26, 0.24, -0.356), COPPER, Vector3(0.68, 0, 0))
	f.box(Vector3(0.25, 0.111, 0.12), m + Vector3(-0.26, 0.313, -0.445), AMBER)
	f.grille(m + Vector3(0, -0.338, -0.26), -1, 0.86, 4)
	f.lead([Vector3(42.23, 2.29, -1.19), Vector3(42.23, 3.56, -1.19),
		Vector3(41.98, 3.81, -1.19), Vector3(39.87, 3.81, -1.19),
		Vector3(39.87, 3.81, -0.98)], 0.077, COPPER, "steel")
	for x in [40.21, 41.55]:
		f.box(Vector3(0.102, 0.24, 0.291), Vector3(x, 3.81, -1.131), EDGE)
	# A ground-level protected spur ends in a socket on the nose. Only
	# the socket and its short drop stand above the service apron.
	f.tube(Vector3(42.22, 1.02, -1.24), Vector3(42.22, 0.035, -1.24), 0.082, DARK)
	for y in [0.18, 0.79, 2.68, 3.22]:
		f.box(Vector3(0.23, 0.108, 0.38), Vector3(42.22, y, -1.168), STEEL)
	f.paving(Rect2(42.081, -2.48, 0.279, 1.37), 0.041, STEEL, "steel")
	f.paving(Rect2(41.016, -2.48, 1.071, 0.281), 0.041, STEEL, "steel")
	for i in 7:
		f.paving(Rect2(41.06 + i * 0.153, -2.45, 0.08, 0.221), 0.044, DARK, "steel")
		f.paving(Rect2(42.11, -2.408 + i * 0.172, 0.221, 0.09), 0.044, DARK, "steel")
	f.box(Vector3(0.239, 0.083, 0.281), Vector3(41.086, 0.063, -2.34), AMBER)
	f.lead([Vector3(41.1, 0.062, -2.34), Vector3(41.1, 0.703, -2.34),
		Vector3(41.046, 0.784, -2.34), Vector3(40.84, 0.784, -2.34)], 0.053, DARK)
	f.tube(Vector3(40.84, 0.784, -2.34), Vector3(41.052, 0.784, -2.34), 0.112, AMBER)
	# A worn row of replaceable tread plates, darker where people cluster.
	# Stop before the gutter on the green side of the road.
	f.paving(Rect2(36.21, -4.41, 2.52, 0.54), 0.042, DARK, "steel")
	for i in 6:
		var x := 36.245 + i * 0.414
		f.paving(Rect2(x, -4.39, 0.386, 0.47), 0.044, STEEL.lightened(0.068 * (i % 3)), "steel")
		for j in 4:
			f.paving(Rect2(x + 0.032, -4.29 + j * 0.081, 0.303, 0.031), 0.047, DARK, "steel")
		f.paving(Rect2(x + 0.022, -4.376, 0.328 - 0.045 * (i % 3), 0.057), 0.048, AMBER, "paint")
	for x in [35.87, 39.0, 40.65]:
		for j in 3:
			f.paving(Rect2(x - 0.56 + j * 0.074, -4.064 + 0.067 * j, 0.71, 0.057), 0.041,
				Color("28232b").lightened(j * 0.034), "rubber")
	f.build(parent, "TruckService")


static func neon(parent: Node3D) -> void:
	var f := Detail.new()
	# Spark Skewers. The back of the hood reaches the brickwork and the
	# return is above the roof of the stall, clear of its illuminated sign.
	f.box(Vector3(2.11, 0.157, 0.937), Vector3(-44.253, 2.773, -18.53), STEEL)
	f.box(Vector3(2.134, 0.061, 0.072), Vector3(-44.253, 2.746, -18.06), COPPER)
	f.box(Vector3(1.204, 0.819, 0.718), Vector3(-44.613, 3.226, -18.64), STEEL)
	f.box(Vector3(0.574, 1.322, 0.65), Vector3(-43.57, 3.46, -18.696), SEA)
	f.grille(Vector3(-43.57, 3.523, -18.357), 1, 0.53, 7)
	for y in [2.93, 3.958]:
		f.box(Vector3(0.656, 0.081, 0.712), Vector3(-43.57, y, -18.672), EDGE, Vector3.ZERO, "steel")
	var fan := Vector3(-44.613, 3.489, -18.35)
	f.tube(fan, fan + Vector3.BACK * 0.28, 0.598, EDGE, 16)
	f.tube(fan + Vector3.BACK * 0.266, fan + Vector3.BACK * 0.294, 0.527, DARK, 16)
	for i in 6:
		var angle := i * TAU / 6.0
		var p := fan + Vector3(0.322 * cos(angle), 0.322 * sin(angle), 0.327)
		f.box(Vector3(0.345, 0.141, 0.051), p, STEEL.lightened(0.25), Vector3(0, 0, angle - 0.29), "steel")
	f.tube(fan + Vector3.BACK * 0.266, fan + Vector3.BACK * 0.4, 0.16, COPPER)
	for s in [-1, 1]:
		f.beam(fan + Vector3(s * 0.406, -0.406, 0.383), fan + Vector3(-s * 0.406, 0.406, 0.383), 0.038, DARK)
	# Hinged access panel and return line to the blower motor.
	f.box(Vector3(0.961, 1.221, 0.242), Vector3(-46.173, 1.535, -18.887), DARK)
	f.box(Vector3(0.847, 1.106, 0.08), Vector3(-46.173, 1.535, -18.736), COPPER)
	f.grille(Vector3(-46.172, 1.799, -18.687), 1, 0.692, 4)
	for y in [1.22, 1.883]:
		f.box(Vector3(0.134, 0.192, 0.079), Vector3(-46.574, y, -18.687), EDGE)
	f.box(Vector3(0.104, 0.294, 0.142), Vector3(-45.893, 1.294, -18.663), AMBER)
	f.lead([Vector3(-46.136, 2.012, -18.845), Vector3(-46.136, 2.424, -18.845),
		Vector3(-45.886, 2.674, -18.845), Vector3(-45.671, 2.674, -18.845),
		Vector3(-45.52, 2.825, -18.845), Vector3(-45.52, 3.36, -18.845),
		Vector3(-45.346, 3.533, -18.845), Vector3(-45.163, 3.533, -18.845)], 0.067, COPPER, "steel")
	f.box(Vector3(0.217, 0.104, 0.262), Vector3(-45.52, 3.116, -18.89), EDGE)
	_queue(f, Vector2(-44.0, -16.523))
	f.build(parent, "SkewerService")
	_laundry(parent)


static func _queue(f: Detail, start: Vector2) -> void:
	# Matte tile with a few missing sections of the old painted line. Keep
	# the back of the queue distinct from the continuous navigation stripes.
	var pad := Rect2(start - Vector2(1.252, 0), Vector2(2.504, 2.042))
	f.paving(pad, 0.039, DARK)
	for i in 6:
		for j in 5:
			var n := (i * 3 + j * 5) % 7
			var tile := Color("784d42").lerp(Color("cb9c7b"), 0.075 * n)
			var at := pad.position + Vector2(i * 0.413 + 0.012, j * 0.405 + 0.009)
			f.paving(Rect2(at, Vector2(0.391, 0.384)), 0.042, tile)
			if i == 0 or i == 5:
				f.paving(Rect2(at + Vector2(0.161, 0.027), Vector2(0.08, 0.32 - n * 0.021)), 0.046, AMBER, "paint")
	for i in 5:
		var x := start.x - 0.923 + i * 0.375
		f.paving(Rect2(x, start.y + 0.376, 0.345 - 0.026 * (i % 3), 0.069), 0.046, Color("c9b080"), "paint")


static func _laundry(parent: Node3D) -> void:
	var f := Detail.new()
	# Folding drying rail over the bench across from the grill. The fabric
	# clears seated pilots and the top of the roller door.
	for x in [-51.2, -46.55]:
		f.box(Vector3(0.201, 0.792, 0.185), Vector3(x, 3.37, -5.088), DARK)
		f.box(Vector3(0.092, 0.091, 0.86), Vector3(x, 3.696, -5.435), EDGE)
		f.beam(Vector3(x, 3.053, -5.126), Vector3(x, 3.696, -5.773), 0.068, STEEL)
	f.tube(Vector3(-51.256, 3.696, -5.73), Vector3(-46.494, 3.696, -5.73), 0.067, COPPER)
	var cloths := [Color("78aab3"), Color("b1a591"), Color("596f94"), Color("9d655f")]
	for i in cloths.size():
		var x := -50.608 + i * 1.074
		var drop := 0.818 if i % 2 == 0 else 0.592
		for j in 3:
			var z := -5.786 - 0.015 * (j % 2)
			var p := Vector3(x + 0.232 * j - 0.232, 3.711 - drop * 0.5, z)
			var tilt := Vector3(-0.074, (j - 1) * 0.187, 0)
			f.box(Vector3(0.241, drop, 0.027), p, cloths[i], tilt, "tarp")
			f.box(Vector3(0.241, 0.046, 0.029), p + Vector3(0, 0.096 - drop * 0.5, -0.027),
				Color("e2d6be"), tilt, "tarp")
		for dx in [-0.22, 0.22]:
			f.box(Vector3(0.064, 0.137, 0.181), Vector3(x + dx, 3.703, -5.746), AMBER)
	f.build(parent, "LaundryRack")


static func ring(parent: Node3D, screen: Node3D) -> void:
	var f := Detail.new()
	# Local to the stage. Put a retaining angle behind the hazard tape, with
	# replaceable steel sections and cast corner guards, below the ticker.
	for i in 7:
		var x := (i - 3) * 1.399
		f.box(Vector3(1.38, 0.117, 0.144), Vector3(x, 0.656, 3.408), STEEL.darkened(0.072 * (i % 3)))
		f.box(Vector3(1.372, 0.043, 0.182), Vector3(x, 0.715, 3.415), EDGE, Vector3.ZERO, "steel")
		f.box(Vector3(0.44 + i % 2 * 0.36, 0.046, 0.038), Vector3(x - 0.156, 0.711, 3.502), STEEL)
	for side in [-1, 1]:
		_stack(f, side)
	f.build(screen, "SpeakerHarness")
	var paving := Detail.new()
	_queue(paving, Vector2(9.6, -59.415))
	paving.build(parent, "ScreenQueue")
	_aerial(parent)


static func _stack(f: Detail, side: int) -> void:
	var x := 4.3 * side
	f.box(Vector3(1.236, 0.046, 1.173), Vector3(x, 0.621, 2.6), STEEL)
	for dx in [-0.47, 0.47]:
		f.box(Vector3(0.204, 0.113, 1.189), Vector3(x + dx, 0.655, 2.6), DARK)
		f.box(Vector3(0.218, 0.206, 0.124), Vector3(x + dx, 0.737, 3.041), AMBER)
		f.tube(Vector3(x + dx, 0.74, 3.084), Vector3(x + dx, 0.74, 3.136), 0.054, STEEL, 6)
	f.box(Vector3(0.184, 0.251, 1.558), Vector3(side * 4.94, 0.697, 2.717), STEEL)
	f.box(Vector3(0.334, 0.337, 0.219), Vector3(side * 4.874, 0.672, 3.419), AMBER)
	f.box(Vector3(0.208, 0.103, 0.051), Vector3(side * 4.875, 0.715, 3.529), DARK)
	# Two short patch leads curve from the inside of the cabinet to the
	# end rack. The clamp holds them over the pair of existing back rails.
	f.box(Vector3(0.213, 0.285, 0.378), Vector3(side * 3.812, 1.109, 2.602), STEEL)
	f.box(Vector3(0.393, 0.288, 0.152), Vector3(side * 2.838, 1.074, 0.493), STEEL)
	for j in 2:
		var z := 2.694 - 0.178 * j
		var end_x := 2.748 + j * 0.185
		var col := AMBER if j == 0 else Detail.ICE
		f.tube(Vector3(side * 3.74, 1.104, z), Vector3(side * 3.544, 1.104, z), 0.081, DARK)
		f.tube(Vector3(side * 3.594, 1.104, z), Vector3(side * 3.539, 1.104, z), 0.072, col)
		f.tube(Vector3(side * end_x, 1.086, 0.54), Vector3(side * end_x, 1.086, 0.728), 0.082, DARK)
		f.lead([Vector3(side * 3.56, 1.104, z), Vector3(side * 3.363, 1.037, z),
			Vector3(side * (end_x + 0.287), 0.725, z - 0.088), Vector3(side * end_x, 0.652, z - 0.319),
			Vector3(side * end_x, 0.652, 1.487), Vector3(side * end_x, 0.685, 1.241),
			Vector3(side * end_x, 1.008, 0.978), Vector3(side * end_x, 1.086, 0.843),
			Vector3(side * end_x, 1.086, 0.701)], 0.044, col, "paint")
	f.box(Vector3(0.419, 0.126, 0.137), Vector3(side * 2.841, 0.663, 1.827), STEEL)


static func _aerial(parent: Node3D) -> void:
	# A rooftop relay for the broadcast. Keep the screen header and the
	# sightline through the square free, even from the front benches.
	var f := Detail.new()
	var foot := Vector3(16.51, 9.397, -49.33)
	f.box(Vector3(0.963, 0.216, 1.741), foot, DARK)
	for s in [-1, 1]:
		f.beam(foot + Vector3(0, 0, 0.695 * s), foot + Vector3(0, 3.189, 0.221 * s), 0.134, STEEL)
	for i in 5:
		var side := (1.0 if i % 2 == 0 else -1.0)
		var z := 0.691 - i * 0.092
		f.beam(foot + Vector3(0, 0.633 * i, side * z), foot + Vector3(0, 0.633 * (i + 1), -side * (z - 0.092)), 0.091, EDGE)
	f.box(Vector3(0.25, 0.169, 1.25), foot + Vector3(0, 3.171, 0), STEEL)
	f.tube(foot + Vector3(0, 3.235, 0), foot + Vector3(0, 4.476, 0), 0.073, EDGE)
	f.tube(foot + Vector3(0, 4.431, 0), foot + Vector3(0, 4.614, 0), 0.116,
		Color("cf6747"), 8, true, "lamp")
	for i in 3:
		f.box(Vector3(0.083, 0.082, 1.451 - 0.342 * i), foot + Vector3(0, 3.496 + 0.296 * i, 0), EDGE)
	# Different heights at the other end of the same parapet.
	for i in 2:
		var a := Vector3(16.491, 9.302, -58.721 + 0.984 * i)
		var b := a + Vector3(0, 1.461 + 0.664 * i, 0)
		f.tube(a, b, 0.304, STEEL, 10)
		f.tube(b + Vector3.DOWN * 0.106, b + Vector3.UP * 0.166, 0.39, DARK, 10)
		f.tube(b + Vector3.UP * 0.16, b + Vector3.UP * 0.23, 0.446, EDGE, 10)
	f.build(parent, "BroadcastAerial")
