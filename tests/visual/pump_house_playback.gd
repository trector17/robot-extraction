extends RefCounted
## Optional M-08 playback. This is a fixed pose sampler, with no live player,
## collision, animation clock, input or changes to the normal pilot camera.

const Room := preload("res://tests/visual/annex_field_review.gd")
const FEEDS := ["chase", "switch"]
const RATE := 60
const TICKS := 480
const DURATION := float(TICKS) / RATE
const SLOTS := ["chassis", "head_part", "legs", "weapon_l", "weapon_r", "core"]
const LENS := ["fov", "near", "far", "cull_mask"]

var actor: Node3D
var _room: Room
var _library: AnimationLibrary
var _targets := {}
var _tracks := {}
var _saved := {}
var _body_layers := 0


# Use the same named slots and RobotAnim's actual rig arrays on both sides.
# Several wheels and mesh nodes get run-dependent @Node names from Godot.
static func channels(body: Node3D, visual: Node3D, camera: Camera3D) -> Dictionary:
	var map := {"Pilot:global_transform": [body], "Pilot:visible": [body],
		"Camera:global_transform": [camera]}
	for field in LENS:
		map["Camera:" + field] = [camera]
	var pivots := {"Visual": visual}
	for slot in SLOTS:
		var pivot := visual.get_node(slot)
		pivots[slot] = pivot
		map[slot + ":layers"] = pivot.find_children("*", "VisualInstance3D", true, false)
	var anim := visual.get_node("Anim") as RobotAnim
	for i in anim.wheels.size():
		pivots["Wheel%d" % i] = anim.wheels[i].node
	for i in anim.spinners.size():
		pivots["Spinner%d" % i] = anim.spinners[i].node
	for i in anim.pulses.size():
		var mesh := anim.pulses[i] as MeshInstance3D
		map["Pulse%d:emission_energy_multiplier" % i] = [mesh.material_override]
	for key in pivots:
		map[key + ":transform"] = [pivots[key]]
		map[key + ":visible"] = [pivots[key]]
	return map


# Resolve only the known numeric, mask and transform fields. No AnimationPlayer,
# method tracks, arbitrary node paths or signals are evaluated.
func _bind(clip: Animation) -> Array:
	if clip == null or clip.get_script() != null or clip.length != DURATION or clip.get_track_count() != _targets.size():
		return []
	var seen := {}
	var entries := []
	for i in clip.get_track_count():
		var key := String(clip.track_get_path(i))
		if not _targets.has(key) or seen.has(key) or clip.track_get_type(i) != Animation.TYPE_VALUE:
			return []
		seen[key] = true
		var prop := key.get_slice(":", 1)
		var nodes: Array = _targets[key]
		if nodes.is_empty() or nodes[0] == null or clip.track_get_key_count(i) != TICKS + 1:
			return []
		# The visual body stays outside the tree until every track is valid.
		var kind := TYPE_TRANSFORM3D if prop == "global_transform" else typeof(nodes[0].get(prop))
		for j in TICKS + 1:
			if absf(clip.track_get_key_time(i, j) - float(j) / RATE) > 0.00001:
				return []
			var sample: Variant = clip.track_get_key_value(i, j)
			if typeof(sample) != kind:
				return []
			if (kind == TYPE_TRANSFORM3D or kind == TYPE_FLOAT) and not is_finite_value(sample):
				return []
		entries.append({"nodes": nodes, "prop": prop, "camera": key.begins_with("Camera:")})
		if prop == "layers":
			_body_layers |= int(clip.track_get_key_value(i, 0))
	return entries


static func is_finite_value(value: Variant) -> bool:
	return value.is_finite() if value is Transform3D else is_finite(value)


func attach(stage, tracks: Resource) -> Error:
	if not stage is Room or not stage.is_inside_tree() or not stage.robot or not stage.camera or not stage.models:
		return ERR_INVALID_PARAMETER
	if not tracks is AnimationLibrary or tracks.get_script() != null:
		return ERR_INVALID_DATA
	for feed in FEEDS:
		if not tracks.has_animation(feed):
			return ERR_INVALID_DATA
	reset()
	if is_instance_valid(actor):
		actor.free()
	_room = stage
	_library = tracks as AnimationLibrary
	_tracks.clear()
	_body_layers = 0
	actor = Node3D.new()
	actor.name = "PumpHousePilot"
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	actor.hide()
	var visual := Node3D.new()
	visual.name = "Visual"
	actor.add_child(visual)
	RobotBuilder.build(visual, Room.STARTER, "player")
	FactionMarks.build(visual, Room.STARTER, "friendly", FactionMarks.FRIENDLY)
	var anim := visual.get_node("Anim") as RobotAnim
	for mesh in anim.pulses:
		# Never animate a material shared with another robot.
		mesh.material_override = mesh.material_override.duplicate()
	_targets = channels(actor, visual, stage.camera)
	for feed in FEEDS:
		_tracks[feed] = _bind(_library.get_animation(feed))
		if _tracks[feed].is_empty():
			actor.free()
			_targets.clear()
			_tracks.clear()
			return ERR_INVALID_DATA
	stage.add_child(actor)
	return OK


# Exact sampled keys stay bit-for-bit intact. Interpolate rotation over the
# shortest arc within one 60 Hz step. Masks and visibility are held until
# the next sample so a backward seek crosses the same culling boundary.
static func _at(clip: Animation, index: int, tick: int, weight: float) -> Variant:
	var value: Variant = clip.track_get_key_value(index, tick)
	if weight > 0.0 and tick < TICKS:
		if value is Transform3D:
			return value.interpolate_with(clip.track_get_key_value(index, tick + 1), weight)
		if value is float:
			return lerpf(value, clip.track_get_key_value(index, tick + 1), weight)
	return value


func seek(feed: String, seconds: float, follow: bool = true) -> Error:
	if not is_instance_valid(_room) or not is_instance_valid(actor):
		return ERR_UNCONFIGURED
	if not _tracks.has(feed) or not is_finite(seconds):
		return ERR_INVALID_PARAMETER
	var camera := _room.camera
	if _saved.is_empty():
		_saved = {"visible": _room.robot.visible, "eye": camera.global_transform}
		for field in LENS:
			_saved[field] = camera.get(field)
	_room.robot.hide()
	var frame := clampf(seconds, 0.0, DURATION) * RATE
	var tick := floori(frame + 0.000001)
	var weight := maxf(0.0, frame - tick)
	var clip := _library.get_animation(feed)
	var entries: Array = _tracks[feed]
	for i in entries.size():
		var entry: Dictionary = entries[i]
		if not follow and entry.camera:
			continue
		var value: Variant = _at(clip, i, tick, weight)
		if entry.prop == "global_transform":
			value = _room.models.global_transform * value
		for node in entry.nodes:
			if node.get(entry.prop) != value:
				node.set(entry.prop, value)
	if not follow:
		camera.cull_mask |= _body_layers
	return OK


func reset() -> void:
	if _saved.is_empty():
		return
	if is_instance_valid(_room):
		actor.hide()
		_room.robot.visible = _saved.visible
		_room.camera.global_transform = _saved.eye
		for field in LENS:
			_room.camera.set(field, _saved[field])
	_saved.clear()
