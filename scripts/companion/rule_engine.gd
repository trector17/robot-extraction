class_name RuleEngine
extends RefCounted
## Generic, data-driven IF/THEN rule engine ("logic chips").
##
## Knows nothing about companions, enemies or arenas. It only:
##   1. holds a vocabulary of conditions and actions (loaded from JSON),
##   2. evaluates an ordered rule list against a sensor source,
##   3. returns the first matching rule's action id + number.
## The host (CompanionRobot today, enemy AI / async arena later) reads the
## result and executes the action however it likes.
##
## Rule format (plain Dictionary, JSON-safe, stored in saves):
##   {"if": cond_id, "if_param": number, "not": bool, "then": action_id, "then_param": number}
##
## Condition definition (JSON):
##   {"id", "label", "sensor": name, "op": "<"|"<="|">"|">="|"=="|"always",
##    "value": optional fixed comparand (used when the param type is "none"),
##    "param": {"type": "float"|"int"|"none", "min", "max", "default", "step", "unit"}}
##   A condition is true when  sensor(name) <op> param.
## Action definition (JSON):
##   {"id", "label", "param": {...same spec...}, ...host-specific extras (fires, desc)}
##
## Sensor source, either:
##   - a Dictionary: name -> number, or name -> Callable returning a number
##   - an Object with  func read_sensor(name: String) -> Variant
## A sensor that returns null (or is missing) makes the condition false,
## whether or not the rule's "not" flag is set (unknown is never a match).
## Sensors are read lazily and cached once per evaluate() call.

const DEFAULT_PATH := "res://data/builder/20_companion.json"
const OPS: Array[String] = ["<", "<=", ">", ">=", "==", "always"]

var conditions: Dictionary = {}          # id -> definition
var actions: Dictionary = {}             # id -> definition
var condition_order: Array[String] = []  # JSON order, for UI dropdowns
var action_order: Array[String] = []
var default_action: String = ""
var default_action_param: float = 0.0

static var _shared: RuleEngine = null


## defs: {"conditions": [...], "actions": [...], "default_action": id, "default_action_param": n}
func _init(defs: Dictionary = {}) -> void:
	if not defs.is_empty():
		load_defs(defs)


## Engine with the shared vocabulary from data/builder/20_companion.json ("logic").
static func shared() -> RuleEngine:
	if _shared == null:
		_shared = RuleEngine.new(read_logic_file(DEFAULT_PATH))
	return _shared


static func read_logic_file(path: String, key: String = "logic") -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("RuleEngine: cannot open %s" % path)
		return {}
	var data: Variant = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_error("RuleEngine: %s is not valid JSON" % path)
		return {}
	return data.get(key, {}) if key != "" else data


func load_defs(defs: Dictionary) -> void:
	conditions.clear()
	actions.clear()
	condition_order.clear()
	action_order.clear()
	for c in defs.get("conditions", []):
		var id := String(c.get("id", ""))
		if id == "" or not OPS.has(String(c.get("op", ""))):
			push_warning("RuleEngine: skipping bad condition %s" % [c])
			continue
		conditions[id] = c
		condition_order.append(id)
	for a in defs.get("actions", []):
		var id := String(a.get("id", ""))
		if id == "":
			continue
		actions[id] = a
		action_order.append(id)
	default_action = String(defs.get("default_action", action_order[0] if action_order.size() > 0 else ""))
	default_action_param = float(defs.get("default_action_param", default_param(actions.get(default_action, {}))))


# ------------------------------------------------------------ param specs
static func param_spec(def: Dictionary) -> Dictionary:
	return def.get("param", {"type": "none"})


static func has_param(def: Dictionary) -> bool:
	return String(param_spec(def).get("type", "none")) != "none"


static func default_param(def: Dictionary) -> float:
	var p := param_spec(def)
	return float(p.get("default", p.get("min", 0.0)))


static func clamp_param(def: Dictionary, value: float) -> float:
	var p := param_spec(def)
	var t := String(p.get("type", "none"))
	if t == "none":
		return 0.0
	var v := clampf(value, float(p.get("min", -INF)), float(p.get("max", INF)))
	return float(roundi(v)) if t == "int" else v


# ------------------------------------------------------------------ rules
static func make_rule(cond_id: String, cond_param: float, negate: bool, action_id: String, action_param: float) -> Dictionary:
	return {"if": cond_id, "if_param": cond_param, "not": negate, "then": action_id, "then_param": action_param}


func is_valid(rule: Variant) -> bool:
	return rule is Dictionary and conditions.has(String(rule.get("if", ""))) and actions.has(String(rule.get("then", "")))


