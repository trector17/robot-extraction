extends Node
## C73 limbless fallback: the shoulder ram. When a robot has lost both arms
## its fire buttons charge it forward shoulder-first; the first hostile it
## reaches takes kinetic damage on the chassis, is shoved and staggered, and
## the charge stops. Short cooldown and a little heat, like a dash.
##
## Lives as a child node of the robot (PlayerRobot.shoulder_ram() makes it
## on first use) so it can tick the charge in _physics_process. Movement
## reuses the robot's knock_velocity (CombatStatus moves the body with
## move_and_collide): holding it at `speed` for `duration` gives the charge,
## and it decays into a short slide when the charge ends.
## Tunables: data/mechanics/weapons.json "shoulder_ram".

const Cfg := preload("res://scripts/combat/combat_config.gd")
const ARM_SLOTS := ["weapon_l", "weapon_r"]
const LEAN_PITCH := -0.32   # rad: visual lean into the hit while charging
const LEAN_TWIST := 0.45    # rad: shoulder turned toward the target

## Emitted on the rammer when a charge starts / connects (HUD, sound).
signal rammed_off(dir: Vector3)
signal rammed(target: Robot, amount: float)

var robot: Robot
var cooldown_left: float = 0.0
var charge_left: float = 0.0
var dir := Vector3.FORWARD
var last_target: Robot = null
var _lean: float = 0.0
var _lean_base := Vector3.ZERO
var _lean_base_set: bool = false


## True when `r` has no working arm left (both destroyed, or none fitted).
static func arms_gone(r: Robot) -> bool:
	if r == null:
		return false
	for slot in ARM_SLOTS:
		if r.parts.has(slot) and not bool(r.parts[slot]["destroyed"]):
			return false
	return true


static func num(key: String, default: float) -> float:
	return Cfg.num("shoulder_ram", key, default)


func _init(r: Robot = null) -> void:
	robot = r
	name = "ShoulderRam"


func is_charging() -> bool:
	return charge_left > 0.0


## 0..1, 1 = ready to ram again (for the HUD).
func ready_ratio() -> float:
	var cd := num("cooldown", 1.4)
	return 1.0 - clampf(cooldown_left / maxf(0.01, cd), 0.0, 1.0)


func can_ram() -> bool:
	return robot != null and arms_gone(robot) and not robot.dead and not robot.linked_out \
		and robot.can_act() and not robot.is_venting() and cooldown_left <= 0.0 and charge_left <= 0.0


## Starts a charge toward `aim` (flattened). Returns true if it started.
func try_ram(aim: Vector3) -> bool:
	if not can_ram():
		return false
	var d := aim - robot.chest_point()
	d.y = 0.0
	if d.length() < 0.05:
		d = -robot.global_transform.basis.z
		d.y = 0.0
	dir = d.normalized() if d.length() > 0.001 else Vector3.FORWARD
	charge_left = num("duration", 0.3)
	cooldown_left = num("cooldown", 1.4)
	last_target = null
	robot.add_heat(num("heat", 12.0))
	robot.knock_velocity = dir * _speed()
	var cam: Variant = robot.get("pilot_cam")
	if cam != null:
		cam.dash_kick(dir, charge_left)
		cam.add_trauma(0.15)
	rammed_off.emit(dir)
	_check_contact()  # already shoulder to shoulder
	return true


func _speed() -> float:
	var s := num("speed", 13.0)
	if robot.parts.has("legs") and bool(robot.parts["legs"]["destroyed"]):
		s *= Robot.LEGS_DESTROYED_SPEED
	return s


func _physics_process(delta: float) -> void:
	if robot == null or not is_instance_valid(robot):
		return
	cooldown_left = maxf(0.0, cooldown_left - delta)
	if charge_left > 0.0:
		if not robot.can_act() or robot.dead or robot.is_venting():
			charge_left = 0.0  # stagger / overheat / vent / death cancels the charge
		else:
			charge_left = maxf(0.0, charge_left - delta)
			robot.knock_velocity = dir * _speed()
			_check_contact()
	_update_lean(delta)


## First hostile in front of the shoulder, within hit_range. Hits once and
## ends the charge.
func _check_contact() -> void:
	if charge_left <= 0.0 or not robot.is_inside_tree():
		return
	var reach := num("hit_range", 2.1)
	var cone := num("hit_cone_dot", 0.45)
	var best: Robot = null
	var best_d := reach
	var space := robot.get_world_3d().direct_space_state
	for n in robot.get_tree().get_nodes_in_group(Robot.GROUP):
		var t := n as Robot
		if t == null or t == robot or t.dead or t.linked_out or t.team == robot.team or t.untouchable:
			continue
		var to := t.global_position - robot.global_position
		to.y = 0.0
		var dist := to.length()
		if dist > best_d:
			continue
		if dist > 0.01 and dir.dot(to / dist) < cone:
			continue
		# No ramming through walls or doors (same check as WeaponSystem.cone_targets).
		var q := PhysicsRayQueryParameters3D.create(robot.chest_point(), t.chest_point(), 1, robot.exclude_rids)
		if not space.intersect_ray(q).is_empty():
			continue
		best = t
		best_d = dist
	if best != null:
		_hit(best)


func _hit(t: Robot) -> void:
	charge_left = 0.0
	last_target = t
	var wf := robot.status.weight_factor()
	var amount := num("damage", 22.0) * wf * robot.damage_mult
	var hp0 := _hp(t)
	t.take_hit("chassis", amount, "kinetic", robot)
	t.apply_knockback(dir * num("knockback", 11.0) * wf)  # target's weight resists
	t.stagger(num("stagger", 0.5))
	robot.knock_velocity = -dir * num("recoil", 2.5)
	var cam: Variant = robot.get("pilot_cam")
	if cam != null:
		cam.add_trauma(0.35)
	var at := t.chest_point() - dir * 0.6
	if robot.get_parent() != null:
		WorldFx.sparks(robot.get_parent(), at, -dir, "kinetic", 1.8)
	rammed.emit(t, maxf(0.0, hp0 - _hp(t)))


func _hp(t: Robot) -> float:
	var s := 0.0
	for slot in t.parts:
		s += float(t.parts[slot]["hp"])
	return s


## Lean the body into the charge (visual only), then ease back.
func _update_lean(delta: float) -> void:
	var vr := robot.visual_root
	if vr == null or robot.dead:
		return
	if not _lean_base_set:
		_lean_base = vr.rotation
		_lean_base_set = true
	var want := 1.0 if charge_left > 0.0 else 0.0
	if _lean <= 0.0 and want <= 0.0:
		return
	_lean = move_toward(_lean, want, delta * (14.0 if want > _lean else 5.0))
	vr.rotation = _lean_base + Vector3(LEAN_PITCH * _lean, LEAN_TWIST * _lean, 0.0)
