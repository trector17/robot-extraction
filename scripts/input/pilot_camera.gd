extends Node3D
## The pilot's view. Default is the HEADSET view: the camera sits in the
## robot's optics head, the pilot's own chassis/head/core are culled (render
## layer OWN_BODY_LAYER), and the arms stay visible like a cockpit. V / Y /
## Back toggles to the third-person DRONE FEED with a smooth blend.
##
## Adds camera feel on top of the aim transform: locomotion head bob, recoil,
## melee punch, damage shake (trauma), boost/dash FOV punch, and a power-down
## droop while the robot is shut down. Aim never uses the shaken transform:
## see aim_transform.

const ControlsConfig := preload("res://scripts/input/controls_config.gd")
const OpticZoom := preload("res://scripts/input/optic_zoom.gd")

## Render layer 11. The player's own chassis/core meshes live ONLY on this
## layer; the headset camera's cull_mask leaves it out.
const OWN_BODY_LAYER := 1 << 10
const ALL_LAYERS := 0xFFFFF
const TP_NEAR := 0.05
## Physics layer (20) for slabs only the camera collides with: roofs of single
## storey buildings. Robots and shots ignore them, the view stays inside.
const CAM_BLOCK_LAYER := 1 << 19
const WORLD_MASK := 1 | CAM_BLOCK_LAYER
const CULL_SWITCH_BLEND := 0.2   # past this blend the chassis becomes visible

signal view_changed(first_person: bool)

## Remembered for the whole session (survives yard reloads).
static var drone_view: bool = false

var robot: Robot
var camera: Camera3D
var tp_yaw: Node3D
var tp_pitch: Node3D
var spring: SpringArm3D
var tp_anchor: Node3D

var view_blend: float = 0.0          # 0 = headset, 1 = drone feed
var head_offset := Vector3(0, 1.6, 0) # optics position in robot-local space
var aim_transform := Transform3D()    # un-shaken view used for aiming
## Crosshair clearance (see _fit_crosshair_clearance): the drone feed's
## sideways offset and the headset's lowest pitch, worked out from the
## robot's body box so the screen-centre crosshair never sits on it.
var tp_lateral: float = 0.9
var fp_pitch_floor: float = -1.2
var body_size := Vector3(1.9, 2.4, 1.5)

var zoom: float = 1.0                 # optic magnification (PlayerRobot.zoom)

var _cam: Dictionary = {}
var _loco: Dictionary = {}
var _bob_phase: float = 0.0
var _bob_weight: float = 0.0
var _trauma: float = 0.0
var _recoil := Vector2.ZERO           # x = pitch kick, y = yaw kick
var _punch: float = 0.0
var _fov_kick: float = 0.0
var _dash_hold: float = 0.0          # seconds the dash push is still being driven
var _dash_env: float = 0.0           # 0..1 dash feel envelope (fast up, slower down)
var _dash_dir := Vector3.ZERO        # world direction of the dash that is being felt
var _fov_kick_total: float = 0.0
var _speed_lines: SpeedLines = null
var _droop: float = 0.0
var _time: float = 0.0
var _noise := FastNoiseLite.new()
var _lat_now: float = -1.0            # current third-person sideways offset (shrinks at walls)
var _probe_fp := SphereShape3D.new()  # camera clearance probes (see _clamp_to_world)
var _probe_tp := SphereShape3D.new()


func setup(p_robot: Robot) -> void:
	robot = p_robot
	_cam = ControlsConfig.section("camera")
	top_level = true
	var leg_type := "wheels"
	if robot.parts.has("legs"):
		leg_type = String((robot.parts["legs"]["data"] as Dictionary).get("type", "wheels"))
	_loco = ControlsConfig.locomotion(leg_type)
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.frequency = 1.0
	_noise.seed = randi()
	_compute_head_offset()
	_cull_own_body()
	_fit_crosshair_clearance()

	tp_yaw = Node3D.new()
	tp_yaw.top_level = true
	add_child(tp_yaw)
	tp_pitch = Node3D.new()
	tp_yaw.add_child(tp_pitch)
	spring = SpringArm3D.new()
	spring.spring_length = _c("tp_spring_length", 6.5)
	spring.collision_mask = WORLD_MASK
	var probe := SphereShape3D.new()
	probe.radius = 0.3
	spring.shape = probe
	spring.margin = 0.1
	_probe_fp.radius = _c("fp_wall_clearance", 0.12)
	_probe_tp.radius = _c("tp_wall_clearance", 0.3)
	spring.position = Vector3(tp_lateral, 0, 0)
	tp_pitch.add_child(spring)
	tp_anchor = Node3D.new()
	spring.add_child(tp_anchor)

	camera = Camera3D.new()
	camera.name = "PilotCamera"
	camera.top_level = true
	camera.far = Settings.draw_distance_m()   # C51 graphics option (400 m on Far)
	Settings.draw_distance_changed.connect(_on_draw_distance)
	add_child(camera)
	view_blend = 1.0 if drone_view else 0.0
	_apply_lens(view_blend)


