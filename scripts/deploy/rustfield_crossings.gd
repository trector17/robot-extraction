extends RefCounted
## Rust River shoreline and crossing details. The barriers and rail colliders
## stay in TerrainFeatures. These mesh batches are cosmetic only.

const Spoil := preload("res://scripts/deploy/rustfield_spoil.gd")
const SILT := Color(0.23, 0.20, 0.16)
const WET := Color(0.16, 0.17, 0.14)
const CAST := Color(0.305, 0.298, 0.266)
const FLAKE := Color(0.37, 0.28, 0.19)
const OCHRE := Color(0.58, 0.42, 0.18)


## Clip each *bank*, not just the river centreline. On a bend a bridge's
## inboard rail can cross the shoreline several metres before its midpoint.
static func _dry_spans(mid: Vector3, dir: Vector3, length: float, bridges: Array, water_w: float, deck_w: float) -> Array:
	var spans := [Vector2(-0.5 * length, 0.5 * length)]
	for bridge in bridges:
		var tangent: Vector3 = bridge["tangent"]
		var delta: Vector3 = mid - bridge["pos"]
		if absf(delta.dot(tangent.cross(Vector3.UP))) > (water_w + length) * 0.5 + 5.0:
			continue
		var dx := dir.dot(tangent)
		var x := delta.dot(tangent)
		var margin := deck_w * 0.5 + 0.27 + absf(dir.cross(tangent).y) * 1.85
		if absf(dx) < 0.001:
			if absf(x) < margin:
				return []
			continue
		var left := -x / dx - margin / absf(dx)
		var right := -x / dx + margin / absf(dx)
		var clipped := []
		for span in spans:
			if span.x < left:
				clipped.append(Vector2(span.x, minf(span.y, left)))
			if span.y > right:
				clipped.append(Vector2(maxf(span.x, right), span.y))
		spans = clipped
	return spans


static func _near_bridge(m: Vector3, bridges: Array) -> bool:
	for b in bridges:
		if m.distance_squared_to(b["pos"]) < 32.0 * 32.0:
			return true
	return false


static func bank(g, p: Vector3, dir: Vector3, out: Vector3, length: float, bridges: Array, water_w: float, deck_w: float, col: Color) -> void:
	var angle := atan2(-dir.z, dir.x)
	var noise := sin(p.x * 0.43 + p.z * 0.16)
	var grade := 0.31 + 0.13 * noise
	var spans := _dry_spans(p, dir, length + 0.77, bridges, water_w, deck_w)
	for span in spans:
		var w: float = span.y - span.x
		if w < 0.18:
			continue
		var m: Vector3 = p + dir * ((span.x + span.y) * 0.5)
		# A dark tidemark against the lower stones, then dry silt and shale.
		g.vbox(g.xf(m + Vector3.UP * 0.05, angle), Vector3(w, grade, 1.47), col.lerp(WET, 0.66))
		Spoil.shale(g, g.xf(m + Vector3.UP * 0.10, angle), Vector3(w, grade * 2.1, 1.84), col.lerp(Spoil.DUST, 0.25))
		if w < 2.5:
			continue
		var toe := m + out * 0.65
		Spoil.grit(g, g.xf(toe, angle), Vector3(w * 0.95, 0.35, 1.85 + noise), SILT)
		# Gravel catches at the ends of bridged reaches. Limit each
		# deposit to the clipped shore interval, outside the bridge lane.
		if w > 4.8 and _near_bridge(m, bridges):
			for k in 5:
				var t := float(k) / 4
				var at := m + dir * (w * (0.33 - 0.66 * t))
				at += out * (0.71 + 0.52 * sin(k * 2.04 + noise))
				var h := 0.93 - 0.43 * t
				var tint := WET.lerp(FLAKE, 0.37 + 0.58 * t)
				var a: Transform3D = g.xf(at + Vector3.UP * 0.067, angle)
				Spoil.shale(g, a, Vector3(1.27, h, 1.39), tint, noise * 0.47)
				Spoil.grit(g, a.translated_local(Vector3(0.33, 0.09, 0)), Vector3(0.75, 0.41, 1.58), col)
		if noise > 0.63:
			# Remnants of sheet piling. Posts stay inside the water barrier.
			g.fam = "rust"
			var member := m - out * 0.55
			g.vbox(g.xf(member + Vector3.UP * 0.27, angle), Vector3(w * 0.88, 0.64, 0.14), Spoil.IRON)
			for f in [-0.36, 0.35]:
				g.vbox(g.xf(member + dir * f * w + Vector3.UP * 0.29, angle), Vector3(0.18, 0.79, 0.34), Spoil.OXIDE)
			g.fam = "rock"
		elif noise < -0.81:
			# Darkened mouth and collar of a blocked drain at water level.
			var mouth := m - out * 0.73 + Vector3.UP * 0.33
			var basis := Basis(Vector3.UP.cross(out), Vector3.UP, out) * Basis(Vector3.RIGHT, PI * 0.5)
			g.fam = "rust"
			g.vcyl(Transform3D(basis, mouth + out * 0.39), 0.36, 0.34, 1.48, Spoil.OXIDE, 8)
			g.vcyl(Transform3D(basis, mouth - out * 0.35), 0.41, 0.41, 0.13, Spoil.IRON, 8)
			# The dark centre is flush against the closed pipe cap. A single
			# octagonal face replaces a third capped cylinder at every drain.
			var center := mouth - out * 0.43
			var mesh = g.geo(center)
			var rim := basis.x * 0.30
			var shade := WET.darkened(0.64)
			for i in 8:
				var next := rim.rotated(out, -TAU / 8.0)
				mesh._tri(center, center + next, center + rim, -out, shade)
				rim = next
			g.fam = "rock"


