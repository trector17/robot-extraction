class_name PartModels
extends RefCounted
## Trial adapter for the imported GLB part models under art/robots/ (PR 259).
##
## ON by default (Tyler, 12/23). The old code-built parts stay as the fallback:
## start with the user argument `--code-parts` (after `--`), set the environment
## variable SCRAPLINE_CODE_PARTS=1, or set the project setting scrapline/glb_parts
## to false. (`--glb-parts` is still accepted and means "on".) RobotBuilder.build()
## uses a GLB for every slot that has one and keeps the code-built part for the
## rest, so one robot can mix both.
##
## Every part has three files: <id>.glb (close), <id>_lod1.glb (distance) and
## <id>_lod2.glb (100 m and beyond). PartLod swaps them by camera distance.
##
## The rig comes from the glTF node extras (`rig_role`, see art/robots/README.md):
##   hip / knee / foot            biped legs      spider_hip / quad_hip   other legs
##   wheel (wheel_radius, spin_axis)              hover (bob)  thruster (flame)
##   spinner (spin_axis, spin_speed)              muzzle
##   track + belt_surface         one belt mesh per side; animated by a vertex
##                                shader (belt_rest, belt_count, belt_radius ...)
## Not animated yet: stroke (Slide / Punch), jaw, steering, chain links.

const ROOT := "res://art/robots/"
const STARTER := ["battery_core", "buzz_saw", "light_frame", "scout_wheels", "scrap_rifle", "scrap_visor"]
const TEX_WEAR := "res://art/robots/starter/enamel_wear.png"
const TEX_NORMAL := "res://art/robots/starter/enamel_normal.png"
const TEX_RM := "res://art/robots/starter/enamel_rm.png"
const TEX_ALLOY := "res://art/robots/starter/alloy.png"
const BELT_SHADER := "res://scripts/robot/belt_track.gdshader"
const MAX_SHOES := 32

static var enabled := _default_enabled()


static func _default_enabled() -> bool:
	var args := OS.get_cmdline_user_args()
	if args.has("--glb-parts") or OS.get_environment("SCRAPLINE_GLB_PARTS") == "1":
		return true
	if args.has("--code-parts") or OS.get_environment("SCRAPLINE_CODE_PARTS") == "1":
		return false
	return bool(ProjectSettings.get_setting("scrapline/glb_parts", true))
## Use the shared 2048 px textures. Off = flat colours only (cheaper).
static var textures := not OS.get_cmdline_user_args().has("--glb-no-textures")
## Which detail level RobotBuilder.build() uses (Robot sets 1 for raid bots, PartLod fixes it).
static var build_lod := 0
## Automatic distance switching (PartLod). `--glb-no-lod` keeps everything close-up for A/B runs.
static var auto_lod := not OS.get_cmdline_user_args().has("--glb-no-lod")

## Distance and far models merge their still meshes per material (fewer draw calls). `--glb-no-merge` turns it off.
static var merge_far := not OS.get_cmdline_user_args().has("--glb-no-merge")

## The code-built legs push their wheels and feet a few centimetres below the
## robot's ground line (a firm grip, no gap); the models stand exactly on it.
## Sinking the model by the same amount keeps the wheels from looking raised.
## Measured with tests/model_trial/ground_probe. Hover and jet legs are left alone.
const GROUND_SINK := {
	"junk_wheels": 0.038, "cartwheel_bogies": 0.029, "creeper_crawlers": 0.1, "comp_hover_wheels": 0.039,
	"scout_wheels": 0.037, "pogo_struts": 0.02, "slag_walkers": 0.04, "tick_rig": 0.1, "huntsman_stalker": 0.1,
	"lynx_runners": 0.075, "gyro_monowheel": 0.032, "razorrim_wheels": 0.116, "colossus_walker": 0.03, "titan_stride": 0.01,
}

static var _scenes := {}
static var _tex := {}
static var _belts := {}   # "id:lod:node" -> {mesh, mat, per_m}
static var _belt_shader: Shader = null


static func path_of(id: String, lod: int = 0) -> String:
	if id == "":
		return ""
	var suffix := "" if lod <= 0 else "_lod%d" % clampi(lod, 1, 2)
	if STARTER.has(id):
		return "%sstarter/%s%s.glb" % [ROOT, id, suffix]
	var slot := String(PartDB.get_part(id).get("slot", ""))
	return "%scatalog/%s/%s%s.glb" % [ROOT, slot, id, suffix]


static func ground_sink(id: String) -> float:
	return float(GROUND_SINK.get(id, 0.0))


