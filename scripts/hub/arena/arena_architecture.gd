extends RefCounted
## Entrance and stand construction around the existing combat arena. Nothing
## here owns a hitbox, a light, a gate animation or a seat interaction.

const Finish := preload("res://scripts/hub/visual/hub_finish.gd")
const Detail := preload("res://scripts/hub/visual/venue_detail.gd")
const DARK := Color("232334")
const IRON := Color("545669")
const ALLOY := Color("a8a5a1")
const OXBLOOD := Color("803d55")
const BRASS := Color("cc904d")
const PINK := Color("d65b8a")
const ICE := Color("8fd5e0")
const FRONT := Vector3(PI / 2, 0, 0)


static func entrance(parent: Node3D, half_width: float) -> void:
	# Local +Z out toward Ring Road. The guide at x 1.2 ends 0.8 m from
	# the wall, so the threshold spans only the first 0.42 m outside.
	var f := Finish.new()
	for i in 8:
		var w := half_width / 4.0
		var x := -half_width + w * (i + 0.5)
		f.box(Vector3(w - 0.018, 0.038, 0.95), Vector3(x, 0.027, -0.06), IRON.lightened(0.12 * (i % 2)))
		for k in 4:
			f.paving(Rect2(x - w * 0.365, -0.357 + k * 0.182, w * 0.73, 0.104), 0.051, DARK, "steel")
		for dx in [-0.27, 0.27]:
			f.cyl(0.039, 0.024, Vector3(x + dx, 0.046, 0.322), ALLOY)
	for side in [-1, 1]:
		# Riveted doorsills and paired runner plates, well outside the red arrow.
		var a: float = side * (half_width - 0.51)
		for i in 6:
			var z := 0.98 + i * 1.03
			f.paving(Rect2(a - 0.61, z - 0.49, 1.22, 0.97), 0.029, DARK, "steel")
			f.paving(Rect2(a - 0.534, z - 0.425, 1.068, 0.84), 0.033,
				OXBLOOD.lerp(ALLOY, 0.09 * ((7 * i) % 5)), "concrete")
			for j in 3:
				if i == 4 and j == 1:
					continue
				f.box(Vector3(0.128, 0.006, 0.35 - j * 0.067), Vector3(a - 0.335 + j * 0.26, 0.037, z + 0.18),
					BRASS.darkened(0.065 * (i + j)), Vector3(0, 0.47, 0))
		var p: float = side * (half_width + 0.35)
		for y in [0.45, 1.35, 2.25, 3.15, 4.05, 4.95]:
			f.box(Vector3(0.413, 0.841, 0.112), Vector3(p, y, 0.465), IRON)
			f.cyl(0.058, 0.064, Vector3(p, y + 0.263, 0.522), ALLOY, FRONT)
			f.box(Vector3(0.365, 0.08, 0.063), Vector3(p, y - 0.091, 0.525), OXBLOOD, Vector3(0, 0, side * 0.35))
		# Stage-width worn aprons stop before the central aisle.
		for i in 7:
			var x: float = side * (4.224 + i * 1.953)
			for j in 3:
				var z := 0.33 + j * 1.642
				var tint := Color("68576a").lerp(ALLOY, 0.067 * ((i + j) % 4))
				f.paving(Rect2(x - 0.959, z, 1.918, 1.614), 0.026, tint)
			f.paving(Rect2(x - 0.942, 5.352, 1.884, 0.163), 0.028, IRON, "steel")
		_facade(f, side)
	f.build(parent, "RingThreshold")
	_badge_bays(parent, half_width)


