extends RefCounted
## Paving and load-bearing trim at the commons and Screen Square.
## All heights are measured from street datum. Wayfinding chevrons top out
## at 29 mm, so keep the broad inlays low and the raised pads off every line.

const Finish := preload("res://scripts/hub/visual/hub_finish.gd")
const IRON := Color("45515d")
const DARK := Color("252833")
const ALLOY := Color("929396")
const BRASS := Color("bd935f")
const STONE := Color("807c78")
const PALE := Color("a1a19a")


## Staggered runs of slab pavers, with narrow saw cuts and intermittent
## edge wear. This is geometry and vertex tint even on the low preset.
static func _run(f: Finish, r: Rect2, stone: Color, rows: int, vertical := false, y := 0.0235) -> void:
	var span := r.size.y if vertical else r.size.x
	var step := (r.size.x if vertical else r.size.y) / rows
	for row in rows:
		var cursor := 0.0
		var n := 0
		while cursor < span:
			var length := minf(span - cursor, 0.67 if n == 0 and row % 2 else 1.42)
			var edge := row == 0 or row == rows - 1
			var wear := (n * 7 + row * 3) % 11
			var chip := 0.035 if wear == 3 or wear == 8 else 0.0
			var tint := stone.darkened(0.13 if edge else 0.0).lerp(PALE, 0.046 * wear)
			var p := Vector2(cursor, step * row)
			var sz := Vector2(length, step)
			if vertical:
				p = Vector2(p.y, p.x)
				sz = Vector2(sz.y, sz.x)
			if length > 0.14:
				f.paving(Rect2(r.position + p, sz).grow(-0.011 - chip), y, tint)
			cursor += length
			n += 1


## Shop-side paving stops before the coloured approaches. Place the drains
## in the gutter, the stained parking bays at the food stands, and leave
## the reflective centre lanes uninterrupted.
static func sidewalks(parent: Node3D) -> void:
	var market := Finish.new()
	_walk(market, Rect2(19.66, -14.59, 41.57, 4.45), Color("695e58"), 1)
	_walk(market, Rect2(26.34, -4.418, 34.89, 3.014), Color("695e58"), -1)
	_pad(market, Rect2(34.91, -4.363, 6.46, 2.91), Color("a97b47"))
	market.build(parent, "MarketWalk")
	var neon := Finish.new()
	_walk(neon, Rect2(-61.15, -18.6, 41.4, 4.38), Color("5f5a71"), 1)
	_walk(neon, Rect2(-61.15, -9.41, 41.4, 4.018), Color("5f5a71"), -1)
	for x in [-59.5, -44.0, -38.0]:
		_pad(neon, Rect2(x - 1.96, -18.51, 3.92, 2.98), Color("ae7963"))
	neon.build(parent, "NeonWalk")


static func _walk(f: Finish, rect: Rect2, color: Color, side: int) -> void:
	var edge := rect.end.y + 0.062 if side == 1 else rect.position.y - 0.147
	var rows := roundi(rect.size.y / 0.82)
	_run(f, rect, color, rows, false, 0.026)
	f.paving(Rect2(rect.position.x, edge, rect.size.x, 0.084), 0.028, IRON, "steel")
	for i in floori(rect.size.x / 6.6):
		var x := rect.position.x + 2.6 + i * 6.6
		f.paving(Rect2(x - 0.58, edge - 0.106, 1.16, 0.303), 0.032, DARK, "steel")
		for j in 9:
			f.paving(Rect2(x - 0.5 + j * 0.12, edge - 0.066, 0.051, 0.223), 0.036, ALLOY, "steel")


static func _pad(f: Finish, r: Rect2, color: Color) -> void:
	f.paving(r, 0.03, Color("3e414c"), "asphalt")
	for edge in [r.position.y + 0.07, r.end.y - 0.15]:
		for i in 11:
			var w := (r.size.x - 0.15) / 11
			f.paving(Rect2(r.position.x + 0.075 + w * i, edge, w - 0.02 - 0.048 * (i % 3), 0.08),
				0.034, color.darkened(0.1 * (i % 4)), "paint")
	for x in [r.position.x + 0.145, r.end.x - 0.145]:
		f.paving(Rect2(x - 0.055, r.position.y + 0.17, 0.11, r.size.y - 0.34), 0.036, color, "paint")
		for i in 6:
			f.box(Vector3(0.23, 0.005, 0.074), Vector3(x, 0.037, r.position.y + 0.42 + i * 0.42),
				DARK, Vector3(0, 0.56, 0))


