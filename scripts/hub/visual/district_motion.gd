extends RefCounted
## One clock per prop shared by all distance levels. Manual sampling supports
## film scrubbing and lets distant equipment sleep in the live game.

const WALK := &"Pilot_Walk"
const STRIDE := 1.16
# Distant crowds bank four frames beyond 30 m from the pilot. Start
# sampling below that threshold to allow for the spring-arm camera.
const CROWD_RANGE := 24.0
const CROWD_INTERVAL := 4
const MAX_WALK_SPEED := 3.5

var root: Node3D
var follow: Node3D
var offset_y := 0.0
var task := ""
var offset := 0.0
## Metres of travel per second of the walk clip, and the fastest step still
## played as walking. The player's pilot runs faster than any bystander.
var stride := STRIDE
var max_speed := MAX_WALK_SPEED
## When set, returns the controller's own speed in m/s. Used instead of the
## measured displacement when the controller moves on the physics tick while
## this runs per rendered frame (the displacement then alternates between
## zero and double on high refresh rates).
var speed_source := Callable()
## When set and false, the figure is hidden (the original one is showing).
var gate := Callable()
## Follow the controller's transform even while the controller itself is
## hidden (the link rig's stand-in clone is hidden, this figure replaces it).
var ignore_follow_visibility := false
## 0..1 blend from the clip into a seated pose, and which one: &"bench" (knees
## bent, hands on the thighs) or &"chair" (reclined, legs out, hands forward).
var sit := 0.0
var sit_style := &"bench"
## Extra metres the ankles hang lower than the hip in the chair pose. The
## Pilot Bay pod leans back, which lifts the legs; this lays them on the rest.
var chair_leg_drop := 0.0
## Shrink the head away (the link rig's camera flies into the visor).
var head_hidden := false
var _clip: StringName
var _meshes: Array[MeshInstance3D] = []
var _players: Array[AnimationPlayer] = []
var _rigs: Array[Skeleton3D] = []
var _step := 0.0
var _moving := false
var _bank_frames := 0
var _bank_seconds := 0.0
var _bank_travel := 0.0
var _posed := false


func _init(item: Node3D, phase: float) -> void:
	root = item
	offset = phase
	_clip = item.get_meta("district_clip")
	for player: AnimationPlayer in item.find_children("*", "AnimationPlayer", true, false):
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		# GLB does not carry repeat flags. Keep the pilot clips playing
		# when advance() crosses a seam before the distance-based seek.
		if _clip == &"At_Rest" and player.has_animation(WALK):
			player.get_animation(WALK).loop_mode = Animation.LOOP_LINEAR
			player.get_animation(_clip).loop_mode = Animation.LOOP_LINEAR
		player.play(_clip)
		_players.append(player)
	# One representative mesh per distance level. The player's assembled
	# pilot adds extra piece meshes (meta `pilot_piece`) to each level.
	for mesh: MeshInstance3D in item.find_children("*", "MeshInstance3D", true, false):
		if not mesh.has_meta(&"pilot_piece"):
			_meshes.append(mesh)
	_rigs.assign(item.find_children("*", "Skeleton3D", true, false))


# Copy the existing controller's transform. It still controls spacing,
# arrival, turns, pauses and ducking out of a focused camera.
func _track() -> float:
	if not is_instance_valid(follow):
		root.hide()
		return 0.0
	var shown := true if ignore_follow_visibility else follow.is_visible_in_tree()
	root.visible = shown and (gate.is_null() or bool(gate.call()))
	var start := root.global_position
	root.global_transform = follow.global_transform.rotated_local(Vector3.UP, PI)
	root.global_position.y += offset_y
	return start.distance_to(root.global_position)


func _clear_bank() -> void:
	_bank_frames = 0
	_bank_seconds = 0.0
	_bank_travel = 0.0


# Always copy the controller transform immediately. For distant figures
# compare the path length and elapsed time over the same interval, whether
# the controller moved in one update or four. A large jump resets at once.
func _gait(delta: float, travelled: float, distance: float) -> float:
	if delta > 0.0:
		if distance > CROWD_RANGE and _bank_frames < CROWD_INTERVAL - 1 \
				and travelled < max_speed * delta * CROWD_INTERVAL:
			_bank_frames += 1
			_bank_seconds += delta
			_bank_travel += travelled
			return -1.0
		delta += _bank_seconds
		travelled += _bank_travel
	if _bank_frames:
		_clear_bank()
	_moving = delta > 0.0 and travelled > 0.03 * delta and travelled < max_speed * delta
	if _moving:
		_step += travelled / stride
	return delta