static func _facade(f: Finish, side: int) -> void:
	# The emblem takes x 5.49..8.66 at y 1.55..4.84. Keep that entire panel,
	# the PA shelf, and the band of neon around the doorway free of trim.
	var x := side * 7.1
	f.box(Vector3(14.15, 0.477, 0.519), Vector3(side * 10.79, 5.617, 0.363), IRON)
	f.box(Vector3(14.15, 0.075, 0.603), Vector3(side * 10.79, 5.347, 0.393), ALLOY)
	f.box(Vector3(3.77, 0.092, 0.164), Vector3(x, 5.211, 0.5), PINK, Vector3.ZERO, "lamp")
	for post in [4.02, 5.135, 9.035, 11.03, 14.49, 17.14]:
		var px: float = post * side
		f.box(Vector3(0.284, 5.32, 0.356), Vector3(px, 2.66, 0.321), IRON)
		f.box(Vector3(0.114, 5.065, 0.09), Vector3(px, 2.69, 0.529), OXBLOOD)
		for y in [0.423, 1.264, 4.975]:
			f.box(Vector3(0.371, 0.218, 0.398), Vector3(px, y, 0.361), ALLOY)
			f.cyl(0.067, 0.069, Vector3(px, y, 0.574), DARK, FRONT)
	# Louvered service panels recessed behind the badge sill.
	f.box(Vector3(3.916, 0.185, 0.475), Vector3(x, 1.362, 0.418), ALLOY)
	for dx in [-1.194, 0.0, 1.194]:
		var bx: float = x + dx
		f.box(Vector3(1.145, 1.109, 0.138), Vector3(bx, 0.687, 0.231), DARK)
		for i in 5:
			f.box(Vector3(0.915, 0.089, 0.131), Vector3(bx, 0.402 + i * 0.141, 0.333),
				IRON.lightened(0.128), Vector3(0.36, 0, 0))
		f.box(Vector3(0.24, 0.057, 0.043), Vector3(bx, 1.112, 0.332), BRASS, Vector3.ZERO, "lamp")
	# Outer blind bays carry cross bracing behind the forecourt benches.
	for span in [Vector2(11.27, 14.29), Vector2(14.69, 16.94)]:
		var mid: float = (span.x + span.y) * side * 0.5
		f.box(Vector3(span.y - span.x, 4.616, 0.14), Vector3(mid, 2.859, 0.218),
			OXBLOOD, Vector3.ZERO, "corrugated")
		f.beam(Vector3(span.x * side, 0.626, 0.348), Vector3(mid, 2.411, 0.348), 0.166, ALLOY)
		f.beam(Vector3(mid, 2.411, 0.348), Vector3(span.y * side, 0.626, 0.348), 0.166, ALLOY)
		f.box(Vector3(span.y - span.x, 0.123, 0.168), Vector3(mid, 2.509, 0.325), IRON)
		for i in 4:
			f.box(Vector3(0.179, 0.834, 0.167), Vector3(mid + (i - 1.5) * 0.397, 3.72, 0.368),
				OXBLOOD if i % 2 else ALLOY, Vector3(0, 0, side * 0.43))


static func stands(parent: Node3D, center: Vector3) -> void:
	var f := Finish.new()
	for side in [-1, 1]:
		# Railings on the first riser with a full 4.6 m break for each tunnel.
		var x: float = side * 10.6
		for span in [Vector2(-10.78, -2.3), Vector2(2.3, 12.55)]:
			var pitch: float = (span.y - span.x) / 5.0
			for i in 6:
				var z: float = span.x + i * pitch
				f.box(Vector3(0.098, 0.657, 0.098), Vector3(x, 0.844, z), ALLOY)
				f.box(Vector3(0.158, 0.17, 0.16), Vector3(x, 0.61, z), IRON)
				if i == 5:
					continue
				f.box(Vector3(0.109, 0.109, pitch + 0.103), Vector3(x, 1.116, z + pitch / 2), IRON.lightened(0.31))
				f.box(Vector3(0.144, 0.062, 0.24), Vector3(x, 1.159, z), ICE, Vector3.ZERO, "lamp")
				f.box(Vector3(0.045, 0.312, pitch - 0.116), Vector3(x - side * 0.114, 0.24, z + pitch / 2),
					OXBLOOD if i % 2 == 0 else IRON)
				f.paving(Rect2(x - side * 0.837 - 0.71, z, 1.42, pitch - 0.032), 0.034, Color("5a5162"))
		for i in 9:
			var z := 8.92 + i * 0.932
			var a: float = side * 2.706
			f.paving(Rect2(a - 0.189, z, 0.378, 0.882), 0.038, IRON, "steel")
			f.paving(Rect2(a - 0.091, z + 0.153, 0.182, 0.533), 0.041, OXBLOOD, "paint")
			if i % 3 == 0:
				f.paving(Rect2(a - 0.126, z + 0.716, 0.252, 0.07), 0.044, PINK, "lamp")
	f.build(parent, "StandRails").position = Vector3(center.x, 0, center.z)
	_tier_ends(parent, center)


