class_name TerrainFeatures
extends RefCounted
## Freeform terrain for deployment maps (data: maps.json "terrain" block).
##
## WorldGen's generator calls these with itself as `g` (a WorldGen._Gen), so
## every feature goes through the same occupancy grid, chunked meshes and
## chunked collision as the rest of the map:
##   - outline:    the playable area is the map square pulled in by a noisy
##                 amount per edge; cliffs (or slag walls) fill the rest.
##   - water:      rivers / slag canals that block movement except at bridges.
##                 The barrier is on Robot.WATER_LAYER (robot bodies only):
##                 shots and sight lines cross the water.
##                 Bridges go where roads cross, plus extra ones if needed.
##   - hills:      climbable mounds with trimesh collision.
##   - set pieces: big landmarks (fallen titan, slag falls, cooling towers).
##
## Other systems use the static queries at the bottom (is_walkable,
## in_void, crosses_water) with the world_info dictionary.

const Spoil := preload("res://scripts/deploy/rustfield_spoil.gd")
const Crossings := preload("res://scripts/deploy/rustfield_crossings.gd")
const Wreck := preload("res://scripts/deploy/rustfield_salvage.gd")
const Channel := preload("res://scripts/deploy/rustfield_channel.gd")
const EDGE_STEP := 4.0
const NORTH := 0   # z = -half, runs along x
const SOUTH := 1   # z = +half, runs along x
const WEST := 2    # x = -half, runs along z
const EAST := 3    # x = +half, runs along z

const STYLE := {
	"cliff": {"rock": Color(0.43, 0.36, 0.29), "rock2": Color(0.34, 0.29, 0.24), "top": Color(0.42, 0.4, 0.26),
		"h": [9.0, 17.0], "terrace": 0.0},
	"slag": {"rock": Color(0.17, 0.16, 0.16), "rock2": Color(0.25, 0.22, 0.2), "top": Color(0.12, 0.11, 0.11),
		"h": [8.0, 14.0], "terrace": 6.0, "seam": Color(1.0, 0.42, 0.08)},
	# Static Docks (C65): poured sea wall, stepped, with blue storm-lamp seams.
	"seawall": {"rock": Color(0.4, 0.41, 0.42), "rock2": Color(0.3, 0.32, 0.34), "top": Color(0.48, 0.47, 0.42),
		"h": [6.0, 11.0], "terrace": 4.0, "seam": Color(0.45, 0.8, 1.0)},
	# biomes (scripts/deploy/biome.gd): cavern walls up to the roof with ore seams; lunar crater walls.
	"cavern": {"rock": Color(0.25, 0.22, 0.2), "rock2": Color(0.19, 0.17, 0.16), "top": Color(0.21, 0.19, 0.17),
		"h": [30.0, 38.0], "terrace": 0.0, "seam": Color(0.3, 0.9, 1.0)},
	"lunar": {"rock": Color(0.46, 0.46, 0.47), "rock2": Color(0.37, 0.37, 0.38), "top": Color(0.55, 0.55, 0.54),
		"h": [9.0, 17.0], "terrace": 0.0},
}
const WATER_STYLE := {
	"river": {"surface": Color(0.16, 0.27, 0.3), "bank": Color(0.3, 0.27, 0.22), "bank2": Color(0.4, 0.37, 0.31),
		"glow": false, "bank_h": 0.45},
	"slag": {"surface": Color(0.55, 0.16, 0.04), "bank": Color(0.48, 0.47, 0.45), "bank2": Color(0.86, 0.68, 0.12),
		"glow": true, "bank_h": 1.1},
	# Static Docks (C65): dark harbour water between concrete quays with a yellow edge line.
	"harbour": {"surface": Color(0.08, 0.17, 0.21), "bank": Color(0.44, 0.44, 0.42), "bank2": Color(0.78, 0.62, 0.14),
		"glow": false, "bank_h": 0.9},
	# biomes: an underground rift, a flooded gallery, a lunar rille (CaveFeatures overlays the drops in black)
	"chasm": {"surface": Color(0.01, 0.01, 0.012), "bank": Color(0.22, 0.2, 0.18), "bank2": Color(0.3, 0.27, 0.24),
		"glow": false, "bank_h": 0.6},
	"flood": {"surface": Color(0.1, 0.17, 0.15), "bank": Color(0.27, 0.24, 0.21), "bank2": Color(0.35, 0.31, 0.26),
		"glow": false, "bank_h": 0.5},
	"rille": {"surface": Color(0.02, 0.02, 0.025), "bank": Color(0.4, 0.4, 0.41), "bank2": Color(0.5, 0.5, 0.5),
		"glow": false, "bank_h": 0.8},
}
const HILL_STYLE := {
	"earth": {"base": Color(0.4, 0.34, 0.24), "top": Color(0.46, 0.44, 0.28), "rock": Color(0.38, 0.35, 0.31)},
	"slag": {"base": Color(0.2, 0.18, 0.17), "top": Color(0.1, 0.09, 0.09), "rock": Color(0.28, 0.25, 0.23)},
	"coal": {"base": Color(0.17, 0.18, 0.2), "top": Color(0.11, 0.11, 0.12), "rock": Color(0.32, 0.32, 0.33)},  # Static Docks coal / ballast heaps
	"rubble": {"base": Color(0.27, 0.24, 0.21), "top": Color(0.2, 0.18, 0.16), "rock": Color(0.33, 0.3, 0.27)},  # biomes: Underworks spoil heaps
	"regolith": {"base": Color(0.45, 0.45, 0.45), "top": Color(0.55, 0.55, 0.54), "rock": Color(0.38, 0.38, 0.39)},  # biomes: lunar mounds
}