func sample(time: float, delta: float, eye: Vector3) -> void:
	var travelled := _track() if follow != null else 0.0
	if follow != null and delta > 0.0 and speed_source.is_valid():
		travelled = float(speed_source.call()) * delta
	# The live camera uses the native distance bands. Warm up a narrow
	# overlap at boundaries. Offline seeks include every tier for LOD locks.
	var distance := eye.distance_to(root.to_global(_meshes[0].custom_aabb.get_center()))
	var cutoff := _meshes[-1].visibility_range_end if follow != null else 35.0
	if delta > 0.0 and (not root.is_visible_in_tree() or distance > cutoff):
		if _bank_frames:
			_clear_bank()
		return
	if follow != null:
		delta = _gait(delta, travelled, distance)
		if delta < 0.0:
			return
	var clip := WALK if _moving else _clip
	var t := _step + offset if _moving else time + offset
	for i in _players.size():
		var mesh := _meshes[i]
		if delta > 0.0 and (distance < mesh.visibility_range_begin - 0.5 or distance > mesh.visibility_range_end + 0.5):
			continue
		var player := _players[i]
		if clip == &"Grid_Rounds":
			_inspect(player, _rigs[i], t)
			continue
		var posed := task != "" or sit > 0.001 or head_hidden
		if posed or _posed:
			_rigs[i].reset_bone_poses()
		if player.current_animation != clip:
			player.play(clip, 0.15 if delta > 0.0 else 0.0)
		if follow != null and delta > 0.0:
			player.advance(delta)
		player.seek(fposmod(t, player.current_animation_length), true)
		if task != "":
			_work(_rigs[i], t)
		if sit > 0.001:
			_sit_pose(_rigs[i], sit)
		if head_hidden:
			_hide_head(_rigs[i])
	_posed = task != "" or sit > 0.001 or head_hidden


# Grid_Rounds is a crossing, not a loop. Keep only its planted stance
# between frames 69 and 155. Off_Duty shares those foot contacts and
# provides a seamless six-second rest while the meter is back on the belt.
func _inspect(player: AnimationPlayer, rig: Skeleton3D, seconds: float) -> void:
	var t := fposmod(seconds, 12.0)
	var frame := t * 24.0
	var weight := smoothstep(69.0, 84.0, frame) * (1.0 - smoothstep(141.0, 155.0, frame))
	var rest: Array[Transform3D] = []
	if weight < 1.0:
		if player.current_animation != &"Off_Duty":
			player.play(&"Off_Duty")
		player.seek(fposmod(t, player.current_animation_length), true)
		if weight <= 0.0:
			return
		for i in rig.get_bone_count():
			rest.append(rig.get_bone_pose(i))
	if player.current_animation != &"Grid_Rounds":
		player.play(&"Grid_Rounds")
	player.seek(t, true)
	for i in rest.size():
		rig.set_bone_pose(i, rest[i].interpolate_with(rig.get_bone_pose(i), weight))


# Pose the gloved hands on the physical controls. The standing clip still
# owns breathing, gaze and weight shift. Each elbow hangs down and out.
func _work(rig: Skeleton3D, t: float) -> void:
	var grill := task == "grill"
	var head := rig.find_bone("Head")
	var pose := rig.get_bone_global_pose(head)
	pose.basis = pose.basis.rotated(Vector3.RIGHT, 0.40 if grill else 0.11)
	rig.set_bone_global_pose(head, pose)
	for side in [-1.0, 1.0]:
		var wrist: Vector3
		if grill:
			# Reach to the handles one at a time, clear of the hotplate.
			var lift := pow(maxf(0.0, side * sin(t * TAU / 3.0)), 4)
			wrist = Vector3(side * 0.26, 1.177 + lift * 0.095, 0.351 - lift * 0.05)
		elif side > 0.0:
			# The ball is 87 mm from the pivot. Match both angles of the
			# Insert_Coin clip in the player's reversed local coordinates.
			var tilt := 0.055 * cos(t * TAU / 3.0)
			var lean := 0.151 * sin(t * TAU * 3.0 / 5.0)
			var lever := 0.087 * cos(tilt)
			wrist = Vector3(0.219 - lever * sin(lean), 1.216 + lever * cos(lean), 0.458 - 0.087 * sin(tilt))
		else:
			# The right taps the button bank.
			var press := pow(0.5 + 0.5 * sin(t * TAU * 2.0), 3.0)
			wrist = Vector3(-0.176, 1.265 - 0.011 * press, 0.436)
		_arm(rig, ".R" if side < 0.0 else ".L", wrist, side)


const SEAT_BONES := ["Thigh.R", "Shin.R", "Boot.R", "UpperArm.R", "Forearm.R", "Hand.R",
		"Thigh.L", "Shin.L", "Boot.L", "UpperArm.L", "Forearm.L", "Hand.L"]


