extends Node
## The art cannot stop a robot, a spring arm or a shot.
## If it would hide the pilot, fade only that placement. Never change the
## camera, a shared material, the original world or any physics object.

const RATE := 9.0
const AIR := 0.39
var _pilot: PlayerRobot
var _items := []


func watch(root: Node3D, pilot: PlayerRobot, aprons: Node3D = null) -> void:
	name = "PilotClearance"
	_pilot = pilot
	var surfaces := {}
	var groups := root.get_children()
	if aprons:
		groups.append(aprons)
	for group in groups:
		if group != aprons and not group.has_meta("service_lane"):
			continue
		for child in group.get_children():
			var stem := String(child.get_meta("review_asset", ""))
			var fittings := child.name == "SiteWorks" or group == aprons
			if stem == "dock_weeds" or (stem.is_empty() and not fittings):
				continue
			var levels := [child] if fittings else child.get_children()
			var source := levels[0] as MeshInstance3D
			if not source:
				continue
			var mesh := source.mesh
			if not surfaces.has(mesh):
				surfaces[mesh] = mesh.generate_triangle_mesh()
			_items.append({"levels": levels, "local": source.global_transform.affine_inverse(),
				"box": mesh.get_aabb(), "surface": surfaces[mesh], "alpha": 0.0,
				"open": fittings or stem == "foundry_annex", "permanent": group == aprons})
	root.add_child(self)


func _process(delta: float) -> void:
	if not is_instance_valid(_pilot) or not _pilot.is_inside_tree():
		_restore()
		return
	var camera := get_viewport().get_camera_3d()
	if not camera:
		_restore()
		return
	var body: Vector3 = _pilot.pilot_cam.body_size
	var chest := _pilot.global_position + Vector3.UP * body.y * 0.5
	var radius := maxf(body.x, body.z) * 0.5
	var eye := camera.global_position
	var follow := camera == _pilot.camera and chest.distance_squared_to(eye) < 225.0
	var equipped: bool = get_parent().is_visible_in_tree()
	for item in _items:
		if not equipped and not item.permanent:
			_apply(item, 0.0)
			continue
		var aim := _target(item, item.local * chest, item.local * eye, radius, follow)
		var next := move_toward(float(item.alpha), aim, RATE * delta)
		# Don't leave even a few opaque frames when entering via a camera cut.
		if aim >= 1.0 and item.box.has_point(item.local * eye):
			next = 1.0
		_apply(item, next)


static func _target(item: Dictionary, body: Vector3, eye: Vector3, radius: float, follow: bool) -> float:
	var box: AABB = item.box
	var near_eye := box.grow(AIR).has_point(eye)
	var near_body := box.grow(radius + AIR).has_point(body)
	var surface := item.surface as TriangleMesh
	if follow and box.intersects_segment(eye, body) != null and not surface.intersect_segment(eye, body).is_empty():
		return 1.0
	if not near_eye and not near_body:
		return 0.0
	# A solid machine can enclose the camera entirely. Open shapes instead
	# probe their real triangles, so simply walking through a door or over
	# painted concrete never hides the room or the floor markings.
	var distance := INF
	if near_body:
		distance = _gap(item, body, radius)
	if near_eye:
		distance = minf(distance, _gap(item, eye, 0.08))
	return 1.0 - smoothstep(0.0, AIR, distance)


static func _gap(item: Dictionary, p: Vector3, radius: float) -> float:
	var box: AABB = item.box
	if not item.open:
		return p.distance_to(p.clamp(box.position, box.end)) - radius
	var surface := item.surface as TriangleMesh
	var distance := INF
	for axis in [Vector3.RIGHT, Vector3.BACK, Vector3.UP]:
		if radius > 0.1 and axis == Vector3.UP:
			continue # avoid the pump house's raised access floor
		var offset: Vector3 = axis * (radius + AIR)
		for direction in [offset, -offset]:
			var hit := surface.intersect_segment(p, p + direction)
			if not hit.is_empty():
				distance = minf(distance, p.distance_to(hit.position) - radius)
	return distance


func _restore() -> void:
	for item in _items:
		_apply(item, 0.0)


static func _apply(item: Dictionary, amount: float) -> void:
	if item.alpha == amount:
		return
	item.alpha = amount
	for mesh in item.levels:
		mesh.transparency = amount
		mesh.visible = amount < 1.0
