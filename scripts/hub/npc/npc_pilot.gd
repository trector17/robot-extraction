class_name NpcPilot
extends Node3D
## The new pilot body for hub characters. PilotModel.build() makes one of these
## for every NPC and hands out the same joint nodes (arm_r, elbow_r, head, ...)
## the old primitive figure had, so walkers, dealers and gamblers are posed the
## way they always were. Each frame this node copies those joints onto the
## skeleton of the merged pilot (art/hub/npc, baked by tools/bake_npc_pilots.gd).
##
## Cost: one skinned mesh per distance level, one shared material, colours as
## per-instance shader values. Figures behind the camera are not posed at all
## and distant ones only every few frames.
##
## Held props hang from the same joints as before. The hand is
## PilotModel.HAND_REACH below the elbow; `set_grip()` turns a palm up.

const DIR := "res://art/hub/npc/"
const FILES := {0: "npc_jacket.scn", 1: "npc_hoodie.scn"}
const SHADER := "res://scripts/hub/npc/npc_pilot.gdshader"
const PIECES := "res://art/hub/pilot_pieces_v2/"
const TEXTURES := {
	"cotton": PIECES + "stage1/outfit_jacket_Pilot_Waxed cotton_albedo.png",
	"fleece": PIECES + "stage2/outfit_hoodie_0.png",
	"twill": PIECES + "stage1/trousers_cargo_Pilot_Twill_albedo.png",
	"leather": PIECES + "stage1/outfit_jacket_Pilot_Saddle leather_albedo.png",
	"plate": PIECES + "stage1/outfit_jacket_Pilot_Rescue orange_albedo.png",
	"complexion": PIECES + "stage1/base_Pilot_Complexion_albedo.png",
	"iris": PIECES + "stage1/base_Pilot_Iris_albedo.png",
	"strands": PIECES + "hair_swept_Pilot_Chestnut_albedo.png",
}
## Modelled people with their own clothes and face ("figure" in the look),
## built on the same joints by tools/blender/build_vendors.py.
const FIGURES := "res://art/hub/vendors/"
const HAIR_BALD := [1, 6]          # buzz cut and bald have no hair piece
const HOODIES := [1, 2]            # hoodie, and the vest that has no piece yet

const SHOULDER := Vector3(0.209, 1.419, 0.0)
const UPPER_ARM := 0.2978
const HIP_Y := 0.886
const THIGH := 0.404
const ANKLE_Y := 0.1259
## How far the upper arm hangs out from the body, by body width.
const SPLAY := [0.13, 0.155, 0.21]
## The new chest stands this much further forward than the old one. The torso
## joint sits forward by the same amount, so badges and ties still lie on it.
const CHEST_FORWARD := 0.03

## Full rate inside NEAR_M, then every 2nd, 3rd and 6th frame.
const NEAR_M := 9.0
const MID_M := 20.0
const FAR_M := 45.0
const SLEEP_M := 92.0
## The closest level is seen inside 7 m. Its skinned vertices take 1 MB of
## video memory per figure, so it is only loaded onto figures this close.
const DETAIL_ON_M := 9.5
const DETAIL_OFF_M := 13.0

const BONES := ["Hips", "Spine", "Chest", "Head", "UpperArm.L", "Forearm.L", "Hand.L", "UpperArm.R", "Forearm.R", "Hand.R",
	"Thigh.L", "Shin.L", "Boot.L", "Thigh.R", "Shin.R", "Boot.R"]
enum B { HIPS, SPINE, CHEST, HEAD, ARM_L, FORE_L, HAND_L, ARM_R, FORE_R, HAND_R, THIGH_L, SHIN_L, BOOT_L, THIGH_R, SHIN_R, BOOT_R }

## Off: modelled people are not used (tests, and pictures of the fallback).
static var figures_on := true
static var _ok := -1
static var _material: ShaderMaterial
static var _scenes := {}
## Rest data shared by all figures: bone ids, global rest rotations and the
## rotation each limb has when it hangs straight down.
static var _ids := PackedInt32Array()
static var _rest: Array[Quaternion] = []
static var _hang := {}
static var _hips_rest := Vector3.ZERO

var rig: Skeleton3D
var levels: Array[MeshInstance3D] = []
var joints: Dictionary = {}
var _detail: Mesh
var _width := 1
var figure := ""         # name of the modelled person, "" for a dressed pilot
var _order: Array[Node3D] = []
var _hang_set: Array[Quaternion] = []
var _torso_rest := Vector3.ZERO
var _grip := {"l": 0.0, "r": 0.0}
var _last: Array[Quaternion] = []
var _last_pos := Vector3.INF
var _fresh := true
var _tick := 0


