class_name MoonFeatures
extends RefCounted
## Selene Breakers (biome "lunar", see Biome): a ship-breaking yard on the
## Moon. Built from WorldGen's generator `g` through Biome.build_pre /
## build_post, on the same grid, chunked meshes and collision as the rest.
##
## build_pre (claims grid cells):
##   craters       raised rims around a flat floor (trimesh, climbable), each
##                 breached on one or two sides so the floor is reachable
##   hulls         broken starship hulls you walk into (open ends + a breach)
##   domes         pressurised glass domes with airlock doors and hydroponics
##   launch_pads   pads with a blast deflector, a gantry tower, some a lander
##   mass_driver   an elevated launch rail on pylons
##   capital_ship  the Drydock's giant wrecked capital ship (Red Yard), in
##                 broken sections
## build_post (visual only): distant mountain ring, landers beside the
## extracts, a capsule cradle at crate lifts, regolith boulders, matte black
## rilles, lamp geometry.
## Hulls, domes and capital-ship sections are flare shelters (Biome.sheltered).
##
## Data (maps.json biome_cfg): craters {count, radius, names},
## hulls [{name, at, rot, length, width}], domes [{name, at, radius}],
## launch_pads [{name, at, rot, lander}], mass_driver {name, points},
## capital_ship {name, at, rot}.

const REGOLITH := Color(0.47, 0.47, 0.46)
const REGOLITH_DK := Color(0.34, 0.34, 0.34)
const HULL := [Color(0.62, 0.63, 0.65), Color(0.5, 0.52, 0.55), Color(0.72, 0.7, 0.66), Color(0.4, 0.42, 0.45)]
const SCORCH := Color(0.16, 0.15, 0.15)
const STEEL := Color(0.32, 0.33, 0.35)
const HAZARD := Color(0.88, 0.62, 0.12)
const LAMP := Color(0.8, 0.9, 1.0)
const LAMP_RED := Color(1.0, 0.32, 0.22)


# =================================================================== pre
static func build_pre(g, c: Dictionary) -> void:
	var b: Dictionary = g.info["biome"]
	b["lamp_geo"] = g.road_geo.get_script().new()
	b["glass_geo"] = g.road_geo.get_script().new()
	g.info["craters"] = []
	var cap: Dictionary = c.get("capital_ship", {})
	if not cap.is_empty():
		_capital_ship(g, MapDB.v3(cap.get("at", [0, -300])), deg_to_rad(float(cap.get("rot", 0.0))), String(cap.get("name", "Capital Wreck")))
	for h in c.get("hulls", []):
		_hull_piece(g, MapDB.v3(h["at"]), deg_to_rad(float(h.get("rot", 0.0))), float(h.get("length", 48.0)), float(h.get("width", 15.0)),
			float(h.get("height", 11.0)), String(h.get("name", "Hull")), true)
	for d in c.get("domes", []):
		_dome(g, MapDB.v3(d["at"]), float(d.get("radius", 13.0)), String(d.get("name", "Dome")))
	for lp in c.get("launch_pads", []):
		_launch_pad(g, MapDB.v3(lp["at"]), deg_to_rad(float(lp.get("rot", 0.0))), String(lp.get("name", "Pad")), bool(lp.get("lander", false)))
	var md: Dictionary = c.get("mass_driver", {})
	if not md.is_empty():
		_mass_driver(g, md)
	_craters(g, c.get("craters", {}))


# ---------------------------------------------------------------- craters
static func _craters(g, cc: Dictionary) -> void:
	var want := int(cc.get("count", 8))
	var rr: Array = cc.get("radius", [14, 30])
	var names: Array = cc.get("names", [])
	var half: float = g.half
	var tries := 0
	while (g.info["craters"] as Array).size() < want and tries < want * 40:
		tries += 1
		var r_in: float = g.rf(float(rr[0]), float(rr[1]))
		var w := clampf(r_in * 0.45, 10.0, 16.0)
		var r_out := r_in + w
		var at := Vector3(g.rf(-half + r_out + 20.0, half - r_out - 20.0), 0, g.rf(-half + r_out + 20.0, half - r_out - 20.0))
		if Vector2(at.x - g.spawn.x, at.z - g.spawn.z).length() < 90.0:
			continue
		if TerrainFeatures.in_void(g.info, at, r_out + 6.0) or g.in_keep(at, r_out + 4.0) or absf(at.z - float(g.wall_z)) < r_out + 12.0:
			continue
		if not TerrainFeatures._circle_free(g, at, r_out + 2.0):
			continue
		var i: int = (g.info["craters"] as Array).size()
		_crater(g, at, r_in, w, g.rf(2.4, 3.4), String(names[i]) if i < names.size() else "")


