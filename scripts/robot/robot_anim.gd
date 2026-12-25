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
##
## Animation polish pass (anim-pass): stride-matched gaits (feet stay planted:
## the hips drop over the stance leg instead of feet lifting off), the upper
## body bobs, sways over the stance leg, leans into speed, surges and turns
## and follows on springs (head lags a beat), idle breathing and look-around
## scans, hover/jet drift tilt, tread rumble, and weapon kicks: guns climb and
## settle, melee arms sweep an arc with a torso twist. Body motion only runs
## within NEAR metres; tunables are the POLISH block below.

const FAR := 70.0

var root: Node3D
var wheels: Array = []    # {node, radius}
var hips: Array = []      # {hip, knee?, foot?, phase, kind}
var bobbers: Array = []   # Node3D
var flames: Array = []    # MeshInstance3D
var spinners: Array = []  # {node, axis, speed}
var pulses: Array = []    # MeshInstance3D (emissive)
var belts: Array = []     # {mi, per_m}: GLB tread belt meshes (vertex shader, see PartModels)
var strokes: Array = []   # {node, rest, axis, travel, ret, slot, k}: GLB weapon bolts / slides / punches
var jaws: Array = []      # {node, rest, axis, bend, ret, slot, k}: GLB grabbing jaws
var chains: Array = []    # {node, shoes, pos, rot, slot, k, phase, speed, boost, decay}: GLB chainsaw chains
var steers: Array = []    # {node, rest, axis, limit, rate, front, angle}: GLB wheel axles that steer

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
var _ground_from := Quaternion.IDENTITY   # living ground tilt at death ...
var _ground_to := Quaternion.IDENTITY     # ... easing to the ground plane the wreck lies on
var _collider_rest := Transform3D.IDENTITY
var _last := Vector3.ZERO
var _has_last := false
var _gait := 0.0
var _speed := 0.0
var _t := 0.0
var _step := 0   # footfall counter (C50 footstep sounds)

# --- POLISH: tunables for the animation polish pass (all visual only)
const NEAR := 38.0                 # body bob, lean, idle life, kicks only inside this
const GAIT_MIN_RATE := 1.5         # rad/s the gait clock idles at
const GAIT_MAX_RATE := 11.0        # cap, so fast bots don't blur their legs
const BIPED_SWING := 0.45          # thigh swing (rad) at full stride
const QUAD_SWING := 0.35
const SPIDER_REACH := 0.8          # metres a spider foot travels per half cycle
const BIPED_SWAY := 0.045          # metres the torso shifts over the stance leg
const FOLLOW_K := 260.0            # upper body follows the hips on a spring
const FOLLOW_D := 20.0
const HEAD_LAG_K := 150.0          # head trails the torso a beat
const HEAD_LAG_D := 12.0
const LEAN_K := 90.0
const LEAN_D := 14.0
const LEAN_SPEED := 0.016          # forward lean (rad) per m/s, legged bots
const LEAN_ACCEL := 0.011          # surge lean (rad) per m/s^2
const LEAN_TURN := 0.05            # bank (rad) per rad/s of turning
const LEAN_MAX := 0.15
const DASH_LEAN := 0.42            # body pitch / roll (rad) into a dash
const DASH_FLAME := 2.4            # thruster flame stretch while dashing
const HOVER_TILT := 1.8            # hover skirts tilt this much more than the body
const BREATH_RATE := 1.7           # rad/s
const BREATH_AMP := 0.012          # metres
const SCAN_WAIT := Vector2(2.2, 5.5)   # seconds between idle look-arounds
const SCAN_YAW := 0.65
const SCAN_PITCH := 0.18
const SCAN_RATE := 4.0
const KICK_K := 160.0              # weapon kick spring (underdamped: a small settle)
const KICK_D := 11.0
const GUN_CLIMB := 12.0            # arm pitch velocity per metre of recoil depth
const GUN_ROCK := 2.5              # body rock-back velocity per metre of recoil depth
const MELEE_ARC := 0.6             # rad the arm sweeps across
const MELEE_TWIST := 2.5           # torso twist velocity on a swing
const PILOT_FP_SCALE := 0.4        # own body motion in the headset view