## True when the merged figures, the shader and every texture are in the build.
static func available() -> bool:
	if _ok < 0:
		_ok = 1
		var paths := [SHADER]
		for f in FILES.values():
			paths.append(DIR + f)
		paths.append_array(TEXTURES.values())
		for p: String in paths:
			if not ResourceLoader.exists(p):
				_ok = 0
				break
	return _ok == 1


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load(SHADER)
		for key in TEXTURES:
			_material.set_shader_parameter(key, load(TEXTURES[key]))
	return _material


## Every file a modelled person needs, in order: three meshes, three pictures.
static func figure_files(id: String) -> PackedStringArray:
	var p := FIGURES + id
	return PackedStringArray([p + ".glb", p + "_lod1.glb", p + "_lod2.glb", p + "_albedo.webp", p + "_orm.webp", p + "_normal.webp"])


static func has_figure(id: String) -> bool:
	if id == "" or not figures_on:
		return false
	for f in figure_files(id):
		if not ResourceLoader.exists(f):
			return false
	return true


## Puts a modelled person on the skeleton in place of the dressed pilot.
func _wear(id: String) -> void:
	var files := figure_files(id)
	var mat := ORMMaterial3D.new()
	mat.albedo_texture = load(files[3])
	mat.orm_texture = load(files[4])
	mat.normal_enabled = true
	mat.normal_texture = load(files[5])
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	for i in 3:
		var scene := (load(files[i]) as PackedScene).instantiate()
		var from := scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var skin := from.skin.duplicate() as Skin
		for b in skin.get_bind_count():
			# Bound to our own rest pose: Blender turns bone axes on export.
			var bone := rig.find_bone(skin.get_bind_name(b))
			skin.set_bind_pose(b, rig.get_bone_global_rest(bone).affine_inverse())
		levels[i].mesh = from.mesh
		levels[i].skin = skin
		levels[i].material_override = mat
		scene.free()
	figure = id


## Adds the figure under `parent` and returns the named joints, or an empty
## dictionary if the art cannot be used (the caller builds the old figure).
static func build(parent: Node3D, look: Dictionary) -> Dictionary:
	if not available():
		return {}
	var top := 1 if int(look.get("outfit", 0)) in HOODIES else 0
	if not _scenes.has(top):
		_scenes[top] = load(DIR + FILES[top])
	var body := (_scenes[top] as PackedScene).instantiate() as Node3D
	var fig := NpcPilot.new()
	fig.name = "NpcPilot"
	fig.scale = Vector3.ONE * clampf(float(look.get("height", 1.0)), 0.9, 1.1)
	parent.add_child(fig)
	fig._setup(body, look)
	return fig.joints


## The figure that owns a set of joints, or null for the old primitive one.
static func of(parts: Dictionary) -> NpcPilot:
	var torso := parts.get("torso") as Node3D
	return torso.get_parent() as NpcPilot if torso else null


## Turn a hand: 0 hangs with the palm to the thigh, 1 is palm up on a forearm
## held forward, -1 palm down.
static func set_grip(parts: Dictionary, side: String, amount: float) -> void:
	var fig := of(parts)
	if fig:
		fig._grip[side] = clampf(amount, -1.0, 1.0)
		fig._fresh = true


func _setup(body: Node3D, look: Dictionary) -> void:
	process_priority = 90   # after every module has posed the joints
	rig = body.get_node("Rig") as Skeleton3D
	if _ids.is_empty():
		_read_rest(rig)
	body.remove_child(rig)
	body.free()
	rig.owner = null
	rig.rotation.y = PI     # the art faces +Z, hub figures face -Z
	for i in 3:
		var part := rig.get_node("Level%d" % i) as MeshInstance3D
		part.owner = null
		part.material_override = material()
		levels.append(part)
	var id := String(look.get("figure", ""))
	if has_figure(id):
		_wear(id)
	_detail = levels[0].mesh
	show_detail(false)
	add_child(rig)
	var width := clampi(int(look.get("body", 1)), 0, 2)
	_hang_set = _hang_for(width)
	_joints(width)
	dress(look)
	pose()


