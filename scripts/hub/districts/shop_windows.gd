extends RefCounted
## Display recesses, counters and actual goods. Shops share a 4.5 m structural
## bay, +Z out to the pavement. All display stock stays behind the sill and
## the awning braces sit above the pilot. These are scenery, no new prompts.

const Finish := preload("res://scripts/hub/visual/hub_finish.gd")
const INK := Color("20232e")
const IRON := Color("515d70")
const ZINC := Color("adb2ac")
const CREAM := Color("eed4a2")
const ORANGE := Color("da672c")
const BLUE := Color("32869a")
const LENS := Vector3(PI * 0.5, 0, 0)
const FOOD := ["NOODLE HOUSE", "PIT STOP DINER", "SQUARE CAFE", "OIL & BREAD BAKERY"]


static func build(root: Node3D, shop: String, paint: Color) -> void:
	var f := Finish.new()
	var food := shop in FOOD
	var display := shop == "TOOL LIBRARY" or shop == "SWAP MEET" or shop == "PAWN & SPARES"
	var hue := paint.lerp(CREAM, 0.34)
	# Wall returns, sill, lowered blind, and a diffuser behind the stock.
	f.box(Vector3(4.5, 0.48, 0.92), Vector3(0, 2.96, -0.44), INK)
	f.box(Vector3(3.08, 1.94, 0.06), Vector3(0.56, 1.77, -0.83), hue.darkened(0.49 if food else 0.61), Vector3.ZERO, "lamp")
	for x in [-2.2, -1.02, 2.18]:
		f.box(Vector3(0.14, 2.86, 1.01), Vector3(x, 1.44, -0.36), IRON)
		f.box(Vector3(0.065, 2.74, 0.09), Vector3(x, 1.44, 0.16), paint.darkened(0.23))
		for y in [0.17, 2.49]:
			f.box(Vector3(0.16, 0.19, 0.08), Vector3(x, y, 0.18), ZINC)
	f.box(Vector3(3.08, 0.93, 1.01), Vector3(0.57, 0.47, -0.38), INK)
	for i in 4:
		var x := -0.55 + i * 0.747
		f.box(Vector3(0.706, 0.57, 0.07), Vector3(x, 0.52, 0.147), paint.darkened(0.39))
		f.box(Vector3(0.53, 0.05, 0.054), Vector3(x, 0.69, 0.185), IRON)
	f.box(Vector3(3.14, 0.14, 1.05), Vector3(0.57, 0.96, -0.33), ZINC)
	f.box(Vector3(3.04, 0.055, 0.1), Vector3(0.57, 2.65, -0.23), hue, Vector3.ZERO, "lamp")
	for x in [-0.86, 1.99]:
		f.box(Vector3(0.042, 1.55, 0.05), Vector3(x, 1.83, -0.61), hue.darkened(0.19), Vector3.ZERO, "lamp")
	_door(f, paint)
	_canopy(f, paint, food, display)
	if food:
		_counter(f, shop, paint)
	elif shop == "LAUNDRO-BOT":
		_laundry(f)
	elif display:
		_market(f, shop)
	else:
		_services(f, shop, paint)
	if not food:
		# Glass set inside the reveal. The low alpha keeps the displays clear at night.
		var glass := BayKit.bx(root, Vector3(3.06, 1.65, 0.012), Vector3(0.57, 1.855, -0.08),
			BayKit.glass(Color(0.36, 0.63, 0.8, 0.078)))
		glass.name = "InsetGlass"
		glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.build(root, "ShopInterior")


static func _door(f: Finish, col: Color) -> void:
	# Recessed glazing, kick plate, two hinges and a pull bracket.
	f.box(Vector3(1.14, 2.79, 0.23), Vector3(-1.61, 1.4, -0.12), INK)
	f.box(Vector3(0.99, 2.44, 0.105), Vector3(-1.61, 1.26, 0.029), col.darkened(0.37))
	f.box(Vector3(0.78, 1.15, 0.05), Vector3(-1.61, 1.78, 0.085), INK)
	f.box(Vector3(0.68, 1.04, 0.018), Vector3(-1.61, 1.78, 0.12), col.lerp(CREAM, 0.31).darkened(0.64), Vector3.ZERO, "lamp")
	f.box(Vector3(0.76, 0.046, 0.04), Vector3(-1.61, 1.945, 0.14), IRON)
	f.box(Vector3(0.93, 0.23, 0.065), Vector3(-1.61, 0.22, 0.139), ZINC)
	for y in [0.49, 2.12]:
		f.cyl(0.041, 0.19, Vector3(-2.1, y, 0.145), ZINC)
	f.box(Vector3(0.13, 0.4, 0.04), Vector3(-1.24, 1.07, 0.114), INK)
	f.box(Vector3(0.27, 0.05, 0.09), Vector3(-1.36, 1.13, 0.17), CREAM)
	f.box(Vector3(0.8, 0.09, 0.05), Vector3(-1.61, 2.59, 0.08), col, Vector3.ZERO, "lamp")


