extends "res://scripts/hub/visual/hub_finish.gd"
## Small-bore fittings, cable bundles and diffusers for the hub's static
## finish batches. Closed exposed ends, open joints buried in their sockets.

const STEEL := Color("596174")
const SHADOW := Color("252634")
const SILVER := Color("aeb0af")
const COPPER := Color("b46b47")
const AMBER := Color("e3aa56")
const ICE := Color("7fcac4")


func tube(a: Vector3, b: Vector3, radius: float, color: Color, sides := 8,
		closed := true, family := "steel") -> void:
	var axis := b - a
	var xf := Transform3D(Basis(Quaternion(Vector3.UP, axis.normalized())), (a + b) * 0.5)
	_geo.use(family).cyl(xf, radius, radius, axis.length(), color, sides, closed)


func lead(points: PackedVector3Array, radius: float, color: Color, family := "rubber") -> void:
	for i in range(1, points.size()):
		# Overlap the bends a little while keeping each end inside its plug.
		var d := points[i - 1].direction_to(points[i]) * (radius * 0.52)
		tube(points[i - 1] - d, points[i] + d, radius, color, 6, false, family)


## A pressed vent on a wall facing either street.
func grille(at: Vector3, face: int, width: float, rows: int) -> void:
	box(Vector3(width, rows * 0.091 + 0.054, 0.041), at, SHADOW)
	for i in rows:
		var rise := (i - (rows - 1) * 0.5) * 0.091
		box(Vector3(width - 0.07, 0.033, 0.095), at + Vector3(0, rise, face * 0.046),
			SILVER, Vector3(face * 0.34, 0, 0), "steel")
