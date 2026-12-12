class_name GadgetThrowable
extends Node3D
## A thrown gadget in flight: simple ballistic arc with swept-ray collision
## against the world and robot bodies. On the first hit it lands (nudged out
## along the surface normal) and hands over to GadgetEffects.detonate().

const MAX_LIFE := 4.0

signal landed(pos: Vector3)

var gadget_id: String = ""
var thrower: Robot
var velocity := Vector3.ZERO
var gravity: float = 16.0
var life: float = 0.0
var done: bool = false
var _exclude: Array[RID] = []
var _mesh: MeshInstance3D
var _light: OmniLight3D


static func launch(parent: Node, id: String, p_thrower: Robot, from: Vector3, vel: Vector3, g: float) -> GadgetThrowable:
	var t := GadgetThrowable.new()
	t.gadget_id = id
	t.thrower = p_thrower
	t.velocity = vel
	t.gravity = g
	t.name = "Thrown_" + id
	if p_thrower:
		t._exclude = p_thrower.exclude_rids.duplicate()
	parent.add_child(t)
	t.global_position = from
	return t


## Positions along the arc (for the trajectory preview and tests). Stops at
## the first collision; the last point is the landing spot.
static func predict(space: PhysicsDirectSpaceState3D, from: Vector3, vel: Vector3, g: float, exclude: Array[RID], step: float = 0.05, max_t: float = 3.0) -> Array:
	var pts: Array = [from]
	var p := from
	var v := vel
	var t := 0.0
	while t < max_t:
		v.y -= g * step
		var nxt := p + v * step
		if space:
			var q := PhysicsRayQueryParameters3D.create(p, nxt, 1 | 2, exclude)
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				pts.append(hit["position"])
				return pts
		pts.append(nxt)
		p = nxt
		t += step
	return pts


func _ready() -> void:
	var c := GadgetDB.color(gadget_id)
	_mesh = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.13
	cm.bottom_radius = 0.13
	cm.height = 0.3
	cm.radial_segments = 10
	_mesh.mesh = cm
	_mesh.material_override = GadgetFx.solid_mat(Color(0.18, 0.19, 0.21))
	add_child(_mesh)
	var band := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.14
	bm.bottom_radius = 0.14
	bm.height = 0.08
	bm.radial_segments = 10
	band.mesh = bm
	band.material_override = GadgetFx.glow_mat(c, 4.0)
	_mesh.add_child(band)
	_light = OmniLight3D.new()
	_light.light_color = c
	_light.light_energy = 1.5
	_light.omni_range = 3.0
	add_child(_light)
	var trail := CPUParticles3D.new()
	trail.amount = 24
	trail.lifetime = 0.35
	trail.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(0.18, 0.18)
	trail.mesh = q
	trail.material_override = GadgetFx.particle_mat(true)
	trail.color_ramp = GadgetFx.ramp(Color(c.r, c.g, c.b, 0.8), Color(c.r, c.g, c.b, 0.0))
	trail.gravity = Vector3.ZERO
	trail.initial_velocity_min = 0.0
	trail.initial_velocity_max = 0.2
	add_child(trail)
	trail.emitting = true


func _physics_process(delta: float) -> void:
	if done:
		return
	life += delta
	velocity.y -= gravity * delta
	var from := global_position
	var to := from + velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 2, _exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() or life >= MAX_LIFE:
		var pos: Vector3 = hit["position"] if not hit.is_empty() else from
		var normal: Vector3 = hit["normal"] if not hit.is_empty() else Vector3.UP
		_land(pos + normal * 0.15)
		return
	global_position = to
	_mesh.rotate_x(delta * 14.0)
	_light.light_energy = 1.0 + 0.8 * sin(life * 30.0)


func _land(pos: Vector3) -> void:
	done = true
	global_position = pos
	landed.emit(pos)
	var parent := get_parent()
	var th: Robot = thrower if is_instance_valid(thrower) else null
	GadgetEffects.detonate(gadget_id, parent, _ground(pos), th)
	queue_free()


## Drops a point onto the floor below it (so clouds and rings sit on the ground).
func _ground(pos: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 0.3, 0), pos + Vector3(0, -6, 0), 1, _exclude)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit["position"] if not hit.is_empty() else pos