var _pv_legs: Node3D
var _legs_rest := Vector3.ZERO
var _arm_rest := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var _reach := 0.0                  # metres a foot travels per half gait cycle
var _leg_len := 1.0
var _yaw_last := 0.0
var _turn := 0.0                   # smoothed yaw rate (rad/s, + = left)
var _accel := 0.0                  # smoothed forward acceleration
var _speed_prev := 0.0
var _near := true
var _hip_drop := 0.0
var _bob_want := Vector3.ZERO      # upper-body offset the gait asks for
var _bob := Vector3.ZERO           # what the torso shows (spring follower)
var _bob_v := Vector3.ZERO
var _head_off := Vector3.ZERO      # head lag relative to the torso
var _head_v := Vector3.ZERO
var _lean_want := Vector2.ZERO     # x = pitch (+ = back), y = roll (+ = left)
var _lean := Vector2.ZERO
var _lean_v := Vector2.ZERO
var _twist := 0.0                  # torso yaw from melee swings
var _twist_v := 0.0
var _kick_p := Vector2.ZERO        # per arm (l, r): pitch kick
var _kick_pv := Vector2.ZERO
var _kick_y := Vector2.ZERO        # per arm: yaw kick
var _kick_yv := Vector2.ZERO
var _swings := 0
var _scan := Vector2.ZERO          # x = yaw, y = pitch of an idle look-around
var _scan_want := Vector2.ZERO
var _scan_timer := 2.0
var _belt_t := 0.0
var _steer_yaw := 0.0
var _steer_rate := 0.0


