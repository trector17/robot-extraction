extends "res://tests/visual/moving_bay_review.gd"
## Optional pilot replacements driven by the recorded Pilot Bay pedestrians.
## The old walkers remain the transform source and the comparison subjects.

const Appearance := preload("res://tests/visual/pilot_appearance.gd")
const LOOKS := ["moss", "navy", "bone"]
const STATURE := [Vector3(0.95, 0.97, 0.97), Vector3(1.05, 1.035, 1.035), Vector3(1.02, 0.99, 0.99)]
const PHASE := [0.16, 0.61, 0.82]
const STRIP := 8
const BLEND_SECONDS := 0.3
const WALK := &"Pilot_Walk"
const IDLE := &"At_Rest"

var crowd: Node3D
var enabled := true
var pilots: Array[Node3D] = []
var players: Array[AnimationPlayer] = []
var rigs: Array[Skeleton3D] = []
var _distance: Array[PackedFloat64Array] = []
# The source mesh and its duplicates may be freed in either order. Keep
# their surface overrides alive until the last shared instance is gone.
var _cloth: Array[BaseMaterial3D] = []


func stage(models: String) -> Error:
	var result := super.stage(models)
	if result != OK or models.is_empty():
		return result
	if bay.walkers.size() != LOOKS.size():
		return ERR_INVALID_DATA
	var first := _load_model(models.path_join("pilot_lod1.glb"))
	if not first:
		return ERR_CANT_OPEN
	first.remove_meta("review_asset")
	crowd = Node3D.new()
	crowd.name = "Pedestrians"
	proposal.add_child(crowd)
	for i in LOOKS.size():
		# Duplicate the nodes only. Material maps, skins, animation tracks and
		# geometry are shared, with an independent playback cursor per body.
		var actor := first if i == 0 else first.duplicate() as Node3D
		actor.name = "Walker_" + LOOKS[i]
		crowd.add_child(actor)
		var meshes := actor.find_children("*", "MeshInstance3D", true, false)
		var skeletons := actor.find_children("*", "Skeleton3D", true, false)
		var player := _actor(actor, IDLE)
		if meshes.size() != 1 or skeletons.size() != 1 or not player or not player.has_animation(WALK):
			return ERR_INVALID_DATA
		var part := meshes[0] as MeshInstance3D
		if not i:
			var shared := _shared_mesh(part)
			if not shared:
				return ERR_INVALID_DATA
			part.mesh = shared
		var cloth := part.mesh.surface_get_material(0).duplicate() as BaseMaterial3D
		cloth.albedo_texture = ImageTexture.create_from_image(_palette(LOOKS[i]))
		cloth.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		cloth.texture_repeat = false
		part.set_surface_override_material(0, cloth)
		_cloth.append(cloth)
		pilots.append(actor)
		players.append(player)
		rigs.append(skeletons[0])
		_distance.append(_distances(bay.walkers[i].root))
	set_crowd(enabled)
	seek_route(0.0)
	return OK


func set_crowd(use_models: bool) -> void:
	enabled = use_models
	if not crowd:
		return
	crowd.visible = enabled and proposal.visible
	for walker in bay.walkers:
		walker.root.visible = not crowd.visible


func set_proposed(show_proposal: bool) -> void:
	super.set_proposed(show_proposal)
	set_crowd(enabled)


