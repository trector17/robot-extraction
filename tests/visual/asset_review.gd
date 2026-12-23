extends Node3D
## One-shot inspection of a Blender GLB outside the project. See docs/art-review.md.

const Lighting := preload("res://tests/visual/review_lighting.gd")
const VIEWS := {
	"three-quarter": Vector2(32, 13), "front": Vector2.ZERO, "side": Vector2(90, 0),
	"back": Vector2(180, 0), "top": Vector2(0, 90),
}
const FILL := 0.84
var model: Node3D
var camera: Camera3D
var bounds: AABB
var stage: Node3D


func _ready() -> void:
	# Tests instantiate the script on a separate node and call prepare() directly.
	if get_tree().current_scene == self:
		_capture.call_deferred()


func _capture() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		if parts.size() == 2:
			args[parts[0]] = parts[1]
	var output := String(args.get("out", ""))
	if not _external_file(output, "png"):
		_fail("Supply --out=/absolute/path.png outside the project.")
		return
	if DisplayServer.get_name() == "headless":
		_fail("PNG capture needs a rendering device. Use an off-screen display.")
		return
	# Optional still-only supersampling. Never persist this to player settings.
	match args.get("aa", "preset"):
		"final":
			get_window().scaling_3d_scale = 2.0
			get_window().screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
		"preset":
			pass
		_:
			_fail("Use --aa=preset or --aa=final.")
			return
	var problem := await prepare(args)
	if not problem.is_empty():
		_fail(problem)
		return
	# Let the sky, shadow maps and screen-space passes settle at the selected pose.
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var error := DirAccess.make_dir_recursive_absolute(output.get_base_dir())
	if error == OK:
		error = image.save_png(output)
	if error != OK:
		_fail("Cannot write %s (%s)." % [output, error_string(error)])
		return
	print("Saved ", output, " ", image.get_size(), " at ", PostFX.quality(), " quality. Bounds in metres ", bounds)
	get_tree().quit()


func _fail(problem: String) -> void:
	printerr("Asset review: ", problem)
	get_tree().quit(1)


static func _external_file(path: String, ext: String) -> bool:
	return path.is_absolute_path() and path.get_extension().to_lower() == ext \
		and not ProjectSettings.localize_path(path.simplify_path()).begins_with("res://")