## Every node the gait, spin, flame and pulse code poses or reads each frame.
## MeshBake leaves these (and what they hang from) alone.
func rig_nodes() -> Array:
	var out: Array = []
	for w in wheels:
		out.append(w["node"])
	for h in hips:
		for k in ["hip", "knee", "foot"]:
			if h.has(k):
				out.append(h[k])
	out.append_array(bobbers)
	out.append_array(flames)
	for sp in spinners:
		out.append(sp["node"])
	out.append_array(pulses)
	return out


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
	var cam_d := cam.global_position.distance_to(pos) if cam else 0.0
	if cam_d > FAR:
		_far_ground_step(delta)
		return
	_near = cam_d < NEAR
	var abs_speed := absf(_speed)
	for w in wheels:
		if not is_instance_valid(w["node"]):
			continue
		(w["node"] as Node3D).rotate_x(-_speed * delta * float(w.get("dir", 1.0)) / maxf(0.05, float(w["radius"])))
	_part_rig(delta)
	if not belts.is_empty():
		_belt_t += _speed * delta
		for b in belts:
			if is_instance_valid(b["mi"]):
				(b["mi"] as MeshInstance3D).set_instance_shader_parameter("offset", _belt_t * float(b["per_m"]))
	var stride := clampf(abs_speed / 5.0, 0.0, 1.0)
	# Stride-matched: the gait clock runs so a planted foot keeps pace with
	# the ground (capped for very fast bots).
	if _reach <= 0.0:
		_measure_legs()
	var rate := minf(GAIT_MIN_RATE + PI * abs_speed / _reach, GAIT_MAX_RATE)
	_gait += delta * rate * (1.0 if _speed >= 0.0 else -1.0)
	if not hips.is_empty():
		_footfall(stride)
	for h in hips:
		if not is_instance_valid(h["hip"]):
			continue
		var ph: float = _gait + float(h["phase"])
		var hip: Node3D = h["hip"]
		match String(h["kind"]):
			"biped":
				# Swing leg folds at the knee, stance leg keeps a soft knee,
				# the foot stays flat to the ground and lifts its toe before
				# the heel strikes.
				var swing := sin(ph) * BIPED_SWING * stride
				var fwd := maxf(0.0, cos(ph))
				var bend := -(fwd * fwd * 1.05 + 0.06) * stride
				hip.rotation.x = swing
				(h["knee"] as Node3D).rotation.x = bend
				(h["foot"] as Node3D).rotation.x = -(swing + bend) + 0.6 * stride * fwd * maxf(0.0, sin(ph))
			"spider":
				# Ripple: sweep forward while the foot is up, push back planted.
				var up := maxf(0.0, cos(ph))
				hip.rotation.y = sin(ph) * 0.3 * stride
				hip.rotation.z = up * up * 0.3 * stride * signf(hip.position.x)
			"quad":
				# Trot: the swing leg lifts out and forward, the stance leg pushes.
				hip.rotation.x = sin(ph) * QUAD_SWING * stride
				hip.rotation.z = maxf(0.0, cos(ph)) * 0.16 * stride * signf(hip.position.x)
	if _bot and _near:
		_body_motion(delta, stride, abs_speed)
	for b in bobbers:
		var bn := b as Node3D
		bn.position.y = sin(_t * 2.2) * 0.05
		if _bot:
			if not _rest_rot.has(bn):
				_rest_rot[bn] = bn.rotation
			bn.rotation = (_rest_rot[bn] as Vector3) + Vector3(_lean.x, 0.0, _lean.y) * HOVER_TILT
	var dash_on := _dashing()
	for f in flames:
		var s := randf_range(0.8, 1.2) * (1.0 + stride * 0.4)
		if dash_on:
			s *= DASH_FLAME   # afterburner: the thrusters flare for the burst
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
		if not _near:
			_body_rest()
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
	_pv_legs = root.get_node_or_null("legs") as Node3D
	if _pv_legs:
		_legs_rest = _pv_legs.position
	for pv in [_pv_chassis, _pv_head, _pv_head_part, _pv_core, _pv_arm_l, _pv_arm_r]:
		if pv:
			_rest_rot[pv] = (pv as Node3D).rotation
			_rest_pos[pv] = (pv as Node3D).position
	# Arms: WeaponSystem/DashGuard pose them as rest_pos + offset; the body
	# motion moves that rest each frame (see _arm_follow), so pin it now.
	for i in 2:
		var arm: Node3D = _pv_arm_l if i == 0 else _pv_arm_r
		if arm:
			if not arm.has_meta("rest_pos"):
				arm.set_meta("rest_pos", arm.position)
			_arm_rest[i] = arm.get_meta("rest_pos")
	var b := root.global_transform.basis if root.is_inside_tree() else root.transform.basis
	_yaw_last = atan2(b.z.x, b.z.z)
	_scan_timer = randf_range(SCAN_WAIT.x, SCAN_WAIT.y)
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
	if t == null or not is_instance_valid(t) or not (t is Robot) or (t as Robot).dead:  # valid first: `is` on a freed instance errors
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
		# POLISH springs: torso follows the hips, head trails the torso,
		# lean, melee twist and weapon kicks.
		_bob_v += ((_bob_want - _bob) * FOLLOW_K - _bob_v * FOLLOW_D) * sub
		_bob += _bob_v * sub
		_head_v += ((_bob - _head_off) * HEAD_LAG_K - _head_v * HEAD_LAG_D) * sub
		_head_off += _head_v * sub
		_lean_v += ((_lean_want - _lean) * LEAN_K - _lean_v * LEAN_D) * sub
		_lean += _lean_v * sub
		_twist_v += (-_twist * KICK_K - _twist_v * KICK_D) * sub
		_twist += _twist_v * sub
		_kick_pv += (-_kick_p * KICK_K - _kick_pv * KICK_D) * sub
		_kick_p += _kick_pv * sub
		_kick_yv += (-_kick_y * KICK_K - _kick_yv * KICK_D) * sub
		_kick_y += _kick_yv * sub
	_drop = move_toward(_drop, 0.0, delta * 0.5)
	_jolt *= exp(-delta * 9.0)
	# --- pose: torso yaw (core and fitted head orbit with it), head on top,
	# all riding the body bob and lean
	var torso := clampf(_aim_yaw * 0.4, -TORSO_MAX_YAW, TORSO_MAX_YAW) * _aim_w
	var idle := 1.0 - _aim_w
	var head_yaw := clampf(_aim_yaw * _aim_w - torso + _scan.x * idle, -HEAD_MAX_YAW, HEAD_MAX_YAW)
	var head_pitch := _aim_pitch * _aim_w + _scan.y * idle
	var s := _motion_scale()
	var lean := _lean.limit_length(DASH_LEAN) * s
	var bob := _bob * s
	var body := Vector3(lean.x, torso + _twist * s, lean.y)
	var bb := Basis.from_euler(body)
	var pivot := (_rest_pos[_pv_chassis] as Vector3) if _pv_chassis else Vector3.ZERO
	if _pv_chassis:
		_pose(_pv_chassis, body)
		_pv_chassis.position = pivot + bob
	if _pv_head:
		_pose(_pv_head, Vector3(head_pitch * 0.6, head_yaw, 0))
	if _pv_core:
		_pose(_pv_core, body)
		_pv_core.position = pivot + bob + bb * ((_rest_pos[_pv_core] as Vector3) - pivot)
	if _pv_head_part:
		_pose(_pv_head_part, Vector3(head_pitch * 0.6 + lean.x, body.y + head_yaw, lean.y))
		_pv_head_part.position = pivot + _head_off * s + bb * ((_rest_pos[_pv_head_part] as Vector3) - pivot)
	var ab := Basis.from_euler(Vector3(lean.x, 0.0, lean.y))   # arms aim on their own: no torso yaw
	_arm_follow(_pv_arm_l, 0, pivot, bob, ab)
	_arm_follow(_pv_arm_r, 1, pivot, bob, ab)
	if not _pilot:
		if _pv_arm_l:
			_pose(_pv_arm_l, Vector3(_arm_pitch.x, _arm_yaw.x, 0) * _aim_w + Vector3(lean.x + _kick_p.x, _kick_y.x, lean.y))
		if _pv_arm_r:
			_pose(_pv_arm_r, Vector3(_arm_pitch.y, _arm_yaw.y, 0) * _aim_w + Vector3(lean.x + _kick_p.y, _kick_y.y, lean.y))
	# --- whole-body flinch about the feet, on top of the ground tilt
	var ground_moved := _ground_tilt_step(delta)
	var flinching := _tilt.length_squared() > 0.000002 or _drop > 0.001 or absf(_tilt_v.x) + absf(_tilt_v.y) > 0.001
	var grounded := _ground_tilt.length_squared() > GROUND_TILT_EPS * GROUND_TILT_EPS
	if flinching or grounded:
		if flinching or ground_moved or not _body_live:
			_capture_rest()   # no-op while the body is posed; keeps a post-setup scale
			var lean_b := Basis.from_euler(Vector3(_ground_tilt.x, 0, _ground_tilt.y))
			if flinching:
				lean_b = lean_b * Basis.from_euler(Vector3(_tilt.x, 0, _tilt.y))
			root.transform = Transform3D(lean_b, Vector3(0, -_drop, 0)) * _root_rest
		if ground_moved or not _body_live:
			_tilt_hitboxes(Basis.from_euler(Vector3(_ground_tilt.x, 0, _ground_tilt.y)))
			_tilt_shown = _ground_tilt
		_body_live = true
	elif _body_live:
		root.transform = _root_rest
		_tilt_hitboxes(Basis.IDENTITY)
		_tilt_shown = Vector2.ZERO
		_body_live = false
	# --- knees give a little while the body drops
	if _drop > 0.001:
		for h in hips:
			if String(h["kind"]) == "biped" and is_instance_valid(h["hip"]):
				(h["hip"] as Node3D).rotation.x += _drop * 2.5
				(h["knee"] as Node3D).rotation.x -= _drop * 5.0


