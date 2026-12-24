extends RefCounted
## Visual fittings for Rustfield's Container Port. WorldGen already picked the
## occupied footprints, stack offsets and crane trolley locations. This pass
## only consumes those transforms, never a layout or detail random stream.

const PATCH_M := 48.0
const DOOR_RANGE_M := 85.0
const STEEL := Color(0.59, 0.61, 0.61)
const IRON := Color(0.23, 0.25, 0.27)
const RUBBER := Color(0.08, 0.09, 0.11)
const COPPER := Color(0.72, 0.39, 0.19)
const OXIDE := Color(0.47, 0.23, 0.12)
const AMBER := Color(0.96, 0.66, 0.13)
const PAINT := Color(0.75, 0.45, 0.08)

var _doors := {}  # patch origin -> local transforms of locking gear
var _ends := {}   # both end fittings on the same boxes


func add_door(container: Transform3D, length_m: float) -> void:
	# Each box has one opening end. Alternate which end faces the lane.
	var door := container
	if int(floor(container.origin.x + container.origin.z)) % 2 != 0:
		door = door.rotated_local(Vector3.UP, PI)
	door = door.translated_local(Vector3.RIGHT * length_m * 0.5)
	_record(_doors, door)
	_record(_ends, door)
	_record(_ends, door.translated_local(Vector3.LEFT * length_m).rotated_local(Vector3.UP, PI))


static func _record(groups: Dictionary, door: Transform3D) -> void:
	var patch := (door.origin / PATCH_M).floor() * PATCH_M
	patch.y = 0
	if not groups.has(patch):
		groups[patch] = []
	door.origin -= patch
	groups[patch].append(door)


## Two shared meshes, batched by patch so small fittings disappear beyond
## the immediate rows. The original corrugated shells still draw at range.
func build_doors(root: Node3D, geo, material: Callable) -> void:
	if _doors.is_empty():
		return
	_locking_gear(geo)
	_batch(root, "CargoDoors", _doors, geo.to_mesh(material))
	var caps = geo.get_script().new()
	_end_cap(caps)
	_batch(root, "CargoEnds", _ends, caps.to_mesh(material))


static func _batch(root: Node3D, label: String, groups: Dictionary, mesh: ArrayMesh) -> void:
	for patch in groups:
		var doors: Array = groups[patch]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = doors.size()
		for i in doors.size():
			mm.set_instance_transform(i, doors[i])
		var batch := MultiMeshInstance3D.new()
		batch.name = "%s_%d_%d" % [label, patch.x, patch.z]
		batch.position = patch
		batch.multimesh = mm
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Below even the nearest draw distance, like the yard scatter batches.
		batch.visibility_range_end = DOOR_RANGE_M
		batch.visibility_range_end_margin = 8.0
		batch.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		root.add_child(batch)


static func _box(geo, pos: Vector3, size: Vector3, color: Color, basis := Basis.IDENTITY) -> void:
	geo.box(Transform3D(basis, pos), size, color, true)


## The existing end plate extends 1 cm beyond the shell. Keep all the
## hardware within the 20 cm placement allowance and inside the stack height.
static func _locking_gear(g) -> void:
	g.use("rubber")
	_box(g, Vector3(0.015, 0, 0), Vector3(0.04, 2.48, 0.06), RUBBER)
	for s in [-1, 1]:
		_box(g, Vector3(0.015, 1.17 * s, 0), Vector3(0.04, 0.05, 2.22), RUBBER)
		_box(g, Vector3(0.015, 0, 1.11 * s), Vector3(0.04, 2.38, 0.05), RUBBER)
	g.use("steel")
	for s in [-1, 1]:
		# Sill, header, hinge leaves and pins.
		_box(g, Vector3(0.035, 1.24 * s, 0), Vector3(0.08, 0.1, 2.44), IRON)
		for y in [-0.9, 0.0, 0.9]:
			_box(g, Vector3(0.045, y, 1.05 * s), Vector3(0.06, 0.1, 0.29), STEEL)
			g.cyl(Transform3D(Basis.IDENTITY, Vector3(0.08, y, 1.15 * s)), 0.045, 0.045, 0.2, IRON, 6)
		for z in [0.19 * s, 0.84 * s]:
			g.cyl(Transform3D(Basis.IDENTITY, Vector3(0.083, 0, z)), 0.035, 0.035, 2.41, STEEL, 6, false)
			for y in [-1.18, -0.44, 0.64, 1.18]:
				_box(g, Vector3(0.07, y, z), Vector3(0.13, 0.09, 0.135), IRON)
			_box(g, Vector3(0.135, -0.28, z), Vector3(0.07, 0.1, 0.1), COPPER)
			_box(g, Vector3(0.145, -0.28, z + (0.13 if absf(z) < 0.5 else -0.13) * s),
				Vector3(0.055, 0.055, 0.3), STEEL)
	# Enamel warning diamond and a striped inspection tag.
	_box(g, Vector3(0.025, 0.38, -0.51), Vector3(0.04, 0.33, 0.33), AMBER, Basis(Vector3.RIGHT, PI / 4))
	_box(g, Vector3(0.052, 0.4, -0.51), Vector3(0.022, 0.14, 0.04), RUBBER)
	_box(g, Vector3(0.052, 0.28, -0.51), Vector3(0.022, 0.04, 0.04), RUBBER)
	_box(g, Vector3(0.03, 0.78, 0.5), Vector3(0.05, 0.29, 0.45), Color(0.81, 0.8, 0.67))
	for i in 3:
		_box(g, Vector3(0.06, 0.86 - i * 0.08, 0.5), Vector3(0.02, 0.035, 0.34 - i * 0.05), IRON)