static func has_model(id: String) -> bool:
	if not enabled:
		return false
	var p := path_of(id)
	return p != "" and ResourceLoader.exists(p)


static func _scene(id: String, lod: int) -> PackedScene:
	var key := "%s:%d" % [id, lod]
	if not _scenes.has(key):
		var p := path_of(id, lod)
		_scenes[key] = load(p) if ResourceLoader.exists(p) else load(path_of(id, 0))
	return _scenes[key]


static func _texture(path: String) -> Texture2D:
	if not _tex.has(path):
		_tex[path] = load(path) if ResourceLoader.exists(path) else null
	return _tex[path]


## Loads a part model at detail level `lod` (0 close, 1 distance, 2 far), dresses
## its materials and returns its root (not yet in the tree). `team` "enemy"
## pushes the paint toward red like RobotBuilder.part_color.
static func instance(id: String, team: String = "player", lod: int = 0) -> Node3D:
	var root := _scene(id, lod).instantiate() as Node3D
	root.set_meta("part_model", id)
	root.set_meta("part_team", team)
	root.set_meta("part_lod", lod)
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		_dress(mi as MeshInstance3D, team)
	if lod <= 1:
		_prepare_belts(root, id, lod)
	if lod >= 1 and merge_far:
		_merge_static(root, lod)
	return root


static func _dress(mi: MeshInstance3D, team: String) -> void:
	var src: Material = mi.mesh.surface_get_material(0) if mi.mesh and mi.mesh.get_surface_count() > 0 else null
	var m := (src.duplicate() as StandardMaterial3D) if src is StandardMaterial3D else StandardMaterial3D.new()
	var role := "none"
	var look := String(src.resource_name) if src else ""
	match look:
		"Primary": role = "primary"
		"Secondary": role = "secondary"
		"Trim": role = "trim"
		"Glow", "Emitter": role = "glow"
	if team == "enemy" and (role == "primary" or role == "secondary"):
		m.albedo_color = m.albedo_color.lerp(Color(0.6, 0.18, 0.12), 0.35)
	if textures:
		match look:
			"Primary", "Secondary", "Trim":
				m.albedo_texture = _texture(TEX_WEAR)
				m.normal_enabled = true
				m.normal_texture = _texture(TEX_NORMAL)
				m.roughness_texture = _texture(TEX_RM)
				m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
				if look != "Trim":
					m.metallic_texture = _texture(TEX_RM)
					m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
			"Metal":
				m.albedo_texture = _texture(TEX_ALLOY)
				m.normal_enabled = true
				m.normal_texture = _texture(TEX_NORMAL)
				m.roughness_texture = _texture(TEX_RM)
				m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			"Rubber":
				m.normal_enabled = true
				m.normal_texture = _texture(TEX_NORMAL)
	mi.material_override = m
	mi.set_meta("base_color", m.albedo_color if not m.emission_enabled else m.emission)
	mi.set_meta("paint_role", role)
	mi.set_meta("glb_material", look)


# ---------------------------------------------------------------- merging

const STILL_ROLES := ["", "surface", "crossmember", "anchor", "pad", "muzzle", "belt_origin", "belt_surface"]


## Merges a distance model's meshes to cut draw calls. Close and distance
## models (0, 1): still meshes (no animated rig node above them) merge per
## material. Far models (2, 100 m and beyond, where RobotAnim has stopped
## posing the rig anyway): every opaque mesh merges into ONE mesh coloured by
## vertex colour with a flat shared material; glow and glass stay separate.
static func _merge_static(root: Node3D, lod: int) -> void:
	var groups := {}   # key -> {first, items: [[mesh, xf]]}
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.has_meta("belt") or m.mesh == null or m.mesh.get_surface_count() != 1:
			continue
		var xf := Transform3D.IDENTITY
		var still := true
		var cur: Node = m
		while cur != null and cur != root:
			if lod < 2 and not (cur is MeshInstance3D) and not STILL_ROLES.has(_role(cur)):
				still = false
				break
			xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		if not still:
			continue
		var mat := m.material_override as StandardMaterial3D
		var role := String(m.get_meta("paint_role"))
		var key := "%s|%s" % [String(m.get_meta("glb_material")), mat.albedo_color.to_html()]
		if lod >= 2 and role != "glow" and not mat.emission_enabled and mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
			key = "flat"
		if not groups.has(key):
			groups[key] = {"first": m, "items": []}
		groups[key]["items"].append([m, xf])
	for key in groups:
		var g: Dictionary = groups[key]
		var items: Array = g["items"]
		if items.size() < 2:
			continue
		var first := g["first"] as MeshInstance3D
		var merged := MeshInstance3D.new()
		if key == "flat":
			merged.mesh = _merge_flat(items)
			var fm := StandardMaterial3D.new()
			fm.vertex_color_use_as_albedo = true
			fm.vertex_color_is_srgb = true
			fm.metallic = 0.3
			fm.roughness = 0.6
			merged.material_override = fm
			merged.name = "Merged_flat"
			merged.set_meta("base_color", Color.WHITE)
			merged.set_meta("paint_role", "none")
			merged.set_meta("glb_material", "flat")
		else:
			var st := SurfaceTool.new()
			for it in items:
				st.append_from((it[0] as MeshInstance3D).mesh, 0, it[1])
			merged.mesh = st.commit()
			merged.material_override = first.material_override
			merged.name = "Merged_" + String(first.get_meta("glb_material"))
			for k in ["base_color", "paint_role", "glb_material"]:
				merged.set_meta(k, first.get_meta(k))
		root.add_child(merged)
		for it in items:
			var mm := it[0] as MeshInstance3D
			mm.get_parent().remove_child(mm)
			mm.free()