## Ground tilt (Tyler 12-23: wheels stuck up in the air on a hill). The body
## pitches and rolls to the floor normal under the robot, so the running gear
## lies on a slope instead of the front wheels digging in and the back ones
## hanging. Wheels and treads follow it fully, legs less (feet swing on their
## own), hover bodies a little. Reads the physics floor normal, so it costs
## nothing extra per bot. Bots past FAR only look a few times a second and
## snap (_far_ground_step); asleep ones are laid on the terrain once, when they
## go to sleep (rest_on). Wrecks lie on the slope they fell on (_on_bot_died).
const GROUND_TILT_RATE := 9.0      # smoothing (1/s): follows a slope, ignores mesh facets
const GROUND_TILT_MAX := 0.6       # rad, about 34 degrees
const GROUND_TILT_EPS := 0.002     # rad, below this the body counts as level
const GROUND_TILT_AIR := 0.3       # seconds airborne before the body levels out
const TILT_GAIN_ROLLING := 1.0
const TILT_GAIN_LEGS := 0.7
const TILT_GAIN_HOVER := 0.4
const FAR_TILT_EVERY := 0.4        # seconds between looks for a bot past FAR
const FAR_TILT_STEP := 0.03        # rad: smaller changes can't be seen from there
var _ground_tilt := Vector2.ZERO   # x = pitch, y = roll (rad), robot-local
var _tilt_gain := -1.0             # < 0 until worked out from the rig
var _air_t := 0.0
var _tilt_shown := Vector2.ZERO    # the ground tilt last written to the body and its hitboxes
var _far_t := randf() * FAR_TILT_EVERY


## Eases `_ground_tilt` toward the slope under the robot; true if it changed.
func _ground_tilt_step(delta: float) -> bool:
	if _bot == null:
		return false
	var target := _ground_tilt
	if _bot.is_on_floor():
		_air_t = 0.0
		target = _tilt_for(_bot.get_floor_normal())
	else:
		_air_t += delta
		if _air_t > GROUND_TILT_AIR:
			target = Vector2.ZERO   # in the air: level out slowly
	var next := _ground_tilt.lerp(target, 1.0 - exp(-GROUND_TILT_RATE * delta))
	if next.distance_to(_ground_tilt) < 0.0002:
		return false
	_ground_tilt = next
	return true


## The body pitch and roll that suit a world-space ground normal.
func _tilt_for(normal: Vector3) -> Vector2:
	if _tilt_gain < 0.0:
		if not hips.is_empty():
			_tilt_gain = TILT_GAIN_LEGS
		elif not bobbers.is_empty():
			_tilt_gain = TILT_GAIN_HOVER
		elif not wheels.is_empty():
			_tilt_gain = TILT_GAIN_ROLLING
		else:
			_tilt_gain = TILT_GAIN_LEGS   # jacks and jets: nothing rigged, but they stand on it too
	var n := _bot.global_basis.orthonormalized().inverse() * normal
	var t := Vector2(atan2(n.z, n.y), -asin(clampf(n.x, -1.0, 1.0))) * _tilt_gain
	return t.clamp(Vector2.ONE * -GROUND_TILT_MAX, Vector2.ONE * GROUND_TILT_MAX)


