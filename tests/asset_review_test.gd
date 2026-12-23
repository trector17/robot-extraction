extends Node
## Runtime GLB round trip, pose sampling, perspective fit and preset budgets.

const Review := preload("res://tests/visual/asset_review.gd")

var checks := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
	print("  PASS  " if ok else "  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _fixture(path: String) -> Error:
	var subject := Node3D.new()
	subject.name = "Fixture"
	var movable := MeshInstance3D.new()
	movable.name = "Arm"
	var shape := BoxMesh.new()
	shape.size = Vector3(3, 1, 0.7)
	shape.material = StandardMaterial3D.new()
	movable.mesh = shape
	movable.position = Vector3(3, 2, 1)
	subject.add_child(movable)
	var player := AnimationPlayer.new()
	subject.add_child(player)
	var anim := Animation.new()
	var index := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(index, "Arm")
	anim.position_track_insert_key(index, 0.0, movable.position)
	anim.position_track_insert_key(index, 1.0, movable.position + Vector3.UP)
	var library := AnimationLibrary.new()
	library.add_animation("Extend", anim)
	player.add_animation_library("", library)
	add_child(subject)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var error := doc.append_from_scene(subject, state)
	if error == OK:
		error = doc.write_to_filesystem(state, path)
	subject.free()
	return error


func _run() -> void:
	var path := ProjectSettings.globalize_path("user://asset_review_%d.glb" % OS.get_process_id())
	check(_fixture(path) == OK, "generated a temporary animated GLB outside the project")
	var bad := Review.new()
	add_child(bad)
	for opts: Dictionary in [{"studio":"wrong"}, {"camera":"wrong"}, {"time":1}, {"angle":"oops"},
			{"elevation":-10}, {"lens":"0"}, {"model":"res://example.glb"}]:
		opts.get_or_add("model", path)
		var error := await bad.prepare(opts)
		check(not error.is_empty(), "rejects invalid argument %s" % opts.keys()[0])
	bad.free()
	for opts: Dictionary in [{"animation":"Missing"}, {"animation":"Extend", "time":"1.5"}]:
		var invalid := Review.new()
		add_child(invalid)
		opts["model"] = path
		var error := await invalid.prepare(opts)
		check(not error.is_empty(), "rejects missing clips and times outside the animation")
		invalid.free()
	for opt: Array in [["neutral", "three-quarter", 1], ["yard", "side", 3], ["hub", "top", 2]]:
		Settings.apply_preset(opt[2], false)
		get_window().size = Vector2i(900, 1600) if opt[0] == "hub" else Vector2i(1600, 900)
		var review := Review.new()
		add_child(review)
		var params := {"model":path, "studio":opt[0], "camera":opt[1], "animation":"Extend", "time":"0.5"}
		if opt[0] != "neutral":
			params["lens"] = "60"
		var error := await review.prepare(params)
		check(error.is_empty(), "load and pose %s %s" % [opt[0], error])
		if not error.is_empty():
			review.free()
			continue
		await get_tree().process_frame
		var center := review.bounds.get_center()
		check(center.is_equal_approx(Vector3(3, 2.5, 1)), "sampled motion stays frozen at half a second")
		check(review.stage.global_position.is_equal_approx(Vector3(3, 2, 1)), "stage follows the posed contact point")
		var part := review.model.find_child("Arm", true, false) as MeshInstance3D
		check(part and part.has_meta("no_auto_surface") and not part.get_active_material(0).has_meta("surface_family"), "GLB materials survive the automatic pass")
		var env := (review.stage.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment).environment
		check(env.ssil_enabled == (opt[2] == 3) and env.ssr_enabled == (opt[2] >= 2) and env.volumetric_fog_enabled == (opt[0] == "yard" and opt[2] == 3), "PostFX budget for %s" % opt[0])
		check((review.camera.attributes != null) == (opt[0] != "neutral" and opt[2] >= 2), "far blur stays on high-quality industrial sets")
		var rect := get_viewport().get_visible_rect()
		if params.has("lens"):
			# Use the exported pixels. The logical canvas rounds off fractional
			# dimensions when fitting the project's 1600 × 900 design space.
			var half_horizontal := tan(deg_to_rad(review.camera.fov) * 0.5) * Vector2(get_window().size).aspect()
			check(is_equal_approx(half_horizontal, 18.0 / 60.0), "60 mm lens uses a 36 mm horizontal gate (window %s, canvas %s)" % [get_window().size, rect.size])
		else:
			check(is_equal_approx(review.camera.fov, 32.0), "default camera uses a 32-degree vertical field of view")
		var fits := true
		var reaches_edge := false
		for point in review._vertices():
			var uv := (review.camera.unproject_position(point) - rect.position) / rect.size
			var radius := (uv - Vector2.ONE * 0.5).abs()
			fits = fits and not review.camera.is_position_behind(point) and maxf(radius.x, radius.y) <= 0.421
			reaches_edge = reaches_edge or maxf(radius.x, radius.y) > 0.41
		check(fits and reaches_edge, "subject fills the frame with safe margins in %s view" % opt[1])
		review.free()
	DirAccess.remove_absolute(path)
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