# =====================================================================
# Outline
# =====================================================================
static func build_outline(g, t: Dictionary) -> void:
	g.fam = "rock"
	var o: Dictionary = t.get("outline", {})
	if o.is_empty():
		return
	var half: float = g.half
	var style_id := String(o.get("style", "cliff"))
	var st: Dictionary = STYLE.get(style_id, STYLE["cliff"])
	var max_in := float(o.get("max_inset", 36.0))
	var min_in := float(o.get("min_inset", 4.0))
	var freq := float(o.get("frequency", 0.011))
	var noise := FastNoiseLite.new()
	noise.seed = g.rng.randi()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = freq
	noise.fractal_octaves = 2

	var protect: Array = []       # Vector3 points the cliffs must stay clear of
	protect.append(g.spawn)
	for e in g.cfg.get("extracts", []):
		protect.append(MapDB.v3(e["pos"]))
	for k in g.keep:
		protect.append(k["pos"])
	for gp in g.gates:
		protect.append(gp)
	var red: Dictionary = (g.cfg.get("zones", {}) as Dictionary).get("red", {})
	for c in red.get("crate_spawns", []):
		protect.append(Vector3(float(c[0]), 0, float(c[1])))

	var n := int(ceil(half * 2.0 / EDGE_STEP)) + 1
	var edges: Array = []
	for e in 4:
		var arr := PackedFloat32Array()
		arr.resize(n)
		for i in n:
			var s := -half + float(i) * EDGE_STEP
			var v := noise.get_noise_2d(s, float(e) * 1000.0) * 0.5 + 0.5
			var inset := lerpf(min_in, max_in, clampf(v * 1.15 - 0.05, 0.0, 1.0))
			if float(st.get("terrace", 0.0)) > 0.0:
				inset = snappedf(inset, float(st["terrace"]))
			for q in protect:
				var qp: Vector3 = q
				var qs: float = qp.x if e < 2 else qp.z
				var qd := _edge_dist(e, qp, half)
				var allowed := qd - 18.0 + maxf(0.0, absf(s - qs) - 14.0)
				inset = minf(inset, maxf(allowed, 0.0))
			arr[i] = inset
		edges.append(arr)
	var outline := {"half": half, "step": EDGE_STEP, "edges": edges, "style": style_id}
	g.info["outline"] = outline

	var rustfield: bool = g.map_id == "rustfield"
	# Rock: one collision box per sample spans the void out to beyond the
	# square edge; extra visual chunks rough up the cliff face.
	for e in 4:
		var arr: PackedFloat32Array = edges[e]
		var inward := _edge_point(e, 0, 1, half) - _edge_point(e, 0, 0, half)
		for i in n:
			var inset: float = arr[i]
			if inset < 0.6:
				continue
			var s := -half + float(i) * EDGE_STEP
			var depth := inset + 8.0
			var h: float = g.rf(float(st["h"][0]), float(st["h"][1]))
			if float(st.get("terrace", 0.0)) > 0.0:
				h = snappedf(h, 3.0)
			var crest := h
			# three slabs that climb away from the play area, so the massif
			# reads as rising ground rather than one flat wall
			for k in 3:
				var sd := depth / 3.0
				var mid_d := inset - sd * (float(k) + 0.5)   # distance from the edge line, + is inward
				var sh: float = h * (1.0 + 0.32 * float(k)) + g.rf(-1.5, 1.5)
				if float(st.get("terrace", 0.0)) > 0.0:
					sh = snappedf(sh, 3.0)
				var c := _edge_point(e, s + g.rf(-0.6, 0.6), mid_d, half)
				var size := Vector3(EDGE_STEP * 1.25, sh, sd + 0.4) if e < 2 else Vector3(sd + 0.4, sh, EDGE_STEP * 1.25)
				var tform: Transform3D = g.xf(c + Vector3(0, sh * 0.5 - 0.5, 0))
				var col: Color = g.jit(st["rock"] if k != 1 else st["rock2"], 0.08)
				if rustfield:
					g.col_box(tform, size)
					Spoil.cliff(g, c, inward, size, col, k)
					if k == 0:
						crest = sh - 0.5
				else:
					g.sbox(tform, size, col)
			# void marking (cells beyond the face)
			var vc := _edge_point(e, s, inset * 0.5 - 2.0, half)
			var hx := EDGE_STEP * 0.5 + 0.5 if e < 2 else inset * 0.5 + 2.0
			var hz := inset * 0.5 + 2.0 if e < 2 else EDGE_STEP * 0.5 + 0.5
			g.mark_rect(vc.x, vc.z, hx, hz, WorldGen.SOLID)
			# rough face chunks just inside the void
			for k in 2:
				var fp := _edge_point(e, s + g.rf(-1.6, 1.6), inset - g.rf(0.6, 2.2), half)
				var fh: float = h * g.rf(0.35, 0.85)
				var ft: Transform3D = g.xf(fp + Vector3(0, fh * 0.5 - 0.3, 0), g.rf(0, TAU), g.rf(-0.25, 0.25), g.rf(-0.25, 0.25))
				var fs := Vector3(g.rf(2.5, 5.0), fh, g.rf(2.0, 4.0))
				var fc: Color = g.jit(st["rock2"], 0.1)
				if rustfield:
					Spoil.shale(g, ft, fs * Vector3(1.24, 1.09, 1.18), fc)
				else:
					g.vbox(ft, fs, fc)
			if rustfield and (i % 4 == 0 or (h > 13.0 and i % 3 == 0)):
				var toe := _edge_point(e, s, inset, half)
				Spoil.talus(g, toe, inward, h / 14.0)
				if e == NORTH or e == EAST:
					Spoil.ledges(g, toe, inward, h, st["rock"])
			# crest
			var tp := _edge_point(e, s, inset - g.rf(2.0, 5.0), half)
			var cap: Transform3D = g.xf(tp + Vector3(0, h - 0.2, 0), g.rf(0, TAU), g.rf(-0.15, 0.15))
			var cap_size := Vector3(g.rf(3, 6), g.rf(0.8, 2.0), g.rf(3, 6))
			var cap_color: Color = g.jit(st["top"], 0.1)
			if rustfield:
				cap.origin.y = crest - 0.42
				Spoil.shale(g, cap, cap_size * Vector3(1.22, 2.2, 1.09), cap_color.lerp(Spoil.OXIDE, 0.35))
			else:
				g.vbox(cap, cap_size, cap_color)
			if st.has("seam") and g.chance(0.12):
				var sp := _edge_point(e, s, inset - 0.2, half)
				var sh: float = h * g.rf(0.3, 0.7)
				g.gbox(g.xf(sp + Vector3(0, sh * 0.5, 0), (0.0 if e < 2 else PI * 0.5) + g.rf(-0.3, 0.3)), Vector3(0.35, sh, 0.25), st["seam"])
			# far backdrop: a taller ridge line so the horizon isn't flat
			if g.chance(0.35):
				var bp := _edge_point(e, s, -g.rf(2.0, 10.0), half)
				var bh: float = h + g.rf(4.0, 12.0)
				var bt: Transform3D = g.xf(bp + Vector3(0, bh * 0.5, 0), g.rf(0, TAU))
				var bs := Vector3(g.rf(8, 16), bh, g.rf(8, 16))
				var bc: Color = g.jit(st["rock2"], 0.1)
				if rustfield:
					Spoil.shale(g, bt, bs * Vector3(1.38, 1.46, 1.34), bc)
				else:
					g.vbox(bt, bs, bc)


static func _edge_dist(e: int, p: Vector3, half: float) -> float:
	match e:
		NORTH: return p.z + half
		SOUTH: return half - p.z
		WEST: return p.x + half
		_: return half - p.x


## A point at along-edge coordinate s, `d` metres in from edge e.
static func _edge_point(e: int, s: float, d: float, half: float) -> Vector3:
	match e:
		NORTH: return Vector3(s, 0, -half + d)
		SOUTH: return Vector3(s, 0, half - d)
		WEST: return Vector3(-half + d, 0, s)
		_: return Vector3(half - d, 0, s)


static func _inset(outline: Dictionary, e: int, s: float) -> float:
	var arr: PackedFloat32Array = (outline["edges"] as Array)[e]
	var f := (s + float(outline["half"])) / float(outline["step"])
	var i := clampi(int(floor(f)), 0, arr.size() - 1)
	var j := mini(i + 1, arr.size() - 1)
	return lerpf(arr[i], arr[j], clampf(f - float(i), 0.0, 1.0))


