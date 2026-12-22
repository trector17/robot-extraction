class_name Skyline
extends Node3D
## C107 (H54): a distant skyline around deploy maps, so the yard sits in a
## dead city instead of floating in the void past the perimeter wall:
## tower blocks with roof tanks and masts, factory halls with sawtooth roofs
## and chimney stacks, dockside cranes, gas holders, and a low rubble band
## that closes every gap down to below the ground line.
##
## Cheap by design: one MeshInstance3D, one merged ArrayMesh (MeshKit
## bevelled boxes and wedges, vertex coloured), at most two surfaces (body:
## SurfaceMats "concrete" family in object space; aviation lamps: unshaded
## red, High / Medium only), no shadows, no collision. It is a backdrop that
## stays put around the map: every piece stands outside the playable square
## (map half_size from the map data, plus MARGIN), on a rounded square that
## hugs the perimeter wall, so it never hides real buildings inside the yard.
## The weather's fog tints it with the sky; past the camera's far plane it is
## clipped like any other distant geometry.
##
## Graphics quality (PostFX.quality()): Low has fewer, plainer pieces and no
## lamps; Medium has fewer lamps; High has everything plus a second, nearer
## and lower layer for depth.
##
## DeployWorld hook: `Skyline.attach(self)` after WorldGen.build.

const BASE_R := 300.0         # nominal ring radius (for the default map size)
const DEFAULT_HALF := 240.0   # map half_size when the map data has none
const MARGIN := 65.0          # ring sits this far past the map edge (x 0.88..1.06 jitter)
const FLOOR_Y := -45.0        # pieces start below the ground line
const PIECES := {"low": 64, "medium": 100, "high": 140, "ultra": 140}
const BODY := [Color(0.19, 0.19, 0.2), Color(0.23, 0.21, 0.19), Color(0.26, 0.19, 0.14), Color(0.17, 0.18, 0.19), Color(0.21, 0.22, 0.24)]

var quality: String = "high"
var mesh_instance: MeshInstance3D = null
## Counts per archetype after build (tests and the debug overlay read it).
var stats: Dictionary = {}
var _seed: int = 0
## Half the playable map's side (MapDB / WorldGen "half_size").
var half: float = DEFAULT_HALF


static func attach(w: Node3D, map_seed: int = -1) -> Skyline:
	var s := Skyline.new()
	s.name = "Skyline"
	var mid: Variant = w.get("map_id")
	s._seed = map_seed if map_seed >= 0 else hash(String(mid) if mid is String else "yard")
	s.quality = PostFX.quality()
	if mid is String and String(mid) != "":
		s.half = float(WorldGen.config(String(mid)).get("half_size", DEFAULT_HALF))
	w.add_child(s)
	return s


func _ready() -> void:
	set_meta("draw_lod", false)   # DrawDistance must not fade the backdrop
	set_meta("no_auto_surface", true)
	rebuild()
	var st := get_node_or_null("/root/Settings")
	if st and st.has_signal("changed"):
		st.connect("changed", func(key: String) -> void:
			if key in ["postfx", "gfx_preset"] and PostFX.quality() != quality:
				quality = PostFX.quality()
				rebuild())


func rebuild() -> void:
	if mesh_instance:
		mesh_instance.queue_free()
	stats = {}
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "SkylineMesh"
	mesh_instance.set_meta("draw_lod", false)
	mesh_instance.set_meta("no_auto_surface", true)
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mesh_instance.mesh = build_mesh(_seed, quality, stats, half)
	add_child(mesh_instance)
	# Centred on the map (maps span -half..half on X and Z), never moved.
	transform = Transform3D.IDENTITY


## Ring radius at angle `a`: a rounded square MARGIN past a map of
## half-side `h`, so pieces at the diagonals clear the corners too.
static func ring_r(a: float, h: float) -> float:
	# Reviewer 12/19: the ring's inner pieces sit at 0.88 of this radius, so on
	# the 2x maps (h=480) a fixed MARGIN left them inside the playable square.
	return (h * 1.14 + MARGIN) / maxf(absf(sin(a)), absf(cos(a)))


