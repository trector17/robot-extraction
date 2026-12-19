class_name RobotAnim
extends Node
## Procedural animation for a robot built by RobotBuilder: wheels spin with
## ground speed, legs walk (biped stride, spider ripple, quad trot), hover
## skirts bob, thruster flames flicker, core rings spin and cores pulse.
## Speed comes from how far the robot root moved since last frame, so it
## works for player bots, AI, arena playback and static garage previews alike.
## Bots far from the camera skip the update.
##
## Combat body language (C54), only for rigs that belong to a Robot:
##  - aim: torso and head yaw/pitch toward the aim target (the pilot's
##    crosshair point; an AI's current target once it is aware), AI arms
##    pitch/yaw too (the pilot's arms are aimed by PlayerRobot._aim_arms).
##  - hit flinch: every hit kicks the body away from the attacker on a
##    damped spring, scaled by damage, plus a jolt on the hit part's pivot;
##    a stagger (the `stagger` weapon special, charged melee, boss slam) is a
##    bigger rock back with the knees giving.
##  - death topple: the body tips over its bottom edge away from the last
##    hit and lands (legs buckle, hover skirts and jets die). Wide, low
##    bodies slump instead. A toppled wreck moves its Robot origin (name tag,
##    strip range, minimap) and its body collider to where it landed.
## No per-frame allocations: pivots and rest poses are cached in bind().

const FAR := 70.0

var root: Node3D
var wheels: Array = []    # {node, radius}
var hips: Array = []      # {hip, knee?, foot?, phase, kind}
var bobbers: Array = []   # Node3D
var flames: Array = []    # MeshInstance3D
var spinners: Array = []  # {node, axis, speed}
var pulses: Array = []    # MeshInstance3D (emissive)

# --- C54 combat body language (see header)
const AIM_RATE := 8.0
const TORSO_MAX_YAW := 0.22
const HEAD_MAX_YAW := 0.75
const HEAD_MAX_PITCH := 0.35
const ARM_MAX_YAW := 0.35
const ARM_MAX_PITCH := 0.6
const SPRING_K := 140.0
const SPRING_DAMP := 13.0
const TOPPLE_TIME := 0.62
var _bot: Robot = null           # the Robot this rig animates (null in previews)
var _pilot := false              # PlayerRobot: arms are aimed by its own code
var _pv_chassis: Node3D
var _pv_head: Node3D             # built-in head joint (chassis/head)
var _pv_head_part: Node3D        # fitted head part pivot
var _pv_core: Node3D
var _pv_arm_l: Node3D
var _pv_arm_r: Node3D
var _rest_rot := {}              # Node3D -> Vector3 rest rotation
var _rest_pos := {}              # Node3D -> Vector3 rest position
var _aim_w := 0.0                # 0..1 blend toward aiming
var _aim_yaw := 0.0
var _aim_pitch := 0.0
var _arm_yaw := Vector2.ZERO     # per arm (l, r)
var _arm_pitch := Vector2.ZERO
var _tilt := Vector2.ZERO        # body flinch: x = pitch, y = roll
var _tilt_v := Vector2.ZERO
var _drop := 0.0                 # knees give on a stagger
var _jolt_node: Node3D           # hit part pivot
var _jolt := Vector3.ZERO        # its extra rotation, decays
var _hit_dir := Vector3.ZERO     # robot-local direction toward the last attacker
var _hit_age := 99.0
var _hp_seen := {}               # slot -> hp at the last hit (damage size)
var _last_stagger := 0.0
var _root_rest := Transform3D.IDENTITY
var _body_live := false          # root pose was changed and needs writing
var _topple_t := -1.0            # >= 0 while dead
var _topple_axis := Vector3.RIGHT
var _topple_pivot := Vector3.ZERO
var _topple_edge := Vector3.ZERO      # the body box's bottom edge (collider pivot)
var _topple_angle := 1.4
var _topple_done := false
var _slump := false
var _sink := 0.12                # how far the body settles as the legs give
var _last := Vector3.ZERO
var _has_last := false
var _gait := 0.0
var _speed := 0.0
var _t := 0.0
var _step := 0   # footfall counter (C50 footstep sounds)


func bind(r: Node3D) -> void:
	root = r
	_t = randf() * 10.0
	_bind_combat()


func _process(delta: float) -> void:
	delta *= DevHooks.anim_scale()  # dev tools: anim speed / freeze (1.0 in release)
	if root == null or not root.is_inside_tree() or delta <= 0.0:
		return
	_t += delta
	if _topple_t >= 0.0:
		_topple_step(delta)
		return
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
	if _bot:
		_combat_step(delta)   # after the gait so a stagger can bend the knees further