# =====================================================================
# Water + bridges (run after roads so bridges sit where roads cross)
# =====================================================================
static func build_water(g, t: Dictionary) -> void:
	var list: Array = t.get("water", [])
	if list.is_empty():
		return
	g.info["water"] = []
	g.info["bridges"] = []
	# The barrier that keeps robots out of the water lives on its own body
	# and physics layer (Robot.WATER_LAYER): robot bodies collide with it,
	# but weapon / sight rays (mask 1, Robot.RAY_MASK) fly over the water.
	var barrier := StaticBody3D.new()
	barrier.name = "WaterBarrier"
	barrier.collision_layer = Robot.WATER_LAYER
	barrier.collision_mask = 0
	g.root.add_child(barrier)
	var water_geo = g.road_geo.get_script().new()
	var channel_geo = g.road_geo.get_script().new()
	var slag_geo = g.road_geo.get_script().new()
	var any_plain := false
	var any_slag := false
	for wi in list.size():
		var w: Dictionary = list[wi]
		var style := String(w.get("style", "river"))
		var ws: Dictionary = WATER_STYLE.get(style, WATER_STYLE["river"])
		var width := float(w.get("width", 12.0))
		var pts := _sample_path(w.get("points", []), bool(w.get("smooth", true)), 5.0)
		if pts.size() < 2:
			continue
		# arc length per sample
		var arc := PackedFloat32Array([0.0])
		for i in range(1, pts.size()):
			arc.append(arc[i - 1] + (pts[i] as Vector3).distance_to(pts[i - 1]))
		# --- bridges: road crossings, merged, then topped up to bridges_min
		var cross: Array = []   # arc params
		for rd in g.info["roads"]:
			var a2 := Vector2((rd["from"] as Vector3).x, (rd["from"] as Vector3).z)
			var b2 := Vector2((rd["to"] as Vector3).x, (rd["to"] as Vector3).z)
			for i in pts.size() - 1:
				var p2 := Vector2((pts[i] as Vector3).x, (pts[i] as Vector3).z)
				var q2 := Vector2((pts[i + 1] as Vector3).x, (pts[i + 1] as Vector3).z)
				var hit: Variant = Geometry2D.segment_intersects_segment(a2, b2, p2, q2)
				if hit == null:
					continue
				var hp: Vector2 = hit
				var par: float = arc[i] + p2.distance_to(hp)
				if in_void(g.info, Vector3(hp.x, 0, hp.y), 6.0):
					continue
				cross.append(par)
		cross.sort()
		var bridges: Array = []
		for par in cross:
			if bridges.is_empty() or par - float(bridges[-1]) > float(w.get("bridge_width", 11.0)):
				bridges.append(par)
		var want := int(w.get("bridges_min", 2))
		var max_gap := float(w.get("max_gap", 150.0))
		var guard := 0
		while guard < 20:
			guard += 1
			# biggest walkable gap along the river
			var marks: Array = [_first_walkable(g, pts, arc, true)] + bridges + [_first_walkable(g, pts, arc, false)]
			marks.sort()
			var best := 0.0
			var at := -1.0
			for k in marks.size() - 1:
				var gap: float = float(marks[k + 1]) - float(marks[k])
				if gap > best:
					best = gap
					at = (float(marks[k]) + float(marks[k + 1])) * 0.5
			if at < 0.0 or best < 50.0 or (bridges.size() >= want and best <= max_gap):
				break
			bridges.append(at)
			bridges.sort()
		var bw := float(w.get("bridge_width", 11.0))
		var names: Array = w.get("bridge_names", [])
		var binfo: Array = []
		for bi in bridges.size():
			var par: float = bridges[bi]
			var pose := _pose_at(pts, arc, par)
			binfo.append({"par": par, "pos": pose[0], "tangent": pose[1]})
		# --- water body pieces
		var bank_off := width * 0.5 + 0.7
		var river: bool = g.map_id == "rustfield" and style == "river"
		for i in pts.size() - 1:
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			var m := (a + b) * 0.5
			var d := b - a
			var L := d.length()
			if L < 0.05:
				continue
			var dir := d / L
			var perp := Vector3(-dir.z, 0, dir.x)
			var ang := atan2(-dir.z, dir.x)
			# collision: always (it runs on under the cliffs so there is no
			# gap at the face), cut back to the inner faces of bridge rails
			var spans: Array = [Vector2(arc[i] - 0.2, arc[i + 1] + 0.2)]
			for bb in binfo:
				var g0: float = float(bb["par"]) - bw * 0.5
				var g1: float = float(bb["par"]) + bw * 0.5
				var nxt: Array = []
				for sp2 in spans:
					var v: Vector2 = sp2
					if g1 <= v.x or g0 >= v.y:
						nxt.append(v)
						continue
					if g0 > v.x:
						nxt.append(Vector2(v.x, g0))
					if g1 < v.y:
						nxt.append(Vector2(g1, v.y))
				spans = nxt
			for sp2 in spans:
				var v: Vector2 = sp2
				var span_l := v.y - v.x
				if span_l < 0.05:
					continue
				var cm := a + dir * ((v.x + v.y) * 0.5 - arc[i])
				g.add_shape(barrier, g.box_shape(Vector3(span_l, 4.0, width + 2.8)), g.xf(cm + Vector3(0, 2.0, 0), ang))
			var steps := maxi(1, int(L / 2.0))
			for k in steps + 1:
				var sp := a.lerp(b, float(k) / float(steps))
				g.mark_circle(sp, width * 0.5 + 1.6, WorldGen.SOLID)
			if in_void(g.info, m, -3.0):
				continue   # deep under the cliffs: no visuals needed
			# surface
			if ws["glow"]:
				slag_geo.box(g.xf(m + Vector3(0, 0.035, 0), ang), Vector3(L + 1.2, 0.05, width), g.jit(ws["surface"], 0.1))
				any_slag = true
				# cooling crust drifting on the slag
				if g.chance(0.7):
					var cp: Vector3 = m + perp * g.rf(-width * 0.3, width * 0.3) + dir * g.rf(-L * 0.4, L * 0.4)
					g.fam = "rock"
					g.vbox(g.xf(cp + Vector3(0, 0.07, 0), g.rf(0, TAU)), Vector3(g.rf(1.0, 3.2), 0.06, g.rf(0.8, 2.2)), Color(0.12, 0.08, 0.06))
			elif river:
				# Retain the original tint draw to preserve the layout RNG.
				Channel.reach(channel_geo, pts, i, width, g.jit(ws["surface"], 0.04))
			else:
				water_geo.box(g.xf(m + Vector3(0, 0.035, 0), ang), Vector3(L + 1.2, 0.05, width), g.jit(ws["surface"], 0.04))
				any_plain = true
			# banks
			g.fam = "concrete" if style == "slag" else "rock"
			for sgn in [-1.0, 1.0]:
				var bp: Vector3 = m + perp * sgn * bank_off
				var bh: float = ws["bank_h"]
				var bank_angle: float = ang + (0.0 if style == "slag" else g.rf(-0.08, 0.08))
				var stone: Color = g.jit(ws["bank"], 0.06)
				if river:
					Crossings.bank(g, bp, dir, perp * sgn, L, binfo, width, bw, stone)
				else:
					g.vbox(g.xf(bp + Vector3(0, bh * 0.5 - 0.05, 0), bank_angle), Vector3(L + 0.9, bh, 1.4), stone)
				if style == "slag":
					g.vbox(g.xf(bp + Vector3(0, bh + 0.02, 0), ang), Vector3(L + 0.9, 0.06, 1.42), ws["bank2"] if i % 2 == 0 else Color(0.08, 0.08, 0.08))
				elif g.chance(0.3):
					var rp: Vector3 = bp + perp * sgn * g.rf(0.4, 1.4) + dir * g.rf(-L * 0.5, L * 0.5)
					var pose: Transform3D = g.xf(rp + Vector3(0, 0.3, 0), g.rf(0, TAU), g.rf(-0.3, 0.3))
					var size := Vector3(g.rf(0.8, 1.8), g.rf(0.4, 0.9), g.rf(0.7, 1.4))
					var tint: Color = g.jit(ws["bank2"], 0.1)
					if river:
						Crossings.rock(g, pose, size, tint, binfo, width, bw)
					else:
						g.vbox(pose, size, tint)
		# --- bridges on top
		var out_b: Array = g.info["bridges"]
		for bi in binfo.size():
			var bb: Dictionary = binfo[bi]
			var bname := String(names[bi]) if bi < names.size() else "%s Crossing %d" % [String(w.get("name", "River")), bi + 1]
			_bridge(g, bb["pos"], bb["tangent"], width, bw, style, bname)
			out_b.append({"pos": bb["pos"], "dir": Vector3(-(bb["tangent"] as Vector3).z, 0, (bb["tangent"] as Vector3).x),
				"length": width + 8.0, "width": bw, "name": bname, "water": (g.info["water"] as Array).size()})
		(g.info["water"] as Array).append({"name": String(w.get("name", "River")), "style": style, "width": width, "points": pts})
	if any_slag:
		var sm := StandardMaterial3D.new()
		sm.vertex_color_use_as_albedo = true
		sm.roughness = 0.5
		sm.emission_enabled = true
		sm.emission = Color(1.0, 0.32, 0.04)
		sm.emission_energy_multiplier = 1.1
		slag_geo.commit(g.root, sm, "Slag")
	if any_plain:
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = 0.06
		mat.metallic = 0.25
		mat.metallic_specular = 0.8
		water_geo.commit(g.root, mat, "Water")
	if not channel_geo.v.is_empty():
		channel_geo.commit(g.root, Channel.material(PostFX.detail_textures()), "Water")