## Field part swap: the body changed, so re-measure head height, own-body
## culling, crosshair clearance and locomotion feel.
func refit() -> void:
	var leg_type := "wheels"
	if robot.parts.has("legs"):
		leg_type = String((robot.parts["legs"]["data"] as Dictionary).get("type", "wheels"))
	_loco = ControlsConfig.locomotion(leg_type)
	_compute_head_offset()
	_cull_own_body.call_deferred()  # new meshes are in the tree next frame
	_fit_crosshair_clearance.call_deferred()


func _c(key: String, fallback: float) -> float:
	return float(_cam.get(key, fallback))


## Optics head position from the chassis data (mirrors robot_builder.gd:
## head sits on the chassis top, slightly forward).
func _compute_head_offset() -> void:
	var csize := Vector3(1.2, 1.0, 1.0)
	if robot.parts.has("chassis"):
		var sz: Variant = (robot.parts["chassis"]["data"] as Dictionary).get("size", null)
		if sz is Array and (sz as Array).size() == 3:
			csize = Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
	# The sensor sits low and back in the head mount so both arms' barrels
	# show in the lower corners of the view, like a cockpit.
	var head_y := robot.chest_height + csize.y * 0.5 + 0.2
	head_offset = Vector3(0, head_y - _c("fp_eye_drop", 0.22), -csize.z * 0.15 + _c("fp_eye_back", 0.45))


## Keeps the crosshair (screen centre) off the player's own robot.
## Drone feed: the camera's right vector is always horizontal, so the centre
## ray keeps the same sideways distance from the robot's centre line at every
## pitch. Shifting the camera sideways by more than the robot's horizontal
## radius (the body box can turn under the camera) guarantees a miss.
## Headset: the only own parts the centre can reach are the locomotion and
## chassis front below the optics, so pitch is floored where the centre ray
## meets the ground just past the robot's front edge.
func _fit_crosshair_clearance() -> void:
	for ch in robot.get_children():
		if ch is CollisionShape3D and (ch as CollisionShape3D).shape is BoxShape3D:
			body_size = ((ch as CollisionShape3D).shape as BoxShape3D).size
			break
	var radius := 0.5 * maxf(body_size.x, body_size.z)
	# Arms and weapons stick out past the body box: use the widest mesh too.
	var inv := robot.global_transform.affine_inverse()
	# Only the body's own meshes: other children of the robot (the gadget belt's
	# trajectory preview is a top-level mesh at the world origin) would make the
	# "radius" hundreds of metres and slide the third-person camera away.
	var body: Node = robot.visual_root if robot.visual_root != null else robot
	for vi in body.find_children("*", "VisualInstance3D", true, false):
		var v := vi as VisualInstance3D
		if v is Light3D or _is_top_level(v, robot):
			continue
		var bb := v.get_aabb()
		for i in 8:
			# Horizontal distance, not just local x: the body can turn under
			# the camera, so a forward barrel can end up pointing sideways.
			var lp := inv * (v.global_transform * bb.get_endpoint(i))
			radius = maxf(radius, Vector2(lp.x, lp.z).length())
	tp_lateral = maxf(_c("tp_shoulder_offset", 0.9), radius + _c("tp_crosshair_clearance", 1.0))
	var reach := 0.5 * body_size.z + _c("fp_crosshair_clearance", 0.6) + head_offset.z
	fp_pitch_floor = -atan2(maxf(0.1, head_offset.y), maxf(0.1, reach))