## Jointed charcoal apron, with a worn octagonal border at the fight floor.
## Keep the entry runner, gate thresholds and original stand target above it.
static func apron(parent: Node3D, room: Rect2, center: Vector3) -> void:
	var f := Finish.new()
	var c := Vector3(center.x, 0, center.z)
	f.paving(room.grow(-0.4), 0.025, Color("413e50"), "concrete")
	for i in 8:
		var yaw := i * PI / 4
		var basis := Basis(Vector3.UP, yaw)
		var pos := c + basis.z * 7.375
		f.box(Vector3(5.968, 0.006, 0.173), pos + Vector3.UP * 0.028, IRON, Vector3(0, yaw, 0))
		for j in 7:
			var p := pos + basis.x * (j - 3) * 0.831
			var wear := 0.049 * ((i + j * 3) % 5)
			f.box(Vector3(0.73 - wear, 0.006, 0.064), p + Vector3.UP * 0.033, ALLOY.darkened(0.19 + wear),
				Vector3(0, yaw, 0))
	# Two aisle inlays run to the gates from the kiosk side. Thin breaks
	# in the border mark each section of the railing.
	for side in [-1, 1]:
		var x: float = side * 8.866
		f.paving(Rect2(x - 0.059, c.z - 8.229, 0.118, 19.782), 0.03, IRON, "steel")
		for i in 10:
			f.paving(Rect2(x - 0.036, c.z - 8.189 + i * 1.975, 0.072, 1.863), 0.034,
				ALLOY.darkened(0.29 + 0.051 * (i % 3)), "paint")
	# The room's south wall hosts the bookie, ranked terminal and replay
	# shelf. Define the standing space in front of each without new lights.
	for station in [Vector3(-8.5, 5.09, 2.45), Vector3(7.2, 3.27, 1.57), Vector3(13.2, 3.04, 1.13)]:
		var rect := Rect2(station.x - station.y / 2, room.end.y - station.z - 1.777, station.y, 2.022)
		f.paving(rect, 0.034, IRON, "steel")
		f.paving(rect.grow(-0.073), 0.037, Color("383744"), "rubber")
		for i in 8:
			var span: float = (station.y - 0.28) / 8
			f.paving(Rect2(rect.position.x + 0.147 + i * span, rect.position.y + 0.156, span - 0.019, 0.063),
				0.041, ALLOY.darkened(0.108 * (i % 4)), "paint")
	f.build(parent, "ArenaApron")