## The whole skyline as one mesh, in map space around the map of half-side
## `h`. Surface 0 is the body, surface 1 (when present) the aviation lamps.
## `out_stats` gets piece counts.
static func build_mesh(seed_v: int, q: String, out_stats: Dictionary = {}, h_map: float = DEFAULT_HALF) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var body := SurfaceTool.new()
	body.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lamps := SurfaceTool.new()
	lamps.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lamp_n := [0]
	var want := int(PIECES.get(q, PIECES["high"]))
	var lamp_chance := 0.0 if q == "low" else (0.45 if q == "medium" else 0.85)
	var counts := {"block": 0, "factory": 0, "crane": 0, "holder": 0, "rubble": 0}
	# Rubble band: a continuous broken ring right below the skyline.
	var band := 72 if q == "low" else 120
	for i in band:
		var a := TAU * (float(i) + rng.randf_range(-0.3, 0.3)) / band
		var r := ring_r(a, h_map) * rng.randf_range(0.96, 0.99)
		var w := TAU * r / band * rng.randf_range(1.05, 1.35)
		var h := rng.randf_range(3.0, 9.0)
		_put(body, MeshKit.chamfer_box(Vector3(w, h - FLOOR_Y, rng.randf_range(8, 16))), _frame(a, r, (h + FLOOR_Y) * 0.5), _col(rng, 0.85))
		counts["rubble"] += 1
	var slots: Array[float] = []
	for i in want:
		slots.append(TAU * (float(i) + rng.randf_range(-0.35, 0.35)) / want)
	for a in slots:
		var roll := rng.randf()
		var r := ring_r(a, h_map) * rng.randf_range(0.99, 1.06)
		if roll < 0.46:
			_block(body, lamps, lamp_n, rng, a, r, lamp_chance, q)
			counts["block"] += 1
		elif roll < 0.72:
			_factory(body, lamps, lamp_n, rng, a, r, lamp_chance, q)
			counts["factory"] += 1
		elif roll < 0.84:
			_crane(body, lamps, lamp_n, rng, a, r, lamp_chance)
			counts["crane"] += 1
		elif roll < 0.94:
			_holder(body, rng, a, r, q)
			counts["holder"] += 1
	if q == "high" or q == "ultra":   # nearer, lower layer for depth
		for i in 36:
			var a := TAU * (float(i) + rng.randf_range(0.0, 0.8)) / 36.0
			var r := ring_r(a, h_map) * rng.randf_range(0.88, 0.93)
			var h := rng.randf_range(10.0, 22.0)
			_put(body, MeshKit.chamfer_box(Vector3(rng.randf_range(14, 30), h - FLOOR_Y, rng.randf_range(10, 18))), _frame(a, r, (h + FLOOR_Y) * 0.5), _col(rng, 0.8))
			counts["block"] += 1
	var mesh := ArrayMesh.new()
	body.commit(mesh)
	mesh.surface_set_material(0, _body_mat())
	if lamp_n[0] > 0:
		lamps.commit(mesh)
		mesh.surface_set_material(1, _lamp_mat())
	counts["lamps"] = lamp_n[0]
	counts["tris"] = _tris(mesh)
	for k in counts:
		out_stats[k] = counts[k]
	return mesh


