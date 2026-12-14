class_name RobotAnim
extends Node
## Procedural animation for a robot built by RobotBuilder: wheels spin with
## ground speed, legs walk (biped stride, spider ripple, quad trot), hover
## skirts bob, thruster flames flicker, core rings spin and cores pulse.
## Speed comes from how far the robot root moved since last frame, so it
## works for player bots, AI, arena playback and static garage previews alike.
## Bots far from the camera skip the update.

const FAR := 70.0

var root: Node3D
var wheels: Array = []    # {node, radius}
var hips: Array = []      # {hip, knee?, foot?, phase, kind}
var bobbers: Array = []   # Node3D
var flames: Array = []    # MeshInstance3D
var spinners: Array = []  # {node, axis, speed}
var pulses: Array = []    # MeshInstance3D (emissive)

var _last := Vector3.ZERO
var _has_last := false
var _gait := 0.0
var _speed := 0.0
var _t := 0.0
var _step := 0   # footfall counter (C50 footstep sounds)
var _owner_bot: Node3D = null   # the Robot this rig belongs to (root is its Visual child)


func bind(r: Node3D) -> void:
	root = r
	_t = randf() * 10.0


func _process(delta: float) -> void:
	if root == null or not root.is_inside_tree() or delta <= 0.0:
		return
	_t += delta
	var pos := root.global_position
	var fwd_speed := 0.0
	if _has_last:
		var v := (pos - _last) / delta
		v.y = 0.0
		var fwd := -root.global_transform.basis.z
		fwd.y = 0.0
		fwd_speed = v.dot(fwd.normalized()) if fwd.length() > 0.01 else 0.0
		if v.length() > 40.0:   # teleport, not motion
			fwd_speed = 0.0
	_last = pos
	_has_last = true
	_speed = lerpf(_speed, fwd_speed, clampf(delta * 8.0, 0.0, 1.0))
	var cam := root.get_viewport().get_camera_3d() if root.get_viewport() else null
	if cam and cam.global_position.distance_to(pos) > FAR:
		return
	var abs_speed := absf(_speed)
	for w in wheels:
		if not is_instance_valid(w["node"]):
			continue
		(w["node"] as Node3D).rotate_x(-_speed * delta / maxf(0.05, float(w["radius"])))
	var stride := clampf(abs_speed / 5.0, 0.0, 1.0)
	_gait += delta * (1.5 + abs_speed * 1.1) * (1.0 if _speed >= 0.0 else -1.0)
	if not hips.is_empty():
		_footfall(stride)
	for h in hips:
		if not is_instance_valid(h["hip"]):
			continue
		var ph: float = _gait + float(h["phase"])
		var hip: Node3D = h["hip"]
		match String(h["kind"]):
			"biped":
				var swing := sin(ph) * 0.55 * stride
				hip.rotation.x = swing
				(h["knee"] as Node3D).rotation.x = -maxf(0.0, cos(ph)) * 0.9 * stride
				(h["foot"] as Node3D).rotation.x = -swing * 0.6
			"spider":
				hip.rotation.y = sin(ph) * 0.3 * stride
				hip.rotation.z = maxf(0.0, cos(ph)) * 0.18 * stride * signf(hip.position.x)
			"quad":
				hip.rotation.x = sin(ph) * 0.35 * stride
	for b in bobbers:
		(b as Node3D).position.y = sin(_t * 2.2) * 0.05
	for f in flames:
		var s := randf_range(0.8, 1.2) * (1.0 + stride * 0.4)
		(f as Node3D).scale = Vector3(1.0, s, 1.0)
	for sp in spinners:
		if not is_instance_valid(sp["node"]):
			continue
		(sp["node"] as Node3D).rotate_object_local(sp["axis"], float(sp["speed"]) * delta)
	for p in pulses:
		if not is_instance_valid(p):
			continue
		var m := (p as MeshInstance3D).material_override as StandardMaterial3D
		if m and m.emission_enabled:
			var dim := float((p as Node).get_meta("dim", 0.0))   # set by RobotBuilder.tint_pivot
			m.emission_energy_multiplier = (2.6 + sin(_t * 3.0) * 0.6) * (1.0 - dim)


## A foot lands every half gait cycle (every quarter for spider legs):
## tells SoundKit, which plays the player's own steps and nearby bots'.
func _footfall(stride: float) -> void:
	var kind := String(hips[0]["kind"])
	var step := int(floor(_gait / (PI * (0.5 if kind == "spider" else 1.0))))
	if step == _step:
		return
	_step = step
	if stride > 0.2:
		SoundKit.footstep(owner_robot(), kind, stride)


## The Robot whose body this rig animates. RobotBuilder builds under the
## robot's `Visual` node, so walk up from root to the first Robot; previews
## with no Robot above them (garage bay, shop shelves) fall back to root.
func owner_robot() -> Node3D:
	if is_instance_valid(_owner_bot):
		return _owner_bot
	var n: Node = root
	while n != null:
		if n is Robot:
			_owner_bot = n as Node3D
			return _owner_bot
		n = n.get_parent()
	return root
