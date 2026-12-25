extends RefCounted
## The player's pilot assembled from separate pieces: a bare body, an outfit
## (jacket or hoodie), trousers, boots, gloves, swept hair and the comms
## headset. They all share the 26 joints of art/hub/pilot.glb, so the clips,
## the walk, the seated pose and the link rig drive them like the single mesh.
## The body width (Slim / Average / Broad) is a blend shape on every piece
## that follows the body. Other hub characters keep the single pilot model.
##
## Only the creator options that have a piece are "supported". The rest stay
## in the saved profile untouched and show as not available yet.

const Appearance := preload("res://scripts/hub/visual/pilot_appearance.gd")
const DIR := "res://art/hub/pilot_pieces_v2/"
const FITTED := DIR + "stage1/"
const HOODIE := DIR + "stage2/"
const SUFFIXES := ["", "_lod1", "_lod2"]
const BODY_PIECES := ["base", "trousers_cargo", "boots_laced", "gloves_fingerless"]
const OUTFIT_FILES := {0: "outfit_jacket", 1: "outfit_hoodie"}
const WIDTH := {0: -1.0, 1: 0.0, 2: 1.0}
const HAIR_BALD := 6
const HAIR_SWEPT := 7
const HEADSET_NONE := -1
const HEADSET_VISOR := 0
## Rows with no piece at all yet (their saved values are kept).
const ROWS_NOT_YET := ["pants", "visor"]
const FOLLOWS_BODY := ["base", "outfit_jacket", "outfit_hoodie", "trousers_cargo", "boots_laced", "gloves_fingerless"]

static var _available := -1
static var _hoodie_ok := -1


static func path_of(id: String, level: int) -> String:
	var folder := FITTED
	if id == "outfit_hoodie":
		folder = HOODIE
	elif id in ["hair_swept", "headset_visor"]:
		folder = DIR
	return folder + id + SUFFIXES[level] + ".glb"


static func _exists(path: String) -> bool:
	var from_source := FileAccess.file_exists("res://project.godot")
	if from_source and not FileAccess.file_exists(path):
		return false
	return ResourceLoader.exists(path, "PackedScene")


static func _all_levels(id: String) -> bool:
	for level in 3:
		if not _exists(path_of(id, level)):
			return false
	return true


## True when every piece the assembled pilot needs is in the build. Without
## them the game keeps the stock pilot figure everywhere.
static func available() -> bool:
	if _available < 0:
		_available = 1
		for id in BODY_PIECES + ["outfit_jacket", "hair_swept", "headset_visor"]:
			if not _all_levels(id):
				_available = 0
				break
	return _available == 1


static func hoodie_available() -> bool:
	if _hoodie_ok < 0:
		_hoodie_ok = 1 if _all_levels("outfit_hoodie") else 0
	return _hoodie_ok == 1


## Does the assembled pilot have a piece for this creator choice?
static func supports(kind: String, index: int) -> bool:
	match kind:
		"skin", "jacket", "hair_color":
			return true
		"body":
			return WIDTH.has(index)
		"outfit":
			return index == 0 or (index == 1 and hoodie_available())
		"hair":
			return index == HAIR_BALD or index == HAIR_SWEPT
		"headset":
			return index == HEADSET_NONE or index == HEADSET_VISOR
		"facial", "accessory":
			return index == 0
	return false


## The row has at least one choice that does something.
static func row_available(kind: String) -> bool:
	return kind not in ROWS_NOT_YET


## What the assembled pilot shows for a saved profile. A saved choice with no
## piece yet falls back to the nearest one (jacket, swept hair, visor).
static func spec(profile: Dictionary) -> Dictionary:
	var outfit := int(profile.get("outfit", 0))
	if not supports("outfit", outfit):
		outfit = 0
	var hair := int(profile.get("hair", 0))
	var headset := int(profile.get("headset", 0))
	return {
		"width": float(WIDTH.get(int(profile.get("body", 1)), 0.0)),
		"top": String(OUTFIT_FILES[outfit]),
		"hair": hair != HAIR_BALD,
		"headset": headset != HEADSET_NONE,
	}


## `bust` leaves out the trousers, boots and gloves (a head-and-torso display
## never shows them), which keeps a rack of busts light.
static func piece_list(profile: Dictionary, bust: bool = false) -> Array[String]:
	var s := spec(profile)
	var out: Array[String] = ["base"]
	out.append(String(s["top"]))
	if not bust:
		out.append_array(["trousers_cargo", "boots_laced", "gloves_fingerless"])
	if s["hair"]:
		out.append("hair_swept")
	if s["headset"]:
		out.append("headset_visor")
	return out