## Past FAR nothing is posed each frame, but a bot standing bolt upright on a
## hillside still shows (and more so through an optic). Look a few times a
## second and write the body once when the slope under it changed.
func _far_ground_step(delta: float) -> void:
	_far_t -= delta
	if _far_t > 0.0 or _bot == null:
		return
	_far_t = FAR_TILT_EVERY
	if _bot.is_on_floor():
		_snap_tilt(_tilt_for(_bot.get_floor_normal()))


## Lays the body on ground with this world normal at once. For bots that are
## asleep: they never move_and_slide, so they have no floor to read.
func rest_on(normal: Vector3) -> void:
	if _bot != null and _topple_t < 0.0:
		_snap_tilt(_tilt_for(normal))


func _snap_tilt(tilt: Vector2) -> void:
	if tilt.distance_to(_tilt_shown) < FAR_TILT_STEP:
		return
	_capture_rest()
	_ground_tilt = tilt
	_tilt_shown = tilt
	var b := Basis.from_euler(Vector3(tilt.x, 0, tilt.y))
	root.transform = Transform3D(b, Vector3.ZERO) * _root_rest
	_tilt_hitboxes(b)
	_body_live = true


## The part hitboxes hang off the Robot, not the visual root, so they take the
## ground tilt too (about the same point, the feet) or shots at a tilted head
## or core would miss the parts you see.
func _tilt_hitboxes(b: Basis) -> void:
	if _bot == null:
		return
	for a in _bot.hitboxes:
		if is_instance_valid(a):
			(a as Node3D).basis = b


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
	_lie_on_ground()
	# Robot.die() (and CompanionRobot's) gives the visual root a random
	# pitch/roll death tilt for bodies nobody animates. The topple is this
	# body's death pose, so keep only the rest scale: baked into the rest, that
	# tilt (up to 12-20 deg) could cancel a 5-8 deg slump and leave a wreck
	# standing upright.
	_root_rest.basis = Basis.from_scale(_root_rest.basis.get_scale())
	_topple_t = 0.0
	if _pv_legs:
		_pv_legs.position = _legs_rest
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


## A wreck lies on the slope it fell on, running gear flat to the ground,
## instead of snapping upright and hanging off the hill by one edge. Read once,
## at death: the body eases from its living tilt to the ground plane while it
## topples, and the collider and part hitboxes take that plane now.
func _lie_on_ground() -> void:
	_ground_from = Quaternion.from_euler(Vector3(_ground_tilt.x, 0, _ground_tilt.y))
	var n := _bot.global_basis.orthonormalized().inverse() * ground_normal(_bot, _body_size())
	_ground_to = Quaternion(Vector3.UP, n.normalized())
	var b := Basis(_ground_to)
	_tilt_hitboxes(b)
	var cs := _body_shape()
	if cs:
		_collider_rest = cs.transform
		cs.transform = Transform3D(b) * _collider_rest


## World normal of the plane through the ground under `bot`'s footprint: five
## short rays, so one kerb or facet does not decide it. Sides with a drop or a
## step count as level with the middle. UP when there is nothing below.
static func ground_normal(bot: Robot, size: Vector3) -> Vector3:
	if not bot.is_inside_tree():
		return Vector3.UP
	var space := bot.get_world_3d().direct_space_state
	var c := bot.global_position
	var mid := _ground_y(space, bot, c, 12.0)
	if is_nan(mid):
		return Vector3.UP
	c.y = mid
	var slope := Vector2.ZERO   # rise per metre along the robot's right and back
	var right := bot.global_basis.x.slide(Vector3.UP).normalized()
	var back := right.cross(Vector3.UP)
	for i in 2:
		var axis := right if i == 0 else back
		var half := maxf(0.4, (size.x if i == 0 else size.z) * 0.45)
		var sides := 0
		for s: float in [-1.0, 1.0]:
			var y := _ground_y(space, bot, c + axis * half * s, 2.0)
			if not is_nan(y) and absf(y - mid) < half:
				slope[i] += (y - mid) / half * s
				sides += 1
		if sides > 1:
			slope[i] /= 2.0
	return (Vector3.UP - right * slope.x - back * slope.y).normalized()


static func _ground_y(space: PhysicsDirectSpaceState3D, bot: Robot, at: Vector3, depth: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.2, at + Vector3.DOWN * depth, 1, bot.exclude_rids)
	var hit := space.intersect_ray(q)
	return NAN if hit.is_empty() else (hit.position as Vector3).y


