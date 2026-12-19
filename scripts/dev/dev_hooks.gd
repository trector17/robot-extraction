class_name DevHooks
extends RefCounted
## Static read side of the DevTools autoload (scripts/dev/dev_tools.gd).
## Gameplay scripts call these from a few hot spots with one line each. While
## DevTools is disabled (every public build without --dev / dev_tools.flag)
## `active` is false and every helper returns the neutral value (1.0 / false)
## after a single bool check, so the hooks cost nothing and work in scripts and
## tests that run without the autoload.
##
## Hook sites:
##   Robot.take_hit        amount = DevHooks.damage(self, attacker, amount)
##   Robot.move_speed      s *= DevHooks.speed_mult(self)
##   PilotCamera           shake *= DevHooks.shake_scale()
##   RobotAnim._process    delta *= DevHooks.anim_scale()

## True while DevTools is enabled and has pushed values here.
static var active: bool = false
## key -> value, written by DevTools.set_value().
static var values: Dictionary = {}


static func mult(key: StringName) -> float:
	if not active:
		return 1.0
	return float(values.get(String(key), 1.0))


static func flag(key: StringName) -> bool:
	if not active:
		return false
	return bool(values.get(String(key), false))


static func _is_player(r: Object) -> bool:
	return r != null and is_instance_valid(r) and r is PlayerRobot


## Damage after the dev multipliers: dealt (player attacker), taken (player
## target), god mode (player takes 0) and one-hit kills (player deals 1e6).
static func damage(target: Object, attacker: Object, amount: float) -> float:
	if not active:
		return amount
	if _is_player(target):
		if bool(values.get("damage.god_mode", false)):
			return 0.0
		amount *= float(values.get("damage.taken_mult", 1.0))
	if _is_player(attacker) and attacker != target:
		if bool(values.get("damage.one_hit_kills", false)):
			return 1000000.0
		amount *= float(values.get("damage.dealt_mult", 1.0))
	return amount


## Move speed multiplier: player bot vs every other robot (enemies, rivals).
static func speed_mult(r: Object) -> float:
	if not active:
		return 1.0
	if _is_player(r):
		return float(values.get("speed.player_move", 1.0))
	if r is Robot and String((r as Robot).team) == "player":
		return 1.0   # companion bots follow the pilot, leave them alone
	return float(values.get("speed.enemy_move", 1.0))


## Camera shake scale (0 when shake is switched off).
static func shake_scale() -> float:
	if not active:
		return 1.0
	if not bool(values.get("effects.shake", true)):
		return 0.0
	return float(values.get("effects.shake_scale", 1.0))


## RobotAnim playback rate (0 = frozen).
static func anim_scale() -> float:
	if not active:
		return 1.0
	if bool(values.get("anim.freeze", false)):
		return 0.0
	return float(values.get("anim.speed", 1.0))