func _is_top_level(n: Node3D, stop: Node) -> bool:
	var cur: Node = n
	while cur != null and cur != stop:
		if cur is Node3D and (cur as Node3D).top_level:
			return true
		cur = cur.get_parent()
	return false


## Lowest pitch allowed in the current view (the player clamps look to it).
func pitch_floor(config_min: float) -> float:
	return maxf(config_min, fp_pitch_floor) if not drone_view else config_min


## Puts every mesh of the player's own chassis (incl. the optics head) and
## back-mounted core on OWN_BODY_LAYER only. Arms and locomotion stay on
## layer 1, so the headset sees its weapons and feet.
func _cull_own_body() -> void:
	for slot in ["chassis", "head", "core"]:  # "head": fitted head part (robot builder)
		var pv: Node3D = robot.pivots.get(slot)
		if pv:
			_set_layers(pv, OWN_BODY_LAYER)


func _set_layers(n: Node, layers: int) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = layers
	for ch in n.get_children():
		_set_layers(ch, layers)


# ------------------------------------------------------------------ public
func is_first_person() -> bool:
	return not drone_view


func toggle_view() -> void:
	set_drone_view(not drone_view)


func set_drone_view(on: bool) -> void:
	if drone_view == on:
		return
	drone_view = on
	view_changed.emit(not on)


## Kick the view up (ranged) or punch it forward (melee). `amount` is radians.
func add_recoil(amount: float, melee: bool) -> void:
	var fx_scale := _c("shake_scale", 1.0)
	if melee:
		_punch = minf(_punch + _c("melee_punch", 0.16) * fx_scale, _c("melee_punch", 0.16) * 2.0)
		return
	var cap := _c("recoil_max", 0.09)
	_recoil.x = minf(_recoil.x + minf(amount, cap) * fx_scale, cap * 2.0)
	_recoil.y += randf_range(-0.35, 0.35) * minf(amount, cap) * fx_scale


## Adds screen-shake trauma (0..1).
func add_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


## A dash (or shoulder-ram charge) starts: drive the dash feel for `hold`
## seconds along world direction `dir` (zero = straight ahead).
## The feel is the camera's half of the dash: the view lunges (headset) or
## trails behind the bot so it visibly surges ahead (drone feed), banks into
## a sideways burst, the FOV widens as the speed builds (not a one-frame
## zoom), and speed lines streak in from the screen edges.
func dash_kick(dir: Vector3 = Vector3.ZERO, hold: float = 0.25) -> void:
	_dash_hold = maxf(_dash_hold, hold)
	if dir.length_squared() > 0.01:
		_dash_dir = dir.normalized()
	elif robot != null:
		_dash_dir = Basis(Vector3.UP, robot.rotation.y) * Vector3.FORWARD