static func _crater(g, c: Vector3, r_in: float, w: float, h: float, nm: String) -> void:
	const NS := 36
	const NR := 6
	var breaches: Array = [g.rf(0, TAU)]
	if r_in > 20.0 or g.chance(0.4):
		breaches.append(fposmod(float(breaches[0]) + PI + g.rf(-0.6, 0.6), TAU))
	var bw := 0.42   # half-width of a breach (radians)
	var bf := func(a: float) -> float:
		var f := 1.0
		for ba in breaches:
			var d := absf(wrapf(a - float(ba), -PI, PI))
			f = minf(f, smoothstep(bw * 0.5, bw * 1.4, d))
		return f
	var wob := PackedFloat32Array()
	for j in NS:
		wob.append(g.rf(0.9, 1.1))
	var ring: Array = []
	for i in NR + 1:
		var t := float(i) / float(NR)
		var row: Array = []
		for j in NS:
			var a := TAU * float(j) / float(NS)
			var rad := (r_in + w * t) * lerpf(1.0, wob[j], 0.5)
			var y := h * pow(sin(PI * t), 0.9) * float(bf.call(a)) * wob[j]
			if i == 0 or i == NR:
				y = -0.03
			row.append(Vector3(c.x + cos(a) * rad, y, c.z + sin(a) * rad))
		ring.append(row)
	var faces := PackedVector3Array()
	g.fam = "sand"
	var gg = g.geo(c)
	for i in NR:
		for j in NS:
			var j2 := (j + 1) % NS
			var t := (float(i) + 0.5) / float(NR)
			var col: Color = REGOLITH.lightened(0.08).lerp(REGOLITH_DK, absf(t - 0.5) * 1.4)
			col = g.jit(col, 0.04)
			TerrainFeatures._hill_tri(gg, faces, ring[i][j], ring[i + 1][j], ring[i + 1][j2], col)
			TerrainFeatures._hill_tri(gg, faces, ring[i][j], ring[i + 1][j2], ring[i][j2], col)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	g.add_shape(g.chunk(c)["body"], shape, Transform3D())
	# darker floor with bright ejecta rays outside
	g.geo(c).cyl(g.xf(c + Vector3(0, 0.012, 0)), r_in, r_in, 0.02, REGOLITH_DK.darkened(0.15), 24)
	g.fam = "rock"
	for k in g.ri(5, 9):
		var a: float = g.rf(0, TAU)
		var d: float = r_in + w + g.rf(1.0, 8.0)
		var s: float = g.rf(0.5, 1.6)
		g.vbox(g.xf(c + Vector3(cos(a) * d, s * 0.3, sin(a) * d), g.rf(0, TAU), g.rf(-0.4, 0.4)), Vector3(s * 1.3, s, s), g.jit(REGOLITH_DK, 0.1))
	for k in 3:   # a boulder or two on the floor
		var a: float = g.rf(0, TAU)
		var d: float = g.rf(0.0, r_in * 0.6)
		var s: float = g.rf(1.0, 2.2)
		var bp := c + Vector3(cos(a) * d, s * 0.35, sin(a) * d)
		g.sbox(g.xf(bp, g.rf(0, TAU), g.rf(-0.3, 0.3)), Vector3(s * 1.4, s, s * 1.2), g.jit(REGOLITH_DK, 0.1))
		g.mark_circle(bp, s, WorldGen.SOLID)
		g.obstacle(bp, s * 0.8)
	# nav: the rim is solid except the breaches; the floor stays open
	var half: float = g.half
	var r_out := r_in + w
	for iz in range(g.ci(c.z - r_out), g.ci(c.z + r_out) + 1):
		for ix in range(g.ci(c.x - r_out), g.ci(c.x + r_out) + 1):
			var cx := -half + (float(ix) + 0.5) * WorldGen.CELL
			var cz := -half + (float(iz) + 0.5) * WorldGen.CELL
			var d := Vector2(cx - c.x, cz - c.z).length()
			if d < r_in + 1.0 or d > r_out:
				continue
			if float(bf.call(atan2(cz - c.z, cx - c.x))) < 0.35:
				continue
			g.grid[iz * g.nc + ix] = WorldGen.SOLID
	# keep each breach corridor clear: later hulls, domes and pads never wall a crater in
	for ba in breaches:
		var rr := r_in * 0.5
		while rr <= r_out + 16.0:
			g.mark_circle(c + Vector3(cos(float(ba)), 0, sin(float(ba))) * rr, 5.0, WorldGen.RESERVED, true)
			rr += 3.0
	(g.info["craters"] as Array).append({"pos": c, "r_in": r_in, "r_out": r_out, "height": h, "name": nm, "breaches": breaches})
	# the rolling ground (relief) keeps clear of the crater: it is built on y = 0
	if not g.info.has("relief_flat"):
		g.info["relief_flat"] = []
	(g.info["relief_flat"] as Array).append([c, r_out + 3.0])
	if nm != "":
		g.landmark(nm, c)