## Fills missing fields with defaults and clamps params into range.
## Returns {} for a rule with an unknown condition or action.
func normalize(rule: Dictionary) -> Dictionary:
	if not is_valid(rule):
		return {}
	var c: Dictionary = conditions[String(rule["if"])]
	var a: Dictionary = actions[String(rule["then"])]
	return make_rule(String(rule["if"]),
		clamp_param(c, float(rule.get("if_param", default_param(c)))),
		bool(rule.get("not", false)),
		String(rule["then"]),
		clamp_param(a, float(rule.get("then_param", default_param(a)))))


## A rule using the defaults of the given condition and action.
func default_rule(cond_id: String = "always", action_id: String = "") -> Dictionary:
	if action_id == "":
		action_id = default_action
	return normalize(make_rule(cond_id, default_param(conditions.get(cond_id, {})), false,
		action_id, default_param(actions.get(action_id, {}))))


# ------------------------------------------------------------- evaluation
## Reads one sensor. Returns a float, or null when unavailable.
static func read_sensor(sensors: Variant, sensor_name: String) -> Variant:
	var v: Variant = null
	if sensors is Dictionary:
		v = (sensors as Dictionary).get(sensor_name, null)
		if v is Callable:
			v = (v as Callable).call()
	elif sensors is Object and is_instance_valid(sensors) and (sensors as Object).has_method("read_sensor"):
		v = (sensors as Object).call("read_sensor", sensor_name)
	if v is float or v is int:
		return float(v)
	if v is bool:
		return 1.0 if v else 0.0
	return null


static func compare(value: float, op: String, target: float) -> bool:
	match op:
		"<": return value < target
		"<=": return value <= target
		">": return value > target
		">=": return value >= target
		"==": return is_equal_approx(value, target)
		"always": return true
	return false


## True if the rule's condition (including its "not" flag) holds.
## cache: optional Dictionary reused across rules for one tick.
func check(rule: Dictionary, sensors: Variant, cache: Dictionary = {}) -> bool:
	if not is_valid(rule):
		return false
	var c: Dictionary = conditions[String(rule["if"])]
	var op := String(c.get("op", "always"))
	var result := true
	if op != "always":
		var sname := String(c.get("sensor", ""))
		var v: Variant
		if cache.has(sname):
			v = cache[sname]
		else:
			v = read_sensor(sensors, sname)
			cache[sname] = v
		if v == null:
			return false
		var target := float(c["value"]) if c.has("value") and not has_param(c) else float(rule.get("if_param", default_param(c)))
		result = compare(float(v), op, target)
	return (not result) if bool(rule.get("not", false)) else result


## Checks rules top to bottom; the first match wins.
## max_rules: only the first N rules count (chip slots); -1 = all.
## Returns {"index": i (-1 = nothing matched, default action),
##          "action": id, "param": number, "rule": Dictionary}.
func evaluate(rules: Array, sensors: Variant, max_rules: int = -1) -> Dictionary:
	var cache := {}
	var n := rules.size() if max_rules < 0 else mini(max_rules, rules.size())
	for i in n:
		var rule: Variant = rules[i]
		if not is_valid(rule):
			continue
		if check(rule, sensors, cache):
			return {"index": i, "action": String(rule["then"]),
				"param": float(rule.get("then_param", default_param(actions[String(rule["then"])]))), "rule": rule}
	return {"index": -1, "action": default_action, "param": default_action_param, "rule": {}}


# ---------------------------------------------------------------- display
func condition_label(id: String) -> String:
	return String((conditions.get(id, {}) as Dictionary).get("label", id))


func action_label(id: String) -> String:
	return String((actions.get(id, {}) as Dictionary).get("label", id))


static func format_param(def: Dictionary, value: float) -> String:
	if not has_param(def):
		return ""
	var p := param_spec(def)
	var unit := String(p.get("unit", ""))
	var num := str(int(value)) if is_equal_approx(value, roundf(value)) else "%.1f" % value
	return num + ("" if unit == "" else (unit if unit == "%" else " " + unit))


## "IF NOT an enemy is within 10 m THEN Follow my player at 4 m"
func describe(rule: Dictionary) -> String:
	if not is_valid(rule):
		return "(invalid rule)"
	var c: Dictionary = conditions[String(rule["if"])]
	var a: Dictionary = actions[String(rule["then"])]
	var cs := String(c.get("label", rule["if"]))
	var cp := format_param(c, float(rule.get("if_param", 0)))
	var ap := format_param(a, float(rule.get("then_param", 0)))
	return "IF %s%s%s THEN %s%s" % ["NOT " if bool(rule.get("not", false)) else "", cs, (" " + cp) if cp != "" else "",
		String(a.get("label", rule["then"])), (" " + ap) if ap != "" else ""]