static func rock(g, t: Transform3D, size: Vector3, col: Color, bridges: Array, water_w: float, deck_w: float) -> void:
	for bridge in bridges:
		var d := t.origin - (bridge["pos"] as Vector3)
		if d.length() < water_w * 0.5 + 8.0 and absf(d.dot(bridge["tangent"])) < deck_w * 0.5 + 1.55:
			return
	t.origin.y = 0.035
	Spoil.shale(g, t, size, col)
	Spoil.grit(g, t.translated_local(Vector3(0.82, 0, 0.41)), size * 0.48, SILT)


## The bridge frame has +X along the drive and ±Z towards the rails.
## Repairs deliberately differ by crossing. Keep daylight through the truss.
static func bridge(g, pose: Transform3D, length: float, width: float, name: String) -> void:
	var ends := length * 0.5
	var side := width * 0.5
	var bay := length / 6.0
	var repaired := 1 if name == "Millrace Bridge" else 4
	var previous: String = g.fam
	g.fam = "wood"
	var timber = g.geo(pose.origin)
	for lane in [-1.0, 1.0]:
		for i in 6:
			var x := -ends + (i + 0.5) * bay
			var y := 0.111 + 0.001 * (i % 2)
			var z: float = lane * (1.91 + 0.07 * sin(i * 1.53))
			var step := pose.translated_local(Vector3(x, y, z))
			timber.box(step, Vector3(bay - 0.05, 0.015, 1.17), SILT.lerp(CAST, 0.24 + 0.1 * sin(i * 1.9)))
		if name in ["Millrace Bridge", "Gallows Bridge", "Ironway Bridge"]:
			var board := pose.translated_local(Vector3(-ends + (repaired + lane * 0.75) * bay, 0.124, lane * width * 0.25))
			timber.box(board, Vector3(0.32, 0.024, width * 0.46), FLAKE)
	for sign_x in [-1.0, 1.0]:
		var joint := pose.translated_local(Vector3(sign_x * ends, 0, 0))
		g.fam = "dirt" if name == "Rust Bridge" else "concrete"
		g.vbox(joint.translated_local(Vector3(sign_x * 0.64, 0.01, 0)), Vector3(1.62, 0.145, width + 1.22), CAST)
		g.fam = "rust"
		var ties = g.geo(joint.origin)
		ties.box(joint.translated_local(Vector3(0, 0.085, 0)), Vector3(0.48, 0.115, width), Spoil.IRON)
		for offset in [-0.14, 0.14]:
			ties.box(joint.translated_local(Vector3(offset, 0.146, 0)), Vector3(0.063, 0.022, width), FLAKE)
		for sign_z in [-1.0, 1.0]:
			var toe := joint.translated_local(Vector3(0, 0, sign_z * (side + 0.32)))
			g.fam = "concrete"
			var base = g.geo(toe.origin)
			base.box(toe.translated_local(Vector3(0, 0.36, 0)), Vector3(1.27, 0.82, 0.83), CAST)
			base.box(toe.translated_local(Vector3(0, 0.21, 0)), Vector3(1.33, 0.29, 0.87), WET)
			g.fam = "rust"
			var plate = g.geo(toe.origin)
			plate.box(toe.translated_local(Vector3(0, 0.81, 0)), Vector3(1.31, 0.13, 0.87), Spoil.IRON)
			plate.box(toe.translated_local(Vector3(sign_x * 0.45, 1.02, 0)), Vector3(0.31, 0.33, 0.53), FLAKE)
			plate.box(toe.translated_local(Vector3(sign_x * 0.615, 1.03, 0)), Vector3(0.034, 0.16, 0.4), OCHRE)
			plate.box(joint.translated_local(Vector3(sign_x * 0.81, 0.084, sign_z * 1.94)), Vector3(1.13, 0.013, 1.12), SILT)
			for lane in [0.8, 3.1, 4.8]:
				g.vcyl(joint.translated_local(Vector3(0, 0.152, sign_z * lane)), 0.068, 0.068, 0.025, CAST, 6)
			if name == "Rust Bridge":
				var p := toe.translated_local(Vector3(sign_x * 0.4, 0.01, sign_z * 0.62))
				g.fam = "rock"
				Spoil.shale(g, p, Vector3(4.6, 0.41, 2.25), Spoil.DUST)
				Spoil.grit(g, p.translated_local(Vector3(sign_x * 1.67, 0.02, sign_z * 0.83)), Vector3(1.83, 0.26, 1.4), SILT)
	g.fam = "rust"
	var steel = g.geo(pose.origin)
	if name == "Weir Bridge":
		for i in 6:
			var center := pose.translated_local(Vector3(-ends + (i + 0.43) * bay, 0.131, 0))
			steel.box(center, Vector3(bay * 0.45, 0.02, 0.19), OCHRE)
	for sign_z in [-1.0, 1.0]:
		var beam := pose.translated_local(Vector3(0, 0, sign_z * (side + 0.25)))
		for height in [0.21, 1.19]:
			steel.box(beam.translated_local(Vector3(0, height, 0)), Vector3(length, 0.145, 0.604), Spoil.IRON)
		for i in range(1, 6):
			var x := -ends + bay * i
			var raised := sin(PI * i / 6.0) * 3.6
			var post := beam.translated_local(Vector3(x, 0, 0))
			steel.box(post.translated_local(Vector3(0, 0.69, 0)), Vector3(0.45, 1.12, 0.646), CAST)
			steel.box(post.translated_local(Vector3(0, 1.31, 0)), Vector3(0.71, 0.19, 0.59), Spoil.IRON)
			steel.box(post.translated_local(Vector3(0, raised + 1.14, 0)), Vector3(0.51, 0.41, 0.41), FLAKE, true)
			for height in [0.37, 1.06]:
				var bolt := post.translated_local(Vector3(0, height, -sign_z * 0.339))
				bolt.basis *= Basis(Vector3.RIGHT, PI * 0.5)
				g.vcyl(bolt, 0.071, 0.071, 0.08, Spoil.IRON, 6)
		if name in ["Ironway Bridge", "Rust Bridge"]:
			var brace := beam.translated_local(Vector3(sign_z * bay * 0.5, 2.8, 0))
			brace.basis *= Basis(Vector3.BACK, atan2(-sign_z * 3.07, bay))
			steel.box(brace, Vector3(sqrt(bay * bay + 3.07 * 3.07), 0.22, 0.19), CAST, true)
	g.fam = previous
