extends SceneTree
## Bakes the pilot pieces (art/hub/pilot_pieces_v2) into the merged hub NPC
## figures in art/hub/npc/: one scene per top (jacket, hoodie) with one
## skeleton and one single-surface skinned mesh per distance level. Colours,
## hair and headset stay per-instance options (npc_pilot.gdshader); the body
## width stays a blend shape.
##
##   godot --headless --path . -s res://tools/bake_npc_pilots.gd
##
## Run it again after a pilot piece changes, then tests/npc_pilot_test.tscn.

const DIR := "res://art/hub/pilot_pieces_v2/"
const OUT := "res://art/hub/npc/"
const LEVELS := ["", "_lod1", "_lod2"]
const COMMON := ["stage1/base", "stage1/trousers_cargo", "stage1/boots_laced", "stage1/gloves_fingerless", "hair_swept", "headset_visor"]
const TOPS := {"npc_jacket": "stage1/outfit_jacket", "npc_hoodie": "stage2/outfit_hoodie"}
const RANGES := [0.0, 7.0, 18.0, 90.0]

const COAT := 1
const SKIN := 2
const BROW := 3
const ROOT := 4
const LOCK := 5
const CREASE := 6
const TROUSERS := 7
const ACCENT := 8
const GLOW := 9
const HAIR_PIECE := 32
const HEADSET_PIECE := 64

const LAYERS := {"Pilot_Waxed cotton": 1, "Pilot_Twill": 3, "Pilot_Saddle leather": 4, "Pilot_Rescue orange": 5,
	"Pilot_Complexion": 6, "Pilot_Iris": 7, "Pilot_Chestnut": 8}
## Level 0: dye slot by material name.
const MATERIAL_DYE := {"Pilot_Twill": TROUSERS, "Pilot_Complexion": SKIN, "Pilot_Brows": BROW, "Pilot_Hair": ROOT,
	"Pilot_Chestnut": LOCK, "Pilot_Crease": CREASE, "Pilot_Reflective tape": ACCENT, "Pilot_Phosphor": GLOW}
## Levels 1 and 2 are vertex coloured (linear bytes): dye slot by colour.
const COLOR_DYE := {"9b4220": SKIN, "080100": BROW, "090201": ROOT, "130603": LOCK, "230604": CREASE,
	"07090e": TROUSERS, "da4a0a": ACCENT, "17bce4": GLOW}
const METAL := ["0a1014", "753914", "6e837e", "707f8c"]


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for file in TOPS:
		var err := _bake(file, [TOPS[file]] + COMMON)
		if err != OK:
			push_error("bake %s: %s" % [file, error_string(err)])
			quit(1)
			return
	quit()


func _bake(file: String, ids: Array) -> Error:
	var root := Node3D.new()
	root.name = file.to_pascal_case()
	var rig: Skeleton3D
	var skin: Skin
	for level in 3:
		var into := {"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array(), "c": PackedColorArray(),
			"info": PackedByteArray(), "b": PackedInt32Array(), "w": PackedFloat32Array(), "i": PackedInt32Array(),
			"shape": [PackedVector3Array(), PackedVector3Array()], "shape_n": [PackedVector3Array(), PackedVector3Array()]}
		for id: String in ids:
			var scene := load(DIR + id + LEVELS[level] + ".glb").instantiate() as Node3D
			var part := scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
			if rig == null:
				rig = Skeleton3D.new()
				rig.name = "Rig"
				var from := part.get_parent() as Skeleton3D
				for b in from.get_bone_count():
					rig.add_bone(from.get_bone_name(b))
				for b in from.get_bone_count():
					rig.set_bone_parent(b, from.get_bone_parent(b))
					rig.set_bone_rest(b, from.get_bone_rest(b))
				rig.reset_bone_poses()
				root.add_child(rig)
				rig.owner = root
				skin = part.skin.duplicate()
			_merge(into, part.mesh as ArrayMesh, id, level)
			scene.free()
		var node := MeshInstance3D.new()
		node.name = "Level%d" % level
		node.mesh = _commit(into)
		node.skin = skin
		rig.add_child(node)
		node.owner = root
		node.skeleton = NodePath("..")
		node.visibility_range_begin = RANGES[level]
		node.visibility_range_end = RANGES[level + 1]
		# Room for a stride, a raised arm and a seated reach.
		node.custom_aabb = AABB(Vector3(-0.75, -0.1, -0.75), Vector3(1.5, 2.1, 1.5))
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if level < 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.set_meta("no_auto_surface", true)
		print("%s level %d: %d triangles, %d vertices" % [file, level, into.i.size() / 3, into.v.size()])
	var pack := PackedScene.new()
	var err := pack.pack(root)
	root.free()
	return err if err != OK else ResourceSaver.save(pack, OUT + file + ".scn", ResourceSaver.FLAG_COMPRESS)