# ------------------------------------------------------------------ hulls
## A broken hull section, walkable inside. Local frame: x along the hull.
## Open at both ends, with a breach in the +z side. Returns true if placed.
static func _hull_piece(g, at: Vector3, rot: float, L: float, W: float, H: float, nm: String, sign_it: bool, search: float = 90.0) -> bool:
	var circles: Array = []
	var n := maxi(1, int(ceil(L / W)))
	for k in n:
		circles.append([Vector3(-L * 0.5 + (float(k) + 0.5) * L / float(n), 0, 0), W * 0.5 + 2.5])
	var p: Variant = Biome.find_footprint(g, at, rot, circles, search)
	if p == null:
		return false
	var c: Vector3 = p
	var bs := Basis(Vector3.UP, rot)
	var P := func(v: Vector3) -> Vector3: return c + bs * v
	var base_col: Color = HULL[absi(hash(nm)) % HULL.size()]
	var wall_h := H * 0.55
	var breach := 4.8
	# lower walls (collision), plated
	for sgn in [-1.0, 1.0]:
		var x := -L * 0.5
		var seg := 6.0
		while x < L * 0.5 - 0.01:
			var x1 := minf(x + seg, L * 0.5)
			var mx := (x + x1) * 0.5
			if sgn > 0.0 and absf(mx) < breach:
				x = x1
				continue
			var col: Color = g.jit(base_col if g.chance(0.8) else SCORCH, 0.06)
			g.fam = "paint" if g.chance(0.6) else "rust"
			g.sbox(Transform3D(bs, P.call(Vector3(mx, wall_h * 0.5, sgn * W * 0.5))), Vector3(x1 - x - 0.15, wall_h, 0.9), col)
			# upper hull plate leaning in (visual), some missing
			if g.chance(0.78):
				var lean := Transform3D(bs * Basis(Vector3(1, 0, 0), -sgn * 0.75), P.call(Vector3(mx, wall_h + H * 0.2, sgn * (W * 0.5 - H * 0.16))))
				g.vbox(lean, Vector3(x1 - x - 0.2, H * 0.5, 0.5), g.jit(base_col.darkened(0.08), 0.06))
			x = x1
	# ribs over the top every 5 m, a few broken
	g.fam = "steel"
	var rx := -L * 0.5 + 2.5
	while rx < L * 0.5:
		if g.chance(0.85):
			g.vbox(Transform3D(bs, P.call(Vector3(rx, H * 0.92, 0))), Vector3(0.6, 0.6, W * 0.55), STEEL)
			for sgn in [-1.0, 1.0]:
				g.vbox(Transform3D(bs * Basis(Vector3(1, 0, 0), -sgn * 0.75), P.call(Vector3(rx, wall_h + H * 0.2, sgn * (W * 0.5 - H * 0.2)))), Vector3(0.5, H * 0.55, 0.5), STEEL.darkened(0.1))
		rx += 5.0
	# deck plates and interior: consoles along the walls, a cold lamp
	g.fam = "steel"
	g.vbox(Transform3D(bs, P.call(Vector3(0, 0.04, 0))), Vector3(L - 1.0, 0.06, W - 2.0), Color(0.3, 0.31, 0.33))
	var lg = g.info["biome"]["lamp_geo"]
	var nk := int(L / 9.0)
	for k in nk:
		var kx := -L * 0.5 + 4.0 + float(k) * 9.0
		var sgn := -1.0 if k % 2 == 0 else 1.0
		if sgn > 0.0 and absf(kx) < breach + 1.5:
			continue
		g.fam = "paint"
		var cp: Vector3 = P.call(Vector3(kx, 0.7, sgn * (W * 0.5 - 1.6)))
		g.sbox(Transform3D(bs, cp), Vector3(2.2, 1.4, 1.2), Color(0.22, 0.24, 0.27))
		g.gbox(Transform3D(bs, cp + Vector3(0, 0.75, 0)), Vector3(1.6, 0.08, 0.8), Color(0.3, 0.9, 0.8) if k % 3 else LAMP_RED)
		g.mark_circle(cp, 1.4, WorldGen.SOLID)
	lg.box(Transform3D(bs, P.call(Vector3(0, H * 0.85, 0))), Vector3(2.0, 0.2, 0.5), LAMP)
	# jagged broken ends: torn plates sticking out
	g.fam = "rust"
	for ex in [-L * 0.5, L * 0.5]:
		for k in 3:
			var tz: float = g.rf(-W * 0.45, W * 0.45)
			g.vbox(Transform3D(bs * Basis(Vector3(0, 0, 1), g.rf(-0.6, 0.6)), P.call(Vector3(ex + signf(ex) * g.rf(0.0, 1.5), g.rf(0.8, wall_h), tz))), Vector3(g.rf(1.0, 3.0), g.rf(1.0, 2.5), 0.3), SCORCH.lightened(0.1))
	if sign_it:
		SignKit.on_board(g.root, Transform3D(bs, P.call(Vector3(-L * 0.25, wall_h * 0.6, -W * 0.5 - 0.5))) * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO), Vector2(minf(L * 0.35, 12.0), 1.4), 0.1, nm.to_upper(),
			{"name": "Sign_" + nm.replace(" ", "_"), "font_size": 64, "pixel": 0.01, "outline": 8})
	# nav: the walls are solid, the inside open
	for sgn in [-1.0, 1.0]:
		var x := -L * 0.5
		while x <= L * 0.5:
			if not (sgn > 0.0 and absf(x) < breach - 1.0):
				g.mark_circle(P.call(Vector3(x, 0, sgn * W * 0.5)), 1.4, WorldGen.SOLID)
			x += 2.0
		g.obstacle(P.call(Vector3(-L * 0.25, 0, sgn * W * 0.5)), 1.0)
		g.obstacle(P.call(Vector3(L * 0.25, 0, sgn * W * 0.5)), 1.0)
	var b: Dictionary = g.info["biome"]
	(b["shelters"] as Array).append({"pos": c, "rot": rot, "half": Vector2(L * 0.5, W * 0.5 - 0.5), "name": nm})
	(b["set_pieces"] as Array).append(nm)
	g.landmark(nm, c)
	return true