static func plaza(parent: Node3D) -> void:
	var f := Finish.new()
	# The crosswalks lead to the clock and the three existing gateways. A
	# clear margin on the outside of the paths keeps the four line colours.
	_run(f, Rect2(-14.28, -14.7, 28.3, 3.45), Color("756959"), 5)
	_run(f, Rect2(-14.28, -2.78, 28.3, 2.58), STONE, 4)
	_run(f, Rect2(-2.95, -19.52, 5.8, 4.82), STONE, 7, true)
	for side in [-1, 1]:
		var x: float = side * 8.23
		_run(f, Rect2(x - 1.29, -11.25, 2.58, 8.47), STONE, 4, true)
		_run(f, Rect2(side * 11.76 - 2.24, -9.73, 4.48, 3.43), Color("726959"), 5)
		var bench := Rect2(5.85 * side - 1.05, -8.63, 2.1, 3.26)
		f.paving(bench, 0.029, DARK, "steel")
		f.paving(bench.grow(-0.079), 0.032, Color("917557"))
		for z in [-11.0, -3.0]:
			var pad := Rect2(side * 4.0 - 0.92, z - 0.92, 1.84, 1.84)
			f.paving(pad, 0.027, DARK, "steel")
			f.paving(pad.grow(-0.087), 0.03, PALE)
	# Brass Tusk's plinth sits in the middle of a worn sixteen-part turbine
	# surround. The tread is flush, with only low retaining studs at the edges.
	var c := PlazaDecor.STATUE_POS
	f.cyl(3.92, 0.028, c + Vector3.UP * 0.014, DARK)
	f.cyl(3.79, 0.031, c + Vector3.UP * 0.0155, BRASS)
	f.cyl(3.72, 0.034, c + Vector3.UP * 0.017, Color("6d747d"), Vector3.ZERO, "pavement")
	for i in 16:
		var yaw := TAU * i / 16.0
		var ray := Vector3(sin(yaw), 0, cos(yaw))
		var col := BRASS if i % 4 == 0 else STONE
		f.box(Vector3(1.15, 0.014, 0.32), c + ray * 3.37 + Vector3.UP * 0.033, col, Vector3(0, yaw, 0))
		f.box(Vector3(0.049, 0.019, 0.44), c + ray * 3.4 + Vector3.UP * 0.036, DARK, Vector3(0, yaw, 0))
		f.cyl(0.095, 0.041, c + ray * 2.904 + Vector3.UP * 0.024, DARK)
		f.cyl(0.058, 0.036, c + ray * 2.904 + Vector3.UP * 0.038, ALLOY)
	# At the fork the stems rise beside the two-sided dials so that both
	# faces read from the street. Keep the two route lines below the feet.
	for x in [-16, 16]:
		for z in [-20, -8, 4]:
			if x == 16 and z == -20:
				continue
			var p := Vector3(x, 0, z)
			# A two-legged support straddles the amber line under the east
			# clock. The south-east post is only 300 mm from the green line.
			if x == 16 and z == -8:
				for dir in [-1, 1]:
					var foot := p + Vector3(0, 0, dir * 0.38)
					f.cyl(0.194, 0.086, foot + Vector3.UP * 0.048, IRON)
					f.cyl(0.115, 0.683, foot + Vector3.UP * 0.429, DARK)
					f.beam(foot + Vector3.UP * 0.736, p + Vector3.UP * 1.051, 0.153, IRON)
				f.cyl(0.181, 0.099, p + Vector3.UP * 1.05, BRASS)
			else:
				# Set the lower shoe past the wing of the green chevron.
				var foot := p + Vector3.RIGHT * 0.46 if x == 16 and z == 4 else p
				f.cyl(0.42, 0.103, foot + Vector3.UP * 0.055, IRON)
				f.cyl(0.32, 0.494, foot + Vector3.UP * 0.351, DARK, Vector3.ZERO, "paint", 0.16)
				f.cyl(0.19, 0.073, foot + Vector3.UP * 0.59, BRASS)
				f.cyl(0.127, 0.209, foot + Vector3.UP * 0.701, IRON)
				f.beam(foot + Vector3.UP * 0.762, p + Vector3.UP * 1.272, 0.202, IRON)
			if z == -8:
				_clock_lamp(f, p, parent)
				continue
			f.cyl(0.122, 3.188, p + Vector3.UP * 2.826, IRON, Vector3.ZERO, "paint", 0.074)
			f.cyl(0.356, 0.071, p + Vector3.UP * 4.42, Color("f3ce8f"), Vector3.ZERO, "lamp")
			f.cyl(0.42, 0.151, p + Vector3.UP * 4.529, BRASS, Vector3.ZERO, "paint", 0.19)
			f.cyl(0.185, 0.145, p + Vector3.UP * 4.655, DARK)
			var lamp := Hub.light(parent, p + Vector3.UP * 4.2, Color(1.0, 0.8, 0.55), 2.4, 14)
			lamp.light_specular = 0.16
	f.build(parent, "CommonsPaving")


