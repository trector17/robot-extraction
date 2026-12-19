class_name CoreAbility
extends Node
## The Overdrive ability granted by a robot's core part. A child node of the
## robot named "CoreAbility": the pilot's bot gets one from a one-line hook
## in player_robot.gd; elite rogue bots, the boss and rival pilots get one
## lazily from AbilityAI. Data: data/abilities.json (AbilityDB).
##
## The player presses C (keyboard) or View/Back (gamepad), see AbilityInput.
## Effects live in AbilityEffects; VFX in AbilityFx.
##
## Shared-code hooks read state through the static helpers below, which only
## look at robot metadata, so robots without an ability pay nothing:
##   Robot.take_hit      CoreAbility.absorb()          Bulwark dome
##   Robot.add_heat      CoreAbility.heat_mult()       Overclock heat x2
##   Robot.move_speed    CoreAbility.speed_mult()      Overclock speed
##   CombatStatus.arm_rate_mult  CoreAbility.fire_rate_mult()  Overclock fire rate
##   Minimap._blips      CoreAbility.is_pinged()       Echo Ping reveal
##   Robot.take_hit      CoreAbility.on_hit()          combat charge

signal used(id: String)
signal ended(id: String)
signal ready_again(id: String)
## Combat damage shaved `seconds` off the cooldown (HUD tick).
signal charged(seconds: float)

const NODE_NAME := "CoreAbility"
const META_SHIELD := "abl_shield"
const META_SPEED := "abl_speed"
const META_HEAT := "abl_heat"
const META_FIRE := "abl_fire"
const META_PINGED := "abl_pinged"

var robot: Robot
## The ability the core grants (the one the player's key uses).
var ability_id: String = ""
var core_id: String = ""
## Strength scale (core tier for the player; AI profile power for bots).
var power: float = 1.0
## Extra cooldown scale (AI bots use theirs less often).
var cooldown_mult: float = 1.0
var cooldowns: Dictionary = {}       # id -> seconds left
var cooldown_total: Dictionary = {}  # id -> full cooldown when it started
var active: Dictionary = {}          # id -> seconds of effect left
var uses: int = 0
var last_message: String = ""
## Seconds of "ready" flash for the HUD after the cooldown ends.
var ready_flash: float = 0.0
## Combat charge: seconds shaved off by the last hit, a short HUD flash
## for it, and the total shaved this run (tests, tuning).
var last_charge: float = 0.0
var charge_flash: float = 0.0
var charge_total: float = 0.0
## Robots hit / pickups pulled / bots revealed by the last use (tests, HUD).
var last_hits: int = 0

# Bulwark
var shield_hp: float = 0.0
var shield_max: float = 0.0
var shield_arc_deg: float = 220.0
var absorbed_total: float = 0.0
var shield_node: Node3D
# Overclock / magnet visuals
var aura_node: Node3D
var magnet_node: Node3D
var _magnet_t: float = 0.0
var pulled: Dictionary = {}          # pickup instance id -> true (pulled this use)
var scrap_pulled: int = 0


static func attach(r: Robot, id: String = "", p_power: float = -1.0) -> CoreAbility:
	var existing := of(r)
	if existing != null:
		return existing
	var a := CoreAbility.new()
	a.name = NODE_NAME
	a.robot = r
	a.core_id = String(r.loadout.get("core", ""))
	a.ability_id = id if id != "" and AbilityDB.exists(id) else AbilityDB.for_core(a.core_id)
	a.power = p_power if p_power > 0.0 else AbilityDB.core_power(a.core_id, r.part_instances.get("core", {}))
	r.add_child(a)
	return a


## The ability node of a robot (or null).
static func of(r: Object) -> CoreAbility:
	var n := r as Node
	if n == null or not is_instance_valid(n):
		return null
	return n.get_node_or_null(NODE_NAME) as CoreAbility


# --------------------------------------------------------- hook helpers
static func _meta(r: Object, key: String) -> float:
	return float(r.get_meta(key)) if r != null and r.has_meta(key) else 1.0


static func speed_mult(r: Object) -> float:
	return _meta(r, META_SPEED)


static func heat_mult(r: Object) -> float:
	return _meta(r, META_HEAT)


static func fire_rate_mult(r: Object) -> float:
	return _meta(r, META_FIRE)