# ----------------------------------------------------------------- per tick
func update_view(delta: float, yaw: float, pitch: float, h_speed: float, boosting: bool) -> void:
	if robot == null:
		return
	_time += delta
	var want_tp := drone_view or robot.dead
	var tt := maxf(0.01, _c("transition_time", 0.35))
	view_blend = move_toward(view_blend, 1.0 if want_tp else 0.0, delta / tt)
	var s := smoothstep(0.0, 1.0, view_blend)

	# Third-person rig
	# Dash feel envelope: fast attack while the burst is on, slower release.
	_dash_hold = maxf(0.0, _dash_hold - delta)
	var env_target := 1.0 if _dash_hold > 0.0 else 0.0
	_dash_env = move_toward(_dash_env, env_target, delta * (_c("dash_attack", 9.0) if env_target > _dash_env else _c("dash_release", 3.2)))
	var dash_e := smoothstep(0.0, 1.0, _dash_env) * _c("motion_scale", 1.0)  # Settings > Motion blur
	# Drone feed: the camera trails the bot's burst, so it visibly surges ahead and the view catches up.
	var dash_lag := -_dash_dir * (_c("dash_lag", 1.3) * dash_e)
	tp_yaw.global_position = robot.global_position + Vector3(0, robot.chest_height + _c("tp_height", 0.9), 0) + dash_lag
	tp_yaw.rotation = Vector3(0, yaw, 0)
	spring.position.x = _free_lateral(delta, yaw)
	tp_pitch.rotation = Vector3(minf(pitch, ControlsConfig.num("input", "tp_pitch_max", 0.55)), 0, 0)
	var tp_xf := tp_anchor.global_transform

	# Headset mount (body-relative position, look-relative rotation)
	var body_basis := Basis(Vector3.UP, robot.rotation.y)
	var fp_origin := robot.global_position + body_basis * head_offset
	var fp_xf := Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0)), fp_origin)

	aim_transform = fp_xf if s <= 0.0 else (tp_xf if s >= 1.0 else fp_xf.interpolate_with(tp_xf, s))

	# --- feel layers
	# Rotational kicks shrink with the zoom, so they look the same size on screen.
	var fx_scale := _c("shake_scale", 1.0)
	var fp_w := 1.0 - s
	var bob := _bob(delta, h_speed) * fp_w * _c("motion_scale", 1.0)  # Settings > Motion blur
	_droop = move_toward(_droop, 1.0 if (robot.shutdown_timer > 0.0 or robot.dead) else 0.0, delta * _c("droop_rate", 2.2))
	var droop := smoothstep(0.0, 1.0, _droop) * fp_w
	var k := 1.0 - exp(-_c("recoil_return", 11.0) * delta)
	_recoil = _recoil.lerp(Vector2.ZERO, k)
	_punch = lerpf(_punch, 0.0, k)
	_trauma = maxf(0.0, _trauma - _c("shake_decay", 1.6) * delta)
	var shake := _trauma * _trauma * fx_scale * DevHooks.shake_scale()  # dev tools (1.0 in release)
	var f := _c("shake_freq", 22.0)
	var t := _time * f
	var sh_rot := Vector3(_noise.get_noise_2d(t, 0.0), _noise.get_noise_2d(t, 50.0), _noise.get_noise_2d(t, 100.0)) * _c("shake_max_angle", 0.05) * shake
	var sh_pos := Vector3(_noise.get_noise_2d(t, 150.0), _noise.get_noise_2d(t, 200.0), 0.0) * _c("shake_max_offset", 0.14) * shake

	# Dash: headset lunges along the burst, banks into it; drone feed banks gently.
	var d_fwd := 0.0
	var d_side := 0.0
	if dash_e > 0.001:
		var vb := aim_transform.basis
		var flat_fwd := Vector3(-vb.z.x, 0.0, -vb.z.z).normalized()
		var flat_right := Vector3(vb.x.x, 0.0, vb.x.z).normalized()
		d_fwd = _dash_dir.dot(flat_fwd)
		d_side = _dash_dir.dot(flat_right)
	var dash_roll := -d_side * _c("dash_roll", 0.075) * dash_e * lerpf(1.0, 0.5, s)
	var dash_dip := -absf(d_fwd) * _c("dash_dip", 0.025) * dash_e
	var view := aim_transform
	var local_rot := Basis.from_euler(Vector3(
		(_recoil.x + sh_rot.x) / zoom + droop * _c("droop_pitch", -0.42) + dash_dip,
		(_recoil.y + sh_rot.y) / zoom,
		bob.y + droop * _c("droop_roll", 0.12) + sh_rot.z + dash_roll))
	view.basis = view.basis * local_rot
	var offset := Vector3(sh_pos.x + d_side * _c("dash_lunge", 0.3) * 0.6 * dash_e * fp_w, sh_pos.y + bob.x - droop * _c("droop_drop", 0.18), -_punch - d_fwd * _c("dash_lunge", 0.3) * dash_e * fp_w)
	view.origin += view.basis * offset
	view.origin = _clamp_to_world(view.origin, s)
	camera.global_transform = view

	# FOV punch
	var kick_target := _c("boost_fov", 8.0) if boosting else 0.0
	_fov_kick = lerpf(_fov_kick, kick_target, clampf(_c("fov_lerp", 7.0) * delta, 0.0, 1.0))
	# The FOV swells with the burst; weaker in the drone feed, where the lag and lines carry it.
	_fov_kick_total = _fov_kick + _c("dash_fov", 9.0) * dash_e * lerpf(1.0, 0.45, s)
	_apply_lens(s)
	_tick_speed_lines(dash_e)