# ================================================= C54: aim, flinch, topple
## Finds the Robot above this rig (RobotBuilder builds under its `Visual`
## node before the Robot enters the tree) and caches the pivots it poses.
func _bind_combat() -> void:
	var n: Node = root
	while n != null and not (n is Robot):
		n = n.get_parent()
	if n == null:
		return   # garage turntable, shop shelf, arena playback dummy
	_bot = n as Robot
	_pilot = _bot.has_method("input_active")
	_root_rest = root.transform   # provisional: re-read at the first flinch/topple
	_pv_chassis = root.get_node_or_null("chassis") as Node3D
	_pv_head = root.get_node_or_null("chassis/head") as Node3D
	_pv_head_part = root.get_node_or_null("head_part") as Node3D
	_pv_core = root.get_node_or_null("core") as Node3D
	_pv_arm_l = root.get_node_or_null("weapon_l") as Node3D
	_pv_arm_r = root.get_node_or_null("weapon_r") as Node3D
	for pv in [_pv_chassis, _pv_head, _pv_head_part, _pv_core, _pv_arm_l, _pv_arm_r]:
		if pv:
			_rest_rot[pv] = (pv as Node3D).rotation
			_rest_pos[pv] = (pv as Node3D).position
	_bot.damaged.connect(_on_bot_damaged)
	_bot.died.connect(_on_bot_died)


## World point this robot is aiming at, or null (no target / not aware).
func _aim_target() -> Variant:
	if _bot.dead or _bot.linked_out:
		return null
	if _pilot:
		var c: Variant = _bot.get("controls_enabled")
		if c == false:
			return null
		var p: Variant = _bot.get("last_aim_point")
		return p if p is Vector3 and p != Vector3.ZERO else null
	var t: Variant = _bot.get("target")
	if not (t is Robot) or not is_instance_valid(t) or (t as Robot).dead:
		return null
	var brain: Variant = _bot.get("brain")
	if brain is RefCounted and (brain as RefCounted).has_method("is_aware"):
		if not bool((brain as RefCounted).call("is_aware")):
			return null
	elif str(_bot.get("state")) != "engage":
		return null
	return (t as Robot).chest_point()