static func _merge_flat(items: Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for it in items:
		var mi := it[0] as MeshInstance3D
		var xf: Transform3D = it[1]
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var base := verts.size()
		var c := (mi.material_override as StandardMaterial3D).albedo_color.darkened(0.12)   # the close models are darkened by their wear texture
		if String(mi.get_meta("glb_material")) == "Metal":
			c = Color(0.36, 0.37, 0.4)   # the alloy texture, averaged
		var nb := xf.basis.inverse().transposed()
		for i in v.size():
			verts.append(xf * v[i])
			norms.append((nb * n[i]).normalized() if i < n.size() else Vector3.UP)
			cols.append(c)
		if ix.is_empty():
			for i in v.size():
				idx.append(base + i)
		else:
			for i in ix:
				idx.append(base + i)
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = norms
	a[Mesh.ARRAY_COLOR] = cols
	a[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return mesh


# ---------------------------------------------------------------- rig helpers

static func _role(n: Node) -> String:
	return String(_extras(n).get("rig_role", ""))


static func _extras(n: Node) -> Dictionary:
	var e: Variant = n.get_meta("extras") if n.has_meta("extras") else {}
	return e if e is Dictionary else {}


static func _vec(a: Variant, fallback: Vector3) -> Vector3:
	if a is Array and (a as Array).size() == 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


## Hands a model's moving parts to the animation rig (legs, wheels, hover,
## thrusters, spinners, belts). Works on any slot; returns how many were bound.
static func bind(model: Node3D, anim: RobotAnim) -> int:
	var n := 0
	var idx := 0
	var slot := _slot_of(model)
	for nd in model.find_children("*", "Node3D", true, false):
		if nd is MeshInstance3D:
			continue
		var node := nd as Node3D
		var ex := _extras(node)
		match String(ex.get("rig_role", "")):
			"hip":
				var knee := node.find_child("Knee*", true, false) as Node3D
				var foot := node.find_child("Foot*", true, false) as Node3D
				if knee and foot:
					var right := String(node.name).ends_with("R")
					anim.hips.append({"hip": node, "knee": knee, "foot": foot, "phase": PI * (1.0 if right else 0.0), "kind": "biped"})
					n += 1
			"spider_hip":
				var r := String(node.name).substr(4, 1) == "R"
				anim.hips.append({"hip": node, "phase": PI * float((idx + (1 if r else 0)) % 2), "kind": "spider"})
				idx += 1
				n += 1
			"quad_hip":
				anim.hips.append({"hip": node, "phase": PI * float((idx + (1 if node.position.z < 0.0 else 0)) % 2), "kind": "quad"})
				idx += 1
				n += 1
			"wheel":
				# RobotAnim spins wheels about -X; wheels whose axis is +X (mirrored pivots) run reversed.
				var ax := _vec(ex.get("spin_axis"), Vector3.LEFT)
				anim.wheels.append({"node": node, "radius": maxf(0.05, float(ex.get("wheel_radius", 0.3))), "dir": 1.0 if ax.x < 0.0 else -1.0})
				n += 1
			"hover":
				anim.bobbers.append(node)
				n += 1
			"thruster":
				anim.flames.append(node)
				n += 1
			"spinner":
				anim.spinners.append({"node": node, "axis": _vec(ex.get("spin_axis"), Vector3.UP).normalized(), "speed": float(ex.get("spin_speed", 1.0))})
				n += 1
			"stroke":
				anim.strokes.append({"node": node, "rest": node.position, "slot": slot, "k": 0.0,
					"axis": _vec(ex.get("travel_axis"), Vector3(0, 0, 1)).normalized(), "travel": float(ex.get("travel_m", 0.05)),
					"ret": float(ex.get("return_speed", 0.8))})
				n += 1
			"jaw":
				anim.jaws.append({"node": node, "rest": node.transform.basis, "slot": slot, "k": 0.0,
					"axis": _vec(ex.get("bend_axis"), Vector3.LEFT).normalized(), "bend": float(ex.get("bend_rad", 0.2)),
					"ret": float(ex.get("bend_return_speed", 1.2))})
				n += 1
			"steering":
				anim.steers.append({"node": node, "rest": node.transform.basis, "front": node.position.z <= 0.0, "angle": 0.0,
					"axis": _vec(ex.get("steer_axis"), Vector3.UP).normalized(), "limit": float(ex.get("steer_limit", 0.4)),
					"rate": float(ex.get("steer_speed", 4.0))})
				n += 1
			"chain":
				var c := _chain(node, ex, slot)
				if not c.is_empty():
					anim.chains.append(c)
					n += 1
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if mi.has_meta("belt"):
			anim.belts.append({"mi": mi, "per_m": float((mi.get_meta("belt") as Dictionary)["per_m"])})
			n += 1
	return n


## Removes every rig entry that points into `model` (before it is freed).
static func unbind(model: Node, anim: RobotAnim) -> void:
	var inside := func(x: Variant) -> bool:
		return x is Node and is_instance_valid(x) and (model == x or model.is_ancestor_of(x))
	anim.wheels = anim.wheels.filter(func(w): return not inside.call(w["node"]))
	anim.hips = anim.hips.filter(func(h): return not inside.call(h["hip"]))
	anim.bobbers = anim.bobbers.filter(func(b): return not inside.call(b))
	anim.flames = anim.flames.filter(func(f): return not inside.call(f))
	anim.spinners = anim.spinners.filter(func(s): return not inside.call(s["node"]))
	anim.belts = anim.belts.filter(func(b): return not inside.call(b["mi"]))
	anim.strokes = anim.strokes.filter(func(x): return not inside.call(x["node"]))
	anim.jaws = anim.jaws.filter(func(x): return not inside.call(x["node"]))
	anim.steers = anim.steers.filter(func(x): return not inside.call(x["node"]))
	anim.chains = anim.chains.filter(func(x): return not inside.call(x["node"]))


## The weapon slot a model hangs from ("weapon_l" / "weapon_r"), "" elsewhere.
static func _slot_of(model: Node) -> String:
	var cur := model.get_parent()
	while cur != null:
		if cur.name == &"weapon_l" or cur.name == &"weapon_r":
			return String(cur.name)
		cur = cur.get_parent()
	return ""


## A chainsaw chain: its shoes (`ShoeXnn`, role chain_link) run round the loop
## they were modelled on; each moves to the rest pose of a shoe further on.
static func _chain(node: Node3D, ex: Dictionary, slot: String) -> Dictionary:
	var shoes := []
	for c in node.get_children():
		if c is Node3D and _role(c) == "chain_link":
			shoes.append(c)
	shoes.sort_custom(func(a, b): return String(a.name) < String(b.name))
	if shoes.size() < 4:
		return {}
	var pos := PackedVector3Array()
	var rot := []
	for sh in shoes:
		pos.append((sh as Node3D).position)
		rot.append(Quaternion((sh as Node3D).basis.orthonormalized()))
	return {"node": node, "shoes": shoes, "pos": pos, "rot": rot, "slot": slot, "k": 0.0, "phase": 0.0,
		"speed": float(ex.get("belt_speed", 0.15)), "boost": float(ex.get("belt_boost", 2.0)), "decay": float(ex.get("belt_decay", 4.8))}


# ---------------------------------------------------------------- tread belts

## Gives each belt mesh (one mesh per side, shoes folded together) its animated
## material: a vertex shader slides every shoe along the loop it was built on.
static func _prepare_belts(root: Node3D, id: String, lod: int) -> void:
	for tr in root.find_children("*", "Node3D", true, false):
		if _role(tr) != "track":
			continue
		var ex := _extras(tr)
		var surf := String(ex.get("belt_surface", ""))
		var mi := tr.find_child(surf, true, false) as MeshInstance3D
		if mi == null or not ex.has("belt_rest") or int(ex.get("vertices_per_shoe", 0)) <= 0:
			continue
		var count := int(ex.get("belt_count", 0))
		if count < 4 or count > MAX_SHOES:
			continue
		var key := "%s:%d:%s" % [id, lod, tr.name]
		if not _belts.has(key):
			_belts[key] = _make_belt(mi, ex, count)
		var b: Dictionary = _belts[key]
		if b.is_empty():
			continue
		mi.mesh = b["mesh"]
		mi.material_override = b["mat"]
		mi.set_meta("belt", {"per_m": b["per_m"]})
		mi.set_meta("base_color", Color.WHITE)
		mi.set_meta("paint_role", "none")


static func _make_belt(mi: MeshInstance3D, ex: Dictionary, count: int) -> Dictionary:
	var rest: Array = ex["belt_rest"]
	if rest.size() < count:
		return {}
	var ps := PackedVector3Array()
	var qs := PackedColorArray()
	var q0 := _quat(rest[0]["rotation"])
	var p0 := _vec(rest[0]["translation"], Vector3.ZERO)
	var inv0 := q0.inverse()
	for k in count:
		var qk := _quat(rest[k]["rotation"])
		var pk := _vec(rest[k]["translation"], Vector3.ZERO)
		var q := inv0 * qk
		ps.append(inv0 * (pk - p0))
		qs.append(Color(q.x, q.y, q.z, q.w))
	# Shoe index per vertex: nearest shoe origin (vertex order does not survive import).
	var arrays := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv2 := PackedVector2Array()
	uv2.resize(verts.size())
	for i in verts.size():
		var best := 0
		var bd := 1e9
		for k in count:
			var d := verts[i].distance_squared_to(ps[k])
			if d < bd:
				bd = d
				best = k
		uv2[i] = Vector2(best, 0)
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if _belt_shader == null:
		_belt_shader = load(BELT_SHADER)
	var mat := ShaderMaterial.new()
	mat.shader = _belt_shader
	var pad_p := PackedVector3Array(ps)
	var pad_q := PackedColorArray(qs)
	pad_p.resize(MAX_SHOES)
	pad_q.resize(MAX_SHOES)
	mat.set_shader_parameter("shoe_pos", pad_p)
	mat.set_shader_parameter("shoe_rot", pad_q)
	mat.set_shader_parameter("count", count)
	if textures:
		mat.set_shader_parameter("albedo_tex", _texture(TEX_ALLOY))
		mat.set_shader_parameter("use_tex", true)
	var perimeter := 4.0 * float(ex.get("belt_half_run", 0.4)) + TAU * float(ex.get("belt_radius", 0.2))
	return {"mesh": mesh, "mat": mat, "per_m": float(count) / maxf(0.1, perimeter)}


static func _quat(a: Variant) -> Quaternion:
	if a is Array and (a as Array).size() == 4:
		return Quaternion(float(a[0]), float(a[1]), float(a[2]), float(a[3]))
	return Quaternion.IDENTITY


# ---------------------------------------------------------------- misc helpers

## Attaches a head-less chassis' stand-in sensor puck (no head part fitted).
static func add_puck(pv: Node3D, csize: Vector3, eye: Color) -> void:
	var head := Node3D.new()
	head.name = "head"
	head.position = Vector3(0, csize.y * 0.5 + 0.02, -csize.z * 0.12)
	pv.add_child(head)
	RobotBuilder.add_cylinder(head, 0.17, 0.08, Vector3(0, 0.0, 0), Vector3.ZERO, RobotBuilder.DARK)
	RobotBuilder.add_glow(head, Vector3(0.22, 0.04, 0.04), Vector3(0, 0.0, -0.16), eye, 3.0)


## Moves a weapon model's Muzzle node out of the model onto `pv` (same place) so
## the muzzle survives a detail-level swap. The model sits at the origin of `pv`.
static func detach_muzzle(model: Node3D, pv: Node3D) -> Node3D:
	var m := model.find_child("Muzzle", true, false) as Node3D
	if m == null:
		return null
	var xf := Transform3D.IDENTITY
	var cur: Node = m
	while cur and cur != model:
		xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	m.get_parent().remove_child(m)
	pv.add_child(m)
	m.transform = model.transform * xf
	m.name = "Muzzle"
	return m


## One-line numbers for reports: triangles and mesh nodes under a model.
static func stats(model: Node) -> Dictionary:
	var tris := 0
	var meshes := 0
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).mesh
		if m == null:
			continue
		meshes += 1
		for s in m.get_surface_count():
			var arr := m.surface_get_arrays(s)
			var idx: Variant = arr[Mesh.ARRAY_INDEX]
			tris += (idx.size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return {"tris": tris, "meshes": meshes}