## Colours, body width, hair and headset. Safe to call again.
func dress(look: Dictionary) -> void:
	if figure != "":
		return   # wears their own clothes
	var coat := tame(look.get("jacket", Color(0.8, 0.4, 0.1)))
	var trousers := tame(look.get("pants", Color(0.16, 0.17, 0.2)))
	if int(look.get("outfit", 0)) == 3:
		trousers = coat.darkened(0.25)   # a flight suit is one colour
	var skin: Color = look.get("skin", Color(0.8, 0.6, 0.45))
	var headset := int(look.get("headset", -1)) >= 0
	var values := {
		"coat": coat,
		"trousers": trousers,
		# The hub's cool lamps bleach pale tones, so those get warmer and deeper.
		"skin": Color.from_hsv(skin.h, maxf(skin.s, 0.38), skin.v * (1.0 - 0.2 * skin.v)),
		"hair": look.get("hair_color", Color(0.2, 0.13, 0.09)),
		"accent": look.get("accent", Color(0.72, 0.36, 0.13)),
		"visor": look.get("visor", Color(0.2, 0.9, 1.0)),
		"pieces": Vector2(0.0 if int(look.get("hair", 0)) in HAIR_BALD else 1.0, 1.0 if headset else 0.0),
	}
	_width = clampi(int(look.get("body", 1)), 0, 2)
	for part in levels:
		for key in values:
			part.set_instance_shader_parameter(key, values[key])
		if part.mesh:
			_widen(part)


func _widen(part: MeshInstance3D) -> void:
	if figure != "":
		return
	part.set_blend_shape_value(0, 1.0 if _width == 0 else 0.0)
	part.set_blend_shape_value(1, 1.0 if _width == 2 else 0.0)


## Loads or drops the close-up mesh. Follows the camera on its own.
func show_detail(on: bool) -> void:
	if on == (levels[0].mesh != null):
		return
	levels[0].mesh = _detail if on else null
	if on:
		_widen(levels[0])


## Cloth, not neon: keep the hue, hold back saturation and brightness.
static func tame(c: Color) -> Color:
	return Color.from_hsv(c.h, minf(c.s * 0.92, 0.66), minf(c.v, 0.70))


func _joints(width: int) -> void:
	var add := func(key: String, at: Vector3, to: Node3D) -> Node3D:
		var n := Node3D.new()
		n.name = key.to_pascal_case()
		n.position = at
		to.add_child(n)
		joints[key] = n
		return n
	var out: float = SHOULDER.x + UPPER_ARM * sin(SPLAY[width])
	for side in [-1, 1]:
		var tag := "_l" if side < 0 else "_r"
		var leg: Node3D = add.call("leg" + tag, Vector3(side * 0.095, HIP_Y, 0), self)
		add.call("knee" + tag, Vector3(0, -THIGH, 0), leg)
		var arm: Node3D = add.call("arm" + tag, Vector3(side * out, SHOULDER.y, 0), self)
		var elbow: Node3D = add.call("elbow" + tag, Vector3(0, -UPPER_ARM * cos(SPLAY[width]), 0), arm)
		elbow.rotation.x = PilotModel.ELBOW_REST
	add.call("torso", Vector3(0, 0.9, -CHEST_FORWARD), self)
	add.call("head", Vector3(0, 1.566, 0), self)
	_torso_rest = joints["torso"].position
	_order.assign(["torso", "head", "arm_l", "elbow_l", "arm_r", "elbow_r", "leg_l", "knee_l", "leg_r", "knee_r"].map(
		func(k: String) -> Node3D: return joints[k]))
	_last.resize(_order.size())


# ------------------------------------------------------------------ posing
static func _read_rest(from: Skeleton3D) -> void:
	for n in BONES:
		var id := from.find_bone(n)
		_ids.append(id)
		_rest.append(from.get_bone_global_rest(id).basis.get_rotation_quaternion())
	_hips_rest = from.get_bone_rest(_ids[B.HIPS]).origin


## Rest rotation of a limb turned (without twisting it) to point along `dir`.
static func _aim(bone: int, dir: Vector3) -> Quaternion:
	var rest := _rest[bone]
	return Quaternion(rest * Vector3.UP, dir.normalized()) * rest


static func _hang_for(width: int) -> Array[Quaternion]:
	if _hang.has(width):
		return _hang[width]
	var out: Array[Quaternion] = []
	out.assign(_rest)
	for side in [1.0, -1.0]:
		var arm: int = B.ARM_L if side > 0 else B.ARM_R
		var leg: int = B.THIGH_L if side > 0 else B.THIGH_R
		out[arm] = _aim(arm, Vector3(side * sin(SPLAY[width]), -cos(SPLAY[width]), 0))
		out[arm + 1] = _aim(arm + 1, Vector3(-side * 0.05, -1, 0))
		# Hand: keep its rest angle to the forearm.
		out[arm + 2] = _rest[arm + 1].inverse() * _rest[arm + 2]
		out[leg] = _aim(leg, Vector3(side * 0.06, -1, 0.0))
		out[leg + 1] = _aim(leg + 1, Vector3(side * 0.03, -1, 0.0))
	_hang[width] = out
	return out


