extends RefCounted
## Rust River shoreline and crossing details. The barriers and rail colliders
## stay in TerrainFeatures. These mesh batches are cosmetic only.

const Spoil := preload("res://scripts/deploy/rustfield_spoil.gd")
const Runoff := preload("res://scripts/deploy/rustfield_runoff.gd")
const Structures := preload("res://scripts/deploy/rustfield_structures.gd")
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
		var margin := deck_w * 0.5 + 0.27 + absf(dir.cross(tangent).y) * 3.35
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
	var spans := _dry_spans(p, dir, length + 0.54, bridges, water_w, deck_w)
	for span in spans:
		var w: float = span.y - span.x
		if w < 0.18:
			continue
		var m: Vector3 = p + dir * ((span.x + span.y) * 0.5)
		_silt(g, m, out, w, col)
		if w < 2.5:
			continue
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


## A shallow shoal interrupts the straight waterline. Profile distances
## are measured from the retaining wall towards the water. The tallest
## lip stays inside the movement barrier, ahead of the dry bank.
static func _silt(g, m: Vector3, out: Vector3, width: float, col: Color) -> void:
	var side := Vector3.UP.cross(out)
	var mesh = g.geo(m)
	var last := []
	var steps := maxi(2, roundi(width * 0.52))
	for i in steps + 1:
		var p := m + side * (width * (float(i) / steps - 0.5))
		var wave := sin(p.x * 0.18 + p.z * 0.068 + out.z * 2.2)
		var riffle := cos(p.x * 0.29 + p.z * 0.34)
		var grain := sin(p.z * 1.74 + p.x * 2.116)
		var shoal := smoothstep(-0.67, 1.31, wave + 0.57 * riffle + 0.38 * grain)
		var depth := 0.16 + 2.14 * shoal
		var height := 0.30 + 0.41 * shoal + 0.083 * grain
		var row := [p - out * (0.93 + depth) - Vector3.UP * 0.041,
			p - out * (0.63 + 0.77 * depth) + Vector3.UP * (0.12 + 0.032 * riffle),
			p - out * (0.42 + 0.29 * depth) + Vector3.UP * (0.14 + 0.23 * height),
			p - out * (0.29 + 0.31 * depth) + Vector3.UP * (height * 0.91),
			p + out * (0.16 + 0.11 * grain) + Vector3.UP * height,
			p + out * (0.93 + 0.31 * riffle) - Vector3.UP * 0.08]
		if i > 0:
			var soil := col.lerp(Spoil.DUST, 0.39 + 0.29 * grain)
			var shades := [WET, SILT, soil.darkened(0.29), soil.lightened(0.083), soil]
			for j in shades.size():
				Spoil._sheet(mesh, last[j], row[j], row[j + 1], last[j + 1], shades[j])
		if i == 0 or i == steps:
			var root := p - out * 0.36 - Vector3.UP * 0.14
			for j in row.size() - 1:
				if i == 0:
					Spoil._face(mesh, root, row[j], row[j + 1], SILT)
				else:
					Spoil._face(mesh, root, row[j + 1], row[j], SILT)
		elif shoal > 0.52 and width > 3.6 and grain > -0.42:
			# A few ledges survive the wash. Loose chips collect against them.
			var at := p - out * (0.64 + 0.48 * depth) + Vector3.UP * 0.17
			var seat := Transform3D(Basis(side, Vector3.UP, out), at)
			Spoil.shale(g, seat, Vector3(1.36 + 0.37 * grain, 0.32 + 0.49 * shoal, 1.29), col, grain)
			var chip := seat.translated_local(Vector3(0.36 * grain, -0.064, -0.69 + 0.23 * grain))
			Runoff.chip(g, chip, Vector3(0.81, 0.31, 0.72) * (0.71 + 0.32 * grain), col.lerp(Spoil.DUST, 0.44))
		last = row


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
		if name in ["Rust Bridge", "Millrace Bridge"]:
			_sill_grit(g, joint, sign_x, width, name == "Rust Bridge")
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
				var p := toe.translated_local(Vector3(sign_x * 0.4, 0.01, sign_z * 0.97))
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
		if name in ["Millrace Bridge", "Ironway Bridge"]:
			_rail_repairs(g, beam, sign_z, bay, name == "Millrace Bridge")
		if name in ["Ironway Bridge", "Rust Bridge"]:
			var brace := beam.translated_local(Vector3(sign_z * bay * 0.5, 2.8, 0))
			brace.basis *= Basis(Vector3.BACK, atan2(-sign_z * 3.07, bay))
			steel.box(brace, Vector3(sqrt(bay * bay + 3.07 * 3.07), 0.22, 0.19), CAST, true)
	g.fam = previous