## The robot's body collider size (what the wreck lies as).
func _body_size() -> Vector3:
	var cs := _body_shape()
	if cs and cs.has_meta("body_size"):
		return (cs.get_meta("body_size") as Vector3) * cs.scale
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
	var ground := Transform3D(Basis(_ground_from.slerp(_ground_to, clampf(_topple_t / TOPPLE_TIME, 0.0, 1.0))))
	return ground * Transform3D(Basis(), _topple_pivot) * fall * Transform3D(Basis(), -_topple_pivot + Vector3(0, -drop, 0)) * _root_rest


func _topple_step(delta: float) -> void:
	if _topple_done or not is_instance_valid(_bot):
		return
	_topple_t += delta
	var u := clampf(_topple_t / TOPPLE_TIME, 0.0, 1.0)
	# Gravity-like: slow start, fast finish, then a small settling bounce.
	var angle := _topple_angle * u * u
	if _topple_t > TOPPLE_TIME:
		if not _impact_done:
			_impact()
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


## The body hits the ground: a dust thump where it lands and a spray of
## sparks off the impact edge (a slumping wreck only kicks up dust).
var _impact_done := false


func _impact() -> void:
	_impact_done = true
	var world := _bot.get_parent() if _bot.is_inside_tree() else null
	if world == null or not _near:
		return
	var size := _body_size()
	var fd := _topple_edge.normalized() if _topple_edge.length_squared() > 0.0001 else Vector3.ZERO
	var reach := 0.3 if _slump else size.y * 0.7
	var lie := _bot.global_transform * Transform3D(Basis(_ground_to))   # feet, on the ground plane
	var hit := lie * (_topple_edge + fd * reach + Vector3(0, 0.05, 0))
	FootfallDust.spawn(_bot, hit, "quad", 1.0)
	if not _slump:
		FootfallDust.spawn(_bot, lie * (_topple_edge * 0.5), "quad", 0.8)
		WorldFx.sparks(world, hit + Vector3(0, 0.1, 0), Vector3.UP, "fire", 0.8)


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
	# The wreck's new origin stays on the ground plane, below the body.
	var n := _ground_to * Vector3.UP
	var off := Vector3(c.x, -(n.x * c.x + n.z * c.z) / maxf(n.y, 0.5), c.z)
	var shift := Transform3D(Basis(), -off)
	var cs := _body_shape()
	if cs:
		cs.transform = shift * Transform3D(Basis(_ground_to)) * _topple_body(_collider_rest)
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


# ===================================================== POLISH: body motion
## How far a foot travels per half gait cycle, and the leg length the hip
## drop uses (read once from the built rig).
func _measure_legs() -> void:
	_reach = 1.2
	if hips.is_empty() or not is_instance_valid(hips[0]["hip"]):
		return
	_leg_len = maxf(0.3, (hips[0]["hip"] as Node3D).position.y)
	match String(hips[0]["kind"]):
		"biped":
			_reach = 2.0 * _leg_len * sin(BIPED_SWING)
		"quad":
			_reach = 2.0 * _leg_len * sin(QUAD_SWING)
		"spider":
			_reach = SPIDER_REACH
	_reach = maxf(_reach, 0.3)


func _leg_type() -> String:
	if not hips.is_empty():
		return String(hips[0]["kind"])
	if not bobbers.is_empty():
		return "hover"
	var lo: Variant = _bot.get("loadout") if _bot else null
	if lo is Dictionary:
		return String(PartDB.get_part(String((lo as Dictionary).get("legs", ""))).get("type", "wheels"))
	return "wheels"


