extends Node
## Surface materials (Dec 24 texture feedback): every baked surface is there
## and fits its settings, low quality stays on plain materials, steam uses
## drawn wisps, plants grow only out of cracks on a slab, and dirt tracks are
## one soft-edged ribbon, not boxes laid on the road.
##
## Run headless:  godot --headless --path . res://tests/surface_mats_test.tscn

const YardGrass := preload("res://scripts/visual/yard_grass.gd")
const DirtRoad := preload("res://scripts/deploy/dirt_road.gd")
const WindowRoom := preload("res://scripts/visual/window_room.gd")

var checks := 0
var failed := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	GameState.save_path = "user://surface_mats_test_save.json"
	GameState.new_game()
	var before := PostFX.quality()
	PostFX.set_quality("medium", false)
	_textures()
	_materials()
	_object_brightness()
	_tiers()
	_steam(true)
	_plants()
	_tracks()
	PostFX.set_quality("low", false)
	_low()
	_steam(false)
	PostFX.set_quality(before, false)
	print("surface_mats_test: %d checks, %d failed" % [checks, failed])
	get_tree().quit(1 if failed else 0)


func _textures() -> void:
	for surface in SurfaceMats.SURFACES:
		var c := SurfaceMats.surface_tex(surface, "c")
		var n := SurfaceMats.surface_tex(surface, "n")
		if c == null or n == null:
			check(false, surface + " has both textures")
			continue
		var img := c.get_image()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(16, 16, Image.INTERPOLATE_BILINEAR)
		# The old look was a soft cloud: big areas far darker than the rest.
		var dark := 0
		var mean := 0.0
		for i in 256:
			mean += img.get_pixel(i % 16, i / 16).get_luminance() / 256.0
		for i in 256:
			if img.get_pixel(i % 16, i / 16).get_luminance() < mean * 0.5:
				dark += 1
		check(c.get_size() == n.get_size() and dark <= 8, "%s: a pair, without dark clouds (%d of 256)" % [surface, dark])


func _materials() -> void:
	for fam in SurfaceMats.FAMILIES:
		var set_up: Dictionary = SurfaceMats.FAMILIES[fam]
		var surface := String(set_up.get("surface", fam))
		var m := SurfaceMats.family(fam) as ShaderMaterial
		check(SurfaceMats.SURFACES.has(surface) and m != null
			and m.get_shader_parameter("col_map") == SurfaceMats.surface_tex(surface, "c"), fam + " wears its own surface")
	for fam in SurfaceMats.OBJECT_FAMILIES:
		var m := SurfaceMats.detail_family(StandardMaterial3D.new(), fam)
		check(m.albedo_texture != null and m.normal_enabled, fam + " object finish is textured")
	var a := SurfaceMats.solid("paint", Color.RED)
	check(a != null and a == SurfaceMats.solid("paint", Color.RED) and a != SurfaceMats.solid("paint", Color.BLUE),
		"one shared material per colour")
	check(WindowRoom.material(0.5, 0.6, 1.0) != null, "windows show a room")


## Robots, crates and props multiply the texture straight onto their colour, so
## a dark texture would make them all darker.
func _object_brightness() -> void:
	for fam in SurfaceMats.OBJECT_FAMILIES:
		var img := SurfaceMats.detail_family(StandardMaterial3D.new(), fam).albedo_texture.get_image()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		img.srgb_to_linear()
		img.resize(16, 16, Image.INTERPOLATE_TRILINEAR)
		var mean := Color(0, 0, 0)
		for i in 256:
			mean += img.get_pixel(i % 16, i / 16) / 256.0
		if fam == "rust":
			check(mean.r > 0.7 and mean.r > mean.g * 1.7 and mean.g > mean.b * 1.7, "rusty objects are orange-brown %s" % mean)
		else:
			check(mean.get_luminance() > 0.65, "%s does not darken objects (%.2f)" % [fam, mean.get_luminance()])