## The Drydock's capital ship: stern with engine bells, a midsection with a
## conning tower, a torn-off bow, each a walkable hull section.
static func _capital_ship(g, at: Vector3, rot: float, nm: String) -> void:
	var bs := Basis(Vector3.UP, rot)
	var parts := [["Stern", -66.0, 44.0], ["Midships", 0.0, 50.0], ["Bow", 64.0, 40.0]]
	for pt in parts:
		var pat: Vector3 = at + bs * Vector3(float(pt[1]), 0, 0)
		var pnm := "%s %s" % [nm, pt[0]]
		var ok := _hull_piece(g, pat, rot + g.rf(-0.08, 0.08), float(pt[2]), 26.0, 22.0, pnm, pt[0] == "Midships", 70.0)
		if not ok:
			continue
		var lm: Dictionary = (g.info["landmarks"] as Array)[-1]
		var cp: Vector3 = lm["pos"]
		match String(pt[0]):
			"Stern":   # engine bells off the back
				g.fam = "steel"
				for sz in [-7.0, 7.0]:
					var ep: Vector3 = cp + bs * Vector3(-float(pt[2]) * 0.5 - 4.0, 7.5, sz)
					g.geo(ep).cyl(Transform3D(bs * Basis(Vector3(0, 0, 1), PI * 0.5), ep), 6.0, 3.0, 8.0, Color(0.25, 0.24, 0.24), 14)
					g.glow_geo(Color(0.3, 0.6, 1.0)).cyl(Transform3D(bs * Basis(Vector3(0, 0, 1), PI * 0.5), ep + bs * Vector3(-3.9, 0, 0)), 4.6, 4.6, 0.1, Color(0.3, 0.6, 1.0), 14)
			"Midships":   # conning tower on top
				g.fam = "paint"
				g.vbox(Transform3D(bs, cp + Vector3(0, 26.0, 0)), Vector3(14, 8, 10), HULL[1])
				g.vbox(Transform3D(bs, cp + Vector3(0, 31.0, 0)), Vector3(8, 3, 6), HULL[3])
				g.gbox(Transform3D(bs, cp + Vector3(0, 33.0, 0)), Vector3(0.6, 0.6, 0.6), LAMP_RED)
				Biome.work_light(g, cp + Vector3(0, 18.0, 0), LAMP, 2.0, 36.0)
	g.landmark(nm, at)
	(g.info["biome"]["set_pieces"] as Array).append(nm)
	# drydock cradle towers on both sides of the wreck
	var lg = g.info["biome"]["lamp_geo"]
	for k in 4:
		for sgn in [-1.0, 1.0]:
			var tp: Vector3 = at + bs * Vector3(-75.0 + float(k) * 50.0, 0, sgn * 24.0)
			if not CaveFeatures._pillar_ok(g, tp):
				continue
			g.fam = "paint"
			g.sbox(g.xf(tp + Vector3(0, 13.0, 0), rot), Vector3(2.4, 26.0, 2.4), HAZARD.darkened(0.25))
			g.vbox(Transform3D(bs, tp + bs * Vector3(0, 25.0, -sgn * 6.0)), Vector3(1.4, 1.4, 12.0), HAZARD.darkened(0.3))
			lg.box(g.xf(tp + Vector3(0, 26.6, 0)), Vector3(0.8, 0.4, 0.8), LAMP_RED)
			g.mark_circle(tp, 2.2, WorldGen.SOLID)
			g.obstacle(tp, 1.6)