static func _badge_bays(parent: Node3D, half_width: float) -> void:
	var f := Detail.new()
	# The thin back panel sits between the facade (+0.2) and the back
	# flange of the imported disc (+0.214). The cowl and its recessed warm
	# diffuser frame the sign without spilling light onto the coloured gate.
	for s in [-1, 1]:
		var x: float = s * 7.1
		f.box(Vector3(3.573, 3.608, 0.039), Vector3(x, 3.239, 0.192), IRON, Vector3.ZERO, "corrugated")
		f.box(Vector3(3.621, 0.205, 0.812), Vector3(x, 5.01, 0.582), DARK, Vector3(0.097, 0, 0))
		f.box(Vector3(3.598, 0.071, 0.089), Vector3(x, 4.973, 0.963), OXBLOOD)
		f.box(Vector3(2.858, 0.053, 0.187), Vector3(x, 4.871, 0.843), Color("e4b88b"), Vector3.ZERO, "lamp")
		for dx in [-1.729, 1.729]:
			var px: float = x + dx
			f.box(Vector3(0.193, 3.551, 0.33), Vector3(px, 3.195, 0.341), DARK)
			f.box(Vector3(0.089, 3.293, 0.114), Vector3(px, 3.185, 0.541), BRASS)
			for y in [1.694, 3.217, 4.721]:
				f.box(Vector3(0.214, 0.219, 0.163), Vector3(px, y, 0.537), IRON)
				f.tube(Vector3(px, y, 0.604), Vector3(px, y, 0.664), 0.068, ALLOY, 6)
		# Two tabs behind the bottom edge of the badge carry it on the sill.
		for dx in [-0.512, 0.512]:
			f.box(Vector3(0.286, 0.122, 0.435), Vector3(x + dx, 1.497, 0.525), IRON)
		# Stepped conduit crosses the pier then returns to the paired PA box.
		var panel: float = s * 9.991
		f.box(Vector3(1.132, 1.014, 0.241), Vector3(panel, 1.719, 0.307), DARK)
		f.box(Vector3(0.996, 0.911, 0.076), Vector3(panel, 1.719, 0.446), OXBLOOD)
		f.grille(Vector3(panel, 1.602, 0.498), 1, 0.842, 4)
		for i in 3:
			f.box(Vector3(0.177, 0.071, 0.032), Vector3(panel + (i - 1) * 0.25, 1.969, 0.509),
				BRASS if i == 0 else ALLOY, Vector3.ZERO, "lamp")
		f.lead([Vector3(s * 8.811, 4.976, 0.716), Vector3(s * 9.275, 4.976, 0.716),
			Vector3(s * 9.31, 4.79, 0.56), Vector3(s * 9.31, 4.588, 0.364),
			Vector3(s * 9.31, 2.596, 0.364), Vector3(s * 9.505, 2.401, 0.364),
			Vector3(panel, 2.401, 0.364), Vector3(panel, 2.168, 0.364)], 0.061, BRASS, "steel")
		for y in [2.76, 3.662, 4.477]:
			f.box(Vector3(0.154, 0.091, 0.271), Vector3(s * 9.31, y, 0.316), ALLOY)
	# Set the soft approach markers into the leading edge of the threshold.
	for i in 8:
		var pitch := half_width / 4.0
		f.paving(Rect2(-half_width + i * pitch + 0.121, 0.356, pitch - 0.242, 0.056),
			0.049, Color("d9ad91"), "lamp")
	# Absorb the mirror-like strip inside the doorway with a worn runner.
	for i in 9:
		var z := -9.803 + 1.022 * i
		f.paving(Rect2(-2.425, z, 4.85, 1.014), 0.037, OXBLOOD.lerp(DARK, 0.57 + (i % 3) * 0.032), "rubber")
		for s in [-1, 1]:
			f.paving(Rect2(2.298 * s - 0.034, z + 0.052, 0.068, 0.871 - (i % 3) * 0.046),
				0.041, IRON, "paint")
	f.build(parent, "BadgeBays")


static func _tier_ends(parent: Node3D, center: Vector3) -> void:
	var f := Detail.new()
	# Follow the exact three risers. The caps sit against the ends of the
	# seating blocks, behind the last rail, with no posts in the aisles.
	for s in [-1, 1]:
		for i in 3:
			var x: float = s * (11.3 + 1.6 * i)
			var h := 0.5 * (i + 1)
			for end in [-1, 1]:
				var z: float = 1.0 + end * 12.034
				f.box(Vector3(1.567, h - 0.056, 0.097), Vector3(x, h * 0.5, z), DARK)
				f.box(Vector3(1.384, h - 0.214, 0.051), Vector3(x, h * 0.5, z + end * 0.059),
					OXBLOOD if i % 2 == 0 else IRON)
				f.box(Vector3(1.55, 0.058, 0.173), Vector3(x, h - 0.029, z), ALLOY, Vector3.ZERO, "steel")
				f.box(Vector3(0.623, 0.053, 0.039), Vector3(x, h - 0.126, z + end * 0.091),
					PINK if i == 0 else ICE, Vector3.ZERO, "lamp")
				for dx in [-0.56, 0.56]:
					f.box(Vector3(0.069, h - 0.263, 0.051), Vector3(x + dx, h * 0.5 - 0.022, z + end * 0.092),
						IRON.lightened(0.21), Vector3(0, 0, 0.161 * s), "steel")
	f.build(parent, "TierEnds").position = Vector3(center.x, 0, center.z)