## Face the local +Z axis into the span so both inner rails can share the
## same repair shapes. Keep the plates shallower than the post brackets.
static func _rail_repairs(g, beam: Transform3D, side: float, bay: float, mill: bool) -> void:
	var frame := Transform3D(Basis(beam.basis.x * -side, Vector3.UP, beam.basis.z * -side),
		beam * Vector3(0, 0, -side * 0.25))
	g.fam = "steel"
	var steel = g.geo(beam.origin)
	if mill:
		# The upright straps sit behind the two existing post bolts.
		for post in [-2, 0, 2]:
			var strap := frame.translated_local(Vector3(bay * post, 0.71, 0.079))
			steel.box(strap, Vector3(0.32, 0.93, 0.022), Color("827964"))
			for y in [-0.19, 0.19]:
				steel.box(strap.translated_local(Vector3(0, y, 0.012)), Vector3(0.39, 0.049, 0.016), Color("a08c70"))
	for i in 6:
		var k := (i + (1 if side > 0 else 0)) % 6
		var x := (i - 2.5) * bay
		var w: float = [1.18, 2.38, 1.72, 2.14, 0.93, 1.48][k]
		var z := 0.036
		var h := 0.49 + 0.11 * sin(k * 4.9)
		var y := 0.7 + (0.091 if k % 2 else -0.084)
		var shift := (bay * 0.5 - 0.44 - w * 0.5) * (-1 if k % 2 else 1)
		var plate := frame.translated_local(Vector3(x + shift, y, 0))
		var metal := Color("978468").lerp(Color("656965"), 0.19 * k)
		if mill:
			metal = Color("a89172").lerp(Color("747368"), 0.17 * k)
		steel.use("paint" if k in [1, 3, 4] else "steel")
		# Two sheared corners and a blunt weld around the edges.
		var cuts := [Vector2(-w * 0.5, h * 0.5), Vector2(w * 0.5 - 0.17, h * 0.5),
			Vector2(w * 0.5, h * 0.5 - 0.12), Vector2(w * 0.5, -h * 0.5),
			Vector2(-w * 0.5 + 0.23, -h * 0.5), Vector2(-w * 0.5, -h * 0.5 + 0.1)]
		for j in cuts.size():
			var a := plate * Vector3(cuts[j - 1].x, cuts[j - 1].y, z)
			var b := plate * Vector3(cuts[j].x, cuts[j].y, z)
			var depth := frame.basis.z * z
			Spoil._face(steel, plate.origin + depth, a, b, metal)
			Spoil._sheet(steel, a, a - depth, b - depth, b, CAST.lightened(0.09) if j == 1 else SILT)
		# A worn weld on the long edge and raised rivet heads.
		Structures._paint(steel, plate, Vector3(-0.08, h * 0.5 - 0.018, z + 0.006),
			w - 0.19, 0.026, Color("ac997a"))
		steel.use("steel")
		for end in [-1, 1]:
			for edge in [-1, 1]:
				var stud := Vector3(end * (w * 0.5 - 0.16), edge * (h * 0.5 - 0.086), z + 0.002)
				Structures._bolt(steel, plate, stud, 0.046)
		# Fine dark runs at the toe of the joint and below the fasteners.
		for j in 6:
			var offset := 0.078 + j * 0.068
			var start := x + (bay * 0.5 - 0.18 - offset) * (-1 if k % 2 else 1)
			var fall := 0.48 + 0.34 * sin(j * 3.76 + i)
			var dx := 0.033 + 0.023 * cos(j + k)
			var top := frame * Vector3(start, 1.13, 0.008)
			var bottom := frame * Vector3(start + 0.037 * sin(i + j), 1.13 - fall, 0.008)
			var crossbar := frame.basis.x * dx
			Spoil._sheet(steel, top - crossbar, top + crossbar, bottom + crossbar * 0.31,
				bottom - crossbar * 0.23, Color("483127").lerp(Color("844329"), j * 0.14))
	g.fam = "rust"
	steel.use(g.fam)


## Windblown earth rides up the outside of the shallow sill. The corners
## trap larger stones. The worn wheel plates and expansion joint stay clear.
static func _sill_grit(g, joint: Transform3D, tip: float, width: float, heavy: bool) -> void:
	var across := joint.basis.z * tip
	var out := joint.basis.x * tip
	var last := []
	var count := ceili(width * 4.0)
	var rows := []
	g.fam = "dirt"
	var mesh = g.geo(joint.origin)
	for i in count + 1:
		var s := width * (float(i) / count - 0.5)
		var p := joint.origin + across * s
		var r := sin(i * 3.92 + joint.origin.z) * 0.11 + sin(i * 0.67) * 0.14
		var drift := smoothstep(2.38, width * 0.5 - 0.18, absf(s)) * (0.83 if heavy else 0.67)
		var front := clampf(1.32 - drift - r, 0.33, 1.39)
		var crest := 0.093 + 0.062 * drift + r * 0.033
		var row := [p + out * front + Vector3.UP * 0.079,
			p + out * 1.45 + Vector3.UP * crest, p + out * (1.89 + drift + r) + Vector3.UP * 0.038,
			p + out * (2.29 + 1.07 * drift + 1.64 * r) - Vector3.UP * 0.017]
		if i > 0:
			# Top faces in the bridge's local XZ plane.
			var earth := Spoil.DUST.lerp(FLAKE, 0.26 + 0.48 * r)
			for k in 3:
				Spoil._sheet(mesh, last[k], last[k + 1], row[k + 1], row[k], earth.darkened(k * 0.062))
		rows.append(row)
		last = row
	g.fam = "rock"
	# Barycentric placement keeps even the smallest chips seated on
	# the graded earth, including the steep outer edge of the sill.
	for i in (124 if heavy else 92):
		var phase := i * 2.39 + joint.origin.x
		var s := sin(phase) * 0.49
		var j := floori((s + 0.5) * count)
		var shoulder := smoothstep(0.17, 0.5, absf(s))
		var k := 0 if shoulder > 0.57 and i % 3 == 0 else 1
		var b: Vector3 = rows[j][k + 1] if i % 2 else rows[j + 1][k]
		var p := (rows[j][k] as Vector3).lerp(b, 0.47 + 0.41 * cos(i * 1.73))
		p = p.lerp(rows[j + 1][k + 1], 0.43 + 0.39 * sin(i * 3.41))
		var scale := (0.052 + 0.101 * shoulder) * (1.3 + 0.63 * sin(i * 4.37))
		var tint := SILT.lerp(Spoil.FLAKE, 0.5 + 0.41 * cos(i * 1.38))
		var size := Vector3(1.46 * scale, minf(0.55 * scale, 0.106), 0.79 * scale)
		Runoff.chip(g, g.xf(p, phase), size, tint)
