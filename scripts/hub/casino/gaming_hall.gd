extends RefCounted
## Panelled walls and shallow, baffled ceiling lamps. Every part is fixed to
## the shell. No extra live lights, collision or change to the gaming tables.

const Finish := preload("res://scripts/hub/visual/hub_finish.gd")
const BRONZE := Color("8f633d")
const BRASS := Color("c59958")
const TRIM := Color("805032")
const BEZEL := Color("321f23")
const WALNUT := Color("47222a")
const BURGUNDY := Color("682137")


## The root is a wainscot frame with local +Z facing the room. Stop at
## the lintel rail and keep the bar, cashier and slot backboards in front.
static func panels(root: Node3D, length: float) -> void:
	var f := Finish.new()
	var count := maxi(1, roundi(length / 3.4))
	var span := length / count
	for i in count:
		var x := (i + 0.5) * span - length * 0.5
		var width := span - 0.31
		f.box(Vector3(width, 3.74, 0.026), Vector3(x, 3.095, 0.015), WALNUT)
		f.box(Vector3(width - 0.16, 3.55, 0.017), Vector3(x, 3.095, 0.035), BURGUNDY)
		for side in [-1, 1]:
			var edge: float = x + side * (width / 2 - 0.034)
			f.box(Vector3(0.043, 3.74, 0.055), Vector3(edge, 3.095, 0.051), BRONZE)
			f.box(Vector3(width - 0.04, 0.046, 0.05), Vector3(x, 3.095 + side * 1.856, 0.052), BRONZE)
			var sx: float = x + side * (width / 2 - 0.19)
			f.beam(Vector3(sx, 4.42, 0.07), Vector3(x + side * 0.34, 4.74, 0.07), 0.039, BRASS)
		if i == count - 1:
			continue
		var cx := x + span / 2
		f.box(Vector3(0.21, 4.12, 0.076), Vector3(cx, 3.1, 0.04), BEZEL)
		for side in [-1, 1]:
			f.box(Vector3(0.04, 4.12, 0.07), Vector3(cx + side * 0.088, 3.1, 0.083), BRASS)
		# Hooded sconces at alternating joints, a small finial in between.
		if i % 2 == 0:
			_sconce(f, cx)
		else:
			f.box(Vector3(0.23, 0.23, 0.055), Vector3(cx, 4.35, 0.111), BRASS, Vector3(0, 0, PI / 4))
	f.build(root, "GalleryPanels")


static func _sconce(f: Finish, x: float) -> void:
	f.box(Vector3(0.43, 1.33, 0.095), Vector3(x, 3.45, 0.117), BEZEL)
	for k in [-1, 0, 1]:
		f.box(Vector3(0.094, 1.15 - abs(k) * 0.23, 0.073), Vector3(x + k * 0.128, 3.45, 0.201),
				Color("dfac69") if k != 0 else Color("f3d299"), Vector3.ZERO, "lamp")
	for side in [-1, 1]:
		f.box(Vector3(0.48, 0.105, 0.205), Vector3(x, 3.45 + 0.604 * side, 0.19), BRASS)
		f.box(Vector3(0.28, 0.095, 0.145), Vector3(x, 3.45 + 0.704 * side, 0.168), BRONZE)


static func ceiling(room: Node3D) -> void:
	var f := Finish.new()
	for x in [-41.0, -33.0, -25.0]:
		for z in [-24.0, -12.0, 0.0]:
			f.box(Vector3(3.21, 0.12, 1.39), Vector3(x, 5.846, z), BEZEL)
			f.box(Vector3(3.04, 0.043, 1.22), Vector3(x, 5.772, z), TRIM)
			for row in 2:
				for col in 4:
					var center := Vector3(x + (col - 1.5) * 0.715, 5.748, z + (row - 0.5) * 0.52)
					f.box(Vector3(0.657, 0.024, 0.466), center, Color("e4c28c"), Vector3.ZERO, "lamp")
			for side in [-1, 1]:
				f.box(Vector3(3.18, 0.11, 0.035), Vector3(x, 5.744, z + 0.648 * side), BRASS)
				f.box(Vector3(0.035, 0.11, 1.27), Vector3(x + 1.574 * side, 5.744, z), BRASS)
	f.build(room, "CeilingLouvres")