static func _bridge(g, pos: Vector3, tangent: Vector3, water_w: float, bw: float, style: String, bname: String) -> void:
	var nrm := Vector3(-tangent.z, 0, tangent.x)
	var ang := atan2(-nrm.z, nrm.x)
	var L := water_w + 8.0
	var deck_c := Color(0.26, 0.25, 0.25) if style == "slag" else Color(0.36, 0.3, 0.24)
	g.road_geo.use("concrete" if style == "slag" else "wood")
	g.road_geo.box(g.xf(pos + Vector3(0, 0.07, 0), ang), Vector3(L, 0.08, bw), deck_c)
	for k in int(L / 2.2):
		var sp := pos + nrm * (-L * 0.5 + 1.1 + float(k) * 2.2)
		g.road_geo.box(g.xf(sp + Vector3(0, 0.115, 0), ang), Vector3(0.18, 0.02, bw - 0.6), deck_c.darkened(0.25))
	var rail_c := Color(0.62, 0.5, 0.12) if style == "slag" else Color(0.44, 0.24, 0.14)
	g.fam = "paint" if style == "slag" else "rust"
	for sgn in [-1.0, 1.0]:
		var rp: Vector3 = pos + tangent * sgn * (bw * 0.5 + 0.25)
		g.sbox(g.xf(rp + Vector3(0, 0.6, 0), ang), Vector3(L, 1.2, 0.5), rail_c)
		# truss / arch over each rail
		var segs := 6
		for k in segs:
			var t0 := float(k) / float(segs)
			var t1 := float(k + 1) / float(segs)
			var h0 := sin(PI * t0) * 3.6 + 1.2
			var h1 := sin(PI * t1) * 3.6 + 1.2
			var p0: Vector3 = rp + nrm * (-L * 0.5 + L * t0) + Vector3(0, h0, 0)
			var p1: Vector3 = rp + nrm * (-L * 0.5 + L * t1) + Vector3(0, h1, 0)
			var mid := (p0 + p1) * 0.5
			var seg := p1 - p0
			var tilt := atan2(seg.y, Vector2(seg.x, seg.z).length())
			var t := Transform3D(Basis(Vector3.UP, ang) * Basis(Vector3(0, 0, 1), tilt), mid)
			g.vbox(t, Vector3(seg.length() + 0.1, 0.3, 0.3), rail_c.darkened(0.2))
			g.vbox(g.xf(Vector3(p0.x, (1.2 + h0) * 0.5, p0.z), ang), Vector3(0.18, h0 - 1.2 + 0.05, 0.18), rail_c.darkened(0.3))
	for sgn in [-1.0, 1.0]:
		var lp: Vector3 = pos + nrm * sgn * (L * 0.5 - 0.6) + tangent * (bw * 0.5 + 0.9)
		g.vbox(g.xf(lp + Vector3(0, 2.2, 0)), Vector3(0.22, 4.4, 0.22), Color(0.2, 0.2, 0.2))
		g.gbox(g.xf(lp + Vector3(0, 4.5, 0)), Vector3(0.5, 0.3, 0.5), Color(1.0, 0.55, 0.15) if style == "slag" else Color(1.0, 0.85, 0.55))
	if g.map_id == "rustfield" and style == "river":
		Crossings.bridge(g, g.xf(pos, ang), L, bw, bname)
	var steps := int(L / 2.0)
	for k in steps + 1:
		var sp := pos + nrm * (-L * 0.5 + float(k) * 2.0)
		g.mark_circle(sp, bw * 0.5 + 1.0, WorldGen.BRIDGE)
	g.landmark(bname, pos)


static func _sample_path(raw: Array, smooth: bool, step: float) -> Array:
	var ctrl: Array = []
	for p in raw:
		ctrl.append(Vector3(float(p[0]), 0, float(p[1])))
	var out: Array = []
	if ctrl.size() < 2:
		return out
	for i in ctrl.size() - 1:
		var p1: Vector3 = ctrl[i]
		var p2: Vector3 = ctrl[i + 1]
		var p0: Vector3 = ctrl[maxi(i - 1, 0)]
		var p3: Vector3 = ctrl[mini(i + 2, ctrl.size() - 1)]
		var n := maxi(1, int(ceil(p1.distance_to(p2) / step)))
		for k in n:
			var t := float(k) / float(n)
			if smooth:
				var t2 := t * t
				var t3 := t2 * t
				out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
			else:
				out.append(p1.lerp(p2, t))
	out.append(ctrl[-1])
	return out