## Gait-driven targets for the upper body (bob, sway, lean), the hip drop
## that keeps a stance foot planted, and idle life (breathing, look-arounds).
func _body_motion(delta: float, stride: float, abs_speed: float) -> void:
	if delta <= 0.0:
		return  # time_scale 0: dividing by delta would poison the springs with NaN
	var b := root.global_transform.basis
	var yaw := atan2(b.z.x, b.z.z)
	var dyaw := wrapf(yaw - _yaw_last, -PI, PI)
	_yaw_last = yaw
	var k := clampf(delta * 6.0, 0.0, 1.0)
	_turn = lerpf(_turn, clampf(dyaw / delta, -8.0, 8.0), k)
	_accel = lerpf(_accel, clampf((_speed - _speed_prev) / delta, -40.0, 40.0), k)
	_speed_prev = _speed
	var moving := clampf(abs_speed / 4.0, 0.0, 1.0)
	var bank := LEAN_TURN * _turn * moving
	var lean := Vector2(-LEAN_ACCEL * _accel, bank)
	var bob := Vector3.ZERO
	var drop := 0.0
	match _leg_type():
		"biped":
			# The hips ride low while the legs are spread, high over a
			# straight stance leg, and shift over whichever foot is down.
			drop = _leg_len * (1.0 - cos(BIPED_SWING * stride * sin(_gait)))
			bob.x = cos(_gait) * BIPED_SWAY * stride
			lean.x -= LEAN_SPEED * _speed
			lean.y -= cos(_gait) * 0.03 * stride
		"quad":
			drop = _leg_len * (1.0 - cos(QUAD_SWING * stride * sin(_gait)))
			lean.x -= LEAN_SPEED * _speed * 0.6
			lean.y -= sin(_gait) * 0.015 * stride
		"spider":
			drop = 0.02 * stride * absf(sin(_gait * 2.0))
			lean.x -= LEAN_SPEED * _speed * 0.4
		"hover":
			bob.y = sin(_t * 2.2) * 0.05   # rides the skirt
			lean = Vector2(-LEAN_ACCEL * _accel * 1.4, bank * 1.3)
		"jets":
			bob.y = sin(_t * 3.1) * 0.03
			lean.x -= LEAN_SPEED * _speed * 0.8
		"treads":
			# Heavy: engine rumble, nose lifts on a surge, body rolls out of turns.
			bob.y = (sin(_t * 23.0) + sin(_t * 31.7)) * 0.004 * moving
			lean = Vector2(LEAN_ACCEL * _accel * 0.8, -bank * 0.4)
		_:
			bob.y = (sin(_t * 19.0) + sin(_t * 27.3)) * 0.0025 * moving
			lean.x *= 0.7
	if _dashing():
		# The whole body throws itself into the dash: pitch over the way it is
		# heading, roll into a sideways burst (springs smooth the on / off).
		var dd := root.global_transform.basis.inverse() * (_bot.get("dash_dir") as Vector3)
		lean = Vector2(DASH_LEAN * dd.z, -DASH_LEAN * 0.8 * dd.x)
		bob.y -= 0.05
	_hip_drop = drop
	if _pv_legs:
		_pv_legs.position = _legs_rest - Vector3(0.0, drop, 0.0)
	bob.y += -drop + sin(_t * BREATH_RATE) * BREATH_AMP * (1.0 - stride)
	_bob_want = bob
	var lean_cap := DASH_LEAN if _dashing() else LEAN_MAX
	_lean_want = Vector2(clampf(lean.x, -lean_cap, lean_cap), clampf(lean.y, -lean_cap, lean_cap))
	# Idle look-around (AI only: the pilot's head is the camera's business).
	if _pilot:
		return
	_scan_timer -= delta
	if _aim_w > 0.3 or stride > 0.5:
		_scan_want = Vector2.ZERO
		_scan_timer = maxf(_scan_timer, 1.0)
	elif _scan_timer <= 0.0:
		_scan_timer = randf_range(SCAN_WAIT.x, SCAN_WAIT.y)
		if _scan_want != Vector2.ZERO and randf() < 0.5:
			_scan_want = Vector2.ZERO
		else:
			_scan_want = Vector2(randf_range(-SCAN_YAW, SCAN_YAW), randf_range(-SCAN_PITCH * 0.4, SCAN_PITCH))
	_scan = _scan.lerp(_scan_want, clampf(delta * SCAN_RATE, 0.0, 1.0))


## Far from the camera: body motion relaxes to rest (springs settle).
func _body_rest() -> void:
	_bob_want = Vector3.ZERO
	_lean_want = Vector2.ZERO
	_scan_want = Vector2.ZERO
	_hip_drop = 0.0
	if _pv_legs:
		_pv_legs.position = _legs_rest


## The pilot's bot is mid-dash (PlayerRobot.is_dashing).
func _dashing() -> bool:
	return _pilot and _bot != null and _bot.has_method("is_dashing") and bool(_bot.call("is_dashing"))


func _motion_scale() -> float:
	if _pilot and _bot.has_method("is_first_person") and bool(_bot.call("is_first_person")):
		return PILOT_FP_SCALE
	return 1.0


## Moves an arm's rest (the `rest_pos` meta WeaponSystem and DashGuard pose
## from) with the body; an arm sitting at rest moves with it, an arm being
## posed by them picks the new rest up on their next write.
func _arm_follow(pv: Node3D, i: int, pivot: Vector3, bob: Vector3, bb: Basis) -> void:
	if pv == null or not is_instance_valid(pv):
		return
	var rest := _arm_rest[i]
	var want := pivot + bob + bb * (rest - pivot)
	var prev: Vector3 = pv.get_meta("rest_pos", rest)
	if pv.position.is_equal_approx(prev):
		pv.position = want
	pv.set_meta("rest_pos", want)


