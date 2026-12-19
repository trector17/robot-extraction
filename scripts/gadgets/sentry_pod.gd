extends StaticBody3D
## Sentry Pod: a small tripod auto-turret. Unfolds, then for `seconds`
## turns toward the nearest hostile robot it can see within `range` and
## fires hitscan rounds (kinetic) credited to its owner. Solid (layer 1), so
## it also works as a bit of cover. Not targetable by the AI (it is not a
## Robot); it simply runs out.

const GROUP := "gadget_sentries"
const Fx := preload("res://scripts/combat/combat_fx.gd")
const DEPLOY_TIME := 0.6

var owner_robot: Robot
var gadget_id: String = "sentry_pod"
var owner_team: String = "player"
var seconds: float = 20.0
var reach: float = 32.0
var damage: float = 7.0
var interval: float = 0.22
var spread_deg: float = 2.5
var turn_rate: float = 9.0
var age: float = 0.0
var target: Robot
var shots: int = 0
var hits: int = 0
var _cool: float = 0.0
var _retarget: float = 0.0
var _head: Node3D
var _muzzle: Node3D
var _lamp_mat: StandardMaterial3D
var _timer_ring: MeshInstance3D


func setup(owner: Robot, id: String) -> void:
	owner_robot = owner
	gadget_id = id
	owner_team = owner.team if owner else "player"
	seconds = GadgetDB.param(id, "seconds", 20.0)
	reach = GadgetDB.param(id, "range", 32.0)
	damage = GadgetDB.param(id, "damage", 7.0)
	interval = GadgetDB.param(id, "interval", 0.22)
	spread_deg = GadgetDB.param(id, "spread_deg", 2.5)
	turn_rate = GadgetDB.param(id, "turn_rate", 9.0)
	name = "SentryPod"


