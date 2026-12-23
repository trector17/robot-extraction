class_name PartModels
extends RefCounted
## Trial adapter for the imported GLB part models under art/robots/ (PR 259).
##
## OFF by default. Turn it on for a run with the user argument `--glb-parts`
## (after `--`) or the environment variable SCRAPLINE_GLB_PARTS=1. When on,
## RobotBuilder.build() uses a GLB for every slot that has one and keeps the
## code-built part for the rest, so one robot can mix both.
##
## What the adapter does with a loaded model:
##   - Materials: every mesh gets its own StandardMaterial3D as material_override
##     (copied from the GLB), with meta base_color / paint_role so damage tint,
##     the paint shop and RobotLOD keep working. Primary/Secondary/Trim get the
##     shared enamel textures, Metal gets the alloy texture (see art/robots/README.md).
##   - Rig: joints are found by name and handed to RobotAnim:
##       HipL/KneeL/FootL (+R)          biped legs
##       Claw<L|R><n> / Pad<L|R><n>     spider legs, Paw<L|R><n> / Pad quad legs
##       Tyre<radius*1000><L|R><n>      wheels (spins the Tyre node)
##       Roll<radius*1000>...           tread road wheels
##       Float                          hover bob;  Jet*  thruster flames
##       Rotor* / Drive* / Fan          spinners (axis guessed from the mesh shape)
##       Muzzle                         weapon muzzle (replaces the code-made one)
## Slide / Punch / Blade / Bolt weapon parts are not animated yet.

const ROOT := "res://art/robots/"
const STARTER := ["battery_core", "buzz_saw", "light_frame", "scout_wheels", "scrap_rifle", "scrap_visor"]
const TEX_WEAR := "res://art/robots/starter/enamel_wear.png"
const TEX_NORMAL := "res://art/robots/starter/enamel_normal.png"
const TEX_RM := "res://art/robots/starter/enamel_rm.png"
const TEX_ALLOY := "res://art/robots/starter/alloy.png"

static var enabled := OS.get_cmdline_user_args().has("--glb-parts") or OS.get_environment("SCRAPLINE_GLB_PARTS") == "1"
## Use the shared 2048 px textures. Off = flat colours only (cheaper).
static var textures := not OS.get_cmdline_user_args().has("--glb-no-textures")

static var _scenes := {}
static var _tex := {}


static func path_of(id: String) -> String:
	if id == "":
		return ""
	if STARTER.has(id):
		return "%sstarter/%s.glb" % [ROOT, id]
	var slot := String(PartDB.get_part(id).get("slot", ""))
	return "%scatalog/%s/%s.glb" % [ROOT, slot, id]


static func has_model(id: String) -> bool:
	if not enabled:
		return false
	var p := path_of(id)
	return p != "" and ResourceLoader.exists(p)


static func _scene(id: String) -> PackedScene:
	if not _scenes.has(id):
		_scenes[id] = load(path_of(id))
	return _scenes[id]


static func _texture(path: String) -> Texture2D:
	if not _tex.has(path):
		_tex[path] = load(path) if ResourceLoader.exists(path) else null
	return _tex[path]


## Loads a part model, dresses its materials and returns its root (not yet in
## the tree). `team` "enemy" pushes the paint toward red like RobotBuilder.part_color.
static func instance(id: String, team: String = "player") -> Node3D:
	var root := _scene(id).instantiate() as Node3D
	root.set_meta("part_model", id)
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		_dress(mi as MeshInstance3D, team)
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


# ---------------------------------------------------------------- rig helpers

static func _find(root: Node, node_name: String) -> Node3D:
	return root.find_child(node_name, true, false) as Node3D


static func _tyre_radius(node_name: String, fallback: float) -> float:
	# "Tyre248R0" -> 0.248, "Roll116L1" -> 0.116
	var digits := ""
	for c in node_name.substr(4):
		if c >= "0" and c <= "9":
			digits += c
		else:
			break
	return float(digits) / 1000.0 if digits != "" else fallback


