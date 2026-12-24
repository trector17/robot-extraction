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
		if service:
			_wheel_track(g, frame, end, side)
	g.fam = previous


## The service lane has a dirt top between 45 and 65 mm above the slab.
## Two ruts arc from the landing, crossing the weathered concrete shoulders
## but running below the exposed steel joints. The asphalt deck keeps its paint.
static func _wheel_track(g, frame: Transform3D, end: float, side: float) -> void:
	g.fam = "dirt"
	var soil = g.geo(frame.origin)
	var length := end + 7.0
	var steps := ceili(length / 0.21)
	var last := []
	var wet := Color("302720")
	for i in steps + 1:
		var x := length * (2.0 * i / steps - 1.0)
		var turn := 0.24 * sin(0.22 * x - 0.42) + 0.006 * x
		var z := 1.46 * side + turn
		var fade := smoothstep(0.0, 4.8, length - absf(x))
		var noise := sin(2.77 * i + side) * 0.071 + sin(i * 0.68) * 0.04
		var row := []
		for dz in [-0.49 + noise, -0.32 + noise * 0.51, -0.21 + noise * 0.36,
				0.22 - noise * 0.29, 0.30 + noise * 0.32, 0.45 - noise]:
			row.append(frame * Vector3(x, 0.079, z + dz * (0.21 + 0.79 * fade)))
		if i > 0:
			var tone := wet.lerp(EARTH, 0.28 + noise + 0.14 * sin(i * 0.52))
			var lip := LIP.lerp(EARTH, 0.43 - 0.31 * cos(i))
			var colors := [lip, STAIN, tone, STAIN.darkened(0.22), lip]
			for j in 5:
				var tint := EARTH.lerp(colors[j], fade)
				Spoil._sheet(soil, last[j], row[j], row[j + 1], last[j + 1], tint)
			# Short tread bars wear out at different rates on the two tires.
			if fade > 0.46 and sin(i * 0.36 + side) > -0.63:
				for s in [-1.0, 1.0]:
					var bar := Vector3(x - 0.32, 0.084, z + s * 0.021)
					var outer := bar + Vector3(0.091, 0, s * (0.19 + noise * 0.49))
					var step := Vector3.RIGHT * (0.128 + noise * 0.44)
					var a := frame * (bar if s > 0 else outer)
					var b := frame * (outer if s > 0 else bar)
					Spoil._sheet(soil, a, a + frame.basis * step, b + frame.basis * step * 0.78, b, wet.darkened(0.26))
		last = row


## Only dress the rocks in Rust Gulch. Other low ground keeps its
## original cover even where it drops to the same elevation.
static func in_gulch(g, center: Vector3) -> bool:
	var flat := Vector3(center.x, 0, center.z)
	for canyon in g.info.get("canyons", []):
		if canyon["name"] != "Rust Gulch":
			continue
		var path: Array = canyon["points"]
		var reach: float = canyon["width"] * 0.5 + 2.0
		for i in range(1, path.size()):
			var foot := Geometry3D.get_closest_point_to_segment(flat, path[i - 1], path[i])
			if foot.distance_squared_to(flat) < reach * reach:
				return true
	return false


## Retain the footprint and lean of the original solid. The downhill
## edge of a tilted rock must still reach the finished canyon floor.
static func split_rock(g, t: Transform3D, size: Vector3, col: Color) -> void:
	var mesh = g.geo(t.origin)
	var corners := [Vector2(-0.50, -0.23), Vector2(-0.32, -0.50), Vector2(0.11, -0.44),
		Vector2(0.38, -0.49), Vector2(0.51, -0.34), Vector2(0.46, -0.08),
		Vector2(0.49, 0.24), Vector2(0.31, 0.49), Vector2(0.02, 0.44),
		Vector2(-0.36, 0.52), Vector2(-0.50, 0.28), Vector2(-0.46, 0.05)]
	var crown := t * (Vector3(-0.12, 0.52, 0.18) * size)
	var base := t * (Vector3.DOWN * 0.76 * size)
	# A single buried plane keeps the bottom faces below sharp grade
	# changes, including where the rim crosses the terrain grid diagonally.
	var bottom := minf(base.y, g.ground_y(base) - 0.23)
	for corner in corners:
		var p := t * (Vector3(corner.x, -0.62, corner.y) * size)
		bottom = minf(bottom, g.ground_y(p) - 0.23)
	base.y = bottom
	var last := []
	for i in corners.size() + 1:
		var k := i % corners.size()
		var edge := Vector3(corners[k].x, 0, corners[k].y)
		var r := sin(t.origin.z + 1.76 * k)
		var fault := 0.057 + 0.172 * r
		var foot := t * ((edge * (0.92 - 0.11 * r) - Vector3.UP * 0.62) * size)
		foot.y = bottom
		var row := [foot,
			t * ((edge * (1.03 + 0.083 * cos(k * 3.23)) - Vector3.UP * (0.26 + 0.051 * r)) * size),
			t * ((edge + Vector3.UP * fault) * size),
			t * ((edge * 0.89 + Vector3.UP * (fault + 0.045)) * size),
			t * ((edge * (0.78 + r * 0.17) + Vector3.UP * (0.39 - r * 0.081)) * size)]
		if i:
			var tone := col.lerp(Spoil.SHALE, 0.33 + r * 0.23)
			Spoil._face(mesh, base, row[0], last[0], STAIN)
			Spoil._sheet(mesh, last[0], row[0], row[1], last[1], tone.darkened(0.24))
			Spoil._sheet(mesh, last[1], row[1], row[2], last[2], tone.darkened(0.12 + 0.12 * r))
			Spoil._sheet(mesh, last[2], row[2], row[3], last[3], tone.lerp(Spoil.DUST, 0.53))
			Spoil._sheet(mesh, last[3], row[3], row[4], last[4], tone)
			Spoil._face(mesh, crown, last[4], row[4], tone.lightened(0.07))
		last = row
	# Broken plates lean against the original solid. Only shallow flakes
	# scatter beyond the base where the canyon floor is open.
	for i in 26:
		var angle := 2.398 * i + t.origin.x
		var dir := Vector3.RIGHT.rotated(Vector3.UP, angle)
		var p := t.origin + dir * (size.z * 0.45 + (0.05 if i < 4 else 0.47 + 1.06 * absf(cos(i))))
		if TerrainRelief.is_hole(g.info, p) or g.in_keep(p, 0.7):
			continue
		var seat := Spoil._on_grade(g, p, dir)
		if absf(seat.origin.y - g.ground_y(t.origin)) > 1.4:
			continue
		if i < 4:
			Spoil.shale(g, seat, Vector3(1.48, 1.03, 1.18), Spoil.SHALE, cos(angle))
		else:
			var r := 0.24 + 0.13 * sin(i * 3.78)
			Spoil.grit(g, seat, Vector3(1.86, 0.76, 1.14) * r, col.lerp(Spoil.DUST, 0.41))