## WeaponSystem calls this when a weapon fires: guns climb and settle (and
## rock the body back a touch), melee arms sweep an arc with a torso twist;
## every third swing is an overhead chop. Visual only.
func weapon_kick(slot: String, depth: float, melee: bool) -> void:
	if _bot == null or _topple_t >= 0.0:
		return
	_part_fired(slot)
	if not _near:
		return
	var i := 0 if slot == "weapon_l" else 1
	var s := _motion_scale()
	var pitch := 0.0
	var pitch_v := 0.0
	var yaw := 0.0
	var yaw_v := 0.0
	if melee:
		_swings += 1
		var sweep := -1.0 if i == 0 else 1.0   # yaw direction that sweeps inward
		var m := clampf(depth / 0.5, 0.6, 1.6)
		if _swings % 3 == 0:
			pitch = 0.45 * m
			pitch_v = -12.0 * m
		else:
			yaw = -sweep * MELEE_ARC * m
			yaw_v = sweep * MELEE_ARC * m * 10.0
			pitch = 0.1
		_twist_v += sweep * MELEE_TWIST * m * s
	else:
		pitch_v = depth * GUN_CLIMB
		yaw_v = randf_range(-1.0, 1.0) * depth * 5.0
		_lean_v.x += depth * GUN_ROCK * s
	if _pilot:
		# The pilot's arms are aimed by PlayerRobot._aim_arms, which eases
		# them back: give them the kick directly.
		var pv: Node3D = _pv_arm_l if i == 0 else _pv_arm_r
		if pv:
			pv.rotation += Vector3(pitch + pitch_v * 0.045, yaw + yaw_v * 0.045, 0.0) * s
		return
	_kick_p[i] += pitch
	_kick_pv[i] += pitch_v
	_kick_y[i] += yaw
	_kick_yv[i] += yaw_v


# ---------------------------------------------------------- GLB part rig
## A weapon fired: its bolt / slide / punch kicks back, jaws snap, the chain
## speeds up. Visual only (PartModels binds these from the models' rig data).
func _part_fired(slot: String) -> void:
	for lst in [strokes, jaws, chains]:
		for e in lst:
			if String(e["slot"]) == slot:
				e["k"] = 1.0


func _part_rig(delta: float) -> void:
	for e in strokes:
		if not is_instance_valid(e["node"]):
			continue
		var k: float = e["k"]
		if k > 0.0 or (e["node"] as Node3D).position != e["rest"]:
			# return_speed is how much of the stroke comes back per 1/8 s
			e["k"] = maxf(0.0, k - delta * float(e["ret"]) * 8.0)
			(e["node"] as Node3D).position = (e["rest"] as Vector3) + (e["axis"] as Vector3) * float(e["travel"]) * float(e["k"])
	for e in jaws:
		if not is_instance_valid(e["node"]):
			continue
		var k: float = e["k"]
		if k > 0.0:
			e["k"] = maxf(0.0, k - delta * float(e["ret"]))
			(e["node"] as Node3D).basis = (e["rest"] as Basis) * Basis(e["axis"], float(e["bend"]) * sin(PI * float(e["k"])))
		elif (e["node"] as Node3D).basis != e["rest"]:
			(e["node"] as Node3D).basis = e["rest"]
	for c in chains:
		if not is_instance_valid(c["node"]):
			continue
		c["k"] = maxf(0.0, float(c["k"]) - delta * float(c["decay"]))
		c["phase"] = fposmod(float(c["phase"]) + delta * (float(c["speed"]) + float(c["boost"]) * float(c["k"])), 1.0)
		var shoes: Array = c["shoes"]
		var n := shoes.size()
		var ph := float(c["phase"]) * n
		var f := int(floor(ph))
		var t := ph - f
		var pos: PackedVector3Array = c["pos"]
		var rot: Array = c["rot"]
		for i in n:
			var a := (i + f) % n
			var b := (a + 1) % n
			var sh := shoes[i] as Node3D
			sh.position = pos[a].lerp(pos[b], t)
			sh.basis = Basis((rot[a] as Quaternion).slerp(rot[b], t))
	if not steers.is_empty():
		var yaw := atan2(root.global_transform.basis.z.x, root.global_transform.basis.z.z)
		var rate := wrapf(yaw - _steer_yaw, -PI, PI) / maxf(delta, 0.0001)
		_steer_yaw = yaw
		_steer_rate = lerpf(_steer_rate, clampf(rate, -3.0, 3.0), clampf(delta * 6.0, 0.0, 1.0))
		for e in steers:
			if not is_instance_valid(e["node"]):
				continue
			var want := clampf(_steer_rate * 0.5, -float(e["limit"]), float(e["limit"])) if bool(e["front"]) else 0.0
			e["angle"] = lerpf(float(e["angle"]), want, clampf(delta * float(e["rate"]), 0.0, 1.0))
			(e["node"] as Node3D).basis = (e["rest"] as Basis) * Basis(e["axis"], float(e["angle"]))
