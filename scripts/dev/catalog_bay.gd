extends "res://scripts/garage/bay_view.gd"
## The same lit bay and model bindings as the garage. Fit the camera to a
## machine of any size or an animated detail on the center of the lift.

var spinning := false
var _home_yaw := 0.0
var _home_pitch := -0.2
var _corners := PackedVector3Array()
var _center := Vector3(0, 1.36, 0)
var _pan := Vector2.ZERO
var _panning := false
var _zoom := 1.0
var _fit := 4.78
var _detail: RobotAnim


func _ready() -> void:
	super()
	camera.fov = 43.0
	resized.connect(_fit_distance)
	mouse_default_cursor_shape = Control.CURSOR_DRAG


func present(loadout: Dictionary, slot: String, single_id: String = "") -> void:
	_detail = null
	var solo := not single_id.is_empty()
	if solo:
		_show_part(single_id)
	else:
		rebuild(loadout)
	# Right arm on the positive X hardpoint, left on negative X. Look
	# towards the exposed side when choosing an arm, behind for cores.
	_home_yaw = PI + 0.58
	_home_pitch = -0.2
	match slot:
		"weapon_l", "weapon_r", "weapon":
			_home_yaw = PI + (-0.85 if slot == "weapon_l" else 0.85)
			if solo:
				_home_yaw = PI + 1.1
				_home_pitch = -0.3
		"core":
			_home_yaw = 0.49
		"head":
			_home_yaw = PI + 0.45
		"legs":
			_home_pitch = -0.13
		"chip":
			if solo:
				_home_yaw = 0.32
				_home_pitch = -0.33
	_collect_bounds()
	reset_view()


func _show_part(id: String) -> void:
	for child in robot_holder.get_children():
		robot_holder.remove_child(child)
		child.queue_free()
	_info.clear()
	var rig := Node3D.new()
	robot_holder.add_child(rig)
	var pivot := Node3D.new()
	pivot.name = "Detail"
	rig.add_child(pivot)
	var anim := RobotAnim.new()
	anim.name = "Anim"
	_detail = anim
	rig.add_child(anim)
	RobotModels.attach(pivot, id, "player", anim)
	if PartDB.get_part(id).slot == "chip":
		pivot.rotation.x = 1.02
	var bounds := AABB()
	var first := true
	for node in pivot.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var box := RobotBuilder._rel_xform(rig, mesh) * mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	var factor := minf(3.25 / maxf(0.01, bounds.size[bounds.size.max_axis_index()]), 2.4 / maxf(0.01, bounds.size.y))
	rig.scale = Vector3.ONE * factor
	pivot.position = -bounds.get_center()
	rig.position.y = maxf(1.15, 0.22 + bounds.size.y * factor * 0.5)
	anim.bind(rig)


func has_action() -> bool:
	if not _detail:
		return false
	return not _detail.jaws.is_empty() or not _detail.chains.is_empty() or not _detail.bolts.is_empty() or \
			_detail.spinners.any(func(spinner: Dictionary) -> bool: return spinner.has("slot"))


func cycle_action() -> void:
	if has_action():
		_detail._cycle_weapon("Detail", Vector3.ZERO, Vector3.ZERO)


func toggle_spin() -> void:
	spinning = not spinning
	_idle = IDLE_SPIN_DELAY if spinning else 0.0
	_fit_distance()


func _collect_bounds() -> void:
	_corners.clear()
	var bottom := INF
	var top := -INF
	for node in robot_holder.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var xf := RobotBuilder._rel_xform(turntable, mesh)
		var box := mesh.get_aabb()
		for i in 8:
			var point := xf * box.get_endpoint(i)
			bottom = minf(bottom, point.y)
			top = maxf(top, point.y)
			_corners.append(point)
	if not _corners.is_empty():
		_center.y = lerpf(bottom, top, 0.465)


func reset_view() -> void:
	_pan = Vector2.ZERO
	_yaw = _home_yaw
	_pitch = _home_pitch
	_zoom = 1.0
	_idle = 0.0
	_fit_distance()
	_dist = _dist_target
	_update_camera()


func _fit_distance() -> void:
	if _corners.is_empty() or size.y < 1 or size.x < 1:
		return
	# Fit the projected bounds in both dimensions, including the extra
	# perspective size of parts on the near side. No mesh readbacks.
	var aspect := size.x / size.y
	var plane := tan(deg_to_rad(camera.fov * 0.5)) * 0.9
	var view := Basis(Vector3.RIGHT, -_pitch) * Basis(Vector3.UP, _yaw)
	var c := cos(_pitch)
	var s := sin(_pitch)
	var edge := Vector2(c, 1.0 / (aspect * plane)).length()
	_fit = 1.0
	for corner in _corners:
		var p := corner - _center
		if spinning:
			# Each point traces a horizontal circle. Bound its horizontal
			# projection and its nearest/farthest heights for a full turn.
			# This holds the camera steady even on long weapons.
			var r := Vector2(p.x, p.z).length()
			_fit = maxf(_fit, -s * p.y + edge * r)
			_fit = maxf(_fit, -s * p.y + c * r + absf(c * p.y + s * r) / plane)
			_fit = maxf(_fit, -s * p.y - c * r + absf(c * p.y - s * r) / plane)
		else:
			var local := view * p
			_fit = maxf(_fit, local.z + maxf(absf(local.x) / aspect, absf(local.y)) / plane)
	_dist_target = _fit * _zoom


func _update_camera() -> void:
	if not camera:
		return
	turntable.rotation.y = _yaw
	var aim := _center + Vector3(_pan.x, _pan.y, 0).rotated(Vector3.RIGHT, _pitch)
	camera.look_at_from_position(aim + Vector3(0, 0, _dist).rotated(Vector3.RIGHT, _pitch), aim)


func _process(delta: float) -> void:
	if not spinning or _panning:
		_idle = 0.0
	super(delta)


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb:
		match mb.button_index:
			MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				_panning = mb.pressed
			MOUSE_BUTTON_LEFT:
				_dragging = mb.pressed
				if mb.double_click:
					reset_view()
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					var step := 0.87 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.87
					_zoom = clampf(_zoom * step, 0.24, 2.1)
					_dist_target = _fit * _zoom
		_idle = 0.0
		accept_event()
	var mm := event as InputEventMouseMotion
	if mm and (_dragging or _panning):
		if _panning:
			var scale_px := 2.0 * _dist * tan(deg_to_rad(camera.fov * 0.5)) / maxf(size.y, 1.0)
			_pan = (_pan + Vector2(-mm.relative.x, mm.relative.y) * scale_px).limit_length(_fit * 0.43)
		else:
			_yaw += mm.relative.x * scale.x * 0.01
			_pitch = clampf(_pitch - mm.relative.y * scale.y * 0.005, -1.35, 0.15)
			if is_equal_approx(_zoom, 1.0):
				_fit_distance()
		_idle = 0.0
		accept_event()
