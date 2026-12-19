extends Node3D
## Clamp Mine: placed on the ground, arms after arm_time, then blows the
## moment a hostile robot comes within trigger_radius. Blinks slowly while
## arming and fast once armed. Uses GadgetEffects.blast for the damage.

const GROUP := "gadget_mines"

var owner_robot: Robot
var gadget_id: String = "clamp_mine"
var owner_team: String = "player"
var arm_left: float = 1.2
var trigger_radius: float = 2.8
var armed: bool = false
var exploded: bool = false
var _t: float = 0.0
var _light: OmniLight3D
var _lamp_mat: StandardMaterial3D
var _scan: float = 0.0


func setup(owner: Robot, id: String) -> void:
	owner_robot = owner
	gadget_id = id
	owner_team = owner.team if owner else "player"
	arm_left = GadgetDB.param(id, "arm_time", 1.2)
	trigger_radius = GadgetDB.param(id, "trigger_radius", 2.8)
	name = "ClampMine"


func _ready() -> void:
	add_to_group(GROUP)
	# Cap the number of live mines per owner and per mine type (an Oblivion
	# Mine has its own, smaller cap): the oldest one is disarmed.
	var mine: Array = get_tree().get_nodes_in_group(GROUP).filter(func(m: Node) -> bool:
		return m != self and not m.get("exploded") and String(m.get("gadget_id")) == gadget_id and m.get("owner_robot") == owner_robot)
	var cap := int(GadgetDB.param(gadget_id, "max_active", 4))
	while mine.size() >= cap:
		(mine.pop_front() as Node).queue_free()
	var body := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.32
	cm.bottom_radius = 0.42
	cm.height = 0.14
	cm.radial_segments = 16
	body.mesh = cm
	body.material_override = GadgetFx.solid_mat(Color(0.2, 0.21, 0.19), 0.6)
	body.position = Vector3(0, 0.07, 0)
	add_child(body)
	for i in 4:
		var claw := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.1, 0.06, 0.34)
		claw.mesh = bm
		claw.material_override = GadgetFx.solid_mat(Color(0.55, 0.5, 0.2), 0.7)
		var ang := TAU * i / 4.0 + PI / 4.0
		claw.position = Vector3(cos(ang) * 0.45, 0.04, sin(ang) * 0.45)
		claw.rotation.y = -ang + PI / 2.0
		add_child(claw)
	var lamp := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.08
	sm.height = 0.16
	lamp.mesh = sm
	_lamp_mat = GadgetFx.glow_mat(Color(1.0, 0.25, 0.15), 6.0)
	lamp.material_override = _lamp_mat
	lamp.position = Vector3(0, 0.17, 0)
	add_child(lamp)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.2, 0.1)
	_light.light_energy = 0.0
	_light.omni_range = 2.5
	_light.position = Vector3(0, 0.3, 0)
	add_child(_light)
	GadgetFx.sound(get_tree(), "clank", global_position, -6.0, 1.4)


func _physics_process(delta: float) -> void:
	if exploded:
		return
	_t += delta
	if not armed:
		arm_left -= delta
		if arm_left <= 0.0:
			armed = true
			GadgetFx.ring(get_parent(), global_position, Color(1.0, 0.3, 0.2, 0.7), trigger_radius, 0.5, 0.06)
			GadgetFx.sound(get_tree(), "tick", global_position, -2.0, 0.8)
	var period := 0.35 if armed else 0.9
	var on := fmod(_t, period) < period * 0.35
	_light.light_energy = 2.2 if on else 0.0
	_lamp_mat.emission_energy_multiplier = 8.0 if on else 0.6
	if not armed:
		return
	_scan -= delta
	if _scan > 0.0:
		return
	_scan = 0.05
	for n in get_tree().get_nodes_in_group(Robot.GROUP):
		var r := n as Robot
		if r == null or r.dead or r.team == owner_team or r.untouchable:  # Tyler 12/18 #6
			continue
		if r.global_position.distance_to(global_position) <= trigger_radius:
			trigger()
			return


func trigger() -> void:
	if exploded:
		return
	exploded = true
	var by: Robot = owner_robot if is_instance_valid(owner_robot) else null
	if has_meta("stun_mine"):  # enemy drones (EnemyDrone): an Arc Snare charge in a clamp shell
		GadgetEffects.arc_blast(get_parent(), global_position, by, GadgetDB.param("arc_snare", "radius", 6.0) * 0.8,
			GadgetDB.param("arc_snare", "stun", 2.6) * 0.75, GadgetDB.param("arc_snare", "damage", 6.0))
	else:
		GadgetEffects.blast(get_parent(), global_position, by, gadget_id)
	queue_free()
