extends Node
## Patch Nanites at work: heals `heal` HP over `seconds`, always on the bot's
## most damaged (non-destroyed) part at that moment. Green mote aura.

var robot: Robot
var heal_left: float = 70.0
var rate: float = 17.5
var seconds: float = 4.0
var healed: float = 0.0
var _aura: Node3D


func setup(r: Robot, heal: float, p_seconds: float) -> void:
	robot = r
	heal_left = heal
	seconds = maxf(0.1, p_seconds)
	rate = heal / seconds
	name = "PatchNanites"


func _ready() -> void:
	_aura = GadgetFx.aura(robot, Color(0.35, 1.0, 0.5), seconds, 36)
	GadgetFx.sound(robot.get_tree(), "saw", robot.chest_point(), -14.0, 2.2)


func _physics_process(delta: float) -> void:
	if robot == null or not is_instance_valid(robot) or robot.dead or heal_left <= 0.0:
		queue_free()
		return
	var slot := GadgetEffects.most_damaged_slot(robot)
	if slot == "":
		queue_free()
		return
	var p: Dictionary = robot.parts[slot]
	var amount := minf(rate * delta, heal_left)
	var before := float(p["hp"])
	p["hp"] = minf(float(p["max_hp"]), before + amount)
	var got := float(p["hp"]) - before
	healed += got
	heal_left -= amount
	robot._update_tint(slot)
	var last: Variant = robot.get("_last_hp")
	if last is Dictionary:
		(last as Dictionary)[slot] = float(p["hp"])
	if heal_left <= 0.0:
		queue_free()