static func _pose_at(pts: Array, arc: PackedFloat32Array, par: float) -> Array:
	for i in pts.size() - 1:
		if par <= arc[i + 1] or i == pts.size() - 2:
			var span := maxf(arc[i + 1] - arc[i], 0.001)
			var f := clampf((par - arc[i]) / span, 0.0, 1.0)
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			return [a.lerp(b, f), (b - a).normalized()]
	return [pts[0], Vector3.RIGHT]


static func _first_walkable(g, pts: Array, arc: PackedFloat32Array, from_start: bool) -> float:
	var idx: Array = range(pts.size()) if from_start else range(pts.size() - 1, -1, -1)
	for i in idx:
		if not in_void(g.info, pts[i], 14.0):
			return arc[i] + (20.0 if from_start else -20.0)
	return arc[0]


# =====================================================================
# Hills
# =====================================================================
static func build_hills(g, t: Dictionary) -> void:
	var h: Dictionary = t.get("hills", {})
	var count := int(h.get("count", 0))
	if count <= 0:
		return
	g.info["hills"] = []
	var hs: Dictionary = HILL_STYLE.get(String(h.get("style", "earth")), HILL_STYLE["earth"])
	var rr: Array = h.get("radius", [16, 28])
	var hh: Array = h.get("height", [3, 6])
	var names: Array = h.get("names", [])
	var placed: Array = []
	var half: float = g.half
	for attempt in count * 60:
		if placed.size() >= count:
			break
		var shrink := 1.0 - minf(float(attempt) / float(count * 60), 0.5)
		var r: float = g.rf(float(rr[0]), float(rr[1])) * shrink
		var p := Vector3(g.rf(-half + r + 10, half - r - 10), 0, g.rf(-half + r + 10, half - r - 10))
		if absf(p.z - g.wall_z) < r + 10.0 or g.in_keep(p, r + 6.0) or in_void(g.info, p, r + 6.0):
			continue
		var clash := false
		for q in placed:
			if (q[0] as Vector3).distance_to(p) < r + float(q[1]) + 14.0:
				clash = true
				break
		if clash or not _circle_free(g, p, r + 2.0):
			continue
		# keep slopes climbable (steepest part ~25 degrees)
		var height: float = minf(g.rf(float(hh[0]), float(hh[1])), r * 0.28)
		_hill(g, p, r, height, hs)
		placed.append([p, r])
		var nm := String(names[placed.size() - 1]) if placed.size() - 1 < names.size() else ""
		(g.info["hills"] as Array).append({"pos": p, "radius": r, "height": height, "name": nm})
		if nm != "":
			g.landmark(nm, p)


static func _circle_free(g, p: Vector3, r: float) -> bool:
	var half: float = g.half
	var cs: float = WorldGen.CELL
	for iz in range(g.ci(p.z - r), g.ci(p.z + r) + 1):
		for ix in range(g.ci(p.x - r), g.ci(p.x + r) + 1):
			var cx := -half + (float(ix) + 0.5) * cs
			var cz := -half + (float(iz) + 0.5) * cs
			if Vector2(cx - p.x, cz - p.z).length() > r:
				continue
			if g.grid[iz * g.nc + ix] != WorldGen.FREE:
				return false
	return true


static func _hill(g, c: Vector3, r: float, height: float, hs: Dictionary) -> void:
	const NR := 7
	const NS := 22
	var sx: float = g.rf(0.8, 1.0)
	var sz: float = g.rf(0.8, 1.0)
	var rot: float = g.rf(0, TAU)
	var wob := PackedFloat32Array()
	for j in NS:
		wob.append(g.rf(0.88, 1.12))
	var ring: Array = []   # ring[i][j] -> Vector3
	for i in NR + 1:
		var tt := float(i) / float(NR)
		var row: Array = []
		for j in NS:
			var a := TAU * float(j) / float(NS)
			var rad := r * tt * lerpf(1.0, wob[j], tt)
			var lx := cos(a) * rad * sx
			var lz := sin(a) * rad * sz
			var wx := lx * cos(rot) - lz * sin(rot)
			var wz := lx * sin(rot) + lz * cos(rot)
			var y := height * pow(0.5 + 0.5 * cos(PI * tt), 1.25)
			if i > 0 and i < NR:
				y += g.rf(-0.25, 0.25) * height * 0.08
			if i == NR:
				y = -0.03
			row.append(Vector3(c.x + wx, y, c.z + wz))
		ring.append(row)
	var faces := PackedVector3Array()
	g.fam = "dirt"
	var gg = g.geo(c)
	for i in NR:
		for j in NS:
			var j2 := (j + 1) % NS
			var tt := (float(i) + 0.5) / float(NR)
			var col: Color = (hs["top"] as Color).lerp(hs["base"], tt)
			col = g.jit(col, 0.05)
			if i == 0:
				_hill_tri(gg, faces, Vector3(c.x, (ring[0][0] as Vector3).y, c.z), ring[1][j], ring[1][j2], col)
			else:
				_hill_tri(gg, faces, ring[i][j], ring[i + 1][j], ring[i + 1][j2], col)
				_hill_tri(gg, faces, ring[i][j], ring[i + 1][j2], ring[i][j2], col)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	g.add_shape(g.chunk(c)["body"], shape, Transform3D())
	g.mark_circle(c, r * 0.9, WorldGen.SOLID)
	# a few boulders on the lower slope, and a mast on tall hills
	g.fam = "rock"
	for k in g.ri(3, 6):
		var a: float = g.rf(0, TAU)
		var tt: float = g.rf(0.55, 0.85)
		var y := height * pow(0.5 + 0.5 * cos(PI * tt), 1.25)
		var bp := c + Vector3(cos(a) * r * tt * 0.85, y, sin(a) * r * tt * 0.85)
		var s: float = g.rf(0.8, 2.0)
		g.sbox(g.xf(bp + Vector3(0, s * 0.3, 0), g.rf(0, TAU), g.rf(-0.3, 0.3), g.rf(-0.3, 0.3)), Vector3(s * 1.4, s, s * 1.2), g.jit(hs["rock"], 0.1))
	if height > 4.5:
		var top := c + Vector3(0, height, 0)
		g.fam = "steel"
		g.vbox(g.xf(top + Vector3(0, 4.0, 0)), Vector3(0.3, 8.0, 0.3), Color(0.3, 0.28, 0.26))
		g.vbox(g.xf(top + Vector3(0, 6.5, 0), g.rf(0, TAU)), Vector3(2.4, 0.15, 0.15), Color(0.3, 0.28, 0.26))
		g.gbox(g.xf(top + Vector3(0, 8.2, 0)), Vector3(0.4, 0.4, 0.4), Color(1.0, 0.15, 0.08))


static func _hill_tri(gg, faces: PackedVector3Array, a: Vector3, b: Vector3, d: Vector3, col: Color) -> void:
	var cr := (b - a).cross(d - a)
	if cr.y > 0.0:
		var tmp := b
		b = d
		d = tmp
		cr = -cr
	gg._tri(a, b, d, (-cr).normalized(), col)
	faces.append(a)
	faces.append(b)
	faces.append(d)