# ------------------------------------------------------------------ domes
static func _dome(g, at: Vector3, r: float, nm: String) -> void:
	var p: Variant = Biome.find_footprint(g, at, 0.0, [[Vector3.ZERO, r + 2.0]], 80.0)
	if p == null:
		return
	var c: Vector3 = p
	const SEG := 28
	var doors := [0, SEG / 2]
	var wall_h := 2.6
	g.fam = "concrete"
	for k in SEG:
		var a0 := TAU * float(k) / float(SEG)
		var a1 := TAU * float(k + 1) / float(SEG)
		var am := (a0 + a1) * 0.5
		var mp := c + Vector3(cos(am), 0, sin(am)) * r
		if k in doors or (k - 1) in doors:
			if k in doors:   # airlock frame at the middle of the two-segment gap
				a0 = a1
				var dp := c + Vector3(cos(a0), 0, sin(a0)) * r
				g.fam = "paint"
				for side in [-1.0, 1.0]:
					var fp: Vector3 = dp + Vector3(-sin(a0), 0, cos(a0)) * side * 3.0
					g.sbox(g.xf(fp + Vector3(0, 2.0, 0), -a0), Vector3(0.6, 4.0, 0.6), HAZARD)
				g.vbox(g.xf(dp + Vector3(0, 4.2, 0), -a0 + PI * 0.5), Vector3(6.6, 0.5, 0.7), HAZARD)
				(g.info["biome"]["lamp_geo"]).box(g.xf(dp + Vector3(0, 4.6, 0), -a0 + PI * 0.5), Vector3(1.0, 0.3, 0.4), Color(0.4, 1.0, 0.5))
				g.fam = "concrete"
			continue
		var seg_l := 2.0 * r * sin(PI / float(SEG)) + 0.2
		g.sbox(g.xf(mp + Vector3(0, wall_h * 0.5, 0), -am + PI * 0.5), Vector3(seg_l, wall_h, 0.8), g.jit(Color(0.62, 0.62, 0.6), 0.04))
		g.mark_circle(mp, 1.3, WorldGen.SOLID)
	# glass hemisphere and steel ribs (visual)
	var gl = g.info["biome"]["glass_geo"]
	const LAT := 7
	const LON := 28
	for i in LAT:
		var t0 := float(i) / float(LAT) * PI * 0.5
		var t1 := float(i + 1) / float(LAT) * PI * 0.5
		for j in LON:
			var p0 := TAU * float(j) / float(LON)
			var p1 := TAU * float(j + 1) / float(LON)
			var v := func(t: float, ph: float) -> Vector3: return c + Vector3(cos(ph) * cos(t) * r, wall_h + sin(t) * r * 0.8, sin(ph) * cos(t) * r)
			var a: Vector3 = v.call(t0, p0)
			var b2: Vector3 = v.call(t0, p1)
			var d: Vector3 = v.call(t1, p1)
			var e: Vector3 = v.call(t1, p0)
			var nrm := ((a + d) * 0.5 - (c + Vector3(0, wall_h, 0))).normalized()
			gl._tri(a, b2, d, nrm, Color(0.7, 0.85, 1.0))
			gl._tri(a, d, e, nrm, Color(0.7, 0.85, 1.0))
	g.fam = "steel"
	for j in 8:
		var ph := TAU * float(j) / 8.0
		for i in LAT:
			var t := (float(i) + 0.5) / float(LAT) * PI * 0.5
			var rp := c + Vector3(cos(ph) * cos(t) * r, wall_h + sin(t) * r * 0.8, sin(ph) * cos(t) * r)
			g.vbox(Transform3D(Basis(Vector3.UP, -ph) * Basis(Vector3(0, 0, 1), t), rp), Vector3(0.3, r * PI * 0.5 / float(LAT) + 0.2, 0.3), STEEL)
	# hydroponics: racks with green grow-light strips, a central column
	g.fam = "steel"
	for row in [-0.45, 0.0, 0.45]:
		for col in [-0.35, 0.35]:
			var rp: Vector3 = c + Vector3(float(col) * r, 0, float(row) * r)
			if absf(float(row)) < 0.01 and absf(float(col)) < 0.5:
				rp.x += signf(float(col)) * 1.5
			g.sbox(g.xf(rp + Vector3(0, 0.9, 0)), Vector3(4.0, 1.8, 1.0), Color(0.75, 0.76, 0.78))
			g.gbox(g.xf(rp + Vector3(0, 1.85, 0)), Vector3(3.6, 0.08, 0.7), Color(0.35, 1.0, 0.4))
			g.vbox(g.xf(rp + Vector3(0, 1.3, 0)), Vector3(3.8, 0.5, 0.9), Color(0.2, 0.45, 0.18))
			g.mark_circle(rp, 2.4, WorldGen.SOLID)
	g.vcyl(g.xf(c + Vector3(0, r * 0.45 + wall_h * 0.5, 0)), 0.5, 0.5, r * 0.9 + wall_h, STEEL, 8)
	Biome.work_light(g, c + Vector3(0, wall_h + r * 0.5, 0), Color(0.6, 1.0, 0.7), 1.6, r * 2.0)
	SignKit.on_board(g.root, g.xf(c + Vector3(r + 0.6, wall_h + 1.0, 0), PI * 0.5), Vector2(7.0, 1.2), 0.1, nm.to_upper(),
		{"name": "Sign_" + nm.replace(" ", "_"), "font_size": 56, "pixel": 0.01, "outline": 8})
	g.obstacle(c, 1.0)
	var b: Dictionary = g.info["biome"]
	(b["shelters"] as Array).append({"pos": c, "radius": r - 0.5, "name": nm})
	(b["set_pieces"] as Array).append(nm)
	g.landmark(nm, c)


