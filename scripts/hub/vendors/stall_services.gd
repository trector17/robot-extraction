extends RefCounted
## Facade returns and a shallow stock recess in the ramen kitchen. All distances
## are in the local frame of a single shop, so it works on either street side.

const Finish := preload("res://scripts/hub/visual/hub_finish.gd")
const IRON := Color("383d42")
const OAK := Color("84543d")
const BRASS := Color("cc9458")
const SHADE := Color("241b20")
const TILE := Color("9b4234")
const CHINA := Color("d5c1a1")


static func build(shop_root: Node3D, shop: Dictionary, front: float, rear: float) -> void:
	var f := Finish.new()
	var half := float(shop.w) * 0.5
	var h := float(shop.h)
	var trim: Color = shop.trim
	var length := rear - front - 0.34
	var x := (front + rear) * 0.5
	for side in [-1, 1]:
		var z: float = (half + 0.073) * side
		f.box(Vector3(length, 0.13, 0.082), Vector3(x, h - 0.36, z), trim)
		f.box(Vector3(length, 0.079, 0.061), Vector3(x, 0.43, z), trim.darkened(0.22))
		# Leave the painted adverts and their arrows completely unobstructed.
		if shop.key in ["ramen", "broker"] and side == int(shop.side):
			continue
		for i in 3:
			var cx := front + 0.35 + i * (length - 0.38) / 2
			f.box(Vector3(0.153, h - 0.85, 0.079), Vector3(cx, h / 2, z), trim)
			for y in [0.64, h - 0.64]:
				f.box(Vector3(0.23, 0.079, 0.128), Vector3(cx, y, z), IRON)
		# A lockable service grille on the first return, facing the alley.
		var cx := front + 1.46
		f.box(Vector3(1.23, 1.25, 0.063), Vector3(cx, 1.64, z), trim)
		f.box(Vector3(1.066, 1.083, 0.067), Vector3(cx, 1.64, z + side * 0.044), IRON)
		for i in 7:
			f.box(Vector3(0.95, 0.065, 0.044), Vector3(cx, 1.32 + i * 0.12, z + side * 0.088),
					trim.darkened(0.18), Vector3(side * 0.39, 0, 0), "steel")
	if shop.key == "ramen":
		_kitchen(f, -half + 0.285, front + 3.45)
	if shop.key in ["broker", "exchange", "quartermaster"]:
		_delivery_marks(f, front, half, float(shop["set"]))
	f.build(shop_root, "StallServices")
	_display(shop_root, shop, front)


static func _delivery_marks(f: Finish, front: float, half: float, setback: float) -> void:
	# Marks on the raised pavers meet the curb, clear of the doorway.
	for i in 11:
		var x := front - 0.69 - setback + 0.22 * sin(i * 2.8)
		var z := half - 0.95 + i * 0.084
		f.paving(Rect2(x, z, 0.13 + 0.097 * (i % 4), 0.027 + 0.011 * (i % 3)),
				0.053, Color("595354"), "rubber")