func _combat_step(delta: float) -> void:
	var k := clampf(delta * AIM_RATE, 0.0, 1.0)
	_hit_age += delta
	# --- big stagger: any fresh stagger (weapon special, charged melee, slam)
	var st := _bot.stagger_timer
	if st > _last_stagger + 0.05:
		_kick(1.0, true)
	_last_stagger = st
	# --- aim
	var tgt: Variant = _aim_target()
	var want_yaw := 0.0
	var want_pitch := 0.0
	var want_arm_yaw := Vector2.ZERO
	var want_arm_pitch := Vector2.ZERO
	if tgt != null:
		var lp: Vector3 = root.to_local(tgt as Vector3)
		var chest := _pv_chassis.position if _pv_chassis else Vector3(0, 1.2, 0)
		var d := lp - chest
		var flat := Vector2(d.x, d.z).length()
		if flat > 0.5:
			want_yaw = atan2(-d.x, -d.z)
			want_pitch = atan2(d.y, flat)
		if not _pilot:
			if _pv_arm_l:
				var da := lp - (_rest_pos[_pv_arm_l] as Vector3)
				want_arm_yaw.x = clampf(atan2(-da.x, -da.z), -ARM_MAX_YAW, ARM_MAX_YAW)
				want_arm_pitch.x = clampf(atan2(da.y, Vector2(da.x, da.z).length()), -ARM_MAX_PITCH, ARM_MAX_PITCH)
			if _pv_arm_r:
				var db := lp - (_rest_pos[_pv_arm_r] as Vector3)
				want_arm_yaw.y = clampf(atan2(-db.x, -db.z), -ARM_MAX_YAW, ARM_MAX_YAW)
				want_arm_pitch.y = clampf(atan2(db.y, Vector2(db.x, db.z).length()), -ARM_MAX_PITCH, ARM_MAX_PITCH)
	_aim_w = lerpf(_aim_w, 1.0 if tgt != null else 0.0, k)
	_aim_yaw = lerpf(_aim_yaw, clampf(want_yaw, -HEAD_MAX_YAW - TORSO_MAX_YAW, HEAD_MAX_YAW + TORSO_MAX_YAW), k)
	_aim_pitch = lerpf(_aim_pitch, clampf(want_pitch, -HEAD_MAX_PITCH, HEAD_MAX_PITCH), k)
	_arm_yaw = _arm_yaw.lerp(want_arm_yaw, k)
	_arm_pitch = _arm_pitch.lerp(want_arm_pitch, k)
	# --- flinch springs
	# Substepped so a slow frame (software renderer, hitch) can't blow it up.
	var steps := mini(8, ceili(delta / 0.016))
	var sub := minf(delta, 0.128) / float(steps)
	for i in steps:
		_tilt_v += (-_tilt * SPRING_K - _tilt_v * SPRING_DAMP) * sub
		_tilt += _tilt_v * sub
	_drop = move_toward(_drop, 0.0, delta * 0.5)
	_jolt *= exp(-delta * 9.0)
	# --- pose: torso yaw (core and fitted head orbit with it), head on top
	var torso := clampf(_aim_yaw * 0.4, -TORSO_MAX_YAW, TORSO_MAX_YAW) * _aim_w
	var head_yaw := clampf(_aim_yaw * _aim_w - torso, -HEAD_MAX_YAW, HEAD_MAX_YAW)
	var head_pitch := _aim_pitch * _aim_w
	if _pv_chassis:
		_pose(_pv_chassis, Vector3(0, torso, 0))
	if _pv_head:
		_pose(_pv_head, Vector3(head_pitch * 0.6, head_yaw, 0))
	var pivot := _pv_chassis.position if _pv_chassis else Vector3.ZERO
	if _pv_core:
		_pose(_pv_core, Vector3(0, torso, 0))
		_pv_core.position = pivot + ((_rest_pos[_pv_core] as Vector3) - pivot).rotated(Vector3.UP, torso)
	if _pv_head_part:
		_pose(_pv_head_part, Vector3(head_pitch * 0.6, torso + head_yaw, 0))
		_pv_head_part.position = pivot + ((_rest_pos[_pv_head_part] as Vector3) - pivot).rotated(Vector3.UP, torso)
	if not _pilot:
		if _pv_arm_l:
			_pose(_pv_arm_l, Vector3(_arm_pitch.x, _arm_yaw.x, 0) * _aim_w)
		if _pv_arm_r:
			_pose(_pv_arm_r, Vector3(_arm_pitch.y, _arm_yaw.y, 0) * _aim_w)
	# --- whole-body flinch about the feet
	if _tilt.length_squared() > 0.000002 or _drop > 0.001 or absf(_tilt_v.x) + absf(_tilt_v.y) > 0.001:
		root.transform = Transform3D(Basis.from_euler(Vector3(_tilt.x, 0, _tilt.y)), Vector3(0, -_drop, 0)) * _root_rest
		_body_live = true
	elif _body_live:
		root.transform = _root_rest
		_body_live = false
	# --- knees give a little while the body drops
	if _drop > 0.001:
		for h in hips:
			if String(h["kind"]) == "biped" and is_instance_valid(h["hip"]):
				(h["hip"] as Node3D).rotation.x += _drop * 2.5
				(h["knee"] as Node3D).rotation.x -= _drop * 5.0


## rest rotation + aim offset + the hit jolt when this pivot took the hit.
func _pose(pv: Node3D, offset: Vector3) -> void:
	var r: Vector3 = (_rest_rot[pv] as Vector3) + offset
	if pv == _jolt_node:
		r += _jolt
	pv.rotation = r


## The root's rest pose is read whenever it is not being posed, so scaling
## applied after setup (CompanionRobot._shrink, the convoy hauler) is kept.
## C66's limp (DamageLook) is left out, or each hit would bake it in for good.
func _capture_rest() -> void:
	if not _body_live and _topple_t < 0.0:
		var t := root.transform
		var dl := _bot.get_node_or_null("DamageLook") if _bot else null
		if dl and dl.has_method("unlimped"):
			t = dl.unlimped(t)
		_root_rest = t


## Body kick away from the last hit. `strength` 0..1; `big` = stagger.
func _kick(strength: float, big: bool) -> void:
	_capture_rest()
	var away := -_hit_dir if _hit_age < 0.6 and _hit_dir != Vector3.ZERO else Vector3(0, 0, 1)
	var v := (6.0 if big else 0.6 + 1.6 * strength)
	# +pitch leans the top toward +Z, +roll toward -X (see Basis.from_euler).
	_tilt_v += Vector2(away.z, -away.x) * v
	if big:
		_drop = maxf(_drop, 0.12)