## Bulwark: returns the damage left after the dome soaks what it can.
static func absorb(r: Robot, dmg: float, attacker: Robot) -> float:
	if r == null or not r.has_meta(META_SHIELD):
		return dmg
	var a := of(r)
	return a._absorb(dmg, attacker) if a != null else dmg


## Combat charge: every hit that lands real damage charges the victim's and
## the attacker's Overdrive (see add_charge). Called from Robot.take_hit.
static func on_hit(victim: Robot, attacker: Robot, dmg: float) -> void:
	if dmg <= 0.0 or victim == null:
		return
	var v := of(victim)
	if v != null:
		v.add_charge(dmg, true)
	if attacker != null and attacker != victim and is_instance_valid(attacker) and attacker.team != victim.team:
		var a := of(attacker)
		if a != null:
			a.add_charge(dmg, false)


## Echo Ping: true while a robot is revealed.
static func is_pinged(n: Object) -> bool:
	return n != null and n.has_meta(META_PINGED) and float(n.get_meta(META_PINGED)) > now()


## Game clock for timed reveals: seconds of unpaused physics time, advanced
## once per physics frame by whichever CoreAbility nodes are processing, so
## it stops while the game is paused (wall-clock ticks would not).
static func now() -> float:
	return _clock


static var _clock: float = 0.0
static var _clock_frame: int = -1


static func _advance_clock(delta: float) -> void:
	var f := Engine.get_physics_frames()
	if f != _clock_frame:
		_clock_frame = f
		_clock += delta


# --------------------------------------------------------------- queries
func cooldown_left(id: String = "") -> float:
	return float(cooldowns.get(ability_id if id == "" else id, 0.0))


## 0..1 of the cooldown still to run (HUD sweep).
func cooldown_frac(id: String = "") -> float:
	var k := ability_id if id == "" else id
	return clampf(cooldown_left(k) / maxf(0.01, float(cooldown_total.get(k, AbilityDB.cooldown(k)))), 0.0, 1.0)


func is_active(id: String = "") -> bool:
	return active.has(ability_id if id == "" else id)


## 0..1 of the effect time left.
func active_frac(id: String = "") -> float:
	var k := ability_id if id == "" else id
	if not active.has(k):
		return 0.0
	return clampf(float(active[k]) / maxf(0.01, AbilityDB.duration(k)), 0.0, 1.0)


func is_ready(id: String = "") -> bool:
	return cooldown_left(id) <= 0.0 and not is_active(id)


## Full cooldown this robot gets for `id` (data * AI scale * perk hook).
func full_cooldown(id: String) -> float:
	return AbilityDB.cooldown(id) * cooldown_mult * Perks.robot_mult(robot, "ability_cooldown")


# ----------------------------------------------------------------- frame
func _ready() -> void:
	if robot == null:
		robot = get_parent() as Robot
	if robot is PlayerRobot:
		AbilityInput.ensure_actions()


func _physics_process(delta: float) -> void:
	_advance_clock(delta)
	for id in cooldowns.keys():
		var before := float(cooldowns[id])
		cooldowns[id] = maxf(0.0, before - delta)
		if before > 0.0 and float(cooldowns[id]) <= 0.0 and String(id) == ability_id:
			ready_flash = 0.9
			ready_again.emit(String(id))
	ready_flash = maxf(0.0, ready_flash - delta)
	charge_flash = maxf(0.0, charge_flash - delta)
	for id in active.keys():
		active[id] = float(active[id]) - delta
		AbilityEffects.tick(self, String(id), delta)
		if active.has(id) and float(active[id]) <= 0.0:
			end_effect(String(id))
	if robot == null or not is_instance_valid(robot):
		return
	if robot.dead:
		for id in active.keys():
			end_effect(String(id))
		return
	var pr := robot as PlayerRobot
	if pr != null and pr.input_active() and not _run_over() and InputMap.has_action(AbilityInput.ACTION) \
			and Input.is_action_just_pressed(AbilityInput.ACTION):
		try_use("", _player_move_dir(pr))


func _run_over() -> bool:
	var y := get_tree().get_first_node_in_group("yard")
	return y != null and bool(y.get("run_over"))


## World-space direction of the pilot's move input (zero when idle).
func _player_move_dir(pr: PlayerRobot) -> Vector3:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if input.length() < 0.2:
		return Vector3.ZERO
	return (Basis(Vector3.UP, pr.yaw) * Vector3(input.x, 0.0, input.y)).normalized()