# ----------------------------------------------------------- launch pads
static func _launch_pad(g, at: Vector3, rot: float, nm: String, lander: bool) -> void:
	var circles := [[Vector3.ZERO, 14.0], [Vector3(18, 0, 0), 4.0]]
	var p: Variant = Biome.find_footprint(g, at, rot, circles, 80.0)
	if p == null:
		return
	var c: Vector3 = p
	var bs := Basis(Vector3.UP, rot)
	var P := func(v: Vector3) -> Vector3: return c + bs * v
	# pad surface (flush, walkable) with hazard ring and scorch mark
	g.fam = "concrete"
	g.geo(c).cyl(g.xf(c + Vector3(0, 0.02, 0)), 13.0, 13.0, 0.03, Color(0.56, 0.56, 0.55), 28)
	g.fam = "paint"
	for k in 24:
		var a := TAU * float(k) / 24.0
		g.vbox(g.xf(c + Vector3(cos(a) * 12.2, 0.045, sin(a) * 12.2), -a), Vector3(0.6, 0.02, 2.4), HAZARD if k % 2 == 0 else Color(0.1, 0.1, 0.1))
	g.fam = "rock"
	g.geo(c).cyl(g.xf(c + Vector3(0, 0.05, 0)), 5.5, 5.5, 0.02, SCORCH, 18)
	# blast deflector: curved wall on the far side
	g.fam = "concrete"
	for k in 5:
		var a := -0.9 + float(k) * 0.45
		var dp: Vector3 = P.call(Vector3(-cos(a) * 15.5, 0, sin(a) * 15.5))
		g.sbox(Transform3D(bs * Basis(Vector3.UP, a), dp + Vector3(0, 2.5, 0)), Vector3(1.2, 5.0, 7.2), g.jit(Color(0.5, 0.5, 0.5), 0.05))
		g.mark_circle(dp, 3.0, WorldGen.SOLID)
		g.obstacle(dp, 2.5)
	# gantry tower with an arm over the pad
	var tp: Vector3 = P.call(Vector3(18, 0, 0))
	g.fam = "paint"
	g.col_box(Transform3D(bs, tp + Vector3(0, 16.0, 0)), Vector3(4.0, 32.0, 4.0))
	for sx in [-1.8, 1.8]:
		for sz in [-1.8, 1.8]:
			g.vbox(Transform3D(bs, tp + bs * Vector3(sx, 16.0, sz)), Vector3(0.4, 32.0, 0.4), Color(0.7, 0.3, 0.15))
	for k in 10:
		g.vbox(Transform3D(bs * Basis(Vector3(1, 0, 0), 0.7 if k % 2 else -0.7), tp + Vector3(0, 1.6 + float(k) * 3.2, 0) + bs * Vector3(1.8, 0, 0)), Vector3(0.2, 4.6, 0.2), Color(0.62, 0.28, 0.14))
		g.vbox(Transform3D(bs * Basis(Vector3(1, 0, 0), 0.7 if k % 2 else -0.7), tp + Vector3(0, 1.6 + float(k) * 3.2, 0) + bs * Vector3(-1.8, 0, 0)), Vector3(0.2, 4.6, 0.2), Color(0.62, 0.28, 0.14))
	g.vbox(Transform3D(bs, P.call(Vector3(11, 24.0, 0))), Vector3(12.0, 1.0, 1.2), Color(0.7, 0.3, 0.15))
	(g.info["biome"]["lamp_geo"]).box(g.xf(tp + Vector3(0, 32.4, 0)), Vector3(0.7, 0.5, 0.7), LAMP_RED)
	g.mark_circle(tp, 3.4, WorldGen.SOLID)
	g.obstacle(tp, 2.8)
	Biome.work_light(g, tp + Vector3(0, 12.0, 0), LAMP, 1.6, 30.0)
	if lander:
		_lander(g, P.call(Vector3(3.0, 0, 4.0)), rot + 0.6, true)
	SignKit.on_board(g.root, Transform3D(bs, P.call(Vector3(18, 6.0, -2.3))) * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO), Vector2(5.0, 1.0), 0.1, nm.to_upper(),
		{"name": "Sign_" + nm.replace(" ", "_"), "font_size": 56, "pixel": 0.01, "outline": 8})
	(g.info["biome"]["set_pieces"] as Array).append(nm)
	g.landmark(nm, c)