## Return a diagnostic instead of saving an empty or misleading frame.
func prepare(args: Dictionary) -> String:
	var path := String(args.get("model", ""))
	if not _external_file(path, "glb") or not FileAccess.file_exists(path):
		return "Supply --model=/absolute/path.glb outside the project."
	var studio := String(args.get("studio", "neutral"))
	if studio not in ["neutral", "yard", "hub"]:
		return "Unknown studio '%s'. Choose neutral, yard or hub." % studio
	var view := String(args.get("camera", "three-quarter"))
	if not VIEWS.has(view):
		return "Unknown camera '%s'. Choose from %s." % [view, VIEWS.keys()]
	for key in ["angle", "elevation", "time", "lens"]:
		if args.has(key) and (not str(args[key]).is_valid_float() or not is_finite(float(args[key]))):
			return "Invalid --%s." % key
	var degrees: Vector2 = VIEWS[view]
	var angle := deg_to_rad(float(args.get("angle", degrees.x)))
	var elevation := deg_to_rad(float(args.get("elevation", degrees.y)))
	if elevation < 0.0 or elevation > PI / 2.0:
		return "Elevation must be between 0 and 90 degrees."
	var focal_length := float(args.get("lens", 0.0))
	if args.has("lens") and focal_length <= 0.0:
		return "Lens focal length in mm must be positive."
	var clip := String(args.get("animation", ""))
	if args.has("time") and clip.is_empty():
		return "--time requires --animation."
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_file(path, state)
	if error != OK:
		return "Cannot read GLB (%s)." % error_string(error)
	model = document.generate_scene(state) as Node3D
	if not model:
		return "GLB has no usable scene."
	# Keep authored materials intact when PostFX starts the automatic surface pass.
	for part in model.find_children("*", "MeshInstance3D", true, false):
		part.set_meta("no_auto_surface", true)
	for light in model.find_children("*", "Light3D", true, false):
		light.visible = false
	add_child(model)
	var problem := _pose(clip, float(args.get("time", 0.0)))
	if not problem.is_empty():
		return problem
	await get_tree().process_frame
	var points := _vertices()
	if points.is_empty():
		return "No visible mesh geometry in GLB."
	bounds = AABB(points[0], Vector3.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	var span := bounds.size[bounds.size.max_axis_index()]
	if not is_finite(span) or span < 0.0001:
		return "Invalid or empty model bounds."
	_frame(points, angle, elevation, span, studio, focal_length)
	stage = Lighting.build(self, studio, bounds, angle)
	return ""


func _pose(clip: String, seconds: float) -> String:
	var names := PackedStringArray()
	var match_player: AnimationPlayer
	for child in model.find_children("*", "AnimationPlayer", true, false):
		var player := child as AnimationPlayer
		player.stop()
		names.append_array(player.get_animation_list())
		if not clip.is_empty() and player.has_animation(clip):
			match_player = player
	print("Animations ", names)
	if clip.is_empty():
		return ""
	if not match_player:
		return "Unknown animation '%s'. Available clips %s." % [clip, names]
	var length := match_player.get_animation(clip).length
	if seconds < 0.0 or seconds > length + 0.00001:
		return "Time must be between 0 and %.4f seconds for '%s'." % [length, clip]
	match_player.play(clip)
	match_player.seek(minf(seconds, length), true)
	match_player.pause()
	return ""


## Use actual vertex positions. Rotated, off-centre or partly extended parts
## otherwise leave too much space around the subject or float above the floor.
func _vertices() -> PackedVector3Array:
	var points := PackedVector3Array()
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var part := node as MeshInstance3D
		if not part.is_visible_in_tree() or not part.mesh:
			continue
		var mesh := part.mesh
		if part.skin and part.get_node_or_null(part.skeleton) is Skeleton3D:
			var posed := part.bake_mesh_from_current_skeleton_pose()
			if posed:
				mesh = posed
		for surface in mesh.get_surface_count():
			var vertices: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			points.append_array(part.global_transform * vertices)
	return points


## For every projected point, abs(x - center.x) must be <= (distance - z)
## times the horizontal half-angle tangent. The extrema of x ± z*tan give
## both the minimum distance and the framing centre. Repeat for y.
func _frame(points: PackedVector3Array, angle: float, elevation: float, span: float, studio: String, focal_length: float) -> void:
	camera = Camera3D.new()
	camera.name = "ReviewCamera"
	var screen := Vector2(get_window().size)
	var aspect := screen.x / screen.y
	# Match the horizontal 36 mm sensor in Blender, including portrait shots.
	camera.fov = rad_to_deg(2.0 * atan(18.0 / (aspect * focal_length))) if focal_length > 0.0 else 32.0
	add_child(camera)
	var axes := Basis(Vector3.UP, angle) * Basis(Vector3.RIGHT, -elevation)
	var slope := Vector2(aspect, 1) * tan(deg_to_rad(camera.fov) * 0.5) * FILL
	var hi := -Vector2.INF
	var lo := Vector2.INF
	var front := -INF
	var back := INF
	for p in Transform3D(axes.inverse(), Vector3.ZERO) * points:
		var xy := Vector2(p.x, p.y)
		hi = hi.max(xy + p.z * slope)
		lo = lo.min(xy - p.z * slope)
		front = maxf(front, p.z)
		back = minf(back, p.z)
	var center := (hi + lo) * 0.5
	var dist := (hi - lo) * 0.5 / slope
	var depth := maxf(front + span * 0.1, maxf(dist.x, dist.y))
	camera.near = span * 0.01
	camera.far = depth - front + span * 30.0
	camera.global_transform = Transform3D(axes, axes * Vector3(center.x, center.y, depth))
	if studio != "neutral" and PostFX.quality() in ["high", "ultra"]:
		var lens := CameraAttributesPractical.new()
		lens.dof_blur_far_enabled = true
		lens.dof_blur_far_distance = depth - back + 0.06 * span
		lens.dof_blur_far_transition = 0.85 * span
		lens.dof_blur_amount = 0.12
		camera.attributes = lens
	camera.make_current()