static func _kitchen(f: Finish, wall: float, x: float) -> void:
	# Cased pass-through with a dark reveal. All components are on the
	# side wall, clear of the broth animation, menu, server and counter.
	f.box(Vector3(3.76, 2.08, 0.059), Vector3(x, 1.796, wall + 0.035), SHADE)
	for y in [0.77, 2.81]:
		f.box(Vector3(3.97, 0.14, 0.16), Vector3(x, y, wall + 0.084), OAK)
		f.box(Vector3(3.91, 0.03, 0.021), Vector3(x, y + 0.032, wall + 0.173), BRASS)
	for x0 in [x - 1.91, x - 0.05, x + 1.91]:
		f.box(Vector3(0.117, 2.06, 0.163), Vector3(x0, 1.81, wall + 0.091), OAK)
	# Steel shutter held part way open over the pass. Two shelves of
	# stacked bowls, soup canisters and condiments occupy the right bay.
	for i in 5:
		f.box(Vector3(1.695, 0.105, 0.041), Vector3(x - 0.98, 2.662 - i * 0.118, wall + 0.092),
				Color("67686c"), Vector3.ZERO, "steel")
	f.box(Vector3(1.72, 0.054, 0.062), Vector3(x - 0.98, 2.098, wall + 0.12), Color("f0bc7c"), Vector3.ZERO, "lamp")
	for i in 3:
		f.box(Vector3(1.71, 0.055, 0.225), Vector3(x - 0.98, 0.89 + i * 0.062, wall + 0.123), TILE)
	for row in 3:
		var y := 0.99 + row * 0.6
		f.box(Vector3(1.8, 0.064, 0.286), Vector3(x + 0.947, y, wall + 0.158), OAK)
		for j in 5:
			var cx := x + 0.251 + j * 0.342
			var cz := wall + 0.17
			if row == 1:
				for n in 2 + j % 3:
					f.cyl(0.07, 0.096, Vector3(cx, y + 0.08 + n * 0.085, cz), CHINA, Vector3.ZERO, "paint", 0.128)
			else:
				var h := 0.23 + ((j + row) % 3) * 0.054
				f.cyl(0.095, h, Vector3(cx, y + 0.032 + h / 2, cz), TILE if j % 2 else IRON, Vector3.ZERO, "paint")
				f.cyl(0.102, 0.037, Vector3(cx, y + 0.05 + h, cz), BRASS)
				f.box(Vector3(0.107, 0.086, 0.014), Vector3(cx, y + 0.176, cz + 0.094), CHINA)


static func _display(parent: Node3D, shop: Dictionary, front: float) -> void:
	# One surface across both windows. The lipped sill ends under the
	# merchandise and the dark hood catches direct glare from the lintel.
	var f := Finish.new()
	var inside := float(shop.open) * 0.5 + 0.25
	var outside := float(shop.w) * 0.5 - 0.3
	var width := outside - inside
	var enamel := (shop.color as Color).lerp(IRON, 0.57)
	for s in [-1, 1]:
		var z: float = s * (inside + outside) * 0.5
		f.box(Vector3(0.223, 0.139, width - 0.034), Vector3(front - 0.025, 0.67, z), IRON)
		f.box(Vector3(0.047, 0.058, width - 0.063), Vector3(front - 0.149, 0.708, z), BRASS)
		f.box(Vector3(0.324, 0.113, width - 0.014), Vector3(front + 0.174, 2.899, z), IRON)
		f.box(Vector3(0.063, 0.115, width - 0.013), Vector3(front - 0.004, 2.817, z), enamel)
		for e in [-1, 1]:
			f.box(Vector3(0.167, 0.145, 0.103), Vector3(front - 0.101, 0.647, z + e * (width * 0.5 - 0.088)), enamel)
		f.box(Vector3(0.052, 0.049, width * 0.42), Vector3(front - 0.143, 0.636, z - s * 0.096), enamel)
	f.build(parent, "DisplayEdging")


static func transit_case(parent: Node3D, at: Vector3, yaw: float, tint: Color) -> void:
	# Ribbed, latched parts case inside the old delivery footprint.
	var f := Finish.new()
	f.box(Vector3(0.431, 0.272, 0.502), Vector3(0, 0.146, 0), tint)
	f.box(Vector3(0.452, 0.044, 0.524), Vector3(0, 0.022, 0), IRON)
	f.box(Vector3(0.464, 0.076, 0.534), Vector3(0, 0.297, 0), tint.lightened(0.18))
	for s in [-1, 1]:
		var z: float = s * 0.176
		f.box(Vector3(0.467, 0.042, 0.063), Vector3(0, 0.347, z), IRON)
		for x in [-0.225, 0.225]:
			f.box(Vector3(0.043, 0.262, 0.055), Vector3(x, 0.186, z), IRON)
			f.box(Vector3(0.049, 0.082, 0.065), Vector3(x, 0.257, z), BRASS)
	f.box(Vector3(0.036, 0.121, 0.193), Vector3(-0.206, 0.159, 0), IRON)
	f.box(Vector3(0.048, 0.034, 0.155), Vector3(-0.224, 0.188, 0), CHINA)
	var load_case := f.build(parent, "TransitCase_%d" % roundi(at.z))
	load_case.position = at
	load_case.rotation.y = yaw