static func _canopy(f: Finish, paint: Color, food: bool, display: bool) -> void:
	# Striped canvas food awnings, long industrial shutters at the market,
	# and a shorter metal visor with an inset light on the services side.
	var depth := 1.24 if food else (1.0 if display else 0.68)
	var tilt := 0.24 if food else (0.16 if display else 0.07)
	var edge := 3.06 - sin(tilt) * depth * 0.5
	var n := 13 if food else (9 if display else 1)
	for i in n:
		var x := -2.25 + (i + 0.5) * 4.5 / n
		var color := CREAM if food and i % 2 else paint.darkened(0.11 + (i % 2) * 0.16)
		f.box(Vector3(4.5 / n, 0.09, depth + 0.05), Vector3(x, 3.06, depth * 0.5),
			color, Vector3(tilt, 0, 0), "tarp" if food else "paint")
		f.box(Vector3(4.5 / n - 0.006, 0.18, 0.075), Vector3(x, edge - 0.087, depth),
			color.darkened(0.13))
	if not food:
		var width := 0.73 if display else 4.08
		for side in [-1, 1]:
			if side == 1 and not display:
				continue
			var x: float = side * 1.73 if display else 0.0
			f.box(Vector3(width, 0.05, 0.02), Vector3(x, edge - 0.074, depth + 0.042), paint, Vector3.ZERO, "lamp")
	for x in [-2.1, 2.1]:
		f.beam(Vector3(x, 2.37, 0.13), Vector3(x, edge - 0.07, depth - 0.08), 0.055, ZINC)


static func _laundry(f: Finish) -> void:
	# Six front-loading washers with gasket rings, tilted reflections and coin slides.
	for row in 2:
		for col in 3:
			var x := -0.4 + col * 0.97
			var y := 1.416 + row * 0.778
			f.box(Vector3(0.929, 0.746, 0.43), Vector3(x, y, -0.512), ZINC)
			f.box(Vector3(0.81, 0.104, 0.03), Vector3(x, y + 0.284, -0.28), INK)
			f.box(Vector3(0.21, 0.056, 0.03), Vector3(x - 0.247, y + 0.277, -0.25),
				Color("69e7e6") if col != row else ORANGE, Vector3.ZERO, "lamp")
			f.cyl(0.285, 0.07, Vector3(x, y - 0.056, -0.26), BLUE, LENS)
			f.cyl(0.223, 0.07, Vector3(x, y - 0.056, -0.209), INK, LENS)
			f.cyl(0.164, 0.05, Vector3(x, y - 0.056, -0.169), Color("26496b"), LENS, "lamp")
			f.box(Vector3(0.129, 0.042, 0.023), Vector3(x - 0.05, y + 0.022, -0.138),
				Color("86cacc"), Vector3(0, 0, 0.48), "lamp")