func _ready() -> void:
	add_to_group(GROUP)
	collision_layer = 1
	collision_mask = 0
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.45
	cyl.height = 1.1
	cs.shape = cyl
	cs.position = Vector3(0, 0.55, 0)
	add_child(cs)
	var dark := GadgetFx.solid_mat(Color(0.22, 0.24, 0.26), 0.7)
	var c := GadgetDB.color(gadget_id)
	for i in 3:
		var leg := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.08, 0.08, 0.8)
		leg.mesh = bm
		leg.material_override = dark
		var ang := TAU * i / 3.0
		leg.position = Vector3(cos(ang) * 0.3, 0.25, sin(ang) * 0.3)
		leg.rotation = Vector3(deg_to_rad(-40), -ang + PI / 2.0, 0)
		add_child(leg)
	var post := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.1
	pm.bottom_radius = 0.14
	pm.height = 0.6
	post.mesh = pm
	post.material_override = dark
	post.position = Vector3(0, 0.45, 0)
	add_child(post)
	_head = Node3D.new()
	_head.position = Vector3(0, 0.85, 0)
	add_child(_head)
	var box := MeshInstance3D.new()
	var hb := BoxMesh.new()
	hb.size = Vector3(0.42, 0.3, 0.5)
	box.mesh = hb
	box.material_override = GadgetFx.solid_mat(Color(0.32, 0.36, 0.36), 0.6)
	_head.add_child(box)
	var stripe := MeshInstance3D.new()
	var sb := BoxMesh.new()
	sb.size = Vector3(0.44, 0.06, 0.52)
	stripe.mesh = sb
	stripe.material_override = GadgetFx.glow_mat(c, 3.0)
	stripe.position = Vector3(0, 0.1, 0)
	_head.add_child(stripe)
	var barrel := MeshInstance3D.new()
	var brm := CylinderMesh.new()
	brm.top_radius = 0.045
	brm.bottom_radius = 0.06
	brm.height = 0.55
	barrel.mesh = brm
	barrel.material_override = dark
	barrel.rotation.x = PI / 2.0
	barrel.position = Vector3(0, 0, -0.45)
	_head.add_child(barrel)
	_muzzle = Node3D.new()
	_muzzle.position = Vector3(0, 0, -0.75)
	_head.add_child(_muzzle)
	var lamp := MeshInstance3D.new()
	var lm := SphereMesh.new()
	lm.radius = 0.06
	lm.height = 0.12
	lamp.mesh = lm
	_lamp_mat = GadgetFx.glow_mat(c, 6.0)
	lamp.material_override = _lamp_mat
	lamp.position = Vector3(0, 0.2, 0.12)
	_head.add_child(lamp)
	# Lifetime ring on the ground that shrinks as the pod runs down.
	_timer_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.92
	tm.outer_radius = 1.0
	tm.rings = 40
	tm.ring_segments = 4
	_timer_ring.mesh = tm
	_timer_ring.material_override = GadgetFx.glow_mat(Color(c.r, c.g, c.b, 0.6), 2.5)
	_timer_ring.position = Vector3(0, 0.05, 0)
	_timer_ring.scale = Vector3(0.9, 0.3, 0.9)
	add_child(_timer_ring)
	scale = Vector3.ONE * 0.2
	create_tween().tween_property(self, "scale", Vector3.ONE, DEPLOY_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	GadgetFx.sound(get_tree(), "clank", global_position, -2.0, 0.8)


func _physics_process(delta: float) -> void:
	age += delta
	var left := clampf(1.0 - age / seconds, 0.0, 1.0)
	_timer_ring.scale = Vector3(0.9 * left + 0.1, 0.3, 0.9 * left + 0.1)
	if age >= seconds:
		_shutdown()
		return
	if age < DEPLOY_TIME:
		return
	_retarget -= delta
	if _retarget <= 0.0 or target == null or not is_instance_valid(target) or target.dead:
		_retarget = 0.3
		target = _pick_target()
	_lamp_mat.emission_energy_multiplier = 8.0 if target else 2.0 + 2.0 * sin(age * 4.0)
	if target == null:
		_head.rotate_y(delta * 0.8)
		return
	var aim := target.chest_point()
	var flat := aim - _head.global_position
	flat.y = 0.0
	if flat.length() > 0.1:
		var want := atan2(-flat.x, -flat.z) - global_rotation.y
		_head.rotation.y = lerp_angle(_head.rotation.y, want, clampf(turn_rate * delta, 0.0, 1.0))
		var facing := (-_head.global_transform.basis.z).angle_to(Vector3(flat.x, 0, flat.z).normalized())
		_cool -= delta
		if _cool <= 0.0 and facing < deg_to_rad(12.0):
			_cool = interval
			_fire(aim)


func _pick_target() -> Robot:
	var best: Robot = null
	var best_d := reach
	var space := get_world_3d().direct_space_state
	for n in get_tree().get_nodes_in_group(Robot.GROUP):
		var r := n as Robot
		if r == null or r.dead or r.team == owner_team or r.untouchable:  # Tyler 12/18 #6
			continue
		var d := r.global_position.distance_to(global_position)
		if d >= best_d:
			continue
		if not _clear(space, r.chest_point()):
			continue
		best = r
		best_d = d
	return best


func _clear(space: PhysicsDirectSpaceState3D, to: Vector3) -> bool:
	var from := _head.global_position
	var q := PhysicsRayQueryParameters3D.create(from, to, 1, [get_rid()])
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		return false
	return not GadgetSmoke.blocks(from, to)


func _fire(aim: Vector3) -> void:
	shots += 1
	var from := _muzzle.global_position
	var dir := (aim - from).normalized()
	var s := deg_to_rad(spread_deg)
	dir = dir.rotated(Vector3.UP, randf_range(-s, s))
	var side := dir.cross(Vector3.UP)
	if side.length() > 0.01:
		dir = dir.rotated(side.normalized(), randf_range(-s, s) * 0.6)
	var to := from + dir * reach
	var excl: Array[RID] = [get_rid()]
	var q := PhysicsRayQueryParameters3D.create(from, to, Robot.RAY_MASK, excl)
	q.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var by: Robot = owner_robot if is_instance_valid(owner_robot) else null
	if not hit.is_empty():
		to = hit["position"]
		var col: Object = hit["collider"]
		if col is Area3D and col.has_meta("robot"):
			var r: Robot = col.get_meta("robot")
			if r and not r.dead and r.team != owner_team:
				r.take_hit(String(col.get_meta("slot")), damage, "kinetic", by)
				hits += 1
	Fx.spawn_tracer(get_parent(), from, to, "kinetic", 0.05)
	Fx.muzzle_flash(_muzzle, "kinetic")
	if shots % 2 == 0:
		GadgetFx.sound(get_tree(), "gunshot", from, -8.0, 1.5)


func _shutdown() -> void:
	set_physics_process(false)
	GadgetFx.flash(get_parent(), global_position + Vector3(0, 0.8, 0), GadgetDB.color(gadget_id), 3.0, 4.0, 0.3)
	GadgetFx.emitter(get_parent(), global_position + Vector3(0, 0.8, 0), Color(0.5, 0.5, 0.5, 0.7), Color(0.3, 0.3, 0.3, 0.0), 12, 1.2, 0.6, false)
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3.ONE * 0.1, 0.4).set_ease(Tween.EASE_IN)
	tw.tween_callback(queue_free)
