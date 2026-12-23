extends Node
## Generated opaque surfaces exercise the review proxy without external art or a GPU.
const Shadow := preload("res://tests/visual/far_shadow.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
	print("  PASS  " if ok else "  FAIL  ", label)


func fixture(rigid := false, mixed := false) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for i in 2:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP if i == 0 else Vector3.DOWN])
		arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
		arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.UP])
		arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2] if i == 0 else [1, 0, 2])
		if rigid:
			arrays[Mesh.ARRAY_BONES] = PackedInt32Array([i, 0, 0, 0, i, 0, 0, 0, i, 0, 0, 0])
			var weights := PackedFloat32Array([1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0])
			if mixed and i == 1:
				weights[0] = 0.5
				weights[1] = 0.5
			arrays[Mesh.ARRAY_WEIGHTS] = weights
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mat := StandardMaterial3D.new()
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh.surface_set_material(i, mat)
	return mesh


func _ready() -> void:
	var part := MeshInstance3D.new()
	part.mesh = fixture()
	part.layers = 5
	part.position = Vector3.ONE
	add_child(part)
	var other := MeshInstance3D.new()
	other.mesh = part.mesh
	add_child(other)
	var mat := part.mesh.surface_get_material(1) as StandardMaterial3D
	var study := Shadow.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	check(study.attach(part) == ERR_UNAVAILABLE, "reject alpha-tested geometry")
	mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	check(study.attach(part) == ERR_UNAVAILABLE, "reject one-sided surfaces")
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.grow = true
	check(study.attach(part) == ERR_UNAVAILABLE, "reject displaced vertices")
	mat.grow = false
	check(part.get_child_count() == 0 and part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
		"rejection leaves the original caster intact")
	check(study.attach(part) == OK and study.attach(part) == ERR_ALREADY_IN_USE, "attach once")
	var caster := study.caster
	if not caster:
		get_tree().quit(1)
		return
	check(caster.mesh.get_surface_count() == 1 and caster.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY \
		and part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "one shadow-only surface")
	check(caster.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] == PackedInt32Array([0, 1, 2, 1, 0, 3]),
		"weld seams without changing winding")
	check(other.mesh == part.mesh and other.get_active_material(1) == mat and other.mesh.get_surface_count() == 2 \
		and other.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "no changes to a shared instance")
	part.hide()
	check(not caster.is_visible_in_tree() and caster.layers == 5 and caster.global_transform == part.global_transform,
		"inherit visibility, layers and placement")
	study.detach()
	study.detach()
	check(not is_instance_valid(caster) and part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
		"detach restores the original caster")
	var rig := Skeleton3D.new()
	add_child(rig)
	var skinned := MeshInstance3D.new()
	skinned.skeleton = NodePath("..")
	skinned.skin = Skin.new()
	for i in 2:
		rig.add_bone("joint%d" % i)
		skinned.skin.add_bind(i, Transform3D.IDENTITY)
	skinned.mesh = fixture(true, true)
	rig.add_child(skinned)
	check(study.attach(skinned) == ERR_UNAVAILABLE, "exclude blended weights")
	skinned.mesh = fixture(true)
	check(study.attach(skinned) == OK, "accept rigid lifts")
	caster = study.caster
	if not caster:
		get_tree().quit(1)
		return
	check(caster.skin == skinned.skin and caster.get_node(caster.skeleton) == rig, "share the original skeleton")
	check(caster.mesh.surface_get_array_len(0) == 6, "do not weld different joints")
	rig.free()
	study.detach()
	print("== %d failed ==" % failures)
	get_tree().quit(1 if failures else 0)