# The long sides face most roads. One muted ID plate and a slotted
# corner casting read from that angle even when the doors face away.
# The same cap mesh fits both freight lengths and all stack rotations.
static func _end_cap(g) -> void:
	g.use("steel")
	for s in [-1.0, 1.0]:
		_box(g, Vector3(0.037, 0, 1.195 * s), Vector3(0.106, 2.396, 0.139), OXIDE)
		_box(g, Vector3(-0.037, 0, 1.254 * s), Vector3(0.155, 2.418, 0.081), IRON)
		_box(g, Vector3(0.019, 1.171 * s, 0), Vector3(0.074, 0.083, 2.284), IRON)
		for end in [-1.0, 1.0]:
			var p := Vector3(-0.022, 1.157 * end, 1.149 * s)
			_box(g, p, Vector3(0.313, 0.274, 0.336), Color("8d7959"))
			_box(g, p + Vector3(0.154, 0, 0), Vector3(0.016, 0.113, 0.169), RUBBER)
			_box(g, p + Vector3(0, 0, 0.164 * s), Vector3(0.164, 0.107, 0.017), RUBBER)
	_box(g, Vector3(-0.844, 0.686, 1.235), Vector3(1.112, 0.576, 0.056), Color("af9d78"))
	_box(g, Vector3(-0.845, 0.869, 1.267), Vector3(1.019, 0.121, 0.018), OXIDE)
	_box(g, Vector3(-1.157, 0.591, 1.267), Vector3(0.218, 0.214, 0.02), IRON, Basis(Vector3.BACK, PI * 0.25))
	for i in 8:
		var width := 0.063 if i % 3 == 1 else 0.027
		_box(g, Vector3(-0.914 + i * 0.076, 0.609, 1.268), Vector3(width, 0.236, 0.017), IRON)
	# A small pair of worn corner bands on the opposite long side.
	for i in 2:
		_box(g, Vector3(-0.35 - i * 0.217, 0.802, -1.239), Vector3(0.114, 0.512, 0.056),
			Color("94794b") if i else Color("b59e74"), Basis(Vector3.BACK, -0.36))


# Five concrete pours following each actual longitudinal sill. Dusty
# joints, bolted inspection plates and a lower run of battered edge steel.
static func _sill(g, base: Vector3) -> void:
	g.use("concrete")
	for i in 5:
		var col := Color("91806a").darkened((i * 2 % 3) * 0.105)
		var block := base + Vector3(0, 1.011, (i - 2) * 2.112)
		_box(g, block, Vector3(1.649, 1.017, 2.067), col)
	for sign_z in [-1.0, 1.0]:
		_box(g, base + Vector3(0, 1.011, 5.29 * sign_z), Vector3(1.674, 1.014, 0.171), Color("76644e"))
		g.use("steel")
		_box(g, base + Vector3(0, 1.046, 5.389 * sign_z), Vector3(1.301, 0.692, 0.092), IRON)
		for i in 5:
			_box(g, base + Vector3((i - 2) * 0.23, 1.063, 5.445 * sign_z),
				Vector3(0.118, 0.521, 0.023), Color("a3834d"), Basis(Vector3.BACK, -0.43))
		g.use("concrete")
	for sign_x in [-1.0, 1.0]:
		g.use("rust")
		_box(g, base + Vector3(0.828 * sign_x, 0.571, 0), Vector3(0.106, 0.186, 10.519), IRON)
		for z in [-4.493, -1.074, 1.074, 4.493]:
			var p := base + Vector3(0.873 * sign_x, 1.042, z)
			g.use("steel")
			_box(g, p, Vector3(0.121, 0.86, 0.622), IRON)
			_box(g, p + Vector3(0.073 * sign_x, 0, 0), Vector3(0.079, 0.829, 0.094), OXIDE)
			for y in [-0.268, 0.268]:
				for dz in [-0.188, 0.188]:
					g.cyl(Transform3D(Basis(Vector3.BACK, PI * 0.5), p + Vector3(0.081 * sign_x, y, dz)),
						0.067, 0.067, 0.097, Color("a08b6d"), 6)