# =====================================================================
# Set pieces
# =====================================================================
static func build_set_pieces(g, t: Dictionary) -> void:
	for sp in t.get("set_pieces", []):
		var kind := String(sp.get("kind", ""))
		var at := Vector3(float(sp["at"][0]), 0, float(sp["at"][1])) if sp.has("at") else Vector3.ZERO
		var rot := deg_to_rad(float(sp.get("rot", 0.0)))
		var nm := String(sp.get("name", ""))
		match kind:
			"fallen_titan":
				var p: Variant = _find_titan_spot(g, at, rot)
				if p != null:
					_fallen_titan(g, p, rot, nm if nm != "" else "Fallen Titan")
			"cooling_towers":
				var p: Variant = _find_spot(g, at, 22.0)
				if p != null:
					_cooling_towers(g, p, rot, nm if nm != "" else "Cooling Towers")
			"slag_falls":
				_slag_falls(g, sp, nm if nm != "" else "Slag Falls")


static func _find_spot(g, at: Vector3, r: float) -> Variant:
	var rad := 0.0
	while rad <= 70.0:
		var n := 1 if rad == 0.0 else 14
		for k in n:
			var a := TAU * float(k) / float(n)
			var p := at + Vector3(cos(a), 0, sin(a)) * rad
			if not in_void(g.info, p, r + 4.0) and not g.in_keep(p, r) and _circle_free(g, p, r):
				return p
		rad += 6.0
	return null


static func _place(c: Vector3, rot: float, local: Vector3) -> Vector3:
	return c + Basis(Vector3.UP, rot) * local


## A dead giant mining walker lying on its back where it fell decades ago.
## Local frame (unscaled): +x runs from the hips to the head, z across.
const TITAN_S := 1.45
const TITAN_BLOCKS := [   # [local pos, size, colour key, tilt about x]
	[Vector3(-7.5, 2.0, 0), Vector3(5, 4, 9), "steel", 0.0],          # pelvis
	[Vector3(0, 3.0, 0), Vector3(10, 6, 11), "rust", 0.06],           # torso
	[Vector3(5.2, 3.6, 0), Vector3(4, 5, 18), "rust", 0.0],           # shoulder yoke
	[Vector3(10.2, 2.35, 0.8), Vector3(5, 4.6, 5), "steel", 0.1],     # head, turned
]
const TITAN_LIMBS := [    # [joint a, joint b, thickness, colour key]
	[Vector3(5.2, 2.2, 9.5), Vector3(-0.5, 1.6, 15.5), 2.8, "steel"],     # left upper arm
	[Vector3(-0.5, 1.4, 15.5), Vector3(-7.5, 1.1, 17.0), 2.4, "rust"],    # left forearm
	[Vector3(5.2, 2.2, -9.5), Vector3(10.0, 1.6, -15.5), 2.8, "steel"],   # right upper arm
	[Vector3(10.0, 1.4, -15.5), Vector3(16.5, 1.1, -13.0), 2.4, "rust"],  # right forearm
	[Vector3(-9.0, 1.8, 3.2), Vector3(-17.5, 1.6, 5.5), 3.2, "rust"],     # left thigh
	[Vector3(-17.5, 1.5, 5.5), Vector3(-26.0, 1.3, 4.0), 2.7, "steel"],   # left shin
	[Vector3(-9.0, 1.8, -3.2), Vector3(-16.0, 1.6, -7.5), 3.2, "rust"],   # right thigh
	[Vector3(-16.0, 1.5, -7.5), Vector3(-24.5, 1.3, -11.0), 2.7, "steel"],# right shin
]
const TITAN_HANDS := [Vector3(-9.0, 0.9, 17.4), Vector3(18.0, 0.9, -12.6)]
const TITAN_FEET := [Vector3(-27.5, 2.6, 4.0), Vector3(-26.0, 2.6, -11.6)]


## Circles (local, scaled) covering every solid part of the titan.
static func _titan_footprint() -> Array:
	var out: Array = []
	var S := TITAN_S
	for bl in TITAN_BLOCKS:
		var sz: Vector3 = bl[1]
		out.append([(bl[0] as Vector3) * S, Vector2(sz.x, sz.z).length() * 0.5 * S])
	for lm in TITAN_LIMBS:
		var a: Vector3 = (lm[0] as Vector3) * S
		var b: Vector3 = (lm[1] as Vector3) * S
		var n := maxi(2, int(a.distance_to(b) / 3.0) + 1)
		for k in n + 1:
			out.append([a.lerp(b, float(k) / float(n)), float(lm[2]) * S * 0.75 + 0.5])
	for hp in TITAN_HANDS:
		out.append([(hp as Vector3) * S, 3.0 * S])
	for fp in TITAN_FEET:
		out.append([(fp as Vector3) * S, 3.0 * S])
	return out


## Nearest spot to `at` where every part of the titan lands on free ground.
static func _find_titan_spot(g, at: Vector3, rot: float) -> Variant:
	var fp := _titan_footprint()
	var rad := 0.0
	while rad <= 90.0:
		var n := 1 if rad == 0.0 else 16
		for k in n:
			var a := TAU * float(k) / float(n)
			var c := at + Vector3(cos(a), 0, sin(a)) * rad
			var ok := true
			for circ in fp:
				var wp := _place(c, rot, circ[0])
				var r := float(circ[1]) + 1.5
				if in_void(g.info, wp, r + 3.0) or g.in_keep(wp, r) or not _circle_free(g, wp, r):
					ok = false
					break
			if ok:
				return c
		rad += 6.0
	return null