## Hands a legs model's joints to the animation rig. Returns how many were bound.
static func bind_legs(model: Node3D, anim: RobotAnim) -> int:
	var n := 0
	for i in 2:
		var side := "L" if i == 0 else "R"
		var hip := _find(model, "Hip" + side)
		var knee := _find(model, "Knee" + side)
		var foot := _find(model, "Foot" + side)
		if hip and knee and foot:
			anim.hips.append({"hip": hip, "knee": knee, "foot": foot, "phase": PI * i, "kind": "biped"})
			n += 1
	var idx := 0
	for nd in model.find_children("*", "Node3D", true, false):
		var nm := String(nd.name)
		if nd is MeshInstance3D:
			continue
		var side_c := nm.substr(4, 1) if nm.length() > 4 else ""
		if nm.begins_with("Claw") and (side_c == "L" or side_c == "R"):
			anim.hips.append({"hip": nd, "phase": PI * float((idx + (0 if side_c == "L" else 1)) % 2), "kind": "spider"})
			idx += 1
			n += 1
		elif nm.begins_with("Paw") and (nm.substr(3, 1) == "L" or nm.substr(3, 1) == "R"):
			var z_front := (nd as Node3D).position.z < 0.0
			anim.hips.append({"hip": nd, "phase": PI * float((idx + (1 if z_front else 0)) % 2), "kind": "quad"})
			idx += 1
			n += 1
		elif nm.begins_with("Tyre"):
			anim.wheels.append({"node": nd, "radius": _tyre_radius(nm, 0.3)})
			n += 1
		elif nm.begins_with("Wheel"):
			var wb := _bounds(nd)
			anim.wheels.append({"node": nd, "radius": maxf(0.1, maxf(wb.size.y, wb.size.z) * 0.5)})
			n += 1
		elif nm.begins_with("Roll"):
			anim.wheels.append({"node": nd, "radius": _tyre_radius(nm, 0.15)})
			n += 1
		elif nm == "Float":
			anim.bobbers.append(nd)
			n += 1
		elif nm.begins_with("Jet"):
			anim.flames.append(nd)
			n += 1
		elif nm.begins_with("Rotor") or nm.begins_with("Fan"):
			anim.spinners.append({"node": nd, "axis": _spin_axis(nd), "speed": 6.0})
			n += 1
	return n


## Spinners on cores, heads, weapons (RotorY, DriveXDrum, Fan...).
static func bind_spinners(model: Node3D, anim: RobotAnim) -> int:
	var n := 0
	for nd in model.find_children("*", "Node3D", true, false):
		if nd is MeshInstance3D:
			continue
		var nm := String(nd.name)
		if nm.begins_with("Rotor") or nm.begins_with("Fan") or nm.begins_with("Drive"):
			var fast := nm.begins_with("Drive")
			anim.spinners.append({"node": nd, "axis": _spin_axis(nd, fast), "speed": 2.5 if fast else 1.6})
			n += 1
	return n


## The glTF names say RotorY / DriveX but not which frame, so guess from the
## shape: a flat disc or ring spins about its thin axis, a drum or barrel
## cluster about its long axis.
static func _bounds(nd: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi in nd.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var xf := Transform3D.IDENTITY
		var cur: Node = m
		while cur and cur != nd:
			xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		var b := xf * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


static func _spin_axis(nd: Node3D, long_axis: bool = false) -> Vector3:
	var box := AABB()
	var first := true
	for mi in nd.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var b := m.transform * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if first:
		return Vector3.UP
	var s := box.size
	var axes := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	var k := 0
	for i in 3:
		if (long_axis and s[i] > s[k]) or (not long_axis and s[i] < s[k]):
			k = i
	return axes[k]


## Attaches a head-less chassis' stand-in sensor puck (no head part fitted).
static func add_puck(pv: Node3D, csize: Vector3, eye: Color) -> void:
	var head := Node3D.new()
	head.name = "head"
	head.position = Vector3(0, csize.y * 0.5 + 0.02, -csize.z * 0.12)
	pv.add_child(head)
	RobotBuilder.add_cylinder(head, 0.17, 0.08, Vector3(0, 0.0, 0), Vector3.ZERO, RobotBuilder.DARK)
	RobotBuilder.add_glow(head, Vector3(0.22, 0.04, 0.04), Vector3(0, 0.0, -0.16), eye, 3.0)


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