## Screen-edge speed lines, built the first time a dash needs them.
func _tick_speed_lines(e: float) -> void:
	if _speed_lines == null:
		if e <= 0.01:
			return
		_speed_lines = SpeedLines.new()
		add_child(_speed_lines)
	_speed_lines.set_intensity(e * _c("dash_lines", 1.0) / maxf(zoom, 1.0))


## The drone feed sits tp_lateral to the side of the robot so the crosshair
## clears its body. Pressed against a wall that offset lands on the far side
## of it (you saw into the building), so shorten it to the free room beside
## the robot. It shrinks at once but grows back smoothly.
func _free_lateral(delta: float, yaw: float) -> float:
	var want := tp_lateral
	var origin := tp_yaw.global_position
	var side := Basis(Vector3.UP, yaw).x * signf(tp_lateral)
	var margin := _probe_tp.radius + 0.1
	var hit := _ray(origin, origin + side * (tp_lateral + margin))
	if not hit.is_empty():
		want = clampf(origin.distance_to(hit["position"]) - margin, 0.0, tp_lateral)
	if _lat_now < 0.0:
		_lat_now = want
	elif want < _lat_now:
		_lat_now = want
	else:
		_lat_now = move_toward(_lat_now, want, delta * _c("tp_lateral_recover", 5.0))
	return _lat_now * signf(tp_lateral)


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var space := robot.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK)
	q.exclude = [robot.get_rid()]
	return space.intersect_ray(q)


## Last word on the camera position: sweep a small ball from the middle of
## the robot's body (always free: it is the robot's own box) to where the
## camera wants to be, and stop it short of any wall, floor or ceiling. Keeps
## the near plane out of geometry whatever the robot's size, the view, a
## turn or a dash.
func _clamp_to_world(want: Vector3, blend: float) -> Vector3:
	var from := robot.global_position + Vector3(0, maxf(body_size.y * 0.5, 0.5), 0)
	var motion := want - from
	if motion.length_squared() < 0.0001:
		return want
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _probe_tp if blend > 0.5 else _probe_fp
	q.transform = Transform3D(Basis(), from)
	q.motion = motion
	q.collision_mask = WORLD_MASK
	q.exclude = [robot.get_rid()]
	var r := robot.get_world_3d().direct_space_state.cast_motion(q)
	if r.is_empty() or float(r[0]) >= 1.0:
		return want
	return from + motion * float(r[0])


func set_zoom(z: float) -> void:
	zoom = maxf(1.0, z)
	_apply_lens(smoothstep(0.0, 1.0, view_blend))


func _apply_lens(s: float) -> void:
	if camera == null:
		return
	# Speed FOV rush follows Settings > Motion blur, not the shake options; kicks shrink with the optic zoom.
	camera.fov = OpticZoom.zoomed_fov(lerpf(_c("fp_fov", 80.0), _c("tp_fov", 72.0), s), zoom) + _fov_kick_total * _c("motion_scale", 1.0) / zoom
	camera.near = lerpf(_c("fp_near", 0.04), TP_NEAR, s)
	camera.cull_mask = (ALL_LAYERS & ~OWN_BODY_LAYER) if s < CULL_SWITCH_BLEND else ALL_LAYERS


## Returns Vector3(vertical offset, roll, unused) for the locomotion bob.
func _bob(delta: float, h_speed: float) -> Vector3:
	var on_floor := robot.is_on_floor()
	var target_w := clampf(h_speed / 4.0, 0.0, 1.0) if on_floor else 0.0
	_bob_weight = move_toward(_bob_weight, target_w, delta * 4.0)
	_bob_phase = fmod(_bob_phase + h_speed * delta * float(_loco.get("bob_freq", 0.6)), TAU * 64.0)
	var amp := float(_loco.get("bob_amp", 0.015)) * _bob_weight
	var roll := float(_loco.get("bob_roll", 0.004)) * _bob_weight * sin(_bob_phase)
	var y := 0.0
	if String(_loco.get("bob_style", "smooth")) == "stomp":
		# Sharp cusp at each foot strike, rounded at the top of the stride.
		y = amp * (absf(sin(_bob_phase)) - 0.5) * 2.0
	else:
		y = amp * sin(_bob_phase * 2.0)
	return Vector3(y, roll, 0.0)


func _on_draw_distance(meters: float) -> void:
	if is_instance_valid(camera):
		camera.far = meters