static func _fallen_titan(g, c: Vector3, rot: float, nm: String) -> void:
	var detailed: bool = g.map_id == "rustfield"
	var S := TITAN_S
	var cols := {"rust": Color(0.47, 0.28, 0.16), "steel": Color(0.34, 0.34, 0.36)}
	var rust: Color = cols["rust"]
	var steel: Color = cols["steel"]
	var dark := Color(0.2, 0.19, 0.19)
	for bl in TITAN_BLOCKS:
		g.fam = "rust" if bl[2] == "rust" else "paint"
		var wp := _place(c, rot, (bl[0] as Vector3) * S)
		var tr := Transform3D(Basis(Vector3.UP, rot) * Basis(Vector3.RIGHT, float(bl[3])), wp)
		var sz: Vector3 = (bl[1] as Vector3) * S
		g.sbox(tr, sz, g.jit(cols[bl[2]], 0.06))
		if detailed:
			Wreck.casing(g.chunk(wp)["geo"], tr, sz, bl[2] == "rust")
		g.obstacle(wp, maxf(sz.x, sz.z) * 0.45)
	for lm in TITAN_LIMBS:
		var a := _place(c, rot, (lm[0] as Vector3) * S)
		var b := _place(c, rot, (lm[1] as Vector3) * S)
		var d := b - a
		var L := d.length()
		var th := float(lm[2]) * S
		var yaw := atan2(-d.z, d.x)
		g.fam = "rust" if lm[3] == "rust" else "paint"
		g.sbox(Transform3D(Basis(Vector3.UP, yaw), (a + b) * 0.5), Vector3(L + th * 0.4, th, th), g.jit(cols[lm[3]], 0.06))
		g.fam = "steel"
		g.vbox(Transform3D(Basis(Vector3.UP, yaw), a), Vector3(th * 1.15, th * 1.1, th * 1.15), dark)  # joint
		g.obstacle((a + b) * 0.5, th)
		if detailed:
			Wreck.limb(g.chunk(a)["geo"], g.xf((a + b) * 0.5, yaw), a, L, th, lm[3] == "rust")
	g.fam = "steel"
	for hp in TITAN_HANDS:
		var wp := _place(c, rot, (hp as Vector3) * S)
		g.sbox(g.xf(wp, rot + 0.3), Vector3(3.2, 1.8, 3.4) * S, steel.darkened(0.1))
		g.obstacle(wp, 2.4 * S)
		if detailed:
			Wreck.hand(g.chunk(wp)["geo"], g.xf(wp, rot + 0.3), Vector3(3.2, 1.8, 3.4) * S)
		for k in 3:
			g.vbox(g.xf(wp + Basis(Vector3.UP, rot) * Vector3(-2.6 * S, -0.4, (float(k) - 1.0) * 1.0 * S), rot + 0.3), Vector3(2.2, 0.7, 0.6) * S, dark)
	for fp in TITAN_FEET:
		var wp := _place(c, rot, (fp as Vector3) * S)
		g.sbox(g.xf(wp, rot), Vector3(1.8, 5.2, 4.2) * S, dark)
		g.obstacle(wp, 2.2 * S)
		if detailed:
			Wreck.foot(g.chunk(wp)["geo"], g.xf(wp, rot), Vector3(1.8, 5.2, 4.2) * S)
	# every solid part goes on the grid so nothing else is placed inside it
	for circ in _titan_footprint():
		g.mark_circle(_place(c, rot, circ[0]), float(circ[1]), WorldGen.SOLID)
	# exposed ribs on the chest, reactor core and the visor
	for k in 4:
		var rp := _place(c, rot, Vector3(-3.5 + float(k) * 2.2, 6.3, 0) * S)
		g.vbox(g.xf(rp, rot), Vector3(0.5, 0.6, 10.0) * S, dark)
	g.gbox(g.xf(_place(c, rot, Vector3(0.0, 6.15, 0) * S), rot), Vector3(3.0, 0.25, 3.0) * S, Color(1.0, 0.42, 0.1))
	g.gbox(g.xf(_place(c, rot, Vector3(11.0, 4.72, 0.8) * S), rot), Vector3(1.4, 0.25, 3.6) * S, Color(0.3, 0.9, 1.0))
	# antenna snapped off the head, lying flat
	g.vbox(g.xf(_place(c, rot, Vector3(14.5, 0.0, 4.0) * S) + Vector3.UP * 0.14, rot + 0.8, 0.0, PI * 0.5 - 0.01), Vector3(0.4, 7.0, 0.4), dark)
	# scattered plates (flat, visual only), kept off roads and bridges
	g.fam = "rust"
	for k in 16:
		var dp := _place(c, rot, Vector3(g.rf(-30, 20), 0.2, g.rf(-20, 22)) * S)
		var cv: int = g.cell(dp.x, dp.z)
		if cv == WorldGen.ROAD or cv == WorldGen.BRIDGE or in_void(g.info, dp):
			continue
		var tr: Transform3D = g.xf(dp, g.rf(0, TAU), g.rf(-0.3, 0.3) * 0.3, g.rf(-0.3, 0.3) * 0.3)
		var sz := Vector3(g.rf(1, 3), g.rf(0.15, 0.5), g.rf(0.8, 2.4))
		g.vbox(g._settle(tr, sz, 0.0, 0.08), sz, g.jit(rust if k % 2 == 0 else steel, 0.12))
	var om := OmniLight3D.new()
	om.name = "TitanCore"
	om.light_color = Color(1.0, 0.45, 0.15)
	om.light_energy = 1.8
	om.omni_range = 16.0
	om.position = _place(c, rot, Vector3(0, 8.5, 0) * S)
	g.root.add_child(om)
	g.landmark(nm, c)


static func _cooling_towers(g, c: Vector3, rot: float, nm: String) -> void:
	var col := Color(0.52, 0.5, 0.47)
	g.fam = "concrete"
	for sgn in [-1.0, 1.0]:
		var p := _place(c, rot, Vector3(sgn * 11.0, 0, 0))
		var h := 22.0 if sgn < 0 else 18.0
		g.vcyl(g.xf(p + Vector3(0, h * 0.5, 0)), 8.6, 5.6, h, g.jit(col, 0.05), 18)
		g.vcyl(g.xf(p + Vector3(0, h + 1.8, 0)), 5.6, 6.4, 3.6, g.jit(col, 0.05), 18)
		g.vcyl(g.xf(p + Vector3(0, h * 0.72, 0)), 6.6, 6.2, 1.4, Color(0.4, 0.2, 0.16), 18)
		g.col_cyl(g.xf(p + Vector3(0, (h + 3.6) * 0.5, 0)), 8.2, h + 3.6)
		for k in 4:
			var a := TAU * float(k) / 4.0
			g.gbox(g.xf(p + Vector3(cos(a) * 6.2, h + 3.7, sin(a) * 6.2)), Vector3(0.45, 0.45, 0.45), Color(1.0, 0.18, 0.08))
		# stained base legs
		for k in 10:
			var a := TAU * float(k) / 10.0
			g.vbox(g.xf(p + Vector3(cos(a) * 8.4, 1.2, sin(a) * 8.4), a), Vector3(0.6, 2.4, 0.6), Color(0.3, 0.29, 0.28))
		g.mark_circle(p, 9.6, WorldGen.SOLID)
		g.obstacle(p, 9.0)
	g.landmark(nm, c)