static func _block(body: SurfaceTool, lamps: SurfaceTool, lamp_n: Array, rng: RandomNumberGenerator, a: float, r: float, lamp_chance: float, q: String) -> void:
	var w := rng.randf_range(10.0, 26.0)
	var d := rng.randf_range(10.0, 18.0)
	var h := rng.randf_range(18.0, 58.0)
	var c := _col(rng)
	_put(body, MeshKit.chamfer_box(Vector3(w, h - FLOOR_Y, d), 0.6), _frame(a, r, (h + FLOOR_Y) * 0.5), c)
	if rng.randf() < 0.5:   # setback upper storey
		var h2 := rng.randf_range(6.0, 14.0)
		_put(body, MeshKit.chamfer_box(Vector3(w * 0.6, h2, d * 0.7), 0.4), _frame(a, r, h + h2 * 0.5, rng.randf_range(-w * 0.15, w * 0.15)), c.darkened(0.06))
		h += h2
	if q != "low" and rng.randf() < 0.6:   # roof tank
		_put(body, MeshKit.chamfer_box(Vector3(3.5, 3.0, 3.5), 0.5), _frame(a, r, h + 1.5, rng.randf_range(-w * 0.3, w * 0.3)), c.darkened(0.15))
	if rng.randf() < 0.35:   # mast
		var mh := rng.randf_range(8.0, 18.0)
		var off := rng.randf_range(-w * 0.3, w * 0.3)
		_put(body, MeshKit.chamfer_box(Vector3(0.7, mh, 0.7), 0.0), _frame(a, r, h + mh * 0.5, off), Color(0.14, 0.14, 0.15))
		h += mh
		if rng.randf() < lamp_chance:
			_lamp(lamps, lamp_n, _frame(a, r, h + 0.6, off))
	elif h > 40.0 and rng.randf() < lamp_chance:
		_lamp(lamps, lamp_n, _frame(a, r, h + 0.6))


static func _factory(body: SurfaceTool, lamps: SurfaceTool, lamp_n: Array, rng: RandomNumberGenerator, a: float, r: float, lamp_chance: float, q: String) -> void:
	var w := rng.randf_range(28.0, 50.0)
	var d := rng.randf_range(16.0, 26.0)
	var h := rng.randf_range(11.0, 19.0)
	var c := _col(rng)
	_put(body, MeshKit.chamfer_box(Vector3(w, h - FLOOR_Y, d), 0.5), _frame(a, r, (h + FLOOR_Y) * 0.5), c)
	var teeth := 0 if q == "low" else int(w / 9.0)
	for k in teeth:   # sawtooth roof
		var x := -w * 0.5 + (float(k) + 0.5) * w / teeth
		_put(body, MeshKit.wedge(Vector3(d * 0.9, 4.0, w / teeth * 0.95), 0.85), _frame(a, r, h + 2.0, x, PI * 0.5), c.darkened(0.1))
	for k in rng.randi_range(1, 3):   # chimney stacks
		var sh := rng.randf_range(32.0, 62.0)
		var x := rng.randf_range(-w * 0.4, w * 0.4)
		var cw := rng.randf_range(2.6, 4.2)
		_put(body, MeshKit.chamfer_box(Vector3(cw, sh - FLOOR_Y, cw), 0.0), _frame(a, r + d * 0.3, (sh + FLOOR_Y) * 0.5, x), Color(0.27, 0.2, 0.16))
		_put(body, MeshKit.chamfer_box(Vector3(cw * 1.25, 1.4, cw * 1.25), 0.2), _frame(a, r + d * 0.3, sh - 2.0, x), Color(0.15, 0.14, 0.14))
		if rng.randf() < lamp_chance:
			_lamp(lamps, lamp_n, _frame(a, r + d * 0.3, sh + 0.6, x))


