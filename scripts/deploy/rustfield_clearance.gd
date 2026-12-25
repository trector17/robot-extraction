extends Node
## Keeps big props out of the way of the camera, and only of the camera.
## One that stands between it and the pilot turns see-through; one the camera
## ends up inside is hidden. Never change the camera, a shared material, the
## original world or any physics object.

const RATE := 9.0
const GHOST := 0.7    # see the pilot through it, still see that it is there
const WAYS := [Vector3.UP, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]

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
				"faces": surfaces[mesh].get_faces(), "permanent": group == aprons})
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
	var eye := camera.global_position
	var follow := camera == _pilot.camera and chest.distance_squared_to(eye) < 225.0
	var equipped: bool = get_parent().is_visible_in_tree()
	for item in _items:
		if not equipped and not item.permanent:
			_apply(item, 0.0)
			continue
		var aim := _target(item, item.local * chest, item.local * eye, follow)
		var next := move_toward(float(item.alpha), aim, RATE * delta)
		# Don't leave even a few opaque frames when entering via a camera cut.
		if aim >= 1.0:
			next = 1.0
		_apply(item, next)


## How much of the prop to hide. Being next to one never counts, for the robot
## or for the camera in its head (Tyler 12-24, "when I get close to this object
## it disappears"): both stop at its collider, so there is nothing to clear.
static func _target(item: Dictionary, body: Vector3, eye: Vector3, follow: bool) -> float:
	var box: AABB = item.box
	if box.has_point(eye) and _encloses(item, eye):
		return 1.0
	if follow and box.intersects_segment(eye, body) != null \
			and not (item.surface as TriangleMesh).intersect_segment(eye, body).is_empty():
		return GHOST
	return 0.0


## Inside the model's skin: something on every side, mostly seen from behind.
## A room you can walk into shows its front faces, so it stays.
static func _encloses(item: Dictionary, p: Vector3) -> bool:
	var surface := item.surface as TriangleMesh
	var faces: PackedVector3Array = item.faces
	var reach: float = (item.box as AABB).size.length()
	var behind := 0
	for way: Vector3 in WAYS:
		var hit := surface.intersect_segment(p, p + way * reach)
		if hit.is_empty():
			return false
		var i := int(hit.face_index) * 3
		if (faces[i + 2] - faces[i]).cross(faces[i + 1] - faces[i]).dot(way) > 0.0:
			behind += 1
	return behind >= 3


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