## Giant ladle on a gantry pouring slag into the head of the first canal.
static func _slag_falls(g, sp: Dictionary, nm: String) -> void:
	var waters: Array = g.info.get("water", [])
	if waters.is_empty():
		return
	var wi := int(sp.get("water", 0))
	if wi < 0 or wi >= waters.size():
		return
	var pts: Array = (waters[wi] as Dictionary)["points"]
	if pts.size() < 2:
		return
	var head: Vector3 = pts[0]
	var tng: Vector3 = ((pts[1] as Vector3) - head).normalized()
	var nrm := Vector3(-tng.z, 0, tng.x)
	var ang := atan2(-tng.z, tng.x)
	var base := head - tng * 7.0
	var hp := base - tng * 9.0
	# never cut a road, a keep-clear circle (spawn, extracts) or the cliffs:
	# without room for the gantry there is no falls; without room for the
	# hopper house the gantry stands alone
	if not _clear_of_roads(g, base, 9.5, head):
		return
	var with_hopper := _clear_of_roads(g, hp, 9.5, head)
	var metal := Color(0.24, 0.23, 0.23)
	var orange := Color(1.0, 0.42, 0.08)
	g.fam = "steel"
	for sgn in [-1.0, 1.0]:
		g.sbox(g.xf(base + nrm * sgn * 8.0 + Vector3(0, 8.0, 0), ang), Vector3(2.2, 16.0, 2.2), metal)
		g.gbox(g.xf(base + nrm * sgn * 8.0 + Vector3(0, 16.3, 0)), Vector3(0.6, 0.4, 0.6), Color(1.0, 0.15, 0.08))
	g.vbox(g.xf(base + Vector3(0, 15.5, 0), ang + PI * 0.5), Vector3(18.0, 1.4, 1.6), metal.lightened(0.05))
	# the ladle, tipped toward the canal
	var ladle_c := base + Vector3(0, 10.5, 0) + tng * 0.5
	g.geo(ladle_c).cyl(Transform3D(Basis(Vector3.UP, ang) * Basis(Vector3(0, 0, 1), -0.9), ladle_c), 3.0, 4.0, 5.0, Color(0.2, 0.18, 0.17), 14)
	g.gbox(Transform3D(Basis(Vector3.UP, ang) * Basis(Vector3(0, 0, 1), -0.9), ladle_c + Vector3(0, 2.0, 0) + tng * 1.6), Vector3(6.0, 0.3, 6.0), orange)
	# pour stream and splash pool
	var top := ladle_c + tng * 3.6 + Vector3(0, 1.0, 0)
	var bot := head + tng * 1.0 + Vector3(0, 0.2, 0)
	var mid := (top + bot) * 0.5
	var seg := top - bot
	var tilt := atan2(Vector2(seg.x, seg.z).length(), seg.y)
	g.gbox(Transform3D(Basis(Vector3.UP, ang) * Basis(Vector3(0, 0, 1), -tilt), mid), Vector3(1.3, seg.length(), 1.3), orange)
	g.fam = "rock"
	g.geo(head).cyl(g.xf(head + Vector3(0, 0.06, 0)), 6.5, 6.5, 0.06, Color(0.15, 0.13, 0.12), 16)
	g.glow_geo(orange).cyl(g.xf(head + Vector3(0, 0.08, 0)), 5.2, 5.2, 0.05, orange, 16)
	# hopper house behind the gantry
	if with_hopper:
		g.fam = "corrugated"
		g.sbox(g.xf(hp + Vector3(0, 5.0, 0), ang), Vector3(9.0, 10.0, 15.0), Color(0.3, 0.28, 0.27))
		for k in 4:
			g.gbox(g.xf(hp + tng * 4.55 + nrm * (-5.0 + float(k) * 3.3) + Vector3(0, 6.5, 0), ang), Vector3(0.1, 1.2, 1.8), orange)
		g.mark_circle(hp, 9.5, WorldGen.SOLID)
		g.obstacle(hp, 8.0)
	g.mark_circle(base, 9.5, WorldGen.SOLID)
	var om := OmniLight3D.new()
	om.name = "SlagFallsGlow"
	om.light_color = orange
	om.light_energy = 3.0
	om.omni_range = 28.0
	om.position = head + Vector3(0, 6.0, 0)
	g.root.add_child(om)
	g.landmark(nm, head)


## No road / reserved cells, keep-clear circle or cliff within r of p. Water
## cells (SOLID) near `water_pt` are fine: the falls stand at the canal head.
static func _clear_of_roads(g, p: Vector3, r: float, water_pt: Vector3) -> bool:
	if in_void(g.info, p, r + 2.0) or g.in_keep(p, r):
		return false
	var half: float = g.half
	var cs: float = WorldGen.CELL
	for iz in range(g.ci(p.z - r), g.ci(p.z + r) + 1):
		for ix in range(g.ci(p.x - r), g.ci(p.x + r) + 1):
			var c := Vector3(-half + (float(ix) + 0.5) * cs, 0, -half + (float(iz) + 0.5) * cs)
			if Vector2(c.x - p.x, c.z - p.z).length() > r:
				continue
			var v: int = g.grid[iz * g.nc + ix]
			if v == WorldGen.ROAD or v == WorldGen.RESERVED or v == WorldGen.BRIDGE:
				return false
			if v == WorldGen.SOLID and c.distance_to(water_pt) > 14.0:
				return false
	return true


# =====================================================================
# Queries for other systems (world_info = WorldGen.build() result)
# =====================================================================
## True when p is past the map's cliffs (or outside the square). margin > 0
## also counts points within `margin` m of the cliff face.
static func in_void(info: Dictionary, p: Vector3, margin: float = 0.0) -> bool:
	var o: Dictionary = info.get("outline", {})
	if o.is_empty():
		return false
	var half := float(o["half"])
	if absf(p.x) > half - margin or absf(p.z) > half - margin:
		return true
	if p.z + half < _inset(o, NORTH, p.x) + margin:
		return true
	if half - p.z < _inset(o, SOUTH, p.x) + margin:
		return true
	if p.x + half < _inset(o, WEST, p.z) + margin:
		return true
	if half - p.x < _inset(o, EAST, p.z) + margin:
		return true
	return false


## True when a robot can be put down at p at ground level: inside the cliffs,
## not in water (bridge decks count as dry), not inside a hill.
static func is_walkable(info: Dictionary, p: Vector3, margin: float = 2.0) -> bool:
	if in_void(info, p, margin):
		return false
	for h in info.get("hills", []):
		if bool(h.get("walkable", false)):
			continue   # relief hills (scripts/deploy/relief.gd) are ground you drive up
		var hp: Vector3 = h["pos"]
		if Vector2(p.x - hp.x, p.z - hp.z).length() < float(h["radius"]) * 0.9 + margin * 0.5:
			return false
	for w in info.get("water", []):
		var pts: Array = w["points"]
		var hw := float(w["width"]) * 0.5 + margin
		for i in range(0, pts.size() - 1):
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[i + 1]
			var q := Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), Vector2(a.x, a.z), Vector2(b.x, b.z))
			if q.distance_to(Vector2(p.x, p.z)) < hw and not _on_bridge(info, p):
				return false
	return true


static func _on_bridge(info: Dictionary, p: Vector3) -> bool:
	for b in info.get("bridges", []):
		var bp: Vector3 = b["pos"]
		var d: Vector3 = b["dir"]
		var rel := Vector2(p.x - bp.x, p.z - bp.z)
		var along := rel.dot(Vector2(d.x, d.z))
		var across := rel.dot(Vector2(-d.z, d.x))
		if absf(along) <= float(b["length"]) * 0.5 and absf(across) <= float(b["width"]) * 0.5:
			return true
	return false


## True when walking straight from a to b would hit water away from a bridge.
static func crosses_water(info: Dictionary, a: Vector3, b: Vector3) -> bool:
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	for w in info.get("water", []):
		var pts: Array = w["points"]
		var i := 0
		while i < pts.size() - 1:
			var j := mini(i + 3, pts.size() - 1)
			var p: Vector3 = pts[i]
			var q: Vector3 = pts[j]
			var hit: Variant = Geometry2D.segment_intersects_segment(a2, b2, Vector2(p.x, p.z), Vector2(q.x, q.z))
			if hit != null:
				var hp: Vector2 = hit
				var near_bridge := false
				for br in info.get("bridges", []):
					var bp: Vector3 = br["pos"]
					if Vector2(bp.x, bp.z).distance_to(hp) < float(br["width"]) * 0.5 + 2.0:
						near_bridge = true
						break
				if not near_bridge:
					return true
			i = j
	return false