## A small four-legged lander. collide: body has collision and claims cells.
static func _lander(g, p: Vector3, rot: float, collide: bool) -> void:
	var bs := Basis(Vector3.UP, rot)
	g.fam = "paint"
	var body := Color(0.82, 0.8, 0.74)
	g.geo(p).cyl(g.xf(p + Vector3(0, 4.2, 0), rot), 2.6, 2.2, 3.4, body, 8)
	g.geo(p).cyl(g.xf(p + Vector3(0, 6.6, 0), rot), 2.0, 1.0, 1.4, Color(0.7, 0.68, 0.62), 8)
	g.fam = "steel"
	g.geo(p).cyl(g.xf(p + Vector3(0, 1.9, 0)), 0.6, 1.4, 1.4, Color(0.22, 0.22, 0.23), 10)   # engine bell
	for k in 4:
		var a := PI * 0.25 + PI * 0.5 * float(k)
		var foot: Vector3 = p + bs * Vector3(cos(a) * 4.2, 0.15, sin(a) * 4.2)
		var hip: Vector3 = p + bs * Vector3(cos(a) * 2.2, 3.4, sin(a) * 2.2)
		var mid := (foot + hip) * 0.5
		var d := hip - foot
		var ax := d.normalized().cross(Vector3.UP).normalized()
		g.vbox(Transform3D(Basis(ax, -d.angle_to(Vector3.UP)), mid), Vector3(0.25, d.length(), 0.25), STEEL)
		g.vbox(g.xf(foot), Vector3(1.0, 0.2, 1.0), STEEL)
	g.fam = "paint"
	g.vbox(Transform3D(bs, p + bs * Vector3(2.55, 4.6, 0)), Vector3(0.1, 1.6, 1.2), HAZARD)
	g.gbox(g.xf(p + Vector3(0, 7.5, 0)), Vector3(0.3, 0.3, 0.3), LAMP_RED)
	if collide:
		g.col_cyl(g.xf(p + Vector3(0, 3.6, 0)), 2.6, 7.2)
		g.mark_circle(p, 3.2, WorldGen.SOLID)
		g.obstacle(p, 2.6)


# ----------------------------------------------------------- mass driver
static func _mass_driver(g, md: Dictionary) -> void:
	var pts := TerrainFeatures._sample_path(md.get("points", []), false, 22.0)
	if pts.size() < 2:
		return
	var rail_y := 10.0
	var pylons := 0
	for i in pts.size():
		var p: Vector3 = pts[i]
		if TerrainFeatures.in_void(g.info, p, 2.0):
			continue
		if not CaveFeatures._pillar_ok(g, p):
			continue
		g.fam = "concrete"
		g.sbox(g.xf(p + Vector3(0, rail_y * 0.5, 0)), Vector3(1.6, rail_y, 1.6), Color(0.55, 0.55, 0.54))
		g.vbox(g.xf(p + Vector3(0, rail_y - 0.4, 0)), Vector3(3.6, 0.8, 2.0), Color(0.48, 0.48, 0.48))
		g.mark_circle(p, 2.0, WorldGen.SOLID)
		g.obstacle(p, 1.2)
		pylons += 1
	# the rail and its coils run the whole length (visual, overhead)
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var d := b - a
		var L := d.length()
		var ang := atan2(-d.z, d.x)
		var m := (a + b) * 0.5
		g.fam = "steel"
		g.vbox(g.xf(m + Vector3(0, rail_y + 0.4, 0), ang), Vector3(L + 0.2, 0.5, 1.6), Color(0.3, 0.31, 0.33))
		for s in [-0.6, 0.6]:
			g.vbox(g.xf(m + Vector3(0, rail_y + 0.8, 0) + Vector3(-d.z, 0, d.x).normalized() * s, ang), Vector3(L + 0.2, 0.3, 0.2), Color(0.62, 0.63, 0.66))
		for k in int(L / 8.0):
			var cp := a.lerp(b, (float(k) + 0.5) / float(int(L / 8.0)))
			g.glow_geo(Color(0.3, 0.8, 1.0)).cyl(Transform3D(Basis(Vector3.UP, ang) * Basis(Vector3(0, 0, 1), PI * 0.5), cp + Vector3(0, rail_y + 0.9, 0)), 1.3, 1.3, 0.25, Color(0.3, 0.8, 1.0), 10)
	var nm := String(md.get("name", "Mass Driver"))
	g.landmark(nm, pts[pts.size() / 2])
	(g.info["biome"]["set_pieces"] as Array).append(nm)
	g.info["biome"]["mass_driver_pylons"] = pylons