func _on_bot_damaged(slot: String, attacker: Robot) -> void:
	if _bot == null or _bot.dead:
		return
	var p: Dictionary = _bot.parts.get(slot, {})
	if p.is_empty():
		return
	var hp := float(p["hp"])
	var prev := float(_hp_seen.get(slot, p["max_hp"]))
	_hp_seen[slot] = hp
	var dealt := maxf(0.0, prev - hp)
	var strength := clampf(dealt / 30.0, 0.15, 1.0)
	if attacker and is_instance_valid(attacker) and attacker != _bot:
		var d := _bot.global_transform.basis.inverse() * (attacker.global_position - _bot.global_position)
		d.y = 0.0
		_hit_dir = d.normalized() if d.length_squared() > 0.01 else Vector3.ZERO
	else:
		_hit_dir = Vector3.ZERO
	_hit_age = 0.0
	_kick(strength, false)
	# The hit part's pivot jolts away from the hit too.
	var pv: Node3D = null
	match slot:
		"chassis": pv = _pv_chassis
		"head": pv = _pv_head_part
		"core": pv = _pv_core
		"weapon_l": pv = null if _pilot else _pv_arm_l   # the pilot's arms belong to _aim_arms
		"weapon_r": pv = null if _pilot else _pv_arm_r
	if pv:
		var away := -_hit_dir if _hit_dir != Vector3.ZERO else Vector3(0, 0, 1)
		_jolt_node = pv
		_jolt = Vector3(away.z, 0.0, -away.x) * (0.12 + 0.3 * strength) + Vector3(0, randf_range(-0.08, 0.08), 0) * strength


# ------------------------------------------------------------------ topple
func _on_bot_died(_r: Robot) -> void:
	if _topple_t >= 0.0:
		return
	_capture_rest()
	# Robot.die() (and CompanionRobot's) gives the visual root a random
	# pitch/roll death tilt for bodies nobody animates. The topple is this
	# body's death pose, so keep only the rest scale: baked into the rest, that
	# tilt (up to 12-20 deg) could cancel a 5-8 deg slump and leave a wreck
	# standing upright.
	_root_rest.basis = Basis.from_scale(_root_rest.basis.get_scale())
	_topple_t = 0.0
	# Fall away from the last attacker, else to a random side.
	var fd := -_hit_dir if _hit_age < 2.0 and _hit_dir != Vector3.ZERO else Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)
	fd.y = 0.0
	fd = fd.normalized()
	var size := _body_size()
	var half := (absf(fd.x) * size.x + absf(fd.z) * size.z) * 0.5
	_topple_edge = fd * half
	_topple_pivot = _topple_edge * 0.8   # meshes sit inside the padded body box
	_topple_axis = Vector3.UP.cross(fd).normalized()
	# Legged, hover and jet bodies tip over onto their side or back; wheeled
	# and tracked ones (and anything wider than it is tall) slump on their
	# running gear instead: a small sag, arms and head drooping.
	var rolling := hips.is_empty() and bobbers.is_empty() and not wheels.is_empty()
	# A spider's legs reach past its body box: it drops onto its belly with
	# the legs curling up rather than tipping over onto them.
	var spider := not hips.is_empty() and String(hips[0]["kind"]) == "spider"
	_slump = rolling or spider or size.y < half * 1.4
	_sink = 0.5 if spider else 0.12
	_topple_angle = deg_to_rad(randf_range(5.0, 8.0)) if _slump else deg_to_rad(randf_range(78.0, 88.0))
	# Engines die with the robot.
	for f in flames:
		if is_instance_valid(f):
			(f as Node3D).visible = false


## The robot's body collider size (what the wreck lies as).
func _body_size() -> Vector3:
	var cs := _body_shape()
	if cs and cs.shape is BoxShape3D:
		return (cs.shape as BoxShape3D).size * cs.scale
	return Vector3(1.6, 2.0, 1.4)


func _body_shape() -> CollisionShape3D:
	for ch in _bot.get_children():
		if ch is CollisionShape3D:
			return ch as CollisionShape3D
	return null


func _topple_xform(angle: float, drop: float) -> Transform3D:
	var fall := Transform3D(Basis(_topple_axis, angle), Vector3.ZERO)
	return Transform3D(Basis(), _topple_pivot) * fall * Transform3D(Basis(), -_topple_pivot + Vector3(0, -drop, 0)) * _root_rest