static func _crane(body: SurfaceTool, lamps: SurfaceTool, lamp_n: Array, rng: RandomNumberGenerator, a: float, r: float, lamp_chance: float) -> void:
	var h := rng.randf_range(45.0, 72.0)
	var jib := rng.randf_range(28.0, 44.0)
	var side := -1.0 if rng.randf() < 0.5 else 1.0
	var c := Color(0.3, 0.23, 0.12) if rng.randf() < 0.5 else Color(0.2, 0.2, 0.21)
	_put(body, MeshKit.chamfer_box(Vector3(2.6, h - FLOOR_Y, 2.6), 0.0), _frame(a, r, (h + FLOOR_Y) * 0.5), c)
	_put(body, MeshKit.chamfer_box(Vector3(jib, 1.8, 1.8), 0.0), _frame(a, r, h, side * jib * 0.35), c)
	_put(body, MeshKit.chamfer_box(Vector3(6.0, 3.0, 3.0), 0.3), _frame(a, r, h - 0.5, -side * jib * 0.2), c.darkened(0.2))
	_put(body, MeshKit.chamfer_box(Vector3(0.25, h * 0.35, 0.25), 0.0), _frame(a, r, h - h * 0.175, side * jib * 0.75), Color(0.1, 0.1, 0.1))
	_put(body, MeshKit.chamfer_box(Vector3(1.4, 6.0, 1.4), 0.0), _frame(a, r, h + 3.0), c)
	if rng.randf() < lamp_chance:
		_lamp(lamps, lamp_n, _frame(a, r, h + 6.6))
		_lamp(lamps, lamp_n, _frame(a, r, h + 1.2, side * jib * 0.84))


static func _holder(body: SurfaceTool, rng: RandomNumberGenerator, a: float, r: float, q: String) -> void:
	var wd := rng.randf_range(16.0, 24.0)
	var h := rng.randf_range(16.0, 28.0)
	var c := _col(rng)
	var rings := 2 if q == "low" else 4
	var y := FLOOR_Y
	var seg := (h - FLOOR_Y) / rings
	for k in rings:   # stepped, tapering drum
		var s := wd * (1.0 - 0.08 * k)
		_put(body, MeshKit.chamfer_box(Vector3(s, seg, s), s * 0.28), _frame(a, r, y + seg * 0.5), c.darkened(0.04 * k))
		y += seg


static func _frame(a: float, r: float, y: float, along: float = 0.0, yaw: float = 0.0) -> Transform3D:
	# Local X runs along the ring, local Z points outward.
	var out := Vector3(sin(a), 0.0, cos(a))
	var tang := Vector3(cos(a), 0.0, -sin(a))
	var b := Basis(tang, Vector3.UP, out) * Basis(Vector3.UP, yaw)
	return Transform3D(b, out * r + tang * along + Vector3(0, y, 0))


static func _col(rng: RandomNumberGenerator, shade: float = 1.0) -> Color:
	var c: Color = BODY[rng.randi_range(0, BODY.size() - 1)]
	return c.darkened(rng.randf_range(0.0, 0.18)) * Color(shade, shade, shade, 1.0)


## Appends a MeshKit mesh to `st` with a transform and a vertex colour.
static func _put(st: SurfaceTool, m: ArrayMesh, xf: Transform3D, c: Color) -> void:
	var arr := m.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: Variant = arr[Mesh.ARRAY_INDEX]
	var nb := xf.basis.orthonormalized()
	var order: PackedInt32Array = idx if idx is PackedInt32Array and not (idx as PackedInt32Array).is_empty() else PackedInt32Array(range(v.size()))
	for i in order:
		st.set_color(c)
		st.set_normal((nb * n[i]).normalized() if i < n.size() else Vector3.UP)
		st.add_vertex(xf * v[i])


static func _lamp(st: SurfaceTool, lamp_n: Array, xf: Transform3D) -> void:
	_put(st, MeshKit.chamfer_box(Vector3(1.4, 1.4, 1.4), 0.0), xf, Color(1.0, 0.16, 0.1))
	lamp_n[0] += 1


static func _body_mat() -> Material:
	var m: Material = SurfaceMats.family("concrete", true)
	if m == null:
		var sm := StandardMaterial3D.new()
		sm.vertex_color_use_as_albedo = true
		sm.roughness = 0.95
		m = sm
	return m


static func _lamp_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(1.4, 1.0, 1.0)
	return m


static func _tris(m: ArrayMesh) -> int:
	var t := 0
	for s in m.get_surface_count():
		t += (m.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return t