# Keep the imported StandardMaterial3D lighting model. The first texel is a
# neutral multiplier for existing vertex paint. Each of the other six dyes
# has its own texel, selected by UV rather than a mesh copy for every outfit.
func _palette(id: String) -> Image:
	var image := Image.create_empty(STRIP, 1, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var swatches := Appearance._pigments(Appearance.PROFILES[id])
	var keys := Appearance.DYES.values()
	for i in keys.size():
		var color: Color = swatches[keys[i]]
		image.set_pixel(i + 1, 0, color.linear_to_srgb())
	return image


func _shared_mesh(part: MeshInstance3D) -> ArrayMesh:
	var src := part.mesh as ArrayMesh
	if not src or src.get_surface_count() != 3 or src.surface_get_name(0) != "ST_Crowd cloth":
		return null
	var mesh := ArrayMesh.new()
	var keys := Appearance.DYES.values()
	for surface in src.get_surface_count():
		var arrays := src.surface_get_arrays(surface)
		if surface == 0:
			var jacket := Appearance._jacket_mask(arrays, Appearance._jacket_binds(part))
			var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if jacket.size() != points.size() or colors.size() != points.size():
				return null
			var uv := PackedVector2Array()
			uv.resize(colors.size())
			for i in colors.size():
				var dye := colors[i].to_rgba32() >> 8
				var slot := keys.find(dye) + 1
				if dye == Appearance.COAT and not jacket[i]:
					slot = 0
				if slot:
					colors[i] = Color.WHITE
				# Give each triangle a nonzero footprint within its texel.
				uv[i] = Vector2((slot + 0.5 + 0.1 * points[i].x) / STRIP, 0.2 + points[i].y * 0.3)
			arrays[Mesh.ARRAY_COLOR] = colors
			arrays[Mesh.ARRAY_TEX_UV] = uv
		mesh.add_surface_from_arrays(src.surface_get_primitive_type(surface), arrays)
		mesh.surface_set_material(surface, src.surface_get_material(surface))
		mesh.surface_set_name(surface, src.surface_get_name(surface))
	mesh.shadow_mesh = src.shadow_mesh
	return mesh


func _distances(walker: Node3D) -> PackedFloat64Array:
	var root := _parts.find(walker)
	var lengths := PackedFloat64Array([0.0])
	for tick in range(1, _frames.size()):
		var a: Transform3D = _frames[tick - 1][root]
		var b: Transform3D = _frames[tick][root]
		lengths.append(lengths[-1] + a.origin.distance_to(b.origin))
	return lengths


func _at(track: PackedFloat64Array, frame: float) -> float:
	var a := floori(frame)
	return lerpf(track[a], track[mini(a + 1, track.size() - 1)], frame - a)


func seek_traffic(seconds: float) -> void:
	super.seek_traffic(seconds)
	for i in pilots.size():
		var walker := bay.walkers[i].root as Node3D
		var basis := walker.global_basis * Basis(Vector3.UP, PI)
		pilots[i].global_transform = Transform3D(basis.scaled_local(STATURE[i]), walker.global_position + Vector3.UP * FLOOR_Y)
		var track := _distance[i]
		var frame := bay._t * HZ
		var a := maxf(0, frame - BLEND_SECONDS * HZ * 0.5)
		var b := minf(track.size() - 1, frame + BLEND_SECONDS * HZ * 0.5)
		# Ease into the moving gait just before a departure, then settle
		# into the waiting pose as the original controller reaches its mark.
		var speed := (_at(track, b) - _at(track, a)) * HZ / (b - a)
		var amount := 0.0 if traffic == "frozen" else smoothstep(0.0, 1.3, speed)
		var phase: float = _at(track, frame) / (METRES_PER_CYCLE * STATURE[i].z) + PHASE[i]
		_pose(i, phase, amount)


func _sample(player: AnimationPlayer, rig: Skeleton3D, clip: StringName, seconds: float) -> void:
	# Constant facial channels on a stride can be omitted by the importer.
	# Clear residual eyelid or gaze values from the last idle blend.
	rig.reset_bone_poses()
	if player.current_animation != clip:
		player.play(clip)
	player.seek(fposmod(seconds, player.current_animation_length), true)


func _pose(index: int, phase: float, amount: float) -> void:
	var player := players[index]
	var rig := rigs[index]
	var idle: Array[Transform3D] = []
	# The only double samples occur at starts and stops. Explicit local
	# interpolation keeps random seeks independent of previous playback.
	if amount < 0.9999:
		_sample(player, rig, IDLE, bay._t + 1.87 * index)
		if amount < 0.0001:
			return
		for i in rig.get_bone_count():
			idle.append(rig.get_bone_pose(i))
	_sample(player, rig, WALK, phase * player.get_animation(WALK).length)
	for i in idle.size():
		rig.set_bone_pose(i, idle[i].interpolate_with(rig.get_bone_pose(i), amount))
