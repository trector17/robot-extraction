extends "res://tests/visual/rustfield_field_review.gd"
## Local wear for the review gantry. Its roads, collision and navigation stay intact.

const WEAR := """
shader_type spatial;
render_mode depth_draw_never, cull_disabled;
uniform sampler2D mask : filter_linear_mipmap_anisotropic, repeat_disable;

void fragment() {
	// Linear data channels. Alpha stores rust, not the opacity of the whole tile.
	vec4 wear = texture(mask, UV);
	float paint = wear.g * 0.86;
	float oil = wear.b * 0.92;
	float rust = wear.a * 0.69;
	vec3 undercoat = mix(vec3(0.024, 0.019, 0.014), vec3(0.23, 0.064, 0.017), rust);
	vec3 colour = mix(undercoat, vec3(0.94, 0.61, 0.17), paint);
	ALBEDO = mix(colour, vec3(0.009, 0.012, 0.013), oil);
	float dry = max(wear.r * 0.78, max(rust, paint));
	ALPHA = max(dry, oil);
	ROUGHNESS = mix(0.91 - paint * 0.19, 0.11, oil);
	SPECULAR = mix(0.27, 0.68, oil);
}
"""

# X, Z, yaw (degrees), scale. Keep plants at broken joints and equipment edges.
const CLUMPS := [
	Vector4(5.06, -1.04, 13, 0.93), Vector4(4.78, -1.35, -34, 0.51),
	Vector4(2.64, -0.83, -7, 0.68), Vector4(2.37, -0.75, 164, 0.40),
	Vector4(1.29, 0.29, 11, 0.48), Vector4(0.96, 0.08, -21, 0.29),
	Vector4(5.64, 1.39, 33, 1.08), Vector4(5.11, 1.34, 75, 0.77),
	Vector4(-5.54, -0.15, -7, 1.0), Vector4(-5.51, -0.86, 63, 0.81),
	Vector4(-4.05, -2.36, 22, 0.37), Vector4(-3.56, -2.33, 173, 0.45),
	Vector4(3.83, -2.27, 143, 0.35), Vector4(-5.63, 2.42, -35, 0.93),
	Vector4(3.88, -5.74, 64, 0.61), Vector4(3.81, -6.12, 91, 0.78)
]

var ground: Node3D
var heap: Node3D
var weeds: MultiMeshInstance3D


func setup(models_dir: String, hour: float = 15.25) -> bool:
	if not super.setup(models_dir, hour):
		return false
	ground = Node3D.new()
	ground.name = "Apron"
	models.add_child(ground)
	var image := Image.load_from_file(models_dir.path_join("apron.png"))
	if image == null or image.is_empty() or image.get_width() != image.get_height() or image.get_format() != Image.FORMAT_RGBA8:
		push_error("Expected a square RGBA8 apron.png")
		return false
	ground.add_child(surface(image))
	heap = load_model(models_dir.path_join("breakers_heap.glb"))
	if heap == null:
		return false
	ground.add_child(heap)
	heap.position = Vector3(3.79, 0, -0.44)
	heap.rotation.y = deg_to_rad(-168)
	heap.name = "BreakersHeap"
	var clump := load_model(models_dir.path_join("dock_weeds.glb"))
	if clump == null:
		return false
	var parts := clump.find_children("*", "MeshInstance3D", true, false)
	if parts.size() != 1:
		clump.free()
		push_error("Expected one batched dock_weeds mesh")
		return false
	weeds = scatter(parts.front())
	clump.free()
	ground.add_child(weeds)
	return true


func set_view(view: String) -> void:
	if view == "scrap" or (view == "detail" and "--closeup=heap" in OS.get_cmdline_user_args()):
		robot.visible = false
		camera.position = anchor + Vector3(1.73, 1.32, -3.79)
		camera.look_at(anchor + Vector3(3.64, 0.54, -0.42))
		camera.fov = 34.0
	else:
		super.set_view(view)


static func scatter(source: MeshInstance3D) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = source.mesh
	batch.instance_count = CLUMPS.size()
	for i in CLUMPS.size():
		var p: Vector4 = CLUMPS[i]
		var basis := Basis(Vector3.UP, deg_to_rad(p.z)).scaled(Vector3.ONE * p.w)
		batch.set_instance_transform(i, Transform3D(basis, Vector3(p.x, 0, p.y)) * source.transform)
	var plants := MultiMeshInstance3D.new()
	plants.name = "DockWeeds"
	plants.set_meta("review_asset", "dock_weeds")
	plants.set_meta("no_auto_surface", true)
	plants.multimesh = batch
	plants.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return plants


static func surface(image: Image) -> MeshInstance3D:
	image.generate_mipmaps()
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = WEAR
	material.set_shader_parameter("mask", ImageTexture.create_from_image(image))
	var plane := PlaneMesh.new()
	plane.size = Vector2(16, 16)
	plane.material = material
	var node := MeshInstance3D.new()
	node.name = "SlabJoints"
	node.set_meta("no_auto_surface", true)
	node.mesh = plane
	node.position.y = 0.009
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node