static func _counter(f: Finish, shop: String, col: Color) -> void:
	# Timber shelf inside, projecting steel-lipped ledge and a line of bowls.
	f.box(Vector3(3.03, 0.088, 0.38), Vector3(0.57, 1.69, -0.585), CREAM, Vector3.ZERO, "wood")
	f.box(Vector3(3.26, 0.111, 0.64), Vector3(0.57, 1.03, 0.055), CREAM, Vector3.ZERO, "wood")
	f.box(Vector3(3.27, 0.044, 0.05), Vector3(0.57, 1.01, 0.383), ZINC)
	for x in [-0.64, 1.78]:
		f.beam(Vector3(x, 0.72, 0.15), Vector3(x, 1.0, 0.335), 0.071, IRON)
	for i in 6:
		var x := -0.605 + 0.37 * i
		var h := 0.33 if i % 2 else 0.27
		f.cyl(0.115, h, Vector3(x, 1.74 + 0.5 * h, -0.536), col if i % 2 else CREAM)
		f.cyl(0.116, 0.054, Vector3(x, 1.74 + h, -0.536), INK)
		f.box(Vector3(0.13, 0.075, 0.03), Vector3(x, 1.87, -0.421), ORANGE if i % 2 == 0 else CREAM)
	# Hanging lanterns make the open food counter readable edge-on.
	for x in [-0.77, 1.89]:
		f.cyl(0.018, 0.39, Vector3(x, 2.64, 0.48), INK)
		f.cyl(0.173, 0.43, Vector3(x, 2.31, 0.48), col.lerp(CREAM, 0.27), Vector3.ZERO, "lamp")
		for y in [2.06, 2.56]:
			f.cyl(0.13, 0.068, Vector3(x, y, 0.48), INK)
		for y in [2.2, 2.42]:
			f.cyl(0.178, 0.021, Vector3(x, y, 0.48), ORANGE)
	if shop == "NOODLE HOUSE":
		# Indigo split curtains, ceramic bowls, broth and paired chopsticks.
		for i in 5:
			var x := -0.32 + i * 0.441
			f.box(Vector3(0.405, 0.397, 0.047), Vector3(x, 2.548, 0.056), Color("42617d"), Vector3.ZERO, "tarp")
			f.cyl(0.084, 0.033, Vector3(x, 2.492, 0.085), CREAM, LENS)
		for x in [-0.44, 0.2, 0.84, 1.48]:
			f.cyl(0.094, 0.166, Vector3(x, 1.17, 0.06), CREAM, Vector3.ZERO, "paint", 0.204)
			f.cyl(0.182, 0.024, Vector3(x, 1.25, 0.06), ORANGE, Vector3.ZERO, "lamp")
			for dx in [0.14, 0.21]:
				f.beam(Vector3(x, 1.25, 0.06), Vector3(x + dx, 1.594, 0.09), 0.019, CREAM)
	elif shop == "OIL & BREAD BAKERY":
		for i in 6:
			var x := -0.65 + i * 0.464
			f.cyl(0.16, 0.19, Vector3(x, 1.19, 0.028), ORANGE, Vector3.ZERO, "paint", 0.12)
			f.cyl(0.11, 0.055, Vector3(x, 1.293, 0.028), CREAM)
	else:
		for i in 4:
			var x := -0.45 + i * 0.5
			f.cyl(0.107, 0.3, Vector3(x, 1.24, 0.03), CREAM, Vector3.ZERO, "paint", 0.131)
			f.cyl(0.137, 0.057, Vector3(x, 1.388, 0.03), col)
		f.box(Vector3(0.62, 0.5, 0.47), Vector3(1.627, 1.345, -0.21), INK)
		f.box(Vector3(0.5, 0.21, 0.04), Vector3(1.627, 1.443, 0.06), col.darkened(0.25), Vector3.ZERO, "lamp")


static func _market(f: Finish, shop: String) -> void:
	# Cases with two latches below the loan rack, stacked odds and ends above it.
	f.box(Vector3(3, 0.074, 0.59), Vector3(0.57, 1.525, -0.45), CREAM, Vector3.ZERO, "wood")
	for i in 4:
		var x := -0.51 + i * 0.72
		f.box(Vector3(0.64, 0.337, 0.41), Vector3(x, 1.224, -0.411), [ORANGE, BLUE, CREAM, IRON][i])
		f.box(Vector3(0.65, 0.04, 0.42), Vector3(x, 1.29, -0.405), INK)
		for sign_x in [-1, 1]:
			f.box(Vector3(0.065, 0.129, 0.078), Vector3(x + 0.184 * sign_x, 1.26, -0.182), ZINC)
		f.box(Vector3(0.23, 0.077, 0.125), Vector3(x, 1.428, -0.377), INK)
	if shop == "TOOL LIBRARY":
		# Exaggerated silhouettes on a pale pegboard read even from the corner.
		f.box(Vector3(2.77, 1.04, 0.045), Vector3(0.58, 2.094, -0.651), Color("bd995f"), Vector3.ZERO, "lamp")
		f.box(Vector3(2.72, 0.07, 0.091), Vector3(0.58, 2.355, -0.548), IRON)
		for i in 6:
			var x := -0.55 + i * 0.436
			var y := 1.94 + 0.04 * (i % 3)
			f.box(Vector3(0.073, 0.616, 0.102), Vector3(x, y, -0.43), INK)
			f.box(Vector3(0.104, 0.208, 0.117), Vector3(x, y - 0.196, -0.43), ORANGE if i % 2 else BLUE)
			if i % 2 == 0:
				f.box(Vector3(0.372, 0.155, 0.172), Vector3(x, y + 0.304, -0.43), INK)
				f.box(Vector3(0.073, 0.189, 0.19), Vector3(x - 0.147, y + 0.304, -0.43), ZINC)
			else:
				f.cyl(0.147, 0.124, Vector3(x, y + 0.33, -0.435), INK, LENS)
				f.cyl(0.069, 0.122, Vector3(x, y + 0.33, -0.381), ZINC, LENS)
	else:
		# Spare wheels, a rebuilt receiver and two hanging parts bins.
		for i in 3:
			var x := -0.536 + 0.717 * i
			f.cyl(0.337, 0.25, Vector3(x, 1.909, -0.46), INK, LENS)
			f.cyl(0.221, 0.064, Vector3(x, 1.909, -0.314), ZINC if i % 2 else BLUE, LENS)
			f.cyl(0.112, 0.081, Vector3(x, 1.909, -0.283), INK, LENS)
		f.box(Vector3(0.692, 0.451, 0.341), Vector3(1.662, 1.798, -0.379), ORANGE)
		for x in [1.498, 1.824]:
			f.cyl(0.124, 0.066, Vector3(x, 1.791, -0.194), INK, LENS)
			f.box(Vector3(0.692, 0.189, 0.341), Vector3(x - 0.339 if x > 1.6 else -0.29, 2.492, -0.464), CREAM)
		f.beam(Vector3(1.68, 2.02, -0.327), Vector3(1.99, 2.43, -0.366), 0.038, ZINC)