# ------------------------------------------------------------------- use
## Fires `id` (default: the core's ability). `dir` steers Phase Step (zero =
## facing). Returns true if the ability went off.
func try_use(id: String = "", dir: Vector3 = Vector3.ZERO) -> bool:
	var k := ability_id if id == "" else id
	if robot == null or robot.dead or not AbilityDB.exists(k):
		return false
	var nm := AbilityDB.ability_name(k)
	if cooldown_left(k) > 0.0:
		_say("%s recharging (%.1fs)." % [nm, cooldown_left(k)])
		return false
	if active.has(k):
		return false
	var shutdown_ok := k == "heat_purge" and robot.shutdown_timer > 0.0 and robot.stagger_timer <= 0.0
	if not robot.can_act() and not shutdown_ok:
		return false
	var cost := AbilityDB.heat_cost(k)
	if cost > 0.0 and robot.heat + robot.heat_pct(cost) * heat_mult(robot) >= 100.0:
		_say("Too hot for %s. Vent first." % nm)
		return false
	if not AbilityEffects.activate(self, k, dir):
		return false
	if cost > 0.0:
		robot.add_heat(cost)
	var cd := full_cooldown(k)
	cooldowns[k] = cd
	cooldown_total[k] = cd
	var dur := AbilityDB.duration(k)
	if dur > 0.0:
		active[k] = dur
	uses += 1
	_say("OVERDRIVE: %s" % nm, true)
	used.emit(k)
	return true


## Shaves combat charge off the core ability's cooldown: `dmg` points dealt
## (taken = false) or taken (taken = true). Only while it is recharging and
## not running; capped per hit. AI bots only charge when data says so.
## Returns the seconds shaved.
func add_charge(dmg: float, taken: bool) -> float:
	var cfg := AbilityDB.charge_cfg()
	if robot == null or robot.dead or dmg <= 0.0:
		return 0.0
	if not (robot is PlayerRobot) and not bool(cfg.get("ai", false)):
		return 0.0
	var k := ability_id
	var left := cooldown_left(k)
	if left <= 0.0 or active.has(k):
		return 0.0
	var secs := dmg * AbilityDB.charge_per_damage(k) * (float(cfg.get("taken_mult", 1.0)) if taken else 1.0)
	secs *= 1.0 + PartTraits.of(robot, "overdrive_charge")  # part traits: Overcharger
	var full := float(cooldown_total.get(k, AbilityDB.cooldown(k)))
	secs = minf(secs, full * float(cfg.get("max_hit_frac", 1.0)))
	secs = minf(secs, left)
	if secs <= 0.0:
		return 0.0
	cooldowns[k] = left - secs
	last_charge = secs
	charge_total += secs
	charge_flash = float(cfg.get("flash_seconds", 0.6))
	charged.emit(secs)
	if float(cooldowns[k]) <= 0.0:
		cooldowns[k] = 0.0
		ready_flash = 0.9
		_say("%s charged in combat. Ready." % AbilityDB.ability_name(k))
		ready_again.emit(k)
	return secs


func end_effect(id: String) -> void:
	if not active.has(id):
		return
	active.erase(id)
	AbilityEffects.deactivate(self, id)
	ended.emit(id)


func _absorb(dmg: float, attacker: Robot) -> float:
	if shield_hp <= 0.0 or dmg <= 0.0:
		return dmg
	if attacker != null and is_instance_valid(attacker) and attacker != robot:
		var to := attacker.global_position - robot.global_position
		to.y = 0.0
		var fwd := -robot.global_transform.basis.z
		fwd.y = 0.0
		if to.length() > 0.5 and fwd.length() > 0.01 and rad_to_deg(fwd.angle_to(to)) > shield_arc_deg * 0.5:
			return dmg  # hit from behind the dome
	var take := minf(dmg, shield_hp)
	shield_hp -= take
	absorbed_total += take
	AbilityFx.shield_hit(self, attacker)
	if shield_hp <= 0.01:
		shield_hp = 0.0
		_say("Bulwark dome broke.")
		end_effect("bulwark")
	return dmg - take


func _say(text: String, _log_it: bool = false) -> void:
	last_message = text
	if robot is PlayerRobot and robot.is_inside_tree():
		robot._log(text)