## Put the pieces on every pilot level found under `figure` (the hub's three
## distance levels, or one bare pilot.glb scene), hide the single mesh and set
## colours and body width from the profile. Safe to call again after the
## profile changes. Returns false (and leaves the figure alone) if a piece
## cannot be loaded.
static func dress(figure: Node3D, profile: Dictionary, bust: bool = false) -> bool:
	if not available():
		return false
	var originals: Array[MeshInstance3D] = []
	for part: MeshInstance3D in figure.find_children("*", "MeshInstance3D", true, false):
		if String(part.name) in Appearance.PARTS and not part.has_meta(Appearance.PIECE_ID):
			originals.append(part)
	if originals.is_empty():
		return false
	var ids := piece_list(profile, bust)
	var width: float = float(spec(profile)["width"])
	# Load everything first so a missing file changes nothing.
	var loaded := {}
	for original in originals:
		var level := Appearance.PARTS.find(String(original.name))
		for id in ids:
			var scene := load(path_of(id, level)) as PackedScene
			if scene == null:
				return false
			loaded[[original, id]] = scene
	var all_new: Array = []
	for original in originals:
		var level := Appearance.PARTS.find(String(original.name))
		var rig := original.get_node_or_null(original.skeleton) as Skeleton3D
		if rig == null:
			return false
		for old in rig.get_children():
			if old is MeshInstance3D and old.has_meta(Appearance.PIECE_ID):
				rig.remove_child(old)
				old.queue_free()
		original.visible = false
		for id in ids:
			var instance := (loaded[[original, id]] as PackedScene).instantiate()
			var found := instance.find_children("*", "MeshInstance3D", true, false)
			if found.is_empty():
				instance.free()
				return false
			var part := found[0] as MeshInstance3D
			part.get_parent().remove_child(part)
			instance.free()
			rig.add_child(part)
			part.owner = null
			part.name = id
			part.skeleton = NodePath("..")
			part.transform = original.transform
			part.custom_aabb = original.custom_aabb
			part.visibility_range_begin = original.visibility_range_begin
			part.visibility_range_end = original.visibility_range_end
			part.visibility_range_begin_margin = original.visibility_range_begin_margin
			part.visibility_range_end_margin = original.visibility_range_end_margin
			part.cast_shadow = original.cast_shadow
			part.set_meta("no_auto_surface", true)
			part.set_meta(Appearance.PIECE_ID, id)
			part.set_meta(Appearance.PIECE_LEVEL, level)
			if id in FOLLOWS_BODY:
				_set_width(part, width)
			all_new.append(part)
	return Appearance.apply_pieces(all_new, profile) == OK


static func _set_width(part: MeshInstance3D, width: float) -> void:
	var slim := part.find_blend_shape_by_name("Body_Slim")
	var broad := part.find_blend_shape_by_name("Body_Broad")
	if slim >= 0:
		part.set_blend_shape_value(slim, maxf(0.0, -width))
	if broad >= 0:
		part.set_blend_shape_value(broad, maxf(0.0, width))


## A standalone assembled pilot at one detail level for previews (creator,
## fitting room). Plays the rest clip. Null if the pieces are missing.
static func make_figure(profile: Dictionary, level: int = 0) -> Node3D:
	if not available():
		return null
	var scene := load("res://art/hub/pilot%s.glb" % SUFFIXES[level]) as PackedScene
	if scene == null:
		return null
	var figure := scene.instantiate() as Node3D
	if figure == null or not dress(figure, profile):
		if figure:
			figure.free()
		return null
	for player: AnimationPlayer in figure.find_children("*", "AnimationPlayer", true, false):
		if player.has_animation(&"At_Rest"):
			player.get_animation(&"At_Rest").loop_mode = Animation.LOOP_LINEAR
			player.play(&"At_Rest")
	return figure


## A still head-and-torso display figure for a shelf: fewer pieces, one
## detail level (use 1 or 2), no running animation, the legs shrunk away at the
## hips. Null if the pieces are missing.
static func make_bust(profile: Dictionary, level: int = 1) -> Node3D:
	if not available():
		return null
	var scene := load("res://art/hub/pilot%s.glb" % SUFFIXES[level]) as PackedScene
	if scene == null:
		return null
	var figure := scene.instantiate() as Node3D
	if figure == null or not dress(figure, profile, true):
		if figure:
			figure.free()
		return null
	for player: AnimationPlayer in figure.find_children("*", "AnimationPlayer", true, false):
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		if player.has_animation(&"At_Rest"):
			player.play(&"At_Rest")
			player.seek(0.0, true)
		player.active = false
	for rig: Skeleton3D in figure.find_children("*", "Skeleton3D", true, false):
		for bone in ["Thigh.R", "Thigh.L"]:
			var id := rig.find_bone(bone)
			if id >= 0:
				rig.set_bone_pose_scale(id, Vector3.ONE * 0.001)
	return figure
