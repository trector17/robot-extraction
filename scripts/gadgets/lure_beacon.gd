extends Node3D
## Lure Beacon: lands, then pings fake contact noise every ping_every
## seconds for `seconds`. Each ping sends unaware rogue bots within
## `radius` to investigate the beacon (EnemyRobot.investigate, the same
## path DeployWorld.on_loot_noise uses). Visible sonar rings + pulsing lamp.

const GROUP := "gadget_lures"

var owner_robot: Robot
var gadget_id: String = "lure_beacon"
var radius: float = 55.0
var seconds: float = 12.0
var ping_every: float = 3.0
var investigate_seconds: float = 12.0
var age: float = 0.0
var pings: int = 0
var drawn: int = 0   # bots sent to investigate (total over all pings)
var _next: float = 0.3
var _light: OmniLight3D
var _lamp_mat: StandardMaterial3D


func setup(owner: Robot, id: String) -> void:
	owner_robot = owner
	gadget_id = id
	radius = GadgetDB.param(id, "radius", 55.0)
	seconds = GadgetDB.param(id, "seconds", 12.0)
	ping_every = GadgetDB.param(id, "ping_every", 3.0)
	investigate_seconds = GadgetDB.param(id, "investigate_seconds", 12.0)
	name = "LureBeacon"


func _ready() -> void:
	add_to_group(GROUP)
	var c := GadgetDB.color(gadget_id)
	var base := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.12
	cm.bottom_radius = 0.25
	cm.height = 0.25
	base.mesh = cm
	base.material_override = GadgetFx.solid_mat(Color(0.25, 0.24, 0.22))
	base.position = Vector3(0, 0.12, 0)
	add_child(base)
	var mast := MeshInstance3D.new()
	var mm := CylinderMesh.new()
	mm.top_radius = 0.025
	mm.bottom_radius = 0.035
	mm.height = 0.9
	mast.mesh = mm
	mast.material_override = GadgetFx.solid_mat(Color(0.4, 0.4, 0.4), 0.8)
	mast.position = Vector3(0, 0.65, 0)
	add_child(mast)
	var lamp := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.1
	sm.height = 0.2
	lamp.mesh = sm
	_lamp_mat = GadgetFx.glow_mat(c, 6.0)
	lamp.material_override = _lamp_mat
	lamp.position = Vector3(0, 1.15, 0)
	add_child(lamp)
	_light = OmniLight3D.new()
	_light.light_color = c
	_light.light_energy = 1.0
	_light.omni_range = 5.0
	_light.position = Vector3(0, 1.2, 0)
	add_child(_light)


func _physics_process(delta: float) -> void:
	age += delta
	var pulse := 0.5 + 0.5 * sin(age * 9.0)
	_light.light_energy = 0.6 + pulse * 2.5
	_lamp_mat.emission_energy_multiplier = 2.0 + pulse * 6.0
	_next -= delta
	if _next <= 0.0 and age < seconds:
		_next = ping_every
		ping()
	if age >= seconds:
		var tw := create_tween()
		tw.tween_property(self, "scale", Vector3.ONE * 0.05, 0.3)
		tw.tween_callback(queue_free)
		set_physics_process(false)


func ping() -> int:
	pings += 1
	var c := GadgetDB.color(gadget_id)
	var n := GadgetEffects.noise(get_tree(), global_position, radius, investigate_seconds, owner_robot)
	drawn += n
	GadgetFx.ring(get_parent(), global_position, Color(c.r, c.g, c.b, 0.9), 9.0, 1.0, 0.05)
	GadgetFx.ring(get_parent(), global_position + Vector3(0, 0.6, 0), Color(c.r, c.g, c.b, 0.5), 5.0, 0.7, 0.08)
	GadgetFx.flash(get_parent(), global_position + Vector3(0, 1.2, 0), c, 5.0, 7.0, 0.35)
	GadgetFx.sound(get_tree(), "gunshot", global_position, 2.0, 0.7)
	return n