## The clock has two faces. Keep the post outside the 1.62 m case width,
## even when the optional clock is replaced by the bare street light.
static func _clock_lamp(f: Finish, p: Vector3, parent: Node3D) -> void:
	var east := p.x > 0.0
	var base := 1.05 if east else 1.226
	f.cyl(0.131, 2.17 - base, p + Vector3.UP * ((base + 2.17) / 2), IRON, Vector3.ZERO, "paint", 0.089)
	f.cyl(0.169, 0.074, p + Vector3.UP * 2.105, BRASS)
	# Both lamp arms point south. A north-facing shade on the west clock
	# would cover the Neon Strip header from the plaza approach.
	var side := Vector3.BACK
	var foot := p + Vector3.UP * 2.206
	f.box(Vector3(0.49, 0.123, 1.514), foot + side * 0.48, DARK)
	f.box(Vector3(0.71, 0.038, 0.43), foot + Vector3.UP * 0.077, BRASS)
	var post := foot + side * 1.063
	f.cyl(0.147, 0.147, post, ALLOY)
	f.cyl(0.124, 0.058, post + Vector3.UP * 0.111, BRASS)
	f.cyl(0.093, 2.538, post + Vector3.UP * 1.285, IRON)
	var arm := post + Vector3.UP * 2.468
	var tip := arm + side * 0.602
	f.beam(arm, tip, 0.142, IRON)
	f.beam(arm - Vector3.UP * 0.477, arm.lerp(tip, 0.418), 0.071, BRASS)
	f.cyl(0.126, 0.146, arm, BRASS)
	f.cyl(0.104, 0.257, tip - Vector3.UP * 0.09, DARK)
	f.cyl(0.373, 0.135, tip - Vector3.UP * 0.253, BRASS, Vector3.ZERO, "paint", 0.19)
	f.cyl(0.353, 0.077, tip - Vector3.UP * 0.337, DARK)
	f.cyl(0.283, 0.041, tip - Vector3.UP * 0.385, Color("dfb078"), Vector3.ZERO, "lamp")
	var lamp := Hub.light(parent, tip - Vector3.UP * 0.54, Color(1.0, 0.8, 0.55), 1.83, 14)
	lamp.name = "ClockLampEast" if east else "ClockLampWest"
	lamp.light_specular = 0.045


static func square(parent: Node3D, screen: Node3D) -> void:
	var f := Finish.new()
	for x in [-6.6, 4.04]:
		_run(f, Rect2(x, -43.74, 2.56, 20.45), Color("665f68"), 3, true, 0.026)
		_run(f, Rect2(x, -73.83, 2.56, 11.44), Color("665f68"), 3, true, 0.026)
	# Keep the seated pilot, front-row interaction, and TV camera clear.
	_run(f, Rect2(-15.16, -59.5, 8.34, 13.0), STONE, 11, true, 0.026)
	var seat := 0
	for x in [-14.0, -11.0, -8.0]:
		var r := 6.05 if x == -8.0 else 12.05
		f.paving(Rect2(x - 0.53, -53 - r * 0.5, 1.06, r), 0.032, IRON, "steel")
		for z in [-57.5, -54.5, -51.5, -48.5]:
			if x == -8.0 and absf(z + 53) > 2:
				continue
			_backrest(f, Vector3(x - 0.25, 0.78, z), seat)
			seat += 1
			for side in [-1, 1]:
				f.paving(Rect2(x - 0.44, z + side * 0.82 - 0.14, 0.88, 0.28), 0.037, ALLOY, "steel")
				f.paving(Rect2(x + 0.293, z + side * 0.88 - 0.049, 0.127, 0.098), 0.042, BRASS, "paint")
	for x in [-15.33, -6.76]:
		for i in 24:
			var len := 0.283 if i % 5 == 1 else 0.475
			f.paving(Rect2(x, -59.27 + i * 0.525, 0.12, len), 0.032, BRASS.darkened(0.11 * (i % 4)), "paint")
	_run(f, Rect2(9.34, -58.6, 2.34, 11.2), Color("685d57"), 3, true, 0.026)
	f.build(parent, "ScreenSquarePaving")
	_screen_support(screen)


