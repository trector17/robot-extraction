extends Node3D
## Mend Field: a ring on the ground that repairs friendly robots (same team
## as the owner: your bot and your companion) standing inside it. Each tick
## the heal goes to the most damaged non-destroyed part of each robot.

const TICK := 0.2

var owner_robot: Robot
var team: String = "player"
var radius: float = 6.0
var heal_per_sec: float = 16.0
var seconds: float = 6.0
var healed: float = 0.0
var healed_robots: Dictionary = {}   # instance id -> HP healed
var _t: float = 0.0
var _life: float = 0.0
var _fx: Node3D


func setup(r: Robot, p_radius: float, p_hps: float, p_seconds: float) -> void:
	owner_robot = r
	team = r.team
	radius = p_radius
	heal_per_sec = p_hps
	seconds = maxf(0.2, p_seconds)
	name = "MendField"
	add_to_group("ability_fields")


func _ready() -> void:
	_fx = AbilityFx.mend_field(self, radius, seconds)


func _physics_process(delta: float) -> void:
	_life += delta
	if _life >= seconds:
		queue_free()
		return
	_t -= delta
	if _t > 0.0:
		return
	_t = TICK
	for n in get_tree().get_nodes_in_group(Robot.GROUP):
		var r := n as Robot
		if r == null or r.dead or r.team != team or not r.is_inside_tree():
			continue
		var d := r.global_position - global_position
		d.y = 0.0
		if d.length() > radius:
			continue
		var got := _heal(r, heal_per_sec * TICK)
		if got > 0.0:
			healed += got
			healed_robots[r.get_instance_id()] = float(healed_robots.get(r.get_instance_id(), 0.0)) + got
			if randf() < 0.5:
				AbilityFx.mend_spark(r)


static func _heal(r: Robot, amount: float) -> float:
	var slot := GadgetEffects.most_damaged_slot(r)
	if slot == "":
		return 0.0
	var p: Dictionary = r.parts[slot]
	var before := float(p["hp"])
	p["hp"] = minf(float(p["max_hp"]), before + amount)
	r._update_tint(slot)
	var last: Variant = r.get("_last_hp")
	if last is Dictionary:
		(last as Dictionary)[slot] = float(p["hp"])
	return float(p["hp"]) - before
