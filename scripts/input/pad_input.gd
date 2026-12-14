extends RefCounted
## Gamepad helpers for the pilot: which device was used last, right-stick
## look (radial deadzone + response curve + sustained-turn acceleration),
## light aim assist (look friction near enemy hitboxes, never snaps), and
## rumble.

const ControlsConfig := preload("res://scripts/input/controls_config.gd")
const STICK_DEVICE_THRESHOLD := 0.35

## True when the last meaningful input came from a gamepad. Session-wide.
static var using_gamepad: bool = false
static var last_device: int = 0

var _accel_time: float = 0.0


## Feed every input event here to track the active device.
static func note_event(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		using_gamepad = true
		last_device = event.device
	elif event is InputEventJoypadMotion:
		if absf((event as InputEventJoypadMotion).axis_value) > STICK_DEVICE_THRESHOLD:
			using_gamepad = true
			last_device = event.device
	elif event is InputEventMouseMotion:
		if (event as InputEventMouseMotion).relative.length() > 2.0:
			using_gamepad = false
	elif event is InputEventKey or event is InputEventMouseButton:
		using_gamepad = false


## Returns the look delta in radians for this tick: x = yaw, y = pitch
## (positive = look right / look down). `friction` scales speed (aim assist).
func look_delta(delta: float, friction: float = 1.0) -> Vector2:
	var raw := Input.get_vector("look_left", "look_right", "look_up", "look_down", 0.0)
	return shape_stick(raw, delta) * friction


## Deadzone + curve + acceleration on a raw stick vector, in radians per tick.
func shape_stick(raw: Vector2, delta: float) -> Vector2:
	var dz := ControlsConfig.num("input", "stick_deadzone", 0.16)
	var mag := raw.length()
	if mag <= dz:
		_accel_time = 0.0
		return Vector2.ZERO
	var norm := clampf((mag - dz) / (1.0 - dz), 0.0, 1.0)
	var curved := pow(norm, ControlsConfig.num("input", "stick_curve_exponent", 2.0))
	if norm >= ControlsConfig.num("input", "stick_accel_threshold", 0.92):
		_accel_time += delta
	else:
		_accel_time = maxf(0.0, _accel_time - delta * 3.0)
	var ramp := clampf(_accel_time / maxf(0.01, ControlsConfig.num("input", "stick_accel_time", 0.45)), 0.0, 1.0)
	var accel := lerpf(1.0, ControlsConfig.num("input", "stick_accel_mult", 1.7), ramp)
	var dir := raw / mag
	var sens := ControlsConfig.num("input", "stick_sens", 3.2)
	var out := dir * curved * sens * accel * delta
	out.y *= ControlsConfig.num("input", "stick_sens_y_mult", 0.75)
	return out


## Extra group of aim-friction targets that are not real "enemies" (C71
## firing range dummies).
const AIM_GROUP := "aim_targets"


## Look-speed multiplier (min_friction..1) when the crosshair is close to an
## enemy part hitbox. 1.0 means no assist. Gamepad only; never moves aim.
static func aim_friction(view: Transform3D, self_robot: Node) -> float:
	if not using_gamepad or not ControlsConfig.flag("aim_assist", "enabled", true):
		return 1.0
	var cone := deg_to_rad(ControlsConfig.num("aim_assist", "cone_deg", 4.5))
	var max_range := ControlsConfig.num("aim_assist", "max_range", 70.0)
	var min_f := ControlsConfig.num("aim_assist", "min_friction", 0.55)
	var fwd := -view.basis.z
	var best := cone
	var tree := self_robot.get_tree()
	if tree == null:
		return 1.0
	for e in tree.get_nodes_in_group("enemies") + tree.get_nodes_in_group(AIM_GROUP):
		var r := e as Robot
		if r == null or r == self_robot or r.dead:
			continue
		if r.global_position.distance_to(view.origin) > max_range:
			continue
		for area in r.hitboxes:
			if area.get_child_count() == 0:
				continue
			var p := (area.get_child(0) as Node3D).global_position
			var to := p - view.origin
			if to.length() < 0.5:
				continue
			var ang := fwd.angle_to(to)
			if ang < best:
				best = ang
	if best >= cone:
		return 1.0
	return lerpf(min_f, 1.0, best / cone)


## Rumble on the last-used pad. Safe with no pad / headless.
static func rumble(weak: float, strong: float, duration: float) -> void:
	if not using_gamepad or Input.get_connected_joypads().is_empty():
		return
	var scale := ControlsConfig.num("rumble", "scale", 1.0)   # Settings > Gamepad vibration
	if scale <= 0.0:
		return
	Input.start_joy_vibration(last_device, clampf(weak * scale, 0.0, 1.0), clampf(strong * scale, 0.0, 1.0), duration)
