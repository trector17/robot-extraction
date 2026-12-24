extends RefCounted
## The ten surveyed extraction and call-in positions have permanent civil works.
## Only the live ExtractPoint can draw a lit pad, label, beam or progress ring.
## Keep steelwork under the disc's 0.10 m top and independent of the exit roll.
const Lanes := preload("res://scripts/deploy/rustfield_loading_lanes.gd")
const SOOT := Color("302e29")
const OXIDE := Color("77462e")
const CAST := Color("615549")
const DUST := Color("998367")
const OLD_PAINT := Color("ab8549")


static func build(g, sites: Array, radius: float, heights := PackedFloat32Array()) -> void:
	for entry in sites:
		var p := MapDB.v3(entry["pos"])
		var forward := approach(p, g.info["roads"])
		var xf := Transform3D(Basis(Vector3.UP, atan2(forward.x, forward.z)), p)
		var geo = g.chunk(p)["geo"]
		var id := String(entry["id"])
		pad(geo, xf, id, radius)
		if id == "toll_gantry":
			continue
		Lanes.decorate(geo, xf, id, radius)
		Lanes.dispatch(geo, p, id, radius, g.districts)
		# Multiple service tracks reach some exits. Use the last segment
		# of each road, even when the first one faces away from the yard.
		for i in g.info.roads.size():
			var road: Dictionary = g.info.roads[i]
			var a: Vector3 = road.from
			var b: Vector3 = road.to
			if minf(a.distance_to(p), b.distance_to(p)) >= 1.5:
				continue
			var end := a if b.distance_to(p) < a.distance_to(p) else b
			var axis := p.direction_to(end)
			var lane := Transform3D(Basis(Vector3.UP, atan2(axis.x, axis.z)), p)
			var top: float = heights[i] if i < heights.size() else 0.065
			Lanes.approach(geo, lane, radius, id, end.distance_to(p), axis.dot(forward) < 0.999,
				top, float(road.get("width", 7.0)))


## The service end faces back up the last section of the generated road.
static func approach(p: Vector3, roads: Array) -> Vector3:
	var nearest := 1.5
	var axis := Vector3.BACK
	for road in roads:
		var a: Vector3 = road["from"]
		var b: Vector3 = road["to"]
		var d := minf(p.distance_to(a), p.distance_to(b))
		if d < nearest and a.distance_squared_to(b) > 0.1:
			nearest = d
			axis = (a - b).normalized() if p.distance_to(b) < p.distance_to(a) else (b - a).normalized()
	return axis


static func _plate(g, frame: Transform3D, x: float, z: float, w: float, d: float, top: float, col: Color) -> void:
	# Thin inlays are backed below grade so even a view up the road sees a lip.
	g.box(frame.translated_local(Vector3(x, top - 0.024, z)), Vector3(w, 0.048, d), col)


static func _vent(g, frame: Transform3D, x: float, z: float, w: float, d: float) -> void:
	_plate(g, frame, x, z, w, d, 0.085, SOOT)
	for j in 6:
		_plate(g, frame, x, z + (float(j) - 2.5) * d * 0.146, w - 0.09, 0.054, 0.096, CAST if j % 3 else OXIDE)


static func _rim(g, t: Transform3D, radius: float, accent: Color) -> void:
	g.use("concrete")
	g.cyl(t.translated_local(Vector3(0, 0.014, 0)), radius + 1.28, radius + 1.22, 0.116, CAST, 24)
	g.use("steel")
	g.cyl(t.translated_local(Vector3(0, 0.022, 0)), radius + 0.86, radius + 0.8, 0.112, SOOT, 24)
	for i in 24:
		var a := TAU * (float(i) + 0.5) / 24.0
		var at := t * Transform3D(Basis(Vector3.UP, a), Vector3.ZERO)
		var w := 2.0 * (radius - 0.06) * tan(PI / 24.0) - 0.025
		_plate(g, at, 0, radius + 0.31, w, 0.74, 0.086, accent if i % 4 == 0 else CAST.darkened(0.07 * (i % 3)))
		if i % 3 == 0:
			_plate(g, at, 0, radius + 0.49, w * 0.48, 0.16, 0.094, SOOT)