func _merge(into: Dictionary, mesh: ArrayMesh, id: String, level: int) -> void:
	var piece := HAIR_PIECE if id == "hair_swept" else (HEADSET_PIECE if id == "headset_visor" else 0)
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		var mat := mesh.surface_get_material(s) as BaseMaterial3D
		var label := mesh.surface_get_name(s)
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var colors: PackedColorArray = a[Mesh.ARRAY_COLOR] if a[Mesh.ARRAY_COLOR] else PackedColorArray()
		var uvs: PackedVector2Array = a[Mesh.ARRAY_TEX_UV] if a[Mesh.ARRAY_TEX_UV] else PackedVector2Array()
		var base: int = into.v.size()
		into.v.append_array(verts)
		into.n.append_array(a[Mesh.ARRAY_NORMAL])
		into.b.append_array(a[Mesh.ARRAY_BONES])
		into.w.append_array(a[Mesh.ARRAY_WEIGHTS])
		if uvs.is_empty():
			uvs.resize(verts.size())
		into.uv.append_array(uvs)
		var shapes := mesh.surface_get_blend_shape_arrays(s)
		for k in 2:
			var at := -1
			for b in mesh.get_blend_shape_count():
				if String(mesh.get_blend_shape_name(b)) == ["Body_Slim", "Body_Broad"][k]:
					at = b
			into.shape[k].append_array(shapes[at][Mesh.ARRAY_VERTEX] if at >= 0 else verts)
			into.shape_n[k].append_array(shapes[at][Mesh.ARRAY_NORMAL] if at >= 0 else a[Mesh.ARRAY_NORMAL])
		# The undersuit is inside the clothes. Only its collar can be seen.
		var hidden := PackedByteArray()
		hidden.resize(verts.size())
		for v in verts.size():
			var dye := 0
			var layer := 0
			var col := Color.WHITE
			var rough := mat.roughness
			var metal := mat.metallic
			var undersuit := false
			if level == 0:
				dye = MATERIAL_DYE.get(label, 0)
				layer = LAYERS.get(label, 0)
				if label == "Pilot_Waxed cotton":
					var top := "outfit" in id
					dye = COAT if top else ACCENT
					layer = 2 if id.ends_with("hoodie") else 1
				if layer == 0 and dye == 0:
					col = mat.albedo_color
				undersuit = id.ends_with("base") and label == "Pilot_Nitrile rubber"
			else:
				var key := colors[v].to_html(false)
				dye = COLOR_DYE.get(key, 0)
				if key == "b22002":
					dye = COAT if "outfit" in id else ACCENT
				if dye == 0:
					col = colors[v].linear_to_srgb()
				if key in METAL:
					metal = 0.6
					rough = 0.36
				undersuit = id.ends_with("base") and key == "05070b"
			hidden[v] = 1 if undersuit and verts[v].y < 1.46 else 0
			into.c.append(col)
			into.info.append_array([dye + piece, layer, int(rough * 255.0), int(metal * 255.0)])
		for t in range(0, indices.size(), 3):
			if hidden[indices[t]] and hidden[indices[t + 1]] and hidden[indices[t + 2]]:
				continue
			for k in 3:
				into.i.append(base + indices[t + k])


func _commit(into: Dictionary) -> ArrayMesh:
	var used := {}
	var order := PackedInt32Array()
	var index := PackedInt32Array()
	for i in into.i:
		if not used.has(i):
			used[i] = order.size()
			order.append(i)
		index.append(used[i])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var c := PackedColorArray()
	var info := PackedByteArray()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var shapes := [[], []]
	for k in 2:
		shapes[k].resize(Mesh.ARRAY_MAX)
		shapes[k][Mesh.ARRAY_VERTEX] = PackedVector3Array()
		shapes[k][Mesh.ARRAY_NORMAL] = PackedVector3Array()
	for i in order:
		v.append(into.v[i])
		n.append(into.n[i])
		uv.append(into.uv[i])
		c.append(into.c[i])
		for k in 4:
			info.append(into.info[i * 4 + k])
			bones.append(into.b[i * 4 + k])
			weights.append(into.w[i * 4 + k])
	for k in 2:
		var sv := PackedVector3Array()
		var sn := PackedVector3Array()
		for i in order:
			sv.append(into.shape[k][i])
			sn.append(into.shape_n[k][i])
		shapes[k][Mesh.ARRAY_VERTEX] = sv
		shapes[k][Mesh.ARRAY_NORMAL] = sn
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_COLOR] = c
	arrays[Mesh.ARRAY_CUSTOM0] = info
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = index
	into.v = v
	into.i = index
	var mesh := ArrayMesh.new()
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	mesh.add_blend_shape(&"Body_Slim")
	mesh.add_blend_shape(&"Body_Broad")
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes, {},
		Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.surface_set_name(0, "npc_pilot")
	return mesh