# ================================================================== post
static func build_post(g, c: Dictionary) -> void:
	var b: Dictionary = g.info["biome"]
	_horizon(g)
	_extract_decor(g)
	_boulders(g, int(c.get("boulders", 260)))
	CaveFeatures._chasms(g, ["rille"], REGOLITH_DK, Color(0.25, 0.4, 0.7))
	var lg = b.get("lamp_geo")
	if lg != null:
		var mi: MeshInstance3D = lg.commit(g.root, Biome.lamp_mat(g, LAMP), "MoonLamps")
		if mi:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.erase("lamp_geo")
	var gl = b.get("glass_geo")
	if gl != null:
		var gm := StandardMaterial3D.new()
		gm.vertex_color_use_as_albedo = true
		gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gm.albedo_color = Color(1, 1, 1, 0.16)
		gm.roughness = 0.05
		gm.metallic_specular = 1.0
		gm.cull_mode = BaseMaterial3D.CULL_DISABLED
		var mi: MeshInstance3D = gl.commit(g.root, gm, "DomeGlass")
		if mi:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.erase("glass_geo")


## A ring of distant grey mountains (crater walls) past the map edge. One
## mesh, no collision, never faded by DrawDistance.
static func _horizon(g) -> void:
	var gg = g.road_geo.get_script().new()
	gg.use("rock")
	var half: float = g.half
	for k in 64:
		var a: float = TAU * float(k) / 64.0 + g.drng.randf_range(-0.04, 0.04)
		var d: float = half * 1.42 + g.drng.randf_range(60.0, 180.0)
		var p := Vector3(cos(a) * d, 0, sin(a) * d)
		var h: float = g.drng.randf_range(35.0, 95.0)
		var r: float = g.drng.randf_range(45.0, 90.0)
		gg.cyl(g.xf(p + Vector3(0, h * 0.5 - 4.0, 0), g.drng.randf_range(0, TAU)), r, r * g.drng.randf_range(0.08, 0.3), h, g.jit(REGOLITH, 0.08), 9)
	var mi: MeshInstance3D = gg.commit(g.root, SurfaceMats.family("rock", false), "LunarHorizon")
	if mi:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_meta("draw_lod", false)
		mi.set_meta("no_auto_surface", true)


## A lander parked beside each extract pad (Red Yard landers glow red) and
## a mass-driver capsule cradle at crate lifts. Visual only.
static func _extract_decor(g) -> void:
	for e in g.cfg.get("extracts", []):
		var p := MapDB.v3(e["pos"])
		var red: bool = String(e.get("zone", "outer")) == "red"
		var off := Vector3(8.5, 0, -2.0)
		if String(e.get("kind", "")) == "crate":
			g.fam = "steel"
			g.vbox(g.xf(p + off + Vector3(0, 0.8, 0)), Vector3(7.0, 1.6, 3.0), STEEL)
			g.geo(p).cyl(Transform3D(Basis(Vector3(0, 0, 1), PI * 0.5), p + off + Vector3(0, 2.8, 0)), 1.3, 1.3, 6.0, Color(0.85, 0.84, 0.8), 12)
			g.glow_geo(Color(0.3, 0.8, 1.0)).cyl(Transform3D(Basis(Vector3(0, 0, 1), PI * 0.5), p + off + Vector3(0, 2.8, 0)), 1.35, 1.35, 0.3, Color(0.3, 0.8, 1.0), 12)
			continue
		_lander(g, p + off, g.drng.randf_range(0, TAU), false)
		if red:
			g.gbox(g.xf(p + off + Vector3(0, 8.2, 0)), Vector3(0.5, 0.5, 0.5), LAMP_RED)
		SignKit.on_board(g.root, g.xf(p + off + Vector3(0, 4.4, 2.7)), Vector2(5.0, 0.9), 0.1, String(e.get("name", "Lander")).to_upper(),
			{"name": "Sign_" + String(e.get("id", "lander")), "font_size": 52, "pixel": 0.01, "outline": 8, "back": true})


## Loose regolith boulders on open ground (visual only, small).
static func _boulders(g, n: int) -> void:
	var half: float = g.half
	g.fam = "rock"
	for k in n:
		var p := Vector3(g.drng.randf_range(-half, half), 0, g.drng.randf_range(-half, half))
		if g.cell(p.x, p.z) != WorldGen.FREE or TerrainFeatures.in_void(g.info, p, 1.0):
			continue
		var s: float = g.drng.randf_range(0.2, 0.7)
		g.vbox(g.xf(p + Vector3(0, s * 0.3, 0), g.drng.randf_range(0, TAU), g.drng.randf_range(-0.4, 0.4)), Vector3(s * 1.4, s, s * 1.1), g.jit(REGOLITH_DK, 0.12))
