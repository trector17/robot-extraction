class_name PartLod
extends Node
## Swaps a robot's GLB part models for lighter ones by camera distance (trial,
## see PartModels). Raid enemies and drones start at the distance model; this
## node watches the camera and moves each part between the close model (0), the
## distance model (1) and the far model (2). The pilot's robot, the bay and
## previews never get one and stay close-up.
##
## The camera distance is scaled by fov / 75 so zooming the optic in brings the
## detailed models back for the target you are looking at (never past 1.2x, so
## far models only appear beyond RobotAnim.FAR where the rig is not posed).
## Far models are merged and flat-coloured: no paint-shop colours or damage
## tint at 100 m+ (enemies are never repainted). A few metres of
## hysteresis stop a bot on the border from flickering.

const SLOTS := ["chassis", "head_part", "legs", "weapon_l", "weapon_r", "core"]
const TO_LOD1 := 35.0
const TO_LOD2 := 100.0
const HYST := 5.0
const CHECK := 0.3

var _lod := 1
var _t := randf() * 0.1   # first look soon after spawn, so a bot near the camera is not stuck on the distance models


static func attach(visual_root: Node3D, lod: int = 1) -> PartLod:
	var p := PartLod.new()
	p.name = "PartLod"
	p._lod = lod
	visual_root.add_child(p)
	return p


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = CHECK + randf() * 0.05
	var root := get_parent() as Node3D
	if root == null or not root.is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var d := cam.global_position.distance_to(root.global_position)
	if cam.projection == Camera3D.PROJECTION_PERSPECTIVE:
		d *= clampf(cam.fov / 75.0, 0.15, 1.2)
	var want := _lod
	match _lod:
		0:
			if d > TO_LOD1 + HYST:
				want = 1
		1:
			if d < TO_LOD1 - HYST:
				want = 0
			elif d > TO_LOD2 + HYST:
				want = 2
		2:
			if d < TO_LOD2 - HYST:
				want = 1
	if want != _lod:
		set_level(want)


## Puts every part at detail level `lod` now.
func set_level(lod: int) -> void:
	_lod = lod
	var root := get_parent() as Node3D
	var anim := root.get_node_or_null("Anim") as RobotAnim
	for slot in SLOTS:
		var pv := root.get_node_or_null(slot) as Node3D
		if pv == null:
			continue
		for c in pv.get_children():
			if c.has_meta("part_model") and int(c.get_meta("part_lod", 0)) != lod:
				_swap(pv, c as Node3D, lod, anim)
				break


func _swap(pv: Node3D, old: Node3D, lod: int, anim: RobotAnim) -> void:
	var id := String(old.get_meta("part_model"))
	var fresh := PartModels.instance(id, String(old.get_meta("part_team", "player")), lod)
	fresh.transform = old.transform
	fresh.visible = old.visible
	var idx := old.get_index()
	if anim:
		PartModels.unbind(old, anim)
	pv.add_child(fresh)
	pv.move_child(fresh, idx)
	if anim:
		PartModels.bind(fresh, anim)
	# keep damage tint
	for mi in old.find_children("*", "MeshInstance3D", true, false):
		if mi.has_meta("dim") and float(mi.get_meta("dim")) > 0.0:
			RobotBuilder.tint_pivot(fresh, float(mi.get_meta("dim")))
			break
	old.queue_free()