## Match the lean of the existing bench backs. Their exposed wood edges
## wear unevenly, and a few split boards have a bolted repair on the rear.
static func _backrest(f: Finish, center: Vector3, seat: int) -> void:
	var tilt := Vector3(0, 0, -0.18)
	var b := Basis.from_euler(tilt)
	var offset := sin(seat * 2.1) * 0.39
	for i in 3:
		var length := 0.085 + 0.046 * ((i + seat) % 4)
		var wear := Vector3(-0.027, 0.17 - 0.005 * (i % 2), offset + (i - 1) * 0.265)
		f.box(Vector3(0.006, 0.014, length), center + b * wear, Color("bb875b"), tilt, "wood")
	if seat % 3 != 2:
		return
	var patch := center + b * Vector3(-0.033, 0, offset)
	f.box(Vector3(0.019, 0.28, 0.146), patch, IRON, tilt, "steel")
	for side in [-1, 1]:
		var head := patch + b * Vector3(-0.014, side * 0.089, 0)
		f.cyl(0.024, 0.014, head, BRASS, tilt + Vector3(0, 0, PI / 2))


static func _screen_support(screen: Node3D) -> void:
	# Concert truss, outriggers and access doors. Leave the ticker (above
	# 1.52 m), TV feed, title and speaker stack footprints unobstructed.
	var f := Finish.new()
	for s in [-1, 1]:
		var x: float = s * 4.64
		f.box(Vector3(0.68, 0.138, 2.02), Vector3(x, 0.684, 0.908), IRON)
		f.box(Vector3(0.146, 7.64, 0.146), Vector3(x, 4.562, 0.483), ALLOY)
		f.beam(Vector3(x, 0.736, 1.815), Vector3(x, 3.15, 0.48), 0.173, ALLOY)
		for i in 7:
			var h := 0.75 + i * 1.07
			f.beam(Vector3(x, h, 0.45), Vector3(x, h + 0.97, -0.11), 0.109, ALLOY)
			f.box(Vector3(0.41, 0.116, 0.858), Vector3(x, h, 0.198), IRON)
			f.box(Vector3(0.18, 0.058, 0.043), Vector3(x, h, 0.644), BRASS, Vector3.ZERO, "lamp")
		# Deck side panels face the stalls and the two street approaches.
		for j in 3:
			var z := 0.513 + j * 1.14
			f.box(Vector3(0.087, 0.395, 1.06), Vector3(s * 5.01, 0.31, z), IRON)
			f.box(Vector3(0.073, 0.267, 0.95), Vector3(s * 5.046, 0.31, z), DARK)
			for i in 5:
				f.box(Vector3(0.052, 0.19, 0.043), Vector3(s * 5.09, 0.304, z - 0.32 + 0.16 * i), ALLOY, Vector3(0.31, 0, 0))
	# Recessed bank of service hatches under the live board with ventilation
	# slots, latches, powered indicator and a two-level cable tray.
	f.box(Vector3(8.85, 0.867, 0.499), Vector3(0, 1.06, 0.164), DARK)
	for i in 6:
		var x := (i - 2.5) * 1.426
		f.box(Vector3(1.358, 0.71, 0.093), Vector3(x, 1.083, 0.414), IRON.lightened(0.065 * (i % 2)))
		for j in 4:
			f.box(Vector3(0.795, 0.044, 0.055), Vector3(x - 0.183, 0.914 + j * 0.097, 0.478), DARK)
		f.box(Vector3(0.096, 0.213, 0.055), Vector3(x + 0.48, 1.105, 0.48), ALLOY)
		f.box(Vector3(0.178, 0.053, 0.033), Vector3(x - 0.496, 1.33, 0.477),
			Color("59c6c5") if i % 3 else BRASS, Vector3.ZERO, "lamp")
		f.box(Vector3(1.32, 0.377, 0.071), Vector3(x, 0.288, 3.517), IRON)
		f.box(Vector3(0.302, 0.075, 0.055), Vector3(x, 0.33, 3.565), DARK)
	for z in [0.63, 0.773]:
		f.cyl(0.048, 8.6, Vector3(0, 0.693, z), BRASS if z < 0.7 else ALLOY, Vector3(0, 0, PI / 2))
	f.build(screen, "ScreenFrame")