func _process(_delta: float) -> void:
	if not levels[0].visible or not is_visible_in_tree():
		return
	var camera := get_viewport().get_camera_3d()
	if camera:
		var to := global_position + Vector3.UP - camera.global_position
		var d2 := to.length_squared()
		if d2 < DETAIL_ON_M * DETAIL_ON_M:
			show_detail(true)
		elif d2 > DETAIL_OFF_M * DETAIL_OFF_M:
			show_detail(false)
		if not _fresh:
			if d2 > SLEEP_M * SLEEP_M:
				return
			if d2 > 9.0 and to.dot(-camera.global_basis.z) < 0.0:
				return
			_tick += 1
			var every := 1 if d2 < NEAR_M * NEAR_M else (2 if d2 < MID_M * MID_M else (3 if d2 < FAR_M * FAR_M else 6))
			if (_tick + get_instance_id()) % every != 0:
				return
	pose()


## A joint rotation seen from the art's side (turned half round).
static func _turned(q: Quaternion) -> Quaternion:
	return Quaternion(-q.x, q.y, -q.z, q.w)


## Copies the joints onto the skeleton. Called on its own each frame; tests
## and still renders may call it directly.
func pose() -> void:
	var q: Array[Quaternion] = []
	var changed := _fresh
	for i in _order.size():
		var r := _turned(_order[i].quaternion)
		q.append(r)
		if not changed and not r.is_equal_approx(_last[i]):
			changed = true
	var shift: Vector3 = _order[0].position - _torso_rest
	if not changed and shift.is_equal_approx(_last_pos):
		return
	_fresh = false
	_last = q
	_last_pos = shift
	var h := _hang_set
	var chest := q[0]
	var spine := Quaternion.IDENTITY.slerp(chest, 0.55)
	rig.set_bone_pose_rotation(_ids[B.SPINE], spine)
	rig.set_bone_pose_rotation(_ids[B.CHEST], spine.inverse() * chest)
	# Bone rests on this chain are unrotated except the head's slight tilt.
	rig.set_bone_pose_rotation(_ids[B.HEAD], chest.inverse() * q[1] * h[B.HEAD])
	_arm(B.ARM_L, chest, q[2], q[2] * q[3], -float(_grip["l"]))
	_arm(B.ARM_R, chest, q[4], q[4] * q[5], float(_grip["r"]))
	# A standing figure rests on one leg, as sculpted. Any stride straightens it.
	var still := 1.0 - clampf((absf(q[6].x) + absf(q[7].x) + absf(q[8].x) + absf(q[9].x)) * 9.0, 0.0, 1.0)
	var foot := minf(_leg(B.THIGH_L, q[6], q[6] * q[7], still), _leg(B.THIGH_R, q[8], q[8] * q[9], still))
	# Stand on the lower boot. Seated legs are far off the floor: leave those.
	var error := ANKLE_Y - (_hips_rest.y + 0.0273 + foot)
	var plant := error * (1.0 - smoothstep(0.10, 0.22, absf(error)))
	rig.set_bone_pose_position(_ids[B.HIPS], _hips_rest + Vector3(-shift.x, plant, -shift.z))


func _arm(bone: int, chest: Quaternion, upper: Quaternion, lower: Quaternion, grip: float) -> void:
	var h := _hang_set
	var a := upper * h[bone]
	var f := lower * h[bone + 1]
	rig.set_bone_pose_rotation(_ids[bone], chest.inverse() * a)
	var hand := h[bone + 2]
	if grip != 0.0:
		# Turn about the forearm, shared between forearm and wrist.
		f = f * Quaternion(Vector3.UP, grip * PI * 0.22)
		hand = Quaternion(Vector3.UP, grip * PI * 0.28) * hand
	rig.set_bone_pose_rotation(_ids[bone + 1], a.inverse() * f)
	rig.set_bone_pose_rotation(_ids[bone + 2], hand)


## Returns the ankle height below the hip joint (negative metres).
func _leg(bone: int, upper: Quaternion, lower: Quaternion, still: float) -> float:
	var h := _hang_set
	var t := upper * h[bone].slerp(_rest[bone], still)
	var s := lower * h[bone + 1].slerp(_rest[bone + 1], still)
	# The boot follows part of the shin's swing, so the sole meets the floor.
	var b := Quaternion.IDENTITY.slerp(lower, 0.55) * _rest[bone + 2]
	rig.set_bone_pose_rotation(_ids[bone], t)
	rig.set_bone_pose_rotation(_ids[bone + 1], t.inverse() * s)
	rig.set_bone_pose_rotation(_ids[bone + 2], s.inverse() * b)
	return (t * Vector3.UP).y * 0.404 + (s * Vector3.UP).y * 0.3687
