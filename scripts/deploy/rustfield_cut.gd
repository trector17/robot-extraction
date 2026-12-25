extends RefCounted
## Vault Cut. A bridge overrides the road's flat-ground mask. Where the
## override used to stop abruptly, the next 4 m sample could jump by 11 m.
## Continue the lower route past the rail, fading into the existing floor.

const Spoil := preload("res://scripts/deploy/rustfield_spoil.gd")
const IRON := Color(0.212, 0.196, 0.177)
const CAST := Color(0.38, 0.352, 0.302)
const STAIN := Color(0.29, 0.256, 0.226)
const EARTH := Color(0.35, 0.271, 0.19)
const LIP := Color(0.47, 0.334, 0.198)


## Only previously cut, undeveloped samples are eligible. Leave the actual
## deck footprint, both banks, pier seats and approaches in place.
static func apron(g, decks: Array, p: Vector3, offset: float, half_width: float) -> float:
	var interior := 1.0 - smoothstep(half_width - 5.0, half_width - 1.5, offset)
	if interior <= 0.0 or g.in_keep(p, 8.0):
		return 0.0
	# Keep the crate's whole support patch, not only the reserved centre.
	for pair in g.cfg["zones"]["red"].get("crate_spawns", []):
		if Vector2(p.x - pair[0], p.z - pair[1]).length_squared() < 100.0:
			return 0.0
	var result := 0.0
	for deck in decks:
		var d: Vector3 = deck["dir"]
		var rel: Vector3 = p - deck["pos"]
		var along := absf(rel.dot(d))
		var across := absf(rel.dot(Vector3(-d.z, 0, d.x)))
		var end := float(deck["len"]) * 0.5
		var side := float(deck["width"]) * 0.5
		var bank := 1.0 - smoothstep(end - 7.0, end - 4.0, along)
		var opening := 1.0 - smoothstep(side + 6.0, side + 14.0, across)
		result = maxf(result, minf(interior, minf(bank, opening)))
	return result


## The placement pass keeps the original obstacle exclusions so changes to
## a lower road cannot reroll buildings, loot or spawns. Commit only untouched
## samples after all structural pads, before drawing and colliding the ground.
static func finish(g, pending: Dictionary) -> void:
	var rel: Dictionary = g.info["relief"]
	var h: PackedFloat32Array = rel["h"]
	var n: int = rel["n"]
	var grades: Dictionary = pending["grades"]
	for k in grades:
		var change: Vector2 = grades[k]
		if h[k] != change.x:
			continue
		var p := Vector3(rel["origin"] + (k % n) * rel["step"], 0, rel["origin"] + (k / n) * rel["step"])
		if g.cell(p.x, p.z) not in [WorldGen.SLOPE, WorldGen.SOLID] or TerrainRelief.is_hole(g.info, p):
			continue
		h[k] = minf(h[k], change.y)
	# Place the same rolled pieces against the completed banks.
	g.fam = "rock"
	for side in pending["faces"]:
		var bottom: float = g.ground_y(side["center"])
		var top: float = g.ground_y(side["wall"] + side["out"] * 3.0)
		if top > bottom + 1.0:
			Spoil.gulch(g, side["wall"], side["out"], bottom, top, side["width"], side["color"])


## Deck edge returns, abutment caps and worn joints. Work in the local
## frame of the existing slab, with +X along the road. Keep the lamps,
## the painted centreline and the full lower corridor clear.
static func dress(g, frame: Transform3D, length: float, width: float, service: bool) -> void:
	var previous: String = g.fam
	var end := length * 0.5
	var edge := width * 0.5
	g.fam = "rust"
	var steel = g.geo(frame.origin)
	for side in [-1.0, 1.0]:
		# The rail previously hung beyond the outside face of the deck.
		var rim := frame.translated_local(Vector3(0, -0.41, side * (edge + 0.21)))
		steel.box(rim, Vector3(length, 0.81, 0.59), IRON, true)
		steel.box(rim.translated_local(Vector3(0, -0.41, 0)), Vector3(length, 0.15, 0.74), STAIN, true)
		for i in 8:
			var x := -end + (i + 0.5) * length / 8.0
			var rib := rim.translated_local(Vector3(x, 0.0, 0))
			steel.box(rib, Vector3(0.23, 0.82, 0.72), LIP, true)
	for tip in [-1.0, 1.0]:
		var x: float = tip * (end - 0.73)
		var joint := frame.translated_local(Vector3(x, 0, 0))
		# Short exposed sill beneath the packed dirt or painted asphalt.
		g.fam = "concrete"
		g.vbox(joint.translated_local(Vector3(0, 0.048, 0)), Vector3(1.16, 0.05, width - 0.04), CAST)
		g.fam = "rust"
		g.vbox(joint.translated_local(Vector3(0, 0.07, 0)), Vector3(0.34, 0.055, width - 0.02), IRON)
		for f in [-0.13, 0.13]:
			g.vbox(joint.translated_local(Vector3(f, 0.1, 0)), Vector3(0.056, 0.025, width - 0.1), LIP)
		for side in [-1.0, 1.0]:
			var corner := joint.translated_local(Vector3(0, 0, side * (edge + 0.23)))
			g.fam = "concrete"
			var support = g.geo(corner.origin)
			support.box(corner.translated_local(Vector3(0, 0.29, 0)), Vector3(1.42, 1.47, 0.76), CAST, true)
			support.box(corner.translated_local(Vector3(0, -0.49, 0)), Vector3(1.57, 0.23, 0.83), STAIN, true)
			# Bearing at each end of an existing girder, above the bank.
			var bearing := frame.translated_local(Vector3(tip * (end - 3.0), -1.06, side * width * 0.35))
			support.box(bearing, Vector3(1.85, 0.43, 2.19), CAST, true)
			support.box(bearing.translated_local(Vector3(0, -0.24, 0)), Vector3(1.67, 0.14, 1.78), IRON, true)
			g.fam = "rust"
			for f in [-0.41, 0.0, 0.41]:
				var bolt := joint.translated_local(Vector3(0, 0.11, side * (edge - 0.95 + f)))
				g.vcyl(bolt, 0.073, 0.073, 0.035, CAST, 6)
	# Dirt roads to the extract are narrower than the district asphalt.
	# Reveal the underlying slab on the former and preserve paint on the latter.
	for side in [-1.0, 1.0]:
		g.fam = "concrete"
		for i in 7:
			var x := (i - 3) * length / 7.0
			var strip := frame.translated_local(Vector3(x, 0.043, side * (edge - 0.22)))
			g.vbox(strip, Vector3(length / 7.0 - 0.04, 0.069, 0.44), CAST if i % 3 else STAIN)
		if not service:
			continue
		g.fam = "dirt"
		for i in 11:
			var x := (i - 5) * length / 10.0
			var track := frame.translated_local(Vector3(x, 0.06, side * (1.53 + 0.058 * cos(i * 1.79))))
			var worn := STAIN.lerp(EARTH, 0.41 + 0.24 * sin(i * 1.73))
			g.vbox(track, Vector3(length / 10.0 - 0.02, 0.029, 0.88 + 0.11 * sin(i * 1.1)), worn)
			if (i == 3 and side < 0) or (i == 8 and side > 0):
				g.fam = "concrete"
				var patch := track.translated_local(Vector3(0.28, 0.009, side * 0.45))
				patch.basis *= Basis(Vector3.UP, 0.11 * side)
				g.vbox(patch, Vector3(1.87, 0.035, 1.19), CAST)
				g.fam = "dirt"
	g.fam = previous