static func _services(f: Finish, shop: String, col: Color) -> void:
	if shop == "SCRAPLINE RADIO" or shop == "KARAOKE BOX":
		# Speaker stacks framing an equalizer.
		for x in [-0.537, 1.697]:
			f.box(Vector3(0.716, 1.44, 0.474), Vector3(x, 1.75, -0.50), IRON)
			for y in [1.417, 2.094]:
				f.cyl(0.317, 0.077, Vector3(x, y, -0.252), INK, LENS)
				f.cyl(0.236, 0.028, Vector3(x, y, -0.192), col.darkened(0.37), LENS)
				f.cyl(0.118, 0.064, Vector3(x, y, -0.167), INK, LENS)
		f.box(Vector3(1.337, 0.884, 0.12), Vector3(0.57, 1.86, -0.591), INK)
		for i in 9:
			var h := 0.12 + sin(i * 1.227 + 0.6) ** 2 * 0.56
			f.box(Vector3(0.093, h, 0.056), Vector3(0.028 + i * 0.137, 1.53 + h * 0.5, -0.51),
				col, Vector3.ZERO, "lamp")
	elif shop == "IRONSIDE GYM" or shop == "RING MERCH":
		# Dumbbells and a pair of suspended heavy bags.
		for x in [-0.56, 1.68]:
			f.cyl(0.032, 0.44, Vector3(x, 2.55, -0.396), ZINC)
			f.cyl(0.235, 0.99, Vector3(x, 1.922, -0.396), col)
			for y in [1.504, 2.34]:
				f.cyl(0.246, 0.085, Vector3(x, y, -0.396), INK)
		for y in [1.258, 1.725]:
			f.box(Vector3(1.223, 0.065, 0.12), Vector3(0.57, y, -0.466), ZINC)
			for x in [0.08, 1.07]:
				f.cyl(0.198, 0.178, Vector3(x, y, -0.466), INK, Vector3(0, 0, PI / 2))
	else:
		# Lit room keys at the hostel, medicine cabinets at the clinic.
		for i in 3:
			for j in 4:
				var p := Vector3(-0.643 + j * 0.365, 1.33 + i * 0.447, -0.42)
				f.box(Vector3(0.343, 0.409, 0.38), p, ZINC if (i + j) % 3 else BLUE)
				f.box(Vector3(0.142, 0.075, 0.08), p + Vector3(0, 0.09, 0.194), INK)
		f.box(Vector3(1.28, 1.369, 0.17), Vector3(1.321, 1.871, -0.45), INK)
		var clinic := shop == "BOLT & BANDAGE CLINIC"
		f.box(Vector3(0.977, 0.21, 0.048), Vector3(1.321, 1.877, -0.331), col, Vector3.ZERO, "lamp")
		f.box(Vector3(0.221, 1.02 if clinic else 0.62, 0.061),
			Vector3(1.321 if clinic else 0.93, 1.88, -0.33), col, Vector3.ZERO, "lamp")
		if not clinic:
			f.cyl(0.143, 0.14, Vector3(1.18, 2.134, -0.356), CREAM, LENS, "lamp")