func _topple_step(delta: float) -> void:
	if _topple_done or not is_instance_valid(_bot):
		return
	_topple_t += delta
	var u := clampf(_topple_t / TOPPLE_TIME, 0.0, 1.0)
	# Gravity-like: slow start, fast finish, then a small settling bounce.
	var angle := _topple_angle * u * u
	if _topple_t > TOPPLE_TIME:
		var b := _topple_t - TOPPLE_TIME
		angle = _topple_angle - absf(sin(b * 14.0)) * exp(-b * 9.0) * 0.12
	var buckle := clampf(_topple_t / 0.3, 0.0, 1.0)
	root.transform = _topple_xform(angle, _sink * buckle)
	_buckle_legs(buckle)
	_droop(_pv_arm_l, -0.45, buckle)
	_droop(_pv_arm_r, -0.45, buckle)
	_droop(_pv_head, -0.35, buckle)
	_droop(_pv_head_part, -0.35, buckle)
	for b in bobbers:
		(b as Node3D).position.y = -0.12 * buckle
	if _topple_t >= TOPPLE_TIME + 0.45:
		_land()


## A dead part sags: pitch toward `pitch` (down), yaw back to rest.
func _droop(pv: Node3D, pitch: float, k: float) -> void:
	if pv == null or not _rest_rot.has(pv):
		return
	var rest: Vector3 = _rest_rot[pv]
	pv.rotation = pv.rotation.lerp(rest + Vector3(pitch, 0, 0), k * 0.25)


## Legs give way as the body goes over.
func _buckle_legs(k: float) -> void:
	for h in hips:
		if not is_instance_valid(h["hip"]):
			continue
		var hip: Node3D = h["hip"]
		match String(h["kind"]):
			"biped":
				hip.rotation.x = lerpf(hip.rotation.x, 0.8, k)   # thigh forward, knee folds back
				(h["knee"] as Node3D).rotation.x = lerpf((h["knee"] as Node3D).rotation.x, -1.4, k)
				(h["foot"] as Node3D).rotation.x = lerpf((h["foot"] as Node3D).rotation.x, 0.6, k)
			"spider":
				hip.rotation.z = lerpf(hip.rotation.z, 0.7 * signf(hip.position.x), k)   # legs curl up
			"quad":
				hip.rotation.x = lerpf(hip.rotation.x, 0.35 * signf(hip.position.z), k)


## Settled: the wreck's origin, name tag and body collider move to where the
## body lies, so strip range, the minimap and companions use its real spot.
## The pilot's own body stays put (the camera follows its origin).
func _land() -> void:
	_topple_done = true
	var x := _topple_xform(_topple_angle, _sink)
	root.transform = x
	set_process(false)
	if _pilot or _bot.team == "player" or not _bot.is_inside_tree():
		return
	var c := x * Vector3(0, _body_size().y * 0.5, 0)
	var off := Vector3(c.x, 0.0, c.z)
	var shift := Transform3D(Basis(), -off)
	var cs := _body_shape()
	if cs:
		cs.transform = shift * _topple_body(cs.transform)
	root.transform = shift * x
	_bot.global_position += _bot.global_transform.basis * off
	var tag: Variant = _bot.get("name_tag")
	if tag is Node3D:
		(tag as Node3D).position.y = maxf(2.6, (tag as Node3D).position.y - _body_size().y * 0.5)


## The body collider tipped over its own bottom edge, so it rests on the
## ground instead of digging in (move_and_slide would push it back up).
func _topple_body(t: Transform3D) -> Transform3D:
	var fall := Transform3D(Basis(_topple_axis, _topple_angle), Vector3.ZERO)
	return Transform3D(Basis(), _topple_edge + Vector3(0, 0.02, 0)) * fall * Transform3D(Basis(), -_topple_edge) * t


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
		var foot: Variant = hips[posmod(step, hips.size())].get("foot")  # C107: dust where that foot landed
		var bot := owner_robot()
		FootfallDust.spawn(bot, (foot as Node3D).global_position if foot is Node3D and (foot as Node3D).is_inside_tree() else bot.global_position, kind, stride)


## The Robot whose body this rig animates (C54's `_bot`, found at bind).
## Previews with no Robot above them (garage bay, shop shelves) fall back
## to root; a rig bound before its Robot was in place looks up once more.
func owner_robot() -> Node3D:
	if is_instance_valid(_bot):
		return _bot
	var n: Node = root
	while n != null:
		if n is Robot:
			return n as Node3D
		n = n.get_parent()
	return root