## Medium runs the lean shaders; a live change of preset moves every material.
func _tiers() -> void:
	var ground := SurfaceMats.family("asphalt") as ShaderMaterial
	var road := DirtRoad.material() as ShaderMaterial
	var tile: Variant = ground.get_shader_parameter("tile")
	for q in ["high", "medium", "ultra", "medium"]:
		PostFX.set_quality(q, false)
		PostFX.refresh(self)
		var tail := "_lean.gdshader" if q == "medium" else ".gdshader"
		check(ground.shader.resource_path.get_file() == "surface_family" + tail
			and road.shader.resource_path.get_file() == "dirt_road" + tail
			and ground.get_shader_parameter("tile") == tile, q + " runs the right surface shader")
	var full := SurfaceMats._shader("surface_family").get_shader_uniform_list().size()
	check(full > 20 and full == SurfaceMats._shader("surface_family_lean").get_shader_uniform_list().size(),
		"both versions take the same settings (%d)" % full)


func _steam(detailed: bool) -> void:
	var p := VfxKit.steam(12, 3.0, 1.0, 0.3, 0.5)
	var m := p.material_override as StandardMaterial3D
	check(m.albedo_texture != null and m.particles_anim_h_frames == 2 and p.color_ramp.colors[-1].a == 0.0,
		"steam is drawn wisps that fade out")
	check(p.amount == (12 if detailed else 6) and m.proximity_fade_enabled == detailed,
		"steam cost for " + PostFX.quality())
	p.free()


## Open earth for x < 0, a slab for x > 0.
func _plants() -> void:
	var plan := YardGrass.plan(90.0, func(_x: float, _z: float) -> int: return 0, Vector3(0, 0, 80),
		func(x: float, _z: float) -> bool: return x > 0.0)
	var cracks: Array[Transform3D] = []
	var tufts: Array[Vector3] = []
	for corner in plan:
		for kind in plan[corner]:
			for xf: Transform3D in plan[corner][kind]:
				xf.origin += corner
				if kind == "tuft":
					tufts.append(xf.origin)
				else:
					cracks.append(xf)
	var on_earth := 0
	var on_slab := 0
	var astray := 0
	for at in tufts:
		if at.x < 0.0:
			on_earth += 1
			continue
		on_slab += 1
		var rooted := false
		for c in cracks:
			rooted = rooted or c.origin.distance_to(at) < c.basis.x.length() * 0.5
		astray += 0 if rooted else 1
	check(cracks.size() > 20 and on_earth > 100 and on_slab > 20, "grass on earth (%d), in cracks (%d)" % [on_earth, on_slab])
	check(astray == 0, "no plant grows out of whole concrete (%d)" % astray)
	check(cracks.all(func(c: Transform3D) -> bool: return c.origin.x > 0.0), "cracks only in the slab")


class FlatGround:
	var root: Node3D
	func ground_y(_p: Vector3) -> float:
		return 0.0


func _tracks() -> void:
	var g := FlatGround.new()
	g.root = Node3D.new()
	add_child(g.root)
	var col := Color(0.4, 0.3, 0.2)
	var runs := [{"from": Vector3(0, 0, 0), "to": Vector3(20, 0, 0), "width": 7.0, "col": col},
		{"from": Vector3(20, 0, 0), "to": Vector3(34, 0, 12), "width": 7.0, "col": col}]
	var road := {"from": Vector3(0, 0, -30), "to": Vector3(0, 0, 30), "width": 9.0}
	var joined := DirtRoad.tracks(runs)
	check(joined.size() == 1 and joined[0]["pts"].size() == 3, "pieces that meet become one track")
	var mi := DirtRoad.build(g, runs, [road])
	var arrays := mi.mesh.surface_get_arrays(0)
	var pts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var over := 0
	var off := 0
	for p in pts:
		if absf(p.x) < 4.0:
			over += 1 if p.y > 0.08 else -999
		elif p.x > 12.0:
			off += 1 if p.y < 0.06 else -999
	check(mi.mesh.get_surface_count() == 1 and over > 0 and off > 0, "dirt lies on the ground and spills over the asphalt")
	check(mi.mesh.get_aabb().position.x < -3.0 and mi.mesh.get_aabb().end.x > 37.0, "dirt runs on past the end of the track")
	g.root.free()


func _low() -> void:
	check(SurfaceMats.family("rust") is StandardMaterial3D, "low quality: plain map material")
	check(SurfaceMats.detail_family(StandardMaterial3D.new(), "rust").albedo_texture == null, "low quality: plain objects")
	check(WindowRoom.material(0.5, 0.6, 1.0) == null, "low quality: plain windows")