## Both cranes use the existing static chunk, with no new scene nodes.
static func dress_gantry(g, p: Vector3, trolley_x: float, index: int) -> void:
	for side in [-1.0, 1.0]:
		var bogie := p + Vector3(10 * side, 0, 0)
		_sill(g, bogie)
		g.use("rust")
		# The reserved rectangle ends 6 m from the centre line.
		# Keep the running strips and lifting slots inside the apron.
		_box(g, bogie + Vector3.UP * 0.031, Vector3(0.83, 0.079, 11.94), RUBBER)
		for k in 4:
			var plate := bogie + Vector3(0, 0.057, (k - 1.5) * 2.97)
			_box(g, plate, Vector3(0.22, 0.062, 2.925), IRON)
			_box(g, plate + Vector3(-0.27, 0, 0.18), Vector3(0.14, 0.049, 0.63), OXIDE)
			_box(g, plate + Vector3(0.27, 0, -0.18), Vector3(0.14, 0.049, 0.63), OXIDE)
	# Box girder braces, rails, plated feet and anti-impact collars.
	for s in [-1, 1]:
		g.use("steel")
		_box(g, p + Vector3(0, 20.49, 4.5 * s), Vector3(21.6, 0.18, 0.32), IRON)
		for side in [-1, 1]:
			var foot := p + Vector3(10 * side, 0, 4.5 * s)
			g.use("paint")
			_box(g, foot + Vector3(-2 * side, 16.9, 0), Vector3(6.0, 0.51, 0.65),
				PAINT, Basis(Vector3.BACK, -side * PI / 4))
			_box(g, foot + Vector3(0, 2.63, 0), Vector3(1.07, 0.24, 1.07), AMBER)
			g.use("rust")
			_box(g, foot + Vector3(0, 1.69, 0), Vector3(1.28, 0.4, 1.28), OXIDE)
			g.use("rubber")
			_box(g, foot + Vector3(0, 2.18, 0), Vector3(1.13, 0.61, 1.13), RUBBER)
			g.use("steel")
			# Anchored steel shoes support the raised concrete sill.
			_box(g, foot + Vector3.UP * 0.26, Vector3(1.28, 0.52, 1.32), IRON)
			_box(g, foot + Vector3.UP * 0.07, Vector3(1.55, 0.14, 1.53), STEEL)
			for dx in [-0.53, 0.53]:
				for dz in [-0.53, 0.53]:
					g.cyl(Transform3D(Basis.IDENTITY, foot + Vector3(dx, 1.92, dz)), 0.07, 0.07, 0.08, STEEL, 6)
	# Maintenance walkway carries the red beacon across the rail gap.
	_box(g, p + Vector3(0, 20.27, 0), Vector3(1.4, 0.26, 8.1), IRON)
	for s in [-1, 1]:
		_box(g, p + Vector3(0.63 * s, 21.4, 0), Vector3(0.07, 0.07, 8.3), AMBER)
		for i in range(-2, 3):
			_box(g, p + Vector3(0.63 * s, 20.9, i * 2), Vector3(0.07, 1.04, 0.07), STEEL)
	_hoist(g, p + Vector3(trolley_x, 0, 0), 8.6 if index == 0 else 12.2)


## A parked spreader sized for a short container. Its four suspension lines
## follow the trolley. Even the lowest corner lock is over 8 m off the deck.
static func _hoist(g, p: Vector3, height: float) -> void:
	var spreader := p + Vector3.UP * height
	for s in [-1, 1]:
		var winch := p + Vector3(0, 16.86, 2.68 * s)
		g.use("steel")
		g.cyl(Transform3D(Basis(Vector3.BACK, PI / 2), winch), 0.38, 0.38, 2.4, COPPER, 12)
		_box(g, spreader + Vector3(0, 0, 2.68 * s), Vector3(2.46, 0.34, 0.49), IRON)
		for side in [-1, 1]:
			_box(g, winch + Vector3(1.24 * side, 0, 0), Vector3(0.19, 0.86, 0.93), IRON)
			var corner := spreader + Vector3(side, 0, 2.68 * s)
			var drop := 16.86 - height
			g.cyl(Transform3D(Basis.IDENTITY, corner + Vector3.UP * drop * 0.5), 0.046, 0.046, drop, IRON, 6, false)
			g.cyl(Transform3D(Basis.IDENTITY, corner + Vector3.DOWN * 0.26), 0.1, 0.155, 0.29, STEEL, 8)
			_box(g, corner, Vector3(0.41, 0.42, 0.56), PAINT)
		g.use("paint")
		_box(g, spreader + Vector3(s, 0, 0), Vector3(0.33, 0.3, 5.32), AMBER)
		for i in range(-3, 4):
			_box(g, spreader + Vector3(s * 1.16, 0, i * 0.66), Vector3(0.03, 0.31, 0.18),
				IRON, Basis(Vector3.RIGHT, PI / 6))
	# Glazed operator's cab hung from the inboard end of the trolley.
	var cab := p + Vector3(0, 15.85, 4.04)
	g.use("glass")
	_box(g, cab, Vector3(1.96, 1.44, 1.65), Color(0.19, 0.42, 0.49))
	g.use("paint")
	_box(g, cab + Vector3.UP * 0.95, Vector3(2.37, 0.46, 2.01), PAINT)
	_box(g, cab + Vector3.DOWN * 0.85, Vector3(2.17, 0.34, 1.88), AMBER)
	for dx in [-0.97, 0.0, 0.97]:
		for dz in [-0.82, 0.82]:
			_box(g, cab + Vector3(dx, 0, dz), Vector3(0.1, 1.47, 0.1), IRON)