static func _flue(g, t: Transform3D) -> void:
	# A capped-off circular flue beside the lift, with transverse slats
	# and stub anchors. Keep it flush so it cannot act as false cover.
	var slab := t.translated_local(Vector3(0, 0, -6.82))
	g.use("rust")
	g.cyl(slab.translated_local(Vector3(0, 0.012, 0)), 1.96, 1.92, 0.124, OXIDE, 20)
	g.cyl(slab.translated_local(Vector3(0, 0.024, 0)), 1.5, 1.5, 0.116, SOOT, 20)
	for slot in range(-4, 5):
		var z := float(slot) * 0.30
		_plate(g, slab, 0, z, 2 * sqrt(2.13 - z * z), 0.13, 0.091, CAST)
	for k in 10:
		var axis := slab * Transform3D(Basis(Vector3.UP, TAU * k / 10), Vector3.ZERO)
		_plate(g, axis, 0, 1.69, 0.16, 0.29, 0.095, DUST)


static func pad(g, t: Transform3D, id: String, r: float) -> void:
	var lift := id in ["vault_lift", "redline_roof", "smoke_stack"]
	var roof := id == "redline_roof"
	g.use("rust")
	if roof:
		_plate(g, t, 0, 0, 11.6, 10.7, 0.068, SOOT)
		for sign_x in [-1.0, 1.0]:
			for sign_z in [-1.0, 1.0]:
				var x: float = sign_x * 4.05
				var z: float = sign_z * 3.78
				_plate(g, t, x, z, 2.69, 2.64, 0.076, CAST)
				_vent(g, t, x + sign_x * 0.41, z + sign_z * 0.23, 1.13, 1.61)
				_plate(g, t, sign_x * 5.56, sign_z * 2.6, 0.22, 5.16, 0.085, OXIDE)
	_rim(g, t, r, OXIDE if lift else DUST)
	if id == "smoke_stack":
		_flue(g, t)
	g.use("steel")
	if id in ["cargo_chute", "vault_hoist"]:
		_vent(g, t, 0, r + 1.8, 1.76, 1.88)
		for side in [-1.0, 1.0]:
			_plate(g, t, side * 0.99, r + 1.96, 0.12, 2.16, 0.092, OLD_PAINT if id == "cargo_chute" else OXIDE)
			_plate(g, t, side * 0.69, r + 3.32, 0.06, 1.14, 0.074, DUST)
	elif id in ["foundry_beacon", "signal_relay"]:
		var x := -2.55 if id == "foundry_beacon" else 2.55
		_plate(g, t, x, r + 1.58, 0.39, 3.96, 0.077, SOOT)
		for panel in 4:
			_plate(g, t, x, r + 0.33 + 0.9 * panel, 0.28, 0.83, 0.089, OXIDE if panel == 1 else CAST)
		_vent(g, t, x, r + 3.54, 0.98, 0.79)
	elif lift:
		for side in [-1.0, 1.0]:
			_plate(g, t, side * 2.26, r + 0.89, 0.48, 2.52, 0.084, SOOT)
			_plate(g, t, side * 2.26, r + 0.89, 0.17, 2.34, 0.095, OXIDE)
		if not roof:
			_vent(g, t, 3.36, r + 0.59, 1.21, 1.33)
	else:
		var port := id == "port_beacon"
		for side in [-1.0, 1.0]:
			var x: float = side * 1.26
			_plate(g, t, x, r + 2.13, 0.32 if port else 0.48, 3.13, 0.076, SOOT if port else CAST)
			for j in 5:
				_plate(g, t, x, r + 0.94 + 0.61 * j, 0.14 if port else 0.38, 0.55 if port else 0.16, 0.085, DUST if port else SOOT)
		if id == "toll_gantry":
			_vent(g, t, -2.32, r + 1.22, 1.18, 1.5)
			# The stop line crosses the approach lane, never the raised
			# exit disc. Patch the approach on either side of its old hatch.
			g.use("asphalt")
			_plate(g, t, 0, r + 4.28, 6.16, 1.62, 0.073, CAST)
			for side in [-1.0, 1.0]:
				for k in 8:
					var x: float = 1.28 * side + sin(k * 0.757) * 0.064
					var z := r + 2.42 + k * 0.69
					_plate(g, t, x, z, 0.63 + 0.091 * sin(k + side), 0.63, 0.079, SOOT.lerp(CAST, 0.67 * k / 7.0))
			g.use("paint")
			for j in 10:
				var gap := 0.094 if j in [2, 7] else 0.026
				_plate(g, t, (j - 4.5) * 0.599, r + 4.35, 0.59 - gap, 0.37 - gap, 0.094, DUST if j in [2, 7] else OLD_PAINT)