# Blend the clip pose into a seated one. The hips stay where the controller
# put them; legs and arms are solved to targets relative to the hip joints.
func _sit_pose(rig: Skeleton3D, amount: float) -> void:
	var ids: Array[int] = []
	for bone in SEAT_BONES:
		var id := rig.find_bone(bone)
		if id < 0:
			return
		ids.append(id)
	var clip: Array[Transform3D] = []
	for id in ids:
		clip.append(rig.get_bone_pose(id))
	var chair := sit_style == &"chair"
	for side in [-1.0, 1.0]:
		var suffix := ".R" if side < 0.0 else ".L"
		var hip := rig.get_bone_global_pose(rig.find_bone("Thigh" + suffix)).origin
		var ankle: Vector3
		var wrist: Vector3
		if chair:
			ankle = hip + Vector3(side * 0.03, -0.12 - chair_leg_drop, 0.74)
			wrist = Vector3(side * 0.20, hip.y + 0.26, hip.z + 0.34)
		else:
			ankle = hip + Vector3(side * 0.03, -0.37, 0.40)
			wrist = Vector3(side * 0.18, hip.y + 0.165, hip.z + 0.25)
		_leg(rig, suffix, ankle)
		_arm(rig, suffix, wrist, side)
	for k in ids.size():
		rig.set_bone_pose(ids[k], clip[k].interpolate_with(rig.get_bone_pose(ids[k]), amount))


func _leg(rig: Skeleton3D, suffix: String, ankle: Vector3) -> void:
	var upper := rig.find_bone("Thigh" + suffix)
	var lower := rig.find_bone("Shin" + suffix)
	var foot := rig.find_bone("Boot" + suffix)
	var a := rig.get_bone_global_pose(upper)
	var b := rig.get_bone_global_pose(lower)
	var c := rig.get_bone_global_pose(foot)
	var l1 := a.origin.distance_to(b.origin)
	var l2 := b.origin.distance_to(c.origin)
	var reach := ankle - a.origin
	var distance := clampf(reach.length(), absf(l1 - l2) + 0.001, l1 + l2 - 0.001)
	var along := (l1 * l1 - l2 * l2 + distance * distance) / (2.0 * distance)
	var axis := reach.normalized()
	# The knee bends forward and up.
	var bend := Vector3(0.0, 1.0, 0.4).slide(axis).normalized()
	var knee := a.origin + axis * along + bend * sqrt(maxf(0.0, l1 * l1 - along * along))
	a.basis = Basis(Quaternion(a.basis.y.normalized(), (knee - a.origin).normalized())) * a.basis
	b.basis = Basis(Quaternion(b.basis.y.normalized(), (ankle - knee).normalized())) * b.basis
	b.origin = knee
	c.origin = ankle
	c.basis = rig.get_bone_global_rest(foot).basis
	rig.set_bone_global_pose(upper, a)
	rig.set_bone_global_pose(lower, b)
	rig.set_bone_global_pose(foot, c)


func _hide_head(rig: Skeleton3D) -> void:
	var head := rig.find_bone("Head")
	if head >= 0:
		rig.set_bone_pose_scale(head, Vector3.ONE * 0.001)


func _arm(rig: Skeleton3D, suffix: String, wrist: Vector3, side: float) -> void:
	var upper := rig.find_bone("UpperArm" + suffix)
	var lower := rig.find_bone("Forearm" + suffix)
	var hand := rig.find_bone("Hand" + suffix)
	var a := rig.get_bone_global_pose(upper)
	var b := rig.get_bone_global_pose(lower)
	var c := rig.get_bone_global_pose(hand)
	var l1 := a.origin.distance_to(b.origin)
	var l2 := b.origin.distance_to(c.origin)
	var reach := wrist - a.origin
	var distance := clampf(reach.length(), absf(l1 - l2) + 0.001, l1 + l2 - 0.001)
	var along := (l1 * l1 - l2 * l2 + distance * distance) / (2.0 * distance)
	var axis := reach.normalized()
	var bend := Vector3(side * 0.4, -1.0, 0.0).slide(axis).normalized()
	var elbow := a.origin + axis * along + bend * sqrt(maxf(0.0, l1 * l1 - along * along))
	a.basis = Basis(Quaternion(a.basis.y.normalized(), (elbow - a.origin).normalized())) * a.basis
	b.basis = Basis(Quaternion(b.basis.y.normalized(), (wrist - elbow).normalized())) * b.basis
	b.origin = elbow
	c.origin = wrist
	c.basis = Basis(Vector3.RIGHT, PI / 2.0 + 0.14)
	rig.set_bone_global_pose(upper, a)
	rig.set_bone_global_pose(lower, b)
	rig.set_bone_global_pose(hand, c)
